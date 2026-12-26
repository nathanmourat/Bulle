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
