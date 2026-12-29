import AppKit
import SwiftUI

/// Tout ce que l'utilisateur saisit pour une étude solaire. Gardé sur le Mac d'une ouverture à l'autre.
struct SolarCase: Codable, Equatable {
    var place = "Saint-Denis, La Réunion", lat = -20.9, lon = 55.48, zone = "Indian/Reunion", offset = 4.0
    var kwc = 3.0, tilt = 22.0, azimuth = 180.0, loss = 14.0, year = 2023, share = 75.0
    var shape = LoadShape(), battery = 0.0, efficiency = 90.0, power = 3.0, prices = PVPrices()

    var clock: TimeZone { TimeZone(identifier: zone) ?? TimeZone(secondsFromGMT: Int(near: offset * 3600)) ?? .gmt }
    /// Nouveau lieu : orientation et inclinaison repartent de la règle de l'hémisphère.
    mutating func move(lat: Double, lon: Double) {
        (self.lat, self.lon) = (lat, lon)
        azimuth = SunPath.azimuth(lat)
        tilt = SunPath.tilt(lat)
    }
    /// Ce qui change la lumière reçue, et demande donc une nouvelle lecture de PVGIS.
    var light: [Double] { [lat, lon, tilt, azimuth, loss, Double(year)] }
}

/// Résultat complet d'une étude.
struct SolarResult {
    var hours = PVHours(), balance = PVBalance(pv: [], load: [], PVBattery()), bare = PVBalance(pv: [], load: [], PVBattery()),
        money = PVMoney(PVBalance(pv: [], load: [], PVBattery()), kwc: 0, battery: 0, PVPrices())
    var pv: [Double] = [], load: [Double] = []
    /// Par mois, à l'heure du lieu : production et consommation, en kWh.
    var months: [(pv: Double, load: Double)] = []
    /// Journée moyenne, à l'heure du lieu : production, consommation, achat, en kW.
    var day: [(pv: Double, load: Double, bought: Double)] = []

    static func make(_ c: SolarCase, _ h: PVHours, _ file: MeasuredLoad?) -> SolarResult {
        var o = SolarResult(hours: h)
        let zone = c.clock, n = h.kwh.count
        o.pv = h.kwh.map { $0 * c.kwc }
        if c.shape.kind == .file, let file {
            // L'usage piloté s'ajoute aussi à un fichier.
            var only = c.shape
            only.yearly = 0
            o.load = zip(file.hourly(from: h.start, count: n, zone: zone), only.hourly(from: h.start, count: n, zone: zone)).map(+)
        } else {
            o.load = c.shape.hourly(from: h.start, count: n, zone: zone)
        }
        let b = PVBattery(capacity: c.battery, efficiency: c.efficiency / 100, power: c.power)
        o.balance = PVBalance(pv: o.pv, load: o.load, b)
        o.bare = c.battery > 0 ? PVBalance(pv: o.pv, load: o.load, PVBattery()) : o.balance
        o.money = PVMoney(o.balance, kwc: c.kwc, battery: c.battery, c.prices)
        o.months = Array(repeating: (0, 0), count: 12)
        o.day = Array(repeating: (0, 0, 0), count: 24)
        guard n > 0 else { return o }
        for i in 0..<n {
            let t = h.start + Double(i) * 3600, local = Int(near: (t + Double(zone.secondsFromGMT(for: Date(timeIntervalSince1970: t)))) / 3600),
                d = Int((Double(local) / 24).rounded(.down))
            let m = FigureClock.civil(d).month - 1, k = local - d * 24
            o.months[m].pv += o.pv[i]
            o.months[m].load += o.load[i]
            o.day[k].pv += o.pv[i]
            o.day[k].load += o.load[i]
            o.day[k].bought += o.balance.purchase[i]
        }
        let days = Double(n) / 24
        o.day = o.day.map { ($0.pv / days, $0.load / days, $0.bought / days) }
        return o
    }
}

/// Fenêtre « Simulateur solaire ». Le réseau ne sert qu'à deux moments : une ville cherchée, et le bouton « Lire les heures de PVGIS ».
final class SolarBoard: ObservableObject {
    static let title = "Simulateur solaire"
    enum Chart: String, CaseIterable, Identifiable {
        case months = "Par mois", day = "Journée moyenne", money = "Trésorerie"
        var id: String { rawValue }
    }
    private static let kept = Stored("solaire", like: SolarCase())

    @Published var c: SolarCase {
        didSet {
            if c != oldValue {
                if keeps { Self.kept.list = [c] }
                if c.light != oldValue.light { stale() }
                compute()
            }
        }
    }
    @Published private(set) var result: SolarResult?
    @Published private(set) var busy = false
    @Published private(set) var message = ""
    @Published private(set) var fileNote = ""
    @Published var chart = Chart.months
    @Published var city = ""
    private var hours: PVHours?      // lues chez PVGIS ; nil : calcul de secours
    private var file: MeasuredLoad?
    /// Le fichier tel qu'il a été lu : la colonne, l'unité et l'heure se changent sans le relire.
    @Published private(set) var source: LoadSource?
    private var flag = StopFlag(), reading = StopFlag()

    /// Un cas donné (par un essai) n'est ni lu ni gardé sur le disque.
    private let keeps: Bool
    init(_ given: SolarCase? = nil) {
        keeps = given == nil
        var x = given ?? Self.kept.list.first ?? SolarCase()
        if given == nil, Self.kept.list.isEmpty { x.prices.buy = optN("calc.kwh") }
        if x.shape.kind == .file { x.shape.kind = .home }      // le fichier n'est pas gardé d'une fois à l'autre
        if !PVHours.years.contains(x.year) { x.year = 2023 }
        c = x
        city = x.place
    }
    static func show(kwc: Double? = nil, city: String = "", load: LoadSource? = nil, file: URL? = nil) {
        let b = SolarBoard()
        if let kwc { b.c.kwc = max(0, min(1e6, kwc)) }
        if let load { b.use(load) }
        b.compute()
        ToolWindow.show(title, CGSize(width: 1060, height: 760), onClose: { b.stop() }) { SolarView(b: b) }
        if let file { b.open(file) }
        if !city.isEmpty {
            b.city = city
            b.find()
        }
    }
    func stop() {
        flag.raise()
        reading.raise()
    }

    // MARK: Lieu et lumière

    /// Changer le lieu ou l'inclinaison rend les heures de PVGIS fausses : on revient au calcul de secours en attendant.
    private func stale() {
        guard hours != nil else { return }
        hours = nil
        message = tr("Le lieu, l'orientation ou les pertes ont changé : relis PVGIS pour retrouver ses heures.")
    }
    func find() {
        let q = city.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty, !busy else { return }
        guard !Web.blocked else {
            message = tr("Connexions coupées : tape la latitude et la longitude.")
            return
        }
        busy = true
        message = ""
        Task { @MainActor [weak self] in
            let p = await Forecast.place(q)
            guard let self else { return }
            self.busy = false
            guard let p else {
                self.message = Self.unknown(q)
                return
            }
            var x = self.c
            x.place = p.name
            x.move(lat: p.lat, lon: p.lon)
            if TimeZone(identifier: p.zone) != nil {
                x.zone = p.zone
                x.offset = Double(x.clock.secondsFromGMT()) / 3600
            } else {
                x.zone = ""
                x.offset = (p.lon / 15).rounded()
            }
            self.city = p.name
            self.c = x
        }
    }
    /// Le service rend la même chose pour une ville inconnue et pour une panne : le message dit les deux, et comment continuer.
    static func unknown(_ city: String) -> String {
        trWith("Ville introuvable, ou service sans réponse : {1}. Tape la latitude et la longitude.", city)
    }
    /// Coordonnées tapées à la main : le fuseau suit la longitude, à corriger si besoin.
    func moved(lat: Double, lon: Double) {
        var x = c
        x.move(lat: lat, lon: lon)
        x.place = ""
        if lon != c.lon {
            x.zone = ""
            x.offset = (lon / 15).rounded()
        }
        city = ""
        c = x
    }
    func read() {
        guard !busy else { return }
        guard !Web.blocked else {
            message = tr("Connexions de Bulle coupées : le calcul reste celui du ciel clair.")
            return
        }
        busy = true
        message = ""
        let x = c
        Task { @MainActor [weak self] in
            let h = await PVHours.fetch(lat: x.lat, lon: x.lon, tilt: x.tilt, azimuth: x.azimuth, loss: x.loss, year: x.year)
            guard let self else { return }
            self.busy = false
            guard self.c.light == x.light else {
                self.message = tr("Les réglages ont changé pendant la lecture : relance-la.")
                return
            }
            guard let h else {
                self.message = tr("PVGIS n'a pas répondu. Le résultat affiché reste un ordre de grandeur, calculé sur le Mac.")
                return
            }
            self.hours = h
            self.compute()
        }
    }

    // MARK: Consommation

    func open(_ u: URL, _ wish: CSVWish = CSVWish(), keep: LoadSource? = nil) {
        reading.raise()
        let mine = StopFlag()
        reading = mine
        if let no = CSVRead.refusal(u) {
            source = nil      // les menus de l'ancien fichier le remettraient dans le calcul
            return refuse(no)
        }
        fileNote = tr("Lecture du fichier…")
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let t = CSVRead.open(u, wish, stop: { mine.up })
            DispatchQueue.main.async {
                guard let self, !mine.up else { return }
                guard let t, let first = t.plotted.first else {
                    self.source = nil
                    return self.refuse(trWith("Aucun tableau de nombres dans « {1} ».", u.lastPathComponent))
                }
                var s = LoadSource(name: u.lastPathComponent, url: u, table: t, wish: wish)
                // Relu avec un autre choix, le fichier garde sa colonne et son unité.
                if let keep, let i = t.find(keep.head, at: keep.column) {
                    (s.column, s.unit, s.doubt, s.universal) = (i, keep.unit, keep.doubt, keep.universal)
                } else {
                    s.pick(LoadUnit.column(t) ?? first)
                }
                self.use(s)
            }
        }
    }
    /// Colonne, unité ou heure du fichier changées : la courbe est refaite hors du fil principal.
    func use(_ s: LoadSource) {
        reading.raise()
        let mine = StopFlag()
        reading = mine
        source = s
        guard s.unit != nil else {
            return refuse(trWith("« {1} » ne donne ni puissance ni énergie : choisis une autre colonne, ou son unité.", s.head.name))
        }
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let m = s.load
            DispatchQueue.main.async {
                guard let self, !mine.up else { return }
                guard let m else { return self.refuse(trWith("Il faut une courbe de charge datée d'au moins un jour : « {1} ».", s.name)) }
                self.file = m
                self.fileNote = s.title + ". " + m.note
                if self.c.shape.kind == .file { self.compute() } else { self.c.shape.kind = .file }
            }
        }
    }
    /// Un fichier refusé ne laisse pas le précédent dans le calcul sous son nom.
    private func refuse(_ why: String) {
        fileNote = why
        file = nil
        if c.shape.kind == .file { c.shape.kind = .home }
    }
    var hasFile: Bool { file != nil }
    /// Ce qui part dans le rapport : le fichier, puis ce qui a été supposé pour le lire.
    var fileText: String { ([fileNote] + (source?.doubts ?? [])).joined(separator: " ") }

    // MARK: Calcul

    func compute() {
        flag.raise()
        let mine = StopFlag(), x = c, h = hours, f = file
        flag = mine
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let light = h ?? PVHours.geometric(lat: x.lat, lon: x.lon, tilt: x.tilt, azimuth: x.azimuth, loss: x.loss, share: x.share, year: x.year)
            if mine.up { return }
            let r = SolarResult.make(x, light, f)
            DispatchQueue.main.async { if let self, !mine.up { self.result = r } }
        }
    }
}

/// Une consommation lue dans un fichier, et les choix faits pour la lire.
struct LoadSource {
    var name = "", url: URL?, table = CSVTable(), column = 0, unit: LoadUnit?, doubt = "", wish = CSVWish()
    /// Choix de l'utilisateur : vrai pour des heures en UTC, faux pour l'heure du lieu. Nil : ce que dit le fichier.
    var universal: Bool?
    var step = 0.0

    var head: CSVTable.Column { table.columns[safe: column] ?? CSVTable.Column() }
    var title: String { name + ", " + head.name + (unit.map { " : " + $0.name } ?? "") }
    var offset: Int? {
        guard let universal else { return table.offset }
        return universal ? 0 : nil
    }
    /// Ce qu'il faut vérifier avant de croire le résultat.
    var doubts: [String] { (doubt.isEmpty ? [] : [doubt]) + table.notes }

    mutating func pick(_ i: Int) {
        column = i
        let g = LoadUnit.read(head)
        (unit, doubt) = (g.unit, g.doubt)
    }
    var load: MeasuredLoad? {
        var d = DataTrack(table, column, step: step)
        d.offset = offset
        return unit.flatMap { LoadCurve(d, $0) }.flatMap { MeasuredLoad($0, name: name) }
    }
}
