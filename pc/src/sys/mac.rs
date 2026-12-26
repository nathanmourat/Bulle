//! macOS a déjà sa Bulle : cette version ne sert qu'à dessiner et essayer l'interface, avec des données inventées.
use super::*;
use std::{path::Path, sync::mpsc::Sender};
pub fn cursor() -> Option<(f32, f32)> { None }
pub fn wayland() -> bool { false }
pub fn activate(_: u64) {} pub fn close(_: u64) {} pub fn minimize(_: u64) {} pub fn show_desktop() {}
pub fn reserve(_: &str, _: u32, _: u32, _: u32) {}
pub fn hotkeys(_: Sender<Hot>, _: impl Fn() + Send + 'static) {}
pub fn set_volume(_: f32) {} pub fn set_mute(_: bool) {} pub fn set_light(_: f32) {} pub fn set_wifi(_: bool) {}
pub fn networks() -> Vec<Net> { [("Maison", 88, true, true, true), ("Campus", 71, true, true, false), ("Gare libre", 52, false, false, false), ("Voisin", 30, true, false, false)].map(|(n, s, secure, known, active)| Net { name: n.into(), signal: s, secure, known, active }).into() }
pub fn join(_: &Net) -> bool { true } pub fn settings(_: &str) -> bool { true }
pub fn devices() -> Option<Vec<Device>> { Some(vec![Device { id: "1".into(), name: "Casque".into(), connected: true, battery: Some(64) }, Device { id: "2".into(), name: "Souris".into(), ..Default::default() }]) }
pub fn link(_: &str, _: bool) -> bool { true }
pub fn track(_: &Media, _: Track) {} pub fn power(_: Power) {} pub fn open_trash() {} pub fn empty_trash() -> bool { false }
pub fn shot(_: bool, _: &Path) -> Option<PathBuf> { None } pub fn wallpaper() -> Option<PathBuf> { None } pub fn autostart(_: bool) -> bool { false }
pub fn apps() -> Vec<App> { ["Fichiers", "Navigateur", "Courriel", "Calendrier", "Musique", "Photos", "Éditeur de texte", "Terminal", "Calculatrice", "Tableur", "Présentation", "Dessin", "Messagerie", "Carte", "Vidéos", "Paramètres"].iter().map(|n| App { id: n.to_lowercase(), name: n.to_string(), keys: vec![n.to_lowercase()], ..Default::default() }).collect() }
pub fn launch(_: &App) -> bool { true } pub fn icon(_: &App) -> Option<image::RgbaImage> { None }
pub fn status(_: &Status, _: bool) -> Status {
    let w = |id, t: &str, k: &str, active| Win { id, title: t.into(), keys: vec![k.into()], active, hidden: false, full: false };
    Status { volume: Some((0.62, false)), light: Some(0.8), battery: Some(Battery { percent: 78, charging: false, minutes: Some(312) }), wifi: Some((true, Some("Maison".into()))), media: Some(Media { player: "x".into(), title: "Une chanson inventée".into(), artist: "Un groupe imaginaire".into(), playing: true }),
        windows: vec![w(1, "Rapport.odt", "éditeur de texte", true), w(2, "Notes de cours", "éditeur de texte", false), w(3, "Accueil", "navigateur", false), w(4, "Dossier personnel", "fichiers", false)], trash: 3 }
}
pub fn floor() -> Option<f32> { None } pub fn windows() -> Vec<Win> { status(&Status::default(), false).windows }
pub fn copied() { std::thread::sleep(std::time::Duration::from_secs(1)) } pub fn secret() -> bool { false } pub fn beep() {}
