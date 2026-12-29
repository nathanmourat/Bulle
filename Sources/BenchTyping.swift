#if DEBUG
import AppKit

extension Bench {
    /// Bulle --mesures frappe [tours] : des phrases tapées lettre par lettre, comme au clavier. Temps de chaque lettre sur le fil principal.
    static func typing(_ rounds: Int) {
        let m = LauncherModel.shared
        m.loadApps()
        // Comme dans l'app, où ces préparations se font juste après l'affichage du dock.
        Later.run(LauncherModel.warm())
        wait(4)
        let said = ["reglages", "settings", "230 V * 16 A en kW", "air 28 °C 75 %", ":8000", "rapport de stage", "conjuguer aller", "x^2-3x+2 = 0", "pdf", "safari"]
        var first = 0.0, all: [Double] = [], slow: [(String, Double)] = []
        for k in 0..<rounds {
            for q in said {
                m.query = ""
                for n in 1...q.count {
                    let t = CACurrentMediaTime()
                    m.query = String(q.prefix(n))
                    let d = (CACurrentMediaTime() - t) * 1000
                    if first == 0 { first = d } else { all.append(d); slow.append((String(q.prefix(n)), d)) }
                    // Le rythme d'une frappe rapide.
                    wait(k == 0 ? 0.05 : 0.002)
                }
            }
        }
        let l = all.sorted()
        print("première lettre : \(Fmt.n(first, 3)) ms")
        print("lettres suivantes : \(Fmt.n(l[l.count / 2], 3)) ms en médiane, \(Fmt.n(l[l.count * 95 / 100], 3)) ms pour 5 %, \(Fmt.n(l.last ?? 0, 3)) ms au plus")
        print("les plus lentes : " + slow.sorted { $0.1 > $1.1 }.prefix(6).map { "« \($0.0) » \(Fmt.n($0.1, 3))" }.joined(separator: ", "))
        // Très large : la version d'essai n'est pas optimisée, et un autre programme peut travailler en même temps.
        exit(l[l.count / 2] < 16 && l[l.count * 95 / 100] < 40 ? 0 : 1)
    }
}
#endif
