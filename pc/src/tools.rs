//! Copies, minuteurs, notes et calendrier.
use crate::{app::{Bulle, Link, Msg}, i18n::{self, fold, tr, trf}, settings::bold, store, sys, todo::now, ui};
use chrono::{Datelike, Duration, Months, NaiveDate, NaiveDateTime};
use eframe::egui::*;
use serde::{Deserialize, Serialize};
use std::{collections::HashMap, sync::{Arc, atomic::{AtomicBool, Ordering}}};

#[derive(Serialize, Deserialize, Clone, Debug, PartialEq)]
#[serde(default)]
pub struct Clip { pub id: u64, pub text: String, pub pic: String, pub at: NaiveDateTime, pub pin: bool }
impl Default for Clip { fn default() -> Self { Clip { id: store::id(), text: String::new(), pic: String::new(), at: now(), pin: false } } }
#[derive(Serialize, Deserialize, Default)]
#[serde(transparent)]
pub struct Clips { pub list: Vec<Clip>, #[serde(skip)] quiet: bool }
fn erase(c: &Clip) { if !c.pic.is_empty() { let _ = std::fs::remove_file(store::sub("Copies").join(&c.pic)); } }
impl Clips {
    pub fn load() -> Self { store::load("copies") }
    pub fn fake() -> Self { Clips { list: vec![], quiet: true } }
    pub fn save(&self) { if !self.quiet { store::save("copies", self) } }
    /// La plus récente en premier. Une copie déjà connue remonte au lieu d'être en double ; les épinglées ne comptent pas dans la limite.
    pub fn add(&mut self, mut c: Clip, most: usize) {
        if let Some(i) = self.list.iter().position(|o| o.text == c.text && o.pic == c.pic) { c.pin = self.list.remove(i).pin }
        self.list.insert(0, c); let mut n = 0; self.list.retain(|c| { if !c.pin { n += 1 } let keep = c.pin || n <= most; if !keep { erase(c) } keep }); self.save();
    }
    pub fn remove(&mut self, id: u64) { if let Some(i) = self.list.iter().position(|c| c.id == id) { erase(&self.list.remove(i)); self.save() } }
}
/// Suit le presse-papiers. Ce qu'un gestionnaire de mots de passe marque comme secret n'est jamais gardé.
pub fn watch(l: Link, on: Arc<AtomicBool>) {
    if cfg!(target_os = "macos") { return } let Ok(mut c) = arboard::Clipboard::new() else { return }; let mut last = c.get_text().unwrap_or_default();
    loop {
        sys::copied(); if !on.load(Ordering::Relaxed) || sys::secret() { continue }
        if let Ok(t) = c.get_text() { if t != last && !t.trim().is_empty() && t.len() < 200_000 { l.send(Msg::Clip(Clip { text: t.clone(), ..Default::default() })) } last = t; continue }
        if let Ok(i) = c.get_image() && i.width * i.height < 40_000_000 && let Some(p) = image::RgbaImage::from_raw(i.width as u32, i.height as u32, i.bytes.into_owned()) {
            use sha2::{Digest, Sha256}; let name = format!("{:x}.png", Sha256::digest(p.as_raw())); let to = store::sub("Copies").join(&name); if to.exists() || p.save(&to).is_ok() { l.send(Msg::Clip(Clip { pic: name, ..Default::default() })) } last.clear();
        }
    }
}

#[derive(Serialize, Deserialize, Clone, Debug, PartialEq)]
#[serde(default)]
pub struct Timer { pub id: u64, pub name: String, pub end: Option<NaiveDateTime>, pub left: i64, pub total: i64 }
impl Default for Timer { fn default() -> Self { Timer { id: store::id(), name: String::new(), end: None, left: 0, total: 0 } } }
impl Timer {
    pub fn new(name: &str, minutes: f64, now: NaiveDateTime) -> Self { let s = ((minutes * 60.0) as i64).clamp(1, 86_400 * 7); Timer { name: name.trim().into(), end: Some(now + Duration::seconds(s)), left: s, total: s, ..Default::default() } }
    pub fn rest(&self, now: NaiveDateTime) -> i64 { self.end.map_or(self.left, |e| (e - now).num_seconds().max(0)) }
    pub fn toggle(&mut self, now: NaiveDateTime) { if self.end.is_some() { self.left = self.rest(now); self.end = None } else { self.end = Some(now + Duration::seconds(self.left)) } }
    pub fn label(&self) -> String { if self.name.is_empty() { trf("Minuteur de {}", &[&span(self.total)]) } else { self.name.clone() } }
}
pub fn span(s: i64) -> String { if s >= 3600 && s / 60 % 60 == 0 { format!("{} h", s / 3600) } else if s >= 3600 { format!("{} h {:02}", s / 3600, s / 60 % 60) } else if s >= 60 && s % 60 == 0 { format!("{} min", s / 60) } else if s >= 60 { format!("{} min {:02}", s / 60, s % 60) } else { format!("{s} s") } }
pub fn clock(s: i64) -> String { if s >= 3600 { format!("{}:{:02}:{:02}", s / 3600, s / 60 % 60, s % 60) } else { format!("{}:{:02}", s / 60, s % 60) } }
/// Retire les minuteurs finis et rend leur nom.
pub fn ring(l: &mut Vec<Timer>) -> Vec<String> { let n = now(); let done: Vec<String> = l.iter().filter(|t| t.end.is_some_and(|e| e <= n)).map(Timer::label).collect(); if !done.is_empty() { l.retain(|t| t.end.is_none_or(|e| e > n)); } done }

#[derive(Serialize, Deserialize, Clone, Debug, PartialEq)]
#[serde(default)]
pub struct Note { pub id: u64, pub text: String, pub at: NaiveDateTime }
impl Default for Note { fn default() -> Self { Note { id: store::id(), text: String::new(), at: now() } } }
impl Note { pub fn title(&self) -> &str { self.text.lines().map(|l| l.trim().trim_start_matches('#').trim()).find(|l| !l.is_empty()).unwrap_or("") } }

#[derive(Default)]
pub struct State { pub clip: String, pub pics: HashMap<String, Option<TextureHandle>>, pub name: String, pub minutes: String, pub note: Option<u64>, pub find: String, pub lost: Option<Note>, pub touched: bool, pub month: Option<NaiveDate>, pub day: Option<NaiveDate> }
impl Bulle {
    pub fn keep_notes(&self) { if !self.fake { store::save("notes", &self.notes) } }
    pub fn keep_timers(&self) { if !self.fake { store::save("minuteurs", &self.timers) } }
    pub fn timer(&mut self, name: &str, minutes: f64) { let t = Timer::new(name, minutes, now()); self.say("minuteur", trf("{} : c'est parti", &[&t.label()])); self.timers.push(t); self.keep_timers(); }
    /// Remet une copie dans le presse-papiers.
    pub fn copy(&mut self, id: u64) {
        let Some(c) = self.clips.list.iter().find(|c| c.id == id) else { return }; let ctx = self.link.ctx.clone();
        if c.pic.is_empty() { ctx.copy_text(c.text.clone()) } else if let Some(i) = crate::art::load(&store::sub("Copies").join(&c.pic)) { ctx.copy_image(ui::color(&i)) } self.say("coche", tr("Copié"));
    }
    fn picture(&mut self, name: &str) -> Option<TextureHandle> {
        let c = self.link.ctx.clone(); self.tools.pics.entry(name.into()).or_insert_with(|| crate::art::load(&store::sub("Copies").join(name)).map(|i| { let k = (520.0 / i.width().max(1) as f32).min(1.0); let s = image::imageops::thumbnail(&i, (i.width() as f32 * k).max(1.0) as u32, (i.height() as f32 * k).max(1.0) as u32); c.load_texture(name, ui::color(&s), TextureOptions::LINEAR) })).clone()
    }
}
pub fn ago(t: NaiveDateTime, now: NaiveDateTime) -> String { let m = (now - t).num_minutes(); if m < 1 { tr("à l'instant").into() } else if m < 60 { trf("il y a {} min", &[&m]) } else if m < 1440 { trf("il y a {} h", &[&(m / 60)]) } else { i18n::day(t.date()) } }

pub fn clips(b: &mut Bulle, ui: &mut Ui) {
    ui::page(ui, |ui| {
        ui.horizontal(|ui| { ui.add(TextEdit::singleline(&mut b.tools.clip).hint_text(tr("Chercher dans les copies")).desired_width(ui.available_width() - 44.0).margin(vec2(10.0, 7.0))); let on = b.set.clips; if ui::round(ui, if on { "pause" } else { "lecture" }, tr(if on { "Ne plus garder les copies" } else { "Garder les copies" }), 32.0, !on).clicked() { b.set.clips = !on } });
        if !b.set.clips { ui::soft(ui, tr("En pause : ce que tu copies n'est pas gardé.")); }
        let q = fold(&b.tools.clip); let mut l: Vec<Clip> = b.clips.list.iter().filter(|c| q.is_empty() || fold(&c.text).contains(&q)).take(200).cloned().collect(); l.sort_by_key(|c| !c.pin);
        if l.is_empty() { return ui::empty(ui, "copies", tr(if q.is_empty() { "Ce que tu copies apparaîtra ici." } else { "Aucune copie ne correspond." })) }
        let p = ui::pal(ui.ctx()); let n = now(); let mut act: Option<(u8, u64)> = None;
        ui::scroll(ui, |ui| for c in &l {
            let r = ui.scope_builder(UiBuilder::new().sense(Sense::click()).id_salt(c.id), |ui| ui::card(ui, |ui| {
                if c.pic.is_empty() { ui.add(Label::new(RichText::new(c.text.trim().lines().take(4).map(|l| crate::dock::cut(l, 160)).collect::<Vec<_>>().join("\n")).size(13.5)).wrap()); }
                else if let Some(t) = b.picture(&c.pic) { let s = t.resolution_vec2(); let k = (ui.available_width() / s.x).min(140.0 / s.y).min(1.0); ui.image((t.id(), s * k)); }
                ui.horizontal(|ui| { ui.label(RichText::new(ago(c.at, n)).size(11.5).color(p.soft)); ui.with_layout(Layout::right_to_left(Align::Center), |ui| { if ui::round(ui, "corbeille", tr("Supprimer"), 24.0, false).clicked() { act = Some((0, c.id)) } if ui::round(ui, "epingle", tr("Épingler"), 24.0, c.pin).clicked() { act = Some((1, c.id)) } }) });
            })).response; if r.clicked() && act.is_none() { act = Some((2, c.id)) } if r.hovered() { ui.painter().rect_stroke(r.rect, 12.0, Stroke::new(1.0, p.accent), StrokeKind::Inside); }
        });
        match act { Some((0, i)) => b.clips.remove(i), Some((1, i)) => { if let Some(c) = b.clips.list.iter_mut().find(|c| c.id == i) { c.pin = !c.pin } b.clips.save() } Some((_, i)) => b.copy(i), None => {} }
    });
}

pub fn timers(b: &mut Bulle, ui: &mut Ui) {
    ui::page(ui, |ui| {
        let p = ui::pal(ui.ctx()); let n = now(); ui.add(TextEdit::singleline(&mut b.tools.name).hint_text(tr("Nom (facultatif)")).desired_width(f32::INFINITY).margin(vec2(10.0, 7.0)));
        let mut go = None; ui.horizontal_wrapped(|ui| for m in [1, 5, 10, 25, 45] { if ui.button(format!("{m} min")).clicked() { go = Some(m as f64) } });
        ui.horizontal(|ui| { let r = ui.add(TextEdit::singleline(&mut b.tools.minutes).hint_text(tr("Autre durée, en minutes")).desired_width(200.0).margin(vec2(10.0, 7.0))); let v = b.tools.minutes.trim().replace(',', ".").parse::<f64>().ok().filter(|v| *v > 0.0 && v.is_finite()); if ui.add_enabled(v.is_some(), Button::new(tr("Lancer"))).clicked() || (r.lost_focus() && ui.input(|i| i.key_pressed(Key::Enter))) { go = v } });
        if let Some(m) = go { let name = std::mem::take(&mut b.tools.name); b.tools.minutes.clear(); b.timer(&name, m) } ui.separator();
        if b.timers.is_empty() { return ui::empty(ui, "minuteur", tr("Aucun minuteur en cours.")) } ui.ctx().request_repaint_after(std::time::Duration::from_millis(500)); let mut act = None;
        ui::scroll(ui, |ui| for t in &b.timers { ui::card(ui, |ui| {
            let left = t.rest(n); ui.horizontal(|ui| { ui.label(RichText::new(clock(left)).font(bold(26.0)).color(if t.end.is_some() { p.text } else { p.soft })); ui.add_space(6.0); ui.label(t.label());
                ui.with_layout(Layout::right_to_left(Align::Center), |ui| { if ui::tool(ui, "croix", tr("Arrêter")).clicked() { act = Some((t.id, false)) } let on = t.end.is_some(); if ui::tool(ui, if on { "pause" } else { "lecture" }, tr(if on { "Pause" } else { "Reprendre" })).clicked() { act = Some((t.id, true)) } }) });
            let (r, _) = ui.allocate_exact_size(vec2(ui.available_width(), 5.0), Sense::hover()); ui.painter().rect_filled(r, 3.0, p.line); ui.painter().rect_filled(Rect::from_min_size(r.min, vec2(r.width() * left as f32 / t.total.max(1) as f32, 5.0)), 3.0, p.accent);
        }) });
        if let Some((id, pause)) = act { if pause { if let Some(t) = b.timers.iter_mut().find(|t| t.id == id) { t.toggle(n) } } else { b.timers.retain(|t| t.id != id) } b.keep_timers() }
    });
}

pub fn notes(b: &mut Bulle, ui: &mut Ui) {
    let p = ui::pal(ui.ctx()); let n = now();
    Panel::left("liste-notes").exact_size(230.0).resizable(false).show_separator_line(false).frame(Frame::new().fill(p.panel.lerp_to_gamma(p.field, 0.45)).inner_margin(12)).show(ui, |ui| {
        ui.horizontal(|ui| { ui.add(TextEdit::singleline(&mut b.tools.find).hint_text(tr("Chercher")).desired_width(ui.available_width() - 40.0).margin(vec2(8.0, 6.0))); if ui::tool(ui, "plus", tr("Nouvelle note")).clicked() { let x = Note::default(); b.tools.note = Some(x.id); b.tools.find.clear(); b.notes.insert(0, x) } });
        let q = fold(&b.tools.find); ui::scroll(ui, |ui| for x in b.notes.iter().filter(|x| q.is_empty() || fold(&x.text).contains(&q)) {
            let on = b.tools.note == Some(x.id); let (r, a) = ui.allocate_exact_size(vec2(ui.available_width(), 46.0), Sense::click()); if on || a.hovered() { ui.painter().rect_filled(r, 9.0, if on { p.accent.gamma_multiply(0.3) } else { p.faint }); }
            let t = if x.title().is_empty() { tr("Note vide") } else { x.title() }; ui::cut(ui.painter(), r.min + vec2(9.0, 6.0), t, FontId::proportional(13.5), p.text, r.width() - 18.0); ui.painter().text(r.min + vec2(9.0, 26.0), Align2::LEFT_TOP, ago(x.at, n), FontId::proportional(11.0), p.soft); a.widget_info(|| WidgetInfo::selected(Role::Button, true, on, t)); if a.clicked() { b.tools.note = Some(x.id) }
        });
    });
    ui::page(ui, |ui| {
        if let Some(x) = b.tools.lost.clone() { ui.horizontal(|ui| { ui::soft(ui, tr("Note supprimée.")); if ui.button(tr("Annuler")).clicked() { b.tools.note = Some(x.id); b.notes.insert(0, x); b.tools.lost = None; b.keep_notes() } }); }
        if b.tools.note.is_none() { b.tools.note = b.notes.first().map(|x| x.id) } let Some(i) = b.notes.iter().position(|x| Some(x.id) == b.tools.note) else { return ui::empty(ui, "note", tr("Crée une note avec le bouton +.")) };
        let mut gone = false; ui.horizontal(|ui| { let w = b.notes[i].text.split_whitespace().count(); ui::soft(ui, trf(if w > 1 { "{} mots" } else { "{} mot" }, &[&w])); ui.with_layout(Layout::right_to_left(Align::Center), |ui| { if ui::tool(ui, "corbeille", tr("Supprimer la note")).clicked() { gone = true } if ui::tool(ui, "copies", tr("Copier la note")).clicked() { ui.ctx().copy_text(b.notes[i].text.clone()) } }) });
        let size = ui.available_size(); let r = ScrollArea::vertical().show(ui, |ui| ui.add_sized(size, TextEdit::multiline(&mut b.notes[i].text).hint_text(tr("Écris ici…")).margin(vec2(12.0, 10.0)).font(FontId::proportional(15.0)))).inner;
        if r.changed() { b.notes[i].at = n; b.tools.touched = true } if b.tools.touched && !r.has_focus() || (b.tools.touched && ui.input(|i| i.time as u64).is_multiple_of(5)) { b.tools.touched = false; b.keep_notes() }
        if gone { b.tools.lost = Some(b.notes.remove(i)); b.tools.note = None; b.keep_notes() }
    });
}

pub fn calendar(b: &mut Bulle, ui: &mut Ui) {
    ui::page(ui, |ui| {
        let p = ui::pal(ui.ctx()); let today = now().date(); let m = b.tools.month.unwrap_or(today).with_day(1).unwrap(); let l = i18n::lang() as usize; let mut to = m;
        ui.horizontal(|ui| { let s = i18n::MONTHS[l][m.month0() as usize]; let mut c = s.chars(); ui.label(RichText::new(format!("{}{} {}", c.next().map(|c| c.to_uppercase().to_string()).unwrap_or_default(), c.as_str(), m.year())).font(bold(18.0)));
            ui.with_layout(Layout::right_to_left(Align::Center), |ui| { if ui::tool(ui, "droite", tr("Mois suivant")).clicked() { to = m + Months::new(1) } if ui.button(tr("Aujourd'hui")).clicked() { to = today; b.tools.day = Some(today) } if ui::tool(ui, "gauche", tr("Mois précédent")).clicked() { to = m - Months::new(1) } }) }); b.tools.month = Some(to);
        let w = ui.available_width() / 7.0; let (r, _) = ui.allocate_exact_size(vec2(w * 7.0, 24.0), Sense::hover()); for i in 0..7 { ui.painter().text(pos2(r.left() + w * (i as f32 + 0.5), r.center().y), Align2::CENTER_CENTER, i18n::DAYS[l][i].chars().take(3).collect::<String>(), FontId::proportional(11.5), p.soft); }
        let first = m - Duration::days(m.weekday().num_days_from_monday() as i64); let (r, _) = ui.allocate_exact_size(vec2(w * 7.0, 36.0 * 6.0), Sense::hover());
        for i in 0..42 { let d = first + Duration::days(i); let c = Rect::from_min_size(r.min + vec2(w * (i % 7) as f32, 36.0 * (i / 7) as f32), vec2(w, 36.0)); let a = ui.interact(c, Id::unique(("jour", d)), Sense::click()); a.widget_info(|| WidgetInfo::labeled(Role::Button, true, i18n::day(d))); let on = b.tools.day == Some(d); let q = ui.painter();
            if d == today { q.circle_filled(c.center(), 15.0, p.accent); } else if on || a.hovered() { q.circle_filled(c.center(), 15.0, p.line); } q.text(c.center(), Align2::CENTER_CENTER, d.day(), FontId::proportional(13.5), if d == today { p.on() } else if d.month() == m.month() { p.text } else { p.soft.gamma_multiply(0.6) });
            if b.todos.list.iter().any(|t| t.done.is_none() && t.due.is_some_and(|x| x.date() == d)) { q.circle_filled(c.center() + vec2(0.0, 13.0), 2.0, if d == today { p.on() } else { p.accent }); } if a.clicked() { b.tools.day = Some(d) } }
        ui.separator(); let d = b.tools.day.unwrap_or(today); ui::title(ui, &i18n::day(d)); let l: Vec<_> = b.todos.list.iter().filter(|t| t.due.is_some_and(|x| x.date() == d)).cloned().collect(); if l.is_empty() { ui::soft(ui, tr("Rien de prévu ce jour-là.")); }
        ui::scroll(ui, |ui| for t in l { ui.horizontal(|ui| { ui::mark(ui, if t.done.is_some() { "tache" } else { "rond" }, 16.0, ui::hue(&t.project)); ui.label(t.title); ui::soft(ui, t.due.map(|x| x.format("%H:%M").to_string()).unwrap_or_default()); }); });
    });
}
#[cfg(test)]
mod tests {
    use super::*;
    #[test] fn copies() { let mut c = Clips::fake(); for t in ["a", "b", "c", "a"] { c.add(Clip { text: t.into(), ..Default::default() }, 2) } assert_eq!(c.list.iter().map(|c| c.text.as_str()).collect::<Vec<_>>(), ["a", "c"]); c.list[1].pin = true; for t in ["d", "e", "f"] { c.add(Clip { text: t.into(), ..Default::default() }, 2) } assert_eq!(c.list.iter().map(|c| c.text.as_str()).collect::<Vec<_>>(), ["f", "e", "c"]); c.add(Clip { text: "c".into(), ..Default::default() }, 2); assert!(c.list[0].pin); }
    #[test] fn minuteurs() { let n = now(); let mut t = Timer::new(" thé ", 1.5, n); assert_eq!((t.rest(n), t.label().as_str()), (90, "thé")); t.toggle(n + Duration::seconds(30)); assert_eq!(t.rest(n + Duration::seconds(500)), 60); t.toggle(n + Duration::seconds(500)); assert_eq!(t.rest(n + Duration::seconds(510)), 50); let mut l = vec![Timer { end: Some(n - Duration::seconds(1)), name: "x".into(), ..Default::default() }, Timer { left: 5, ..Default::default() }]; assert_eq!(ring(&mut l), ["x"]); assert_eq!(l.len(), 1); assert_eq!((clock(3725), clock(65), span(5400), span(300)), ("1:02:05".into(), "1:05".into(), "1 h 30".into(), "5 min".into())); }
    #[test] fn titre_note() { assert_eq!(Note { text: "\n\n## Courses\npain".into(), ..Default::default() }.title(), "Courses"); }
}
