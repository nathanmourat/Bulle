import AppKit
import SwiftUI

/// Fenêtre « Analyse de mesures » : un fichier, une colonne, quatre façons de la regarder.
final class DataBoard: ObservableObject {
    enum Mode: String, CaseIterable, Identifiable {
        case curve = "Courbe", spread = "Répartition", waves = "Fréquences", load = "Courbe de charge", sheet = "Contenu"
        var id: String { rawValue }
    }
    /// Tout ce qui se calcule sur une colonne, préparé hors du fil principal.
    struct Result { var track = DataTrack(), spread: DataMath.Spread?, waves: DataMath.Spectrum?, curve: LoadCurve?, facts: LoadFacts? }

    static let title = "Analyse de mesures"
    @Published private(set) var name = ""
    @Published private(set) var table: CSVTable?
    @Published private(set) var result: Result?
    @Published private(set) var busy = false
    @Published private(set) var trouble = ""
    @Published private(set) var range: ClosedRange<Double>?
    @Published private(set) var points: [CGPoint] = []
    @Published var mode = Mode.curve
    @Published var period = false
    @Published var column = 0 {
        didSet {
            if column != oldValue {
                propose()
                compute()
            }
        }
    }
    /// Nil : la colonne ne mesure ni une puissance ni une énergie, et l'utilisateur n'a rien choisi.
    @Published private(set) var unit: LoadUnit? = .kw
    /// Ce que Bulle a supposé pour l'unité ; vide si le fichier le dit ou si l'utilisateur a choisi.
    @Published private(set) var doubt = ""
    @Published var step = 0.0 { didSet { if step != oldValue { compute() } } }
    @Published private(set) var wish = CSVWish()
    private(set) var file: URL?
    private var flag = StopFlag()

    static func show(_ u: URL? = nil) {
        let b = DataBoard()
        #if DEBUG      // l'album et les mesures montrent la fenêtre remplie, avec l'exemple inventé
        if Album.folder != nil {
            b.example()
            if let k = ProcessInfo.processInfo.environment["ESSAI_VUE"].flatMap({ Int($0) }), let m = Mode.allCases[safe: k] { b.mode = m }
        }
        #endif
        ToolWindow.show(title, CGSize(width: 980, height: 740), onClose: { b.stop() }) { DataView(b: b) }
        if let u { b.open(u) }
    }
    func stop() { flag.raise() }

    // MARK: Lecture

    func open(_ u: URL, _ wish: CSVWish = CSVWish(), keep: (Int, CSVTable.Column)? = nil) {
        if let no = CSVRead.refusal(u) {
            trouble = no
            return
        }
        file = u
        start(u.lastPathComponent, wish, keep) { w, stop in CSVRead.open(u, w, stop: stop) }
    }
    func example() {
        file = nil
        start(tr("Exemple inventé"), CSVWish(), nil) { w, stop in CSVRead.read(Data(DataExample.load.utf8), w, stop: stop) }
    }
    /// Relit le même fichier avec un choix de l'utilisateur : signe décimal, ordre des dates, unité du temps. La colonne reste la même.
    func reread(_ w: CSVWish) {
        guard let u = file, w != wish else { return }
        open(u, w, keep: (column, head))
    }

    private func start(
        _ title: String, _ w: CSVWish, _ keep: (at: Int, column: CSVTable.Column)?, _ read: @escaping (CSVWish, @escaping () -> Bool) -> CSVTable?
    ) {
        flag.raise()
        let mine = StopFlag()
        flag = mine
        busy = true
        trouble = ""
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let t = read(w) { mine.up }
            DispatchQueue.main.async {
                guard let self, !mine.up else { return }
                self.busy = false
                if t == nil, w != CSVWish(), self.table != nil {
                    self.trouble = tr("Lu ainsi, ce fichier ne donne aucun tableau : la lecture précédente est gardée.")
                    return
                }
                guard let t, let first = t.plotted.first else {
                    self.name = title
                    self.table = nil
                    self.result = nil
                    self.trouble = tr("Aucun tableau de nombres trouvé dans ce fichier.")
                    return
                }
                (self.name, self.wish, self.table, self.range) = (title, w, t, nil)
                // La colonne déjà regardée, sinon une colonne de puissance ou d'énergie, s'il y en a une.
                let same = keep.flatMap { t.find($0.column, at: $0.at) }, chosen = same != nil && self.doubt.isEmpty ? self.unit : nil
                self.column = same ?? LoadUnit.column(t) ?? first
                self.propose()
                if let chosen { self.unit = chosen }
                self.compute()
            }
        }
    }
    private func propose() {
        let g = table?.columns[safe: column].map(LoadUnit.read) ?? LoadUnit.Guess(unit: .kw)
        (unit, doubt) = (g.unit, g.doubt)
    }
    /// L'utilisateur a le dernier mot.
    func choose(_ u: LoadUnit?) {
        guard let u else { return }
        (unit, doubt) = (u, "")
        compute()
    }

    // MARK: Calcul

    func compute() {
        guard let t = table else { return }
        flag.raise()
        let mine = StopFlag(), c = column, u = unit, s = step, share = optN("energy.base") / 100
        flag = mine
        busy = true
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let d = DataTrack(t, c, step: s)
            var r = Result(track: d)
            if !mine.up { r.spread = DataMath.spread(d.y) }
            if !mine.up { r.waves = DataMath.spectrum(d) }
            if !mine.up, let u, let k = LoadCurve(d, u) {
                r.curve = k
                r.facts = LoadFacts(k, share: share)
            }
            DispatchQueue.main.async {
                guard let self, !mine.up else { return }
                self.busy = false
                self.period = d.step >= 60
                self.result = r
                self.see(self.range)
            }
        }
    }

    // MARK: Zoom

    var whole: ClosedRange<Double>? {
        guard let t = result?.track.t, let a = t.first, let b = t.last else { return nil }
        return b > a ? a...b : (a - 1)...(b + 1)
    }
    func see(_ r: ClosedRange<Double>?) {
        guard let all = whole, let d = result?.track else {
            points = []
            return
        }
        // Au plus serré, une dizaine de pas : au-delà, l'écran serait vide.
        let least = min(all.upperBound - all.lowerBound, max(d.step * 8, (all.upperBound - all.lowerBound) * 1e-6))
        var a = max(all.lowerBound, r?.lowerBound ?? all.lowerBound), b = min(all.upperBound, r?.upperBound ?? all.upperBound)
        if b - a < least {
            let m = (a + b) / 2
            a = max(all.lowerBound, min(m - least / 2, all.upperBound - least))
            b = min(all.upperBound, a + least)
        }
        range = b > a && (a > all.lowerBound || b < all.upperBound) ? a...b : nil
        let shown = range ?? all
        points = DataMath.reduce(d, shown.lowerBound, shown.upperBound)
    }
    /// 0,5 : deux fois plus près. 2 : deux fois plus loin.
    func zoom(_ k: Double) {
        guard let r = range ?? whole else { return }
        let m = (r.lowerBound + r.upperBound) / 2, h = (r.upperBound - r.lowerBound) / 2 * k
        see((m - h)...(m + h))
    }
    func slide(_ k: Double) {
        guard let r = range, let all = whole else { return }
        let w = r.upperBound - r.lowerBound, d = max(all.lowerBound - r.lowerBound, min(all.upperBound - r.upperBound, w * k))
        see((r.lowerBound + d)...(r.upperBound + d))
    }

    // MARK: Textes

    var head: CSVTable.Column { table?.columns[safe: column] ?? CSVTable.Column() }
    /// Forme du fichier, telle que Bulle l'a comprise.
    var shape: String {
        guard let t = table else { return "" }
        var l = [
            trWith("{1} lignes, {2} colonnes", Fmt.n(Double(t.rows), 9), "\(t.columns.count + (t.clock == .none ? 0 : 1))"),
            trWith("séparateur {1}", t.separator)
        ]
        l.append(t.decimal.isEmpty ? tr("aucune décimale") : trWith("décimale {1}", t.decimal))
        if let m = t.monthFirst { l.append(tr(m ? "dates mois/jour" : "dates jour/mois")) }
        if let k = t.tick, let u = CSVUnits.ticks.first(where: { $0.seconds == k }) { l.append(trWith("temps en {1}", tr(u.name))) }
        l.append(t.encoding)
        if let d = result?.track, t.clock != .none, !t.timeless { l.append(Self.pace(d)) }
        return l.joined(separator: " · ")
    }
    static func pace(_ d: DataTrack) -> String {
        let step = FigureClock.span(d.step)
        if d.paces.count > 1 { return trWith("pas qui change : {1}", d.paces.prefix(4).map(FigureClock.span).joined(separator: ", ")) }
        return d.regular ? trWith("un point toutes les {1}", step) : trWith("pas irrégulier, {1} le plus souvent", step)
    }
    /// Ce qui manque ou se répète dans la colonne choisie, et ce qui a été supposé.
    var doubts: [String] {
        guard let t = table, let d = result?.track else { return [] }
        var l: [String] = []
        if head.missing > 0 { l.append(trWith("Valeurs manquantes : {1}", Fmt.n(Double(head.missing), 9))) }
        if head.unreadable > 0 { l.append(trWith("Cases illisibles : {1}", Fmt.n(Double(head.unreadable), 9))) }
        if !d.gaps.isEmpty { l.append(trWith("Trous : {1}, soit {2} sans mesure. Ils ne sont pas comblés.", "\(d.gaps.count)", FigureClock.span(d.lost))) }
        if d.doubles > 0 { l.append(trWith("Horodatages en double : {1}. La première valeur est gardée.", Fmt.n(Double(d.doubles), 9))) }
        if t.skipped + t.short + t.badTimes > 0 {
            l.append(trWith("Lignes d'une autre forme, ignorées ou incomplètes : {1}", Fmt.n(Double(t.skipped + t.short + t.badTimes), 9)))
        }
        return t.notes + l
    }
    var method: String {
        guard let c = result?.curve, let unit else { return "" }
        let how =
            unit.isIndex
            ? "Énergie : différence entre deux relevés du compteur."
            : unit.perStep
                ? "Énergie : somme des valeurs. Puissance : chaque valeur divisée par son pas de temps."
                : c.trapezes
                    ? "Énergie : méthode des trapèzes sur le pas de temps réel."
                    : "Énergie : chaque valeur multipliée par son pas de temps réel (rectangles)."
        return tr(how) + (doubt.isEmpty ? "" : " " + doubt)
    }
    var baseline: String { trWith("Talon : puissance sous laquelle la courbe passe {1} % du temps.", Fmt.n(optN("energy.base"), 3)) }

    var report: String {
        guard let r = result else { return "" }
        let u = head.unit.isEmpty ? "" : " " + head.unit
        var l = [name + " : " + head.name, shape] + doubts
        if let s = r.spread {
            l += [
                trWith("Nombre de valeurs : {1}", Fmt.n(Double(s.n), 9)), tr("Valeur moyenne") + " : " + Fmt.n(s.mean, 6) + u,
                tr("Écart type") + " : " + Fmt.n(s.sd, 5) + u, tr("Médiane") + " : " + Fmt.n(s.median, 6) + u
            ]
            l += [
                tr("Quartiles") + " : " + Fmt.n(s.q1, 6) + " / " + Fmt.n(s.q3, 6) + u, tr("Minimum") + " : " + Fmt.n(s.low, 6) + u,
                tr("Maximum") + " : " + Fmt.n(s.high, 6) + u
            ]
        }
        if let w = r.waves, let p = w.peaks.first {
            l.append(
                trWith(
                    "Fréquence dominante : {1} Hz, période {2}, amplitude {3}", Fmt.n(p.frequency, 5), FigureClock.span(1 / p.frequency),
                    Fmt.n(p.amplitude, 4) + u))
        }
        if mode == .load, let f = r.facts {
            l += [
                tr("Pointe") + " : " + Fmt.n(f.peak, 5) + " kW, " + r.track.date(f.peakAt), tr("Talon") + " : " + Fmt.n(f.base, 5) + " kW",
                tr("Puissance moyenne") + " : " + Fmt.n(f.mean, 5) + " kW"
            ]
            l += [
                tr("Énergie") + " : " + Fmt.n(f.energy, 6) + " kWh", tr("Facteur de charge") + " : " + Fmt.n(f.factor * 100, 4) + " %",
                tr("Durée d'utilisation de la pointe") + " : " + Fmt.n(f.full, 5) + " h"
            ]
            l += [baseline, tr("Facteur de charge = puissance moyenne / pointe."), trWith("Colonne lue comme : {1}.", unit?.name ?? ""), method]
        }
        return l.joined(separator: "\n")
    }
}

/// Données d'exemple, fabriquées : un mois de consommation d'un petit bureau, un point toutes les 30 minutes, avec un trou.
enum DataExample {
    static var load: String {
        var out = "Date;Puissance (kW);Température (°C)\n"
        for i in 0..<(30 * 48) where !(610..<620).contains(i) {
            let day = i / 48, h = Double(i % 48) / 2, week = day % 7 < 5
            let work = week && h >= 7.5 && h < 18 ? 9 * sin(.pi * (h - 7.5) / 10.5) + 3 : 0, noise = Double((i * 7919) % 101) / 101 - 0.5
            let p = 2.4 + work + 0.5 * noise, t = 24 + 4 * sin(2 * .pi * (h - 9) / 24) + 0.3 * noise
            let time = "\(FigureClock.two(day + 1))/06/2026 \(FigureClock.hour(i % 48 * 1800))"
            out += time + String(format: ";%.3f;%.1f\n", p, t).replacingOccurrences(of: ".", with: ",")
        }
        return out
    }
}
