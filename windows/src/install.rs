//! Puts the program where Windows programs live, lists it in the Start menu and in Settings → Apps, and takes it all away again.
use std::{io::{Error, Result}, os::windows::process::CommandExt, path::{Path, PathBuf}, time::Duration};
use windows::{core::{Interface, HSTRING}, Win32::{System::Com::{CoCreateInstance, CoInitializeEx, IPersistFile, CLSCTX_INPROC_SERVER, COINIT_APARTMENTTHREADED}, UI::Shell::{IShellLinkW, ShellLink}}};
use windows_sys::Win32::{Foundation::*, System::{Registry::*, Threading::*}};

const MARK: &str = "MyRouterWindowsApp";
const EXIT: &str = "MyRouterWindowsAppExit";

fn wide(s: &str) -> Vec<u16> { s.encode_utf16().chain([0]).collect() }
fn folder(name: &str) -> PathBuf { PathBuf::from(std::env::var_os(name).unwrap_or_default()) }
fn same(a: &Path, b: &Path) -> bool { matches!((a.canonicalize(), b.canonicalize()), (Ok(a), Ok(b)) if a == b) }

/// Where everything goes. Only the current user's folders, so Windows does not ask for an administrator.
pub struct Place { pub dir: PathBuf, pub link: PathBuf, pub key: String }
impl Place {
    pub fn usual() -> Place {
        Place { dir: folder("LOCALAPPDATA").join(r"Programs\My Router"), link: folder("APPDATA").join(r"Microsoft\Windows\Start Menu\Programs\My Router.lnk"), key: r"Software\Microsoft\Windows\CurrentVersion\Uninstall\My Router".into() }
    }
    pub fn exe(&self) -> PathBuf { self.dir.join("My Router.exe") }
    /// Whether this very program is the installed one.
    pub fn is_here(&self) -> bool { std::env::current_exe().is_ok_and(|e| same(&e, &self.exe())) }

    /// The installed version, if it is really there.
    pub fn version(&self) -> Option<String> {
        if !self.exe().exists() { return None }
        let (mut b, mut size) = ([0u16; 64], 128u32);
        let r = unsafe { RegGetValueW(HKEY_CURRENT_USER, wide(&self.key).as_ptr(), wide("DisplayVersion").as_ptr(), RRF_RT_REG_SZ, std::ptr::null_mut(), b.as_mut_ptr() as _, &mut size) };
        (r == ERROR_SUCCESS).then(|| String::from_utf16_lossy(&b).trim_end_matches('\0').to_string())
    }

    fn set(&self, name: &str, kind: u32, data: &[u8]) -> Result<()> {
        let r = unsafe { RegSetKeyValueW(HKEY_CURRENT_USER, wide(&self.key).as_ptr(), wide(name).as_ptr(), kind, data.as_ptr() as _, data.len() as u32) };
        if r == ERROR_SUCCESS { Ok(()) } else { Err(Error::from_raw_os_error(r as i32)) }
    }
    /// The entry in Settings → Apps. Also written after the program has updated itself.
    pub fn register(&self, version: &str) -> Result<()> {
        let exe = self.exe().display().to_string();
        for (name, v) in [("DisplayName", "My Router"), ("DisplayVersion", version), ("DisplayIcon", &exe), ("Publisher", "bahodirhasan"), ("InstallLocation", &self.dir.display().to_string()),
            ("UninstallString", &format!("\"{exe}\" --uninstall")), ("URLInfoAbout", "https://github.com/bahodirhasan/my-router")] {
            self.set(name, REG_SZ, &wide(v).iter().flat_map(|c| c.to_le_bytes()).collect::<Vec<_>>())?;
        }
        let size = std::fs::metadata(self.exe()).map(|m| m.len() / 1024).unwrap_or(0) as u32;
        for (name, v) in [("NoModify", 1), ("NoRepair", 1), ("EstimatedSize", size)] { self.set(name, REG_DWORD, &v.to_le_bytes())? }
        Ok(())
    }

    /// `program` is written as a new file, so the "downloaded from the internet" mark stays behind.
    pub fn install(&self, program: &[u8], version: &str) -> Result<()> {
        std::fs::create_dir_all(&self.dir)?;
        if self.exe().exists() { crate::update::swap(&self.exe(), program)?; crate::update::clean(&self.exe()) } else { std::fs::write(self.exe(), program)? }
        self.register(version)?;
        shortcut(&self.exe(), &self.link).map_err(Error::other)
    }

    /// The shortcut and the entry in Settings → Apps.
    pub fn unlist(&self) {
        let _ = std::fs::remove_file(&self.link);
        unsafe { RegDeleteTreeW(HKEY_CURRENT_USER, wide(&self.key).as_ptr()); }
    }
    /// A running program cannot delete itself, so a hidden command does it a moment later. Only our own files go.
    pub fn delete_files(&self) -> Result<()> {
        let (exe, dir) = (self.exe().display().to_string(), self.dir.display().to_string());
        std::process::Command::new("cmd.exe").raw_arg(format!("/d /s /c \"ping -n 4 127.0.0.1 >nul & del /f /q \"{exe}\" \"{exe}.old\" \"{exe}.new\" & rmdir \"{dir}\"\"")).current_dir(std::env::temp_dir()).creation_flags(CREATE_NO_WINDOW).spawn().map(|_| ())
    }
}

fn shortcut(exe: &Path, link: &Path) -> windows::core::Result<()> {
    if let Some(d) = link.parent() { let _ = std::fs::create_dir_all(d); }
    unsafe {
        let _ = CoInitializeEx(None, COINIT_APARTMENTTHREADED);
        let l: IShellLinkW = CoCreateInstance(&ShellLink, None, CLSCTX_INPROC_SERVER)?;
        l.SetPath(&HSTRING::from(exe))?;
        if let Some(d) = exe.parent() { l.SetWorkingDirectory(&HSTRING::from(d))?; }
        l.cast::<IPersistFile>()?.Save(&HSTRING::from(link), true)
    }
}

/// Marks My Router as open. None if it already is.
pub fn mark() -> Option<HANDLE> {
    unsafe {
        let m = CreateMutexW(std::ptr::null(), 1, wide(MARK).as_ptr());
        if GetLastError() != ERROR_ALREADY_EXISTS { return Some(m) }
        CloseHandle(m);
        None
    }
}
fn is_open() -> bool { unsafe { let m = OpenMutexW(SYNCHRONIZATION_SYNCHRONIZE, 0, wide(MARK).as_ptr()); if m.is_null() { false } else { CloseHandle(m); true } } }

/// Waits until an installer asks the open program to end.
pub fn wait_for_exit() { unsafe { let e = CreateEventW(std::ptr::null(), 0, 0, wide(EXIT).as_ptr()); WaitForSingleObject(e, INFINITE); } }

/// Asks the open program to end. False if it is still open; versions before 0.6.0 cannot be asked.
pub fn close_open() -> bool {
    unsafe { let e = OpenEventW(EVENT_MODIFY_STATE, 0, wide(EXIT).as_ptr()); if !e.is_null() { SetEvent(e); CloseHandle(e); } else { return !is_open() } }
    for _ in 0..40 { if !is_open() { return true } std::thread::sleep(Duration::from_millis(200)) }
    false
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn installs_and_leaves_nothing_behind() {
        let root = std::env::temp_dir().join(format!("my-router-install-{}", std::process::id()));
        let p = Place { dir: root.join("My Router"), link: root.join("My Router.lnk"), key: format!(r"Software\My Router test {}", std::process::id()) };
        assert_eq!(p.version(), None);
        p.install(b"bir", "0.6.0").unwrap();
        assert_eq!(p.version().as_deref(), Some("0.6.0"));
        assert!(p.link.exists() && !p.is_here());
        p.install(b"ikki", "0.7.0").unwrap();
        assert_eq!((p.version().as_deref(), std::fs::read(p.exe()).unwrap().as_slice(), std::fs::read_dir(&p.dir).unwrap().count()), (Some("0.7.0"), &b"ikki"[..], 1));
        p.unlist();
        assert!(!p.link.exists());
        assert_eq!(p.version().as_deref(), None);
        p.delete_files().unwrap();
        std::thread::sleep(Duration::from_secs(6));
        assert!(!p.dir.exists());
        std::fs::remove_dir_all(&root).unwrap();
    }
}
