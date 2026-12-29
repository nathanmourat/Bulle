import CoreGraphics
import Foundation

/// Une courbe de charge : puissance en kW, et la durée que chaque valeur représente.
struct LoadCurve {
    var track = DataTrack(), hours: [Double] = [], trapezes = false, resets = 0

    init?(_ d: DataTrack, _ unit: LoadUnit) {
        guard d.known, d.y.count > 1 else { return nil }
        track = d
        if unit.isIndex {
            readings(d, unit.factor)
        } else {
            let mode = optI("energy.sum")
            trapezes = mode == 2 || mode == 0 && !d.regular
            // Une énergie par pas s'additionne telle quelle, quelle que soit la régularité des relevés.
            if unit.perStep {
                trapezes = false
                hours = spans(d).map { $0 / 3600 }
                track.y = zip(d.y, hours).map { $0 * unit.factor / $1 }
            } else {
                // Chaque valeur tient jusqu'à la suivante, mais jamais au-delà du pas en cours quand un trou suit.
                hours = trapezes ? halves(d) : d.t.indices.map { i in (d.hole(i) || i + 1 == d.t.count ? d.pace(i) : d.t[i + 1] - d.t[i]) / 3600 }
                track.y = d.y.map { $0 * unit.factor }
            }
        }
        guard track.y.allSatisfy(\.isFinite), hours.contains(where: { $0 > 0 }) else { return nil }
    }
    /// Durée, en secondes, que couvre chaque énergie. Un pas unique la donne ; sinon, elle se lit autour de la valeur.
    private func spans(_ d: DataTrack) -> [Double] {
        if d.monthly {
            return d.t.indices.map { i in
                if i + 1 < d.t.count, !d.hole(i) { return d.t[i + 1] - d.t[i] }
                let c = FigureClock.civil(Int(near: (d.t[i] / 86_400).rounded(.down))), next = c.month == 12 ? (c.year + 1, 1) : (c.year, c.month + 1)
                return Double(FigureClock.days(next.0, next.1, 1) - FigureClock.days(c.year, c.month, 1)) * 86_400
            }
        }
        guard d.paces.count > 1 else { return Array(repeating: d.step, count: d.t.count) }
        // Là où le pas change, l'heure écrite peut être le début ou la fin de la période : la durée retenue est celle qui prolonge la puissance d'avant.
        return d.t.indices.map { i in
            let before = i > 0 && !d.hole(i - 1) ? d.t[i] - d.t[i - 1] : 0, after = i + 1 < d.t.count && !d.hole(i) ? d.t[i + 1] - d.t[i] : 0
            guard before > 0, after > 0 else { return max(before, after) > 0 ? max(before, after) : d.pace(i) }
            let last = d.y[i - 1] / before
            return abs(d.y[i] / before - last) < abs(d.y[i] / after - last) ? before : after
        }
    }
    /// Trapèzes : chaque valeur compte pour la moitié des deux intervalles voisins.
    private func halves(_ d: DataTrack) -> [Double] {
        var h = [Double](repeating: 0, count: d.t.count)
        for i in d.t.indices.dropFirst() {
            let w = d.t[i] - d.t[i - 1]
            if !d.hole(i - 1) {
                h[i] += w / 7200
                h[i - 1] += w / 7200
            }
        }
        return h
    }
    /// Deux relevés d'un compteur donnent la puissance moyenne entre eux, même à travers un trou. Une remise à zéro est sautée.
    private mutating func readings(_ d: DataTrack, _ k: Double) {
        var t: [Double] = [], y: [Double] = []
        for i in d.t.indices.dropLast() {
            let h = (d.t[i + 1] - d.t[i]) / 3600, e = (d.y[i + 1] - d.y[i]) * k
            if e < 0 {
                resets += 1
                continue
            }
            guard h > 0 else { continue }
            t.append(d.t[i])
            y.append(e / h)
            hours.append(h)
        }
        track = DataTrack(t: t, y: y, step: d.step, clock: d.clock)
        (track.dayless, track.offset, track.doubles, track.missing) = (d.dayless, d.offset, d.doubles, d.missing)
        track.gaps = []
    }
}

/// Pointe, talon, moyenne, énergie, facteur de charge et monotone.
struct LoadFacts {
    var peak = 0.0, peakAt = 0.0, base = 0.0, mean = 0.0, energy = 0.0, hours = 0.0
    /// Moyenne divisée par la pointe.
    var factor: Double { peak > 0 ? mean / peak : 0 }
    /// Durée qu'il faudrait passer à la pointe pour la même énergie.
    var full: Double { peak > 0 ? energy / peak : 0 }
    /// Part du temps en %, puissance en kW, de la plus forte à la plus faible.
    var ranked: [CGPoint] = []

    /// `share` : le talon est la puissance sous laquelle la courbe passe cette part du temps (0,05 : 5 %).
    init?(_ c: LoadCurve, share: Double) {
        let y = c.track.y, h = c.hours
        guard y.count == h.count, let top = y.indices.max(by: { y[$0] < y[$1] }) else { return nil }
        peak = y[top]
        peakAt = c.track.t[top]
        hours = h.reduce(0, +)
        for i in y.indices { energy += y[i] * h[i] }
        guard hours > 0, energy.isFinite else { return nil }
        mean = energy / hours
        let order = y.indices.sorted { y[$0] < y[$1] }
        var sum = 0.0
        base = y[order[order.count - 1]]
        for i in order {
            sum += h[i]
            if sum >= share * hours - 1e-9 {
                base = y[i]
                break
            }
        }
        let every = max(1, order.count / 900)
        sum = 0
        for (k, i) in order.reversed().enumerated() {
            if k == 0 { ranked.append(CGPoint(x: 0, y: y[i])) }
            sum += h[i]
            if k % every == 0 || k == order.count - 1 { ranked.append(CGPoint(x: sum / hours * 100, y: y[i])) }
        }
    }
}
