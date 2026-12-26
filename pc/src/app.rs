//! Le cœur : l'état de Bulle, les travaux de fond et les fenêtres ouvertes.
use crate::{cards::{Card, Cards}, i18n::{tr, trf}, settings::{self, Pal, Settings}, store, sys::{self, App, Device, Hot, Net, Status}, todo::Todos, tools::{Clip, Clips, Note, Timer}, ui, update::Release, widgets::Widgets};
use eframe::egui::*;
use std::{collections::{HashMap, HashSet}, path::PathBuf, sync::{Arc, Mutex, atomic::{AtomicBool, Ordering}, mpsc::{Receiver, Sender, channel}}, time::{Duration, Instant}};

pub enum Msg { Apps(Vec<App>), Icon(String, Option<image::RgbaImage>), Status(Status), Windows(Vec<sys::Win>), Nets(Vec<Net>), Devices(Option<Vec<Device>>), Files(Vec<PathBuf>), Clip(Clip), Say(&'static str, String), Wall(ColorImage), Anki(Result<Vec<Card>, String>), Shot(PathBuf), Update(Result<Option<Release>, String>, bool), Hot(Hot), Quit }
#[derive(Clone)]
pub struct Link { tx: Sender<Msg>, pub ctx: Context }
impl Link { pub fn send(&self, m: Msg) { let _ = self.tx.send(m); self.ctx.request_repaint(); } pub fn say(&self, i: &'static str, s: impl Into<String>) { self.send(Msg::Say(i, s.into())) } }

#[derive(Clone, Copy, PartialEq, Eq, Hash, Debug)]
pub enum Page { Search, Control, Clips, Timers, Notes, Calendar, Tasks, Cards, Settings, Widgets, Update }
impl Page {
    pub fn about(self) -> (&'static str, &'static str, [f32; 2]) {
        match self { Page::Search => ("Recherche", "recherche", [640.0, 460.0]), Page::Control => ("Centre de contrôle", "reglages", [360.0, 560.0]), Page::Clips => ("Copies", "copies", [460.0, 560.0]), Page::Timers => ("Minuteurs", "minuteur", [420.0, 480.0]), Page::Notes => ("Notes", "note", [760.0, 520.0]),
            Page::Calendar => ("Calendrier", "calendrier", [380.0, 440.0]), Page::Tasks => ("Tâches et projets", "tache", [880.0, 620.0]), Page::Cards => ("Fiches", "fiches", [720.0, 560.0]), Page::Settings => ("Réglages", "reglages", [780.0, 640.0]), Page::Widgets => ("Widgets", "widget", [640.0, 560.0]), Page::Update => ("Mise à jour", "bas", [460.0, 420.0]) }
    }
    /// Petites fenêtres sans barre de titre, qui se ferment quand on clique ailleurs.
    fn bare(self) -> bool { matches!(self, Page::Search | Page::Control) }
}
pub struct Toast { pub icon: &'static str, pub text: String, pub end: Instant, pub open: Option<PathBuf> }
/// Question posée avant un geste qu'on ne peut pas défaire.
#[derive(Clone, Copy, PartialEq, Debug)]
pub enum Ask { Trash, Power(sys::Power) }

pub struct Bulle {
    pub link: Link, rx: Receiver<Msg>, pub set: Settings, kept: Settings, pub apps: Vec<App>, pub icons: HashMap<String, Option<TextureHandle>>, asked: HashSet<String>, pub st: Status, pub nets: Option<Vec<Net>>, pub devices: Option<Vec<Device>>,
    pub files: Vec<PathBuf>, pub open: Vec<(Page, Instant)>, pub toasts: Vec<Toast>, pub dock: crate::dock::Dock, pub search: crate::search::Search, pub clips: Clips, pub timers: Vec<Timer>, pub notes: Vec<Note>, pub tools: crate::tools::State, pub todos: Todos, pub plan: crate::plan::State,
    pub cards: Cards, pub study: crate::study::State, pub widgets: Widgets, pub update: crate::update::State, pub wall: Option<TextureHandle>, pub ask: Option<Ask>, pub fake: bool, pub near: Arc<AtomicBool>, pub zone: Arc<Mutex<Option<Rect>>>, pub recording: Arc<AtomicBool>, focus: Option<Page>,
}

impl Bulle {
    /// `fake` : pour les essais, rien ne tourne en fond et rien n'est lu sur le PC.
    pub fn new(ctx: &Context, fake: bool) -> Self {
        let mut set = if fake { Settings::default() } else { Settings::load() }; crate::i18n::set(set.lang.unwrap_or_else(|| if fake { 0 } else { crate::i18n::system() }));
        if set.pinned.is_empty() && !set.started && fake { set.pinned = ["fichiers", "navigateur", "courriel", "calendrier", "musique", "photos"].map(String::from).into() }
        // Lancé sur un Mac, pour essai seulement : aucune donnée de la personne n'est lue.
        if cfg!(target_os = "macos") { set.files = false; set.clips = false; set.updates = false }
        settings::fonts(ctx); settings::style(ctx, &set); ui::install(ctx, Pal::of(&set)); let (tx, rx) = channel(); let link = Link { tx, ctx: ctx.clone() }; let recording = Arc::new(AtomicBool::new(set.clips));
        let mut b = Bulle { link, rx, kept: set.clone(), set, apps: vec![], icons: HashMap::new(), asked: HashSet::new(), st: Status::default(), nets: None, devices: None, files: vec![], open: vec![], toasts: vec![], dock: Default::default(), search: Default::default(), clips: Default::default(), timers: vec![], notes: vec![], tools: Default::default(),
            todos: Default::default(), plan: Default::default(), cards: Default::default(), study: Default::default(), widgets: Default::default(), update: Default::default(), wall: None, ask: None, fake, near: Default::default(), zone: Default::default(), recording, focus: None };
        if fake { use sys::faux; b.apps = faux::apps(); b.st = faux::status(&b.st, true); b.nets = Some(faux::networks()); b.devices = faux::devices(); return b }
        b.clips = Clips::load(); b.timers = store::load("minuteurs"); b.notes = store::load("notes"); b.todos = Todos::load(); b.cards = Cards::load(); b.widgets = Widgets::load(); b.background(); b
    }
    pub fn job(&self, f: impl FnOnce(Link) + Send + 'static) { if self.fake { return } let l = self.link.clone(); std::thread::spawn(move || f(l)); }
    fn background(&mut self) {
        self.job(|l| l.send(Msg::Apps(sys::apps())));
        self.job(|l| { let mut s = Status::default(); for n in 0u64.. { if n.is_multiple_of(4) { let new = sys::status(&s, n.is_multiple_of(16)); if new != s { s = new; l.send(Msg::Status(s.clone())) } } else { let w = sys::windows(); if w != s.windows { s.windows = w; l.send(Msg::Windows(s.windows.clone())) } } std::thread::sleep(Duration::from_millis(600)) } });
        let (near, zone) = (self.near.clone(), self.zone.clone());
        self.job(move |l| loop { std::thread::sleep(Duration::from_millis(40)); let Some((x, y)) = sys::cursor() else { near.store(true, Ordering::Relaxed); std::thread::sleep(Duration::from_secs(1)); continue };
            let on = zone.lock().unwrap().is_some_and(|r| r.contains(pos2(x, y))); if near.swap(on, Ordering::Relaxed) != on { l.ctx.request_repaint() } });
        let rec = self.recording.clone(); self.job(move |l| crate::tools::watch(l, rec));
        let l = self.link.clone(); let (tx, rx) = channel(); let c = l.ctx.clone(); sys::hotkeys(tx, move || c.request_repaint()); std::thread::spawn(move || for h in rx { l.send(Msg::Hot(h)) });
        crate::ipc::serve(self.link.clone()); self.wallpaper(); self.index();
        if self.set.updates { self.job(|l| { std::thread::sleep(Duration::from_secs(20)); loop { l.send(Msg::Update(crate::update::look(), true)); std::thread::sleep(Duration::from_secs(86_400)) } }) }
    }
    pub fn wallpaper(&self) { if self.set.blur { self.job(|l| { let Some(i) = sys::wallpaper().and_then(|p| crate::art::load(&p)) else { return }; let i = image::imageops::thumbnail(&i, 320, 180); l.send(Msg::Wall(ui::color(&image::imageops::fast_blur(&i, 7.0)))) }) } }
    pub fn index(&self) { if self.set.files { self.job(|l| l.send(Msg::Files(crate::search::index()))) } }
    pub fn say(&mut self, icon: &'static str, s: impl Into<String>) { self.toasts.push(Toast { icon, text: s.into(), end: Instant::now() + Duration::from_secs(4), open: None }); if self.toasts.len() > 4 { self.toasts.remove(0); } self.link.ctx.request_repaint(); }

    pub fn show(&mut self, p: Page) {
        self.focus = Some(p); if self.open.iter().any(|o| o.0 == p) { return } self.open.push((p, Instant::now()));
        match p { Page::Search => self.search.fresh(), Page::Control => { self.ask = None; self.scan() } _ => {} }
    }
    pub fn hide(&mut self, p: Page) { self.open.retain(|o| o.0 != p); }
    pub fn toggle(&mut self, p: Page) { if self.open.iter().any(|o| o.0 == p) { self.hide(p) } else { self.show(p) } }
    pub fn scan(&self) { self.job(|l| l.send(Msg::Nets(sys::networks()))); self.job(|l| l.send(Msg::Devices(sys::devices()))); }
    pub fn app(&self, id: &str) -> Option<&App> { self.apps.iter().find(|a| a.id == id) }
    /// Fenêtres d'une app : la clé la plus précise d'abord, pour ne pas confondre deux apps lancées par le même programme.
    pub fn windows(&self, id: &str) -> Vec<&sys::Win> { self.st.windows.iter().filter(|w| self.owner(w).is_some_and(|a| a.id == id)).collect() }
    pub fn owner(&self, w: &sys::Win) -> Option<&App> { w.keys.iter().find_map(|k| self.apps.iter().find(|a| a.keys.contains(k))) }
    pub fn icon(&mut self, id: &str) -> Option<TextureHandle> {
        if let Some(i) = self.icons.get(id) { return i.clone() }
        if !self.fake && self.asked.insert(id.to_string()) && let Some(a) = self.app(id).cloned() { self.job(move |l| { let i = sys::icon(&a).map(|i| if i.width() > 256 { image::imageops::thumbnail(&i, 256, 256 * i.height() / i.width()) } else { i }); l.send(Msg::Icon(a.id, i)) }) } None
    }
    pub fn launch(&mut self, id: &str) { if let Some(a) = self.app(id).cloned() { self.dock.bounce(id); self.job(move |l| if !sys::launch(&a) { l.say("croix", trf("{} ne s'est pas ouverte.", &[&a.name])) }); } }
    pub fn confirm(&mut self, a: Ask) {
        match a { Ask::Trash => self.job(|l| if sys::empty_trash() { l.say("coche", tr("Corbeille vidée")) } else { l.say("croix", tr("La corbeille n'a pas pu être vidée.")) }), Ask::Power(p) => self.job(move |_| sys::power(p)) } self.ask = None;
    }
    pub fn shot(&mut self, area: bool) {
        let dir = if self.set.shots.is_empty() { dirs::picture_dir().unwrap_or_else(|| store::sub("Captures")) } else { PathBuf::from(&self.set.shots) }; let to = dir.join(format!("Capture {}.png", chrono::Local::now().format("%Y-%m-%d %H.%M.%S")));
        self.open.retain(|o| !o.0.bare());
        // Le temps que la recherche ou le centre de contrôle disparaisse de l'image.
        self.job(move |l| { std::thread::sleep(Duration::from_millis(350)); let _ = std::fs::create_dir_all(&dir); if let Some(p) = sys::shot(area, &to) { l.send(Msg::Shot(p)) } });
    }
    fn take(&mut self, m: Msg) {
        match m {
            Msg::Apps(mut l) => { l.sort_by_key(|a| crate::i18n::fold(&a.name)); self.apps = l; if !self.set.started && !self.apps.is_empty() { self.set.started = true; self.set.pinned = crate::dock::first(&self.apps); self.show(Page::Settings) } }
            Msg::Icon(id, i) => { let t = i.map(|i| self.link.ctx.load_texture(&id, ui::color(&i), TextureOptions::LINEAR.with_mipmap_mode(Some(TextureFilter::Linear)))); self.icons.insert(id, t); }
            Msg::Status(s) => self.st = s, Msg::Windows(w) => self.st.windows = w, Msg::Nets(n) => self.nets = Some(n), Msg::Devices(d) => self.devices = d, Msg::Files(f) => self.files = f, Msg::Say(i, s) => self.say(i, s),
            Msg::Clip(c) => self.clips.add(c, self.set.clip_count), Msg::Wall(i) => self.wall = Some(self.link.ctx.load_texture("fond", i, TextureOptions::LINEAR)),
            Msg::Anki(Ok(l)) => { let (n, m) = self.cards.merge(l); self.cards.save(); self.say("fiches", trf("{} fiches ajoutées, {} mises à jour", &[&n, &m])) } Msg::Anki(Err(e)) => self.say("croix", e),
            Msg::Shot(p) => { self.say("capture", tr("Capture enregistrée")); if let Some(t) = self.toasts.last_mut() { t.open = Some(p); t.end += Duration::from_secs(4) } }
            Msg::Update(r, quiet) => { let new = r.as_ref().ok().and_then(|r| r.as_ref()).map(|r| r.version.clone()); self.update.take(r); if let Some(v) = new && quiet && v != self.set.skipped { self.show(Page::Update) } }
            Msg::Hot(h) => match h { Hot::Search => self.toggle(Page::Search), Hot::Clips => self.toggle(Page::Clips), Hot::Shot => self.shot(true), Hot::Dock => self.dock.hidden = !self.dock.hidden }, Msg::Quit => self.link.ctx.send_viewport_cmd_to(ViewportId::ROOT, ViewportCommand::Close),
        }
    }
    /// Reçoit les nouvelles du fond et enregistre les réglages changés.
    pub fn tick(&mut self) {
        while let Ok(m) = self.rx.try_recv() { self.take(m) } self.toasts.retain(|t| t.end > Instant::now()); let c = self.link.ctx.clone(); if !self.toasts.is_empty() { c.request_repaint_after(Duration::from_millis(500)) }
        for t in crate::tools::ring(&mut self.timers) { self.say("minuteur", trf("{} : c'est fini", &[&t])); if let Some(t) = self.toasts.last_mut() { t.end += Duration::from_secs(20) } if !self.fake { sys::beep() } if !self.fake { store::save("minuteurs", &self.timers) } }
        if self.set != self.kept {
            if self.set.lang != self.kept.lang { crate::i18n::set(self.set.lang.unwrap_or_else(crate::i18n::system)) } self.recording.store(self.set.clips, Ordering::Relaxed); settings::style(&c, &self.set); ui::install(&c, Pal::of(&self.set));
            if !self.fake { if self.set.autostart != self.kept.autostart { let on = self.set.autostart; self.job(move |l| if !sys::autostart(on) { l.say("croix", tr("Le démarrage automatique n'a pas pu changer.")) }) } if self.set.blur && !self.kept.blur { self.wallpaper() } if self.set.files && !self.kept.files { self.index() } if !self.set.files { self.files.clear() } self.set.save() } self.kept = self.set.clone();
        }
    }
    pub fn page(&mut self, ui: &mut Ui, p: Page) {
        match p { Page::Search => crate::search::ui(self, ui), Page::Control => crate::control::ui(self, ui), Page::Clips => crate::tools::clips(self, ui), Page::Timers => crate::tools::timers(self, ui), Page::Notes => crate::tools::notes(self, ui), Page::Calendar => crate::tools::calendar(self, ui),
            Page::Tasks => crate::plan::ui(self, ui), Page::Cards => crate::study::ui(self, ui), Page::Settings => crate::prefs::ui(self, ui), Page::Widgets => crate::widgets::manage(self, ui), Page::Update => crate::update::ui(self, ui) }
    }
    fn pages(&mut self, c: &Context) {
        let screen = c.input(|i| i.viewport().monitor_size).unwrap_or(vec2(1280.0, 800.0));
        for (p, since) in self.open.clone() {
            let (name, _, [w, h]) = p.about(); let id = ViewportId::from_hash_of(("page", p)); let mut v = ViewportBuilder::default().with_title(format!("{} · Bulle", tr(name))).with_app_id("bulle").with_inner_size([w, h.min(screen.y - 90.0)]);
            v = if p.bare() { let at = if p == Page::Search { pos2((screen.x - w) / 2.0, screen.y * 0.2) } else { pos2((self.dock.right - w).clamp(8.0, screen.x - w - 8.0), (self.dock.top - h - 10.0).max(8.0)) }; v.with_decorations(false).with_transparent(true).with_taskbar(false).with_always_on_top().with_resizable(false).with_position(at).with_window_type(X11WindowType::Utility) } else { let d = 26.0 * (p as u8 % 6) as f32; v.with_min_inner_size([w * 0.8, h * 0.6]).with_position([((screen.x - w) / 2.0 - 60.0 + d).max(8.0), ((screen.y - h) / 2.0 - 90.0 + d).max(36.0)]) };
            let mut gone = false; let focus = self.focus == Some(p);
            c.show_viewport_immediate(id, v, |ui, _| {
                self.page(ui, p); let c = ui.ctx().clone(); if focus { c.send_viewport_cmd_to(id, ViewportCommand::Focus) }
                let (close, esc, lost) = c.input(|i| (i.viewport().close_requested(), i.key_pressed(Key::Escape), i.viewport().focused == Some(false))); gone = close || (esc && p.bare()) || (lost && p.bare() && since.elapsed() > Duration::from_millis(700));
            });
            if gone { self.hide(p) }
        }
        self.focus = None;
    }
    fn toast_window(&mut self, c: &Context) {
        if self.toasts.is_empty() { return } let screen = c.input(|i| i.viewport().monitor_size).unwrap_or(vec2(1280.0, 800.0)); let (w, h) = (380.0, 58.0 * self.toasts.len() as f32 + 8.0);
        let v = ViewportBuilder::default().with_title("Bulle").with_app_id("bulle").with_decorations(false).with_transparent(true).with_taskbar(false).with_always_on_top().with_active(false).with_resizable(false).with_inner_size([w, h]).with_position([(screen.x - w) / 2.0, 24.0]).with_window_type(X11WindowType::Notification);
        c.show_viewport_immediate(ViewportId::from_hash_of("messages"), v, |ui, _| self.toast_ui(ui));
    }
    pub fn toast_ui(&mut self, ui: &mut Ui) {
        let p = ui::pal(ui.ctx()); let mut gone = None;
        CentralPanel::default().frame(Frame::new().inner_margin(4)).show(ui, |ui| for (i, t) in self.toasts.iter().enumerate() {
            let r = Frame::new().fill(p.panel).stroke(Stroke::new(1.0, p.line)).corner_radius(14).inner_margin(Margin::symmetric(14, 10)).show(ui, |ui| ui.horizontal(|ui| { ui.set_width(ui.available_width()); ui::mark(ui, t.icon, 20.0, p.accent); ui.add(Label::new(&t.text).truncate()); })).response.interact(Sense::click());
            if r.clicked() { if let Some(f) = &t.open { sys::open(f); } gone = Some(i) }
        });
        if let Some(i) = gone { self.toasts.remove(i); }
    }
}
impl eframe::App for Bulle {
    fn clear_color(&self, _: &Visuals) -> [f32; 4] { [0.0; 4] }
    fn persist_egui_memory(&self) -> bool { false }
    fn ui(&mut self, ui: &mut Ui, _: &mut eframe::Frame) { self.tick(); crate::dock::ui(self, ui); let c = ui.ctx().clone(); self.pages(&c); crate::widgets::windows(self, &c); self.toast_window(&c); sys::bare() }
}
