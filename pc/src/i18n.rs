//! Les textes sont écrits en français dans le code ; `langues.json` donne l'anglais et l'espagnol.
use std::{collections::HashMap, sync::{OnceLock, atomic::{AtomicU8, Ordering}}};

pub const NAMES: [&str; 3] = ["Français", "English", "Español"];
static LANG: AtomicU8 = AtomicU8::new(0);
type Dict = HashMap<String, [String; 2]>;

pub fn dict() -> &'static Dict {
    static D: OnceLock<Dict> = OnceLock::new();
    D.get_or_init(|| serde_json::from_str(include_str!("langues.json")).expect("langues.json"))
}
pub fn set(l: u8) { LANG.store(l.min(2), Ordering::Relaxed); }
pub fn lang() -> u8 { LANG.load(Ordering::Relaxed) }
/// Langue du système au premier lancement.
pub fn system() -> u8 {
    let l = sysinfo_locale().to_lowercase();
    if l.starts_with("fr") { 0 } else if l.starts_with("es") { 2 } else { 1 }
}
#[cfg(windows)]
fn sysinfo_locale() -> String { crate::sys::locale() }
#[cfg(not(windows))]
fn sysinfo_locale() -> String { ["LC_ALL", "LC_MESSAGES", "LANG"].iter().find_map(|k| std::env::var(k).ok().filter(|v| !v.is_empty())).unwrap_or_default() }

pub fn tr(s: &str) -> &str {
    match lang() { 0 => s, l => dict().get(s).map_or(s, |v| v[l as usize - 1].as_str()) }
}
/// Remplace chaque « {} » dans l'ordre.
pub fn trf(s: &str, a: &[&dyn std::fmt::Display]) -> String {
    let mut out = String::new(); let mut parts = tr(s).split("{}");
    out += parts.next().unwrap_or("");
    for (i, p) in parts.enumerate() { if let Some(x) = a.get(i) { out += &x.to_string(); } out += p; }
    out
}
pub const DAYS: [[&str; 7]; 3] = [["lundi", "mardi", "mercredi", "jeudi", "vendredi", "samedi", "dimanche"], ["Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday"], ["lunes", "martes", "miércoles", "jueves", "viernes", "sábado", "domingo"]];
pub const MONTHS: [[&str; 12]; 3] = [["janvier", "février", "mars", "avril", "mai", "juin", "juillet", "août", "septembre", "octobre", "novembre", "décembre"], ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"], ["enero", "febrero", "marzo", "abril", "mayo", "junio", "julio", "agosto", "septiembre", "octubre", "noviembre", "diciembre"]];
/// « samedi 26 décembre »
pub fn day(d: chrono::NaiveDate) -> String {
    use chrono::Datelike;
    let l = lang() as usize; let (w, m) = (DAYS[l][d.weekday().num_days_from_monday() as usize], MONTHS[l][d.month0() as usize]);
    match l { 1 => format!("{w}, {m} {}", d.day()), 2 => format!("{w} {} de {m}", d.day()), _ => format!("{w} {} {m}", d.day()) }
}
/// Minuscules sans accents, pour comparer et chercher.
pub fn fold(s: &str) -> String {
    s.chars().flat_map(char::to_lowercase).map(|c| match c {
        'à' | 'á' | 'â' | 'ä' | 'ã' => 'a', 'ç' => 'c', 'è' | 'é' | 'ê' | 'ë' => 'e', 'ì' | 'í' | 'î' | 'ï' => 'i', 'ñ' => 'n',
        'ò' | 'ó' | 'ô' | 'ö' | 'õ' => 'o', 'ù' | 'ú' | 'û' | 'ü' => 'u', '’' => '\'', c => c }).collect()
}
