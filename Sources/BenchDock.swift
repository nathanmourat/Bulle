#if DEBUG
import AppKit
import SwiftUI

extension Bench {
    /// Bulle --mesures loupe [passages] : la souris traverse le dock encore et encore. La mémoire vivante ne doit pas monter, et chaque image doit rester rapide.
    static func magnify(_ passes: Int) {
        let m = DockModel(), h = DockHover(), size = CGSize(width: 1200, height: 310)
        let paths = ["Calendar", "Mail", "Notes", "Photos", "Music", "Maps", "Calculator", "Reminders", "Clock", "Weather"].map { "/System/Applications/\($0).app" }
        m.apps = paths.enumerated().map { i, p in
            let x = DockModel.info(p)
            return DockApp(id: x.id, path: p, name: x.name, icon: x.icon, pinned: true, running: i % 2 == 0)
        }
        h.length = size.width
        let v = NSHostingView(rootView: DockView(model: m, hover: h, edge: .bottom, onLauncher: {}, onStatus: { _ in }, onFolder: { _ in }).frame(width: size.width, height: size.height))
        v.sizingOptions = []
        let w = window(v, size)
        w.orderFrontRegardless()
        wait(1.5)
        let full = DockLayout(units: m.units, hover: h).baseLength
        var seen: [Double] = [], times: [Double] = []
        for k in 0..<passes {
            // Une vitesse un peu différente à chaque passage : les tailles ne retombent jamais sur les mêmes.
            let steps = 70 + k % 13
            for i in 0...steps {
                autoreleasepool {
                    let t = CACurrentMediaTime(), x = Double(i) / Double(steps)
                    h.mouse = full * (k % 2 == 0 ? x : 1 - x)
                    h.amp = min(1, sin(.pi * x) * 3)
                    RunLoop.main.run(mode: .default, before: Date())
                    v.layoutSubtreeIfNeeded()
                    w.displayIfNeeded()
                    CATransaction.flush()
                    times.append((CACurrentMediaTime() - t) * 1000)
                }
            }
            h.amp = 0
            if (k + 1) % max(1, passes / 8) == 0 { wait(0.4); seen.append(alive) }
        }
        let l = times.sorted(), late = Array(seen.dropFirst(seen.count / 2))
        let per = late.count > 1 ? (late.last! - late.first!) / Double((late.count - 1) * max(1, passes / 8)) : 0
        print("mémoire vivante : \(seen.map { Fmt.n($0, 3) }.joined(separator: " → ")) Mo, \(Fmt.n(per * 1000, 3)) Ko par passage à la fin")
        print("une image : \(Fmt.n(l[l.count / 2], 3)) ms en médiane, \(Fmt.n(l[l.count * 99 / 100], 3)) ms pour les 1 % les plus lentes")
        exit(per * 1000 < 8 ? 0 : 1)
    }

    /// Bulle --mesures docks [fois] : un écran branché, débranché ou réglé refait les docks. L'ancien doit partir en entier, fenêtre comprise.
    static func docks(_ times: Int) {
        final class Seen { weak var dock: DockController?; weak var panel: NSWindow?; weak var view: NSView? }
        guard let screen = NSScreen.main ?? NSScreen.screens.first else { print("aucun écran, rien à mesurer"); exit(0) }
        Profiles.shared.list = [Profile(name: "Essai", apps: ["Notes", "Mail", "Maps", "Music", "Photos", "Clock", "Weather", "Calendar"].map { "/System/Applications/\($0).app" })]
        var old: [Seen] = [], sizes: [Double] = [], took: [Double] = [], now: DockController?
        // Comme l'enregistreur d'écran de macOS, qui retient pour toujours la fenêtre qu'il trouve au premier aperçu.
        var held: NSWindow?
        for k in 0..<times {
            autoreleasepool {
                let t = CACurrentMediaTime()
                now?.close()
                let d = DockController(screen: screen, onLauncher: { _ in }, onStatus: { _, _ in }, onFolder: { _, _ in }, onMenu: { _, _, _ in }), s = Seen()
                s.dock = d; s.panel = d.panel; s.view = d.panel.contentView; old.append(s)
                now = d
                if held == nil { held = d.panel }
                d.draw(); took.append((CACurrentMediaTime() - t) * 1000)
                d.updateVisibility(mode: .never, windows: [])
                for i in 0..<12 { d.keyboard(i % max(1, d.count)); wait(0.03) }        // la loupe passe sur les icônes
                d.keyboard(nil)
            }
            wait(0.3)
            if (k + 1) % max(1, times / 6) == 0 { sizes.append(alive) }
        }
        autoreleasepool { now?.close(); now = nil }
        wait(3)
        let c = old.filter { $0.dock != nil }.count, p = old.filter { $0.panel != nil }.count, v = old.filter { $0.view != nil }.count
        print("mémoire vivante : \(sizes.map { Fmt.n($0, 3) }.joined(separator: " → ")) Mo, \(Int(steady)) Mo en tout")
        print("un dock refait en \(Fmt.n(took.sorted()[took.count / 2], 3)) ms")
        print("\(times) docks refaits, encore en mémoire après fermeture : \(c) contrôleurs, \(p) fenêtres dont \(held == nil ? 0 : 1) retenue exprès, \(v) contenus")
        exit(c == 0 && p <= 1 && v == 0 ? 0 : 1)
    }
}
#endif
