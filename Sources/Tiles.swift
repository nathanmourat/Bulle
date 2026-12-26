import AppKit
import EventKit
import SwiftUI
import WebKit

/// Une sorte de tuile : son nom, sa taille de départ et ce qu'on peut y écrire.
struct Tile: Identifiable {
    let id: String, name: String, symbol: String, size: CGSize
    var hint = "", help = "", standard = ""
    static let all: [Tile] = [
        .init(id: "horloge", name: "Horloge", symbol: "clock", size: .init(width: 200, height: 110), hint: "Style", help: "« aiguilles », « secondes », ou rien pour l'heure simple."),
        .init(id: "agenda", name: "Agenda du jour", symbol: "calendar", size: .init(width: 260, height: 220)),
        .init(id: "note", name: "Note autocollante", symbol: "note.text", size: .init(width: 230, height: 200)),
        .init(id: "mois", name: "Calendrier du mois", symbol: "calendar.badge.clock", size: .init(width: 240, height: 230)),
        .init(id: "meteo", name: "Météo sur cinq jours", symbol: "cloud.sun", size: .init(width: 300, height: 150), hint: "Ville", help: "Vide : la ville des réglages. Le nom est envoyé à open-meteo.com."),
        .init(id: "rebours", name: "Compte à rebours", symbol: "hourglass", size: .init(width: 230, height: 120), hint: "Événement et date", help: "Exemple : Partiel, 12 mai 2027. Vide : l'examen des réglages."),
        .init(id: "rappels", name: "Rappels à cocher", symbol: "checklist", size: .init(width: 250, height: 210)),
        .init(id: "minuteur", name: "Minuteur en grand", symbol: "timer", size: .init(width: 240, height: 120)),
        .init(id: "batterie", name: "Batteries en anneaux", symbol: "battery.75percent", size: .init(width: 280, height: 120)),
        .init(id: "cpu", name: "Processeur et mémoire", symbol: "cpu", size: .init(width: 260, height: 130)),
        .init(id: "debit", name: "Débit du réseau", symbol: "arrow.up.arrow.down", size: .init(width: 260, height: 130)),
        .init(id: "disque", name: "Espace disque", symbol: "internaldrive", size: .init(width: 220, height: 100)),
        .init(id: "musique", name: "Morceau en cours", symbol: "music.note", size: .init(width: 280, height: 110)),
        .init(id: "paroles", name: "Paroles", symbol: "quote.bubble", size: .init(width: 280, height: 320)),
        .init(id: "villes", name: "Heures du monde", symbol: "globe", size: .init(width: 220, height: 150), hint: "Villes", help: "Séparées par des virgules : Paris, La Réunion, Tokyo.", standard: "Paris, La Réunion, New York, Tokyo"),
        .init(id: "soleil", name: "Lever et coucher du soleil", symbol: "sunrise", size: .init(width: 220, height: 110), hint: "Ville", help: "Vide : la ville des réglages."),
        .init(id: "lune", name: "Phase de la lune", symbol: "moonphase.waxing.crescent", size: .init(width: 160, height: 150)),
        .init(id: "citation", name: "Phrase du jour", symbol: "quote.opening", size: .init(width: 280, height: 130), hint: "Tes phrases, une par ligne", help: "Une nouvelle chaque jour.", standard: "Commence par le plus petit pas."),
        .init(
            id: "mot", name: "Mot du jour", symbol: "character.book.closed", size: .init(width: 280, height: 180), hint: "Tes mots, séparés par des virgules",
            help: "La définition vient du dictionnaire de macOS.",
            standard:
                "enthalpie, entropie, exergie, anergie, isotherme, adiabatique, convection, rayonnement, conductance, impédance, réluctance, harmonique, cavitation, viscosité, laminaire, turbulence, inertie, résilience, sobriété, albédo"
        ),
        .init(id: "formule", name: "Formule du jour", symbol: "function", size: .init(width: 280, height: 130)),
        .init(id: "carte", name: "Carte mémoire", symbol: "rectangle.on.rectangle.angled", size: .init(width: 260, height: 160)),
        .init(
            id: "habitudes", name: "Suivi d'habitudes", symbol: "square.grid.3x3.fill", size: .init(width: 280, height: 170), hint: "Tes habitudes, séparées par des virgules",
            help: "Une case par jour.", standard: "Sport, Lecture, Révisions"),
        .init(id: "eau", name: "Verres d'eau", symbol: "drop.fill", size: .init(width: 200, height: 110), hint: "Objectif", help: "Nombre de verres par jour.", standard: "8"),
        .init(id: "compteur", name: "Compteur", symbol: "plusminus", size: .init(width: 180, height: 110)),
        .init(id: "dossier", name: "Dossier en grille", symbol: "folder", size: .init(width: 300, height: 220), hint: "Dossier", help: "Chemin du dossier, par exemple ~/Downloads.", standard: "~/Downloads"),
        .init(
            id: "sites", name: "Raccourcis de sites", symbol: "safari", size: .init(width: 260, height: 90), hint: "Sites", help: "Un par ligne : Nom = https://adresse.",
            standard: "GitHub = https://github.com\nWikipédia = https://fr.wikipedia.org"),
        .init(id: "bouton", name: "Bouton d'action", symbol: "play.circle.fill", size: .init(width: 130, height: 100), hint: "Action", help: Deed.help, standard: "Pomodoro"),
        .init(id: "page", name: "Page web miniature", symbol: "macwindow", size: .init(width: 360, height: 260), hint: "Adresse", help: "Actualisée toutes les heures.", standard: "https://fr.m.wikipedia.org"),
        .init(
            id: "rss", name: "Titres d'un flux RSS", symbol: "dot.radiowaves.up.forward", size: .init(width: 320, height: 230), hint: "Adresse du flux", help: "Actualisé toutes les 30 minutes.",
            standard: "https://www.lemonde.fr/rss/une.xml"),
        .init(
            id: "devise", name: "Cours d'une devise", symbol: "eurosign.arrow.circlepath", size: .init(width: 200, height: 100), hint: "Devise",
            help: "Code à trois lettres. Taux du jour de la Banque centrale européenne.", standard: "USD"),
        .init(
            id: "prix", name: "Prix de l'électricité", symbol: "bolt.badge.clock", size: .init(width: 320, height: 160), hint: "Zone",
            help: "Prix de gros heure par heure (energy-charts.info). FR : France métropolitaine. Pas de données pour La Réunion.", standard: "FR"),
        .init(id: "renouvelable", name: "Part d'électricité renouvelable", symbol: "leaf", size: .init(width: 220, height: 120), hint: "Pays", help: "Code à deux lettres (energy-charts.info).", standard: "fr"),
        .init(
            id: "commande", name: "Résultat d'une commande", symbol: "terminal", size: .init(width: 300, height: 140), hint: "Commande du terminal",
            help: "Relancée toutes les 5 minutes, avec tes droits. N'y mets que ce que tu comprends.", standard: "uptime"),
        .init(id: "fichier", name: "Fichier texte", symbol: "doc.text", size: .init(width: 280, height: 220), hint: "Chemin du fichier", help: "Affiché, et relu quand il change.", standard: "~/Documents/liste.txt"),
        .init(
            id: "github", name: "Dépôt GitHub", symbol: "chevron.left.forwardslash.chevron.right", size: .init(width: 310, height: 210), hint: "Dépôt",
            help: "propriétaire/nom. Un dépôt privé demande l'outil gh, déjà connecté.", standard: ""),
        .init(id: "progression", name: "Progression du temps", symbol: "chart.bar.fill", size: .init(width: 260, height: 150), hint: "Semestre", help: "Début et fin : 1/9/2026 - 31/1/2027.", standard: ""),
        .init(id: "compose", name: "Widget à composer", symbol: "plus.square.dashed", size: .init(width: 220, height: 140), standard: ""),
        .init(
            id: "tableau", name: "Tableau de bord", symbol: "square.grid.2x2", size: .init(width: 460, height: 330), hint: "Tuiles réunies",
            help: "Noms séparés par des virgules : horloge, agenda, cpu, meteo…", standard: "horloge, meteo, cpu, disque")
    ]
    static let byID = Dictionary(uniqueKeysWithValues: all.map { ($0.id, $0) })
}

// MARK: - Données partagées

/// Valeurs lues de temps en temps, seulement si une tuile les affiche.
final class Feeds: ObservableObject {
    static let shared = Feeds()
    @Published private var values: [String: Any] = [:]
    private var asked: [String: Date] = [:]
    func get<T>(_ key: String, every seconds: Double, _ job: @escaping () async -> T?) -> T? {
        if Date().timeIntervalSince(asked[key] ?? .distantPast) > seconds {
            asked[key] = Date()
            Task { @MainActor in if let v = await job() { values[key] = v } else { asked[key] = Date().addingTimeInterval(120 - seconds) } }
        }
        return values[key] as? T
    }
    func forget(_ key: String) { asked[key] = nil; objectWillChange.send() }
}

enum Sh {
    static func text(_ path: String, _ args: [String], timeout: Double = 20) async -> String? {
        await withCheckedContinuation { c in Shell.run(path, args, timeout: timeout) { c.resume(returning: $0.map { String(decoding: $0, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines) }) } }
    }
}

/// Processeur, mémoire et débit : mesurés seulement quand quelqu'un regarde.
final class Meter: ObservableObject {
    static let shared = Meter()
    @Published private(set) var cpu: [Double] = []
    @Published private(set) var memory: [Double] = []
    @Published private(set) var down: [Double] = []
    @Published private(set) var up: [Double] = []
    var wanted = false { didSet { update() } }
    var watching = false { didSet { update() } }
    private var timer: Timer?
    private var last: (busy: Double, all: Double)?
    private func update() {
        let on = wanted || watching
        if on, timer == nil { timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in self?.sample() }; timer?.tolerance = 0.5; sample() }
        if !on { timer?.invalidate(); timer = nil; last = nil }
    }
    static func load() -> (busy: Double, all: Double) {
        var i = host_cpu_load_info(), n = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.size / MemoryLayout<integer_t>.size)
        _ = withUnsafeMutablePointer(to: &i) { p in p.withMemoryRebound(to: integer_t.self, capacity: Int(n)) { host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, $0, &n) } }
        let t = i.cpu_ticks, busy = Double(t.0) + Double(t.1) + Double(t.3)
        return (busy, busy + Double(t.2))
    }
    /// Part de la mémoire utilisée : apps, système et compressée, comme le Moniteur d'activité.
    static func used() -> (bytes: Double, share: Double) {
        var v = vm_statistics64(), n = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)
        _ = withUnsafeMutablePointer(to: &v) { p in p.withMemoryRebound(to: integer_t.self, capacity: Int(n)) { host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &n) } }
        let pages = Double(v.internal_page_count) - Double(v.purgeable_count) + Double(v.wire_count) + Double(v.compressor_page_count), b = pages * Double(vm_kernel_page_size)
        return (b, b / Double(ProcessInfo.processInfo.physicalMemory))
    }
    private func sample() {
        guard !Pulse.shared.paused else { return }
        let l = Self.load()
        func push(_ k: ReferenceWritableKeyPath<Meter, [Double]>, _ v: Double) { var a = self[keyPath: k]; a.append(v); if a.count > 60 { a.removeFirst() }; self[keyPath: k] = a }
        if let last, l.all > last.all { push(\.cpu, (l.busy - last.busy) / (l.all - last.all)) }
        last = l
        push(\.memory, Self.used().share)
        if !Prefs.shared.showRate { Net.shared.measure() }
        push(\.down, Net.shared.down); push(\.up, Net.shared.up)
    }
}

struct Curve: View {
    var values: [Double]
    var top: Double?
    var color: Color = .blue
    var slots = 59                       // nombre de points sur toute la largeur
    var body: some View {
        Canvas { c, s in
            guard values.count > 1 else { return }
            let m = max(top ?? (values.max() ?? 1), 1e-9), step = s.width / Double(slots), x0 = s.width - step * Double(values.count - 1)
            var p = Path()
            for (i, v) in values.enumerated() { let q = CGPoint(x: x0 + Double(i) * step, y: s.height - v / m * (s.height - 2) - 1); if i == 0 { p.move(to: q) } else { p.addLine(to: q) } }
            c.stroke(p, with: .color(color), lineWidth: 1.8)
            p.addLine(to: CGPoint(x: s.width, y: s.height)); p.addLine(to: CGPoint(x: x0, y: s.height)); p.closeSubpath()
            c.fill(p, with: .color(color.opacity(0.18)))
        }
        .accessibilityHidden(true)
    }
}

/// Compteurs du jour : eau, habitudes, compteurs simples.
final class Tally: ObservableObject {
    static let shared = Tally()
    @Published var values: [String: Int] = (UserDefaults.standard.dictionary(forKey: "compteurs") as? [String: Int]) ?? [:] { didSet { UserDefaults.standard.set(values, forKey: "compteurs") } }
    static func day(_ back: Int = 0) -> String {
        let d = Calendar.current.date(byAdding: .day, value: -back, to: Date())!, c = Calendar.current.dateComponents([.year, .month, .day], from: d)
        return String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
    }
    subscript(k: String) -> Int { get { values[k] ?? 0 } set { values[k] = newValue == 0 ? nil : newValue } }
}

/// Soleil et lune, calculés sur le Mac.
enum Sky {
    /// Lever et coucher (algorithme de l'almanach nautique, à une ou deux minutes près). nil : jour ou nuit polaire.
    static func sun(_ lat: Double, _ lon: Double, _ date: Date = Date()) -> (rise: Date, set: Date)? {
        var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!
        let local = Calendar.current.dateComponents([.year, .month, .day], from: date)
        guard let day = c.date(from: DateComponents(year: local.year, month: local.month, day: local.day)), let n = c.ordinality(of: .day, in: .year, for: day) else { return nil }
        let r = Double.pi / 180
        func one(_ rising: Bool) -> Date? {
            let h = lon / 15, t = Double(n) + ((rising ? 6 : 18) - h) / 24, m = 0.9856 * t - 3.289
            let l = (m + 1.916 * sin(m * r) + 0.020 * sin(2 * m * r) + 282.634).truncatingRemainder(dividingBy: 360)
            var ra = (atan(0.91764 * tan(l * r)) / r + 360).truncatingRemainder(dividingBy: 360)
            ra = (ra + floor(l / 90) * 90 - floor(ra / 90) * 90) / 15
            let s = 0.39782 * sin(l * r), k = (cos(90.833 * r) - s * sin(lat * r)) / (cos(asin(s)) * cos(lat * r))
            guard abs(k) <= 1 else { return nil }
            let a = (rising ? 360 - acos(k) / r : acos(k) / r) / 15
            var u = (a + ra - 0.06571 * t - 6.622 - h).truncatingRemainder(dividingBy: 24)
            // Le bon jour : l'heure solaire locale doit rester entre 0 et 24 h.
            while u + h < 0 { u += 24 }; while u + h >= 24 { u -= 24 }
            return day.addingTimeInterval(u * 3600)
        }
        guard let a = one(true), let b = one(false) else { return nil }
        return (a, b)
    }
    /// Âge de la lune entre 0 et 1 : 0 nouvelle, 0,5 pleine.
    static func moon(_ d: Date = Date()) -> Double { let p = (d.timeIntervalSince1970 / 86400 - 10962.7597) / 29.530588853; return p - floor(p) }
    static func moonName(_ p: Double) -> (String, String) {
        let i = Int((p * 8).rounded()) % 8
        return [
            ("Nouvelle lune", "moonphase.new.moon"), ("Premier croissant", "moonphase.waxing.crescent"), ("Premier quartier", "moonphase.first.quarter"),
            ("Gibbeuse croissante", "moonphase.waxing.gibbous"), ("Pleine lune", "moonphase.full.moon"), ("Gibbeuse décroissante", "moonphase.waning.gibbous"),
            ("Dernier quartier", "moonphase.last.quarter"), ("Dernier croissant", "moonphase.waning.crescent")
        ][i]
    }
}

/// Prévisions d'open-meteo.com, partagées par les tuiles, les alertes et les calculs solaires.
enum Forecast {
    struct Place { let name: String; let lat, lon: Double }
    struct Day { let date: Date; let low, high: Int; let symbol: String; let rain: Int }
    private static var places: [String: Place] = [:]
    static func place(_ city: String) async -> Place? {
        let q = (city.isEmpty ? Prefs.shared.city : city).trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return nil }
        if let p = places[q] { return p }
        guard let u = Web.url("https://geocoding-api.open-meteo.com/v1/search", ["name": q, "count": "1", "language": "fr"]), let r = await Web.json(u, "coordonnées d'une ville") as? [String: Any],
              let p = (r["results"] as? [[String: Any]])?.first, let la = p["latitude"] as? Double, let lo = p["longitude"] as? Double else { return nil }
        let out = Place(name: p["name"] as? String ?? q, lat: la, lon: lo)
        places[q] = out
        return out
    }
    static var units: [String: String] { optI("access.units") == 1 ? ["temperature_unit": "fahrenheit", "wind_speed_unit": "mph", "precipitation_unit": "inch"] : [:] }
    static func forget() { places = [:] }
    static func raw(_ p: Place, _ q: [String: String]) async -> [String: Any]? {
        guard let u = Web.url("https://api.open-meteo.com/v1/forecast", q.merging(["latitude": "\(p.lat)", "longitude": "\(p.lon)", "timezone": "auto"]) { a, _ in a }.merging(units) { a, _ in a }) else { return nil }
        return await Web.json(u, "météo") as? [String: Any]
    }
    static func days(_ city: String) async -> [Day]? {
        guard let p = await place(city), let d = await raw(p, ["daily": "weather_code,temperature_2m_max,temperature_2m_min,precipitation_probability_max", "forecast_days": "5"])?["daily"] as? [String: Any],
              let t = d["time"] as? [String], let c = d["weather_code"] as? [Int], let hi = d["temperature_2m_max"] as? [Double], let lo = d["temperature_2m_min"] as? [Double] else { return nil }
        let r = d["precipitation_probability_max"] as? [Any] ?? [], f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"
        return t.indices.compactMap { i in f.date(from: t[i]).map { Day(date: $0, low: Int(lo[i].rounded()), high: Int(hi[i].rounded()), symbol: Weather.describe(c[i], day: true).0, rain: r[safe: i] as? Int ?? 0) } }
    }
}

enum Rss {
    static func clean(_ s: Substring) -> String {
        String(s).replacingOccurrences(of: "<![CDATA[", with: "").replacingOccurrences(of: "]]>", with: "").replacing(/<[^>]+>/, with: "").replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&#39;", with: "'").replacingOccurrences(of: "&quot;", with: "\"").trimmingCharacters(in: .whitespacesAndNewlines)
    }
    static func titles(_ url: String) async -> [(title: String, link: String)]? {
        guard let u = URL(string: url), let t = await Web.text(u, "flux RSS") else { return nil }
        return t.matches(of: /(?s)<(?:item|entry)[\s>].*?<\/(?:item|entry)>/).prefix(12).compactMap { m in
            guard let a = m.0.firstMatch(of: /(?s)<title[^>]*>(.*?)<\/title>/) else { return nil }
            let l = m.0.firstMatch(of: /(?s)<link[^>]*>(\s*http.*?)<\/link>/).map { clean($0.1) } ?? m.0.firstMatch(of: /<link[^>]*href="([^"]+)"/).map { String($0.1) } ?? ""
            return (clean(a.1), l)
        }
    }
}

enum Power2 {
    /// Prix de gros du jour, en €/MWh.
    static func prices(_ zone: String) async -> [(Date, Double)]? {
        guard let u = Web.url("https://api.energy-charts.info/price", ["bzn": zone]), let j = await Web.json(u, "prix de l'électricité") as? [String: Any], let t = j["unix_seconds"] as? [Double],
            let p = j["price"] as? [Any]
        else { return nil }
        return zip(t, p).compactMap { a, b in (b as? Double).map { (Date(timeIntervalSince1970: a), $0) } }
    }
    static func renewable(_ country: String) async -> Double? {
        guard let u = Web.url("https://api.energy-charts.info/public_power", ["country": country]), let j = await Web.json(u, "part renouvelable") as? [String: Any], let l = j["production_types"] as? [[String: Any]],
              let d = l.first(where: { ($0["name"] as? String)?.contains("Renewable share of generation") == true })?["data"] as? [Any] else { return nil }
        return d.compactMap { $0 as? Double }.last
    }
}

// MARK: - Vues

struct TileHost: View {
    var id: UUID
    @ObservedObject private var store = Widgets.shared
    var body: some View {
        if let w = store[id] {
            let s = RoundedRectangle(cornerRadius: w.radius, style: .continuous)
            TileView(kind: w.kind, text: w.text, id: w.id)
                .padding(14).frame(maxWidth: .infinity, maxHeight: .infinity).clipShape(s)
                .background { if w.kind == "note" { s.fill(Color(red: 1, green: 0.9, blue: 0.5).opacity(0.28)) } }
                .bulleGlass(s, tint: 0.35).overlay { s.strokeBorder(.white.opacity(w.rim ? 0.6 : 0), lineWidth: 1.5) }
        }
    }
}

struct TileView: View {
    var kind: String, text: String
    var id = UUID()
    @ObservedObject private var status = Status.shared      // une mise à jour par minute
    @ObservedObject private var feeds = Feeds.shared
    @ObservedObject private var tally = Tally.shared

    private var frLocale: Locale { Locale(identifier: "fr_FR") }
    private func head(_ s: String) -> some View { Text(s).font(.bulle(size: 12, weight: .semibold)).opacity(0.75) }
    private func wait(_ s: String = "Chargement…") -> some View { Text(Web.blocked ? "Réseau de Bulle coupé" : s).font(.bulle(size: 12)).opacity(0.7) }
    private func big(_ s: String) -> some View { Text(s).font(.bulle(size: 34, weight: .semibold, design: .rounded)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.4) }
    private func list(_ s: String, _ sep: Character = ",") -> [String] { s.split(separator: sep).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty } }
    private var dayNumber: Int { Int(Calendar.current.startOfDay(for: status.now).timeIntervalSince1970 / 86400) }

    var body: some View {
        switch kind {
        case "horloge": clock
        case "agenda": AgendaTile()
        case "note": NoteTile(id: id, text: text)
        case "mois": MonthTile()
        case "meteo": weather
        case "rebours": countdown
        case "rappels": RemindersTile()
        case "minuteur": TimerTile()
        case "batterie": BatteryTile()
        case "cpu": MeterTile(net: false)
        case "debit": MeterTile(net: true)
        case "disque": disk
        case "musique": MusicTile()
        case "paroles": LyricsTile()
        case "villes": cities
        case "soleil": sun
        case "lune": let (n, s) = Sky.moonName(Sky.moon(status.now)); VStack(spacing: 8) { Image(systemName: s).font(.bulle(size: 54)); Text(n).font(.bulle(size: 12, weight: .medium)) }
        case "citation":
            let l = list(text, "\n")
            Text(l.isEmpty ? "Ajoute tes phrases par le clic droit." : l[dayNumber % l.count]).font(.bulle(size: 17, weight: .medium, design: .serif)).minimumScaleFactor(0.5).multilineTextAlignment(
                .center
            ).frame(maxWidth: .infinity, maxHeight: .infinity)
        case "mot": word
        case "formule": formula
        case "carte": CardTile()
        case "habitudes": habits
        case "eau": water
        case "compteur": counter
        case "dossier": FolderTile(path: (text as NSString).expandingTildeInPath)
        case "sites": sites
        case "bouton":
            Button {
                Deed.run(text)
            } label: {
                VStack(spacing: 8) {
                    Image(systemName: Deed.find(text)?.symbol ?? "play.circle.fill").font(.bulle(size: 30))
                    Text(text).font(.bulle(size: 12, weight: .semibold)).lineLimit(2).multilineTextAlignment(.center)
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            }.buttonStyle(PressStyle())
        case "page": if let u = URL(string: text), !Web.blocked { WebTile(url: u, hour: Calendar.current.component(.hour, from: status.now)).clipShape(.rect(cornerRadius: 10)) } else { wait() }
        case "rss": rss
        case "devise": currency
        case "prix": price
        case "renouvelable":
            VStack(alignment: .leading, spacing: 6) {
                head("Électricité renouvelable")
                if let v = feeds.get("ren" + text, every: 900, { await Power2.renewable(text) }) {
                    big("\(Int(v.rounded())) %"); ProgressView(value: min(v, 100), total: 100).tint(.good)
                } else {
                    wait()
                }
            }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        case "commande": ScrollView { Text(feeds.get("cmd" + text, every: 300, { await Sh.text("/bin/zsh", ["-lc", text], timeout: 30) }) ?? "…").font(.bulle(size: 11, design: .monospaced)).frame(maxWidth: .infinity, alignment: .leading) }
        case "fichier": FileTile(path: (text as NSString).expandingTildeInPath)
        case "github": github
        case "progression": progress
        case "compose": if let m = Made.read(text) { MadeTile(made: m) } else { Text("Modifie ce widget par le clic droit.").font(.caption) }
        case "tableau":
            let k = list(text).filter { Tile.byID[$0] != nil && $0 != "tableau" }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 2), spacing: 10) {
                ForEach(k, id: \.self) { TileView(kind: $0, text: Tile.byID[$0]!.standard).padding(8).frame(height: 135).frame(maxWidth: .infinity).tile(16) }
            }
        default: Text("Tuile inconnue").opacity(0.7)
        }
    }

    @ViewBuilder private var clock: some View {
        if text.contains("aiguille") { Dial(date: status.now) }
        else {
            VStack(spacing: 2) {
                if text.contains("seconde") {
                    TimelineView(.periodic(from: .now, by: 1)) { big($0.date.formatted(.dateTime.hour().minute().second().locale(frLocale))) }
                } else {
                    big(status.now.formatted(.dateTime.hour().minute().locale(frLocale)))
                }
                Text(status.now.formatted(.dateTime.weekday(.wide).day().month(.wide).locale(frLocale))).font(.bulle(size: 13)).opacity(0.85)
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var weather: some View {
        VStack(alignment: .leading, spacing: 8) {
            head(text.isEmpty ? Prefs.shared.city : text)
            if text.isEmpty && Prefs.shared.city.isEmpty { Text("Écris une ville par le clic droit.").font(.bulle(size: 12)).opacity(0.7) }
            else if let d = feeds.get("meteo" + text + Prefs.shared.city, every: 3600, { await Forecast.days(text) }) {
                HStack { ForEach(d, id: \.date) { x in VStack(spacing: 5) {
                    Text(x.date.formatted(.dateTime.weekday(.abbreviated).locale(frLocale))).font(.bulle(size: 11))
                    Image(systemName: x.symbol).symbolRenderingMode(.multicolor).font(.bulle(size: 18)).frame(height: 22)
                    Text("\(x.high)°").font(.bulle(size: 14, weight: .semibold)); Text("\(x.low)°").font(.bulle(size: 11)).opacity(0.7)
                }.frame(maxWidth: .infinity).help("Pluie : \(x.rain) %") } }
            } else { wait() }
        }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var countdown: some View {
        let p = list(text), date = p.count > 1 ? When.day(p[1...].joined(separator: " ")) : Prefs.shared.examDate, name = p.first ?? Prefs.shared.examName
        let n = date.map { Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: status.now), to: Calendar.current.startOfDay(for: $0)).day ?? 0 }
        return VStack(spacing: 2) {
            if name.isEmpty {
                Text("Écris l'événement par le clic droit.").font(.bulle(size: 12))
            } else {
                head(name); big(n.map { $0 == 0 ? "Aujourd'hui" : $0 > 0 ? "J-\($0)" : "J+\(-$0)" } ?? "Date ?")
            }
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var disk: some View {
        let v = Disk.space()
        return VStack(alignment: .leading, spacing: 6) {
            head("Disque du Mac"); Text("\(Fmt.bytes(v.free)) libres").font(.bulle(size: 17, weight: .semibold))
            ProgressView(value: v.total > 0 ? 1 - v.free / v.total : 0).tint(v.free / max(v.total, 1) < 0.1 ? .bad : .blue); Text("sur \(Fmt.bytes(v.total))").font(.bulle(size: 11)).opacity(0.7)
        }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    private var cities: some View {
        VStack(spacing: 6) { ForEach(list(text), id: \.self) { c in HStack {
            Text(c).font(.bulle(size: 13)); Spacer()
                    if let z = Science.zones[Science.low(c)].flatMap({ TimeZone(identifier: $0) }) {
                        Text(status.now.formatted(Date.FormatStyle(locale: frLocale, timeZone: z).hour().minute())).font(.bulle(size: 15, weight: .semibold)).monospacedDigit()
                    } else {
                        Text("?")
                    }
        } } }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var sun: some View {
        VStack(spacing: 8) {
            if let p = feeds.get("lieu" + text + Prefs.shared.city, every: 86400, { await Forecast.place(text) }), let s = Sky.sun(p.lat, p.lon, status.now) {
                head(p.name)
                HStack(spacing: 18) {
                    Label(s.rise.formatted(.dateTime.hour().minute().locale(frLocale)), systemImage: "sunrise.fill")
                    Label(s.set.formatted(.dateTime.hour().minute().locale(frLocale)), systemImage: "sunset.fill")
                }.font(.bulle(size: 15, weight: .semibold)).symbolRenderingMode(.multicolor)
                Text("Durée du jour : \(Fmt.hm(Int(s.set.timeIntervalSince(s.rise) / 60)))").font(.bulle(size: 11)).opacity(0.75)
            } else { wait(text.isEmpty && Prefs.shared.city.isEmpty ? "Écris une ville par le clic droit." : "Chargement…") }
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var word: some View {
        // Le mot du jour, ou le suivant que le dictionnaire connaît.
        let l = list(text), k = l.isEmpty ? 0 : dayNumber % l.count, w = (l[k...] + l[..<k]).first { Words.define($0) != nil } ?? l[safe: k] ?? "énergie"
        return VStack(alignment: .leading, spacing: 5) {
            Text(w).font(.bulle(size: 18, weight: .semibold, design: .serif))
            ScrollView(showsIndicators: false) { Text(Words.define(w) ?? "Pas de définition dans le dictionnaire de macOS.").font(.bulle(size: 12)).frame(maxWidth: .infinity, alignment: .leading) }
        }
    }
    private var formula: some View {
        let l = Formulas.shared.all, f = l[dayNumber % max(l.count, 1)]
        return VStack(spacing: 8) {
            head(f.name); Text(f.formula).font(.bulle(size: 20, weight: .medium, design: .serif)).minimumScaleFactor(0.4).multilineTextAlignment(.center)
            Text(f.note).font(.bulle(size: 11)).opacity(0.75).multilineTextAlignment(.center)
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var habits: some View {
        VStack(alignment: .leading, spacing: 8) { ForEach(list(text), id: \.self) { h in HStack(spacing: 5) {
            Text(h).font(.bulle(size: 12)).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
            ForEach((0..<7).reversed(), id: \.self) { d in
                let k = "h:\(h):\(Tally.day(d))"
                        Button {
                            tally[k] = tally[k] == 0 ? 1 : 0
                        } label: {
                            RoundedRectangle(cornerRadius: 5).fill(tally[k] > 0 ? AnyShapeStyle(.good) : AnyShapeStyle(Look.ink.opacity(0.18))).frame(width: 19, height: 19).overlay {
                                if tally[k] > 0 {
                                    Image(systemName: "checkmark").font(.bulle(size: 9, weight: .bold)).foregroundStyle(.white)
                                } else if d == 0 {
                                    RoundedRectangle(cornerRadius: 5).strokeBorder(Look.ink.opacity(0.7))
                                }
                            }
                        }
                    .buttonStyle(.plain).accessibilityLabel("\(h), \(d == 0 ? "aujourd'hui" : "il y a \(d) j")")
            }
        } } }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    private var water: some View {
        let k = "eau:\(Tally.day())", n = tally[k], goal = Int(text) ?? 8
        return HStack(spacing: 12) {
            Button { tally[k] = max(0, n - 1) } label: { Image(systemName: "minus.circle.fill").font(.bulle(size: 22)) }.buttonStyle(PressStyle()).accessibilityLabel("Un verre de moins")
            VStack { Label("\(n) / \(goal)", systemImage: "drop.fill").font(.bulle(size: 20, weight: .semibold)).monospacedDigit(); ProgressView(value: Double(min(n, goal)), total: Double(max(goal, 1))).tint(.cyan) }
            Button { tally[k] = n + 1 } label: { Image(systemName: "plus.circle.fill").font(.bulle(size: 22)) }.buttonStyle(PressStyle()).accessibilityLabel("Un verre de plus")
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    private var counter: some View {
        let k = "c:\(id)"
        return HStack(spacing: 14) {
            Button {
                tally[k] -= 1
            } label: {
                Image(systemName: "minus.circle.fill").font(.bulle(size: 24))
            }.buttonStyle(PressStyle()); big("\(tally[k])").contentTransition(.numericText())
            Button {
                tally[k] += 1
            } label: {
                Image(systemName: "plus.circle.fill").font(.bulle(size: 24))
            }.buttonStyle(PressStyle())
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var sites: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 70))]) { ForEach(list(text, "\n"), id: \.self) { l in
            let p = l.split(separator: "=", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
                Button {
                    Deed.run(p.last ?? "")
                } label: {
                    VStack(spacing: 4) {
                        Text(p[0].prefix(1).uppercased()).font(.bulle(size: 17, weight: .bold)).frame(width: 34, height: 34).background(
                            Color(hue: Double(abs(p[0].hashValue % 100)) / 100, saturation: 0.6, brightness: 0.75), in: .rect(cornerRadius: 9)
                        ).foregroundStyle(.white); Text(p[0]).font(.bulle(size: 10.5)).lineLimit(1)
                    }
                }.buttonStyle(PressStyle())
        } }.frame(maxHeight: .infinity)
    }

    private var rss: some View {
        VStack(alignment: .leading, spacing: 7) {
            if let l = feeds.get("rss" + text, every: 1800, { await Rss.titles(text) }) {
                ForEach(l.prefix(7), id: \.title) { t in
                    Button {
                        if let u = URL(string: t.link), u.scheme?.hasPrefix("http") == true { NSWorkspace.shared.open(u) }
                    } label: {
                        Text(t.title).font(.bulle(size: 12)).lineLimit(2).multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
                    }.buttonStyle(.plain)
                }
            } else {
                wait()
            }
        }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
    private var currency: some View {
        let c = text.uppercased(), v = Currency.shared.convert(1, "EUR", c) { feeds.forget("x") }
        return VStack(spacing: 3) { head("1 € en \(c)"); big(v.map { Fmt.n($0, 5) } ?? "…") }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    private var price: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let l = feeds.get("prix" + text, every: 3600, { await Power2.prices(text) }), let lo = l.map(\.1).min(), let hi = l.map(\.1).max() {
                let now = l.last { $0.0 <= status.now }
                HStack { head("Prix de gros \(text)"); Spacer(); Text("\(Fmt.n((now?.1 ?? 0).rounded(), 5)) €/MWh").font(.bulle(size: 14, weight: .semibold)) }
                HStack(alignment: .bottom, spacing: 1) {
                    ForEach(l, id: \.0) { h in
                        RoundedRectangle(cornerRadius: 1).fill(h.0 == now?.0 ? Color.orange : h.1 < lo + (hi - lo) / 3 ? .good : .blue).frame(
                            height: max(2, 80 * (h.1 - min(lo, 0)) / max(hi - min(lo, 0), 1)))
                    }
                }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
            } else { wait() }
        }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
    private var github: some View {
        let repo = text.isEmpty ? optS("widget.repo") : text
        return VStack(alignment: .leading, spacing: 6) {
            head(repo.isEmpty ? "Écris le dépôt par le clic droit" : repo)
            if !repo.isEmpty { if let l = feeds.get("gh" + repo, every: 900, { await GitHub.lines(repo) }) { ForEach(l, id: \.self) { Text($0).font(.bulle(size: 12)).lineLimit(1) } } else { wait() } }
        }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
    private var progress: some View {
        let c = Calendar.current, n = status.now
        func share(_ u: Calendar.Component) -> Double { c.dateInterval(of: u, for: n).map { n.timeIntervalSince($0.start) / $0.duration } ?? 0 }
        let s = text.components(separatedBy: " - ").compactMap { When.day($0) }
        return VStack(spacing: 9) {
            bar("Année", share(.year)); if s.count == 2, s[1] > s[0] { bar("Semestre", min(1, max(0, n.timeIntervalSince(s[0]) / s[1].timeIntervalSince(s[0])))) }; bar("Mois", share(.month)); bar("Semaine", share(.weekOfYear))
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    private func bar(_ t: String, _ v: Double) -> some View {
        HStack {
            Text(t).font(.bulle(size: 12)).frame(width: 66, alignment: .leading); ProgressView(value: v)
            Text("\(Int(v * 100)) %").font(.bulle(size: 11)).monospacedDigit().frame(width: 38, alignment: .trailing)
        }
    }
}

struct Dial: View {
    var date: Date
    var body: some View {
        Canvas { c, s in
            let r = min(s.width, s.height) / 2, o = CGPoint(x: s.width / 2, y: s.height / 2), k = Calendar.current.dateComponents([.hour, .minute], from: date)
            func hand(_ a: Double, _ l: Double, _ w: Double, from: Double = 0) {
                var p = Path(); let v = CGPoint(x: sin(a), y: -cos(a)); p.move(to: CGPoint(x: o.x + v.x * r * from, y: o.y + v.y * r * from))
                p.addLine(to: CGPoint(x: o.x + v.x * r * l, y: o.y + v.y * r * l)); c.stroke(p, with: .color(Look.ink), style: .init(lineWidth: w, lineCap: .round))
            }
            for i in 0..<12 { hand(Double(i) / 6 * .pi, 0.97, i % 3 == 0 ? r * 0.05 : r * 0.025, from: 0.86) }
            let m = Double(k.minute ?? 0), h = Double((k.hour ?? 0) % 12) + m / 60
            hand(h / 6 * .pi, 0.5, r * 0.09); hand(m / 30 * .pi, 0.78, r * 0.06)
        }.accessibilityLabel(date.formatted(.dateTime.hour().minute()))
    }
}

private struct AgendaTile: View {
    @ObservedObject var a = Agenda.shared
    @ObservedObject var s = Status.shared
    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(s.now.formatted(.dateTime.weekday(.wide).day().month(.wide).locale(Locale(identifier: "fr_FR")))).font(.bulle(size: 13, weight: .semibold))
            if !a.eventsAllowed { Button("Autoriser le calendrier…") { a.ask() } } else if a.today.isEmpty { Text("Rien aujourd'hui").font(.bulle(size: 12)).opacity(0.7) }
            ForEach(a.today.prefix(7)) { e in
                HStack(spacing: 7) {
                    Capsule().fill(e.color).frame(width: 3, height: 26)
                    VStack(alignment: .leading) {
                        Text(e.title).font(.bulle(size: 12, weight: .medium)).lineLimit(1); Text(e.time).font(.bulle(size: 10.5)).opacity(0.75)
                    }
                }.opacity(e.past ? 0.45 : 1)
            }
        }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).task(id: s.now) { a.loadDay() }
    }
}
private struct NoteTile: View {
    var id: UUID, text: String
    var body: some View {
        TextEditor(text: Binding(get: { Widgets.shared[id]?.text ?? text }, set: { v in Widgets.shared.change(id, undo: false) { $0.text = v } })).font(.bulle(size: 14)).scrollContentBackground(
            .hidden
        ).accessibilityLabel("Note")
    }
}
struct MonthTile: View {
    @ObservedObject var s = Status.shared
    @ObservedObject var a = Agenda.shared
    var body: some View {
        let c = Weeks.calendar, start = c.dateInterval(of: .month, for: s.now)!.start, n = c.range(of: .day, in: .month, for: s.now)!.count,
            lead = (c.component(.weekday, from: start) - c.firstWeekday + 7) % 7, today = c.component(.day, from: s.now), busy = a.load(month: start)
        VStack(spacing: 6) {
            Text(s.now.formatted(.dateTime.month(.wide).year().locale(Locale(identifier: "fr_FR"))).capitalized).font(.bulle(size: 13, weight: .semibold))
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 2), count: 7), spacing: 3) {
                ForEach(0..<7, id: \.self) { Text(["D", "L", "M", "M", "J", "V", "S"][($0 + c.firstWeekday - 1) % 7]).font(.bulle(size: 10)).opacity(0.6) }
                // Identifiants distincts de ceux des sept jours : sinon la première semaine disparaît.
                ForEach(-lead..<0, id: \.self) { _ in Color.clear.frame(height: 22) }
                ForEach((1...n).map { $0 + 100 }, id: \.self) { k in
                    let d = k - 100
                    Text("\(d)").font(.bulle(size: 11, weight: d == today ? .bold : .regular)).frame(width: 23, height: 23).background(
                        d == today ? AnyShapeStyle(.bad) : AnyShapeStyle(Color.orange.opacity(min(0.75, Double(busy[d] ?? 0) * 0.18))), in: .circle
                    ).foregroundStyle(d == today ? .white : Look.ink)
                }
            }
        }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }
}
private struct RemindersTile: View {
    @ObservedObject var a = Agenda.shared
    @ObservedObject var s = Status.shared
    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text("Rappels").font(.bulle(size: 13, weight: .semibold))
            if !a.remindersAllowed { Button("Autoriser les rappels…") { a.askReminders() } } else if a.reminders.isEmpty { Text("Tout est fait").font(.bulle(size: 12)).opacity(0.7) }
            ForEach(a.reminders.prefix(8), id: \.calendarItemIdentifier) { r in Button { a.complete(r) } label: { HStack { Image(systemName: "circle"); Text(r.title ?? "").lineLimit(1) }.font(.bulle(size: 12)) }.buttonStyle(.plain) }
        }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).task(id: s.now) { a.loadDay() }
    }
}
private struct TimerTile: View {
    @ObservedObject var c = Countdown.shared
    var body: some View {
        VStack(spacing: 4) {
            if let i = c.items.first { Text(i.label).font(.bulle(size: 13, weight: .medium)); Text(c.left(i)).font(.bulle(size: 46, weight: .semibold, design: .rounded)).monospacedDigit().minimumScaleFactor(0.4) }
            else {
                HStack {
                    ForEach([5, 15, 25, 50], id: \.self) { m in
                        Button {
                            c.start(minutes: Double(m))
                        } label: {
                            Text("\(m)").font(.bulle(size: 15, weight: .semibold)).frame(width: 42, height: 42).tile(21)
                        }.buttonStyle(PressStyle()).accessibilityLabel("\(m) minutes")
                    }
                }
            }
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
private struct BatteryTile: View {
    @ObservedObject var p = Power.shared
    @ObservedObject var b = Bluetooth.shared
    var body: some View {
        let l: [(String, String, Int)] = [("laptopcomputer", "Mac", p.percent ?? 0)] + b.devices.filter(\.connected).compactMap { d in d.battery.flatMap { $0.firstMatch(of: /(\d+)/) }.flatMap { Int($0.1) }.map { (d.symbol, d.name, $0) } }
        HStack(spacing: 14) { ForEach(l.prefix(4), id: \.1) { x in VStack(spacing: 6) {
                    ZStack {
                        Circle().stroke(Look.ink.opacity(0.18), lineWidth: 6)
                        Circle().trim(from: 0, to: Double(x.2) / 100).stroke(x.2 <= 20 ? .bad : .good, style: .init(lineWidth: 6, lineCap: .round)).rotationEffect(.degrees(-90))
                        Image(systemName: x.0).font(.bulle(size: 15))
                    }.frame(width: 52, height: 52)
            Text("\(x.2) %").font(.bulle(size: 11, weight: .semibold))
        }.accessibilityElement(children: .ignore).accessibilityLabel("\(x.1), \(x.2) %").help(x.1) } }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
struct MeterTile: View {
    var net: Bool
    @ObservedObject var m = Meter.shared
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if net {
                Text("↓ \(Net.rate(m.down.last ?? 0))").font(.bulle(size: 12, weight: .semibold)); Curve(values: m.down, color: .cyan)
                Text("↑ \(Net.rate(m.up.last ?? 0))").font(.bulle(size: 12, weight: .semibold)); Curve(values: m.up, color: .orange)
            } else {
                Text("Processeur \(Int((m.cpu.last ?? 0) * 100)) %").font(.bulle(size: 12, weight: .semibold)); Curve(values: m.cpu, top: 1)
                Text("Mémoire \(Int((m.memory.last ?? 0) * 100)) %").font(.bulle(size: 12, weight: .semibold)); Curve(values: m.memory, top: 1, color: .purple)
            }
        }.monospacedDigit()
    }
}
private struct MusicTile: View {
    @ObservedObject var m = Media.shared
    var body: some View {
        HStack(spacing: 12) {
            Artwork(size: 78)
            VStack(alignment: .leading, spacing: 5) {
                Text(m.title.isEmpty ? "Rien en lecture" : m.title).font(.bulle(size: 14, weight: .semibold)).lineLimit(1); Text(m.artist).font(.bulle(size: 12)).opacity(0.75).lineLimit(1)
                Transport()
            }.frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
private struct LyricsTile: View {
    @ObservedObject var m = Media.shared
    @StateObject var words = Box("")
    var body: some View {
        VStack(alignment: .leading) {
            Text(m.title.isEmpty ? "Paroles" : m.title).font(.bulle(size: 13, weight: .semibold))
            ScrollView {
                Text(words.v.isEmpty ? "L'app Musique ne donne pas de paroles pour ce morceau. Spotify n'en donne jamais aux autres apps." : words.v).font(.bulle(size: 13)).frame(
                    maxWidth: .infinity, alignment: .leading)
            }
        }
            .task(id: m.title) { words.v = ""; if m.app == "Music", !m.title.isEmpty { Run.script("tell application \"Music\" to return lyrics of current track") { words.v = $0?.stringValue ?? "" } } }
    }
}
private struct CardTile: View {
    @ObservedObject var cards = Cards.shared
    @StateObject var back = Box(false)
    @StateObject var i = Box(0)
    var body: some View {
        let l = cards.due.isEmpty ? cards.list : cards.due
        if l.isEmpty { Button("Créer des fiches…") { Cards.show() } } else {
            let c = l[i.v % l.count]
            VStack(spacing: 8) {
                Button {
                    withAnimation(Motion.spring(0.35)) { back.v.toggle() }
                } label: {
                    Text(back.v ? c.back : c.front).font(.bulle(size: 15, weight: .medium)).multilineTextAlignment(.center).minimumScaleFactor(0.5).frame(maxWidth: .infinity, maxHeight: .infinity)
                }.buttonStyle(.plain)
                HStack {
                    Text(back.v ? "réponse" : c.deck).font(.bulle(size: 10)).opacity(0.6); Spacer()
                    if back.v {
                        Button("À revoir") {
                            cards.grade(c.id, false); back.v = false; i.v += 1
                        }
                        Button("Su") {
                            cards.grade(c.id, true); back.v = false; i.v += 1
                        }
                    }
                }.font(.bulle(size: 11)).buttonStyle(PressStyle())
            }
        }
    }
}
private struct FolderTile: View {
    var path: String
    @ObservedObject var s = Status.shared
    var body: some View {
        let u = URL(fileURLWithPath: path), k: Set<URLResourceKey> = [.contentModificationDateKey]
        let l = ((try? FileManager.default.contentsOfDirectory(at: u, includingPropertiesForKeys: Array(k), options: .skipsHiddenFiles)) ?? []).map {
            ($0, (try? $0.resourceValues(forKeys: k).contentModificationDate) ?? .distantPast)
        }.sorted { $0.1 > $1.1 }.prefix(24).map(\.0)
        ScrollView(showsIndicators: false) { LazyVGrid(columns: [GridItem(.adaptive(minimum: 62))], spacing: 8) { ForEach(l, id: \.self) { f in
            VStack(spacing: 3) { Image(nsImage: NSWorkspace.shared.icon(forFile: f.path)).resizable().frame(width: 36, height: 36); Text(f.lastPathComponent).font(.bulle(size: 9.5)).lineLimit(2).multilineTextAlignment(.center) }
                .contentShape(.rect).onTapGesture { NSWorkspace.shared.open(f) }.onDrag { NSItemProvider(object: f as NSURL) }.accessibilityAddTraits(.isButton)
        } } }
    }
}
private struct FileTile: View {
    var path: String
    @StateObject var text = Box("")
    @StateObject var watch = Box<DispatchSourceFileSystemObject?>(nil)
    var body: some View {
        ScrollView { Text(text.v.isEmpty ? "Fichier vide ou introuvable" : text.v).font(.bulle(size: 12)).frame(maxWidth: .infinity, alignment: .leading) }.onAppear(perform: start).onChange(of: path)
        { start() }.onDisappear {
            watch.v?.cancel(); watch.v = nil
        }
    }
    private func start() {
        watch.v?.cancel()
        text.v = String(((try? String(contentsOfFile: path, encoding: .utf8)) ?? "").prefix(20_000))
        let fd = Darwin.open(path, O_EVTONLY)
        guard fd >= 0 else { return }
        let s = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: [.write, .delete, .rename], queue: .main)
        s.setEventHandler { DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { start() } }       // un éditeur remplace souvent le fichier : on le rouvre
        s.setCancelHandler { Darwin.close(fd) }
        s.resume()
        watch.v = s
    }
}
private struct WebTile: NSViewRepresentable {
    var url: URL, hour: Int
    final class Memory { var hour = -1; var url: URL? }
    func makeCoordinator() -> Memory { Memory() }
    func makeNSView(context: Context) -> WKWebView { let c = WKWebViewConfiguration(); c.websiteDataStore = .nonPersistent(); let v = WKWebView(frame: .zero, configuration: c); v.pageZoom = 0.7; return v }
    func updateNSView(_ v: WKWebView, context: Context) {
        let m = context.coordinator; if m.hour != hour || m.url != url { m.hour = hour; m.url = url; Journal.note("Réseau", "\(url.host() ?? "?") : page d'un widget"); v.load(URLRequest(url: url)) }
    }
}

enum GitHub {
    static func lines(_ repo: String) async -> [String]? {
        guard repo.wholeMatch(of: /[\w.-]+\/[\w.-]+/) != nil else { return ["Écris propriétaire/nom"] }
        func get(_ path: String) async -> [[String: Any]]? {
            if let u = URL(string: "https://api.github.com/repos/\(repo)/\(path)"), let j = await Web.json(u, "dépôt GitHub") as? [[String: Any]] { return j }
            guard !Web.blocked, let gh = ["/opt/homebrew/bin/gh", "/usr/local/bin/gh"].first(where: FileManager.default.isExecutableFile), let t = await Sh.text(gh, ["api", "repos/\(repo)/\(path)"]) else { return nil }
            return try? JSONSerialization.jsonObject(with: Data(t.utf8)) as? [[String: Any]]
        }
        guard let c = await get("commits?per_page=4") else { return nil }
        let i = await get("issues?state=open&per_page=4") ?? []
        return c.compactMap { (($0["commit"] as? [String: Any])?["message"] as? String)?.split(separator: "\n").first.map { "• " + $0 } }
            + (i.isEmpty ? ["Aucune tâche ouverte"] : ["Tâches ouvertes :"] + i.compactMap { ($0["title"] as? String).map { "○ " + $0 } })
    }
}

enum Disk {
    static func space(_ path: String = NSHomeDirectory()) -> (free: Double, total: Double) {
        let v = try? URL(fileURLWithPath: path).resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeAvailableCapacityKey, .volumeTotalCapacityKey])
        let a = Double(v?.volumeAvailableCapacityForImportantUsage ?? 0)
        return (a > 0 ? a : Double(v?.volumeAvailableCapacity ?? 0), Double(v?.volumeTotalCapacity ?? 0))
    }
}

// MARK: - Galerie

enum Gallery {
    static func show() { ToolWindow.show("Galerie de widgets", CGSize(width: 640, height: 620)) { GalleryView() } }
}
private struct GalleryView: View {
    @StateObject private var q = Box("")
    var body: some View {
        VStack {
            TextField("Rechercher un widget", text: $q.v).textFieldStyle(.roundedBorder)
            ScrollView { LazyVGrid(columns: [GridItem(.adaptive(minimum: 180), spacing: 12)], spacing: 12) {
                Button { Widgets.shared.choose() } label: { cell("photo.badge.plus", "Image, GIF ou vidéo") }.buttonStyle(PressStyle())
                ForEach(Tile.all.filter { q.v.isEmpty || LauncherModel.fold($0.name).contains(LauncherModel.fold(q.v)) }) { t in
                    Button { if t.id == "compose" { MakerView.show(nil); return }; Widgets.shared.addTile(t.id); Toast.show("plus.circle.fill", "\(t.name) ajouté au bureau", seconds: 2) } label: {
                        VStack(spacing: 6) {
                            // Aperçu réel pour ce qui se calcule sur place ; les autres ne se connectent qu'une fois ajoutés.
                                if ["horloge", "villes", "lune", "citation", "mot", "formule", "disque", "progression", "eau", "compteur", "habitudes"].contains(t.id) {
                                    TileView(kind: t.id, text: t.standard).frame(width: t.size.width, height: t.size.height).scaleEffect(min(170 / t.size.width, 82 / t.size.height)).frame(
                                        width: 170, height: 84
                                    ).allowsHitTesting(false)
                                }
                            else { Image(systemName: t.symbol).font(.bulle(size: 30)).frame(width: 170, height: 84) }
                            Text(tr(t.name)).font(.bulle(size: 12, weight: .medium))
                        }.padding(8).frame(maxWidth: .infinity).tile(16)
                    }.buttonStyle(PressStyle())
                }
            } }
        }
    }
    private func cell(_ s: String, _ t: String) -> some View {
        VStack(spacing: 6) {
            Image(systemName: s).font(.bulle(size: 30)).frame(width: 170, height: 84); Text(tr(t)).font(.bulle(size: 12, weight: .medium))
        }.padding(8).frame(maxWidth: .infinity).tile(16)
    }
}
