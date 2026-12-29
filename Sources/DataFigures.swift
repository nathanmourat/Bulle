import CoreGraphics
import Foundation

/// Les figures de l'analyse de mesures, prêtes à dessiner à l'écran comme en PNG.
enum DataFigures {
    static func axis(_ d: DataTrack, _ r: ClosedRange<Double>) -> FigureAxis {
        var a = FigureAxis(low: r.lowerBound, high: r.upperBound)
        if d.clock == .date, !d.dayless {
            a.kind = .date
        } else if d.timeless {
            a.title = tr("Temps, dans l'unité du fichier")
        } else if d.known {
            // Temps écoulé ou heures sans date : l'unité suit la durée montrée.
            let (_, name) = unit(r.upperBound - r.lowerBound)
            a.title = trWith("Temps ({1})", name)
        } else {
            a.title = tr("Numéro de la valeur")
        }
        return a
    }
    /// Unité lisible pour une durée : secondes, minutes, heures ou jours.
    static func unit(_ span: Double) -> (factor: Double, name: String) {
        span < 1 ? (1e-3, "ms") : span < 600 ? (1, "s") : span < 7200 ? (60, "min") : span < 432_000 ? (3600, "h") : (86_400, tr("jours"))
    }
    /// Une abscisse en secondes devient une abscisse dans l'unité de l'axe.
    static func scale(_ d: DataTrack, _ r: ClosedRange<Double>) -> Double {
        d.clock == .date && !d.dayless || !d.known ? 1 : unit(r.upperBound - r.lowerBound).factor
    }

    static func curve(_ points: [CGPoint], _ d: DataTrack, _ r: ClosedRange<Double>, title: String, levels: [Figure.Level] = [], zero: Bool = false) -> Figure
    {
        let y = points.lazy.map(\.y).filter(\.isFinite), k = scale(d, r), extra = levels.map(\.value)
        let low = min(y.min() ?? 0, extra.min() ?? .infinity), high = max(y.max() ?? 1, extra.max() ?? -.infinity)
        var x = axis(d, r)
        (x.low, x.high) = (r.lowerBound / k, r.upperBound / k)
        let shown = k == 1 ? points : points.map { CGPoint(x: $0.x / k, y: $0.y) }
        return Figure(
            x: x, y: .around(low, high, zero: zero, title: title),
            lines: [Figure.Line(points: shown, fill: zero && low >= 0, width: points.count > 600 ? 1.3 : 2)], levels: levels)
    }
    static func spread(_ s: DataMath.Spread, title: String) -> Figure {
        let a = min(s.low, s.bars.first?.from ?? s.low), b = max(s.high, s.bars.last?.to ?? s.high), pad = (b - a) * 0.02 + 1e-12
        return Figure(
            x: FigureAxis(low: a - pad, high: b + pad, title: title),
            y: .around(0, s.bars.map(\.value).max() ?? 1, zero: true, title: tr("Nombre de valeurs")), bars: s.bars,
            whisker: .init(low: s.down, q1: s.q1, median: s.median, q3: s.q3, high: s.up, far: s.far))
    }

    /// Fréquences en Hz pour un essai rapide, en cycles par jour quand le pas dépasse la minute.
    static func waveUnit(_ step: Double) -> (factor: Double, name: String) {
        step >= 60 ? (86_400, tr("cycles/jour")) : step < 2e-4 ? (1e-3, "kHz") : (1, "Hz")
    }
    static func waves(_ w: DataMath.Spectrum, step: Double, period: Bool, title: String) -> Figure {
        let slices = 700, n = w.amplitude.count, first = max(1, w.padded / max(1, w.used)), (k, name) = waveUnit(step)
        var points: [CGPoint] = [], u = unit(step * 40)
        if n > first + 2 {
            u = unit(1 / (w.df * Double(first)) / 4)
            let low = period ? log10(1 / (Double(n) * w.df) / u.factor) : 0,
                high = period ? log10(1 / (Double(first) * w.df) / u.factor) : Double(n) * w.df * k
            func place(_ i: Int) -> Double { period ? log10(1 / (Double(i) * w.df) / u.factor) : Double(i) * w.df * k }
            // Le plus haut de chaque tranche : un pic étroit reste visible.
            var best = [Int](repeating: -1, count: slices + 1)
            for i in first..<n {
                let s = max(0, min(slices, Int(near: (place(i) - low) / (high - low) * Double(slices))))
                if best[s] < 0 || w.amplitude[i] > w.amplitude[best[s]] { best[s] = i }
            }
            points = best.filter { $0 >= 0 }.map { CGPoint(x: place($0), y: w.amplitude[$0]) }
        }
        let across = points.map { Double($0.x) }, up = points.map { Double($0.y) }.max() ?? 1
        var x = FigureAxis(low: across.min() ?? 0, high: across.max() ?? 1, title: period ? trWith("Période ({1})", u.name) : trWith("Fréquence ({1})", name))
        if period { x.kind = .log } else { x.low = 0 }
        if x.high <= x.low { x.high = x.low + 1 }
        return Figure(x: x, y: .around(0, up, zero: true, title: title), lines: [Figure.Line(points: points, fill: true, width: 1.6)])
    }
    static func ranked(_ f: LoadFacts) -> Figure {
        let y = f.ranked.map(\.y)
        return Figure(
            x: FigureAxis(low: 0, high: 100, title: tr("Part du temps (%)")), y: .around(min(0, y.min() ?? 0), y.max() ?? 1, zero: true, title: "kW"),
            lines: [Figure.Line(hue: 1, points: f.ranked, fill: (y.min() ?? 0) >= 0)], levels: [.init(name: tr("Talon"), value: f.base)])
    }
}
