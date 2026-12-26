#![cfg_attr(all(windows, not(debug_assertions)), windows_subsystem = "windows")]
#![allow(dead_code)]
mod album; mod app; mod art; mod calc; mod cards; mod control; mod dock; mod i18n; mod icons; mod ipc; mod plan; mod prefs; mod search; mod settings; mod store; mod study; mod sys; mod todo; mod tools; mod ui; mod update; mod when; mod widgets;
#[cfg(test)] mod essais;
use eframe::egui::{self, ViewportBuilder, X11WindowType};

/// Titre de la fenêtre du dock, pour la retrouver dans le système.
pub const TITLE: &str = "Bulle – dock";
fn main() {
    let a: Vec<String> = std::env::args().skip(1).collect(); let has = |s: &str| a.iter().any(|x| x == s);
    if has("--version") { println!("{}", env!("CARGO_PKG_VERSION")); return }
    if let Some(i) = a.iter().position(|x| x == "--album") { return album::album(std::path::Path::new(a.get(i + 1).map_or("album", |s| s))) }
    if has("--diagnostic") { return diagnostic() }
    if let Some(i) = a.iter().position(|x| x == "--icones") { return icons(std::path::Path::new(a.get(i + 1).map_or(".", |s| s))) }
    if has("--planche") && a.len() > 4 { return album::sheet(&a[1], a[2].parse().unwrap_or(3), a[3].parse().unwrap_or(600), &a[4..]) }
    // Après une mise à jour, l'ancienne Bulle finit de se fermer.
    if has("--apres") { for _ in 0..30 { if !ipc::alive() { break } std::thread::sleep(std::time::Duration::from_millis(200)) } }
    let order = ipc::ORDERS.iter().find(|o| has(o.0)).map_or("ouvrir", |o| o.1); if ipc::send(order) || order == "quitter" { return }
    // Le dock se place lui-même : seul X11 le permet, et tous les bureaux Wayland offrent XWayland.
    #[cfg(target_os = "linux")] if std::env::var_os("DISPLAY").is_some_and(|d| !d.is_empty()) { unsafe { std::env::remove_var("WAYLAND_DISPLAY"); std::env::remove_var("WAYLAND_SOCKET") } }
    let v = ViewportBuilder::default().with_title(TITLE).with_app_id("bulle").with_decorations(false).with_transparent(true).with_taskbar(false).with_always_on_top().with_resizable(false).with_active(false).with_has_shadow(false).with_mouse_passthrough(true).with_inner_size([1280.0, dock::HEAD]).with_window_type(X11WindowType::Dock).with_icon(icon());
    let o = eframe::NativeOptions { viewport: v, persist_window: false, ..Default::default() };
    if let Err(e) = eframe::run_native("Bulle", o, Box::new(move |c| { let mut b = app::Bulle::new(&c.egui_ctx, false); if order == "recherche" { b.show(app::Page::Search) } Ok(Box::new(b)) })) { eprintln!("Bulle : {e}"); std::process::exit(1) }
}
pub const LOGO: &str = include_str!("../logo.svg");
fn icon() -> egui::IconData { art::svg(LOGO.as_bytes(), 256).map_or_else(Default::default, |i| egui::IconData { width: i.width(), height: i.height(), rgba: i.into_raw() }) }
/// Images de l'icône pour les installateurs.
fn icons(to: &std::path::Path) { let _ = std::fs::create_dir_all(to); let l: Vec<_> = [16, 24, 32, 48, 64, 128, 256].into_iter().filter_map(|n| art::svg(LOGO.as_bytes(), n)).collect(); if let Some(i) = l.last() { let _ = i.save(to.join("bulle.png")); }
    let f: Vec<_> = l.iter().filter_map(|i| image::codecs::ico::IcoFrame::as_png(i.as_raw(), i.width(), i.height(), image::ExtendedColorType::Rgba8).ok()).collect(); if let Ok(o) = std::fs::File::create(to.join("bulle.ico")) { let _ = image::codecs::ico::IcoEncoder::new(o).encode_images(&f); } }
/// Ce que Bulle sait faire sur ce PC. Aucun nom de fichier, de réseau ni de fenêtre n'est écrit.
fn diagnostic() {
    let s = sys::status(&Default::default(), true); let y = |b: bool| if b { "oui" } else { "non" }; let apps = sys::apps(); let icons = apps.iter().take(12).filter(|a| sys::icon(a).is_some()).count();
    println!("Bulle {} sur {} {}", env!("CARGO_PKG_VERSION"), std::env::consts::OS, sysinfo::System::long_os_version().unwrap_or_default()); println!("apps : {} (icônes : {icons} sur {})", apps.len(), apps.len().min(12)); println!("fenêtres : {} (reliées à une app : {})", s.windows.len(), s.windows.iter().filter(|w| w.keys.iter().any(|k| apps.iter().any(|a| a.keys.contains(k)))).count());
    println!("souris : {:?}\nbas de l'écran : {:?}\nson : {:?}\nluminosité : {:?}\nbatterie : {:?}", sys::cursor().is_some(), sys::floor(), s.volume, s.light, s.battery); println!("Wi-Fi : {}\nréseaux : {}\nBluetooth : {}\nmusique : {}\ncorbeille : {}", y(s.wifi.is_some()), sys::networks().len(), sys::devices().map_or("non".into(), |d| d.len().to_string()), y(s.media.is_some()), s.trash);
    println!("fond d'écran : {}\nWayland : {}\ndossiers : {}\nmise à jour : {}", y(sys::wallpaper().is_some()), y(sys::wayland()), sys::places().len(), update::wanted());
}
