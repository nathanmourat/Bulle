import Foundation
import SwiftUI

struct Quantity {
    var v: Double
    var d: [Double]                      // m, kg, s, A, K, mol
    static let base = ["m", "kg", "s", "A", "K", "mol"]
    private static let none = [0.0, 0, 0, 0, 0, 0]

    static let units: [String: Quantity] = {
        var u: [String: Quantity] = [:]
        func add(_ names: String, _ f: Double, _ d: [Double], prefixes: Bool = false) {
            for n in names.split(separator: "|").map(String.init) {
                u[n] = Quantity(v: f, d: d)
                guard prefixes else { continue }
                for (p, k) in [("p", 1e-12), ("n", 1e-9), ("µ", 1e-6), ("u", 1e-6), ("m", 1e-3), ("k", 1e3), ("M", 1e6), ("G", 1e9), ("T", 1e12)] where u[p + n] == nil { u[p + n] = Quantity(v: f * k, d: d) }
            }
        }
        add("m", 1, [1, 0, 0, 0, 0, 0], prefixes: true); add("cm", 0.01, [1, 0, 0, 0, 0, 0]); add("dm", 0.1, [1, 0, 0, 0, 0, 0])
        add("g", 1e-3, [0, 1, 0, 0, 0, 0], prefixes: true); add("t", 1e3, [0, 1, 0, 0, 0, 0])
        add("s", 1, [0, 0, 1, 0, 0, 0], prefixes: true); add("min", 60, [0, 0, 1, 0, 0, 0]); add("h", 3600, [0, 0, 1, 0, 0, 0]); add("j|jour|jours", 86400, [0, 0, 1, 0, 0, 0]); add("an|ans", 31557600, [0, 0, 1, 0, 0, 0])
        add("A", 1, [0, 0, 0, 1, 0, 0], prefixes: true); add("Ah", 3600, [0, 0, 1, 1, 0, 0], prefixes: true); add("K", 1, [0, 0, 0, 0, 1, 0]); add("mol", 1, [0, 0, 0, 0, 0, 1], prefixes: true)
        add("N", 1, [1, 1, -2, 0, 0, 0], prefixes: true); add("Pa", 1, [-1, 1, -2, 0, 0, 0], prefixes: true); add("bar", 1e5, [-1, 1, -2, 0, 0, 0], prefixes: true)
        add("atm", 101325, [-1, 1, -2, 0, 0, 0]); add("mCE", 9806.65, [-1, 1, -2, 0, 0, 0]); add("psi", 6894.757, [-1, 1, -2, 0, 0, 0]); add("mmHg", 133.322, [-1, 1, -2, 0, 0, 0])
        let e = [2.0, 1, -2, 0, 0, 0]
        add("J", 1, e, prefixes: true); add("Wh", 3600, e, prefixes: true); add("cal", 4.184, e, prefixes: true); add("eV", 1.602176634e-19, e, prefixes: true); add("tep", 4.1868e10, e); add("th|thermie", 4.1868e6, e)
        add("W|VA|var|Wc", 1, [2, 1, -3, 0, 0, 0], prefixes: true); add("ch|cv", 735.49875, [2, 1, -3, 0, 0, 0])
        add("V", 1, [2, 1, -3, -1, 0, 0], prefixes: true); add("Ω|ohm", 1, [2, 1, -3, -2, 0, 0], prefixes: true); add("S", 1, [-2, -1, 3, 2, 0, 0], prefixes: true)
        add("F", 1, [-2, -1, 4, 2, 0, 0], prefixes: true); add("H", 1, [2, 1, -2, -2, 0, 0], prefixes: true); add("C", 1, [0, 0, 1, 1, 0, 0], prefixes: true); add("Wb", 1, [2, 1, -2, -1, 0, 0])
        add("T", 1, [0, 1, -2, -1, 0, 0]); add("Hz", 1, [0, 0, -1, 0, 0, 0], prefixes: true)
        add("L|l", 1e-3, [3, 0, 0, 0, 0, 0], prefixes: true); add("cL", 1e-5, [3, 0, 0, 0, 0, 0]); add("ha", 1e4, [2, 0, 0, 0, 0, 0])
        return u
    }()
    /// Unité proposée quand rien n'est demandé.
    private static let natural = ["W", "J", "V", "Ω", "N", "Pa", "F", "H", "C", "T", "Hz", "m", "s", "A", "K", "mol", "S"]

    static func pretty(_ v: Double, _ unit: String) -> String {
        guard v != 0, v.isFinite else { return "\(Calc.format(v, grouping: true)) \(unit)" }
        let e = min(12, max(-12, Int(floor(log10(abs(v)) / 3 + 1e-12)) * 3)), p = [-12: "p", -9: "n", -6: "µ", -3: "m", 0: "", 3: "k", 6: "M", 9: "G", 12: "T"][e]!
        return "\(Calc.format(v / pow(10, Double(e)), grouping: true, digits: min(optI("calc.digits"), 6))) \(p)\(unit)"
    }

    struct Result { let text: String, copy: String, detail: String }
    static func evaluate(_ raw: String) -> Result? {
        var s = raw, target: (String, Quantity)?
        if let r = s.range(of: " en ", options: .backwards) {
            let t = s[r.upperBound...].trimmingCharacters(in: .whitespaces)
            var p = Reader(t); p.bare = true
            guard let q = p.all(), t.first?.isNumber != true else { return nil }
            target = (t, q); s = String(s[..<r.lowerBound])
        }
        var p = Reader(s)
        guard let q = p.all(), p.units > 0, p.operations > 0 || target != nil, q.v.isFinite else { return nil }
        if let (name, t) = target {
            guard zip(q.d, t.d).allSatisfy({ abs($0 - $1) < 1e-9 }) else { return Result(text: "Unités incompatibles", copy: "", detail: "le résultat est en \(symbol(q.d))") }
            let v = q.v / t.v
            Calc.pending = v
            return Result(text: "\(Calc.format(v, grouping: true)) \(name)", copy: Calc.format(v, grouping: false), detail: raw)
        }
        Calc.pending = q.v
        if q.d == none { return Result(text: Calc.format(q.v, grouping: true), copy: Calc.format(q.v, grouping: false), detail: "sans unité") }
        if let t = p.kept(q) { return Result(text: t, copy: t, detail: natural.first { units[$0]!.d == q.d }.map { "\(Calc.format(q.v, grouping: true)) \($0)" } ?? "") }
        if let n = natural.first(where: { units[$0]!.d == q.d }) { let t = pretty(q.v, n); return Result(text: t, copy: t, detail: "\(Calc.format(q.v, grouping: true)) \(n)") }
        if q.d == units["g"]!.d { return Result(text: "\(Calc.format(q.v, grouping: true)) kg", copy: Calc.format(q.v, grouping: false), detail: "") }
        let t = "\(Calc.format(q.v, grouping: true)) \(symbol(q.d))"
        return Result(text: t, copy: t, detail: "unités de base")
    }
    static func symbol(_ d: [Double]) -> String {
        let sup: [Character: Character] = ["0": "⁰", "1": "¹", "2": "²", "3": "³", "4": "⁴", "5": "⁵", "6": "⁶", "7": "⁷", "8": "⁸", "9": "⁹", "-": "⁻", ".": "·"]
        func power(_ e: Double) -> String { let t: String = e == e.rounded() && abs(e) < 1e9 ? String(Int(e)) : String(e); return String(t.map { sup[$0] ?? $0 }) }
        var parts: [String] = []
        for (n, e) in zip(base, d) where e != 0 { parts.append(e == 1 ? n : n + power(e)) }
        return parts.joined(separator: "·")
    }

    /// Même grammaire que les calculs, une unité collée à son nombre.
    struct Reader {
        private let c: [Character]
        private var i = 0
        var operations = 0, units = 0, bare = false
        /// Les unités écrites. `rate` : juste après une barre, comme l'heure de « km/h ».
        private var names: [(name: String, rate: Bool)] = []
        init(_ s: String) { c = Array(s.replacingOccurrences(of: "²", with: "^2").replacingOccurrences(of: "³", with: "^3")).filter { !$0.isWhitespace } }
        mutating func all() -> Quantity? { guard !c.isEmpty, let q = sum(), i == c.count else { return nil }; return q }
        private mutating func take(_ s: String) -> Character? { guard i < c.count, s.contains(c[i]) else { return nil }; i += 1; return c[i - 1] }
        private mutating func sum() -> Quantity? {
            guard var a = product() else { return nil }
            while let o = take("+-−") { guard let b = product(), zip(a.d, b.d).allSatisfy({ abs($0 - $1) < 1e-9 }) else { return nil }; a.v += o == "+" ? b.v : -b.v; operations += 1 }
            return a
        }
        private mutating func product() -> Quantity? {
            guard var a = power() else { return nil }
            while let o = take("*×·./÷") { guard let b = power() else { return nil }; let k = "/÷".contains(o) ? -1.0 : 1; a = Quantity(v: k > 0 ? a.v * b.v : a.v / b.v, d: zip(a.d, b.d).map { $0 + k * $1 }); operations += 1 }
            return a
        }
        private mutating func power() -> Quantity? {
            if take("-−") != nil { return power().map { Quantity(v: -$0.v, d: $0.d) } }
            guard var a = atom() else { return nil }
            while i < c.count, unitAhead() { guard let u = unit() else { return nil }; a = Quantity(v: a.v * u.v, d: zip(a.d, u.d).map(+)) }
            if take("^") != nil { guard let n = number(signed: true) else { return nil }; a = Quantity(v: pow(a.v, n), d: a.d.map { $0 * n }); operations += 1 }
            return a
        }
        private func unitAhead() -> Bool { c[i].isLetter || c[i] == "Ω" || c[i] == "°" }
        private mutating func atom() -> Quantity? {
            if take("(") != nil { guard let q = sum(), take(")") != nil else { return nil }; return q }
            if i < c.count, unitAhead() {
                if c[i...].starts(with: Array("sqrt(")) { i += 5; guard let q = sum(), take(")") != nil else { return nil }; operations += 1; return Quantity(v: q.v.squareRoot(), d: q.d.map { $0 / 2 }) }
                if c[i...].starts(with: Array("pi")) { i += 2; return Quantity(v: .pi, d: none) }
                return bare || i > 0 ? unit() : nil
            }
            return number(signed: false).map { Quantity(v: $0, d: none) }
        }
        /// Nom d'unité le plus long, avec son exposant : m2, m^2, cm3.
        private mutating func unit() -> Quantity? {
            var j = i
            while j < c.count, c[j].isLetter || c[j] == "Ω" || c[j] == "°" { j += 1 }
            guard var u = Quantity.units[String(c[i..<j])] else { return nil }
            names.append((String(c[i..<j]), i > 0 && c[i - 1] == "/"))
            i = j
            units += 1
            if i < c.count, "23".contains(c[i]), i + 1 == c.count || !c[i + 1].isNumber { let n = Double(String(c[i]))!; i += 1; u = Quantity(v: pow(u.v, n), d: u.d.map { $0 * n }) }
            else if i + 1 < c.count, c[i] == "^" { i += 1; guard let n = number(signed: true) else { return nil }; u = Quantity(v: pow(u.v, n), d: u.d.map { $0 * n }) }
            return u
        }
        /// Une énergie électrique se compte en heures : des W pendant des h ou des min donnent des kWh, pas des MJ, et des Wh écrits restent des Wh.
        /// La recherche et la sélection passent toutes deux ici. Nil : l'unité du système international convient.
        func kept(_ q: Quantity) -> String? {
            guard let hour = Quantity.units["Wh"], q.d == hour.d else { return nil }
            func like(_ u: String) -> [String] { names.filter { !$0.rate && Quantity.units[$0.name]?.d == Quantity.units[u]?.d }.map(\.name) }
            let energies = names.map(\.name).filter { $0.hasSuffix("Wh") }
            // « 8 h/j * 30 j » : les jours s'annulent, la durée est en heures.
            let times = names.filter(\.rate).reduce(into: like("s")) { l, r in if let i = l.firstIndex(of: r.name) { l.remove(at: i) } }
            // Des VA fois des h ne sont pas des Wh.
            let power = like("W").filter { !$0.hasSuffix("VA") && !$0.hasSuffix("var") }
            guard !energies.isEmpty || !power.isEmpty && !times.isEmpty else { return nil }
            // Des secondes, des jours ou des joules : l'utilisateur ne compte pas en heures.
            guard times.allSatisfy({ $0 == "h" || $0 == "min" }), like("Wh").allSatisfy({ $0.hasSuffix("Wh") }) else { return nil }
            func size(_ u: String) -> Double { Quantity.units[u]?.v ?? 1 }
            func say(_ u: String) -> String { "\(Calc.format(q.v / size(u), grouping: true)) \(u)" }
            // Des Wh écrits restent des Wh jusqu'à 1 kWh, des MW donnent des MWh, le reste est en kWh.
            let big = power.first { "MGT".contains($0.prefix(1)) }.map { String($0.prefix(1)) + "Wh" }
            let a = abs(q.v), u = energies.max { size($0) < size($1) } ?? big ?? "kWh"
            if a >= 1000 * hour.v, size(u) < 1000 * hour.v { return say("kWh") }
            return a > 0 && a < 0.01 * size(u) ? Quantity.pretty(q.v / hour.v, "Wh") : say(u)
        }
        private mutating func number(signed: Bool) -> Double? {
            var s = ""
            if signed, take("-−") != nil { s = "-" }
            while i < c.count, c[i].isASCII && c[i].isNumber || (c[i] == "," || c[i] == ".") && i + 1 < c.count && c[i + 1].isNumber && !s.contains(".") { s.append(c[i] == "," ? "." : c[i]); i += 1 }
            if i + 1 < c.count, c[i] == "e" || c[i] == "E", c[i + 1].isNumber || c[i + 1] == "-" { s.append("e"); i += 1; repeat { s.append(c[i]); i += 1 } while i < c.count && c[i].isNumber }
            return Double(s)
        }
    }
}

// MARK: - Dates en français

enum When {
    static let months = ["janvier", "fevrier", "mars", "avril", "mai", "juin", "juillet", "aout", "septembre", "octobre", "novembre", "decembre"]
    static let week = ["dimanche", "lundi", "mardi", "mercredi", "jeudi", "vendredi", "samedi"]

    /// « 3 mars », « 12/04/2027 », « demain », « lundi », « dans 3 jours »
    static func day(_ raw: String, from now: Date = Date()) -> Date? {
        let s = Science.low(raw).trimmingCharacters(in: .whitespaces), c = Calendar.current, today = c.startOfDay(for: now)
        if s == "aujourd'hui" || s == "ce soir" { return today }
        if s == "demain" { return c.date(byAdding: .day, value: 1, to: today) }
        if s == "apres-demain" || s == "apres demain" { return c.date(byAdding: .day, value: 2, to: today) }
        if let i = week.firstIndex(where: { s == $0 || s == $0 + " prochain" }) { return c.nextDate(after: today, matching: DateComponents(weekday: i + 1), matchingPolicy: .nextTime) }
        if let m = s.wholeMatch(of: once(/dans\s+(\d{1,5})\s+(jours?|semaines?|mois)/)), let n = Int(m.1) { return c.date(byAdding: m.2 == "mois" ? .month : .day, value: m.2.hasPrefix("s") ? n * 7 : n, to: today) }
        func make(_ d: Int, _ m: Int, _ y: Int?) -> Date? {
            guard (1...31).contains(d), (1...12).contains(m) else { return nil }
            let year = y.map { $0 < 100 ? 2000 + $0 : $0 } ?? c.component(.year, from: now)
            guard let r = c.date(from: DateComponents(year: year, month: m, day: d)), c.component(.day, from: r) == d else { return nil }
            // Sans année, une date déjà passée depuis plus de 6 mois est celle de l'an prochain.
            return y == nil && r < c.date(byAdding: .month, value: -6, to: today)! ? c.date(byAdding: .year, value: 1, to: r) : r
        }
        if let m = s.wholeMatch(of: once(/(\d{1,2})(?:er)?\s+([a-z]+)(?:\s+(\d{4}))?/)), let k = months.firstIndex(where: { $0 == m.2 || (m.2.count >= 3 && $0.hasPrefix(m.2)) }), let d = Int(m.1) { return make(d, k + 1, m.3.flatMap { Int($0) }) }
        if let m = s.wholeMatch(of: once(/(\d{1,2})[\/.-](\d{1,2})(?:[\/.-](\d{2,4}))?/)), let d = Int(m.1), let k = Int(m.2) { return make(d, k, m.3.flatMap { Int($0) }) }
        return nil
    }

    /// Onze jours fériés français, plus le 20 décembre à La Réunion.
    static func holidays(_ y: Int) -> Set<DateComponents> {
        // Pâques, calcul grégorien anonyme.
        let a = y % 19, b = y / 100, c = y % 100, d = b / 4, e = b % 4, f = (b + 8) / 25, g = (b - f + 1) / 3, h = (19 * a + b - d - g + 15) % 30, i = c / 4, k = c % 4, l = (32 + 2 * e + 2 * i - h - k) % 7, m = (a + 11 * h + 22 * l) / 451
        let easter = Calendar.current.date(from: DateComponents(year: y, month: (h + l - 7 * m + 114) / 31, day: (h + l - 7 * m + 114) % 31 + 1))!
        var out = [(1, 1), (5, 1), (5, 8), (7, 14), (8, 15), (11, 1), (11, 11), (12, 25)].map { DateComponents(year: y, month: $0.0, day: $0.1) }
        for n in [1, 39, 50] { out.append(Calendar.current.dateComponents([.year, .month, .day], from: Calendar.current.date(byAdding: .day, value: n, to: easter)!)) }
        if TimeZone.current.identifier == "Indian/Reunion" { out.append(DateComponents(year: y, month: 12, day: 20)) }
        return Set(out)
    }
    static func workdays(_ a: Date, _ b: Date) -> Int {
        let c = Calendar.current
        var d = min(a, b), n = 0, off: [Int: Set<DateComponents>] = [:]
        let end = max(a, b)
        while d <= end, n < 100_000 {
            let k = c.dateComponents([.year, .month, .day], from: d), y = k.year!
            if off[y] == nil { off[y] = holidays(y) }
            if ![1, 7].contains(c.component(.weekday, from: d)), !off[y]!.contains(DateComponents(year: y, month: k.month, day: k.day)) { n += 1 }
            d = c.date(byAdding: .day, value: 1, to: d)!
        }
        return n
    }
}

// MARK: - Éléments

struct Element { let z: Int, symbol: String, name: String, mass: Double, group: Int, period: Int
    /// Masses atomiques standard abrégées ; pour les éléments sans isotope stable, nombre de masse le plus long.
    static let all: [Element] = {
        let raw =
            "H Hydrogène 1.008|He Hélium 4.0026|Li Lithium 6.94|Be Béryllium 9.0122|B Bore 10.81|C Carbone 12.011|N Azote 14.007|O Oxygène 15.999|F Fluor 18.998|Ne Néon 20.180|Na Sodium 22.990|Mg Magnésium 24.305|Al Aluminium 26.982|Si Silicium 28.085|P Phosphore 30.974|S Soufre 32.06|Cl Chlore 35.45|Ar Argon 39.95|K Potassium 39.098|Ca Calcium 40.078|Sc Scandium 44.956|Ti Titane 47.867|V Vanadium 50.942|Cr Chrome 51.996|Mn Manganèse 54.938|Fe Fer 55.845|Co Cobalt 58.933|Ni Nickel 58.693|Cu Cuivre 63.546|Zn Zinc 65.38|Ga Gallium 69.723|Ge Germanium 72.630|As Arsenic 74.922|Se Sélénium 78.971|Br Brome 79.904|Kr Krypton 83.798|Rb Rubidium 85.468|Sr Strontium 87.62|Y Yttrium 88.906|Zr Zirconium 91.224|Nb Niobium 92.906|Mo Molybdène 95.95|Tc Technétium 98|Ru Ruthénium 101.07|Rh Rhodium 102.91|Pd Palladium 106.42|Ag Argent 107.87|Cd Cadmium 112.41|In Indium 114.82|Sn Étain 118.71|Sb Antimoine 121.76|Te Tellure 127.60|I Iode 126.90|Xe Xénon 131.29|Cs Césium 132.91|Ba Baryum 137.33|La Lanthane 138.91|Ce Cérium 140.12|Pr Praséodyme 140.91|Nd Néodyme 144.24|Pm Prométhium 145|Sm Samarium 150.36|Eu Europium 151.96|Gd Gadolinium 157.25|Tb Terbium 158.93|Dy Dysprosium 162.50|Ho Holmium 164.93|Er Erbium 167.26|Tm Thulium 168.93|Yb Ytterbium 173.05|Lu Lutécium 174.97|Hf Hafnium 178.49|Ta Tantale 180.95|W Tungstène 183.84|Re Rhénium 186.21|Os Osmium 190.23|Ir Iridium 192.22|Pt Platine 195.08|Au Or 196.97|Hg Mercure 200.59|Tl Thallium 204.38|Pb Plomb 207.2|Bi Bismuth 208.98|Po Polonium 209|At Astate 210|Rn Radon 222|Fr Francium 223|Ra Radium 226|Ac Actinium 227|Th Thorium 232.04|Pa Protactinium 231.04|U Uranium 238.03|Np Neptunium 237|Pu Plutonium 244|Am Américium 243|Cm Curium 247|Bk Berkélium 247|Cf Californium 251|Es Einsteinium 252|Fm Fermium 257|Md Mendélévium 258|No Nobélium 259|Lr Lawrencium 262|Rf Rutherfordium 267|Db Dubnium 268|Sg Seaborgium 269|Bh Bohrium 270|Hs Hassium 269|Mt Meitnérium 278|Ds Darmstadtium 281|Rg Roentgenium 282|Cn Copernicium 285|Nh Nihonium 286|Fl Flérovium 289|Mc Moscovium 290|Lv Livermorium 293|Ts Tennesse 294|Og Oganesson 294"
        let noble = [2, 10, 18, 36, 54, 86, 118]
        return raw.split(separator: "|").enumerated().map { i, e in
            let p = e.split(separator: " ").map(String.init), z = i + 1, period = noble.firstIndex { z <= $0 }! + 1, last = noble[period - 1], left = last - z
            let group: Int = z == 1 ? 1 : period <= 3 ? (left < 6 ? 18 - left : z - (period == 1 ? 0 : noble[period - 2])) : period <= 5 ? z - noble[period - 2] : { let k = z - noble[period - 2]; return k <= 2 ? k : k <= 17 ? 0 : k - 14 }()
            return Element(z: z, symbol: p[0], name: p[1], mass: Double(p[2])!, group: group, period: period)
        }
    }()
    static let bySymbol = Dictionary(uniqueKeysWithValues: all.map { ($0.symbol, $0) })
}
