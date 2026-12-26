//! Petits éléments d'interface communs.
use crate::settings::{Pal, bold};
use eframe::egui::{self, *};
use std::{collections::HashMap, sync::Arc};

#[derive(Clone)]
struct Kit { glyphs: Arc<HashMap<&'static str, TextureHandle>>, pal: Pal }
pub fn color(i: &image::RgbaImage) -> ColorImage { ColorImage::from_rgba_unmultiplied([i.width() as usize, i.height() as usize], i.as_raw()) }
pub fn install(ctx: &Context, pal: Pal) {
    let old = ctx.data(|d| d.get_temp::<Kit>(Id::NULL)).map(|k| k.glyphs);
    let glyphs = old.unwrap_or_else(|| Arc::new(crate::icons::ALL.iter().filter_map(|n| Some((*n, ctx.load_texture(*n, color(&crate::art::svg(crate::icons::svg(n).as_bytes(), 64)?), TextureOptions::LINEAR.with_mipmap_mode(Some(TextureFilter::Linear)))))).collect()));
    ctx.data_mut(|d| d.insert_temp(Id::NULL, Kit { glyphs, pal }));
}
pub fn pal(ctx: &Context) -> Pal { ctx.data(|d| d.get_temp::<Kit>(Id::NULL)).map(|k| k.pal).unwrap_or_else(|| Pal::of(&Default::default())) }
pub const UV: Rect = Rect { min: pos2(0.0, 0.0), max: pos2(1.0, 1.0) };
pub fn glyph(p: &Painter, n: &str, at: Pos2, size: f32, c: Color32) {
    if let Some(k) = p.ctx().data(|d| d.get_temp::<Kit>(Id::NULL)) && let Some(t) = k.glyphs.get(n).or_else(|| k.glyphs.get("rond")) { p.image(t.id(), Rect::from_center_size(at, Vec2::splat(size)), UV, c); }
}
/// Symbole posé dans le texte.
pub fn mark(ui: &mut Ui, n: &str, size: f32, c: Color32) { let (r, _) = ui.allocate_exact_size(vec2(size, size.max(18.0)), Sense::hover()); glyph(ui.painter(), n, r.center(), size, c); }
pub fn tool(ui: &mut Ui, n: &str, tip: &str) -> Response { round(ui, n, tip, 30.0, false) }
pub fn round(ui: &mut Ui, n: &str, tip: &str, size: f32, on: bool) -> Response {
    let p = pal(ui.ctx()); let (r, a) = ui.allocate_exact_size(Vec2::splat(size), Sense::click());
    let fill = if on { p.accent } else if a.hovered() || a.has_focus() { p.line } else { p.faint }; ui.painter().rect_filled(r, size / 2.0, fill);
    glyph(ui.painter(), n, r.center(), size * 0.56, if on { p.on() } else { p.text }); let en = ui.is_enabled(); a.widget_info(|| WidgetInfo::selected(Role::Button, en, on, tip)); a.on_hover_text(tip)
}
/// Bouton principal d'une fenêtre.
pub fn main(ui: &mut Ui, s: &str) -> Response { let p = pal(ui.ctx()); ui.add(Button::new(RichText::new(s).color(p.on()).font(bold(14.0))).fill(p.accent)) }
pub fn soft(ui: &mut Ui, s: impl Into<String>) -> Response { let p = pal(ui.ctx()); ui.label(RichText::new(s).color(p.soft).size(12.5)) }
pub fn title(ui: &mut Ui, s: &str) -> Response { ui.label(RichText::new(s).font(bold(15.0))) }
pub fn empty(ui: &mut Ui, n: &str, s: &str) { let p = pal(ui.ctx()); ui.vertical_centered(|ui| { ui.add_space((ui.available_height() * 0.32).min(150.0)); mark(ui, n, 40.0, p.soft); ui.add_space(6.0); ui.label(RichText::new(s).color(p.soft)); }); }
pub fn switch(ui: &mut Ui, on: &mut bool, name: &str) -> Response {
    let p = pal(ui.ctx()); let (r, mut a) = ui.allocate_exact_size(vec2(38.0, 22.0), Sense::click()); if a.clicked() { *on = !*on; a.mark_changed() }
    let k = ui.ctx().animate_bool_with_time(a.id, *on, 0.12); ui.painter().rect_filled(r, 11.0, p.line.lerp_to_gamma(p.accent, k)); ui.painter().circle_filled(pos2(egui::lerp(r.left() + 11.0..=r.right() - 11.0, k), r.center().y), 8.0, Color32::WHITE);
    if a.has_focus() { ui.painter().rect_stroke(r.expand(2.0), 13.0, Stroke::new(1.5, p.accent), StrokeKind::Outside); } let (en, v) = (ui.is_enabled(), *on); a.widget_info(|| WidgetInfo::selected(Role::CheckBox, en, v, name)); a
}
/// Choix côte à côte.
pub fn tabs<T: PartialEq + Copy>(ui: &mut Ui, v: &mut T, l: &[(T, &str)]) -> bool {
    let p = pal(ui.ctx()); let mut hit = false;
    let w = l.iter().map(|(_, n)| ui.painter().layout_no_wrap(n.to_string(), FontId::proportional(13.0), p.text).size().x + ui.spacing().button_padding.x * 2.0 + 2.0).sum::<f32>();
    Frame::new().fill(p.faint).corner_radius(9).inner_margin(2).show(ui, |ui| ui.allocate_ui_with_layout(vec2(w, 28.0), Layout::left_to_right(Align::Center), |ui| { ui.spacing_mut().item_spacing.x = 2.0; for (k, n) in l { let on = v == k; if ui.add(Button::new(RichText::new(*n).size(13.0)).fill(if on { p.line } else { Color32::TRANSPARENT }).selected(false)).clicked() && !on { *v = *k; hit = true } } })); hit
}
/// Grande réglette du centre de contrôle. Rend la nouvelle valeur pendant le geste.
pub fn slide(ui: &mut Ui, n: &str, name: &str, v: f32) -> Option<f32> {
    let p = pal(ui.ctx()); let (r, a) = ui.allocate_exact_size(vec2(ui.available_width(), 38.0), Sense::click_and_drag()); let mut out = None;
    if (a.dragged() || a.clicked()) && let Some(m) = a.interact_pointer_pos() { out = Some(((m.x - r.left()) / r.width()).clamp(0.0, 1.0)) }
    if a.has_focus() { let d = ui.input(|i| i.key_pressed(Key::ArrowRight) as i32 - i.key_pressed(Key::ArrowLeft) as i32); if d != 0 { out = Some((v + d as f32 * 0.05).clamp(0.0, 1.0)) } }
    let v = out.unwrap_or(v); let q = ui.painter().with_clip_rect(r); q.rect_filled(r, 12.0, p.faint); q.with_clip_rect(Rect::from_min_max(r.min, pos2(r.left() + r.width() * v, r.bottom()))).rect_filled(r, 12.0, p.accent);
    glyph(&q, n, pos2(r.left() + 20.0, r.center().y), 19.0, if v > 0.1 { p.on() } else { p.text }); q.text(pos2(r.right() - 12.0, r.center().y), Align2::RIGHT_CENTER, format!("{} %", (v * 100.0).round()), FontId::proportional(12.5), if v > 0.93 { p.on() } else { p.soft });
    if a.has_focus() { ui.painter().rect_stroke(r, 12.0, Stroke::new(1.5, p.accent), StrokeKind::Outside); } let en = ui.is_enabled(); a.widget_info(|| WidgetInfo::slider(en, v as f64, name)); out
}
pub fn card<R>(ui: &mut Ui, f: impl FnOnce(&mut Ui) -> R) -> R { let p = pal(ui.ctx()); Frame::new().fill(p.faint).corner_radius(12).inner_margin(12).show(ui, |ui| { ui.set_width(ui.available_width()); f(ui) }).inner }
pub fn page<R>(ui: &mut Ui, f: impl FnOnce(&mut Ui) -> R) -> R { let p = pal(ui.ctx()); CentralPanel::default().frame(Frame::new().fill(p.panel).inner_margin(18)).show(ui, f).inner }
pub fn scroll<R>(ui: &mut Ui, f: impl FnOnce(&mut Ui) -> R) -> R { ScrollArea::vertical().auto_shrink([false, false]).show(ui, |ui| { ui.set_width(ui.available_width() - 6.0); f(ui) }).inner }
/// Texte coupé d'un « … » quand il dépasse.
pub fn cut(p: &Painter, at: Pos2, s: &str, f: FontId, c: Color32, width: f32) -> Rect { let mut j = text::LayoutJob::simple_singleline(s.replace('\n', " "), f, c); j.wrap = text::TextWrapping::truncate_at_width(width.max(8.0)); let g = p.layout_job(j); let r = Rect::from_min_size(at, g.size()); p.galley(at, g, c); r }
pub fn hue(s: &str) -> Color32 { const H: [u32; 8] = [0x4C8DFF, 0xF2994A, 0x34B77A, 0x9B6BF2, 0xE8639B, 0x2FB5B8, 0xD9A81F, 0x6C7BE8]; if s.is_empty() { return Color32::from_rgb(130, 138, 155) } let n = H[s.bytes().fold(7usize, |a, b| a.wrapping_mul(31).wrapping_add(b as usize)) % 8]; Color32::from_rgb((n >> 16) as u8, (n >> 8) as u8, n as u8) }
/// Tuile colorée pour une app sans icône.
pub fn tile(p: &Painter, r: Rect, name: &str) { let c = hue(name); p.rect_filled(r, r.width() * 0.24, c); p.text(r.center(), Align2::CENTER_CENTER, name.chars().next().unwrap_or('?').to_uppercase().to_string(), bold(r.width() * 0.5), Color32::WHITE); }
