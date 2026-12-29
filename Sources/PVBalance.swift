import Foundation

/// Consommation d'une année : une forme de journée et un total, ou un fichier mesuré.
struct LoadShape: Codable, Equatable {
    enum Kind: Int, Codable, CaseIterable, Identifiable {
        case home, office, flat, custom, file
        var id: Int { rawValue }
        var name: String { ["Logement", "Bureau", "Constante", "24 valeurs à moi", "Fichier mesuré"][rawValue] }
    }
    var kind = Kind.home
    var yearly = 4000.0      // kWh par an, hors usage piloté
    var hours = "1 1 1 1 1 1 2 3 2 2 2 3 3 2 2 2 2 3 5 6 6 5 3 2"
    var moved = 0.0, from = 10.0, length = 5.0      // chauffe-eau ou piscine : kWh par jour, heure de départ, durée

    /// Poids de chaque heure. Formes simplifiées, à remplacer par une vraie mesure dès que possible.
    func weights(weekend: Bool) -> [Double] {
        switch kind {
        case .home, .file:
            return weekend
                ? [1, 1, 1, 1, 1, 1, 1.2, 2, 2.6, 2.8, 2.8, 3.2, 3.4, 2.8, 2.4, 2.2, 2.4, 3, 4.6, 5.4, 5, 4, 2.6, 1.6]
                : [1, 1, 1, 1, 1, 1.4, 2.8, 3, 2, 1.6, 1.6, 2, 2.4, 1.8, 1.5, 1.5, 2, 3.2, 5, 5.8, 5.2, 4, 2.6, 1.5]
        case .office: return (0..<24).map { weekend ? 1 : (8..<18).contains($0) ? 5 : $0 == 7 || $0 == 18 ? 2.5 : 1 }
        case .flat: return Array(repeating: 1, count: 24)
        case .custom:
            let v = Self.read(hours)
            return v.count == 24 ? v : Array(repeating: 1, count: 24)
        }
    }
    static func read(_ s: String) -> [Double] {
        s.prefix(1000).split { $0 == " " || $0 == ";" || $0.isNewline || $0 == "\t" }.prefix(48).compactMap { Double(fr: String($0)) }.map {
            max(0, min(1e6, $0))
        }
    }

    /// kWh de chaque heure UTC de l'année. Les heures de la journée sont celles du lieu, heure d'été comprise.
    func hourly(from start: Double, count: Int, zone: TimeZone) -> [Double] {
        let work = weights(weekend: false), rest = weights(weekend: true), span = max(0.25, min(24, length))
        var out = [Double](repeating: 0, count: count), extra = out
        for i in 0..<count {
            let t = start + Double(i) * 3600, local = (t + Double(zone.secondsFromGMT(for: Date(timeIntervalSince1970: t)))) / 3600,
                base = local.rounded(.down), part = local - base, h = Int(near: base), day = Int((base / 24).rounded(.down)), hour = h - day * 24
            let w = [2, 3].contains(((day % 7) + 7) % 7) ? rest : work      // le 1er janvier 1970 était un jeudi : 2 et 3 sont samedi et dimanche
            // Un fuseau à la demi-heure tombe entre deux heures de la forme.
            out[i] = w[hour] * (1 - part) + w[(hour + 1) % 24] * part
            guard moved > 0 else { continue }
            let at = Double(hour) + part
            for turn in [-24.0, 0, 24] { extra[i] += max(0, min(at + 1, from + turn + span) - max(at, from + turn)) / span * moved }
        }
        let sum = out.reduce(0, +), k = sum > 0 ? max(0, yearly) * Double(count) / 8760 / sum : 0
        return out.indices.map { out[$0] * k + extra[$0] }
    }
}

/// Consommation mesurée, étendue à l'année simulée.
struct MeasuredLoad {
    var name = "", days = 0.0, note = ""
    /// Énergie de chaque heure mesurée, dans l'ordre, à l'heure écrite dans le fichier.
    private var hours: [(at: Int, kwh: Double)] = []
    private var exact: [Int: Double] = [:], whole = false
    /// Décalage du fichier avec l'heure universelle, en secondes. Nil : le fichier ne dit rien, ses heures sont celles du lieu.
    private var offset: Int?

    /// Énergie de chaque heure, puis soit l'année telle quelle, soit la journée moyenne de semaine et de week-end répétée.
    init?(_ c: LoadCurve, name: String) {
        guard c.track.clock == .date, !c.track.dayless, let a = c.track.t.first, let b = c.track.t.last, b > a else { return nil }
        self.name = name
        offset = c.track.offset
        var energy: [Int: (kwh: Double, hours: Double)] = [:]
        for (i, t) in c.track.t.enumerated() {
            // Une valeur à cheval sur deux heures se partage entre elles.
            var at = t / 3600, left = min(c.hours[i], 24 * 40)
            while left > 1e-9 {
                let h = (at + 1e-9).rounded(.down), part = min(left, h + 1 - at), k = Int(near: h)
                let e = energy[k] ?? (0, 0)
                energy[k] = (e.kwh + c.track.y[i] * part, e.hours + part)
                at += part
                left -= part
            }
        }
        // Une heure à moitié mesurée n'est pas une heure : elle fausserait la moyenne.
        let full = energy.filter { $0.value.hours > 0.5 }.mapValues { $0.kwh / $0.hours }
        hours = full.sorted { $0.key < $1.key }.map { ($0.key, max(0, $0.value)) }
        days = Double(full.count) / 24
        guard days >= 1 else { return nil }
        // Dans l'ordre du temps : quand une date revient, l'année la plus récente l'emporte. Une moyenne de deux années lisserait les pointes.
        for h in hours { exact[Self.slot(h.at)] = h.kwh }
        whole = exact.count >= 330 * 24
        let d = Fmt.n(days, 3)
        var l = [
            whole
                ? trWith("Fichier de {1} jours : chaque heure est reprise à la même date.", d)
                : trWith("Fichier de {1} jours : la moyenne de chaque heure, semaine et week-end, est répétée sur l'année. Les saisons manquent.", d)
        ]
        if whole, hours.count > exact.count { l.append(tr("Quand une date revient, l'année la plus récente est gardée.")) }
        if whole, exact.count < 364 * 24 { l.append(tr("Les dates absentes prennent la journée moyenne.")) }
        l.append(
            offset.map { trWith("Heures du fichier en UTC{1}, ramenées à l'heure du lieu.", CSVStamp.zone($0)) }
                ?? tr("Heures du fichier prises à l'heure du lieu."))
        if full.contains(where: { $0.value < -1e-9 }) { l.append(tr("Les puissances négatives sont comptées à zéro.")) }
        note = l.joined(separator: " ")
    }
    /// Mois, jour et heure, sans l'année.
    private static func slot(_ hour: Int) -> Int {
        let d = Int((Double(hour) / 24).rounded(.down)), c = FigureClock.civil(d)
        return (c.month * 32 + c.day) * 24 + hour - d * 24
    }
    /// 1 pour un samedi ou un dimanche. Le 1er janvier 1970 était un jeudi.
    private static func weekend(_ day: Int) -> Int { [2, 3].contains(((day % 7) + 7) % 7) ? 1 : 0 }
    /// Une heure à cheval sur deux, dans un fuseau à la demi-heure : l'heure entière, la part de la suivante.
    private static func split(_ hours: Double) -> (at: Int, next: Double) {
        let h = (hours + 1e-9).rounded(.down)
        return (Int(near: h), max(0, hours - h))
    }

    /// kWh de chaque heure UTC de l'année. La journée moyenne se range à l'heure de la montre, heure d'été comprise, comme les formes de journée.
    func hourly(from start: Double, count: Int, zone: TimeZone) -> [Double] {
        func shift(_ t: Double) -> Double { Double(zone.secondsFromGMT(for: Date(timeIntervalSince1970: t))) }
        let from = Date(timeIntervalSince1970: start)
        let winter = shift(start) - (zone.isDaylightSavingTime(for: from) ? zone.daylightSavingTimeOffset(for: from) : 0)
        // Sans décalage écrit, un fichier qui traverse un changement d'heure est à l'heure d'hiver ; plus court, il est déjà à l'heure de la montre.
        let clock = offset.map(Double.init) ?? winter, first = Double(hours.first?.at ?? 0) * 3600 - winter, last = Double(hours.last?.at ?? 0) * 3600 - winter
        let change = zone.nextDaylightSavingTimeTransition(after: Date(timeIntervalSince1970: first))?.timeIntervalSince1970 ?? .infinity
        let wall = offset == nil && change >= last
        var sum = [[Double]](repeating: Array(repeating: 0, count: 24), count: 2), n = sum
        for h in hours {
            let t = Double(h.at) * 3600, (at, next) = Self.split((wall ? t : t - clock + shift(t - clock)) / 3600)
            for (k, share) in [(at, 1 - next), (at + 1, next)] where share > 0 {
                let day = Int((Double(k) / 24).rounded(.down)), w = Self.weekend(day)
                sum[w][k - day * 24] += h.kwh * share
                n[w][k - day * 24] += share
            }
        }
        var typical = sum
        for h in 0..<24 {
            let all = n[0][h] + n[1][h], mean = all > 0 ? (sum[0][h] + sum[1][h]) / all : 0
            for w in 0...1 { typical[w][h] = n[w][h] > 0 ? sum[w][h] / n[w][h] : mean }
        }
        func usual(_ k: Int) -> Double {
            let day = Int((Double(k) / 24).rounded(.down))
            return typical[Self.weekend(day)][k - day * 24]
        }
        return (0..<count).map { i in
            let t = start + Double(i) * 3600, (at, next) = Self.split((t + shift(t)) / 3600)
            let mean = usual(at) * (1 - next) + (next > 0 ? usual(at + 1) * next : 0)
            guard whole else { return mean }
            let (k, part) = Self.split((t + clock) / 3600), a = exact[Self.slot(k)] ?? mean
            return part > 0 ? a * (1 - part) + (exact[Self.slot(k + 1)] ?? mean) * part : a
        }
    }
}

// MARK: - Bilan heure par heure

struct PVBattery: Equatable { var capacity = 0.0, efficiency = 0.9, power = 3.0 }

struct PVBalance {
    var production = 0.0, load = 0.0, exported = 0.0, bought = 0.0, charged = 0.0, given = 0.0, lost = 0.0
    /// Plus grand écart du bilan d'une heure : production + achat + batterie - consommation - vente. Doit rester nul.
    var error = 0.0
    var export: [Double] = [], purchase: [Double] = [], battery: [Double] = [], level: [Double] = []
    /// Part de la production qui n'est pas vendue au réseau.
    var selfUse: Double? { production > 0 ? (production - exported) / production : nil }
    /// Part de la consommation qui n'est pas achetée au réseau.
    var selfSupply: Double? { load > 0 ? (load - bought) / load : nil }

    /// D'abord la consommation directe, puis la batterie, puis le réseau. Le rendement aller-retour se partage entre la charge et la décharge.
    init(pv: [Double], load use: [Double], _ b: PVBattery) {
        let n = min(pv.count, use.count), way = max(0.01, min(1, b.efficiency)).squareRoot(), room = max(0, b.capacity), most = max(0, b.power)
        var full = 0.0
        // Deux passages : l'année commence avec la batterie dans l'état où elle finit, pour ne rien offrir ni perdre.
        for turn in 0..<(room > 0 ? 2 : 1) {
            (production, load, exported, bought, charged, given, lost, error) = (0, 0, 0, 0, 0, 0, 0, 0)
            let keep = turn == (room > 0 ? 1 : 0)
            if keep { for k in [\PVBalance.export, \.purchase, \.battery, \.level] { self[keyPath: k] = Array(repeating: 0, count: n) } }
            for i in 0..<n {
                let p = pv[i], c = use[i], direct = min(p, c), before = full
                let into = min(p - direct, most, (room - full) / way), out = into > 0 ? 0 : min(c - direct, most, full * way)
                full = min(room, max(0, full + into * way - out / way))
                let sell = p - direct - into, buy = c - direct - out, heat = into * (1 - way) + out * (1 / way - 1)
                production += p
                load += c
                exported += sell
                bought += buy
                charged += into
                given += out
                lost += heat
                error = max(error, abs(p + buy - c - sell - heat - (full - before)))
                if keep {
                    export[i] = sell
                    purchase[i] = buy
                    battery[i] = into - out
                    level[i] = full
                }
            }
        }
    }
}

// MARK: - Argent

struct PVPrices: Codable, Equatable {
    var perKwc = 2000.0, perKwh = 700.0, upkeep = 60.0, buy = 0.2, sell = 0.08
    var years = 25.0, wear = 0.5, rate = 3.0, rise = 0.0, batteryLife = 12.0
}

struct PVMoney {
    var invested = 0.0, firstGain = 0.0, lcoe: Double?, npv = 0.0, simple: Double?, discounted: Double?
    /// Trésorerie actualisée cumulée, année 0 comprise.
    var flow: [Double] = []

    /// LCOE = (I + Σ dépenses_t / (1 + r)^t) / Σ (énergie_t / (1 + r)^t). VAN = - I + Σ (gains_t - dépenses_t) / (1 + r)^t.
    init(_ b: PVBalance, kwc: Double, battery: Double, _ p: PVPrices) {
        let n = max(1, min(50, Int(near: p.years.rounded()))), r = max(-0.5, p.rate / 100), wear = max(0, min(0.5, p.wear / 100)),
            rise = max(-0.5, min(1, p.rise / 100))
        invested = kwc * p.perKwc + battery * p.perKwh
        let saved = (b.load - b.bought) * p.buy, sold = b.exported * p.sell
        firstGain = saved + sold
        let net = firstGain - p.upkeep
        simple = net > 0 ? invested / net : nil
        var cost = invested, energy = 0.0, sum = -invested
        flow = [sum]
        for t in 1...n {
            let k = pow(1 + r, Double(t)), left = pow(1 - wear, Double(t - 1))
            // Une batterie usée est remplacée au même prix, sauf la dernière année.
            let swap = battery > 0 && p.batteryLife >= 1 && t < n && t % max(1, Int(near: p.batteryLife.rounded())) == 0 ? battery * p.perKwh : 0
            let gain = saved * left * pow(1 + rise, Double(t - 1)) + sold * left
            cost += (p.upkeep + swap) / k
            energy += b.production * left / k
            let before = sum
            sum += (gain - p.upkeep - swap) / k
            flow.append(sum)
            if before < 0, sum >= 0 { discounted = Double(t - 1) + before / (before - sum) }
        }
        // Une batterie rachetée peut refaire passer le total sous zéro : le retour ne compte que s'il tient jusqu'au bout.
        npv = sum
        if npv < 0 { discounted = nil }
        lcoe = energy > 0 ? cost / energy : nil
    }
}
