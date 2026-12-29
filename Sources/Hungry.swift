import AppKit
import Darwin
import SwiftUI

// Énergie de chaque app, mesurée par le compteur du processeur, et ce qu'on peut y faire.

var hungryCommands: [Command] { [cmd("Apps qui vident la batterie", "bolt.batteryblock", "energie consommation gourmande watts autonomie") { HungryView.show() }] }

final class Hungry: ObservableObject {
    static let shared = Hungry()
    struct Use: Codable, Equatable { var day = "", app = "", wh = 0.0, battery = 0.0 }
    struct Row: Identifiable, Equatable { let app: String; var watts: Double, wh: Double, battery: Double; var id: String { app } }
    struct Mark: Hashable { let pid: pid_t, start: UInt64 }
    @Published private(set) var rows: [Row] = []
    @Published private(set) var fresh = false          // au moins un écart entre deux relevés
    let book = Stored<Use>("energie-apps", like: Use())
    private var last: [Mark: UInt64] = [:], at: Date?, today: [String: (wh: Double, battery: Double)] = [:], day = "", beats = 0, since: [String: Date] = [:], said: [String: Date] = [:]

    /// Le programme qui répond d'un autre : l'onglet de Chrome pour Chrome, le lecteur de Safari pour Safari.
    static let owner: (@convention(c) (pid_t) -> pid_t)? = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "responsibility_get_pid_responsible_for_pid").map { unsafeBitCast($0, to: (@convention(c) (pid_t) -> pid_t).self) }
    /// Compteurs de tes programmes. Ceux du système appartiennent à macOS, qui ne les montre pas.
    static func counters() -> [Mark: UInt64] {
        var ids = [pid_t](repeating: 0, count: 4096); let n = Int(proc_listallpids(&ids, Int32(ids.count * MemoryLayout<pid_t>.size)))
        var out: [Mark: UInt64] = [:]
        for p in ids.prefix(max(0, n)) where p > 0 {
            var r = rusage_info_v6()
            if withUnsafeMutablePointer(to: &r, { $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(p, RUSAGE_INFO_V6, $0) } }) == 0 { out[Mark(pid: p, start: r.ri_proc_start_abstime)] = r.ri_energy_nj }
        }
        return out
    }
    /// Un onglet de Chrome compte pour Chrome.
    static func name(_ p: pid_t) -> String {
        let o = owner?(p) ?? p, top = o > 0 ? o : p
        if let n = NSRunningApplication(processIdentifier: top)?.localizedName { return n }
        var b = [CChar](repeating: 0, count: 256); return proc_name(top, &b, 256) > 0 ? String(cString: b) : "Programme \(top)"
    }
    /// Joules dépensés par chaque programme entre deux relevés.
    static func spent(_ a: [Mark: UInt64], _ b: [Mark: UInt64]) -> [pid_t: Double] {
        Dictionary(b.compactMap { k, v in a[k].flatMap { v > $0 ? (k.pid, Double(v - $0) / 1e9) : nil } }) { $0 + $1 }
    }
    func sample() {
        let now = Date(), c = Self.counters(), key = Energy.stamp.string(from: now), plugged = Power.shared.plugged
        defer { last = c; at = now }
        if day != key { if !day.isEmpty { store() }; day = key; today = Dictionary(book.list.filter { $0.day == key }.map { ($0.app, ($0.wh, $0.battery)) }) { a, _ in a } }
        guard let at, case let dt = now.timeIntervalSince(at), dt > 1, dt < 400 else { if rows.isEmpty { list([:], 1) }; return }
        var w: [String: Double] = [:]
        for (p, j) in Self.spent(last, c) { w[Self.name(p), default: 0] += j }
        for (n, j) in w { let o = today[n] ?? (0, 0); today[n] = (o.wh + j / 3600, o.battery + (plugged ? 0 : j / 3600)) }
        fresh = true; list(w, dt); warn(now)
    }
    private func list(_ w: [String: Double], _ dt: Double) {
        rows = today.map { Row(app: $0.key, watts: (w[$0.key] ?? 0) / dt, wh: $0.value.wh, battery: $0.value.battery) }.filter { $0.watts > 0.005 || $0.wh > 0.01 }.sorted { ($0.watts, $0.wh) > ($1.watts, $1.wh) }
    }
    static func minute() { let s = shared; s.sample(); s.beats += 1; if s.beats % 10 == 0 { s.store() } }
    private func store() {
        let l = today.map { Use(day: day, app: $0.key, wh: $0.value.wh, battery: $0.value.battery) }.filter { $0.wh > 0.02 }.sorted { $0.wh > $1.wh }.prefix(30)
        let days = Set(book.list.map(\.day).filter { $0 != day }).sorted().suffix(13)
        book.list = book.list.filter { days.contains($0.day) } + l
    }

    // MARK: Alerte

    /// Depuis quand chaque app dépasse la limite sans s'arrêter.
    static func track(_ s: [String: Date], _ r: [Row], _ limit: Double, _ now: Date) -> [String: Date] {
        Dictionary(r.filter { $0.watts >= limit }.map { ($0.app, s[$0.app] ?? now) }) { a, _ in a }
    }
    private func warn(_ now: Date) {
        guard opt("power.greedy") else { since = [:]; return }
        since = Self.track(since, rows, optN("power.greedyW"), now)
        let front = NSWorkspace.shared.frontmostApplication?.localizedName, skip = Set(optL("power.greedySkip").map(LauncherModel.fold))
        for (a, t) in since where now.timeIntervalSince(t) >= 600 && a != front && a != "Bulle" && !skip.contains(LauncherModel.fold(a)) && now.timeIntervalSince(said[a] ?? .distantPast) > 3 * 3600 {
            said[a] = now; let w = rows.first { $0.app == a }?.watts ?? 0
            Toast.show("bolt.trianglebadge.exclamationmark", "\(a) consomme \(Fmt.n(w, 1)) W depuis plus de dix minutes, sans être devant", seconds: 12, button: "Que faire ?") { HungryView.show() }
        }
    }
    /// Minutes gagnées si l'app s'arrêtait : même réserve, moins de puissance.
    static func gain(_ minutes: Int, _ total: Double, _ app: Double) -> Int { total > app + 0.5 && app > 0 ? Int(Double(minutes) * total / (total - app)) - minutes : 0 }
}

struct HungryView: View {
    @ObservedObject private var h = Hungry.shared
    @ObservedObject private var p = Power.shared
    @StateObject private var week = Box(false)
    private let tick = Timer.publish(every: 3, on: .main, in: .common).autoconnect()
    static func show() { Hungry.shared.sample(); DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { Hungry.shared.sample() }; ToolWindow.show("Apps qui vident la batterie", CGSize(width: 620, height: 600)) { HungryView() } }
    private func running(_ n: String) -> NSRunningApplication? { NSWorkspace.shared.runningApplications.first { $0.localizedName == n && $0.activationPolicy == .regular } }
    var body: some View {
        let load = Hardware.load ?? abs(p.watts), sum = h.rows.map(\.watts).reduce(0, +), top = h.rows.first { running($0.app) != nil && $0.watts > 1 }
        VStack(alignment: .leading, spacing: 12) {
            Picker("Période", selection: $week.v) { Text("Maintenant").tag(false); Text("7 jours").tag(true) }.pickerStyle(.segmented).labelsHidden()
            if !week.v {
                Text(h.fresh ? said(load, sum) : "Première mesure, encore quelques secondes…").foregroundStyle(.secondary)
                if let top { HStack { Image(systemName: "bolt.fill").foregroundStyle(.yellow); Text(worst(top, load)).fontWeight(.medium) }.padding(10).frame(maxWidth: .infinity, alignment: .leading).tile(14) }
                now
            } else {
                past
            }
            Text("Mesuré par le compteur d'énergie du processeur. L'écran, le Wi-Fi et les programmes de macOS n'y sont pas.").font(.caption).foregroundStyle(.secondary)
        }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).onReceive(tick) { _ in if !week.v { h.sample() } }
    }
    private func said(_ load: Double, _ sum: Double) -> String {
        load > 0.5 ? "Le Mac consomme \(Fmt.n(load, 1)) W, dont \(Fmt.n(min(sum, load), 1)) W pour tes apps. Le reste va à l'écran et à macOS." : "Tes apps consomment \(Fmt.n(sum, 1)) W."
    }
    private func worst(_ r: Hungry.Row, _ load: Double) -> String {
        let more = p.plugged ? 0 : p.minutes.map { Hungry.gain($0, load, r.watts) } ?? 0
        return "\(r.app) est la plus gourmande : \(Fmt.n(r.watts, 1)) W." + (more > 4 ? " Sans elle, environ \(Fmt.hm(more)) de plus." : "")
    }
    private var now: some View {
        let top = max(h.rows.first?.watts ?? 1, 0.1)
        return ScrollView { VStack(spacing: 6) { ForEach(h.rows.prefix(20)) { r in line(r.app, r.watts, top, h.fresh ? "\(Fmt.n(r.watts, 2)) W" : "…", "\(Fmt.n(r.wh, 2)) Wh aujourd'hui") } } }
    }
    @ViewBuilder private var past: some View {
        let l = total(), top = max(l.first?.1 ?? 1, 0.01)
        ScrollView { VStack(spacing: 6) { ForEach(l.prefix(20), id: \.0) { r in line(r.0, r.1, top, "\(Fmt.n(r.1, 2)) Wh", "dont \(Fmt.n(r.2, 2)) Wh sur batterie") } } }
        if l.isEmpty { Text("Les mesures commencent maintenant. Reviens plus tard.").foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity) }
    }
    private func total() -> [(String, Double, Double)] {
        let recent = h.book.list.filter { u in guard let d = Energy.stamp.date(from: u.day) else { return false }; return Date().timeIntervalSince(d) < 7 * 86_400 }
        var sum: [String: (Double, Double)] = [:]
        for u in recent { let o = sum[u.app] ?? (0, 0); sum[u.app] = (o.0 + u.wh, o.1 + u.battery) }
        return sum.map { ($0.key, $0.value.0, $0.value.1) }.sorted { $0.1 > $1.1 }
    }
    private func line(_ n: String, _ v: Double, _ top: Double, _ a: String, _ b: String) -> some View {
        let r = running(n), part = min(v / top, 1)
        return HStack(spacing: 10) {
            if let i = r?.icon { Image(nsImage: i).resizable().frame(width: 24, height: 24) } else { Image(systemName: "gearshape").frame(width: 24) }
            VStack(alignment: .leading, spacing: 3) {
                HStack { Text(n).lineLimit(1); Spacer(); Text(a).monospacedDigit() }
                ProgressView(value: part).tint(part > 0.6 ? Color.orange : Color.accentColor).accessibilityHidden(true)
                Text(b).font(.caption).foregroundStyle(.secondary)
            }
            Menu { acts(n, r) } label: { Image(systemName: "ellipsis.circle") }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().accessibilityLabel("Que faire de \(n)")
        }.padding(8).tile(12)
    }
    @ViewBuilder private func acts(_ n: String, _ r: NSRunningApplication?) -> some View {
        if let r {
            Button("Quitter \(n)") { r.terminate() }
            Button("Masquer") { r.hide() }
            if !optL("power.freeze").contains(n) { Button("Suspendre en arrière-plan sur batterie") { freeze(n) } }
        }
        Button("Ne plus me prévenir pour elle") { setOpt("power.greedySkip", (optL("power.greedySkip") + [n]).joined(separator: "\n")) }
        Button("Ouvrir le Moniteur d'activité") { NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Utilities/Activity Monitor.app")) }
    }
    private func freeze(_ n: String) {
        guard
            AskMore.confirm(
                "Suspendre \(n) sur batterie ?", "Dès qu'elle passe en arrière-plan, elle s'arrête net et reprend quand tu y reviens. À éviter pour la musique, les messages ou un téléchargement.",
                ok: "Suspendre")
        else { return }
        setOpt("power.freeze", (optL("power.freeze") + [n]).joined(separator: "\n")); Freeze.update()
    }
}
