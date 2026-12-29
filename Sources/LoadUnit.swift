import Foundation

/// Ce que mesure la colonne choisie. Un index est un compteur qui ne fait que monter.
enum LoadUnit: Int, CaseIterable, Identifiable {
    case w, kw, mw, gw, milli, wh, kwh, mwh, gwh, mj, gj, indexWh, indexKwh, indexMwh
    var id: Int { rawValue }
    var name: String {
        tr(
            [
                "Puissance en W", "Puissance en kW", "Puissance en MW", "Puissance en GW", "Puissance en mW", "Wh par pas", "kWh par pas", "MWh par pas",
                "GWh par pas", "MJ par pas", "GJ par pas", "Index en Wh", "Index en kWh", "Index en MWh"
            ][rawValue])
    }
    var isIndex: Bool { rawValue >= LoadUnit.indexWh.rawValue }
    /// Une énergie mesurée sur chaque pas de temps.
    var perStep: Bool { !isIndex && rawValue >= LoadUnit.wh.rawValue }
    /// Vers kW, ou vers kWh pour une énergie.
    var factor: Double { [1e-3, 1, 1e3, 1e6, 1e-6, 1e-3, 1, 1e3, 1e6, 1 / 3.6, 1e3 / 3.6, 1e-3, 1, 1e3][rawValue] }
    private var index: LoadUnit? { [.wh: .indexWh, .kwh: .indexKwh, .mwh: .indexMwh][self] }

    // MARK: Proposition

    /// Une proposition d'après l'en-tête, puis d'après les valeurs. L'utilisateur garde le dernier mot.
    struct Guess {
        /// Nil : la colonne mesure autre chose qu'une puissance ou une énergie, donc rien n'est calculé.
        var unit: LoadUnit?
        /// Ce qui a été supposé, à montrer avec les chiffres. Vide : le fichier le dit.
        var doubt = ""
    }
    static func read(_ c: CSVTable.Column) -> Guess {
        let name = CSVUnits.fold(c.name), counter = name.contains("index") || name.contains("cumul")
        // Quatre mois de consommation peuvent monter par hasard ; un relevé de compteur, lui, monte toujours.
        let climbs = climbing(c.values, atLeast: name.contains(/conso|produc|energ/) ? 8 : 3)
        // L'unité de l'en-tête passe avant tout. « [kW] », « kWh PCI », ou un mot du nom : « Énergie_kWh_total ».
        var unit = c.unit == "-" ? "" : CSVUnits.hours(c.unit), found = written(unit)
        if unit.isEmpty {
            let full = CSVUnits.hours(c.name)
            for m in full.matches(of: /\p{L}+/) where m.0 != "w" {
                guard let u = written(String(m.0)) else { continue }
                // « W.m-2 », « kWh/an » : ni des watts, ni des kWh.
                if full[m.range.upperBound...].prefixMatch(of: /\s?(?:\/|[.·⋅*]?\s?k?m[²2⁻\-−])/) != nil { return Guess() }
                (unit, found) = (String(m.0), u)
                break
            }
        }
        if let found {
            guard let i = found.index, counter || climbs else {
                if apparent.contains(unit.lowercased()) {
                    return Guess(unit: found, doubt: trWith("Puissance apparente ({1}) comptée comme une puissance active : cos φ de 1.", unit))
                }
                // « mw » s'écrit pour des milliwatts comme pour des mégawatts.
                return Guess(unit: found, doubt: ["mw", "mwh"].contains(unit) ? trWith("« {1} » est lu en méga, pas en milli.", unit) : "")
            }
            return Guess(unit: i, doubt: counter ? "" : tr("Les valeurs ne font que monter : la colonne est lue comme un index de compteur."))
        }
        // Une colonne nommée « Litres » ou « Tonnes » : son nom est son unité. « Min » reste un minimum,
        // « HP » les heures pleines, « PA » une puissance active.
        let own = name.count > 1 && CSVUnits.row(name) && CSVUnits.tick(name) == nil && !["hp", "pa"].contains(name)
        if !unit.isEmpty || other(name) || own { return Guess() }
        if ["papp", "sinsts"].contains(name) {      // téléinformation du compteur Linky
            return Guess(unit: .w, doubt: trWith("Puissance apparente ({1}) comptée comme une puissance active : cos φ de 1.", "VA"))
        }
        // « Volume (barils) » : quelque chose est écrit à la place de l'unité. Seul un nom qui parle de puissance ou d'énergie laisse supposer des kW.
        let odd = c.name.firstMatch(of: /[\(\[]\s*([^\)\]]*[\p{L}%°€][^\)\]]*?)\s*[\)\]]/).map { String($0.1) }
        if odd != nil, !counter, !name.contains(/puissance|power|energ|papp|conso|produc|charge|load|^p\b/) { return Guess() }
        let top = c.values.lazy.filter(\.isFinite).max() ?? 0
        let u: LoadUnit = counter || climbs && energy(name) ? .indexKwh : energy(name) ? .kwh : top > 50 ? .w : .kw
        if let odd {
            return Guess(unit: u, doubt: trWith("« {1} » n'est pas une unité de puissance ou d'énergie : « {2} » est une supposition.", odd, u.name))
        }
        return Guess(unit: u, doubt: trWith("Aucune unité dans le fichier : « {1} » est une supposition.", u.name))
    }

    private static let apparent: Set<String> = ["va", "kva", "mva"]
    /// L'unité écrite, si c'est une puissance ou une énergie. Une puissance réactive, une puissance crête ou des kWh/m² n'en sont pas.
    private static func written(_ raw: String) -> LoadUnit? {
        let u = String(raw.split(separator: " ").first ?? "")
        // Seule la casse distingue « mW » de « MW ». « mWh » et « mJ » n'ont pas d'entrée : trop petits pour une courbe de charge.
        if ["mWh", "mJ", "mVA"].contains(u) { return nil }
        if u == "mW" { return .milli }
        return [
            "w": .w, "watt": .w, "watts": .w, "kw": .kw, "kilowatt": .kw, "kilowatts": .kw, "mw": .mw, "megawatt": .mw, "megawatts": .mw, "gw": .gw, "kwe": .kw,
            "kwth": .kw, "mwe": .mw, "mwth": .mw, "va": .w, "kva": .kw, "mva": .mw, "wh": .wh, "kwh": .kwh, "kilowattheure": .kwh, "kilowattheures": .kwh,
            "wattheure": .wh, "megawattheure": .mwh, "mwh": .mwh, "gwh": .gwh, "mj": .mj, "gj": .gj
        ][CSVUnits.fold(u)]
    }
    /// Un nom qui annonce une autre grandeur.
    private static func other(_ name: String) -> Bool {
        name.contains(/temperature|\btemp\b|humidit|tension|voltage|\bcourant\b|\bcurrent\b|intensite|vitesse|\bvent\b|\bwind|speed|pression/)
            || name.contains(/pressure/)
            || name.contains(/irradi|rayonn|eclairement|ensoleil/)
            || name.contains(/\bprix\b|\bprice|\bcout\b|\bcost|tarif|\bdebit\b|frequence|frequency|cos ?phi|\bsoc\b|rendement|co2|latitude|longitude|altitude/)
    }
    private static func energy(_ name: String) -> Bool { name.contains(/energie|energy/) }
    /// Un compteur monte souvent et ne redescend presque jamais : une remise à zéro sur cent relevés au plus.
    private static func climbing(_ values: [Double], atLeast least: Int) -> Bool {
        var last = Double.nan, first = Double.nan, up = 0, down = 0, n = 0
        for v in values where v.isFinite {
            if v > last { up += 1 } else if v < last { down += 1 }
            if n == 0 { first = v }
            last = v
            n += 1
        }
        return n >= least && down * 100 <= n && up * 20 >= n && (last > first || down > 0)
    }

    // MARK: Choix de la colonne

    /// La colonne qui ressemble le plus à une consommation : le nom d'abord, puis l'unité. Nil : aucune ne donne une puissance ou une énergie.
    static func column(_ t: CSVTable) -> Int? {
        func score(_ i: Int) -> Int {
            let c = t.columns[i], g = read(c), name = CSVUnits.fold(c.name)
            guard g.unit != nil else { return 0 }
            let sure = g.doubt.isEmpty ? 1 : 0
            if name.contains(/conso|soutir|appel/) { return 8 + sure }
            // Ce que le solaire produit ou ce qu'une batterie échange n'est pas une consommation.
            if name.contains(/produc|produit|\bpv\b|solaire|solar|inject|surplus|vente|batterie|battery/) { return 2 + sure }
            if name.contains(/puissance|power|\bcharge\b|\bload\b|papp|energie|energy|achat/) { return 6 + sure }
            return sure == 1 ? 5 : 1
        }
        return t.plotted.map { ($0, score($0)) }.filter { $0.1 > 0 }.max { ($0.1, -$0.0) < ($1.1, -$1.0) }?.0
    }
}
