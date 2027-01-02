//! My Router for Windows: one window, a page for the screens, and one worker that talks to the router.
#![windows_subsystem = "windows"]
use my_router::{install::{self, Place}, net, router::{Error, Router, WlanChange}, speed, store::{self, Profile, Settings}, update};
use serde_json::{json, Value};
use std::{sync::{atomic::{AtomicBool, Ordering::SeqCst}, mpsc, Arc, Mutex}, time::{Duration, Instant, SystemTime, UNIX_EPOCH}};
use tao::{dpi::{LogicalSize, PhysicalPosition}, event::{Event, WindowEvent}, event_loop::{ControlFlow, EventLoopBuilder, EventLoopProxy},
    platform::windows::{IconExtWindows, WindowBuilderExtWindows, WindowExtWindows}, window::{Icon, Theme, WindowBuilder}};
use tray_icon::{menu::{Menu, MenuEvent, MenuItem}, MouseButton, MouseButtonState, TrayIconBuilder, TrayIconEvent};
use wry::{WebContext, WebViewBuilder};

enum ToUi {
    Script(String),
    Theme(String),
    Lang(String),
    /// Fresh numbers for the small window and the tray hint; None after signing out.
    Mini(Option<Value>),
    /// The tray icon was clicked; the numbers are its right edge and top on screen.
    Tray(f64, f64),
    Open,
    Exit,
    /// The new version is in place: start it and end this one.
    Restart,
}
enum Job { Call(String), Quit(mpsc::Sender<()>) }

/// Everything that touches the router or the settings happens here, one call at a time.
struct Worker { settings: Settings, router: Option<Router>, ui: EventLoopProxy<ToUi>, window: isize, update: Arc<Mutex<Update>>, check: mpsc::Sender<()>, measuring: Arc<AtomicBool> }

const VERSION: &str = env!("CARGO_PKG_VERSION");

/// How far the search for a new version is. `program` is the downloaded and verified file.
#[derive(Default)]
struct Update { phase: &'static str, version: String, program: Vec<u8> }
impl Update { fn json(&self) -> Value { json!({ "phase": self.phase, "version": self.version }) } }

/// Looks for a new version soon after the start, then every six hours and whenever the user asks.
fn watch_updates(state: Arc<Mutex<Update>>, asked: mpsc::Receiver<()>, ui: EventLoopProxy<ToUi>) {
    let set = |phase, version: &str, program| {
        let mut s = state.lock().unwrap();
        *s = Update { phase, version: version.into(), program };
        let _ = ui.send_event(ToUi::Script(format!("updateState({})", s.json())));
    };
    let mut wait = Duration::from_secs(5);
    loop {
        match asked.recv_timeout(wait) { Err(mpsc::RecvTimeoutError::Disconnected) => return, _ => while asked.try_recv().is_ok() {} }
        if wait.as_secs() == 5 { if let Ok(exe) = std::env::current_exe() { update::clean(&exe) } }
        wait = Duration::from_secs(6 * 3600);
        let have = { let s = state.lock().unwrap(); if s.phase == "ready" { s.version.clone() } else { String::new() } };
        if have.is_empty() { set("checking", "", vec![]) }
        match update::check(VERSION) {
            Ok(Some(r)) if r.version == have => set_again(&state, &ui),
            Ok(Some(r)) => {
                // A version that is already downloaded stays on offer until the newer one is here too.
                if have.is_empty() { set("loading", &r.version, vec![]) }
                match update::download(&r) { Ok(p) => set("ready", &r.version, p), Err(_) if have.is_empty() => set("failed", "", vec![]), Err(_) => set_again(&state, &ui) }
            }
            Ok(None) => set("newest", "", vec![]),
            Err(_) if have.is_empty() => set("failed", "", vec![]),
            Err(_) => set_again(&state, &ui), // the one already downloaded is still good
        }
    }
}
fn set_again(state: &Mutex<Update>, ui: &EventLoopProxy<ToUi>) { let _ = ui.send_event(ToUi::Script(format!("updateState({})", state.lock().unwrap().json()))); }

/// What changed in the versions after `seen`, newest first.
fn news(seen: &str) -> Vec<Value> {
    let all: Vec<Value> = serde_json::from_str(include_str!("changes.json")).expect("changes.json");
    let after = |v: &Value| update::numbers(v["version"].as_str().unwrap_or("")) > update::numbers(seen);
    all.into_iter().filter(after).collect()
}

/// Measures the internet speed beside the worker, so that the router is still checked meanwhile.
fn measure_speed(busy: Arc<AtomicBool>, ui: EventLoopProxy<ToUi>) {
    if busy.swap(true, SeqCst) { return }
    std::thread::spawn(move || {
        let tell = |v: Value| { let _ = ui.send_event(ToUi::Script(format!("speedState({v})"))); };
        if speed::measure(speed::SERVERS, Default::default(), |s| tell(json!(s))).is_none() { tell(json!({ "phase": "failed" })) }
        busy.store(false, SeqCst);
    });
}

fn now() -> u64 { SystemTime::now().duration_since(UNIX_EPOCH).map(|d| d.as_secs()).unwrap_or(0) }
fn text(v: &Value, k: &str) -> String { v[k].as_str().unwrap_or("").trim().to_string() }

impl Worker {
    fn state(&self) -> Value {
        let mut settings = json!(self.settings);
        // For which routers a password is saved; the password itself stays out of the page.
        settings["saved"] = self.settings.routers.iter().filter(|r| store::load_password(&r.id).is_some()).map(|r| json!(r.id)).collect();
        json!({ "settings": settings, "systemLang": store::system_lang(), "connected": self.router.is_some(), "version": VERSION, "update": self.update.lock().unwrap().json(), "news": news(&self.settings.news), "allNews": news("") })
    }
    fn saved(&self, id: &str) -> Option<Profile> { self.settings.routers.iter().find(|r| r.id == id).cloned() }

    fn connect(&mut self, mut p: Profile, password: &str) -> Result<Value, Error> {
        // The current router stays connected until the new one has accepted the password.
        let same = self.settings.current == p.id;
        if same { if let Some(mut r) = self.router.take() { r.logout() } }
        let r = Router::login(&p.host, &p.user, password)?;
        if let Some(mut old) = self.router.replace(r) { old.logout() }
        p.host = my_router::router::clean_host(&p.host)?;
        store::save_password(&p.id, &p.user, password);
        self.settings.current = p.id.clone();
        match self.settings.routers.iter_mut().find(|r| r.id == p.id) { Some(r) => *r = p, None => self.settings.routers.push(p) }
        self.settings.save();
        Ok(self.state())
    }

    fn live(&mut self) -> Result<Value, Error> {
        let r = self.router.as_mut().ok_or(Error::SignedOut)?;
        let (devices, optic, wan) = (r.devices()?, r.optic()?, r.wan()?);
        let t = now();
        for d in devices.iter().filter(|d| d.online) { self.settings.last_seen.insert(d.mac.clone(), t); }
        self.settings.save();
        let name = self.saved(&self.settings.current).map(|p| p.name).unwrap_or_default();
        let _ = self.ui.send_event(ToUi::Mini(Some(json!({ "name": name, "lang": self.settings.language(), "on": wan.connected, "time": t,
            "count": devices.iter().filter(|d| d.online).count(), "rx": optic.rx, "temp": optic.temperature }))));
        Ok(json!({ "devices": devices, "optic": optic, "wan": wan, "links": net::links(), "lastSeen": self.settings.last_seen, "time": t }))
    }

    fn call(&mut self, cmd: &str, a: &Value) -> Result<Value, Error> {
        match cmd {
            "state" => Ok(self.state()),
            "links" => Ok(json!(net::links())),
            "signin" => {
                let id = text(a, "id");
                let host = text(a, "host");
                let or = |s: String, d: &str| if s.is_empty() { d.to_string() } else { s };
                let p = Profile { id: or(id, &format!("{:x}", SystemTime::now().duration_since(UNIX_EPOCH).unwrap().as_nanos())), name: or(text(a, "name"), &host), user: or(text(a, "user"), "root"), host };
                self.connect(p, a["password"].as_str().unwrap_or(""))
            }
            "resume" => {
                let p = self.saved(&text(a, "id")).ok_or(Error::SignedOut)?;
                let pw = store::load_password(&p.id).ok_or(Error::SignedOut)?;
                self.connect(p, &pw)
            }
            "signout" => {
                if let Some(mut r) = self.router.take() { r.logout() }
                store::delete_password(&self.settings.current);
                Ok(self.state())
            }
            "savedpassword" => {
                let p = self.saved(&text(a, "id")).ok_or(Error::NoPassword)?;
                let password = store::load_password(&p.id).ok_or(Error::NoPassword)?;
                store::verify_user(self.window, match self.settings.language() { "en" => "Show the saved router password", "ru" => "Показать сохранённый пароль роутера", _ => "Saqlangan router parolini ko‘rsatish" })?;
                Ok(json!({ "user": p.user, "password": password }))
            }
            "remove" => {
                let id = text(a, "id");
                store::delete_password(&id);
                self.settings.routers.retain(|r| r.id != id);
                if self.settings.current == id {
                    if let Some(mut r) = self.router.take() { r.logout() }
                    self.settings.current = self.settings.routers.first().map(|r| r.id.clone()).unwrap_or_default();
                }
                self.settings.save();
                Ok(self.state())
            }
            "live" => self.live(),
            "rest" => {
                let r = self.router.as_mut().ok_or(Error::SignedOut)?;
                let (wlans, radios) = r.wifi()?;
                Ok(json!({ "wlans": wlans, "radios": radios, "info": r.info()?, "blocked": r.blocked()? }))
            }
            "rename" | "block" | "unblock" | "wlan" | "guest" | "delwlan" | "radio" => self.change(cmd, a),
            "set" => {
                match text(a, "key").as_str() {
                    "lang" => { self.settings.lang = text(a, "value"); let _ = self.ui.send_event(ToUi::Lang(self.settings.language().to_string())); }
                    "theme" => { self.settings.theme = text(a, "value"); let _ = self.ui.send_event(ToUi::Theme(self.settings.theme.clone())); }
                    "news" => self.settings.news = VERSION.into(),
                    "favorite" => { let m = text(a, "value"); if !self.settings.favorites.remove(&m) { self.settings.favorites.insert(m); } }
                    _ => {}
                }
                self.settings.save();
                Ok(self.state())
            }
            "speedtest" => { measure_speed(self.measuring.clone(), self.ui.clone()); Ok(Value::Null) }
            "checkupdate" => { let _ = self.check.send(()); Ok(Value::Null) }
            "installupdate" => {
                let s = self.update.lock().unwrap();
                let put = || update::swap(&std::env::current_exe()?, &s.program);
                if s.phase != "ready" || put().is_err() { return Err(Error::Update) }
                let _ = self.ui.send_event(ToUi::Restart);
                Ok(Value::Null)
            }
            "releases" => { let _ = std::process::Command::new("explorer.exe").arg(update::PAGE).spawn(); Ok(Value::Null) }
            "qr" => {
                let q = qrcodegen::QrCode::encode_text(a["text"].as_str().unwrap_or(""), qrcodegen::QrCodeEcc::Medium);
                Ok(q.map(|q| {
                    let mut d = String::new();
                    for y in 0..q.size() { for x in 0..q.size() { if q.get_module(x, y) { d += &format!("M{x} {y}h1v1h-1z") } } }
                    json!({ "size": q.size(), "path": d })
                }).unwrap_or(Value::Null))
            }
            "site" => {
                if let Some(p) = self.saved(&self.settings.current) {
                    if let Ok(h) = my_router::router::clean_host(&p.host) { let _ = std::process::Command::new("explorer.exe").arg(format!("http://{h}/")).spawn(); }
                }
                Ok(Value::Null)
            }
            _ => Ok(Value::Null),
        }
    }

    /// Everything that changes the router.
    fn change(&mut self, cmd: &str, a: &Value) -> Result<Value, Error> {
        let r = self.router.as_mut().ok_or(Error::SignedOut)?;
        let s = |k: &str| a[k].as_str().unwrap_or("");
        let n = |k: &str| a[k].as_u64().unwrap_or(0) as u32;
        let yes = |k: &str| a[k] == true;
        match cmd {
            "rename" => r.rename(s("mac"), s("name"))?,
            "block" => r.block(s("mac"), s("name"), &net::own_addresses())?,
            "unblock" => r.unblock(s("mac"), yes("wifi"))?,
            "wlan" => r.save_wlan(n("instance"), s("old"), &WlanChange { ssid: s("ssid").into(), password: s("password").into(), enabled: yes("enabled"), advertised: yes("advertised"), max_clients: n("max") }, &net::own_addresses())?,
            "guest" => r.create_guest(s("ssid"), s("password"), n("max"), yes("five"))?,
            "delwlan" => r.delete_wlan(n("instance"), s("ssid"), &net::own_addresses())?,
            "radio" => r.save_radio(yes("five"), s("mode"), n("channel"), n("power"), n("width"))?,
            _ => {}
        }
        Ok(Value::Null)
    }

    fn run(mut self, jobs: mpsc::Receiver<Job>) {
        for j in jobs {
            match j {
                Job::Call(msg) => {
                    let m: Value = serde_json::from_str(&msg).unwrap_or(Value::Null);
                    let r = match self.call(m["cmd"].as_str().unwrap_or(""), &m["args"]) {
                        Ok(v) => json!({ "id": m["id"], "data": v }),
                        Err(e) => {
                            // Stop after a refusal: repeated tries would lock the router's sign-in.
                            if matches!(e, Error::LoginRefused | Error::SignedOut) { self.router = None }
                            json!({ "id": m["id"], "error": e.kind() })
                        }
                    };
                    if self.router.is_none() { let _ = self.ui.send_event(ToUi::Mini(None)); }
                    let _ = self.ui.send_event(ToUi::Script(format!("reply({r})")));
                }
                Job::Quit(done) => {
                    if let Some(mut r) = self.router.take() { r.logout() }
                    let _ = done.send(());
                    return;
                }
            }
        }
    }
}

fn wide(s: &str) -> Vec<u16> { s.encode_utf16().chain([0]).collect() }

/// Marks My Router as open. None if it already is; then its window is brought forward.
fn only_one() -> Option<windows_sys::Win32::Foundation::HANDLE> {
    use windows_sys::Win32::UI::WindowsAndMessaging::*;
    let mark = install::mark();
    if mark.is_some() { return mark }
    unsafe {
        let h = FindWindowW(std::ptr::null(), wide("My Router").as_ptr());
        if !h.is_null() { ShowWindow(h, SW_RESTORE); SetForegroundWindow(h); }
        None
    }
}

/// Starts the new version, or the old one again if the new one does not work.
fn restart(mark: windows_sys::Win32::Foundation::HANDLE) {
    unsafe { windows_sys::Win32::Foundation::CloseHandle(mark); } // or the new one would think it is already open
    if let Ok(exe) = std::env::current_exe() { update::start(&exe) }
}

/// A plain Windows message in the language of Windows. True for Yes, OK and Retry.
fn say(style: u32, [uz, en, ru]: [&str; 3]) -> bool {
    use windows_sys::Win32::UI::WindowsAndMessaging::*;
    let text = match store::system_lang() { "uz" => uz, "ru" => ru, _ => en };
    matches!(unsafe { MessageBoxW(std::ptr::null_mut(), wide(text).as_ptr(), wide("My Router").as_ptr(), style | MB_SETFOREGROUND) }, IDYES | IDOK | IDRETRY)
}
/// Ends the open My Router, with the user's help if it is an older version. False if the user gave up.
fn close_open() -> bool {
    use windows_sys::Win32::UI::WindowsAndMessaging::{MB_ICONWARNING, MB_RETRYCANCEL};
    while !install::close_open() {
        if !say(MB_RETRYCANCEL | MB_ICONWARNING, ["My Router hozir ochiq. Soat yonidagi belgisini o‘ng tugma bilan bosib, “Chiqish”ni tanlang, keyin qayta urinib ko‘ring.",
            "My Router is open. Right-click its icon next to the clock, choose Exit, then try again.", "My Router открыт. Щёлкните правой кнопкой по его значку рядом с часами, выберите «Выход» и повторите."]) { return false }
    }
    true
}

/// The downloaded file was opened: installs the program, or opens the installed one if that is not older.
fn setup(place: &Place) {
    use windows_sys::Win32::UI::WindowsAndMessaging::{MB_ICONERROR, MB_ICONQUESTION, MB_YESNO};
    let open = || { let _ = std::process::Command::new(place.exe()).spawn(); };
    let have = place.version();
    if have.as_deref().and_then(update::numbers) >= update::numbers(VERSION) { return open() }
    let ask = if have.is_some() { ["O‘rnatilgan My Router yangilansinmi?", "Update the installed My Router?", "Обновить установленный My Router?"] }
        else { ["My Router bu kompyuterga o‘rnatilsinmi?\n\nU Start menyusida paydo bo‘ladi.", "Install My Router on this computer?\n\nIt will appear in the Start menu.", "Установить My Router на этот компьютер?\n\nОн появится в меню «Пуск»."] };
    if !say(MB_YESNO | MB_ICONQUESTION, ask) || !close_open() { return }
    let Ok(me) = std::env::current_exe() else { return };
    if std::fs::read(&me).and_then(|p| place.install(&p, VERSION)).is_err() {
        say(MB_ICONERROR, ["My Router’ni o‘rnatib bo‘lmadi.", "My Router could not be installed.", "Не удалось установить My Router."]);
        return
    }
    open();
    // A version before 0.6.0 that updated itself is still watching this one; its old file goes after it ends.
    std::thread::sleep(Duration::from_secs(4));
    update::clean(&me);
}

/// Settings → Apps → Uninstall.
fn uninstall(place: &Place) {
    use windows_sys::Win32::UI::WindowsAndMessaging::{MB_ICONQUESTION, MB_YESNO};
    if !say(MB_YESNO | MB_ICONQUESTION, ["My Router o‘chirilsinmi?\n\nSaqlangan routerlar va parollar ham o‘chadi. Routerning o‘zi o‘zgarmaydi.",
        "Uninstall My Router?\n\nSaved routers and passwords are removed too. The router itself does not change.", "Удалить My Router?\n\nСохранённые роутеры и пароли тоже будут удалены. Сам роутер не изменится."]) || !close_open() { return }
    store::forget();
    // WebView2 lets go of its files a moment after the program ends.
    for _ in 0..10 { if std::fs::remove_dir_all(data_dir()).is_ok() || !data_dir().exists() { break } std::thread::sleep(Duration::from_millis(500)) }
    place.unlist();
    let _ = place.delete_files();
}
fn data_dir() -> std::path::PathBuf { std::path::PathBuf::from(std::env::var_os("LOCALAPPDATA").unwrap_or_default()).join("My Router") }

/// Says why nothing opens, instead of ending silently.
fn no_webview() -> ! {
    say(windows_sys::Win32::UI::WindowsAndMessaging::MB_ICONERROR, ["Microsoft Edge WebView2 Runtime topilmadi. Uni Microsoft saytidan o‘rnating.",
        "Microsoft Edge WebView2 Runtime was not found. Install it from Microsoft’s site.", "Не найден Microsoft Edge WebView2 Runtime. Установите его с сайта Microsoft."]);
    std::process::exit(1)
}

fn theme(s: &str) -> Option<Theme> { match s { "dark" => Some(Theme::Dark), "light" => Some(Theme::Light), _ => None } }
fn menu_words(lang: &str) -> (&'static str, &'static str) {
    match lang { "en" => ("Open My Router", "Exit"), "ru" => ("Открыть My Router", "Выход"), _ => ("My Router’ni ochish", "Chiqish") }
}

fn main() {
    let place = Place::usual();
    if std::env::args().nth(1).as_deref() == Some("--uninstall") { return if place.is_here() { uninstall(&place) } }
    // `cargo run` opens the program without installing it.
    if !cfg!(debug_assertions) && !place.is_here() { return setup(&place) }
    let Some(mark) = only_one() else { return };
    // After an update the list of installed apps still has the old version number.
    if place.is_here() && place.version().as_deref() != Some(VERSION) { let _ = place.register(VERSION); }
    let events = EventLoopBuilder::<ToUi>::with_user_event().build();
    let p = events.create_proxy();
    std::thread::spawn(move || { install::wait_for_exit(); let _ = p.send_event(ToUi::Exit); });
    let mut settings = Settings::load();
    // A new user has nothing to compare with; versions before 0.5.0 did not write this down.
    if settings.news.is_empty() { settings.news = if settings.routers.is_empty() { VERSION } else { "0.4.0" }.into() }
    let window = WindowBuilder::new().with_title("My Router").with_inner_size(LogicalSize::new(1080.0, 780.0)).with_min_inner_size(LogicalSize::new(860.0, 600.0))
        .with_theme(theme(&settings.theme)).with_window_icon(Icon::from_resource(1, None).ok()).build(&events).expect("window");
    let small = WindowBuilder::new().with_title("My Router – mini").with_inner_size(LogicalSize::new(300.0, 232.0)).with_decorations(false).with_resizable(false)
        .with_always_on_top(true).with_skip_taskbar(true).with_visible(false).build(&events).expect("small window");

    let (open_text, exit_text) = menu_words(settings.language());
    let (open, exit) = (MenuItem::new(open_text, true, None), MenuItem::new(exit_text, true, None));
    let menu = Menu::new();
    let _ = menu.append_items(&[&open, &exit]);
    let tray = TrayIconBuilder::new().with_tooltip("My Router").with_menu(Box::new(menu)).with_menu_on_left_click(false)
        .with_icon(tray_icon::Icon::from_resource(1, None).expect("icon")).build().ok();
    let (p, exit_id) = (events.create_proxy(), exit.id().clone());
    MenuEvent::set_event_handler(Some(std::sync::Arc::new(move |e: MenuEvent| { let _ = p.send_event(if e.id == exit_id { ToUi::Exit } else { ToUi::Open }); })));
    let p = events.create_proxy();
    TrayIconEvent::set_event_handler(Some(move |e| {
        if let TrayIconEvent::Click { button: MouseButton::Left, button_state: MouseButtonState::Up, rect, .. } = e {
            let _ = p.send_event(ToUi::Tray(rect.position.x + rect.size.width as f64, rect.position.y));
        }
    }));

    let (jobs, queue) = mpsc::channel();
    let (check, asked) = mpsc::channel();
    let found = Arc::new(Mutex::new(Update::default()));
    let (state, p) = (found.clone(), events.create_proxy());
    std::thread::spawn(move || watch_updates(state, asked, p));
    let worker = Worker { settings, router: None, ui: events.create_proxy(), window: window.hwnd(), update: found, check, measuring: Default::default() };
    std::thread::spawn(move || worker.run(queue));

    let mut context = WebContext::new(Some(data_dir()));
    let from_page = jobs.clone();
    let view = WebViewBuilder::new_with_web_context(&mut context)
        .with_html(include_str!("ui.html"))
        .with_ipc_handler(move |r| { let _ = from_page.send(Job::Call(r.body().clone())); })
        .with_navigation_handler(|u| u.starts_with("about:") || u.starts_with("data:text/html"))
        .with_devtools(cfg!(debug_assertions))
        .build(&window).unwrap_or_else(|_| no_webview());
    let p = events.create_proxy();
    let small_view = WebViewBuilder::new_with_web_context(&mut context)
        .with_html(include_str!("mini.html"))
        .with_ipc_handler(move |_| { let _ = p.send_event(ToUi::Open); })
        .with_navigation_handler(|u| u.starts_with("about:") || u.starts_with("data:text/html"))
        .build(&small).unwrap_or_else(|_| no_webview());

    let (main_id, small_id) = (window.id(), small.id());
    let mut has_numbers = false;
    let mut small_hidden = Instant::now() - Duration::from_secs(5);
    events.run(move |e, _, flow| {
        *flow = ControlFlow::Wait;
        let show_main = || { small.set_visible(false); window.set_visible(true); window.set_minimized(false); window.set_focus(); };
        match e {
            Event::UserEvent(ToUi::Script(s)) => { let _ = view.evaluate_script(&s); }
            Event::UserEvent(ToUi::Theme(t)) => window.set_theme(theme(&t)),
            Event::UserEvent(ToUi::Lang(l)) => { let (a, b) = menu_words(&l); open.set_text(a); exit.set_text(b); }
            Event::UserEvent(ToUi::Mini(v)) => {
                has_numbers = v.is_some();
                let hint = match &v {
                    Some(v) => {
                        let _ = small_view.evaluate_script(&format!("show({v})"));
                        let on = v["on"] == true;
                        match v["lang"].as_str() {
                            Some("en") => format!("My Router: internet {}, {} devices", if on { "on" } else { "off" }, v["count"]),
                            Some("ru") => format!("My Router: интернет {}, устройств: {}", if on { "есть" } else { "нет" }, v["count"]),
                            _ => format!("My Router: internet {}, {} ta qurilma", if on { "bor" } else { "yo‘q" }, v["count"]),
                        }
                    }
                    None => { small.set_visible(false); "My Router".into() }
                };
                if let Some(t) = &tray { let _ = t.set_tooltip(Some(hint)); }
            }
            Event::UserEvent(ToUi::Tray(right, top)) => {
                if !has_numbers { show_main() }
                // The click that closes the small window also arrives here; do not open it again.
                else if !small.is_visible() && small_hidden.elapsed() > Duration::from_millis(300) {
                    let s = small.outer_size();
                    small.set_outer_position(PhysicalPosition::new((right - s.width as f64).max(8.0), (top - s.height as f64 - 12.0).max(8.0)));
                    small.set_visible(true);
                    small.set_focus();
                    let _ = view.evaluate_script("loadLive()");
                }
            }
            Event::UserEvent(ToUi::Open) => show_main(),
            Event::WindowEvent { window_id, event: WindowEvent::Focused(false), .. } if window_id == small_id => {
                if small.is_visible() { small.set_visible(false); small_hidden = Instant::now(); }
            }
            // Closing the window leaves the tray icon; Exit in its menu ends the program.
            Event::WindowEvent { window_id, event: WindowEvent::CloseRequested, .. } if window_id == main_id && tray.is_some() => {
                window.set_visible(true); // the window may have been shown by a second start, behind tao's back
                window.set_visible(false);
            }
            e @ (Event::UserEvent(ToUi::Exit | ToUi::Restart) | Event::WindowEvent { event: WindowEvent::CloseRequested, .. }) => {
                window.set_visible(false);
                let (done, wait) = mpsc::channel();
                let _ = jobs.send(Job::Quit(done));
                let _ = wait.recv_timeout(Duration::from_secs(3));
                if matches!(e, Event::UserEvent(ToUi::Restart)) {
                    if let Some(t) = &tray { let _ = t.set_visible(false); }
                    restart(mark)
                }
                *flow = ControlFlow::Exit;
            }
            _ => {}
        }
    });
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn every_version_says_what_is_new() {
        let all = news("");
        assert_eq!(all[0]["version"], VERSION, "write the changes of this version in changes.json");
        for v in &all { for l in ["uz", "en", "ru"] { assert!(v[l].as_array().is_some_and(|x| !x.is_empty() && x.iter().all(Value::is_string)), "{} {l}", v["version"]) } }
        assert!(news(VERSION).is_empty());
        assert!(!news("0.4.0").is_empty());
    }
}
