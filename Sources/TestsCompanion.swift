#if DEBUG
import AppKit
import SwiftUI

/// Essais du mode « Complément » : place de la pastille, fenêtre d'outils, retour au dock complet. Le Dock d'Apple n'est jamais touché.
enum TestsCompanion {
    static func logic() { places(); tools(); settings() }

    /// Tous les bords, plusieurs écrans, Dock court, long, masqué, connu ou non.
    private static func places() {
        let screens = [NSRect(x: 0, y: 0, width: 1440, height: 900), NSRect(x: 1440, y: -200, width: 2560, height: 1440), NSRect(x: -1080, y: 100, width: 1080, height: 1920)]
        var out = 0, over = 0, n = 0, unsteady = 0
        for f in screens { for edge in Edge.allCases { for hidden in [false, true] { for thick in [30.0, 64, 110] { for part in [0.1, 0.5, 0.88, 0.97] { for grow in [0.0, 60] { for known in [true, false] {
            let bar: CGFloat = 25, band = hidden ? 0 : thick + 8, long = (edge == .bottom ? f.width : f.height - bar) * part
            let v = switch edge {
            case .bottom: NSRect(x: f.minX, y: f.minY + band, width: f.width, height: f.height - band - bar)
            case .left: NSRect(x: f.minX + band, y: f.minY, width: f.width - band, height: f.height - bar)
            case .right: NSRect(x: f.minX, y: f.minY, width: f.width - band, height: f.height - bar)
            }
            let d = switch edge {
            case .bottom: NSRect(x: f.midX - long / 2, y: f.minY + 4, width: long, height: thick)
            case .left: NSRect(x: f.minX + 4, y: v.midY - long / 2, width: thick, height: long)
            case .right: NSRect(x: f.maxX - 4 - thick, y: v.midY - long / 2, width: thick, height: long)
            }
            let s = Companion.Seen(look: .init(hidden: hidden, edge: edge), frame: known ? d : nil, guess: long, grow: grow), r = Companion.spot(f, v, s)
            n += 1
            if !f.contains(r) || r.maxY > f.maxY - bar { out += 1 }
            if !hidden, r.intersects(d) { over += 1 }
            if r != Companion.spot(f, v, s) || !(40...64).contains(r.width) || r.width != r.height { unsteady += 1 }
        } } } } } } }
        Tests.same(n, 864, "cas de placement"); Tests.same(out, 0, "pastille hors de l'écran"); Tests.same(over, 0, "pastille sur le Dock d'Apple"); Tests.same(unsteady, 0, "taille de la pastille")

        let f = screens[0], v = NSRect(x: 0, y: 72, width: 1440, height: 803), dock = NSRect(x: 420, y: 4, width: 600, height: 60)
        func spot(_ d: NSRect?, grow: CGFloat = 0, guess: CGFloat = 600, hidden: Bool = false, free: NSRect? = nil) -> NSRect { Companion.spot(f, free ?? v, .init(look: .init(hidden: hidden, edge: .bottom), frame: d, guess: guess, grow: grow)) }
        Tests.same(spot(dock), NSRect(x: 1034, y: 4, width: 60, height: 60), "juste après le Dock, à sa hauteur")
        Tests.same(spot(dock, grow: 40).minX, 1074, "plus loin quand ses icônes grandissent")
        Tests.same(spot(NSRect(x: 40, y: 4, width: 1360, height: 60)).minY, 82, "Dock trop long : au-dessus")
        Tests.same(spot(nil).maxX, 1430, "place inconnue : le coin de la bande"); Tests.same(spot(nil).minY < 72, true, "dans la bande")
        Tests.same(spot(nil, guess: 1400).minY, 82, "place inconnue et Dock peut-être long : au-dessus")
        let whole = NSRect(x: 0, y: 0, width: 1440, height: 875)
        Tests.same(spot(dock, hidden: true, free: whole), NSRect(x: 1378, y: 10, width: 52, height: 52), "Dock masqué : le coin")
        Tests.same(spot(dock.offsetBy(dx: 5000, dy: 0)).maxX, 1430, "Dock sur un autre écran : le coin")
        let s = Companion.saved()
        Tests.same(s.look, AppleDock.read(), "Dock d'Apple lu"); Tests.same(s.guess > 0, true, "longueur estimée")
    }

    /// Chaque bouton mène à une vraie commande, une seule fois, avec un symbole qui existe.
    private static func tools() {
        let all = CompanionModel.groups.flatMap(\.tools)
        Tests.same(Set(all.map(\.name)).count, all.count, "outils sans doublon"); Tests.same(CompanionModel.groups.allSatisfy { $0.tools.count % 4 == 0 }, true, "lignes complètes")
        for t in all {
            if case .command(let n) = t.job { Tests.same(Deed.find(n) != nil, true, "commande « \(n) »") }
            Tests.same(NSImage(systemSymbolName: t.symbol, accessibilityDescription: nil) != nil, true, "symbole \(t.symbol)")
        }
        for n in ["bubbles.and.sparkles.fill", "dock.rectangle", "gearshape", "magnifyingglass"] { Tests.same(NSImage(systemSymbolName: n, accessibilityDescription: nil) != nil, true, "symbole \(n)") }
        Tests.same(Deed.find("Dock complet ou complément du Dock d'Apple") != nil, true, "commande pour changer de mode")
    }

    private static func settings() {
        let p = Prefs.shared, was = p.companion, rebuild = p.rebuild, apps = Profiles.shared.list.map(\.id), edge = p.edge, size = p.iconSize
        defer { p.companion = was; p.rebuild = rebuild }
        var n = 0; p.rebuild = { n += 1 }
        Tests.same(UserDefaults(suiteName: "bulle.essai.vide")?.object(forKey: "companion") == nil && Prefs().companion == (UserDefaults.standard.object(forKey: "companion") as? Bool ?? false), true, "dock complet par défaut")
        p.companion = false; Companion.toggle(); Tests.same(p.companion, true, "vers le complément"); Companion.toggle(); Tests.same(p.companion, false, "retour au dock complet")
        Tests.same(n, 3, "le dock est refait à chaque fois")
        Tests.same(Profiles.shared.list.map(\.id) == apps && p.edge == edge && p.iconSize == size, true, "apps, position et taille gardées")
    }

    // MARK: Vraies fenêtres

    static func clicks() {
        let p = Prefs.shared, was = p.companion, rebuild = p.rebuild, m = CompanionModel.shared, close = m.close, perform = m.perform, moved = Companion.moved, locate = Companion.locate, kept = Companion.seen
        defer { p.rebuild = rebuild; p.companion = was; m.close = close; m.perform = perform; m.shown = false; Companion.moved = moved; Companion.locate = locate; Companion.take(kept) }
        p.rebuild = {}; p.companion = true
        pill()
        var asked: [Action] = [], closed = 0
        m.close = { closed += 1 }; m.perform = { asked.append($0) }; m.shown = true
        ToolWindow.show("Complément", CompanionView.size) { CompanionView() }
        Clicks.pump(0.5)
        guard let w = NSApp.windows.first(where: { $0 is ToolWindow && $0.isVisible && $0.title == "Complément" }) else { return Clicks.check(false, "fenêtre d'outils") }
        _ = Clicks.tree(w); Clicks.pump(0.1)
        let names = CompanionModel.groups.flatMap(\.tools).map(\.name) + ["Applications et recherche", "Réglages", "Dock complet"], seen = names.compactMap { Clicks.find(w, $0, role: "AXButton") }
        Clicks.check(seen.count == names.count, "tous les outils sont là : \(seen.count) sur \(names.count)")
        Clicks.check(seen.allSatisfy { CGRect(origin: .zero, size: w.frame.size).contains($0.frame) }, "aucun bouton coupé")
        let over = seen.indices.contains { i in seen.indices.contains { $0 > i && seen[i].frame.insetBy(dx: 1, dy: 1).intersects(seen[$0].frame.insetBy(dx: 1, dy: 1)) } }
        Clicks.check(!over, "aucun bouton sur un autre")
        for (n, a) in [("Applications et recherche", Action.search), ("Centre de contrôle", .control), ("Presse-papiers", .clipboard), ("Note rapide", .note), ("Texte sélectionné", .selection), ("Texte à l'écran", .text)] {
            asked = []; closed = 0
            Clicks.click(w, n, role: "AXButton")
            Clicks.check(Clicks.until { asked == [a] } && closed == 1, "« \(n) » ferme la fenêtre puis agit : \(asked), fermée \(closed) fois")
        }
        Clicks.click(w, "Atelier PDF", role: "AXButton")
        Clicks.check(Clicks.until { NSApp.windows.contains { $0 is ToolWindow && $0.isVisible && $0.title == tr("Atelier PDF") } }, "« Atelier PDF » ouvre l'atelier")
        NSApp.windows.first { $0 is ToolWindow && $0.isVisible && $0.title == tr("Atelier PDF") }?.close()
        Clicks.click(w, "Dock complet", role: "AXButton")
        Clicks.check(Clicks.until { !p.companion }, "« Dock complet » revient au dock")
        w.close()
    }

    /// La vraie pastille : sa place, son suivi du Dock d'Apple, et rien qui reste en mémoire.
    private static func pill() {
        guard let s = NSScreen.main else { return }
        let profiles = Profiles.shared.list; defer { Profiles.shared.list = profiles }
        Profiles.shared.list = [Profile(name: "Essai", apps: ["/System/Applications/Notes.app"])]
        var opened = 0; weak var gone: DockController?; weak var panel: NSPanel?
        Companion.moved = { _ in }; Companion.locate = { nil }
        Companion.take(.init(look: .init(hidden: true, edge: .bottom), frame: nil))
        autoreleasepool {
            let d = DockController(screen: s, onTools: { _ in opened += 1 }, onLauncher: { _ in }, onStatus: { _, _ in }, onFolder: { _, _ in }, onMenu: { _, _, _ in })
            gone = d; panel = d.panel
            Clicks.pump(0.3)
            Clicks.check(d.compact && s.frame.contains(d.restRect) && d.panel.frame.contains(d.restRect), "pastille à l'écran : \(d.restRect)")
            Clicks.check(d.panel.frame.width < 100, "sa fenêtre ne couvre qu'elle : \(d.panel.frame.width)")
            let z = CompanionView.size, o = d.corner(z, end: true), r = NSRect(origin: o, size: z)
            Clicks.check(s.frame.contains(r) && !r.insetBy(dx: 20, dy: 20).intersects(d.restRect), "la fenêtre d'outils s'ouvre à côté, sans la couvrir : \(r)")
            for e in Edge.allCases {
                Companion.take(.init(look: .init(hidden: true, edge: e), frame: nil))
                let k = DockController(screen: s, onTools: { _ in }, onLauncher: { _ in }, onStatus: { _, _ in }, onFolder: { _, _ in }, onMenu: { _, _, _ in }), q = NSRect(origin: k.corner(z, end: true), size: z)
                Clicks.check(k.edge == e && s.frame.contains(k.restRect) && s.frame.contains(q) && !q.insetBy(dx: 20, dy: 20).intersects(k.restRect), "Dock \(e) : pastille \(k.restRect), outils \(q)")
                k.close()
            }
            Companion.take(.init(look: .init(hidden: true, edge: .bottom), frame: nil)); Clicks.check(d.settle(), "rien n'a changé : elle reste")
            // Un clic, comme le ferait VoiceOver.
            d.panel.title = "Pastille d'essai"; _ = Clicks.tree(d.panel); Clicks.pump(0.1)
            if let b = Clicks.find(d.panel, tr("Outils de Bulle")) { AXUIElementPerformAction(b.element, kAXPressAction as CFString); Clicks.pump(0.2) }
            Clicks.check(opened == 1, "un clic ouvre les outils : \(opened)")
            d.updateVisibility(mode: .always, windows: []); d.close()
        }
        Clicks.check(Clicks.until { gone == nil && panel == nil }, "pastille fermée : rien ne reste en mémoire")
    }

    // MARK: Dans la vraie app

    private static var dock = NSRect.zero, side = Edge.bottom, bad = 0, good = 0
    /// Un faux Dock d'Apple, affiché : le vrai peut être masqué, et il n'est jamais modifié.
    static func fake() {
        let f = NSScreen.screens[0].frame
        dock = NSRect(x: f.midX - 300, y: f.minY + 4, width: 600, height: 60)
        AppleDock.read = { .init(hidden: false, edge: side) }
        Companion.locate = { dock }
        Companion.free = { s in s.frame.minX != f.minX ? s.visibleFrame : side == .bottom ? NSRect(x: f.minX, y: f.minY + 72, width: f.width, height: f.height - 110) : NSRect(x: f.minX + 72, y: f.minY, width: f.width - 72, height: f.height - 38) }
    }
    private static func say(_ ok: Bool, _ s: String) { if ok { good += 1 } else { bad += 1; print("ÉCHEC \(s)") } }
    private static func rest(_ s: Double) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }
    /// Le dock complet prend toute la largeur de l'écran, la pastille tient dans un petit carré.
    private static var pills: [NSRect] { NSApp.windows.filter { $0 is GlassPanel && $0.isVisible && $0.frame.width == $0.frame.height && $0.frame.width < 100 }.map(\.frame) }
    private static var full: Int { NSApp.windows.filter { $0 is GlassPanel && $0.isVisible && $0.level.rawValue == Int(CGWindowLevelForKey(.dockWindow)) + 1 && max($0.frame.width, $0.frame.height) > 600 }.count }
    static func live() {
        let screens = NSScreen.screens.count, c = CompanionModel.shared, save = Prefs.shared.companion
        say(save && pills.count == screens && full == 0, "une pastille par écran, pas de dock : \(pills), \(full)")
        func beside() -> Bool { pills.contains { abs($0.insetBy(dx: 14, dy: 14).minX - dock.maxX - Companion.gap) < 1 && abs($0.midY - dock.midY) < 1 } }
        say(beside(), "au bout du Dock : \(pills), Dock \(dock)")
        dock = dock.insetBy(dx: -80, dy: 0); Companion.refresh(); rest(0.5); say(beside(), "le Dock s'allonge : elle suit")
        dock = NSRect(x: dock.minX, y: dock.minY, width: dock.width, height: 48); Companion.refresh(); rest(0.5)
        say(beside() && pills.count == screens && pills.contains { abs($0.width - 76) < 1 }, "le Dock rapetisse : elle est refaite à sa taille, \(pills)")
        delegate.toggleTools(nil); rest(0.4); say(c.shown, "la fenêtre d'outils s'ouvre")
        delegate.toggleLauncher(nil); rest(0.4); say(LauncherModel.shared.shown && !c.shown, "la recherche la remplace")
        unfolds()
        delegate.toggleTools(nil); rest(0.4); say(c.shown && !LauncherModel.shared.shown, "et l'inverse")
        delegate.toggleControl(nil, .main); rest(0.4); say(ControlModel.shared.shown && !c.shown, "le centre de contrôle aussi")
        delegate.toggleControl(nil, .main); rest(0.4); say(!ControlModel.shared.shown, "il se referme")
        delegate.toggleTools(nil); rest(0.3); c.run(.action(.search)); rest(0.5); say(LauncherModel.shared.shown && !c.shown, "le bouton de recherche ouvre la recherche")
        delegate.toggleLauncher(nil); rest(0.4)
        let l = NSScreen.screens[0].frame; side = .left; dock = NSRect(x: l.minX + 4, y: l.midY - 250, width: 60, height: 500); Companion.refresh(); rest(0.7)
        say(pills.contains { $0.insetBy(dx: 14, dy: 14).maxY <= dock.minY && abs($0.midX - dock.midX) < 1 }, "le Dock passe à gauche : elle va dessous, \(pills)")
        delegate.toggleTools(nil); rest(0.4); say(c.shown, "les outils s'ouvrent aussi de ce côté"); delegate.toggleTools(nil); rest(0.4)
        Companion.toggle(); rest(0.8); say(pills.isEmpty && full == screens, "retour au dock complet : \(pills), \(full)")
        for _ in 0..<6 { Companion.toggle(); rest(0.15) }
        rest(0.5); say(pills.isEmpty && full == screens, "six allers-retours rapides : \(pills), \(full)")
        Prefs.shared.companion = true; rest(0.5); say(pills.count == screens && full == 0, "et de nouveau la pastille")
        UserDefaults.standard.removeObject(forKey: "companion")
        print("mode complément dans la vraie app : \(good)/\(good + bad) contrôles réussis")
        exit(bad == 0 ? 0 : 1)
    }

    /// Les panneaux grandissent encore à l'ouverture, autour du bon coin, et finissent exactement à leur taille.
    private static func unfolds() {
        delegate.toggleLauncher(nil); rest(0.5)
        for (name, end, open) in [("recherche", false, { delegate.toggleLauncher(nil) }), ("centre", true, { delegate.toggleControl(nil, .main) }), ("outils", true, { delegate.toggleTools(nil) })] as [(String, Bool, () -> Void)] {
            open(); rest(0.03)
            guard let w = NSApp.windows.first(where: { $0 is GlassPanel && $0.isKeyWindow || $0 is GlassPanel && $0.isVisible && $0.contentView?.layer?.animation(forKey: UnfoldView.key) != nil }), let l = w.contentView?.layer, let p = l.presentation() else { say(false, "\(name) : pas d'animation"); open(); rest(0.5); continue }
            let s = p.transform.m11, size = w.contentView!.bounds.size, a = l.anchorPoint
            // Le coin près du dock ne bouge pas, à la marge de 20 points près.
            let q = CGPoint(x: end ? size.width - 20 : 20, y: 20), o = CGPoint(x: size.width * a.x, y: size.height * a.y)
            let x = o.x + (q.x - o.x) * p.transform.m11 + p.transform.m41, y = o.y + (q.y - o.y) * p.transform.m22 + p.transform.m42
            say(s > 0.85 && s < 1.05 && s != 1, "\(name) : en train de grandir, \(s)")
            say(abs(x - q.x) < 1 && abs(y - q.y) < 1, "\(name) : le coin reste en place, \(x) \(y) au lieu de \(q)")
            rest(1.2); say(l.animation(forKey: UnfoldView.key) == nil && CATransform3DIsIdentity(l.transform) && l.presentation().map { CATransform3DIsIdentity($0.transform) } != false, "\(name) : fini, à sa taille exacte")
            open(); rest(0.5)
            open(); rest(1.2); say(l.presentation().map { CATransform3DIsIdentity($0.transform) } != false, "\(name) : rouvert, à sa taille exacte"); open(); rest(0.5)
        }
        delegate.toggleLauncher(nil); rest(0.4)
    }

    // MARK: Images

    static func pictures() {
        let h = DockHover(), m = CompanionModel.shared
        Album.add("Pastille", CGSize(width: 110, height: 110), PillView(hover: h, size: 60) {})
        h.amp = 1; Album.add("Pastille survolée", CGSize(width: 110, height: 110), PillView(hover: h, size: 60) {})
        m.shown = true; Album.add("Outils", CompanionView.size, CompanionView(), seconds: 0.5); m.shown = false
        let was = Prefs.shared.companion, r = Prefs.shared.rebuild; Prefs.shared.rebuild = {}
        for on in [false, true] { Prefs.shared.companion = on; SettingsTab.shared.v = .look; Album.add("Réglages, \(on ? "complément" : "dock complet")", CGSize(width: 900, height: 660), SettingsView().background(Color(nsColor: .windowBackgroundColor)), seconds: 0.4) }
        Prefs.shared.companion = was; Prefs.shared.rebuild = r
        Album.sheet("complement.png", columns: 5, cell: CGSize(width: 640, height: 490))
    }
}
#endif
