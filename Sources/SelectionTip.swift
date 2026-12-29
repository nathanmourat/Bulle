import AppKit
import SwiftUI

/// Petite bulle près du curseur après une sélection à la souris. Éteinte au départ, et seulement dans les apps choisies.
enum SelectionTip {
    private static var monitor: Any?, keys: Any?, panel: GlassPanel?, hide: DispatchWorkItem?, down = CGPoint.zero, asked = 0
    private static let height = 40.0, widths = 250.0...460.0
    /// Assez large pour lire le résultat d'un calcul en entier.
    static func width(_ v: SelectionTipView) -> Double { min(widths.upperBound, max(widths.lowerBound, NSHostingView(rootView: v).fittingSize.width + 8)) }

    static func wanted(_ app: String?, on: Bool, list: [String]) -> Bool {
        guard on, let app, !app.isEmpty else { return false }
        let a = LauncherModel.fold(app)
        return list.contains { LauncherModel.fold($0) == a }
    }
    /// L'écoute de la souris n'existe que tant qu'une app de la liste est devant. Celle du clavier, seulement pendant que la bulle est affichée.
    static func sync() {
        DispatchQueue.main.async {
            #if DEBUG
            if Unseen.on { return }
            #endif
            let on = AXIsProcessTrusted() && wanted(NSWorkspace.shared.frontmostApplication?.localizedName, on: opt("sel.tip"), list: optL("sel.tipApps"))
            if on, monitor == nil {
                monitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .leftMouseUp, .scrollWheel], handler: heard)
            }
            if !on { if let m = monitor { NSEvent.removeMonitor(m) }; monitor = nil; close() }
        }
    }
    private static func heard(_ e: NSEvent) {
        switch e.type {
        case .leftMouseDown: down = NSEvent.mouseLocation; close()
        case .leftMouseUp:
            let p = NSEvent.mouseLocation
            guard e.clickCount > 1 || hypot(p.x - down.x, p.y - down.y) > 6, let app = NSWorkspace.shared.frontmostApplication else { return }
            asked += 1
            let turn = asked, pid = app.processIdentifier
            // L'app met un instant à fixer sa sélection. La lecture se fait hors du fil principal.
            DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + 0.18) {
                guard let e = Selected.focused(pid), !Selected.secret(e), let t = Selected.text(e), t.contains(where: { !$0.isWhitespace }),
                    t.utf16.count <= Selected.limit
                else { return }
                DispatchQueue.main.async { if turn == asked, monitor != nil { show(Selected.Spot(app: app, element: e, text: t), p) } }
            }
        default: if panel != nil { close() }
        }
    }
    private static func show(_ s: Selected.Spot, _ p: CGPoint) {
        close()
        let f = (NSScreen.screens.first { $0.frame.contains(p) } ?? .main)?.visibleFrame ?? .zero
        let v = SelectionTipView(spot: s, sum: TextGuess.calc(s.text)), size = CGSize(width: width(v), height: height)
        let at = CGPoint(x: min(max(f.minX + 6, p.x + 8), f.maxX - size.width - 6), y: min(p.y + 14, f.maxY - size.height - 6))
        let w = GlassPanel(NSRect(origin: at, size: size), level: .popUpMenu, root: v)
        w.orderFrontRegardless()
        panel = w
        // Une touche tapée ferme la bulle. Bulle ne regarde pas laquelle.
        keys = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { _ in close() }
        let h = DispatchWorkItem { close() }
        hide = h
        DispatchQueue.main.asyncAfter(deadline: .now() + 5, execute: h)
    }
    static func close() {
        asked += 1
        hide?.cancel()
        hide = nil
        if let k = keys { NSEvent.removeMonitor(k); keys = nil }
        panel?.close()
        panel = nil
    }
}

struct SelectionTipView: View {
    let spot: Selected.Spot, sum: TextGuess.Sum?
    var body: some View {
        HStack(spacing: 4) {
            chip("Actions", "text.cursor") { SelectionBar.act(on: spot) }
            chip("Copier", "doc.on.doc") {
                Clipboard.shared.copy(spot.text); Toast.show("doc.on.doc", "Copié", seconds: 1.5)
            }
            if let s = sum {
                // Le symbole porte déjà le signe égal.
                chip(s.shown, "equal") {
                    Clipboard.shared.copy(s.value); Toast.show("equal", "Résultat copié", seconds: 1.5)
                }.help("= " + s.shown)
            } else {
                chip("Expliquer", "questionmark.bubble") { Explain.show(spot.text) }
            }
        }.padding(4).bulleGlass(Capsule(), tint: 0.5).frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    private func chip(_ n: String, _ s: String, _ run: @escaping () -> Void) -> some View {
        Button {
            SelectionTip.close(); run()
        } label: {
            Label(tr(n), systemImage: s).font(.bulle(size: 11, weight: .medium)).lineLimit(1).minimumScaleFactor(0.7).padding(.horizontal, 7).frame(
                height: 28
            ).contentShape(.capsule)
        }.buttonStyle(PressStyle())
    }
}
