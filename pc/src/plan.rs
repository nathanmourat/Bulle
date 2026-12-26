//! Tâches et projets : liste, diagramme de Gantt et placement des séances.
use crate::{app::Bulle, i18n::{self, day, tr, trf}, settings::bold, todo::{self, Plan, Todo, now}, ui, when};
use chrono::{Datelike, Duration, NaiveDate, NaiveDateTime};
use eframe::egui::*;

#[derive(Clone, Copy, PartialEq, Default)]
pub enum View { #[default] List, Gantt, Place }
#[derive(Default)]
pub struct State { pub new: String, pub view: View, pub project: Option<String>, pub edit: Option<u64>, due: String, start: String, pub plan: Option<Plan>, pub lost: Option<Todo>, pub done: bool, drag: f32 }
impl Bulle {
    pub fn keep_todos(&self) { if !self.fake { self.todos.save() } }
    pub fn edit(&mut self, id: u64) { let s = &mut self.plan; s.edit = Some(id); if let Some(t) = self.todos.list.iter().find(|t| t.id == id) { s.due = t.due.map_or(String::new(), stamp); s.start = t.start.map_or(String::new(), |d| d.format("%d/%m/%Y").to_string()) } }
}
fn stamp(d: NaiveDateTime) -> String { d.format("%d/%m/%Y %H:%M").to_string() }
fn read(s: &str) -> Option<NaiveDateTime> { let s = s.trim(); NaiveDateTime::parse_from_str(s, "%d/%m/%Y %H:%M").ok().or_else(|| when::parse(s, now()).map(|f| if f.all_day { f.at.date().and_hms_opt(18, 0, 0).unwrap() } else { f.at })) }
/// « aujourd'hui 17:00 », « demain », « samedi 3 janvier »
pub fn near(d: NaiveDateTime, now: NaiveDateTime) -> String { let n = (d.date() - now.date()).num_days(); let h = d.format("%H:%M"); match n { 0 => trf("aujourd'hui à {}", &[&h]), 1 => trf("demain à {}", &[&h]), -1 => trf("hier à {}", &[&h]), _ => format!("{} · {h}", day(d.date())) } }

pub fn ui(b: &mut Bulle, ui: &mut Ui) {
    let p = ui::pal(ui.ctx());
    if b.plan.edit.is_some_and(|i| b.todos.list.iter().any(|t| t.id == i)) { Panel::right("tache").exact_size(270.0).resizable(false).show_separator_line(false).frame(Frame::new().fill(p.panel.lerp_to_gamma(p.field, 0.45)).inner_margin(14)).show(ui, |ui| editor(b, ui)); }
    ui::page(ui, |ui| {
        ui.horizontal(|ui| { let r = ui.add(TextEdit::singleline(&mut b.plan.new).hint_text(tr("Rapport vendredi 17h pendant 2h !! #Stage")).desired_width(ui.available_width() - 44.0).margin(vec2(10.0, 8.0))); let go = ui::round(ui, "plus", tr("Ajouter la tâche"), 34.0, true).clicked() || (r.lost_focus() && ui.input(|i| i.key_pressed(Key::Enter)));
            if go && !b.plan.new.trim().is_empty() { let t = Todo::parse(&std::mem::take(&mut b.plan.new), now()); let id = t.id; b.todos.list.push(t); b.keep_todos(); b.edit(id); r.request_focus() } });
        ui.horizontal_wrapped(|ui| { ui::tabs(ui, &mut b.plan.view, &[(View::List, tr("Liste")), (View::Gantt, tr("Gantt")), (View::Place, tr("Placer"))]); let all = b.plan.project.is_none(); if ui.selectable_label(all, tr("Tout")).clicked() { b.plan.project = None }
            for x in b.todos.projects() { let on = b.plan.project.as_deref() == Some(&x); if ui.selectable_label(on, if x.is_empty() { tr("Sans projet") } else { &x }).clicked() { b.plan.project = Some(x) } } });
        if let Some(t) = b.plan.lost.clone() { ui.horizontal(|ui| { ui::soft(ui, trf("« {} » supprimée.", &[&t.title])); if ui.button(tr("Annuler")).clicked() { b.todos.list.push(t); b.plan.lost = None; b.keep_todos() } }); }
        let l: Vec<Todo> = b.todos.list.iter().filter(|t| b.plan.project.as_ref().is_none_or(|p| *p == t.project)).cloned().collect();
        match b.plan.view { View::List => list(b, ui, l), View::Gantt => gantt(b, ui, l), View::Place => placing(b, ui) }
    });
}
fn list(b: &mut Bulle, ui: &mut Ui, mut l: Vec<Todo>) {
    let p = ui::pal(ui.ctx()); let n = now(); let finished = l.iter().filter(|t| t.done.is_some()).count(); if !b.plan.done { l.retain(|t| t.done.is_none()) } l.sort_by_key(|t| (t.done.is_some(), t.due.unwrap_or(NaiveDateTime::MAX), -t.level));
    if l.is_empty() && finished == 0 { return ui::empty(ui, "tache", tr("Rien à faire. Écris une tâche au-dessus.")) } let mut act = None;
    ui::scroll(ui, |ui| {
        ui.spacing_mut().item_spacing.y = 4.0; for t in &l {
            let (r, a) = ui.allocate_exact_size(vec2(ui.available_width(), 46.0), Sense::click()); let on = b.plan.edit == Some(t.id); let q = ui.painter(); q.rect_filled(r, 10.0, if on { p.accent.gamma_multiply(0.25) } else if a.hovered() { p.line } else { p.faint }); a.widget_info(|| WidgetInfo::selected(Role::Button, true, on, &t.title));
            let c = pos2(r.left() + 22.0, r.center().y); let k = ui.interact(Rect::from_center_size(c, Vec2::splat(32.0)), Id::unique(("fait", t.id)), Sense::click()); k.widget_info(|| WidgetInfo::selected(Role::CheckBox, true, t.done.is_some(), trf("Terminer {}", &[&t.title]))); let q = ui.painter(); let h = ui::hue(&t.project);
            if t.done.is_some() { q.circle_filled(c, 9.0, h); ui::glyph(q, "coche", c, 13.0, Color32::WHITE); } else { q.circle(c, 9.0, if k.hovered() { h.gamma_multiply(0.4) } else { Color32::TRANSPARENT }, Stroke::new(1.8, h)); }
            let lock = t.done.is_none() && t.after.iter().any(|x| b.todos.list.iter().any(|o| o.id == *x && o.done.is_none())); ui::cut(q, r.min + vec2(44.0, 6.0), &t.title, FontId::proportional(14.5), if t.done.is_some() || lock { p.soft } else { p.text }, r.width() - 110.0);
            let mut s = vec![]; if !t.project.is_empty() { s.push(t.project.clone()) } if let Some(d) = t.due { s.push(near(d, n)) } if t.minutes > 0 { s.push(crate::tools::span(t.minutes as i64 * 60)) } if lock { s.push(tr("attend une autre tâche").into()) } ui::cut(q, r.min + vec2(44.0, 26.0), &s.join(" · "), FontId::proportional(11.5), if t.late(n) { p.red } else { p.soft }, r.width() - 110.0);
            if t.level > 0 && t.done.is_none() { q.text(pos2(r.right() - 16.0, r.center().y), Align2::RIGHT_CENTER, "!".repeat(t.level as usize), bold(16.0), p.red); } if k.clicked() { act = Some((t.id, true)) } else if a.clicked() { act = Some((t.id, false)) }
        }
        if finished > 0 { ui.add_space(4.0); if ui.button(if b.plan.done { tr("Cacher les tâches finies").to_string() } else { trf("Voir les tâches finies ({})", &[&finished]) }).clicked() { b.plan.done = !b.plan.done } }
    });
    match act { Some((i, true)) => { if let Some(t) = b.todos.get(i) { t.done = if t.done.is_some() { None } else { Some(n) } } b.keep_todos() } Some((i, _)) => b.edit(i), None => {} }
}
fn gantt(b: &mut Bulle, ui: &mut Ui, mut l: Vec<Todo>) {
    let p = ui::pal(ui.ctx()); let n = now(); let today = n.date(); l.sort_by_key(|t| (t.project.is_empty(), t.project.clone(), t.due.unwrap_or(NaiveDateTime::MAX))); if l.is_empty() { return ui::empty(ui, "tache", tr("Aucune tâche dans ce projet.")) }
    let bars = todo::bars(&l, b.set.per_day as f64, n); let a = bars.iter().map(|x| x.start).min().unwrap_or(today).min(today) - Duration::days(1); let z = bars.iter().map(|x| x.end).max().unwrap_or(today).max(today + Duration::days(14)) + Duration::days(2); let days = (z - a).num_days().min(730) as f32; let side = 190.0; let mut act = None;
    ScrollArea::both().auto_shrink([false, false]).show(ui, |ui| {
        let w = ((ui.available_width() - side) / days).max(26.0); let row = 34.0; let top = 40.0; let (r, _) = ui.allocate_exact_size(vec2(side + w * days, (top + row * l.len() as f32 + 8.0).max(ui.available_height())), Sense::hover()); let q = ui.painter().clone(); let x = |d: NaiveDate| r.left() + side + (d - a).num_days() as f32 * w; let mut d = a;
        while d < z && (d - a).num_days() < 730 { let c = Rect::from_min_size(pos2(x(d), r.top() + top), vec2(w, r.height() - top)); if d.weekday().num_days_from_monday() > 4 { q.rect_filled(c, 0.0, p.faint); } q.text(pos2(c.center().x, r.top() + 29.0), Align2::CENTER_CENTER, d.day(), if d == today { bold(12.0) } else { FontId::proportional(11.5) }, if d == today { p.accent } else { p.soft });
            if d.day() == 1 || d == a { q.text(pos2(c.left() + 3.0, r.top() + 10.0), Align2::LEFT_CENTER, i18n::MONTHS[i18n::lang() as usize][d.month0() as usize], bold(12.0), p.text); } d += Duration::days(1) }
        let t = x(today) + w * (n.time() - chrono::NaiveTime::MIN).num_minutes() as f32 / 1440.0; q.line_segment([pos2(t, r.top() + top - 2.0), pos2(t, r.bottom())], Stroke::new(1.5, p.accent)); let spot = |i: usize| r.top() + top + row * (i as f32 + 0.5);
        for (i, (t, k)) in l.iter().zip(&bars).enumerate() {
            let y = spot(i); ui::cut(&q, pos2(r.left() + 4.0, y - 9.0), &t.title, FontId::proportional(13.0), if t.done.is_some() { p.soft } else { p.text }, side - 14.0); let bar = Rect::from_min_max(pos2(x(k.start) + 2.0, y - 10.0), pos2(x(k.end) - 2.0, y + 10.0)); let g = ui.interact(bar, Id::unique(("barre", t.id)), Sense::click_and_drag()); g.widget_info(|| WidgetInfo::labeled(Role::Button, true, &t.title));
            let off = if g.dragged() { b.plan.drag += g.drag_delta().x; (b.plan.drag / w).round() * w } else { 0.0 }; let bar = bar.translate(vec2(off, 0.0)); q.rect_filled(bar, 6.0, ui::hue(&t.project).gamma_multiply(if t.done.is_some() { 0.35 } else { 0.95 })); if k.late || b.plan.edit == Some(t.id) { q.rect_stroke(bar, 6.0, Stroke::new(1.8, if k.late { p.red } else { p.text }), StrokeKind::Outside); }
            for (j, _) in l.iter().enumerate().filter(|(_, o)| t.after.contains(&o.id)) { let (s, e) = (pos2(x(bars[j].end) - 2.0, spot(j)), pos2(bar.left(), y)); let m = pos2(s.x + 5.0, s.y); q.line(vec![s, m, pos2(m.x, e.y), e], Stroke::new(1.3, p.soft)); q.add(Shape::convex_polygon(vec![e, e + vec2(-5.0, -3.5), e + vec2(-5.0, 3.5)], p.soft, Stroke::NONE)); }
            if g.drag_started() { b.plan.drag = 0.0 } if g.drag_stopped() { let m = (b.plan.drag / w).round() as i64; b.plan.drag = 0.0; if m != 0 { act = Some((t.id, Some(k.start + Duration::days(m)))) } } if g.clicked() { act = Some((t.id, None)) } if g.hovered() { ui.set_cursor_icon(CursorIcon::Grab) }
        }
    });
    if let Some((i, d)) = act { if let Some(d) = d { if let Some(t) = b.todos.get(i) { t.start = Some(d) } b.keep_todos() } b.edit(i) }
}
fn placing(b: &mut Bulle, ui: &mut Ui) {
    let p = ui::pal(ui.ctx()); let n = now(); ui::soft(ui, trf("Bulle remplit tes heures libres des deux prochaines semaines, de {} h à {} h, par séances de {} min au plus.", &[&b.set.work_from, &b.set.work_to, &b.set.chunk]));
    ui.horizontal(|ui| { if ui::main(ui, tr("Proposer des séances")).clicked() { b.plan.plan = Some(todo::place(&b.todos.list, &todo::gaps(&b.todos.list, n, b.set.work_from, b.set.work_to, b.set.weekend), b.set.chunk, b.set.rest)) } let some = b.plan.plan.as_ref().is_some_and(|p| !p.pieces.is_empty()); if ui.add_enabled(some, Button::new(tr("Garder ces séances"))).clicked() && let Some(x) = b.plan.plan.take() { for (i, a, z) in x.pieces { if let Some(t) = b.todos.get(i) { t.slots.push((a, z)) } } b.keep_todos() }
        if ui.add_enabled(b.todos.list.iter().any(|t| t.slots.iter().any(|s| s.0 > n)), Button::new(tr("Enlever les séances à venir"))).clicked() { for t in &mut b.todos.list { t.slots.retain(|s| s.0 <= n) } b.plan.plan = None; b.keep_todos() } });
    let mut l: Vec<(NaiveDateTime, NaiveDateTime, u64, bool)> = b.todos.list.iter().filter(|t| t.done.is_none()).flat_map(|t| t.slots.iter().filter(|s| s.1 > n).map(|s| (s.0, s.1, t.id, false))).collect(); if let Some(x) = &b.plan.plan { l.extend(x.pieces.iter().map(|x| (x.1, x.2, x.0, true))); for (ids, s) in [(&x.late, "{} finira après son échéance."), (&x.left, "{} ne tient pas dans ces deux semaines.")] { for i in ids { if let Some(t) = b.todos.list.iter().find(|t| t.id == *i) { ui.label(RichText::new(trf(s, &[&t.title])).color(p.red)); } } } }
    l.sort(); if l.is_empty() { return ui::empty(ui, "calendrier", tr("Aucune séance placée.")) } let mut last = None;
    ui::scroll(ui, |ui| for (a, z, id, new) in l { if last != Some(a.date()) { last = Some(a.date()); ui.add_space(6.0); ui::title(ui, &day(a.date())); } let Some(t) = b.todos.list.iter().find(|t| t.id == id) else { continue }; let (r, _) = ui.allocate_exact_size(vec2(ui.available_width(), 32.0), Sense::hover()); let q = ui.painter(); q.rect_filled(r, 8.0, p.faint); if new { q.rect_stroke(r, 8.0, Stroke::new(1.0, p.accent), StrokeKind::Inside); } q.rect_filled(Rect::from_min_size(r.min + vec2(6.0, 6.0), vec2(4.0, 20.0)), 2.0, ui::hue(&t.project)); q.text(pos2(r.left() + 20.0, r.center().y), Align2::LEFT_CENTER, format!("{} – {}", a.format("%H:%M"), z.format("%H:%M")), FontId::proportional(13.0), p.soft); ui::cut(q, pos2(r.left() + 118.0, r.center().y - 9.0), &t.title, FontId::proportional(14.0), p.text, r.width() - 130.0); });
}
fn editor(b: &mut Bulle, ui: &mut Ui) {
    let Some(i) = b.todos.list.iter().position(|t| Some(t.id) == b.plan.edit) else { return }; let mut t = b.todos.list[i].clone(); let old = t.clone(); let mut close = false; let p = ui::pal(ui.ctx());
    ui.horizontal(|ui| { ui::title(ui, tr("Tâche")); ui.with_layout(Layout::right_to_left(Align::Center), |ui| close = ui::tool(ui, "croix", tr("Fermer")).clicked()) });
    ui::scroll(ui, |ui| {
        let field = |ui: &mut Ui, n: &str, s: &mut String, h: &str| { ui::soft(ui, n); ui.add(TextEdit::singleline(s).hint_text(h.to_string()).desired_width(f32::INFINITY).margin(vec2(8.0, 6.0))) }; field(ui, tr("Titre"), &mut t.title, ""); field(ui, tr("Projet"), &mut t.project, "");
        let when = |ui: &mut Ui, n: &str, s: &mut String, h: &str| -> Option<Option<NaiveDateTime>> { let r = field(ui, n, s, h); let v = read(s); if !s.trim().is_empty() && v.is_none() { ui.label(RichText::new(tr("Je ne comprends pas cette date.")).size(11.5).color(p.red)); } (r.changed() && (v.is_some() || s.trim().is_empty())).then_some(v) };
        if let Some(v) = when(ui, tr("Échéance"), &mut b.plan.due, tr("vendredi 17h")) { t.due = v } if let Some(v) = when(ui, tr("Début"), &mut b.plan.start, tr("lundi")) { t.start = v.map(|v| v.date()) }
        ui::soft(ui, tr("Durée")); ui.add(DragValue::new(&mut t.minutes).range(0..=6000).speed(5).suffix(" min")); ui::soft(ui, tr("Importance")); ui::tabs(ui, &mut t.level, &[(0, tr("Normale")), (1, tr("Haute")), (2, tr("Urgente"))]);
        let others: Vec<(u64, String)> = b.todos.list.iter().filter(|o| o.id != t.id && (t.after.contains(&o.id) || (o.done.is_none() && o.project == t.project && !b.todos.loops(t.id, o.id)))).map(|o| (o.id, o.title.clone())).collect(); if !others.is_empty() { ui::soft(ui, tr("À faire après")); for (o, n) in others { let mut on = t.after.contains(&o); if ui.checkbox(&mut on, crate::dock::cut(&n, 28)).changed() { if on { t.after.push(o) } else { t.after.retain(|x| *x != o) } } } }
        if !t.slots.is_empty() { ui::soft(ui, trf("{} séances placées", &[&t.slots.len()])); } ui.add_space(10.0); if ui.button(RichText::new(tr("Supprimer la tâche")).color(p.red)).clicked() { b.plan.lost = Some(t.clone()); b.todos.remove(t.id); b.plan.edit = None; b.keep_todos() }
    });
    if b.plan.edit.is_some() && t != old { b.todos.list[i] = t; b.keep_todos() } if close { b.plan.edit = None }
}
