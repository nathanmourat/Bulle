import AppKit
import SwiftUI

// Testeur d'expressions régulières : la recherche tourne à part, avec un délai, car une expression mal écrite peut durer des années.

enum RegexWork {
    struct Found: Identifiable, Equatable {
        let id: Int, range: NSRange, text: String
        /// Un groupe facultatif qui n'a rien pris vaut nil.
        let groups: [String?]
        var ranges: [NSRange] = []
    }
    struct Outcome { var found: [Found] = [], names: [String] = [], error = "", note = "", replaced = "", seconds = 0.0 }

    static let most = 1000, longest = 500_000
    static let late = "Arrêtée au bout de 2 s : cette expression revient sans cesse en arrière. Évite deux répétitions l'une dans l'autre, comme (a+)+."

    static func options(_ letters: String) -> NSRegularExpression.Options {
        var o: NSRegularExpression.Options = []
        if letters.contains("i") { o.insert(.caseInsensitive) }
        if letters.contains("m") { o.insert(.anchorsMatchLines) }
        if letters.contains("s") { o.insert(.dotMatchesLineSeparators) }
        if letters.contains("x") { o.insert(.allowCommentsAndWhitespace) }
        return o
    }

    static func run(_ pattern: String, _ letters: String, _ text: String, _ template: String = "", limit: Double = 2, halt: StopFlag = StopFlag()) -> Outcome
    {
        var out = Outcome()
        guard !pattern.isEmpty else { return out }
        guard pattern.utf16.count <= 5000 else { out.error = tr("Cette expression est trop longue."); return out }
        guard text.utf16.count <= longest else { out.error = tr("Ce texte est trop long pour le testeur."); return out }
        let r: NSRegularExpression
        do { r = try NSRegularExpression(pattern: pattern, options: options(letters)) } catch {
            out.error = tr(
                "Cette expression est mal écrite : vérifie les parenthèses, les crochets et les barres obliques inverses. Un nom de groupe s'écrit sans accent."
            )
            return out
        }
        out.names = names(pattern, r.numberOfCaptureGroups)
        let s = text as NSString, begin = CACurrentMediaTime()
        var broken = false, stopped = false, results: [NSTextCheckingResult] = []
        // macOS rend la main de temps en temps pendant une longue recherche : c'est là qu'on peut l'arrêter.
        r.enumerateMatches(in: text, options: [.reportProgress, .reportCompletion], range: NSRange(location: 0, length: s.length)) { m, flags, stop in
            if flags.contains(.internalError) { broken = true }
            if let m { results.append(m) }
            if halt.up || CACurrentMediaTime() - begin > limit { stopped = true; stop.pointee = true }
            if results.count >= most { stop.pointee = true }
        }
        out.seconds = CACurrentMediaTime() - begin
        // Un groupe peut reprendre tout le texte à chaque résultat : la copie gardée pour l'affichage est courte.
        func short(_ r: NSRange) -> String { s.substring(with: NSRange(location: r.location, length: min(r.length, 1000))) }
        for (i, m) in results.enumerated() {
            let ranges = (0..<min(m.numberOfRanges, 21)).map(m.range(at:))
            let groups = ranges.dropFirst().map { $0.location == NSNotFound ? nil : short($0) }
            out.found.append(Found(id: i, range: m.range, text: short(m.range), groups: groups, ranges: ranges))
        }
        if stopped {
            out.note = tr(late)
        } else if broken {
            out.note = tr("macOS a abandonné : cette expression demande trop de mémoire sur ce texte.")
        } else if results.count >= most {
            out.note = trFormat("Seuls les %d premiers résultats sont montrés.", most)
        }
        if !template.isEmpty, template.utf16.count <= 200, !stopped { out.replaced = replace(r, results, s, text, template) }
        return out
    }
    private static func replace(_ r: NSRegularExpression, _ l: [NSTextCheckingResult], _ s: NSString, _ text: String, _ template: String) -> String {
        var out = "", at = 0
        for m in l {
            out +=
                s.substring(with: NSRange(location: at, length: m.range.location - at)) + r.replacementString(for: m, in: text, offset: 0, template: template)
            at = m.range.location + m.range.length
            if out.utf16.count > 2_000_000 { return out }  // $1$1$1… peut gonfler sans fin
        }
        return out + s.substring(from: at)
    }

    /// Nom de chaque groupe : « 1 », ou celui donné par (?<nom>…).
    static func names(_ p: String, _ count: Int) -> [String] {
        var out: [String] = [], c = Array(p)[...], inside = false
        while let x = c.first {
            c = c.dropFirst()
            if x == "\\" { c = c.dropFirst(); continue }
            if x == "[" { inside = true } else if x == "]" { inside = false }
            guard x == "(", !inside else { continue }
            guard c.first == "?" else { out.append("\(out.count + 1)"); continue }
            let name = c.dropFirst()
            if name.first == "<", let f = name.dropFirst().first, f.isLetter { out.append(String(name.dropFirst().prefix { $0 != ">" })) }
        }
        return out.count == count ? out : (0..<count).map { "\($0 + 1)" }
    }

    static let colors: [Color] = [.blue, .orange, .green, .pink, .purple, .teal]
    static func color(_ group: Int) -> Color { colors[max(0, group - 1) % colors.count] }

    /// Texte coloré : le résultat sur fond clair, chaque groupe dans sa couleur. Un groupe dans un groupe passe devant.
    static func painted(_ text: String, _ l: [Found], base: Color, max most: Int = 20_000) -> AttributedString {
        let u = Array(text.utf16.prefix(most))
        var paint = [Int8](repeating: -1, count: u.count)
        for f in l.prefix(600) {
            for (g, r) in f.ranges.enumerated() where r.location < u.count {
                for i in r.location..<min(r.location + r.length, u.count) { paint[i] = Int8(g == 0 ? 0 : (g - 1) % colors.count + 1) }
            }
        }
        var out = AttributedString(), i = 0
        while i < u.count {
            var j = i
            while j < u.count, paint[j] == paint[i] { j += 1 }
            var piece = AttributedString(String(decoding: u[i..<j], as: UTF16.self))
            if paint[i] == 0 {
                piece.backgroundColor = base.opacity(0.22)
            } else if paint[i] > 0 {
                piece.backgroundColor = color(Int(paint[i])).opacity(0.55)
            }
            out += piece
            i = j
        }
        return out
    }
}

final class RegexLab: ObservableObject {
    @Published var pattern: String { didSet { soon() } }
    @Published var letters = "" { didSet { soon() } }
    @Published var text: String { didSet { soon() } }
    @Published var template = "" { didSet { soon() } }
    @Published private(set) var out = RegexWork.Outcome()
    @Published private(set) var painted = AttributedString()
    @Published private(set) var busy = false
    private var halt = StopFlag(), wait: DispatchWorkItem?

    init(_ pattern: String, _ text: String) {
        self.pattern = pattern
        self.text = text
        run()
    }
    private func soon() {
        wait?.cancel()
        halt.raise()
        let w = DispatchWorkItem { [weak self] in self?.run() }
        wait = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15, execute: w)
    }
    private func run() {
        halt.raise()
        let mine = StopFlag(), p = pattern, l = letters, t = text, r = template, ink = Look.ink
        halt = mine
        busy = true
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let o = RegexWork.run(p, l, t, r, halt: mine)
            let a = mine.up ? AttributedString() : RegexWork.painted(t, o.found, base: ink)
            DispatchQueue.main.async {
                guard let self, !mine.up else { return }
                self.out = o
                self.painted = a
                self.busy = false
            }
        }
    }
    func stop() { wait?.cancel(); halt.raise() }
    func flag(_ c: String) -> Bool { letters.contains(c) }
    func toggle(_ c: String) { if flag(c) { letters = letters.replacingOccurrences(of: c, with: "") } else { letters += c } }

    static func show(_ pattern: String = "", _ text: String = "") {
        let l = RegexLab(pattern, text)
        ToolWindow.show("Testeur d'expressions régulières", CGSize(width: 760, height: 620), onClose: l.stop) { RegexView(l: l) }
    }
}

struct RegexView: View {
    @ObservedObject var l: RegexLab
    private static let flags = [
        ("i", "Ignorer les majuscules"), ("m", "^ et $ à chaque ligne"), ("s", "Le point prend aussi les retours à la ligne"),
        ("x", "Espaces et commentaires ignorés")
    ]
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                TextField(tr("Expression"), text: $l.pattern, prompt: Text(verbatim: #"(\w+)@(\w+)\.fr"#)).textFieldStyle(.plain).labelsHidden()
                    .font(.bulle(size: 15, design: .monospaced)).autocorrectionDisabled().padding(9).tile(10).accessibilityLabel(tr("Expression"))
                ForEach(Self.flags, id: \.0) { f in
                    Button(f.0) { l.toggle(f.0) }.buttonStyle(PressStyle()).font(.bulle(size: 13, weight: .semibold, design: .monospaced)).frame(
                        width: 30, height: 32
                    )
                    .tile(9, active: l.flag(f.0)).help(tr(f.1)).accessibilityLabel(tr(f.1)).accessibilityAddTraits(l.flag(f.0) ? .isSelected : [])
                }
            }
            HStack(spacing: 12) {
                box(tr("Texte d'essai")) {
                    CodeEditor(text: $l.text, label: tr("Texte d'essai"))
                }
                box(tr("Ce que l'expression trouve")) {
                    ScrollView {
                        Text(l.painted).font(.bulle(size: 12.5, design: .monospaced)).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.leading, 5)
                    }
                }
            }
            status
            ScrollView { LazyVStack(alignment: .leading, spacing: 5) { ForEach(l.out.found) { row($0) } } }.frame(height: 170)
            HStack {
                TextField(tr("Remplacer par"), text: $l.template, prompt: Text(tr("Remplacer par… $1 reprend le premier groupe"))).textFieldStyle(
                    .roundedBorder
                ).labelsHidden()
                    .accessibilityLabel(tr("Remplacer par"))
                Button(tr("Copier le texte remplacé")) { CodeBoard.copy(l.out.replaced) }.disabled(l.template.isEmpty || l.out.found.isEmpty)
            }
            if !l.template.isEmpty, !l.out.replaced.isEmpty {
                Text(verbatim: String(l.out.replaced.prefix(300))).font(.bulle(size: 12, design: .monospaced)).foregroundStyle(.secondary).lineLimit(2)
            }
        }
    }
    private var status: some View {
        HStack(spacing: 6) {
            let bad = !l.out.error.isEmpty
            Image(systemName: bad ? "exclamationmark.triangle.fill" : l.out.note.isEmpty ? "text.magnifyingglass" : "hourglass").foregroundStyle(
                bad ? Color.bad : .secondary
            ).accessibilityHidden(true)
            Text(
                bad
                    ? l.out.error
                    : l.pattern.isEmpty
                        ? tr("Écris une expression en haut.") : l.out.note.isEmpty ? trFormat("Résultats : %d", l.out.found.count) : l.out.note
            )
            .font(.callout).lineLimit(2)
            Spacer()
            if l.busy { ProgressView().controlSize(.small) }
        }.frame(minHeight: 20)
    }
    private func box<C: View>(_ title: String, @ViewBuilder _ c: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            c().frame(maxWidth: .infinity, maxHeight: .infinity).padding(8).tile(12)
        }
    }
    private func row(_ f: RegexWork.Found) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(verbatim: "\(f.id + 1)").font(.caption.monospacedDigit()).foregroundStyle(.secondary).frame(width: 34, alignment: .trailing)
            Text(verbatim: f.text.isEmpty ? "∅" : String(f.text.prefix(120))).font(.bulle(size: 12, design: .monospaced)).lineLimit(1)
            ForEach(Array(f.groups.prefix(8).enumerated()), id: \.offset) { i, g in
                Text(verbatim: "\(l.out.names[safe: i] ?? "\(i + 1)") : \(g.map { String($0.prefix(40)) } ?? "∅")").font(.caption.monospaced()).lineLimit(1)
                    .padding(.horizontal, 6).padding(.vertical, 1).background(RegexWork.color(i + 1).opacity(0.45), in: .rect(cornerRadius: 5))
            }
            Spacer(minLength: 0)
        }
    }
}
