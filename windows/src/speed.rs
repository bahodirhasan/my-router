//! How fast the internet is: download, upload and delay, measured with the open LibreSpeed servers.
use serde::Serialize;
use serde_json::Value;
use std::{io::{Error, Read, Result}, sync::{atomic::{AtomicBool, AtomicU64, Ordering::Relaxed}, mpsc, Arc}, time::{Duration, Instant}};

pub const SERVERS: &str = "https://librespeed.org/backend-servers/servers.php";
/// One far server is often slower than the line itself, so several are used together.
const TOGETHER: usize = 8;
const LINES: usize = 4;
const PIECE: u64 = 20 * 1024 * 1024;

/// The start is left out, because connections need a moment to reach full speed. `most` keeps fast lines from using too much data.
#[derive(Clone, Copy)]
pub struct Limits { pub start: Duration, pub time: Duration, pub most: u64 }
impl Default for Limits { fn default() -> Self { Limits { start: Duration::from_secs(2), time: Duration::from_secs(9), most: 600_000_000 } } }

/// Megabits per second, milliseconds and bytes. `phase`: search, down, up or done.
#[derive(Serialize, Debug, Clone, Default)]
pub struct Speed { pub phase: &'static str, pub down: Option<f64>, pub up: Option<f64>, pub ping: Option<f64>, pub used: u64 }

#[derive(Debug, Clone, PartialEq)]
struct Server { down: String, up: String, ping: String }

fn servers(list: &Value, secure: bool) -> Vec<Server> {
    list.as_array().into_iter().flatten().filter_map(|s| {
        let base = s["server"].as_str()?;
        let base = if base.starts_with("//") { format!("https:{base}") } else { base.to_string() };
        if secure && !base.starts_with("https://") { return None }
        let at = |k: &str| Some(format!("{}/{}", base.trim_end_matches('/'), s[k].as_str()?.trim_start_matches('/')));
        Some(Server { down: at("dlURL")? + "?ckSize=100", up: at("ulURL")?, ping: at("pingURL")? })
    }).collect()
}

fn agent(secure: bool) -> Result<ureq::Agent> {
    let tls = native_tls::TlsConnector::new().map_err(Error::other)?;
    let t = Duration::from_secs(5);
    Ok(ureq::AgentBuilder::new().https_only(secure).tls_connector(Arc::new(tls)).timeout_connect(t).timeout_read(t).timeout_write(t).user_agent("My-Router-Windows").build())
}

/// The shortest of a few answers; the first one also opens the connection, so it does not count.
fn delay(url: &str, secure: bool) -> Result<f64> {
    let a = agent(secure)?;
    let mut best = f64::MAX;
    for i in 0..4 {
        let t = Instant::now();
        a.get(url).call().map_err(Error::other)?.into_reader().take(65536).read_to_end(&mut vec![])?;
        if i > 0 { best = best.min(t.elapsed().as_secs_f64() * 1000.0) }
    }
    Ok(best)
}

/// The servers that answer fastest, with the shortest delay.
fn nearest(all: Vec<Server>, secure: bool) -> Option<(Vec<Server>, f64)> {
    let (tx, rx) = mpsc::channel();
    for s in all { let tx = tx.clone(); std::thread::spawn(move || if let Ok(ms) = delay(&s.ping, secure) { let _ = tx.send((ms, s)); }); }
    drop(tx);
    let (end, mut found) = (Instant::now() + Duration::from_secs(5), vec![]);
    while let Ok(x) = rx.recv_timeout(end.saturating_duration_since(Instant::now())) { found.push(x) }
    found.sort_by(|a, b| a.0.total_cmp(&b.0));
    found.truncate(TOGETHER);
    let ms = found.first()?.0;
    Some((found.into_iter().map(|x| x.1).collect(), ms))
}

struct Count { bytes: AtomicU64, stop: AtomicBool }

/// Endless data that looks random, until the time is up.
struct Source { count: Arc<Count>, left: u64, seed: u64 }
impl Read for Source {
    fn read(&mut self, buf: &mut [u8]) -> Result<usize> {
        if self.count.stop.load(Relaxed) { return Err(Error::other("time is up")) }
        let n = buf.len().min(self.left as usize);
        for c in buf[..n].chunks_mut(8) {
            self.seed ^= self.seed << 13; self.seed ^= self.seed >> 7; self.seed ^= self.seed << 17;
            c.copy_from_slice(&self.seed.to_le_bytes()[..c.len()]);
        }
        self.left -= n as u64;
        self.count.bytes.fetch_add(n as u64, Relaxed);
        Ok(n)
    }
}

fn receive(a: &ureq::Agent, s: &Server, count: &Count) -> Result<()> {
    let mut r = a.get(&s.down).call().map_err(Error::other)?.into_reader();
    let mut buf = vec![0; 65536];
    while !count.stop.load(Relaxed) {
        match r.read(&mut buf)? { 0 => break, n => { count.bytes.fetch_add(n as u64, Relaxed); } }
    }
    Ok(())
}
fn send(a: &ureq::Agent, s: &Server, count: &Arc<Count>, seed: u64) -> Result<()> {
    a.post(&s.up).set("Content-Type", "application/octet-stream").set("Content-Length", &PIECE.to_string())
        .send(Source { count: count.clone(), left: PIECE, seed }).map_err(Error::other)?.into_reader().take(65536).read_to_end(&mut vec![])?;
    Ok(())
}

/// Megabits per second between two moments.
fn rate(from: (f64, u64), to: (f64, u64)) -> f64 { if to.0 > from.0 { (to.1 - from.1) as f64 * 8.0 / 1e6 / (to.0 - from.0) } else { 0.0 } }

/// Moves data over many connections at once. Returns the speed after the start, and all bytes used.
fn run(list: &[Server], up: bool, secure: bool, l: Limits, show: &dyn Fn(f64, u64)) -> (f64, u64) {
    let count = Arc::new(Count { bytes: AtomicU64::new(0), stop: AtomicBool::new(false) });
    for i in 0..list.len() * LINES {
        let (s, count) = (list[i % list.len()].clone(), count.clone());
        // Nobody waits for these: a connection that hangs ends by its own time limit.
        std::thread::spawn(move || {
            let Ok(a) = agent(secure) else { return };
            while !count.stop.load(Relaxed) {
                let r = if up { send(&a, &s, &count, 0x9E37_79B9_7F4A_7C15 ^ (i as u64 + 1)) } else { receive(&a, &s, &count) };
                if r.is_err() && !count.stop.load(Relaxed) { std::thread::sleep(Duration::from_millis(300)) }
            }
        });
    }
    let begin = Instant::now();
    let mut seen = vec![(0.0, 0u64)];
    let mut base = None;
    loop {
        std::thread::sleep(Duration::from_millis(250).min(l.start));
        let at = (begin.elapsed().as_secs_f64(), count.bytes.load(Relaxed));
        seen.push(at);
        if base.is_none() && at.0 >= l.start.as_secs_f64() { base = Some(at) }
        show(rate(seen[seen.len().saturating_sub(5)], at), at.1);
        let enough = at.1 >= l.most && base.is_some_and(|b| at.0 - b.0 >= 1.0);
        if at.0 >= l.time.as_secs_f64() || enough {
            count.stop.store(true, Relaxed);
            return (rate(base.unwrap_or((0.0, 0)), at), at.1)
        }
    }
}

/// The whole measurement, with a report after every step. None if the internet or the servers do not answer.
pub fn measure(source: &str, l: Limits, report: impl Fn(&Speed)) -> Option<Speed> {
    let secure = source.starts_with("https://");
    let mut now = Speed { phase: "search", ..Default::default() };
    report(&now);
    let mut text = vec![];
    agent(secure).ok()?.get(source).call().ok()?.into_reader().take(1 << 20).read_to_end(&mut text).ok()?;
    let (list, ping) = nearest(servers(&serde_json::from_slice(&text).ok()?, secure), secure)?;
    now.ping = Some(ping);
    for (phase, up) in [("down", false), ("up", true)] {
        now.phase = phase;
        report(&now);
        let before = now.clone();
        let with = |v: f64, used: u64| { let mut s = before.clone(); if up { s.up = Some(v) } else { s.down = Some(v) } s.used += used; s };
        let (v, used) = run(&list, up, secure, l, &|v, used| report(&with(v, used)));
        if v <= 0.0 { return None }
        now = with(v, used);
        std::thread::sleep(Duration::from_millis(400).min(l.start)); // lets the connections of this step end
    }
    now.phase = "done";
    report(&now);
    Some(now)
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;
    use std::{io::{BufRead, BufReader, Write}, net::TcpListener, sync::Mutex};

    #[test]
    fn reads_the_server_list() {
        let list = json!([{ "server": "//a.example/", "dlURL": "backend/garbage.php", "ulURL": "backend/empty.php", "pingURL": "backend/empty.php" },
            { "server": "http://plain.example", "dlURL": "g", "ulURL": "e", "pingURL": "e" }, { "server": "https://b.example" }]);
        assert_eq!(servers(&list, true), [Server { down: "https://a.example/backend/garbage.php?ckSize=100".into(), up: "https://a.example/backend/empty.php".into(), ping: "https://a.example/backend/empty.php".into() }]);
        assert!(servers(&json!({ "error": 1 }), true).is_empty());
    }
    #[test]
    fn counts_megabits() { assert_eq!(rate((2.0, 1_000_000), (4.0, 26_000_000)), 100.0); assert_eq!(rate((1.0, 5), (1.0, 5)), 0.0); }

    /// A small LibreSpeed server; `works` false makes it refuse every measurement.
    fn fake(works: bool) -> String {
        let l = TcpListener::bind("127.0.0.1:0").unwrap();
        let host = format!("http://{}", l.local_addr().unwrap());
        let list = json!([{ "server": host, "dlURL": "garbage.php", "ulURL": "empty.php", "pingURL": "empty.php" }]).to_string();
        std::thread::spawn(move || for c in l.incoming().flatten() {
            let list = list.clone();
            std::thread::spawn(move || {
                let mut r = BufReader::new(c.try_clone().unwrap());
                let mut c = c;
                loop {
                    let (mut first, mut long) = (String::new(), 0u64);
                    if r.read_line(&mut first).unwrap_or(0) == 0 { return }
                    loop {
                        let mut h = String::new();
                        if r.read_line(&mut h).unwrap_or(0) == 0 { return }
                        if let Some(n) = h.to_lowercase().strip_prefix("content-length:") { long = n.trim().parse().unwrap() }
                        if h == "\r\n" { break }
                    }
                    if std::io::copy(&mut (&mut r).take(long), &mut std::io::sink()).is_err() { return }
                    let (code, body) = if first.contains("/list") { (200, list.clone().into_bytes()) } else if !works { (500, vec![]) } else if first.contains("garbage") { (200, vec![7; 4 << 20]) } else { (200, vec![]) };
                    if write!(c, "HTTP/1.1 {code} X\r\nContent-Length: {}\r\n\r\n", body.len()).and_then(|_| c.write_all(&body)).is_err() { return }
                }
            });
        });
        host + "/list"
    }
    fn short() -> Limits { Limits { start: Duration::from_millis(100), time: Duration::from_millis(600), most: u64::MAX } }

    #[test]
    fn measures_step_by_step() {
        let steps = Mutex::new(vec![]);
        let s = measure(&fake(true), short(), |s| { let mut v = steps.lock().unwrap(); if v.last() != Some(&s.phase) { v.push(s.phase) } }).expect("a result");
        assert!(s.down.unwrap() > 1.0 && s.up.unwrap() > 1.0 && s.ping.unwrap() < 1000.0 && s.used > 1_000_000, "{s:?}");
        assert_eq!(*steps.lock().unwrap(), ["search", "down", "up", "done"]);
    }
    #[test]
    fn no_result_without_servers() {
        assert!(measure(&fake(false), short(), |_| {}).is_none());
        assert!(measure("http://127.0.0.1:1/list", short(), |_| {}).is_none());
    }
    /// cargo test --release real_servers -- --ignored --nocapture
    #[test]
    #[ignore = "uses the internet"]
    fn real_servers() { println!("{:?}", measure(SERVERS, Limits::default(), |_| {})); }
}
