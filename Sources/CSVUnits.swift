import Foundation

/// Unités écrites dans un en-tête, et ce qu'elles valent pour un temps écoulé.
enum CSVUnits {
    static func fold(_ s: String) -> String { s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "fr_FR")) }
    static func bare(_ s: String) -> String { s.trimmingCharacters(in: CharacterSet(charactersIn: "[]() ")) }

    private static let known: Set<String> = [
        "ms", "µs", "us", "ns", "min", "mn", "sec", "hr", "mv", "kv", "ma", "ka", "kw", "mw", "gw", "wh", "kwh", "mwh", "gwh", "va", "kva", "mva", "var",
        "kvar", "hz", "khz", "mhz", "bar", "mbar", "pa", "hpa", "kpa", "mpa", "mm", "cm", "km", "kg", "mg", "ml", "ohm", "ω", "nm", "rpm", "kj", "mj", "gj",
        "deg", "db", "lux", "lx", "ppm", "ppb", "ah", "mah", "varh", "kvarh", "vah", "kvah", "kwc", "kwp", "wc", "wp", "eur", "cv", "ch", "hp", "watt",
        "watts", "kilowatt", "kilowatts", "volt", "volts", "ampere", "amperes", "-", "m3", "nm3", "dm3", "cm3", "litre", "litres", "hl", "tonne",
        "tonnes", "kn", "rad", "bars", "degc", "kcal"
    ]
    /// Une lettre seule n'est une unité que dans sa casse : « G(i) » n'est pas en ampères, « x(n) » n'est pas en newtons.
    private static let letters: Set<String> = ["A", "V", "W", "K", "N", "J", "C", "F", "T", "s", "h", "j", "m", "g", "l", "L"]
    /// Écrites à la fin du nom sans parenthèses. Une lettre seule n'en fait pas partie, sauf W : « Voie A » n'est pas en ampères.
    static let ends: Set<String> = [
        "W", "kW", "MW", "GW", "mW", "Wh", "kWh", "MWh", "GWh", "VA", "kVA", "kvar", "Hz", "kHz", "°C", "%", "bar", "Pa", "hPa", "ms", "mV", "mA", "rpm", "kwh",
        "kw", "wh", "w", "W/m²", "W/m2", "m/s", "m3", "m³", "m3/h", "m³/h", "L/h", "L/min", "litres", "kg", "tonnes", "kN", "N.m", "rad", "mm", "cm", "km"
    ]
    private static let common: Set<String> = [
        "s", "h", "v", "a", "w", "k", "m", "g", "l", "n", "j", "%", "°", "°c", "m/s", "km/h", "l/h", "l/s", "m3/h", "m³/h", "w/m2", "w/m²", "wh/m2", "wh/m²",
        "kwh/m2", "kwh/m²", "tr/min", "€", "€/kwh"
    ]
    /// Case d'une ligne qui ne contient que des unités, sous les noms. « Heure » ou « Jours » y seraient des noms.
    static func row(_ s: String) -> Bool { common.contains(bare(s).lowercased()) || known.contains(bare(s).lowercased()) }
    /// « kW.h », « kW·h », « kW h », « kW-hr » et « kW heures » sont des kWh, pas des kW. « kilowatt-heures » devient « kilowattheure ».
    static func hours(_ s: String) -> String {
        s.replacing(/([Ww])[.·⋅*\-\s]?[Hh](?:r?s?|eures?|ours?)(?![\p{L}\d])/) { $0.1 + "h" }
            .replacing(/([Ww][Aa][Tt][Tt])[Ss]?[.·⋅*\-\s]?(?:[Hh]eures?|[Hh]ours?)(?!\p{L})/) { $0.1 + "heure" }
    }
    /// « N.m », « W.m-2 », « m.s-1 » : des unités multipliées, chacune avec sa puissance.
    private static func product(_ u: String) -> Bool {
        let l = u.split { ".·⋅".contains($0) }
        return l.count > 1
            && l.allSatisfy {
                let w = String($0.prefix(while: \.isLetter))
                return (letters.contains(w) || known.contains(w.lowercased())) && $0.dropFirst(w.count).allSatisfy { "0123456789-−⁻¹²³".contains($0) }
            }
    }
    /// Texte entre parenthèses à la fin d'un nom : une unité, ou autre chose.
    static func valid(_ raw: String) -> Bool {
        let u = hours(bare(raw))
        if product(u) { return true }
        if letters.contains(u) || known.contains(u.lowercased()) || tick(u) != nil { return true }
        if u.contains(where: { "%°€$²³".contains($0) }) { return true }
        // « m/s », « tr/min », mais pas « oui/non » ni « 0/1 »
        if u.contains("/") { return u.split(separator: "/").contains { letters.contains(String($0)) || known.contains($0.lowercased()) } }
        // « kWh PCI », « kg CO2 »
        guard let first = u.split(separator: " ").first, first.count < u.count, first.count > 1 else { return false }
        return known.contains(first.lowercased())
    }

    // MARK: Temps écoulé

    /// Unités proposées à l'utilisateur, du plus court au plus long.
    static let ticks: [(name: String, seconds: Double)] = [
        ("µs", 1e-6), ("ms", 1e-3), ("secondes", 1), ("minutes", 60), ("heures", 3600), ("jours", 86_400)
    ]
    private static let times: [String: Double] = {
        var out: [String: Double] = [:]
        for (names, v) in [
            ("ns", 1e-9), ("us usec microseconde microsecondes microseconds", 1e-6), ("ms msec milliseconde millisecondes milliseconds", 1e-3),
            ("s sec secs seconde secondes second seconds", 1), ("mn min mins minute minutes", 60), ("h hr hrs heure heures hour hours", 3600),
            ("j jr jour jours d day days", 86_400)
        ] { for n in names.split(separator: " ") { out[String(n)] = v } }
        return out
    }()
    /// Secondes dans une unité écrite. Les deux signes micro (µ et μ) valent « u ».
    static func tick(_ unit: String) -> Double? {
        let u = fold(bare(unit)).replacingOccurrences(of: "\u{b5}", with: "u").replacingOccurrences(of: "\u{3bc}", with: "u")
        return times[u.replacingOccurrences(of: ".", with: "")]
    }
    /// L'unité d'une colonne de temps : la sienne, sinon le dernier mot de son nom (« time_ms », « Temps en heures », « Minutes »).
    /// `written` : quelque chose est écrit à la place d'une unité, même si Bulle ne le comprend pas.
    static func time(name: String, unit: String) -> (seconds: Double?, written: Bool) {
        if !unit.isEmpty, unit != "-" { return (tick(unit), true) }
        if let m = name.firstMatch(of: /[\(\[]\s*([^\)\]]*?)\s*[\)\]]\s*$/) { return (tick(String(m.1)), true) }
        let words = name.split(whereSeparator: { "_ -".contains($0) })
        guard let last = words.last, let v = tick(String(last)), words.count > 1 || last.count > 1 else { return (nil, false) }
        return (v, true)
    }

    // MARK: Heure universelle

    /// Décalage écrit dans le nom d'une colonne de dates : « Heure UTC », « time_utc », « Heure (UTC+4) ». Nil : rien n'est dit.
    static func offset(_ name: String) -> Int? {
        let s = fold(name).replacingOccurrences(of: "\u{2212}", with: "-")
        guard let m = s.firstMatch(of: /(?:^|[^a-z])(?:utc|gmt|tu)(?![a-z])\s*(?:([+-])\s*(\d{1,2})(?::?(\d{2}))?)?/) else { return nil }
        guard let sign = m.1, let h = m.2.flatMap({ Int($0) }), h <= 14 else { return 0 }
        let min = m.3.flatMap { $0 }.flatMap { Int($0) } ?? 0
        return (sign == "-" ? -1 : 1) * (h * 3600 + min * 60)
    }

    // MARK: PVGIS

    /// Unités de PVGIS, données au bas de ses fichiers et absentes de ses en-têtes.
    static func pvgis(_ name: String) -> String {
        switch name {
        case "P": "W"
        case "H_sun", "WD10m": "°"
        case "T2m": "°C"
        case "WS10m": "m/s"
        case "RH": "%"
        case "SP": "Pa"
        default: name.wholeMatch(of: /(G|Gb|Gd|Gr|IR)\([a-z]\)/) == nil ? "" : "W/m²"
        }
    }
}
