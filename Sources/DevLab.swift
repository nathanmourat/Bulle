import AppKit
import SwiftUI
import UniformTypeIdentifiers

// Fenêtres des conversions : JSON et CSV d'un côté, empreinte d'un fichier de l'autre.

/// Le travail se fait hors du fil principal ; chaque frappe annule le calcul d'avant.
final class JSONLab: ObservableObject {
    enum Mode: Int, CaseIterable, Identifiable {
        case pretty, compact, csv, json
        var id: Int { rawValue }
        var name: String { ["Mettre en forme", "Compacter", "JSON vers CSV", "CSV vers JSON"][rawValue] }
    }
    static let shown = 60_000, editable = 200_000
    @Published var source: String { didSet { if source != oldValue { later() } } }
    @Published var mode: Mode { didSet { if mode != oldValue { run() } } }
    @Published private(set) var result = ""
    @Published private(set) var said = ""
    @Published private(set) var wrong = false
    private var turn = 0, wait: DispatchWorkItem?

    init(_ source: String, _ mode: Mode) {
        self.source = source
        self.mode = mode
        run()
    }
    private func later() {
        wait?.cancel()
        let w = DispatchWorkItem { [weak self] in self?.run() }
        wait = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2, execute: w)
    }
    func run() {
        turn += 1
        let mine = turn, s = source, m = mode, sep = Self.separator, comma = opt("dev.comma")
        guard !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { result = ""; said = tr("Colle un texte à gauche."); wrong = false; return }
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let r = Self.make(s, m, sep, comma)
            DispatchQueue.main.async {
                guard let self, mine == self.turn else { return }
                self.result = r.text
                self.said = r.said
                self.wrong = r.wrong
            }
        }
    }
    func stop() { turn += 1; wait?.cancel() }

    static var separator: String { [";", ",", "\t"][safe: optI("dev.csv")] ?? ";" }
    static func make(_ s: String, _ m: Mode, _ sep: String, _ comma: Bool) -> (text: String, said: String, wrong: Bool) {
        func checked(_ t: String) throws -> String {
            guard t.utf8.count < JSONValue.longest else { throw JSONError(line: 0, column: 0, why: "Le résultat serait trop long.") }
            return t
        }
        do {
            switch m {
            case .pretty, .compact:
                let v = try JSONValue.read(s)
                return (try checked(v.written(compact: m == .compact)), tr("JSON valide.") + " " + v.summary + ".", false)
            case .csv:
                let rows = try JSONTable.rows(try JSONValue.read(s), comma: comma)
                return (CodeCSV.write(rows, sep: sep), trFormat("Lignes : %d. Colonnes : %d.", rows.count, rows.first?.count ?? 0), false)
            case .json:
                let rows = try CodeCSV.read(s)
                return (
                    try checked(JSONTable.value(rows, comma: comma).written()), trFormat("Lignes : %d. Colonnes : %d.", rows.count, rows.first?.count ?? 0),
                    false
                )
            }
        } catch let e as JSONError { return ("", e.said, true) } catch { return ("", error.localizedDescription, true) }
    }

    func open(_ u: URL) {
        guard FileOps.size(u) <= Double(JSONValue.limit) else { Toast.show("doc.questionmark", "Ce fichier dépasse 5 Mo."); return }
        guard let t = (try? String(contentsOf: u, encoding: .utf8)) ?? (try? String(contentsOf: u, encoding: .windowsCP1252)) else {
            Toast.show("doc.questionmark", "Ce fichier n'est pas du texte."); return
        }
        source = t
        if ["csv", "tsv"].contains(u.pathExtension.lowercased()) { mode = .json } else if mode == .json { mode = .pretty }
    }
    func save() {
        let ext = mode == .csv ? "csv" : "json"
        guard let u = AskMore.save("Conversion." + ext) else { return }
        // Excel ne reconnaît les accents d'un CSV qu'avec cette marque en tête.
        do { try Data(((ext == "csv" ? "\u{feff}" : "") + result).utf8).write(to: u) } catch { Toast.show("xmark.octagon", "Enregistrement impossible") }
    }

    @discardableResult static func show(_ s: String? = nil, _ mode: Mode = .pretty) -> JSONLab {
        let l = JSONLab(s ?? "", mode)
        ToolWindow.show("JSON et CSV", CGSize(width: 860, height: 560), onClose: l.stop) { JSONLabView(l: l) }
        return l
    }
}

struct JSONLabView: View {
    @ObservedObject var l: JSONLab
    @ObservedObject private var o = Opts.shared
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Picker(tr("Travail"), selection: $l.mode) { ForEach(JSONLab.Mode.allCases) { Text(tr($0.name)).tag($0) } }
                .pickerStyle(.segmented).labelsHidden().accessibilityLabel(tr("Travail"))
            HStack(spacing: 12) {
                side(tr("Texte de départ")) {
                    if l.source.utf8.count > JSONLab.editable {
                        note(trFormat("Texte de %@ : trop long pour être montré ici, mais il est bien lu en entier.", Fmt.bytes(Double(l.source.utf8.count))))
                    } else {
                        CodeEditor(text: $l.source, label: tr("Texte de départ"))
                    }
                }
                side(tr("Résultat")) {
                    ScrollView([.vertical, .horizontal]) {
                        Text(verbatim: String(l.result.prefix(JSONLab.shown))).font(.bulle(size: 12, design: .monospaced)).textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
            HStack(spacing: 8) {
                Image(systemName: l.wrong ? "exclamationmark.triangle.fill" : "checkmark.circle").foregroundStyle(l.wrong ? Color.bad : .secondary)
                    .accessibilityHidden(true)
                Text(l.said + (l.result.utf8.count > JSONLab.shown ? " " + tr("L'affichage est coupé, la copie contient tout.") : "")).font(.callout)
                    .lineLimit(2)
                Spacer()
                if l.mode == .csv {
                    Picker(tr("Séparateur"), selection: bind("dev.csv", optI("dev.csv"))) {
                        Text(";").tag(0); Text(",").tag(1); Text(tr("Tabulation")).tag(2)
                    }.fixedSize()
                }
                if l.mode.rawValue > 1 { Toggle(tr("Nombres à virgule"), isOn: bind("dev.comma", opt("dev.comma"))).fixedSize() }
            }
            HStack {
                Button(tr("Reprendre la dernière copie")) {
                    if let t = CodeBoard.text { l.source = t } else { Toast.show("doc.on.clipboard", "Copie d'abord un texte") }
                }
                Button(tr("Ouvrir un fichier…")) { if let u = AskMore.files("Un fichier JSON ou CSV", many: false).first { l.open(u) } }
                Button(tr("Vider")) { l.source = "" }.disabled(l.source.isEmpty)
                Spacer()
                Button(tr("Enregistrer…")) { l.save() }.disabled(l.result.isEmpty)
                Button(tr("Copier le résultat")) { CodeBoard.copy(l.result) }.disabled(l.result.isEmpty)
            }
        }
    }
    private func bind<T>(_ id: String, _ v: T) -> Binding<T> {
        Binding(
            get: { v },
            set: {
                setOpt(id, $0); l.run()
            })
    }
    private func note(_ s: String) -> some View {
        Text(s).font(.callout).foregroundStyle(.secondary).padding(8).frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    private func side<C: View>(_ title: String, @ViewBuilder _ c: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            c().frame(maxWidth: .infinity, maxHeight: .infinity).padding(8).tile(12)
        }
    }
}

// MARK: - Empreinte d'un fichier

final class HashLab: ObservableObject {
    @Published private(set) var file: URL?
    @Published private(set) var hash = ""
    @Published private(set) var busy = false
    @Published var given = ""
    private var halt = StopFlag()
    func read(_ u: URL) {
        halt.raise()
        let mine = StopFlag()
        halt = mine
        file = u
        hash = ""
        busy = true
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let h = FileOps.hash(u) { !mine.up }
            DispatchQueue.main.async {
                guard let self, !mine.up else { return }
                self.hash = h ?? ""
                self.busy = false
                if h == nil { Toast.show("doc.questionmark", "Ce fichier ne peut pas être lu.") }
            }
        }
    }
    func stop() { halt.raise() }
    /// Vrai ou faux une fois l'empreinte annoncée collée. Les espaces et les majuscules ne comptent pas.
    var same: Bool? {
        let g = given.lowercased().filter { !$0.isWhitespace }
        return g.isEmpty || hash.isEmpty ? nil : g == hash
    }
    static func show(_ u: URL? = nil) {
        let l = HashLab()
        if let u { l.read(u) }
        ToolWindow.show("Empreinte d'un fichier", CGSize(width: 560, height: 290), onClose: l.stop) { HashView(l: l) }
    }
}
struct HashView: View {
    @ObservedObject var l: HashLab
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(l.file?.lastPathComponent ?? tr("Aucun fichier choisi")).font(.headline).lineLimit(1).truncationMode(.middle)
                Spacer()
                Button(tr("Choisir…")) { if let u = AskMore.files("Quel fichier vérifier ?", many: false).first { l.read(u) } }
            }
            Text(tr("Deux fichiers identiques ont la même empreinte SHA-256. Colle celle que le site annonce pour vérifier un téléchargement.")).font(
                .caption
            ).foregroundStyle(.secondary)
            HStack {
                if l.busy { ProgressView().controlSize(.small) }
                Text(l.hash.isEmpty ? (l.busy ? tr("Lecture du fichier…") : " ") : l.hash).font(.bulle(size: 12, design: .monospaced)).textSelection(.enabled)
                    .lineLimit(2)
                Spacer()
                Button(tr("Copier")) { CodeBoard.copy(l.hash) }.disabled(l.hash.isEmpty)
            }.padding(10).tile(12)
            TextField(tr("Empreinte annoncée"), text: $l.given, prompt: Text(tr("Colle ici l'empreinte annoncée"))).textFieldStyle(.roundedBorder)
                .labelsHidden()
            if let s = l.same {
                Label(
                    s ? tr("Les empreintes sont identiques.") : tr("Les empreintes sont différentes : ce fichier n'est pas celui annoncé."),
                    systemImage: s ? "checkmark.circle.fill" : "xmark.octagon.fill"
                )
                .foregroundStyle(s ? Color.good : .bad)
            }
            Spacer(minLength: 0)
        }
    }
}
