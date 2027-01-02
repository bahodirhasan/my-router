//! Talks to the web panel of a Huawei EG8145V5: reads its state and changes its settings.
use crate::parser::{calls, token, variable};
use base64::Engine;
use serde::Serialize;
use std::{collections::{HashMap, HashSet}, net::Ipv4Addr, time::Duration};

#[derive(Debug, Clone, PartialEq)]
pub enum Error {
    /// No password is saved for that router.
    NoPassword,
    /// Windows has no PIN, fingerprint or face to check the user with.
    NoPin,
    /// The user did not pass the Windows check, or closed it.
    NotAllowed,
    /// No answer from that address.
    Unreachable,
    /// The router refused the name or password (or another admin is signed in).
    LoginRefused,
    /// Signed out and could not sign in again.
    SignedOut,
    /// The address is not one of a home network.
    BadAddress,
    Http(u16),
    /// The page had no one-time token, so nothing was sent.
    NoToken,
    /// Refused here: the device is this computer.
    OwnDevice,
    /// Refused here: this computer reaches the router only through that network.
    OwnNetwork,
    /// Refused here: the router's filter is an allow-list, switching it would cut off every allowed device.
    AllowList,
    /// Refused here: the filter is off but holds other devices, and turning it on would block them too.
    OldEntries,
    /// The device or network is no longer on the router.
    Gone,
    /// The router answered, but the change is not there when read back.
    NotSaved,
    /// The router did not add a network (it allows only a few).
    NoRoom,
    /// Refused here: the name or password does not fit Wi-Fi's rules.
    Invalid,
    /// The new version of this program could not be put in place.
    Update,
}
impl Error {
    pub fn kind(&self) -> String {
        match self {
            Error::Unreachable => "unreachable".into(),
            Error::LoginRefused => "login".into(),
            Error::SignedOut => "signedout".into(),
            Error::BadAddress => "address".into(),
            Error::Http(c) => format!("http{c}"),
            Error::NoToken => "token".into(),
            Error::OwnDevice => "own".into(),
            Error::OwnNetwork => "ownnet".into(),
            Error::AllowList => "allowlist".into(),
            Error::OldEntries => "oldentries".into(),
            Error::Gone => "gone".into(),
            Error::NotSaved => "notsaved".into(),
            Error::NoRoom => "noroom".into(),
            Error::Invalid => "invalid".into(),
            Error::Update => "update".into(),
            Error::NoPassword => "nopassword".into(),
            Error::NoPin => "nopin".into(),
            Error::NotAllowed => "notallowed".into(),
        }
    }
}
type Res<T> = Result<T, Error>;

#[derive(Serialize, Debug, Clone)]
#[serde(rename_all = "camelCase")]
pub struct Device { pub ip: String, pub mac: String, pub port: String, pub wifi: bool, pub online: bool, pub connected_time: String, pub host_name: String, pub alias: String, pub lease: u64, #[serde(skip)] pub domain: String, #[serde(skip)] pub user_type: String }
#[derive(Serialize, Debug, Clone)]
#[serde(rename_all = "camelCase")]
pub struct Wlan { pub instance: u32, pub enabled: bool, pub ssid: String, pub advertised: bool, pub max_clients: u32, pub security: String, pub password: String, pub band: &'static str, pub primary: bool, #[serde(skip)] pub domain: String, #[serde(skip)] pub wmm: bool, #[serde(skip)] pub standard: String }
#[derive(Serialize, Debug, Clone)]
pub struct Radio { #[serde(skip)] pub domain: String, pub band: &'static str, pub mode: String, pub channel: u32, pub power: u32, pub width: u32 }
#[derive(Serialize, Debug, Clone, Default)]
pub struct Optic { pub status: String, pub tx: String, pub rx: String, pub voltage: String, pub temperature: String }
#[derive(Serialize, Debug, Clone, Default)]
pub struct Wan { pub name: String, pub connected: bool, pub ip: String, pub gateway: String, pub uptime: u64 }
#[derive(Serialize, Debug, Clone, Default)]
pub struct Info { pub model: String, pub serial: String, pub hardware: String, pub software: String }
#[derive(Serialize, Debug, Clone)]
pub struct Blocked { pub mac: String, pub wifi: bool, pub networks: Vec<String> }

const NO_SESSION: &str = "body:Language:english:id=-1";

/// Keeps only the host part and refuses addresses outside a home network:
/// the panel has no encryption, so the password must not travel over the internet.
pub fn clean_host(s: &str) -> Res<String> {
    let s = s.trim();
    let s = s.strip_prefix("http://").or(s.strip_prefix("https://")).unwrap_or(s).trim_end_matches('/');
    let (ip, port) = s.split_once(':').unwrap_or((s, "80"));
    let addr: Ipv4Addr = ip.parse().map_err(|_| Error::BadAddress)?;
    port.parse::<u16>().map_err(|_| Error::BadAddress)?;
    if addr.is_private() || addr.is_loopback() || addr.is_link_local() { Ok(s.to_string()) } else { Err(Error::BadAddress) }
}

fn at(a: &[String], i: usize) -> &str { a.get(i).map(|s| s.trim()).unwrap_or("") }
fn num<T: std::str::FromStr>(s: &str, or: T) -> T { s.parse().unwrap_or(or) }
fn last_number(domain: &str) -> u32 { num(domain.rsplit('.').next().unwrap_or(""), 0) }

fn encode(s: &str) -> String {
    s.bytes().map(|b| if b.is_ascii_alphanumeric() || b"-._*".contains(&b) { (b as char).to_string() } else { format!("%{b:02X}") }).collect()
}
fn is_login_page(t: &str) -> bool { t.contains("txt_Password") && t.contains("LoginSubmit") }

pub struct Router {
    host: String,
    user: String,
    password: String,
    cookie: String,
    agent: ureq::Agent,
}

impl Router {
    pub fn login(host: &str, user: &str, password: &str) -> Res<Router> {
        let agent = ureq::AgentBuilder::new().timeout_connect(Duration::from_secs(4)).timeout(Duration::from_secs(10)).build();
        let mut r = Router { host: clean_host(host)?, user: user.into(), password: password.into(), cookie: NO_SESSION.into(), agent };
        r.sign_in()?;
        Ok(r)
    }

    fn request(&mut self, path: &str, form: Option<&[(&str, &str)]>, post: bool) -> Res<String> {
        let url = format!("http://{}/{}", self.host, path);
        let req = if post || form.is_some() { self.agent.post(&url) } else { self.agent.get(&url) }
            .set("Cookie", &format!("Cookie={}", self.cookie))
            .set("Referer", &format!("http://{}/index.asp", self.host));
        let sent = match form {
            Some(f) => {
                let body: Vec<String> = f.iter().map(|(k, v)| format!("{}={}", encode(k), encode(v))).collect();
                req.set("Content-Type", "application/x-www-form-urlencoded").send_string(&body.join("&"))
            }
            None if post => req.send_string(""),
            None => req.call(),
        };
        let resp = match sent {
            Ok(r) => r,
            Err(ureq::Error::Status(c, _)) => return Err(Error::Http(c)),
            Err(_) => return Err(Error::Unreachable),
        };
        for c in resp.all("Set-Cookie") {
            if let Some(v) = c.split_once("Cookie=").map(|x| x.1) {
                self.cookie = v.split(';').next().unwrap_or("").to_string();
            }
        }
        let t = resp.into_string().map_err(|_| Error::Unreachable)?;
        Ok(t.trim_start_matches('\u{FEFF}').to_string())
    }

    fn sign_in(&mut self) -> Res<()> {
        let tok = self.request("asp/GetRandCount.asp", None, true)?;
        self.cookie = NO_SESSION.into();
        let (user, pass) = (self.user.clone(), base64::engine::general_purpose::STANDARD.encode(&self.password));
        self.request("login.cgi", Some(&[("UserName", &user), ("PassWord", &pass), ("Language", "english"), ("x.X_HW_Token", tok.trim())]), true)?;
        if !self.cookie.contains("sid=") || is_login_page(&self.request("index.asp", None, false)?) {
            return Err(Error::LoginRefused);
        }
        Ok(())
    }

    /// Opens a page. If the session has ended, signs in again once.
    fn page(&mut self, path: &str, post: bool) -> Res<String> {
        for attempt in 0..2 {
            match self.request(path, None, post) {
                Ok(t) if !(is_login_page(&t) || post && t.contains("window.location") && t.contains("login.asp")) => return Ok(t),
                Ok(_) | Err(Error::Http(401 | 403)) => {}
                Err(e) => return Err(e),
            }
            if attempt == 0 { self.sign_in()? }
        }
        Err(Error::SignedOut)
    }

    /// Frees the router's admin session so that its site opens elsewhere.
    pub fn logout(&mut self) {
        let Ok(p) = self.request("CustomApp/mainpage.asp", None, false) else { return };
        if let Some(t) = token(&p) {
            let _ = self.request("logout.cgi?RequestFile=html/logout.html", Some(&[("x.X_HW_Token", &t)]), true);
        }
        self.cookie = NO_SESSION.into();
    }

    pub fn devices(&mut self) -> Res<Vec<Device>> {
        let t = self.page("html/bbsp/common/GetLanUserDevInfo.asp", true)?;
        let mut seen = HashSet::new(); // the page lists everything twice
        Ok(calls("USERDevice", &t).iter().filter(|a| at(a, 0).starts_with("InternetGatewayDevice") && seen.insert(at(a, 0).to_string())).map(|a| Device {
            ip: at(a, 1).into(), mac: at(a, 2).to_lowercase(), port: at(a, 3).into(), wifi: at(a, 7).eq_ignore_ascii_case("wifi"),
            online: at(a, 6).eq_ignore_ascii_case("online"), connected_time: at(a, 8).into(), host_name: at(a, 9).into(),
            alias: at(a, 13).into(), lease: num(at(a, 15), 0), domain: at(a, 0).into(),
            user_type: if at(a, 14).is_empty() { "0".into() } else { at(a, 14).into() },
        }).collect())
    }

    pub fn optic(&mut self) -> Res<Optic> {
        let t = self.page("html/amp/opticinfo/opticinfo.asp", false)?;
        Ok(calls("stOpticInfo", &t).first().map(|a| Optic { status: at(a, 1).into(), tx: at(a, 2).into(), rx: at(a, 3).into(), voltage: at(a, 4).into(), temperature: at(a, 5).into() }).unwrap_or_default())
    }

    pub fn wan(&mut self) -> Res<Wan> {
        let t = self.page("html/bbsp/common/getwanlist.asp", true)?;
        let all: Vec<_> = calls("WanPPP", &t).into_iter().filter(|a| at(a, 0).contains("WANPPPConnection") || at(a, 0).contains("WANIPConnection")).collect();
        let Some(a) = all.iter().find(|a| at(a, 7).to_uppercase().contains("INTERNET")).or(all.first()) else { return Ok(Wan::default()) };
        let status = if at(a, 11).is_empty() { at(a, 4) } else { at(a, 11) };
        Ok(Wan { name: at(a, 7).into(), connected: status == "Connected", ip: at(a, 13).into(), gateway: at(a, 14).into(), uptime: num(at(a, 39), 0) })
    }

    pub fn info(&mut self) -> Res<Info> {
        let t = self.page("html/ssmp/deviceinfo/deviceinfo.asp", false)?;
        Ok(calls("stDeviceInfo", &t).first().map(|a| Info { model: at(a, 4).into(), serial: at(a, 1).into(), hardware: at(a, 2).into(), software: at(a, 3).into() }).unwrap_or_default())
    }

    /// Wi-Fi networks and the settings of both radios (they share one page).
    pub fn wifi(&mut self) -> Res<(Vec<Wlan>, Vec<Radio>)> {
        let t = self.page("html/amp/wlanbasic/WlanBasic.asp?2G", false)?;
        let keys: HashMap<String, String> = calls("stPreSharedKey", &t).iter().map(|a| (at(a, 0).replace(".PreSharedKey.1", ""), a.get(1).cloned().unwrap_or_default())).collect();
        let modes: HashMap<String, String> = calls("stWlanWifi", &t).iter().map(|a| (at(a, 0).to_string(), at(a, 4).to_string())).collect();
        let mut seen = HashSet::new();
        let nets = calls("stWlan", &t).iter().filter(|a| at(a, 0).contains("WLANConfiguration") && seen.insert(at(a, 0).to_string())).map(|a| {
            let n = last_number(at(a, 0));
            Wlan { instance: n, enabled: at(a, 2) == "1", ssid: a.get(3).cloned().unwrap_or_default(), advertised: at(a, 4) == "1", max_clients: num(at(a, 5), 32),
                security: at(a, 7).into(), password: keys.get(at(a, 0)).cloned().unwrap_or_default(),
                band: if at(a, 23).ends_with(".2") { "5 GHz" } else { "2.4 GHz" }, primary: n == 1 || n == 5,
                domain: at(a, 0).into(), wmm: at(a, 6) == "1",
                standard: modes.get(at(a, 0)).cloned().unwrap_or_else(|| if at(a, 23).ends_with(".2") { "11ac".into() } else { "11bgn".into() }) }
        }).collect();
        let mut seen = HashSet::new();
        let mut radios: Vec<Radio> = calls("stWlanWifi", &t).iter().filter(|a| at(a, 0).contains("WLANConfiguration") && seen.insert(at(a, 0).to_string())).map(|a| Radio {
            domain: at(a, 0).into(), band: if last_number(at(a, 0)) >= 5 { "5 GHz" } else { "2.4 GHz" }, mode: at(a, 4).into(),
            channel: if at(a, 8) == "1" { 0 } else { num(at(a, 5), 0) }, power: num(at(a, 6), 100), width: num(at(a, 9), 1),
        }).collect();
        radios.sort_by_key(|r| r.band != "2.4 GHz");
        Ok((nets, radios))
    }

    fn filter(&mut self, wifi: bool) -> Res<Filter> {
        let p = self.page(filter_page(wifi), false)?;
        let list = self.page(if wifi { "html/bbsp/userdevinfo/getwlanmacfilterinfo.asp" } else { "html/bbsp/userdevinfo/getmacfilterinfo.asp" }, true)?;
        let entries = calls(if wifi { "stWlanMacFilter" } else { "stMacFilter" }, &list).iter().filter(|a| at(a, 0).starts_with("Internet")).map(|a| Entry {
            domain: at(a, 0).into(), mac: at(a, if wifi { 2 } else { 1 }).to_lowercase(), net: if wifi { at(a, 1).into() } else { "LAN".into() },
        }).collect();
        Ok(Filter { on: variable("enableFilter", &p).as_deref() == Some("1"), allow_list: variable("Mode", &p).is_some_and(|m| m != "0"), entries })
    }

    /// Blocked devices, one entry per device. Empty when the filter is off or in allow-list mode.
    pub fn blocked(&mut self) -> Res<Vec<Blocked>> {
        let mut out: Vec<Blocked> = vec![];
        for wifi in [true, false] {
            let f = self.filter(wifi)?;
            if !f.on || f.allow_list { continue }
            for e in f.entries {
                match out.iter_mut().find(|b| b.mac == e.mac && b.wifi == wifi) {
                    Some(b) => b.networks.push(e.net),
                    None => out.push(Blocked { mac: e.mac, wifi, networks: vec![e.net] }),
                }
            }
        }
        Ok(out)
    }

    // ---- Changes ------------------------------------------------------------

    /// Sends one change with a fresh one-time token from `token_page`.
    fn submit(&mut self, action: &str, params: &[(&str, &str)], token_page: &str) -> Res<()> {
        for attempt in 0..2 {
            let tok = token(&self.page(token_page, false)?).ok_or(Error::NoToken)?;
            let form: Vec<(&str, &str)> = params.iter().copied().chain([("x.X_HW_Token", tok.as_str())]).collect();
            match self.request(action, Some(&form), true) {
                Ok(t) if !is_login_page(&t) => return Ok(()),
                Ok(_) | Err(Error::Http(401 | 403)) => {}
                Err(e) => return Err(e),
            }
            if attempt == 0 { self.sign_in()? }
        }
        Err(Error::SignedOut)
    }

    /// The router may need a moment to show a change, so look a few times before calling it lost.
    fn confirm(&mut self, mut done: impl FnMut(&mut Self) -> Res<bool>) -> Res<()> {
        for wait in [0, 700, 1500] {
            std::thread::sleep(Duration::from_millis(wait));
            if done(self)? { return Ok(()) }
        }
        Err(Error::NotSaved)
    }

    /// Names a device on the router itself. An empty name removes it.
    pub fn rename(&mut self, mac: &str, name: &str) -> Res<()> {
        let name: String = name.trim().chars().filter(|c| !c.is_control()).take(31).collect();
        // The router may renumber its list, so find the device again by its address.
        let d = self.devices()?.into_iter().find(|d| d.mac == mac).ok_or(Error::Gone)?;
        let p = "html/bbsp/userdevinfo/userdetdevinfo.asp";
        self.submit(&format!("set.cgi?x={}&RequestFile={p}", d.domain), &[("x.UserDevAlias", &name), ("x.UserSpecifiedDeviceType", &d.user_type)], p)?;
        self.confirm(|r| Ok(r.devices()?.iter().any(|d| d.mac == mac && d.alias.trim_matches('-') == name.trim_matches('-'))))
    }

    /// Keeps a device off the network. `own` holds this computer's IP and MAC addresses.
    pub fn block(&mut self, mac: &str, name: &str, own: &[String]) -> Res<()> {
        let d = self.devices()?.into_iter().find(|d| d.mac == mac).ok_or(Error::Gone)?;
        if own.iter().any(|o| *o == d.ip || *o == d.mac) { return Err(Error::OwnDevice) }
        let f = self.filter(d.wifi)?;
        if f.allow_list { return Err(Error::AllowList) }
        if !f.on && f.entries.iter().any(|e| e.mac != mac) { return Err(Error::OldEntries) }
        let p = filter_page(d.wifi);
        let name: String = name.chars().filter(|c| !c.is_control()).take(31).collect();
        let mut wanted = vec!["LAN".to_string()];
        if d.wifi {
            // The router blocks per network, so cover them all or the device moves to another one.
            let mut nets: Vec<String> = self.wifi()?.0.iter().map(|w| format!("SSID-{}", w.instance)).collect();
            if let Some(n) = d.port.strip_prefix("SSID") { if !nets.iter().any(|x| x[5..] == *n) { nets.push(format!("SSID-{n}")) } }
            for n in nets.iter().filter(|n| !f.entries.iter().any(|e| e.mac == mac && e.net == **n)) {
                self.submit(&format!("add.cgi?x=InternetGatewayDevice.X_HW_Security.WLANMacFilter&RequestFile={p}"),
                    &[("x.SourceMACAddress", mac), ("x.SSIDName", n), ("x.DeviceName", &name), ("x.Enable", "1")], p)?;
            }
            wanted = nets;
        } else if !f.entries.iter().any(|e| e.mac == mac) {
            self.submit(&format!("add.cgi?x=InternetGatewayDevice.X_HW_Security.MacFilter&RequestFile={p}"), &[("x.SourceMACAddress", mac), ("x.DeviceAlias", &name)], p)?;
        }
        if !f.on { self.switch_filter(d.wifi, true)? }
        self.confirm(|r| { let f = r.filter(d.wifi)?; Ok(f.on && wanted.iter().all(|n| f.entries.iter().any(|e| e.mac == mac && e.net == *n))) })
    }

    /// Always a block-list (policy 0); allow-list mode is never turned on.
    fn switch_filter(&mut self, wifi: bool, on: bool) -> Res<()> {
        let p = filter_page(wifi);
        let (policy, right) = if wifi { ("x.WlanMacFilterPolicy", "x.WlanMacFilterRight") } else { ("x.MacFilterPolicy", "x.MacFilterRight") };
        self.submit(&format!("set.cgi?x=InternetGatewayDevice.X_HW_Security&RequestFile={p}"), &[(policy, "0"), (right, if on { "1" } else { "0" })], p)
    }

    /// Removes every entry of a device; turns the filter off when nothing is left in it.
    pub fn unblock(&mut self, mac: &str, wifi: bool) -> Res<()> {
        let p = filter_page(wifi);
        let f = self.filter(wifi)?;
        if f.allow_list { return Err(Error::AllowList) }
        for e in f.entries.iter().filter(|e| e.mac == mac) {
            self.submit(&format!("del.cgi?RequestFile={p}"), &[(&e.domain, "")], p)?;
        }
        self.confirm(|r| Ok(!r.filter(wifi)?.entries.iter().any(|e| e.mac == mac)))?;
        let rest = self.filter(wifi)?;
        if rest.entries.is_empty() && rest.on { self.switch_filter(wifi, false)? }
        Ok(())
    }

    /// Refuses to switch off the network that is this computer's only way to the router.
    fn keep_own_network(&mut self, instance: u32, own: &[String]) -> Res<()> {
        let port = format!("SSID{instance}");
        let mine: Vec<Device> = self.devices()?.into_iter().filter(|d| d.online && own.iter().any(|o| *o == d.ip || *o == d.mac)).collect();
        if !mine.is_empty() && mine.iter().all(|d| d.port == port) { Err(Error::OwnNetwork) } else { Ok(()) }
    }

    /// Saves a network. `old_ssid` must still be its name, so a renumbered list cannot hit another network.
    pub fn save_wlan(&mut self, instance: u32, old_ssid: &str, new: &WlanChange, own: &[String]) -> Res<()> {
        check_wifi(&new.ssid, &new.password)?;
        let w = self.wifi()?.0.into_iter().find(|w| w.instance == instance && w.ssid == old_ssid).ok_or(Error::Gone)?;
        if w.enabled && !new.enabled { self.keep_own_network(instance, own)? }
        self.write_wlan(&w, new)
    }

    fn write_wlan(&mut self, w: &Wlan, new: &WlanChange) -> Res<()> {
        let (d, n, max) = (&w.domain, w.instance.to_string(), new.max_clients.clamp(1, 32).to_string());
        let bit = |b: bool| if b { "1" } else { "0" };
        let (en, adv) = (bit(new.enabled), bit(new.advertised));
        self.submit(&format!("set.cgi?w=InternetGatewayDevice.X_HW_DEBUG.AMP.WifiCoverSetWlanBasic&y={d}&k={d}.PreSharedKey.1&RequestFile=html/amp/wlanbasic/WlanBasic.asp"), &[
            ("y.Enable", en), ("y.SSIDAdvertisementEnabled", adv), ("y.SSID", &new.ssid), ("y.X_HW_AssociateNum", &max),
            ("y.BeaconType", "11i"), ("y.IEEE11iAuthenticationMode", "PSKAuthentication"), ("y.IEEE11iEncryptionModes", "AESEncryption"),
            ("k.PreSharedKey", &new.password),
            ("w.SsidInst", &n), ("w.SSID", &new.ssid), ("w.Enable", en), ("w.Standard", &w.standard),
            ("w.BasicAuthenticationMode", "None"), ("w.BasicEncryptionModes", "AESEncryption"),
            ("w.WPAAuthenticationMode", "EAPAuthentication"), ("w.WPAEncryptionModes", "AESEncryption"),
            ("w.IEEE11iAuthenticationMode", "PSKAuthentication"), ("w.IEEE11iEncryptionModes", "AESEncryption"),
            ("w.MixAuthenticationMode", "EAPAuthentication"), ("w.MixEncryptionModes", "AESEncryption"),
            ("w.SSIDAdvertisementEnabled", adv), ("w.WMMEnable", bit(w.wmm)), ("w.MaxAssociateNum", &max), ("w.BeaconType", "11i"),
            ("w.WEPEncryptionLevel", "104-bit"), ("w.WEPKeyIndex", "1"), ("w.Key", &new.password),
        ], WLAN_PAGE)?;
        self.confirm(|r| Ok(r.wifi()?.0.iter().any(|x| x.instance == w.instance && x.ssid == new.ssid && x.enabled == new.enabled && x.advertised == new.advertised
            && x.max_clients == new.max_clients.clamp(1, 32) && (x.password == new.password || x.password.trim_matches('*').is_empty()))))
    }

    /// Adds a guest network: first switched off, then given its password and switched on.
    pub fn create_guest(&mut self, ssid: &str, password: &str, max: u32, five: bool) -> Res<()> {
        check_wifi(ssid, password)?;
        let before: HashSet<String> = self.wifi()?.0.into_iter().map(|w| w.domain).collect();
        let radio = format!("InternetGatewayDevice.LANDevice.1.WiFi.Radio.{}", if five { 2 } else { 1 });
        let max_text = max.clamp(1, 32).to_string();
        self.submit("add.cgi?y=InternetGatewayDevice.LANDevice.1.WLANConfiguration&RequestFile=html/amp/wlanbasic/WlanBasic.asp",
            &[("y.Enable", "0"), ("y.SSIDAdvertisementEnabled", "1"), ("y.WMMEnable", "1"), ("y.SSID", ssid), ("y.X_HW_AssociateNum", &max_text), ("y.LowerLayers", &radio)], WLAN_PAGE)?;
        let mut made = None;
        let _ = self.confirm(|r| { made = r.wifi()?.0.into_iter().find(|w| !before.contains(&w.domain)); Ok(made.is_some()) });
        let made = made.ok_or(Error::NoRoom)?;
        let new = WlanChange { ssid: ssid.into(), password: password.into(), enabled: true, advertised: true, max_clients: max };
        self.write_wlan(&made, &new)
    }

    /// Deletes an extra network. The two main ones are never deleted.
    pub fn delete_wlan(&mut self, instance: u32, ssid: &str, own: &[String]) -> Res<()> {
        let w = self.wifi()?.0.into_iter().find(|w| w.instance == instance && w.ssid == ssid).ok_or(Error::Gone)?;
        if w.primary { return Err(Error::Invalid) }
        self.keep_own_network(instance, own)?;
        self.submit("set.cgi?y=InternetGatewayDevice.X_HW_DEBUG.AMP.ParallelDelSsid&RequestFile=html/amp/wlanbasic/WlanBasic.asp", &[("y.DeleteInstArray", &instance.to_string())], WLAN_PAGE)?;
        if self.wifi()?.0.iter().any(|x| x.domain == w.domain) {
            // The first request may only be slow, so the check below decides, not this answer.
            let _ = self.submit("del.cgi?RequestFile=html/amp/wlanbasic/WlanBasic.asp", &[(&w.domain, "")], WLAN_PAGE);
        }
        self.confirm(|r| Ok(!r.wifi()?.0.iter().any(|x| x.domain == w.domain)))
    }

    pub fn save_radio(&mut self, five: bool, mode: &str, channel: u32, power: u32, width: u32) -> Res<()> {
        let ok = if five { [0, 36, 40, 44, 48, 149, 153, 157, 161, 165].contains(&channel) && (1..=3).contains(&width) } else { channel <= 13 && width <= 2 };
        let band = if five { "5 GHz" } else { "2.4 GHz" };
        let now = self.wifi()?.1.into_iter().find(|r| r.band == band).ok_or(Error::Gone)?;
        // A value already on the router is fine even if it is not in the list above.
        if !(ok || channel == now.channel && width == now.width) || !(1..=100).contains(&power) || !mode.chars().all(|c| c.is_ascii_alphanumeric()) || mode.is_empty() { return Err(Error::Invalid) }
        let page = format!("html/amp/wlanadv/WlanAdvance.asp?{}", if five { "5G" } else { "2G" });
        self.submit(&format!("set.cgi?y={}&RequestFile=html/amp/wlanadv/WlanAdvance.asp", now.domain), &[
            ("y.Channel", &channel.to_string()), ("y.AutoChannelEnable", if channel == 0 { "1" } else { "0" }),
            ("y.X_HW_HT20", &width.to_string()), ("y.TransmitPower", &power.to_string()), ("y.X_HW_Standard", mode),
        ], &page)?;
        self.confirm(|r| Ok(r.wifi()?.1.iter().any(|x| x.band == band && x.channel == channel && x.width == width && x.power == power)))
    }
}

const WLAN_PAGE: &str = "html/amp/wlanbasic/WlanBasic.asp?2G";
struct Entry { domain: String, mac: String, net: String }
struct Filter { on: bool, allow_list: bool, entries: Vec<Entry> }
/// What a network should look like after saving.
pub struct WlanChange { pub ssid: String, pub password: String, pub enabled: bool, pub advertised: bool, pub max_clients: u32 }

fn filter_page(wifi: bool) -> &'static str { if wifi { "html/bbsp/wlanmacfilter/wlanmacfilter.asp" } else { "html/bbsp/macfilter/macfilter.asp" } }

/// Wi-Fi's own limits: a name of 1-32 bytes, a password of 8-63 plain characters.
fn check_wifi(ssid: &str, password: &str) -> Res<()> {
    let ok = (1..=32).contains(&ssid.len()) && !ssid.trim().is_empty() && !ssid.chars().any(char::is_control)
        && (8..=63).contains(&password.len()) && password.bytes().all(|b| (32..127).contains(&b));
    if ok { Ok(()) } else { Err(Error::Invalid) }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn accepts_only_home_addresses() {
        assert_eq!(clean_host(" http://192.168.100.1/ ").unwrap(), "192.168.100.1");
        assert_eq!(clean_host("127.0.0.1:8099").unwrap(), "127.0.0.1:8099");
        for bad in ["8.8.8.8", "example.com", "192.168.1.1/x", "", "192.168.1.1:x"] { assert_eq!(clean_host(bad), Err(Error::BadAddress), "{bad}") }
    }
    #[test]
    fn encodes_forms() { assert_eq!(encode("a+b=c &é"), "a%2Bb%3Dc%20%26%C3%A9") }
}
