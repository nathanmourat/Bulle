#if DEBUG
import AppKit
import SwiftUI

/// Bulle --mesures demarrage --usage [quoi] [fois] : la vraie app, invisible, refait chaque geste du quotidien encore et encore.
/// La première fois construit un panneau, c'est normal. Ensuite la mémoire vivante ne doit plus monter.
enum Use {
    private static func rest(_ s: Double) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }
    private static var alive: Double { rest(0.6); return Bench.alive }
    private static let pages: [ControlModel.Page] = [.main, .wifi, .bluetooth, .sound, .battery, .agenda, .timers, .note, .windows]

    private static let gestures: [(String, (Int) -> Void)] = [
        ("horloge", { _ in for _ in 0..<40 { Pulse.shared.tick(); rest(0.01) }; Pulse.shared.minute() }),
        ("loupe", { k in
            guard let d = delegate.docks.first else { return }
            let full = d.restRect.width, n = 40 + k % 13
            for i in 0...n { let x = Double(i) / Double(n); d.hover.mouse = full * (k % 2 == 0 ? x : 1 - x); d.hover.amp = min(1, sin(.pi * x) * 3); rest(0.008) }
            d.hover.amp = 0
        }),
        ("recherche", { k in
            delegate.toggleLauncher(nil); rest(0.15)
            for q in ["", "saf", "12*\(k)", "reg", "note\(k)", ""] { LauncherModel.shared.query = q; rest(0.08) }
            delegate.toggleLauncher(nil); rest(0.3)
        }),
        ("presse-papiers", { _ in delegate.perform(.clipboard); rest(0.3); delegate.toggleLauncher(nil); rest(0.3) }),
        ("centre", { _ in for p in pages { delegate.toggleControl(nil, p); rest(0.12) }; ControlModel.shared.close(); rest(0.3) }),
        ("outils", { _ in delegate.toggleTools(nil); rest(0.45); delegate.toggleTools(nil); rest(0.3) }),
        ("aperçu", { k in
            let m = PreviewModel.shared; guard let a = DockModel.shared.apps.first(where: { $0.kind == .app }) else { return }
            preview.orderFrontRegardless()
            MainActor.assumeIsolated { m.show(a, (0..<3).map { PreviewItem(id: $0, title: "Fenêtre numéro \($0) de l'essai", pid: 0, window: nil, windowID: 0) }) }
            rest(0.35); m.hide(); rest(0.2)
        }),
        ("boutons", { _ in buttons.orderFrontRegardless(); for _ in 0..<6 { pressed.v.toggle(); rest(0.26) } }),
        ("message", { k in Toast.show("bolt", "Message \(k)", seconds: 0.2); rest(0.6) }),
        ("apps", { _ in DockModel.refreshAll(); LauncherModel.shared.loadApps(); rest(0.2) }),
        // Une app nouvelle à chaque fois, comme quand on en ouvre et ferme toute la journée.
        ("icônes", { k in
            let l = LauncherModel.shared.apps.map(\.id); guard !l.isEmpty else { return }
            for i in 0..<4 { _ = DockModel.info(l[(k * 4 + i) % l.count]) }
            rest(0.05)
        }),
        ("dock refait", { _ in Prefs.shared.rebuild(); rest(0.3) })
    ]

    private static let preview = GlassPanel(NSRect(x: 200, y: 200, width: PreviewView.width(3), height: PreviewView.height), level: .popUpMenu, root: PreviewView())
    /// Le même mouvement que PressStyle, sur quatre boutons à la fois.
    private static let pressed = Box(false)
    private struct Row: View {
        @ObservedObject var on: Box<Bool>
        var body: some View { HStack { ForEach(["Effacer l'historique", "Réglages", "Tout ouvrir", "Dock complet"], id: \.self) { Text($0).font(.bulle(size: 12)).padding(8).tile(12).scaleEffect(on.v ? 0.93 : 1).animation(Motion.spring(0.2), value: on.v) } }.padding(20) }
    }
    private static let buttons = GlassPanel(NSRect(x: 200, y: 200, width: 560, height: 80), level: .popUpMenu, root: Row(on: pressed))

    static func run() {
        let a = CommandLine.arguments, i = a.firstIndex(of: "--usage")!, only = a[safe: i + 1] ?? "tout", times = a[safe: i + 2].flatMap(Int.init) ?? 24
        var bad = 0
        for (name, go) in gestures where only == "tout" || only == name {
            var seen = [alive]
            for k in 0..<times { autoreleasepool { go(k) }; if (k + 1) % max(1, times / 6) == 0 { seen.append(alive) } }
            let late = seen.suffix(4), per = (late.last! - late.first!) * 1024 / Double(3 * max(1, times / 6))
            if per > 100 { bad += 1 }
            print("\(per > 100 ? "TROP " : "")\(name) : \(seen.map { Fmt.n($0, 4) }.joined(separator: " → ")) Mo, \(Fmt.n(per, 3)) Ko par fois à la fin")
        }
        if a.contains("--attendre") { print("PRÊT"); fflush(stdout); rest(120) }
        exit(bad == 0 ? 0 : 1)
    }
}
#endif
