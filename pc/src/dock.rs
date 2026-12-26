//! Le dock : apps, dossiers, corbeille et état du PC, avec la loupe.
use crate::{app::{Ask, Bulle, Page}, i18n::{self, fold, tr, trf}, settings::{Pal, bold, hex}, sys::{self, App, Track}, ui::{self, glyph}};
use eframe::egui::{self, *};
use std::{collections::HashMap, path::Path, sync::atomic::Ordering, time::{Duration, Instant}};

pub const HEAD: f32 = 420.0;
#[derive(Default)]
pub struct Dock { pub hidden: bool, pub right: f32, pub top: f32, base: Option<Rect>, placed: Option<(Pos2, Vec2)>, pass: Option<bool>, jump: HashMap<String, Instant>, drag: Option<(String, f32)>, reserved: Option<u32>, away: Option<Instant>, pub bar: Option<Rect>, pub menu: bool }
impl Dock { pub fn bounce(&mut self, id: &str) { self.jump.insert(id.into(), Instant::now()); } }
#[derive(Clone, PartialEq, Debug)]
enum Item { Search, App(String), Folder(String), Trash, Bar, Media, Wifi, Sound, Battery, Clock }

/// Au premier lancement : un navigateur, les fichiers, le courriel, la musique et un terminal, s'ils existent.
pub fn first(l: &[App]) -> Vec<String> {
    let kinds: [&[&str]; 6] = [&["explorer.exe", "nautilus", "nemo", "dolphin", "thunar", "pcmanfm"], &["firefox", "firefox.exe", "msedge.exe", "chrome.exe", "google-chrome", "chromium", "brave", "brave-browser"], &["thunderbird", "thunderbird.exe", "outlook", "geary", "evolution"], &["spotify", "rhythmbox", "elisa", "microsoft.zunemusic"], &["code", "code.exe", "gedit", "gnome-text-editor", "kate", "xed", "notepad"], &["windowsterminal", "gnome-terminal", "konsole", "ptyxis", "xfce4-terminal", "org.gnome.console"]];
    kinds.iter().filter_map(|k| k.iter().find_map(|k| l.iter().find(|a| a.keys.iter().any(|x| x == k || (x.contains(k) && x.contains('!'))))).map(|a| a.id.clone())).collect()
}
impl Bulle {
    fn items(&self) -> Vec<Item> {
        let mut v = vec![Item::Search]; v.extend(self.set.pinned.iter().filter(|p| self.app(p).is_some()).cloned().map(Item::App));
        if self.set.all_apps { for w in &self.st.windows { if let Some(a) = self.owner(w) { let i = Item::App(a.id.clone()); if !v.contains(&i) { v.push(i) } } } }
        v.push(Item::Bar); v.extend(self.set.folders.iter().filter(|f| self.fake || Path::new(f).exists()).cloned().map(Item::Folder)); v.push(Item::Trash); v.push(Item::Bar);
        if self.set.media && self.st.media.is_some() { v.push(Item::Media) } if self.st.wifi.is_some() { v.push(Item::Wifi) } if self.st.volume.is_some() { v.push(Item::Sound) } if self.st.battery.is_some() { v.push(Item::Battery) } v.push(Item::Clock); v
    }
}
fn grows(i: &Item) -> bool { matches!(i, Item::Search | Item::App(_) | Item::Folder(_) | Item::Trash) }
/// Agrandissement d'une icône selon la distance du pointeur, en nombre d'icônes : douce au bord, pleine au centre.
pub fn swell(d: f32, most: f32) -> f32 { if d.abs() >= 2.6 { 1.0 } else { 1.0 + most * (0.5 + 0.5 * (d / 2.6 * std::f32::consts::PI).cos()) } }

pub fn ui(b: &mut Bulle, ui: &mut Ui) {
    let c = ui.ctx().clone(); let p = Pal::of(&b.set); let whole = ui.max_rect(); let now = chrono::Local::now().naive_local(); let items = b.items();
    // Une fenêtre en plein écran passe devant : le dock s'efface.
    let menu = b.dock.menu; let near = b.near.load(Ordering::Relaxed) || b.fake; let full = b.st.windows.iter().any(|w| w.full && w.active); let busy = menu || b.dock.drag.is_some() || b.open.iter().any(|o| o.0 == Page::Control);
    if near || busy { b.dock.away = None } else if b.dock.away.is_none() { b.dock.away = Some(Instant::now()) } let gone = b.dock.away.is_some_and(|t| t.elapsed() > Duration::from_millis(450));
    if b.set.hide && !gone { c.request_repaint_after(Duration::from_millis(150)) }
    let shown = !(b.dock.hidden || (full && !near) || (b.set.hide && gone)); let slide = c.animate_bool_with_time_and_easing(Id::unique("glisse"), shown, 0.22, egui::emath::easing::cubic_out);

    let clock = if b.set.seconds { now.format("%H:%M:%S").to_string() } else { now.format("%H:%M").to_string() }; let date = { use chrono::Datelike; format!("{} {}", i18n::DAYS[i18n::lang() as usize][now.weekday().num_days_from_monday() as usize].chars().take(3).collect::<String>(), now.day()) };
    let mut size = b.set.size; let gap = b.set.gap;
    let (number, seconds) = (b.set.battery_number, b.set.seconds); let width = move |i: &Item, s: f32| match i { Item::Bar => 9.0, Item::Media => 84.0, Item::Wifi | Item::Sound => 26.0, Item::Battery => if number { 58.0 } else { 32.0 }, Item::Clock => if seconds { 74.0 } else { 56.0 }, _ => s };
    let total = |s: f32| items.iter().map(|i| width(i, s)).sum::<f32>() + gap * (items.len() - 1) as f32; let room = whole.width() - 60.0;
    // Trop d'apps pour l'écran : tout rétrécit, sans descendre sous une taille lisible.
    let many = items.iter().filter(|i| grows(i)).count() as f32; let over = total(size) + many.min(5.0) * size * b.set.magnify * 0.5 - room; if over > 0.0 { size = (size - over / many).max(24.0) }
    let pad = 9.0; let bottom = whole.bottom() - 8.0 + (1.0 - slide) * (size + pad * 2.0 + 14.0); let tall = size + pad * 2.0;
    let mouse = ui.input(|i| i.pointer.hover_pos()).filter(|m| near && m.y > bottom - tall - 6.0 && m.y < bottom + 9.0); let base = whole.center().x - total(size) / 2.0;
    let over_bar = mouse.is_some_and(|m| m.x > base - 14.0 && m.x < base + total(size) + 14.0) && !menu; let k = c.animate_bool_with_time(Id::unique("loupe"), over_bar, 0.13) * b.set.magnify; let at = mouse.map(|m| m.x).unwrap_or_else(|| c.data(|d| d.get_temp(Id::unique("souris"))).unwrap_or(0.0)); c.data_mut(|d| d.insert_temp(Id::unique("souris"), at));
    let mut x = base; let scale: Vec<f32> = items.iter().map(|i| { let w = width(i, size); let s = if grows(i) { swell((at - x - w / 2.0) / (size + gap), k) } else { 1.0 }; x += w + gap; s }).collect();
    let wide: f32 = items.iter().zip(&scale).map(|(i, s)| width(i, size) * s).sum::<f32>() + gap * (items.len() - 1) as f32; let mut x = whole.center().x - wide / 2.0; let bar = Rect::from_min_max(pos2(x - 14.0, bottom - tall), pos2(x + wide + 14.0, bottom)); b.dock.bar = Some(bar);
    glass(b, ui.painter(), bar, whole, &p);
    if slide < 0.01 { place(b, &c, whole, bar, shown); return }

    let mut order: Vec<(String, f32)> = vec![]; let mut any = false; let mut label: Option<(f32, f32, String)> = None;
    for (it, s) in items.iter().zip(&scale) {
        let w = width(it, size) * s; let h = if grows(it) { size * s } else { size }; let mut r = Rect::from_min_size(pos2(x, bottom - pad - h), vec2(w, h)); x += w + gap;
        if *it == Item::Bar { ui.painter().line_segment([r.center() - vec2(0.0, size * 0.32), r.center() + vec2(0.0, size * 0.32)], Stroke::new(1.0, p.line)); continue }
        if let Item::App(id) = it { if let Some(t) = b.dock.jump.get(id) { let e = t.elapsed().as_secs_f32(); if e < 1.2 { r = r.translate(vec2(0.0, -((e / 0.6 * std::f32::consts::PI).sin().abs()) * size * 0.35 * (1.2 - e))); c.request_repaint() } } }
        let name = match it { Item::Search => tr("Recherche").to_string(), Item::App(id) => b.app(id).map(|a| a.name.clone()).unwrap_or_default(), Item::Folder(f) => Path::new(f).file_name().map_or(f.clone(), |n| n.to_string_lossy().into()), Item::Trash => if b.st.trash > 0 { trf("Corbeille ({})", &[&b.st.trash]) } else { tr("Corbeille").into() },
            Item::Wifi => b.st.wifi.as_ref().map_or(String::new(), |w| match w { (false, _) => tr("Wi-Fi coupé").into(), (_, Some(n)) => n.clone(), _ => tr("Non connecté").into() }), Item::Sound => b.st.volume.map_or(String::new(), |v| if v.1 { tr("Son coupé").into() } else { trf("Son : {} %", &[&(v.0 * 100.0).round()]) }), Item::Battery => battery_text(b), Item::Media => b.st.media.as_ref().map_or(String::new(), |m| if m.artist.is_empty() { m.title.clone() } else { format!("{} · {}", m.title, m.artist) }), Item::Clock => i18n::day(now.date()), Item::Bar => String::new() };
        let id = Id::unique(("dock", format!("{it:?}"))); if *it == Item::Media { media(b, ui, r, &p); if ui.rect_contains_pointer(r) { label = Some((r.center().x, r.top(), name)) } continue }
        let a = ui.interact(r.expand2(vec2(gap / 2.0, 4.0)), id, Sense::click_and_drag()); a.widget_info(|| WidgetInfo::labeled(Role::Button, true, &name)); let q = ui.painter();
        if a.has_focus() { q.rect_stroke(r.expand(3.0), 12.0, Stroke::new(2.0, p.accent), StrokeKind::Outside); }
        match it {
            Item::Search => { q.rect_filled(r, r.width() * 0.24, p.faint); glyph(q, "grille", r.center(), r.width() * 0.56, p.text); if a.clicked() { b.toggle(Page::Search) } }
            Item::App(app) => { any |= app_item(b, ui, &a, app, r, &p, bottom, &mut order); }
            Item::Folder(f) => { q.rect_filled(r, r.width() * 0.24, ui::hue(f).gamma_multiply(0.85)); glyph(q, "dossier", r.center(), r.width() * 0.58, Color32::WHITE); if a.clicked() { sys::open(f); } let f = f.clone(); any |= a.context_menu(|ui| { inside(ui, &f); ui.separator(); if ui.button(tr("Retirer du dock")).clicked() { b.set.folders.retain(|x| *x != f) } }).is_some() }
            Item::Trash => { q.rect_filled(r, r.width() * 0.24, p.faint); glyph(q, "corbeille", r.center(), r.width() * 0.58, if b.st.trash > 0 { p.text } else { p.soft }); if a.clicked() { b.job(|_| sys::open_trash()) }
                any |= a.context_menu(|ui| { if ui.button(tr("Ouvrir la corbeille")).clicked() { b.job(|_| sys::open_trash()) } if ui.add_enabled(b.st.trash > 0, Button::new(tr("Vider la corbeille…"))).clicked() { b.show(Page::Control); b.ask = Some(Ask::Trash) } }).is_some() }
            Item::Wifi => { let (n, col) = match &b.st.wifi { Some((true, Some(_))) => ("wifi", p.text), Some((true, None)) => ("wifi", p.soft), _ => ("wifi-non", p.soft) }; glyph(q, n, r.center(), 21.0, col); if a.clicked() { b.toggle(Page::Control) } }
            Item::Sound => { let v = b.st.volume.unwrap_or_default(); glyph(q, if v.1 || v.0 <= 0.0 { "muet" } else if v.0 < 0.5 { "son-bas" } else { "son" }, r.center(), 21.0, p.text); if a.clicked() { b.toggle(Page::Control) } if a.middle_clicked() { mute(b) } let d = ui.input(|i| i.smooth_scroll_delta.y); if a.hovered() && d != 0.0 { volume(b, (v.0 + d * 0.002).clamp(0.0, 1.0)) } }
            Item::Battery => { battery(b, q, r, &p); if a.clicked() { b.toggle(Page::Control) } }
            Item::Clock => { q.text(r.center() - vec2(0.0, 1.0), Align2::CENTER_BOTTOM, &clock, bold(15.0), p.text); q.text(r.center() + vec2(0.0, 2.0), Align2::CENTER_TOP, &date, FontId::proportional(11.5), p.soft); if a.clicked() { b.toggle(Page::Calendar) } }
            Item::Media | Item::Bar => {}
        }
        if a.hovered() || a.has_focus() { label = Some((r.center().x, r.top(), name)) }
    }
    if ui.interact(Rect::from_min_max(bar.min, pos2(bar.left() + 12.0, bar.bottom())).union(Rect::from_min_max(pos2(bar.right() - 12.0, bar.top()), bar.max)).intersect(Rect::from_min_max(bar.min, pos2(bar.left() + 12.0, bar.bottom()))), Id::unique("bord"), Sense::click()).context_menu(|ui| own_menu(b, ui)).is_some() { any = true }
    if let Some((id, x)) = b.dock.drag.clone() { drop_at(b, &id, x, &order); if ui.input(|i| !i.pointer.any_down()) { b.dock.drag = None } }
    if b.set.names && !any && slide > 0.95 && let Some((x, y, s)) = label { let q = ui.painter(); let g = q.layout_no_wrap(s.chars().take(60).collect(), FontId::proportional(13.0), p.text); let r = Rect::from_center_size(pos2(x.clamp(whole.left() + g.size().x / 2.0 + 14.0, whole.right() - g.size().x / 2.0 - 14.0), y - 22.0), g.size() + vec2(20.0, 11.0)); q.rect(r, 10.0, p.panel, Stroke::new(1.0, p.line), StrokeKind::Inside); q.galley(r.min + vec2(10.0, 5.5), g, p.text); }
    let files: Vec<String> = ui.input(|i| i.raw.dropped_files.iter().map(|f| f.path().to_string_lossy().into_owned()).collect()); for f in files { if Path::new(&f).is_dir() && !b.set.folders.contains(&f) { b.set.folders.push(f) } }
    b.dock.menu = any; c.request_repaint_after(if b.set.seconds { Duration::from_millis(1000 - (chrono::Local::now().timestamp_subsec_millis() % 1000) as u64) } else { use chrono::Timelike; Duration::from_secs(60 - now.second().min(59) as u64) });
    place(b, &c, whole, bar, shown);
}

fn glass(b: &Bulle, q: &Painter, bar: Rect, whole: Rect, p: &Pal) {
    let s = &b.set; let r = CornerRadius::same(s.radius.min(bar.height() / 2.0) as u8);
    if s.shadow > 0.0 { q.add(epaint::Shadow { offset: [0, 3], blur: 14, spread: 0, color: Color32::from_black_alpha((s.shadow * 130.0) as u8) }.as_shape(bar, r)); }
    // Verre : le fond d'écran flouté, vu à travers la barre, puis une teinte.
    if let (true, Some(w), Some(base)) = (s.blur, &b.wall, b.dock.base) { let o = base.min; let f = |a: Pos2| pos2((o.x + a.x - whole.left()) / b.dock.screen().x, (o.y + a.y - whole.top()) / b.dock.screen().y); q.add(epaint::RectShape::filled(bar, r, Color32::WHITE).with_texture(w.id(), Rect::from_min_max(f(bar.min), f(bar.max)))); }
    let solid = if b.wall.is_some() && s.blur { 0.30 + s.glass * 0.65 } else { 0.55 + s.glass * 0.42 }; let tone = s.tint.as_deref().and_then(hex).unwrap_or(if s.light { Color32::from_rgb(244, 246, 250) } else { Color32::from_rgb(24, 28, 38) });
    if let Some((a, z)) = s.gradient.as_ref().and_then(|(a, z)| Some((hex(a)?, hex(z)?))) {
        // Dégradé : des tranches fines, arrondies seulement aux deux bouts.
        let n = 40; for i in 0..n { let (t0, t1) = (i as f32 / n as f32, (i + 1) as f32 / n as f32); let cut = Rect::from_x_y_ranges(egui::lerp(bar.x_range().min..=bar.x_range().max, t0)..=egui::lerp(bar.x_range().min..=bar.x_range().max, t1), bar.y_range()); q.with_clip_rect(cut).rect_filled(bar, r, a.lerp_to_gamma(z, (t0 + t1) / 2.0).gamma_multiply(solid)); }
    } else { q.rect_filled(bar, r, tone.gamma_multiply(solid)); }
    let rim = s.rim.as_deref().and_then(hex); q.rect_stroke(bar, r, Stroke::new(1.0, rim.unwrap_or(if s.light { Color32::from_black_alpha(26) } else { Color32::from_white_alpha(46) })), StrokeKind::Inside);
    if rim.is_none() { q.with_clip_rect(Rect::from_min_max(bar.min, pos2(bar.right(), bar.top() + 7.0))).rect_stroke(bar.shrink(1.0), r, Stroke::new(1.0, Color32::from_white_alpha(if s.light { 150 } else { 40 })), StrokeKind::Inside); }
    let _ = p;
}
impl Dock { fn screen(&self) -> Vec2 { self.base.map_or(vec2(1280.0, 800.0), |r| r.max.to_vec2()) } }

fn app_item(b: &mut Bulle, ui: &mut Ui, a: &Response, id: &str, r: Rect, p: &Pal, bottom: f32, order: &mut Vec<(String, f32)>) -> bool {
    let pinned = b.set.pinned.iter().any(|x| x == id); let name = b.app(id).map(|a| a.name.clone()).unwrap_or_default(); let wins: Vec<sys::Win> = b.windows(id).into_iter().cloned().collect(); let q = ui.painter(); let mut at = r;
    if let Some((d, x)) = &b.dock.drag && d == id { at = Rect::from_center_size(pos2(*x, r.center().y - 6.0), r.size()) }
    match b.icon(id) { Some(t) => { q.image(t.id(), at, ui::UV, if a.is_pointer_button_down_on() { Color32::from_gray(190) } else { Color32::WHITE }); } None => ui::tile(q, at.shrink(at.width() * 0.05), &name) }
    if !wins.is_empty() { let on = wins.iter().any(|w| w.active); let c = pos2(r.center().x, bottom - 4.5); if on { q.rect_filled(Rect::from_center_size(c, vec2(12.0, 3.5)), 2.0, p.accent); } else { q.circle_filled(c, 1.9, p.soft); } }
    if pinned { order.push((id.into(), r.center().x)) }
    if pinned && a.drag_started_by(PointerButton::Primary) { b.dock.drag = Some((id.into(), r.center().x)) } if a.dragged() && let Some((_, x)) = &mut b.dock.drag { *x += a.drag_delta().x }
    if a.middle_clicked() { b.launch(id) }
    if a.clicked() { match wins.as_slice() { [] => b.launch(id), [w] => if w.active && !w.hidden { sys::minimize(w.id) } else { sys::activate(w.id) }, l => { let i = l.iter().position(|w| w.active).map_or(0, |i| (i + 1) % l.len()); sys::activate(l[i].id) } } }
    a.context_menu(|ui| {
        ui.set_max_width(300.0); for w in wins.iter().take(12) { if ui.button(cut(&w.title, 42)).clicked() { sys::activate(w.id) } } if !wins.is_empty() { ui.separator(); }
        if ui.button(if wins.is_empty() { tr("Ouvrir") } else { tr("Nouvelle fenêtre") }).clicked() { b.launch(id) }
        if ui.button(if pinned { tr("Retirer du dock") } else { tr("Garder dans le dock") }).clicked() { if pinned { b.set.pinned.retain(|x| x != id) } else { b.set.pinned.push(id.into()) } }
        if !wins.is_empty() && ui.button(if wins.len() > 1 { tr("Fermer toutes les fenêtres") } else { tr("Fermer la fenêtre") }).clicked() { for w in &wins { sys::close(w.id) } } ui.separator(); own_menu(b, ui);
    }).is_some()
}
fn own_menu(b: &mut Bulle, ui: &mut Ui) { for (p, n) in [(Page::Settings, "Réglages de Bulle…"), (Page::Widgets, "Widgets…")] { if ui.button(tr(n)).clicked() { b.show(p) } } if ui.button(tr("Quitter Bulle")).clicked() { ui.ctx().send_viewport_cmd_to(ViewportId::ROOT, ViewportCommand::Close) } }
pub fn cut(s: &str, n: usize) -> String { if s.chars().count() <= n { s.into() } else { s.chars().take(n - 1).collect::<String>() + "…" } }
/// Contenu d'un dossier, les plus récents d'abord. Un fichier caché reste caché.
fn inside(ui: &mut Ui, f: &str) {
    let id = Id::unique(("dossier", f)); let l = ui.data(|d| d.get_temp::<(Instant, Vec<(String, std::path::PathBuf, bool)>)>(id)).filter(|x| x.0.elapsed().as_secs() < 3).unwrap_or_else(|| {
        let mut l: Vec<_> = std::fs::read_dir(f).into_iter().flatten().flatten().filter_map(|e| { let n = e.file_name().to_string_lossy().into_owned(); let m = e.metadata().ok()?; (!n.starts_with('.') && n != "desktop.ini").then(|| (m.modified().ok(), n, e.path(), m.is_dir())) }).collect(); l.sort_by_key(|x| std::cmp::Reverse(x.0)); (Instant::now(), l.into_iter().take(14).map(|x| (x.1, x.2, x.3)).collect()) });
    ui.set_max_width(300.0); if l.1.is_empty() { ui::soft(ui, tr("Ce dossier est vide.")); } for (n, p, dir) in &l.1 { if ui.button(format!("{}{}", cut(n, 38), if *dir { "  ›" } else { "" })).clicked() { sys::open(p); } } ui.data_mut(|d| d.insert_temp(id, l)); ui.separator(); if ui.button(tr("Ouvrir le dossier")).clicked() { sys::open(f); }
}
/// Une icône traînée prend la place de celle qu'elle dépasse.
fn drop_at(b: &mut Bulle, id: &str, x: f32, order: &[(String, f32)]) {
    let Some(i) = order.iter().position(|o| o.0 == id) else { return }; let j = if i > 0 && x < order[i - 1].1 { i - 1 } else if i + 1 < order.len() && x > order[i + 1].1 { i + 1 } else { return };
    let find = |n: &str| b.set.pinned.iter().position(|p| p == n); if let (Some(a), Some(z)) = (find(&order[i].0), find(&order[j].0)) { b.set.pinned.swap(a, z) }
}
pub fn volume(b: &mut Bulle, v: f32) { let m = b.st.volume.is_some_and(|v| v.1); b.st.volume = Some((v, false)); b.job(move |_| { sys::set_volume(v); if m { sys::set_mute(false) } }) }
pub fn mute(b: &mut Bulle) { if let Some(v) = &mut b.st.volume { v.1 = !v.1; let m = v.1; b.job(move |_| sys::set_mute(m)) } }
pub fn track(b: &mut Bulle, t: Track) { if let Some(m) = b.st.media.clone() { if t == Track::Toggle && let Some(x) = &mut b.st.media { x.playing = !x.playing } b.job(move |_| sys::track(&m, t)) } }
fn media(b: &mut Bulle, ui: &mut Ui, r: Rect, p: &Pal) {
    let on = b.st.media.as_ref().is_some_and(|m| m.playing); for (i, (n, tip, t)) in [("precedent", "Précédent", Track::Previous), (if on { "pause" } else { "lecture" }, if on { "Pause" } else { "Lecture" }, Track::Toggle), ("suivant", "Suivant", Track::Next)].into_iter().enumerate() {
        let c = pos2(r.left() + 14.0 + i as f32 * 28.0, r.center().y); let a = ui.interact(Rect::from_center_size(c, vec2(28.0, 34.0)), Id::unique(("musique", i)), Sense::click()); a.widget_info(|| WidgetInfo::labeled(Role::Button, true, tr(tip))); if a.hovered() || a.has_focus() { ui.painter().circle_filled(c, 14.0, p.faint); } glyph(ui.painter(), n, c, if i == 1 { 20.0 } else { 18.0 }, p.text); if a.clicked() { track(b, t) } }
}
pub fn battery_text(b: &Bulle) -> String { let Some(x) = b.st.battery else { return String::new() }; let left = x.minutes.map(|m| format!(" · {} h {:02}", m / 60, m % 60)).unwrap_or_default(); if x.charging { trf("Batterie : {} %, branchée", &[&x.percent]) } else { trf("Batterie : {} %", &[&x.percent]) + &left } }
fn battery(b: &Bulle, q: &Painter, r: Rect, p: &Pal) {
    let Some(x) = b.st.battery else { return }; let o = Rect::from_center_size(pos2(r.left() + 14.0, r.center().y), vec2(24.0, 12.5)); let c = if x.charging { Color32::from_rgb(76, 196, 120) } else if x.percent <= 20 { p.red } else { p.text };
    q.rect_stroke(o, 4.0, Stroke::new(1.3, p.soft), StrokeKind::Inside); q.rect_filled(Rect::from_min_size(pos2(o.right() + 1.0, o.center().y - 2.5), vec2(2.0, 5.0)), 1.0, p.soft); q.rect_filled(Rect::from_min_size(o.min + vec2(2.5, 2.5), vec2((o.width() - 5.0) * x.percent as f32 / 100.0, o.height() - 5.0)), 2.0, c);
    if b.set.battery_number { q.text(pos2(o.right() + 6.0, r.center().y), Align2::LEFT_CENTER, format!("{} %", x.percent), FontId::proportional(12.0), p.text); }
}

/// Pose la fenêtre en bas de l'écran, au-dessus de la barre des tâches, et laisse passer les clics hors du dock.
fn place(b: &mut Bulle, c: &Context, whole: Rect, bar: Rect, shown: bool) {
    if b.fake { return } let Some(m) = c.input(|i| i.viewport().monitor_size) else { return }; let k = c.pixels_per_point(); let d = &mut b.dock;
    let base = *d.base.get_or_insert_with(|| { let low = sys::floor().map_or(m.y, |y| y / k).clamp(m.y * 0.5, m.y); let r = Rect::from_min_max(pos2(0.0, (low - HEAD).max(0.0)), pos2(m.x, low)); Rect::from_min_max(r.min, r.max) });
    if d.placed != Some((base.min, base.size())) { c.send_viewport_cmd(ViewportCommand::InnerSize(base.size())); c.send_viewport_cmd(ViewportCommand::OuterPosition(base.min)); d.placed = Some((base.min, base.size())); }
    let o = base.min.to_vec2() - whole.min.to_vec2(); let real = bar.translate(o); d.right = real.right(); d.top = real.top();
    let live = if shown { real.expand2(vec2(10.0, 6.0)) } else { Rect::from_min_max(pos2(real.left(), base.bottom() - 3.0), pos2(real.right(), base.bottom() + 2.0)) }; *b.zone.lock().unwrap() = Some(Rect::from_min_max((live.min.to_vec2() * k).to_pos2(), (live.max.to_vec2() * k).to_pos2()));
    let pass = !(b.near.load(Ordering::Relaxed) || d.menu || d.drag.is_some()); if d.pass != Some(pass) { d.pass = Some(pass); c.send_viewport_cmd(ViewportCommand::MousePassthrough(pass)); c.request_repaint_after(std::time::Duration::from_millis(30)) }
    let want = if b.set.reserve && !b.set.hide { ((m.y - real.top() + 6.0) * k) as u32 } else { 0 }; if d.reserved.unwrap_or(0) != want && (d.reserved.is_some() || want > 0) { d.reserved = Some(want); let w = (m.x * k) as u32; b.job(move |_| sys::reserve(crate::TITLE, want, 0, w)) }
}
pub fn matches(a: &App, q: &str) -> i32 {
    let (n, q) = (fold(&a.name), fold(q)); if n == q { return 1000 } if n.starts_with(&q) { return 800 - n.len().min(100) as i32 } if n.split([' ', '-', '.']).any(|w| w.starts_with(&q)) { return 600 - n.len().min(100) as i32 } if q.len() > 1 && n.contains(&q) { return 400 }
    if q.len() > 2 && fold(&a.words).split([' ', ';', ',']).any(|w| w.starts_with(&q)) { return 300 } let initials: String = n.split([' ', '-']).filter_map(|w| w.chars().next()).collect(); if q.len() > 1 && initials.starts_with(&q) { return 350 }
    let mut it = n.chars(); if q.len() > 2 && q.chars().all(|c| it.any(|x| x == c)) { 100 } else { 0 }
}
#[cfg(test)]
mod tests {
    use super::*;
    #[test] fn loupe() { assert_eq!(swell(0.0, 0.6), 1.6); assert_eq!(swell(3.0, 0.6), 1.0); assert!((swell(2.59, 0.6) - 1.0).abs() < 0.01); assert!(swell(0.5, 0.6) > swell(1.0, 0.6)); }
    #[test] fn recherche_apps() { let a = |n: &str| App { name: n.into(), words: "Tableur;calcul".into(), ..Default::default() }; let t = |n: &str, q: &str| matches(&a(n), q); assert!(t("Éditeur", "edit") > t("LibreOffice Writer Éditeur", "edit")); assert!(t("Visual Studio Code", "vsc") > 0); assert!(t("LibreOffice Calc", "tabl") > 0); assert_eq!(t("Firefox", "zz"), 0); assert!(t("Firefox", "ffx") > 0); }
}
