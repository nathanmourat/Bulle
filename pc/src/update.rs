//! Mises à jour : la dernière version PC publiée sur GitHub, vérifiée avant d'être installée.
use crate::{app::{Bulle, Link, Msg}, i18n::{tr, trf}, settings::bold, store, sys, ui};
use eframe::egui::*;
use serde_json::Value;
use sha2::{Digest, Sha256};
use std::{io::Read, path::{Path, PathBuf}, sync::{Arc, atomic::{AtomicU64, Ordering}}, time::Duration};

const LIST: &str = "https://api.github.com/repos/nathanmourat/Bulle/releases?per_page=20"; const HOME: &str = "https://github.com/nathanmourat/Bulle/releases";
#[derive(Clone, Debug, PartialEq, Default)]
pub struct Release { pub version: String, pub notes: String, pub url: String, pub name: String, pub size: u64, pub sha: String }
#[derive(Default)]
pub struct State { pub found: Option<Release>, pub error: String, pub asking: bool, pub checked: bool, pub got: Option<Arc<AtomicU64>> }
impl State { pub fn take(&mut self, r: Result<Option<Release>, String>) { self.asking = false; self.checked = true; self.got = None; self.error.clear(); match r { Ok(r) => self.found = r, Err(e) => self.error = e } } }

/// Fin du nom de fichier qui convient à ce PC.
pub fn wanted() -> &'static str {
    #[cfg(windows)] { ".exe" }
    #[cfg(not(windows))] { if std::env::var_os("APPIMAGE").is_some() { return ".AppImage" } let here = std::env::current_exe().is_ok_and(|p| p.starts_with("/usr/bin")); if here && sys::out("dpkg", &["-S", "/usr/bin/bulle"]).is_some() { ".deb" } else if here && sys::out("rpm", &["-qf", "/usr/bin/bulle"]).is_some() { ".rpm" } else { ".tar.gz" } }
}
fn number(v: &str) -> Vec<u32> { v.split('.').map(|x| x.parse().unwrap_or(0)).collect() }
/// La plus récente des versions PC, si elle est plus neuve que `now` et si son empreinte est publiée.
pub fn choose(l: &Value, now: &str, end: &str) -> Option<Release> {
    l.as_array()?.iter().filter(|r| r["draft"] == false && r["prerelease"] == false).filter_map(|r| { let v = r["tag_name"].as_str()?.strip_prefix("pc-v")?.to_string(); let a = r["assets"].as_array()?.iter().find(|a| a["name"].as_str().is_some_and(|n| n.ends_with(end)))?;
        let url = a["browser_download_url"].as_str()?; let sha = a["digest"].as_str()?.strip_prefix("sha256:")?; (url.starts_with("https://github.com/nathanmourat/Bulle/") && sha.len() == 64).then(|| Release { version: v, notes: r["body"].as_str().unwrap_or("").into(), url: url.into(), name: a["name"].as_str().unwrap_or("").replace(['/', '\\'], ""), size: a["size"].as_u64().unwrap_or(0), sha: sha.to_lowercase() }) })
        .filter(|r| number(&r.version) > number(now)).max_by_key(|r| number(&r.version))
}
pub fn agent(seconds: u64) -> ureq::Agent { ureq::Agent::config_builder().timeout_global(Some(Duration::from_secs(seconds))).https_only(true).user_agent("Bulle").build().into() }
pub fn look() -> Result<Option<Release>, String> { let l: Value = agent(20).get(LIST).header("Accept", "application/vnd.github+json").call().and_then(|mut r| r.body_mut().read_to_string()).ok().and_then(|s| serde_json::from_str(&s).ok()).ok_or_else(|| tr("GitHub ne répond pas. Réessaie plus tard.").to_string())?; Ok(choose(&l, env!("CARGO_PKG_VERSION"), wanted())) }
pub fn check(b: &mut Bulle) { b.update.asking = true; b.job(|l| l.send(Msg::Update(look(), false))) }

pub fn download(r: &Release, dir: &Path, got: &AtomicU64) -> Result<PathBuf, String> {
    let lost = || tr("Le téléchargement s'est arrêté. Réessaie.").to_string(); let mut a = agent(1800).get(&r.url).call().map_err(|_| lost())?; let mut from = a.body_mut().as_reader(); let part = dir.join("en-cours"); let mut f = std::fs::File::create(&part).map_err(|e| e.to_string())?; let mut h = Sha256::new(); let mut b = vec![0; 1 << 16];
    loop { let n = from.read(&mut b).map_err(|_| lost())?; if n == 0 { break } h.update(&b[..n]); std::io::Write::write_all(&mut f, &b[..n]).map_err(|e| e.to_string())?; if got.fetch_add(n as u64, Ordering::Relaxed) > 400_000_000 { break } } drop(f);
    if format!("{:x}", h.finalize()) != r.sha { let _ = std::fs::remove_file(&part); return Err(tr("Le fichier reçu n'est pas celui publié. Rien n'a été installé.").into()) } let to = dir.join(&r.name); std::fs::rename(&part, &to).map_err(|e| e.to_string())?; Ok(to)
}
/// Installe le fichier vérifié. Vrai si Bulle doit se fermer pour laisser la place.
fn install(p: &Path) -> Result<bool, String> {
    #[cfg(windows)] { return if sys::start(&p.to_string_lossy(), &["/S", "/RELANCE"]) { Ok(true) } else { Err(tr("L'installation n'a pas démarré.").into()) } }
    #[cfg(not(windows))] {
        let s = p.to_string_lossy().into_owned(); let fail = || tr("L'installation n'a pas abouti. Bulle n'a pas changé.").to_string();
        match wanted() {
            ".AppImage" => { use std::os::unix::fs::PermissionsExt; let me = PathBuf::from(std::env::var_os("APPIMAGE").ok_or_else(fail)?); std::fs::set_permissions(p, std::fs::Permissions::from_mode(0o755)).map_err(|e| e.to_string())?; let near = me.with_extension("nouveau"); std::fs::copy(p, &near).and_then(|_| std::fs::rename(&near, &me)).map_err(|e| e.to_string())?; Ok(sys::start(&me.to_string_lossy(), &["--apres"])) }
            // Le système demande lui-même le mot de passe d'administration.
            ".deb" => sys::out_in("pkexec", &["apt-get", "install", "-y", &s], 900).map(|_| sys::start("/usr/bin/bulle", &["--apres"])).ok_or_else(fail), ".rpm" => sys::out_in("pkexec", &["rpm", "-U", &s], 900).map(|_| sys::start("/usr/bin/bulle", &["--apres"])).ok_or_else(fail), _ => { sys::open(p.parent().unwrap_or(p)); Ok(false) }
        }
    }
}
fn go(l: Link, r: Release, got: Arc<AtomicU64>) { let dir = store::sub("Mise à jour"); for f in std::fs::read_dir(&dir).into_iter().flatten().flatten() { let _ = std::fs::remove_file(f.path()); } match download(&r, &dir, &got).and_then(|p| install(&p)) { Ok(true) => l.send(Msg::Quit), Ok(false) => l.send(Msg::Update(Ok(Some(r)), false)), Err(e) => { l.say("croix", e.clone()); l.send(Msg::Update(Err(e), false)) } } }
pub fn ui(b: &mut Bulle, ui: &mut Ui) {
    ui::page(ui, |ui| {
        let p = ui::pal(ui.ctx()); let s = &b.update; if s.asking { ui.ctx().request_repaint_after(Duration::from_millis(300)); return ui::empty(ui, "relance", tr("Je regarde sur GitHub…")) }
        let Some(r) = s.found.clone() else { if !s.error.is_empty() { ui.label(RichText::new(&s.error).color(p.red)); } else { ui::empty(ui, "coche", &if s.checked { trf("Bulle {} est la dernière version.", &[&env!("CARGO_PKG_VERSION")]) } else { trf("Version installée : {}", &[&env!("CARGO_PKG_VERSION")]) }); } ui.vertical_centered(|ui| if ui.button(tr("Chercher maintenant")).clicked() { check(b) }); return };
        ui.label(RichText::new(trf("Bulle {} est disponible", &[&r.version])).font(bold(19.0))); ui::soft(ui, trf("Tu as la version {}. Téléchargement : {} Mo.", &[&env!("CARGO_PKG_VERSION"), &(r.size / 1_000_000).max(1)])); if !s.error.is_empty() { ui.label(RichText::new(&s.error).color(p.red)); } let h = ui.available_height() - 60.0; ui::card(ui, |ui| { ui.set_height(h - 24.0); ui::scroll(ui, |ui| ui.label(r.notes.replace("**", "").replace("## ", ""))) });
        if let Some(g) = &s.got { let n = g.load(Ordering::Relaxed) as f32 / r.size.max(1) as f32; ui.add(ProgressBar::new(n.min(1.0)).text(tr(if n >= 1.0 { "Installation…" } else { "Téléchargement…" }))); ui.ctx().request_repaint_after(Duration::from_millis(200)); return }
        ui.horizontal(|ui| { if ui::main(ui, tr("Installer")).clicked() { let g = Arc::new(AtomicU64::new(0)); b.update.got = Some(g.clone()); let r = r.clone(); b.job(move |l| go(l, r, g)) } if ui.button(tr("Plus tard")).clicked() { b.hide(crate::app::Page::Update) } if ui.button(tr("Passer cette version")).clicked() { b.set.skipped = r.version.clone(); b.hide(crate::app::Page::Update) } if ui.link(tr("Voir sur GitHub")).clicked() { sys::open(HOME); } });
    });
}
#[cfg(test)]
mod tests {
    use super::*;
    #[test] fn choix() {
        let a = |tag: &str, name: &str, sha: &str, pre: bool| serde_json::json!({"tag_name": tag, "draft": false, "prerelease": pre, "body": "x", "assets": [{"name": name, "size": 5, "digest": format!("sha256:{sha}"), "browser_download_url": format!("https://github.com/nathanmourat/Bulle/releases/download/{tag}/{name}")}]}); let ok = "a".repeat(64);
        let l = Value::Array(vec![a("v6.0", "Bulle.zip", &ok, false), a("pc-v1.9", "x.deb", &ok, false), a("pc-v1.10", "x.deb", &ok, false), a("pc-v2.0", "x.deb", &ok, true), a("pc-v3.0", "x.deb", "", false), a("pc-v4.0", "x.exe", &ok, false)]);
        assert_eq!(choose(&l, "1.0.0", ".deb").unwrap().version, "1.10"); assert_eq!(choose(&l, "1.10", ".deb"), None); assert_eq!(choose(&l, "1.0", ".exe").unwrap().version, "4.0"); assert_eq!(choose(&Value::Null, "1.0", ".deb"), None);
        let mut evil = a("pc-v9.0", "x.deb", &ok, false); evil["assets"][0]["browser_download_url"] = "https://exemple.org/x.deb".into(); assert_eq!(choose(&Value::Array(vec![evil]), "1.0", ".deb"), None);
    }
}
