import AppKit
import SwiftUI

let placeOptions = OptGroup(name: "Placement des fenêtres", symbol: "rectangle.split.2x1", list: [
    tog("place.cycle", "Répéter le raccourci : moitié, tiers, deux tiers", "", true),
    num("place.gap", "Marge entre les fenêtres", "", 0, 0...40, 1, "pt"),
    num("place.step", "Pas pour agrandir ou réduire", "", 40, 5...200, 5, "pt"),
    tog("place.edges", "Placer en glissant une fenêtre vers un bord", "macOS a déjà ce réglage dans Bureau et Dock : n'active que l'un des deux. ⇧ pendant le glisser montre tes zones.", then: { DragPlace.shared.update() }),
    tog("place.preview", "Montrer la zone avant de lâcher", "", true),
    tog("place.linked", "Redimensionner aussi la fenêtre voisine", "Quand deux fenêtres se touchent, tirer leur bord commun règle les deux.", then: { DragPlace.shared.update() }),
    pick("place.grab", "Déplacer une fenêtre depuis n'importe où", "Touches à tenir. Bouton droit : redimensionner.", ["Non", "⌃⌥", "⌃⌘", "⌥⌘"], then: { DragPlace.shared.update() }),
    tog("place.green", "Palette de placement au survol du bouton vert", "macOS montre aussi la sienne au même endroit.", then: { DragPlace.shared.update() }),
        rows(
            "place.apps", "Toujours ouvrir au même endroit",
            "Une app par ligne : Safari = tiers gauche. Zones : gauche, droite, haut, bas, plein, centre, tiers gauche, tiers centre, tiers droit, deux tiers gauche, deux tiers droite, 1/6 à 6/6, 1/9 à 9/9, ou le nom d'une de tes zones."
        ),
    rows("place.pairs", "Paires d'apps", "Word = PDF Expert. Ouvrir la première ouvre aussi la seconde, côte à côte."),
    rows("place.screens", "Disposition quand un écran est branché", "Nom de l'écran = nom de la disposition."),
    tog("place.back", "Remettre les fenêtres quand un écran revient",
        "Bulle retient leur place avant le débranchement, en mémoire seulement. Une disposition choisie pour cet écran passe avant.",
        then: { ScreenReturn.shared.update() }),
    rows("place.profiles", "Disposition selon le profil", "Nom du profil = nom de la disposition."),
    rows("place.offers", "Disposition proposée au lancement d'une app", "App = nom de la disposition."),
    rows("place.sizes", "Tailles favorites", "Largeur × hauteur, une par ligne.", "1280 × 720\n1920 × 1080\n1080 × 1350"),
])

/// Rectangle en fractions de l'écran utile, origine en haut à gauche.
struct Zone: Codable, Equatable {
    var x = 0.0, y = 0.0, w = 1.0, h = 1.0
    /// La marge est entière au bord de l'écran, partagée entre deux voisines.
    func rect(in a: CGRect, gap: CGFloat = 0) -> CGRect {
        var r = CGRect(x: a.minX + a.width * x, y: a.minY + a.height * y, width: a.width * w, height: a.height * h)
        guard gap > 0 else { return r }
        let l = x < 0.001 ? gap : gap / 2, t = y < 0.001 ? gap : gap / 2, e = x + w > 0.999 ? gap : gap / 2, b = y + h > 0.999 ? gap : gap / 2
        r.origin.x += l; r.origin.y += t; r.size.width -= l + e; r.size.height -= t + b
        return r
    }
}
struct ZoneSet: Codable, Equatable, Identifiable { var id = UUID(); var name = "Zone"; var screen = ""; var zone = Zone() }

enum Zones {
    static let third = 1.0 / 3
    static let named: [(String, Zone)] = {
        var l: [(String, Zone)] = [("gauche", Zone(w: 0.5)), ("droite", Zone(x: 0.5, w: 0.5)), ("haut", Zone(h: 0.5)), ("bas", Zone(y: 0.5, h: 0.5)), ("plein", Zone()), ("centre", Zone(x: 0.15, y: 0.1, w: 0.7, h: 0.8)),
            ("tiers gauche", Zone(w: third)), ("tiers centre", Zone(x: third, w: third)), ("tiers droit", Zone(x: 2 * third, w: third)), ("deux tiers gauche", Zone(w: 2 * third)), ("deux tiers droite", Zone(x: third, w: 2 * third)),
            ("haut gauche", Zone(w: 0.5, h: 0.5)), ("haut droite", Zone(x: 0.5, w: 0.5, h: 0.5)), ("bas gauche", Zone(y: 0.5, w: 0.5, h: 0.5)), ("bas droite", Zone(x: 0.5, y: 0.5, w: 0.5, h: 0.5))]
        for i in 0..<6 { l.append(("\(i + 1)/6", Zone(x: Double(i % 3) * third, y: Double(i / 3) / 2, w: third, h: 0.5))) }
        for i in 0..<9 { l.append(("\(i + 1)/9", Zone(x: Double(i % 3) * third, y: Double(i / 3) * third, w: third, h: third))) }
        return l
    }()
    static func find(_ s: String) -> Zone? { let q = LauncherModel.fold(s); return (named + ZoneStore.shared.list.map { ($0.name, $0.zone) }).first { LauncherModel.fold($0.0) == q }?.1 }

    /// Grille la plus carrée possible ; la dernière ligne remplit la largeur.
    static func mosaic(_ n: Int, _ a: CGRect) -> [Zone] {
        guard n > 0 else { return [] }
        let cols = max(1, Int((sqrt(Double(n) * a.width / max(a.height, 1) / 1.4)).rounded())), c = min(cols, n), rows = (n + c - 1) / c
        return (0..<n).map { i in
            let r = i / c, inRow = r == rows - 1 ? n - r * c : c
            return Zone(x: Double(i % c) / Double(inRow), y: Double(r) / Double(rows), w: 1 / Double(inRow), h: 1 / Double(rows))
        }
    }
    static func cascade(_ n: Int, _ a: CGRect) -> [CGRect] {
        let s = CGSize(width: a.width * 0.62, height: a.height * 0.68), room = min(a.width - s.width, a.height - s.height), d = n > 1 ? min(34, room / CGFloat(n - 1)) : 0
        return (0..<n).map { CGRect(origin: CGPoint(x: a.minX + CGFloat($0) * d, y: a.minY + CGFloat($0) * d), size: s) }
    }
    /// Zone visée par le curseur au bord. `p` et `f` ont l'origine en haut à gauche.
    static func atEdge(_ p: CGPoint, _ f: CGRect) -> Zone? {
        let l = p.x <= f.minX + 2, r = p.x >= f.maxX - 3, t = p.y <= f.minY + 2, corner = min(140, f.height / 5)
        if l || r {
            let x = l ? 0 : 0.5
            if p.y < f.minY + corner { return Zone(x: x, w: 0.5, h: 0.5) }
            if p.y > f.maxY - corner { return Zone(x: x, y: 0.5, w: 0.5, h: 0.5) }
            return Zone(x: x, w: 0.5)
        }
        if t { return p.x < f.minX + f.width / 3 ? Zone(w: 2 * third) : p.x > f.maxX - f.width / 3 ? Zone(x: third, w: 2 * third) : Zone() }
        return nil
    }
    /// Voisine d'une fenêtre qui vient de passer de `old` à `new` : son nouveau cadre, si elles se touchaient.
    static func follow(_ old: CGRect, _ new: CGRect, _ other: CGRect, near: CGFloat = 14) -> CGRect? {
        let v = min(old.maxY, other.maxY) - max(old.minY, other.minY), h = min(old.maxX, other.maxX) - max(old.minX, other.minX)
        var r = other
        if v > min(old.height, other.height) * 0.4 {
            if abs(other.minX - old.maxX) < near, abs(new.maxX - old.maxX) > 1 { let d = new.maxX - old.maxX; r.origin.x += d; r.size.width -= d }
            else if abs(other.maxX - old.minX) < near, abs(new.minX - old.minX) > 1 { r.size.width += new.minX - old.minX }
        }
        if h > min(old.width, other.width) * 0.4 {
            if abs(other.minY - old.maxY) < near, abs(new.maxY - old.maxY) > 1 { let d = new.maxY - old.maxY; r.origin.y += d; r.size.height -= d }
            else if abs(other.maxY - old.minY) < near, abs(new.minY - old.minY) > 1 { r.size.height += new.minY - old.minY }
        }
        return r != other && r.width > 120 && r.height > 80 ? r : nil
    }
    /// Suite obtenue en répétant le même raccourci.
    static func next(_ a: Action, _ count: Int) -> Zone? {
        let w = [0.5, third, 2 * third][count % 3]
        switch a {
        case .left: return Zone(w: w)
        case .right: return Zone(x: 1 - w, w: w)
        case .top: return Zone(h: w)
        case .bottom: return Zone(y: 1 - w, h: w)
        default: return nil
        }
    }
    static func size(_ s: String) -> CGSize? {
        guard let m = s.firstMatch(of: /(\d{2,5})\s*[x×X*]\s*(\d{2,5})/), let w = Double(m.1), let h = Double(m.2) else { return nil }
        return CGSize(width: w, height: h)
    }
}
final class ZoneStore: Stored<ZoneSet> { static let shared = ZoneStore("zones", like: ZoneSet()) }

/// Placement d'une fenêtre, avec retour en arrière.
enum Placer {
    static var top: CGFloat { NSScreen.screens.first?.frame.maxY ?? 0 }
    static func flip(_ r: CGRect) -> CGRect { CGRect(x: r.minX, y: top - r.maxY, width: r.width, height: r.height) }
    static func screen(of r: CGRect) -> NSScreen? {
        let f = flip(r)
        return NSScreen.screens.max { a, b in let x = a.frame.intersection(f), y = b.frame.intersection(f); return x.width * x.height < y.width * y.height } ?? NSScreen.main
    }
    static func area(_ s: NSScreen) -> CGRect { flip(s.visibleFrame) }

    private static var past: [[(AXUIElement, CGRect)]] = []
    private static var last: (id: CGWindowID, action: Action, count: Int, frame: CGRect)?

    static func remember(_ l: [AXUIElement]) { past.append(l.compactMap { w in AppWindows.frame(w).map { (w, $0) } }); if past.count > 30 { past.removeFirst() } }
    static func undo() {
        guard let l = past.popLast() else { Toast.show("arrow.uturn.backward", "Aucun placement à annuler", seconds: 2); return }
        l.forEach { AppWindows.setFrame($0.0, $0.1) }
    }
    static func set(_ w: AXUIElement, _ r: CGRect, in a: CGRect? = nil, keep: Bool = true) {
        if keep { remember([w]) }
        AppWindows.setFrame(w, r)
        // Certaines fenêtres refusent d'être aussi petites : on les ramène contre le bord au lieu de les laisser dépasser.
        guard let a, let real = AppWindows.frame(w), real.maxX > a.maxX + 1 || real.maxY > a.maxY + 1 else { return }
        AppWindows.setFrame(w, CGRect(x: max(a.minX, min(real.minX, a.maxX - real.width)), y: max(a.minY, min(real.minY, a.maxY - real.height)), width: real.width, height: real.height))
    }
    static func front() -> (AXUIElement, CGRect, NSScreen)? {
        guard AXIsProcessTrusted() else { Toast.show("hand.raised", "Autorise l'accessibilité pour placer les fenêtres"); return nil }
        guard let w = AppWindows.frontWindow ?? AppMenus.app.flatMap({ AppWindows.list($0).first?.element }), let f = AppWindows.frame(w), let s = screen(of: f) else {
            Toast.show("macwindow", "Aucune fenêtre à placer", seconds: 2); return nil
        }
        return (w, f, s)
    }
    static func put(_ z: Zone, _ w: AXUIElement? = nil, on screen: NSScreen? = nil) {
        guard let w = w ?? front()?.0, let f = AppWindows.frame(w), let s = screen ?? self.screen(of: f) else { return }
        let a = area(s)
        set(w, z.rect(in: a, gap: optN("place.gap")), in: a)
    }
    /// Raccourcis d'origine : même touche répétée = moitié, tiers, deux tiers.
    static func act(_ a: Action, _ w: AXUIElement) -> Bool {
        guard opt("place.cycle"), Zones.next(a, 0) != nil, let f = AppWindows.frame(w) else { return false }
        let id = AppWindows.id(w), again = last.map { $0.id == id && $0.action == a && abs($0.frame.minX - f.minX) + abs($0.frame.minY - f.minY) < 6 } ?? false
        let n = again ? last!.count + 1 : 0
        guard let z = Zones.next(a, n) else { return false }
        put(z, w)
        last = (id, a, n, AppWindows.frame(w) ?? f)
        return true
    }
    static func grow(_ d: CGFloat, w: Bool = true, h: Bool = true) {
        guard let (e, f, s) = front() else { return }
        let a = area(s), dx = w ? d : 0, dy = h ? d : 0
        let r = CGRect(x: f.minX - dx, y: f.minY - dy, width: max(200, f.width + 2 * dx), height: max(140, f.height + 2 * dy)).intersection(a)
        set(e, r, in: a)
    }
    static func maximize(width: Bool) {
        guard let (e, f, s) = front() else { return }; let a = area(s).insetBy(dx: optN("place.gap"), dy: optN("place.gap"))
        set(e, width ? CGRect(x: a.minX, y: f.minY, width: a.width, height: f.height) : CGRect(x: f.minX, y: a.minY, width: f.width, height: a.height))
    }
    static func size(_ z: CGSize) { guard let (e, f, s) = front() else { return }; let a = area(s); set(e, CGRect(x: max(a.minX, f.midX - z.width / 2), y: max(a.minY, f.midY - z.height / 2), width: z.width, height: z.height), in: a) }
    /// Même place relative sur l'écran suivant.
    static func moved(_ f: CGRect, from a: CGRect, to b: CGRect) -> CGRect {
        CGRect(x: b.minX + (f.minX - a.minX) / a.width * b.width, y: b.minY + (f.minY - a.minY) / a.height * b.height, width: f.width / a.width * b.width, height: f.height / a.height * b.height)
    }
    static func nextScreen(_ w: AXUIElement? = nil, to target: NSScreen? = nil) {
        guard NSScreen.screens.count > 1 else { Toast.show("display.2", "Un seul écran branché", seconds: 2); return }
        guard let e = w ?? front()?.0, let f = AppWindows.frame(e), let s = screen(of: f), let i = NSScreen.screens.firstIndex(of: s) else { return }
        let n = target ?? NSScreen.screens[(i + 1) % NSScreen.screens.count]
        set(e, moved(f, from: area(s), to: area(n)), in: area(n))
    }

    /// Fenêtres visibles, non réduites, de l'écran du curseur.
    static func visible(only app: NSRunningApplication? = nil, everywhere: Bool = false) -> [AXUIElement] {
        guard AXIsProcessTrusted() else { Toast.show("hand.raised", "Autorise l'accessibilité pour placer les fenêtres"); return [] }
        let mouse = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) }, on = Set(SwitcherModel.windows().map(\.id))
        let apps = app.map { [$0] } ?? NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular && !$0.isHidden && $0.bundleIdentifier != Bundle.main.bundleIdentifier }
        return apps.flatMap(AppWindows.list).filter { w in !w.minimized && on.contains(AppWindows.id(w.element)) && (everywhere || AppWindows.frame(w.element).flatMap(screen) == mouse) }.map(\.element)
    }
    static func mosaic(only app: NSRunningApplication? = nil) {
        let l = visible(only: app)
        guard let s = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) }), !l.isEmpty else { return }
        remember(l)
        let a = area(s)
        zip(l, Zones.mosaic(l.count, a)).forEach { set($0, $1.rect(in: a, gap: optN("place.gap")), in: a, keep: false) }
    }
    static func cascade() {
        let l = visible()
        guard let s = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) }), !l.isEmpty else { return }
        remember(l)
        zip(l.reversed(), Zones.cascade(l.count, area(s))).forEach { AppWindows.setFrame($0, $1); AXUIElementPerformAction($0, kAXRaiseAction as CFString) }
    }
    /// Les deux fenêtres les plus récentes de deux apps différentes.
    static func lastTwo() -> [AXUIElement] {
        var out: [AXUIElement] = [], pids = Set<pid_t>()
        for i in SwitcherModel.windows() where !pids.contains(i.pid) && i.pid != ProcessInfo.processInfo.processIdentifier {
            guard let r = NSRunningApplication(processIdentifier: i.pid), let w = AppWindows.list(r).first(where: { AppWindows.id($0.element) == i.id }) else { continue }
            out.append(w.element); pids.insert(i.pid)
            if out.count == 2 { break }
        }
        return out
    }
    static func side() {
        let l = lastTwo(); guard l.count == 2 else { Toast.show("rectangle.split.2x1", "Il faut deux apps ouvertes", seconds: 2); return }; remember(l); let g = optN("place.gap")
        if let f = AppWindows.frame(l[0]), let s = screen(of: f) {
            let a = area(s); set(l[0], Zone(w: 0.5).rect(in: a, gap: g), in: a, keep: false); set(l[1], Zone(x: 0.5, w: 0.5).rect(in: a, gap: g), in: a, keep: false)
            AXUIElementPerformAction(l[1], kAXRaiseAction as CFString); AXUIElementPerformAction(l[0], kAXRaiseAction as CFString)
        }
    }
    static func swap() { let l = lastTwo(); guard l.count == 2, let a = AppWindows.frame(l[0]), let b = AppWindows.frame(l[1]) else { return }; remember(l); AppWindows.setFrame(l[0], b); AppWindows.setFrame(l[1], a) }
    static func rescue() {
        guard AXIsProcessTrusted() else { return }
        var n = 0
        for r in NSWorkspace.shared.runningApplications where r.activationPolicy == .regular {
            for w in AppWindows.list(r) where !w.minimized {
                guard let f = AppWindows.frame(w.element), !NSScreen.screens.contains(where: { let i = $0.visibleFrame.intersection(flip(f)); return i.width > 80 && i.height > 40 }), let s = NSScreen.main else { continue }
                let a = area(s); n += 1
                set(w.element, CGRect(x: a.minX + 40, y: a.minY + 40, width: min(f.width, a.width - 80), height: min(f.height, a.height - 80)))
            }
        }
        Toast.show("macwindow.badge.plus", n == 0 ? "Aucune fenêtre perdue" : "\(n) fenêtre\(n > 1 ? "s" : "") ramenée\(n > 1 ? "s" : "")", seconds: 2)
    }
    static func minimizeOthers() {
        guard let f = front() else { return }; let id = AppWindows.id(f.0)
        visible(everywhere: true).filter { AppWindows.id($0) != id }.forEach { AXUIElementSetAttributeValue($0, kAXMinimizedAttribute as CFString, kCFBooleanTrue) }
    }

    /// macOS réserve l'enroulement aux apps elles-mêmes : on réduit la fenêtre à sa hauteur minimale, et on la rétablit.
    private static var rolled: [CGWindowID: CGFloat] = [:]
    static func roll() {
        guard let (w, f, _) = front() else { return }
        let id = AppWindows.id(w)
        if let h = rolled.removeValue(forKey: id) {
            AppWindows.setFrame(w, CGRect(x: f.minX, y: f.minY, width: f.width, height: h))
        } else {
            rolled[id] = f.height; AppWindows.setFrame(w, CGRect(x: f.minX, y: f.minY, width: f.width, height: 40))
        }
    }

    // MARK: Règles

    static func start() {
        Hooks.onLaunch.append(launched)
        Hooks.onProfile.append { n in layout(optPairs("place.profiles"), n) }
        var known = Set(NSScreen.screens.map(\.localizedName))
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { _ in
            let now = Set(NSScreen.screens.map(\.localizedName))
            for n in now.subtracting(known) { DispatchQueue.main.asyncAfter(deadline: .now() + 2) { layout(optPairs("place.screens"), n) } }
            known = now
        }
        DragPlace.shared.update()
    }
    private static func layout(_ rules: [(String, String)], _ key: String) {
        guard let r = rules.first(where: { LauncherModel.fold($0.0) == LauncherModel.fold(key) }), let l = Layouts.shared.list.first(where: { LauncherModel.fold($0.name) == LauncherModel.fold(r.1) }) else { return }
        Layouts.shared.apply(l)
    }
    private static func launched(_ a: NSRunningApplication) {
        guard let name = a.localizedName, AXIsProcessTrusted() else { return }
        let q = LauncherModel.fold(name)
        func rule(_ id: String) -> String? { optPairs(id).first { LauncherModel.fold($0.0) == q }?.1 }
        if let z = rule("place.apps").flatMap(Zones.find) { whenReady(a) { put(z, $0) } }
        if let other = rule("place.pairs"), let path = Deed.app(other) {
            DockModel.shared.open(path)
            whenReady(a) { w in
                put(Zone(w: 0.5), w)
                if let o = NSWorkspace.shared.runningApplications.first(where: { $0.bundleURL?.path == path }) { whenReady(o) { put(Zone(x: 0.5, w: 0.5), $0) } }
            }
        }
        if let n = rule("place.offers"), let l = Layouts.shared.list.first(where: { LauncherModel.fold($0.name) == LauncherModel.fold(n) }) {
            Toast.show("macwindow.on.rectangle", "Disposition « \(l.name) » ?", seconds: 10, button: "Appliquer") { Layouts.shared.apply(l) }
        }
    }
    /// Attend la première fenêtre, dix secondes au plus.
    private static func whenReady(_ a: NSRunningApplication, _ tries: Int = 20, _ then: @escaping (AXUIElement) -> Void) {
        if let w = AppWindows.list(a).first(where: { !$0.minimized }) { then(w.element); return }
        guard tries > 0, !a.isTerminated else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { whenReady(a, tries - 1, then) }
    }
}

// MARK: - Souris : bords, zones, déplacer depuis n'importe où, bouton vert

/// Rien n'est installé tant qu'aucune option de ce groupe n'est active.
final class DragPlace {
    static let shared = DragPlace()
    private var monitors: [Any] = []
    private var tap: CFMachPort?, source: CFRunLoopSource?
    private var window: AXUIElement?, start = CGRect.zero, moving = false, checked = Date.distantPast, drags = 0
    private var target: (Zone, NSScreen)?
    private var ghost: NSPanel?, board: NSPanel?
    private var grab: (w: AXUIElement, frame: CGRect, at: CGPoint, size: Bool, corner: (Bool, Bool))?
    private var hover: DispatchWorkItem?

    func update() {
        monitors.forEach(NSEvent.removeMonitor); monitors = []
        if let t = tap { CGEvent.tapEnable(tap: t, enable: false) }
        if let s = source { CFRunLoopRemoveSource(CFRunLoopGetMain(), s, .commonModes) }
        tap = nil; source = nil
        if opt("place.edges") || opt("place.linked") { if let m = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .leftMouseDragged, .leftMouseUp], handler: { [weak self] in self?.drag($0) }) { monitors.append(m) } }
        if opt("place.green") { if let m = NSEvent.addGlobalMonitorForEvents(matching: .mouseMoved, handler: { [weak self] _ in self?.green() }) { monitors.append(m) } }
        if optI("place.grab") > 0, AXIsProcessTrusted() { install() }
    }

    private func drag(_ e: NSEvent) {
        switch e.type {
        case .leftMouseDown: window = nil; moving = false; drags = 0; target = nil
        case .leftMouseDragged:
            drags += 1
            if drags == 1 { window = AppWindows.frontWindow; start = window.flatMap(AppWindows.frame) ?? .zero; return }
            guard let w = window, drags > 3 else { return }
            if !moving {
                guard Date().timeIntervalSince(checked) > 0.08 else { return }
                checked = Date()
                guard let f = AppWindows.frame(w), f.origin != start.origin, abs(f.width - start.width) < 2, abs(f.height - start.height) < 2 else { return }
                moving = true
            }
            if opt("place.edges") { aim(shift: e.modifierFlags.contains(.shift)) }
        case .leftMouseUp:
            let w = window, t = target, was = start
            window = nil; target = nil; show(nil); board?.orderOut(nil); board = nil
            guard let w else { return }
            if let t { DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { Placer.put(t.0, w, on: t.1) } }
            else if opt("place.linked"), !moving, drags > 3 { linked(w, was) }
        default: break
        }
    }
    private func aim(shift: Bool) {
        let m = NSEvent.mouseLocation
        guard let s = NSScreen.screens.first(where: { $0.frame.insetBy(dx: -2, dy: -2).contains(m) }) else { return }
        let p = CGPoint(x: m.x, y: Placer.top - m.y), a = Placer.area(s)
        let mine = ZoneStore.shared.list.filter { $0.screen.isEmpty || $0.screen == s.localizedName }
        if shift, !mine.isEmpty {
            if board == nil { board = Self.panel(s.frame, ZoneBoard(zones: mine, area: a, screen: Placer.flip(s.frame))); board?.orderFrontRegardless() }
            target = mine.first { $0.zone.rect(in: a).contains(p) }.map { ($0.zone, s) }
        } else { board?.orderOut(nil); board = nil; target = Zones.atEdge(p, Placer.flip(s.frame)).map { ($0, s) } }
        show(opt("place.preview") ? target.map { Placer.flip($0.0.rect(in: Placer.area($0.1), gap: optN("place.gap"))) } : nil)
    }
    private func show(_ r: CGRect?) {
        guard let r else { ghost?.orderOut(nil); return }
        if ghost == nil { ghost = Self.panel(r, RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.accentColor.opacity(0.28)).strokeBorder(Color.accentColor, lineWidth: 3)) }
        if ghost?.frame != r { ghost?.setFrame(r, display: true, animate: false) }
        ghost?.orderFrontRegardless()
    }
    static func panel<V: View>(_ r: CGRect, _ v: V) -> NSPanel {
        let p = NSPanel(contentRect: r, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.isOpaque = false; p.backgroundColor = .clear; p.ignoresMouseEvents = true; p.isReleasedWhenClosed = false; p.hasShadow = false
        p.level = .popUpMenu; p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        let h = NSHostingView(rootView: v); h.sizingOptions = []; p.contentView = h; p.setFrame(r, display: false)
        return p
    }
    private func linked(_ w: AXUIElement, _ old: CGRect) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
            guard let new = AppWindows.frame(w), new.size != old.size else { return }
            let id = AppWindows.id(w)
            Placer.visible().filter { AppWindows.id($0) != id }.forEach { o in if let f = AppWindows.frame(o), let r = Zones.follow(old, new, f) { AppWindows.setFrame(o, r) } }
        }
    }

    // MARK: Touches + souris. Le clic ne doit pas atteindre l'app : il faut l'intercepter.

    private func install() {
        let mask = [CGEventType.leftMouseDown, .leftMouseDragged, .leftMouseUp, .rightMouseDown, .rightMouseDragged, .rightMouseUp].reduce(CGEventMask(0)) { $0 | 1 << $1.rawValue }
        tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap, eventsOfInterest: mask,
            callback: { _, type, e, _ in DragPlace.shared.grabbed(type, e) ? nil : Unmanaged.passUnretained(e) }, userInfo: nil)
        guard let tap else { return }
        source = CFMachPortCreateRunLoopSource(nil, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
    }
    /// Vrai si l'événement est pour nous.
    private func grabbed(_ t: CGEventType, _ e: CGEvent) -> Bool {
        if t == .tapDisabledByTimeout || t == .tapDisabledByUserInput { if let tap { CGEvent.tapEnable(tap: tap, enable: true) }; return false }
        let p = e.location
        switch t {
        case .leftMouseDown, .rightMouseDown:
            let want: CGEventFlags = [[], [.maskControl, .maskAlternate], [.maskControl, .maskCommand], [.maskAlternate, .maskCommand]][optI("place.grab")]
            guard e.flags.intersection([.maskControl, .maskAlternate, .maskCommand, .maskShift]) == want, let w = Self.window(at: p), let f = AppWindows.frame(w) else { return false }
            Placer.remember([w])
            grab = (w, f, p, t == .rightMouseDown, (p.x > f.midX, p.y > f.midY))
            checked = .distantPast
            return true
        case .leftMouseDragged, .rightMouseDragged:
            guard let g = grab else { return false }
            guard Date().timeIntervalSince(checked) > 1 / 60 else { return true }
            checked = Date()
            let dx = p.x - g.at.x, dy = p.y - g.at.y
            if g.size {
                let w = max(200, g.frame.width + (g.corner.0 ? dx : -dx)), h = max(120, g.frame.height + (g.corner.1 ? dy : -dy))
                AppWindows.setFrame(g.w, CGRect(x: g.corner.0 ? g.frame.minX : g.frame.maxX - w, y: g.corner.1 ? g.frame.minY : g.frame.maxY - h, width: w, height: h))
            } else { AppWindows.setFrame(g.w, g.frame.offsetBy(dx: dx, dy: dy)) }
            return true
        case .leftMouseUp, .rightMouseUp: guard grab != nil else { return false }; grab = nil; return true
        default: return false
        }
    }
    static func window(at p: CGPoint) -> AXUIElement? {
        guard let i = SwitcherModel.windows().first(where: { ($0.frame ?? .zero).contains(p) }), let r = NSRunningApplication(processIdentifier: i.pid), r.bundleIdentifier != Bundle.main.bundleIdentifier else { return nil }
        return AppWindows.list(r).first { AppWindows.id($0.element) == i.id }?.element
    }

    private func green() {
        hover?.cancel()
        let w = DispatchWorkItem {
            let m = NSEvent.mouseLocation, p = CGPoint(x: m.x, y: Placer.top - m.y)
            DispatchQueue.global(qos: .userInitiated).async {
                guard let win = AppWindows.frontWindow, let f = AppWindows.frame(win), CGRect(x: f.minX, y: f.minY, width: 90, height: 44).contains(p) else { return }
                var v: CFTypeRef?
                guard AXUIElementCopyAttributeValue(win, kAXZoomButtonAttribute as CFString, &v) == .success, let v, let b = AppWindows.frame(v as! AXUIElement), b.insetBy(dx: -3, dy: -3).contains(p) else { return }
                DispatchQueue.main.async { Palette.show(win, at: CGPoint(x: b.minX, y: Placer.top - b.maxY - 6)) }
            }
        }
        hover = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: w)
    }
}

/// Petites vignettes : un clic place la fenêtre.
enum Palette {
    private static var panel: GlassPanel?, monitor: Any?
    static func show(_ w: AXUIElement, at p: CGPoint) {
        close()
        let names = ["gauche", "droite", "haut", "bas", "tiers gauche", "tiers centre", "tiers droit", "plein", "haut gauche", "haut droite", "bas gauche", "bas droite", "deux tiers gauche", "deux tiers droite", "centre"]
        let all = names.compactMap { n in Zones.find(n).map { (n, $0) } } + ZoneStore.shared.list.map { ($0.name, $0.zone) }
        let rows = (all.count + 3) / 4, size = CGSize(width: 262, height: CGFloat(rows) * 46 + 32)
        let g = GlassPanel(NSRect(x: p.x, y: p.y - size.height, width: size.width, height: size.height), level: .popUpMenu, root: LazyVGrid(columns: Array(repeating: GridItem(.fixed(50), spacing: 8), count: 4), spacing: 8) {
            ForEach(all, id: \.0) { n, z in Button { close(); Placer.put(z, w) } label: { ZoneIcon(zones: [z]).frame(width: 50, height: 36) }.buttonStyle(PressStyle()).help(n).accessibilityLabel(n) }
        }.padding(14).bulleGlass(RoundedRectangle(cornerRadius: 18, style: .continuous), tint: Look.panel))
        panel = g
        g.orderFrontRegardless()
        monitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .mouseMoved]) { e in
            if e.type == .leftMouseDown || !(panel?.frame.insetBy(dx: -40, dy: -40).contains(NSEvent.mouseLocation) ?? false) { close() }
        }
    }
    static func close() { panel?.orderOut(nil); panel = nil; if let m = monitor { NSEvent.removeMonitor(m) }; monitor = nil }
}

struct ZoneIcon: View {
    var zones: [Zone]
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 5).strokeBorder(Look.ink.opacity(0.4), lineWidth: 1)
                ForEach(Array(zones.enumerated()), id: \.offset) { _, z in
                    let r = z.rect(in: CGRect(origin: .zero, size: g.size).insetBy(dx: 2, dy: 2))
                    RoundedRectangle(cornerRadius: 3).fill(Color.accentColor.opacity(0.75)).overlay { RoundedRectangle(cornerRadius: 3).strokeBorder(.white.opacity(0.4), lineWidth: 0.5) }.frame(
                        width: max(1, r.width), height: max(1, r.height)
                    ).offset(x: r.minX, y: r.minY)
                }
            }
        }
    }
}
private struct ZoneBoard: View {
    var zones: [ZoneSet], area: CGRect, screen: CGRect
    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.clear
            ForEach(zones) { z in
                let r = z.zone.rect(in: area, gap: 6)
                RoundedRectangle(cornerRadius: 12).fill(.black.opacity(0.18)).strokeBorder(Color.accentColor.opacity(0.7), lineWidth: 2).overlay {
                    Text(z.name).font(.title2.bold()).foregroundStyle(.white).shadow(radius: 4)
                }.frame(width: r.width, height: r.height).offset(x: r.minX - screen.minX, y: r.minY - screen.minY)
            }
        }
    }
}

/// Dessiner une zone à la souris, sur tout l'écran. Aimantée à une grille de 24 × 16.
enum ZoneDraw {
    private static var panel: GlassPanel?
    static func start() {
        guard let s = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) }) else { return }
        let p = GlassPanel(s.visibleFrame, level: .popUpMenu, key: true, root: DrawView(size: s.visibleFrame.size) { z in
            panel?.orderOut(nil); panel = nil
            guard let z, let n = Ask.text("Nom de la zone", "Pour l'écran « \(s.localizedName) ».", "Zone \(ZoneStore.shared.list.count + 1)") else { return }
            ZoneStore.shared.list.append(ZoneSet(name: n, screen: s.localizedName, zone: z))
        })
        p.onEscape = { panel?.orderOut(nil); panel = nil }
        panel = p
        p.makeKeyAndOrderFront(nil)
    }
    static func snap(_ a: CGPoint, _ b: CGPoint, _ s: CGSize) -> Zone? {
        func r(_ v: CGFloat, _ t: CGFloat, _ n: Double) -> Double { min(max((Double(v / t) * n).rounded() / n, 0), 1) }
        let x0 = r(min(a.x, b.x), s.width, 24), x1 = r(max(a.x, b.x), s.width, 24), y0 = r(min(a.y, b.y), s.height, 16), y1 = r(max(a.y, b.y), s.height, 16)
        return x1 - x0 < 0.1 || y1 - y0 < 0.1 ? nil : Zone(x: x0, y: y0, w: x1 - x0, h: y1 - y0)
    }
    private struct DrawView: View {
        var size: CGSize, done: (Zone?) -> Void
        @StateObject private var z = Box<Zone?>(nil)
        var body: some View {
            ZStack(alignment: .topLeading) {
                Color.black.opacity(0.35)
                Text("Dessine une zone à la souris. Échap pour annuler.").font(.title2.bold()).foregroundStyle(.white).frame(maxWidth: .infinity).padding(.top, 40)
                if let r = z.v?.rect(in: CGRect(origin: .zero, size: size)) {
                    RoundedRectangle(cornerRadius: 12).fill(Color.accentColor.opacity(0.35)).strokeBorder(Color.accentColor, lineWidth: 3).frame(width: r.width, height: r.height).offset(
                        x: r.minX, y: r.minY)
                }
            }
            .contentShape(.rect)
            .gesture(DragGesture(minimumDistance: 4).onChanged { z.v = ZoneDraw.snap($0.startLocation, $0.location, size) }.onEnded { done(ZoneDraw.snap($0.startLocation, $0.location, size)) })
        }
    }
}

// MARK: - Dispositions : aperçu, mise à jour, partage

extension Layouts {
    func update(_ l: WindowLayout) { let n = Self.places(); guard !n.isEmpty, let i = list.firstIndex(where: { $0.id == l.id }) else { return }; list[i].places = n; Toast.show("checkmark", "« \(l.name) » mise à jour", seconds: 2) }
    func share(_ l: WindowLayout) { if let u = AskMore.save("\(l.name).bulledisposition") { try? JSONEncoder().encode(l).write(to: u) } }
    func open() {
        guard let u = AskMore.files("Choisis une disposition de Bulle", many: false).first else { return }
        guard let d = try? Data(contentsOf: u), var l = try? JSONDecoder().decode(WindowLayout.self, from: d) else { Toast.show("xmark.octagon", "Ce fichier n'est pas une disposition de Bulle"); return }
        l.id = UUID(); list.append(l)
    }
}
struct LayoutsSection: View {
    @ObservedObject private var l = Layouts.shared
    @ObservedObject private var z = ZoneStore.shared
    var body: some View {
        Section("Dispositions enregistrées") {
            ForEach(l.list) { x in HStack {
                LayoutIcon(places: x.places).frame(width: 64, height: 42)
                VStack(alignment: .leading) { Text(x.name); Text("\(x.places.count) fenêtre\(x.places.count > 1 ? "s" : "")").font(.caption).foregroundStyle(.secondary) }
                Spacer()
                Button("Appliquer") { l.apply(x) }
                    Button {
                        let m = Pop(); m.add("Mettre à jour avec les fenêtres actuelles") { l.update(x) }
                        m.add("Créer un raccourci clavier…") { CustomKeys.shared.add(x.name, "disposition:" + x.name) }; m.add("Partager…") { l.share(x) }; m.line()
                        m.add("Supprimer") { l.list.removeAll { $0.id == x.id } }; m.popUp()
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }.buttonStyle(.plain).accessibilityLabel("Autres actions")
            } }
            HStack { Button("Enregistrer les fenêtres actuelles…") { l.capture() }; Button("Ouvrir un fichier…") { l.open() } }
        }
        Section("Zones personnalisées") {
            ForEach($z.list) { $x in
                HStack {
                    ZoneIcon(zones: [x.zone]).frame(width: 48, height: 32); TextField("", text: $x.name).labelsHidden(); Text(x.screen).font(.caption).foregroundStyle(.secondary)
                    Button("Essayer") { Placer.put(x.zone) }
                    Button {
                        z.list.removeAll { $0.id == x.id }
                    } label: {
                        Image(systemName: "minus.circle")
                    }.buttonStyle(.plain).accessibilityLabel("Retirer")
                }
            }
            Button("Dessiner une zone…") { ZoneDraw.start() }
        }
    }
}
/// Plan des fenêtres d'une disposition.
struct LayoutIcon: View {
    var places: [WindowLayout.Place]
    var body: some View {
        Canvas { c, s in
            let all = places.map(\.frame).reduce(CGRect.null) { $0.union($1) }
            guard all.width > 0, all.height > 0 else { return }
            let k = min(s.width / all.width, s.height / all.height)
            for (i, p) in places.enumerated() {
                let r = CGRect(x: (p.frame.minX - all.minX) * k, y: (p.frame.minY - all.minY) * k, width: p.frame.width * k, height: p.frame.height * k).insetBy(dx: 0.7, dy: 0.7), path = Path(roundedRect: r, cornerRadius: 2.5)
                c.fill(path, with: .color(Color(hue: Double(i) * 0.17.truncatingRemainder(dividingBy: 1), saturation: 0.55, brightness: 0.85).opacity(0.8)))
                c.stroke(path, with: .color(.primary.opacity(0.5)), lineWidth: 0.6)
            }
        }.accessibilityHidden(true)
    }
}

var placeCommands: [Command] {
    var l = [
        cmd("Annuler le dernier placement", "arrow.uturn.backward", "fenetre position") { Placer.undo() },
        cmd("Fenêtre sur l'écran suivant", "display.2", "moniteur envoyer") { Placer.nextScreen() },
        cmd("Agrandir en hauteur", "arrow.up.and.down", "fenetre") { Placer.maximize(width: false) },
        cmd("Agrandir en largeur", "arrow.left.and.right", "fenetre") { Placer.maximize(width: true) },
        cmd("Agrandir un peu la fenêtre", "plus.rectangle", "") { Placer.grow(optN("place.step") / 2) },
        cmd("Réduire un peu la fenêtre", "minus.rectangle", "") { Placer.grow(-optN("place.step") / 2) },
        cmd("Taille exacte de la fenêtre…", "ruler", "dimension pixels") { if let s = Ask.text("Largeur × hauteur", "Par exemple 1280 × 720.", "1280 × 720").flatMap(Zones.size) { Placer.size(s) } },
        cmd("Fenêtres en mosaïque", "square.grid.2x2", "ranger tuiles") { Placer.mosaic() },
        cmd("Fenêtres en cascade", "square.stack.3d.down.right", "ranger") { Placer.cascade() },
        cmd("Mosaïque de l'app active", "square.grid.2x2.fill", "ranger fenetres") { Placer.mosaic(only: AppMenus.app) },
        cmd("Deux dernières apps côte à côte", "rectangle.split.2x1", "fenetres moitie") { Placer.side() },
        cmd("Échanger les deux dernières fenêtres", "arrow.left.arrow.right.square", "place") { Placer.swap() },
        cmd("Réduire toutes les autres fenêtres", "rectangle.dashed", "minimiser") { Placer.minimizeOthers() },
        cmd("Fermer toutes les fenêtres de l'app", "xmark.rectangle", "") {
            if let a = AppMenus.app {
                let l = AppWindows.list(a)
                if l.count < 2 || AskMore.confirm("Fermer \(l.count) fenêtres de \(a.localizedName ?? "l'app") ?", "Les documents non enregistrés poseront leur question.", ok: "Fermer") {
                    l.forEach(AppWindows.close)
                }
            }
        },
        cmd("Retrouver les fenêtres hors écran", "macwindow.badge.plus", "perdue sortie") { Placer.rescue() },
        cmd("Enrouler ou dérouler la fenêtre", "rectangle.topthird.inset.filled", "barre titre") { Placer.roll() },
        cmd("Dessiner une zone de fenêtre…", "rectangle.dashed.badge.record", "zone personnalisee") { ZoneDraw.start() },
        cmd("Palette de placement", "rectangle.3.group", "fenetre zones") { if let f = Placer.front() { Palette.show(f.0, at: NSEvent.mouseLocation) } },
    ]
    l += (Zones.named.map { ($0.0, $0.1) } + ZoneStore.shared.list.map { ($0.name, $0.zone) }).filter { !["gauche", "droite", "haut", "bas", "plein", "centre"].contains($0.0) }.map { n, z in
        cmd("Placer : \(n)", "rectangle.inset.filled", "fenetre tiers sixieme neuvieme") { Placer.put(z) }
    }
    l += optL("place.sizes").compactMap { s in Zones.size(s).map { z in cmd("Fenêtre \(Int(z.width)) × \(Int(z.height))", "ruler", "taille video capture") { Placer.size(z) } } }
    return l
}
