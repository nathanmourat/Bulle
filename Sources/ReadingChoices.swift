import SwiftUI

/// Les choix de lecture d'un fichier de mesures. Chacun montre ce que Bulle a retenu, et n'apparaît que si le fichier peut se lire autrement.
struct ReadingChoices: View {
    var table: CSVTable
    var wish: CSVWish
    var change: (CSVWish) -> Void

    static func needed(_ t: CSVTable) -> Bool { t.twoWays != nil || t.monthFirst != nil || t.clock == .elapsed }
    var body: some View {
        if let d = table.twoWays {
            // « 1,532 » : l'exemple dit ce que chaque choix veut dire.
            pick("Décimale", d, [("virgule", CSVSigns.comma), ("point", CSVSigns.dot)]) { $0.decimal = $1 }
        }
        if let m = table.monthFirst { pick("Dates", m, [("jour/mois", false), ("mois/jour", true)]) { $0.monthFirst = $1 } }
        if table.clock == .elapsed {
            let l = CSVUnits.ticks.map { ($0.name, Optional($0.seconds)) }
            pick("Temps en", table.tick, l.contains { $0.1 == table.tick } ? l : [("à choisir", table.tick)] + l) { w, v in if let v { w.tick = v } }
        }
    }
    private func pick<V: Hashable>(_ name: String, _ now: V, _ list: [(String, V)], _ set: @escaping (inout CSVWish, V) -> Void) -> some View {
        Picker(
            LocalizedStringKey(name),
            selection: Binding(
                get: { now },
                set: { v in
                    var w = wish
                    set(&w, v)
                    change(w)
                })
        ) { ForEach(list, id: \.1) { Text(tr($0.0)).tag($0.1) } }.fixedSize()
    }
}
