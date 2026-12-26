//! Une seule Bulle à la fois : « bulle --recherche » parle à celle qui tourne déjà.
use crate::{app::{Link, Msg}, store, sys::Hot};
use std::{hash::{BuildHasher, RandomState}, io::{Read, Write}, net::{Ipv4Addr, TcpListener, TcpStream}, time::Duration};

pub const ORDERS: [(&str, &str); 6] = [("--recherche", "recherche"), ("--copies", "copies"), ("--capture", "capture"), ("--dock", "dock"), ("--quitter", "quitter"), ("--ouvrir", "ouvrir")];
fn file() -> std::path::PathBuf { store::dir().join("commande") }
/// Envoie un ordre à la Bulle déjà ouverte. Faux si aucune ne répond.
pub fn send(order: &str) -> bool {
    let go = || { let f = std::fs::read_to_string(file()).ok()?; let (port, key) = f.split_once(' ')?; let mut s = TcpStream::connect_timeout(&(Ipv4Addr::LOCALHOST, port.parse().ok()?).into(), Duration::from_millis(400)).ok()?; let t = Some(Duration::from_secs(1)); s.set_read_timeout(t).ok()?; s.set_write_timeout(t).ok()?; s.write_all(format!("{key} {order}\n").as_bytes()).ok()?; let mut b = [0; 2]; s.read_exact(&mut b).ok()?; (&b == b"ok").then_some(()) }; go().is_some()
}
/// Une Bulle écoute-t-elle encore ?
pub fn alive() -> bool { std::fs::read_to_string(file()).ok().and_then(|f| f.split_once(' ')?.0.parse::<u16>().ok()).is_some_and(|p| TcpStream::connect_timeout(&(Ipv4Addr::LOCALHOST, p).into(), Duration::from_millis(300)).is_ok()) }
pub fn serve(l: Link) { serve_with(move |o| { let m = match o { "recherche" | "ouvrir" => Msg::Hot(Hot::Search), "copies" => Msg::Hot(Hot::Clips), "capture" => Msg::Hot(Hot::Shot), "dock" => Msg::Hot(Hot::Dock), "quitter" => Msg::Quit, _ => return false }; l.send(m); true }) }
pub fn serve_with(f: impl Fn(&str) -> bool + Send + 'static) {
    let Ok(s) = TcpListener::bind((Ipv4Addr::LOCALHOST, 0)) else { return }; let Ok(a) = s.local_addr() else { return };
    // Clé tirée au hasard, lisible seulement par la personne connectée : un autre compte ne peut rien demander.
    let key = format!("{:016x}{:016x}", RandomState::new().hash_one(1), RandomState::new().hash_one(2)); let _ = std::fs::create_dir_all(store::dir()); if store::write(&file(), format!("{} {key}", a.port()).as_bytes()).is_err() { return }
    #[cfg(unix)] { use std::os::unix::fs::PermissionsExt; let _ = std::fs::set_permissions(file(), std::fs::Permissions::from_mode(0o600)); }
    std::thread::spawn(move || for c in s.incoming().flatten() { let mut c = c; let _ = c.set_read_timeout(Some(Duration::from_secs(1))); let mut b = [0u8; 128]; let mut n = 0; while n < b.len() && !b[..n].contains(&b'\n') { match c.read(&mut b[n..]) { Ok(0) | Err(_) => break, Ok(x) => n += x } } let t = String::from_utf8_lossy(&b[..n]); let ok = t.trim().split_once(' ').is_some_and(|(k, o)| k == key && f(o)); let _ = c.write_all(if ok { b"ok" } else { b"no" }); });
}
#[cfg(test)]
mod tests { #[test] fn ordres() { assert!(!super::send("dock")); let (t, r) = std::sync::mpsc::channel(); super::serve_with(move |o| { t.send(o.to_string()).unwrap(); o == "dock" }); assert!(super::send("dock")); assert!(!super::send("autre")); assert_eq!(r.try_iter().collect::<Vec<_>>(), ["dock", "autre"]); let f = std::fs::read_to_string(super::file()).unwrap(); std::fs::write(super::file(), f.split(' ').next().unwrap().to_string() + " faux").unwrap(); assert!(!super::send("dock")); assert!(r.try_recv().is_err()); let _ = std::fs::remove_file(super::file()); } }
