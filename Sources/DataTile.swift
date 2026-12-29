import SwiftUI

/// Tuile du bureau : la dernière partie d'un fichier de mesures, relue seulement quand sa date change.
struct DataTile: View {
    var text: String
    @ObservedObject private var status = Status.shared      // une mise à jour par minute, comme les autres tuiles
    @StateObject private var m = DataTileModel()
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(m.title).font(.bulle(size: 12, weight: .semibold)).opacity(0.75).lineLimit(1)
                Spacer(minLength: 6)
                Text(m.last).font(.bulle(size: 17, weight: .semibold, design: .rounded)).monospacedDigit().lineLimit(1)
            }
            if m.values.count > 1 {
                DataSpark(values: m.values).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                Text(m.note).font(.bulle(size: 12)).opacity(0.7).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            Text(m.span).font(.bulle(size: 10)).opacity(0.65).lineLimit(1).minimumScaleFactor(0.8)
        }
        .contentShape(.rect).onTapGesture { if let u = m.file { DataBoard.show(u) } }
        .accessibilityElement(children: .combine).accessibilityAddTraits(.isButton)
        .onAppear { m.look(text) }.onChange(of: status.now) { m.look(text) }.onChange(of: text) { m.look(text) }
    }
}

final class DataTileModel: ObservableObject {
    @Published private(set) var title = ""
    @Published private(set) var last = ""
    @Published private(set) var span = ""
    @Published private(set) var note = ""
    @Published private(set) var values: [Double] = []
    private(set) var file: URL?
    private(set) var reads = 0      // nombre de lectures du contenu, pour les essais
    private var seen: Date?, wish = "", reading = false

    /// « ~/mesures.csv ; Puissance »
    static func parts(_ s: String) -> (path: String, column: String) {
        let p = s.split(separator: ";", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        return (((p.first ?? "") as NSString).expandingTildeInPath, p[safe: 1] ?? "")
    }
    /// Ne regarde que la date du fichier, hors du fil principal : un disque réseau lent ne fige rien. Le contenu n'est relu que si elle a changé.
    func look(_ text: String) {
        let (path, column) = Self.parts(text)
        guard !path.isEmpty else {
            if note.isEmpty { note = tr("Clic droit pour choisir un fichier .csv") }
            return
        }
        guard !reading else { return }
        reading = true
        let u = URL(fileURLWithPath: path), old = text == wish ? seen : nil
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let at = (try? FileManager.default.attributesOfItem(atPath: path))?[.modificationDate] as? Date, same = at != nil && at == old
            let r = at == nil || same ? nil : Self.read(u, column), no = r == nil && at != nil && !same ? CSVRead.refusal(u) : nil
            DispatchQueue.main.async {
                guard let self else { return }
                self.reading = false
                (self.wish, self.seen, self.file) = (text, at, at == nil ? nil : u)
                if same { return }
                if at != nil { self.reads += 1 }
                self.title = r?.title ?? u.lastPathComponent
                self.last = r?.last ?? ""
                self.span = r?.span ?? ""
                self.values = r?.values ?? []
                self.note = r != nil ? "" : no ?? tr(at == nil ? "Fichier introuvable" : "Aucun tableau de nombres dans ce fichier")
            }
        }
    }
    static func read(_ u: URL, _ column: String) -> (title: String, last: String, span: String, values: [Double])? {
        guard let t = CSVRead.open(u) else { return nil }
        let doubt = t.unsure || t.timeless ? " · " + tr("lecture à vérifier") : ""
        let want = LauncherModel.fold(column),
            k = t.plotted.first { !want.isEmpty && LauncherModel.fold(t.columns[$0].name).contains(want) } ?? t.plotted.first
        guard let k else { return nil }
        let d = DataTrack(t, k), c = t.columns[k]
        guard let a = d.t.first, let b = d.t.last, let v = d.y.last else { return nil }
        // Assez de points pour la largeur d'une tuile, sans perdre les pics.
        let p = b > a ? DataMath.reduce(d, a, b, slices: 160).map { Double($0.y) } : [v]
        return (
            c.name, Fmt.n(v, 4) + (c.unit.isEmpty ? "" : " " + c.unit),
            d.clock == .none
                ? trWith("{1} valeurs", Fmt.n(Double(d.y.count), 9))
                : trWith(d.clock == .date && !d.dayless ? "Du {1} au {2}" : "De {1} à {2}", d.date(a), d.date(b)) + doubt, p
        )
    }
}

/// Courbe sans axes : le plus bas et le plus haut sont écrits. Une valeur absente coupe le trait.
private struct DataSpark: View {
    var values: [Double]
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        let y = values.filter(\.isFinite), low = y.min() ?? 0, high = y.max() ?? 1
        HStack(spacing: 6) {
            Canvas { c, s in
                guard values.count > 1 else { return }
                var p = Path(), open = false
                for (i, v) in values.enumerated() {
                    guard v.isFinite else {
                        open = false
                        continue
                    }
                    let q = CGPoint(
                        x: Double(i) / Double(values.count - 1) * s.width,
                        y: high > low ? s.height - 2 - (v - low) / (high - low) * (s.height - 4) : s.height / 2)
                    if open {
                        p.addLine(to: q)
                    } else {
                        p.move(to: q)
                        open = true
                    }
                }
                c.stroke(p, with: .color(FigureInk.color(0, dark: scheme == .dark)), style: StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round))
            }
            VStack(alignment: .trailing) {
                Text(Fmt.n(high, 3))
                Spacer()
                Text(Fmt.n(low, 3))
            }.font(.bulle(size: 9.5)).monospacedDigit().opacity(0.65)
        }
    }
}
