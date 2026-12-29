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
}
#endif
