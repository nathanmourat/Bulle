#if DEBUG
import AppKit

/// Des fichiers écrits à partir de valeurs connues, dans plusieurs conventions, puis relus. Une lecture fausse doit toujours être annoncée.
enum TestsEnergyTruth {
    /// Une façon d'écrire : décimale, milliers, séparateur, et mois avant le jour.
    private struct Way { var name: String, dec: String, mil: String, sep: String, month = false }
    private static let ways = [
        Way(name: "français", dec: ",", mil: " ", sep: ";"), Way(name: "français à tabulations", dec: ",", mil: " ", sep: "\t"),
        Way(name: "allemand", dec: ",", mil: ".", sep: ";"), Way(name: "anglais", dec: ".", mil: ",", sep: ","),
        Way(name: "anglais à points-virgules", dec: ".", mil: ",", sep: ";"), Way(name: "américain", dec: ".", mil: ",", sep: ",", month: true),
        Way(name: "américain à tabulations", dec: ".", mil: ",", sep: "\t", month: true)
    ]
    private static func at(_ y: Int, _ m: Int, _ d: Int, _ h: Double = 0) -> Double { TestsEnergyReading.at(y, m, d, h) }
    /// Trois décimales au plus, sans zéro final.
    private static func text(_ v: Double, _ w: Way, thousands: Bool) -> String {
        var s = String(format: "%.3f", abs(v))
        while s.hasSuffix("0") { s.removeLast() }
        if s.hasSuffix(".") { s.removeLast() }
        let p = s.split(separator: "."), whole = Array(p[0])
        var out = v < 0 ? "-" : ""
        for (i, c) in whole.enumerated() {
            if thousands, i > 0, (whole.count - i) % 3 == 0 { out += w.mil }
            out.append(c)
        }
        out += p.count > 1 ? w.dec + p[1] : ""
        return out.contains(w.sep) ? "\"" + out + "\"" : out
    }

    /// Lectures justes, fausses et annoncées, fausses et muettes.
    private static var right = 0, warned = 0, silent: [String] = []
    /// `sure` : le fichier donne la preuve, la lecture doit être juste.
    private static func check(_ name: String, _ file: String, _ want: [[Double]], _ time: [Double], sure: Bool) {
        let t = TestsEnergyReading.read(file)
        func same(_ a: [Double]?, _ b: [Double]) -> Bool { a?.count == b.count && zip(a ?? [], b).allSatisfy { abs($0 - $1) <= 1e-9 * max(1, abs($1)) } }
        let good = zip(want.indices, want).allSatisfy { same(t?.columns[safe: $0]?.values, $1) } && same(t?.time, time)
        // « Dates Unix » ou « lignes retournées » n'avertissent d'aucun doute : seul `unsure` compte.
        if good { right += 1 } else if t?.unsure == true || t?.timeless == true { warned += 1 } else { silent.append(name) }
        if sure { Tests.same(good, true, "lecture juste : \(name)") }
    }

    static func run() {
        (right, warned, silent) = (0, 0, [])
        decimals()
        months()
        counters()
        units()
        kept()
        Tests.same(silent, [], "fichiers lus de travers sans le dire")
        Tests.same(right + warned >= 150, true, "fichiers fabriqués : \(right + warned)")
    }

    private static func decimals() {
        let night = (0..<72).map { i -> Double in (6...18).contains(i % 24) ? (3000 * sin(.pi * Double(i % 24 - 6) / 12)).rounded() / 1000 : 0 }
        // Nom, valeurs, milliers écrits, et lecture prouvée par la colonne même ou par la température à une décimale.
        let cases: [(String, [Double], Bool, alone: Bool, helped: Bool)] = [
            ("entiers et trois décimales", [5, 1.532, 2.876, 5, 1.234], false, true, true), ("9 et 1,532", [9, 1.532, 2.876, 9, 1.532], false, true, true),
            ("une seule décimale parmi des entiers", [10, 12, 2.125, 9, 11], false, true, true), ("nuit à 0", night, false, true, true),
            ("9 et 1,532 répétés", (0..<240).map { $0 % 7 == 0 ? 9 : 1.532 }, false, true, true), ("négatifs", [-1.532, 2, -2.876, 0.5], false, true, true),
            ("pression", [101, 99.875, 100, 102], false, false, true), ("watts d'un bloc", [987, 1234, 15_002], false, true, true),
            ("watts avec milliers", [987, 1234, 1500, 1002, 850], true, true, true), ("millions", [1_234_567, 1234, 987], true, true, true),
            ("milliers et décimales", [987.5, 1234.25, 1500, 12.5], true, true, true)
        ]
        for w in ways {
            for c in cases {
                for (heading, helped) in [(true, true), (true, false), (false, true)] {
                    let time = c.1.indices.map { at(2026, 1, 20, Double($0)) }, air = c.1.indices.map { $0 % 2 == 0 ? 12.5 : 12.7 }
                    var l = heading ? [["Date", "Mesure"] + (helped ? ["T (°C)"] : [])] : []
                    for (i, v) in c.1.enumerated() {
                        l.append(
                            [TestsEnergyReading.stamp(time[i], american: w.month), text(v, w, thousands: c.2)]
                                + (helped ? [text(air[i], w, thousands: false)] : []))
                    }
                    let name = "\(w.name), \(c.0)" + (heading ? "" : ", sans en-tête") + (helped ? ", avec une température" : "")
                    let file = l.map { $0.joined(separator: w.sep) }.joined(separator: "\n")
                    check(name, file, [c.1] + (helped ? [air] : []), time, sure: helped ? c.helped : c.alone)
                }
            }
        }
        // Une colonne à point dans un fichier français : la puissance douteuse est mal lue, et c'est dit.
        let mixed = "Date;P (kW);Version\n20/01/2026 00:00;3;2.1\n20/01/2026 01:00;1,532;2.1\n20/01/2026 02:00;2,876;2.1\n"
        check("version à point", mixed, [[3, 1.532, 2.876]], (0..<3).map { at(2026, 1, 20, Double($0)) }, sure: false)
        // Six colonnes douteuses : chacune est nommée, même après les trois premiers exemples.
        let wide = "Date;A;B;C;D;E;F\n" + (0..<5).map { "20/01/2026 0\($0):00" + String(repeating: ";1.53\($0 + 1)", count: 6) }.joined(separator: "\n")
        let said = (TestsEnergyReading.read(wide)?.notes ?? []).joined(separator: " ")
        Tests.same(["A", "B", "C", "D", "E", "F"].filter { !said.contains("« \($0) »") }, [], "colonnes douteuses toutes nommées")
        let block = "Date,Power (W)\n01/20/2026 00:00,1500\n01/20/2026 01:00,\"1,234\"\n01/20/2026 02:00,\"1,002\"\n"
        check("1500 à côté de « 1,234 » entre guillemets", block, [[1500, 1234, 1002]], (0..<3).map { at(2026, 1, 20, Double($0)) }, sure: true)
    }

    /// Un jour de relevé à 12 au plus : l'ordre du jour et du mois ne se prouve jamais.
    private static func months() {
        func file(_ name: String, _ days: [Double], month: Bool, _ sep: String, sure: Bool) {
            let l = days.map { String(TestsEnergyReading.stamp($0, american: month).prefix(10)) + sep + "10" }
            check(name, "Date\(sep)E (kWh)\n" + l.joined(separator: "\n"), [days.map { _ in 10 }], days, sure: sure)
        }
        for day in [1, 2, 5, 12] {
            for n in [4, 12, 36] {
                let l = (0..<n).map { at(2026 + $0 / 12, $0 % 12 + 1, day) }
                file("relevé français le \(day), \(n) mois", l, month: false, ";", sure: true)
                file("relevé américain le \(day), \(n) mois", l, month: true, ",", sure: n == 36)
            }
        }
        for m in [3, 5, 11] {
            let l = (1...12).map { at(2026, m, $0) }
            file("douze jours du mois \(m), français", l, month: false, ";", sure: true)
            file("douze jours du mois \(m), américain", l, month: true, ",", sure: true)
        }
        // Tous les un à trois mois : 92 jours, 59 jours, 31 jours.
        file("relevés espacés", [1, 2, 4, 5, 7, 10, 12].map { at(2025, $0, 6) }, month: false, ";", sure: true)
        let five = TestsEnergyReading.read("Date;Index (kWh)\n" + (1...12).map { "05/\(FigureClock.two($0))/2026;\($0 * 200)" }.joined(separator: "\n"))
        Tests.same(five?.time.last, at(2026, 12, 5), "relevé du 5 : décembre à la fin")
        Tests.same(five?.notes.first?.contains("sans preuve"), true, "relevé du 5 : l'ordre est dit sans preuve")
        let year = five.flatMap { LoadCurve(DataTrack($0, 0), .indexKwh) }.flatMap { LoadFacts($0, share: 0.05) }
        Tests.near(year?.hours, 8016, 1e-9, "relevé du 5 : 334 jours")
        // Dix jours de mesures à l'heure : la suite est nette, rien à dire.
        let hours = "Date;P (kW)\n" + (0..<240).map { TestsEnergyReading.stamp(at(2026, 3, 1, Double($0))) + ";1,5" }.joined(separator: "\n")
        Tests.same(TestsEnergyReading.read(hours)?.notes, [], "dix jours à l'heure : ordre sûr")
    }

    /// Un compteur de marche n'est pas une date, même grand.
    private static func counters() {
        for (u, k) in [("ms", 1e3), ("us", 1e6), ("ns", 1e9)] {
            for start in [0.0, 30_000, 145_678_901, 345_678_901, 1_700_000_000, 123_456_789_012] {
                for head in ["time_" + u, "Temps (\(u))", "timestamp_" + u] {
                    let l = (0..<25).map { start + Double($0) * k }, s = head + ",Power (kW)\n" + l.map { String(format: "%.0f,2.0", $0) }.joined(separator: "\n")
                    check("\(head) à partir de \(Int(start))", s, [l.map { _ in 2 }], l.map { $0 / k }, sure: true)
                }
            }
            let real = (0..<24).map { 1_767_225_600 + Double($0) * 1800 }
            for head in ["time_" + u, "Timestamp (\(u))", "timestamp", "timestamp (UTC)"] {
                let s = head + ",P (kW)\n" + real.map { String(format: "%.0f,2.0", $0 * k) }.joined(separator: "\n")
                check("vraie date Unix, \(head) en \(u)", s, [real.map { _ in 2 }], real, sure: true)
            }
        }
        // Ce qui reste indécidable se dit : un compteur sans unité, et des secondes Unix appelées « ms ».
        for (head, start, step) in [("time", 345_678_901.0, 1000.0), ("timestamp_ms", 1_767_225_600, 1800)] {
            let s = head + ",P (kW)\n" + (0..<25).map { String(format: "%.0f,2.0", start + Double($0) * step) }.joined(separator: "\n")
            Tests.same(TestsEnergyReading.read(s)?.unsure, true, "« \(head) » à partir de \(Int(start)) : lecture annoncée")
        }
        let long = "Temps (ns);P (kW)\n" + (0..<25).map { "\(345_678_901 + $0 * 1_000_000_000);2,0" }.joined(separator: "\n")
        Tests.near(TestsEnergyReading.facts(long)?.energy, 2 * 25 / 3600.0, 1e-9, "25 relevés à 2 kW, un par seconde, comptés en ns")
    }

    private static func units() {
        func guess(_ head: String) -> LoadUnit.Guess {
            let s = "Date;\(head)\n" + (0..<144).map { TestsEnergyReading.stamp(at(2026, 1, 20) + Double($0) * 600) + ";12,5" }.joined(separator: "\n")
            return TestsEnergyReading.read(s)?.columns.first.map(LoadUnit.read) ?? LoadUnit.Guess(unit: .gw, doubt: "rien lu")
        }
        for u in ["m3", "litres", "kN", "N.m", "tonnes", "t", "rad", "bars", "barils", "W.m-2", "kWh.m-2", "W/m2", "kWh/an", "°C", "%"] {
            for h in ["Mesure (\(u))", "Mesure (\(u)) moyenne"] { Tests.same(guess(h).unit, nil, "« \(h) » ne donne pas de kWh") }
        }
        for h in ["Volume m3", "Volume_litres", "Rayonnement W.m-2", "Flux W.m-2", "Litres", "Tonnes"] { Tests.same(guess(h).unit, nil, "« \(h) » ne donne pas de kWh") }
        for (h, u) in [
            ("Conso (kW.h)", LoadUnit.kwh), ("Conso [kW·h]", .kwh), ("Conso (kW h)", .kwh), ("Energy (kW-hr)", .kwh), ("Énergie_kW.h_total", .kwh),
            ("Conso (MW.h)", .mwh), ("Conso (W.h)", .wh), ("Power..kW.", .kw), ("P.kW", .kw), ("Puissance (kW, moyenne)", .kw), ("P_kW_h1", .kw),
            ("Conso (kW heures)", .kwh), ("Conso kW.heure", .kwh), ("Conso kilowatt-heures", .kwh), ("Conso (watt heures)", .wh), ("Energy megawatt hours", .mwh)
        ] {
            Tests.same(guess(h).unit, u, "unité de « \(h) »")
            Tests.same(guess(h).doubt, "", "unité de « \(h) » : écrite, donc sans doute")
        }
        // Heures pleines et puissance active, pas des chevaux ni des pascals.
        for h in ["HP", "PA"] { Tests.same(guess(h).unit, .kw, "« \(h) » : des kW supposés") }
        for h in ["Puissance (cave)", "Power (avg)", "P(t)", "Consommation (cuisine)"] {
            Tests.same(guess(h).unit, .kw, "« \(h) » : des kW supposés")
            Tests.same(guess(h).doubt.contains("n'est pas une unité"), true, "« \(h) » : ce qui est écrit est dit")
        }
        Tests.same(CSVUnits.valid("cave") || CSVUnits.valid("n.d") || CSVUnits.valid("v1.2"), false, "« cave », « n.d » et « v1.2 » ne sont pas des unités")
    }

    /// V3-6 et V3-7 : ce qui reste choisi après une autre lecture, et après un refus.
    private static func kept() {
        let dir = FileManager.default.temporaryDirectory.appending(path: "bulle-garde-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let two = dir.appending(path: "deux.csv"), big = dir.appending(path: "gros.csv")
        let rows = (0..<48).map { TestsEnergyReading.stamp(at(2026, 4, 3, Double($0))) + ";1,532;1532,5" }.joined(separator: "\n")
        try? Data(("Date;Puissance (kW);Puissance (W)\n" + rows).utf8).write(to: two)
        let b = DataBoard()
        func wait(_ ready: () -> Bool) { for _ in 0..<100 where !ready() { Bench.wait(0.02) } }
        b.open(two)
        wait { b.result != nil && !b.busy }
        b.column = 1
        wait { !b.busy }
        b.reread(CSVWish(decimal: CSVSigns.comma))
        wait { b.wish.decimal != nil && !b.busy }
        Tests.same([b.column, b.unit?.rawValue], [1, LoadUnit.w.rawValue], "autre décimale : la seconde colonne « Puissance » reste choisie")
        // 48 h à 1 532,5 W.
        Tests.near(b.result?.facts?.energy, 73.56, 1e-9, "autre décimale : énergie de la seconde colonne")
        b.column = 0
        wait { !b.busy }
        b.reread(CSVWish(decimal: CSVSigns.comma, monthFirst: true))
        wait { b.wish.monthFirst != nil && !b.busy }
        Tests.same(b.column, 0, "autre ordre des dates : la première reste choisie")
        b.stop()

        FileManager.default.createFile(atPath: big.path, contents: nil)      // fichier creux : il ne prend aucune place
        if let f = try? FileHandle(forWritingTo: big) {
            try? f.truncate(atOffset: 401_000_000)
            try? f.close()
        }
        let s = SolarBoard(SolarCase())
        s.open(two)
        wait { s.hasFile }
        Tests.same(s.source?.name, "deux.csv", "simulateur : fichier chargé")
        s.open(big)
        Tests.same(s.source == nil && !s.hasFile && s.fileNote.contains("401"), true, "simulateur : un fichier refusé n'en laisse pas un autre dans les menus")
    }
}
#endif
