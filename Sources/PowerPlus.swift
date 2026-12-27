import AppKit
import Charts
import IOKit
import IOKit.ps
import SwiftUI

let powerOptions = OptGroup(name: "Batterie", symbol: "battery.75percent", list: [
    num("power.low1", "Première alerte de batterie", "", 20, 5...60, 5, "%"),
    num("power.low2", "Deuxième alerte", "", 10, 2...40, 1, "%"),
    num("power.high", "Rappel pour débrancher", "100 : jamais.", 80, 50...100, 5, "%"),
    tog("power.clock", "Afficher l'heure de fin plutôt que la durée"),
    tog("power.fast", "Alerte si la batterie baisse anormalement vite", "Au moins deux fois ta vitesse habituelle pendant 15 minutes."),
    tog("power.heat", "Alerte si le Mac chauffe pendant la charge"),
    tog("power.weak", "Alerte si le chargeur est trop faible", "La batterie baisse alors que le Mac est branché."),
    num("power.class", "Rappel pour brancher avant un événement", "Si la batterie est sous 50 %. 0 : jamais.", 0, 0...180, 15, "min avant"),
    num("power.btLow", "Couper le Bluetooth sous", "0 : jamais. Coupe aussi la souris et le casque.", 0, 0...50, 5, "%"),
    num("power.dimLow", "Baisser la luminosité sous", "0 : jamais.", 0, 0...50, 5, "%"),
    num("power.dimTo", "Luminosité dans ce cas", "", 40, 10...90, 5, "%"),
    tog("power.pauseWidgets", "Mettre les GIF en pause quand la batterie est faible", "", true),
    num("power.pauseAt", "Batterie faible à partir de", "", 20, 5...80, 5, "%"),
    rows("power.hours", "Mode économie selon l'heure", "Une plage par ligne : 22:00-07:00. macOS demande ton mot de passe à chaque changement."),
    tog("power.green", "Signaler les moments où l'électricité est peu carbonée", "Lit le CO2 du réseau de métropole chez RTE toutes les heures, quand le Mac est branché."),
    num("power.greenAt", "Seuil peu carboné", "", 25, 5...200, 5, "g/kWh"),
    num("power.airpods", "Alerte de batterie des accessoires", "AirPods, souris, clavier. 0 : jamais.", 15, 0...50, 5, "%"),
    pick("power.style", "Icône de batterie", "", ["Icône de macOS", "Pourcentage dans l'icône", "Anneau", "Seulement le pourcentage"], then: { Style.reload() }),
    tog("power.plugAnim", "Message discret au branchement", "", true),
    tog("power.plugSound", "Son au branchement"),
    tog("power.week", "Bilan de batterie le dimanche soir"),
    tog("power.greedy", "Prévenir quand une app consomme beaucoup en arrière-plan", "Après dix minutes de suite, une fois toutes les trois heures par app.", true),
    num("power.greedyW", "Beaucoup, à partir de", "", 5, 1...40, 1, "W"),
    rows("power.greedySkip", "Apps à ne pas signaler", "Un nom d'app par ligne."),
        rows(
            "power.freeze", "Suspendre ces apps sur batterie",
            "Un nom d'app par ligne. Suspendues dès qu'elles passent en arrière-plan, réveillées quand tu y reviens. N'y mets ni musique, ni messagerie, ni app en train d'enregistrer.", "",
            then: { Freeze.update() })
])

/// Mesures gardées 30 jours sur ce Mac.
final class Energy: ObservableObject {
    static let shared = Energy()
    struct Rec: Codable, Equatable { var t = 0.0, p = 0, w = 0.0, c = false, o = false }
    struct Day: Codable, Equatable, Identifiable { var day = "", used = 0.0, mac = 0.0, battery = 0.0, mains = 0.0, screen = 0.0, low = 100, high = 0, cycles = 0, health = 0; var id: String { day } }
    private struct File: Codable { var recs: [Rec] = [], days: [Day] = [] }
    @Published private(set) var recs: [Rec] = []
    @Published private(set) var days: [Day] = []
    private static let file = Store.folder.appending(path: "batterie30.json")
    private var last: Date?, lastSave = Date.distantPast, plugged: Bool?
    private var screenSince: Double {
        get { UserDefaults.standard.double(forKey: "ecranDepuisCharge") } set { UserDefaults.standard.set(newValue, forKey: "ecranDepuisCharge") } }

    func start() {
        DispatchQueue.global(qos: .utility).async {
            let f = (try? Data(contentsOf: Self.file)).map { Loose.one($0, like: File()) } ?? File()
            DispatchQueue.main.async { self.recs = f.recs + self.recs; self.days = f.days }
        }
        Freeze.recover()
    }
    static let stamp: DateFormatter = { let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd"; return f }()
    /// Garde un point par 5 minutes pendant deux jours, puis un par heure pendant un mois.
    static func thin(_ l: [Rec], now: Double) -> [Rec] {
        var hour = -1
        return l.filter { r in let age = now - r.t; if age > 30 * 86400 { return false }; if age < 2 * 86400 { return true }; let h = Int(r.t / 3600); if h == hour { return false }; hour = h; return true }
    }
    static func screenOn() -> Bool { CGDisplayIsAsleep(CGMainDisplayID()) == 0 }

    func minute() {
        let p = Power.shared, now = Date()
        guard let pc = p.percent else { return }
        let dt = last.map { now.timeIntervalSince($0) } ?? 0
        last = now
        let key = Self.stamp.string(from: now)
        if dt > 0, dt < 300 {
            var d = days.last?.day == key ? days.last! : Day(day: key)
            let h = dt / 3600, load = Hardware.load ?? max(0, -p.watts)
            if !p.plugged { d.used += max(0, -p.watts) * h; d.battery += dt / 60 } else { d.mains += dt / 60 }
            d.mac += load * h
            if Self.screenOn() { d.screen += dt / 60; if !p.plugged { screenSince += dt / 60 } }
            d.low = min(d.low, pc); d.high = max(d.high, pc); d.cycles = p.cycles ?? d.cycles; d.health = Hardware.health ?? d.health
            if days.last?.day == key { days[days.count - 1] = d } else { days = Array((days + [d]).suffix(400)) }
        }
        if now.timeIntervalSince1970 - (recs.last?.t ?? 0) >= 290 { recs = Self.thin(recs + [Rec(t: now.timeIntervalSince1970, p: pc, w: p.watts, c: p.charging, o: p.plugged)], now: now.timeIntervalSince1970) }
        if now.timeIntervalSince(lastSave) > 1500 { save() }
        Alerts2.check(p, pc, now)
    }
    func save() { lastSave = Date(); let f = File(recs: recs, days: days); DispatchQueue.global(qos: .utility).async { if let d = try? JSONEncoder().encode(f) { try? d.write(to: Self.file, options: .atomic) } } }
    func plug(_ on: Bool) {
        defer { plugged = on; Freeze.update() }
        guard let before = plugged, before != on else { return }
        if on { screenSince = 0 }
        if opt("power.plugAnim") {
            let p = Power.shared
            Toast.show(
                on ? "powerplug.fill" : "battery.75percent", on ? "Branché\(Hardware.adapter.map { ", \($0.watts) W" } ?? "") · \(p.percent ?? 0) %" : "Sur batterie · \(p.percent ?? 0) %",
                level: Float(p.percent ?? 0) / 100, seconds: 2)
        }
        if opt("power.plugSound"), !Countdown.silent { NSSound(named: on ? "Submarine" : "Pop")?.play() }
    }

    /// Pourcentage perdu par heure sur batterie, depuis `hours` heures.
    static func drain(_ l: [Rec], from: Double) -> Double? {
        var lost = 0.0, time = 0.0
        for (a, b) in zip(l, l.dropFirst()) where a.t >= from && !a.o && !b.o && b.t - a.t < 1200 && b.p <= a.p { lost += Double(a.p - b.p); time += b.t - a.t }
        return time > 600 ? lost / time * 3600 : nil
    }
    /// Droite des capacités relevées, prolongée d'un an.
    static func forecast(_ d: [Day]) -> Int? {
        let l = d.enumerated().filter { $0.element.health > 0 }
        guard l.count >= 30, let f = Science.Stats.fit(l.map { Double($0.offset) }, l.map { Double($0.element.health) }) else { return nil }
        return Int(max(0, min(100, f.a * Double(d.count + 365) + f.b)))
    }
    static func csv(_ r: [Rec], _ d: [Day]) -> String {
        func n(_ v: Double) -> String { String(format: "%.2f", v).replacingOccurrences(of: ".", with: ",") }
        let f = DateFormatter(); f.dateFormat = "dd/MM/yyyy HH:mm"
        return "Jour;Wh tirés de la batterie;Wh du Mac;Minutes sur batterie;Minutes sur secteur;Minutes écran allumé;Minimum %;Maximum %;Cycles;Capacité %\n"
            + d.map { "\($0.day);\(n($0.used));\(n($0.mac));\(Int($0.battery));\(Int($0.mains));\(Int($0.screen));\($0.low);\($0.high);\($0.cycles);\($0.health)" }.joined(separator: "\n")
            + "\n\nDate;Batterie %;Puissance W;En charge;Branché\n"
            + r.map { "\(f.string(from: Date(timeIntervalSince1970: $0.t)));\($0.p);\(n($0.w));\($0.c ? 1 : 0);\($0.o ? 1 : 0)" }.joined(separator: "\n")
    }
    var screenSinceCharge: Int { Int(screenSince) }
}

enum Hardware {
    private static func props() -> [String: Any] {
        let s = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery")); guard s != 0 else { return [:] }; defer { IOObjectRelease(s) }
        var d: Unmanaged<CFMutableDictionary>?
        return IORegistryEntryCreateCFProperties(s, &d, kCFAllocatorDefault, 0) == KERN_SUCCESS ? d?.takeRetainedValue() as? [String: Any] ?? [:] : [:]
    }
    /// Puissance consommée par tout le Mac, en watts.
    static var load: Double? { ((props()["PowerTelemetryData"] as? [String: Any])?["SystemLoad"] as? NSNumber).map { $0.doubleValue / 1000 }.flatMap { $0 > 0 && $0 < 400 ? $0 : nil } }
    static var health: Int? {
        let p = props(), b = p["BatteryData"] as? [String: Any]
        guard let design = (p["DesignCapacity"] ?? b?["DesignCapacity"]) as? NSNumber, design.doubleValue > 0, let now = (p["AppleRawMaxCapacity"] ?? p["NominalChargeCapacity"]) as? NSNumber else { return nil }
        return min(100, Int(near: (now.doubleValue / design.doubleValue * 100).rounded()))
    }
    static var temperature: Double? { (props()["Temperature"] as? NSNumber).map { $0.doubleValue / 100 }.flatMap { $0 > 0 && $0 < 90 ? $0 : nil } }
    static var adapter: (watts: Int, name: String)? {
        guard let d = IOPSCopyExternalPowerAdapterDetails()?.takeRetainedValue() as? [String: Any], let w = d[kIOPSPowerAdapterWattsKey] as? Int else { return nil }
        return (w, (d["Name"] as? String ?? d["Description"] as? String ?? "Chargeur").trimmingCharacters(in: .whitespaces))
    }
}

private enum Alerts2 {
    private static var said: [String: Date] = [:], hours: Bool?, dimmed: Float?, lastGreen = Date.distantPast, green = false
    private static func say(_ k: String, every: Double, _ s: String, _ t: String) { if Date().timeIntervalSince(said[k] ?? .distantPast) > every { said[k] = Date(); Toast.show(s, t, seconds: 8) } }
    static func check(_ p: Power, _ pc: Int, _ now: Date) {
        let e = Energy.shared
        if opt("power.fast"), !p.plugged, let fast = Energy.drain(e.recs, from: now.timeIntervalSince1970 - 1200), let usual = Energy.drain(e.recs, from: 0), usual > 1, fast > 2 * usual {
            say("vite", every: 3600, "bolt.trianglebadge.exclamationmark", "La batterie baisse de \(Int(fast)) % par heure, contre \(Int(usual)) d'habitude")
        }
        if opt("power.heat"), p.charging, let t = Hardware.temperature, t >= 38 { say("chaud", every: 3600, "thermometer.high", "Batterie à \(Int(t)) °C pendant la charge") }
        if opt("power.weak"), p.plugged, !p.charging, p.watts < -1 { say("faible", every: 7200, "powerplug", "Le chargeur ne suffit pas : la batterie baisse quand même") }
        let ahead = optN("power.class")
        if ahead > 0, !p.plugged, pc < 50, let n = Agenda.shared.next, n.start > now, n.start.timeIntervalSince(now) < ahead * 60 { say("cours" + n.title, every: 86400, "powerplug", "« \(n.title) » approche et la batterie est à \(pc) %") }
        let bt = optI("power.btLow")
        if bt > 0, !p.plugged, pc <= bt, Status.shared.bluetooth, Date().timeIntervalSince(said["bt"] ?? .distantPast) > 3600 {
            said["bt"] = Date(); Status.shared.toggleBluetooth(); Toast.show("dot.radiowaves.left.and.right", "Bluetooth coupé pour économiser la batterie")
        }
        let dim = optI("power.dimLow"), to = Float(optN("power.dimTo") / 100)
        if dim > 0, !p.plugged, pc <= dim, dimmed == nil, let b = Private.brightness, b > to { dimmed = b; Status.shared.setBrightness(to) } else if p.plugged, let b = dimmed { dimmed = nil; Status.shared.setBrightness(b) }
        let l = optL("power.hours").compactMap(range)
        if !l.isEmpty {
            let m = Calendar.current.component(.hour, from: now) * 60 + Calendar.current.component(.minute, from: now), want = l.contains { inside(m, $0) }
            if want != hours { hours = want; if want != p.lowPower { p.toggleLowPower() } }
        }
        if opt("power.green"), p.plugged, now.timeIntervalSince(lastGreen) > 3600 {
            lastGreen = now
            Task { @MainActor in
                if let g = await RTE.co2() {
                    let good = Double(g) <= optN("power.greenAt")
                    if good, !green, pc < 90 { Toast.show("leaf.fill", "Électricité peu carbonée en ce moment (\(g) g/kWh) : c'est le bon moment pour charger", seconds: 7) }; green = good
                }
            }
        }
        let acc = optI("power.airpods")
        if acc > 0 { for d in Bluetooth.shared.devices where d.connected { if let v = d.levels.min(), v <= acc { say("acc" + d.id, every: 10800, d.symbol, "\(d.name) : \(v) %") } } }
        if opt("power.week"), Calendar.current.component(.weekday, from: now) == 1, Calendar.current.component(.hour, from: now) == 19 {
            say("semaine", every: 86400 * 2, "chart.bar", "Ton bilan de batterie est prêt : cherche « Bilan de la batterie »")
        }
    }
    static func range(_ s: String) -> (Int, Int)? {
        let p = s.split(separator: "-").compactMap { x -> Int? in
            let h = x.split(whereSeparator: { ":h".contains($0) }).compactMap { Int($0.trimmingCharacters(in: .whitespaces)) }; return h.first.flatMap { a in let b = h.count > 1 ? h[1] : 0; return (0...24).contains(a) && (0...59).contains(b) ? a * 60 + b : nil }
        }; return p.count == 2 ? (p[0], p[1]) : nil
    }
    static func inside(_ m: Int, _ r: (Int, Int)) -> Bool { r.0 <= r.1 ? m >= r.0 && m < r.1 : m >= r.0 || m < r.1 }
}
/// Plages horaires partagées par les autres thèmes.
enum Hours {
    static func now(_ l: [String], _ d: Date = Date()) -> Bool {
        let m = Calendar.current.component(.hour, from: d) * 60 + Calendar.current.component(.minute, from: d); return l.compactMap(Alerts2.range).contains { Alerts2.inside(m, $0) }
    }
}

enum RTE {
    /// Dernière valeur connue pour la France métropolitaine, en g/kWh.
    static func co2() async -> Int? {
        guard
            let u = Web.url(
                "https://odre.opendatasoft.com/api/explore/v2.1/catalog/datasets/eco2mix-national-tr/records",
                ["where": "taux_co2 is not null", "order_by": "date_heure desc", "limit": "1", "select": "date_heure,taux_co2"]), let j = await Web.json(u, "CO2 de l'électricité") as? [String: Any]
        else { return nil }
        return (j["results"] as? [[String: Any]])?.first?["taux_co2"] as? Int
    }
}

/// Met en pause des programmes choisis, sur batterie. Un programme suspendu ne calcule plus rien.
enum Freeze {
    private static var asleep: Set<pid_t> = []
    static func update(_ front: NSRunningApplication? = NSWorkspace.shared.frontmostApplication) {
        let names = Set(optL("power.freeze").map(LauncherModel.fold)), on = !names.isEmpty && !Power.shared.plugged
        guard on || !asleep.isEmpty else { return }
        for a in NSWorkspace.shared.runningApplications where a.activationPolicy == .regular && a.processIdentifier != getpid() {
            let p = a.processIdentifier, want = on && a != front && names.contains(LauncherModel.fold(a.localizedName ?? ""))
            if want, !asleep.contains(p) { if kill(p, SIGSTOP) == 0 { asleep.insert(p) } } else if !want, asleep.contains(p) { wake(p) }
        }
        UserDefaults.standard.set(asleep.map(Int.init), forKey: "appsSuspendues")
    }
    private static func wake(_ p: pid_t) { kill(p, SIGCONT); asleep.remove(p) }
    static func activated(_ a: NSRunningApplication) { if asleep.contains(a.processIdentifier) { wake(a.processIdentifier) }; update(a) }
    static func all() { asleep.forEach { kill($0, SIGCONT) }; asleep = []; UserDefaults.standard.removeObject(forKey: "appsSuspendues") }
    /// Bulle a pu s'arrêter sans réveiller les apps : on le fait au démarrage.
    static func recover() {
        for p in UserDefaults.standard.array(forKey: "appsSuspendues") as? [Int] ?? [] where NSRunningApplication(processIdentifier: pid_t(p)) != nil { kill(pid_t(p), SIGCONT) }
        UserDefaults.standard.removeObject(forKey: "appsSuspendues")
    }
}

// MARK: - Vues

struct BatteryMore: View {
    @ObservedObject private var e = Energy.shared
    @ObservedObject private var p = Power.shared
    @StateObject private var live = Box<[(Date, Double)]>([])
    private let tick = Timer.publish(every: 2, on: .main, in: .common).autoconnect()
    var body: some View {
        let today = e.days.last
        VStack(alignment: .leading, spacing: 8) {
            if let a = Hardware.adapter { row("powerplug", a.name, "\(a.watts) W au maximum") }
            if let t = Hardware.temperature { row("thermometer.medium", "Température de la batterie", String(format: "%.1f °C", t).replacingOccurrences(of: ".", with: ",")) }
            if let d = today { row("bolt", "Aujourd'hui", "\(Fmt.n(d.mac, 3)) Wh, soit \(Fmt.n(d.mac / 1000 * optN("calc.kwh") * 100, 2)) centimes et \(Fmt.n(d.mac / 1000 * optN("calc.co2"), 2)) g de CO2") }
            row("display", "Écran allumé depuis la dernière charge", Fmt.hm(e.screenSinceCharge))
            Text("Puissance en direct").font(.bulle(size: 12, weight: .semibold)).opacity(0.75)
            Chart(Array(live.v.enumerated()), id: \.offset) { LineMark(x: .value("t", $0.element.0), y: .value("W", $0.element.1)) }.frame(height: 80).chartXAxis(.hidden)
            Button("Quelle app vide la batterie ?") { HungryView.show() }.buttonStyle(PressStyle()).font(.bulle(size: 12, weight: .semibold)).frame(maxWidth: .infinity).frame(height: 34).tile(14)
            Button("Bilan complet sur 30 jours") { BatteryReport.show() }.buttonStyle(PressStyle()).font(.bulle(size: 12, weight: .semibold)).frame(maxWidth: .infinity).frame(height: 34).tile(14)
        }.onReceive(tick) { d in live.v = Array((live.v + [(d, Hardware.load ?? abs(p.watts))]).suffix(60)) }
    }
    private func row(_ s: String, _ n: String, _ v: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: s).frame(width: 24)
            VStack(alignment: .leading, spacing: 1) {
                Text(n).font(.bulle(size: 11)).opacity(0.75); Text(v).font(.bulle(size: 13, weight: .semibold))
            }; Spacer(minLength: 0)
        }.padding(9).tile(14)
    }
}
struct BatteryReport: View {
    @ObservedObject private var e = Energy.shared
    static func show() { ToolWindow.show("Bilan de la batterie", CGSize(width: 680, height: 620)) { BatteryReport() } }
    var body: some View {
        let l = e.days.suffix(30), week = Array(e.days.suffix(7)), wh = week.map(\.mac).reduce(0, +)
        ScrollView { VStack(alignment: .leading, spacing: 14) {
            if l.count < 2 { Text("Les mesures commencent aujourd'hui. Reviens demain pour comparer.").foregroundStyle(.secondary) }
            Text("Niveau sur 30 jours").font(.headline)
            Chart(e.recs, id: \.t) { LineMark(x: .value("Date", Date(timeIntervalSince1970: $0.t)), y: .value("%", $0.p)) }.frame(height: 130)
            Text("Énergie du Mac par jour, en Wh").font(.headline)
            Chart(Array(l)) { BarMark(x: .value("Jour", String($0.day.suffix(5))), y: .value("Wh", $0.mac)) }.frame(height: 110)
                Text(
                    "7 derniers jours : \(Fmt.n(wh)) Wh, \(Fmt.n(wh / 1000 * optN("calc.kwh"), 2)) €, \(Fmt.n(wh / 1000 * optN("calc.co2"), 3)) g de CO2. Sur batterie \(Fmt.hm(Int(week.map(\.battery).reduce(0, +)))), sur secteur \(Fmt.hm(Int(week.map(\.mains).reduce(0, +))))."
                )
            if let a = week.first?.cycles, let b = week.last?.cycles, week.count > 1 { Text("Cycles : \(b), dont \(b - a) cette semaine.") }
            if let h = e.days.last?.health, h > 0 { Text("Capacité : \(h) % de l'origine. " + (Energy.forecast(e.days).map { "Au même rythme : environ \($0) % dans un an." } ?? "Il faut 30 jours de mesures pour une prévision.")) }
            if e.days.count > 1 { let a = e.days[e.days.count - 2], b = e.days[e.days.count - 1]; Grid2(a: a, b: b) }
            Text("Conseils").font(.headline); ForEach(Self.advice(e.days, Hardware.temperature), id: \.self) { Text("• " + $0) }
            Button("Exporter en CSV…") { if let u = AskMore.save("Batterie.csv") { try? Data(("\u{FEFF}" + Energy.csv(e.recs, e.days)).utf8).write(to: u) } }
        }.frame(maxWidth: .infinity, alignment: .leading) }
    }
    private struct Grid2: View {
        let a, b: Energy.Day
        var body: some View {
            Grid(alignment: .leading, horizontalSpacing: 26) {
                GridRow {
                    Text(""); Text("Hier").bold(); Text("Aujourd'hui").bold()
                }; line("Énergie", "\(Fmt.n(a.mac, 3)) Wh", "\(Fmt.n(b.mac, 3)) Wh"); line("Écran allumé", Fmt.hm(Int(a.screen)), Fmt.hm(Int(b.screen)))
                line("Sur batterie", Fmt.hm(Int(a.battery)), Fmt.hm(Int(b.battery))); line("Minimum", "\(a.low) %", "\(b.low) %")
            }
        }
        private func line(_ n: String, _ x: String, _ y: String) -> some View { GridRow { Text(n); Text(x); Text(y) } } }
    static func advice(_ d: [Energy.Day], _ t: Double?) -> [String] {
        var out: [String] = []; let w = d.suffix(7), mains = w.map(\.mains).reduce(0, +), all = mains + w.map(\.battery).reduce(0, +)
        if all > 600, mains / all > 0.85, w.map(\.high).max() == 100 { out.append("Le Mac reste presque toujours branché à 100 %. La limite de charge de macOS (Réglages > Batterie) ménage la batterie.") }
        if w.filter({ $0.low <= 10 }).count >= 3 { out.append("La batterie est descendue sous 10 % plusieurs fois cette semaine. La recharger plus tôt l'use moins.") }
        if let t, t > 35 { out.append("La batterie est à \(Int(t)) °C. Évite de charger le Mac sur un lit ou au soleil.") }
        return out.isEmpty ? ["Rien à changer : ton usage est bon pour la batterie."] : out
    }
}
/// Batterie près de l'heure, au style choisi.
struct BatteryMark: View {
    @ObservedObject private var p = Power.shared
    var tint: Color
    var body: some View {
        let v = p.percent ?? 0
        switch optI("power.style") {
        case 1:
            ZStack {
                RoundedRectangle(cornerRadius: 4).fill(tint.opacity(0.25))
                GeometryReader { g in RoundedRectangle(cornerRadius: 4).fill(tint.opacity(0.85)).frame(width: g.size.width * CGFloat(v) / 100) }
                Text("\(v)").font(.bulle(size: 10, weight: .bold)).foregroundStyle(v > 45 ? (Look.light ? Color.white : .black) : tint)
            }.frame(width: 28, height: 15)
        case 2:
            ZStack {
                Circle().stroke(tint.opacity(0.25), lineWidth: 2.5)
                Circle().trim(from: 0, to: CGFloat(v) / 100).stroke(tint, style: .init(lineWidth: 2.5, lineCap: .round)).rotationEffect(.degrees(-90))
                Text("\(v)").font(.bulle(size: 9, weight: .bold))
            }.frame(width: 24, height: 24)
        case 3: Text("\(v) %").font(.bulle(size: 13, weight: .semibold)).monospacedDigit()
        default: Image(systemName: p.symbol)
        }
    }
}
var powerCommands: [Command] {
    [cmd("Bilan de la batterie", "chart.bar", "energie wh historique cycles sante") { BatteryReport.show() },
     cmd("CO2 de l'électricité en ce moment", "leaf", "rte carbone reseau") { Task { @MainActor in Toast.show("leaf", await RTE.co2().map { "\($0) g de CO2 par kWh en métropole, source RTE" } ?? "RTE n'a pas répondu", seconds: 6) } },
        cmd("Limiter la charge à 80 %", "battery.75percent", "batterie limite") {
            Run.settings("com.apple.Battery-Settings.extension"); Toast.show("battery.75percent", "macOS règle cette limite lui-même : bouton (i) à côté de « Charge »", seconds: 7)
        }
    ]
}
