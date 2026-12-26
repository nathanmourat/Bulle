//! Widgets posés sur le bureau : images, GIF, et blocs partagés avec la version Mac.
use crate::{app::{Bulle, Link}, i18n::{day, tr, trf}, settings::{bold, hex}, store, todo::now, ui};
use eframe::egui::*;
use serde::{Deserialize, Serialize};
use std::{collections::{HashMap, VecDeque}, path::{Path, PathBuf}, sync::{Arc, Mutex, atomic::{AtomicBool, Ordering}}, time::{Duration, Instant}};

#[derive(Serialize, Deserialize, Clone, Debug, PartialEq, Default)]
#[serde(default)]
pub struct Bloc { pub genre: String, pub valeur: String, pub taille: f32, pub couleur: String, pub action: String, pub precision: String }
#[derive(Serialize, Deserialize, Clone, Debug, PartialEq)]
#[serde(default)]
pub struct Widget { pub id: u64, #[serde(rename = "nom")] pub name: String, #[serde(rename = "largeur")] pub w: f32, #[serde(rename = "hauteur")] pub h: f32, pub x: f32, pub y: f32, #[serde(rename = "centre")] pub center: bool, #[serde(rename = "blocs")] pub blocks: Vec<Bloc>, pub image: String, pub front: bool }
impl Default for Widget { fn default() -> Self { Widget { id: store::id(), name: String::new(), w: 220.0, h: 150.0, x: 60.0, y: 60.0, center: false, blocks: vec![], image: String::new(), front: false } } }
impl Widget {
    /// Un widget reçu ne peut pas couvrir l'écran ni bloquer Bulle.
    pub fn clean(&mut self) { let f = |v: &mut f32, a: f32, b: f32, d: f32| *v = if v.is_finite() { v.clamp(a, b) } else { d }; f(&mut self.w, 60.0, 900.0, 220.0); f(&mut self.h, 40.0, 900.0, 150.0); f(&mut self.x, 0.0, 9000.0, 60.0); f(&mut self.y, 0.0, 9000.0, 60.0); self.blocks.truncate(20); for b in &mut self.blocks { f(&mut b.taille, 8.0, 96.0, 14.0) } }
}
type Frames = Vec<(TextureHandle, f32)>;
#[derive(Default, Clone)]
pub struct Stats { pub values: HashMap<&'static str, f32>, pub past: HashMap<&'static str, VecDeque<f32>> }
#[derive(Default)]
pub struct Widgets { pub list: Vec<Widget>, frames: HashMap<u64, Option<Arc<Frames>>>, pub stats: Arc<Mutex<Stats>>, on: Arc<AtomicBool>, sampling: bool, web: Arc<Mutex<HashMap<String, (Instant, String)>>>, quiet: bool, drop: Option<(u64, Instant)> }
impl Widgets { pub fn load() -> Self { let mut list: Vec<Widget> = store::load("widgets"); for w in &mut list { w.clean() } Widgets { list, ..Default::default() } } pub fn save(&self) { if !self.quiet { store::save("widgets", &self.list) } } pub fn hush(&mut self) { self.quiet = true } }
pub fn templates() -> Vec<Widget> { let mut l: Vec<Widget> = serde_json::from_str(include_str!("../../Partage/widgets.json")).unwrap_or_default(); for w in &mut l { w.id = store::id(); w.name = w.name.replace("Mac", "PC"); w.clean() } l }
/// Un fichier partagé contient un widget ou une liste.
pub fn parse(s: &str) -> Option<Vec<Widget>> { let mut l: Vec<Widget> = serde_json::from_str(s).ok().or_else(|| Some(vec![serde_json::from_str(s).ok()?]))?; l.retain(|w| !w.blocks.is_empty()); l.truncate(20); for w in &mut l { w.id = store::id(); w.image.clear(); w.clean() } (!l.is_empty()).then_some(l) }

/// Images d'un fichier, réduites à la taille utile. Un GIF garde au plus 240 images.
pub fn frames(p: &Path, most: u32) -> Vec<(image::RgbaImage, f32)> {
    use image::{AnimationDecoder, codecs::{gif::GifDecoder, webp::WebPDecoder}}; let small = |i: image::RgbaImage| { let k = (most as f32 / i.width().max(i.height()) as f32).min(1.0); if k < 1.0 { image::imageops::thumbnail(&i, ((i.width() as f32 * k) as u32).max(1), ((i.height() as f32 * k) as u32).max(1)) } else { i } };
    let open = || std::fs::File::open(p).ok().map(std::io::BufReader::new); let take = |f: image::Frames| f.take(240).map_while(Result::ok).map(|f| { let (n, d) = f.delay().numer_denom_ms(); (small(f.into_buffer()), (n as f32 / d.max(1) as f32 / 1000.0).max(0.02)) }).collect::<Vec<_>>();
    let l = match p.extension().map(|e| e.to_string_lossy().to_lowercase()).as_deref() { Some("gif") => open().and_then(|r| GifDecoder::new(r).ok()).map(|d| take(d.into_frames())), Some("webp") => open().and_then(|r| WebPDecoder::new(r).ok()).filter(|d| d.has_animation()).map(|d| take(d.into_frames())), _ => None }.unwrap_or_default();
    if l.is_empty() { crate::art::load(p).map(|i| (small(i), 0.0)).into_iter().collect() } else { l }
}
fn sample(l: Link, s: Arc<Mutex<Stats>>, on: Arc<AtomicBool>) {
    use sysinfo::{Disks, Networks, System}; let (Ok(mut y), Ok(mut net)) = (System::new(), Networks::new_with_refreshed_list()) else { return }; let mut disk = 0.0; let mut last = Instant::now();
    for n in 0u64.. { if !on.load(Ordering::Relaxed) { std::thread::sleep(Duration::from_secs(2)); last = Instant::now(); net.refresh(true); continue }
        y.refresh_cpu_usage(); y.refresh_memory(); net.refresh(true); let t = last.elapsed().as_secs_f32().max(0.1); last = Instant::now(); if n.is_multiple_of(60) { disk = Disks::new_with_refreshed_list().iter().flat_map(|d| d.iter()).max_by_key(|d| d.total_space()).map_or(0.0, |d| 1.0 - d.available_space() as f32 / d.total_space().max(1) as f32) } let (mut down, mut up) = (0, 0); for (_, d) in &net { down += d.received(); up += d.transmitted() }
        { let mut s = s.lock().unwrap(); for (k, v) in [("cpu", y.global_cpu_usage() / 100.0), ("memoire", y.used_memory() as f32 / y.total_memory().max(1) as f32), ("disque", disk), ("descente", down as f32 / t), ("montee", up as f32 / t)] { s.values.insert(k, v); let p = s.past.entry(k).or_default(); p.push_back(v); if p.len() > 60 { p.pop_front(); } } } l.ctx.request_repaint(); std::thread::sleep(Duration::from_secs(2)) }
}
pub fn speed(v: f32) -> String { if v >= 1e6 { let s = format!("{:.1} Mo/s", v / 1e6); if crate::i18n::lang() == 1 { s.replace("Mo", "MB") } else { s.replace('.', ",") } } else { format!("{} Ko/s", (v / 1e3).round()) } }
/// « adresse chemin.dans.la.réponse »
fn web(p: &str) -> Option<String> { let (u, path) = p.split_once(' ').unwrap_or((p, "")); if !u.starts_with("https://") { return None } let t = crate::update::agent(10).get(u).call().ok()?.body_mut().with_config().limit(1 << 20).read_to_string().ok()?; if path.is_empty() { return Some(t.trim().chars().take(200).collect()) } let v: serde_json::Value = serde_json::from_str(&t).ok()?; let v = path.split('.').try_fold(&v, |v, k| v.get(k).or_else(|| v.get(k.parse::<usize>().ok()?)))?; Some(v.as_str().map_or_else(|| v.to_string(), String::from)) }

impl Bulle {
    pub fn datum(&self, k: &str, more: &str) -> (String, f32) {
        let n = now(); let stat = |k| self.widgets.stats.lock().unwrap().values.get(k).copied().unwrap_or(0.0); let per = |v: f32| (format!("{} %", (v * 100.0).round()), v);
        match k { "heure" => (n.format("%H:%M").to_string(), 0.0), "date" => (day(n.date()), 0.0), "cpu" | "memoire" | "disque" => per(stat(match k { "cpu" => "cpu", "memoire" => "memoire", _ => "disque" })), "descente" | "montee" => { let v = stat(if k == "descente" { "descente" } else { "montee" }); (speed(v), v) }
            "batterie" => self.st.battery.map_or((String::new(), 0.0), |b| per(b.percent as f32 / 100.0)), "volume" => self.st.volume.map_or((String::new(), 0.0), |v| per(v.0)), "musique" => (self.st.media.as_ref().map_or(tr("Rien en lecture").into(), |m| m.title.clone()), 0.0), "wifi" => (self.st.wifi.as_ref().and_then(|w| w.1.clone()).unwrap_or(tr("Non connecté").into()), 0.0),
            "fiches" => (self.cards.due(None, n).len().to_string(), 0.0), "taches" => (self.todos.list.iter().filter(|t| t.done.is_none()).count().to_string(), 0.0), "evenement" => (self.todos.list.iter().filter(|t| t.done.is_none() && t.due.is_some_and(|d| d > n)).min_by_key(|t| t.due).map_or(tr("Rien de prévu").into(), |t| format!("{} · {}", t.title, crate::plan::near(t.due.unwrap(), n))), 0.0),
            "rebours" => { let d = chrono::NaiveDate::parse_from_str(more.trim(), "%d/%m/%Y").ok(); (d.map_or("?".into(), |d| { let k = (d - n.date()).num_days().max(0); trf(if k == 1 { "{} jour" } else { "{} jours" }, &[&k]) }), 0.0) }
            "web" => { let old = self.widgets.web.lock().unwrap().get(more).cloned(); if old.as_ref().is_none_or(|o| o.0.elapsed().as_secs() > 900) { let (w, k) = (self.widgets.web.clone(), more.to_string()); w.lock().unwrap().insert(k.clone(), (Instant::now(), old.as_ref().map_or("…".into(), |o| o.1.clone()))); self.job(move |l| { let v = web(&k).unwrap_or(tr("indisponible").into()); w.lock().unwrap().insert(k, (Instant::now(), v)); l.ctx.request_repaint() }) } (old.map_or("…".into(), |o| o.1), 0.0) } _ => (String::new(), 0.0) }
    }
    fn act(&mut self, s: &str) { let s = if s == "Fiches de révision" { "Fiches" } else { s }; if let Some(a) = crate::search::named(s) { crate::search::run(self, a) } }
    pub fn add_image(&mut self, p: PathBuf) { let mut w = Widget { name: p.file_stem().map_or(String::new(), |n| n.to_string_lossy().into()), ..Default::default() }; let Some((iw, ih)) = image::image_dimensions(&p).ok().or_else(|| crate::art::load(&p).map(|i| i.dimensions())) else { return self.say("croix", tr("Cette image ne s'ouvre pas.")) }; let k = 260.0 / iw.max(ih).max(1) as f32; w.w = iw as f32 * k; w.h = ih as f32 * k;
        // Une copie est gardée : le widget survit si l'original est déplacé.
        let to = store::sub("Images").join(format!("{}.{}", w.id, p.extension().map_or("png".into(), |e| e.to_string_lossy().to_lowercase()))); if self.fake { w.image = p.to_string_lossy().into() } else if std::fs::copy(&p, &to).is_ok() { w.image = to.to_string_lossy().into() } else { return self.say("croix", tr("Cette image ne s'ouvre pas.")) } w.clean(); self.widgets.list.push(w); self.widgets.save() }
    fn remove_widget(&mut self, id: u64) { if let Some(i) = self.widgets.list.iter().position(|w| w.id == id) { let w = self.widgets.list.remove(i); if !w.image.is_empty() && Path::new(&w.image).starts_with(store::dir()) { let _ = std::fs::remove_file(&w.image); } self.widgets.frames.remove(&id); self.widgets.save() } }
}
pub fn draw(b: &mut Bulle, ui: &mut Ui, w: &Widget) {
    let p = ui::pal(ui.ctx()); let r = ui.max_rect();
    if !w.image.is_empty() {
        let c = ui.ctx().clone(); let size = (w.w.max(w.h) * c.pixels_per_point()) as u32; let f = b.widgets.frames.entry(w.id).or_insert_with(|| { let l = frames(Path::new(&w.image), size.clamp(64, 1200)); (!l.is_empty()).then(|| Arc::new(l.iter().map(|(i, t)| (c.load_texture("widget", ui::color(i), TextureOptions::LINEAR), *t)).collect())) }).clone();
        let Some(f) = f else { ui.painter().rect_filled(r, 14.0, p.panel); return ui::empty(ui, "image", tr("Image introuvable")) }; let all: f32 = f.iter().map(|x| x.1).sum(); let mut t = if all > 0.0 { ui.input(|i| i.time) as f32 % all } else { 0.0 }; let mut k = 0; while k + 1 < f.len() && t >= f[k].1 { t -= f[k].1; k += 1 } if f.len() > 1 { ui.ctx().request_repaint_after(Duration::from_secs_f32((f[k].1 - t).max(0.01))) }
        ui.painter().add(epaint::RectShape::filled(r, 14.0, Color32::WHITE).with_texture(f[k].0.id(), ui::UV)); return
    }
    ui.painter().rect(r, 16.0, p.panel.gamma_multiply(0.92), Stroke::new(1.0, p.line), StrokeKind::Inside); let mut act = None;
    let lay = if w.center { Layout::top_down(Align::Center) } else { Layout::top_down(Align::Min) }; ui.scope_builder(UiBuilder::new().max_rect(r.shrink(14.0)).layout(lay), |ui| { ui.set_clip_rect(r.shrink(4.0)); ui.spacing_mut().item_spacing.y = 5.0;
        for x in &w.blocks { let c = hex(&x.couleur).unwrap_or(p.text); let wide = ui.available_width(); match x.genre.as_str() {
            "texte" => { ui.add(Label::new(RichText::new(tr(&x.valeur)).size(x.taille).color(hex(&x.couleur).unwrap_or(p.soft))).truncate()); } "donnee" => { let r = ui.add(Label::new(RichText::new(b.datum(&x.valeur, &x.precision).0).font(if x.taille > 18.0 { bold(x.taille) } else { FontId::proportional(x.taille) }).color(c)).truncate().sense(if x.action.is_empty() { Sense::hover() } else { Sense::click() })); if r.clicked() { act = Some(x.action.clone()) } }
            "barre" => { let v = b.datum(&x.valeur, &x.precision).1.clamp(0.0, 1.0); let (r, _) = ui.allocate_exact_size(vec2(wide, 7.0), Sense::hover()); ui.painter().rect_filled(r, 4.0, p.line); ui.painter().rect_filled(Rect::from_min_size(r.min, vec2(r.width() * v, 7.0)), 4.0, hex(&x.couleur).unwrap_or(p.accent)); }
            "courbe" => { let (r, _) = ui.allocate_exact_size(vec2(wide, (x.taille * 1.6).max(18.0)), Sense::hover()); let s = b.widgets.stats.lock().unwrap(); if let Some(l) = s.past.get(x.valeur.as_str()) { let top = l.iter().copied().fold(if x.valeur == "cpu" || x.valeur == "memoire" { 1.0 } else { 1000.0 }, f32::max); let l: Vec<Pos2> = l.iter().enumerate().map(|(i, v)| pos2(r.right() - (l.len() - 1 - i) as f32 * r.width() / 59.0, r.bottom() - 1.0 - v / top * (r.height() - 2.0))).collect(); ui.painter().line(l, Stroke::new(1.6, hex(&x.couleur).unwrap_or(p.accent))); } }
            "bouton" => { if ui.button(RichText::new(tr(&x.valeur)).size(x.taille)).clicked() { act = Some(x.action.clone()) } } "ligne" => { ui.separator(); } "symbole" => ui::mark(ui, match x.valeur.as_str() { "hourglass" => "sablier", "clock" => "horloge", "calendar" => "calendrier", "music.note" => "son", "wifi" => "wifi", v => v }, x.taille, c), _ => {} } } });
    if let Some(a) = act { b.act(&a) }
}
pub fn windows(b: &mut Bulle, c: &Context) {
    let need = b.widgets.list.iter().flat_map(|w| &w.blocks).any(|x| matches!(x.valeur.as_str(), "cpu" | "memoire" | "disque" | "descente" | "montee")); b.widgets.on.store(need, Ordering::Relaxed); if need && !b.widgets.sampling { b.widgets.sampling = true; let (s, on) = (b.widgets.stats.clone(), b.widgets.on.clone()); b.job(move |l| sample(l, s, on)) }
    let screen = c.input(|i| i.viewport().monitor_size).unwrap_or(vec2(1280.0, 800.0)); let mut gone = None;
    for i in 0..b.widgets.list.len() {
        let w = b.widgets.list[i].clone(); let id = ViewportId::from_hash_of(("widget", w.id)); let at = pos2(w.x.min(screen.x - 40.0), w.y.min(screen.y - 40.0));
        let v = ViewportBuilder::default().with_title(format!("Widget {}", w.name)).with_app_id("bulle").with_decorations(false).with_transparent(true).with_taskbar(false).with_resizable(false).with_active(false).with_inner_size([w.w, w.h]).with_position(at).with_window_level(if w.front { WindowLevel::AlwaysOnTop } else { WindowLevel::AlwaysOnBottom }).with_window_type(X11WindowType::Utility); let mut moved = None;
        c.show_viewport_immediate(id, v, |ui, _| { let a = ui.interact(ui.max_rect(), Id::unique("fond"), Sense::click_and_drag()); if a.drag_started() { ui.ctx().send_viewport_cmd(ViewportCommand::StartDrag) } a.context_menu(|ui| { if ui.button(tr(if w.front { "Laisser derrière les fenêtres" } else { "Garder devant les fenêtres" })).clicked() { b.widgets.list[i].front = !w.front; b.widgets.save() } if ui.button(tr("Widgets…")).clicked() { b.show(crate::app::Page::Widgets) } if ui.button(tr("Retirer")).clicked() { gone = Some(w.id) } }); draw(b, ui, &w); moved = ui.ctx().input(|i| i.viewport().outer_rect).map(|r| r.min) });
        // La place est gardée une fois le widget lâché, pas à chaque pixel.
        if let Some(m) = moved && m.distance(at) > 1.5 { b.widgets.list[i].x = m.x.max(0.0); b.widgets.list[i].y = m.y.max(0.0); b.widgets.drop = Some((w.id, Instant::now())) }
    }
    if b.widgets.drop.is_some_and(|d| d.1.elapsed().as_millis() > 800) { b.widgets.drop = None; b.widgets.save() } else if b.widgets.drop.is_some() { c.request_repaint_after(Duration::from_secs(1)) } if let Some(i) = gone { b.remove_widget(i) }
}
pub fn manage(b: &mut Bulle, ui: &mut Ui) {
    let got = Id::unique("choisi"); type Pick = Arc<Mutex<Option<PathBuf>>>; let slot: Pick = ui.data_mut(|d| d.get_temp_mut_or_default::<Pick>(got).clone()); let new = slot.lock().unwrap().take();
    if let Some(p) = new { if p.extension().is_some_and(|e| e == "json") { match std::fs::read_to_string(&p).ok().and_then(|s| parse(&s)) { Some(l) => { b.widgets.list.extend(l); b.widgets.save() } None => b.say("croix", tr("Ce fichier ne contient pas de widget.")) } } else { b.add_image(p) } }
    for p in ui.input(|i| i.raw.dropped_files.iter().map(|f| f.path().to_path_buf()).collect::<Vec<_>>()) { *slot.lock().unwrap() = Some(p) }
    ui::page(ui, |ui| {
        let p = ui::pal(ui.ctx()); let pick = |b: &Bulle, name: &'static str, ext: &'static [&'static str]| { let s = slot.clone(); b.job(move |l| if let Some(p) = rfd::FileDialog::new().add_filter(name, ext).pick_file() { *s.lock().unwrap() = Some(p); l.ctx.request_repaint() }) };
        ui.horizontal(|ui| { if ui::main(ui, tr("Ajouter une image ou un GIF…")).clicked() { pick(b, "Images", &["png", "jpg", "jpeg", "gif", "webp", "bmp", "svg", "ico"]) } if ui.button(tr("Ouvrir un widget partagé…")).clicked() { pick(b, "Widget", &["json"]) } });
        ui::scroll(ui, |ui| {
            if !b.widgets.list.is_empty() { ui::title(ui, tr("Sur le bureau")); let mut gone = None; let mut save = false; for w in &mut b.widgets.list { ui::card(ui, |ui| ui.horizontal(|ui| { ui::mark(ui, if w.image.is_empty() { "widget" } else { "image" }, 18.0, p.accent); ui.add(Label::new(tr(&w.name)).truncate()); ui.with_layout(Layout::right_to_left(Align::Center), |ui| { if ui::round(ui, "corbeille", tr("Retirer"), 26.0, false).clicked() { gone = Some(w.id) } if ui::round(ui, "epingle", tr("Garder devant les fenêtres"), 26.0, w.front).clicked() { w.front = !w.front; save = true } if !w.image.is_empty() { let k = w.h / w.w; let mut x = w.w; if ui.add(Slider::new(&mut x, 60.0..=700.0).show_value(false)).changed() { w.w = x; w.h = (x * k).clamp(40.0, 900.0); save = true } } }) })); } if save { b.widgets.save() } if let Some(i) = gone { b.remove_widget(i) } }
            ui::title(ui, tr("Prêts à poser")); let wide = (ui.available_width() - 10.0) / 2.0; let l = ui.data_mut(|d| d.get_temp_mut_or_insert_with(Id::unique("modeles"), templates).clone()); for two in l.chunks(2) { ui.horizontal(|ui| for w in two { let (r, a) = ui.allocate_exact_size(vec2(wide, 128.0), Sense::click()); let c = Rect::from_center_size(r.center() - vec2(0.0, 10.0), vec2(w.w, w.h).min(vec2(wide - 12.0, 100.0))); ui.painter().rect_filled(r, 12.0, if a.hovered() { p.line } else { p.faint }); preview(ui.painter(), c, w); ui.painter().text(pos2(r.center().x, r.bottom() - 11.0), Align2::CENTER_CENTER, tr(&w.name), FontId::proportional(12.5), p.text); a.widget_info(|| WidgetInfo::labeled(Role::Button, true, tr(&w.name))); if a.clicked() { let mut w = w.clone(); w.id = store::id(); w.x = 60.0 + 30.0 * b.widgets.list.len() as f32; b.widgets.list.push(w); b.widgets.save(); b.say("widget", tr("Widget posé sur le bureau")) } }); }
        });
    });
}
fn preview(q: &Painter, r: Rect, w: &Widget) { let p = ui::pal(q.ctx()); let k = r.height() / w.h; q.rect(r, 10.0, p.panel, Stroke::new(1.0, p.line), StrokeKind::Inside); let mut y = r.top() + 10.0; for b in &w.blocks { let h = (b.taille * k * 1.25).clamp(5.0, 30.0); let c = hex(&b.couleur).unwrap_or(if b.genre == "texte" { p.soft } else { p.text }); if y + h > r.bottom() - 2.0 { break } match b.genre.as_str() { "texte" | "donnee" | "bouton" => { let s = match b.valeur.as_str() { "heure" => "14:32", "date" => "samedi 26", "evenement" => "Rapport", "fiches" => "12", "web" => "1,08", "rebours" => "371 j", "descente" => "2,4 Mo/s", "montee" => "310 Ko/s", s if b.genre == "donnee" => s, s => tr(s) }; let x = if w.center { r.center().x } else { r.left() + 12.0 }; q.with_clip_rect(r).text(pos2(x, y), if w.center { Align2::CENTER_TOP } else { Align2::LEFT_TOP }, s, FontId::proportional((b.taille * k).clamp(7.0, 26.0)), if b.genre == "bouton" { p.accent } else { c }); } "barre" | "courbe" => { let x = Rect::from_min_size(pos2(r.left() + 12.0, y + 2.0), vec2(r.width() - 24.0, 3.5)); q.rect_filled(x, 2.0, p.line); q.rect_filled(Rect::from_min_size(x.min, vec2(x.width() * 0.55, 3.5)), 2.0, p.accent); } _ => {} } y += h + 3.0 } }
#[cfg(test)]
mod tests {
    use super::*;
    #[test] fn modeles() { let l = templates(); assert_eq!(l.len(), 6); assert!(l.iter().all(|w| !w.blocks.is_empty())); assert!(parse("{}").is_none()); assert!(parse("n'importe quoi").is_none()); let w = parse(r#"{"nom":"x","largeur":1e9,"image":"/etc/passwd","blocs":[{"genre":"texte","taille":900}]}"#).unwrap(); assert_eq!((w[0].w, w[0].blocks[0].taille, w[0].image.as_str()), (900.0, 96.0, "")); }
    #[test] fn gif() { let p = std::env::temp_dir().join(format!("bulle-{}.gif", store::id())); { let mut g = image::codecs::gif::GifEncoder::new(std::fs::File::create(&p).unwrap()); for i in 0..3u8 { g.encode_frame(image::Frame::from_parts(image::RgbaImage::from_pixel(80, 40, image::Rgba([i * 80, 0, 0, 255])), 0, 0, image::Delay::from_numer_denom_ms(100, 1))).unwrap() } } let l = frames(&p, 40); assert_eq!(l.len(), 3); assert_eq!((l[0].0.dimensions(), l[0].1), ((40, 20), 0.1)); std::fs::remove_file(p).unwrap(); }
}
