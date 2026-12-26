//! La recherche : apps, fichiers, fenêtres, calculs, commandes et copies.
use crate::{app::{Ask, Bulle, Page}, dock::matches, i18n::{fold, tr, trf}, settings::ENGINES, sys::{self, Power}, todo::{Todo, now}, ui};
use eframe::egui::*;
use std::path::{Path, PathBuf};

#[derive(Clone, Debug, PartialEq)]
pub enum Act { App(String), File(PathBuf), Copy(String), Window(u64), Page(Page), Do(Cmd), Web(String), Timer(f64, String), Todo(String), Clip(u64) }
#[derive(Clone, Copy, Debug, PartialEq)]
pub enum Cmd { Shot, Zone, Mute, Wifi, Trash, Desktop, Light, Quit, Power(Power) }
#[derive(Clone, Debug)]
pub struct Hit { pub icon: &'static str, pub title: String, pub sub: String, pub act: Act, pub score: i32 }
#[derive(Default)]
pub struct Search { pub q: String, pub at: usize, seen: Option<(String, usize, usize)>, pub hits: Vec<Hit>, grab: bool }
impl Search { pub fn fresh(&mut self) { *self = Search { grab: true, ..Default::default() } } }

const COMMANDS: [(&str, &str, &str, Act); 23] = [
    ("Centre de contrôle", "son wifi bluetooth volume", "reglages", Act::Page(Page::Control)), ("Copies", "presse-papiers historique coller", "copies", Act::Page(Page::Clips)), ("Minuteurs", "chrono alarme", "minuteur", Act::Page(Page::Timers)), ("Notes", "memo ecrire", "note", Act::Page(Page::Notes)),
    ("Calendrier", "date agenda jour", "calendrier", Act::Page(Page::Calendar)), ("Tâches et projets", "gantt todo planning", "tache", Act::Page(Page::Tasks)), ("Fiches", "anki revision cartes apprendre", "fiches", Act::Page(Page::Cards)), ("Widgets", "gif image bureau", "widget", Act::Page(Page::Widgets)), ("Réglages", "preferences options theme langue", "reglages", Act::Page(Page::Settings)), ("Mise à jour", "version nouveau", "bas", Act::Page(Page::Update)),
    ("Capturer tout l'écran", "screenshot photo", "capture", Act::Do(Cmd::Shot)), ("Capturer une zone", "screenshot photo", "zone", Act::Do(Cmd::Zone)), ("Couper ou remettre le son", "muet silence mute", "muet", Act::Do(Cmd::Mute)), ("Couper ou remettre le Wi-Fi", "internet reseau", "wifi", Act::Do(Cmd::Wifi)), ("Vider la corbeille…", "poubelle", "corbeille", Act::Do(Cmd::Trash)), ("Afficher le bureau", "fenetres reduire", "app", Act::Do(Cmd::Desktop)), ("Passer en clair ou en sombre", "theme mode nuit", "lune", Act::Do(Cmd::Light)),
    ("Verrouiller", "session cadenas", "verrou", Act::Do(Cmd::Power(Power::Lock))), ("Mettre en veille", "dormir", "lune", Act::Do(Cmd::Power(Power::Sleep))), ("Redémarrer…", "reboot", "relance", Act::Do(Cmd::Power(Power::Restart))), ("Éteindre…", "arreter", "marche", Act::Do(Cmd::Power(Power::Off))), ("Fermer la session…", "deconnexion", "sortie", Act::Do(Cmd::Power(Power::Logout))), ("Quitter Bulle", "fermer", "croix", Act::Do(Cmd::Quit))];

/// Commande retrouvée par son nom français (boutons des widgets).
pub fn named(s: &str) -> Option<Act> { COMMANDS.iter().find(|c| c.0 == s).map(|c| c.3.clone()) }
/// « minuteur 10 thé », « 5 min pâtes »
fn timer(q: &str) -> Option<(f64, String)> {
    let w: Vec<&str> = q.split_whitespace().collect(); let named = matches!(fold(w.first()?).as_str(), "minuteur" | "timer" | "temporizador"); let r = &w[named as usize..]; let first = r.first()?; let cut = first.find(|c: char| !c.is_ascii_digit() && c != ',' && c != '.').unwrap_or(first.len());
    let v: f64 = first[..cut].replace(',', ".").parse().ok()?; let (unit, used) = if cut < first.len() { (&first[cut..], 1) } else { (*r.get(1).unwrap_or(&""), 2) };
    let (k, used) = match fold(unit).as_str() { "min" | "mn" | "minute" | "minutes" | "minutos" => (1.0, used), "h" | "heure" | "heures" | "hour" | "hours" => (60.0, used), "s" | "sec" | "secondes" | "seconds" => (1.0 / 60.0, used), _ if named && cut == first.len() => (1.0, 1), _ => return None };
    let name = r.get(used..).unwrap_or(&[]).join(" "); (v > 0.0 && v * k <= 10_080.0 && (named || matches!(fold(unit).as_str(), "min" | "mn" | "minutes") && !["en ", "in ", "to "].iter().any(|x| name.starts_with(x)))).then_some((v * k, name))
}
fn kind(p: &Path) -> &'static str { match p.extension().map(|e| e.to_string_lossy().to_lowercase()).as_deref() { Some("png" | "jpg" | "jpeg" | "gif" | "webp" | "svg" | "heic" | "bmp") => "image", Some("mp3" | "flac" | "ogg" | "wav" | "m4a") => "son", Some("mp4" | "mkv" | "webm" | "avi" | "mov") => "lecture", _ => "fichier" } }

/// Les fichiers des dossiers personnels, sans les dossiers cachés ni ceux des programmes.
pub fn index() -> Vec<PathBuf> { let mut out = vec![]; let home = dirs::home_dir(); for (_, d) in sys::places() { if Some(&d) != home.as_ref() { walk(&d, 0, &mut out) } } out.sort(); out.dedup(); out }
pub fn walk(d: &Path, depth: u8, out: &mut Vec<PathBuf>) {
    if depth > 8 || out.len() >= 80_000 { return }
    for e in std::fs::read_dir(d).into_iter().flatten().flatten() { let n = e.file_name(); let n = n.to_string_lossy(); if n.starts_with(['.', '~', '$']) || matches!(&*n, "node_modules" | "target" | "__pycache__" | "venv" | "desktop.ini" | "Thumbs.db") { continue } let Ok(t) = e.file_type() else { continue }; out.push(e.path()); if t.is_dir() { walk(&e.path(), depth + 1, out) } if out.len() >= 80_000 { return } }
}

pub fn find(b: &Bulle, raw: &str) -> Vec<Hit> {
    let q = raw.trim(); let f = fold(q); let mut l: Vec<Hit> = vec![];
    if q.is_empty() { let mut l: Vec<Hit> = b.set.pinned.iter().filter_map(|i| b.app(i)).take(6).map(|a| Hit { icon: "app", title: a.name.clone(), sub: tr("App").into(), act: Act::App(a.id.clone()), score: 0 }).collect(); l.extend(COMMANDS.iter().take(6).map(|c| command(c, 0))); return l }
    if let Some(a) = crate::calc::answer(q) { l.push(Hit { icon: "calcul", title: a.text, sub: tr("Entrée pour copier").into(), act: Act::Copy(a.copy), score: 3000 }) }
    if let Some((m, n)) = timer(q) { l.push(Hit { icon: "minuteur", title: trf("Lancer un minuteur de {}", &[&crate::tools::span((m * 60.0) as i64)]), sub: n.clone(), act: Act::Timer(m, n), score: 2500 }) }
    if let Some((w, r)) = q.split_once(' ') && matches!(fold(w).as_str(), "tache" | "todo" | "task" | "tarea") && !r.trim().is_empty() { let t = Todo::parse(r, now()); l.push(Hit { icon: "tache", title: trf("Ajouter la tâche « {} »", &[&t.title]), sub: t.due.map_or(String::new(), |d| format!("{} {}", crate::i18n::day(d.date()), d.format("%H:%M"))), act: Act::Todo(r.into()), score: 2600 }) }
    l.extend(b.apps.iter().filter_map(|a| { let s = matches(a, q); (s > 0).then(|| Hit { icon: "app", title: a.name.clone(), sub: tr("App").into(), act: Act::App(a.id.clone()), score: s + if b.set.pinned.contains(&a.id) { 60 } else { 20 } }) }));
    if f.chars().count() > 1 {
        l.extend(COMMANDS.iter().filter_map(|c| { let (n, w) = (fold(tr(c.0)), c.1); let s = if n.starts_with(&f) { 560 } else if n.split([' ', '-']).any(|x| x.starts_with(&f)) { 460 } else if w.split(' ').any(|x| x.starts_with(&f)) { 330 } else { 0 }; (s > 0).then(|| command(c, s)) }));
        l.extend(b.st.windows.iter().filter(|w| fold(&w.title).contains(&f)).take(5).map(|w| Hit { icon: "app", title: w.title.clone(), sub: tr("Fenêtre ouverte").into(), act: Act::Window(w.id), score: 380 }));
        l.extend(b.clips.list.iter().filter(|c| !c.text.is_empty() && f.chars().count() > 2 && fold(&c.text).contains(&f)).take(3).map(|c| Hit { icon: "copies", title: crate::dock::cut(c.text.trim(), 90).replace('\n', " "), sub: tr("Copie").into(), act: Act::Clip(c.id), score: 150 }));
        let words: Vec<&str> = f.split_whitespace().collect(); let mut files: Vec<Hit> = b.files.iter().filter_map(|p| { let n = fold(&p.file_name()?.to_string_lossy()); if !words.iter().all(|w| n.contains(w)) { return None } let s = (if n.starts_with(&f) { 340 } else if n.split([' ', '-', '_', '.']).any(|w| w.starts_with(&f)) { 280 } else { 180 }) - n.len().min(80) as i32; Some(Hit { icon: kind(p), title: p.file_name()?.to_string_lossy().into(), sub: p.parent()?.to_string_lossy().into(), act: Act::File(p.clone()), score: s }) }).collect();
        files.sort_by_key(|h| -h.score); files.truncate(20); l.extend(files);
    }
    l.sort_by_key(|h| -h.score); l.truncate(40);
    if q.contains('.') && !q.contains(' ') && (q.starts_with("http://") || q.starts_with("https://") || q.split(['/', '.']).nth(1).is_some_and(|t| t.len() > 1 && t.chars().all(|c| c.is_ascii_alphabetic()))) && crate::calc::answer(q).is_none() { let u = if q.contains("://") { q.to_string() } else { format!("https://{q}") }; l.push(Hit { icon: "globe", title: trf("Ouvrir {}", &[&u]), sub: String::new(), act: Act::Web(u), score: 0 }) }
    let e = ENGINES[b.set.engine as usize]; l.push(Hit { icon: "globe", title: trf("Chercher « {} » sur {}", &[&q, &e.0]), sub: String::new(), act: Act::Web(format!("{}{}", e.1, encode(q))), score: -1 }); l
}
fn command(c: &(&'static str, &str, &'static str, Act), score: i32) -> Hit { Hit { icon: c.2, title: tr(c.0).into(), sub: tr("Commande").into(), act: c.3.clone(), score } }
pub fn encode(s: &str) -> String { s.bytes().map(|b| if b.is_ascii_alphanumeric() || b"-_.~".contains(&b) { (b as char).to_string() } else { format!("%{b:02X}") }).collect() }

pub fn run(b: &mut Bulle, a: Act) {
    b.hide(Page::Search);
    match a {
        Act::App(i) => { let w = b.windows(&i).iter().map(|w| w.id).next(); if let Some(w) = w { sys::activate(w) } else { b.launch(&i) } } Act::File(p) => { if !sys::open(&p) { b.say("croix", tr("Ce fichier ne s'ouvre pas.")) } } Act::Copy(s) => { b.link.ctx.copy_text(s); b.say("coche", tr("Copié")) } Act::Window(w) => sys::activate(w), Act::Page(p) => b.show(p), Act::Web(u) => { sys::open(u); }
        Act::Timer(m, n) => b.timer(&n, m), Act::Clip(i) => b.copy(i), Act::Todo(r) => { let t = Todo::parse(&r, now()); b.say("tache", trf("Tâche ajoutée : {}", &[&t.title])); b.todos.list.push(t); b.keep_todos() }
        Act::Do(c) => match c { Cmd::Shot => b.shot(false), Cmd::Zone => b.shot(true), Cmd::Mute => crate::dock::mute(b), Cmd::Wifi => { let on = b.st.wifi.as_ref().is_some_and(|w| w.0); b.job(move |_| sys::set_wifi(!on)) } Cmd::Trash => { b.show(Page::Control); b.ask = Some(Ask::Trash) } Cmd::Desktop => sys::show_desktop(), Cmd::Light => b.set.light = !b.set.light, Cmd::Quit => b.link.ctx.send_viewport_cmd_to(ViewportId::ROOT, ViewportCommand::Close),
            Cmd::Power(p) => if matches!(p, Power::Lock | Power::Sleep) { b.confirm(Ask::Power(p)) } else { b.show(Page::Control); b.ask = Some(Ask::Power(p)) } },
    }
}
pub fn ui(b: &mut Bulle, ui: &mut Ui) {
    let p = ui::pal(ui.ctx()); let mut go = None;
    CentralPanel::default().frame(Frame::new().fill(p.panel).stroke(Stroke::new(1.0, p.line)).corner_radius(18).inner_margin(14)).show(ui, |ui| {
        let (up, down, enter) = ui.input_mut(|i| (i.consume_key(Modifiers::NONE, Key::ArrowUp), i.consume_key(Modifiers::NONE, Key::ArrowDown), i.key_pressed(Key::Enter)));
        ui.horizontal(|ui| { ui::mark(ui, "recherche", 22.0, p.soft); let r = ui.add(TextEdit::singleline(&mut b.search.q).hint_text(tr("Apps, fichiers, calculs, commandes…")).font(FontId::proportional(20.0)).frame(Frame::NONE).desired_width(f32::INFINITY).margin(vec2(6.0, 6.0))); if std::mem::take(&mut b.search.grab) || !r.has_focus() { r.request_focus() } });
        let key = (b.search.q.clone(), b.apps.len(), b.files.len()); if b.search.seen.as_ref() != Some(&key) { b.search.hits = find(b, &b.search.q); b.search.at = 0; b.search.seen = Some(key) }
        let n = b.search.hits.len(); if n == 0 { return } if down { b.search.at = (b.search.at + 1) % n } if up { b.search.at = (b.search.at + n - 1) % n } ui.separator();
        ui::scroll(ui, |ui| { ui.spacing_mut().item_spacing.y = 2.0; for (i, h) in b.search.hits.clone().iter().enumerate() {
            let on = i == b.search.at; let (r, a) = ui.allocate_exact_size(vec2(ui.available_width(), 42.0), Sense::click()); let q = ui.painter(); if on { q.rect_filled(r, 10.0, p.accent.gamma_multiply(0.32)); } else if a.hovered() { q.rect_filled(r, 10.0, p.faint); }
            let c = Rect::from_center_size(pos2(r.left() + 24.0, r.center().y), Vec2::splat(28.0)); if let Act::App(id) = &h.act { match b.icon(id) { Some(t) => { ui.painter().image(t.id(), c, ui::UV, Color32::WHITE); } None => ui::tile(ui.painter(), c, &h.title) } } else { ui::glyph(ui.painter(), h.icon, c.center(), 21.0, if on { p.text } else { p.soft }); }
            let q = ui.painter(); let w = r.width() - 60.0; let sub = !h.sub.is_empty(); let t = ui::cut(q, pos2(r.left() + 48.0, r.center().y - if sub && matches!(h.act, Act::File(_) | Act::Timer(..) | Act::Todo(_)) { 17.0 } else { 9.0 }), &h.title, FontId::proportional(14.5), p.text, w * 0.78);
            if sub { if matches!(h.act, Act::File(_) | Act::Timer(..) | Act::Todo(_)) { ui::cut(q, pos2(t.left(), r.center().y + 2.0), &h.sub, FontId::proportional(11.5), p.soft, w); } else { q.text(pos2(r.right() - 12.0, r.center().y), Align2::RIGHT_CENTER, &h.sub, FontId::proportional(11.5), p.soft); } }
            a.widget_info(|| WidgetInfo::selected(Role::Button, true, on, &h.title)); if on && (up || down) { a.scroll_to_me(None) } if a.clicked() || (on && enter) { go = Some(h.act.clone()) }
        } });
    });
    if let Some(a) = go { run(b, a) }
}
#[cfg(test)]
mod tests {
    use super::*;
    #[test] fn minuteurs_tapes() { assert_eq!(timer("minuteur 10 thé vert"), Some((10.0, "thé vert".into()))); assert_eq!(timer("5min pâtes"), Some((5.0, "pâtes".into()))); assert_eq!(timer("timer 1,5 h"), Some((90.0, "".into()))); assert_eq!(timer("5 min"), Some((5.0, "".into()))); for x in ["5 km en miles", "10 min en h", "minuteur", "3 h", "minuteur 0", ""] { assert_eq!(timer(x), None, "{x}") } }
    #[test] fn adresse() { assert_eq!(encode("a b&é"), "a%20b%26%C3%A9"); }
    #[test] fn fichiers() { let d = std::env::temp_dir().join(format!("bulle-{}", crate::store::id())); for x in ["a/b", "node_modules/x", ".cache"] { std::fs::create_dir_all(d.join(x)).unwrap() } for x in ["a/b/Rapport.pdf", "node_modules/x/y.js", ".cache/z"] { std::fs::write(d.join(x), "").unwrap() } let mut l = vec![]; walk(&d, 0, &mut l); l.sort(); assert_eq!(l, [d.join("a"), d.join("a/b"), d.join("a/b/Rapport.pdf")]); std::fs::remove_dir_all(d).unwrap(); }
}
