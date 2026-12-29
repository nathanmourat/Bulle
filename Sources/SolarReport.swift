import Foundation

/// Hypothèses, résultats et formules à coller dans un rapport, et les heures pour un tableur.
enum SolarReport {
    static func place(_ c: SolarCase) -> String {
        let at = trWith("latitude {1}, longitude {2}", Fmt.n(c.lat, 6), Fmt.n(c.lon, 6))
        return c.place.isEmpty ? at : c.place + " (" + at + ")"
    }
    static func text(_ c: SolarCase, _ r: SolarResult, file: String) -> String {
        let b = r.balance, m = r.money, p = c.prices
        func pc(_ v: Double?) -> String { v.map { Fmt.n($0 * 100, 3) + " %" } ?? "?" }
        var l = [tr("Simulation solaire") + " : " + place(c), "", tr("Hypothèses")]
        l.append(
            trWith(
                "Panneaux : {1} kWc, inclinaison {2}°, azimut {3}° (face : {4} ; convention PVGIS, 0 sud et 180 nord), pertes {5} %.", Fmt.n(c.kwc),
                Fmt.n(c.tilt, 3), Fmt.n(c.azimuth, 4), SunPath.side(c.azimuth), Fmt.n(c.loss, 3)))
        l.append(r.hours.source)
        if let u = r.hours.usual { l.append(trWith("Moyenne de PVGIS sur toutes ses années : {1} kWh/kWc.", Fmt.n(u, 4))) }
        l.append(
            c.shape.kind == .file
                ? trWith("Consommation : {1}", file)
                : trWith("Consommation : {1} kWh/an, forme « {2} » simplifiée.", Fmt.n(c.shape.yearly, 6), tr(c.shape.kind.name)))
        if c.shape.moved > 0 {
            l.append(
                trWith(
                    "Usage piloté : {1} kWh par jour à partir de {2} h, pendant {3} h.", Fmt.n(c.shape.moved, 4), Fmt.n(c.shape.from, 4),
                    Fmt.n(c.shape.length, 3)))
        }
        if c.battery > 0 {
            l.append(
                trWith(
                    "Batterie : {1} kWh utiles, rendement aller-retour {2} %, {3} kW au plus.", Fmt.n(c.battery, 4), Fmt.n(c.efficiency, 3), Fmt.n(c.power, 3)
                ))
        }
        l.append(
            trWith(
                "Argent : {1} €/kWc, entretien {2} €/an, achat {3} €/kWh, vente {4} €/kWh, hausse du prix d'achat {5} %/an.", Fmt.n(p.perKwc, 6),
                Fmt.n(p.upkeep, 6), Fmt.n(p.buy, 4), Fmt.n(p.sell, 4), Fmt.n(p.rise, 3)))
        if c.battery > 0 { l.append(trWith("Batterie : {1} €/kWh, remplacée tous les {2} ans.", Fmt.n(p.perKwh, 6), Fmt.n(p.batteryLife, 3))) }
        l.append(trWith("Durée {1} ans, baisse de production {2} %/an, taux d'actualisation {3} %.", Fmt.n(p.years, 3), Fmt.n(p.wear, 3), Fmt.n(p.rate, 3)))
        l += ["", tr("Résultats")]
        l.append(trWith("Production : {1} kWh/an, soit {2} kWh/kWc.", Fmt.n(b.production, 5), Fmt.n(c.kwc > 0 ? b.production / c.kwc : 0, 4)))
        l.append(trWith("Consommation : {1} kWh/an. Achat : {2} kWh/an. Vente : {3} kWh/an.", Fmt.n(b.load, 5), Fmt.n(b.bought, 5), Fmt.n(b.exported, 5)))
        l.append(trWith("Autoconsommation : {1}. Autoproduction : {2}.", pc(b.selfUse), pc(b.selfSupply)))
        if c.battery > 0 {
            l.append(
                trWith(
                    "Sans batterie : autoconsommation {1}, autoproduction {2}. Pertes de la batterie : {3} kWh/an.", pc(r.bare.selfUse),
                    pc(r.bare.selfSupply), Fmt.n(b.lost, 4)))
        }
        l.append(trWith("Investissement : {1} €. Gain la première année : {2} €, avant entretien.", Fmt.n(m.invested, 7), Fmt.n(m.firstGain, 5)))
        l.append(
            trWith(
                "Coût actualisé de l'énergie (LCOE) : {1} €/kWh. Valeur actuelle nette : {2} €.", m.lcoe.map { Fmt.n($0, 4) } ?? "?",
                Fmt.n(m.npv.rounded(), 7)))
        l.append(
            trWith(
                "Temps de retour simple : {1}. Actualisé : {2}.", m.simple.map { trWith("{1} ans", Fmt.n($0, 3)) } ?? tr("jamais"),
                m.discounted.map { trWith("{1} ans", Fmt.n($0, 3)) } ?? tr("pas sur la durée")))
        l += ["", tr("Formules")] + formulas.map { tr($0) }
        return l.joined(separator: "\n")
    }
    static let formulas = [
        "Autoconsommation = (production - vente) / production. Autoproduction = (consommation - achat) / consommation.",
        "Le bilan est fait heure par heure, à l'heure du lieu.",
        "Batterie : le surplus la charge, le manque la décharge. Son rendement est partagé en deux racines carrées, une à la charge, une à la décharge.",
        "LCOE = (I + Σ dépenses(t) / (1 + r)^t) / Σ (énergie(t) / (1 + r)^t), avec énergie(t) = énergie(1) × (1 - d)^(t - 1).",
        "VAN = - I + Σ (gains(t) - dépenses(t)) / (1 + r)^t. Gains : achats évités au prix d'achat, surplus au prix de vente.",
        "Temps de retour simple = I / (gain de la première année - entretien).",
        "Limites : une puissance moyenne par heure lisse les pointes, donc l'autoconsommation réelle est un peu plus basse.",
        "Les ombres proches, les taxes et les aides ne sont pas comptées."
    ]

    static func csv(_ c: SolarCase, _ r: SolarResult) -> String {
        let b = r.balance, zone = c.clock
        func n(_ v: Double) -> String { String(format: "%.4f", v).replacingOccurrences(of: ".", with: ",") }
        var out =
            "\u{feff}"
            + [
                "Heure UTC", "Heure du lieu", "Production (kWh)", "Consommation (kWh)", "Batterie (kWh)", "Charge de la batterie (kWh)", "Achat (kWh)",
                "Vente (kWh)"
            ].map { tr($0) }.joined(separator: ";") + "\n"
        func stamp(_ t: Double) -> String {
            let s = Int(near: t), d = Int((Double(s) / 86_400).rounded(.down)), x = FigureClock.civil(d)
            return "\(FigureClock.two(x.day))/\(FigureClock.two(x.month))/\(x.year) \(FigureClock.hour(s - d * 86_400))"
        }
        for i in b.export.indices {
            let t = r.hours.start + Double(i) * 3600
            out +=
                [
                    stamp(t), stamp(t + Double(zone.secondsFromGMT(for: Date(timeIntervalSince1970: t)))), n(r.pv[i]), n(r.load[i]), n(b.battery[i]),
                    n(b.level[i]), n(b.purchase[i]), n(b.export[i])
                ].joined(separator: ";") + "\n"
        }
        return out
    }
}
