import AppKit

/// Les menus de l'app active (Fichier, Édition…), lus par l'accessibilité et montrés depuis le dock.
/// La barre du haut peut ainsi rester masquée. Chaque sous-menu n'est lu qu'à son ouverture.
enum AppMenus {
    static var fromDock: () -> Void = {}

    /// L'app dont les menus sont en haut de l'écran ; Bulle elle-même n'en a pas.
    private static var last: NSRunningApplication?
    static var app: NSRunningApplication? {
        let me = NSRunningApplication.current.processIdentifier
        for a in [NSWorkspace.shared.menuBarOwningApplication, NSWorkspace.shared.frontmostApplication] {
            if let a, a.processIdentifier != me { last = a; return a }
        }
        return last?.isTerminated == false ? last : nil
    }

    /// `at` reçoit la taille du menu et rend son coin haut gauche.
    static func popUp(at: (NSSize) -> NSPoint) {
        guard AXIsProcessTrusted() else { Toast.show("hand.raised", "Autorise l'accessibilité pour lire les menus des apps"); return }
        guard let app, let menu = root(app) else { Toast.show("filemenu.and.selection", "Cette app n'a pas de menus"); return }
        menu.popUp(positioning: nil, at: at(menu.size), in: nil)
    }

    private static func root(_ app: NSRunningApplication) -> NSMenu? {
        let e = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(e, 1)
        guard let bar = element(e, kAXMenuBarAttribute) else { return nil }
        let entries = (AppWindows.get(bar, kAXChildrenAttribute, as: [AXUIElement].self) ?? []).compactMap { b -> NSMenuItem? in
            guard let sub = AppWindows.get(b, kAXChildrenAttribute, as: [AXUIElement].self)?.first else { return nil }
            let i = NSMenuItem(title: AppWindows.get(b, kAXTitleAttribute) ?? "", action: nil, keyEquivalent: "")
            i.submenu = MirrorMenu(sub)
            return i
        }
        guard entries.count > 1 else { return nil }
        let menu = NSMenu()
        entries[1].image = app.icon.flatMap { $0.copy() as? NSImage }
        entries[1].image?.size = NSSize(width: 18, height: 18)
        entries.dropFirst().forEach(menu.addItem)
        menu.addItem(.separator())
        // Le menu Pomme est toujours le premier de la barre.
        entries[0].title = "Menu Pomme"
        entries[0].image = NSImage(systemSymbolName: "apple.logo", accessibilityDescription: nil)
        menu.addItem(entries[0])
        return menu
    }

    private static func element(_ e: AXUIElement, _ key: String) -> AXUIElement? {
        var v: CFTypeRef?
        guard AXUIElementCopyAttributeValue(e, key as CFString, &v) == .success, let v, CFGetTypeID(v) == AXUIElementGetTypeID() else { return nil }
        return (v as! AXUIElement)
    }

    // MARK: Raccourcis affichés

    /// L'accessibilité code ⌘ à l'envers : le bit 8 veut dire « sans ⌘ ».
    static func modifiers(_ n: Int) -> NSEvent.ModifierFlags {
        var f: NSEvent.ModifierFlags = n & 8 == 0 ? .command : []
        if n & 1 != 0 { f.insert(.shift) }
        if n & 2 != 0 { f.insert(.option) }
        if n & 4 != 0 { f.insert(.control) }
        if n & 16 != 0 { f.insert(.function) }
        return f
    }

    /// macOS ne dit pas quelles commandes sont des variantes. Sa convention : même touche que la précédente, avec ⌥ ou ⌃ en plus.
    /// Avec ⇧ seule, comme « Rétablir » après « Annuler », la commande reste visible.
    static func variant(_ mods: Int, of base: Int) -> Bool { mods & 6 & ~base != 0 }

    /// Touches sans caractère : flèches, retour, effacement, F1 à F12…
    static func key(_ code: Int) -> String? {
        let map: [Int: Int] = [36: 13, 48: 9, 49: 32, 51: 8, 53: 27, 76: 3, 117: NSDeleteFunctionKey, 115: NSHomeFunctionKey, 119: NSEndFunctionKey,
            116: NSPageUpFunctionKey, 121: NSPageDownFunctionKey, 123: NSLeftArrowFunctionKey, 124: NSRightArrowFunctionKey, 125: NSDownArrowFunctionKey, 126: NSUpArrowFunctionKey,
            122: NSF1FunctionKey, 120: NSF2FunctionKey, 99: NSF3FunctionKey, 118: NSF4FunctionKey, 96: NSF5FunctionKey, 97: NSF6FunctionKey,
            98: NSF7FunctionKey, 100: NSF8FunctionKey, 101: NSF9FunctionKey, 109: NSF10FunctionKey, 103: NSF11FunctionKey, 111: NSF12FunctionKey]
        return map[code].flatMap(UnicodeScalar.init).map { String(Character($0)) }
    }
}

/// Copie d'un menu d'une autre app, remplie au moment où elle s'ouvre.
private final class MirrorMenu: NSMenu, NSMenuDelegate {
    private let source: AXUIElement
    private var previous: (key: String, mods: Int)?     // dernière commande toujours visible
    private static let keys = [kAXTitleAttribute, kAXEnabledAttribute, kAXMenuItemMarkCharAttribute, kAXMenuItemCmdCharAttribute,
                               kAXMenuItemCmdModifiersAttribute, kAXMenuItemCmdVirtualKeyAttribute, kAXChildrenAttribute]

    init(_ source: AXUIElement) {
        self.source = source
        super.init(title: "")
        autoenablesItems = false
        delegate = self
    }
    required init(coder: NSCoder) { fatalError() }

    // Sans cela, chaque touche ferait lire tous les menus de l'app.
    func menuHasKeyEquivalent(_ menu: NSMenu, for event: NSEvent, target: AutoreleasingUnsafeMutablePointer<AnyObject?>, action: UnsafeMutablePointer<Selector?>) -> Bool { false }

    func menuNeedsUpdate(_ menu: NSMenu) {
        removeAllItems()
        previous = nil
        let limit = Date().addingTimeInterval(1.5)      // un historique énorme ne doit pas figer le dock
        for e in AppWindows.get(source, kAXChildrenAttribute, as: [AXUIElement].self) ?? [] {
            guard Date() < limit else { note("La suite est dans la barre du haut"); break }
            add(e)
        }
        while items.last?.isSeparatorItem == true { removeItem(at: items.count - 1) }
        if items.isEmpty { note("Vide") }
    }

    private func note(_ text: String) {
        let i = NSMenuItem(title: text, action: nil, keyEquivalent: "")
        i.isEnabled = false
        addItem(i)
    }

    private func add(_ e: AXUIElement) {
        var out: CFArray?
        guard AXUIElementCopyMultipleAttributeValues(e, Self.keys as CFArray, AXCopyMultipleAttributeOptions(rawValue: 0), &out) == .success, let v = out as? [AnyObject], v.count == Self.keys.count else { return }
        let title = v[0] as? String ?? ""
        guard !title.isEmpty else {                     // séparateur, ou champ de recherche du menu Aide
            if let l = items.last, !l.isSeparatorItem { addItem(.separator()) }
            return
        }
        let char = (v[3] as? String).flatMap { $0.isEmpty ? nil : $0.lowercased() } ?? (v[5] as? Int).flatMap(AppMenus.key) ?? ""
        // Une lettre sans touche de fonction est en fait un raccourci 🌐, que l'accessibilité ne précise pas : mieux vaut ne rien afficher.
        let bare = (v[4] as? Int ?? 8) & 31 == 8 && char.first?.isLetter == true
        let i = NSMenuItem(title: title, action: #selector(press), keyEquivalent: bare ? "" : char)
        i.allowsAutomaticKeyEquivalentLocalization = false
        i.allowsAutomaticKeyEquivalentMirroring = false
        let mods = v[4] as? Int ?? 8
        i.keyEquivalentModifierMask = AppMenus.modifiers(mods)
        if let p = previous, !(items.last?.isSeparatorItem ?? true), p.key == char, AppMenus.variant(mods, of: p.mods) { i.isAlternate = true } else { previous = (char, mods) }
        i.isEnabled = v[1] as? Bool ?? true
        if let m = v[2] as? String, !m.isEmpty { i.state = m == "-" || m == "–" ? .mixed : .on }
        i.target = self
        i.representedObject = e
        if let sub = (v[6] as? [AXUIElement])?.first { i.action = nil; i.submenu = MirrorMenu(sub) }
        addItem(i)
    }

    @objc private func press(_ s: NSMenuItem) {
        guard let r = s.representedObject else { return }
        let e = r as! AXUIElement
        // Hors du fil principal : une commande qui ouvre une fenêtre bloque la réponse jusqu'à sa fermeture.
        DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + 0.05) {
            let result = AXUIElementPerformAction(e, kAXPressAction as CFString)
            guard result == .invalidUIElement || result == .actionUnsupported else { return }
            DispatchQueue.main.async { Toast.show("filemenu.and.selection", "« \(s.title) » a changé, rouvre le menu") }
        }
    }
}

/// Bulle reste en arrière-plan pour ne pas voler le clavier à l'app active. macOS ne lui transmet alors pas toujours
/// les mouvements de la souris, et le survol n'ouvrait plus les sous-menus : on les relaie tant qu'un menu est ouvert.
enum MenuHover {
    private static var timer: Timer?
    private static var last = NSPoint.zero

    static func start() {
        let c = NotificationCenter.default
        c.addObserver(forName: NSMenu.didBeginTrackingNotification, object: nil, queue: nil) { _ in
            guard timer == nil else { return }
            last = NSEvent.mouseLocation
            let t = Timer(timeInterval: 1 / 60, repeats: true) { _ in relay() }
            RunLoop.main.add(t, forMode: .common)
            timer = t
        }
        c.addObserver(forName: NSMenu.didEndTrackingNotification, object: nil, queue: nil) { _ in timer?.invalidate(); timer = nil }
    }

    private static func relay() {
        let p = NSEvent.mouseLocation
        guard p != last, NSEvent.pressedMouseButtons == 0 else { return }
        last = p
        guard let w = NSApp.window(withWindowNumber: NSWindow.windowNumber(at: p, belowWindowWithWindowNumber: 0)), !(w is GlassPanel),
              let e = NSEvent.mouseEvent(with: .mouseMoved, location: w.convertPoint(fromScreen: p), modifierFlags: NSEvent.modifierFlags, timestamp: ProcessInfo.processInfo.systemUptime,
                                         windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: 0, pressure: 0) else { return }
        NSApp.postEvent(e, atStart: false)
    }
}
