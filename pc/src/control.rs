//! Le centre de contrôle : réseau, Bluetooth, son, luminosité, musique et arrêt.
use crate::{app::{Ask, Bulle}, dock, i18n::{tr, trf}, settings::bold, sys::{self, Power, Track}, ui};
use eframe::egui::*;

pub fn ui(b: &mut Bulle, ui: &mut Ui) {
    let p = ui::pal(ui.ctx());
    CentralPanel::default().frame(Frame::new().fill(p.panel).stroke(Stroke::new(1.0, p.line)).corner_radius(18).inner_margin(14)).show(ui, |ui| {
        if let Some(a) = b.ask { return ask(b, ui, a) }
        let low = 40.0 + if b.st.battery.is_some() { 26.0 } else { 0.0 }; let h = ui.available_height() - low; ui.allocate_ui(vec2(ui.available_width(), h), |ui| ui::scroll(ui, |ui| {
            if let Some(m) = b.st.media.clone() { ui::card(ui, |ui| ui.horizontal(|ui| { let w = ui.available_width() - 116.0; let (r, _) = ui.allocate_exact_size(vec2(w, 38.0), Sense::hover()); ui::cut(ui.painter(), r.min, &m.title, bold(14.0), p.text, w); ui::cut(ui.painter(), r.min + vec2(0.0, 20.0), &m.artist, FontId::proportional(12.0), p.soft, w);
                for (n, tip, t) in [("precedent", "Précédent", Track::Previous), (if m.playing { "pause" } else { "lecture" }, if m.playing { "Pause" } else { "Lecture" }, Track::Toggle), ("suivant", "Suivant", Track::Next)] { if ui::tool(ui, n, tr(tip)).clicked() { dock::track(b, t) } } })); }
            if let Some((v, m)) = b.st.volume { ui.horizontal(|ui| { if ui::round(ui, if m { "muet" } else { "son" }, tr("Couper ou remettre le son"), 34.0, m).clicked() { dock::mute(b) } if let Some(v) = ui::slide(ui, if v < 0.5 { "son-bas" } else { "son" }, tr("Volume"), if m { 0.0 } else { v }) { dock::volume(b, v) } }); }
            if let Some(v) = b.st.light && let Some(v) = ui::slide(ui, "soleil", tr("Luminosité"), v) { let v = v.max(0.05); b.st.light = Some(v); b.job(move |_| sys::set_light(v)) }
            if let Some((on, name)) = b.st.wifi.clone() { ui::card(ui, |ui| wifi(b, ui, on, name)); }
            if let Some(l) = b.devices.clone().filter(|l| !l.is_empty()) { ui::card(ui, |ui| { ui.horizontal(|ui| { ui::mark(ui, "bluetooth", 18.0, p.accent); ui::title(ui, "Bluetooth"); ui.with_layout(Layout::right_to_left(Align::Center), |ui| if ui::round(ui, "reglages", tr("Réglages Bluetooth"), 26.0, false).clicked() { sys::settings("bluetooth"); }) });
                for d in l { ui.horizontal(|ui| { ui.add(Label::new(&d.name).truncate()); if let Some(x) = d.battery { ui::soft(ui, format!("{x} %")); } ui.with_layout(Layout::right_to_left(Align::Center), |ui| if ui.button(tr(if d.connected { "Déconnecter" } else { "Connecter" })).clicked() { let (i, on, n) = (d.id.clone(), !d.connected, d.name.clone()); b.job(move |l| { if !sys::link(&i, on) { l.say("croix", trf("{} ne répond pas.", &[&n])) } l.send(crate::app::Msg::Devices(sys::devices())) }) }) }); } }); }
        }));
        if b.st.battery.is_some() { ui::soft(ui, dock::battery_text(b)); }
        ui.horizontal(|ui| { for (n, tip, area) in [("capture", "Capturer tout l'écran", false), ("zone", "Capturer une zone", true)] { if ui::round(ui, n, tr(tip), 36.0, false).clicked() { b.shot(area) } } ui.add_space(8.0);
            for (n, tip, x) in [("verrou", "Verrouiller", Power::Lock), ("lune", "Mettre en veille", Power::Sleep), ("relance", "Redémarrer…", Power::Restart), ("marche", "Éteindre…", Power::Off), ("sortie", "Fermer la session…", Power::Logout)] { if ui::round(ui, n, tr(tip), 36.0, false).clicked() { if matches!(x, Power::Lock | Power::Sleep) { b.confirm(Ask::Power(x)) } else { b.ask = Some(Ask::Power(x)) } } } });
    });
}
fn wifi(b: &mut Bulle, ui: &mut Ui, on: bool, name: Option<String>) {
    let p = ui::pal(ui.ctx()); ui.horizontal(|ui| { ui::mark(ui, if on { "wifi" } else { "wifi-non" }, 18.0, p.accent); ui::title(ui, "Wi-Fi"); ui.with_layout(Layout::right_to_left(Align::Center), |ui| { let mut v = on; if ui::switch(ui, &mut v, "Wi-Fi").changed() { b.st.wifi = Some((v, None)); b.job(move |l| { sys::set_wifi(v); std::thread::sleep(std::time::Duration::from_secs(2)); l.send(crate::app::Msg::Nets(sys::networks())) }) } if ui::round(ui, "relance", tr("Chercher les réseaux"), 26.0, false).clicked() { b.scan() } }) });
    if !on { return } let Some(l) = b.nets.clone() else { ui::soft(ui, tr("Recherche des réseaux…")); return }; if l.is_empty() { ui::soft(ui, tr("Aucun réseau trouvé.")); }
    for n in l.iter().take(8) {
        let here = n.active || name.as_deref() == Some(&n.name); let (r, a) = ui.allocate_exact_size(vec2(ui.available_width(), 30.0), Sense::click()); if a.hovered() || a.has_focus() { ui.painter().rect_filled(r, 8.0, p.line); } a.widget_info(|| WidgetInfo::selected(Role::Button, true, here, &n.name));
        ui::cut(ui.painter(), pos2(r.left() + 8.0, r.center().y - 9.0), &n.name, if here { bold(13.5) } else { FontId::proportional(13.5) }, if here { p.accent } else { p.text }, r.width() - 86.0); let mut x = r.right() - 14.0; for i in 0..4 { let h = 4.0 + i as f32 * 3.0; ui.painter().rect_filled(Rect::from_min_size(pos2(x - 12.0 + i as f32 * 5.0, r.center().y + 7.0 - h), vec2(3.5, h)), 1.0, if n.signal as i32 > i * 25 { p.text } else { p.line }); } x -= 28.0; if n.secure { ui::glyph(ui.painter(), "verrou", pos2(x, r.center().y), 14.0, p.soft); }
        // Le mot de passe d'un réseau inconnu est demandé par le système, jamais par Bulle.
        if a.clicked() && !here { let n = n.clone(); b.job(move |l| { l.say("wifi", trf("Connexion à {}…", &[&n.name])); if !sys::join(&n) { l.say("croix", trf("Connexion à {} impossible.", &[&n.name])) } l.send(crate::app::Msg::Nets(sys::networks())) }) }
    }
}
fn ask(b: &mut Bulle, ui: &mut Ui, a: Ask) {
    let p = ui::pal(ui.ctx()); let (icon, title, text, yes) = match a { Ask::Trash => ("corbeille", tr("Vider la corbeille ?").to_string(), trf("{} éléments seront effacés pour de bon.", &[&b.st.trash]), tr("Vider")), Ask::Power(x) => { let (i, t, y) = match x { Power::Restart => ("relance", "Redémarrer le PC ?", "Redémarrer"), Power::Off => ("marche", "Éteindre le PC ?", "Éteindre"), Power::Logout => ("sortie", "Fermer la session ?", "Fermer la session"), Power::Sleep => ("lune", "Mettre en veille ?", "Mettre en veille"), Power::Lock => ("verrou", "Verrouiller ?", "Verrouiller") }; (i, tr(t).into(), tr("Enregistre ton travail avant de continuer.").into(), tr(y)) } };
    ui.vertical_centered(|ui| { ui.add_space(ui.available_height() * 0.24); ui::mark(ui, icon, 46.0, p.accent); ui.add_space(8.0); ui.label(RichText::new(title).font(bold(18.0))); ui.label(RichText::new(text).color(p.soft)); ui.add_space(14.0); if ui::main(ui, yes).clicked() { b.confirm(a); b.hide(crate::app::Page::Control) } if ui.button(tr("Annuler")).clicked() { b.ask = None } });
}
