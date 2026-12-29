#if DEBUG
import AppKit

/// Essais des choix de lecture : ce que Bulle retient quand un fichier est ambigu, ce qu'elle en dit, et ce que l'utilisateur peut changer.
/// Valeurs attendues posées à la main ou refaites en Python.
enum TestsEnergyChoices {
    private static func read(_ s: String, _ w: CSVWish = CSVWish()) -> CSVTable? { CSVRead.read(Data(s.utf8), w) }
    private static func at(_ y: Int, _ m: Int, _ d: Int, _ h: Double = 0) -> Double { TestsEnergyReading.at(y, m, d, h) }
    private static func stamp(_ t: Double) -> String { TestsEnergyReading.stamp(t) }
    /// Une mesure par heure à partir du 20 janvier 2026.
    private static func file(_ head: String, _ rows: [String]) -> String {
        "Date;" + head + "\n" + rows.enumerated().map { stamp(at(2026, 1, 20, Double($0.offset))) + ";" + $0.element }.joined(separator: "\n")
    }
    static func run() {
        signs()
        dates()
        times()
        names()
        gaps()
        measured()
        kept()
    }

    private static func signs() {
        let comma = CSVSigns.comma, dot = CSVSigns.dot
        for (s, d, v) in [("-0,532", dot, -0.532), ("+0,532", dot, 0.532), ("1234,567", dot, 1234.567), ("-1,234", dot, -1234), ("0.125", comma, 0.125)] {
            Tests.near(CSVBytes.value(s, d), v, 1e-12, "case « \(s) »")
        }
        // Une colonne : ses valeurs, et si le choix est annoncé.
        func one(_ name: String, _ rows: [String], _ want: [Double], unsure: Bool) {
            let t = read(file("P (kW)", rows))
            Tests.same(t?.columns.first?.values, want, name)
            Tests.same(t?.unsure, unsure, name + " : annoncé si rien ne le prouve")
            Tests.same(t?.notes.isEmpty, !unsure, name + " : remarque")
        }
        one("une décimale plus loin tranche", ["1,532", "2,104", "2,1"], [1.532, 2.104, 2.1], unsure: false)
        one("nombres de quatre chiffres d'un bloc", ["1532", "2,104", "2,250"], [1532, 2.104, 2.25], unsure: false)
        one("trois décimales partout", ["1,532", "2,104", "0"], [1.532, 2.104, 0], unsure: true)
        one("entiers voisins des décimales", ["2", "1,532", "3", "2,876"], [2, 1.532, 3, 2.876], unsure: true)
        one("point à trois décimales", ["48.850", "48.851", "48.852"], [48.85, 48.851, 48.852], unsure: true)
        one("milliers en deux groupes", ["1.234.567", "1.234", "987"], [1_234_567, 1234, 987], unsure: false)
        // Le choix de l'utilisateur l'emporte, et la remarque s'en va.
        let s = file("P (kW)", ["1,532", "2,104", "0"]), other = read(s, CSVWish(decimal: dot))
        Tests.same(read(s)?.twoWays, comma, "signe retenu, à montrer")
        Tests.same(other?.columns.first?.values, [1532, 2104, 0], "point décimal imposé")
        Tests.same([other?.notes.count, other.flatMap { $0.twoWays.map(Int.init) }], [0, Int(dot)], "point décimal imposé : plus de remarque, choix toujours offert")
        // Deux conventions dans un fichier : chaque colonne garde la sienne quand elle le prouve.
        let two = read(file("P (kW);Lat", ["1,5;48.85", "1,532;48.853", "1,6;48.9"]))
        Tests.same(two?.columns.map(\.values), [[1.5, 1.532, 1.6], [48.85, 48.853, 48.9]], "virgule et point, chacun sa colonne")
        Tests.same(two?.unsure, false, "virgule et point : tout est prouvé")
        // Le séparateur sert deux fois : 1,5 devient deux colonnes. Impossible à deviner, donc dit.
        let twice = read("Date,P (kW)\n" + (0..<6).map { stamp(at(2026, 1, 20, Double($0))) + ",1,5" }.joined(separator: "\n"))
        Tests.same(twice?.notes.first?.contains("décimale"), true, "virgule qui sert deux fois : signalée")
    }

    private static func dates() {
        func days(_ l: [String], _ sep: String = ";") -> CSVTable? { read("Date\(sep)kWh\n" + l.map { $0 + sep + "10" }.joined(separator: "\n")) }
        func first(_ t: CSVTable?) -> [Double]? { t.map { Array($0.time.prefix(2)) } }
        // Douze mois à la française, et dix jours à l'américaine : le jour 3 de chaque mois serait une drôle d'habitude.
        Tests.same(first(days((1...12).map { "01/\(FigureClock.two($0))/2025" })), [at(2025, 1, 1), at(2025, 2, 1)], "relevés du 1er de chaque mois")
        Tests.same(first(days((1...10).map { "03/\(FigureClock.two($0))/2026" }, ",")), [at(2026, 3, 1), at(2026, 3, 2)], "dix jours de mars à l'américaine")
        Tests.same(first(days((1...10).map { "\(FigureClock.two($0))/03/2026" })), [at(2026, 3, 1), at(2026, 3, 2)], "dix jours de mars à la française")
        let day = (0..<24).map { "03/04/2026 \(FigureClock.two($0)):00" }, alone = days(day)
        Tests.same(first(alone)?.first, at(2026, 4, 3), "un seul jour : ordre français")
        Tests.same(alone?.notes.first?.contains("3 avr. 2026"), true, "un seul jour : l'ordre est dit sans preuve")
        Tests.same(alone?.monthFirst, false, "un seul jour : l'ordre se change")
        let s = "Date;kWh\n" + day.map { $0 + ";10" }.joined(separator: "\n"), forced = read(s, CSVWish(monthFirst: true))
        Tests.same(forced?.time.first, at(2026, 3, 4), "mois d'abord, imposé")
        Tests.same(forced?.notes, [], "mois d'abord, imposé : plus de remarque")
        Tests.same(days((0..<12).map { "03/04/2026 \(FigureClock.two($0 == 0 ? 12 : $0)):00 AM" })?.time.first, at(2026, 3, 4), "AM et PM : mois d'abord à égalité")
        Tests.same(days(["28/03/2026", "29/03/2026", "30/03/2026"])?.monthFirst, nil, "un jour au-dessus de 12 : rien à choisir")
        Tests.same(days(["03/03/2026 01:00", "03/03/2026 02:00", "03/03/2026 03:00"])?.notes, [], "3 mars dans les deux ordres : rien à dire")
    }

    private static func times() {
        func power(_ head: String, _ l: [String]) -> CSVTable? { read(head + ";P (kW)\n" + l.map { $0 + ";2" }.joined(separator: "\n")) }
        let half: [Double] = (0..<48).map { 1_767_225_600 + Double($0) * 1800 }      // 1er janvier 2026 à minuit, en heure universelle
        let factors: [(String, Double)] = [("s", 1), ("ms", 1e3), ("µs", 1e6), ("ns", 1e9)]
        for (n, k) in factors {
            for back in [false, true] {
                let l: [Double] = back ? half.reversed() : half, way = back ? " à l'envers" : ""
                let t = power("timestamp", l.map { String(format: "%.0f", $0 * k) })
                Tests.same(t?.time.first, 1_767_225_600, "temps Unix en \(n)\(way)")
                Tests.same(t?.offset, 0, "temps Unix en \(n)\(way) : heure universelle")
            }
        }
        // Excel : 46 023 est le 1er janvier 2026. Un pas de dix minutes vaut 0,0069444 jour.
        let excel = power("Date", (0..<144).map { String(format: "%.6f", 46_023 + Double($0) / 144).replacingOccurrences(of: ".", with: ",") })
        Tests.near(excel?.time.first, at(2026, 1, 1), 0.001, "numéro de jour d'Excel")
        Tests.near(excel.flatMap { LoadCurve(DataTrack($0, 0), .kw) }.flatMap { LoadFacts($0, share: 0.05) }?.energy, 48, 1e-3, "numéros d'Excel : énergie")
        let odd = power("Temps (cycles)", (0..<30).map(String.init))
        Tests.same(odd?.timeless, true, "unité de temps inconnue")
        Tests.same(odd.map { DataTrack($0, 0) }.flatMap { LoadCurve($0, .kw) } == nil, true, "unité de temps inconnue : aucune énergie")
        Tests.same(odd.map { DataTrack($0, 0) }.flatMap(DataMath.spectrum) == nil, true, "unité de temps inconnue : aucune fréquence")
        let set = read("Temps (cycles);P (kW)\n0;2\n1;2\n2;2\n", CSVWish(tick: 60))
        Tests.same(set?.time, [0, 60, 120], "unité de temps choisie")
        Tests.same(set?.notes, [], "unité de temps choisie : plus de remarque")
        Tests.same(power("t", ["0", "1", "2"])?.notes.count, 1, "temps sans unité : secondes, et c'est dit")
        for (h, v) in [("time_ms", 1e-3), ("Temps en heures", 3600), ("Minutes", 60), ("t_s", 1)] {
            Tests.near(power(h, ["0", "1", "2"]).map { DataTrack($0, 0).step }, v, v * 1e-9, "unité dans le nom « \(h) »")
        }
        let back = read("Heure;P\n01:00;4\n00:00;3\n23:00;2\n22:00;1\n")
        Tests.same(back?.time, [79_200, 82_800, 86_400, 90_000], "heures seules, à l'envers")
        Tests.same(back?.columns.first?.values, [1, 2, 3, 4], "heures seules, à l'envers : valeurs")
        for (n, z) in [("Heure UTC", 0), ("time_utc", 0), ("Heure (UTC+4)", 14_400), ("GMT-3:30", -12_600), ("Date TU", 0)] {
            Tests.same(CSVUnits.offset(n), z, "décalage dans « \(n) »")
        }
        for n in ["Date", "Statut", "Tutoriel", "Heure du lieu"] { Tests.same(CSVUnits.offset(n), nil, "aucun décalage dans « \(n) »") }
    }

    private static func names() {
        for u in ["kW", "W/m²", "°C", "%", "kWh PCI", "tr/min", "€", "heures", "A", "L/min"] { Tests.same(CSVUnits.valid(u), true, "« \(u) » est une unité") }
        for u in ["i", "cave", "oui/non", "0/1", "n", "2024", "a"] { Tests.same(CSVUnits.valid(u), false, "« \(u) » n'est pas une unité") }
        func guess(_ n: String, _ u: String = "", _ v: [Double] = [3, 1, 2]) -> LoadUnit.Guess { LoadUnit.read(.init(name: n, unit: u, values: v)) }
        for (n, u, want) in [
            ("P", "MWh", LoadUnit.mwh), ("P", "GWh", .gwh), ("P", "mW", .milli), ("P", "MW", .mw), ("P", "GW", .gw), ("Gaz", "kWh PCI", .kwh), ("E", "MJ", .mj),
            ("Énergie_kWh_total", "", .kwh), ("Puissance (kW) du compteur", "", .kw)
        ] {
            Tests.same(guess(n, u).unit, want, "unité de « \(n) » « \(u) »")
            Tests.same(guess(n, u).doubt, "", "unité de « \(n) » « \(u) » : écrite, donc sans doute")
        }
        Tests.same(guess("Index", "MWh").unit, .indexMwh, "index en MWh")
        for n in ["Température", "Tension", "Vitesse du vent", "Prix", "Rayonnement"] { Tests.same(guess(n).unit, nil, "« \(n) » sans unité : aucune puissance") }
        for (n, u) in [("S", "kVA"), ("P", "mw"), ("Conso", ""), ("Relevé", "kWh")] {
            Tests.same(guess(n, u, [1, 2, 3]).doubt.isEmpty, false, "« \(n) » « \(u) » : supposition annoncée")
        }
        Tests.same(guess("Consommation", "kWh", [300, 310, 320, 330]).unit, .kwh, "quatre mois qui montent ne font pas un index")
        Tests.same(guess("Énergie", "kWh", Array(repeating: 2, count: 150) + Array(repeating: 3, count: 150)).unit, .kwh, "deux paliers ne font pas un index")
        let swapped: [Double] = (0..<300).map { (k: Int) -> Double in k < 150 ? Double(1000 + k) : Double(k) }
        Tests.same(guess("Compteur", "kWh", swapped).unit, .indexKwh, "compteur remplacé : toujours un index")
        func column(_ l: [(String, String)]) -> String? {
            var t = CSVTable()
            t.columns = l.map { .init(name: $0.0, unit: $0.1, values: [3, 1, 2]) }
            return LoadUnit.column(t).map { t.columns[$0].name }
        }
        Tests.same(column([("Production", "kW"), ("Consommation", "kW")]), "Consommation", "la consommation avant la production")
        Tests.same(column([("Température", ""), ("Tension", "V"), ("Mesure", "MW")]), "Mesure", "la seule en mégawatts")
        Tests.same(column([("Température", "°C"), ("Vent", "m/s")]), nil, "aucune puissance")
    }

    private static func gaps() {
        func track(_ skip: (Int) -> Bool, _ n: Int = 300) -> DataTrack {
            let l = (0..<n).filter { !skip($0) }
            return DataTrack(t: l.map { Double($0) * 600 }, y: l.map { _ in 1 }, step: 600)
        }
        // Quatre valeurs perdues de suite restent un trou : seul un pas qui dure change la règle.
        let four = track { (100..<104).contains($0) }
        Tests.same([four.gaps.count, Int(four.lost)], [1, 2400], "quatre valeurs perdues : un trou de 40 min")
        Tests.same(track { $0 % 50 == 7 }.gaps.count, 6, "une valeur perdue de temps en temps : autant de trous")
        // Une énergie horaire dans un fichier à dix minutes : 24 h à 0,5 kWh toutes les 30 min.
        let rows = (0..<144).map { k -> String in
            let e = k % 3 == 0 ? "0,5" : ""
            return stamp(at(2026, 1, 20) + Double(k) * 600) + ";1;" + e
        }
        let sparse = read("Date;P (kW);E (kWh)\n" + rows.joined(separator: "\n"))
        let e = sparse.map { DataTrack($0, 1) }, f = e.flatMap { LoadCurve($0, .kwh) }.flatMap { LoadFacts($0, share: 0.05) }
        Tests.same([e?.step, e.map { Double($0.gaps.count) }], [1800, 0], "colonne remplie une ligne sur trois : son propre pas")
        Tests.near(f?.peak, 1, 1e-9, "colonne remplie une ligne sur trois : 1 kW")
        // kWh par pas, d'heure en heure puis de dix en dix minutes : toujours 1 kW, sans fausse pointe à la couture.
        let t = (0..<48).map { Double($0) * 3600 } + (0..<288).map { 172_800 + Double($0) * 600 }
        let mixed = DataTrack(t: t, y: t.map { $0 < 172_800 ? 1 : 1.0 / 6 }, step: 600), g = LoadCurve(mixed, .kwh).flatMap { LoadFacts($0, share: 0.05) }
        Tests.near(g?.energy, 96, 1e-9, "énergie par pas, pas qui change")
        Tests.near(g?.peak, 1, 1e-9, "énergie par pas, pas qui change : aucune fausse pointe")
        Tests.near(g?.hours, 96, 1e-9, "énergie par pas, pas qui change : durée, heures de début")
        Tests.near(g?.ranked.last.map { Double($0.y) }, 1, 1e-9, "énergie par pas, pas qui change : aucun faux creux")
        // Les mêmes énergies, datées de la fin de chaque période.
        let ends = (1...48).map { Double($0) * 3600 } + (1...288).map { 172_800 + Double($0) * 600 }
        let late = LoadCurve(DataTrack(t: ends, y: ends.map { $0 <= 172_800 ? 1 : 1.0 / 6 }, step: 600), .kwh).flatMap { LoadFacts($0, share: 0.05) }
        Tests.near(late?.peak, 1, 1e-9, "énergie par pas, heures de fin : aucune fausse pointe")
        Tests.near(late?.hours, 96, 1e-9, "énergie par pas, heures de fin : durée")
        Tests.same(mixed.paces, [3600, 600], "les deux pas sont annoncés")
        // Douze mois de 2025 à 720 kWh : 8 640 kWh sur 8 760 h.
        let months = DataTrack(t: (1...12).map { at(2025, $0, 1) }, y: Array(repeating: 720, count: 12), step: 31 * 86_400)
        let year = LoadCurve(months, .kwh).flatMap { LoadFacts($0, share: 0.05) }
        Tests.near(year?.hours, 8760, 1e-6, "douze mois : 365 jours")
        Tests.near(year?.mean, 8640.0 / 8760, 1e-9, "douze mois : puissance moyenne")
        // Un sinus à 50 Hz mesuré 300 fois par seconde, à la milliseconde : 0,003 ; 0,007 ; 0,010.
        let fast = DataTrack(t: (0..<3000).map { (Double($0) / 0.3).rounded() / 1000 }, y: (0..<3000).map { sin(2 * .pi * 50 * Double($0) / 300) }, step: 0.003)
        let w = DataMath.spectrum(fast)
        Tests.near(w?.peaks.first?.frequency, 50, 0.01, "50 Hz à 300 mesures par seconde")
        Tests.same(w?.filled, false, "50 Hz à 300 mesures par seconde : rien d'interpolé")
        // Quand le pas change, les valeurs ne se suivent plus : le cycle de 24 h doit passer par l'interpolation.
        let long = (0..<720).map { Double($0) * 3600 } + (0..<1440).map { 2_592_000 + Double($0) * 1800 }
        let cycle = DataMath.spectrum(DataTrack(t: long, y: long.map { cos(2 * .pi * $0 / 86_400) }, step: 1800))
        Tests.near((cycle?.peaks.first?.frequency).map { 1 / $0 / 3600 }, 24, 0.05, "cycle de 24 h malgré un pas qui change")
        Tests.same(cycle?.filled, true, "pas qui change : fréquences dites approchées")
    }

    private static func measured() {
        let zone = TimeZone(identifier: "Indian/Reunion")!, start = at(2023, 1, 1)
        func load(_ from: Double, _ n: Int, _ v: (Int) -> Double) -> MeasuredLoad? {
            LoadCurve(DataTrack(t: (0..<n).map { from + Double($0) * 3600 }, y: (0..<n).map(v), step: 3600), .kw).flatMap { MeasuredLoad($0, name: "essai") }
        }
        // Treize mois : janvier 2026 (5 kW) remplace janvier 2025 (1 kW), le reste de 2025 (2 kW) est gardé.
        let m = load(at(2025, 1, 1), 396 * 24) { $0 < 744 ? 1 : $0 < 8760 ? 2 : 5 }, l = m?.hourly(from: start, count: 8760, zone: zone) ?? []
        Tests.near(l.reduce(0, +), 744 * 5 + 8016 * 2, 1e-6, "treize mois : le dernier janvier gagne")
        Tests.same(m?.note.contains("plus récente"), true, "treize mois : c'est dit")
        // Trois hivers de quatre mois font 360 jours, mais huit mois manquent : journée moyenne, pas « même date ».
        let winters = [2023, 2024, 2025].flatMap { y in (0..<2880).map { at(y, 1, 1, Double($0)) } }
        let w = LoadCurve(DataTrack(t: winters, y: winters.map { _ in 1 }, step: 3600), .kw).flatMap { MeasuredLoad($0, name: "hivers") }
        Tests.same(w?.note.contains("saisons manquent"), true, "trois hivers ne font pas une année")
        Tests.same(load(at(2026, 1, 1), 48) { $0 % 24 == 12 ? -1 : 1 }?.note.contains("négatives"), true, "injection comptée à zéro : c'est dit")
        // Un fuseau à la demi-heure : la pointe de 19 h en Inde (13 h 30 UTC) se partage entre 13 h et 14 h.
        let half = load(at(2025, 1, 6), 504) { $0 % 24 == 19 ? 5 : 0 }?.hourly(from: start, count: 8760, zone: TimeZone(identifier: "Asia/Kolkata")!) ?? []
        Tests.near(half[safe: 13], 2.5, 1e-9, "Inde : moitié de la pointe à 13 h UTC")
        Tests.near(half.reduce(0, +), 365 * 5, 5, "Inde : énergie de l'année")
        // Heure d'été sans décalage écrit : trois semaines de juillet à la montre de Paris.
        let summer = load(at(2025, 7, 7), 504) { $0 % 24 == 19 ? 5 : 0 }?.hourly(from: start, count: 8760, zone: TimeZone(identifier: "Europe/Paris")!) ?? []
        Tests.near(summer[safe: 180 * 24 + 17], 5, 1e-9, "Paris, été sans décalage : 19 h à la montre")
        // Choix de l'utilisateur dans le simulateur : le même fichier, dit en UTC.
        let t = read("Date;P (kW)\n" + (0..<504).map { stamp(at(2025, 1, 6, Double($0))) + ";" + ($0 % 24 == 15 ? "5" : "0") }.joined(separator: "\n")) ?? CSVTable()
        var s = LoadSource(name: "x", table: t, unit: .kw)
        Tests.near(s.load?.hourly(from: start, count: 48, zone: zone)[safe: 11], 5, 1e-9, "15 h du lieu : 11 h UTC")
        s.universal = true
        Tests.near(s.load?.hourly(from: start, count: 48, zone: zone)[safe: 15], 5, 1e-9, "15 h UTC, dit par l'utilisateur")
    }

    /// I4 : l'exemple ne détruit plus le diagramme. I15 : le message ne ment plus sur une panne.
    private static func kept() {
        let b = SankeyBoard("Mon travail [3 kWh] Perdu")
        b.reset()
        Tests.same(b.text, SankeyBoard.example, "Sankey : exemple remis")
        b.text = "Autre [1 kWh] Essai"
        b.reset()
        Tests.same(b.old, ["Mon travail [3 kWh] Perdu", "Autre [1 kWh] Essai"], "Sankey : les deux textes gardés")
        b.recall()
        Tests.same(b.text, "Autre [1 kWh] Essai", "Sankey : dernier texte repris")
        b.recall()
        Tests.same(b.text, "Mon travail [3 kWh] Perdu", "Sankey : texte d'avant repris")
        Tests.same(b.old, ["Autre [1 kWh] Essai"], "Sankey : l'autre reste de côté")
        Tests.same(SolarBoard.unknown("Marseille").contains("sans réponse"), true, "ville introuvable ou panne : les deux sont dits")
    }
}
#endif
