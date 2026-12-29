import AppKit
import SwiftUI

/// Explique une erreur, une commande, une formule ou du code avec le modèle d'Apple, sur ce Mac.
enum Explain {
    static let title = "Explication"
    static func show(_ s: String, _ kind: TextGuess.Kind? = nil) {
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        let k = kind ?? TextGuess.kind(t, grid: nil, calc: false, numbers: 0), w = ExplainWork(t, k)
        ToolWindow.show(title, CGSize(width: 560, height: 520), onClose: w.stop) { ExplainView(work: w) }
    }
    static func copied() { if let t = SelectionBar.lastText() { show(t) } }
    /// Une zone de l'écran : l'erreur d'une fenêtre dont le texte ne se copie pas.
    static func onScreen() {
        #if DEBUG
        if Unseen.on { return }
        #endif
        ScreenText.grab { i in ScreenText.recognize(i) { t in if t.isEmpty { Toast.show("text.viewfinder", "Aucun texte trouvé") } else { show(t) } } }
    }
}

final class ExplainWork: ObservableObject {
    let source: String, risks: [String]
    @Published var kind: TextGuess.Kind { didSet { if kind != oldValue { go() } } }
    @Published private(set) var answer = ""
    @Published private(set) var state = ""
    @Published private(set) var busy = false
    private var job: Task<Void, Never>?
    init(_ s: String, _ k: TextGuess.Kind) {
        source = s
        kind = [.error, .shell, .excel, .code].contains(k) ? k : .text
        risks = k == .shell || TextGuess.shell(s) ? TextGuess.risks(s) : []
    }
    func stop() { job?.cancel(); job = nil; busy = false }
    func go() {
        stop()
        guard Brain.ready else { state = Brain.missing; return }
        state = ""
        answer = ""
        busy = true
        let role = TextGuess.role(kind), q = TextGuess.question(source)
        job = Task { @MainActor [weak self] in
            do {
                let r = try await Brain.text(role, q, max: 900)
                guard let self, !Task.isCancelled else { return }
                self.answer = r
                if r.isEmpty { self.state = "Le modèle n'a rien répondu" }
            } catch {
                guard let self, !Task.isCancelled else { return }
                self.state = Brain.say(error)
            }
            self?.busy = false
        }
    }
    var cut: Bool { source.count > Brain.room - 400 }
}

struct ExplainView: View {
    @ObservedObject var work: ExplainWork
    private let kinds: [TextGuess.Kind] = [.error, .shell, .excel, .code, .text]
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Picker("Lu comme", selection: $work.kind) { ForEach(kinds, id: \.self) { Text(tr($0.title)).tag($0) } }.fixedSize()
            ScrollView {
                Text(work.source.prefix(4000)).font(.bulle(size: 12, design: .monospaced)).textSelection(.enabled).frame(
                    maxWidth: .infinity, alignment: .leading)
            }.frame(maxHeight: 110).padding(8).tile(12)
            if !work.risks.isEmpty { RiskList(list: work.risks) }
            if work.busy {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small); Text("Lecture par le modèle d'Apple…").foregroundStyle(.secondary)
                }
            }
            if !work.state.isEmpty { Text(tr(work.state)).foregroundStyle(.secondary) }
            ScrollView { Text(work.answer).font(.bulle(size: 13)).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading) }
            if work.cut { Text("Texte long : seul le début a été lu.").font(.caption).foregroundStyle(.secondary) }
            HStack {
                Text("Écrit par le modèle d'Apple sur ce Mac. Il peut se tromper : vérifie avant d'agir.").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("Refaire") { work.go() }.disabled(work.busy || !Brain.ready)
                Button("Copier") {
                    Clipboard.shared.copyUnlessTrial(work.answer); Toast.show("doc.on.doc", "Copié", seconds: 1.5)
                }.disabled(work.answer.isEmpty)
            }
        }.task { work.go() }
    }
}
