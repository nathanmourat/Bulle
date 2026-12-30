import AppKit
import Carbon.HIToolbox
import ServiceManagement
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuDelegate {
    private(set) var docks: [DockController] = []
    // Chaque panneau se construit à sa première ouverture : le dock n'attend que lui-même.
    private lazy var lateLauncher = LatePanel { [unowned self] in makeLauncher() }
    private lazy var lateControl = LatePanel { [unowned self] in makeControl() }
    private lazy var lateFolder = LatePanel { [unowned self] in makeFolder() }
    private lazy var lateTools = LatePanel { [unowned self] in makeTools() }
    private lazy var latePreview = LatePanel {
        GlassPanel(NSRect(x: 0, y: 0, width: 300, height: PreviewView.height), level: .popUpMenu, root: PreviewView())
    }
    private lazy var latePeek = LatePanel {
        let p = GlassPanel(NSScreen.main?.frame ?? .zero, level: .popUpMenu, root: PeekView())
        p.ignoresMouseEvents = true
        return p
    }
    private var launcher: GlassPanel { lateLauncher.panel }
    private var control: GlassPanel { lateControl.panel }
    private var folderPanel: GlassPanel { lateFolder.panel }
    private var preview: GlassPanel { latePreview.panel }
    private var peek: GlassPanel { latePeek.panel }
    private var island: GlassPanel?
    private var switcher: GlassPanel?
    private weak var previewDock: DockController?         // faible, comme activeDock : un dock remplacé doit partir
    private var previewWork: DispatchWorkItem?
    private var settings: NSWindow?
    private var hotKeys: [UInt32] = []
    var menuFolder: DockFolder?
    var statusItem: NSStatusItem!
    private var monitors: [Any] = []
    private var dragCount = 0
    var menuApp: DockApp?
    weak var activeDock: DockController?
    private static let otherDock = "dk.FIrstForm.DockFix"

    /// Le plus tôt possible : macOS a encore à faire entre cet appel et le suivant.
    func applicationWillFinishLaunching(_ notification: Notification) {
        // Une autre Bulle tourne déjà : deux docks se superposeraient.
        let mine = NSRunningApplication.current
        if NSRunningApplication.runningApplications(withBundleIdentifier: Bundle.main.bundleIdentifier ?? "").contains(where: { $0 != mine && !$0.isTerminated && ($0.launchDate ?? .distantPast) < (mine.launchDate ?? .now) }) { exit(0) }
        Guardian.repair()
        Profiles.shared.start()
        DockModel.start()
        wire()
        buildDocks()
        docks.forEach { $0.draw() }
        Boot.ready()
        registerHotKeys()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Le dock est à l'écran. Le reste suit, un morceau par tour de boucle : ni la loupe ni un raccourci n'attendent la fin.
        Later.run(services())
        #if DEBUG
        debugCommands()
        #endif
    }

    /// Ce que les vues demandent à l'app. Posé avant le premier raccourci.
    private func wire() {
        LauncherModel.shared.close = { [weak self] in self?.setLauncher(false) }
        ControlModel.shared.close = { [weak self] in self?.setControl(false) }
        FolderModel.shared.close = { [weak self] in self?.setFolder(nil) }
        CompanionModel.shared.close = { [weak self] in self?.setTools(false) }
        CompanionModel.shared.perform = { [weak self] in self?.perform($0) }
        // Le Dock d'Apple a changé de place : la pastille le suit. De bord ou de taille : elle est refaite.
        Companion.moved = { [weak self] side in
            guard let self, Prefs.shared.companion else { return }
            if side || docks.map({ $0.settle() }).contains(false) { buildDocks() }
        }
        Command.settings = { [weak self] in self?.openSettings() }
        ControlModel.open = { [weak self] in self?.toggleControl(nil, $0) }
        PreviewModel.shared.close = { [weak self] in self?.hidePreview() }
        AppMenus.fromDock = { [weak self] in self?.dockMenus() }
        PreviewModel.shared.peek = { [weak self] in self?.setPeek($0) }
        PreviewModel.shared.resize = { [weak self] in self?.resizePreview($0, $1) }
        DockModel.clicked = { [weak self] in self?.hidePreview() }
        Calc.ratesLoaded = { LauncherModel.shared.search() }
        Prefs.shared.shortcutsChanged = { [weak self] in self?.registerHotKeys() }
        Prefs.shared.rebuild = { [weak self] in self?.buildDocks() }
        SwitcherModel.shared.setPanel = { [weak self] on in self?.setSwitcher(on) }
        DockHooks.keyboard = { [weak self] in if Prefs.shared.companion { self?.toggleTools(nil) } else { DockKeyboard.start(self?.dockUnderMouse()) } }
        Pet.ground = { [weak self] in
            guard let d = self?.docks.first, !d.compact, d.edge == .bottom, d.hover.visible else { return nil }
            var r = d.restRect; r.size.height -= 2; return r
        }
    }

    /// Tout ce qui peut attendre que le dock soit visible, dans l'ordre d'origine.
    private func services() -> [() -> Void] {
        [
            { Power.shared.start(); Status.shared.refresh() },
            { Net.shared.start() },
            { Sound.shared.start() },
            { Media.shared.start(); Clipboard.shared.start(); Wallpaper.shared.refresh() },
            { [self] in buildIsland(); buildStatusItem() },
            { [self] in watchMouse(); watchSystem() },
            { LauncherModel.shared.loadApps() },
            { Agenda.shared.start() },
            {
                if Safe.mode {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                        Toast.show("bandage", "Mode sans échec : ni widgets, ni thème. Relance Bulle pour en sortir.", seconds: 15, button: "Relancer") { Prefs.restart() }
                    }
                } else { Widgets.shared.start(); Shelves.shared.start() }
            },
            { Guardian.start(); Pressure.start(); Stall.update(); Rate.shared.update() },
            { Extensions.shared.load(); Access.start() },
            { [self] in
                Msg.start(); Hooks.everyMinute.append(Msg.minute)
                NotificationCenter.default.addObserver(forName: Msg.moved, object: nil, queue: .main) { [weak self] _ in self?.placeIsland(); IslandModel.shared.objectWillChange.send() }
            },
            {
                Rules.shared.start(); ProfileExtras.shared.start(); Leader.register()
                Hooks.everyMinute.append(Rules.shared.minute)
                Hooks.onQuit.append { Leader.caps(false) }
            },
            {
                Desk.start(); Session2.start()
                Hooks.everyMinute.append(Session2.minute); Hooks.everyMinute.append(Seen.minute); Hooks.everyMinute.append(TidyRules.minute)
                Hooks.everyMinute.append(Quality.minute); Hooks.everyMinute.append(Hungry.minute); Hooks.everyMinute.append(Reviser.minute); Reviser.register()
            },
            {
                Welcome.first()
                Placer.start()
                Hooks.onActivate.append(Recall.note)
                Hooks.onActivate.append { _ in FrontDoc.shared.refresh(); InlineMenus.Box2.shared.refresh() }
                Hooks.everyMinute.append(WatchDogs.minute)
            },
            {
                Energy.shared.start()
                Hooks.everyMinute.append(Energy.shared.minute)
                Hooks.everyMinute.append(NetWatch.shared.minute)
            },
            { Accessories.start() },
            { ScreenHooks.start() },
            {
                Studies.shared.start()
                Notebook.shared.reload()
                TimerMore.restore()
                Hooks.everyMinute.add([Agenda.shared.watch, TimerMore.minute, Notebook.shared.minute])
                Hooks.onActivate.append { Notebook.shared.activated($0); TimerMore.block() }
                Hooks.onQuit.append(Notebook.shared.flush)
                Hooks.onQuit.append(Film.shared.stop)
            },
            { [self] in
                NotificationCenter.default.addObserver(forName: .init("bulle.visibilite"), object: nil, queue: .main) { [weak self] _ in self?.updateVisibility() }
                SoundRules.start()
                Hooks.onActivate.append(Freeze.activated)
                Hooks.onQuit += [Freeze.all, Energy.shared.save, CleanKeys.stop, Awake.shared.stop]
                Hooks.everyMinute.append { FrontDoc.shared.readExtras() }
            },
            { CustomKeys.shared.register() },
            { SelectionHooks.start(); OralHooks.start(); CodeHooks.start(); AudioHooks.start(); Scratch.start() },
            { MenuHover.start(); MediaKeys.shared.update() },
            {
                Trial.start()
                Watchdog.start()
                Hooks.everyMinute.append(Health.shared.minute)
            },
            { [self] in startPulse() },
            {
                DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 60) { GifMovie.clean() }
                // La recherche se prépare pendant un temps mort : sa première ouverture n'attend rien.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
                    Later.run([{ self?.launcher.contentView?.layoutSubtreeIfNeeded() }, { LauncherModel.shared.loadRecents() }] + LauncherModel.warm())
                }
            }
        ]
    }

    /// Écrans branchés, apps ouvertes, fermées ou passées devant, changement de bureau.
    private func watchSystem() {
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            self?.buildDocks()
            self?.placeIsland()
            Widgets.shared.sync()
        }
        let c = NSWorkspace.shared.notificationCenter
        for n in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            c.addObserver(forName: n, object: nil, queue: .main) { [weak self] e in
                self?.updateLift(); self?.checkSoon(); Companion.refresh()
                if n == NSWorkspace.didLaunchApplicationNotification, let a = e.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication { Hooks.onLaunch.forEach { $0(a) } }
            }
        }
        // Une fenêtre a pu passer sur le dock ou le libérer : on vérifie à ces moments-là, plus deux fois par seconde.
        for n in [NSWorkspace.didActivateApplicationNotification, NSWorkspace.activeSpaceDidChangeNotification, NSWorkspace.didHideApplicationNotification, NSWorkspace.didUnhideApplicationNotification] {
            c.addObserver(forName: n, object: nil, queue: .main) { [weak self] _ in self?.checkSoon(); if n == NSWorkspace.activeSpaceDidChangeNotification { Wallpaper.shared.refresh() } }
        }
        c.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { n in
            guard let a = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication, let id = a.bundleIdentifier, id != Bundle.main.bundleIdentifier else { return }
            AppUse.shared.used(id)
            AppColor.shared.refresh()
            Hooks.activated(a)
            MenuCache.ahead(a)
        }
    }

    private func startPulse() {
        Pulse.shared.tick = { [weak self] in
            WinList.later { l in Cost.time("place des fenêtres") { self?.updateVisibility(l); ScreenReturn.shared.photo(l) } }
            Cost.time("document de l'app") { FrontDoc.shared.refresh() }
            Companion.refresh()
            if Prefs.shared.showRate || (ControlModel.shared.shown && ControlModel.shared.page == .wifi) { Net.shared.measure() }
        }
        Pulse.shared.minute = {
            AppUse.shared.save()
            DockSort.daily()
            Hooks.minute()
            Agenda.shared.refresh()
            Weather.shared.refresh()
            Power.shared.sample()
            AutoProfile.evaluate()
            Status.shared.readWifi()
            Permissions.shared.refresh()
            Widgets.shared.sync()                        // horaires, image de nuit
        }
        Pulse.shared.start()
    }

    func application(_ application: NSApplication, open urls: [URL]) { urls.forEach(Remote.open) }

    func applicationWillTerminate(_ notification: Notification) {
        Note.shared.flush()
        Flush.now()
        Hooks.onQuit.forEach { $0() }
        Watchdog.stop()
    }

    private var checks: DispatchWorkItem?
    private func checkSoon() {
        checks?.cancel()
        updateVisibility()
        let w = DispatchWorkItem { [weak self] in self?.updateVisibility() }        // après l'animation de la fenêtre
        checks = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45, execute: w)
    }

    // MARK: Raccourcis

    private func registerHotKeys() {
        hotKeys.forEach(HotKeys.unregister)
        hotKeys = []
        for a in Action.allCases {
            let s = a.shortcut
            guard s.key >= 0 else { continue }
            hotKeys.append(HotKeys.register(s.key, s.mods) { [weak self] in self?.perform(a) })
            if a == .switcher { hotKeys.append(HotKeys.register(s.key, s.mods | shiftKey) { SwitcherModel.shared.step(-1) }) }
        }
        guard Prefs.shared.numberKeys != .off else { return }
        let modifiers = Prefs.shared.numberKeys == .option ? optionKey : optionKey | controlKey
        let keys = [kVK_ANSI_1, kVK_ANSI_2, kVK_ANSI_3, kVK_ANSI_4, kVK_ANSI_5, kVK_ANSI_6, kVK_ANSI_7, kVK_ANSI_8, kVK_ANSI_9]
        hotKeys += keys.enumerated().map { i, key in HotKeys.register(key, modifiers) { DockModel.shared.openNumber(i + 1) } }
    }

    func perform(_ a: Action) {
        switch a {
        case .search: toggleLauncher(nil)
        case .menus: AppMenus.popUp { _ in NSEvent.mouseLocation }
        case .switcher: SwitcherModel.shared.step(1)
        case .control: toggleControl(nil, .main)
        case .clipboard: toggleLauncher(nil); if LauncherModel.shared.shown { Clipboard.shared.poll(); LauncherModel.shared.clips = true }
        case .selection: SelectionBar.start()
        case .note: toggleControl(nil, .note)
        case .text: ScreenText.copy()
        case .mic: Sound.shared.toggleMic()
        case .headphones: Bluetooth.shared.toggleFavorite()
        case .desktop: Private.showDesktop()
        case .widgets: Prefs.shared.showWidgets.toggle()
        case .pomodoro: Countdown.shared.startPomodoro()
        default: Snap.apply(a)
        }
    }

    /// Au-dessus du dock, ou à côté s'il est sur un bord.
    private func dockMenus() {
        guard let dock = docks.first(where: { $0.screen.frame.contains(NSEvent.mouseLocation) }) ?? docks.first else { return }
        hidePreview()
        setFolder(nil)
        if optI("menu.place") == 1 { AppMenus.popUp { _ in NSEvent.mouseLocation }; return }
        if optI("menu.place") == 2 { let f = dock.screen.frame; AppMenus.popUp { NSPoint(x: f.midX - $0.width / 2, y: f.midY + $0.height / 2) }; return }
        let r = dock.restRect, x = NSEvent.mouseLocation.x, y = NSEvent.mouseLocation.y
        AppMenus.popUp { size in
            switch dock.edge {
            case .bottom: NSPoint(x: x - size.width / 2, y: r.maxY + 8 + size.height)
            case .left: NSPoint(x: r.maxX + 8, y: y + size.height / 2)
            case .right: NSPoint(x: r.minX - 8 - size.width, y: y + size.height / 2)
            }
        }
    }

    // MARK: Fenêtres

    private func makeLauncher() -> GlassPanel {
        let p = GlassPanel(NSRect(x: 0, y: 0, width: 580, height: 620), level: .popUpMenu, key: true, root: LauncherView())
        p.onEscape = { [weak self] in
            if LauncherModel.shared.query.isEmpty { self?.setLauncher(false) } else { LauncherModel.shared.query = "" }
        }
        p.delegate = self
        return p
    }
    private func makeControl() -> GlassPanel {
        let p = GlassPanel(NSRect(x: 0, y: 0, width: 410, height: ControlView.size.height), level: .popUpMenu, key: true, root: ControlView())
        if let m = NSEvent.addLocalMonitorForEvents(matching: .keyDown, handler: { [weak p] e in
            guard e.window === p, !(e.window?.firstResponder is NSText), e.modifierFlags.intersection([.command, .control, .option]).isEmpty else { return e }
            return ControlModel.shared.key(Int(e.keyCode)) ? nil : e
        }) { monitors.append(m) }
        p.onEscape = { [weak self] in self?.setControl(false) }
        p.delegate = self
        return p
    }
    private func makeFolder() -> GlassPanel {
        let p = GlassPanel(NSRect(x: 0, y: 0, width: FolderView.size.width + 40, height: FolderView.size.height + 40), level: .popUpMenu, key: true, root: FolderView())
        p.onEscape = { [weak self] in self?.setFolder(nil) }
        p.delegate = self
        return p
    }
    private func makeTools() -> GlassPanel {
        let p = GlassPanel(NSRect(origin: .zero, size: CompanionView.size), level: .popUpMenu, key: true, root: CompanionView())
        p.onEscape = { [weak self] in self?.setTools(false) }
        p.delegate = self
        return p
    }
    private func buildIsland() {
        let p = GlassPanel(NSRect(x: 0, y: 0, width: 440, height: 480), level: .statusBar, root: IslandView())
        p.ignoresMouseEvents = true
        p.acceptsMouseMovedEvents = true
        island = p
        placeIsland()
        p.orderFrontRegardless()
    }

    private func placeIsland() {
        guard let s = NSScreen.main ?? NSScreen.screens.first else { return }
        let v = s.visibleFrame, p = optI("msg.place")
        island?.setFrameOrigin(NSPoint(x: p == 0 ? s.frame.midX - 220 : p % 2 == 1 ? v.minX : v.maxX - 440, y: p > 2 ? v.minY : v.maxY - 480))
    }

    private func buildDocks() {
        hidePreview()
        setTools(false)
        docks.forEach { $0.close() }
        activeDock = nil
        let compact = Prefs.shared.companion
        let second = Profiles.shared.list.first { LauncherModel.fold($0.name) == LauncherModel.fold(optS("dock.second")) }?.id
        let screens = optI("dock.screens") == 1 ? Array(NSScreen.screens.prefix(1)) : NSScreen.screens
        docks = screens.flatMap { s in [(s, UUID?.none)] + (second.flatMap { compact ? nil : [(s, Optional($0))] } ?? []) }.map { screen, row in
            let d = DockController(screen: screen, second: row, onTools: compact ? { [weak self] in self?.toggleTools($0) } : nil, onLauncher: { [weak self] in self?.toggleLauncher($0) },
                                   onStatus: { [weak self] in self?.toggleControl($0, $1) },
                                   onFolder: { [weak self] in self?.toggleFolder($0, $1) },
                                   onMenu: { [weak self] in self?.showMenu($0, $1, $2) })
            d.keepVisible = { [weak self, weak d] in
                (LauncherModel.shared.shown || ControlModel.shared.shown || FolderModel.shared.shown || CompanionModel.shared.shown) && self?.activeDock === d
                    || PreviewModel.shared.shown && self?.previewDock === d
                    || opt("dock.dragShow") && IslandModel.shared.dragging
            }
            d.recheck = { [weak self] in self?.updateVisibility() }
            d.onHover = { [weak self, weak d] app in if let d { self?.hoverChanged(d, app) } }
            return d
        }
        updateLift(animated: false)
        Companion.refresh()
    }

    /// Si DockFix affiche déjà un dock, Bulle se place au-dessus ; il redescend quand DockFix est quitté.
    private func updateLift(animated: Bool = true) {
        let other = !NSRunningApplication.runningApplications(withBundleIdentifier: Self.otherDock).isEmpty
        docks.forEach { d in
            d.setLift(
                (other ? 92 : 0) + optN("dock.dy") + (d.hover.bare ? (docks.first { $0.screen == d.screen && !$0.hover.bare }?.restRect).map { d.edge == .bottom ? $0.height : $0.width } ?? 80 : 0),
                animated: animated)
        }
    }

    func updateVisibility(_ list: [[String: Any]] = WinList.get(fresh: true)) {
        var rects: [CGRect] = [], counts: [pid_t: Int] = [:]
        for w in list {
            guard w[kCGWindowLayer as String] as? Int == 0, (w[kCGWindowAlpha as String] as? Double ?? 1) > 0,
                  let b = w[kCGWindowBounds as String] as? NSDictionary, let r = CGRect(dictionaryRepresentation: b) else { continue }
            rects.append(r)
            if r.width > 120, r.height > 90, let pid = w[kCGWindowOwnerPID as String] as? pid_t { counts[pid, default: 0] += 1 }
        }
        let mouse = NSEvent.mouseLocation, top = NSScreen.screens.first?.frame.height ?? 0
        Widgets.shared.veil(rects, top)
        docks.forEach { d in
            d.allowed = optI("dock.screens") != 2 || d.screen.frame.contains(mouse) || docks.count == 1
            let f = d.screen.frame, flipped = CGRect(x: f.minX, y: top - f.maxY, width: f.width, height: f.height)
            d.covered = Stage.on || rects.contains { $0.contains(flipped.insetBy(dx: 1, dy: 1)) }
        }
        docks.forEach { $0.updateVisibility(mode: Prefs.shared.hideMode, windows: rects) }
        guard Prefs.shared.windowDots else { return }
        var byApp: [String: Int] = [:]
        for (pid, n) in counts { if let id = NSRunningApplication(processIdentifier: pid)?.bundleIdentifier { byApp[id, default: 0] += n } }
        DockModel.each { m in if m.windows != byApp { m.windows = byApp } }
    }

    private func dockUnderMouse() -> DockController? {
        docks.first { $0.screen.frame.contains(NSEvent.mouseLocation) } ?? docks.first
    }

    func toggleLauncher(_ dock: DockController?) {
        if LauncherModel.shared.shown { setLauncher(false); return }
        activeDock = dock ?? dockUnderMouse()
        setLauncher(true)
    }

    func toggleControl(_ dock: DockController?, _ page: ControlModel.Page) {
        let m = ControlModel.shared
        if m.shown { if m.page == page { setControl(false) } else { m.go(page) }; return }
        activeDock = dock ?? dockUnderMouse()
        m.page = page
        setControl(true)
    }

    func toggleTools(_ dock: DockController?) {
        if CompanionModel.shared.shown { setTools(false); return }
        activeDock = dock ?? dockUnderMouse()
        setTools(true)
    }
    private func setTools(_ on: Bool) {
        let m = CompanionModel.shared
        guard m.shown != on else { return }
        if on {
            hidePreview()
            setFolder(nil); setLauncher(false); setControl(false)
            guard let d = activeDock else { return }
            let p = lateTools.panel
            p.setFrameOrigin(d.corner(p.frame.size, end: true))
            p.makeKeyAndOrderFront(nil)
        }
        withAnimation(Motion.spring(on ? 0.35 : 0.18, on ? 0.22 : 0)) { m.shown = on }
        Popups.shared.open = on
        if !on, let p = lateTools.made { orderOutLater(p) { m.shown } }
    }

    private func setLauncher(_ on: Bool) {
        let m = LauncherModel.shared
        guard m.shown != on else { return }
        if on {
            hidePreview()
            setFolder(nil)
            setControl(false)
            setTools(false)
            guard let d = activeDock else { return }
            m.query = ""
            m.clips = false
            m.selection = 0
            m.loadRecents(); m.loadApps()
            let z = LauncherFrame.size
            launcher.setContentSize(CGSize(width: z.width + 40, height: z.height + 40))
            launcher.isMovableByWindowBackground = opt("search.move")
            launcher.setFrameOrigin(LauncherFrame.origin ?? d.corner(launcher.frame.size, end: false))
            launcher.makeKeyAndOrderFront(nil)
            m.openCount += 1
        }
        withAnimation(Motion.spring(on ? 0.35 : 0.18, on ? 0.22 : 0)) { m.shown = on }
        Popups.shared.open = on
        if !on, opt("search.move") { LauncherFrame.origin = launcher.frame.origin }
        if !on { m.marked = []; m.filters = []; m.kind = nil; QuickLook.hide(); orderOutLater(launcher) { m.shown } }
    }

    private func setControl(_ on: Bool) {
        let m = ControlModel.shared
        guard m.shown != on else { return }
        if on {
            hidePreview()
            setFolder(nil)
            setLauncher(false)
            setTools(false)
            guard let d = activeDock else { return }
            control.setFrameOrigin(d.corner(control.frame.size, end: true))
            control.makeKeyAndOrderFront(nil)
        }
        withAnimation(Motion.spring(on ? 0.35 : 0.18, on ? 0.22 : 0)) { m.shown = on }
        m.cursor = nil
        if !on { m.pinned = false }
        Popups.shared.open = on
        if on { m.load() } else { orderOutLater(control) { m.shown } }
    }

    // MARK: Dossiers

    private func toggleFolder(_ dock: DockController, _ i: Int) {
        let m = FolderModel.shared, model = dock.model, k = i - 1
        let group = model.apps.indices.contains(k) ? model.apps[k] : nil
        let folder = group == nil && model.folders.indices.contains(k - model.apps.count) ? model.folders[k - model.apps.count] : nil
        if m.shown, m.folder == folder, m.group?.id == group?.id { setFolder(nil); return }
        activeDock = dock
        setLauncher(false)
        setControl(false)
        hidePreview()
        if let group { m.load(group, model) } else if let folder { m.load(folder) } else { return }
        folderPanel.setFrame(dock.place(folderPanel.frame.size, at: i, margin: 20), display: true)
        folderPanel.makeKeyAndOrderFront(nil)
        Popups.shared.open = true
        withAnimation(Motion.spring(0.35, 0.22)) { m.shown = true }
    }

    func setFolder(_ none: DockFolder?) {
        let m = FolderModel.shared
        guard m.shown else { return }
        m.stop()
        Popups.shared.open = false
        withAnimation(Motion.spring(0.18)) { m.shown = false }
        orderOutLater(folderPanel) { m.shown }
    }

    // MARK: Aperçu au survol

    private func hoverChanged(_ dock: DockController, _ app: DockApp?) {
        previewWork?.cancel()
        let m = PreviewModel.shared
        guard let app else { if m.shown { hidePreviewLater() }; return }
        guard Prefs.shared.previews, AXIsProcessTrusted(), !m.pinned, !optL("prev.never").contains(where: { LauncherModel.fold($0) == LauncherModel.fold(app.name) }) else { return }
        if m.shown && m.app == app { return }
        after(m.shown ? 0.12 : optN("prev.delay") + optN("access.hover")) { [weak self] in
            m.windows(of: app) { items in
                guard items.isEmpty, !app.running, app.kind == .app, opt("prev.recent") else { self?.showPreview(dock, app, items); return }
                RecentDocs.find(URL(fileURLWithPath: app.path)) { l in if !l.isEmpty { m.recents = l; self?.showPreview(dock, app, []) } }
            }
        }
    }

    private func after(_ delay: Double, _ action: @escaping () -> Void) {
        let work = DispatchWorkItem(block: action)
        previewWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    private func showPreview(_ dock: DockController, _ app: DockApp, _ items: [PreviewItem]) {
        // La lecture des fenêtres prend un instant : le curseur a pu partir ou un bouton être enfoncé entre-temps.
        guard dock.hoveredApp == app.id, NSEvent.pressedMouseButtons == 0 || IslandModel.shared.dragging, !LauncherModel.shared.shown, !ControlModel.shared.shown, !FolderModel.shared.shown,
              let i = dock.model.apps.firstIndex(where: { $0.id == app.id }) else { return }
        let docs = PreviewModel.shared.recents.count
        guard !items.isEmpty || docs > 0 && !app.running else { hidePreview(); return }
        let frame = items.isEmpty ? dock.place(CGSize(width: 300, height: CGFloat(docs) * 26 + 24), at: i + 1) : previewFrame(dock, i, items.count)
        // Déjà ouvert : il glisse vers la nouvelle app au lieu de se refermer.
        if PreviewModel.shared.shown, !Motion.reduced {
            NSAnimationContext.runAnimationGroup { c in c.duration = 0.2; c.timingFunction = .init(name: .easeOut); preview.animator().setFrame(frame, display: true) }
        } else { preview.setFrame(frame, display: true) }
        previewDock = dock
        preview.orderFrontRegardless()
        Popups.shared.open = true
        MainActor.assumeIsolated { PreviewModel.shared.show(app, items) }
    }

    private func previewFrame(_ dock: DockController, _ i: Int, _ count: Int) -> NSRect {
        let width = min(PreviewView.width(count), dock.screen.frame.width - (dock.edge == .bottom ? 40 : 240))
        return dock.place(CGSize(width: width, height: PreviewView.height + (dock.model.apps[safe: i].map(PreviewExtras.wanted) ?? false ? PreviewView.extra : 0)), at: i + 1)
    }

    /// Une fenêtre fermée depuis l'aperçu : le cadre se resserre autour des autres.
    private func resizePreview(_ app: DockApp, _ count: Int) {
        guard let dock = previewDock, PreviewModel.shared.shown, let i = dock.model.apps.firstIndex(where: { $0.id == app.id }) else { return }
        // Le curseur doit rester dessus : on garde alors le bord gauche, sinon le droit, et le bouton suivant tombe sous le clic.
        var f = previewFrame(dock, i, count)
        let old = preview.frame, x = NSEvent.mouseLocation.x
        if old.contains(NSEvent.mouseLocation), !(f.minX...f.maxX).contains(x) { f.origin.x = x <= old.minX + f.width ? old.minX : old.maxX - f.width }
        preview.setFrame(f, display: true, animate: false)
    }

    private var peeked: CGWindowID = 0
    private func setPeek(_ item: PreviewItem?) {
        let m = PeekModel.shared
        guard let item, item.windowID != 0, let screen = previewDock?.screen else {
            peeked = 0
            guard m.shown else { return }
            withAnimation(Motion.ease(0.15)) { m.shown = false }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { if !m.shown { m.image = nil; self.peek.orderOut(nil) } }
            return
        }
        peeked = item.windowID
        Thumbs.capture([item.windowID], onScreenOnly: false, width: 1400) { id, image in
            guard self.peeked == id, PreviewModel.shared.shown else { return }
            m.image = image
            // Au-dessus des fenêtres, mais sans recouvrir l'aperçu ni le dock.
            var f = screen.visibleFrame
            if self.previewDock?.edge == .bottom { let y = self.preview.frame.maxY; f = NSRect(x: f.minX, y: y, width: f.width, height: f.maxY - y) }
            self.peek.setFrame(f, display: true)
            self.peek.orderFrontRegardless()
            self.preview.orderFrontRegardless()
            withAnimation(Motion.spring(0.25)) { m.shown = true }
        }
    }

    /// Le curseur a quitté l'icône : on garde l'aperçu tant qu'il est dessus ou entre les deux.
    private func hidePreviewLater() {
        after(0.3) { [weak self] in
            guard let self, PreviewModel.shared.shown, !PreviewModel.shared.pinned else { return }
            var zone = self.preview.frame
            if let d = self.previewDock {
                let r = d.restRect
                switch d.edge {
                case .bottom: zone = zone.union(NSRect(x: zone.minX, y: r.maxY, width: zone.width, height: 1))
                case .left: zone = zone.union(NSRect(x: r.maxX, y: zone.minY, width: 1, height: zone.height))
                case .right: zone = zone.union(NSRect(x: r.minX, y: zone.minY, width: 1, height: zone.height))
                }
            }
            if zone.contains(NSEvent.mouseLocation) { self.hidePreviewLater() } else { self.hidePreview() }
        }
    }

    func hidePreview() {
        previewWork?.cancel()
        guard PreviewModel.shared.shown else { return }
        PreviewModel.shared.hide()
        Popups.shared.open = false
        orderOutLater(preview) { PreviewModel.shared.shown }
    }

    // MARK: Réglages

    @objc func openSettings() {
        if opt("safety.lockSettings"), settings?.isVisible != true { Safe.unlock("ouvrir les réglages de Bulle") { if $0 { self.showSettings() } } } else { showSettings() }
    }
    private func showSettings() {
        if settings == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 900, height: 660), styleMask: [.titled, .closable, .miniaturizable], backing: .buffered, defer: false)
            w.title = "Réglages de Bulle"
            w.isReleasedWhenClosed = false
            w.delegate = self
            w.center()
            settings = w
        }
        // Recréée à chaque ouverture et libérée à la fermeture : son minuteur ne tourne pas dans le vide.
        settings?.contentView = NSHostingView(rootView: SettingsView())
        NSApp.activate()
        settings?.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        if notification.object as? NSWindow === settings { DispatchQueue.main.async { self.settings?.contentView = nil } }
    }

    private func orderOutLater(_ panel: GlassPanel, unless shown: @escaping () -> Bool) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.22) { if !shown() { panel.orderOut(nil) } }
    }

    private var switcherKeys: Any?
    /// Décalage du sélecteur quand il suit le curseur, sans sortir de l'écran.
    private func shift(_ s: NSScreen) -> CGSize {
        guard optI("switch.place") == 1 else { return .zero }
        let m = NSEvent.mouseLocation, w = max(0, s.frame.width / 2 - 260), h = max(0, s.frame.height / 2 - 220)
        return CGSize(width: optI("switch.view") == 0 ? 0 : min(max(m.x - s.frame.midX, -w), w), height: min(max(s.frame.midY - m.y, -h), h))
    }
    private func setSwitcher(_ on: Bool) {
        if on {
            guard let s = dockUnderMouse()?.screen else { return }
            switcher?.orderOut(nil)
            switcher = GlassPanel(s.frame, level: .popUpMenu, key: true, root: SwitcherView(maxWidth: s.frame.width - 120, shift: shift(s)))
            // Clé, sans activer Bulle : les touches tapées filtrent les fenêtres.
            switcher?.makeKeyAndOrderFront(nil)
            switcher?.onEscape = { SwitcherModel.shared.cancel() }
            switcherKeys = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { SwitcherModel.shared.key($0) ? nil : $0 }
        } else {
            if let m = switcherKeys { NSEvent.removeMonitor(m); switcherKeys = nil }
            let p = switcher
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { p?.orderOut(nil) }
        }
    }

    func windowDidResignKey(_ notification: Notification) {
        if notification.object as? NSPanel === lateLauncher.made, !QuickLook.visible { setLauncher(false) }
        if notification.object as? NSPanel === lateControl.made, !ControlModel.shared.pinned { setControl(false) }
        if notification.object as? NSPanel === lateFolder.made { setFolder(nil) }
        if notification.object as? NSPanel === lateTools.made { setTools(false) }
    }

    // MARK: Souris

    private func watchMouse() {
        let handler: (NSEvent) -> Void = { [weak self] event in if Corners.wanted, event.type == .mouseMoved || event.type == .leftMouseDragged { Corners.moved(event) }; self?.mouse(event) }
        if let m = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged, .leftMouseDown, .leftMouseUp, .rightMouseDown], handler: handler) {
            monitors.append(m)
        }
        if let m = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged, .leftMouseUp], handler: { handler($0); return $0 }) {
            monitors.append(m)
        }
        if let m = NSEvent.addGlobalMonitorForEvents(matching: .flagsChanged, handler: { DockKeys.shared.update($0.modifierFlags) }) { monitors.append(m) }
        if let m = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged, handler: { DockKeys.shared.update($0.modifierFlags); return $0 }) { monitors.append(m) }
    }

    private func mouse(_ event: NSEvent) {
        lazy var drag = NSPasteboard(name: .drag)      // seulement pour un clic ou un glisser, pas à chaque mouvement
        Clipboard.shared.wake()
        switch event.type {
        case .leftMouseDown, .rightMouseDown:
            dragCount = drag.changeCount
            // Clic dans une autre app : on referme. (Les clics sur nos fenêtres n'arrivent pas ici.)
            setLauncher(false)
            setControl(false)
            setFolder(nil)
            setTools(false)
            if !PreviewModel.shared.pinned { hidePreview() }
        case .leftMouseDragged:
            if drag.changeCount != dragCount, drag.types?.contains(.fileURL) == true, !opt("shelf.shake") || Shake.shared.feel(NSEvent.mouseLocation) { IslandModel.shared.setDragging(true) }
            if drag.changeCount != dragCount { DeskDrop.shared.set(DeskDrop.holdsImage(drag)) }
        case .leftMouseUp:
            dragCount = drag.changeCount
            Shake.shared.reset()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { IslandModel.shared.setDragging(false); DeskDrop.shared.set(false) }
            checkSoon()                                  // fin d'un déplacement de fenêtre
        default: break
        }
        docks.forEach { $0.mouseMoved() }
        if Widgets.shared.leaning { Widgets.shared.lean(NSEvent.mouseLocation) }
        updateIslandHit()
    }

    /// La fenêtre de la pastille laisse passer les clics hors de la zone visible.
    private func updateIslandHit() {
        guard let island else { return }
        let p = NSEvent.mouseLocation, f = island.frame, r = IslandModel.shared.rect
        let local = CGPoint(x: p.x - f.minX, y: f.maxY - p.y)
        let hit = r.height > 4 && r.insetBy(dx: -6, dy: -6).contains(local)
        if island.ignoresMouseEvents == hit { island.ignoresMouseEvents = !hit }
    }


    #if DEBUG
    private var debugWindow: NSWindow?
    private func debugCommands() {
        DistributedNotificationCenter.default().addObserver(forName: .init("bulle.debug"), object: nil, queue: .main) { [weak self] n in
            let parts = (n.object as? String ?? "").split(separator: ":", maxSplits: 1).map(String.init)
            switch parts.first {
            case "launcher": self?.toggleLauncher(nil)
                case "control":
                    self?.toggleControl(
                        nil,
                        ["main": .main, "wifi": .wifi, "bluetooth": .bluetooth, "sound": .sound, "battery": .battery, "agenda": .agenda, "timers": .timers, "note": .note, "windows": .windows][
                            parts.last ?? ""] ?? .main)
            case "clips": LauncherModel.shared.clips = parts.last == "1"
            case "toast": Toast.show("wifi", parts.last ?? "")
            case "edge": Prefs.shared.edge = Edge(rawValue: Int(parts.last ?? "") ?? 0) ?? .bottom
            case "theme": Prefs.shared.theme = Theme(rawValue: Int(parts.last ?? "") ?? 0) ?? .dark
            case "settings": self?.openSettings()
            case "widget": Widgets.shared.add([URL(fileURLWithPath: parts.last ?? "")])
            case "tile": let t = (parts.last ?? "").split(separator: "=", maxSplits: 1).map(String.init); Widgets.shared.addTile(t[0], text: t.count > 1 ? t[1] : nil)
            case "gallery": Gallery.show()
            case "deed": Deed.run(parts.last ?? "")
            case "report": try? Doctor.report().write(toFile: parts.last ?? "", atomically: true, encoding: .utf8)
            case "essai": Essais.run(parts.last ?? "")
            case "crash": fatalError("essai")
            case "query": LauncherModel.shared.query = parts.last ?? ""
            case "bg":
                let w = NSWindow(contentRect: NSScreen.main!.frame, styleMask: .borderless, backing: .buffered, defer: false)
                w.isReleasedWhenClosed = false
                w.level = .floating
                w.contentView = NSHostingView(rootView: Canvas { c, size in
                    c.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Color(red: 0.96, green: 0.7, blue: 0.55)))
                    for i in 0..<9 {
                        let y = size.height * (0.25 + 0.09 * Double(i))
                        var p = Path(); p.move(to: CGPoint(x: 0, y: size.height)); p.addLine(to: CGPoint(x: 0, y: y))
                        for x in stride(from: 0.0, through: size.width, by: 10) { p.addLine(to: CGPoint(x: x, y: y + 60 * sin(x / 170 + Double(i) * 1.7))) }
                        p.addLine(to: CGPoint(x: size.width, y: size.height)); p.closeSubpath()
                        c.fill(p, with: .color(Color(hue: 0.98 - Double(i) * 0.02, saturation: 0.6 + Double(i) * 0.03, brightness: 0.85 - Double(i) * 0.08)))
                    }
                })
                w.orderFront(nil)
                self?.debugWindow = w
            case "event": Agenda.shared.next = .init(title: parts.last ?? "", start: Date().addingTimeInterval(1500))
            case "timer": Countdown.shared.start(minutes: 0.1, label: "Essai")
            case "drag": IslandModel.shared.setDragging(parts.last == "1")
            case "file": IslandModel.shared.add([URL(fileURLWithPath: parts.last ?? "/")])
            case "expand": IslandModel.shared.expanded = true
            case "clear": IslandModel.shared.clear()
            case "hover":
                guard let d = self?.docks.first else { return }
                d.hover.visible = true
                withAnimation(.spring) { d.hover.amp = parts.last == "off" ? 0 : 1; d.hover.mouse = CGFloat(Double(parts.last ?? "") ?? 0) }
            case "switch":
                let m = SwitcherModel.shared
                m.items = SwitcherModel.windows(); m.index = min(1, m.items.count - 1); self?.setSwitcher(true); m.shown = true
            case "switchoff": SwitcherModel.shared.shown = false; self?.setSwitcher(false)
            case "track":
                let m = Media.shared
                m.app = "Spotify"; m.title = "Paper Lanterns"; m.artist = "The Night Ferry"; m.playing = true; m.showFlash()
            default: break
            }
        }
    }
    #endif
}

if CommandLine.arguments.contains("--extension") { Extensions.child() }
#if DEBUG
if ["--album", "--mesures", "--evasion", "--tests", "--vitesse", "--bizarre"].contains(where: CommandLine.arguments.contains) { Unseen.start() }
if CommandLine.arguments.contains("--catalogue") { print(Catalogue.text); exit(0) }
// Une question par ligne sur l'entrée, une réponse par ligne : sert à comparer la démo du site à l'app (Outils/demo.sh).
if CommandLine.arguments.contains("--reponses") { while let l = readLine() { print(l, Quantity.evaluate(l).map { $0.text + "\t" + $0.detail } ?? "\t", separator: "\t") }; exit(0) }
// Sans option connue, une version d'essai s'ouvrirait comme la vraie, à côté d'elle et avec ses données : il faut le demander.
if !["--album", "--mesures", "--evasion", "--tests", "--vitesse", "--bizarre", "--ouvrir"].contains(where: CommandLine.arguments.contains) {
    print("Version d'essai : --tests, --mesures, --album, --bizarre, --vitesse, --evasion, --catalogue, ou --ouvrir pour la lancer comme une vraie app")
    exit(2)
}
if let i = CommandLine.arguments.firstIndex(of: "--album"), let to = CommandLine.arguments[safe: i + 1] { Album.run(to) }
if let i = CommandLine.arguments.firstIndex(of: "--mesures"), !Launch.wanted { Bench.run(Array(CommandLine.arguments.dropFirst(i + 1))) }
if CommandLine.arguments.contains("--evasion") { Extensions.tryOut() }
if CommandLine.arguments.contains("--tests") { Tests.run() }
if CommandLine.arguments.contains("--vitesse") { Weird.speed() }
if let i = CommandLine.arguments.firstIndex(of: "--bizarre") { Weird.run(Array(CommandLine.arguments.dropFirst(i + 1))) }
#endif
Early.start()
let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
#if DEBUG
app.setActivationPolicy(Launch.wanted ? .prohibited : .regular)
if Launch.wanted { Launch.start() }
#else
app.setActivationPolicy(.accessory)
#endif
app.run()
