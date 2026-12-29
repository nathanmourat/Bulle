import Accelerate
import Foundation

/// Une colonne prête à analyser : temps croissants, sans case vide ni horodatage en double.
struct DataTrack {
    var t: [Double] = [], y: [Double] = []
    var step = 0.0, regular = true, clock = CSVTable.Clock.none, dayless = false
    /// Unité du temps inconnue : les abscisses restent celles du fichier.
    var timeless = false
    /// Décalage avec l'heure universelle, en secondes, quand le fichier le dit.
    var offset: Int?
    /// Trous de plus d'un pas et demi, ou de dix pas si les relevés sont irréguliers. Rien n'est comblé.
    var gaps: [(from: Double, to: Double, step: Double)] = []
    /// Les pas de temps qui durent, dans l'ordre du fichier : deux ou plus si l'enregistreur a changé de réglage.
    var paces: [Double] = []
    var doubles = 0, missing = 0
    /// Pas en cours à chaque point, et trou juste après lui. Vides si le pas est inconnu.
    private var local: [Double] = [], holes: [Bool] = []
    var lost: Double { gaps.reduce(0) { $0 + $1.to - $1.from - $1.step } }
    var known: Bool { step > 0 && !timeless }
    var monthly: Bool { Self.month.contains(step) }
    private static let month = 28.0 * 86_400...31 * 86_400

    init() {}
    init(t: [Double], y: [Double], step: Double, clock: CSVTable.Clock = .date) {
        self.t = t
        self.y = y
        self.step = step
        self.clock = clock
        measure()
    }

    /// `step` : pas en secondes, donné par l'utilisateur quand le fichier n'a pas d'heure.
    init(_ table: CSVTable, _ column: Int, step given: Double = 0) {
        guard let c = table.columns[safe: column], !c.text else { return }
        clock = table.clock
        dayless = table.dayless
        timeless = table.timeless
        offset = table.offset
        missing = c.missing + c.unreadable
        let timed = clock != .none, n = timed ? min(c.values.count, table.time.count) : c.values.count
        step = timed ? DataMath.median(table.time) : max(0, given)
        t.reserveCapacity(n)
        y.reserveCapacity(n)
        var i = 0, last = -Double.infinity
        let unit = step > 0 ? step : 1
        while i < n {
            let v = c.values[i], at = timed ? table.time[i] : Double(i) * unit
            i += 1
            if at == last {
                doubles += 1
                continue
            }      // la première valeur est gardée
            if v.isNaN { continue }
            t.append(at)
            y.append(v)
            last = at
        }
        measure()
        // Une colonne remplie une ligne sur trois a son propre pas : c'est lui qui compte.
        if paces.count == 1, abs(paces[0] - step) > step * 0.05, regular { step = paces[0] }
    }

    /// Pas en cours au point i : durée d'une valeur quand un trou la suit.
    func pace(_ i: Int) -> Double { local[safe: i] ?? step }
    /// Vrai si un trou sépare le point i du suivant.
    func hole(_ i: Int) -> Bool { holes[safe: i] ?? false }
    /// Un seul pas du début à la fin, sans trou : les valeurs peuvent se lire à la suite.
    private(set) var even = false

    /// Un écart se juge par rapport au pas en cours, pas à celui du fichier entier : un enregistreur passé de 10 à 30 min n'a pas de trou.
    private mutating func measure() {
        (gaps, paces, local, holes, even) = ([], [], [], [], false)
        guard step > 0, t.count > 1 else { return }
        let n = t.count - 1, d = vDSP.subtract(t.dropFirst(), t.dropLast())
        local = Array(repeating: step, count: n + 1)
        holes = Array(repeating: false, count: n + 1)
        var near = step, off = 0, run = 0, i = 0
        while i < n {
            // Le pas n'est recalculé que s'il semble changer : un fichier régulier ne coûte presque rien.
            if abs(d[i] - near) > near * 0.05 { near = Self.around(d, i) ?? near }
            let k = d[i] / near, gap = Self.slack(near)
            if abs(k - max(1, k.rounded())) > gap { off += 1 }
            local[i] = near
            run = i > 0 && abs(near - local[i - 1]) <= near * gap ? run + 1 : 1
            if run == 5, !paces.contains(where: { abs($0 - near) <= near * gap }) { paces.append(near) }
            i += 1
        }
        local[n] = local[n - 1]
        // Régulier : presque tous les écarts sont un nombre entier de pas. Des cases manquantes ne changent donc pas ce verdict.
        regular = off * 20 <= t.count
        if !regular {
            // Relevés faits quand on veut : seul un écart de plus de dix pas est un trou.
            local = Array(repeating: step, count: n + 1)
            paces = []
        }
        i = 0
        while i < n {
            if d[i] > local[i] * (regular ? 1.5 : 10) {
                holes[i] = true
                gaps.append((t[i], t[i + 1], local[i]))
            }
            i += 1
        }
        if gaps.isEmpty, paces.count < 2 { align(d) }
    }
    /// Des mesures prises à pas constant, dont l'heure est arrondie (0,033 ; 0,067 ; 0,100) : le vrai pas est la moyenne, pas la médiane.
    private mutating func align(_ d: [Double]) {
        let n = d.count, mean = (t[n] - t[0]) / Double(n)
        guard regular || n >= 30 && d.allSatisfy({ abs($0 - mean) < mean * 0.35 }) else { return }
        var i = 0
        while i <= n {
            if abs(t[i] - t[0] - Double(i) * mean) > mean * 0.6 { return }
            i += 1
        }
        (even, regular) = (true, true)
        if abs(mean - step) > step * 1e-6 {
            step = mean
            local = Array(repeating: mean, count: n + 1)
        }
    }
    /// Médiane des neuf écarts autour de i, si cinq au moins se ressemblent : quatre valeurs absentes de suite n'y changent rien, un nouveau réglage si.
    private static func around(_ d: [Double], _ i: Int) -> Double? {
        let a = max(0, min(i - 4, d.count - 9)), b = min(d.count, a + 9), s = d[a..<b].sorted(), m = s[(s.count - 1) / 2]
        return s.filter { abs($0 - m) <= m * slack(m) }.count * 2 > s.count ? m : nil
    }
    /// Des mois de 28 à 31 jours sont un pas régulier.
    private static func slack(_ step: Double) -> Double { month.contains(step) ? 0.11 : 0.05 }
    func date(_ x: Double) -> String {
        switch clock {
        case .none: step > 0 ? FigureClock.span(x) : trWith("Valeur n° {1}", Fmt.n(x.rounded() + 1, 9))
        case .elapsed where timeless: Fmt.n(x, 6)
        case .elapsed: x < 0 ? Fmt.n(x, 5) + " s" : FigureClock.span(x)
        case .date where dayless: trWith("Jour {1}, {2}", "\(Int(near: x / 86_400) + 1)", FigureClock.hour(Int(near: x) % 86_400, seconds: true))
        case .date: FigureClock.full(x)
        }
    }
}

enum DataMath {
    static func sorted(_ v: [Double]) -> [Double] {
        var s = v
        vDSP.sort(&s, sortOrder: .ascending)
        return s
    }
    /// Pas médian : un trou ou un doublon ne le change pas.
    static func median(_ t: [Double]) -> Double {
        guard t.count > 1 else { return 0 }
        let d = vDSP.subtract(t.dropFirst(), t.dropLast()), s = sorted(d.filter { $0 > 0 && $0.isFinite })
        return s.isEmpty ? 0 : s[s.count / 2]
    }
    /// Quantile par interpolation linéaire, comme Excel et numpy.
    static func quantile(_ s: [Double], _ p: Double) -> Double {
        guard let f = s.first else { return .nan }
        guard s.count > 1 else { return f }
        let x = max(0, min(1, p)) * Double(s.count - 1), i = min(s.count - 2, Int(x))
        return s[i] + (s[i + 1] - s[i]) * (x - Double(i))
    }

    // MARK: Répartition

    struct Spread {
        var n = 0, mean = 0.0, sd = 0.0, low = 0.0, high = 0.0, q1 = 0.0, median = 0.0, q3 = 0.0, down = 0.0, up = 0.0
        var bars: [Figure.Bar] = [], far: [Double] = [], outside = 0
    }
    /// Moyenne, écart type expérimental (n − 1), quartiles, histogramme, moustaches de Tukey (1,5 fois l'écart interquartile).
    static func spread(_ v: [Double]) -> Spread? {
        guard !v.isEmpty else { return nil }
        let s = sorted(v), n = s.count
        var o = Spread(n: n, mean: vDSP.mean(v), low: s[0], high: s[n - 1], q1: quantile(s, 0.25), median: quantile(s, 0.5), q3: quantile(s, 0.75))
        guard o.mean.isFinite, (o.high - o.low).isFinite else { return nil }
        if n > 1 {
            let d = vDSP.add(-o.mean, v)
            o.sd = (vDSP.sumOfSquares(d) / Double(n - 1)).squareRoot()
        }
        let reach = 1.5 * (o.q3 - o.q1), a = below(s, o.q1 - reach), b = below(s, (o.q3 + reach).nextUp)
        o.down = s[min(a, n - 1)]
        o.up = s[max(0, b - 1)]
        o.outside = a + n - b
        let far = Array(s[..<a]) + Array(s[b...]), every = max(1, far.count / 400)
        o.far = stride(from: 0, to: far.count, by: every).map { far[$0] }
        o.bars = histogram(s, iqr: o.q3 - o.q1)
        return o
    }
    /// Nombre de valeurs strictement sous x, dans une liste triée.
    static func below(_ s: [Double], _ x: Double) -> Int {
        var a = 0, b = s.count
        while a < b {
            let m = (a + b) / 2
            if s[m] < x { a = m + 1 } else { b = m }
        }
        return a
    }
    /// Largeur de Freedman et Diaconis, arrondie à un pas lisible ; de 5 à 60 barres.
    private static func histogram(_ s: [Double], iqr: Double) -> [Figure.Bar] {
        let range = s[s.count - 1] - s[0]
        guard range > 0 else { return [Figure.Bar(from: s[0] - 0.5, to: s[0] + 0.5, value: Double(s.count))] }
        let ideal = iqr > 0 ? 2 * iqr / pow(Double(s.count), 1.0 / 3) : range / 10
        let w = FigureAxis.nice(max(range / 60, min(range / 14, ideal)))
        guard w > 0 else { return [] }
        let first = (s[0] / w).rounded(.down)
        var out: [Figure.Bar] = [], k = 0.0, a = 0
        while out.count < 80 {
            let from = (first + k) * w, to = (first + k + 1) * w
            if from > s[s.count - 1] || to <= from { break }
            let b = below(s, to)
            out.append(Figure.Bar(from: from, to: to, value: Double(b - a)))
            a = b
            k += 1
        }
        return out
    }

    // MARK: Courbe allégée

    /// Au plus deux points par tranche, le plus bas et le plus haut : aucun pic ne disparaît. Un trou coupe la courbe.
    static func reduce(_ d: DataTrack, _ low: Double, _ high: Double, slices: Int = 1100) -> [CGPoint] {
        let a = max(0, below(d.t, low) - 1), b = min(d.t.count, below(d.t, high.nextUp) + 1)
        guard b > a, high > low else { return [] }
        var out: [CGPoint] = []
        /// Un trou avant le point i coupe le trait.
        func cut(_ i: Int) { if d.hole(i - 1) { out.append(CGPoint(x: d.t[i - 1], y: .nan)) } }
        if b - a <= slices * 2 {
            for i in a..<b {
                if i > a { cut(i) }
                out.append(CGPoint(x: d.t[i], y: d.y[i]))
            }
            return out
        }
        out.reserveCapacity(slices * 2 + 8)
        let w = (high - low) / Double(slices)
        var i = a
        while i < b {
            let slot = ((d.t[i] - low) / w).rounded(.down)
            var lo = i, hi = i, j = i + 1
            while j < b, ((d.t[j] - low) / w).rounded(.down) == slot, !d.hole(j - 1) {
                if d.y[j] < d.y[lo] { lo = j }
                if d.y[j] > d.y[hi] { hi = j }
                j += 1
            }
            if i > a { cut(i) }
            let p = min(lo, hi), q = max(lo, hi)
            out.append(CGPoint(x: d.t[p], y: d.y[p]))
            if q != p { out.append(CGPoint(x: d.t[q], y: d.y[q])) }
            i = j
        }
        return out
    }

    // MARK: Fréquences

    struct Spectrum {
        var df = 0.0, amplitude: [Double] = [], used = 0, padded = 0
        var peaks: [(frequency: Double, amplitude: Double)] = []
        var filled = false      // valeurs interpolées, faute d'un pas régulier
    }
    /// Transformée de Fourier : moyenne retirée, fenêtre de Hann, zéros ajoutés. Un sinus d'amplitude A donne un pic de hauteur A.
    static func spectrum(_ d: DataTrack) -> Spectrum? {
        guard d.known, d.y.count >= 8, d.t.count == d.y.count else { return nil }
        let most = 1 << 20
        var y = d.y, o = Spectrum(), step = d.step
        if d.even {
            // Le pas moyen, et non le pas médian : des heures arrondies à la milliseconde (0,033 ; 0,067) fausseraient la fréquence de 1 %.
            let last = min(d.t.count, most) - 1
            step = (d.t[last] - d.t[0]) / Double(last)
        } else {
            y = grid(d)
            o.filled = true
        }
        if y.count > most { y = Array(y.prefix(most)) }
        let n = y.count
        guard n >= 8 else { return nil }
        let bits = min(21, Int(log2(Double(n)).rounded(.up)) + 1), m = 1 << bits
        let mean = vDSP.mean(y)
        guard mean.isFinite, let f = vDSP_create_fftsetupD(vDSP_Length(bits), FFTRadix(kFFTRadix2)) else { return nil }
        defer { vDSP_destroy_fftsetupD(f) }
        let window = vDSP.window(ofType: Double.self, usingSequence: .hanningDenormalized, count: n, isHalfWindow: false), total = vDSP.sum(window)
        var x = vDSP.multiply(vDSP.add(-mean, y), window)
        x += [Double](repeating: 0, count: m - n)
        var re = [Double](repeating: 0, count: m / 2), im = re, a = re
        re.withUnsafeMutableBufferPointer { r in
            im.withUnsafeMutableBufferPointer { i in
                guard let rp = r.baseAddress, let ip = i.baseAddress else { return }
                var s = DSPDoubleSplitComplex(realp: rp, imagp: ip)
                x.withUnsafeBytes { b in
                    if let q = b.bindMemory(to: DSPDoubleComplex.self).baseAddress { vDSP_ctozD(q, 2, &s, 1, vDSP_Length(m / 2)) }
                }
                vDSP_fft_zripD(f, &s, 1, vDSP_Length(bits), FFTDirection(FFT_FORWARD))
                vDSP_zvabsD(&s, 1, &a, 1, vDSP_Length(m / 2))
            }
        }
        // vDSP rend le double de la transformée ; un sinus se partage entre + f et - f. Les deux facteurs se compensent.
        a = vDSP.divide(a, total)
        a[0] = 0
        o.df = 1 / (Double(m) * step)
        o.amplitude = a
        o.used = n
        o.padded = m
        o.peaks = peaks(a, lobe: 2 * m / n + 1, first: m / n, df: o.df)
        return o
    }
    /// Valeurs relues au pas médian, par interpolation entre voisines.
    private static func grid(_ d: DataTrack) -> [Double] {
        let from = d.t[0], n = min(1 << 20, Int(near: ((d.t[d.t.count - 1] - from) / d.step).rounded()) + 1)
        guard n > 1 else { return [] }
        var out = [Double](repeating: 0, count: n), i = 0, k = 0
        while k < n {
            let x = from + Double(k) * d.step
            while i + 2 < d.t.count, d.t[i + 1] < x { i += 1 }
            let a = d.t[i], b = d.t[i + 1], u = b > a ? max(0, min(1, (x - a) / (b - a))) : 0
            out[k] = d.y[i] + (d.y[i + 1] - d.y[i]) * u
            k += 1
        }
        return out
    }
    /// Sommets nets : le plus haut de sa zone, au moins 5 % du plus grand, affiné par une parabole sur les logarithmes.
    private static func peaks(_ a: [Double], lobe: Int, first: Int, df: Double) -> [(frequency: Double, amplitude: Double)] {
        guard let top = a.max(), top > 0, top.isFinite else { return [] }
        var out: [(frequency: Double, amplitude: Double)] = [], k = max(2, first)
        while k < a.count - 1 {
            guard a[k] >= top * 0.05, a[k] >= a[k - 1], a[k] > a[k + 1] else {
                k += 1
                continue
            }
            let low = max(0, k - lobe), high = min(a.count - 1, k + lobe)
            var best = true, j = low
            while j <= high {
                if a[j] > a[k] {
                    best = false
                    break
                }
                j += 1
            }
            if best {
                let l = log(max(a[k - 1], 1e-300)), c = log(a[k]), r = log(max(a[k + 1], 1e-300)), curve = l - 2 * c + r
                let u = curve < 0 ? max(-0.5, min(0.5, (l - r) / (2 * curve))) : 0
                out.append(((Double(k) + u) * df, exp(c - (l - r) * u / 4)))
            }
            k += 1
        }
        return Array(out.sorted { $0.amplitude > $1.amplitude }.prefix(8))
    }
}
