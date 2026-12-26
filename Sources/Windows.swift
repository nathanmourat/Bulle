import AppKit
import SwiftUI

struct AppWindow {
    let element: AXUIElement
    let pid: pid_t
    let title: String
    let minimized: Bool
    let main: Bool
}

/// Lecture et pilotage des fenêtres par l'API d'accessibilité.
enum AppWindows {
    static func get<T>(_ e: AXUIElement, _ key: String, as type: T.Type = T.self) -> T? {
        var v: CFTypeRef?
        return AXUIElementCopyAttributeValue(e, key as CFString, &v) == .success ? v as? T : nil
    }

    static func id(_ e: AXUIElement) -> CGWindowID {
        var id: CGWindowID = 0
        _ = Private.windowID?(e, &id)
        return id
    }

    /// Fenêtres du bureau actuel, plus celles qui sont réduites. Demande l'autorisation Accessibilité.
    static func list(_ app: NSRunningApplication) -> [AppWindow] {
        let root = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(root, 0.5)       // une app bloquée ne doit pas figer le menu
        return (get(root, kAXWindowsAttribute, as: [AXUIElement].self) ?? []).compactMap { w in
            AXUIElementSetMessagingTimeout(w, 0.5)
            guard get(w, kAXRoleAttribute) == kAXWindowRole else { return nil }
            let title: String = get(w, kAXTitleAttribute) ?? ""
            let standard = get(w, kAXSubroleAttribute) == kAXStandardWindowSubrole
            guard standard || !title.isEmpty else { return nil }
            return AppWindow(element: w, pid: app.processIdentifier, title: title.isEmpty ? app.localizedName ?? "Fenêtre" : title,
                             minimized: get(w, kAXMinimizedAttribute) ?? false,
                             main: app.isActive && get(w, kAXMainAttribute) ?? false)
        }
    }

    static func show(_ w: AppWindow) {
        NSRunningApplication(processIdentifier: w.pid)?.unhide()
        if w.minimized { AXUIElementSetAttributeValue(w.element, kAXMinimizedAttribute as CFString, kCFBooleanFalse) }
        AXUIElementSetAttributeValue(w.element, kAXMainAttribute as CFString, kCFBooleanTrue)
        AXUIElementPerformAction(w.element, kAXRaiseAction as CFString)
        activate(w.pid)
    }

    static func activate(_ pid: pid_t) {
        guard let app = NSRunningApplication(processIdentifier: pid) else { return }
        // Depuis une app d'arrière-plan, passer par NSWorkspace est plus fiable que activate().
        if let url = app.bundleURL {
            let c = NSWorkspace.OpenConfiguration()
            c.activates = true
            NSWorkspace.shared.openApplication(at: url, configuration: c)
        } else { app.activate() }
    }

    static func close(_ w: AppWindow) {
        if let b: AXUIElement = button(w, kAXCloseButtonAttribute) { AXUIElementPerformAction(b, kAXPressAction as CFString) }
    }
    static func minimize(_ w: AppWindow) { AXUIElementSetAttributeValue(w.element, kAXMinimizedAttribute as CFString, w.minimized ? kCFBooleanFalse : kCFBooleanTrue) }
    static func fullScreen(_ w: AppWindow) {
        show(w)
        let on: Bool = get(w.element, "AXFullScreen") ?? false
        AXUIElementSetAttributeValue(w.element, "AXFullScreen" as CFString, on ? kCFBooleanFalse : kCFBooleanTrue)
    }
    private static func button(_ w: AppWindow, _ key: String) -> AXUIElement? {
        var v: CFTypeRef?
        guard AXUIElementCopyAttributeValue(w.element, key as CFString, &v) == .success, let v, CFGetTypeID(v) == AXUIElementGetTypeID() else { return nil }
        return (v as! AXUIElement)
    }

    private static let queue = DispatchQueue(label: "bulle.fenetres")

    /// Molette sur une icône : passe à la fenêtre suivante ou précédente.
    static func cycle(_ app: DockApp, _ step: Int) {
        let apps = DockModel.shared.instances(app)
        queue.async {
            // Ordre fixe : celui d'accessibilité change à chaque fenêtre montrée.
            let list = apps.flatMap(self.list).sorted { id($0.element) < id($1.element) }
            guard !list.isEmpty else { return }
            let now = list.firstIndex(where: \.main)
            let next = now.map { ($0 + step + list.count) % list.count } ?? 0
            DispatchQueue.main.async { show(list[next]) }
        }
    }

    static var frontWindow: AXUIElement? {
        guard AXIsProcessTrusted(), let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier else { return nil }
        var v: CFTypeRef?
        guard AXUIElementCopyAttributeValue(AXUIElementCreateApplication(pid), kAXFocusedWindowAttribute as CFString, &v) == .success, let v, CFGetTypeID(v) == AXUIElementGetTypeID() else { return nil }
        return (v as! AXUIElement)
    }

    // MARK: Cadre, en coordonnées d'accessibilité (origine en haut à gauche de l'écran principal)

    static func frame(_ w: AXUIElement) -> CGRect? {
        var p: CFTypeRef?, s: CFTypeRef?, o = CGPoint.zero, z = CGSize.zero
        guard AXUIElementCopyAttributeValue(w, kAXPositionAttribute as CFString, &p) == .success, AXUIElementCopyAttributeValue(w, kAXSizeAttribute as CFString, &s) == .success,
              let p, let s, AXValueGetValue(p as! AXValue, .cgPoint, &o), AXValueGetValue(s as! AXValue, .cgSize, &z) else { return nil }
        return CGRect(origin: o, size: z)
    }

    static func setFrame(_ w: AXUIElement, _ r: CGRect) {
        var o = r.origin, s = r.size
        guard let p = AXValueCreate(.cgPoint, &o), let z = AXValueCreate(.cgSize, &s) else { return }
        // Taille, position, taille : la première est bornée par l'écran de départ.
        AXUIElementSetAttributeValue(w, kAXSizeAttribute as CFString, z)
        AXUIElementSetAttributeValue(w, kAXPositionAttribute as CFString, p)
        AXUIElementSetAttributeValue(w, kAXSizeAttribute as CFString, z)
    }
}

/// Moitiés, quarts, plein cadre.
enum Snap {
    static func apply(_ a: Action, to window: AXUIElement? = nil) {
        guard let w = window ?? AppWindows.frontWindow, let now = AppWindows.frame(w) else {
            if !AXIsProcessTrusted() { Toast.show("hand.raised", "Autorise l'accessibilité pour placer les fenêtres") }
            return
        }
        if Placer.act(a, w) { return }
        let top = NSScreen.screens.first?.frame.maxY ?? 0
        let middle = CGPoint(x: now.midX, y: top - now.midY)
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(middle) }) ?? NSScreen.main else { return }
        let v = screen.visibleFrame, area = CGRect(x: v.minX, y: top - v.maxY, width: v.width, height: v.height)
        let w2 = area.width / 2, h2 = area.height / 2
        func part(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> CGRect { CGRect(x: area.minX + x * w2, y: area.minY + y * h2, width: w * w2, height: h * h2) }
        var r: CGRect
        switch a {
        case .left: r = part(0, 0, 1, 2)
        case .right: r = part(1, 0, 1, 2)
        case .top: r = part(0, 0, 2, 1)
        case .bottom: r = part(0, 1, 2, 1)
        case .full: r = area
        case .topLeft: r = part(0, 0, 1, 1)
        case .topRight: r = part(1, 0, 1, 1)
        case .bottomLeft: r = part(0, 1, 1, 1)
        case .bottomRight: r = part(1, 1, 1, 1)
        case .center: r = CGRect(x: area.midX - now.width / 2, y: area.midY - now.height / 2, width: now.width, height: now.height)
        default: return
        }
        let g = a == .center ? 0 : optN("place.gap")
        if g > 0 { r = Zone(x: (r.minX - area.minX) / area.width, y: (r.minY - area.minY) / area.height, w: r.width / area.width, h: r.height / area.height).rect(in: area, gap: g) }
        Placer.remember([w])
        AppWindows.setFrame(w, r)
        // Certaines fenêtres refusent d'être aussi petites : on les ramène contre le bord au lieu de les laisser dépasser.
        guard let real = AppWindows.frame(w), real.maxX > area.maxX + 1 || real.maxY > area.maxY + 1 else { return }
        AppWindows.setFrame(w, CGRect(x: max(area.minX, min(real.minX, area.maxX - real.width)), y: max(area.minY, min(real.minY, area.maxY - real.height)), width: real.width, height: real.height))
    }
}

/// Clic du milieu : article « nouvelle fenêtre » du menu de l'app (⌘N), trouvé par son raccourci.
enum NewWindow {
    static func open(_ app: DockApp, _ model: DockModel) {
        guard let r = model.instances(app).first, AXIsProcessTrusted() else { model.open(app.path, id: app.id); return }
        // Sans fenêtre, l'app en ouvre une d'elle-même quand on la rappelle : ⌘N en plus en ferait deux.
        guard !AppWindows.list(r).isEmpty else { model.open(app.path, id: app.id); return }
        AppWindows.activate(r.processIdentifier)
        DispatchQueue.global(qos: .userInitiated).async {
            let root = AXUIElementCreateApplication(r.processIdentifier)
            AXUIElementSetMessagingTimeout(root, 1)
            var v: CFTypeRef?
            guard AXUIElementCopyAttributeValue(root, kAXMenuBarAttribute as CFString, &v) == .success, let v, CFGetTypeID(v) == AXUIElementGetTypeID() else { return }
            // Pomme et menu de l'app d'abord : on les saute, puis on s'arrête au premier ⌘N.
            for menu in (AppWindows.get(v as! AXUIElement, kAXChildrenAttribute, as: [AXUIElement].self) ?? []).dropFirst(2).prefix(3) {
                if let item = find(menu, 0) { AXUIElementPerformAction(item, kAXPressAction as CFString); return }
            }
        }
    }

    private static func find(_ e: AXUIElement, _ depth: Int) -> AXUIElement? {
        guard depth < 4 else { return nil }
        if AppWindows.get(e, kAXMenuItemCmdCharAttribute, as: String.self)?.uppercased() == "N", AppWindows.get(e, kAXMenuItemCmdModifiersAttribute, as: Int.self) == 0 { return e }
        for c in AppWindows.get(e, kAXChildrenAttribute, as: [AXUIElement].self) ?? [] { if let f = find(c, depth + 1) { return f } }
        return nil
    }
}

// MARK: - Dispositions enregistrées

struct WindowLayout: Codable, Identifiable {
    struct Place: Codable, Equatable { var bundle: String; var path: String; var title: String; var frame: CGRect }
    var id = UUID()
    var name: String
    var places: [Place]
}

final class Layouts: ObservableObject {
    static let shared = Layouts()
    private static let file = Store.folder.appending(path: "dispositions.json")
    @Published var list: [WindowLayout] = (try? JSONDecoder().decode([WindowLayout].self, from: Data(contentsOf: file))) ?? [] {
        didSet { try? JSONEncoder().encode(list).write(to: Self.file, options: .atomic) }
    }

    static func places() -> [WindowLayout.Place] {
        guard AXIsProcessTrusted() else { Toast.show("hand.raised", "Autorise l'accessibilité pour lire la place des fenêtres"); return [] }
        return NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular && !$0.isHidden && $0.bundleIdentifier != Bundle.main.bundleIdentifier }.flatMap { app in
            AppWindows.list(app).filter { !$0.minimized }.compactMap { w in
                AppWindows.frame(w.element).map { WindowLayout.Place(bundle: app.bundleIdentifier ?? "", path: app.bundleURL?.path ?? "", title: w.title, frame: $0) }
            }
        }
    }
    func capture() {
        let places = Self.places()
        guard !places.isEmpty else { Toast.show("macwindow", "Aucune fenêtre à enregistrer"); return }
        guard let name = Ask.text("Nom de la disposition", "\(places.count) fenêtre\(places.count > 1 ? "s" : ""), avec leur place et leur taille.", "Disposition \(list.count + 1)") else { return }
        list.append(WindowLayout(name: name, places: places))
    }

    /// Ouvre les apps manquantes, puis place chaque fenêtre : par titre d'abord, sinon dans l'ordre.
    func apply(_ l: WindowLayout) {
        let missing = Set(l.places.map(\.path)).filter { path in !NSWorkspace.shared.runningApplications.contains { $0.bundleURL?.path == path } }
        missing.forEach { DockModel.shared.open($0) }
        DispatchQueue.main.asyncAfter(deadline: .now() + (missing.isEmpty ? 0 : 3)) {
            for (bundle, places) in Dictionary(grouping: l.places, by: \.bundle) {
                var windows = NSRunningApplication.runningApplications(withBundleIdentifier: bundle).flatMap(AppWindows.list)
                for p in places.sorted(by: { a, _ in windows.contains { $0.title == a.title } }) {
                    guard !windows.isEmpty else { break }
                    let w = windows.remove(at: windows.firstIndex { $0.title == p.title } ?? 0)
                    if w.minimized { AppWindows.minimize(w) }
                    AppWindows.setFrame(w.element, p.frame)
                    AXUIElementPerformAction(w.element, kAXRaiseAction as CFString)
                }
            }
        }
    }
}

enum Ask {
    static func text(_ title: String, _ info: String, _ value: String) -> String? {
        let a = NSAlert(), field = NSTextField(string: value)
        field.frame = NSRect(x: 0, y: 0, width: 260, height: 24)
        a.messageText = title
        a.informativeText = info
        a.accessoryView = field
        a.addButton(withTitle: "Enregistrer")
        a.addButton(withTitle: "Annuler")
        a.window.initialFirstResponder = field
        NSApp.activate()
        let ok = a.runModal() == .alertFirstButtonReturn, t = field.stringValue.trimmingCharacters(in: .whitespaces)
        return ok && !t.isEmpty ? t : nil
    }
}
