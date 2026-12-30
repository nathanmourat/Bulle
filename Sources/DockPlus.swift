import AppKit
import SwiftUI

private let again: () -> Void = { DockModel.refreshAll() }
let dockOptions = OptGroup(name: "Dock : gestes et contenu", symbol: "dock.rectangle", list: [
    pick("dock.active", "Clic sur l'app déjà devant", "", ["Masquer l'app", "Réduire ses fenêtres", "Fenêtre suivante", "Ne rien faire"]),
    pick("dock.double", "Double-clic", "Autre chose que « Rien » retarde un peu le clic simple.", DockAct.names, 0),
    pick("dock.middle", "Clic du milieu", "", DockAct.names, 1),
    pick("dock.long", "Appui long", "", DockAct.names, 5),
    pick("dock.swipe", "Balayage à deux doigts sur une icône", "", ["Fenêtre suivante ou précédente", "Vers le haut : quitter, vers le bas : masquer"]),
    tog("dock.wheelProfile", "Molette sur la barre vide : changer de profil"),
    tog("dock.numbers", "Chiffres sur les icônes tant que ⌃⌥ est enfoncé", "", true),
    tog("dock.locked", "Verrouiller le dock", "Rien ne se déplace, ne s'ajoute ni ne se retire en glissant."),
    pick("dock.sort", "Ordre des apps", "« Selon l'usage » classe les apps gardées une fois par jour.", ["À la main", "Selon l'usage"], then: { DockSort.daily(force: true) }),
    tog("dock.section", "Séparer les apps ouvertes mais non gardées", then: again),
    num("dock.openMax", "Apps ouvertes non gardées, au plus", "0 : sans limite. Les autres vont dans un bouton « Plus ».", 0, 0...20, 1, "", then: again),
    num("dock.visibleMax", "Icônes visibles à la fois", "0 : toutes. Sinon, la molette sur la barre fait défiler le dock.", 0, 0...40, 1, "", then: again),
    field("dock.second", "Deuxième rangée", "Nom d'un profil affiché dans une rangée au-dessus.", "", "Nom du profil", then: { Prefs.shared.rebuild() }),
    pick("dock.screens", "Écrans", "", ["Tous", "Principal seulement", "Celui du curseur"], then: { Prefs.shared.rebuild() }),
    num("dock.reveal", "Délai avant l'apparition", "", 0, 0...1.5, 0.05, "s"),
    num("dock.linger", "Délai avant la disparition", "", 0.5, 0...5, 0.1, "s"),
    tog("dock.center", "Réveil seulement au centre du bord"),
    tog("dock.noFull", "Pas de réveil au-dessus d'un plein écran", "Utile pendant un jeu ou une vidéo."),
    tog("dock.dragShow", "Rester visible pendant qu'on glisse un fichier", "", true),
    num("dock.dx", "Dock flottant : décalage le long du bord", "", 0, -800...800, 5, "pt", then: { Prefs.shared.rebuild() }),
    num("dock.dy", "Dock flottant : distance du bord", "", 0, 0...600, 5, "pt", then: { Prefs.shared.rebuild() }),
    tog("dock.attention", "Rebond quand une pastille augmente", "macOS ne dit pas aux autres apps qui demande l'attention : Bulle se fie aux pastilles."),
    tog("dock.slow", "Indicateur pendant un lancement long", "", true),
    field("drawer.key", "Raccourci du tiroir", "Vide : aucun. Le tiroir sort du bord de l'écran, Échap le replie.", "", "⌃⌥B", then: { Drawer.shared.register() }),
    pick("drawer.what", "Le tiroir s'ouvre sur", "", ["Le brouillon", "Le mini-terminal", "Le dernier utilisé"], 2),
    pick("drawer.edge", "Bord du tiroir", "", ["En haut", "À gauche", "À droite"]),
    num("drawer.size", "Taille du tiroir", "Part de l'écran.", 40, 20...80, 5, "%"),
])

/// Actions au choix sur une icône.
enum DockAct {
    static let names = ["Rien", "Nouvelle fenêtre", "Masquer", "Quitter", "Afficher dans le Finder", "Liste des fenêtres", "Masquer les autres apps", "Rouvrir son dernier document"]
    static func run(_ i: Int, _ a: DockApp, _ m: DockModel) {
        let apps = m.instances(a)
        switch i {
        case 1: if a.kind == .app { NewWindow.open(a, m) }
        case 2: apps.forEach { $0.hide() }
        case 3: apps.forEach { $0.terminate() }
        case 4: if a.path.hasPrefix("/") { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: a.path)]) }
        case 5: windows(a, m)
        case 6: m.open(a.path); let ids = Set(apps.map(\.processIdentifier)); NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular && !ids.contains($0.processIdentifier) }.forEach { $0.hide() }
        case 7: RecentDocs.last(a)
        default: break
        }
    }
    private static func windows(_ a: DockApp, _ m: DockModel) {
        let l = m.instances(a).flatMap(AppWindows.list), menu = Pop()
        for w in l { menu.add(w.title.isEmpty ? a.name : String(w.title.prefix(60)), w.main) { AppWindows.show(w) } }
        if l.isEmpty { menu.add(AXIsProcessTrusted() ? "Aucune fenêtre ouverte" : "Autorise Bulle dans Accessibilité", enabled: false) {} }
        menu.popUp()
    }
}

/// Touches tenues : chiffres sur les icônes, loupe à la demande.
final class DockKeys: ObservableObject {
    static let shared = DockKeys()
    @Published private(set) var numbers = false
    @Published private(set) var lens = false
    func update(_ f: NSEvent.ModifierFlags) {
        let k = f.intersection([.control, .option, .shift, .command]), n = opt("dock.numbers") && Prefs.shared.numberKeys != .off && k == (Prefs.shared.numberKeys == .option ? [.option] : [.control, .option])
        if n != numbers { withAnimation(Motion.ease(0.12)) { numbers = n } }
        if k.contains(.option) != lens { withAnimation(Motion.spring(0.2)) { lens = k.contains(.option) } }
    }
}

/// Usage des apps : combien de fois au premier plan, et quand. Reste sur le Mac.
final class AppUse {
    static let shared = AppUse()
    private var count = UserDefaults.standard.dictionary(forKey: "usageApps") as? [String: Double] ?? [:]
    private var last = UserDefaults.standard.dictionary(forKey: "usageDates") as? [String: Double] ?? [:]
    let since: Double = { let d = UserDefaults.standard, v = d.double(forKey: "usageDepuis"); if v == 0 { d.set(Date().timeIntervalSince1970, forKey: "usageDepuis"); return Date().timeIntervalSince1970 }; return v }()
    func used(_ id: String) { count[id, default: 0] += 1; last[id] = Date().timeIntervalSince1970; changed = true }
    private var changed = false
    /// Une fois par minute. Les vieilles habitudes s'effacent peu à peu.
    func save() {
        guard changed else { return }
        changed = false
        if (count.values.max() ?? 0) > 5000 { count = count.mapValues { $0 / 2 } }
        UserDefaults.standard.set(count, forKey: "usageApps"); UserDefaults.standard.set(last, forKey: "usageDates")
    }
    func score(_ id: String) -> Double { count[id] ?? 0 }
    func idle(_ id: String, days: Double = 30) -> Bool { let n = Date().timeIntervalSince1970; return n - since > days * 86400 && n - (last[id] ?? 0) > days * 86400 }
}

enum DockSort {
    /// Chaque portion entre deux séparateurs est triée à part.
    static func sorted(_ tokens: [String], by before: (String, String) -> Bool) -> [String] {
        var out: [String] = [], run: [String] = []
        func flush() { out += run.enumerated().sorted { before($0.element, $1.element) || !before($1.element, $0.element) && $0.offset < $1.offset }.map(\.element); run = [] }
        for t in tokens { if t.hasPrefix("sep:") { flush(); out.append(t) } else { run.append(t) } }
        flush()
        return out
    }
    static func byName() { DockModel.shared.arrange { t, name, _ in sorted(t) { name($0).localizedStandardCompare(name($1)) == .orderedAscending } } }
    static func byUse() { DockModel.shared.arrange { t, _, id in sorted(t) { AppUse.shared.score(id($0)) > AppUse.shared.score(id($1)) } } }
    static func daily(force: Bool = false) {
        guard optI("dock.sort") == 1, force || UserDefaults.standard.string(forKey: "triLe") != Tally.day() else { return }
        UserDefaults.standard.set(Tally.day(), forKey: "triLe")
        byUse()
    }
    static func unused() {
        let l = DockModel.shared.full.filter { $0.kind == .app && $0.pinned && !$0.running && AppUse.shared.idle($0.id) }
        guard !l.isEmpty else {
            Toast.show(
                "checkmark",
                Date().timeIntervalSince1970 - AppUse.shared.since < 30 * 86400 ? "Bulle compte l'usage depuis moins d'un mois : reviens plus tard" : "Toutes les apps du dock ont servi ce mois-ci")
            return
        }
        guard AskMore.confirm("Retirer \(l.count) app\(l.count > 1 ? "s" : "") du dock ?", "Pas ouvertes depuis un mois : \(l.map(\.name).joined(separator: ", ")). Elles restent installées.", ok: "Retirer du dock") else { return }
        DockModel.shared.keepUndo()
        l.forEach { DockModel.shared.setPinned($0.path, false) }
        DockModel.offerUndo("Apps retirées du dock")
    }
}

// MARK: - Éléments qui ne sont pas des apps

/// « deed:Nom|action|symbole »
enum DockDeed {
    static func token(_ name: String, _ action: String, _ symbol: String) -> String { "deed:\(name.replacingOccurrences(of: "|", with: " "))|\(symbol)|\(action)" }
    static func parts(_ t: String) -> (name: String, symbol: String, action: String)? {
        let p = t.dropFirst(5).split(separator: "|", maxSplits: 2, omittingEmptySubsequences: false).map(String.init)
        return t.hasPrefix("deed:") && p.count == 3 ? (p[0], p[1], p[2]) : nil
    }
    static func icon(_ symbol: String, _ name: String) -> NSImage {
        NSImage(size: NSSize(width: 128, height: 128), flipped: false) { r in
            let hue = Double(name.unicodeScalars.reduce(0) { $0 + Int($1.value) } % 100) / 100, box = NSBezierPath(roundedRect: r.insetBy(dx: 12, dy: 12), xRadius: 26, yRadius: 26)
            NSGradient(starting: NSColor(hue: hue, saturation: 0.55, brightness: 0.95, alpha: 1), ending: NSColor(hue: hue, saturation: 0.75, brightness: 0.65, alpha: 1))?.draw(in: box, angle: -90)
            if let i = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?.withSymbolConfiguration(.init(pointSize: 50, weight: .medium).applying(.init(paletteColors: [.white]))) {
                i.draw(in: NSRect(x: 64 - i.size.width / 2, y: 64 - i.size.height / 2, width: i.size.width, height: i.size.height))
            }
            return true
        }.fitted(128)
    }
    static func site(_ u: URL) { add((u.host() ?? "Site").replacingOccurrences(of: "www.", with: ""), u.absoluteString, "globe") }
    static func add(_ name: String, _ action: String, _ symbol: String) { DockModel.shared.addToken(token(name, action, symbol)) }

    static func menu(_ m: Pop) {
        m.add("Fichier…") { AskMore.files("Choisis un fichier à garder dans le dock").forEach { DockModel.shared.addToken($0.path) } }
        m.add("Site…") { if let s = Ask.text("Adresse du site", "", "https://"), let u = URL(string: s), u.host() != nil { site(u) } }
        m.sub("Réglage de macOS") { s in MacPanes.list.forEach { p in s.add(p.name) { add(p.name, "reglage:" + p.name, "gearshape.fill") } } }
        m.sub("Commande de Bulle") { s in Command.all.forEach { c in s.add(c.name, symbol: c.symbol) { add(c.name, c.name, c.symbol) } } }
        m.add("Raccourci de l'app Raccourcis…") { Shell.run("/usr/bin/shortcuts", ["list"]) { d in
            let l = String(decoding: d ?? Data(), as: UTF8.self).rows, p = Pop()
            l.forEach { n in p.add(n) { add(n, "raccourci:" + n, "square.2.layers.3d.fill") } }
            if l.isEmpty { p.add("Aucun raccourci", enabled: false) {} }
            p.popUp()
        } }
        m.add("Grande horloge") { DockModel.shared.addToken("clock:" + UUID().uuidString) }
    }
}

struct DockClock: View {
    @ObservedObject private var s = Status.shared
    var height: CGFloat
    var body: some View {
        Text(Style.now.time.isEmpty ? s.now.formatted(.dateTime.hour().minute()) : Style.text(s.now, Style.now.time)).font(.bulle(size: height * 0.62, weight: .semibold, design: .rounded))
            .monospacedDigit().lineLimit(1).minimumScaleFactor(0.5)
    }
}

extension DockModel {
    // MARK: Annuler

    func keepUndo() { Self.undoStack.append(Profiles.shared.list); if Self.undoStack.count > 20 { Self.undoStack.removeFirst() } }
    private static var undoStack: [[Profile]] = []
    static func undo() {
        guard let l = undoStack.popLast() else { Toast.show("arrow.uturn.backward", "Rien à annuler", seconds: 2); return }
        Profiles.shared.list = l; Profiles.shared.commit()
    }
    static func offerUndo(_ text: String) { Toast.show("arrow.uturn.backward", text, seconds: 7, button: "Annuler") { undo() } }

    static func rebounce(_ ids: [String]) {
        each { m in ids.forEach { m.launching.insert($0) } }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) { each { m in ids.forEach { m.launching.remove($0) } } }
    }
}

// MARK: - Dépôts sur le dock

enum DockDrop {
    /// Texte lâché sur une app : un fichier texte si elle sait en ouvrir, sinon un collage.
    static func text(_ s: String, on a: DockApp, _ m: DockModel) {
        let f = FileManager.default.temporaryDirectory.appending(path: "Texte.txt")
        guard (try? s.write(to: f, atomically: true, encoding: .utf8)) != nil else { return }
        if NSWorkspace.shared.urlsForApplications(toOpen: f).contains(where: { $0.path == a.path }) { m.openFiles([f], with: a); return }
        Clipboard.shared.copy(s)
        m.open(a.path)
        Toast.show("doc.on.clipboard", "Texte copié : ⌘V pour le coller dans \(a.name)")
    }
    static func load(_ p: [NSItemProvider], files: @escaping ([URL]) -> Void, link: @escaping (URL) -> Void, text: @escaping (String) -> Void) {
        if p.contains(where: { $0.hasItemConformingToTypeIdentifier("public.file-url") }) { loadURLs(p, then: files); return }
        if let u = p.first(where: { $0.hasItemConformingToTypeIdentifier("public.url") }) { _ = u.loadObject(ofClass: URL.self) { x, _ in if let x { DispatchQueue.main.async { link(x) } } }; return }
        if let t = p.first(where: { $0.canLoadObject(ofClass: String.self) }) { _ = t.loadObject(ofClass: String.self) { x, _ in if let x { DispatchQueue.main.async { text(x) } } } }
    }
}

// MARK: - Mini-dock sous le curseur

enum MiniDock {
    private static var panel: GlassPanel?
    static func toggle() {
        if panel != nil { close(); return }
        let l = DockModel.shared.full.filter { $0.kind == .app }, cols = min(6, max(1, l.count)), rows = (l.count + cols - 1) / cols
        let size = CGSize(width: CGFloat(cols) * 62 + 40, height: CGFloat(rows) * 62 + 40), m = NSEvent.mouseLocation, s = NSScreen.screens.first { $0.frame.contains(m) } ?? NSScreen.main!
        var f = NSRect(x: m.x - size.width / 2, y: m.y - size.height / 2, width: size.width, height: size.height)
        f.origin.x = min(max(f.minX, s.frame.minX + 4), s.frame.maxX - size.width - 4); f.origin.y = min(max(f.minY, s.frame.minY + 4), s.visibleFrame.maxY - size.height - 4)
        let p = GlassPanel(f, level: .popUpMenu, key: true, root: LazyVGrid(columns: Array(repeating: GridItem(.fixed(54), spacing: 8), count: cols), spacing: 8) {
            ForEach(l) { a in Button { close(); DockModel.shared.click(a) } label: { IconImage(image: a.icon, size: 50) }.buttonStyle(PressStyle()).help(a.name).accessibilityLabel(a.name) }
        }.padding(14).bulleGlass(RoundedRectangle(cornerRadius: 26, style: .continuous), tint: 0.4).padding(6))
        p.onEscape = close
        panel = p
        p.makeKeyAndOrderFront(nil)
        NotificationCenter.default.addObserver(forName: NSWindow.didResignKeyNotification, object: p, queue: .main) { _ in close() }
    }
    static func close() { let p = panel; panel = nil; p?.orderOut(nil) }
}

// MARK: - Dock au clavier

/// Petite fenêtre invisible qui reçoit les touches le temps de la navigation.
final class DockKeyboard: NSPanel {
    private static var one: DockKeyboard?
    private weak var dock: DockController?
    private var i = 1
    override var canBecomeKey: Bool { true }
    static func start(_ d: DockController?) {
        guard let d, one == nil else { one?.end(); return }
        let p = DockKeyboard(contentRect: NSRect(x: d.screen.frame.minX, y: d.screen.frame.minY, width: 1, height: 1), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.backgroundColor = .clear; p.isReleasedWhenClosed = false; p.level = .popUpMenu
        p.dock = d
        one = p
        p.makeKeyAndOrderFront(nil)
        d.keyboard(p.i)
    }
    static var active: Bool { one != nil }
    override func resignKey() { super.resignKey(); end() }
    private func end() { guard Self.one === self else { return }; Self.one = nil; dock?.keyboard(nil); orderOut(nil) }
    override func keyDown(with e: NSEvent) {
        guard let d = dock else { end(); return }
        let n = d.count
        switch Int(e.keyCode) {
        // Aperçu ouvert : les flèches choisissent une fenêtre.
        case 126: d.previewNow(i); return
        case 125 where PreviewModel.shared.shown: PreviewModel.shared.close()
        case 123 where PreviewModel.shared.shown: PreviewModel.shared.pick(-1); return
        case 124 where PreviewModel.shared.shown: PreviewModel.shared.pick(1); return
        case 36 where PreviewModel.shared.shown && PreviewModel.shared.cursor >= 0: let p = PreviewModel.shared, w = p.items[p.cursor]; end(); p.close(); w.open(); return
        case 123: i = (i - 1 + n) % n
        case 124, 125: i = (i + 1) % n
        case 48: i = (i + (e.modifierFlags.contains(.shift) ? n - 1 : 1)) % n
        case 115: i = 0
        case 119: i = n - 1
        case 36, 76, 49: let k = i; end(); d.activate(k); return
        case 53: end(); return
        default:
            let c = LauncherModel.fold(e.charactersIgnoringModifiers ?? "")
            guard !c.isEmpty, let k = (1..<n).first(where: { let j = (i + $0) % n; return LauncherModel.fold(d.name(j)).hasPrefix(c) }) else { return }
            i = (i + k) % n
        }
        d.keyboard(i)
        NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested, userInfo: [.announcement: d.name(i), .priority: NSAccessibilityPriorityLevel.high.rawValue])
    }
}

var dockCommands: [Command] { [
    cmd("Dock complet ou complément du Dock d'Apple", "dock.rectangle", "pastille mode option apple menu popup outils") { Companion.toggle() },
    cmd("Dock au clavier", "keyboard", "dock navigation fleches") { DockHooks.keyboard() },
    cmd("Mini-dock sous le curseur", "circle.grid.2x2", "dock curseur") { MiniDock.toggle() },
    cmd("Annuler le dernier changement du dock", "arrow.uturn.backward", "dock annuler retirer") { DockModel.undo() },
    cmd("Trier le dock par nom", "textformat.abc", "dock ordre alphabetique") { DockSort.byName() },
    cmd("Trier le dock par usage", "chart.bar", "dock ordre frequence") { DockSort.byUse() },
    cmd("Apps du dock jamais ouvertes ce mois-ci", "calendar.badge.minus", "dock inutile retirer") { DockSort.unused() },
    cmd("Verrouiller ou déverrouiller le dock", "lock.rectangle", "dock bloquer") { setOpt("dock.locked", !opt("dock.locked")); Toast.show("lock.rectangle", opt("dock.locked") ? "Dock verrouillé" : "Dock déverrouillé", seconds: 2) },
] }
enum DockHooks { static var keyboard: () -> Void = {} }
