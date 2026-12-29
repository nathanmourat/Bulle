import Foundation
import SwiftUI

let scienceOptions = OptGroup(name: "Calculs", symbol: "function", list: [
    num("calc.digits", "Chiffres significatifs", "Nombre maximal de chiffres affichés dans un résultat.", 10, 2...14),
    pick("calc.notation", "Écriture des grands nombres", "L'écriture ingénieur garde un exposant multiple de 3.", ["Automatique", "Scientifique", "Ingénieur"]),
    num("calc.vat", "TVA", "Sert à « 100 HT » et « 120 TTC ». 20 % en métropole, 8,5 % à La Réunion.", 20, 0...30, 0.5, "%"),
    num("calc.kwh", "Prix du kWh", "Sert au coût de l'électricité du Mac et des calculs.", 0.2, 0.05...0.6, 0.005, "€"),
    num("calc.co2", "CO2 du kWh électrique", "En grammes par kWh. Environ 50 en métropole, plus de 500 à La Réunion.", 50, 5...1000, 5, "g"),
])

/// Une réponse affichée dans la recherche.
struct Found { var name: String; var copy: String; var detail: String; var symbol = "equal"; var run: (() -> Void)? = nil }

/// Calculs d'ingénieur tapés en langage courant.
enum Science {
    typealias Rule = (String) -> Found?
    private static let rules: [Rule] = [
        percent, vat, loan, statistics, resistors, association, cutoff, ohm, cable, threePhase, heating, chain, carnot, fluid, reynolds, co2, molar, decibel, bitwise, bases, clock, days, uncertain,
        derivative, integral, equations, matrix, complex, gap, units
    ]

    static func answers(_ raw: String) -> [Found] {
        let s = raw.trimmingCharacters(in: .whitespaces)
        guard s.count > 1, s.count < 300 else { return [] }
        for r in rules { if let f = r(s) { return [f] } }
        let energy = EnergySearch.answers(s)
        return energy.isEmpty ? tools(s) : energy
    }

    static func low(_ s: String) -> String { s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "fr_FR")) }
    static func f(_ v: Double) -> String { Calc.format(v, grouping: true) }
    private static func found(_ v: Double, _ unit: String, _ detail: String) -> Found { Calc.pending = v; return Found(name: f(v) + (unit.isEmpty ? "" : " " + unit), copy: Calc.format(v, grouping: false), detail: detail) }
    static func numbers(_ s: String) -> [Double] { s.matches(of: once(/-?\d+(?:[.,]\d+)?(?:[eE][+-]?\d+)?/)).compactMap { Double(fr: String($0.0)) } }

    /// « R=10k », « C = 100 nF » : valeur avec son préfixe.
    static func named(_ s: String, _ key: String) -> Double? {
        guard let r = try? Regex("(?:^|[\\s,;])\(key)\\s*=\\s*(-?\\d+(?:[.,]\\d+)?(?:e-?\\d+)?)\\s*([pnuµmkKMG]?)", as: (Substring, Substring, Substring).self), let m = s.firstMatch(of: r),
            let v = Double(fr: String(m.output.1))
        else { return nil }
        let k: [String: Double] = ["p": 1e-12, "n": 1e-9, "u": 1e-6, "µ": 1e-6, "m": 1e-3, "k": 1e3, "K": 1e3, "M": 1e6, "G": 1e9]
        return v * (k[String(m.output.2)] ?? 1)
    }

    // MARK: Langage courant

    private static func percent(_ s: String) -> Found? {
        if let m = s.wholeMatch(of: once(/(?i)\+?\s*([\d.,]+)\s*%\s*(?:de|sur)\s*([\d.,\s]+)/)), let p = Double(fr: String(m.1)), let v = Double(fr: String(m.2)) { return found(v * p / 100, "", "\(f(p)) % de \(f(v))") }
        if let m = s.wholeMatch(of: once(/([\d.,\s]+)([+-])\s*([\d.,]+)\s*%/)), let v = Double(fr: String(m.1)), let p = Double(fr: String(m.3)) {
            let k = m.2 == "+" ? 1.0 : -1
            return found(v * (1 + k * p / 100), "", "\(f(v)) \(m.2) \(f(p)) %")
        }
        if let m = s.wholeMatch(of: once(/(?i)(?:evolution|évolution|variation)?\s*de\s*([\d.,\s]+?)\s*(?:à|a)\s*([\d.,\s]+?)\s*(?:en\s*%)?/)), let a = Double(fr: String(m.1)),
            let b = Double(fr: String(m.2)), a != 0
        {
            return found((b / a - 1) * 100, "%", "de \(f(a)) à \(f(b))")
        }
        return nil
    }

    private static func vat(_ s: String) -> Found? {
        guard let m = s.wholeMatch(of: once(/(?i)([\d.,\s]+?)\s*€?\s*(HT|TTC)(?:\s+(?:à|a)?\s*([\d.,]+)\s*%)?/)), let v = Double(fr: String(m.1)) else { return nil }
        let t = m.3.flatMap { Double(fr: String($0)) } ?? optN("calc.vat"), ht = m.2.uppercased() == "HT", r = ht ? v * (1 + t / 100) : v / (1 + t / 100)
        return Found(
            name: "\(String(format: "%.2f", r).replacingOccurrences(of: ".", with: ",")) € \(ht ? "TTC" : "HT")", copy: String(format: "%.2f", r).replacingOccurrences(of: ".", with: ","),
            detail: "TVA \(f(t)) % : \(String(format: "%.2f", abs(r - v)).replacingOccurrences(of: ".", with: ",")) €")
    }

    /// Mensualité d'un prêt, ou valeur d'un placement.
    private static func loan(_ s: String) -> Found? {
        guard let m = low(s).wholeMatch(of: once(/(pret|credit|emprunt|placement|epargne)\s+([\d.,\s]+?)\s*€?\s*(?:sur|pendant)\s*([\d.,]+)\s*(ans?|mois)\s*a\s*([\d.,]+)\s*%/)),
            let c = Double(fr: String(m.2)), let n0 = Double(fr: String(m.3)), let t = Double(fr: String(m.5))
        else { return nil }
        let n = m.4 == "mois" ? n0 : n0 * 12, i = t / 1200
        if ["placement", "epargne"].contains(String(m.1)) { return found((c * pow(1 + t / 100, n / 12) * 100).rounded() / 100, "€", "placé à \(f(t)) % par an, intérêts composés chaque année") }
        let p = i == 0 ? c / n : c * i / (1 - pow(1 + i, -n))
        return found((p * 100).rounded() / 100, "€ par mois", "coût total des intérêts : \(f(((p * n - c) * 100).rounded() / 100)) €, hors assurance")
    }

    private static func statistics(_ s: String) -> Found? {
        guard let m = low(s).wholeMatch(of: once(/(moyenne|stats?|statistiques?|mediane|ecart type)\s*:?\s+(.+)/)) else { return nil }
        let v = numbers(String(m.2).replacingOccurrences(of: ";", with: " "))
        guard v.count > 1, let st = Stats(v) else { return nil }
        let main = m.1 == "mediane" ? st.median : m.1 == "ecart type" ? st.deviation : st.mean
        var r = found(main, "", "n = \(v.count) · moyenne \(f(st.mean)) · écart type \(f(st.deviation)) · médiane \(f(st.median)) · min \(f(st.min)) · max \(f(st.max))")
        r.symbol = "chart.bar"
        return r
    }

    struct Stats {
        let mean, deviation, median, min, max: Double
        init?(_ v: [Double]) {
            guard !v.isEmpty else { return nil }
            let n = Double(v.count), m = v.reduce(0, +) / n, s = v.sorted()
            mean = m; min = s[0]; max = s[s.count - 1]
            deviation = v.count > 1 ? (v.reduce(0) { $0 + ($1 - m) * ($1 - m) } / (n - 1)).squareRoot() : 0
            median = v.count % 2 == 1 ? s[v.count / 2] : (s[v.count / 2 - 1] + s[v.count / 2]) / 2
        }
        /// Droite des moindres carrés : pente, ordonnée à l'origine, R².
        static func fit(_ x: [Double], _ y: [Double]) -> (a: Double, b: Double, r2: Double)? {
            guard x.count == y.count, x.count > 1 else { return nil }
            let n = Double(x.count), mx = x.reduce(0, +) / n, my = y.reduce(0, +) / n
            let sxx = x.reduce(0) { $0 + ($1 - mx) * ($1 - mx) }, sxy = zip(x, y).reduce(0) { $0 + ($1.0 - mx) * ($1.1 - my) }, syy = y.reduce(0) { $0 + ($1 - my) * ($1 - my) }
            guard sxx > 0 else { return nil }
            let a = sxy / sxx
            return (a, my - a * mx, syy == 0 ? 1 : sxy * sxy / (sxx * syy))
        }
    }

    // MARK: Électricité

    private static let bands = ["noir": 0, "marron": 1, "brun": 1, "rouge": 2, "orange": 3, "jaune": 4, "vert": 5, "bleu": 6, "violet": 7, "gris": 8, "blanc": 9]
    private static let tolerances = ["or": 5.0, "argent": 10, "marron": 1, "brun": 1, "rouge": 2, "vert": 0.5, "bleu": 0.25, "violet": 0.1]
    private static func resistors(_ s: String) -> Found? {
        var w = low(s).split(separator: " ").map(String.init)
        if ["resistance", "couleurs"].contains(w.first) { w.removeFirst() }
        guard w.count >= 3, w.count <= 6, w.allSatisfy({ bands[$0] != nil || tolerances[$0] != nil }) else { return nil }
        let digits = w.count >= 5 ? 3 : 2
        var v = 0.0
        for c in w.prefix(digits) { guard let d = bands[c] else { return nil }; v = v * 10 + Double(d) }
        let k = w[digits] == "or" ? 0.1 : w[digits] == "argent" ? 0.01 : bands[w[digits]].map { pow(10, Double($0)) }
        guard let k else { return nil }
        let t = w[safe: digits + 1].flatMap { tolerances[$0] } ?? 20
        return Found(
            name: Quantity.pretty(v * k, "Ω"), copy: Calc.format(v * k, grouping: false),
            detail: "tolérance ± \(f(t)) % : de \(Quantity.pretty(v * k * (1 - t / 100), "Ω")) à \(Quantity.pretty(v * k * (1 + t / 100), "Ω"))", symbol: "minus.plus.batteryblock")
    }

    private static func association(_ s: String) -> Found? {
        guard let m = low(s).wholeMatch(of: once(/(serie|parallele)\s+(condensateurs?\s+)?(.+)/)) else { return nil }
        let v = m.3.split(separator: " ").compactMap { prefixed(String($0)) }
        guard v.count > 1, v.allSatisfy({ $0 > 0 }) else { return nil }
        let cap = m.2 != nil, add = (m.1 == "serie") != cap, r = add ? v.reduce(0, +) : 1 / v.reduce(0) { $0 + 1 / $1 }
        Calc.pending = r
        return Found(name: Quantity.pretty(r, cap ? "F" : "Ω"), copy: Calc.format(r, grouping: false), detail: "\(v.count) \(cap ? "condensateurs" : "résistances") en \(m.1 == "serie" ? "série" : "parallèle")")
    }
    /// « 4k7 », « 10k », « 100n »
    static func prefixed(_ s: String) -> Double? {
        let k: [Character: Double] = ["p": 1e-12, "n": 1e-9, "u": 1e-6, "µ": 1e-6, "m": 1e-3, "k": 1e3, "M": 1e6]
        if let m = s.wholeMatch(of: once(/(\d+)([kM])(\d+)/)), let a = Double("\(m.1).\(m.3)"), let c = m.2.first { return a * k[c]! }
        let t = s.trimmingCharacters(in: CharacterSet(charactersIn: "ΩωohmfFhH,;"))
        if let v = Double(fr: s) ?? Double(fr: t) { return v }
        for (c, f) in k { if let i = s.firstIndex(of: c), let v = Double(fr: String(s[..<i])) { return v * f } }
        return nil
    }

    private static func cutoff(_ s: String) -> Found? {
        guard low(s).hasPrefix("fc ") || low(s).hasPrefix("filtre "), let r = named(s, "R"), r > 0 else { return nil }
        if let c = named(s, "C"), c > 0 {
            return Found(
                name: Quantity.pretty(1 / (2 * .pi * r * c), "Hz"), copy: Calc.format(1 / (2 * .pi * r * c), grouping: false),
                detail: "coupure à -3 dB du filtre RC · τ = \(Quantity.pretty(r * c, "s"))")
        }
        if let l = named(s, "L"), l > 0 { return Found(name: Quantity.pretty(r / (2 * .pi * l), "Hz"), copy: Calc.format(r / (2 * .pi * l), grouping: false), detail: "coupure à -3 dB du filtre RL · τ = \(Quantity.pretty(l / r, "s"))") }
        return nil
    }

    /// Deux grandeurs parmi U, I, R, P donnent les deux autres.
    static func ohmLaw(u: Double?, i: Double?, r: Double?, p: Double?) -> (u: Double, i: Double, r: Double, p: Double)? {
        let o: (Double, Double)? =
            if let u, let i { (u, i) } else if let u, let r, r != 0 { (u, u / r) } else if let i, let r { (i * r, i) } else if let p, let u, u != 0 { (u, p / u) } else if let p, let i, i != 0 {
                (p / i, i)
            } else if let p, let r, r > 0, p >= 0 { ((p * r).squareRoot(), (p / r).squareRoot()) } else { nil }
        guard let (a, b) = o, b != 0 else { return nil }
        return (a, b, a / b, a * b)
    }
    private static func ohm(_ s: String) -> Found? {
        guard low(s).hasPrefix("ohm") else { return nil }
        guard let o = ohmLaw(u: named(s, "U"), i: named(s, "I"), r: named(s, "R"), p: named(s, "P")) else { return nil }
        let t = "U = \(Quantity.pretty(o.u, "V")) · I = \(Quantity.pretty(o.i, "A")) · R = \(Quantity.pretty(o.r, "Ω")) · P = \(Quantity.pretty(o.p, "W"))"
        return Found(name: t, copy: t, detail: "Loi d'Ohm", symbol: "bolt")
    }

    static let sections = [1.5, 2.5, 4, 6, 10, 16, 25, 35, 50, 70, 95, 120, 150, 185, 240, 300]
    /// Résistivités de calcul usuelles (âme chaude) : cuivre 0,0225, aluminium 0,036 Ω·mm²/m. Réactance négligée.
    static func cableSection(current i: Double, length l: Double, drop: Double, volts u: Double, three: Bool, aluminium: Bool, cosPhi: Double = 1) -> (exact: Double, chosen: Double?) {
        let v = three ? u / 3.0.squareRoot() : u, s = (three ? 1 : 2) * (aluminium ? 0.036 : 0.0225) * l * i * cosPhi / (drop / 100 * v)
        return (s, sections.first { $0 >= s && !(aluminium && $0 < 10) })
    }
    private static func cable(_ s: String) -> Found? {
        let t = low(s)
        guard t.hasPrefix("cable ") || t.hasPrefix("section "), let i = t.firstMatch(of: once(/([\d.,]+)\s*a\b/)).flatMap({ Double(fr: String($0.1)) }),
            let l = t.firstMatch(of: once(/([\d.,]+)\s*m\b/)).flatMap({ Double(fr: String($0.1)) })
        else { return nil }
        let tri = t.contains("tri"), u = t.firstMatch(of: once(/([\d.,]+)\s*v\b/)).flatMap { Double(fr: String($0.1)) } ?? (tri ? 400 : 230), d = t.firstMatch(of: once(/([\d.,]+)\s*%/)).flatMap { Double(fr: String($0.1)) } ?? 3
        guard d > 0, u > 0 else { return nil }
        let r = cableSection(current: i, length: l, drop: d, volts: u, three: tri, aluminium: t.contains("alu"))
        return Found(
            name: r.chosen.map { "\(f($0)) mm²" } ?? "Plus de 300 mm²", copy: r.chosen.map(f) ?? "",
            detail:
                "calculé \(Fmt.n(r.exact, 3)) mm² pour \(f(d)) % de chute, \(f(u)) V \(tri ? "triphasé" : "monophasé"), \(t.contains("alu") ? "aluminium" : "cuivre"). Vérifie aussi le courant admissible.",
            symbol: "cable.connector")
    }

    private static func threePhase(_ s: String) -> Found? {
        guard low(s).hasPrefix("tri"), let u = named(s, "U") else { return nil }
        let c = named(s, "cos") ?? 1, k = 3.0.squareRoot()
        guard let i = named(s, "I") ?? named(s, "P").map({ $0 / (k * u * c) }), c > 0, c <= 1 else { return nil }
        let sa = k * u * i, p = sa * c, q = sa * (1 - c * c).squareRoot()
        let t = "P = \(Quantity.pretty(p, "W")) · Q = \(Quantity.pretty(q, "var")) · S = \(Quantity.pretty(sa, "VA")) · I = \(Quantity.pretty(i, "A"))"
        return Found(name: t, copy: t, detail: "Triphasé équilibré, U entre phases, cos φ = \(f(c))", symbol: "bolt.horizontal")
    }

    private static func chain(_ s: String) -> Found? {
        guard let m = low(s).wholeMatch(of: once(/rendements?\s+(.+)/)) else { return nil }
        let p = m.1.matches(of: once(/([\d.,]+)\s*%/)).compactMap { Double(fr: String($0.1)) }
        guard !p.isEmpty else { return nil }
        let e = p.reduce(1) { $0 * $1 / 100 }
        var d = "\(p.count) étage\(p.count > 1 ? "s" : "") · pertes \(f((1 - e) * 100)) %"
        if let w = m.1.firstMatch(of: once(/([\d.,]+)\s*(k?w)\b/)), let v = Double(fr: String(w.1)) {
            let a = v * (w.2 == "kw" ? 1000 : 1); d += " · entrée \(Quantity.pretty(a, "W")) → sortie \(Quantity.pretty(a * e, "W")), \(Quantity.pretty(a * (1 - e), "W")) perdus"
        }
        return found(e * 100, "%", d)
    }

    // MARK: Thermique et fluides

    private static func carnot(_ s: String) -> Found? {
        guard let m = low(s).wholeMatch(of: once(/(carnot|cop)\s+(.+)/)) else { return nil }
        var v = numbers(String(m.2))
        guard v.count >= 2 else { return nil }
        if !m.2.contains("k") { v = v.map { $0 + 273.15 } }
        let h = max(v[0], v[1]), c = min(v[0], v[1])
        guard h > c, c > 0 else { return nil }
        if m.1 == "cop" { return found(h / (h - c), "", "COP maximal en chauffage ; en froid : \(Fmt.n(c / (h - c), 4)). Source \(Fmt.n(c, 5)) K, puits \(Fmt.n(h, 5)) K") }
        return found((1 - c / h) * 100, "%", "rendement maximal entre \(Fmt.n(c, 5)) K et \(Fmt.n(h, 5)) K")
    }

    /// Eau liquide à pression atmosphérique : T °C, ρ, cp J/(kg·K), λ W/(m·K), μ mPa·s.
    static let water: [[Double]] = [[0.01, 999.8, 4220, 0.561, 1.792], [10, 999.7, 4195.5, 0.580, 1.306], [20, 998.2, 4184.4, 0.598, 1.0016], [30, 995.6, 4180.1, 0.615, 0.7972], [40, 992.2, 4179.6, 0.630, 0.6527],
        [50, 988.0, 4181.5, 0.643, 0.5465], [60, 983.2, 4185.1, 0.654, 0.4660], [70, 977.8, 4190.2, 0.663, 0.4035], [80, 971.8, 4196.9, 0.670, 0.3540], [90, 965.3, 4205.3, 0.675, 0.3142], [99.6, 958.6, 4215.7, 0.679, 0.2825]]
    static func waterAt(_ t: Double) -> [Double]? {
        guard let first = water.first, let last = water.last, t >= 0, t <= last[0] else { return nil }
        let x = max(t, first[0]), i = max(1, water.firstIndex { $0[0] >= x } ?? 1), a = water[i - 1], b = water[i], k = (x - a[0]) / (b[0] - a[0])
        return zip(a, b).map { $0 + k * ($1 - $0) }
    }
    /// Air sec à 1 atm : gaz parfait, lois de Sutherland.
    static func airAt(_ t: Double) -> [Double] {
        let k = t + 273.15
        return [t, 101325 / (287.05 * k), 1006, 0.0241 * pow(k / 273.15, 1.5) * (273.15 + 194) / (k + 194), 1.716e-2 * pow(k / 273.15, 1.5) * (273.15 + 110.4) / (k + 110.4)]
    }
    private static func fluid(_ s: String) -> Found? {
        guard let m = low(s).wholeMatch(of: once(/(eau|air)\s+(?:a\s+)?(-?[\d.,]+)\s*°?c?/)), let t = Double(fr: String(m.2)), t > -100, t < 500, let p = m.1 == "eau" ? waterAt(t) : airAt(t) else { return nil }
        let txt = "ρ = \(Fmt.n(p[1], 4)) kg/m³ · cp = \(Fmt.n(p[2], 4)) J/(kg·K) · λ = \(Fmt.n(p[3], 3)) W/(m·K) · μ = \(Fmt.n(p[4], 3)) mPa·s"
        return Found(name: txt, copy: txt, detail: "\(m.1 == "eau" ? "Eau liquide" : "Air sec") à \(f(t)) °C, pression atmosphérique · Pr = \(Fmt.n(p[2] * p[4] / 1000 / p[3], 3))", symbol: "drop")
    }

    private static func reynolds(_ s: String) -> Found? {
        guard low(s).hasPrefix("reynolds"), let v = named(s, "v") ?? named(s, "V"), let d = named(s, "D") ?? named(s, "d") else { return nil }
        let t = low(s).firstMatch(of: once(/(-?[\d.,]+)\s*°?c\b/)).flatMap { Double(fr: String($0.1)) } ?? 20, air = low(s).contains("air")
        guard let p = air ? airAt(t) : waterAt(t) else { return nil }
        let re = p[1] * v * d / (p[4] / 1000)
        return found(re.rounded(), "", "Reynolds, \(air ? "air" : "eau") à \(f(t)) °C : régime \(re < 2300 ? "laminaire" : re < 4000 ? "de transition" : "turbulent") en conduite")
    }

    /// Débit et diamètre d'un circuit de chauffage à eau.
    static func heatingFlow(watts: Double, delta: Double) -> (m3h: Double, mm: Double) {
        let q = watts / (985 * 4185 * delta)
        return (q * 3600, (4 * q / (.pi * 0.7)).squareRoot() * 1000)
    }
    private static func heating(_ s: String) -> Found? {
        guard let m = low(s).wholeMatch(of: once(/chauffage\s+([\d.,]+)\s*(k?w)\s+(?:dt|δt|delta)?\s*([\d.,]+).*/)), let p = Double(fr: String(m.1)), let d = Double(fr: String(m.3)), d > 0 else { return nil }
        let r = heatingFlow(watts: p * (m.2 == "kw" ? 1000 : 1), delta: d), dn = [10.0, 13, 16, 20, 25, 32, 40, 50, 65, 80, 100, 125, 150].first { $0 >= r.mm }
        return Found(name: "\(Fmt.n(r.m3h, 3)) m³/h", copy: Fmt.n(r.m3h, 3), detail: "eau, ΔT \(f(d)) K · diamètre intérieur \(Fmt.n(r.mm, 3)) mm à 0,7 m/s\(dn.map { ", soit \(f($0)) mm ou plus" } ?? "")", symbol: "heater.vertical")
    }

    /// Ordres de grandeur de l'ADEME (Base Empreinte), en kgCO2e par kWh, combustion et amont.
    static let factors: [(String, Double)] = [("gaz", 0.227), ("fioul", 0.324), ("propane", 0.272), ("charbon", 0.385), ("bois", 0.03), ("granules", 0.03), ("essence", 0.314), ("gazole", 0.311)]
    private static func co2(_ s: String) -> Found? {
        guard let m = low(s).wholeMatch(of: once(/co2\s+([\d.,\s]+)\s*(kwh|mwh)\s*(.*)/)), let v = Double(fr: String(m.1)) else { return nil }
        let e = v * (m.2 == "mwh" ? 1000 : 1), k = factors.first { m.3.contains($0.0) }
        return found(e * (k?.1 ?? optN("calc.co2") / 1000), "kg CO2e", k.map { "\($0.0) : \(f($0.1)) kg/kWh, ordre de grandeur ADEME" } ?? "électricité : \(f(optN("calc.co2"))) g/kWh, réglable dans les options")
    }

    // MARK: Chimie

    static func molarMass(_ formula: String) -> Double? {
        let c = Array(formula)
        var i = 0
        func group(_ depth: Int) -> Double? {
            var sum = 0.0
            while i < c.count {
                var part = 0.0
                if c[i] == "(" || c[i] == "[" { i += 1; guard depth < 20, let g = group(depth + 1), i < c.count, c[i] == ")" || c[i] == "]" else { return nil }; i += 1; part = g }
                else if c[i] == ")" || c[i] == "]" { return depth > 0 ? sum : nil }
                else if c[i] == "·" || c[i] == "." { i += 1; var n = ""; while i < c.count, c[i].isNumber { n.append(c[i]); i += 1 }; guard let g = group(depth) else { return nil }; return sum + (Double(n) ?? 1) * g }
                else {
                    guard c[i].isASCII, c[i].isUppercase else { return nil }
                    var e = String(c[i]); i += 1
                    if i < c.count, c[i].isASCII, c[i].isLowercase { e.append(c[i]); i += 1 }
                    guard let m = Element.bySymbol[e]?.mass else { return nil }
                    part = m
                }
                var n = ""
                while i < c.count, c[i].isASCII, c[i].isNumber { n.append(c[i]); i += 1 }
                sum += part * (Double(n) ?? 1)
            }
            return depth == 0 ? sum : nil
        }
        guard !c.isEmpty, let m = group(0), m > 0 else { return nil }
        return m
    }
    private static func molar(_ s: String) -> Found? {
        guard let m = s.wholeMatch(of: once(/(?:M\(|(?i:masse molaire)\s+)([A-Za-z0-9()\[\].·]+?)\)?/)) else { return nil }
        var t = String(m.1)
        if t.filter({ $0 == "(" }).count > t.filter({ $0 == ")" }).count { t += ")" }
        return molarMass(t).map { found(($0 * 1000).rounded() / 1000, "g/mol", "masse molaire de \(t)") }
    }

    // MARK: Nombres

    private static func decibel(_ s: String) -> Found? {
        let t = low(s)
        if let m = t.wholeMatch(of: once(/(-?[\d.,]+)\s*dbm(?:\s+en\s+m?w)?/)), let v = Double(fr: String(m.1)) {
            let w = pow(10, v / 10) / 1000; return Found(name: Quantity.pretty(w, "W"), copy: Calc.format(w, grouping: false), detail: "\(f(v)) dBm")
        }
        if let m = t.wholeMatch(of: once(/(-?[\d.,]+)\s*db(?:\s+en\s+rapport)?/)), let v = Double(fr: String(m.1)) { return found(pow(10, v / 10), "", "rapport de puissance ; en tension : \(Fmt.n(pow(10, v / 20), 5))") }
        if let m = t.wholeMatch(of: once(/(?:rapport\s+)?([\d.,]+)\s+en\s+db/)), let v = Double(fr: String(m.1)), v > 0 { return found(10 * log10(v), "dB", "rapport de puissance ; en tension : \(Fmt.n(20 * log10(v), 5)) dB") }
        return nil
    }

    static func integer(_ s: String) -> Int? {
        let t = s.trimmingCharacters(in: .whitespaces).lowercased().replacingOccurrences(of: "_", with: "")
        return t.hasPrefix("0x") ? Int(t.dropFirst(2), radix: 16) : t.hasPrefix("0b") ? Int(t.dropFirst(2), radix: 2) : t.hasPrefix("0o") ? Int(t.dropFirst(2), radix: 8) : Int(t)
    }
    private static func allBases(_ v: Int) -> String { "déc. \(v) · hex. 0x\(String(v, radix: 16, uppercase: true)) · bin. 0b\(String(v, radix: 2)) · oct. 0o\(String(v, radix: 8))" }
    private static func bases(_ s: String) -> Found? {
        let t = low(s)
        if let m = t.wholeMatch(of: once(/(\S+)\s+en\s+(hex\w*|bin\w*|oct\w*|dec\w*)/)), let v = integer(String(m.1)) {
            let r = m.2.hasPrefix("hex") ? "0x" + String(v, radix: 16, uppercase: true) : m.2.hasPrefix("bin") ? "0b" + String(v, radix: 2) : m.2.hasPrefix("oct") ? "0o" + String(v, radix: 8) : String(v)
            return Found(name: r, copy: r, detail: allBases(v))
        }
        if t.wholeMatch(of: once(/0[xbo][0-9a-f_]+/)) != nil, let v = integer(t) { return Found(name: String(v), copy: String(v), detail: allBases(v)) }
        return nil
    }
    private static func bitwise(_ s: String) -> Found? {
        guard let m = low(s).wholeMatch(of: once(/(\S+)\s*(&|\||<<|>>|\bxor\b|\band\b|\bor\b|\bet\b|\bou\b)\s*(\S+)/)), let a = integer(String(m.1)), let b = integer(String(m.3)) else { return nil }
        let r: Int
        switch m.2 {
        case "&", "and", "et": r = a & b
        case "|", "or", "ou": r = a | b
        case "xor": r = a ^ b
        case "<<": guard (0..<63).contains(b) else { return nil }; r = a << b
        default: guard (0..<63).contains(b) else { return nil }; r = a >> b
        }
        return Found(name: String(r), copy: String(r), detail: allBases(r))
    }

    // MARK: Heures et dates

    static func minutes(_ s: String) -> Int? {
        let t = low(s).replacingOccurrences(of: " ", with: "")
        if let m = t.wholeMatch(of: once(/(\d{1,3})(?:h|:)(\d{2})?(?:min)?/)), let a = Int(m.1) { let b = m.2.flatMap { Int($0) } ?? 0; return b < 60 ? a * 60 + b : nil }
        if let m = t.wholeMatch(of: once(/(\d{1,4})min/)) { return Int(m.1) }
        return nil
    }
    static let zones = [
        "paris": "Europe/Paris", "londres": "Europe/London", "new york": "America/New_York", "los angeles": "America/Los_Angeles", "tokyo": "Asia/Tokyo", "sydney": "Australia/Sydney",
        "dubai": "Asia/Dubai", "montreal": "America/Toronto", "la reunion": "Indian/Reunion", "reunion": "Indian/Reunion", "saint-denis": "Indian/Reunion", "maurice": "Indian/Mauritius",
        "madagascar": "Indian/Antananarivo", "pekin": "Asia/Shanghai", "shanghai": "Asia/Shanghai", "delhi": "Asia/Kolkata", "moscou": "Europe/Moscow", "utc": "UTC", "berlin": "Europe/Berlin",
        "madrid": "Europe/Madrid", "rome": "Europe/Rome", "bruxelles": "Europe/Brussels", "geneve": "Europe/Zurich", "casablanca": "Africa/Casablanca", "dakar": "Africa/Dakar",
        "singapour": "Asia/Singapore", "seoul": "Asia/Seoul", "sao paulo": "America/Sao_Paulo", "mexico": "America/Mexico_City", "chicago": "America/Chicago"
    ]
    private static func clock(_ s: String) -> Found? {
        let t = low(s)
        if let m = t.wholeMatch(of: once(/(.+?)\s*([+-])\s*(.+)/)), let a = minutes(String(m.1)), let b = minutes(String(m.3)) {
            let r = m.2 == "+" ? a + b : a - b, txt = "\(r < 0 ? "-" : "")\(abs(r) / 60) h \(String(format: "%02d", abs(r) % 60))"
            return Found(name: txt, copy: txt, detail: r >= 1440 ? "soit \(r / 1440) j et \(r / 60 % 24) h \(String(format: "%02d", r % 60))" : "\(r) minutes", symbol: "clock")
        }
        guard let m = t.wholeMatch(of: once(/(?:heure|(\d{1,2}(?:h|:)\d{0,2}))\s+(?:a\s+)?(.+?)(?:\s+(?:a|en|vers)\s+(.+))?/)) else { return nil }
        let from = m.3 == nil ? TimeZone.current : zones[String(m.2)].flatMap { TimeZone(identifier: $0) }, to = zones[String(m.3 ?? m.2)].flatMap { TimeZone(identifier: $0) }
        guard let from, let to else { return nil }
        var c = Calendar(identifier: .gregorian)
        c.timeZone = from
        let n = m.1.flatMap { minutes(String($0)) }, date = n.map { c.startOfDay(for: Date()).addingTimeInterval(Double($0) * 60) } ?? Date()
        let fm = DateFormatter(); fm.locale = Locale(identifier: "fr_FR"); fm.timeZone = to; fm.dateFormat = "HH:mm EEEE"
        let r = fm.string(from: date), d = Double(to.secondsFromGMT(for: date) - from.secondsFromGMT(for: date)) / 3600
        return Found(name: r, copy: r, detail: "décalage \(d >= 0 ? "+" : "")\(f(d)) h", symbol: "globe.europe.africa")
    }

    private static func days(_ s: String) -> Found? {
        let t = low(s)
        if let m = t.wholeMatch(of: once(/(?:jours\s+)?(?:du|entre(?:\s+le)?)\s+(.+?)\s+(?:au|et(?:\s+le)?)\s+(.+)/)), let a = When.day(String(m.1)), let b = When.day(String(m.2)) {
            let c = Calendar.current, n = c.dateComponents([.day], from: a, to: b).day ?? 0, w = When.workdays(a, b)
            return Found(name: "\(n) jours", copy: "\(n)", detail: "\(w) jours ouvrés, premier et dernier jour compris, fériés français retirés · \(Fmt.n(Double(n) / 7, 3)) semaines", symbol: "calendar")
        }
        if let m = t.wholeMatch(of: once(/(?:dans|\+)\s*(\d{1,5})\s*(jours?|semaines?|mois|ans?)/)), let n = Int(m.1) {
            let u: Calendar.Component = m.2.hasPrefix("j") ? .day : m.2.hasPrefix("s") ? .day : m.2 == "mois" ? .month : .year
            guard let d = Calendar.current.date(byAdding: u, value: m.2.hasPrefix("s") ? n * 7 : n, to: Date()) else { return nil }
            let r = d.formatted(.dateTime.weekday(.wide).day().month(.wide).year().locale(Locale(identifier: "fr_FR")))
            return Found(name: r, copy: r, detail: "dans \(n) \(m.2)", symbol: "calendar")
        }
        return nil
    }

    // MARK: Mesures, analyse

    /// Écarts-types combinés : chaque « a ± b » est une variable indépendante.
    static func propagate(_ s: String) -> (value: Double, error: Double)? {
        var expr = s.replacingOccurrences(of: "+/-", with: "±"), vars: [(name: String, v: Double, e: Double)] = []
        while let m = expr.firstMatch(of: once(/(\d+(?:[.,]\d+)?(?:[eE]-?\d+)?)\s*±\s*(\d+(?:[.,]\d+)?(?:[eE]-?\d+)?)/)) {
            guard let v = Double(fr: String(m.1)), let e = Double(fr: String(m.2)), vars.count < 12 else { return nil }
            let n = "zz" + String(UnicodeScalar(UInt8(97 + vars.count)))
            vars.append((n, v, e))
            expr.replaceSubrange(m.range, with: "(\(n))")
        }
        guard !vars.isEmpty else { return nil }
        func value(_ change: Int, _ d: Double) -> Double? {
            var p = Calc.Parser(expr)
            for (i, x) in vars.enumerated() { p.extra[x.name] = x.v + (i == change ? d : 0) }
            return p.parse()
        }
        guard let y = value(-1, 0) else { return nil }
        var sum = 0.0
        for (i, x) in vars.enumerated() {
            let h = max(abs(x.v), 1) * 1e-5
            guard let a = value(i, h), let b = value(i, -h) else { return nil }
            sum += pow((a - b) / (2 * h) * x.e, 2)
        }
        return (y, sum.squareRoot())
    }
    private static func uncertain(_ s: String) -> Found? {
        guard s.contains("±") || s.contains("+/-"), let r = propagate(s), r.value.isFinite, r.error.isFinite else { return nil }
        // L'incertitude garde deux chiffres, le résultat la même décimale.
        let d = r.error > 0 ? max(0, 1 - Int(floor(log10(r.error)))) : 4
        let t = "\(String(format: "%.\(min(d, 12))f", r.value)) ± \(String(format: "%.\(min(d, 12))f", r.error))".replacingOccurrences(of: ".", with: ",")
        return Found(name: t, copy: t, detail: "incertitude relative \(Fmt.n(r.value == 0 ? 0 : abs(r.error / r.value) * 100, 3)) % · grandeurs supposées indépendantes", symbol: "plusminus")
    }

    /// Fonction de x écrite à la main, ou nil si elle ne se lit pas.
    static func function(_ s: String, _ name: String = "x") -> ((Double) -> Double)? {
        guard s.contains(name) else { return nil }
        func eval(_ x: Double) -> Double? { var p = Calc.Parser(s); p.extra[name] = x; return p.parse() }
        guard eval(1.2345) != nil else { return nil }
        return { eval($0) ?? .nan }
    }
    static func slope(_ g: (Double) -> Double, _ x: Double) -> Double { let h = max(abs(x), 1) * 1e-3; return (8 * (g(x + h) - g(x - h)) - (g(x + 2 * h) - g(x - 2 * h))) / (12 * h) }
    static func area(_ g: (Double) -> Double, _ a: Double, _ b: Double) -> Double {
        let v = area(g, a, b, 1e-11); return v.isFinite ? v : area(g, a, b, 1e-7)      // fonction très agitée : second essai moins exigeant
    }
    private static func area(_ g: (Double) -> Double, _ a: Double, _ b: Double, _ eps: Double) -> Double {
        // Une borne géante ou une fonction trop agitée demanderait des millions de calculs : mieux vaut aucune réponse qu'une app figée.
        var left = eps < 1e-9 ? 40_000 : 80_000
        func simpson(_ a: Double, _ fa: Double, _ b: Double, _ fb: Double, _ m: Double, _ fm: Double) -> Double { (b - a) / 6 * (fa + 4 * fm + fb) }
        func go(_ a: Double, _ fa: Double, _ b: Double, _ fb: Double, _ m: Double, _ fm: Double, _ whole: Double, _ eps: Double, _ depth: Int) -> Double {
            left -= 2; guard left > 0 else { return .nan }
            let l = (a + m) / 2, r = (m + b) / 2, fl = g(l), fr = g(r), before = simpson(a, fa, m, fm, l, fl), after = simpson(m, fm, b, fb, r, fr), d = before + after - whole
            if depth <= 0 || abs(d) < 15 * eps { return before + after + d / 15 }
            return go(a, fa, m, fm, l, fl, before, eps / 2, depth - 1) + go(m, fm, b, fb, r, fr, after, eps / 2, depth - 1)
        }
        // Coupé en morceaux : un seul point milieu peut tomber sur un zéro et faire croire à une fonction nulle.
        return (0..<16).reduce(0) { s, k in
            let p = a + (b - a) * Double(k) / 16, q = a + (b - a) * Double(k + 1) / 16, m = (p + q) / 2, fp = g(p), fq = g(q), fm = g(m)
            // Précision relative : au-delà de ce que tient un nombre, chercher mieux ne finit jamais.
            return s + go(p, fp, q, fq, m, fm, simpson(p, fp, q, fq, m, fm), max(eps, 1e-13 * abs(q - p) * max(abs(fp), abs(fm), abs(fq))), 16)
        }
    }
    private static func value(_ s: String) -> Double? { var p = Calc.Parser(s); return p.parse() }
    private static func clean(_ v: Double) -> Double { abs(v) < 1e-10 ? 0 : (v * 1e9).rounded() / 1e9 }

    private static func derivative(_ s: String) -> Found? {
        guard let m = s.wholeMatch(of: once(/(?i)d[ée]riv[ée]e?\s+(?:de\s+)?(.+?)\s+(?:en|à)\s+(?:x\s*=\s*)?(\S+)/)), let g = function(String(m.1)), let x = value(String(m.2)) else { return nil }
        let d = slope(g, x)
        return d.isFinite ? found(clean(d), "", "dérivée numérique de \(m.1) en x = \(f(x))") : nil
    }
    private static func integral(_ s: String) -> Found? {
        guard let m = s.wholeMatch(of: once(/(?i)int[ée]gr\w+\s+(?:de\s+)?(.+?)\s+(?:de|entre)\s+(\S+)\s+(?:à|a|et)\s+(\S+)/)), let g = function(String(m.1)), let a = value(String(m.2)), let b = value(String(m.3)) else { return nil }
        let r = area(g, a, b)
        return r.isFinite ? found(clean(r), "", "intégrale numérique de \(m.1) entre \(f(a)) et \(f(b))") : nil
    }

    /// Racines réelles sur [-1000 ; 1000] ; un polynôme de degré 2 est résolu exactement, racines complexes comprises.
    static func roots(_ g: (Double) -> Double) -> (real: [Double], note: String) {
        let y = (-3...3).map { g(Double($0)) }
        if y.allSatisfy(\.isFinite) {
            let third: [Double] = (0..<4).map { (i: Int) -> Double in let a: Double = y[i + 3] - y[i], b: Double = y[i + 2] - y[i + 1]; return a - 3 * b }, scale = (y.map(abs).max() ?? 1) + 1
            let c = y[3], a = (y[4] + y[2]) / 2 - c, b = (y[4] - y[2]) / 2
            if third.allSatisfy({ abs($0) < 1e-9 * scale }), abs(g(7.5) - (a * 56.25 + b * 7.5 + c)) < 1e-7 * (scale + abs(g(7.5))) {
                if abs(a) < 1e-12 * scale { return abs(b) < 1e-12 * scale ? ([], c == 0 ? "vrai pour tout x" : "aucune solution") : ([-c / b], "") }
                let d = b * b - 4 * a * c
                if d < -1e-12 { return ([], "x = \(f(clean(-b / (2 * a)))) ± \(f(clean((-d).squareRoot() / abs(2 * a)))) i") }
                let r = max(d, 0).squareRoot(), q = -(b + (b < 0 ? -r : r)) / 2, u = q == 0 ? 0 : q / a, v = q == 0 ? 0 : c / q
                return (abs(u - v) < 1e-9 ? [u] : [min(u, v), max(u, v)], "")
            }
        }
        var out: [Double] = [], x = -1000.0, fx = g(x)
        while x < 1000, out.count < 8 {
            let step = abs(x) < 20 ? 0.0137 : 0.37, z = x + step, fz = g(z)
            if fx == 0 { out.append(x) }
            else if fx.isFinite, fz.isFinite, fx * fz < 0 {
                var a = x, b = z, fa = fx
                for _ in 0..<80 { let m = (a + b) / 2, fm = g(m); if fa * fm <= 0 { b = m } else { a = m; fa = fm } }
                // Un changement de signe à travers une valeur infinie n'est pas une racine.
                if abs(g(a)) < 1e-3 * (abs(fx) + abs(fz) + 1) { out.append((a + b) / 2) }
            }
            x = z; fx = fz
        }
        return (out, "entre -1000 et 1000")
    }

    /// Système linéaire à autant d'équations que d'inconnues (2 ou 3).
    static func linear(_ eqs: [String]) -> [(String, Double)]? {
        let names = ["x", "y", "z"].filter { n in eqs.contains { $0.contains(n) } }
        guard names.count == eqs.count, (2...3).contains(names.count) else { return nil }
        var m: [[Double]] = []
        for e in eqs {
            let p = e.split(separator: "=").map(String.init)
            guard p.count == 2 else { return nil }
            func at(_ v: [Double]) -> Double? { var q = Calc.Parser("(\(p[0]))-(\(p[1]))"); for (n, x) in zip(names, v) { q.extra[n] = x }; return q.parse() }
            guard let c = at(Array(repeating: 0, count: names.count)) else { return nil }
            var line: [Double] = []
            for k in names.indices { var v = Array(repeating: 0.0, count: names.count); v[k] = 1; guard let y = at(v) else { return nil }; line.append(y - c) }
            guard let check = at(Array(repeating: 2, count: names.count)), abs(check - (2 * line.reduce(0, +) + c)) < 1e-7 * (abs(check) + 1) else { return nil }        // pas linéaire
            m.append(line + [-c])
        }
        let n = names.count
        for i in 0..<n {
            guard let p = (i..<n).max(by: { abs(m[$0][i]) < abs(m[$1][i]) }), abs(m[p][i]) > 1e-12 else { return nil }
            m.swapAt(i, p)
            for r in 0..<n where r != i { let k = m[r][i] / m[i][i]; for c in i...n { m[r][c] -= k * m[i][c] } }
        }
        return names.enumerated().map { ($1, clean(m[$0][n] / m[$0][$0])) }
    }
    private static func equations(_ s: String) -> Found? {
        var t = low(s)
        for w in ["resoudre ", "resous ", "solve "] where t.hasPrefix(w) { t = String(t.dropFirst(w.count)) }
        let eqs = t.replacingOccurrences(of: " et ", with: ";").split(separator: ";").map(String.init)
        if eqs.count > 1 {
            guard let r = linear(eqs) else { return nil }
            let txt = r.map { "\($0.0) = \(f($0.1))" }.joined(separator: " ; ")
            return Found(name: txt, copy: txt, detail: "système de \(eqs.count) équations linéaires", symbol: "x.squareroot")
        }
        let p = t.split(separator: "=").map(String.init)
        guard p.count == 2, t.contains("x"), let g = function("(\(p[0]))-(\(p[1]))") else { return nil }
        let r = roots(g), v = r.real.map { f(clean($0)) }
        if v.isEmpty {
            return Found(
                name: r.note.hasPrefix("x =") || r.note.hasPrefix("vrai") || r.note.hasPrefix("aucune") ? r.note : "Aucune solution trouvée", copy: r.note,
                detail: r.note.hasPrefix("x =") ? "deux solutions complexes" : r.note, symbol: "x.squareroot")
        }
        return Found(name: "x = " + v.joined(separator: " ou "), copy: v.joined(separator: " ; "), detail: "équation résolue \(r.note)", symbol: "x.squareroot")
    }

    // MARK: Matrices

    typealias M = [[Double]]
    static func parseMatrix(_ s: String) -> M? {
        let t = s.trimmingCharacters(in: .whitespaces)
        guard t.hasPrefix("["), t.hasSuffix("]") else { return nil }
        let r = t.dropFirst().dropLast().split(separator: ";").map { $0.split(whereSeparator: { " \t".contains($0) }).map { Double(fr: String($0)) } }
        guard let n = r.first?.count, n > 0, r.allSatisfy({ $0.count == n && !$0.contains { $0 == nil } }) else { return nil }
        return r.map { $0.map { $0! } }
    }
    static func determinant(_ a: M) -> Double? {
        guard a.count == a[0].count else { return nil }
        var m = a, d = 1.0
        for i in m.indices {
            guard let p = (i..<m.count).max(by: { abs(m[$0][i]) < abs(m[$1][i]) }), abs(m[p][i]) > 1e-14 else { return 0 }
            if p != i { m.swapAt(p, i); d = -d }
            d *= m[i][i]
            for r in (i + 1)..<max(m.count, i + 1) { let k = m[r][i] / m[i][i]; for c in i..<m.count { m[r][c] -= k * m[i][c] } }
        }
        return clean(d)
    }
    static func inverse(_ a: M) -> M? {
        let n = a.count
        guard n == a[0].count else { return nil }
        var m = a.enumerated().map { i, r in r + (0..<n).map { $0 == i ? 1.0 : 0 } }
        for i in 0..<n {
            guard let p = (i..<n).max(by: { abs(m[$0][i]) < abs(m[$1][i]) }), abs(m[p][i]) > 1e-12 else { return nil }
            m.swapAt(i, p)
            let k = m[i][i]
            for c in 0..<2 * n { m[i][c] /= k }
            for r in 0..<n where r != i { let q = m[r][i]; for c in 0..<2 * n { m[r][c] -= q * m[i][c] } }
        }
        return m.map { $0.suffix(n).map(clean) }
    }
    static func product(_ a: M, _ b: M) -> M? { a[0].count == b.count ? a.map { r in b[0].indices.map { j in clean(zip(r, b).reduce(0) { $0 + $1.0 * $1.1[j] }) } } : nil }
    private static func text(_ m: M) -> String { "[" + m.map { $0.map(f).joined(separator: "  ") }.joined(separator: " ; ") + "]" }
    private static func matrix(_ s: String) -> Found? {
        guard s.contains("[") else { return nil }
        if let m = s.wholeMatch(of: once(/(?i)(det|inv|transpos[ée]e)\s*\(?\s*(\[.+?\])\s*\)?/)), let a = parseMatrix(String(m.2)) {
            if m.1.lowercased() == "det" { return determinant(a).map { found($0, "", "déterminant \(a.count) × \(a.count)") } }
            if m.1.lowercased() == "inv" {
                return inverse(a).map { Found(name: text($0), copy: text($0), detail: "matrice inverse", symbol: "squareshape.split.3x3") }
                    ?? Found(name: "Matrice non inversible", copy: "", detail: "déterminant nul ou matrice non carrée")
            }
            let t = a[0].indices.map { j in a.map { $0[j] } }
            return Found(name: text(t), copy: text(t), detail: "transposée", symbol: "squareshape.split.3x3")
        }
        if let m = s.wholeMatch(of: once(/(\[.+?\])\s*([*×+-])\s*(\[.+?\])/)), let a = parseMatrix(String(m.1)), let b = parseMatrix(String(m.3)) {
            let r: M? = m.2 == "*" || m.2 == "×" ? product(a, b) : a.count == b.count && a[0].count == b[0].count ? zip(a, b).map { zip($0, $1).map { m.2 == "+" ? $0 + $1 : $0 - $1 } } : nil
            return r.map { Found(name: text($0), copy: text($0), detail: "\($0.count) × \($0[0].count)", symbol: "squareshape.split.3x3") }
                ?? Found(name: "Tailles incompatibles", copy: "", detail: "\(a.count)×\(a[0].count) et \(b.count)×\(b[0].count)")
        }
        return nil
    }

    // MARK: Complexes

    struct C { var re: Double, im: Double
        static func + (a: C, b: C) -> C { C(re: a.re + b.re, im: a.im + b.im) }
        static func - (a: C, b: C) -> C { C(re: a.re - b.re, im: a.im - b.im) }
        static func * (a: C, b: C) -> C { C(re: a.re * b.re - a.im * b.im, im: a.re * b.im + a.im * b.re) }
        static func / (a: C, b: C) -> C { let d = b.re * b.re + b.im * b.im; return C(re: (a.re * b.re + a.im * b.im) / d, im: (a.im * b.re - a.re * b.im) / d) }
        var module: Double { hypot(re, im) }
        var argument: Double { atan2(im, re) }
    }
    static func complexValue(_ s: String) -> C? {
        let c = Array(s.replacingOccurrences(of: "j", with: "i")).filter { $0 != " " }
        var i = 0
        func sum() -> C? { guard var v = product() else { return nil }; while i < c.count, "+-".contains(c[i]) { let o = c[i]; i += 1; guard let r = product() else { return nil }; v = o == "+" ? v + r : v - r }; return v }
        func product() -> C? { guard var v = power() else { return nil }; while i < c.count, "*×/(".contains(c[i]) { let o = c[i]; if o != "(" { i += 1 }; guard let r = power() else { return nil }; v = o == "/" ? v / r : v * r }; return v }
        func power() -> C? {
            guard let v = atom() else { return nil }
            guard i < c.count, c[i] == "^" else { return v }
            i += 1
            var n = ""; while i < c.count, c[i].isNumber || (n.isEmpty && c[i] == "-") { n.append(c[i]); i += 1 }
            guard let e = Double(n) else { return nil }
            let r = pow(v.module, e), a = v.argument * e
            return C(re: r * cos(a), im: r * sin(a))
        }
        func atom() -> C? {
            guard i < c.count else { return nil }
            if c[i] == "-" { i += 1; return atom().map { C(re: -$0.re, im: -$0.im) } }
            if c[i] == "(" { i += 1; guard let v = sum(), i < c.count, c[i] == ")" else { return nil }; i += 1; return v }
            var n = ""
            while i < c.count, c[i].isNumber || ".,".contains(c[i]) { n.append(c[i]); i += 1 }
            if i < c.count, c[i] == "i" { i += 1; return C(re: 0, im: n.isEmpty ? 1 : Double(fr: n) ?? .nan) }
            return Double(fr: n).map { C(re: $0, im: 0) }
        }
        guard let v = sum(), i == c.count, v.re.isFinite, v.im.isFinite else { return nil }
        return v
    }
    private static func complex(_ s: String) -> Found? {
        guard s.wholeMatch(of: once(/[\d\s.,+\-*×\/()^ij]+/)) != nil, s.contains("i") || s.contains("j"), s.contains(where: \.isNumber), let v = complexValue(s) else { return nil }
        let a = clean(v.re), b = clean(v.im), t = b == 0 ? f(a) : "\(a == 0 ? "" : f(a) + (b < 0 ? " - " : " + "))\(a == 0 && b < 0 ? "-" : "")\(abs(b) == 1 ? "" : f(abs(b)))i"
        return Found(name: t, copy: t, detail: "module \(Fmt.n(v.module, 6)) · argument \(Fmt.n(v.argument * 180 / .pi, 6))° (\(Fmt.n(v.argument, 5)) rad)", symbol: "angle")
    }

    /// Un écart de température ne se convertit pas comme une température.
    private static func gap(_ s: String) -> Found? {
        guard let m = low(s).wholeMatch(of: once(/ecart\s+(-?[\d.,]+)\s*°?\s*([cfk])\s+en\s+°?\s*([cfk])/)), let v = Double(fr: String(m.1)) else { return nil }
        let k = (m.2 == "f" ? 5.0 / 9 : 1) / (m.3 == "f" ? 5.0 / 9 : 1)
        return found(v * k, m.3 == "k" ? "K" : "°\(m.3.uppercased())", "écart de température")
    }

    private static func units(_ s: String) -> Found? {
        guard let q = Quantity.evaluate(s) else { return nil }
        return Found(name: q.text, copy: q.copy, detail: q.detail, symbol: "ruler")
    }
}

// MARK: - Grandeurs : les unités suivent tout le calcul
