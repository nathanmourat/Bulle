//! Windows 10 et 11, par les fonctions du système : aucun outil à installer.
use super::*;
use std::{ffi::c_void, path::Path, sync::mpsc::Sender};
use ::windows::{
    Media::Control::{GlobalSystemMediaTransportControlsSession as Session, GlobalSystemMediaTransportControlsSessionManager as Sessions, GlobalSystemMediaTransportControlsSessionPlaybackStatus as Playback},
    Win32::{
        Foundation::*, Globalization::GetUserDefaultLocaleName,
        Graphics::{Dwm::*, Gdi::*},
        Media::Audio::{Endpoints::IAudioEndpointVolume, IMMDeviceEnumerator, MMDeviceEnumerator, eMultimedia, eRender},
        NetworkManagement::WiFi::*,
        Storage::EnhancedStorage::{PKEY_AppUserModel_ID, PKEY_Link_TargetParsingPath},
        System::{Com::{StructuredStorage::PropVariantToStringAlloc, *}, DataExchange::*, Diagnostics::Debug::MessageBeep, Power::*, Shutdown::*, Threading::*},
        UI::{Input::KeyboardAndMouse::*, Shell::{PropertiesSystem::*, *}, WindowsAndMessaging::*},
    },
    core::{BOOL, HSTRING, Interface, PCWSTR, PWSTR, w},
};

/// Chaque fil qui parle au système doit s'annoncer une fois.
fn com() { thread_local! { static ON: () = unsafe { let _ = CoInitializeEx(None, COINIT_APARTMENTTHREADED); } } ON.with(|_| ()) }
fn taken(p: PWSTR) -> Option<String> { if p.is_null() { return None } unsafe { let s = p.to_string().ok(); CoTaskMemFree(Some(p.0 as *const c_void)); s } }
fn wide(b: &[u16]) -> String { String::from_utf16_lossy(&b[..b.iter().position(|c| *c == 0).unwrap_or(b.len())]) }
pub fn locale() -> String { let mut b = [0u16; 85]; unsafe { GetUserDefaultLocaleName(&mut b); } wide(&b) }

// MARK: Fenêtres

pub fn cursor() -> Option<(f32, f32)> { let mut p = POINT::default(); unsafe { GetCursorPos(&mut p).ok()? } Some((p.x as f32, p.y as f32)) }
pub fn wayland() -> bool { false }
fn exe(pid: u32) -> Option<String> { unsafe { let h = OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, false, pid).ok()?; let mut b = [0u16; 1024]; let mut n = 1024; let r = QueryFullProcessImageNameW(h, PROCESS_NAME_WIN32, PWSTR(b.as_mut_ptr()), &mut n); let _ = CloseHandle(h); r.ok()?; Some(wide(&b).to_lowercase()) } }
fn aumid(w: HWND) -> Option<String> { unsafe { let s: IPropertyStore = SHGetPropertyStoreForWindow(w).ok()?; let v = s.GetValue(&PKEY_AppUserModel_ID).ok()?; taken(PropVariantToStringAlloc(&v).ok()?).filter(|s| !s.is_empty()).map(|s| s.to_lowercase()) } }
unsafe extern "system" fn each(w: HWND, l: LPARAM) -> BOOL { unsafe { (*(l.0 as *mut Vec<HWND>)).push(w) } true.into() }
fn full(w: HWND) -> bool {
    unsafe { let mut r = RECT::default(); let mut m = MONITORINFO { cbSize: size_of::<MONITORINFO>() as u32, ..Default::default() };
        // Une fenêtre agrandie garde sa barre de titre ; une vidéo ou un jeu plein écran n'en a pas.
        let bar = GetWindowLongPtrW(w, GWL_STYLE) as u32 & WS_CAPTION.0 == WS_CAPTION.0;
        !bar && GetWindowRect(w, &mut r).is_ok() && GetMonitorInfoW(MonitorFromWindow(w, MONITOR_DEFAULTTONEAREST), &mut m).as_bool() && r.left <= m.rcMonitor.left && r.top <= m.rcMonitor.top && r.right >= m.rcMonitor.right && r.bottom >= m.rcMonitor.bottom }
}
pub fn windows() -> Vec<Win> {
    com(); let mut l: Vec<HWND> = vec![]; let (me, front) = (std::process::id(), unsafe { GetForegroundWindow() });
    unsafe { let _ = EnumWindows(Some(each), LPARAM(&mut l as *mut _ as isize)); }
    l.into_iter().filter_map(|w| unsafe {
        let ex = GetWindowLongPtrW(w, GWL_EXSTYLE) as u32; let owned = GetWindow(w, GW_OWNER).is_ok_and(|o| !o.is_invalid());
        if !IsWindowVisible(w).as_bool() || ex & WS_EX_TOOLWINDOW.0 != 0 || (owned && ex & WS_EX_APPWINDOW.0 == 0) { return None }
        let mut cloak = 0u32; if DwmGetWindowAttribute(w, DWMWA_CLOAKED, &mut cloak as *mut _ as *mut c_void, 4).is_ok() && cloak != 0 { return None }
        let mut b = [0u16; 512]; GetWindowTextW(w, &mut b); let title = wide(&b); let mut pid = 0; GetWindowThreadProcessId(w, Some(&mut pid)); if title.is_empty() || pid == me { return None }
        let mut class = [0u16; 64]; GetClassNameW(w, &mut class); if ["Progman", "WorkerW"].contains(&wide(&class).as_str()) { return None }
        let mut keys: Vec<String> = aumid(w).into_iter().collect(); if let Some(p) = exe(pid) { if let Some(n) = p.rsplit('\\').next() { keys.push(n.into()) } keys.push(p) }
        Some(Win { id: w.0 as u64, title, keys, active: w == front, hidden: IsIconic(w).as_bool(), full: full(w) })
    }).collect()
}
fn h(id: u64) -> HWND { HWND(id as usize as *mut c_void) }
pub fn activate(id: u64) { unsafe { let w = h(id); if IsIconic(w).as_bool() { let _ = ShowWindow(w, SW_RESTORE); } let _ = SetForegroundWindow(w); } }
pub fn close(id: u64) { unsafe { let _ = PostMessageW(Some(h(id)), WM_CLOSE, WPARAM(0), LPARAM(0)); } }
pub fn minimize(id: u64) { unsafe { let _ = ShowWindow(h(id), SW_MINIMIZE); } }
pub fn show_desktop() { com(); unsafe { if let Ok(s) = CoCreateInstance::<_, IShellDispatch4>(&::windows::Win32::UI::Shell::Shell, None, CLSCTX_ALL) { let _ = s.ToggleDesktop(); } } }
pub fn reserve(title: &str, size: u32, from: u32, to: u32) {
    unsafe {
        let Ok(w) = FindWindowW(PCWSTR::null(), &HSTRING::from(title)) else { return }; let mut d = APPBARDATA { cbSize: size_of::<APPBARDATA>() as u32, hWnd: w, uEdge: ABE_BOTTOM, ..Default::default() };
        if size == 0 { SHAppBarMessage(ABM_REMOVE, &mut d); return }
        SHAppBarMessage(ABM_NEW, &mut d); let mut m = MONITORINFO { cbSize: size_of::<MONITORINFO>() as u32, ..Default::default() }; let _ = GetMonitorInfoW(MonitorFromWindow(w, MONITOR_DEFAULTTOPRIMARY), &mut m);
        d.rc = RECT { left: from as i32, right: to as i32, bottom: m.rcMonitor.bottom, top: m.rcMonitor.bottom - size as i32 }; SHAppBarMessage(ABM_QUERYPOS, &mut d); d.rc.top = d.rc.bottom - size as i32; SHAppBarMessage(ABM_SETPOS, &mut d);
    }
}
pub fn hotkeys(send: Sender<Hot>, wake: impl Fn() + Send + 'static) {
    std::thread::spawn(move || unsafe {
        let m = MOD_CONTROL | MOD_ALT | MOD_NOREPEAT; let all = [(VK_SPACE.0, Hot::Search), (b'V' as u16, Hot::Clips), (b'S' as u16, Hot::Shot), (b'D' as u16, Hot::Dock)];
        for (i, (k, _)) in all.iter().enumerate() { let _ = RegisterHotKey(None, i as i32, m, *k as u32); }
        let mut e = MSG::default(); while GetMessageW(&mut e, None, 0, 0).as_bool() { if e.message == WM_HOTKEY && let Some((_, h)) = all.get(e.wParam.0) { if send.send(*h).is_err() { break } wake() } }
    });
}

// MARK: Son, luminosité, batterie

fn sound() -> Option<IAudioEndpointVolume> { com(); unsafe { let e: IMMDeviceEnumerator = CoCreateInstance(&MMDeviceEnumerator, None, CLSCTX_ALL).ok()?; e.GetDefaultAudioEndpoint(eRender, eMultimedia).ok()?.Activate(CLSCTX_ALL, None).ok() } }
fn volume() -> Option<(f32, bool)> { let s = sound()?; unsafe { Some((s.GetMasterVolumeLevelScalar().ok()?, s.GetMute().ok()?.as_bool())) } }
pub fn set_volume(v: f32) { if let Some(s) = sound() { unsafe { let _ = s.SetMasterVolumeLevelScalar(v.clamp(0.0, 1.0), std::ptr::null()); } } }
pub fn set_mute(m: bool) { if let Some(s) = sound() { unsafe { let _ = s.SetMute(m, std::ptr::null()); } } }
fn shell(s: &str) -> Option<String> { out_in("powershell", &["-NoProfile", "-NonInteractive", "-Command", s], 12) }
/// Écran d'un portable. Un écran externe ne répond pas : la réglette n'apparaît alors pas.
fn light() -> Option<f32> { shell("(Get-CimInstance -Namespace root/WMI -ClassName WmiMonitorBrightness -ErrorAction Stop | Select-Object -First 1).CurrentBrightness")?.trim().parse::<f32>().ok().map(|v| v / 100.0) }
pub fn set_light(v: f32) { shell(&format!("Get-CimInstance -Namespace root/WMI -ClassName WmiMonitorBrightnessMethods | Invoke-CimMethod -MethodName WmiSetBrightness -Arguments @{{Timeout=0;Brightness={}}}", (v.clamp(0.02, 1.0) * 100.0) as u8)); }
fn battery() -> Option<Battery> {
    let mut s = SYSTEM_POWER_STATUS::default(); unsafe { GetSystemPowerStatus(&mut s).ok()? } if s.BatteryFlag & 128 != 0 || s.BatteryLifePercent > 100 { return None }
    Some(Battery { percent: s.BatteryLifePercent, charging: s.ACLineStatus == 1, minutes: (s.ACLineStatus != 1 && s.BatteryLifeTime != u32::MAX).then_some(s.BatteryLifeTime / 60) })
}

// MARK: Wi-Fi et Bluetooth

struct Wlan(HANDLE, ::windows::core::GUID);
impl Drop for Wlan { fn drop(&mut self) { unsafe { WlanCloseHandle(self.0, None); } } }
fn wlan() -> Option<Wlan> {
    unsafe { let (mut v, mut h) = (0, HANDLE::default()); if WlanOpenHandle(2, None, &mut v, &mut h) != 0 { return None } let mut l: *mut WLAN_INTERFACE_INFO_LIST = std::ptr::null_mut();
        if WlanEnumInterfaces(h, None, &mut l) != 0 || l.is_null() || (*l).dwNumberOfItems == 0 { if !l.is_null() { WlanFreeMemory(l as *const c_void); } WlanCloseHandle(h, None); return None }
        let g = (*l).InterfaceInfo[0].InterfaceGuid; WlanFreeMemory(l as *const c_void); Some(Wlan(h, g)) }
}
pub fn networks() -> Vec<Net> {
    let Some(w) = wlan() else { return vec![] }; let mut out: Vec<Net> = vec![];
    unsafe {
        WlanScan(w.0, &w.1, None, None, None); let mut l: *mut WLAN_AVAILABLE_NETWORK_LIST = std::ptr::null_mut(); if WlanGetAvailableNetworkList(w.0, &w.1, 0, None, &mut l) != 0 || l.is_null() { return out }
        for n in std::slice::from_raw_parts((*l).Network.as_ptr(), (*l).dwNumberOfItems as usize) {
            let name = String::from_utf8_lossy(&n.dot11Ssid.ucSSID[..(n.dot11Ssid.uSSIDLength as usize).min(32)]).into_owned(); if name.is_empty() { continue }
            let x = Net { signal: n.wlanSignalQuality as u8, secure: n.bSecurityEnabled.as_bool(), known: n.dwFlags & 2 != 0, active: n.dwFlags & 1 != 0, name };
            match out.iter_mut().find(|o| o.name == x.name) { Some(o) => { o.known |= x.known; o.active |= x.active; o.signal = o.signal.max(x.signal) } None => out.push(x) }
        }
        WlanFreeMemory(l as *const c_void);
    }
    out.sort_by_key(|n| (!n.active, !n.known, 100 - n.signal.min(100))); out
}
fn wifi() -> Option<(bool, Option<String>)> {
    let w = wlan()?; unsafe {
        let (mut n, mut p) = (0u32, std::ptr::null_mut::<c_void>()); let mut on = true;
        if WlanQueryInterface(w.0, &w.1, wlan_intf_opcode_radio_state, None, &mut n, &mut p, None) == 0 && !p.is_null() { let r = &*(p as *const WLAN_RADIO_STATE); on = r.dwNumberOfPhys == 0 || r.PhyRadioState[..(r.dwNumberOfPhys as usize).min(64)].iter().any(|s| s.dot11SoftwareRadioState == dot11_radio_state_on); WlanFreeMemory(p); }
        p = std::ptr::null_mut(); let mut name = None;
        if WlanQueryInterface(w.0, &w.1, wlan_intf_opcode_current_connection, None, &mut n, &mut p, None) == 0 && !p.is_null() { let c = &*(p as *const WLAN_CONNECTION_ATTRIBUTES); let s = &c.wlanAssociationAttributes.dot11Ssid; if c.isState == wlan_interface_state_connected { name = Some(String::from_utf8_lossy(&s.ucSSID[..(s.uSSIDLength as usize).min(32)]).into_owned()) } WlanFreeMemory(p); }
        Some((on, name))
    }
}
/// Un réseau connu se rejoint d'ici. Pour les autres, c'est Windows qui demande le mot de passe.
pub fn join(n: &Net) -> bool {
    if !n.known { return open("ms-availablenetworks:") } let Some(w) = wlan() else { return false }; let p = HSTRING::from(&n.name);
    let c = WLAN_CONNECTION_PARAMETERS { wlanConnectionMode: wlan_connection_mode_profile, strProfile: PCWSTR(p.as_ptr()), dot11BssType: dot11_BSS_type_any, ..Default::default() }; unsafe { WlanConnect(w.0, &w.1, &c, None) == 0 }
}
pub fn set_wifi(on: bool) { if let Some(w) = wlan() { let s = WLAN_PHY_RADIO_STATE { dwPhyIndex: 0, dot11SoftwareRadioState: if on { dot11_radio_state_on } else { dot11_radio_state_off }, ..Default::default() }; unsafe { WlanSetInterface(w.0, &w.1, wlan_intf_opcode_radio_state, size_of::<WLAN_PHY_RADIO_STATE>() as u32, &s as *const _ as *const c_void, None); } } }
pub fn settings(page: &str) -> bool { open(match page { "wifi" => "ms-settings:network-wifi", "bluetooth" => "ms-settings:bluetooth", "son" => "ms-settings:sound", "ecran" => "ms-settings:display", _ => "ms-settings:" }) }
/// Windows ne laisse pas une app connecter un casque : Bulle ouvre la page des réglages.
pub fn devices() -> Option<Vec<Device>> { None }
pub fn link(_: &str, _: bool) -> bool { settings("bluetooth") }

// MARK: Musique, marche, corbeille, captures

fn session() -> Option<Session> { com(); Sessions::RequestAsync().ok()?.join().ok()?.GetCurrentSession().ok() }
fn media() -> Option<Media> {
    let s = session()?; let p = s.TryGetMediaPropertiesAsync().ok()?.join().ok()?; let title = p.Title().ok()?.to_string_lossy(); if title.is_empty() { return None }
    Some(Media { player: s.SourceAppUserModelId().map(|s| s.to_string_lossy()).unwrap_or_default(), title, artist: p.Artist().map(|s| s.to_string_lossy()).unwrap_or_default(), playing: s.GetPlaybackInfo().and_then(|i| i.PlaybackStatus()).is_ok_and(|x| x == Playback::Playing) })
}
pub fn track(_: &Media, t: Track) { if let Some(s) = session() { let r = match t { Track::Toggle => s.TryTogglePlayPauseAsync(), Track::Next => s.TrySkipNextAsync(), Track::Previous => s.TrySkipPreviousAsync() }; if let Ok(r) = r { let _ = r.join(); } } }
pub fn power(p: Power) {
    match p { Power::Lock => unsafe { let _ = LockWorkStation(); }, Power::Sleep => unsafe { SetSuspendState(0, 0, 0); }, Power::Restart => { start("shutdown", &["/r", "/t", "0"]); } Power::Off => { start("shutdown", &["/s", "/t", "0"]); } Power::Logout => { start("shutdown", &["/l"]); } }
}
fn trash() -> usize { let mut i = SHQUERYRBINFO { cbSize: size_of::<SHQUERYRBINFO>() as u32, ..Default::default() }; unsafe { if SHQueryRecycleBinW(PCWSTR::null(), &mut i).is_err() { return 0 } } i.i64NumItems.max(0) as usize }
pub fn open_trash() { start("explorer", &["shell:RecycleBinFolder"]); }
/// Bulle a déjà demandé confirmation.
pub fn empty_trash() -> bool { com(); unsafe { SHEmptyRecycleBinW(None, PCWSTR::null(), SHERB_NOCONFIRMATION | SHERB_NOPROGRESSUI | SHERB_NOSOUND).is_ok() } }
/// Zone : l'outil de Windows, l'image arrive dans les copies. Écran entier : capture directe.
pub fn shot(area: bool, to: &Path) -> Option<PathBuf> {
    if area { open("ms-screenclip:"); return None }
    unsafe {
        let (x, y, w, h) = (GetSystemMetrics(SM_XVIRTUALSCREEN), GetSystemMetrics(SM_YVIRTUALSCREEN), GetSystemMetrics(SM_CXVIRTUALSCREEN), GetSystemMetrics(SM_CYVIRTUALSCREEN));
        let s = GetDC(None); let m = CreateCompatibleDC(Some(s)); let b = CreateCompatibleBitmap(s, w, h); let old = SelectObject(m, b.into()); let ok = BitBlt(m, 0, 0, w, h, Some(s), x, y, SRCCOPY).is_ok(); SelectObject(m, old);
        let i = if ok { pixels(b) } else { None }; let _ = DeleteObject(b.into()); let _ = DeleteDC(m); ReleaseDC(None, s);
        let mut i = i?; for p in i.pixels_mut() { p.0[3] = 255 } i.save(to).ok()?; Some(to.into())
    }
}
/// Une image de Windows en rouge, vert, bleu, transparence.
fn pixels(b: HBITMAP) -> Option<image::RgbaImage> {
    unsafe {
        let mut i = BITMAP::default(); if GetObjectW(b.into(), size_of::<BITMAP>() as i32, Some(&mut i as *mut _ as *mut c_void)) == 0 { return None } let (w, h) = (i.bmWidth, i.bmHeight.abs()); if w <= 0 || h <= 0 { return None }
        let mut info = BITMAPINFO { bmiHeader: BITMAPINFOHEADER { biSize: size_of::<BITMAPINFOHEADER>() as u32, biWidth: w, biHeight: -h, biPlanes: 1, biBitCount: 32, biCompression: BI_RGB.0, ..Default::default() }, ..Default::default() };
        let mut d = vec![0u8; w as usize * h as usize * 4]; let dc = GetDC(None); let n = GetDIBits(dc, b, 0, h as u32, Some(d.as_mut_ptr() as *mut c_void), &mut info, DIB_RGB_COLORS); ReleaseDC(None, dc); if n == 0 { return None }
        for p in d.as_chunks_mut::<4>().0 { p.swap(0, 2) } image::RgbaImage::from_raw(w as u32, h as u32, d)
    }
}
pub fn wallpaper() -> Option<PathBuf> { let mut b = [0u16; 260]; unsafe { SystemParametersInfoW(SPI_GETDESKWALLPAPER, 260, Some(b.as_mut_ptr() as *mut c_void), Default::default()).ok()? } Some(PathBuf::from(wide(&b))).filter(|p| p.is_file()) }
/// La fenêtre entière appartient à Bulle : sans cela, Windows garde une ligne d'un pixel en haut.
unsafe extern "system" fn whole(w: HWND, m: u32, a: WPARAM, b: LPARAM, id: usize, _: usize) -> LRESULT { unsafe {
    if m == WM_NCCALCSIZE && a.0 != 0 { return LRESULT(0) } if m == WM_NCDESTROY { let _ = RemovePropW(w, w!("Bulle.nue")); let _ = RemoveWindowSubclass(w, Some(whole), id); } DefSubclassProc(w, m, a, b)
} }
/// Enlève le liseré et l'ombre que Windows ajoute aux fenêtres sans barre de titre : le dock, la recherche, les widgets. À appeler depuis le fil des fenêtres.
pub fn bare() {
    unsafe extern "system" fn one(w: HWND, _: LPARAM) -> BOOL { unsafe {
        // Une fenêtre qui laisse passer les clics reste invisible tant que son opacité n'est pas dite, et l'oublie à chaque changement.
        if GetWindowLongPtrW(w, GWL_EXSTYLE) as u32 & WS_EX_LAYERED.0 != 0 && GetLayeredWindowAttributes(w, None, None, None).is_err() { let _ = SetLayeredWindowAttributes(w, COLORREF(0), 255, LWA_ALPHA); }
        if !GetPropW(w, w!("Bulle.nue")).0.is_null() { return true.into() } let (mut a, mut c) = (RECT::default(), RECT::default()); if GetWindowRect(w, &mut a).is_err() || GetClientRect(w, &mut c).is_err() || !IsWindowVisible(w).as_bool() { return true.into() }
        let _ = SetPropW(w, w!("Bulle.nue"), Some(HANDLE(1 as *mut c_void))); if (a.bottom - a.top) - (c.bottom - c.top) > 12 { return true.into() }
        let set = |k: DWMWINDOWATTRIBUTE, v: u32| { let _ = DwmSetWindowAttribute(w, k, &v as *const u32 as *const c_void, 4); }; set(DWMWA_BORDER_COLOR, 0xFFFF_FFFE); set(DWMWA_WINDOW_CORNER_PREFERENCE, DWMWCP_DONOTROUND.0 as u32); set(DWMWA_NCRENDERING_POLICY, DWMNCRP_DISABLED.0 as u32);
        if SetWindowSubclass(w, Some(whole), 1, 0).as_bool() { let _ = SetWindowPos(w, None, 0, 0, 0, 0, SWP_NOMOVE | SWP_NOSIZE | SWP_NOZORDER | SWP_NOACTIVATE | SWP_FRAMECHANGED); } true.into()
    } }
    unsafe { let _ = EnumThreadWindows(GetCurrentThreadId(), Some(one), LPARAM(0)); }
}
pub fn floor() -> Option<f32> { let mut r = RECT::default(); unsafe { SystemParametersInfoW(SPI_GETWORKAREA, 0, Some(&mut r as *mut _ as *mut c_void), Default::default()).ok()? } Some(r.bottom as f32) }
pub fn autostart(on: bool) -> bool {
    let k = r"HKCU\Software\Microsoft\Windows\CurrentVersion\Run"; let Ok(e) = std::env::current_exe() else { return false };
    if on { out("reg", &["add", k, "/v", "Bulle", "/t", "REG_SZ", "/d", &format!("\"{}\"", e.display()), "/f"]) } else { out("reg", &["delete", k, "/v", "Bulle", "/f"]) }.is_some()
}

// MARK: Apps

/// Le dossier « Applications » de Windows contient tout : programmes classiques et apps du Store.
pub fn apps() -> Vec<App> {
    com(); let mut l = vec![];
    unsafe {
        let Ok(f) = SHCreateItemFromParsingName::<_, _, IShellItem>(&HSTRING::from("shell:AppsFolder"), None) else { return l }; let Ok(e) = f.BindToHandler::<_, IEnumShellItems>(None, &BHID_EnumItems) else { return l };
        loop {
            let mut one = [None]; let mut n = 0; if e.Next(&mut one, Some(&mut n)).is_err() || n == 0 { break } let Some(i) = one[0].take() else { break };
            let (Some(name), Some(id)) = (i.GetDisplayName(SIGDN_NORMALDISPLAY).ok().and_then(taken), i.GetDisplayName(SIGDN_PARENTRELATIVEPARSING).ok().and_then(taken)) else { continue };
            let low = id.to_lowercase(); if low.starts_with("http") || low.ends_with(".url") || low.ends_with(".chm") || low.ends_with(".txt") || name.to_lowercase().starts_with("uninstall") || name.to_lowercase().starts_with("désinstall") { continue }
            let mut keys = vec![low]; if let Some(p) = i.cast::<IShellItem2>().ok().and_then(|i| i.GetString(&PKEY_Link_TargetParsingPath).ok()).and_then(taken) { let p = p.to_lowercase(); if let Some(n) = p.rsplit('\\').next().filter(|n| n.ends_with(".exe") && !["cmd.exe", "powershell.exe", "update.exe", "rundll32.exe"].contains(n)) { keys.push(n.into()) } keys.push(p) }
            l.push(App { id, name, keys, ..Default::default() });
        }
    }
    l.retain(|a| a.name != "Bulle"); l
}
fn item(a: &App) -> String { format!("shell:AppsFolder\\{}", a.id) }
pub fn launch(a: &App) -> bool { start("explorer", &[&item(a)]) }
pub fn icon(a: &App) -> Option<image::RgbaImage> {
    com(); unsafe { let f: IShellItemImageFactory = SHCreateItemFromParsingName(&HSTRING::from(item(a)), None).ok()?; let b = f.GetImage(SIZE { cx: 128, cy: 128 }, SIIGBF_ICONONLY).ok()?; let i = pixels(b); let _ = DeleteObject(b.into());
        // Ces images ont leur transparence déjà multipliée : on la défait.
        let mut i = i?; if i.pixels().all(|p| p.0[3] == 0) { for p in i.pixels_mut() { p.0[3] = 255 } } else { for p in i.pixels_mut() { let a = p.0[3] as u32; if a > 0 { for c in 0..3 { p.0[c] = (p.0[c] as u32 * 255 / a).min(255) as u8 } } } } Some(i) }
}
pub fn status(old: &Status, slow: bool) -> Status {
    Status { windows: windows(), volume: volume(), media: media(), light: if slow { light() } else { old.light }, battery: if slow { battery() } else { old.battery }, wifi: if slow { wifi() } else { old.wifi.clone() }, trash: if slow { trash() } else { old.trash } }
}

// MARK: Presse-papiers

/// Attend que quelque chose de nouveau soit copié.
pub fn copied() { use std::sync::atomic::{AtomicU32, Ordering}; static LAST: AtomicU32 = AtomicU32::new(0); loop { let n = unsafe { GetClipboardSequenceNumber() }; if LAST.swap(n, Ordering::Relaxed) != n { return } std::thread::sleep(Duration::from_millis(400)) } }
/// Marque posée par les gestionnaires de mots de passe.
pub fn secret() -> bool { [w!("ExcludeClipboardContentFromMonitorProcessing"), w!("Clipboard Viewer Ignore")].into_iter().any(|n| unsafe { let f = RegisterClipboardFormatW(n); f != 0 && IsClipboardFormatAvailable(f).is_ok() }) }
pub fn beep() { unsafe { let _ = MessageBeep(MB_ICONASTERISK); } }
