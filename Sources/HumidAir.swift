import Foundation

/// Un état d'air humide, par kilogramme d'air sec. Formules ASHRAE (Fundamentals, chapitre 1), mélange de gaz parfaits.
struct HumidAir: Equatable {
    var t = 25.0      // température sèche, °C
    var rh = 50.0      // humidité relative, %
    var p = 101_325.0      // pression, Pa
    var w = 0.0      // kg d'eau par kg d'air sec
    static let range = -60.0...150.0

    init?(_ t: Double, _ rh: Double, pressure p: Double = 101_325) {
        guard Self.range.contains(t), (0...100).contains(rh), (20_000...200_000).contains(p) else { return nil }
        let v = rh / 100 * Self.saturation(t)
        guard v < p * 0.9 else { return nil }      // au-delà, ce n'est plus de l'air
        (self.t, self.rh, self.p) = (t, rh, p)
        w = Self.ratio(v, p)
    }

    /// Pression de vapeur saturante en Pa, Hyland et Wexler (1983) : sur la glace sous 0 °C, sur l'eau au-dessus.
    static func saturation(_ t: Double) -> Double {
        let k = t + 273.15
        if t < 0 {
            let a = -5.6745359e3 / k + 6.3925247 - 9.6778430e-3 * k
            return exp(a + 6.2215701e-7 * k * k + 2.0747825e-9 * k * k * k - 9.4840240e-13 * k * k * k * k + 4.1635019 * log(k))
        }
        return exp(-5.8002206e3 / k + 1.3914993 - 4.8640239e-2 * k + 4.1764768e-5 * k * k - 1.4452093e-8 * k * k * k + 6.5459673 * log(k))
    }
    /// 0,621945 : rapport des masses molaires de l'eau et de l'air sec.
    static func ratio(_ vapour: Double, _ p: Double) -> Double { 0.621945 * vapour / (p - vapour) }
    /// Atmosphère standard, de -500 à 9 000 m.
    static func pressure(altitude z: Double) -> Double { 101_325 * pow(1 - 2.25577e-5 * max(-500, min(9000, z)), 5.2559) }

    /// kJ/kg d'air sec, compté depuis l'air sec et l'eau liquide à 0 °C.
    static func enthalpy(_ t: Double, _ w: Double) -> Double { 1.006 * t + w * (2501 + 1.86 * t) }
    var enthalpy: Double { Self.enthalpy(t, w) }
    /// m³ d'air humide par kg d'air sec.
    var volume: Double { 287.042 * (t + 273.15) * (1 + 1.607858 * w) / p }
    var vapour: Double { rh / 100 * Self.saturation(t) }
    /// Température où la vapeur commence à se condenser : la saturation inversée. Nil pour un air parfaitement sec.
    var dew: Double? {
        let v = vapour
        guard v > Self.saturation(-90) else { return nil }
        return Self.solve(-90, t) { Self.saturation($0) - v }
    }
    /// Température humide (saturation adiabatique), équations 33 et 35 du même chapitre.
    var wet: Double {
        Self.solve(dew ?? -90, t) { x in
            let s = Self.ratio(min(Self.saturation(x), p * 0.99), p)
            let r =
                x >= 0
                ? ((2501 - 2.326 * x) * s - 1.006 * (t - x)) / (2501 + 1.86 * t - 4.186 * x)
                : ((2830 - 0.24 * x) * s - 1.006 * (t - x)) / (2830 + 1.86 * t - 2.1 * x)
            return r - w
        }
    }
    /// Dichotomie sur une fonction croissante.
    static func solve(_ low: Double, _ high: Double, _ f: (Double) -> Double) -> Double {
        var a = low, b = max(low, high)
        for _ in 0..<60 {
            let m = (a + b) / 2
            if f(m) < 0 { a = m } else { b = m }
        }
        return (a + b) / 2
    }

    /// Lignes prêtes à lire : nom, valeur, unité.
    var facts: [(name: String, value: String, unit: String)] {
        let d = dew
        return [
            (d.map { $0 < 0 } == true ? "Point de givre" : "Température de rosée", d.map { Self.one($0) } ?? tr("Aucune"), d == nil ? "" : "°C"),
            ("Température humide", Self.one(wet), "°C"),
            ("Humidité absolue", Fmt.n(w * 1000, 4), "g/kg d'air sec"), ("Enthalpie", Fmt.n(enthalpy, 4), "kJ/kg d'air sec"),
            ("Volume spécifique", Fmt.n(volume, 4), "m³/kg d'air sec"),
            ("Pression de vapeur", Fmt.n(vapour, 4), "Pa")
        ]
    }
    static func one(_ v: Double) -> String { Fmt.n((v * 10).rounded() / 10, 4) }
    var short: String { "\(Fmt.n(t, 4)) °C, \(Fmt.n(rh, 4)) %" }
}

/// Passage d'un état d'air à un autre, à débit d'entrée connu.
struct AirChange {
    let from, to: HumidAir
    let flow: Double      // kg d'air sec par seconde
    /// Le volume se mesure à l'entrée : la masse d'air sec, elle, se conserve.
    init(_ a: HumidAir, _ b: HumidAir, m3h: Double) {
        from = a
        to = b
        flow = max(0, m3h) / 3600 / a.volume
    }
    /// kW reçus par l'air : négatif quand on refroidit.
    var total: Double { flow * (to.enthalpy - from.enthalpy) }
    /// Part due à la température, à l'humidité de sortie. Le reste vient de l'eau : la somme est exactement le total.
    var sensible: Double { flow * (HumidAir.enthalpy(to.t, to.w) - HumidAir.enthalpy(from.t, to.w)) }
    var latent: Double { total - sensible }
    /// Litres d'eau par heure, à 1 kg par litre. Positif : l'air perd de l'eau.
    var water: Double { flow * (from.w - to.w) * 3600 }
    /// Chaleur emportée par les condensats, comprise dans le total (kW).
    var drained: Double { max(0, flow * (from.w - to.w)) * 4.186 * max(0, to.t) }

    /// Température de surface qu'il faudrait à une batterie froide pour suivre la droite entre les deux états. Nil : il faut trop refroidir, puis réchauffer.
    var surface: Double? {
        guard to.t < from.t, to.w < from.w else { return nil }
        let slope = (from.w - to.w) / (from.t - to.t)
        func gap(_ x: Double) -> Double { HumidAir.ratio(HumidAir.saturation(x), from.p) - (to.w + slope * (x - to.t)) }
        var x = to.t
        while x > -20 {
            if gap(x - 0.25) <= 0 { return HumidAir.solve(x - 0.25, x, gap) }
            x -= 0.25
        }
        return nil
    }
    /// Une batterie froide seule suffit-elle ? Sans déshumidification, toujours.
    var needsReheat: Bool { to.t < from.t && to.w < from.w - 1e-6 && surface == nil }
}

// MARK: - Recherche

enum AirText {
    /// « air 28 °C 75 % », « air 28 75 altitude 800 m », « air 30°C 75% -> 24°C 50% pour 500 m3/h pression 950 hPa »
    struct Ask: Equatable {
        var first: HumidAir
        var second: HumidAir?
        var m3h = 0.0
        var altitude: Double?
    }

    static func parse(_ raw: String) -> Ask? {
        guard raw.utf8.count < 160, starts(raw, "air") else { return nil }
        var s = Science.low(raw).replacing(/[\s\u{a0}\u{202f}]+/, with: " ").replacingOccurrences(of: "→", with: "->").replacingOccurrences(
            of: "=>", with: "->")
        guard let head = s.prefixMatch(of: once(/air\s*(?:humide\s*)?:?\s*(?=[-+\d])/)) else { return nil }
        s = String(s[head.range.upperBound...])
        // « 1 000 m3/h » d'abord. Si l'état devient illisible, l'espace séparait deux nombres : « 24 50 500 m3/h ».
        return ask(s, thousands: true) ?? ask(s, thousands: false)
    }
    private static func ask(_ text: String, thousands: Bool) -> Ask? {
        var s = text
        if thousands {
            // L'espace de milliers est retirée devant une unité, comme dans les nombres que Bulle écrit elle-même.
            let joined = s.replacing(/(^|[^\d.,])(\d{1,3}(?: \d{3})+)(?=(?:[.,]\d+)?\s*(?:m3\/|m³\/|l\/s|m\b|hpa\b|mbar\b|pa\b))/) {
                $0.1 + $0.2.replacingOccurrences(of: " ", with: "")
            }
            if joined == s { return nil }
            s = joined
        }
        var p = 101_325.0, altitude: Double?, flow = 0.0
        if let m = s.firstMatch(of: once(/[,;]?\s*(?:a\s+)?(?:altitude|alt\.?)\s*(?:de\s+)?(-?\d{1,5}(?:[.,]\d+)?)\s*(km|m)?\b/)), let v = Double(fr: String(m.1)) {
            altitude = v * (m.2 == "km" ? 1000 : 1)
            guard let z = altitude, (-500...9000).contains(z) else { return nil }
            p = HumidAir.pressure(altitude: z)
            s.removeSubrange(m.range)
        }
        if let m = s.firstMatch(of: once(/[,;]?\s*(?:sous\s+|a\s+)?(?:pression|p)\s*=?\s*(?:de\s+)?(\d{1,7}(?:[.,]\d+)?)\s*(hpa|mbar|kpa|bar|pa)\b/)),
            let v = Double(fr: String(m.1))
        {
            p = v * (["hpa": 100, "mbar": 100, "kpa": 1000, "bar": 100_000][String(m.2)] ?? 1)
            altitude = nil
            s.removeSubrange(m.range)
        }
        if let m = s.firstMatch(of: once(/[,;]?\s*(?:pour|a|avec|debit)?\s*(\d{1,9}(?:[.,]\d+)?)\s*(m3\/h|m³\/h|m3\/s|m³\/s|l\/s)/)),
            let v = Double(fr: String(m.1))
        {
            flow = v * (m.2.hasSuffix("/h") ? 1 : m.2 == "l/s" ? 3.6 : 3600)
            s.removeSubrange(m.range)
        }
        let parts = s.components(separatedBy: "->")
        guard parts.count <= 2, let a = state(parts[0], p) else { return nil }
        guard parts.count == 2 else { return Ask(first: a, altitude: altitude) }
        guard let b = state(parts[1], p) else { return nil }
        return Ask(first: a, second: b, m3h: flow, altitude: altitude)
    }
    /// « 28 °C 75 % », « 28 75 », « 28°C, 75% HR »
    private static func state(_ s: String, _ p: Double) -> HumidAir? {
        guard
            let m = s.wholeMatch(
                of:
                    /\s*([-+]?\d{1,3}(?:[.,]\d{1,3})?)\s*(?:°\s*c?|c|degres?)?\s*(?:[,;\/]|et|a)?\s+?(\d{1,3}(?:[.,]\d{1,3})?)\s*%?\s*(?:hr|rh|d'humidite)?\s*/
            ) ?? s.wholeMatch(of: once(/\s*([-+]?\d{1,3}(?:[.,]\d{1,3})?)\s*(?:°\s*c?|c)\s*(\d{1,3}(?:[.,]\d{1,3})?)\s*%?\s*(?:hr|rh|d'humidite)?\s*/)),
            let t = Double(fr: String(m.1).replacingOccurrences(of: "+", with: "")), let rh = Double(fr: String(m.2))
        else { return nil }
        return HumidAir(t, rh, pressure: p)
    }
    /// Sortie rapide, sans expression régulière : appelée à chaque lettre tapée.
    static func starts(_ s: String, _ word: StaticString) -> Bool {
        var a = s.utf8.makeIterator(), k = 0
        while k < word.utf8CodeUnitCount {
            guard let c = a.next(), c | 32 == word.utf8Start[k] else { return false }
            k += 1
        }
        guard let next = a.next() else { return false }
        return next == 32 || next == 58 || next == 43 || next == 45 || next == 0xC2 || (48...57).contains(next)
    }

    static func answers(_ raw: String) -> [Found] {
        guard let q = parse(raw) else { return [] }
        let a = q.first, site = place(q)
        guard let b = q.second else {
            let l = a.facts
            let name = trWith("Rosée {1}, humide {2} °C, {3} g/kg", l[0].value + (l[0].unit.isEmpty ? "" : " °C"), l[1].value, l[2].value)
            return [
                Found(
                    name: name, copy: AirReport.one(a, q.altitude),
                    detail: trWith("{1} kJ/kg et {2} m³/kg d'air sec, {3}. Entrée pour copier", l[3].value, l[4].value, site), symbol: "humidity"),
                Found(name: tr("Diagramme de l'air humide"), copy: "", detail: a.short, symbol: "chart.dots.scatter") { AirBoard.show(q) }
            ]
        }
        let c = AirChange(a, b, m3h: q.m3h > 0 ? q.m3h : 1000), per = q.m3h > 0 ? "" : " " + tr("pour 1 000 m³/h")
        return [
            Found(
                name: AirReport.headline(c) + per, copy: AirReport.two(c, q), detail: AirReport.detail(c) + ", " + site,
                symbol: c.total < 0 ? "snowflake" : "flame"),
            Found(name: tr("Diagramme de l'air humide"), copy: "", detail: a.short + " → " + b.short, symbol: "chart.dots.scatter") { AirBoard.show(q) }
        ]
    }
    static func place(_ q: Ask) -> String {
        q.altitude.map { trWith("à {1} m d'altitude", Fmt.n($0, 5)) } ?? trWith("sous {1} hPa", Fmt.n(q.first.p / 100, 5))
    }
}

/// Textes à copier dans un rapport, avec les formules.
enum AirReport {
    /// L'eau, l'enthalpie et le volume, tels que Bulle les calcule.
    static var formulas: String {
        tr("Formules ASHRAE (Fundamentals, chapitre 1), gaz parfaits. Saturation : Hyland et Wexler.")
            + "\nw = 0,621945 pv / (p - pv) ; h = 1,006 T + w (2501 + 1,86 T) ; v = 287,042 (T + 273,15) (1 + 1,607858 w) / p"
    }
    static func one(_ a: HumidAir, _ altitude: Double?) -> String {
        let place = altitude.map { trWith(" ({1} m d'altitude)", Fmt.n($0, 5)) } ?? ""
        return
            ([tr("Air humide") + " : " + a.short + ", \(Fmt.n(a.p / 100, 6)) hPa" + place]
            + a.facts.map { "\(tr($0.name)) : \($0.value) \(tr($0.unit))".trimmingCharacters(in: .whitespaces) } + [formulas]).joined(separator: "\n")
    }
    static func kw(_ v: Double) -> String { Fmt.n(abs(v), 3) + " kW" }
    static func headline(_ c: AirChange) -> String {
        abs(c.total) < 1e-9 ? tr("Aucun échange de chaleur") : trWith(c.total < 0 ? "Froid à fournir : {1}" : "Chaleur à fournir : {1}", kw(c.total))
    }
    static func detail(_ c: AirChange) -> String {
        func side(_ v: Double) -> String { kw(v) + (abs(v) < 1e-9 ? "" : v < 0 ? " " + tr("retirés") : " " + tr("apportés")) }
        let water = abs(c.water) < 1e-6 ? tr("eau inchangée") : trWith(c.water > 0 ? "condensats {1} L/h" : "eau à ajouter {1} L/h", Fmt.n(abs(c.water), 3))
        return trWith("Sensible {1}, latent {2}", side(c.sensible), side(c.latent)) + ", " + water
    }
    static func two(_ c: AirChange, _ q: AirText.Ask) -> String {
        var l = [
            one(c.from, q.altitude).components(separatedBy: "\n").dropLast(2).joined(separator: "\n"),
            "→ " + one(c.to, q.altitude).components(separatedBy: "\n").dropLast(2).joined(separator: "\n")
        ]
        l.append(trWith("Débit : {1} m³/h à l'entrée, soit {2} kg d'air sec par heure", Fmt.n(c.flow * 3600 * c.from.volume, 6), Fmt.n(c.flow * 3600, 5)))
        l.append(headline(c))
        l.append(detail(c))
        if c.drained > 0 { l.append(trWith("Dont {1} emportés par les condensats", kw(c.drained))) }
        l.append(tr("Total = masse d'air sec × (h2 - h1). Sensible = masse × (1,006 + 1,86 w2) (T2 - T1). Latent = le reste."))
        l.append(formulas)
        return l.joined(separator: "\n")
    }
}

// MARK: - Échangeur, méthode du nombre d'unités de transfert

enum Exchanger {
    enum Kind: String, CaseIterable { case counter = "contre-courant", parallel = "co-courant", shell = "calandre", cross = "courants croisés" }
    /// Efficacité (0 à 1). `c` : rapport des débits de capacité, de 0 (condenseur, évaporateur) à 1.
    static func efficiency(_ k: Kind, ntu n: Double, ratio c: Double) -> Double {
        if c < 1e-9 { return 1 - exp(-n) }
        switch k {
        case .parallel: return (1 - exp(-n * (1 + c))) / (1 + c)
        case .counter:
            if abs(1 - c) < 1e-9 { return n / (1 + n) }
            let e = exp(-n * (1 - c))
            return (1 - e) / (1 - c * e)
        case .shell:
            let r = (1 + c * c).squareRoot(), e = exp(-n * r)
            return e >= 1 ? 0 : 2 / (1 + c + r * (1 + e) / (1 - e))
        case .cross: return 1 - exp(pow(n, 0.22) / c * (exp(-c * pow(n, 0.78)) - 1))
        }
    }
    static let formulas: [Kind: String] = [
        .counter: "ε = (1 - exp(-NUT (1 - Cr))) / (1 - Cr exp(-NUT (1 - Cr))) ; si Cr = 1, ε = NUT / (1 + NUT)",
        .parallel: "ε = (1 - exp(-NUT (1 + Cr))) / (1 + Cr)",
        .shell: "ε = 2 / (1 + Cr + √(1 + Cr²) (1 + exp(-NUT √(1 + Cr²))) / (1 - exp(-NUT √(1 + Cr²)))), une passe côté calandre",
        .cross: "ε ≈ 1 - exp(NUT^0,22 / Cr (exp(-Cr NUT^0,78) - 1)), deux fluides non brassés"
    ]
    /// « échangeur contre-courant NUT 2 Cr 0,5 »
    static func answers(_ raw: String) -> [Found] {
        guard raw.utf8.count < 120, let f = raw.utf8.first, f == 0xC3 || f | 32 == 101 else { return [] }
        let s = Science.low(raw)
        guard s.hasPrefix("echangeur "), let n = s.firstMatch(of: once(/\b(?:nut|ntu)\s*=?\s*(\d{1,4}(?:[.,]\d{1,6})?)/)).flatMap({ Double(fr: String($0.1)) }),
            n <= 1000
        else { return [] }
        let c = s.firstMatch(of: once(/\b(?:cr|c\*|rapport)\s*=?\s*(\d(?:[.,]\d{1,6})?)/)).flatMap { Double(fr: String($0.1)) }
        guard let c, c <= 1 else { return [] }
        let k: Kind = s.contains(/co[- ]?courant|parallele/) ? .parallel : s.contains(/croise/) ? .cross : s.contains(/calandre|tubes/) ? .shell : .counter
        let e = efficiency(k, ntu: n, ratio: c), text = Fmt.n(e * 100, 4) + " %"
        let formula = tr(formulas[k] ?? "")
        return [
            Found(
                name: trWith("Efficacité : {1}", text),
                copy: trWith("Échangeur à {1}, NUT = {2}, Cr = {3} : efficacité {4}", tr(k.rawValue), Fmt.n(n), Fmt.n(c), text) + "\n" + formula,
                detail: "\(tr(k.rawValue).capitalized) · \(formula)", symbol: "arrow.left.arrow.right")
        ]
    }
}
