import AppKit
import Carbon.HIToolbox
import ServiceManagement
import SwiftUI

/// Menus du dock, de ses icônes et de la barre en haut.
extension AppDelegate {
    // MARK: Menus

    func buildStatusItem() {
        #if DEBUG       // mesure du démarrage : ni question de macOS, ni effet hors de Bulle
        if Unseen.on { return }
        #endif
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
        fill(menu) { m in m.add("Complément du Dock d'Apple", Prefs.shared.companion) { Companion.toggle() } }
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

    func showMenu(_ dock: DockController, _ target: DockTarget, _ event: NSEvent) {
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
            fill(menu) { m in m.add("Ouvrir dans le Finder") { Trash.shared.open() } }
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
    @objc private func trashOpen() { TrashView.show() }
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
}
