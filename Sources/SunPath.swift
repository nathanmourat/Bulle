import Foundation

/// Position du soleil, orientation des panneaux et production heure par heure. Azimut de PVGIS : 0 sud, 90 ouest, 180 nord, -90 est.
enum SunPath {
    /// Face à l'équateur, sans exception : plein nord au sud de l'équateur, plein sud au nord.
    static func azimuth(_ lat: Double) -> Double { lat < 0 ? 180 : 0 }
    /// Inclinaison qui reçoit le plus sur l'année selon la latitude (Jacobson et Jadhav, Solar Energy, 2018). 10° au moins : la pluie nettoie les panneaux.
    static func tilt(_ lat: Double) -> Double {
        let l = max(-60, min(60, lat))
        let v = l < 0 ? 0.41657 - l * (1.4216 + l * (0.024051 + l * 0.00021828)) : 1.3793 + l * (1.2011 + l * (-0.014404 + l * 0.000080509))
        return max(10, min(60, v.rounded()))
    }
    static func side(_ azimuth: Double) -> String {
        let k = Int(near: ((azimuth + 180).truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360) / 45 + 0.5) % 8
        return tr(["nord", "nord-est", "est", "sud-est", "sud", "sud-ouest", "ouest", "nord-ouest"][k])
    }
    /// Panneaux tournés du côté opposé à l'équateur : l'erreur classique dans l'hémisphère sud.
    static func wrongSide(_ azimuth: Double, lat: Double) -> Bool { cos((azimuth - self.azimuth(lat)) * .pi / 180) < -0.01 }

    /// Direction du soleil (est, nord, haut) à un instant UTC, en secondes depuis 1970. Séries de Spencer (1971).
    static func sun(_ t: Double, lat: Double, lon: Double) -> (east: Double, north: Double, up: Double, far: Double) {
        let day = (t / 86_400).rounded(.down), y = FigureClock.civil(Int(near: day)).year, hour = (t - day * 86_400) / 3600
        let b = 2 * .pi * (day - Double(FigureClock.days(y, 1, 1)) + (hour - 12) / 24) / 365
        let d =
            0.006918 - 0.399912 * cos(b) + 0.070257 * sin(b) - 0.006758 * cos(2 * b) + 0.000907 * sin(2 * b) - 0.002697 * cos(3 * b) + 0.00148 * sin(3 * b)
        let e = 229.18 * (0.000075 + 0.001868 * cos(b) - 0.032077 * sin(b) - 0.014615 * cos(2 * b) - 0.040849 * sin(2 * b))
        let h = (hour + lon / 15 + e / 60 - 12) * .pi / 12, f = lat * .pi / 180
        return (-cos(d) * sin(h), sin(d) * cos(f) - cos(d) * sin(f) * cos(h), sin(d) * sin(f) + cos(d) * cos(f) * cos(h), 1 + 0.033 * cos(b))
    }
    /// Éclairement par ciel clair sur le plan des panneaux, en W/m² : direct de Meinel, un dixième de diffus, sol clair à 20 %.
    static func clear(_ t: Double, lat: Double, lon: Double, tilt: Double, azimuth: Double) -> Double {
        let s = sun(t, lat: lat, lon: lon)
        guard s.up > 0.01 else { return 0 }
        let z = acos(min(1, s.up)) * 180 / .pi, mass = 1 / (s.up + 0.50572 * pow(96.07995 - z, -1.6364)), direct = 1361 * s.far * pow(0.7, pow(mass, 0.678)),
            diffuse = 0.1 * direct
        let a = azimuth * .pi / 180, b = tilt * .pi / 180, face = -s.east * sin(a) * sin(b) - s.north * cos(a) * sin(b) + s.up * cos(b)
        return direct * max(0, face) + diffuse * (1 + cos(b)) / 2 + 0.2 * (direct * s.up + diffuse) * (1 - cos(b)) / 2
    }
}

/// Production d'un kWc, heure par heure sur une année civile UTC, en kWh.
struct PVHours {
    var year = 2023, kwh: [Double] = [], clear = false, missing = 0
    /// D'où viennent les heures, et avec quelles hypothèses.
    var source = ""
    /// Moyenne de PVGIS sur toutes ses années, en kWh/kWc.
    var usual: Double?
    var start: Double { Double(FigureClock.days(year, 1, 1)) * 86_400 }
    var total: Double { kwh.reduce(0, +) }
    static func hours(_ y: Int) -> Int { (FigureClock.days(y + 1, 1, 1) - FigureClock.days(y, 1, 1)) * 24 }
    /// Part gardée après l'échauffement des cellules et les reflets, dans le calcul de secours.
    static let warm = 0.92
    static let years = Array(2005...2023)

    /// Calcul de secours, sans réseau : ciel clair, réduit par une part de soleil choisie.
    static func geometric(lat: Double, lon: Double, tilt: Double, azimuth: Double, loss: Double, share: Double, year: Int) -> PVHours {
        var o = PVHours(year: year, clear: true)
        let k = share / 100 * (1 - loss / 100) * warm / 1000, from = o.start
        o.kwh = (0..<hours(year)).map { SunPath.clear(from + Double($0) * 3600 + 1800, lat: lat, lon: lon, tilt: tilt, azimuth: azimuth) * k }
        o.source =
            trWith(
                "Ordre de grandeur, sans PVGIS : ciel clair calculé puis ramené à {1} %, pertes {2} %, chaleur et reflets 8 %.", Fmt.n(share, 3),
                Fmt.n(loss, 3))
            + " " + tr("Des nuages aussi réguliers surestiment l'autoconsommation.")
        return o
    }

    // MARK: PVGIS

    static func request(lat: Double, lon: Double, tilt: Double, azimuth: Double, loss: Double, year: Int?) -> URL? {
        // Deux décimales, soit un kilomètre : assez pour le soleil, et l'adresse exacte reste sur le Mac.
        var q = [
            "lat": String(format: "%.2f", lat), "lon": String(format: "%.2f", lon), "peakpower": "1", "loss": String(format: "%.1f", loss),
            "angle": String(format: "%.0f", tilt),
            "aspect": String(format: "%.0f", azimuth), "outputformat": "json"
        ]
        if let year { q.merge(["pvcalculation": "1", "startyear": "\(year)", "endyear": "\(year)"]) { $1 } }
        return Web.url("https://re.jrc.ec.europa.eu/api/v5_3/" + (year == nil ? "PVcalc" : "seriescalc"), q)
    }
    /// Réponse de seriescalc : des heures UTC « 20230101:0010 » et une puissance en watts pour 1 kWc.
    static func read(_ d: Data, year: Int) -> PVHours? {
        guard let r = try? JSONSerialization.jsonObject(with: d) as? [String: Any], let l = (r["outputs"] as? [String: Any])?["hourly"] as? [[String: Any]]
        else { return nil }
        let count = hours(year)
        var o = PVHours(year: year), seen = [Bool](repeating: false, count: count)
        o.kwh = Array(repeating: 0, count: count)
        for x in l {
            guard let t = x["time"] as? String, t.count == 13, let p = x["P"] as? Double, p.isFinite, let day = Int(t.prefix(8)),
                let h = Int(t.dropFirst(9).prefix(2)), h < 24, day / 10_000 == year
            else { continue }
            let i = (FigureClock.days(year, day / 100 % 100, day % 100) - FigureClock.days(year, 1, 1)) * 24 + h
            guard seen.indices.contains(i) else { continue }
            o.kwh[i] = max(0, min(p, 2000)) / 1000
            seen[i] = true
        }
        o.missing = seen.filter { !$0 }.count
        guard o.missing < count / 20 else { return nil }
        let input = r["inputs"] as? [String: Any], base = (input?["meteo_data"] as? [String: Any])?["radiation_db"] as? String ?? "?"
        let loss = ((input?["pv_module"] as? [String: Any])?["system_loss"] as? Double).map { Fmt.n($0, 3) } ?? "?"
        o.source = trWith(
            "PVGIS 5.3, Commission européenne : année {1}, rayonnement {2}, pertes système {3} %, heures UTC ramenées à l'heure du lieu.", "\(year)", base,
            loss)
        return o
    }
    static func fetch(lat: Double, lon: Double, tilt: Double, azimuth: Double, loss: Double, year: Int) async -> PVHours? {
        guard let u = request(lat: lat, lon: lon, tilt: tilt, azimuth: azimuth, loss: loss, year: year),
            let d = await Web.data(u, "production solaire heure par heure"), var o = read(d, year: year)
        else { return nil }
        if let u = request(lat: lat, lon: lon, tilt: tilt, azimuth: azimuth, loss: loss, year: nil),
            let r = await Web.json(u, "production solaire moyenne") as? [String: Any]
        {
            o.usual = Solar.pvgis(r, 1)?.year
        }
        return o
    }
}
