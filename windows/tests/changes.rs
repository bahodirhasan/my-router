//! Every change, against a pretend router that remembers what it was told.
use my_router::router::{Error, Router, WlanChange};
use std::{collections::BTreeMap, io::{Read, Write}, net::TcpListener, sync::{Arc, Mutex}};

type Form = BTreeMap<String, String>;
const LAN: &str = "InternetGatewayDevice.LANDevice.1.WLANConfiguration.";

#[derive(Default)]
struct State { on: [bool; 2], mode: [&'static str; 2], entries: [Vec<(String, String, String)>; 2], alias: BTreeMap<String, String>, wlans: BTreeMap<u32, Form>, radio: BTreeMap<u32, Form>, next: u32, full: bool, deaf: bool, forgets_key: bool, one_network_only: bool, tokens: u32, log: Vec<(String, Form)> }

fn decode(s: &str) -> String {
    let (b, mut i, mut o) = (s.as_bytes(), 0, vec![]);
    while i < b.len() { if b[i] == b'%' { o.push(u8::from_str_radix(&s[i + 1..i + 3], 16).unwrap()); i += 3 } else { o.push(b[i]); i += 1 } }
    String::from_utf8(o).unwrap()
}
fn call(n: &str, a: &[String]) -> String { format!("new {n}({})", a.iter().map(|x| format!("\"{}\"", x.replace('"', "\\x22"))).collect::<Vec<_>>().join(",")) }
fn row(len: usize, v: &[(usize, String)]) -> Vec<String> { let mut a = vec![String::new(); len]; for (i, x) in v { a[*i] = x.clone() } a }
fn form(v: &[(&str, &str)]) -> Form { v.iter().map(|(a, b)| (a.to_string(), b.to_string())).collect() }

fn answer(st: &mut State, path: &str, body: &str) -> String {
    let f: Form = body.split('&').filter(|x| !x.is_empty()).map(|x| { let (k, v) = x.split_once('=').unwrap(); (decode(k), decode(v)) }).collect();
    if path.contains("set.cgi") || path.contains("add.cgi") || path.contains("del.cgi") {
        assert_eq!(f.get("x.X_HW_Token"), Some(&format!("t{}", st.tokens)), "each change needs the newest token");
        st.log.push((path.into(), f.clone()));
        if st.deaf { return String::new() }
        let side = if path.contains("RequestFile=html/bbsp/wlanmacfilter") { 0 } else { 1 };
        if path.contains("add.cgi?x=InternetGatewayDevice.X_HW_Security") {
            st.next += 1;
            let d = format!("InternetGatewayDevice.F.{}", st.next);
            if !(st.one_network_only && f.get("x.SSIDName").is_some_and(|n| n != "SSID-1")) { st.entries[side].push((d, f.get("x.SSIDName").cloned().unwrap_or_default(), f["x.SourceMACAddress"].clone())); }
        } else if path.contains("set.cgi?x=InternetGatewayDevice.X_HW_Security") {
            let n = if side == 0 { "Wlan" } else { "" };
            assert_eq!(f[&format!("x.{n}MacFilterPolicy")], "0");
            st.on[side] = f[&format!("x.{n}MacFilterRight")] == "1";
        } else if path.contains("userdetdevinfo") {
            let d = path.split("x=").nth(1).unwrap().split('&').next().unwrap().to_string();
            st.alias.insert(d, f["x.UserDevAlias"].clone());
        } else if path.contains("add.cgi?y=") {
            if !st.full { st.wlans.insert(2, form(&[("en", &f["y.Enable"]), ("ssid", &f["y.SSID"]), ("adv", "1"), ("key", ""), ("radio", &f["y.LowerLayers"])])); }
        } else if path.contains("ParallelDelSsid") {
        } else if path.contains("del.cgi") {
            let d = f.keys().find(|k| k.starts_with("Internet")).unwrap();
            for e in &mut st.entries { e.retain(|x| x.0 != *d) }
            if let Some(n) = d.strip_prefix(LAN) { st.wlans.remove(&n.parse().unwrap()); }
        } else if path.contains("WifiCoverSetWlanBasic") {
            let n: u32 = f["w.SsidInst"].parse().unwrap();
            assert!(path.contains(&format!("y={LAN}{n}&k={LAN}{n}.PreSharedKey.1")));
            let w = st.wlans.get_mut(&n).unwrap();
            w.extend(form(&[("ssid", &f["y.SSID"]), ("en", &f["y.Enable"]), ("adv", &f["y.SSIDAdvertisementEnabled"])]));
            if !st.forgets_key { w.insert("key".into(), f["k.PreSharedKey"].clone()); }
            w.insert("max".into(), f["y.X_HW_AssociateNum"].clone());
        } else if path.contains("WlanAdvance") {
            let n: u32 = path.split(LAN).nth(1).unwrap().split('&').next().unwrap().parse().unwrap();
            st.radio.insert(n, f);
        } else { panic!("unknown change {path}") }
        return String::new();
    }
    let page_token = |st: &mut State| { st.tokens += 1; format!("<input id=\"hwonttoken\" value=\"t{}\">", st.tokens) };
    if path.contains("GetLanUserDevInfo") {
        [("1", "192.168.100.5", "AA:BB:CC:00:00:01", "SSID5", "WIFI"), ("2", "192.168.100.6", "AA:BB:CC:00:00:02", "LAN1", "ETH")].iter().map(|(i, ip, mac, port, ty)| {
            let d = format!("InternetGatewayDevice.{i}");
            call("USERDevice", &row(16, &[(0, d.clone()), (1, ip.to_string()), (2, mac.to_string()), (3, port.to_string()), (6, "Online".into()), (7, ty.to_string()), (13, st.alias.get(&d).cloned().unwrap_or("--".into())), (14, "3".into())]))
        }).collect::<Vec<_>>().join(",")
    } else if path.contains("getwlanmacfilterinfo") { st.entries[0].iter().map(|e| call("stWlanMacFilter", &[e.0.clone(), e.1.clone(), e.2.clone()])).collect() }
    else if path.contains("getmacfilterinfo") { st.entries[1].iter().map(|e| call("stMacFilter", &[e.0.clone(), e.2.clone()])).collect() }
    else if path.contains("macfilter.asp") {
        let i = if path.contains("wlanmac") { 0 } else { 1 };
        let t = page_token(st);
        format!("var enableFilter = '{}'; var Mode = '{}';{t}", st.on[i] as u8, st.mode[i])
    } else if path.contains("WlanBasic.asp") {
        let mut t = page_token(st);
        for (n, w) in &st.wlans {
            t += &call("stWlan", &row(24, &[(0, format!("{LAN}{n}")), (2, w["en"].clone()), (3, w["ssid"].clone()), (4, w["adv"].clone()), (5, w.get("max").cloned().unwrap_or("32".into())), (6, "1".into()), (7, "11i".into()), (23, w["radio"].clone())]));
            t += &call("stPreSharedKey", &[format!("{LAN}{n}.PreSharedKey.1"), w["key"].clone()]);
        }
        for (n, r) in &st.radio { t += &call("stWlanWifi", &row(10, &[(0, format!("{LAN}{n}")), (4, r["y.X_HW_Standard"].clone()), (5, r["y.Channel"].clone()), (6, r["y.TransmitPower"].clone()), (8, r["y.AutoChannelEnable"].clone()), (9, r["y.X_HW_HT20"].clone())])) }
        t
    } else { page_token(st) }
}

fn start() -> (Router, Arc<Mutex<State>>) {
    let l = TcpListener::bind("127.0.0.1:0").unwrap();
    let host = l.local_addr().unwrap().to_string();
    let mut s = State { mode: ["0", "0"], ..Default::default() };
    for (n, name, r) in [(1, "Uy", "R.1"), (5, "Uy 5G", "R.2")] { s.wlans.insert(n, form(&[("en", "1"), ("ssid", name), ("adv", "1"), ("key", "eskiparol"), ("radio", r)])); }
    for n in [1, 5] { s.radio.insert(n, form(&[("y.X_HW_Standard", "11ac"), ("y.Channel", "0"), ("y.TransmitPower", "100"), ("y.AutoChannelEnable", "1"), ("y.X_HW_HT20", "1")])); }
    let st = Arc::new(Mutex::new(s));
    let shared = st.clone();
    std::thread::spawn(move || for c in l.incoming() {
        let mut c = c.unwrap();
        let (mut buf, mut b) = (vec![], [0u8; 8192]);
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
        let (mut extra, text) = (String::new(), if path.contains("GetRandCount") || path.contains("index.asp") || path.contains("login.cgi") { "tok".into() } else { answer(&mut shared.lock().unwrap(), &path, &body) });
        if path.contains("login.cgi") { extra = "Set-Cookie: Cookie=sid=1x:id=1;path=/\r\n".into() }
        let _ = write!(c, "HTTP/1.1 200 OK\r\n{extra}Content-Length: {}\r\nConnection: close\r\n\r\n{text}", text.len());
    });
    (Router::login(&host, "root", "x").unwrap(), st)
}
const PHONE: &str = "aa:bb:cc:00:00:01";
const PC: &str = "aa:bb:cc:00:00:02";
fn change(ssid: &str, password: &str) -> WlanChange { WlanChange { ssid: ssid.into(), password: password.into(), enabled: true, advertised: true, max_clients: 20 } }

#[test]
fn blocks_and_unblocks_wifi() {
    let (mut r, st) = start();
    r.block(PHONE, "Ali & Co", &[]).unwrap();
    { let s = st.lock().unwrap(); assert!(s.on[0] && !s.on[1]); assert_eq!(s.entries[0].iter().map(|e| e.1.as_str()).collect::<Vec<_>>(), ["SSID-1", "SSID-5"]); assert_eq!(s.log[0].1["x.DeviceName"], "Ali & Co"); }
    assert_eq!(r.blocked().unwrap().len(), 1);
    r.unblock(PHONE, true).unwrap();
    let s = st.lock().unwrap();
    assert!(!s.on[0] && s.entries[0].is_empty(), "the filter goes off with its last entry");
}

#[test]
fn unblocking_one_keeps_the_other() {
    let (mut r, st) = start();
    { let mut s = st.lock().unwrap(); s.on[0] = true; s.entries[0].push(("InternetGatewayDevice.F.99".into(), "SSID-1".into(), "AA:AA:AA:AA:AA:AA".into())); }
    r.block(PHONE, "", &[]).unwrap();
    r.unblock(PHONE, true).unwrap();
    let s = st.lock().unwrap();
    assert!(s.on[0] && s.entries[0].len() == 1);
}

#[test]
fn blocks_cable_devices_on_the_lan_filter() {
    let (mut r, st) = start();
    r.block(PC, "PC", &[]).unwrap();
    let s = st.lock().unwrap();
    assert!(s.on[1] && !s.on[0] && s.entries[1].len() == 1 && s.entries[0].is_empty());
}

#[test]
fn refuses_dangerous_blocks_without_sending_anything() {
    let (mut r, st) = start();
    assert_eq!(r.block(PHONE, "", &["192.168.100.5".into()]), Err(Error::OwnDevice));
    assert_eq!(r.block(PHONE, "", &[PHONE.into()]), Err(Error::OwnDevice));
    assert_eq!(r.block("00:00:00:00:00:00", "", &[]), Err(Error::Gone));
    st.lock().unwrap().mode[0] = "1";
    assert_eq!(r.block(PHONE, "", &[]), Err(Error::AllowList));
    assert_eq!(r.unblock(PHONE, true), Err(Error::AllowList));
    { let mut s = st.lock().unwrap(); s.mode[0] = "0"; s.entries[0].push(("InternetGatewayDevice.F.9".into(), "SSID-1".into(), "AA:AA:AA:AA:AA:AA".into())); }
    assert_eq!(r.block(PHONE, "", &[]), Err(Error::OldEntries));
    assert!(st.lock().unwrap().log.is_empty());
}

#[test]
fn renames_devices() {
    let (mut r, st) = start();
    r.rename(PHONE, " Ali telefoni ўз ").unwrap();
    assert_eq!(r.devices().unwrap()[0].alias, "Ali telefoni ўз");
    assert_eq!(st.lock().unwrap().log[0].1["x.UserSpecifiedDeviceType"], "3");
    r.rename(PHONE, "").unwrap();
}

#[test]
fn saves_wifi() {
    let (mut r, st) = start();
    r.save_wlan(1, "Uy", &change("Yangi uy", "p&+=% \"1"), &[]).unwrap();
    assert_eq!(r.wifi().unwrap().0[0].password, "p&+=% \"1");
    assert_eq!(st.lock().unwrap().wlans[&5]["ssid"], "Uy 5G");
    let n = st.lock().unwrap().log.len();
    assert_eq!(r.save_wlan(1, "Uy", &change("X", "12345678"), &[]), Err(Error::Gone));
    for (a, b) in [("", "12345678"), ("X", "1234567"), ("X", "parolў123"), ("123456789012345678901234567890123", "12345678")] { assert_eq!(r.save_wlan(1, "Yangi uy", &change(a, b), &[]), Err(Error::Invalid)) }
    assert_eq!(st.lock().unwrap().log.len(), n);
}

#[test]
fn makes_and_deletes_guest_networks() {
    let (mut r, st) = start();
    r.create_guest("Mehmonlar", "mehmon123", 5, true).unwrap();
    { let s = st.lock().unwrap(); assert_eq!((s.wlans[&2]["en"].as_str(), s.wlans[&2]["key"].as_str()), ("1", "mehmon123")); assert!(s.wlans[&2]["radio"].ends_with("Radio.2")); assert_eq!(s.log[0].1["y.Enable"], "0", "never on without a password"); }
    assert_eq!(r.delete_wlan(1, "Uy", &[]), Err(Error::Invalid));
    r.delete_wlan(2, "Mehmonlar", &[]).unwrap();
    st.lock().unwrap().full = true;
    assert_eq!(r.create_guest("Mehmonlar", "mehmon123", 5, false), Err(Error::NoRoom));
    assert_eq!(st.lock().unwrap().wlans.len(), 2);
}

#[test]
fn saves_radio() {
    let (mut r, st) = start();
    r.save_radio(true, "11ac", 149, 80, 3).unwrap();
    let w = r.wifi().unwrap().1;
    assert_eq!((w[1].channel, w[1].power, w[1].width, w[0].channel), (149, 80, 3, 0));
    let n = st.lock().unwrap().log.len();
    assert_eq!(r.save_radio(true, "11ac", 52, 80, 3), Err(Error::Invalid));
    assert_eq!(r.save_radio(false, "11bgn", 14, 80, 1), Err(Error::Invalid));
    assert_eq!(st.lock().unwrap().log.len(), n);
}

#[test]
fn notices_when_the_router_ignores_a_change() {
    let (mut r, st) = start();
    st.lock().unwrap().deaf = true;
    assert_eq!(r.rename(PHONE, "Ali"), Err(Error::NotSaved));
    assert_eq!(r.block(PHONE, "", &[]), Err(Error::NotSaved));
}

#[test]
fn notices_a_change_saved_only_in_part() {
    let (mut r, st) = start();
    { let mut s = st.lock().unwrap(); s.forgets_key = true; s.one_network_only = true; }
    assert_eq!(r.save_wlan(1, "Uy", &change("Uy", "yangiparol"), &[]), Err(Error::NotSaved));
    assert_eq!(r.block(PHONE, "", &[]), Err(Error::NotSaved), "still open on the second network");
}

#[test]
fn keeps_this_computers_only_way_in() {
    let (mut r, st) = start();
    let off = WlanChange { enabled: false, ..change("Uy 5G", "eskiparol") };
    assert_eq!(r.save_wlan(5, "Uy 5G", &off, &[PHONE.into()]), Err(Error::OwnNetwork));
    assert!(st.lock().unwrap().log.is_empty());
    r.save_wlan(5, "Uy 5G", &off, &[PHONE.into(), PC.into()]).unwrap(); // also joined by cable
}
