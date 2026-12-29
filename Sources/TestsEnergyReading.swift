#if DEBUG
import AppKit

extension LoadUnit {
    static func guess(_ c: CSVTable.Column) -> LoadUnit? { read(c).unit }
}

/// Essais de lecture : ce qu'un fichier de mesures peut faire croire à tort. Une valeur fausse sans avertissement est le pire cas.
/// Valeurs attendues recalculées en Python (sinus, dates, énergies) ou posées à la main.
enum TestsEnergyReading {
    static func run() {
        decimals()
        units()
        elapsed()
        order()
        universal()
        years()
        paces()
        falling()
        choice()
        typed()
        rewritten()
    }
    /// R1 : un script vide et réécrit le fichier pendant que Bulle le lit. Avec un fichier partagé en mémoire, toute l'app quittait (SIGBUS).
    private static func rewritten() {
        let u = FileManager.default.temporaryDirectory.appending(path: "bulle-reecrit-\(UUID().uuidString).csv")
        let text = Data(String(repeating: "bonjour\n", count: 250_000).utf8), stop = StopFlag(), done = DispatchSemaphore(value: 0)
        try? text.write(to: u)
        defer { try? FileManager.default.removeItem(at: u) }
        DispatchQueue.global().async {
            while !stop.up {
                guard let f = try? FileHandle(forWritingTo: u) else { break }
                try? f.truncate(atOffset: 0)
                try? f.write(contentsOf: text)
                try? f.close()
            }
            done.signal()
        }
        for _ in 0..<60 { _ = CSVRead.open(u) }
        stop.raise()
        done.wait()
        Tests.same(CSVRead.open(u) == nil, true, "fichier réécrit pendant sa lecture : Bulle tient")
    }
    static func read(_ s: String) -> CSVTable? { CSVRead.read(Data(s.utf8)) }
    /// « 01/03/2026 12:30 »
    static func stamp(_ t: Double, american: Bool = false) -> String {
        let s = Int(near: t), d = Int((Double(s) / 86_400).rounded(.down)), c = FigureClock.civil(d)
        let (a, b) = american ? (c.month, c.day) : (c.day, c.month)
        return "\(FigureClock.two(a))/\(FigureClock.two(b))/\(c.year) \(FigureClock.hour(s - d * 86_400))"
    }
    static func iso(_ t: Double) -> String {
        let s = Int(near: t), d = Int((Double(s) / 86_400).rounded(.down)), c = FigureClock.civil(d)
        return "\(c.year)-\(FigureClock.two(c.month))-\(FigureClock.two(c.day))T\(FigureClock.hour(s - d * 86_400, seconds: true))"
    }
    static func at(_ y: Int, _ m: Int, _ d: Int, _ h: Double = 0) -> Double { Double(FigureClock.days(y, m, d)) * 86_400 + h * 3600 }
    /// La courbe de charge telle que la fenêtre la propose, sans rien choisir.
    static func facts(_ s: String, _ column: Int = 0) -> LoadFacts? {
        guard let t = read(s), let c = t.columns[safe: column] else { return nil }
        let unit: LoadUnit? = LoadUnit.guess(c)
        return unit.flatMap { LoadCurve(DataTrack(t, column), $0) }.flatMap { LoadFacts($0, share: 0.05) }
    }

    private static func decimals() {
        // J2 : la nuit à « 0 », puis des kW à trois décimales. Les 360 premières lignes n'ont aucune virgule.
        let sun = "Date;Production (kW)\n" + (0..<1440).map { i in
            let v = max(0, 3 * sin(.pi * (Double(i) - 360) / 720))
            return stamp(at(2026, 1, 1) + Double(i) * 60) + ";" + (v < 0.0005 ? "0" : String(format: "%.3f", v).replacingOccurrences(of: ".", with: ","))
        }.joined(separator: "\n")
        let day = facts(sun)
        Tests.near(day?.peak, 3, 1e-9, "nuit à 0 : pointe")
        Tests.near(day?.energy, 22.918366667, 1e-6, "nuit à 0 : énergie")
        Tests.same(read(sun)?.decimal, ",", "nuit à 0 : décimale annoncée")
        // J13 : milliers à l'américaine, entre guillemets ou entre tabulations.
        let us = "Date,Power (W)\n2026-01-01 00:00,987\n2026-01-01 01:00,\"1,234\"\n2026-01-01 02:00,\"1,500\"\n2026-01-01 03:00,\"1,002\"\n"
        Tests.same(read(us)?.columns.first?.values, [987, 1234, 1500, 1002], "milliers entre guillemets")
        Tests.same(read(us)?.notes.count, 1, "milliers entre guillemets : choix annoncé")
        let tab = "Date\tPower (W)\n2026-01-01 00:00\t987\n2026-01-01 01:00\t1,234\n2026-01-01 02:00\t1,500\n"
        Tests.same(read(tab)?.columns.first?.values, [987, 1234, 1500], "milliers entre tabulations")
    }

    private static func units() {
        // J23 : « G(i) » n'est pas une grandeur en « i ».
        let pvgis = read(
            "Latitude (decimal degrees):\t-20.900\nRadiation database:\tPVGIS-SARAH3\n\ntime,P,G(i),H_sun,T2m,WS10m,Int\n"
                + "20230101:0010,0.0,0.0,0.0,25.1,2.3,0.0\n20230101:0110,30.5,45.0,3.0,25.0,2.3,0.0\n20230101:0210,130.5,145.0,13.0,25.2,2.3,0.0\n")
        Tests.same(pvgis?.columns.map(\.unit), ["W", "W/m²", "°", "°C", "m/s", ""], "PVGIS : unités")
        Tests.same(pvgis?.columns[safe: 1]?.name, "G(i)", "PVGIS : nom gardé entier")
        // J7 : 48 h à 12 MWh par heure font 576 MWh.
        func two(_ head: String, _ v: String) -> LoadFacts? {
            facts("Date;" + head + "\n" + (0..<48).map { iso(at(2025, 1, 6, Double($0))) + ";" + v }.joined(separator: "\n"))
        }
        Tests.near(two("Production (MWh)", "12")?.energy, 576_000, 1e-6, "MWh par pas : énergie")
        Tests.near(two("Production (MWh)", "12")?.peak, 12_000, 1e-9, "MWh par pas : puissance")
        Tests.near(two("Énergie (GWh)", "12")?.energy, 576_000_000, 1e-3, "GWh par pas : énergie")
        Tests.near(two("Puissance (mW)", "20")?.peak, 2e-5, 1e-15, "milliwatts")
        for u in ["°C", "%", "A", "V", "€/kWh", "W/m²", "kWh/m²", "m/s", "kvar"] {
            Tests.same(two("Mesure (\(u))", "25") == nil, true, "« \(u) » ne donne pas de puissance")
        }
    }

    private static func elapsed() {
        // J6 : 25 relevés à 2 kW. L'unité écrite change tout.
        for (u, step) in [
            ("s", 1.0), ("sec", 1), ("secondes", 1), ("ms", 1e-3), ("µs", 1e-6), ("\u{3bc}s", 1e-6), ("us", 1e-6), ("ns", 1e-9), ("min", 60), ("mn", 60),
            ("minute", 60), ("minutes", 60), ("h", 3600), ("hr", 3600), ("heure", 3600), ("heures", 3600), ("Heures", 3600), ("hours", 3600), ("j", 86_400),
            ("jour", 86_400), ("jours", 86_400), ("day", 86_400), ("days", 86_400)
        ] {
            let t = read("Temps (\(u));Puissance (kW)\n" + (0..<25).map { "\($0);2,0" }.joined(separator: "\n"))
            Tests.near(t.map { DataTrack($0, 0).step }, step, step * 1e-9, "temps en \(u)")
        }
        Tests.near(facts("Temps (heures);Puissance (kW)\n" + (0..<25).map { "\($0);2,0" }.joined(separator: "\n"))?.energy, 50, 1e-9, "temps en heures : énergie")
    }

    private static func order() {
        // J19 : dix jours de mars écrits à l'américaine, une mesure par heure.
        let us = "Date,Power (kW)\n" + (0..<240).map { stamp(at(2026, 3, 1, Double($0)), american: true) + ",1.5" }.joined(separator: "\n"), t = read(us)
        Tests.same(t?.time.first, 1_772_323_200, "ordre mois/jour deviné : 1er mars")
        Tests.same(t?.time.last, 1_773_183_600, "ordre mois/jour deviné : 10 mars à 23 h")
        Tests.same(t.map { DataTrack($0, 0).gaps.count }, 0, "ordre mois/jour deviné : aucun trou")
        let fr = read("Date;P (kW)\n" + (0..<240).map { stamp(at(2026, 3, 1, Double($0))) + ";1,5" }.joined(separator: "\n"))
        Tests.same(fr?.time.last, 1_773_183_600, "ordre jour/mois gardé")
    }

    /// Même consommation, pointe à 19 h à La Réunion, écrite de quatre façons : même résultat.
    private static func universal() {
        func load(_ head: String, _ f: (Double) -> String) -> [Double] {
            let s = head + ";Puissance (kW)\n" + (0..<504).map { f(at(2025, 1, 6, Double($0))) + ";" + ($0 % 24 == 19 ? "5" : "0,2") }.joined(separator: "\n")
            guard let t = read(s), let m = LoadCurve(DataTrack(t, 0), .kw).flatMap({ MeasuredLoad($0, name: "essai") }) else { return [] }
            return m.hourly(from: at(2023, 1, 1), count: 8760, zone: TimeZone(identifier: "Indian/Reunion")!)
        }
        for (n, l) in [
            ("heure du lieu", load("Date", iso)), ("+04:00", load("Date") { iso($0) + "+04:00" }), ("Z", load("Date") { iso($0 - 14_400) + "Z" }),
            ("Unix", load("timestamp") { "\(Int($0 - 14_400))" }), ("Unix en ms", load("timestamp") { "\(Int($0 - 14_400) * 1000)" }),
            ("+02:00", load("Date") { iso($0 - 7200) + "+02:00" }), ("en-tête UTC", load("Heure UTC") { iso($0 - 14_400) })
        ] {
            Tests.near(l[safe: 15], 5, 1e-9, "pointe de 19 h à La Réunion, soit 15 h UTC : \(n)")
            Tests.near(l.reduce(0, +), 365 * 9.6, 1e-6, "9,6 kWh par jour : \(n)")
        }
        // Un été à Paris, écrit avec son décalage : la pointe reste à 19 h de la montre, en été comme en hiver.
        let s = "Date;P (kW)\n" + (0..<504).map { iso(at(2025, 7, 7, Double($0))) + "+02:00;" + ($0 % 24 == 19 ? "5" : "0,2") }.joined(separator: "\n")
        let l = read(s).flatMap { LoadCurve(DataTrack($0, 0), .kw) }.flatMap { MeasuredLoad($0, name: "été") }?
            .hourly(from: at(2023, 1, 1), count: 8760, zone: TimeZone(identifier: "Europe/Paris")!)
        Tests.near(l?[safe: 180 * 24 + 17], 5, 1e-9, "été à Paris : 17 h UTC")
        Tests.near(l?[safe: 18], 5, 1e-9, "hiver à Paris : 18 h UTC")
    }

    private static func years() {
        // J5 : 2022 à 1 kW, 2023 à 3 kW. Chaque date garde sa dernière année.
        let s = "Date;Puissance (kW)\n" + (0..<17_520).map { iso(at(2022, 1, 1, Double($0))) + ";" + ($0 < 8760 ? "1" : "3") }.joined(separator: "\n")
        let m = read(s).flatMap { LoadCurve(DataTrack($0, 0), .kw) }.flatMap { MeasuredLoad($0, name: "deux ans") }
        let l = m?.hourly(from: at(2023, 1, 1), count: 8760, zone: TimeZone(identifier: "Indian/Reunion")!) ?? []
        Tests.near(l.reduce(0, +), 26_280, 1e-6, "deux ans : la plus récente, 3 kW toute l'année")
    }

    private static func paces() {
        // J10 : 1 kW pendant 480 h, l'enregistreur change de pas au milieu.
        for (a, b) in [(600.0, 1800.0), (1800, 600), (600, 3600), (600, 900)] {
            var l: [Double] = [], x = at(2026, 1, 1)
            while x < at(2026, 1, 11) {
                l.append(x)
                x += a
            }
            while x < at(2026, 1, 21) {
                l.append(x)
                x += b
            }
            let s = "Date;P (kW)\n" + l.map { stamp($0) + ";1" }.joined(separator: "\n"), name = "pas de \(Int(a / 60)) puis \(Int(b / 60)) min"
            Tests.near(facts(s)?.energy, 480, 1e-6, name + " : énergie")
            Tests.same(read(s).map { DataTrack($0, 0).gaps.count }, 0, name + " : aucun trou")
        }
        // J9 : 5 Hz filmé à 30 puis 44 images par seconde, temps écrits à la milliseconde.
        for fs in [30.0, 44, 60, 100] {
            let s = "Temps (s);x\n"
                + (0..<1200).map { String(format: "%.3f;%.6f", Double($0) / fs, sin(2 * .pi * 5 * Double($0) / fs)) }.joined(separator: "\n")
            let w = read(s).flatMap { DataMath.spectrum(DataTrack($0, 0)) }
            Tests.near(w?.peaks.first?.frequency, 5, 0.001, "5 Hz à \(Int(fs)) mesures par seconde")
        }
    }

    private static func falling() {
        // J20 : un an à l'heure de Paris, 1 kW en continu, dans les deux sens. Heure d'été du 30 mars au 26 octobre 2025.
        let paris = TimeZone(identifier: "Europe/Paris")!, start = at(2025, 1, 1) - 3600
        for step in [3600.0, 1800, 600] {
            let l = (0..<Int(8760 * 3600 / step)).map { k in
                let t = start + Double(k) * step
                return stamp(t + Double(paris.secondsFromGMT(for: Date(timeIntervalSince1970: t)))) + ";1"
            }
            for (n, x) in [("à l'endroit", l), ("à l'envers", l.reversed())] {
                let s = "Date;P (kW)\n" + x.joined(separator: "\n"), t = read(s), d = t.map { DataTrack($0, 0) }, name = "Paris \(n), pas de \(Int(step / 60)) min"
                Tests.near(facts(s)?.energy, 8760, 1e-6, name + " : énergie")
                Tests.same(d.map { [$0.gaps.count, $0.doubles] }, [0, 0], name + " : ni trou ni doublon")
                Tests.same(t?.notes.contains { $0.contains("heure d'hiver") }, true, name + " : changement d'heure annoncé")
            }
        }
    }

    private static func choice() {
        // J11 : la température passe avant la puissance dans le fichier, la puissance n'a pas d'unité.
        let u = FileManager.default.temporaryDirectory.appending(path: "bulle-choix-\(UUID().uuidString).csv")
        defer { try? FileManager.default.removeItem(at: u) }
        func open(_ s: String) -> SolarBoard {
            try? Data(s.utf8).write(to: u)
            let b = SolarBoard(SolarCase())
            b.open(u)
            for _ in 0..<60 where !b.hasFile || b.result == nil { Bench.wait(0.05) }
            return b
        }
        let rows = (0..<96).map { stamp(at(2026, 1, 1, Double($0))) + ";25,0;" + ($0 % 24 == 19 ? "5,0" : "0,3") }.joined(separator: "\n")
        let b = open("Date;Température (°C);Puissance\n" + rows)
        // 23 h à 0,3 kW et une à 5 kW : 11,9 kWh par jour.
        Tests.near(b.result?.balance.load, 365 * 11.9, 0.01, "simulateur : la puissance, pas la température")
        Tests.same(open("Date;Température (°C);Humidité (%)\n" + rows).hasFile, false, "simulateur : aucune colonne de puissance, refusé")
    }

    private static func typed() {
        // J12 et J15 : un Sankey montre les nombres tels qu'ils sont tapés.
        func first(_ s: String) -> Double? { Sankey.parse("A [\(s)] B").flows.first?.value }
        for (s, v) in [
            ("96.125 kWh", 96.125), ("1.234", 1.234), ("1,234", 1.234), ("1 234.567 kWh", 1234.567), ("1.234,5", 1234.5), ("1,234.5", 1234.5),
            ("1.234.567", 1_234_567), ("12.5", 12.5), ("3.6e6 J", 3.6e6)
        ] { Tests.near(first(s), v, v * 1e-12, "Sankey : « \(s) »") }
        func shown(_ s: String) -> String {
            let k = Sankey.parse("A [\(s)] B")
            return k.text(k.flows.first?.value ?? 0).replacingOccurrences(of: "\u{202f}", with: " ")
        }
        for (s, v) in [
            ("12345 kWh", "12 345 kWh"), ("96.125 kWh", "96,125 kWh"), ("1234567,5 kWh", "1 234 567,5 kWh"), ("100 kWh", "100 kWh"), ("0,1 kWh", "0,1 kWh")
        ] { Tests.same(shown(s), v, "Sankey : étiquette de « \(s) »") }
        // J21 : une espace de milliers, comme Bulle l'écrit. Valeurs refaites en Python.
        for s in ["pour 1 000 m3/h", "pour 1\u{202f}000 m³/h", "1 000 m3/h", "pour 1000 m3/h"] {
            let q = AirText.parse("air 30 75 -> 24 50 " + s)
            Tests.same(q?.m3h, 1000, "air : débit « \(s) »")
            Tests.near(q.flatMap { q in q.second.map { AirChange(q.first, $0, m3h: q.m3h).total } }, -10.6407, 0.001, "air : bilan « \(s) »")
        }
        Tests.same(AirText.parse("air 30 75 -> 24 50 500 m3/h")?.m3h, 500, "air : débit collé aux deux nombres")
        Tests.near(AirText.parse("air 28 75 altitude 1 200 m")?.first.p, 87_715.52, 0.1, "air : altitude 1 200 m")
        Tests.near(AirText.parse("air 28 75 pression 101 325 Pa")?.first.p, 101_325, 1e-6, "air : pression 101 325 Pa")
        // J17 : la pression demandée survit au passage de la recherche à la fenêtre.
        for (s, p, w) in [("2 bar", 200_000.0, 8.94813), ("250 hPa", 25_000, 79.60186), ("950 hPa", 95_000, 0)] {
            let b = AirText.parse("air 28 75 pression " + s).map(AirBoard.init)
            Tests.near(b?.pressure, p, p * 1e-6, "air : fenêtre ouverte à \(s)")
            if w > 0 { Tests.near(b?.first.map { $0.w * 1000 }, w, 0.001, "air : eau à \(s)") }
        }
    }
}
#endif
