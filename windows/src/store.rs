//! Settings (a file in AppData) and router passwords (Windows Credential Manager).
use crate::router::Error;
use serde::{Deserialize, Serialize};
use std::{collections::{BTreeMap, BTreeSet}, path::PathBuf};
use windows_sys::Win32::Security::Credentials::*;

#[derive(Serialize, Deserialize, Clone, Debug)]
pub struct Profile { pub id: String, pub name: String, pub host: String, pub user: String }

#[derive(Serialize, Deserialize, Clone, Debug)]
#[serde(default, rename_all = "camelCase")]
pub struct Settings { pub lang: String, pub theme: String, pub routers: Vec<Profile>, pub current: String, pub favorites: BTreeSet<String>, pub last_seen: BTreeMap<String, u64>,
    /// The version whose news the user has seen.
    pub news: String }
impl Default for Settings {
    fn default() -> Self { Settings { lang: "system".into(), theme: "system".into(), routers: vec![], current: String::new(), favorites: BTreeSet::new(), last_seen: BTreeMap::new(), news: String::new() } }
}

/// The language Windows shows its own menus in: Uzbek, Russian, or English for anything else.
pub fn system_lang() -> &'static str { lang_of(unsafe { windows_sys::Win32::Globalization::GetUserDefaultUILanguage() }) }
fn lang_of(id: u16) -> &'static str { match id & 0x3ff { 0x43 => "uz", 0x19 => "ru", _ => "en" } } // the low 10 bits name the language

fn file() -> PathBuf { PathBuf::from(std::env::var_os("APPDATA").unwrap_or_default()).join("My Router").join("settings.json") }

impl Settings {
    /// "uz", "ru" or "en", with "system" looked up.
    pub fn language(&self) -> &str { if self.lang == "system" { system_lang() } else { &self.lang } }
    pub fn load() -> Settings { std::fs::read(file()).ok().and_then(|b| serde_json::from_slice(&b).ok()).unwrap_or_default() }
    /// Writes a new file first, so a power cut cannot leave a half-written one.
    pub fn save(&self) {
        let f = file();
        let tmp = f.with_extension("tmp");
        let _ = std::fs::create_dir_all(f.parent().unwrap());
        if std::fs::write(&tmp, serde_json::to_vec_pretty(self).unwrap()).is_ok() { let _ = std::fs::rename(&tmp, &f); }
    }
}

/// Removes the settings and every saved password.
pub fn forget() {
    for r in Settings::load().routers { delete_password(&r.id) }
    if let Some(d) = file().parent() { let _ = std::fs::remove_dir_all(d); }
}

fn wide(s: &str) -> Vec<u16> { s.encode_utf16().chain([0]).collect() }
fn target(id: &str) -> Vec<u16> { wide(&format!("My Router/{id}")) }

pub fn save_password(id: &str, user: &str, password: &str) -> bool {
    let (mut t, mut u, mut b) = (target(id), wide(user), password.as_bytes().to_vec());
    unsafe {
        let mut c: CREDENTIALW = std::mem::zeroed();
        c.Type = CRED_TYPE_GENERIC;
        c.TargetName = t.as_mut_ptr();
        c.UserName = u.as_mut_ptr();
        c.CredentialBlob = b.as_mut_ptr();
        c.CredentialBlobSize = b.len() as u32;
        c.Persist = CRED_PERSIST_LOCAL_MACHINE;
        CredWriteW(&c, 0) != 0
    }
}
pub fn load_password(id: &str) -> Option<String> {
    unsafe {
        let mut p: *mut CREDENTIALW = std::ptr::null_mut();
        if CredReadW(target(id).as_ptr(), CRED_TYPE_GENERIC, 0, &mut p) == 0 { return None }
        let b = if (*p).CredentialBlobSize == 0 { vec![] } else { std::slice::from_raw_parts((*p).CredentialBlob, (*p).CredentialBlobSize as usize).to_vec() };
        CredFree(p as _);
        String::from_utf8(b).ok()
    }
}
pub fn delete_password(id: &str) { unsafe { CredDeleteW(target(id).as_ptr(), CRED_TYPE_GENERIC, 0); } }

/// Asks for the Windows PIN, fingerprint or face, in front of the given window. Waits for the answer.
pub fn verify_user(window: isize, reason: &str) -> Result<(), Error> {
    use windows::{core::{factory, HSTRING}, Security::Credentials::UI::{UserConsentVerificationResult as Answer, UserConsentVerifier}, Win32::{Foundation::HWND, System::WinRT::IUserConsentVerifierInterop}};
    let ask = || -> windows::core::Result<Answer> {
        let v = factory::<UserConsentVerifier, IUserConsentVerifierInterop>()?;
        let job: windows_future::IAsyncOperation<Answer> = unsafe { v.RequestVerificationForWindowAsync(HWND(window as _), &HSTRING::from(reason))? };
        job.join()
    };
    match ask() {
        Ok(Answer::Verified) => Ok(()),
        Ok(Answer::DeviceNotPresent | Answer::NotConfiguredForUser | Answer::DisabledByPolicy) => Err(Error::NoPin),
        _ => Err(Error::NotAllowed),
    }
}

#[cfg(test)]
mod tests {
    #[test]
    fn follows_the_windows_language() {
        assert_eq!((super::lang_of(0x0443), super::lang_of(0x0843)), ("uz", "uz"));
        assert_eq!((super::lang_of(0x0409), super::lang_of(0x0407), super::lang_of(0x0419)), ("en", "en", "ru"));
    }
    use super::*;
    #[test]
    fn keeps_a_password() {
        let id = format!("test-{}", std::process::id());
        assert!(save_password(&id, "root", "parol-ў1"));
        assert_eq!(load_password(&id).as_deref(), Some("parol-ў1"));
        delete_password(&id);
        assert_eq!(load_password(&id), None);
    }
}
