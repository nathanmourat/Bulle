import AppKit
import Charts
import SwiftUI

// Qualité de la connexion au fil de la journée.

var qualityCommands: [Command] { [cmd("Qualité de ma connexion", "waveform.path.ecg.rectangle", "heures difficiles latence pertes box operateur") { QualityView.show() }] }

struct LinkPoint: Codable, Equatable { var t = 0.0, ms = 0.0, jitter = 0.0, loss = 0.0, box = 0.0, boxLoss = 0.0 }

final class Quality: Stored<LinkPoint> {
    static let shared = Quality("qualite-reseau", like: LinkPoint())
    @Published private(set) var busy = false

    static func parse(_ s: String) -> (ms: Double, jitter: Double, loss: Double) {
        let loss = s.firstMatch(of: /([\d.]+)% packet loss/).flatMap { Double($0.1) } ?? 100, m = s.firstMatch(of: /= [\d.]+\/([\d.]+)\/[\d.]+\/([\d.]+) ms/)
        return (m.flatMap { Double($0.1) } ?? 0, m.flatMap { Double($0.2) } ?? 0, loss)
    }
    private static func ping(_ h: String) async -> (ms: Double, jitter: Double, loss: Double) {
        guard NetTools.valid(h) else { return (0, 0, 100) }
        return await withCheckedContinuation { c in Shell.run("/bin/sh", ["-c", "/sbin/ping -c 8 -i 0.25 -t 6 \(h); true"], timeout: 12) { c.resume(returning: parse(String(decoding: $0 ?? Data(), as: UTF8.self))) } }
    }
    private static func near(_ g: String?) async -> (ms: Double, jitter: Double, loss: Double)? { if let g { await ping(g) } else { nil } }
    /// 100 : rien à dire. Une perte de 5 % gêne déjà une visio, comme un délai de 150 ms.
    static func score(_ p: LinkPoint) -> Double { p.loss >= 100 ? 0 : max(0, min(100, 100 - p.loss * 6 - max(0, p.ms - 40) * 0.35 - max(0, p.jitter - 8) * 0.8)) }
    static func word(_ s: Double) -> String { s >= 75 ? "bonne" : s >= 45 ? "moyenne" : "mauvaise" }
    /// Heures en dessous de la moyenne acceptable, réunies quand elles se suivent : [(18, 20)] veut dire de 18 h à 20 h.
    static func hard(_ l: [LinkPoint], cal: Calendar = .current) -> [(from: Int, to: Int)] {
        let g = Dictionary(grouping: l) { cal.component(.hour, from: Date(timeIntervalSince1970: $0.t)) }
        let bad = g.filter { $0.value.count >= 3 && $0.value.map(score).reduce(0, +) / Double($0.value.count) < 65 }.keys.sorted()
        var out: [(from: Int, to: Int)] = []
        for h in bad { if let e = out.last, e.to == h { out[out.count - 1].to = h + 1 } else { out.append((h, h + 1)) } }
        return out
    }
    /// D'où vient la gêne : si la box répond mal elle aussi, c'est chez toi.
    static func cause(_ l: [LinkPoint]) -> String? {
        let b = l.filter { score($0) < 65 && $0.box > 0 }; guard b.count >= 3 else { return nil }
        let near = b.filter { $0.boxLoss > 5 || $0.box > 30 }.count
        return near * 2 > b.count
            ? "La box répond mal elle aussi à ces moments : le Wi-Fi est en cause. Rapproche-toi, passe en 5 GHz, ou branche un câble."
            : "La box répond bien à ces moments : la gêne vient de l'opérateur ou du site, pas de ton Wi-Fi."
    }
    static func minute() { if opt("net.quality"), Calendar.current.component(.minute, from: Date()) % 5 == 0 { Task { @MainActor in await shared.measure() } } }
    @MainActor func measure() async {
        guard !busy, !Bulle.Web.blocked, !NetWatch.shared.expensive else { return }; busy = true; defer { busy = false }
        let g: String? = await withCheckedContinuation { c in NetTools.gateway { c.resume(returning: $0) } }
        async let far = Self.ping("1.1.1.1"); async let near = Self.near(g)
        let (f, n) = (await far, await near), now = Date().timeIntervalSince1970
        list = list.filter { now - $0.t < 7 * 86_400 } + [LinkPoint(t: now, ms: f.ms, jitter: f.jitter, loss: f.loss, box: n?.ms ?? 0, boxLoss: n.map { $0.loss < 100 ? $0.loss : 0 } ?? 0)]
    }
}
struct QualityView: View {
    @ObservedObject private var q = Quality.shared
    @StateObject private var on = Box(opt("net.quality"))
    static func show() { ToolWindow.show("Qualité de ma connexion", CGSize(width: 660, height: 600)) { QualityView() } }
    var body: some View {
        let day = Calendar.current.startOfDay(for: Date()).timeIntervalSince1970, today = q.list.filter { $0.t >= day }, hard = Quality.hard(q.list)
        ScrollView { VStack(alignment: .leading, spacing: 14) {
            Toggle("Mesurer toutes les cinq minutes", isOn: Binding(get: { on.v }, set: { on.v = $0; setOpt("net.quality", $0); if $0 { Task { @MainActor in await q.measure() } } }))
            Text("Huit petits paquets vers ta box et vers 1.1.1.1, un serveur de Cloudflare. Rien sur un partage de connexion. Les mesures restent sept jours sur ce Mac.").font(.caption).foregroundStyle(.secondary)
            if let l = q.list.last {
                let s = Quality.score(l)
                    Label(
                        "Maintenant : \(Quality.word(s)). " + (l.loss >= 100 ? "Aucune réponse." : "\(Int(l.ms)) ms, \(Int(l.loss)) % de pertes."),
                        systemImage: s >= 75 ? "checkmark.circle.fill" : "exclamationmark.triangle.fill"
                    ).font(.headline).foregroundStyle(s >= 75 ? .green : s >= 45 ? .yellow : .red)
            } else { Text("Aucune mesure pour l'instant.").foregroundStyle(.secondary) }
            if today.count > 1 {
                Text("Délai aujourd'hui, en ms").font(.headline)
                    Chart(today, id: \.t) { p in
                        LineMark(x: .value("Heure", Date(timeIntervalSince1970: p.t)), y: .value("ms", p.ms))
                        if p.loss > 0 { PointMark(x: .value("Heure", Date(timeIntervalSince1970: p.t)), y: .value("ms", p.ms)).foregroundStyle(.red) }
                    }.frame(height: 130)
                Text("Un point rouge : des paquets perdus.").font(.caption).foregroundStyle(.secondary)
            }
            if !q.list.isEmpty {
                Text("Qualité selon l'heure, sur sept jours").font(.headline)
                    Chart(hours(), id: \.0) { h in BarMark(x: .value("Heure", h.0), y: .value("Qualité", h.1), width: .fixed(14)).foregroundStyle(h.1 >= 75 ? Color.green : h.1 >= 45 ? .yellow : .red)
                    }.chartXScale(domain: -0.5...23.5).chartYScale(domain: 0...100).frame(height: 120)
                Text(hard.isEmpty ? "Aucune heure difficile relevée." : "Heures difficiles : " + hard.map { "de \($0.from) h à \($0.to) h" }.joined(separator: ", ") + ".").fontWeight(.medium)
                if let c = Quality.cause(q.list) { Text(c) }
            }
            HStack { Button(q.busy ? "Mesure…" : "Mesurer maintenant") { Task { @MainActor in await q.measure() } }.disabled(q.busy); Button("Diagnostic complet") { NetTools.diagnose() } }
        }.frame(maxWidth: .infinity, alignment: .leading) }
    }
    private func hours() -> [(Int, Double)] {
        Dictionary(grouping: q.list) { Calendar.current.component(.hour, from: Date(timeIntervalSince1970: $0.t)) }.map { ($0.key, $0.value.map(Quality.score).reduce(0, +) / Double($0.value.count)) }
            .sorted { $0.0 < $1.0 }
    }
}
