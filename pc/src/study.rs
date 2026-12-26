//! Fiches de révision : paquets, révision, écriture, échange avec Anki.
use crate::{app::{Bulle, Msg}, cards::{self, Card}, i18n::{fold, tr, trf}, settings::bold, store, todo::now, ui};
use eframe::egui::*;
use std::collections::HashMap;

#[derive(Default)]
pub struct State { pub deck: Option<String>, pub quiz: Option<(Vec<u64>, usize)>, pub back: bool, pub edit: Option<Card>, pub find: String, pub lost: Option<Card>, pics: HashMap<String, Option<TextureHandle>> }
impl Bulle {
    pub fn keep_cards(&self) { if !self.fake { self.cards.save() } }
    fn sheet(&mut self, n: &str) -> Option<TextureHandle> { let c = self.link.ctx.clone(); if self.study.pics.len() > 40 { self.study.pics.clear() } self.study.pics.entry(n.into()).or_insert_with(|| crate::art::load(&store::sub("Fiches").join(n)).map(|i| c.load_texture(n, ui::color(&if i.width() > 1200 { image::imageops::thumbnail(&i, 1200, 1200 * i.height() / i.width()) } else { i }), TextureOptions::LINEAR))).clone() }
    pub fn import(&self) { self.job(|l| if let Some(p) = rfd::FileDialog::new().add_filter("Anki", &["apkg", "colpkg"]).pick_file() { l.say("fiches", tr("Lecture du paquet…")); l.send(Msg::Anki(cards::read(&p, &store::sub("Fiches")))) }) }
    fn export(&self) { let l: Vec<Card> = self.cards.list.iter().filter(|c| self.study.deck.as_ref().is_none_or(|d| c.deck == *d)).cloned().collect(); let n = self.study.deck.clone().unwrap_or("Bulle".into()).replace(['/', '\\', ':'], "-");
        self.job(move |k| if let Some(p) = rfd::FileDialog::new().set_file_name(format!("{n}.apkg")).add_filter("Anki", &["apkg"]).save_file() { match cards::write(&l.iter().collect::<Vec<_>>(), &p, &store::sub("Fiches"), now()) { Ok(()) => k.say("coche", trf("{} fiches enregistrées", &[&l.len()])), Err(e) => k.say("croix", e) } }) }
}
pub fn ui(b: &mut Bulle, ui: &mut Ui) {
    let p = ui::pal(ui.ctx()); let n = now(); let due = b.cards.due(b.study.deck.as_deref(), n);
    Panel::left("paquets").exact_size(200.0).resizable(false).show_separator_line(false).frame(Frame::new().fill(p.panel.lerp_to_gamma(p.field, 0.45)).inner_margin(12)).show(ui, |ui| {
        ui.horizontal(|ui| { ui::title(ui, tr("Paquets")); ui.with_layout(Layout::right_to_left(Align::Center), |ui| if ui::tool(ui, "bas", tr("Importer un paquet Anki")).clicked() { b.import() }) }); ui.add_space(4.0);
        ui::scroll(ui, |ui| for d in std::iter::once(None).chain(b.cards.decks().into_iter().map(Some)) { let on = b.study.deck == d; let k = b.cards.due(d.as_deref(), n).len(); let (r, a) = ui.allocate_exact_size(vec2(ui.available_width(), 32.0), Sense::click()); if on || a.hovered() { ui.painter().rect_filled(r, 8.0, if on { p.accent.gamma_multiply(0.3) } else { p.faint }); }
            let s = d.as_deref().map_or(tr("Toutes les fiches"), |d| if d.is_empty() { tr("Sans paquet") } else { d }); ui::cut(ui.painter(), pos2(r.left() + 9.0, r.center().y - 9.0), s, FontId::proportional(13.5), p.text, r.width() - 48.0); if k > 0 { ui.painter().text(pos2(r.right() - 9.0, r.center().y), Align2::RIGHT_CENTER, k, bold(12.5), p.accent); } a.widget_info(|| WidgetInfo::selected(Role::Button, true, on, s)); if a.clicked() { b.study.deck = d; b.study.quiz = None } });
    });
    ui::page(ui, |ui| {
        if b.study.edit.is_some() { return editor(b, ui) } if b.study.quiz.is_some() { return quiz(b, ui) }
        ui.horizontal_wrapped(|ui| { if ui.add_enabled_ui(!due.is_empty(), |ui| ui::main(ui, &trf("Réviser ({})", &[&due.len()]))).inner.clicked() { b.study.quiz = Some((due.clone(), 0)); b.study.back = false } if ui.button(tr("Nouvelle fiche")).clicked() { b.study.edit = Some(Card { deck: b.study.deck.clone().unwrap_or_default(), ..Default::default() }) } if ui.add_enabled(!b.cards.list.is_empty(), Button::new(tr("Enregistrer pour Anki…"))).clicked() { b.export() } });
        if let Some(c) = b.study.lost.clone() { ui.horizontal(|ui| { ui::soft(ui, tr("Fiche supprimée.")); if ui.button(tr("Annuler")).clicked() { b.cards.list.push(c); b.study.lost = None; b.keep_cards() } }); }
        ui.add(TextEdit::singleline(&mut b.study.find).hint_text(tr("Chercher une fiche")).desired_width(f32::INFINITY).margin(vec2(10.0, 7.0))); let q = fold(&b.study.find); let l: Vec<&Card> = b.cards.list.iter().filter(|c| b.study.deck.as_ref().is_none_or(|d| c.deck == *d) && (q.is_empty() || fold(&c.front).contains(&q) || fold(&c.back).contains(&q))).collect();
        if l.is_empty() { return ui::empty(ui, "fiches", tr("Écris une fiche ou importe un paquet Anki.")) } let mut open = None;
        // Seules les lignes visibles sont dessinées : un paquet de 20 000 fiches reste fluide.
        ScrollArea::vertical().auto_shrink([false, false]).show_rows(ui, 48.0, l.len(), |ui, rows| for c in &l[rows] { let (r, a) = ui.allocate_exact_size(vec2(ui.available_width() - 6.0, 48.0), Sense::click()); let q = ui.painter(); q.rect_filled(r, 9.0, if a.hovered() { p.line } else { p.faint }); let t = if c.front.is_empty() { tr("Image") } else { &c.front }; ui::cut(q, r.min + vec2(12.0, 6.0), t, FontId::proportional(14.0), p.text, r.width() - 24.0); ui::cut(q, r.min + vec2(12.0, 27.0), &c.back, FontId::proportional(12.0), p.soft, r.width() - 24.0); a.widget_info(|| WidgetInfo::labeled(Role::Button, true, t)); if a.clicked() { open = Some((*c).clone()) } });
        if open.is_some() { b.study.edit = open }
    });
}
fn quiz(b: &mut Bulle, ui: &mut Ui) {
    let Some((l, i)) = b.study.quiz.clone() else { return }; let c = l.get(i).and_then(|x| b.cards.list.iter().find(|c| c.id == *x)).cloned();
    let Some(c) = c else { if i < l.len() { b.study.quiz = Some((l, i + 1)); return } ui::empty(ui, "tache", tr("C'est fini pour aujourd'hui, bravo !")); ui.vertical_centered(|ui| if ui::main(ui, tr("Terminer")).clicked() { b.study.quiz = None }); return };
    ui.horizontal(|ui| { ui::soft(ui, format!("{} / {}", i + 1, l.len())); ui.with_layout(Layout::right_to_left(Align::Center), |ui| if ui::tool(ui, "croix", tr("Arrêter")).clicked() { b.study.quiz = None }) }); let low = 58.0; let h = ui.available_height() - low;
    ui.allocate_ui(vec2(ui.available_width(), h), |ui| ui::card(ui, |ui| { ui.set_height(h - 28.0); ui::scroll(ui, |ui| ui.vertical_centered(|ui| { let back = b.study.back; let mut side = |ui: &mut Ui, t: &str, pic: &str, big: f32| { ui.add_space(14.0); if !t.is_empty() { ui.label(RichText::new(t).size(big)); } if !pic.is_empty() && let Some(x) = b.sheet(pic) { let s = x.resolution_vec2(); ui.image((x.id(), s * (ui.available_width() / s.x).min(300.0 / s.y).min(1.0))); } }; side(ui, &c.front, &c.pic, 22.0); if back { side(ui, &c.back, &c.pic_back, 18.0) } })) }));
    ui.add_space(6.0); let key = |ui: &Ui, k| ui.input(|i| i.key_pressed(k)); let mut g = None;
    if !b.study.back { ui.vertical_centered(|ui| if ui::main(ui, tr("Voir la réponse")).clicked() || key(ui, Key::Space) { b.study.back = true }); } else { ui.columns(4, |col| for (k, (n, x)) in [("Oublié", Key::Num1), ("Difficile", Key::Num2), ("Bien", Key::Num3), ("Facile", Key::Num4)].into_iter().enumerate() { let ui = &mut col[k]; if ui.add_sized([ui.available_width(), 38.0], Button::new(tr(n))).clicked() || key(ui, x) { g = Some(k as u8) } }); }
    if let Some(g) = g { if let Some(x) = b.cards.list.iter_mut().find(|x| x.id == c.id) { x.grade(g, now()) } b.keep_cards(); let mut l = l; if g == 0 { l.push(c.id) } b.study.quiz = Some((l, i + 1)); b.study.back = false }
}
fn editor(b: &mut Bulle, ui: &mut Ui) {
    let Some(mut c) = b.study.edit.clone() else { return }; let p = ui::pal(ui.ctx()); let known = b.cards.list.iter().any(|x| x.id == c.id); let mut end = false; ui::title(ui, tr(if known { "Modifier la fiche" } else { "Nouvelle fiche" }));
    for (n, s, rows) in [(tr("Paquet"), &mut c.deck, 1), (tr("Question"), &mut c.front, 4), (tr("Réponse"), &mut c.back, 5)] { ui::soft(ui, n); ui.add(if rows == 1 { TextEdit::singleline(s) } else { TextEdit::multiline(s).desired_rows(rows) }.desired_width(f32::INFINITY).margin(vec2(10.0, 7.0))); }
    ui.horizontal(|ui| { let ok = !c.front.trim().is_empty() || !c.pic.is_empty(); if ui.add_enabled_ui(ok, |ui| ui::main(ui, tr("Enregistrer"))).inner.clicked() { if let Some(x) = b.cards.list.iter_mut().find(|x| x.id == c.id) { *x = c.clone() } else { b.cards.list.push(c.clone()) } b.keep_cards(); end = true } if ui.button(tr("Annuler")).clicked() { end = true } if known && ui.button(RichText::new(tr("Supprimer")).color(p.red)).clicked() { b.cards.list.retain(|x| x.id != c.id); b.study.lost = Some(c.clone()); b.keep_cards(); end = true } }); b.study.edit = (!end).then_some(c);
}
