import AppKit
import SwiftUI

struct SolarView: View {
    @ObservedObject var b: SolarBoard
    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            ScrollView { SolarForm(b: b).padding(.trailing, 6) }.frame(width: 350)
            if let r = b.result { SolarPage(b: b, r: r) } else { ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity) }
        }
        .onDrop(of: [.fileURL], isTargeted: nil) { p in
            loadURLs(p) { if let u = $0.first { b.open(u) } }
            return true
        }
    }
}

private struct SolarForm: View {
    @ObservedObject var b: SolarBoard
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            part("Lieu") {
                HStack {
                    TextField("Ville", text: $b.city).textFieldStyle(.roundedBorder).onSubmit { b.find() }.accessibilityLabel("Ville")
                    Button("Chercher") { b.find() }.disabled(b.busy || b.city.trimmingCharacters(in: .whitespaces).isEmpty).help(
                        "Envoie le nom de la ville à open-meteo.com pour avoir ses coordonnées")
                }
                NumberLine(
                    name: "Latitude", value: Binding(get: { b.c.lat }, set: { b.moved(lat: $0, lon: b.c.lon) }), unit: "°", range: -65...65,
                    help: "Négative dans l'hémisphère sud. La Réunion : -20,9.")
                NumberLine(
                    name: "Longitude", value: Binding(get: { b.c.lon }, set: { b.moved(lat: b.c.lat, lon: $0) }), unit: "°", range: -180...180,
                    help: "Négative à l'ouest de Greenwich.")
                NumberLine(
                    name: "Heure du lieu : UTC plus",
                    value: Binding(
                        get: { b.c.offset },
                        set: { x in
                            b.c.zone = ""
                            b.c.offset = x
                        }), unit: b.c.clock.nextDaylightSavingTimeTransition == nil ? "h" : "h (hiver)", range: -12...14,
                    help: "Sert à croiser le soleil avec ta consommation. Une ville cherchée apporte aussi son heure d'été.")
            }
            part("Panneaux") {
                NumberLine(name: "Puissance crête", value: $b.c.kwc, unit: "kWc", range: 0...1_000_000)
                NumberLine(name: "Inclinaison", value: $b.c.tilt, unit: "°", range: 0...90, help: "0 : à plat. 90 : sur un mur.")
                NumberLine(
                    name: "Azimut (0 sud, 90 ouest, 180 nord, -90 est)", value: $b.c.azimuth, unit: "° " + SunPath.side(b.c.azimuth), range: -180...180)
                if SunPath.wrongSide(b.c.azimuth, lat: b.c.lat) {
                    Label(
                        b.c.lat < 0
                            ? "Dans l'hémisphère sud, le soleil passe au nord : ces panneaux lui tournent le dos."
                            : "Dans l'hémisphère nord, le soleil passe au sud : ces panneaux lui tournent le dos.",
                        systemImage: "exclamationmark.triangle"
                    ).font(.bulle(size: 11.5)).foregroundStyle(Color.bad)
                }
                NumberLine(
                    name: "Pertes du système", value: $b.c.loss, unit: "%", range: 0...60,
                    help: "Câbles, onduleur, salissure, écarts entre modules. 14 % : valeur usuelle de PVGIS, à justifier dans un rapport.")
                NumberLine(
                    name: "Part du ciel clair reçue, sans PVGIS", value: $b.c.share, unit: "%", range: 10...100,
                    help: "Les nuages, dans le calcul de secours. 100 % : jamais un nuage.")
            }
            part("Consommation") {
                Picker("Forme de la journée", selection: $b.c.shape.kind) {
                    ForEach(LoadShape.Kind.allCases.filter { $0 != .file || b.hasFile }) { Text(tr($0.name)).tag($0) }
                }.font(.bulle(size: 12))
                if b.c.shape.kind != .file { NumberLine(name: "Consommation annuelle", value: $b.c.shape.yearly, unit: "kWh/an", range: 0...1e9) }
                if b.c.shape.kind == .custom {
                    TextField("24 valeurs, de 0 h à 23 h", text: $b.c.shape.hours).textFieldStyle(.roundedBorder).accessibilityLabel(
                        "24 valeurs, de 0 h à 23 h")
                    if LoadShape.read(b.c.shape.hours).count != 24 {
                        small(trWith("Il faut 24 valeurs séparées par des espaces : {1} lues.", "\(LoadShape.read(b.c.shape.hours).count)"))
                    }
                }
                Button("Prendre un fichier mesuré…") {
                    if let u = AskMore.files("Une courbe de charge datée : .csv, .tsv ou .txt", many: false).first { b.open(u) }
                }
                if !b.fileNote.isEmpty { small(b.fileNote) }
                if let s = b.source { source(s) }
                NumberLine(
                    name: "Chauffe-eau ou piscine piloté", value: $b.c.shape.moved, unit: "kWh/jour", range: 0...100_000,
                    help: "S'ajoute à la consommation, pendant les heures choisies.")
                if b.c.shape.moved > 0 {
                    NumberLine(name: "Heure de départ", value: $b.c.shape.from, unit: "h", range: 0...23.75)
                    NumberLine(name: "Durée", value: $b.c.shape.length, unit: "h", range: 0.25...24)
                }
            }
            part("Batterie") {
                NumberLine(
                    name: "Capacité utile", value: $b.c.battery, unit: "kWh", range: 0...1_000_000,
                    help: "0 : pas de batterie. Compte l'énergie vraiment disponible, sans la réserve.")
                if b.c.battery > 0 {
                    NumberLine(name: "Rendement aller-retour", value: $b.c.efficiency, unit: "%", range: 10...100)
                    NumberLine(name: "Puissance maximale", value: $b.c.power, unit: "kW", range: 0...1_000_000)
                }
            }
            part("Argent") {
                small(tr("Valeurs d'exemple : mets celles de ton devis et de ton contrat."))
                NumberLine(name: "Coût installé", value: $b.c.prices.perKwc, unit: "€/kWc", range: 0...100_000)
                if b.c.battery > 0 {
                    NumberLine(name: "Coût de la batterie", value: $b.c.prices.perKwh, unit: "€/kWh", range: 0...100_000)
                    NumberLine(name: "Batterie remplacée tous les", value: $b.c.prices.batteryLife, unit: "ans", range: 0...50, help: "0 : jamais.")
                }
                NumberLine(
                    name: "Entretien et onduleur", value: $b.c.prices.upkeep, unit: "€/an", range: 0...1e9,
                    help: "Nettoyage, assurance, et le remplacement de l'onduleur ramené à l'année.")
                NumberLine(name: "Prix d'achat", value: $b.c.prices.buy, unit: "€/kWh", range: 0...10)
                NumberLine(name: "Prix de vente du surplus", value: $b.c.prices.sell, unit: "€/kWh", range: 0...10)
                NumberLine(name: "Hausse du prix d'achat", value: $b.c.prices.rise, unit: "%/an", range: -20...30)
                NumberLine(name: "Durée de l'étude", value: $b.c.prices.years, unit: "ans", range: 1...50)
                NumberLine(name: "Baisse de production", value: $b.c.prices.wear, unit: "%/an", range: 0...20)
                NumberLine(name: "Taux d'actualisation", value: $b.c.prices.rate, unit: "%", range: -10...50)
            }
        }
    }
    /// Comment le fichier a été lu. Chaque choix se change ici et refait le calcul.
    @ViewBuilder private func source(_ s: LoadSource) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Picker(
                "Colonne",
                selection: Binding(
                    get: { s.column },
                    set: { i in
                        var x = s
                        x.pick(i)
                        b.use(x)
                    })
            ) { ForEach(s.table.plotted, id: \.self) { i in Text(SankeyPlan.cut(s.table.columns[safe: i]?.name ?? "", 24)).tag(i) } }
            LoadUnitPicker(unit: s.unit) { u in
                guard let u else { return }
                var x = s
                (x.unit, x.doubt) = (u, "")
                b.use(x)
            }
            if s.table.clock == .date, !s.table.dayless {
                Picker(
                    "Heures du fichier",
                    selection: Binding(
                        get: { s.offset },
                        set: { z in
                            var x = s
                            x.universal = z == s.table.offset && z != 0 && z != nil ? nil : z != nil
                            b.use(x)
                        })
                ) {
                    Text("Heure du lieu").tag(Int?.none)
                    Text("UTC").tag(Optional(0))
                    if let z = s.table.offset, z != 0 { Text("UTC" + CSVStamp.zone(z)).tag(Optional(z)) }
                }
            }
            if let u = s.url, ReadingChoices.needed(s.table) { ReadingChoices(table: s.table, wish: s.wish) { b.open(u, $0, keep: s) } }
            ForEach(s.doubts, id: \.self) { d in
                Label(d, systemImage: "exclamationmark.triangle").font(.bulle(size: 11)).fixedSize(horizontal: false, vertical: true)
            }
        }.font(.bulle(size: 12)).frame(maxWidth: .infinity, alignment: .leading)
    }
    private func small(_ s: String) -> some View { Text(s).font(.bulle(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
    private func part<V: View>(_ name: String, @ViewBuilder _ v: () -> V) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(tr(name)).font(.bulle(size: 13, weight: .semibold))
            v()
        }.padding(10).frame(maxWidth: .infinity, alignment: .leading).tile(14)
    }
}

struct SolarPage: View {
    @ObservedObject var b: SolarBoard
    var r: SolarResult
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Label(r.hours.clear ? "Ordre de grandeur, calculé sur le Mac" : "Heures de PVGIS", systemImage: r.hours.clear ? "sun.haze" : "checkmark.seal")
                    .font(.bulle(size: 13, weight: .semibold))
                Spacer()
                if b.busy { ProgressView().controlSize(.small) }
                Picker("Année", selection: $b.c.year) { ForEach(PVHours.years.reversed(), id: \.self) { Text(String($0)).tag($0) } }.frame(width: 120)
                Button("Lire les heures de PVGIS") { b.read() }.disabled(b.busy).help(
                    "Envoie les coordonnées, l'inclinaison et les pertes au service gratuit de la Commission européenne")
            }
            Text(r.hours.source + usual).font(.bulle(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if !b.message.isEmpty {
                Label(b.message, systemImage: "exclamationmark.triangle").font(.bulle(size: 11.5)).fixedSize(horizontal: false, vertical: true)
            }
            tiles
            Picker("Figure", selection: $b.chart) { ForEach(SolarBoard.Chart.allCases) { Text(tr($0.rawValue)).tag($0) } }.pickerStyle(.segmented)
                .labelsHidden().frame(width: 360)
            figure.frame(maxWidth: .infinity, maxHeight: .infinity)
            HStack {
                Button("Copier le rapport") { FigureExport.copy(SolarReport.text(b.c, r, file: b.fileText)) }
                Button("Figure en PNG…") { FigureExport.save("solaire.png", png()) }
                Button("Heures en CSV…") { FigureExport.save("solaire-heures.csv", Data(SolarReport.csv(b.c, r).utf8)) }
            }
        }
    }
    private var usual: String {
        guard let u = r.hours.usual else { return "" }
        return " " + trWith("Moyenne de PVGIS sur toutes ses années : {1} kWh/kWc.", Fmt.n(u, 4))
    }
    private var tiles: some View {
        let x = r.balance, m = r.money, per = b.c.kwc > 0 ? x.production / b.c.kwc : 0
        func share(_ v: Double?) -> String { v.map { Fmt.n($0 * 100, 3) + " %" } ?? "?" }
        func years(_ v: Double?) -> String { v.map { trWith("{1} ans", Fmt.n($0, 3)) } ?? tr("Jamais") }
        return Grid(horizontalSpacing: 8, verticalSpacing: 8) {
            GridRow {
                FactTile(name: "Production", value: Fmt.n(x.production, 4) + " " + tr("kWh/an"), note: Fmt.n(per, 4) + " " + tr("kWh/kWc"))
                FactTile(name: "Autoconsommation", value: share(x.selfUse), note: tr("de la production reste sur place"))
                FactTile(name: "Autoproduction", value: share(x.selfSupply), note: tr("de la consommation est couverte"))
                FactTile(
                    name: "Apport de la batterie", value: b.c.battery > 0 ? trWith("+ {1} kWh/an", Fmt.n(max(0, r.bare.bought - x.bought), 4)) : tr("Aucune"),
                    note: b.c.battery > 0
                        ? trWith("autoproduction + {1} points", Fmt.n(((x.selfSupply ?? 0) - (r.bare.selfSupply ?? 0)) * 100, 3)) : tr("capacité à 0 kWh"))
            }
            GridRow {
                FactTile(
                    name: "Coût du kWh produit", value: m.lcoe.map { Fmt.n($0, 3) + " €/kWh" } ?? "?",
                    note: trWith("LCOE sur {1} ans", Fmt.n(b.c.prices.years, 3)))
                FactTile(
                    name: "Temps de retour", value: years(m.simple),
                    note: m.discounted.map { trWith("actualisé : {1} ans", Fmt.n($0, 3)) } ?? tr("actualisé : pas sur la durée"))
                FactTile(
                    name: "Valeur actuelle nette", value: Fmt.n(m.npv.rounded(), 6) + " €", note: trWith("pour {1} € investis", Fmt.n(m.invested, 6)),
                    hue: m.npv < 0 ? .bad : nil)
                FactTile(name: "Gain la première année", value: Fmt.n(m.firstGain.rounded(), 6) + " €", note: tr("avant entretien"))
            }
        }.fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder private var figure: some View {
        switch b.chart {
        case .months: FigureView(figure: SolarFigures.months(r), name: tr("Production et consommation par mois"), read: { x in SolarFigures.month(r, x) })
        case .day: FigureView(figure: SolarFigures.day(r), name: tr("Journée moyenne de l'année"), read: { x in SolarFigures.hour(r, x) })
        case .money: FigureView(figure: SolarFigures.money(r), name: tr("Trésorerie actualisée cumulée"), read: { x in SolarFigures.year(r, x) })
        }
    }
    @MainActor func png() -> Data? {
        let title = ["Production et consommation par mois", "Journée moyenne de l'année", "Trésorerie actualisée cumulée"][
            SolarBoard.Chart.allCases.firstIndex(of: b.chart) ?? 0]
        return FigureExport.png(CGSize(width: 1100, height: 620), tr(title) + " · " + SolarReport.place(b.c), r.hours.source) { figure }
    }
}

enum SolarFigures {
    /// Orange : le soleil. Bleu : la consommation. Vert : l'achat au réseau. Partout les mêmes.
    static func months(_ r: SolarResult) -> Figure {
        var f = Figure(
            x: FigureAxis(low: 0, high: 12, kind: .names(FigureClock.months.map { tr($0) })), legend: [(tr("Production"), 1), (tr("Consommation"), 0)])
        for (i, m) in r.months.enumerated() {
            f.bars.append(.init(from: Double(i) + 0.14, to: Double(i) + 0.5, value: m.pv, hue: 1))
            f.bars.append(.init(from: Double(i) + 0.5, to: Double(i) + 0.86, value: m.load, hue: 0))
        }
        f.y = .around(0, f.bars.map(\.value).max() ?? 1, zero: true, title: "kWh")
        return f
    }
    static func month(_ r: SolarResult, _ x: Double) -> FigureReading? {
        let i = Int(near: x)
        return r.months[safe: i].map {
            FigureReading(
                x: Double(i) + 0.5, text: trWith("{1} : {2} kWh produits, {3} kWh consommés", tr(FigureClock.months[i]), Fmt.n($0.pv, 4), Fmt.n($0.load, 4)))
        }
    }
    static func day(_ r: SolarResult) -> Figure {
        func line(_ hue: Int, _ k: KeyPath<(pv: Double, load: Double, bought: Double), Double>, fill: Bool = false) -> Figure.Line {
            Figure.Line(hue: hue, points: r.day.enumerated().map { CGPoint(x: Double($0.offset) + 0.5, y: $0.element[keyPath: k]) }, fill: fill)
        }
        let top = r.day.map { max($0.pv, $0.load, $0.bought) }.max() ?? 1
        return Figure(
            x: FigureAxis(low: 0, high: 24, title: tr("Heure du lieu"), every: 3), y: .around(0, top, zero: true, title: "kW"),
            lines: [line(1, \.pv, fill: true), line(2, \.bought), line(0, \.load)],
            legend: [(tr("Production"), 1), (tr("Consommation"), 0), (tr("Achat au réseau"), 2)])
    }
    static func hour(_ r: SolarResult, _ x: Double) -> FigureReading? {
        let i = Int(near: x)
        return r.day[safe: i].map {
            FigureReading(
                x: Double(i) + 0.5,
                text: trWith(
                    "De {1} h à {2} h : {3} kW produits, {4} kW consommés, {5} kW achetés", "\(i)", "\(i + 1)", Fmt.n($0.pv, 3), Fmt.n($0.load, 3),
                    Fmt.n($0.bought, 3)))
        }
    }
    static func money(_ r: SolarResult) -> Figure {
        let y = r.money.flow
        var f = Figure(
            x: FigureAxis(low: 0, high: Double(max(1, y.count - 1)), title: tr("Années"), every: y.count > 31 ? 10 : y.count > 13 ? 5 : 1),
            y: .around(min(0, y.min() ?? 0), max(0, y.max() ?? 1), title: "€"))
        f.lines = [Figure.Line(points: y.enumerated().map { CGPoint(x: Double($0.offset), y: $0.element) })]
        return f
    }
    static func year(_ r: SolarResult, _ x: Double) -> FigureReading? {
        let i = Int(near: x.rounded())
        return r.money.flow[safe: i].map { FigureReading(x: Double(i), y: $0, text: trWith("Après {1} ans : {2} €", "\(i)", Fmt.n($0.rounded(), 6))) }
    }
}
