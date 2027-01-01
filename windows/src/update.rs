//! Finds a newer release on GitHub, downloads it and puts it in place of the running program.
use serde_json::Value;
use sha2::{Digest, Sha256};
use std::{io::{Error, Read, Result}, path::{Path, PathBuf}, sync::Arc, time::Duration};

const RELEASES: &str = "https://api.github.com/repos/bahodirhasan/my-router/releases?per_page=30";
const FILES: &str = "https://github.com/bahodirhasan/my-router/releases/download/";
pub const PAGE: &str = "https://github.com/bahodirhasan/my-router/releases";
const FILE: &str = "My-Router-Windows.exe";
const LARGEST: u64 = 50 * 1024 * 1024;

#[derive(Debug, Clone, PartialEq)]
pub struct Release { pub version: String, pub url: String, pub sha256: String }

/// "1.2.3" as numbers, so that 0.10.0 counts as newer than 0.9.0.
pub fn numbers(v: &str) -> Option<[u32; 3]> {
    let p: Vec<u32> = v.split('.').map(|x| x.parse().ok()).collect::<Option<_>>()?;
    p.try_into().ok()
}

/// The newest finished Windows release above `current`. The Mac releases in the same list are skipped.
pub fn newest(list: &Value, current: &str) -> Option<Release> {
    let now = numbers(current)?;
    list.as_array()?.iter().filter(|r| r["draft"] == false && r["prerelease"] == false).filter_map(|r| {
        let version = r["tag_name"].as_str()?.strip_prefix("windows-v")?;
        let n = numbers(version).filter(|n| *n > now)?;
        let a = r["assets"].as_array()?.iter().find(|a| a["name"] == FILE && a["state"] == "uploaded")?;
        let url = a["browser_download_url"].as_str().filter(|u| u.starts_with(FILES))?;
        let sha256 = a["digest"].as_str()?.strip_prefix("sha256:").filter(|h| h.len() == 64)?;
        Some((n, Release { version: version.into(), url: url.into(), sha256: sha256.to_lowercase() }))
    }).max_by_key(|x| x.0).map(|x| x.1)
}

fn get(url: &str, accept: &str) -> Result<Vec<u8>> {
    let tls = native_tls::TlsConnector::new().map_err(Error::other)?;
    let agent = ureq::AgentBuilder::new().https_only(true).tls_connector(Arc::new(tls)).timeout_connect(Duration::from_secs(10)).timeout(Duration::from_secs(300)).user_agent("My-Router-Windows").build();
    let mut data = vec![];
    agent.get(url).set("Accept", accept).call().map_err(Error::other)?.into_reader().take(LARGEST).read_to_end(&mut data)?;
    Ok(data)
}

pub fn check(current: &str) -> Result<Option<Release>> {
    Ok(newest(&serde_json::from_slice(&get(RELEASES, "application/vnd.github+json")?)?, current))
}

/// The new program, only if it is exactly the file that GitHub lists.
pub fn download(r: &Release) -> Result<Vec<u8>> { verified(get(&r.url, "application/octet-stream")?, &r.sha256) }

fn verified(data: Vec<u8>, sha256: &str) -> Result<Vec<u8>> {
    let sum: String = Sha256::digest(&data).iter().map(|b| format!("{b:02x}")).collect();
    if sum == sha256 && data.starts_with(b"MZ") { Ok(data) } else { Err(Error::other("the file is damaged")) }
}

fn beside(exe: &Path, end: &str) -> PathBuf { let mut s = exe.as_os_str().to_owned(); s.push(end); s.into() }

/// Windows lets a running program be renamed but not overwritten, so the old file steps aside first.
pub fn swap(exe: &Path, data: &[u8]) -> Result<()> {
    let (new, old) = (beside(exe, ".new"), beside(exe, ".old"));
    let _ = std::fs::remove_file(&old);
    let r = std::fs::write(&new, data).and_then(|_| std::fs::rename(exe, &old)).and_then(|_| std::fs::rename(&new, exe).inspect_err(|_| { let _ = std::fs::rename(&old, exe); }));
    if r.is_err() { let _ = std::fs::remove_file(&new); }
    r
}
/// Puts the old program back when the new one does not start.
pub fn undo(exe: &Path) { let old = beside(exe, ".old"); if old.exists() && std::fs::remove_file(exe).is_ok() { let _ = std::fs::rename(old, exe); } }
/// Starts the program and watches it for a moment. If it cannot start or crashes at once, the old one comes back.
pub fn start(exe: &Path) {
    let run = || std::process::Command::new(exe).spawn();
    let works = run().is_ok_and(|mut c| {
        for _ in 0..15 {
            std::thread::sleep(Duration::from_millis(200));
            if let Ok(Some(end)) = c.try_wait() { return end.success() }
        }
        true
    });
    if !works { undo(exe); let _ = run(); }
}
/// Removes what an earlier update left behind.
pub fn clean(exe: &Path) { for end in [".old", ".new"] { let _ = std::fs::remove_file(beside(exe, end)); } }

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;
    fn rel(tag: &str) -> Value { json!({ "tag_name": tag, "draft": false, "prerelease": false, "assets": [{ "name": FILE, "state": "uploaded", "digest": format!("sha256:{}", "A".repeat(64)), "browser_download_url": format!("{FILES}{tag}/{FILE}") }] }) }
    #[test]
    fn picks_the_newest_windows_release() {
        let list = json!([rel("windows-v0.9.0"), rel("v2.0.0"), rel("windows-v0.10.0"), rel("windows-v0.4.0"), rel("windows-vnext")]);
        assert_eq!(newest(&list, "0.4.0").unwrap().version, "0.10.0");
        assert_eq!(newest(&list, "0.10.0"), None);
        assert_eq!(newest(&json!({ "message": "rate limit" }), "0.4.0"), None);
    }
    #[test]
    fn skips_what_it_cannot_trust() {
        let bad = |path: &str, v: Value| { let mut r = rel("windows-v9.0.0"); *r.pointer_mut(path).unwrap() = v; assert_eq!(newest(&json!([r]), "0.4.0"), None, "{path}") };
        bad("/draft", json!(true));
        bad("/prerelease", json!(true));
        bad("/assets", json!([]));
        bad("/assets/0/digest", Value::Null);
        bad("/assets/0/browser_download_url", json!("https://example.com/My-Router-Windows.exe"));
        let sum = "9be6be69ed54ddde7cf1dbd6e0ed5c3a6e0a7ec4a4b1a7d1ac1bd6a0a6d2c3f4";
        assert!(verified(b"MZ changed".to_vec(), sum).is_err());
    }
    #[test]
    fn a_broken_version_is_taken_back() {
        let dir = std::env::temp_dir().join(format!("my-router-start-{}", std::process::id()));
        std::fs::create_dir_all(&dir).unwrap();
        let (exe, windows) = (dir.join("My Router.exe"), Path::new(r"C:\Windows\System32"));
        let good = std::fs::read(windows.join("hostname.exe")).unwrap();
        // One that Windows will not run, and one that ends with an error (where.exe without arguments).
        for bad in [b"MZ not a program".to_vec(), std::fs::read(windows.join("where.exe")).unwrap()] {
            std::fs::write(&exe, &good).unwrap();
            swap(&exe, &bad).unwrap();
            start(&exe);
            assert!(std::fs::read(&exe).unwrap() == good);
            std::thread::sleep(Duration::from_secs(1));
        }
        std::fs::remove_dir_all(&dir).unwrap();
    }
    #[test]
    fn swaps_and_goes_back() {
        let dir = std::env::temp_dir().join(format!("my-router-{}", std::process::id()));
        std::fs::create_dir_all(&dir).unwrap();
        let exe = dir.join("My Router.exe");
        let read = || std::fs::read_to_string(&exe).unwrap();
        std::fs::write(&exe, "eski").unwrap();
        swap(&exe, b"yangi").unwrap();
        assert_eq!(read(), "yangi");
        undo(&exe);
        assert_eq!(read(), "eski");
        swap(&exe, b"yangi").unwrap();
        clean(&exe);
        assert_eq!((read().as_str(), std::fs::read_dir(&dir).unwrap().count()), ("yangi", 1));
        std::fs::remove_dir_all(&dir).unwrap();
        assert!(swap(&exe, b"x").is_err());
    }
}
