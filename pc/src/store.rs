//! Fichiers de Bulle : un JSON par sujet, écrit d'un coup pour ne jamais rester à moitié écrit.
use serde::{Serialize, de::DeserializeOwned};
use std::{fs, path::{Path, PathBuf}, sync::{OnceLock, atomic::{AtomicU64, Ordering}}};

static DIR: OnceLock<PathBuf> = OnceLock::new();

pub fn dir() -> &'static Path {
    // Essais et dessins sur Mac : toujours un dossier jetable, jamais celui de la vraie app.
    if cfg!(test) { return DIR.get_or_init(|| std::env::temp_dir().join(format!("bulle-pc-essai-{}", std::process::id()))) }
    if cfg!(target_os = "macos") { return DIR.get_or_init(|| std::env::temp_dir().join("bulle-pc-essai")) }
    DIR.get_or_init(|| dirs::data_local_dir().unwrap_or_else(std::env::temp_dir).join("Bulle"))
}
/// Un sous-dossier, créé au besoin.
pub fn sub(name: &str) -> PathBuf { let p = dir().join(name); let _ = fs::create_dir_all(&p); p }

/// Un fichier absent donne la valeur de départ. Un fichier abîmé est mis de côté, jamais effacé.
pub fn load<T: DeserializeOwned + Default>(name: &str) -> T {
    let p = dir().join(format!("{name}.json"));
    let Ok(b) = fs::read(&p) else { return T::default() };
    serde_json::from_slice(&b).unwrap_or_else(|_| { let _ = fs::rename(&p, dir().join(format!("{name}.abime.json"))); T::default() })
}
pub fn save<T: Serialize>(name: &str, v: &T) {
    let _ = fs::create_dir_all(dir());
    if let Ok(b) = serde_json::to_vec_pretty(v) { let _ = write(&dir().join(format!("{name}.json")), &b); }
}
pub fn write(to: &Path, b: &[u8]) -> std::io::Result<()> {
    let tmp = to.with_extension(format!("{:x}.tmp", id()));
    fs::write(&tmp, b)?;
    fs::rename(&tmp, to).inspect_err(|_| { let _ = fs::remove_file(&tmp); })
}

/// Numéro unique sur ce PC.
pub fn id() -> u64 {
    static LAST: AtomicU64 = AtomicU64::new(0);
    let now = std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH).map_or(1, |d| d.as_micros() as u64);
    let prev = LAST.try_update(Ordering::SeqCst, Ordering::SeqCst, |l| Some(now.max(l + 1))).unwrap_or(now);
    now.max(prev + 1)
}
