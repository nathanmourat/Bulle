//! Linux : NetworkManager, PipeWire ou PulseAudio, MPRIS, logind et X11 (XWayland compris).
use super::*;
use std::{collections::HashMap, fs, path::Path, sync::{Mutex, OnceLock, mpsc::Sender}};
use x11rb::{connection::Connection, protocol::xproto::*, rust_connection::RustConnection, wrapper::ConnectionExt as _};

x11rb::atom_manager! { pub Atoms: AtomsCookie {
    _NET_CLIENT_LIST, _NET_ACTIVE_WINDOW, _NET_WM_NAME, _NET_WM_STATE, _NET_WM_STATE_HIDDEN, _NET_WM_STATE_FULLSCREEN, _NET_WM_STATE_SKIP_TASKBAR, _NET_WM_WINDOW_TYPE, _NET_WM_WINDOW_TYPE_DOCK,
    _NET_WM_WINDOW_TYPE_DESKTOP, _NET_CLOSE_WINDOW, _NET_WM_STRUT_PARTIAL, _NET_WM_PID, WM_CHANGE_STATE, _NET_WM_DESKTOP, _NET_CURRENT_DESKTOP, _NET_SHOWING_DESKTOP, _NET_WORKAREA, } }
struct X { c: RustConnection, root: Window, a: Atoms }
fn x() -> Option<&'static X> {
    static S: OnceLock<Option<X>> = OnceLock::new();
    S.get_or_init(|| { let (c, n) = x11rb::connect(None).ok()?; let root = c.setup().roots[n].root; let a = Atoms::new(&c).ok()?.reply().ok()?; Some(X { c, root, a }) }).as_ref()
}
impl X {
    fn u32s(&self, w: Window, p: Atom) -> Vec<u32> { (|| self.c.get_property(false, w, p, AtomEnum::ANY, 0, 4096).ok()?.reply().ok()?.value32().map(|v| v.collect()))().unwrap_or_default() }
    fn text(&self, w: Window, p: Atom) -> String { (|| Some(String::from_utf8_lossy(&self.c.get_property(false, w, p, AtomEnum::ANY, 0, 1024).ok()?.reply().ok()?.value).into_owned()))().unwrap_or_default() }
    fn tell(&self, w: Window, kind: Atom, d: [u32; 5]) { let e = ClientMessageEvent::new(32, w, kind, d); let _ = self.c.send_event(false, self.root, EventMask::SUBSTRUCTURE_REDIRECT | EventMask::SUBSTRUCTURE_NOTIFY, e); let _ = self.c.flush(); }
}
pub fn cursor() -> Option<(f32, f32)> { let x = x()?; let p = x.c.query_pointer(x.root).ok()?.reply().ok()?; Some((p.root_x as f32, p.root_y as f32)) }
/// Wayland pur : les fenêtres des autres apps restent invisibles.
pub fn wayland() -> bool { std::env::var("XDG_SESSION_TYPE").is_ok_and(|v| v == "wayland") }

pub fn windows() -> Vec<Win> {
    let Some(x) = x() else { return vec![] }; let active = x.u32s(x.root, x.a._NET_ACTIVE_WINDOW).first().copied().unwrap_or(0); let me = std::process::id();
    x.u32s(x.root, x.a._NET_CLIENT_LIST).into_iter().filter_map(|w| {
        let kind = x.u32s(w, x.a._NET_WM_WINDOW_TYPE); let state = x.u32s(w, x.a._NET_WM_STATE); let pid = x.u32s(w, x.a._NET_WM_PID).first().copied().unwrap_or(0);
        if pid == me || kind.contains(&x.a._NET_WM_WINDOW_TYPE_DOCK) || kind.contains(&x.a._NET_WM_WINDOW_TYPE_DESKTOP) || state.contains(&x.a._NET_WM_STATE_SKIP_TASKBAR) { return None }
        let mut title = x.text(w, x.a._NET_WM_NAME); if title.is_empty() { title = x.text(w, AtomEnum::WM_NAME.into()) }
        let mut keys: Vec<String> = x.text(w, AtomEnum::WM_CLASS.into()).split('\0').filter(|s| !s.is_empty()).map(str::to_lowercase).collect();
        if let Some(n) = fs::read_link(format!("/proc/{pid}/exe")).ok().and_then(|p| Some(p.file_name()?.to_string_lossy().to_lowercase())) { keys.push(n) }
        Some(Win { id: w as u64, title, keys, active: w == active, hidden: state.contains(&x.a._NET_WM_STATE_HIDDEN), full: state.contains(&x.a._NET_WM_STATE_FULLSCREEN) })
    }).collect()
}
pub fn activate(id: u64) { if let Some(x) = x() { let w = id as u32; if let Some(d) = x.u32s(w, x.a._NET_WM_DESKTOP).first().filter(|d| **d != u32::MAX) { x.tell(x.root, x.a._NET_CURRENT_DESKTOP, [*d, 0, 0, 0, 0]) } x.tell(w, x.a._NET_ACTIVE_WINDOW, [2, 0, 0, 0, 0]) } }
pub fn close(id: u64) { if let Some(x) = x() { x.tell(id as u32, x.a._NET_CLOSE_WINDOW, [0, 2, 0, 0, 0]) } }
pub fn minimize(id: u64) { if let Some(x) = x() { x.tell(id as u32, x.a.WM_CHANGE_STATE, [3, 0, 0, 0, 0]) } }
pub fn show_desktop() { if let Some(x) = x() { let on = x.u32s(x.root, x.a._NET_SHOWING_DESKTOP).first() == Some(&1); x.tell(x.root, x.a._NET_SHOWING_DESKTOP, [!on as u32, 0, 0, 0, 0]) } }
/// Réserve une bande en bas de l'écran : les fenêtres agrandies s'arrêtent au-dessus du dock.
pub fn reserve(title: &str, size: u32, from: u32, to: u32) {
    let Some(x) = x() else { return };
    fn find(x: &X, w: Window, t: &str, deep: u8) -> Option<Window> { if x.text(w, x.a._NET_WM_NAME) == t { return Some(w) } if deep == 0 { return None } x.c.query_tree(w).ok()?.reply().ok()?.children.into_iter().find_map(|c| find(x, c, t, deep - 1)) }
    if let Some(w) = find(x, x.root, title, 3) { let _ = x.c.change_property32(PropMode::REPLACE, w, x.a._NET_WM_STRUT_PARTIAL, AtomEnum::CARDINAL, &[0, 0, 0, size, 0, 0, 0, 0, 0, 0, from, to]); let _ = x.c.flush(); }
}

// MARK: Raccourcis

pub fn hotkeys(send: Sender<Hot>, wake: impl Fn() + Send + 'static) {
    std::thread::spawn(move || {
        let (c, n) = x11rb::connect(None).ok()?; let root = c.setup().roots[n].root; let (lo, hi) = (c.setup().min_keycode, c.setup().max_keycode);
        let map = c.get_keyboard_mapping(lo, hi - lo + 1).ok()?.reply().ok()?; let per = map.keysyms_per_keycode as usize;
        let code = |sym: u32| map.keysyms.chunks(per).position(|k| k.first() == Some(&sym) || k.get(1) == Some(&sym)).map(|i| lo + i as u8);
        let (ctrl, alt) = (ModMask::CONTROL, ModMask::M1); let mut keys = HashMap::new();
        for (sym, m, h) in [(0x20, ctrl | alt, Hot::Search), (0x76, ctrl | alt, Hot::Clips), (0x73, ctrl | alt, Hot::Shot), (0x64, ctrl | alt, Hot::Dock)] {
            // Verr. maj et Verr. num comptent comme des touches : chaque raccourci est posé avec et sans.
            if let Some(k) = code(sym) { for extra in [ModMask::from(0u16), ModMask::LOCK, ModMask::M2, ModMask::LOCK | ModMask::M2] { let _ = c.grab_key(false, root, m | extra, k, GrabMode::ASYNC, GrabMode::ASYNC); } keys.insert(k, h); }
        }
        c.flush().ok()?;
        while let Ok(e) = c.wait_for_event() { if let x11rb::protocol::Event::KeyPress(e) = e && let Some(h) = keys.get(&e.detail) { send.send(*h).ok()?; wake() } }
        Some(())
    });
}

// MARK: Son, luminosité, batterie, réseau

pub fn parse_wpctl(s: &str) -> Option<(f32, bool)> { Some((s.split_whitespace().nth(1)?.parse().ok()?, s.contains("MUTED"))) }
pub fn parse_pactl(s: &str) -> Option<f32> { s.split('/').find_map(|p| p.trim().strip_suffix('%')?.parse::<f32>().ok()).map(|v| v / 100.0) }
fn volume() -> Option<(f32, bool)> {
    out("wpctl", &["get-volume", "@DEFAULT_AUDIO_SINK@"]).and_then(|s| parse_wpctl(&s))
        .or_else(|| Some((parse_pactl(&out("pactl", &["get-sink-volume", "@DEFAULT_SINK@"])?)?, out("pactl", &["get-sink-mute", "@DEFAULT_SINK@"])?.contains("yes"))))
}
pub fn set_volume(v: f32) { let p = format!("{}%", (v.clamp(0.0, 1.0) * 100.0).round()); if out("wpctl", &["set-volume", "@DEFAULT_AUDIO_SINK@", &p]).is_none() { out("pactl", &["set-sink-volume", "@DEFAULT_SINK@", &p]); } }
pub fn set_mute(m: bool) { let v = if m { "1" } else { "0" }; if out("wpctl", &["set-mute", "@DEFAULT_AUDIO_SINK@", v]).is_none() { out("pactl", &["set-sink-mute", "@DEFAULT_SINK@", v]); } }

fn first(dir: &str, ok: impl Fn(&Path) -> bool) -> Option<PathBuf> { fs::read_dir(dir).ok()?.flatten().map(|e| e.path()).find(|p| ok(p)) }
fn word(p: PathBuf) -> Option<String> { fs::read_to_string(p).ok().map(|s| s.trim().to_string()) }
fn num(p: PathBuf) -> Option<f64> { word(p)?.parse().ok() }
fn screen() -> Option<PathBuf> { first("/sys/class/backlight", |_| true) }
fn light() -> Option<f32> { let d = screen()?; Some((num(d.join("brightness"))? / num(d.join("max_brightness"))?) as f32) }
pub fn set_light(v: f32) {
    let Some(d) = screen() else { return }; let Some(max) = num(d.join("max_brightness")) else { return }; let to = (max * v.clamp(0.02, 1.0) as f64) as u32;
    // logind laisse l'utilisateur de la session régler son écran sans mot de passe.
    let ok = (|| zbus::blocking::Connection::system().ok()?.call_method(Some("org.freedesktop.login1"), "/org/freedesktop/login1/session/auto", Some("org.freedesktop.login1.Session"), "SetBrightness", &("backlight", d.file_name()?.to_str()?, to)).ok())();
    if ok.is_none() { out("brightnessctl", &["set", &to.to_string()]); }
}
fn battery() -> Option<Battery> {
    let d = first("/sys/class/power_supply", |p| word(p.join("type")).as_deref() == Some("Battery") && word(p.join("scope")).as_deref() != Some("Device"))?; let charging = word(d.join("status")).is_some_and(|s| s != "Discharging");
    let left = (|| { let (e, w) = num(d.join("energy_now")).zip(num(d.join("power_now"))).or_else(|| num(d.join("charge_now")).zip(num(d.join("current_now"))))?; (w > 0.0 && !charging).then(|| (e / w * 60.0).min(6000.0) as u32) })();
    Some(Battery { percent: num(d.join("capacity"))?.clamp(0.0, 100.0) as u8, charging, minutes: left })
}
/// nmcli sépare par « : » et protège ceux des noms par « \: ».
pub fn fields(l: &str) -> Vec<String> { let mut v = vec![String::new()]; let mut it = l.chars(); while let Some(c) = it.next() { match c { '\\' => if let Some(n) = it.next() { v.last_mut().unwrap().push(n) }, ':' => v.push(String::new()), c => v.last_mut().unwrap().push(c) } } v }
pub fn parse_nets(s: &str, known: &[String]) -> Vec<Net> {
    let mut l: Vec<Net> = vec![];
    for f in s.lines().map(fields).filter(|f| f.len() >= 4 && !f[3].is_empty()) {
        let n = Net { active: f[0] == "*", signal: f[1].parse().unwrap_or(0), secure: !f[2].is_empty() && f[2] != "--", known: known.contains(&f[3]), name: f[3].clone() };
        match l.iter_mut().find(|x| x.name == n.name) { Some(o) => { o.active |= n.active; o.signal = o.signal.max(n.signal) } None => l.push(n) }
    }
    l.sort_by_key(|n| (!n.active, !n.known, 100 - n.signal.min(100))); l
}
fn wifi() -> Option<(bool, Option<String>)> {
    first("/sys/class/net", |p| p.join("wireless").exists())?; let on = out("nmcli", &["-t", "radio", "wifi"])?.trim() == "enabled";
    let name = if on { out("nmcli", &["-t", "-f", "TYPE,STATE,CONNECTION", "device"]).and_then(|s| s.lines().map(fields).find(|f| f.len() > 2 && f[0] == "wifi" && f[1] == "connected").map(|f| f[2].clone())) } else { None }; Some((on, name))
}
pub fn networks() -> Vec<Net> {
    let known: Vec<String> = out("nmcli", &["-t", "-f", "NAME,TYPE", "connection", "show"]).unwrap_or_default().lines().map(fields).filter(|f| f.len() > 1 && f[1].contains("wireless")).map(|f| f[0].clone()).collect();
    parse_nets(&out_in("nmcli", &["-t", "-f", "IN-USE,SIGNAL,SECURITY,SSID", "device", "wifi", "list"], 20).unwrap_or_default(), &known)
}
/// Un réseau connu ou libre se rejoint d'ici. Pour les autres, c'est le système qui demande le mot de passe.
pub fn join(n: &Net) -> bool {
    if n.known { out_in("nmcli", &["connection", "up", "id", &n.name], 40).is_some() } else if !n.secure { out_in("nmcli", &["device", "wifi", "connect", &n.name], 40).is_some() } else { settings("wifi") }
}
pub fn set_wifi(on: bool) { out("nmcli", &["radio", "wifi", if on { "on" } else { "off" }]); }
pub fn settings(page: &str) -> bool {
    let (g, k) = match page { "wifi" => ("wifi", "kcm_networkmanagement"), "bluetooth" => ("bluetooth", "kcm_bluetooth"), "son" => ("sound", "kcm_pulseaudio"), _ => ("", "") };
    let kde = std::env::var("XDG_CURRENT_DESKTOP").is_ok_and(|d| d.contains("KDE"));
    if kde { start("systemsettings", if k.is_empty() { &[] } else { std::slice::from_ref(&k) }) } else { start("gnome-control-center", if g.is_empty() { &[] } else { std::slice::from_ref(&g) }) || start("cinnamon-settings", if g.is_empty() { &[] } else { std::slice::from_ref(&g) }) || start("xfce4-settings-manager", &[]) || start("nm-connection-editor", &[]) }
}
pub fn devices() -> Option<Vec<Device>> {
    let l = out("bluetoothctl", &["devices", "Paired"]).filter(|s| s.contains("Device ")).or_else(|| out("bluetoothctl", &["paired-devices"]))?;
    Some(l.lines().filter_map(|l| { let mut p = l.strip_prefix("Device ")?.splitn(2, ' '); let id = p.next()?.to_string(); let i = out("bluetoothctl", &["info", &id]).unwrap_or_default();
        let battery = i.lines().find(|l| l.contains("Battery Percentage")).and_then(|l| l.rsplit_once('(')?.1.trim_end_matches(')').parse().ok()); Some(Device { name: p.next().unwrap_or(&id).to_string(), connected: i.contains("Connected: yes"), battery, id }) }).collect())
}
pub fn link(id: &str, on: bool) -> bool { out_in("bluetoothctl", &[if on { "connect" } else { "disconnect" }, id], 20).is_some() }

// MARK: Musique

fn bus() -> Option<&'static zbus::blocking::Connection> { static B: OnceLock<Option<zbus::blocking::Connection>> = OnceLock::new(); B.get_or_init(|| zbus::blocking::Connection::session().ok()).as_ref() }
fn player(name: &str) -> Option<zbus::blocking::Proxy<'static>> { zbus::blocking::Proxy::new(bus()?, name.to_string(), "/org/mpris/MediaPlayer2", "org.mpris.MediaPlayer2.Player").ok() }
fn media() -> Option<Media> {
    let names: Vec<String> = bus()?.call_method(Some("org.freedesktop.DBus"), "/", Some("org.freedesktop.DBus"), "ListNames", &()).ok()?.body().deserialize().ok()?;
    let mut l: Vec<Media> = names.into_iter().filter(|n| n.starts_with("org.mpris.MediaPlayer2.")).filter_map(|n| {
        let p = player(&n)?; let state: String = p.get_property("PlaybackStatus").ok()?; let m: HashMap<String, zbus::zvariant::OwnedValue> = p.get_property("Metadata").unwrap_or_default();
        let title = m.get("xesam:title").and_then(|v| v.downcast_ref::<String>().ok()).unwrap_or_default(); let artist = m.get("xesam:artist").and_then(|v| Vec::<String>::try_from(v.try_clone().ok()?).ok()).unwrap_or_default().join(", ");
        (state != "Stopped" && !title.is_empty()).then_some(Media { player: n, title, artist, playing: state == "Playing" })
    }).collect();
    l.sort_by_key(|m| !m.playing); l.into_iter().next()
}
pub fn track(m: &Media, t: Track) { if let Some(p) = player(&m.player) { let _ = p.call_method(match t { Track::Toggle => "PlayPause", Track::Next => "Next", Track::Previous => "Previous" }, &()); } }

// MARK: Marche, corbeille, captures

pub fn power(p: Power) {
    match p { Power::Lock => { if !start("loginctl", &["lock-session"]) { start("xdg-screensaver", &["lock"]); } } Power::Sleep => { start("systemctl", &["suspend"]); } Power::Restart => { start("systemctl", &["reboot"]); } Power::Off => { start("systemctl", &["poweroff"]); }
        Power::Logout => { if let Ok(s) = std::env::var("XDG_SESSION_ID") { start("loginctl", &["terminate-session", &s]); } } }
}
fn trash_dir() -> Option<PathBuf> { Some(dirs::data_dir()?.join("Trash/files")) }
fn trash() -> usize { trash_dir().and_then(|d| fs::read_dir(d).ok()).map_or(0, |d| d.count()) }
pub fn open_trash() { if !start("gio", &["open", "trash:///"]) && let Some(d) = trash_dir() { open(d); } }
pub fn empty_trash() -> bool { trash::os_limited::list().and_then(trash::os_limited::purge_all).is_ok() }
/// La capture passe par le bureau lui-même : c'est la seule voie permise sous Wayland.
pub fn shot(area: bool, to: &Path) -> Option<PathBuf> {
    let t = to.to_str()?;
    if wayland() && let Some(p) = portal(area) { fs::copy(p, to).ok()?; return Some(to.into()) }
    let tries: &[(&str, &[&str])] = if area { &[("gnome-screenshot", &["-a", "-f", t]), ("spectacle", &["-rbn", "-o", t]), ("xfce4-screenshooter", &["-r", "-s", t]), ("maim", &["-s", t]), ("scrot", &["-s", t])] } else { &[("gnome-screenshot", &["-f", t]), ("spectacle", &["-fbn", "-o", t]), ("xfce4-screenshooter", &["-f", "-s", t]), ("maim", &[t]), ("scrot", &[t])] };
    for (tool, a) in tries { if out_in(tool, a, 90).is_some() && to.exists() { return Some(to.into()) } }
    fs::copy(portal(area)?, to).ok()?; Some(to.into())
}
fn portal(area: bool) -> Option<PathBuf> {
    use zbus::zvariant::{OwnedObjectPath, OwnedValue, Value};
    let b = bus()?; let p = zbus::blocking::Proxy::new(b, "org.freedesktop.portal.Desktop", "/org/freedesktop/portal/desktop", "org.freedesktop.portal.Screenshot").ok()?;
    let token = format!("bulle{}", crate::store::id()); let me = b.unique_name()?.trim_start_matches(':').replace('.', "_"); let path = format!("/org/freedesktop/portal/desktop/request/{me}/{token}");
    let r = zbus::blocking::Proxy::new(b, "org.freedesktop.portal.Desktop", path, "org.freedesktop.portal.Request").ok()?; let mut s = r.receive_signal("Response").ok()?;
    let o: HashMap<&str, Value> = HashMap::from([("handle_token", token.as_str().into()), ("interactive", area.into())]); let _: OwnedObjectPath = p.call("Screenshot", &("", o)).ok()?;
    let (code, v): (u32, HashMap<String, OwnedValue>) = s.next()?.body().deserialize().ok()?; if code != 0 { return None }
    let u = v.get("uri")?.downcast_ref::<String>().ok()?; Some(PathBuf::from(decode(u.strip_prefix("file://")?)))
}
fn decode(s: &str) -> String { let b = s.as_bytes(); let (mut o, mut i) = (vec![], 0); while i < b.len() { if b[i] == b'%' && let Some(x) = s.get(i + 1..i + 3).and_then(|x| u8::from_str_radix(x, 16).ok()) { o.push(x); i += 3 } else { o.push(b[i]); i += 1 } } String::from_utf8_lossy(&o).into_owned() }

pub fn wallpaper() -> Option<PathBuf> {
    let dark = out("gsettings", &["get", "org.gnome.desktop.interface", "color-scheme"]).is_some_and(|s| s.contains("dark"));
    for (schema, key) in [("org.cinnamon.desktop.background", "picture-uri"), ("org.gnome.desktop.background", if dark { "picture-uri-dark" } else { "picture-uri" })] {
        if schema.contains("cinnamon") && !std::env::var("XDG_CURRENT_DESKTOP").is_ok_and(|d| d.contains("innamon")) { continue }
        if let Some(p) = out("gsettings", &["get", schema, key]).and_then(|s| Some(PathBuf::from(decode(s.trim().trim_matches('\'').strip_prefix("file://")?)))).filter(|p| p.is_file()) { return Some(p) }
    }
    let k = fs::read_to_string(dirs::config_dir()?.join("plasma-org.kde.plasma.desktop-appletsrc")).ok()?; k.lines().filter_map(|l| l.strip_prefix("Image=")).map(|p| PathBuf::from(p.trim_start_matches("file://"))).find(|p| p.is_file())
}
pub fn bare() {} pub fn floor() -> Option<f32> { let x = x()?; let v = x.u32s(x.root, x.a._NET_WORKAREA); Some((v.get(1)? + v.get(3)?) as f32) }
pub fn autostart(on: bool) -> bool {
    let Some(d) = dirs::config_dir().map(|d| d.join("autostart")) else { return false }; let f = d.join("bulle.desktop"); if !on { return fs::remove_file(f).is_ok() }
    // Une AppImage se déplie ailleurs à chaque lancement : c'est elle qu'il faut relancer.
    let Some(exe) = std::env::var_os("APPIMAGE").map(PathBuf::from).or_else(|| std::env::current_exe().ok()) else { return false };
    let _ = fs::create_dir_all(d); fs::write(f, format!("[Desktop Entry]\nType=Application\nName=Bulle\nExec=\"{}\"\nX-GNOME-Autostart-enabled=true\n", exe.display())).is_ok()
}

// MARK: Apps

pub fn parse_entry(s: &str, lang: &str) -> Option<App> {
    let mut m: HashMap<&str, &str> = HashMap::new(); let mut on = false;
    for l in s.lines().map(str::trim) { if l.starts_with('[') { on = l == "[Desktop Entry]"; continue } if on && let Some((k, v)) = l.split_once('=') { m.entry(k.trim()).or_insert(v.trim()); } }
    if m.get("Type") != Some(&"Application") || ["NoDisplay", "Hidden"].iter().any(|k| m.get(k) == Some(&"true")) { return None }
    let local = |k: &str| m.get(format!("{k}[{lang}]").as_str()).or_else(|| m.get(k)).copied().unwrap_or("").to_string(); let run = m.get("Exec")?.to_string();
    let mut keys = vec![]; if let Some(c) = m.get("StartupWMClass") { keys.push(c.to_lowercase()) }
    let a = split(&run); if let Some(p) = a.iter().find(|w| !w.contains('=') && *w != "env").and_then(|w| Path::new(w).file_name()) { let n = p.to_string_lossy().to_lowercase(); if !["sh", "bash", "python3", "flatpak", "snap", "java"].contains(&n.as_str()) { keys.push(n) } }
    Some(App { name: local("Name"), words: format!("{} {}", local("GenericName"), local("Keywords")), run, icon: m.get("Icon").unwrap_or(&"").to_string(), keys, terminal: m.get("Terminal") == Some(&"true"), ..Default::default() })
}
fn data_dirs() -> Vec<PathBuf> {
    let mut v: Vec<PathBuf> = dirs::data_dir().into_iter().collect(); let s = std::env::var("XDG_DATA_DIRS").ok().filter(|s| !s.is_empty()).unwrap_or("/usr/local/share:/usr/share".into()); v.extend(s.split(':').map(PathBuf::from));
    v.extend(["/var/lib/flatpak/exports/share", "/var/lib/snapd/desktop", "/usr/share"].map(PathBuf::from)); if let Some(h) = dirs::data_dir() { v.push(h.join("flatpak/exports/share")) } let mut seen = std::collections::HashSet::new(); v.retain(|p| seen.insert(p.clone())); v
}
fn walk(d: &Path, deep: u8, f: &mut dyn FnMut(PathBuf)) { for e in fs::read_dir(d).into_iter().flatten().flatten() { let p = e.path(); if p.is_dir() { if deep > 0 { walk(&p, deep - 1, f) } } else { f(p) } } }
pub fn apps() -> Vec<App> {
    let lang = std::env::var("LANG").unwrap_or_default().chars().take(2).collect::<String>(); let mut m: HashMap<String, Option<App>> = HashMap::new();
    for d in data_dirs() { let root = d.join("applications"); walk(&root, 3, &mut |p| {
        if p.extension().is_none_or(|e| e != "desktop") { return } let id = p.strip_prefix(&root).unwrap_or(&p).to_string_lossy().trim_end_matches(".desktop").replace('/', "-");
        // Le premier dossier gagne : l'utilisateur peut cacher une app du système.
        m.entry(id.clone()).or_insert_with(|| { let mut a = parse_entry(&fs::read_to_string(&p).ok()?, &lang)?; let k = id.to_lowercase(); if let Some(s) = k.rsplit('.').next().filter(|s| *s != k) { a.keys.push(s.into()) } a.keys.push(k); a.id = id; Some(a) });
    }) }
    m.into_values().flatten().filter(|a| a.id != "bulle").collect()
}
pub fn launch(a: &App) -> bool {
    let mut w: Vec<String> = split(&a.run).into_iter().filter(|w| !(w.len() == 2 && w.starts_with('%') && w != "%%")).map(|w| w.replace("%%", "%")).collect(); if w.is_empty() { return false }
    if a.terminal { let t = ["x-terminal-emulator", "gnome-terminal", "konsole", "xfce4-terminal", "xterm"].into_iter().find(|t| out("which", &[t]).is_some()).unwrap_or("xterm"); w.splice(0..0, [t.to_string(), if t == "gnome-terminal" { "--".into() } else { "-e".into() }]); }
    start(&w[0], &w[1..].iter().map(String::as_str).collect::<Vec<_>>())
}
pub fn icon(a: &App) -> Option<image::RgbaImage> {
    static I: OnceLock<HashMap<String, (i32, PathBuf)>> = OnceLock::new(); static ONE: Mutex<()> = Mutex::new(()); let _one = ONE.lock().ok();
    if a.icon.starts_with('/') { return crate::art::load(Path::new(&a.icon)).filter(crate::art::visible) }
    let all = I.get_or_init(|| {
        let mine = out("gsettings", &["get", "org.gnome.desktop.interface", "icon-theme"]).map(|s| s.trim().trim_matches('\'').to_string()).unwrap_or_default(); let mut m: HashMap<String, (i32, PathBuf)> = HashMap::new();
        for d in data_dirs() {
            for (rank, t) in [mine.as_str(), "hicolor", "Yaru", "Papirus", "breeze", "Adwaita", "gnome"].iter().enumerate().filter(|t| !t.1.is_empty()) { walk(&d.join("icons").join(t), 4, &mut |p| {
                let s = p.to_string_lossy(); if !s.contains("/apps") { return } let e = p.extension().and_then(|e| e.to_str()).unwrap_or(""); if e != "svg" && e != "png" { return }
                let px = if e == "svg" && s.contains("scalable") { 256 } else { s.split(['/', 'x', '@']).filter_map(|w| w.parse::<i32>().ok()).max().unwrap_or(48) }; if s.contains("symbolic") { return }
                let score = px.min(256) - rank as i32 * 300; let k = p.file_stem().unwrap().to_string_lossy().to_string(); if m.get(&k).is_none_or(|o| o.0 < score) { m.insert(k, (score, p.clone())); }
            }) }
            walk(&d.join("pixmaps"), 0, &mut |p| if let Some(k) = p.file_stem() { m.entry(k.to_string_lossy().into()).or_insert((-9999, p.clone())); });
        } m });
    crate::art::load(&all.get(&a.icon).or_else(|| all.get(a.icon.trim_end_matches(".png")))?.1).filter(crate::art::visible)
}

pub fn status(old: &Status, slow: bool) -> Status {
    Status { windows: windows(), volume: volume(), media: media(), light: if slow { light() } else { old.light }, battery: if slow { battery() } else { old.battery }, wifi: if slow { wifi() } else { old.wifi.clone() }, trash: if slow { trash() } else { old.trash } }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test] fn sorties_des_outils() {
        assert_eq!(parse_wpctl("Volume: 0.45 [MUTED]\n"), Some((0.45, true))); assert_eq!(parse_wpctl("Volume: 1.00"), Some((1.0, false)));
        assert_eq!(parse_pactl("Volume: front-left: 32768 /  50% / -18.06 dB,   front-right: 32768 /  50% / -18.06 dB"), Some(0.5));
        let l = parse_nets(" :80:WPA2:Maison\n*:60:WPA2:Maison\n :90::Gare\\: libre\n :20:WPA2:\n :99:WPA3:Voisin\n", &["Maison".into()]);
        assert_eq!(l.iter().map(|n| (n.name.as_str(), n.active, n.secure, n.signal)).collect::<Vec<_>>(), [("Maison", true, true, 80), ("Voisin", false, true, 99), ("Gare: libre", false, false, 90)]);
    }
    #[test] fn lanceurs() {
        let a = parse_entry("[Desktop Entry]\nType=Application\nName=Files\nName[fr]=Fichiers\nExec=env A=1 /usr/bin/nautilus --new-window %U\nIcon=x\nStartupWMClass=Org.Nautilus\n[Desktop Action b]\nName=Non\n", "fr").unwrap();
        assert_eq!((a.name.as_str(), a.keys), ("Fichiers", vec!["org.nautilus".to_string(), "nautilus".into()])); assert!(parse_entry("[Desktop Entry]\nType=Application\nName=x\nExec=x\nNoDisplay=true", "fr").is_none());
    }
}

// MARK: Presse-papiers

struct Watch { c: RustConnection, w: Window, board: Atom, targets: Atom, hint: Atom }
fn watch() -> Option<&'static Watch> {
    use x11rb::protocol::xfixes::{ConnectionExt as _, SelectionEventMask}; static S: OnceLock<Option<Watch>> = OnceLock::new();
    S.get_or_init(|| { let (c, n) = x11rb::connect(None).ok()?; let s = &c.setup().roots[n]; let (root, vis) = (s.root, s.root_visual); let w = c.generate_id().ok()?; c.create_window(0, w, root, 0, 0, 1, 1, 0, WindowClass::INPUT_ONLY, vis, &CreateWindowAux::new()).ok()?; let a = |n: &str| Some(c.intern_atom(false, n.as_bytes()).ok()?.reply().ok()?.atom); let (board, targets, hint) = (a("CLIPBOARD")?, a("TARGETS")?, a("x-kde-passwordManagerHint")?);
        c.xfixes_query_version(5, 0).ok()?.reply().ok()?; c.xfixes_select_selection_input(w, board, SelectionEventMask::SET_SELECTION_OWNER).ok()?; c.flush().ok()?; Some(Watch { c, w, board, targets, hint }) }).as_ref()
}
/// Attend que quelque chose de nouveau soit copié.
pub fn copied() { let Some(x) = watch() else { return std::thread::sleep(Duration::from_secs(1)) }; loop { match x.c.wait_for_event() { Ok(x11rb::protocol::Event::XfixesSelectionNotify(_)) => return std::thread::sleep(Duration::from_millis(80)), Ok(_) => {} Err(_) => return std::thread::sleep(Duration::from_secs(2)) } } }
/// Marque posée par les gestionnaires de mots de passe.
pub fn secret() -> bool {
    let Some(x) = watch() else { return false }; (|| { x.c.convert_selection(x.w, x.board, x.targets, x.targets, x11rb::CURRENT_TIME).ok()?; x.c.flush().ok()?; let end = Instant::now() + Duration::from_millis(400);
        while Instant::now() < end { if let Some(x11rb::protocol::Event::SelectionNotify(e)) = x.c.poll_for_event().ok()? { if e.property == 0 { return None } let r = x.c.get_property(true, x.w, x.targets, AtomEnum::ANY, 0, 1024).ok()?.reply().ok()?; return Some(r.value32()?.any(|a| a == x.hint)) } std::thread::sleep(Duration::from_millis(5)) } None })().unwrap_or(false)
}
pub fn beep() { if !start("canberra-gtk-play", &["-i", "complete"]) { start("paplay", &["/usr/share/sounds/freedesktop/stereo/complete.oga"]); } }
