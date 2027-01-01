//! Runs the client against a small pretend router.
use my_router::router::{Error, Router};
use std::{io::{Read, Write}, net::TcpListener, sync::{atomic::{AtomicU32, Ordering::SeqCst}, Arc}};

#[derive(Default)]
struct State { session: AtomicU32, logins: AtomicU32, logouts: AtomicU32, writes: AtomicU32 }

fn wlan(n: u32, name: &str, radio: u32) -> String {
    let mut a = vec![String::new(); 24];
    for (i, v) in [(0, format!("InternetGatewayDevice.LANDevice.1.WLANConfiguration.{n}")), (2, "1".into()), (3, name.into()), (4, "1".into()), (5, "32".into()), (7, "11i".into()), (23, format!("InternetGatewayDevice.LANDevice.1.WiFi.Radio.{radio}"))] { a[i] = v }
    format!("new stWlan({})", a.iter().map(|x| format!("\"{x}\"")).collect::<Vec<_>>().join(","))
}

fn start() -> (String, Arc<State>) {
    let l = TcpListener::bind("127.0.0.1:0").unwrap();
    let host = l.local_addr().unwrap().to_string();
    let st = Arc::new(State::default());
    let s2 = st.clone();
    std::thread::spawn(move || for c in l.incoming() {
        let mut c = c.unwrap();
        let (mut buf, mut b) = (vec![], [0u8; 4096]);
        let (head, body) = loop {
            let n = c.read(&mut b).unwrap_or(0);
            buf.extend(&b[..n]);
            let t = String::from_utf8_lossy(&buf).to_string();
            if let Some((h, d)) = t.split_once("\r\n\r\n") {
                let len = h.lines().find_map(|l| l.to_lowercase().strip_prefix("content-length:").map(|v| v.trim().parse::<usize>().unwrap())).unwrap_or(0);
                if d.len() >= len { break (h.to_string(), d.to_string()) }
            }
            if n == 0 { break (t, String::new()) }
        };
        let path = head.split(' ').nth(1).unwrap_or("").to_string();
        let sid = s2.session.load(SeqCst);
        let signed_in = sid > 0 && head.contains(&format!("sid={sid}x"));
        let mut cookie = String::new();
        let text = if path.contains("GetRandCount") { "\u{FEFF}tok1".to_string() }
        else if path == "/login.cgi" {
            s2.logins.fetch_add(1, SeqCst);
            // base64 of "pa+ss", then percent-encoded
            if body.contains("UserName=root") && body.contains("PassWord=cGErc3M%3D") && body.contains("x.X_HW_Token=tok1") {
                let n = s2.logins.load(SeqCst); s2.session.store(n, SeqCst);
                cookie = format!("Set-Cookie: Cookie=sid={n}x:Language:english:id=1;path=/;HttpOnly\r\n");
            }
            "<script>window.location='index.asp'</script>".into()
        }
        else if !signed_in { "<input id='txt_Password'><script>function LoginSubmit(){}</script>".into() }
        else if path.contains("logout.cgi") { s2.logouts.fetch_add(1, SeqCst); s2.session.store(0, SeqCst); String::new() }
        else if path.contains("set.cgi") || path.contains("add.cgi") || path.contains("del.cgi") { s2.writes.fetch_add(1, SeqCst); String::new() }
        else if path.contains("GetLanUserDevInfo") {
            let d = r#"new USERDevice("InternetGatewayDevice.1","192.168.100.5","AA:BB:CC:00:00:01","SSID5","","","Online","WIFI","1:18","iPhone","","","","Ali\x27s","0","80000")"#;
            format!("{d},{d},new USERDevice(\"InternetGatewayDevice.2\",\"192.168.100.6\",\"AA:BB:CC:00:00:02\",\"LAN1\",\"\",\"\",\"Offline\",\"ETH\",\"--\",\"PC\",\"\",\"\",\"\",\"\",\"0\",\"0\"),null")
        }
        else if path.contains("opticinfo") { r#"new stOpticInfo("d","ok"," 2.31"," -24.94","3300","44","12")"#.into() }
        else if path.contains("getwanlist") {
            let mut a = vec!["".to_string(); 40];
            a[0] = "InternetGatewayDevice.WANDevice.1.WANPPPConnection.1".into(); a[7] = "1_INTERNET_R_VID_10".into(); a[11] = "Connected".into(); a[13] = "10.0.0.2".into(); a[14] = "10.0.0.1".into(); a[39] = "46500".into();
            format!("new WanPPP({})", a.iter().map(|x| format!("\"{x}\"")).collect::<Vec<_>>().join(","))
        }
        else if path.contains("deviceinfo") { r#"new stDeviceInfo("d","SN1","HW1","V5R1","EG8145V5")"#.into() }
        else if path.contains("WlanBasic") {
            format!("{},{},{},new stPreSharedKey(\"InternetGatewayDevice.LANDevice.1.WLANConfiguration.1.PreSharedKey.1\",\"uy\\x26parol\"),new stWlanWifi(\"InternetGatewayDevice.LANDevice.1.WLANConfiguration.5\",\"\",\"\",\"\",\"11ac\",\"149\",\"100\",\"\",\"0\",\"3\"),new stWlanWifi(\"InternetGatewayDevice.LANDevice.1.WLANConfiguration.1\",\"\",\"\",\"\",\"11bgn\",\"6\",\"80\",\"\",\"1\",\"0\")", wlan(1, "Uy", 1), wlan(5, "Uy 5G", 2), wlan(2, "Mehmon", 1))
        }
        else if path.contains("getwlanmacfilterinfo") { r#"new stWlanMacFilter("InternetGatewayDevice.a","SSID-1","AA:BB:CC:00:00:09"),new stWlanMacFilter("InternetGatewayDevice.b","SSID-5","AA:BB:CC:00:00:09"),null"#.into() }
        else if path.contains("wlanmacfilter.asp") { "var enableFilter = '1'; var Mode = '0';".into() }
        else if path.contains("macfilter.asp") { "var enableFilter = '0'; var Mode = '0';".into() }
        else if path.contains("mainpage") { "<input id=\"hwonttoken\" value=\"t2\">".into() }
        else { "<html>index</html>".into() };
        let _ = write!(c, "HTTP/1.1 200 OK\r\n{cookie}Content-Length: {}\r\nConnection: close\r\n\r\n{text}", text.len());
    });
    (host, st)
}

#[test]
fn reads_everything() {
    let (host, st) = start();
    let mut r = Router::login(&host, "root", "pa+ss").unwrap();
    let d = r.devices().unwrap();
    assert_eq!(d.len(), 2);
    assert_eq!((d[0].mac.as_str(), d[0].alias.as_str(), d[0].wifi, d[0].online), ("aa:bb:cc:00:00:01", "Ali's", true, true));
    assert!(!d[1].wifi && !d[1].online);
    let o = r.optic().unwrap();
    assert_eq!((o.rx.as_str(), o.temperature.as_str()), ("-24.94", "44"));
    let w = r.wan().unwrap();
    assert!(w.connected && w.uptime == 46500 && w.ip == "10.0.0.2");
    assert_eq!(r.info().unwrap().model, "EG8145V5");
    let (n, radios) = r.wifi().unwrap();
    assert_eq!(n.iter().map(|x| (x.ssid.as_str(), x.band, x.primary)).collect::<Vec<_>>(), [("Uy", "2.4 GHz", true), ("Uy 5G", "5 GHz", true), ("Mehmon", "2.4 GHz", false)]);
    assert_eq!(n[0].password, "uy&parol");
    assert_eq!(radios.iter().map(|x| (x.band, x.channel)).collect::<Vec<_>>(), [("2.4 GHz", 0), ("5 GHz", 149)]);
    let b = r.blocked().unwrap();
    assert!(b.len() == 1 && b[0].networks == ["SSID-1", "SSID-5"]);
    r.logout();
    assert_eq!((st.logins.load(SeqCst), st.logouts.load(SeqCst), st.writes.load(SeqCst)), (1, 1, 0));
}

#[test]
fn signs_in_again_when_the_session_ends() {
    let (host, st) = start();
    let mut r = Router::login(&host, "root", "pa+ss").unwrap();
    st.session.store(0, SeqCst);
    assert_eq!(r.devices().unwrap().len(), 2);
    assert_eq!(st.logins.load(SeqCst), 2);
}

#[test]
fn wrong_password_is_tried_once() {
    let (host, st) = start();
    assert_eq!(Router::login(&host, "root", "wrong").err(), Some(Error::LoginRefused));
    assert_eq!(st.logins.load(SeqCst), 1);
    assert_eq!(Router::login("127.0.0.1:1", "root", "x").err(), Some(Error::Unreachable));
}
