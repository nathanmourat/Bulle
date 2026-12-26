//! Réglages, thèmes et mise en style.
use crate::store;
use eframe::egui::{self, Color32, CornerRadius, FontData, FontDefinitions, FontFamily, FontId, Stroke, TextStyle, vec2};
use serde::{Deserialize, Serialize};
use std::sync::Arc;

#[derive(Serialize, Deserialize, Clone, PartialEq, Debug)]
#[serde(default)]
pub struct Settings {
    pub lang: Option<u8>, pub size: f32, pub magnify: f32, pub gap: f32, pub radius: f32, pub glass: f32, pub shadow: f32, pub light: bool, pub tint: Option<String>, pub gradient: Option<(String, String)>, pub rim: Option<String>, pub accent: String,
    pub blur: bool, pub hide: bool, pub reserve: bool, pub names: bool, pub all_apps: bool, pub seconds: bool, pub battery_number: bool, pub media: bool, pub autostart: bool, pub updates: bool, pub skipped: String,
    pub pinned: Vec<String>, pub folders: Vec<String>, pub started: bool, pub clips: bool, pub clip_count: usize, pub files: bool, pub engine: u8,
    pub work_from: u32, pub work_to: u32, pub weekend: bool, pub chunk: i64, pub rest: i64, pub per_day: f32, pub shots: String,
}
impl Default for Settings { fn default() -> Self { Settings {
    lang: None, size: 48.0, magnify: 0.6, gap: 8.0, radius: 26.0, glass: 0.35, shadow: 0.35, light: false, tint: None, gradient: None, rim: None, accent: "5B8CFF".into(),
    blur: true, hide: false, reserve: false, names: true, all_apps: true, seconds: false, battery_number: true, media: true, autostart: false, updates: true, skipped: String::new(),
    pinned: vec![], folders: vec![], started: false, clips: true, clip_count: 60, files: true, engine: 0, work_from: 9, work_to: 18, weekend: false, chunk: 90, rest: 10, per_day: 4.0, shots: String::new() } } }
pub const ENGINES: [(&str, &str); 4] = [("DuckDuckGo", "https://duckduckgo.com/?q="), ("Google", "https://www.google.com/search?q="), ("Qwant", "https://www.qwant.com/?q="), ("Ecosia", "https://www.ecosia.org/search?q=")];

impl Settings {
    pub fn load() -> Self { let mut s: Settings = store::load("reglages"); s.clean(); s }
    pub fn save(&self) { store::save("reglages", self) }
    /// Un fichier modifié à la main ne peut pas rendre le dock inutilisable.
    pub fn clean(&mut self) {
        let f = |v: &mut f32, a: f32, b: f32, d: f32| *v = if v.is_finite() { v.clamp(a, b) } else { d };
        f(&mut self.size, 28.0, 96.0, 48.0); f(&mut self.magnify, 0.0, 1.2, 0.6); f(&mut self.gap, 0.0, 24.0, 8.0); f(&mut self.radius, 0.0, 40.0, 26.0); f(&mut self.glass, 0.0, 0.95, 0.35); f(&mut self.shadow, 0.0, 1.0, 0.35); f(&mut self.per_day, 1.0, 12.0, 4.0);
        self.clip_count = self.clip_count.clamp(10, 500); self.work_from = self.work_from.min(22); self.work_to = self.work_to.clamp(self.work_from + 1, 23); self.chunk = self.chunk.clamp(15, 240); self.rest = self.rest.clamp(0, 60); self.engine = self.engine.min(3);
    }
    pub fn accent(&self) -> Color32 { hex(&self.accent).unwrap_or(Color32::from_rgb(91, 140, 255)) }
}
pub fn hex(s: &str) -> Option<Color32> { let s = s.trim_start_matches('#'); if s.len() != 6 || !s.is_ascii() { return None } let n = u32::from_str_radix(s, 16).ok()?; Some(Color32::from_rgb((n >> 16) as u8, (n >> 8) as u8, n as u8)) }
pub fn unhex(c: Color32) -> String { format!("{:02X}{:02X}{:02X}", c.r(), c.g(), c.b()) }

/// Thèmes partagés avec la version Mac : seuls les réglages que Bulle connaît ici sont repris.
pub fn themes() -> Vec<(String, serde_json::Value)> {
    let l: Vec<serde_json::Value> = serde_json::from_str(include_str!("../../Partage/themes.json")).unwrap_or_default(); l.into_iter().filter_map(|t| Some((t["nom"].as_str()?.to_string(), t))).collect()
}
pub fn apply(s: &mut Settings, t: &serde_json::Value) {
    let n = |k: &str, d: f64| t[k].as_f64().unwrap_or(d) as f32; let o = &t["options"]; let c = |k: &str| o[k].as_str().filter(|c| hex(c).is_some()).map(String::from);
    s.size = n("taille", 48.0); s.magnify = n("loupe", 0.6); s.glass = n("verre", 0.2) * 0.9 + 0.05; s.gap = n("ecart", 8.0); s.radius = n("arrondi", 28.0); s.shadow = n("ombre", 0.2); s.light = t["mode"] == 1;
    s.tint = (t["mode"] == 2).then(|| t["couleur"].as_str().unwrap_or("5973F2").to_string()); s.gradient = (o["look.gradient"] == true).then(|| c("look.gradientA").zip(c("look.gradientB"))).flatten(); s.rim = c("look.rimColor");
    s.accent = c("look.dotColor").unwrap_or(if s.light { "2F6BEB" } else { "5B8CFF" }.into()); s.clean();
}

#[derive(Clone, Copy)]
pub struct Pal { pub text: Color32, pub soft: Color32, pub faint: Color32, pub panel: Color32, pub field: Color32, pub line: Color32, pub accent: Color32, pub red: Color32, pub light: bool }
impl Pal {
    pub fn of(s: &Settings) -> Pal {
        let w = |a| Color32::from_white_alpha(a); let k = |a| Color32::from_black_alpha(a);
        if s.light { Pal { text: Color32::from_rgb(24, 27, 34), soft: Color32::from_rgb(86, 92, 106), faint: k(18), panel: Color32::from_rgb(243, 245, 249), field: Color32::WHITE, line: k(28), accent: s.accent(), red: Color32::from_rgb(205, 48, 48), light: true } }
        else { Pal { text: Color32::from_rgb(240, 243, 250), soft: Color32::from_rgb(166, 174, 192), faint: w(16), panel: Color32::from_rgb(28, 32, 42), field: Color32::from_rgb(17, 20, 28), line: w(26), accent: s.accent(), red: Color32::from_rgb(242, 98, 98), light: false } }
    }
    /// Texte lisible posé sur la couleur d'accent.
    pub fn on(&self) -> Color32 { let c = self.accent; if c.r() as u32 * 299 + c.g() as u32 * 587 + c.b() as u32 * 114 > 150_000 { Color32::from_rgb(16, 18, 24) } else { Color32::WHITE } }
}

pub fn bold(size: f32) -> FontId { FontId::new(size, FontFamily::Name("fort".into())) }
fn font_files() -> [Option<Vec<u8>>; 2] {
    #[cfg(windows)] let l: [&[&str]; 2] = [&[r"C:\Windows\Fonts\segoeui.ttf"], &[r"C:\Windows\Fonts\seguisb.ttf", r"C:\Windows\Fonts\segoeuib.ttf"]];
    #[cfg(target_os = "macos")] let l: [&[&str]; 2] = [&["/System/Library/Fonts/Supplemental/Arial.ttf"], &["/System/Library/Fonts/Supplemental/Arial Bold.ttf"]];
    #[cfg(target_os = "linux")] let l: [Vec<String>; 2] = ["sans-serif", "sans-serif:bold"].map(|q| crate::sys::out("fc-match", &["-f", "%{file}", q]).into_iter().collect());
    l.map(|l| l.iter().filter(|p| !p.ends_with(".ttc")).find_map(|p| std::fs::read(p).ok()).filter(|b| b.len() > 1000))
}
pub fn fonts(ctx: &egui::Context) {
    let mut d = FontDefinitions::default(); let base = d.families[&FontFamily::Proportional].clone(); let mut strong = base.clone(); let mut usual = base;
    for (b, (n, l)) in font_files().into_iter().zip([("texte", &mut usual), ("gras", &mut strong)]) { if let Some(b) = b { d.font_data.insert(n.into(), Arc::new(FontData::from_owned(b))); l.insert(0, n.into()); } }
    d.families.insert(FontFamily::Proportional, usual); d.families.insert(FontFamily::Name("fort".into()), strong); ctx.set_fonts(d);
}
pub fn style(ctx: &egui::Context, s: &Settings) {
    let p = Pal::of(s); ctx.set_theme(if s.light { egui::Theme::Light } else { egui::Theme::Dark });
    ctx.all_styles_mut(|st| {
        st.text_styles = [(TextStyle::Small, 11.5), (TextStyle::Body, 14.0), (TextStyle::Button, 14.0), (TextStyle::Monospace, 13.0), (TextStyle::Heading, 19.0)].map(|(k, z)| (k.clone(), match k { TextStyle::Monospace => FontId::monospace(z), TextStyle::Heading => bold(z), _ => FontId::proportional(z) })).into();
        st.spacing.item_spacing = vec2(8.0, 8.0); st.spacing.button_padding = vec2(12.0, 6.0); st.spacing.interact_size.y = 28.0; st.spacing.scroll = egui::style::ScrollStyle::floating(); st.interaction.selectable_labels = false; st.spacing.slider_width = 180.0;
        let v = &mut st.visuals; v.panel_fill = p.panel; v.window_fill = p.panel; v.extreme_bg_color = p.field; v.faint_bg_color = p.faint; v.window_stroke = Stroke::new(1.0, p.line); v.window_corner_radius = CornerRadius::same(12); v.menu_corner_radius = CornerRadius::same(12); v.override_text_color = Some(p.text); v.weak_text_color = Some(p.soft);
        v.selection.bg_fill = p.accent.gamma_multiply(0.45); v.selection.stroke = Stroke::new(1.0, p.accent); v.hyperlink_color = p.accent; v.slider_trailing_fill = true;
        for (w, a) in [(&mut v.widgets.noninteractive, 8), (&mut v.widgets.inactive, 20), (&mut v.widgets.hovered, 34), (&mut v.widgets.active, 48), (&mut v.widgets.open, 34)] {
            let c = if s.light { Color32::from_black_alpha(a) } else { Color32::from_white_alpha(a) }; w.bg_fill = c; w.weak_bg_fill = c; w.corner_radius = CornerRadius::same(8); w.bg_stroke = Stroke::NONE; w.fg_stroke = Stroke::new(1.2, p.text); w.expansion = 0.0;
        }
        v.widgets.noninteractive.bg_stroke = Stroke::new(1.0, p.line); v.widgets.hovered.bg_stroke = Stroke::new(1.0, p.line);
    });
}
#[cfg(test)]
mod tests {
    use super::*;
    #[test] fn themes_lus() { let l = themes(); assert_eq!(l.len(), 10); for (_, t) in l { let mut s = Settings::default(); apply(&mut s, &t); let mut c = s.clone(); c.clean(); assert_eq!(s, c); } }
    #[test] fn reglages_abimes() { let mut s: Settings = serde_json::from_str(r#"{"size":9e9,"radius":-4,"work_from":50,"inconnu":1}"#).unwrap(); s.clean(); assert_eq!((s.size, s.radius, s.work_from, s.work_to), (96.0, 0.0, 22, 23)); assert_eq!(hex("é12345"), None); assert_eq!(unhex(hex("#1F4D36").unwrap()), "1F4D36"); }
}
