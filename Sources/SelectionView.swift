import AppKit
import SwiftUI

/// Ouvre la fenêtre d'actions, avec ou sans une première action déjà faite.
enum SelectionBar {
    enum First: Equatable { case none, calc, stats, mask, explain, act(TextAct) }
    static let title = "Texte sélectionné", size = CGSize(width: 720, height: 580)
    #if DEBUG
    /// Texte d'exemple : pendant un essai, la vraie sélection n'est jamais lue.
    static let sample = "Appareil\tPuissance (W)\tDurée (h)\nPompe\t450\t6.5\nÉclairage\t120\t4.25\nVentilation\t75.5\t24"
    static var trial = ProcessInfo.processInfo.environment["BULLE_SELECTION"] ?? sample, landed: String?
    #endif

    static func start(_ first: First = .none) {
        #if DEBUG
        if Unseen.on { open(SelectionWork(trial, app: "Essai") { landed = $0 }, first); return }
        #endif
        Task { @MainActor in if let s = await Selected.read() { act(on: s, first) } }
    }
    static func act(on s: Selected.Spot, _ first: First = .none) {
        open(SelectionWork(s.text, app: s.app.localizedName ?? "") { Selected.replace(s, $0) }, first)
    }
    /// Un texte déjà copié : « Remplacer » devient « Coller ».
    static func show(copied t: String, first: First = .none) {
        let app = AppMenus.app
        open(SelectionWork(t, app: "", paste: true) { new in Task { @MainActor in await Selected.paste(new, into: app) } }, first)
    }
    static func copied() {
        #if DEBUG
        if Unseen.on { open(SelectionWork(trial, app: "", paste: true) { landed = $0 }, .none); return }
        #endif
        guard let t = lastText() else { return }
        show(copied: t)
    }
    static func lastText() -> String? {
        #if DEBUG
        if Unseen.on { return nil }
        #endif
        guard Clipboard.allowed, let t = NSPasteboard.general.string(forType: .string), !t.isEmpty else {
            Toast.show("doc.on.clipboard", "Copie d'abord un texte"); return nil
        }
        return t
    }
    static func pasteTable(_ a: TextAct) { if let t = lastText() { paste(t, a) } }
    static func paste(_ t: String, _ a: TextAct) {
        guard let new = a.run(t) else { Toast.show("tablecells", a.refusal); return }
        let app = AppMenus.app
        Task { @MainActor in await Selected.paste(new, into: app) }
    }

    /// Clic droit sur une copie, dans le presse-papiers.
    static func menu(_ m: Pop, _ t: String) {
        m.add("Actions sur ce texte…", symbol: "text.cursor") { show(copied: t) }
        m.add("Coller en tapant", symbol: "keyboard") {
            LauncherModel.shared.close(); Typist.shared.begin(t)
        }
        if TextGrid.parse(t) != nil {
            m.sub("Coller le tableau") { s in
                for a in [TextAct.markdown, .latex, .transpose, .tabs, .comma] {
                    s.add(a.name) {
                        LauncherModel.shared.close(); paste(t, a)
                    }
                }
            }
        }
        m.add("Expliquer", enabled: Brain.ready, symbol: "questionmark.bubble") { Explain.show(t) }
    }

    private static func open(_ w: SelectionWork, _ first: First) {
        if first == .explain { Explain.show(w.source); return }
        w.analyse(first)
        let p = ToolWindow.show(title, size, onClose: w.stop) { SelectionView(work: w) }
        #if DEBUG
        if Unseen.on { return }
        #endif
        guard optI("sel.place") == 0 else { return }
        let m = NSEvent.mouseLocation
        guard let s = (NSScreen.screens.first { $0.frame.contains(m) } ?? .main)?.visibleFrame else { return }
        let f = p.frame, below = m.y - f.height - 14
        let y = below > s.minY ? below : min(m.y + 14, s.maxY - f.height)
        p.setFrameOrigin(CGPoint(x: min(max(s.minX + 8, m.x - f.width / 3), s.maxX - f.width - 8), y: max(s.minY, y)))
    }
}

/// Le texte de départ, les étapes déjà faites, et ce qu'on y a trouvé.
final class SelectionWork: ObservableObject {
    let source: String, app: String, paste: Bool
    let put: (String) -> Void
    @Published var text: String {
        // Un texte retouché à la main n'est plus celui des cases à cocher : les recocher effacerait la retouche.
        didSet { if hits != nil, text != veiled { hits = nil } }
    }
    @Published private(set) var kind = TextGuess.Kind.text
    @Published private(set) var sum: TextGuess.Sum?
    @Published private(set) var grid: TextGrid?
    @Published private(set) var stats: NumberStats?
    /// Ce qu'il faut savoir avant de croire la somme : milliers devinés, unités mélangées.
    @Published private(set) var doubts: [String] = []
    @Published private(set) var risks: [String] = []
    @Published private(set) var busy = true
    @Published private(set) var past: [(name: String, text: String)] = []
    @Published var note = ""
    /// Données personnelles trouvées, et celles que l'utilisateur laisse visibles.
    @Published private(set) var hits: [TextMask.Hit]?
    @Published var spared = Set<Int>() { didSet { remask() } }
    @Published var column = -1 { didSet { count() } }
    private var masked = "", veiled = "", job: Task<Void, Never>?

    init(_ s: String, app: String, paste: Bool = false, _ put: @escaping (String) -> Void) {
        source = s; text = s; self.app = app; self.paste = paste; self.put = put
    }
    func stop() { job?.cancel(); job = nil }

    func analyse(_ first: SelectionBar.First) {
        sum = TextGuess.calc(source)
        let s = source, isSum = sum != nil
        job = Task { @MainActor [weak self] in
            let r = await Task.detached(priority: .userInitiated) { () -> (TextGrid?, NumberList, TextGuess.Kind, [String]) in
                let g = TextGrid.parse(s), v = g?.numbers() ?? NumberList([s], cell: false)
                let k = TextGuess.kind(s, grid: g, calc: isSum, numbers: v.values.count)
                return (g, v, k, k == .shell ? TextGuess.risks(s) : [])
            }.value
            guard let self, !Task.isCancelled else { return }
            (self.grid, self.kind, self.risks) = (r.0, r.2, r.3)
            (self.stats, self.doubts) = (r.1.values.count > 1 ? NumberStats(r.1.values) : nil, r.1.warnings)
            // Dans un calcul, une commande ou du code, la somme des nombres n'a pas de sens.
            if ![.table, .numbers, .text].contains(r.2), first != .stats { self.stats = nil }
            self.busy = false
            self.begin(first)
        }
    }
    private func begin(_ first: SelectionBar.First) {
        switch first {
        case .none, .explain: break
        case .calc: if let s = sum { change(tr("Calcul"), s.value); after() } else { note = tr("Ce texte n'est pas un calcul que Bulle sait lire") }
        case .stats: if stats == nil { note = tr("Il faut au moins deux nombres") }
        case .mask: mask()
        case .act(let a): act(a)
        }
    }
    private func count() {
        guard let g = grid else { return }
        let l = g.numbers(column)
        (stats, doubts) = (NumberStats(l.values), l.warnings)
    }

    /// Fait une action sur le texte affiché. Les actions s'enchaînent, et chacune s'annule.
    func act(_ a: TextAct) {
        hits = nil
        let s = text
        note = ""
        // Un texte court se transforme en quelques millisecondes : sans détour, la fenêtre ne clignote pas.
        if s.utf16.count < 20_000 { done(a, a.run(s)); return }
        busy = true
        job?.cancel()
        job = Task { @MainActor [weak self] in
            let r = await Task.detached(priority: .userInitiated) { a.run(s) }.value
            guard let self, !Task.isCancelled else { return }
            self.busy = false
            self.done(a, r)
        }
    }
    private func done(_ a: TextAct, _ r: String?) {
        guard let r else { note = tr(a.refusal); return }
        change(tr(a.name), r)
        after()
    }
    /// Ce que l'utilisateur a choisi de faire du résultat, dans les réglages.
    private func after() {
        switch optI("sel.click") {
        case 1: copy()
        case 2: replace()
        default: break
        }
    }
    func change(_ name: String, _ new: String) { past.append((name, text)); text = new; if past.count > 40 { past.removeFirst() } }
    func undo() { guard let l = past.popLast() else { return }; hits = nil; note = ""; text = l.text }

    func mask() {
        hits = nil
        let s = text, names = opt("sel.names")
        busy = true
        job?.cancel()
        job = Task { @MainActor [weak self] in
            let l = await Task.detached(priority: .userInitiated) { TextMask.find(s, names: names) }.value
            guard let self, !Task.isCancelled else { return }
            self.busy = false
            guard !l.isEmpty else { self.note = tr("Aucune donnée personnelle trouvée. Relis quand même : Bulle peut en oublier."); return }
            self.masked = s
            self.veiled = TextMask.apply(s, l)
            self.change(tr("Anonymiser"), self.veiled)
            self.spared = []
            self.hits = l
        }
    }
    private func remask() {
        guard let h = hits else { return }
        veiled = TextMask.apply(masked, h, without: spared)
        text = veiled
    }

    func copy(_ t: String? = nil) { Clipboard.shared.copyUnlessTrial(t ?? text); Toast.show("doc.on.doc", "Copié", seconds: 1.5) }
    func replace(with t: String? = nil) { let t = t ?? text; ToolWindow.close(SelectionBar.title); put(t) }
}

extension Clipboard {
    /// Pendant un essai, le presse-papiers de l'utilisateur reste intact.
    func copyUnlessTrial(_ t: String) {
        #if DEBUG
        if Unseen.on { Self.trial = t; return }
        #endif
        copy(t)
    }
    #if DEBUG
    static var trial = ""
    #endif
}

struct SelectionView: View {
    @ObservedObject var work: SelectionWork
    private let cells = [GridItem(.adaptive(minimum: 160), spacing: 8)]
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Label(tr(work.kind.title), systemImage: work.kind.symbol).font(.headline)
                Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                Spacer()
                if work.busy { ProgressView().controlSize(.small) }
            }
            if let s = work.sum { sum(s) }
            if !work.risks.isEmpty { RiskList(list: work.risks) }
            LazyVGrid(columns: cells, spacing: 8) {
                ForEach(acts) { a in button(a.name, a.sign) { work.act(a) } }
                button("Anonymiser", "person.badge.shield.checkmark") { work.mask() }
                button("Expliquer", "questionmark.bubble", off: !Brain.ready) { Explain.show(work.source, work.kind) }.help(
                    Brain.ready ? tr("Avec le modèle d'Apple, sur ce Mac") : tr(Brain.missing))
            }
            if !Brain.ready { Text(tr("Expliquer") + " : " + tr(Brain.missing)).font(.caption).foregroundStyle(.secondary) }
            if let h = work.hits {
                MaskList(hits: h, spared: $work.spared)
            } else if let s = work.stats {
                StatsTile(stats: s, grid: work.grid, doubts: work.doubts, column: $work.column)
            }
            editor.frame(minHeight: 70, maxHeight: work.hits == nil ? .infinity : 110)
            footer
        }
    }
    private var detail: String {
        var l: [String] = []
        if let g = work.grid { l.append(trFormat("%ld lignes et %ld colonnes", g.rows.count, g.width)) }
        l.append(trFormat("%ld caractères", work.source.count))
        if !work.app.isEmpty { l.append(trFormat("depuis %@", work.app)) }
        return l.joined(separator: " · ")
    }
    /// Les actions de tableau n'apparaissent que s'il y en a un.
    private var acts: [TextAct] { TextAct.allCases.filter { !$0.forTable || work.grid != nil } }

    private func button(_ name: String, _ symbol: String, off: Bool = false, _ run: @escaping () -> Void) -> some View {
        Button(action: run) {
            HStack(spacing: 6) {
                // « 1,5 » et « 1.5 » disent mieux l'action qu'un dessin.
                if symbol.hasPrefix("1") {
                    Text(symbol).font(.system(size: 10, weight: .semibold)).frame(width: 18)
                } else {
                    Image(systemName: symbol).font(.system(size: 12)).frame(width: 18)
                }
                Text(tr(name)).font(.bulle(size: 12)).lineLimit(1).minimumScaleFactor(0.8)
                Spacer(minLength: 0)
            }.padding(.horizontal, 8).frame(height: 30).tile(9).contentShape(.rect)
        }.buttonStyle(PressStyle()).disabled(off || work.busy).opacity(off ? 0.45 : 1).accessibilityLabel(tr(name))
    }
    private func sum(_ s: TextGuess.Sum) -> some View {
        HStack(spacing: 10) {
            Text("= " + s.shown).font(.bulle(size: 20, weight: .semibold)).textSelection(.enabled).lineLimit(1).minimumScaleFactor(0.6)
            Spacer()
            Button("Copier le résultat") { work.copy(s.value) }
            if !work.paste {
                Button("Remplacer") { work.replace(with: s.value) }
                Button("Ajouter à la suite") { work.replace(with: s.appended(to: work.source)) }.help("Écrit « = résultat » après le calcul")
            }
        }.padding(10).tile(12)
    }
    @ViewBuilder private var editor: some View {
        // Un très long texte dans un champ éditable figerait la fenêtre : il se lit, sans se modifier.
        if work.text.utf16.count < 30_000 {
            TextEditor(text: $work.text).font(.bulle(size: 12, design: mono ? .monospaced : .default)).scrollContentBackground(.hidden).padding(6).tile(12)
                .accessibilityLabel(tr("Résultat"))
        } else {
            ScrollView { Text(work.text.prefix(30_000) + "…").font(.bulle(size: 12, design: .monospaced)).frame(maxWidth: .infinity, alignment: .leading) }
                .padding(6).tile(12)
        }
    }
    private var mono: Bool { work.grid != nil || [.code, .shell, .excel, .error].contains(work.kind) }
    private var footer: some View {
        HStack(spacing: 8) {
            Button("Annuler l'action") { work.undo() }.disabled(work.past.isEmpty)
            Text(work.note.isEmpty ? work.past.map(\.name).suffix(3).joined(separator: " › ") : work.note).font(.caption).foregroundStyle(.secondary)
                .lineLimit(2)
            Spacer(minLength: 4)
            Button("Copier") { work.copy() }.disabled(work.text.isEmpty)
            Button(work.paste ? "Coller" : "Remplacer la sélection") { work.replace() }
                .buttonStyle(.borderedProminent).keyboardShortcut(.return, modifiers: .command).disabled(
                    work.busy || !work.paste && work.text == work.source
                )
                .help("⌘↩")
        }.fixedSize(horizontal: false, vertical: true)
    }
}

/// Somme, moyenne et le reste : un clic copie la valeur.
struct StatsTile: View {
    let stats: NumberStats, grid: TextGrid?, doubts: [String]
    @Binding var column: Int
    private let cells = [GridItem(.adaptive(minimum: 138), spacing: 8)]
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(trFormat("Nombres : %ld", stats.count)).font(.caption).foregroundStyle(.secondary)
                Spacer()
                if let g = grid, g.width > 1, g.width < 40 {
                    Picker("Colonne", selection: $column) {
                        Text("Toutes les colonnes").tag(-1)
                        ForEach(0..<g.width, id: \.self) { i in Text(name(g, i)).tag(i) }
                    }.controlSize(.small).fixedSize()
                }
                Button("Tout copier") { copy(stats.report) }.controlSize(.small)
            }
            LazyVGrid(columns: cells, alignment: .leading, spacing: 6) {
                ForEach(stats.rows, id: \.name) { r in
                    Button {
                        copy(NumberStats.text(r.value))
                    } label: {
                        VStack(alignment: .leading, spacing: 0) {
                            Text(tr(r.name)).font(.bulle(size: 9.5)).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.75)
                            Text(NumberStats.text(r.value)).font(.bulle(size: 13, weight: .medium)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
                        }.frame(maxWidth: .infinity, alignment: .leading).contentShape(.rect)
                    }.buttonStyle(PressStyle()).help("Copier cette valeur")
                }
            }
            ForEach(doubts, id: \.self) { Label($0, systemImage: "info.circle").font(.caption).foregroundStyle(.secondary).lineLimit(2) }
        }.padding(10).tile(12)
    }
    private func name(_ g: TextGrid, _ i: Int) -> String {
        g.headed ? String((g.rows[0][safe: i] ?? "").prefix(24)).nilIfEmpty ?? "\(i + 1)" : trFormat("Colonne %ld", i + 1)
    }
    private func copy(_ s: String) { Clipboard.shared.copyUnlessTrial(s); Toast.show("doc.on.doc", "Copié", seconds: 1.5) }
}

/// Ce qui va être masqué, à cocher ou décocher avant de remplacer.
struct MaskList: View {
    let hits: [TextMask.Hit]
    @Binding var spared: Set<Int>
    /// Les noms et les adresses sont devinés : ce sont les premiers à relire.
    static func kinds(_ hits: [TextMask.Hit]) -> [TextMask.Kind] {
        let first: [TextMask.Kind] = [.name, .place]
        return (first + TextMask.Kind.allCases.filter { !first.contains($0) }).filter { k in hits.contains { $0.kind == k } }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(trFormat("Données trouvées : %ld", hits.count)).font(.bulle(size: 12, weight: .semibold))
                Spacer()
                if !spared.isEmpty { Text(trFormat("Laissées visibles : %ld", spared.count)).font(.caption).foregroundStyle(.secondary) }
            }
            Text("À relire : Bulle repère ce qui a une forme connue, et peut en oublier.").font(.caption).foregroundStyle(.secondary)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 4) {
                    ForEach(Self.kinds(hits)) { k in
                        let l = hits.filter { $0.kind == k }
                        Text(tr(k.title) + " (\(l.count))").font(.bulle(size: 11, weight: .semibold))
                        ForEach(l.prefix(200)) { h in
                            Toggle(isOn: Binding(get: { !spared.contains(h.id) }, set: { if $0 { spared.remove(h.id) } else { spared.insert(h.id) } })) {
                                Text(h.text.replacingOccurrences(of: "\n", with: " ")).font(.bulle(size: 12, design: .monospaced)).lineLimit(1)
                                    .truncationMode(.middle)
                            }.toggleStyle(.checkbox)
                        }
                        if l.count > 200 { Text(trFormat("et %ld autres, masquées aussi", l.count - 200)).font(.caption).foregroundStyle(.secondary) }
                    }
                }.frame(maxWidth: .infinity, alignment: .leading).padding(.trailing, 12)
            }.scrollIndicators(.visible).scrollIndicatorsFlash(onAppear: true).frame(minHeight: 180)
        }.padding(10).tile(12).layoutPriority(1)
    }
}

/// Avertissements calculés par des règles fixes, sans modèle.
struct RiskList: View {
    let list: [String]
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(list, id: \.self) { r in
                Label(tr(r), systemImage: "exclamationmark.triangle.fill").font(.bulle(size: 12)).foregroundStyle(Look.ink, .orange)
            }
        }.frame(maxWidth: .infinity, alignment: .leading).padding(10).tile(12)
    }
}
