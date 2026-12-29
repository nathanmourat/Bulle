#if DEBUG
import AppKit

/// Essais du calcul : air humide, échangeur, Sankey, soleil, batterie, argent.
/// Valeurs attendues : saturation de l'IAPWS-IF97 et bilans refaits en Python, équations d'échangeur intégrées pas à pas,
/// exemple publié du NREL pour le soleil.
enum TestsEnergyLab {
    static func run() {
        air()
        airText()
        exchanger()
        sankey()
        sun()
        shapes()
        battery()
        money()
        pvgis()
    }

    private static func air() {
        // t, humidité : eau (g/kg), rosée, humide, enthalpie, volume.
        for (t, rh, w, dew, wet, h, v) in [
            (25.0, 50.0, 9.8827, 13.864, 17.889, 50.326, 0.8580), (28, 75, 17.9162, 23.153, 24.457, 73.909, 0.8777),
            (30, 75, 20.1845, 25.081, 26.309, 81.788, 0.8867), (35, 20, 6.9875, 8.707, 18.869, 53.141, 0.8828),
            (5, 80, 4.3145, 1.842, 3.588, 15.861, 0.7934)
        ] {
            let a = HumidAir(t, rh), n = "air \(Int(t)) °C \(Int(rh)) %"
            Tests.near(a.map { $0.w * 1000 }, w, w * 0.001, n + " : eau")
            Tests.near(a?.dew, dew, 0.02, n + " : rosée")
            Tests.near(a?.wet, wet, 0.03, n + " : humide")
            Tests.near(a?.enthalpy, h, 0.05, n + " : enthalpie")
            Tests.near(a?.volume, v, 0.0002, n + " : volume")
        }
        Tests.near(HumidAir.saturation(20), 2339.2, 2.5, "saturation à 20 °C")
        Tests.near(HumidAir.saturation(-10), 259.9, 0.3, "saturation sur la glace")
        Tests.near(HumidAir.saturation(0.01), 611.657, 0.6, "point triple")
        Tests.near(HumidAir.saturation(100), 101_418, 150, "ébullition")
        Tests.near(HumidAir.pressure(altitude: 800), 92_076, 1, "pression à 800 m")
        let high = HumidAir(28, 75, pressure: HumidAir.pressure(altitude: 800))
        Tests.near(high.map { $0.w * 1000 }, 19.773, 0.02, "eau à 800 m")
        Tests.near(high?.wet, 24.367, 0.03, "température humide à 800 m")
        Tests.near(HumidAir(20, 100)?.dew, 20, 1e-6, "air saturé : rosée")
        Tests.near(HumidAir(20, 100)?.wet, 20, 1e-3, "air saturé : humide")
        Tests.same(HumidAir(20, 0)?.dew, nil, "air sec : pas de rosée")
        // Bulbe gelé : bilan refait en Python avec l'enthalpie de la glace.
        Tests.near(HumidAir(2, 40)?.wet, -2.051, 0.05, "température humide sous zéro")
        Tests.near(HumidAir(-10, 60)?.wet, -11.307, 0.05, "température humide d'un air froid")
        Tests.same(HumidAir(-5, 70)?.facts.first?.name, "Point de givre", "givre sous 0 °C")
        for (t, rh) in [(200.0, 50.0), (20, 101), (20, -1), (120, 100), (.nan, 50)] {
            Tests.same(HumidAir(t, rh) == nil, true, "air impossible : \(t) °C, \(rh) %")
        }
        if let a = HumidAir(30, 75), let b = HumidAir(24, 50) {
            let c = AirChange(a, b, m3h: 500)
            Tests.near(c.total, -5.321, 0.005, "bilan : total")
            Tests.near(c.sensible, -0.9618, 0.001, "bilan : sensible")
            Tests.near(c.latent, -4.3592, 0.005, "bilan : latent")
            Tests.near(c.water, 6.138, 0.01, "bilan : condensats")
            Tests.near(c.sensible + c.latent, c.total, 1e-12, "bilan : la somme")
            Tests.same(c.needsReheat, true, "réchauffage nécessaire")
            Tests.near(AirChange(b, a, m3h: 500).water, -6.37, 0.02, "humidification : eau à ajouter")
        }
        if let a = HumidAir(30, 50), let b = HumidAir(15, 90) {
            let s = AirChange(a, b, m3h: 1000).surface
            Tests.same(s.map { $0 < 15 && $0 > 5 }, true, "surface d'une batterie froide : \(String(describing: s))")
        }
        Tests.same(AirBoard.height(HumidAir.pressure(altitude: 1200)), 1200, "altitude retrouvée")
    }

    private static func airText() {
        for s in ["air 28 °C 75 %", "air 28 75", "Air 28°C, 75% HR", "air humide 28 °C et 75 %", "air 28°c 75", "air  28\u{a0}°C   75\u{202f}%"] {
            let q = AirText.parse(s)
            Tests.same(q.map { [$0.first.t, $0.first.rh, $0.first.p] }, [28, 75, 101_325], "lu : « \(s) »")
            Tests.same(q?.second == nil, true, "un seul état : « \(s) »")
        }
        for s in ["air 30 °C 75 % -> 24 °C 50 % pour 500 m3/h", "air 30°C 75% → 24°C 50% 500 m³/h", "air 30 75 -> 24 50 pour 500 m3/h"] {
            let q = AirText.parse(s)
            Tests.same(q.map { [$0.first.t, $0.second?.t ?? 0, $0.second?.rh ?? 0, $0.m3h] }, [30, 24, 50, 500], "bilan lu : « \(s) »")
        }
        Tests.near(AirText.parse("air 28 °C 75 % altitude 800 m")?.first.p, 92_076, 1, "altitude lue")
        Tests.near(AirText.parse("air 28 75 pression 950 hPa")?.first.p, 95_000, 1e-6, "pression lue")
        Tests.near(AirText.parse("air 30 75 -> 24 50 pour 0,5 m3/s")?.m3h, 1800, 1e-9, "débit en m³/s")
        for s in ["air", "aire", "airbus", "air france", "aire 5 m^2", "air 28", "air liquide 12", "28 75", "air 28 °C 175 %"] {
            Tests.same(AirText.parse(s) == nil, true, "pas de l'air : « \(s) »")
        }
        Tests.same(
            Science.answers("air 28 °C 75 %").first?.name.hasPrefix("Rosée 23,2 °C"), true,
            "réponse de la recherche : \(Science.answers("air 28 °C 75 %").first?.name ?? "rien")")
        Tests.same(Science.answers("air 30 °C 75 % -> 24 °C 50 % pour 500 m3/h").first?.name, "Froid à fournir : 5,32 kW", "bilan dans la recherche")
        Tests.same(Science.answers("air 24 50 -> 30 75 pour 500 m3/h").first?.name.hasPrefix("Chaleur"), true, "signe du bilan")
        Tests.same(Calc.answer("air 28 °C 75 %")?.text, nil, "l'air n'est pas un calcul")
        // Une recherche ordinaire ne doit rien coûter.
        let t = Date()
        for _ in 0..<2000 {
            _ = EnergySearch.answers("safari")
            _ = EnergySearch.answers("aire du cercle")
            _ = EnergySearch.answers("2+3*4")
        }
        let us = Date().timeIntervalSince(t) / 6000 * 1e6
        Tests.same(us < 100, true, "sortie rapide : \(Fmt.n(us, 3)) µs")
    }

    private static func exchanger() {
        Tests.near(Exchanger.efficiency(.counter, ntu: 2, ratio: 0.5), 0.774600, 1e-5, "contre-courant")
        Tests.near(Exchanger.efficiency(.parallel, ntu: 2, ratio: 0.5), 0.633476, 1e-5, "co-courant")
        Tests.near(Exchanger.efficiency(.counter, ntu: 3, ratio: 1), 0.75, 1e-9, "contre-courant équilibré")
        for k in Exchanger.Kind.allCases {
            Tests.near(Exchanger.efficiency(k, ntu: 1, ratio: 0), 1 - exp(-1), 1e-9, "condenseur, \(k.rawValue)")
            Tests.near(Exchanger.efficiency(k, ntu: 1, ratio: 1e-4), 1 - exp(-1), 1e-3, "continuité, \(k.rawValue)")
            Tests.same(Exchanger.efficiency(k, ntu: 0, ratio: 0.5), 0, "surface nulle, \(k.rawValue)")
        }
        let one = Exchanger.efficiency(.counter, ntu: 2, ratio: 0.8)
        for k in [Exchanger.Kind.parallel, .shell, .cross] {
            Tests.same(Exchanger.efficiency(k, ntu: 2, ratio: 0.8) < one, true, "le contre-courant est le meilleur : \(k.rawValue)")
        }
        Tests.same(Science.answers("échangeur contre-courant NUT 2 Cr 0,5").first?.name, "Efficacité : 77,46 %", "échangeur dans la recherche")
        Tests.same(Science.answers("echangeur co-courant ntu=2 cr=0.5").first?.name, "Efficacité : 63,35 %", "co-courant dans la recherche")
        for s in ["échangeur", "échangeur NUT 2", "échanger 2", "é"] { Tests.same(Exchanger.answers(s).count, 0, "pas un échangeur : \(s)") }
    }

    private static func sankey() {
        let s = Sankey.parse(
            "' commentaire\nPanneaux PV [100 kWh] Onduleur\nOnduleur [96] Bâtiment\n// autre\nOnduleur [4 kWh] Pertes conversion\n\n:Onduleur #E76624")
        Tests.same(s.names, ["Panneaux PV", "Onduleur", "Bâtiment", "Pertes conversion"], "étapes")
        Tests.same(s.flows.map(\.value), [100, 96, 4], "flux")
        Tests.same(s.unit, "kWh", "unité")
        Tests.same(s.notes, [], "bilan juste : aucune remarque")
        Tests.same(s.colors[1], "E76624", "couleur choisie")
        Tests.same(Sankey.parse("A [1 MWh] B\nB [500 kWh] C\nB [0,5 MWh] D").flows.map(\.value), [1, 0.5, 0.5], "kWh et MWh ramenés à la même unité")
        Tests.same(Sankey.parse("A [1 kWh] B\nB [2 kW] C").flows.count, 1, "énergie et puissance ne se mélangent pas")
        Tests.same(Sankey.parse("A [2] B\nA [3] B").flows.map(\.value), [5], "flux répété : additionné")
        Tests.same(Sankey.parse("A [1 250,5 kWh] B").flows.first?.value, 1250.5, "milliers et virgule")
        Tests.same(Sankey.parse("A [100] B\nB [90] C").notes.count, 1, "écart signalé")
        Tests.same(Sankey.parse("A [100] A").flows.count, 0, "flux vers soi-même")
        Tests.same(Sankey.parse("bonjour\nA [x] B\nA [-5] B\n[5] B").flows.count, 0, "lignes non comprises")
        let loop = Sankey.parse("A [10] B\nB [8] C\nC [2] A")
        Tests.same(loop.flows.map(\.back), [false, false, true], "boucle repérée")
        for (n, x) in [
            ("simple", s), ("boucle", loop), ("exemple", Sankey.parse(SankeyBoard.example)),
            ("large", Sankey.parse((0..<40).map { "S\($0 % 7) [\($0 + 1)] M\($0 % 5)\nM\($0 % 5) [\($0 + 1)] F\($0)" }.joined(separator: "\n")))
        ] {
            let p = SankeyPlan(x, CGSize(width: 900, height: 500)), byColumn = Dictionary(grouping: p.nodes, by: \.column).values
            Tests.same(
                byColumn.allSatisfy { g in
                    let l = g.sorted { $0.y < $1.y }
                    return zip(l, l.dropFirst()).allSatisfy { $1.y - $0.y - $0.height >= SankeyPlan.pad - 0.01 }
                }, true, "étiquettes sans chevauchement, \(n)")
            Tests.same(
                p.nodes.allSatisfy { $0.y >= 0 && $0.y + $0.height <= p.size.height && $0.x >= 0 && $0.x + SankeyPlan.bar <= p.size.width }, true,
                "étapes dans le cadre, \(n)")
            Tests.same(p.bands.allSatisfy { $0.back || p.nodes[$0.from].column < p.nodes[$0.to].column }, true, "flux de gauche à droite, \(n)")
            for (i, a) in p.nodes.enumerated() {
                Tests.same(p.bands.filter { $0.from == i }.reduce(0) { $0 + $1.width } <= a.height + 1.01, true, "flux contenus dans l'étape \(i), \(n)")
            }
            Tests.same(XMLParser(data: Data(x.svg(CGSize(width: 900, height: 500), dark: false).utf8)).parse(), true, "SVG lisible, \(n)")
        }
        let nasty = Sankey.parse("<script>alert('a')</script> & \"b\" [5] C\u{1}D").svg(CGSize(width: 600, height: 300), dark: true)
        Tests.same(nasty.contains("<script>"), false, "SVG : texte échappé")
        Tests.same(XMLParser(data: Data(nasty.utf8)).parse(), true, "SVG lisible avec des signes réservés")
        Tests.same(Sankey.parse("").svg(CGSize(width: 600, height: 300), dark: true).hasSuffix("</svg>\n"), true, "SVG vide")
    }

    private static func sun() {
        // La règle qui compte : La Réunion regarde le nord.
        Tests.same(SunPath.azimuth(-20.9), 180, "La Réunion : plein nord")
        Tests.same(SunPath.azimuth(45.75), 0, "Lyon : plein sud")
        Tests.same(SunPath.azimuth(-0.1), 180, "juste sous l'équateur : nord")
        Tests.same(SunPath.side(180), "nord", "180° : nord")
        Tests.same([0, 90, -90, -180, 45].map { SunPath.side($0) }, ["sud", "ouest", "est", "nord", "sud-ouest"], "noms des azimuts")
        var c = SolarCase()
        c.move(lat: 45.75, lon: 4.85)
        Tests.same(c.azimuth, 0, "nouveau lieu au nord : sud")
        c.move(lat: -20.9, lon: 55.5)
        Tests.same(c.azimuth, 180, "nouveau lieu au sud : nord")
        Tests.near(c.tilt, 22, 1, "inclinaison à La Réunion")
        Tests.near(SunPath.tilt(45.75), 35, 3, "inclinaison à Lyon")
        Tests.same(SunPath.wrongSide(0, lat: -20.9), true, "plein sud à La Réunion : signalé")
        Tests.same(SunPath.wrongSide(180, lat: -20.9), false, "plein nord à La Réunion")
        Tests.same(SunPath.wrongSide(90, lat: 45), false, "plein ouest : pas une erreur")
        // Exemple publié du NREL (Reda et Andreas) : Golden, 17 octobre 2003, 12 h 30 min 30 s, UTC - 7. Zénith 50,11°, azimut 194,34° depuis le nord.
        let s = SunPath.sun(Double(FigureClock.days(2003, 10, 17)) * 86_400 + 19.5 * 3600 + 30, lat: 39.742476, lon: -105.1786)
        Tests.near(acos(s.up) * 180 / .pi, 50.11, 0.3, "hauteur du soleil, exemple du NREL")
        Tests.near((atan2(s.east, s.north) * 180 / .pi + 360).truncatingRemainder(dividingBy: 360), 194.34, 0.4, "direction du soleil, exemple du NREL")
        func yield(_ lat: Double, _ lon: Double, _ az: Double) -> Double {
            PVHours.geometric(lat: lat, lon: lon, tilt: SunPath.tilt(lat), azimuth: az, loss: 14, share: SolarCase().share, year: 2023).total
        }
        // PVGIS donnait 1 555 kWh/kWc à Saint-Denis (22°, plein nord, 14 % de pertes). À Lyon, 1 300 est l'ordre de grandeur habituel.
        let north = yield(-20.9, 55.48, 180), south = yield(-20.9, 55.48, 0), lyon = yield(45.75, 4.85, 0)
        Tests.near(north, 1555, 155, "La Réunion, secours")
        Tests.near(lyon, 1300, 195, "Lyon, secours")
        Tests.same(south < north * 0.88, true, "plein sud à La Réunion produit moins : \(Int(south)) contre \(Int(north))")
        if CommandLine.arguments.contains("--detail") {
            print("secours, kWh/kWc : La Réunion \(Int(north)) au nord, \(Int(south)) au sud ; Lyon \(Int(lyon))")
        }
        Tests.same(PVHours.hours(2024), 8784, "année bissextile")
        c.zone = ""
        c.offset = 5.5
        Tests.same(c.clock.secondsFromGMT(), 19_800, "décalage écrit à la main")
        c.zone = "Europe/Paris"
        Tests.same(c.clock.secondsFromGMT(for: Date(timeIntervalSince1970: 1_782_864_000)), 7200, "fuseau d'une ville : heure d'été comprise")
        Tests.same(["0,5", "0.5", "-20,9", "1 200", "-"].map(FrenchNumber.read), [0.5, 0.5, -20.9, 1200, nil], "champs : virgule ou point")
        Tests.same([-20.9, 4000].map(FrenchNumber.write), ["-20,9", "4000"], "champs : écriture")
        Tests.same(PVHours.hours(2023), 8760, "année ordinaire")
    }

    private static func shapes() {
        let start = PVHours(year: 2023).start, run = TimeZone(identifier: "Indian/Reunion")!, paris = TimeZone(identifier: "Europe/Paris")!
        for k in LoadShape.Kind.allCases {
            let l = LoadShape(kind: k, yearly: 5000).hourly(from: start, count: 8760, zone: run)
            Tests.near(l.reduce(0, +), 5000, 1e-6, "consommation annuelle, \(k.name)")
        }
        var only = LoadShape(kind: .flat, yearly: 0, moved: 4, from: 10, length: 2)
        let l = only.hourly(from: start, count: 8760, zone: run)
        Tests.near(l[6], 2, 1e-9, "piloté à 10 h à La Réunion : 6 h UTC")
        Tests.near(l[8], 0, 1e-9, "piloté : fini à midi")
        Tests.near(l.reduce(0, +), 365 * 4, 1e-6, "piloté : quatre kWh par jour")
        let p = only.hourly(from: start, count: 8760, zone: paris)
        Tests.near(p[9], 2, 1e-9, "piloté à Paris en hiver : 9 h UTC")
        Tests.near(p[180 * 24 + 8], 2, 1e-9, "piloté à Paris en été : 8 h UTC")
        only.from = 23
        only.length = 3
        let late = only.hourly(from: start, count: 8760, zone: TimeZone(secondsFromGMT: 0)!)
        Tests.near(late[24 + 1], 4.0 / 3, 1e-9, "piloté qui passe minuit")
        Tests.near(late[24 + 2], 0, 1e-9, "piloté : fini à 2 h")
        let half = LoadShape(kind: .office, yearly: 1000).hourly(from: start, count: 8760, zone: TimeZone(identifier: "Asia/Kolkata")!)
        Tests.near(half.reduce(0, +), 1000, 1e-6, "fuseau à la demi-heure")
        Tests.same(LoadShape.read("1 2,5 ; 3").count, 3, "valeurs lues")
        Tests.same(LoadShape(kind: .custom, hours: "1 2 3").weights(weekend: false), Array(repeating: 1, count: 24), "valeurs incomplètes : forme plate")
        // Un fichier de dix jours : 1 kW, et 3 kW de 10 h à 12 h. La journée moyenne est répétée sur l'année.
        let t = (0..<480).map { Double(FigureClock.days(2026, 6, 1)) * 86_400 + Double($0) * 1800 },
            y = (0..<480).map { (20..<24).contains($0 % 48) ? 3.0 : 1 }
        let m = LoadCurve(DataTrack(t: t, y: y, step: 1800), .kw).flatMap { MeasuredLoad($0, name: "essai") },
            h = m?.hourly(from: start, count: 8760, zone: run) ?? []
        Tests.near(m?.days, 10, 1e-9, "fichier : dix jours")
        Tests.near(h.reduce(0, +), 365 * 28, 1e-6, "fichier : 28 kWh par jour")
        Tests.near(h[safe: 6], 3, 1e-9, "fichier : 10 h du lieu, 6 h UTC")
        Tests.near(h[safe: 5], 1, 1e-9, "fichier : 9 h du lieu")
    }

    private static func battery() {
        // À la main : 2 kWh en trop, 0,9 à la charge puis 0,9 à la décharge : 1,62 rendu, 0,38 acheté, 0,38 perdu.
        let b = PVBalance(pv: [3, 0], load: [1, 2], PVBattery(capacity: 10, efficiency: 0.81, power: 5))
        Tests.near(b.given, 1.62, 1e-12, "batterie : énergie rendue")
        Tests.near(b.bought, 0.38, 1e-12, "batterie : achat")
        Tests.near(b.lost, 0.38, 1e-12, "batterie : pertes")
        Tests.near(b.exported, 0, 1e-12, "batterie : rien de vendu")
        Tests.near(b.selfSupply, 2.62 / 3, 1e-12, "autoproduction")
        let cap = PVBalance(pv: [9, 0], load: [0, 9], PVBattery(capacity: 4, efficiency: 1, power: 3))
        Tests.near(cap.charged, 3, 1e-12, "batterie : puissance limitée")
        Tests.near(PVBalance(pv: [9, 0], load: [0, 9], PVBattery(capacity: 2, efficiency: 1, power: 9)).charged, 2, 1e-12, "batterie : capacité limitée")
        let none = PVBalance(pv: [0, 0], load: [1, 1], PVBattery()), idle = PVBalance(pv: [1, 1], load: [0, 0], PVBattery())
        Tests.same(none.selfUse, nil, "sans production : pas de taux")
        Tests.same(none.selfSupply, 0, "sans production : rien de couvert")
        Tests.same(idle.selfSupply, nil, "sans consommation : pas de taux")
        Tests.same(idle.selfUse, 0, "sans consommation : tout est vendu")
        var g = Weird.Dice(s: 7)
        let n = 8760, pv = (0..<n).map { _ in Double.random(in: 0...5, using: &g) }, load = (0..<n).map { _ in Double.random(in: 0...4, using: &g) },
            x = PVBalance(pv: pv, load: load, PVBattery(capacity: 7, efficiency: 0.88, power: 2.5)), bare = PVBalance(pv: pv, load: load, PVBattery())
        Tests.same(x.error < 1e-9, true, "énergie conservée à chaque heure : \(x.error)")
        Tests.near(x.production + x.bought - x.load - x.exported - x.lost, 0, 1e-6, "énergie conservée sur l'année")
        Tests.same(x.level.allSatisfy { $0 >= -1e-9 && $0 <= 7 + 1e-9 }, true, "batterie dans ses bornes")
        Tests.same(x.bought < bare.bought && x.exported < bare.exported, true, "la batterie réduit l'achat et la vente")
        Tests.near(
            bare.selfUse, zip(pv, load).reduce(0) { $0 + min($1.0, $1.1) } / pv.reduce(0, +), 1e-12, "autoconsommation sans batterie : somme des minimums"
        )
    }

    private static func money() {
        var b = PVBalance(pv: [], load: [], PVBattery())
        (b.production, b.load, b.bought, b.exported) = (4500, 4000, 2000, 1500)
        let m = PVMoney(
            b, kwc: 3, battery: 5,
            PVPrices(perKwc: 2000, perKwh: 700, upkeep: 60, buy: 0.2, sell: 0.08, years: 25, wear: 0.5, rate: 3, rise: 0, batteryLife: 12))
        Tests.near(m.lcoe, 0.1978749264, 1e-9, "LCOE avec batterie")
        Tests.near(m.npv, -6124.3498536, 1e-5, "VAN avec batterie")
        Tests.near(m.simple, 20.652173913, 1e-8, "retour simple avec batterie")
        Tests.same(m.discounted, nil, "jamais rentable : pas de retour actualisé")
        Tests.same(m.flow.count, 26, "trésorerie : une valeur par an")
        (b.bought, b.exported, b.load) = (1000, 0, 4500)
        let p = PVPrices(perKwc: 2000, upkeep: 60, buy: 0.2, sell: 0, years: 25, wear: 0.5, rate: 3, rise: 0), k = PVMoney(b, kwc: 3, battery: 0, p)
        Tests.near(k.lcoe, 0.0946912898, 1e-9, "LCOE")
        Tests.near(k.npv, 4528.1451116, 1e-5, "VAN")
        Tests.near(k.discounted, 11.5407497, 1e-6, "retour actualisé")
        Tests.near(k.simple, 9.375, 1e-9, "retour simple")
        b.production = 0
        b.load = 0
        b.bought = 0
        let z = PVMoney(b, kwc: 0, battery: 0, p)
        Tests.same(z.lcoe, nil, "rien de produit : pas de LCOE")
        Tests.same(z.simple, nil, "aucun gain : jamais")
        Tests.same(z.npv.isFinite, true, "VAN finie")
    }

    /// Réponse au format de PVGIS : 500 W pour 1 kWc à 8 h UTC, soit midi à La Réunion.
    static func answer(_ year: Int) -> Data {
        let l = (0..<PVHours.hours(year)).map { i -> String in
            let c = FigureClock.civil(FigureClock.days(year, 1, 1) + i / 24)
            let time = "\(year)\(FigureClock.two(c.month))\(FigureClock.two(c.day)):\(FigureClock.two(i % 24))10", power = i % 24 == 8 ? "500.0" : "0.0"
            return "{\"time\":\"\(time)\",\"P\":\(power),\"G(i)\":0.0,\"H_sun\":0.0,\"T2m\":24.1,\"WS10m\":3.2,\"Int\":0.0}"
        }
        let head = "{\"inputs\":{\"meteo_data\":{\"radiation_db\":\"PVGIS-SARAH3\"},\"pv_module\":{\"peak_power\":1.0,\"system_loss\":14.0}},"
        return Data((head + "\"outputs\":{\"hourly\":[" + l.joined(separator: ",") + "]}}").utf8)
    }
    private static func pvgis() {
        let h = PVHours.read(answer(2023), year: 2023)
        Tests.near(h?.total, 182.5, 1e-9, "PVGIS : total")
        Tests.same(h?.kwh[8], 0.5, "PVGIS : heure UTC")
        Tests.same(h?.missing, 0, "PVGIS : aucune heure perdue")
        Tests.same(h?.source.contains("PVGIS-SARAH3") == true && h?.source.contains("2023") == true, true, "PVGIS : base et année citées")
        guard let h else { return }
        var c = SolarCase()
        c.kwc = 2
        let r = SolarResult.make(c, h, nil)
        Tests.near(r.day[12].pv, 1, 1e-9, "midi à La Réunion : quatre heures après UTC")
        Tests.near(r.day[8].pv, 0, 1e-9, "rien à 8 h du lieu")
        Tests.near(r.months.reduce(0) { $0 + $1.pv }, 365, 1e-6, "somme des mois")
        c.zone = "Europe/Paris"
        let p = SolarResult.make(c, h, nil)
        Tests.same(p.day[9].pv > 0.3 && p.day[10].pv > 0.5 && p.day[8].pv == 0, true, "Paris : 9 h en hiver, 10 h en été")
        Tests.same(PVHours.read(Data("<html>Service indisponible</html>".utf8), year: 2023) == nil, true, "page d'erreur de PVGIS")
        Tests.same(PVHours.read(Data("{\"outputs\":{\"hourly\":[]}}".utf8), year: 2023) == nil, true, "réponse vide de PVGIS")
        let u = PVHours.request(lat: -20.9012, lon: 55.4789, tilt: 22, azimuth: 180, loss: 14, year: 2023)?.absoluteString ?? ""
        for x in [
            "re.jrc.ec.europa.eu/api/v5_3/seriescalc", "aspect=180", "lat=-20.90", "lon=55.48", "angle=22", "loss=14.0", "startyear=2023",
            "pvcalculation=1"
        ] { Tests.same(u.contains(x), true, "demande à PVGIS : \(x) dans \(u)") }
        let text = SolarReport.text(SolarCase(), r, file: "")
        Tests.same(
            ["180°", "nord", "14 %", "LCOE", "VAN", "PVGIS-SARAH3", "taux d'actualisation 3 %"].allSatisfy { text.contains($0) }, true,
            "rapport : hypothèses citées")
        Tests.same(SolarReport.csv(SolarCase(), r).split(separator: "\n").count, 8761, "heures en CSV")
        Tests.same(CSVRead.read(Data(SolarReport.csv(SolarCase(), r).utf8))?.rows, 8760, "les heures se relisent")
    }
}
#endif
