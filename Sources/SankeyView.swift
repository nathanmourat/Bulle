import AppKit
import SwiftUI

/// Le diagramme en cours, et ceux que « Remettre l'exemple » a remplacés.
struct SankeyDraft: Codable, Equatable { var text = SankeyBoard.example, old: [String] = [] }

/// Fenêtre « Diagramme de Sankey » : le texte à gauche, le dessin à droite. Le dernier texte est gardé sur le Mac.
final class SankeyBoard: ObservableObject {
    static let title = "Diagramme de Sankey"
    static let example = """
        Panneaux PV [100 kWh] Onduleur
        Onduleur [96 kWh] Bâtiment
        Onduleur [4 kWh] Pertes de conversion
        Réseau [60 kWh] Bâtiment
        Bâtiment [70 kWh] Climatisation
        Bâtiment [50 kWh] Éclairage
        Bâtiment [36 kWh] Prises
        """
    private static let kept = Stored("sankey", like: SankeyDraft())
    @Published var text: String {
        didSet {
            if text != oldValue {
                read()
                save()
            }
        }
    }
    @Published private(set) var sankey = Sankey()
    /// Textes remplacés par l'exemple, le plus récent en dernier.
    @Published private(set) var old: [String] = []
    /// Un texte donné (par un essai) n'est ni lu ni gardé sur le disque.
    private let keeps: Bool
    init(_ t: String? = nil) {
        keeps = t == nil
        let last = t == nil ? Self.kept.list.first : nil
        text = t ?? last?.text ?? Self.example
        old = last?.old ?? []
        read()
    }
    private func save() { if keeps { Self.kept.list = [SankeyDraft(text: String(text.prefix(60_000)), old: old)] } }
    /// L'exemple prend la place du texte, qui reste à portée d'un clic, même après avoir fermé la fenêtre.
    func reset() {
        put(Self.example, away: text, at: old.count)
    }
    /// Le dernier texte mis de côté revient. Celui qu'il remplace passe derrière les autres : rien ne se perd.
    func recall() {
        guard let back = old.popLast() else { return }
        put(back, away: text, at: 0)
    }
    private func put(_ new: String, away: String, at i: Int) {
        let mine = away.trimmingCharacters(in: .whitespacesAndNewlines)
        if !mine.isEmpty, away != Self.example, !old.contains(away) { old.insert(String(away.prefix(60_000)), at: min(i, old.count)) }
        if old.count > 10 { old.removeFirst(old.count - 10) }
        text = new
        save()
    }
    private func read() { sankey = Sankey.parse(text) }
    static func show() {
        let b = SankeyBoard()
        ToolWindow.show(title, CGSize(width: 1000, height: 620)) { SankeyView(b: b) }
    }
}

struct SankeyView: View {
    @ObservedObject var b: SankeyBoard
    private static let figure = CGSize(width: 1100, height: 640)
    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Un flux par ligne : Source [100 kWh] Cible").font(.bulle(size: 12, weight: .semibold))
                TextEditor(text: $b.text).font(.bulle(size: 12, design: .monospaced)).scrollContentBackground(.hidden).padding(6).tile(12).accessibilityLabel(
                    "Flux du diagramme")
                Text("Une ligne qui commence par ' est un commentaire. « :Onduleur #E76624 » choisit une couleur. Les pertes sont en gris.")
                    .font(.bulle(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                if !b.sankey.notes.isEmpty {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 4) {
                            ForEach(Array(b.sankey.notes.enumerated()), id: \.offset) { n in
                                Label(n.element, systemImage: "exclamationmark.triangle").font(.bulle(size: 11.5))
                            }
                        }.frame(maxWidth: .infinity, alignment: .leading)
                    }.frame(maxHeight: 120).padding(8).tile(12)
                }
                HStack {
                    Button("Remettre l'exemple") { b.reset() }.disabled(b.text == SankeyBoard.example)
                    if !b.old.isEmpty { Button("Reprendre mon texte") { b.recall() } }
                }
            }.frame(width: 300)
            VStack(alignment: .leading, spacing: 10) {
                if b.sankey.flows.isEmpty {
                    Text("Écris au moins un flux à gauche.").foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    GeometryReader { g in ScrollView { SankeyChart(s: b.sankey, plan: SankeyPlan(b.sankey, g.size)) } }
                }
                HStack {
                    Button("Enregistrer en SVG…") { FigureExport.save("sankey.svg", Data(b.sankey.svg(Self.figure, dark: !opt("energy.light")).utf8)) }
                    Button("Enregistrer en PNG…") { FigureExport.save("sankey.png", png()) }
                    Button("Copier le SVG") { FigureExport.copy(b.sankey.svg(Self.figure, dark: !opt("energy.light"))) }
                }.disabled(b.sankey.flows.isEmpty)
            }
        }
    }
    @MainActor func png() -> Data? {
        let p = SankeyPlan(b.sankey, Self.figure)
        return FigureExport.png(CGSize(width: p.size.width + 44, height: p.size.height + 44), "", "") { SankeyChart(s: b.sankey, plan: p) }
    }
}

struct SankeyChart: View {
    var s: Sankey, plan: SankeyPlan
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        Canvas { c, _ in draw(&c, dark: scheme == .dark) }.frame(width: plan.size.width, height: plan.size.height)
            .accessibilityElement().accessibilityLabel("Diagramme de Sankey")
            .accessibilityValue(s.flows.prefix(30).map { "\(s.names[$0.from]), \(s.names[$0.to]) : \(s.text($0.value))" }.joined(separator: " ; "))
    }
    private func draw(_ c: inout GraphicsContext, dark: Bool) {
        let hue = s.hues(dark: dark).map { (Opts.rgb($0) ?? RGB()).color }, ink: Color = dark ? .white : .black
        for b in plan.bands {
            var p = Path()
            for (k, l) in plan.path(b) {
                switch k {
                case "M": p.move(to: l[0])
                case "L": p.addLine(to: l[0])
                default: p.addCurve(to: l[2], control1: l[0], control2: l[1])
                }
            }
            c.stroke(p, with: .color(hue[b.from].opacity(0.45)), lineWidth: max(1, b.width))
        }
        for (i, n) in plan.nodes.enumerated() {
            c.fill(
                Path(roundedRect: CGRect(x: n.x, y: n.y, width: SankeyPlan.bar, height: n.height), cornerRadius: min(2, n.height / 2)), with: .color(hue[i]))
            let l = plan.label(i),
                name = c.resolve(Text(SankeyPlan.cut(s.names[i], l.letters)).font(.system(size: 12, weight: .semibold)).foregroundStyle(ink))
            let value = c.resolve(Text(s.text(max(s.entering(i), s.leaving(i)))).font(.system(size: 11)).foregroundStyle(ink.opacity(0.85)))
            let w = max(name.measure(in: plan.size).width, value.measure(in: plan.size).width)
            c.fill(
                Path(roundedRect: CGRect(x: l.at.x - 4, y: l.at.y - 16, width: w + 8, height: 32), cornerRadius: 5),
                with: .color((dark ? Color.black : .white).opacity(0.4)))
            c.draw(name, at: CGPoint(x: l.at.x, y: l.at.y - 7), anchor: .leading)
            c.draw(value, at: CGPoint(x: l.at.x, y: l.at.y + 7), anchor: .leading)
        }
    }
}
