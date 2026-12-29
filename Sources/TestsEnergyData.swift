#if DEBUG
import AppKit

/// Essais du calcul : lecture des fichiers de mesures, statistiques, fréquences, courbe de charge.
/// Les valeurs attendues viennent d'un programme Python à part ou d'un calcul fait à la main.
enum TestsEnergyData {
    private static func read(_ s: String) -> CSVTable? { CSVRead.read(Data(s.utf8)) }
    static func run() {
        cells()
        stamps()
        files()
        clocks()
        summer()
        tracks()
        waves()
        loads()
        speed()
        tile()
    }

    private static func cells() {
        let comma = UInt8(ascii: ","), dot = UInt8(ascii: ".")
        for (s, d, v) in [
            ("12", dot, 12.0), ("-3,5", comma, -3.5), ("1 234,5", comma, 1234.5), ("1\u{202f}234,5", comma, 1234.5), ("1.234,5", comma, 1234.5),
            ("1,234.5", dot, 1234.5), ("1,234", dot, 1234), ("1,234", comma, 1.234),
            ("1.234.567", comma, 1_234_567), ("6,02e23", comma, 6.02e23), ("1E-3", dot, 0.001), ("+4", dot, 4), ("\u{2212}4", dot, -4), ("12 %", dot, 12),
            ("0,125", dot, 0.125)
        ] {
            Tests.near(CSVBytes.value(s, d), v, abs(v) * 1e-12, "case « \(s) »")
        }
        for s in ["", "NaN", "n/a", "-", "null"] { Tests.same(CSVBytes.value(s).isNaN, true, "case vide « \(s) »") }
        for s in ["abc", "1,2,3", "12 34", "1e400", "--5"] { Tests.same(CSVBytes.value(s), .infinity, "case illisible « \(s) »") }
        // La lecture rapide sur les octets donne la même chose.
        let b = Array(" -1234,5678 ".utf8)
        Tests.same(b.withUnsafeBufferPointer { CSVBytes.number($0.baseAddress!, 0, b.count, comma) }, -1234.5678, "octets")
    }

    private static func stamps() {
        func at(_ s: String, _ month: Bool = false) -> Double? {
            let b = Array(s.utf8)
            return b.withUnsafeBufferPointer { CSVStamp.read($0.baseAddress!, 0, b.count, monthFirst: month) }.map {
                Double($0.day) * 86_400 + $0.seconds
            }
        }
        for s in [
            "01/03/2026 12:30", "1/3/26 12h30", "2026-03-01T12:30:00", "2026-03-01 12:30:00.000", "20260301:1230", "20260301T123000",
            "01.03.2026 12:30:00", "01-03-2026 12:30 PM"
        ] {
            Tests.same(at(s), 1_772_368_200, "date « \(s) »")
        }
        Tests.same(at("03/01/2026 12:30", true), 1_772_368_200, "date américaine")
        Tests.same(at("29/02/2024"), 1_709_164_800, "29 février 2024")
        Tests.same(at("29/02/2023"), nil, "29 février 2023 n'existe pas")
        Tests.same(at("31/12/1999 23:59:59"), 946_684_799, "veille de 2000")
        Tests.same(at("2026-03-01 12:15 AM"), 1_772_368_200 - 12.25 * 3600, "minuit et quart")
        Tests.same(CSVStamp.of("2026-03-01T12:30:00+04:00")?.offset, 14_400, "fuseau +04:00")
        Tests.same(CSVStamp.of("2026-03-01T12:30:00Z")?.offset, 0, "fuseau Z")
        for s in ["12", "3,5", "2026-13-01", "32/01/2026", "25:00", "12:75", "01/03", "192.168.1.1"] { Tests.same(at(s), nil, "pas une date : « \(s) »") }
        Tests.same(FigureClock.civil(FigureClock.days(2028, 2, 29)).day, 29, "calendrier aller et retour")
        Tests.same(FigureClock.days(1970, 1, 1), 0, "origine du calendrier")
        Tests.same(FigureClock.full(1_772_368_200), "1 mars 2026 12:30", "date écrite")
    }

    private static func files() {
        let fr = read(
            "Date;Puissance (kW);Remarque\n01/03/2026 12:30;1 234,5;ok\n01/03/2026 13:00;-2,5;\n01/03/2026 13:30;;panne\n01/03/2026 14:00;4,25;ok\n")
        Tests.same(fr?.separator, ";", "séparateur français")
        Tests.same(fr?.decimal, ",", "virgule française")
        Tests.same(fr?.columns.first?.name, "Puissance", "nom de colonne")
        Tests.same(fr?.columns.first?.unit, "kW", "unité dans l'en-tête")
        Tests.same(fr?.columns.first?.missing, 1, "case manquante")
        Tests.same(fr?.columns.last?.text, true, "colonne de texte")
        Tests.same(fr?.time.first, 1_772_368_200, "première date")
        Tests.same(fr?.columns.first?.values.last, 4.25, "dernière valeur")
        Tests.same(fr?.plotted, [0], "colonnes à tracer")
        Tests.same(fr?.preview[safe: 3], ["01/03/2026 13:30", "", "panne"], "contenu montré tel quel")

        let us = read("time,power_kW,temp\n2026-03-01T12:30:00Z,1.5,20\n2026-03-01T12:40:00Z,2.5,21\n2026-03-01T12:50:00Z,3.5,22\n")
        Tests.same(us?.separator, ",", "séparateur virgule")
        Tests.same(us?.decimal, ".", "point décimal")
        Tests.same(us?.columns.first?.unit, "kW", "unité après un tiret bas")
        Tests.same(us?.columns.first?.values, [1.5, 2.5, 3.5], "valeurs")
        let units = read("Temps\tTension\tCourant\n(s)\t(V)\t(A)\n0\t1.5\t0.1\n0.5\t1.6\t0.2\n1\t1.7\t0.3\n")
        Tests.same(units?.separator, "tabulation", "tabulation")
        Tests.same(units?.columns.map(\.unit), ["V", "A"], "ligne d'unités")
        Tests.same(units?.time, [0, 0.5, 1], "temps écoulé")
        Tests.same(read("Temps (ms),U (V)\n0,1.5\n10,1.6\n20,1.7\n")?.time, [0, 0.01, 0.02], "millisecondes")
        Tests.same(read("Valeur\n1,5\n2,7\n3,9\n")?.columns.first?.values, [1.5, 2.7, 3.9], "une seule colonne à virgule")
        Tests.same(read("1.5\n2.7\n3.9\n")?.columns.first?.values, [1.5, 2.7, 3.9], "une colonne sans en-tête")
        Tests.same(read("x y\n1 2\n3 4\n5 6\n")?.columns.count, 2, "espaces")
        let quoted = read("\"Nom; long\";\"P (W)\"\n\"a;b\";\"1,5\"\n\"c\"\"d\";\"2,5\"\n\"e\nf\";\"3,5\"\n")
        Tests.same(quoted?.columns.first?.name, "Nom; long", "séparateur entre guillemets")
        Tests.same(quoted?.columns.last?.values, [1.5, 2.5, 3.5], "retour à la ligne entre guillemets")
        // Un fichier de PVGIS : préambule, tableau, notes en bas.
        let pvgis = read(
            "Latitude (decimal degrees):\t-20.900\nRadiation database:\tPVGIS-SARAH3\n\ntime,P,G(i)\n"
                + "20230101:0010,0.0,0.0\n20230101:0110,10.5,20\n20230101:0210,30.5,40\n20230101:0310,50.5,60\n\n"
                + "P: PV system power (W)\nPVGIS (c) European Union\n"
        )
        Tests.same(pvgis?.rows, 4, "préambule et notes ignorés")
        Tests.same(pvgis?.columns.first?.values.last, 50.5, "tableau après un préambule")
        Tests.same(pvgis?.columns.first?.name, "P", "en-tête après un préambule")

        let accents = "Température (°C);Débit\n1,5;2\n2,5;3\n3,5;4\n"
        for (d, n) in [
            (accents.data(using: .windowsCP1252)!, "Windows-1252"), (accents.data(using: .utf16)!, "UTF-16"),
            (Data([0xEF, 0xBB, 0xBF]) + Data(accents.utf8), "UTF-8 (BOM)"), (accents.data(using: .utf16LittleEndian)!, "UTF-16")
        ] {
            let t = CSVRead.read(d)
            Tests.same(t?.columns.first?.name, "Température", "encodage \(n)")
            Tests.same(t?.encoding, n, "nom de l'encodage")
            Tests.same(t?.columns.first?.unit, "°C", "unité, \(n)")
        }
        for s in ["", "bonjour", "a;b\nc;d\n", "\n\n\n", "{\"a\":1}"] { Tests.same(read(s) == nil, true, "pas un tableau : \(s.debugDescription)") }
        Tests.same(read("1;2\r3;4\r5;6\r")?.rows, 3, "retours chariot seuls")
    }

    private static func clocks() {
        let mdy = read("d,v\n03/13/2026,1\n03/14/2026,2\n03/15/2026,3\n")
        Tests.same(mdy?.time.first, Double(FigureClock.days(2026, 3, 13)) * 86_400, "jour après le mois")
        // Rien au-dessus de 12 dans les 400 premières lignes : l'ordre se découvre plus loin.
        let late = "d,v\n" + (0..<3000).map { "\($0 / 24 % 12 + 1)/\($0 % 28 + 1)/2026,\($0)" }.joined(separator: "\n")
        Tests.same(read(late)?.badTimes, 0, "ordre américain trouvé sur tout le fichier")
        let split = read("Date;Heure;P\n01/03/2026;12:30;1\n01/03/2026;13:00;2\n01/03/2026;13:30;3\n")
        Tests.same(split?.time, [1_772_368_200, 1_772_370_000, 1_772_371_800], "date et heure à part")
        Tests.same(split?.columns.map(\.name), ["P"], "l'heure n'est pas une mesure")
        let night = read("Heure;P\n23:00;1\n23:30;2\n00:00;3\n00:30;4\n")
        Tests.same(night?.time, [82_800, 84_600, 86_400, 88_200], "minuit passé")
        Tests.same(night?.dayless, true, "heures sans date")
        Tests.same(read("ts,v\n1772368200,1\n1772368260,2\n1772368320,3\n")?.time.first, 1_772_368_200, "secondes depuis 1970")
        let zone = read("t,v\n2026-03-01T12:30:00+04:00,1\n2026-03-01T13:00:00+04:00,2\n2026-03-01T13:30:00+04:00,3\n")
        Tests.same(zone?.time.first, 1_772_368_200, "l'heure écrite reste l'heure montrée")
        Tests.same(zone?.notes.count, 1, "fuseau annoncé")
        let mixed = read("t,v\n01/03/2026 13:00,2\n01/03/2026 12:30,1\n01/03/2026 13:30,3\n")
        Tests.same(mixed?.columns.first?.values, [1, 2, 3], "lignes triées par le temps")
    }

    /// Un an européen au pas de 30 minutes : après correction, plus aucun trou ni doublon.
    private static func summer() {
        func file(_ from: Double, _ n: Int, _ low: Double, _ high: Double) -> String {
            "Date;P\n"
                + (0..<n).map { k in
                    let real = from + Double(k) * 1800, shown = real + (real >= low && real < high ? 3600 : 0), s = Int(shown), d = s / 86_400,
                        c = FigureClock.civil(d)
                    return "\(FigureClock.two(c.day))/\(FigureClock.two(c.month))/\(c.year) \(FigureClock.hour(s - d * 86_400));\(k)"
                }.joined(separator: "\n")
        }
        // En 2026, l'heure change le 29 mars à 2 h et le 25 octobre à 3 h, soit 2 h d'hiver.
        let spring = Double(FigureClock.days(2026, 3, 29)) * 86_400 + 7200, autumn = Double(FigureClock.days(2026, 10, 25)) * 86_400 + 7200
        for (name, from, n) in [("mars", spring - 36_000, 60), ("octobre", autumn - 36_000, 60), ("l'année", spring - 80 * 86_400, 17_520)] {
            let t = read(file(from, n, spring, autumn))?.time ?? []
            Tests.same(t.count, n, "changement d'heure en \(name) : toutes les lignes")
            Tests.same(t.first, from, "changement d'heure en \(name) : départ")
            Tests.same(zip(t, t.dropFirst()).allSatisfy { $1 - $0 == 1800 }, true, "changement d'heure en \(name) : pas constant")
        }
        // La Réunion ne change pas d'heure : rien ne doit bouger.
        let flat = read(file(spring - 36_000, 60, .infinity, .infinity))
        Tests.same(flat?.time.last, spring - 36_000 + 59 * 1800, "sans changement d'heure")
        Tests.same(flat?.notes, [], "sans changement d'heure : aucune remarque")
    }

    private static func tracks() {
        let t = read(
            "Date;P\n01/03/2026 00:00;1\n01/03/2026 01:00;2\n01/03/2026 01:00;9\n01/03/2026 02:00;x\n"
                + "01/03/2026 03:00;4\n01/03/2026 04:00;5\n01/03/2026 08:00;6\n01/03/2026 09:00;7\n"
        )
        let d = t.map { DataTrack($0, 0) } ?? DataTrack()
        Tests.same(d.step, 3600, "pas médian")
        Tests.same(d.doubles, 1, "doublon")
        Tests.same(d.y, [1, 2, 4, 5, 6, 7], "première valeur gardée")
        Tests.same(d.missing, 1, "case illisible")
        Tests.same(d.gaps.count, 2, "trous")
        Tests.same(d.lost, 4 * 3600, "durée des trous")
        Tests.same(d.regular, true, "régulier malgré les trous")
        let v: [Double] = [1, 2, 4, 4, 5, 7, 9, 10, 12, 40], s = DataMath.spread(v)
        Tests.near(s?.mean, 9.4, 1e-9, "moyenne")
        Tests.near(s?.sd, 11.315672514, 1e-6, "écart type")
        Tests.near(s?.q1, 4, 1e-9, "premier quartile")
        Tests.near(s?.q3, 9.75, 1e-9, "troisième quartile")
        Tests.same(s?.up, 12, "moustache haute")
        Tests.same(s?.far, [40], "valeur isolée")
        Tests.same(s?.bars.reduce(0) { $0 + $1.value }, 10, "histogramme : toutes les valeurs")
        Tests.same(DataMath.spread([3, 3, 3])?.bars.count, 1, "valeurs toutes égales")
        Tests.same(DataMath.spread([]) == nil, true, "aucune valeur")
        // Un seul point haut parmi 100 000 : la courbe réduite le garde.
        let n = 100_000, times: [Double] = (0..<n).map { Double($0) }
        var wave: [Double] = times.map { sin($0 / 900) }
        wave[43_210] = 50
        wave[77_777] = -30
        let peak = DataTrack(t: times, y: wave, step: 1), r = DataMath.reduce(peak, 0, Double(n))
        Tests.same(r.count < 2300, true, "courbe réduite : \(r.count) points")
        Tests.same(r.contains { $0.x == 43_210 && $0.y == 50 } && r.contains { $0.x == 77_777 && $0.y == -30 }, true, "pics gardés")
        Tests.same(FigureAxis(low: 0, high: 1).ticks(5).map(\.text), ["0", "0,2", "0,4", "0,6", "0,8", "1,0"], "graduations")
        Tests.same(FigureAxis(low: 5, high: 5).ticks(5).count, 0, "axe vide")
    }

    private static func waves() {
        // 3 sin(2π 50 t) + 1,2 sin(2π 120,3 t) + 5, mille points par seconde.
        let n = 2000,
            y = (0..<n).map { i in
                let t = Double(i) / 1000
                return 5 + 3 * sin(2 * .pi * 50 * t) + 1.2 * sin(2 * .pi * 120.3 * t)
            }
        let w = DataMath.spectrum(DataTrack(t: (0..<n).map { Double($0) / 1000 }, y: y, step: 0.001, clock: .elapsed))
        Tests.near(w?.peaks.first?.frequency, 50, 0.05, "fréquence du premier sinus")
        Tests.near(w?.peaks.first?.amplitude, 3, 0.02, "amplitude du premier sinus")
        Tests.near(w?.peaks[safe: 1]?.frequency, 120.3, 0.05, "fréquence du second sinus")
        Tests.near(w?.peaks[safe: 1]?.amplitude, 1.2, 0.02, "amplitude du second sinus")
        Tests.same(w?.peaks.count, 2, "aucun autre pic")
        let m = 24 * 60, day = DataTrack(t: (0..<m).map { Double($0) * 3600 }, y: (0..<m).map { 10 + 4 * cos(2 * .pi * Double($0) / 24) }, step: 3600),
            x = DataMath.spectrum(day)
        Tests.near((x?.peaks.first?.frequency).map { 1 / $0 / 3600 }, 24, 0.05, "cycle de 24 h")
        Tests.near(x?.peaks.first?.amplitude, 4, 0.03, "amplitude du cycle")
        Tests.same(DataMath.spectrum(DataTrack(t: [0, 1], y: [1, 2], step: 1)) == nil, true, "trop peu de points")
    }

    private static func loads() {
        func day(_ skip: Range<Int> = 0..<0) -> DataTrack {
            let k = (0..<48).filter { !skip.contains($0) }
            return DataTrack(t: k.map { Double($0) * 1800 }, y: k.map { (24..<36).contains($0) ? 10_000 : 2000 }, step: 1800)
        }
        // Six heures à 10 kW, dix-huit heures à 2 kW : 60 + 36 = 96 kWh, moyenne 4 kW, facteur 0,4.
        let f = LoadCurve(day(), .w).flatMap { LoadFacts($0, share: 0.05) }
        Tests.near(f?.energy, 96, 1e-9, "énergie intégrée")
        Tests.near(f?.mean, 4, 1e-9, "puissance moyenne")
        Tests.near(f?.factor, 0.4, 1e-12, "facteur de charge")
        Tests.near(f?.base, 2, 1e-12, "talon")
        Tests.near(f?.peak, 10, 1e-12, "pointe")
        Tests.same(f?.peakAt, 43_200, "heure de la pointe")
        Tests.near(f?.full, 9.6, 1e-9, "durée à la pointe")
        Tests.same(f?.ranked.first?.y, 10, "monotone : début")
        Tests.same(zip(f?.ranked ?? [], f?.ranked.dropFirst() ?? []).allSatisfy { $0.y >= $1.y && $0.x <= $1.x }, true, "monotone décroissante")
        Tests.near(f?.ranked.last.map { Double($0.x) }, 100, 1e-9, "monotone : fin")
        // Deux heures de trou à 2 kW : 4 kWh de moins, rien n'est inventé.
        Tests.near(LoadCurve(day(4..<8), .w).flatMap { LoadFacts($0, share: 0.05) }?.energy, 92, 1e-9, "un trou n'est pas comblé")
        let ramp = DataTrack(t: (1...100).map { Double($0) * 3600 }, y: (1...100).map(Double.init), step: 3600)
        Tests.same(LoadCurve(ramp, .kw).flatMap { LoadFacts($0, share: 0.05) }?.base, 5, "talon : 5 % du temps sur 1 à 100")
        Tests.near(
            LoadCurve(DataTrack(t: [0, 1800, 3600], y: [1, 2, 3], step: 1800), .kwh).flatMap { LoadFacts($0, share: 0.05) }?.energy, 6, 1e-12,
            "kWh par pas")
        Tests.near(LoadCurve(DataTrack(t: [0, 1800, 3600], y: [1, 2, 3], step: 1800), .kwh)?.track.y.last, 6, 1e-12, "kWh par pas : puissance")
        // Index : 0, 10 puis 30 kWh, deux heures plus tard. Dix kilowatts tout du long, malgré le relevé sauté.
        let index = LoadCurve(DataTrack(t: [0, 3600, 10_800], y: [0, 10, 30], step: 3600), .indexKwh)
        Tests.same(index?.track.y, [10, 10], "index de compteur")
        Tests.near(index.flatMap { LoadFacts($0, share: 0.05) }?.energy, 30, 1e-12, "énergie d'un index")
        Tests.same(LoadCurve(DataTrack(t: [0, 3600, 7200], y: [90, 100, 5], step: 3600), .indexKwh)?.resets, 1, "compteur remis à zéro")
        // Relevés irréguliers : trapèzes. De 0 à 4 kW en ligne droite sur 4 h : 8 kWh.
        let odd = DataTrack(t: [0, 0.7, 1, 2.2, 3.1, 4].map { $0 * 3600 }, y: [0, 0.7, 1, 2.2, 3.1, 4], step: 3600)
        Tests.same(odd.regular, false, "pas irrégulier")
        Tests.near(LoadCurve(odd, .kw).flatMap { LoadFacts($0, share: 0.05) }?.energy, 8, 1e-9, "trapèzes")
        func guess(_ n: String, _ u: String, _ v: [Double] = [3, 1, 2]) -> LoadUnit? { LoadUnit.guess(.init(name: n, unit: u, values: v)) }
        Tests.same(
            [
                guess("P", "W"), guess("Puissance", "kW"), guess("Conso", "kWh"), guess("Conso", "Wh"), guess("Index", "kWh"),
                guess("Relevé", "kWh", [1, 2, 3]), guess("x", "", [900]), guess("x", "")
            ], [.w, .kw, .kwh, .wh, .indexKwh, .indexKwh, .w, .kw], "unité proposée")
    }

    /// 200 000 lignes de quatre colonnes en moins de deux secondes, en version d'essai non optimisée.
    private static func speed() {
        var b: [UInt8] = Array("Date;P (kW);U (V);T (°C)\n".utf8)
        b.reserveCapacity(9_000_000)
        for i in 0..<200_000 {
            let m = i % 1440, d = i / 1440, c = FigureClock.civil(20_454 + d)
            b += "\(FigureClock.two(c.day))/\(FigureClock.two(c.month))/\(c.year) \(FigureClock.hour(m * 60))".utf8
            b += ";\(i % 97),\(i % 10);23\(i % 9),5;2\(i % 7),25\n".utf8
        }
        let t0 = Date(), t = CSVRead.read(Data(b)), s = Date().timeIntervalSince(t0)
        Tests.same(t?.rows, 200_000, "200 000 lignes lues")
        Tests.same(t?.columns.count, 3, "200 000 lignes : colonnes")
        Tests.same(s < (Tests.virtual ? 10 : 2), true, "200 000 lignes en \(Fmt.n(s, 3)) s")
        guard CommandLine.arguments.contains("--detail"), let t else { return }
        print("lecture de 200 000 lignes (\(Fmt.bytes(Double(b.count)))) : \(Fmt.n(s, 3)) s")
        var marks = [Date()]
        let d = DataTrack(t, 0)
        marks.append(Date())
        _ = DataMath.spread(d.y)
        marks.append(Date())
        _ = DataMath.spectrum(d)
        marks.append(Date())
        _ = LoadCurve(d, .kw).flatMap { LoadFacts($0, share: 0.05) }
        marks.append(Date())
        _ = DataMath.reduce(d, d.t[0], d.t[d.t.count - 1])
        marks.append(Date())
        print("colonne, répartition, fréquences, charge, courbe réduite, en s :", zip(marks.dropFirst(), marks).map { Fmt.n($0.timeIntervalSince($1), 2) })
    }

    private static func tile() {
        let u = FileManager.default.temporaryDirectory.appending(path: "bulle-tuile-\(UUID().uuidString).csv")
        try? Data("Date;P (kW);T\n01/03/2026 12:00;1;20\n01/03/2026 13:00;2;21\n01/03/2026 14:00;3,5;22\n".utf8).write(to: u)
        defer { try? FileManager.default.removeItem(at: u) }
        let r = DataTileModel.read(u, "")
        Tests.same(r?.last, "3,5 kW", "tuile : dernière valeur")
        Tests.same(r?.values, [1, 2, 3.5], "tuile : courbe")
        Tests.same(DataTileModel.read(u, "t")?.last, "22", "tuile : colonne choisie")
        Tests.same(DataTileModel.parts("~/a b.csv ; Puissance").column, "Puissance", "tuile : colonne écrite")
        Tests.same(DataTileModel.parts("/x/a b.csv").path, "/x/a b.csv", "tuile : chemin")
    }
}
#endif
