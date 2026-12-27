import AppKit
import Carbon.HIToolbox
import ServiceManagement
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuDelegate {
    private var docks: [DockController] = []
    private var launcher: GlassPanel!
    private var control: GlassPanel!
    private var island: GlassPanel!
    private var switcher: GlassPanel?
    private var folderPanel: GlassPanel!
    private var preview: GlassPanel!
    private var previewDock: DockController?
    private var previewWork: DispatchWorkItem?
    private var settings: NSWindow?
    private var hotKeys: [UInt32] = []
    private var peek: GlassPanel!
    private var menuFolder: DockFolder?
    private var statusItem: NSStatusItem!
    private var monitors: [Any] = []
    private var dragCount = 0
    private var menuApp: DockApp?
    private var activeDock: DockController?
    private static let otherDock = "dk.FIrstForm.DockFix"

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Une autre Bulle tourne déjà : deux docks se superposeraient.
        let mine = NSRunningApplication.current
        if NSRunningApplication.runningApplications(withBundleIdentifier: Bundle.main.bundleIdentifier ?? "").contains(where: { $0 != mine && !$0.isTerminated && ($0.launchDate ?? .distantPast) < (mine.launchDate ?? .now) }) { exit(0) }
        Guardian.repair()
        Profiles.shared.start()
        Power.shared.start()
        Net.shared.start()
        Sound.shared.start()
        Media.shared.start()
        Status.shared.refresh()
        DockModel.start()
        DockModel.shared.refresh()
        Clipboard.shared.start()
        LauncherModel.shared.loadApps()
        Wallpaper.shared.refresh()
        buildPanels()
        buildDocks()
        DispatchQueue.main.async { Boot.ready() }
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 60) { GifMovie.clean() }
        buildStatusItem()
        Agenda.shared.start()
        Pet.ground = { [weak self] in
            guard let d = self?.docks.first, d.edge == .bottom, d.hover.visible else { return nil }
            var r = d.restRect; r.size.height -= 2; return r
        }
        if Safe.mode { DispatchQueue.main.asyncAfter(deadline: .now() + 2) { Toast.show("bandage", "Mode sans échec : ni widgets, ni thème. Relance Bulle pour en sortir.", seconds: 15, button: "Relancer") { Prefs.restart() } } }
        else { Widgets.shared.start(); Shelves.shared.start() }
        Guardian.start()
        Pressure.start(); Stall.update(); Rate.shared.update(); Extensions.shared.load(); Access.start(); Msg.start(); Hooks.everyMinute.append(Msg.minute)
        NotificationCenter.default.addObserver(forName: Msg.moved, object: nil, queue: .main) { [weak self] _ in self?.placeIsland(); IslandModel.shared.objectWillChange.send() }
        Rules.shared.start(); ProfileExtras.shared.start(); Leader.register()
        Hooks.everyMinute.append(Rules.shared.minute)
        Hooks.onQuit.append { Leader.caps(false) }
        Desk.start(); Session2.start(); Hooks.everyMinute.append(Session2.minute); Hooks.everyMinute.append(Seen.minute); Hooks.everyMinute.append(TidyRules.minute)
        Hooks.everyMinute.append(Quality.minute); Hooks.everyMinute.append(Hungry.minute); Hooks.everyMinute.append(Reviser.minute); Reviser.register()
        Welcome.first()
        Placer.start()
        Hooks.onActivate.append(Recall.note)
        Hooks.onActivate.append { _ in FrontDoc.shared.refresh(); InlineMenus.Box2.shared.refresh() }
        Hooks.everyMinute.append(WatchDogs.minute)
        Energy.shared.start()
        Hooks.everyMinute.append(Energy.shared.minute)
        Hooks.everyMinute.append(NetWatch.shared.minute)
        Accessories.start()
        ScreenHooks.start()
        Studies.shared.start()
        Notebook.shared.reload()
        TimerMore.restore()
        Hooks.everyMinute.add([Agenda.shared.watch, TimerMore.minute, Notebook.shared.minute])
        Hooks.onActivate.append { Notebook.shared.activated($0); TimerMore.block() }
        Hooks.onQuit.append(Notebook.shared.flush)
        Hooks.onQuit.append(Film.shared.stop)
        NotificationCenter.default.addObserver(forName: .init("bulle.visibilite"), object: nil, queue: .main) { [weak self] _ in self?.updateVisibility() }
        SoundRules.start()
        Hooks.onActivate.append(Freeze.activated)
        Hooks.onQuit += [Freeze.all, Energy.shared.save, CleanKeys.stop, Awake.shared.stop]
        Hooks.everyMinute.append { FrontDoc.shared.readExtras() }
        CustomKeys.shared.register()
        DockHooks.keyboard = { [weak self] in DockKeyboard.start(self?.dockUnderMouse()) }

        LauncherModel.shared.close = { [weak self] in self?.setLauncher(false) }
        ControlModel.shared.close = { [weak self] in self?.setControl(false) }
        FolderModel.shared.close = { [weak self] in self?.setFolder(nil) }
        Command.settings = { [weak self] in self?.openSettings() }
        ControlModel.open = { [weak self] in self?.toggleControl(nil, $0) }
        PreviewModel.shared.close = { [weak self] in self?.hidePreview() }
        MenuHover.start()
        AppMenus.fromDock = { [weak self] in self?.dockMenus() }
        PreviewModel.shared.peek = { [weak self] in self?.setPeek($0) }
        PreviewModel.shared.resize = { [weak self] in self?.resizePreview($0, $1) }
        DockModel.clicked = { [weak self] in self?.hidePreview() }
        Calc.ratesLoaded = { LauncherModel.shared.search() }
        Prefs.shared.shortcutsChanged = { [weak self] in self?.registerHotKeys() }
        Prefs.shared.rebuild = { [weak self] in self?.buildDocks() }
        registerHotKeys()
        SwitcherModel.shared.setPanel = { [weak self] on in self?.setSwitcher(on) }
        MediaKeys.shared.update()
        Trial.start()
        Watchdog.start()
        Hooks.everyMinute.append(Health.shared.minute)

        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            self?.buildDocks()
            self?.placeIsland()
            Widgets.shared.sync()
        }
        let c = NSWorkspace.shared.notificationCenter
        for n in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            c.addObserver(forName: n, object: nil, queue: .main) { [weak self] e in
                self?.updateLift(); self?.checkSoon()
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
        watchMouse()
        Pulse.shared.tick = { [weak self] in
            Cost.time("place des fenêtres") { self?.updateVisibility() }
            Cost.time("document de l'app") { FrontDoc.shared.refresh() }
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
        // Première ouverture de la recherche sans attente : la fenêtre est déjà calculée.
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
            LauncherModel.shared.loadRecents()
            self?.launcher.contentView?.layoutSubtreeIfNeeded()
        }
        #if DEBUG
        debugCommands()
        #endif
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

    private func buildPanels() {
        launcher = GlassPanel(NSRect(x: 0, y: 0, width: 580, height: 620), level: .popUpMenu, key: true, root: LauncherView())
        control = GlassPanel(NSRect(x: 0, y: 0, width: 410, height: ControlView.size.height), level: .popUpMenu, key: true, root: ControlView())
        launcher.onEscape = { [weak self] in
            if LauncherModel.shared.query.isEmpty { self?.setLauncher(false) } else { LauncherModel.shared.query = "" }
        }
        if let m = NSEvent.addLocalMonitorForEvents(matching: .keyDown, handler: { [weak self] e in
            guard e.window === self?.control, !(e.window?.firstResponder is NSText), e.modifierFlags.intersection([.command, .control, .option]).isEmpty else { return e }
            return ControlModel.shared.key(Int(e.keyCode)) ? nil : e
        }) { monitors.append(m) }
        control.onEscape = { [weak self] in self?.setControl(false) }
        folderPanel = GlassPanel(NSRect(x: 0, y: 0, width: FolderView.size.width + 40, height: FolderView.size.height + 40), level: .popUpMenu, key: true, root: FolderView())
        folderPanel.onEscape = { [weak self] in self?.setFolder(nil) }
        folderPanel.delegate = self
        preview = GlassPanel(NSRect(x: 0, y: 0, width: 300, height: PreviewView.height), level: .popUpMenu, root: PreviewView())
        peek = GlassPanel(NSScreen.main?.frame ?? .zero, level: .popUpMenu, root: PeekView())
        peek.ignoresMouseEvents = true
        launcher.delegate = self
        control.delegate = self
        island = GlassPanel(NSRect(x: 0, y: 0, width: 440, height: 480), level: .statusBar, root: IslandView())
        island.ignoresMouseEvents = true
        placeIsland()
        island.orderFrontRegardless()
    }

    private func placeIsland() {
        guard let s = NSScreen.main ?? NSScreen.screens.first else { return }
        let v = s.visibleFrame, p = optI("msg.place")
        island.setFrameOrigin(NSPoint(x: p == 0 ? s.frame.midX - 220 : p % 2 == 1 ? v.minX : v.maxX - 440, y: p > 2 ? v.minY : v.maxY - 480))
    }

    private func buildDocks() {
        hidePreview()
        docks.forEach { $0.close() }
        activeDock = nil
        let second = Profiles.shared.list.first { LauncherModel.fold($0.name) == LauncherModel.fold(optS("dock.second")) }?.id
        let screens = optI("dock.screens") == 1 ? Array(NSScreen.screens.prefix(1)) : NSScreen.screens
        docks = screens.flatMap { s in [(s, UUID?.none)] + (second.map { [(s, Optional($0))] } ?? []) }.map { screen, row in
            let d = DockController(screen: screen, second: row, onLauncher: { [weak self] in self?.toggleLauncher($0) },
                                   onStatus: { [weak self] in self?.toggleControl($0, $1) },
                                   onFolder: { [weak self] in self?.toggleFolder($0, $1) },
                                   onMenu: { [weak self] in self?.showMenu($0, $1, $2) })
            d.keepVisible = { [weak self, weak d] in
                (LauncherModel.shared.shown || ControlModel.shared.shown || FolderModel.shared.shown) && self?.activeDock === d
                    || PreviewModel.shared.shown && self?.previewDock === d
                    || opt("dock.dragShow") && IslandModel.shared.dragging
            }
            d.recheck = { [weak self] in self?.updateVisibility() }
            d.onHover = { [weak self, weak d] app in if let d { self?.hoverChanged(d, app) } }
            return d
        }
        updateLift(animated: false)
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

    private func updateVisibility() {
        let list = WinList.get(fresh: true)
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

    private func toggleLauncher(_ dock: DockController?) {
        if LauncherModel.shared.shown { setLauncher(false); return }
        activeDock = dock ?? dockUnderMouse()
        setLauncher(true)
    }

    private func toggleControl(_ dock: DockController?, _ page: ControlModel.Page) {
        let m = ControlModel.shared
        if m.shown { if m.page == page { setControl(false) } else { m.go(page) }; return }
        activeDock = dock ?? dockUnderMouse()
        m.page = page
        setControl(true)
    }

    private func setLauncher(_ on: Bool) {
        let m = LauncherModel.shared
        guard m.shown != on else { return }
        if on {
            hidePreview()
            setFolder(nil)
            setControl(false)
            guard let d = activeDock else { return }
            m.query = ""
            m.clips = false
            m.selection = 0
            m.loadRecents()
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

    private func setFolder(_ none: DockFolder?) {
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

    private func hidePreview() {
        previewWork?.cancel()
        guard PreviewModel.shared.shown else { return }
        PreviewModel.shared.hide()
        Popups.shared.open = false
        orderOutLater(preview) { PreviewModel.shared.shown }
    }

    // MARK: Réglages

    @objc private func openSettings() {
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
        if notification.object as? NSPanel === launcher, !QuickLook.visible { setLauncher(false) }
        if notification.object as? NSPanel === control, !ControlModel.shared.pinned { setControl(false) }
        if notification.object as? NSPanel === folderPanel { setFolder(nil) }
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
        for p in [launcher!, control!, island!, folderPanel!, preview!] { p.acceptsMouseMovedEvents = true }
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
        let p = NSEvent.mouseLocation, f = island.frame, r = IslandModel.shared.rect
        let local = CGPoint(x: p.x - f.minX, y: f.maxY - p.y)
        let hit = r.height > 4 && r.insetBy(dx: -6, dy: -6).contains(local)
        if island.ignoresMouseEvents == hit { island.ignoresMouseEvents = !hit }
    }

    // MARK: Menus

    private func buildStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = NSImage(systemSymbolName: "bubbles.and.sparkles.fill", accessibilityDescription: "Bulle")
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        fillGeneral(menu)
    }

    private func item(_ title: String, _ action: Selector, on: Bool = false, tag: Int = 0) -> NSMenuItem {
        let i = NSMenuItem(title: title, action: action, keyEquivalent: "")
        i.target = self
        i.state = on ? .on : .off
        i.tag = tag
        return i
    }

    private func fillGeneral(_ menu: NSMenu) {
        menu.addItem(item("Applications et recherche (\(Action.search.shortcut.label))", #selector(menuLauncher)))
        menu.addItem(item("Centre de contrôle", #selector(menuControl)))
        menu.addItem(.separator())
        menu.addItem(item("Toujours visible", #selector(menuHide), on: Prefs.shared.hideMode == .never, tag: 0))
        menu.addItem(item("Masquer quand une fenêtre le recouvre", #selector(menuHide), on: Prefs.shared.hideMode == .smart, tag: 1))
        menu.addItem(item("Toujours masquer (révéler au bord)", #selector(menuHide), on: Prefs.shared.hideMode == .always, tag: 2))
        menu.addItem(.separator())
        let profiles = NSMenuItem(title: "Profil", action: nil, keyEquivalent: ""), sub = NSMenu()
        for p in Profiles.shared.list {
            let i = item(p.name, #selector(menuProfile), on: p.id == Profiles.shared.current)
            i.representedObject = p.id
            sub.addItem(i)
        }
        profiles.submenu = sub
        menu.addItem(profiles)
        menu.addItem(item("Ajouter un dossier au dock…", #selector(menuAddFolder)))
        fill(menu) { m in
            m.sub("Ajouter au dock") { DockDeed.menu($0) }; m.sub("Ajouter un dossier intelligent") { SmartFolder.menu($0) }
            m.add("Verrouiller le dock", opt("dock.locked")) { setOpt("dock.locked", !opt("dock.locked")) }; m.add("Annuler le dernier changement du dock") { DockModel.undo() }
        }
        menu.addItem(item("Ajouter une image ou un GIF au bureau…", #selector(menuAddWidget)))
        if !Widgets.shared.list.isEmpty { menu.addItem(item("Afficher les widgets", #selector(menuWidgets), on: Prefs.shared.showWidgets)) }
        menu.addItem(item("Réglages de Bulle…", #selector(openSettings)))
        fill(menu) { m in m.add(Upgrade.shared.release.map { "Installer Bulle \($0.version)…" } ?? "Chercher une mise à jour…") { if Upgrade.shared.release != nil { UpgradeView.show() } else { Upgrade.shared.look() } } }
        menu.addItem(.separator())
        menu.addItem(item("Lancer à l'ouverture de session", #selector(menuLogin), on: SMAppService.mainApp.status == .enabled))
        if !CGPreflightScreenCaptureAccess() { menu.addItem(item("Autoriser les aperçus de fenêtres…", #selector(menuCapture))) }
        if !AXIsProcessTrusted() { menu.addItem(item("Autoriser le choix précis d'une fenêtre…", #selector(menuAX))) }
        menu.addItem(.separator())
        menu.addItem(item("Quitter Bulle", #selector(menuQuit)))
    }

    /// Lignes de menu écrites avec des fonctions.
    private func fill(_ menu: NSMenu, _ make: (Pop) -> Void) { let m = Pop(); make(m); for i in m.items { m.removeItem(i); menu.addItem(i) } }

    private func showMenu(_ dock: DockController, _ target: DockTarget, _ event: NSEvent) {
        hidePreview()
        setFolder(nil)
        activeDock = dock
        let menu = NSMenu()
        switch target {
        case .app(let app) where app.kind != .app:
            menuApp = app
            if app.kind == .group {
                menu.addItem(item("Renommer le groupe…", #selector(groupRename)))
                menu.addItem(item("Séparer les apps du groupe", #selector(groupSplit)))
            }
            if app.kind == .separator {
                let s = Pop(); [("Étroit", 0.5), ("Normal", 1.0), ("Large", 2.5), ("Très large", 5.0)].forEach { n, w in s.add(n, DockModel.width(app.id) == w) { DockModel.setWidth(app.id, w) } }
                let i = NSMenuItem(title: "Largeur", action: nil, keyEquivalent: ""); i.submenu = s; menu.addItem(i)
            }
            if app.kind == .file { fill(menu) { FileActions.fill($0, [URL(fileURLWithPath: app.path)]) } }
            if app.kind == .group {
                fill(menu) { m in
                    m.add("Tout ouvrir") { app.members.forEach { DockModel.shared.open($0.path, id: $0.running ? nil : $0.id) } }
                    if app.running { m.add("Tout quitter") { DockModel.shared.instances(app).forEach { $0.terminate() } } }
                }
            }
            if app.pinned { menu.addItem(item("Retirer du dock", #selector(appRemove))) }
        case .app(let app):
            menuApp = app
            if dock.model.selected.contains(app.id), dock.model.selected.count > 1 {
                fill(menu) { m in
                    m.add("Grouper la sélection") { dock.model.groupSelection() }; m.add("Retirer la sélection") { dock.model.removeSelection() }; m.line()
                }
            }
            if app.running { addWindows(of: app, to: menu) }
            menu.addItem(item(app.running ? "Afficher" : "Ouvrir", #selector(appOpen)))
            menu.addItem(item("Garder dans le dock", #selector(appPin), on: app.pinned))
            if app.pinned { addArrange(app, dock.model, to: menu) }
            menu.addItem(item("Changer l'icône…", #selector(appIcon)))
            if DockModel.hasCustomIcon(app.id) { menu.addItem(item("Remettre l'icône d'origine", #selector(appIconReset))) }
            menu.addItem(item("Afficher dans le Finder", #selector(appReveal)))
            if app.running {
                menu.addItem(.separator())
                let place = NSMenuItem(title: "Placer la fenêtre", action: nil, keyEquivalent: ""), sub = NSMenu()
                for (i, a) in Action.windows.enumerated() { sub.addItem(item(a.name, #selector(appSnap), tag: i)) }
                place.submenu = sub
                menu.addItem(place)
                if let r = DockModel.shared.instances(app).first, let s = AppMenus.submenu(r) { let i = NSMenuItem(title: "Menus de l'app", action: nil, keyEquivalent: ""); i.submenu = s; menu.addItem(i) }
                fill(menu) { m in
                    m.add("Dernier document") { RecentDocs.last(app) }; m.add("Documents récents…") { RecentDocs.menu(app) }; if Tabs.handles(app.id) { m.add("Onglets ouverts…") { Tabs.menu(app) } }
                    PreviewExtras.actions(app).forEach { a in
                        m.add(a.0) {
                            if let r = DockModel.shared.instances(app).first { AppWindows.activate(r.processIdentifier) }; DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { Deed.run(a.1) }
                        }
                    }
                }
                menu.addItem(item("Nouvelle fenêtre", #selector(appNewWindow)))
                menu.addItem(item("Masquer", #selector(appHide)))
                menu.addItem(item("Quitter", #selector(appQuit)))
                // Remplace « Quitter » tant que ⌥ est enfoncée, comme dans le Dock macOS.
                let force = item("Forcer à quitter", #selector(appForceQuit))
                force.isAlternate = true
                force.keyEquivalentModifierMask = .option
                menu.addItem(force)
            }
        case .folder(let folder):
            menuFolder = folder
            if folder.path.hasPrefix("/") { menu.addItem(item("Ouvrir dans le Finder", #selector(folderOpen))) }
            fill(menu) { m in
                m.sub("Icône") { FolderLook.menu($0, folder.path) }
                if folder.path.hasPrefix("/") {
                    m.add("Ouvrir dans le Terminal") { FileOps.terminal(URL(fileURLWithPath: folder.path)) }; m.add("Ranger par type…") { Tidy.sort(URL(fileURLWithPath: folder.path)) }
                }
            }
            menu.addItem(item("Retirer du dock", #selector(folderRemove)))
        case .trash:
            menu.addItem(item("Ouvrir la corbeille", #selector(trashOpen)))
            fill(menu) { m in m.add("Reprendre un fichier…") { Tidy.restore() } }
            menu.addItem(.separator())
            menu.addItem(item("Vider la corbeille…", #selector(trashEmpty)))
        case .bar: fillGeneral(menu)
        }
        if let view = dock.panel.contentView { NSMenu.popUpContextMenu(menu, with: event, for: view) }
    }

    private func addArrange(_ app: DockApp, _ model: DockModel, to menu: NSMenu) {
        menu.addItem(item("Ajouter un séparateur après", #selector(appSeparator)))
        let groups = NSMenuItem(title: "Mettre dans un groupe", action: nil, keyEquivalent: ""), sub = NSMenu()
        for g in model.groups { let i = item(g.name, #selector(appGroup)); i.representedObject = g.id; sub.addItem(i) }
        if !model.groups.isEmpty { sub.addItem(.separator()) }
        sub.addItem(item("Nouveau groupe", #selector(appGroup)))
        groups.submenu = sub
        menu.addItem(groups)
    }

    private var menuModel: DockModel { activeDock?.model ?? .shared }
    @objc private func appSeparator() { if let a = menuApp { menuModel.addSeparator(after: a) } }
    @objc private func appGroup(_ s: NSMenuItem) { if let a = menuApp { menuModel.addToGroup(a, s.representedObject as? String) } }
    @objc private func appRemove() { if let a = menuApp { menuModel.remove(a) } }
    @objc private func groupSplit() { if let a = menuApp { menuModel.ungroup(a) } }
    @objc private func groupRename() { if let a = menuApp, let n = Ask.text("Nom du groupe", "", a.name) { menuModel.renameGroup(a.id, n) } }
    @objc private func appNewWindow() { if let a = menuApp { NewWindow.open(a, menuModel) } }
    @objc private func appIconReset() { if let a = menuApp { DockModel.setIcon(a, nil) } }
    @objc private func appIcon() {
        guard let a = menuApp else { return }
        let p = NSOpenPanel()
        p.allowedContentTypes = [.image, .icns, .applicationBundle]
        p.message = "Choisis une image, ou une app dont reprendre l'icône. Seul le dock de Bulle change."
        NSApp.activate()
        guard p.runModal() == .OK, let u = p.url else { return }
        DockModel.setIcon(a, u.pathExtension == "app" ? NSWorkspace.shared.icon(forFile: u.path) : NSImage(contentsOf: u))
    }
    @objc private func appSnap(_ s: NSMenuItem) {
        guard let a = menuApp, AXIsProcessTrusted() else { menuAX(); return }
        let windows = menuModel.instances(a).flatMap(AppWindows.list)
        guard let w = windows.first(where: \.main) ?? windows.first else { return }
        AppWindows.show(w)
        Snap.apply(Action.windows[s.tag], to: w.element)
    }

    private func addWindows(of app: DockApp, to menu: NSMenu) {
        guard AXIsProcessTrusted() else {
            menu.addItem(item("Autoriser la liste des fenêtres…", #selector(menuAX)))
            menu.addItem(.separator())
            return
        }
        let windows = DockModel.shared.instances(app).flatMap(AppWindows.list)
        for w in windows {
            let title = w.title.count > 60 ? w.title.prefix(59) + "…" : w.title
            let i = item(w.minimized ? "\(title) (réduite)" : title, #selector(appWindow), on: w.main)
            i.representedObject = w
            menu.addItem(i)
        }
        if !windows.isEmpty { menu.addItem(.separator()) }
    }

    @objc private func appWindow(_ s: NSMenuItem) { if let w = s.representedObject as? AppWindow { AppWindows.show(w) } }
    @objc private func menuProfile(_ s: NSMenuItem) { if let id = s.representedObject as? UUID { Profiles.shared.select(id) } }
    @objc private func folderOpen() { if let f = menuFolder { NSWorkspace.shared.open(URL(fileURLWithPath: f.path)) } }
    @objc private func folderRemove() { if let f = menuFolder { menuModel.setFolder(f.path, false) } }
    @objc private func menuAddFolder() {
        let p = NSOpenPanel()
        p.canChooseDirectories = true
        p.canChooseFiles = false
        p.allowsMultipleSelection = true
        p.prompt = "Ajouter au dock"
        NSApp.activate()
        guard p.runModal() == .OK else { return }
        p.urls.forEach { menuModel.setFolder($0.path, true) }
    }
    @objc private func menuAddWidget() { Widgets.shared.choose() }
    @objc private func menuWidgets() { Prefs.shared.showWidgets.toggle() }
    @objc private func trashOpen() { Trash.shared.open() }
    @objc private func trashEmpty() { Trash.shared.empty() }
    @objc private func menuLauncher() { toggleLauncher(nil) }
    @objc private func menuControl() { toggleControl(nil, .main) }
    @objc private func menuHide(_ s: NSMenuItem) { Prefs.shared.hideMode = HideMode(rawValue: s.tag) ?? .smart; updateVisibility() }
    @objc private func menuLogin() {
        do {
            if SMAppService.mainApp.status == .enabled { try SMAppService.mainApp.unregister() } else { try SMAppService.mainApp.register() }
        } catch { NSAlert(error: error).runModal() }
    }
    @objc private func menuCapture() {
        if !CGRequestScreenCaptureAccess() { Run.settings("com.apple.preference.security?Privacy_ScreenCapture") }
    }
    @objc private func menuAX() {
        AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary)
    }
    @objc private func menuQuit() { NSApp.terminate(nil) }
    @objc private func appOpen() { if let a = menuApp { DockModel.shared.open(a.path, id: a.running ? nil : a.id) } }
    @objc private func appPin() { if let a = menuApp { menuModel.setPinned(a.path, !a.pinned) } }
    @objc private func appReveal() { if let a = menuApp { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: a.path)]) } }
    @objc private func appHide() { if let a = menuApp { DockModel.shared.instances(a).forEach { $0.hide() } } }
    @objc private func appQuit() { if let a = menuApp { DockModel.shared.instances(a).forEach { $0.terminate() } } }

    @objc private func appForceQuit() { if let a = menuApp { DockModel.shared.instances(a).forEach { $0.forceTerminate() } } }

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
if CommandLine.arguments.contains("--catalogue") { print(Catalogue.text); exit(0) }
if let i = CommandLine.arguments.firstIndex(of: "--album"), let to = CommandLine.arguments[safe: i + 1] { Album.run(to) }
if let i = CommandLine.arguments.firstIndex(of: "--mesures") { Bench.run(Array(CommandLine.arguments.dropFirst(i + 1))) }
if CommandLine.arguments.contains("--evasion") { Extensions.tryOut() }
if CommandLine.arguments.contains("--tests") { Tests.run() }
if CommandLine.arguments.contains("--vitesse") { Weird.speed() }
if let i = CommandLine.arguments.firstIndex(of: "--bizarre") { Weird.run(Array(CommandLine.arguments.dropFirst(i + 1))) }
#endif
let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
#if DEBUG
app.setActivationPolicy(.regular)
#else
app.setActivationPolicy(.accessory)
#endif
app.run()
