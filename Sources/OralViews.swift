import AppKit
import SwiftUI

/// Préparer une répétition : durée, plan, options.
struct OralSetup: View {
    static let title = "Répéter une soutenance"
    static func show() {
        if Oral.plans.list.isEmpty { Oral.plans.list = [OralPlan(name: tr("Ma soutenance"), text: OralPlan.example)] }
        ToolWindow.show(title, CGSize(width: 620, height: 620)) { OralSetup() }
    }
    @ObservedObject private var plans = Oral.plans
    @ObservedObject private var oral = Oral.shared
    @StateObject private var chosen = Box(Oral.plans.list.first?.id)
    private var index: Int { plans.list.firstIndex { $0.id == chosen.v } ?? 0 }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Picker("Soutenance", selection: $chosen.v) {
                    ForEach(plans.list) { p in Text(p.name.isEmpty ? tr("Sans nom") : p.name).tag(p.id as UUID?) }
                }.fixedSize()
                Spacer()
                Button("Nouvelle") {
                    let p = OralPlan(name: tr("Ma soutenance")); plans.list.append(p); chosen.v = p.id
                }
                Button("Retirer") { remove() }.disabled(plans.list.count < 2)
            }
            if plans.list.indices.contains(index) { form($plans.list[index]) }
            HStack {
                Button("Bilans précédents") { OralReport.last() }.disabled(Oral.runs.list.isEmpty)
                Spacer()
                Button(oral.on ? "Répétition en cours" : "Démarrer") { start() }.buttonStyle(.borderedProminent).disabled(oral.on || plans.list.isEmpty)
            }
        }
    }
    private func start() {
        guard let p = plans.list[safe: index] else { return }
        // La prochaine fois, « Démarrer la répétition » reprend celle-ci.
        plans.list = [p] + plans.list.filter { $0.id != p.id }
        ToolWindow.close(Self.title)
        Oral.shared.start(p)
    }
    private func remove() {
        guard let p = plans.list[safe: index] else { return }
        guard AskMore.confirm(trFormat("Retirer « %@ » ?", p.name), "Le plan est effacé. Les bilans déjà faits restent.", ok: "Retirer", danger: true) else {
            return
        }
        plans.list.removeAll { $0.id == p.id }
        chosen.v = plans.list.first?.id
    }

    @ViewBuilder private func form(_ p: Binding<OralPlan>) -> some View {
        let read = OralPlan.parse(p.wrappedValue.text), sum = read.parts.map(\.seconds).reduce(0, +)
        HStack(spacing: 14) {
            TextField("Nom", text: p.name).textFieldStyle(.roundedBorder)
            Text("Durée")
            TextField("Durée en minutes", value: p.minutes, format: .number.locale(Locale(identifier: "fr_FR"))).textFieldStyle(.roundedBorder).frame(
                width: 54
            ).multilineTextAlignment(.trailing)
            Text("min")
            Text("Diapos")
            TextField("Nombre de diapos", value: p.slides, format: .number).textFieldStyle(.roundedBorder).frame(width: 48).multilineTextAlignment(
                .trailing
            ).help("0 : inconnu")
        }
        Text("Plan, une partie par ligne. Les numéros de diapos sont facultatifs : « 1-3 Intro : 2 min » ou « Intro : 2 min ».").font(.caption)
            .foregroundStyle(.secondary)
        TextEditor(text: p.text).font(.bulle(size: 13, design: .monospaced)).scrollContentBackground(.hidden).padding(6).tile(12).frame(minHeight: 110)
            .accessibilityLabel(tr("Plan"))
        if !read.parts.isEmpty { strip(read.parts, max(sum, p.wrappedValue.total)) }
        ForEach(read.faults.prefix(4), id: \.self) { f in Label(f, systemImage: "exclamationmark.triangle.fill").font(.caption).foregroundStyle(.orange) }
        if sum > 0 {
            Text(balance(sum, p.wrappedValue.total)).font(.caption).foregroundStyle(
                sum > p.wrappedValue.total + 1 ? AnyShapeStyle(.orange) : AnyShapeStyle(.secondary))
        }
        Toggle("Enregistrer ma voix pour me réécouter", isOn: p.record)
        Toggle(
            "Cacher la barre aux partages d'écran",
            isOn: Binding(
                get: { opt("oral.hide") },
                set: {
                    setOpt("oral.hide", $0); plans.objectWillChange.send()
                }))
        Text(
            "Un projecteur en recopie montre quand même la barre, certaines apps de visio aussi : fais un essai. Avec un second écran, elle reste sur le Mac."
        ).font(.caption).foregroundStyle(.secondary)
        Text(
            "Chaque flèche ou espace compte une diapo dans Keynote, PowerPoint ou Aperçu. Une animation aussi : corrige avec les flèches de la barre."
        ).font(.caption).foregroundStyle(.secondary)
    }
    private func balance(_ sum: Double, _ total: Double) -> String {
        let d = total - sum
        if abs(d) < 1 { return trFormat("Le plan dure %@, comme la soutenance.", OralRun.clock(sum)) }
        return trFormat(d > 0 ? "Le plan dure %@ : il reste %@ libres." : "Le plan dure %@ : %@ de trop.", OralRun.clock(sum), OralRun.clock(d))
    }
    /// Les parties à l'échelle du temps.
    private func strip(_ l: [OralPlan.Part], _ total: Double) -> some View {
        GeometryReader { g in
            HStack(spacing: 2) {
                ForEach(Array(l.enumerated()), id: \.offset) { i, p in
                    let w = max(2, p.seconds / total * g.size.width - 2)
                    ZStack {
                        RoundedRectangle(cornerRadius: 6).fill(Color.accentColor.opacity(i % 2 == 0 ? 0.75 : 0.45))
                        // Un nom qui ne tient pas se lit en survolant.
                        ViewThatFits(in: .horizontal) {
                            Text(p.name).font(.bulle(size: 11)).foregroundStyle(.white).lineLimit(1).fixedSize().padding(.horizontal, 4); Color.clear
                        }
                    }.frame(width: w).help("\(p.name) : \(OralRun.clock(p.seconds))")
                }
            }
        }.frame(height: 24).accessibilityHidden(true)
    }
}

/// Le bilan, diapo par diapo.
struct OralReport: View {
    static let title = "Bilan de la répétition"
    static func show(_ r: OralRun) {
        let player = Listen()
        ToolWindow.show(title, CGSize(width: 640, height: 600), onClose: player.stop) { OralReport(run: Box(r), player: player) }
    }
    #if DEBUG
    /// Une répétition inventée, pour les essais et les images.
    static let sample = OralRun(
        name: "Mémoire de master", minutes: 15, text: OralPlan.example, seconds: 961,
        visits: [
            (1, 35.0), (2, 48), (3, 30), (4, 62), (5, 128), (6, 55), (7, 44), (8, 71), (9, 58), (10, 64), (11, 95), (12, 52), (13, 60), (14, 47), (15, 112)
        ].reduce(into: [OralClock.Visit]()) { l, x in l.append(.init(slide: x.0, at: l.last.map { $0.at + $0.seconds } ?? 0, seconds: x.1)) })
    #endif
    static func last() {
        #if DEBUG
        if Unseen.on, Oral.runs.list.isEmpty { show(sample); return }
        #endif
        if let r = Oral.runs.list.first { show(r) } else { Toast.show("timer", "Aucune répétition terminée pour l'instant") }
    }

    @StateObject var run: Box<OralRun>
    @ObservedObject var player: Listen
    @ObservedObject private var runs = Oral.runs
    private var before: OralRun? { runs.list.first { $0.name == run.v.name && $0.date < run.v.date } }

    var body: some View {
        let r = run.v, rows = r.rows, top = max(1, rows.map { max($0.seconds, $0.planned ?? 0) }.max() ?? 1), long = rows.filter(\.long).count
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(OralRun.clock(r.seconds)).font(.bulle(size: 30, weight: .semibold)).monospacedDigit()
                Text(trFormat("pour %@", OralRun.clock(r.plan.total))).foregroundStyle(.secondary)
                Text(r.name).font(.headline).lineLimit(1).truncationMode(.middle)
                Spacer()
                if runs.list.count > 1 {
                    Picker(
                        "Répétition",
                        selection: Binding(get: { run.v.id }, set: { i in if let x = runs.list.first(where: { $0.id == i }) { player.stop(); run.v = x } })
                    ) {
                        ForEach(runs.list) { x in Text(x.name + ", " + x.date.formatted(date: .abbreviated, time: .shortened)).tag(x.id) }
                    }.labelsHidden().accessibilityLabel(tr("Répétition")).frame(maxWidth: 260)
                }
            }
            Text(summary(r, long)).foregroundStyle(long > 0 ? AnyShapeStyle(.orange) : AnyShapeStyle(.secondary))
            if let b = before { Text(trFormat("La fois d'avant : %@", OralRun.clock(b.seconds))).font(.caption).foregroundStyle(.secondary) }
            ScrollView { LazyVStack(spacing: 5) { ForEach(rows) { row($0, top) } } }
            Text(
                rows.contains { $0.planned != nil }
                    ? "Trop longue : plus de 20 % et de 10 s au-dessus du temps prévu. Le trait montre ce temps."
                    : "Trop longue : une fois et demie la diapo médiane, et 10 s de plus."
            ).font(.caption).foregroundStyle(.secondary)
            if hasVoice { PlayerBar(player: player).task(id: r.id) { player.load(URL(fileURLWithPath: r.audio)) } }
            HStack {
                Button("Copier le bilan") {
                    Clipboard.shared.copyUnlessTrial(r.report); Toast.show("doc.on.doc", "Copié", seconds: 1.5)
                }
                Spacer()
                Button("Refaire") {
                    ToolWindow.close(Self.title); OralSetup.show()
                }
            }
        }
    }
    private var hasVoice: Bool { !run.v.audio.isEmpty && FileManager.default.fileExists(atPath: run.v.audio) }
    private func summary(_ r: OralRun, _ long: Int) -> String {
        let d = r.seconds - r.plan.total
        let first = abs(d) < 5 ? tr("Pile dans le temps.") : trFormat(d > 0 ? "%@ de trop." : "%@ de moins que prévu.", OralRun.clock(d))
        return first + (long == 0 ? "" : " " + (long == 1 ? tr("Une diapo trop longue.") : trFormat("%ld diapos trop longues.", long)))
    }
    private func row(_ x: OralRun.Row, _ top: Double) -> some View {
        HStack(spacing: 8) {
            if hasVoice {
                Button {
                    player.seek(run.v.offset + x.at)
                } label: {
                    Image(systemName: "play.fill").font(.system(size: 10))
                }.buttonStyle(PressStyle()).accessibilityLabel(trFormat("Écouter la diapo %ld", x.slide))
            }
            Text("\(x.slide)").monospacedDigit().frame(width: 28, alignment: .trailing)
            Text(x.part).font(.caption).foregroundStyle(.secondary).lineLimit(1).frame(width: 96, alignment: .leading)
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 4).fill(x.long ? Color.bad : .good).frame(width: max(3, x.seconds / top * g.size.width))
                    if let p = x.planned { Rectangle().fill(Look.ink).frame(width: 2).offset(x: min(g.size.width - 2, p / top * g.size.width)) }
                }
            }.frame(height: 14)
            Text(OralRun.clock(x.seconds)).monospacedDigit().frame(width: 48, alignment: .trailing)
            Text(x.long ? tr("trop longue") : "").font(.caption).foregroundStyle(Color.bad).frame(width: 70, alignment: .leading)
        }.accessibilityElement(children: .contain)
    }
}
