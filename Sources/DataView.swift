import AppKit
import SwiftUI

struct DataView: View {
    @ObservedObject var b: DataBoard
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Button("Choisir un fichier…") { if let u = AskMore.files("Un fichier de mesures : .csv, .tsv ou .txt", many: false).first { b.open(u) } }
                Text(b.name).font(.bulle(size: 13, weight: .semibold)).lineLimit(1).truncationMode(.middle)
                if b.busy { ProgressView().controlSize(.small) }
                Spacer()
                Button("Voir un exemple") { b.example() }
            }
            if b.table == nil {
                empty
            } else {
                if !b.trouble.isEmpty {
                    Label(b.trouble, systemImage: "xmark.octagon").font(.bulle(size: 12.5, weight: .medium)).foregroundStyle(Color.bad)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Text(b.shape).font(.bulle(size: 11.5)).foregroundStyle(.secondary).lineLimit(2)
                if !b.doubts.isEmpty { doubts }
                choices
                controls
                if let r = b.result { DataPage(b: b, r: r) } else { Spacer() }
            }
        }
        .onDrop(of: [.fileURL], isTargeted: nil) { p in
            loadURLs(p) { if let u = $0.first { b.open(u) } }
            return true
        }
    }
    private var empty: some View {
        VStack(spacing: 10) {
            Image(systemName: "chart.xyaxis.line").font(.system(size: 44)).foregroundStyle(.secondary).accessibilityHidden(true)
            Text("Glisse ici un fichier de mesures").font(.bulle(size: 17, weight: .semibold))
            Text("Bulle trouve le séparateur, la virgule, les dates et le pas de temps. Le fichier n'est ni modifié ni envoyé.").font(.bulle(size: 12))
                .foregroundStyle(.secondary)
            if !b.trouble.isEmpty { Label(b.trouble, systemImage: "exclamationmark.triangle").font(.bulle(size: 12.5, weight: .medium)) }
        }.multilineTextAlignment(.center).frame(maxWidth: .infinity, maxHeight: .infinity).tile(18)
    }
    private var doubts: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 3) {
                ForEach(b.doubts, id: \.self) { d in
                    Label(d, systemImage: "exclamationmark.triangle").font(.bulle(size: 11.5)).fixedSize(horizontal: false, vertical: true)
                }
            }.frame(maxWidth: .infinity, alignment: .leading)
        }.frame(height: min(66, Double(b.doubts.count) * 18 + 2))
    }
    /// Ce que le fichier laisse deviner se change ici : la figure et les chiffres suivent.
    @ViewBuilder private var choices: some View {
        if let t = b.table, b.file != nil, ReadingChoices.needed(t) {
            HStack(spacing: 14) {
                Text("Lecture du fichier").font(.bulle(size: 12, weight: .semibold))
                ReadingChoices(table: t, wish: b.wish) { b.reread($0) }
                Spacer(minLength: 0)
            }
        }
    }
    private var controls: some View {
        HStack(spacing: 12) {
            Picker("Colonne", selection: $b.column) {
                ForEach(b.table?.plotted ?? [], id: \.self) { i in
                    Text(b.table?.columns[safe: i].map { SankeyPlan.cut($0.name, 34) + ($0.unit.isEmpty ? "" : " (\($0.unit))") } ?? "").tag(i)
                }
            }.fixedSize()
            Picker("Vue", selection: $b.mode) { ForEach(DataBoard.Mode.allCases) { Text(tr($0.rawValue)).tag($0) } }.pickerStyle(.segmented).labelsHidden()
                .frame(width: 500)
            Spacer(minLength: 0)
        }
    }
}

/// Figure et résultats de la vue choisie.
struct DataPage: View {
    @ObservedObject var b: DataBoard
    var r: DataBoard.Result
    private var title: String { b.head.unit.isEmpty ? b.head.name : "\(b.head.name) (\(b.head.unit))" }
    private var unit: String { b.head.unit.isEmpty ? "" : " " + b.head.unit }
    var body: some View {
        if b.table?.clock == CSVTable.Clock.none {
            NumberLine(name: "Ce fichier n'a pas d'heure. Pas entre deux valeurs", value: $b.step, unit: "s", range: 0...1e8).frame(maxWidth: 470)
        }
        figures.frame(maxWidth: .infinity, maxHeight: .infinity)
        facts.fixedSize(horizontal: false, vertical: true)
        HStack {
            if b.mode != .sheet { Button("Figure en PNG…") { FigureExport.save((b.name as NSString).deletingPathExtension + ".png", png()) } }
            Button("Copier les résultats") { FigureExport.copy(b.report) }
            if b.mode == .load, r.curve != nil, r.track.clock == .date, let t = b.table {
                Button("Simuler le solaire") {
                    SolarBoard.show(load: LoadSource(name: b.name, url: b.file, table: t, column: b.column, unit: b.unit, doubt: b.doubt, wish: b.wish))
                }
            }
            if b.mode == .curve || b.mode == .load { zooms }
            if b.mode == .waves, r.waves != nil {
                Picker("Axe", selection: $b.period) {
                    Text("Fréquence").tag(false)
                    Text("Période").tag(true)
                }.pickerStyle(.segmented).frame(width: 240)
            }
            Spacer()
        }
    }
    private var zooms: some View {
        HStack(spacing: 4) {
            tool("minus.magnifyingglass", "Zoom arrière") { b.zoom(2) }
            tool("plus.magnifyingglass", "Zoom avant") { b.zoom(0.5) }
            tool("chevron.left", "Reculer dans le temps") { b.slide(-0.5) }.disabled(b.range == nil)
            tool("chevron.right", "Avancer dans le temps") { b.slide(0.5) }.disabled(b.range == nil)
            Button("Tout voir") { b.see(nil) }.disabled(b.range == nil)
            Text("Glisse sur la courbe pour zoomer.").font(.bulle(size: 11)).foregroundStyle(.secondary)
        }.padding(.leading, 10)
    }
    private func tool(_ s: String, _ n: String, _ f: @escaping () -> Void) -> some View {
        Button(action: f) { Image(systemName: s) }.help(tr(n)).accessibilityLabel(tr(n))
    }

    @ViewBuilder private var figures: some View {
        switch b.mode {
        case .curve:
            if let f = curve {
                FigureView(figure: f, name: title, read: reading(f, title: unit), zoom: zoom)
            } else {
                nothing("Aucune valeur à tracer dans cette colonne.")
            }
        case .spread:
            if let s = r.spread {
                FigureView(figure: DataFigures.spread(s, title: title), name: title, read: { x in bar(s, x) })
            } else {
                nothing("Aucune valeur à tracer dans cette colonne.")
            }
        case .waves:
            if let w = r.waves {
                let f = DataFigures.waves(
                    w, step: r.track.step, period: b.period, title: tr("Amplitude") + (b.head.unit.isEmpty ? "" : " (\(b.head.unit))"))
                FigureView(figure: f, name: tr("Fréquences") + ", " + title, read: { x in wave(f, x) })
            } else {
                nothing(
                    r.track.timeless
                        ? "Choisis l'unité du temps, au-dessus."
                        : r.track.known ? "Il faut au moins huit valeurs." : "Donne le pas de temps pour voir les fréquences.")
            }
        case .sheet:
            DataSheet(rows: b.table?.preview ?? [])
        case .load:
            if let f = r.facts, let l = loadCurve {
                HStack(spacing: 12) {
                    FigureView(figure: l, name: tr("Courbe de charge"), read: reading(l, title: " kW"), zoom: zoom).frame(maxWidth: .infinity)
                    FigureView(figure: DataFigures.ranked(f), name: tr("Puissances classées"), read: { x in rank(f, x) }).frame(width: 330)
                }
            } else {
                nothing(
                    r.track.timeless
                        ? "Choisis l'unité du temps, au-dessus."
                        : b.unit == nil
                            ? "Cette colonne ne donne ni puissance ni énergie. Si c'en est une, dis en quelle unité, en dessous."
                            : r.track.known ? "Cette colonne ne donne pas de puissance." : "Donne le pas de temps pour calculer l'énergie.")
            }
        }
    }
    private func nothing(_ s: String) -> some View { Text(tr(s)).foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity).tile(16) }
    private func zoom(_ x: ClosedRange<Double>?) {
        guard let x, let shown = b.range ?? b.whole else {
            b.see(nil)
            return
        }
        let k = DataFigures.scale(r.track, shown)
        b.see((x.lowerBound * k)...(x.upperBound * k))
    }
    private var curve: Figure? {
        guard let shown = b.range ?? b.whole, !b.points.isEmpty else { return nil }
        return DataFigures.curve(b.points, r.track, shown, title: title)
    }
    private var loadCurve: Figure? {
        guard let c = r.curve, let f = r.facts, let shown = b.range ?? b.whole else { return nil }
        let l = [
            Figure.Level(name: tr("Talon"), value: f.base), .init(name: tr("Puissance moyenne"), value: f.mean), .init(name: tr("Pointe"), value: f.peak)
        ]
        return DataFigures.curve(DataMath.reduce(c.track, shown.lowerBound, shown.upperBound), c.track, shown, title: "kW", levels: l, zero: true)
    }

    // MARK: Lecture au curseur

    private func nearest(_ l: [CGPoint], _ x: Double) -> CGPoint? { l.lazy.filter(\.y.isFinite).min { abs($0.x - x) < abs($1.x - x) } }
    private func reading(_ f: Figure, title: String) -> (Double) -> FigureReading? {
        let k = DataFigures.scale(r.track, b.range ?? b.whole ?? 0...1), l = f.lines.first?.points ?? []
        return { x in nearest(l, x).map { FigureReading(x: $0.x, y: $0.y, text: r.track.date($0.x * k) + "  " + Fmt.n($0.y, 5) + title) } }
    }
    private func bar(_ s: DataMath.Spread, _ x: Double) -> FigureReading? {
        s.bars.first { x >= $0.from && x < $0.to }.map {
            FigureReading(x: ($0.from + $0.to) / 2, text: trWith("{1} à {2} : {3} valeurs", Fmt.n($0.from, 5), Fmt.n($0.to, 5), Fmt.n($0.value, 9)))
        }
    }
    private func wave(_ f: Figure, _ x: Double) -> FigureReading? {
        guard let p = nearest(f.lines.first?.points ?? [], x), let w = r.waves else { return nil }
        let first = 1 / (w.df * Double(max(1, w.padded / max(1, w.used)))),
            seconds = b.period ? pow(10, p.x) * DataFigures.unit(first / 4).factor : 1 / max(1e-300, p.x / DataFigures.waveUnit(r.track.step).factor)
        return FigureReading(x: p.x, y: p.y, text: trWith("Période {1}, amplitude {2}", FigureClock.span(seconds), Fmt.n(p.y, 4) + unit))
    }
    private func rank(_ f: LoadFacts, _ x: Double) -> FigureReading? {
        nearest(f.ranked, x).map { FigureReading(x: $0.x, y: $0.y, text: trWith("{1} kW dépassés {2} % du temps", Fmt.n($0.y, 4), Fmt.n($0.x, 3))) }
    }

    // MARK: Résultats

    @ViewBuilder private var facts: some View {
        switch b.mode {
        case .sheet:
            Text("Les 200 premières lignes, telles qu'elles sont écrites.").font(.bulle(size: 11)).foregroundStyle(.secondary)
        case .curve, .spread:
            if let s = r.spread {
                HStack(spacing: 8) {
                    FactTile(name: "Valeur moyenne", value: Fmt.n(s.mean, 5) + unit, note: trWith("écart type {1}", Fmt.n(s.sd, 4)))
                    FactTile(name: "Médiane", value: Fmt.n(s.median, 5) + unit, note: trWith("quartiles {1} et {2}", Fmt.n(s.q1, 4), Fmt.n(s.q3, 4)))
                    FactTile(name: "Minimum", value: Fmt.n(s.low, 5) + unit)
                    FactTile(name: "Maximum", value: Fmt.n(s.high, 5) + unit)
                    FactTile(name: "Valeurs", value: Fmt.n(Double(s.n), 9), note: trWith("hors des moustaches : {1}", Fmt.n(Double(s.outside), 9)))
                }
            }
        case .waves:
            if let w = r.waves {
                HStack(spacing: 8) {
                    ForEach(Array(w.peaks.prefix(5).enumerated()), id: \.offset) { k, p in
                        let u = DataFigures.waveUnit(r.track.step), f = Fmt.n(p.frequency * u.factor, 4) + " " + u.name, t = FigureClock.span(1 / p.frequency)
                        FactTile(
                            name: k == 0 ? "Pic le plus fort" : "Autre pic", value: b.period ? t : f,
                            note: (b.period ? f : t) + ", " + trWith("amplitude {1}", Fmt.n(p.amplitude, 3) + unit))
                    }
                }
                Text(
                    tr(
                        w.filled
                            ? "Pas irrégulier ou trous : les valeurs sont interpolées au pas médian, les pics sont donc approchés."
                            : "Moyenne retirée, fenêtre de Hann. Un sinus d'amplitude A donne un pic de hauteur A.")
                )
                .font(.bulle(size: 11)).foregroundStyle(.secondary)
            }
        case .load:
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("La colonne contient").font(.bulle(size: 11)).foregroundStyle(.secondary)
                    LoadUnitPicker(unit: b.unit) { b.choose($0) }.labelsHidden()
                }.frame(width: 156)
                if let f = r.facts {
                    FactTile(name: "Pointe", value: Fmt.n(f.peak, 4) + " kW", note: r.track.date(f.peakAt))
                    FactTile(name: "Talon", value: Fmt.n(f.base, 4) + " kW", note: trWith("{1} % du temps en dessous", Fmt.n(optN("energy.base"), 3)))
                    FactTile(name: "Puissance moyenne", value: Fmt.n(f.mean, 4) + " kW", note: trWith("sur {1}", FigureClock.span(f.hours * 3600)))
                    FactTile(name: "Énergie", value: Fmt.n(f.energy, 5) + " kWh")
                    FactTile(name: "Facteur de charge", value: Fmt.n(f.factor * 100, 3) + " %", note: tr("moyenne / pointe"))
                    FactTile(name: "Durée à la pointe", value: Fmt.n(f.full, 4) + " h", note: tr("énergie / pointe"))
                }
            }
            if r.facts != nil {
                Text(b.method + " " + b.baseline).font(.bulle(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    @MainActor func png() -> Data? {
        let size = CGSize(width: b.mode == .load ? 1300 : 1100, height: 640), note = b.name + (b.mode == .load ? ". " + b.method + " " + b.baseline : "")
        return FigureExport.png(size, tr(b.mode.rawValue) + " : " + title, note) { figures }
    }
}

/// Ce que mesure une colonne. « À choisir » tant que Bulle n'y voit ni une puissance ni une énergie.
struct LoadUnitPicker: View {
    var unit: LoadUnit?
    var choose: (LoadUnit?) -> Void
    var body: some View {
        Picker("La colonne contient", selection: Binding(get: { unit }, set: choose)) {
            if unit == nil { Text("À choisir").tag(LoadUnit?.none) }
            ForEach(LoadUnit.allCases) { Text($0.name).tag(Optional($0)) }
        }
    }
}

/// Le début du fichier, case par case.
private struct DataSheet: View {
    var rows: [[String]]
    var body: some View {
        ScrollView([.horizontal, .vertical]) {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(Array(rows.enumerated()), id: \.offset) { i, r in
                    HStack(spacing: 8) {
                        Text("\(i + 1)").foregroundStyle(.secondary).frame(width: 34, alignment: .trailing)
                        ForEach(Array(r.enumerated()), id: \.offset) { c in
                            Text(c.element).lineLimit(1).frame(width: 128, alignment: .leading).help(c.element)
                        }
                    }.padding(.vertical, 3).background(i % 2 == 0 ? Look.ink.opacity(0.05) : .clear)
                }
            }.font(.bulle(size: 11.5, design: .monospaced)).textSelection(.enabled).padding(8)
        }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).tile(12)
    }
}
