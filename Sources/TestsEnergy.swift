#if DEBUG
import AppKit
import SwiftUI

/// Essais du chantier. panels : commandes dont la fenêtre s'ouvre sans matériel ; weird : textes abîmés ; logic : calculs ; clicks : fenêtres.
enum TestsEnergy {
    static let panels: [String] = ["Simulateur solaire", "Air humide", "Diagramme de Sankey", "Analyser un fichier de mesures…"]
    static func logic() {
        TestsEnergyData.run()
        TestsEnergyReading.run()
        TestsEnergyTruth.run()
        TestsEnergyChoices.run()
        TestsEnergyLab.run()
        MainActor.assumeIsolated { exports() }
    }
    /// La tuile lit son fichier, puis le relit seulement quand il a changé.
    @MainActor private static func tile(_ to: URL?) {
        let u = FileManager.default.temporaryDirectory.appending(path: "bulle-tuile-\(UUID().uuidString).csv"), size = CGSize(width: 320, height: 190)
        defer { try? FileManager.default.removeItem(at: u) }
        try? Data(DataExample.load.utf8).write(to: u)
        let
            h = NSHostingView(
                rootView: DataTile(text: u.path + " ; Température").padding(14).frame(width: size.width, height: size.height).background(Color(white: 0.15))
                    .foregroundStyle(.white).environment(\.colorScheme, .dark)), w = Bench.window(h, size)
        w.orderFrontRegardless()
        Bench.wait(1)
        if let to, let r = h.bitmapImageRepForCachingDisplay(in: h.bounds) {
            h.cacheDisplay(in: h.bounds, to: r)
            try? r.representation(using: .png, properties: [:])?.write(to: to.appending(path: "tuile.png"))
        }
        w.orderOut(nil)
        w.contentView = nil
        let m = DataTileModel(), text = u.path + " ; Puissance"
        func look() {
            m.look(text)
            Bench.wait(0.3)
        }
        look()
        Tests.same(m.title, "Puissance", "tuile : colonne demandée")
        let first = m.last, count = m.reads
        look()
        Tests.same(m.reads, count, "tuile : rien n'est relu si la date n'a pas changé")
        try? Data((DataExample.load + "01/07/2026 00:00;99;20\n").utf8).write(to: u)
        try? FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(60)], ofItemAtPath: u.path)
        look()
        Tests.same(m.last, "99 kW", "tuile : nouvelle valeur, avant \(first)")
        try? FileManager.default.removeItem(at: u)
        look()
        Tests.same(m.values.isEmpty && !m.note.isEmpty, true, "tuile : fichier retiré, signalé")
    }
    /// Les figures enregistrées en PNG se dessinent, sans être vides. ESSAI_PNG=dossier les garde pour les regarder.
    @MainActor private static func exports() {
        let to = ProcessInfo.processInfo.environment["ESSAI_PNG"].map { URL(fileURLWithPath: $0) }
        func check(_ name: String, _ d: Data?) {
            let i = d.flatMap { NSBitmapImageRep(data: $0) }, w = i?.pixelsWide ?? 0, h = i?.pixelsHigh ?? 0
            Tests.same(w > 1500 && h > 900, true, "PNG « \(name) » : \(w) × \(h)")
            // Une figure vide n'aurait que la couleur du fond.
            var seen: Set<String> = []
            if let i { for k in 0..<4000 { if let c = i.colorAt(x: (k * 37) % w, y: (k * 101) % h) { seen.insert("\(c)") } } }
            Tests.same(seen.count > 8, true, "PNG « \(name) » : dessin présent, \(seen.count) couleurs")
            if let to { try? d?.write(to: to.appending(path: name + ".png")) }
        }
        tile(to)
        check("air", AirView(b: AirBoard()).png())
        check("sankey", SankeyView(b: SankeyBoard(SankeyBoard.example)).png())
        let b = DataBoard()
        b.example()
        Bench.wait(0.1)
        for _ in 0..<100 where b.result?.facts == nil { Bench.wait(0.05) }
        for m in DataBoard.Mode.allCases where m != .sheet {
            b.mode = m
            if let r = b.result { check("mesures " + m.rawValue, DataPage(b: b, r: r).png()) } else { Tests.same(false, true, "exemple de mesures calculé") }
        }
        let s = SolarBoard(SolarCase())
        s.compute()
        for _ in 0..<100 where s.result == nil { Bench.wait(0.05) }
        for m in SolarBoard.Chart.allCases {
            s.chart = m
            if let r = s.result { check("solaire " + m.rawValue, SolarPage(b: s, r: r).png()) } else { Tests.same(false, true, "exemple solaire calculé") }
        }
    }

    static var weird: [Weird.Target] {
        let csv = [
            "Date;P (kW);T\n01/03/2026 12:30;1,5;20\n01/03/2026 13:00;2,5;21\n01/03/2026 13:30;;22\n",
            "time,power_kW\n2026-03-01T12:30:00+04:00,1.5\n2026-03-01T12:40:00Z,2.5\n", "a b c\n1 2 3\n4 5 6\n",
            "Temps\tU\n(s)\t(V)\n0\t1.5\n0.5\t1.6\n", "\"x;y\";\"P\"\n\"a\";\"1,5\"\n\"b\"\"c\";\"2.234,5\"\n", "Heure;P\n23:30;1\n00:00;2\n",
            "ts,v\n1772368200,1\n1772368260,2\n", "1,5\n2,5\n", "Temps (heures);P (MWh)\n0,5;1,532\n1,0;2.104\n1,5;987\n",
            "Date;P\n45292,5;1,234\n45292,6;1.234.567\n45292,7;0\n", "Heure (UTC+4);E (kWh)\n03/04/2026 2:15 PM;1\n03/04/2026 1:15 PM;2\n",
            "29/03/2026 01:30;1\n29/03/2026 03:00;2\n25/10/2026 02:00;3\n25/10/2026 02:00;4\n"
        ]
        return [
            Weird.Target(name: "mesures", seeds: csv, share: 0.5) { s in
                // Les choix imposés par l'utilisateur ne doivent pas planter plus que les autres.
                for w in [CSVWish(decimal: CSVSigns.comma, monthFirst: true, tick: 60), CSVWish(decimal: CSVSigns.dot, monthFirst: false)] {
                    _ = CSVRead.read(Data(s.utf8), w)
                }
                guard let t = CSVRead.read(Data(s.utf8)) else { return }
                _ = LoadUnit.column(t).map { LoadUnit.read(t.columns[$0]) }
                for k in t.plotted {
                    let d = DataTrack(t, k, step: 1)
                    _ = DataMath.spread(d.y).map { DataFigures.spread($0, title: "") }
                    _ = DataMath.spectrum(d).map {
                        [DataFigures.waves($0, step: d.step, period: true, title: ""), DataFigures.waves($0, step: d.step, period: false, title: "")]
                    }
                    if let a = d.t.first, let b = d.t.last, b > a {
                        for x in [DataFigures.curve(DataMath.reduce(d, a, b), d, a...b, title: "")] {
                            _ = x.x.ticks(8)
                            _ = x.y.ticks(8)
                        }
                    }
                    for u in LoadUnit.allCases {
                        if let c = LoadCurve(d, u) {
                            _ = LoadFacts(c, share: 0.05).map(DataFigures.ranked)
                            _ = MeasuredLoad(c, name: "x")?.hourly(from: 0, count: 48, zone: .gmt)
                        }
                    }
                    _ = d.t.first.map(d.date)
                }
            },
            Weird.Target(
                name: "cases et dates",
                seeds: ["1 234,5", "1.234,56", "-3e5", "01/03/2026 12:30", "2026-03-01T12:30:00+04:00", "20260301:1230", "12h30", "2:15 PM", "NaN"]
            ) { s in
                _ = CSVBytes.value(s)
                _ = [CSVUnits.valid(s), CSVUnits.offset(s) == nil, CSVUnits.time(name: s, unit: "").written]
                let b = Array(s.utf8)
                b.withUnsafeBufferPointer { p in
                    if let q = p.baseAddress {
                        _ = CSVBytes.number(q, 0, b.count, 44)
                        for m in [true, false] { _ = CSVStamp.read(q, 0, b.count, monthFirst: m) }
                    }
                }
                if let v = CSVStamp.of(s) { _ = FigureClock.full(Double(v.day) * 86_400 + v.seconds) }
                if let v = Double(fr: s) {
                    _ = FigureClock.full(v)
                    _ = FigureClock.span(v)
                    _ = FigureClock.ticks(v, v * 2, 6)
                    _ = FigureAxis.around(v, v * 3).ticks(6)
                }
            },
            Weird.Target(
                name: "air humide",
                seeds: [
                    "air 28 °C 75 %", "air 28 75 altitude 800 m", "air 30°C 75% -> 24°C 50% pour 500 m3/h pression 950 hPa", "air -5 80",
                    "échangeur contre-courant NUT 2 Cr 0,5", "echangeur calandre ntu 3 cr 1"
                ]
            ) { s in
                _ = EnergySearch.answers(s)
                if let q = AirText.parse(s) {
                    let b = AirBoard(q)
                    _ = b.report
                    _ = AirChart.bounds([q.first, q.second].compactMap { $0 })
                }
            },
            Weird.Target(
                name: "sankey",
                seeds: [SankeyBoard.example, "A [10] B\nB [8] C\nC [2] A", "' x\nA [1 MWh] B\n:A #FF0000\nB [1 250,5 kWh] C", "A [5] A\nA [x] B\n[3] C"],
                share: 0.4
            ) { s in
                let k = Sankey.parse(s)
                _ = k.svg(CGSize(width: 700, height: 400), dark: true)
            },
            Weird.Target(
                name: "solaire",
                seeds: [
                    "{\"outputs\":{\"hourly\":[{\"time\":\"20230101:0010\",\"P\":12.5}]}}",
                    "1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20 21 22 23 24", "~/a.csv ; P"
                ], share: 0.4
            ) { s in
                _ = PVHours.read(Data(s.utf8), year: 2023)
                _ = LoadShape(kind: .custom, hours: s).weights(weekend: false)
                _ = DataTileModel.parts(s)
                if let v = Double(fr: s) {
                    _ = SunPath.tilt(v)
                    _ = SunPath.side(v)
                    _ = HumidAir(v, v)?.facts
                    _ = HumidAir.pressure(altitude: v)
                }
            }
        ]
    }

    // MARK: Vrais parcours

    static func clicks() {
        air()
        sankey()
        data()
        solar()
        TestsEnergyClicks.run()
    }
    private static func shows(_ w: NSWindow, _ s: String) -> Bool { Clicks.tree(w).contains { $0.label.contains(s) || $0.value.contains(s) } }
    /// Écrit dans un champ, puis en sort : c'est là que SwiftUI prend la valeur.
    private static func fill(_ w: NSWindow, _ name: String, _ v: String) {
        guard let n = Clicks.find(w, name, role: "AXTextField") else { return Clicks.check(false, "champ « \(name) » introuvable dans « \(w.title) »") }
        Clicks.press(w, n)
        if let t = w.firstResponder as? NSTextView { t.selectAll(nil) }
        Clicks.type(w, v)
        w.makeFirstResponder(nil)
        Clicks.pump(0.2)
    }

    private static func air() {
        guard let w = Clicks.open("Air humide") else { return }
        Clicks.check(shows(w, "Froid à fournir"), "bilan entre deux états")
        Clicks.click(w, "Comparer à un second état", role: "AXCheckBox")
        Clicks.check(!shows(w, "Froid à fournir"), "un seul état : plus de bilan")
        fill(w, "Température", "25")
        fill(w, "Humidité relative", "50")
        Clicks.check(Clicks.until { shows(w, "13,9 °C") && shows(w, "9,88") }, "25 °C et 50 % : rosée 13,9 °C et 9,88 g/kg")
        w.close()
    }
    private static func sankey() {
        guard let w = Clicks.open("Diagramme de Sankey") else { return }
        guard let area = Clicks.tree(w).first(where: { $0.role == "AXTextArea" }) else { return Clicks.check(false, "texte des flux") }
        Clicks.press(w, area)
        if let t = w.firstResponder as? NSTextView { t.selectAll(nil) }
        Clicks.type(w, "Chaudière [100 kWh] Départ\nDépart [80 kWh] Radiateurs\n")
        Clicks.check(Clicks.until { shows(w, "écart 20") }, "écart entre entrée et sortie signalé")
        Clicks.click(w, "Remettre l'exemple", role: "AXButton")
        Clicks.check(Clicks.until { !shows(w, "écart 20") && shows(w, "Panneaux PV") }, "exemple remis")
        w.close()
    }
    private static func data() {
        let u = FileManager.default.temporaryDirectory.appending(path: "clics-\(UUID().uuidString).csv")
        try? Data(
            ("Date;Puissance (kW);Tension (V)\n"
                + (0..<672).map { k in
                    "\(FigureClock.two(k / 48 + 1))/03/2026 \(FigureClock.hour(k % 48 * 1800));\((24..<36).contains(k % 48) ? 10 : 2);\(230 + k % 3)"
                }.joined(separator: "\n")).utf8
        ).write(to: u)
        defer { try? FileManager.default.removeItem(at: u) }
        guard let w = Clicks.open("Analyser un fichier de mesures…") else { return }
        Clicks.click(w, "Voir un exemple", role: "AXButton")
        Clicks.check(Clicks.until { shows(w, "1\u{202f}430 lignes") }, "exemple lu")
        w.close()
        DataBoard.show(u)
        Clicks.pump(0.3)
        guard let d = NSApp.windows.first(where: { $0.title == DataBoard.title && $0.isVisible }) else {
            return Clicks.check(false, "fenêtre des mesures")
        }
        Clicks.check(Clicks.until { shows(d, "672 lignes") }, "fichier lu")
        Clicks.click(d, "Courbe de charge", role: "AXRadioButton")
        Clicks.check(Clicks.until { shows(d, "1\u{202f}344 kWh") && shows(d, "40 %") }, "quatorze jours à 96 kWh, facteur de charge 40 %")
        for (n, s) in [("Fréquences", "24 h"), ("Répartition", "Médiane"), ("Contenu", "01/03/2026 00:30"), ("Courbe", "Valeur moyenne")] {
            Clicks.click(d, n, role: "AXRadioButton")
            Clicks.check(Clicks.until { shows(d, s) }, "vue « \(n) » : \(s)")
        }
        Clicks.click(d, "Zoom avant", role: "AXButton")
        Clicks.check(Clicks.find(d, "Tout voir", role: "AXButton") != nil, "retour à la vue entière proposé")
        Clicks.click(d, "Tout voir", role: "AXButton")
        d.close()
    }
    private static func solar() {
        guard let w = Clicks.open("Simulateur solaire") else { return }
        Clicks.check(Clicks.until { shows(w, "kWh/kWc") }, "résultat affiché sans réseau")
        Clicks.check(shows(w, "Ordre de grandeur"), "calcul de secours annoncé")
        fill(w, "Latitude", "45,75")
        Clicks.check(Clicks.until { shows(w, "° sud") }, "hémisphère nord : panneaux au sud")
        fill(w, "Latitude", "-20,9")
        Clicks.check(Clicks.until { shows(w, "° nord") }, "hémisphère sud : panneaux au nord")
        fill(w, "Azimut", "0")
        Clicks.check(Clicks.until { shows(w, "lui tournent le dos") }, "panneaux du mauvais côté signalés")
        fill(w, "Azimut", "180")
        // La valeur suit la frappe, sans attendre de quitter le champ ; un point vaut une virgule ; une valeur absurde est ramenée dans les bornes.
        if let n = Clicks.find(w, "Puissance crête", role: "AXTextField") {
            Clicks.press(w, n)
            (w.firstResponder as? NSTextView)?.selectAll(nil)
            Clicks.type(w, "4.5")
            Clicks.check(Clicks.until { shows(w, "pour 9\u{202f}000 € investis") }, "4.5 kWc pris pendant la frappe")
        }
        fill(w, "Pertes du système", "900")
        Clicks.check(Clicks.find(w, "Pertes du système", role: "AXTextField")?.value == "60", "pertes ramenées à 60 %")
        fill(w, "Pertes du système", "14")
        fill(w, "Capacité utile", "5")
        Clicks.check(Clicks.until { shows(w, "points") && Clicks.find(w, "Rendement aller-retour") != nil }, "batterie prise en compte")
        for n in ["Journée moyenne", "Trésorerie", "Par mois"] { Clicks.click(w, n, role: "AXRadioButton") }
        w.close()
        // Une courbe de charge arrive par le menu des fichiers.
        let u = FileManager.default.temporaryDirectory.appending(path: "clics-\(UUID().uuidString).csv")
        try? Data(DataExample.load.utf8).write(to: u)
        defer { try? FileManager.default.removeItem(at: u) }
        SolarBoard.show(file: u)
        Clicks.pump(0.3)
        guard let f = NSApp.windows.first(where: { $0.title == SolarBoard.title && $0.isVisible }) else {
            return Clicks.check(false, "fenêtre du simulateur")
        }
        Clicks.check(Clicks.until { shows(f, "Fichier de 29,8 jours") && shows(f, "Puissance : Puissance en kW") }, "consommation reprise du fichier")
        f.close()
    }
}
#endif
