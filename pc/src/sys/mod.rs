//! Ce qui change d'un système à l'autre. Chaque fonction rend « rien » quand le PC ne sait pas faire.
use std::{path::PathBuf, process::{Command, Stdio}, time::{Duration, Instant}, io::Read};

#[cfg(target_os = "linux")] mod linux;
#[cfg(target_os = "linux")] pub use linux::*;
#[cfg(windows)] mod win;
#[cfg(windows)] pub use win::*;
/// Données inventées, pour les essais et pour le Mac.
#[allow(dead_code)] pub mod faux;
#[cfg(target_os = "macos")] #[allow(unused_imports)] pub use faux::*;

#[derive(Clone, Debug, Default, PartialEq)]
pub struct App { pub id: String, pub name: String, pub words: String, pub run: String, pub icon: String, pub keys: Vec<String>, pub terminal: bool }
#[derive(Clone, Debug, Default, PartialEq)]
pub struct Win { pub id: u64, pub title: String, pub keys: Vec<String>, pub active: bool, pub hidden: bool, pub full: bool }
#[derive(Clone, Debug, Default, PartialEq)]
pub struct Media { pub player: String, pub title: String, pub artist: String, pub playing: bool }
#[derive(Clone, Debug, Default, PartialEq)]
pub struct Net { pub name: String, pub signal: u8, pub secure: bool, pub known: bool, pub active: bool }
#[derive(Clone, Debug, Default, PartialEq)]
pub struct Device { pub id: String, pub name: String, pub connected: bool, pub battery: Option<u8> }
#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct Battery { pub percent: u8, pub charging: bool, pub minutes: Option<u32> }
#[derive(Clone, Debug, Default, PartialEq)]
pub struct Status { pub volume: Option<(f32, bool)>, pub light: Option<f32>, pub battery: Option<Battery>, pub wifi: Option<(bool, Option<String>)>, pub media: Option<Media>, pub windows: Vec<Win>, pub trash: usize }
#[derive(Clone, Copy, Debug, PartialEq)]
pub enum Power { Lock, Sleep, Restart, Off, Logout }
#[derive(Clone, Copy, Debug, PartialEq)]
pub enum Track { Toggle, Next, Previous }
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub enum Hot { Search, Clips, Shot, Dock }

/// Lance un outil et rend ce qu'il écrit. Un outil muet est arrêté : Bulle n'attend jamais longtemps.
pub fn out(tool: &str, args: &[&str]) -> Option<String> { out_in(tool, args, 6) }
pub fn out_in(tool: &str, args: &[&str], seconds: u64) -> Option<String> {
    let mut c = Command::new(tool); c.args(args).env("LC_ALL", "C.UTF-8").stdin(Stdio::null()).stdout(Stdio::piped()).stderr(Stdio::null()); quiet(&mut c);
    let mut p = c.spawn().ok()?; let mut pipe = p.stdout.take()?;
    let read = std::thread::spawn(move || { let mut b = vec![]; let _ = pipe.read_to_end(&mut b); b });
    let end = Instant::now() + Duration::from_secs(seconds);
    loop {
        match p.try_wait() { Ok(Some(s)) => { let b = read.join().ok()?; return s.success().then(|| String::from_utf8_lossy(&b).into_owned()) }
            Ok(None) if Instant::now() < end => std::thread::sleep(Duration::from_millis(8)), _ => { let _ = p.kill(); let _ = p.wait(); return None } }
    }
}
pub fn start(tool: &str, args: &[&str]) -> bool {
    let mut c = Command::new(tool); c.args(args).stdin(Stdio::null()).stdout(Stdio::null()).stderr(Stdio::null()); quiet(&mut c);
    // Le processus est attendu dans un fil, pour ne pas rester « zombie ».
    c.spawn().map(|mut p| { std::thread::spawn(move || p.wait()); }).is_ok()
}
fn quiet(_c: &mut Command) { #[cfg(windows)] { use std::os::windows::process::CommandExt; _c.creation_flags(0x0800_0000); } }

/// Ouvre un fichier, un dossier ou une adresse avec l'app habituelle.
pub fn open(what: impl AsRef<std::ffi::OsStr>) -> bool { open::that_detached(what).is_ok() }
pub fn places() -> Vec<(&'static str, PathBuf)> {
    [("Bureau", dirs::desktop_dir()), ("Documents", dirs::document_dir()), ("Téléchargements", dirs::download_dir()), ("Images", dirs::picture_dir()), ("Musique", dirs::audio_dir()), ("Vidéos", dirs::video_dir()), ("Dossier personnel", dirs::home_dir())]
        .into_iter().filter_map(|(n, p)| Some((n, p.filter(|p| p.is_dir())?))).collect()
}

/// Découpe une ligne de commande sans passer par un shell.
pub fn split(s: &str) -> Vec<String> {
    let (mut out, mut w, mut q, mut open) = (vec![], String::new(), None, false); let mut it = s.chars().peekable();
    while let Some(c) = it.next() {
        match (c, q) {
            ('\\', None | Some('"')) if it.peek().is_some_and(|n| "\"\\`$ ".contains(*n)) => { w.push(it.next().unwrap()); open = true }
            ('"' | '\'', None) => { q = Some(c); open = true } (c, Some(k)) if c == k => q = None,
            (c, None) if c.is_whitespace() => if open { out.push(std::mem::take(&mut w)); open = false }, (c, _) => { w.push(c); open = true }
        }
    }
    if open { out.push(w) } out
}
#[cfg(test)]
mod tests {
    #[test] fn decoupe() { assert_eq!(super::split(r#"env A=b "C:\Mes docs\x.exe" 'a b' c\ d "" -x"#), ["env", "A=b", r"C:\Mes docs\x.exe", "a b", "c d", "", "-x"]); }
    #[cfg(unix)] #[test] fn outils() { assert_eq!(super::out("echo", &["é"]).as_deref(), Some("é\n")); assert_eq!(super::out("false", &[]), None); assert_eq!(super::out("rien-du-tout", &[]), None); let t = std::time::Instant::now(); assert_eq!(super::out_in("sleep", &["20"], 1), None); assert!(t.elapsed().as_secs() < 5); }
}
