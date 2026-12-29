import AppKit
import EventKit
import SwiftUI
import WebKit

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
    struct Place { let name: String; let lat, lon: Double; var zone = "" }
    struct Day { let date: Date; let low, high: Int; let symbol: String; let rain: Int }
    private static var places: [String: Place] = [:]
    static func place(_ city: String) async -> Place? {
        let q = (city.isEmpty ? Prefs.shared.city : city).trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return nil }
        if let p = places[q] { return p }
        guard let u = Web.url("https://geocoding-api.open-meteo.com/v1/search", ["name": q, "count": "1", "language": "fr"]), let r = await Web.json(u, "coordonnées d'une ville") as? [String: Any],
              let p = (r["results"] as? [[String: Any]])?.first, let la = p["latitude"] as? Double, let lo = p["longitude"] as? Double else { return nil }
        let out = Place(name: p["name"] as? String ?? q, lat: la, lon: lo, zone: p["timezone"] as? String ?? "")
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
