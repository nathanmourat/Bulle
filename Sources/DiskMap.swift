import AppKit
import SwiftUI

// Carte de l'espace disque : chaque rectangle a la taille de ce qu'il occupe. Un clic entre dans un dossier.

final class DiskMap: ObservableObject {
    enum State { case start, reading, ready, failed }
    struct Cell: Identifiable {
        let id: Int, node: DiskNode?, name: String, size: Int64, count: Int
        var rect = CGRect.zero
        var folder: Bool { node?.folder == true }
    }
    @Published private(set) var state = State.start
    @Published private(set) var progress = DiskScan.Progress()
    @Published private(set) var trail: [DiskNode] = []
    /// Choisi au clic, au clavier ou par VoiceOver.
    @Published var picked: Int? { didSet { over = nil } }
    /// Sous la souris. Le dernier geste l'emporte : une souris posée là ne cache pas ce qui vient d'être choisi.
    @Published var over: Int?
    private(set) var result: DiskResult?
    private var halt = StopFlag()

    /// Tout le disque : sur macOS, les fichiers de l'utilisateur sont dans le volume Data, que « / » ne contient pas vraiment.
    static let disk = "/System/Volumes/Data"

    func read(_ path: String) {
        halt.raise()
        let mine = StopFlag()
        halt = mine
        state = .reading
        progress = .init()
        trail = []
        picked = nil
        result = nil
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let r = DiskScan.run(path, halt: mine) { p in DispatchQueue.main.async { if !mine.up { self?.progress = p } } }
            DispatchQueue.main.async {
                guard let self, !mine.up else { return }
                self.result = r
                self.trail = r.map { [$0.root] } ?? []
                self.state = r == nil ? .failed : .ready
            }
        }
    }
    func stop() { halt.raise() }
    func cancel() { stop(); state = .start }

    var here: DiskNode? { trail.last }
    func path(_ c: Cell? = nil) -> String {
        guard let r = result else { return "" }
        return ([r.path] + trail.dropFirst().map(\.name) + [c?.node?.name].compactMap { $0 }).joined(separator: "/").replacingOccurrences(of: "//", with: "/")
    }
    /// Au plus 48 rectangles. Ce qui pèse moins d'un deux-centième du dossier va dans « petits éléments ».
    static func cells(_ n: DiskNode, _ size: CGSize) -> [Cell] {
        let least = max(1, n.size / 200)
        let big = Array(n.children.prefix { $0.size >= least }.prefix(48))
        let small = n.size - big.reduce(0) { $0 + $1.size }, count = n.children.count - big.count + n.restCount
        var out = big.enumerated().map { Cell(id: $0, node: $1, name: $1.name, size: $1.size, count: $1.files) }
        if small > 0 { out.append(Cell(id: out.count, node: nil, name: tr("Petits éléments"), size: small, count: count)) }
        // La mosaïque veut l'ordre décroissant ; le regroupement peut se placer n'importe où.
        let order = out.indices.sorted { out[$0].size > out[$1].size }
        let rects = Treemap.layout(order.map { Double(out[$0].size) }, CGRect(origin: .zero, size: size))
        for (k, i) in order.enumerated() { out[i].rect = rects[k] }
        return out
    }

    func enter(_ c: Cell) {
        guard let n = c.node else { return }
        if n.folder, !n.closed, !n.children.isEmpty {
            withAnimation(Motion.spring(0.3)) {
                trail.append(n); picked = nil
            }
        } else {
            picked = c.id
        }
    }
    func up(to i: Int? = nil) {
        guard trail.count > 1 else { return }
        withAnimation(Motion.spring(0.3)) {
            trail = Array(trail.prefix(max(1, (i ?? trail.count - 2) + 1))); picked = nil
        }
    }
    func reveal(_ c: Cell?) { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path(c))]) }

    @discardableResult static func show(_ path: String? = nil) -> DiskMap {
        let m = DiskMap()
        if let path { m.read(path) }
        ToolWindow.show("Carte de l'espace disque", CGSize(width: 860, height: 620), onClose: m.stop) { DiskMapView(m: m) }
        return m
    }
}

struct DiskMapView: View {
    @ObservedObject var m: DiskMap
    @FocusState private var focused: Bool
    var body: some View {
        switch m.state {
        case .start: start(tr("Quel dossier peser ?"))
        case .failed: start(tr("Ce dossier n'a pas pu être lu. En choisir un autre ?"))
        case .reading: reading
        case .ready: ready
        }
    }

    private func start(_ title: String) -> some View {
        VStack(spacing: 14) {
            Image(systemName: "square.split.2x2").font(.bulle(size: 40)).foregroundStyle(.secondary).accessibilityHidden(true)
            Text(title).font(.title3.weight(.semibold))
            HStack {
                Button(tr("Mon dossier personnel")) { m.read(NSHomeDirectory()) }
                Button(tr("Tout le disque")) { m.read(DiskMap.disk) }
                Button(tr("Choisir…")) { if let u = AskMore.folder("Quel dossier peser ?") { m.read(u.path) } }
            }
            Text(
                tr(
                    "Bulle lit la taille des fichiers, jamais leur contenu, et ne supprime rien. macOS peut demander l'accès au Bureau, à Documents ou aux Téléchargements : un refus laisse ces dossiers de côté."
                )
            )
            .font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth: 480)
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    private var reading: some View {
        VStack(spacing: 12) {
            ProgressView()
            Text(trFormat("%@ dans %@ fichiers", Fmt.bytes(Double(m.progress.bytes)), Fmt.n(Double(m.progress.files)))).font(.title3.monospacedDigit())
            Text((m.progress.now as NSString).abbreviatingWithTildeInPath).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                .frame(maxWidth: 600)
            Button(tr("Arrêter")) { m.cancel() }
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: Carte

    private var ready: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 4) {
                Button {
                    m.up()
                } label: {
                    Image(systemName: "chevron.up")
                }.disabled(m.trail.count < 2).help(tr("Remonter d'un dossier")).accessibilityLabel(tr("Remonter d'un dossier"))
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 3) {
                        ForEach(Array(m.trail.enumerated()), id: \.offset) { i, n in
                            if i > 0 { Image(systemName: "chevron.right").font(.caption2).foregroundStyle(.secondary).accessibilityHidden(true) }
                            Button(i == 0 && m.result?.path == DiskMap.disk ? tr("Tout le disque") : n.name) { m.up(to: i) }.buttonStyle(PressStyle())
                                .fontWeight(i == m.trail.count - 1 ? .semibold : .regular)
                        }
                    }
                }
                Spacer()
                Text(Fmt.bytes(Double(m.here?.size ?? 0))).font(.headline.monospacedDigit())
                Button(tr("Autre dossier")) { m.cancel() }
            }
            GeometryReader { g in
                let cells = m.here.map { DiskMap.cells($0, g.size) } ?? []
                ZStack(alignment: .topLeading) {
                    ForEach(cells) { c in tile(c, cells) }
                    if cells.isEmpty { Text(tr("Ce dossier est vide.")).foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity) }
                }
                .focusable().focusEffectDisabled().focused($focused)
                .onKeyPress(.leftArrow) { move(cells, -1, 0) }
                .onKeyPress(.rightArrow) { move(cells, 1, 0) }
                .onKeyPress(.upArrow) { move(cells, 0, -1) }
                .onKeyPress(.downArrow) { move(cells, 0, 1) }
                .onKeyPress(.return) { act(cells) { m.enter($0) } }
                .onKeyPress(.space) { act(cells) { m.reveal($0) } }
                .onKeyPress(.delete) {
                    m.up(); return .handled
                }
                .onAppear { focused = true }
            }
            legend
            foot
        }
    }
    private func move(_ l: [DiskMap.Cell], _ dx: CGFloat, _ dy: CGFloat) -> KeyPress.Result {
        guard !l.isEmpty else { return .ignored }
        m.picked = m.picked.map { Treemap.next($0, l.map(\.rect), dx: dx, dy: dy) } ?? 0
        return .handled
    }
    private func act(_ l: [DiskMap.Cell], _ f: (DiskMap.Cell) -> Void) -> KeyPress.Result {
        guard let c = m.picked.flatMap({ l[safe: $0] }) else { return .ignored }
        f(c)
        return .handled
    }

    /// Une couleur par genre de fichier, dite en toutes lettres sous la carte.
    private static let kinds: [(color: Color, name: String, of: Set<String>)] = [
        (.pink, "Images, vidéos et sons", ["Vidéos", "Images", "Sons"]), (.orange, "Archives et installateurs", ["Archives", "Installateurs"]),
        (.green, "Documents", ["Documents", "PDF", "Textes", "Tableaux", "Présentations"])
    ]
    /// Genre d'un fichier : « Vidéos », « Archives »… Rien pour un dossier ou un groupe de petits éléments.
    private func kind(_ c: DiskMap.Cell) -> String? { c.node.flatMap { $0.folder ? nil : FileOps.kind(URL(fileURLWithPath: "/" + $0.name)) } }
    private func color(_ c: DiskMap.Cell) -> Color {
        // Par rang : deux dossiers voisins n'ont presque jamais la même couleur.
        if c.folder { return [.blue, .teal, .purple, .indigo, .cyan][c.id % 5] }
        guard let k = kind(c) else { return .gray }
        return Self.kinds.first { $0.of.contains(k) }?.color ?? .gray
    }
    /// Nom et taille, puis le genre d'un fichier.
    private func said(_ c: DiskMap.Cell, _ model: String) -> String {
        trFormat(model, c.name, Fmt.bytes(Double(c.size))) + (kind(c).map { ", " + tr($0) } ?? "")
    }
    private var legend: some View {
        HStack(spacing: 14) {
            ForEach([(Color.blue, "Dossiers, du bleu au violet")] + Self.kinds.map { ($0.color, $0.name) } + [(.gray, "Autres fichiers")], id: \.1) { k, n in
                HStack(spacing: 5) {
                    Circle().fill(k.opacity(0.75)).frame(width: 9, height: 9)
                    Text(tr(n)).lineLimit(1)
                }
            }
        }.font(.caption).foregroundStyle(.secondary).accessibilityElement(children: .combine)
    }
    private func tile(_ c: DiskMap.Cell, _ all: [DiskMap.Cell]) -> some View {
        let r = c.rect.insetBy(dx: min(1.5, c.rect.width / 4), dy: min(1.5, c.rect.height / 4)), on = m.picked == c.id
        let room = r.width > 58 && r.height > 24, corner = min(10, min(r.width, r.height) / 3)
        return Button {
            m.enter(c)
        } label: {
            ZStack(alignment: .topLeading) {
                if let n = c.node, n.folder, r.width > 90, r.height > 80 { Inner(node: n) }
                if room {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(c.name).font(.bulle(size: 11, weight: .semibold)).lineLimit(1).truncationMode(.middle)
                        if r.height > 38 { Text(Fmt.bytes(Double(c.size))).font(.bulle(size: 10)).opacity(0.8).lineLimit(1) }
                    }.padding(5)
                }
            }
            .frame(width: r.width, height: r.height, alignment: .topLeading)
            .background(color(c).opacity(on || m.over == c.id ? 0.55 : 0.32), in: .rect(cornerRadius: corner, style: .continuous))
            .tile(corner)
            .overlay { if on { RoundedRectangle(cornerRadius: corner, style: .continuous).strokeBorder(Color.accentColor, lineWidth: 2.5) } }
            .clipShape(.rect(cornerRadius: corner, style: .continuous))
        }
        .buttonStyle(PressStyle())
        .onContinuousHover { p in
            if case .active = p { if m.over != c.id { m.over = c.id } } else if m.over == c.id { m.over = nil }
        }
        .help(said(c, "%@, %@"))
        .accessibilityLabel(said(c, c.folder ? "Dossier %@, %@" : "%@, %@"))
        .offset(x: r.minX, y: r.minY)
    }

    /// Aperçu du contenu d'un dossier, en traits fins.
    private struct Inner: View {
        let node: DiskNode
        var body: some View {
            Canvas { g, size in
                let first = node.children.prefix(16), left = node.size - first.reduce(0) { $0 + $1.size }
                let l = (first.map { ($0.name, Double($0.size)) } + [("", Double(max(0, left)))]).sorted { $0.1 > $1.1 }
                let rects = Treemap.layout(l.map(\.1), CGRect(x: 5, y: 34, width: size.width - 10, height: size.height - 39))
                for (x, r) in zip(l, rects) where r.width > 6 && r.height > 6 {
                    let box = r.insetBy(dx: 1.5, dy: 1.5)
                    g.stroke(Path(roundedRect: box, cornerRadius: 3), with: .color(Look.ink.opacity(0.28)), lineWidth: 0.8)
                    guard box.width > 60, box.height > 20, !x.0.isEmpty else { continue }
                    var inside = g
                    inside.clip(to: Path(box.insetBy(dx: 4, dy: 2)))
                    inside.draw(
                        Text(verbatim: x.0).font(.bulle(size: 9.5)).foregroundStyle(Look.ink.opacity(0.65)), at: CGPoint(x: box.minX + 5, y: box.minY + 4),
                        anchor: .topLeading)
                }
            }.allowsHitTesting(false).accessibilityHidden(true)
        }
    }

    private var foot: some View {
        let cells = m.here.map { DiskMap.cells($0, CGSize(width: 100, height: 100)) } ?? []
        let c = m.over.flatMap { cells[safe: $0] } ?? m.picked.flatMap { cells[safe: $0] }
        let whole = Double(max(1, m.here?.size ?? 1))
        return HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                if let c {
                    Text(c.name).fontWeight(.medium).lineLimit(1).truncationMode(.middle)
                    let size = Fmt.bytes(Double(c.size)), part = Fmt.n(Double(c.size) / whole * 100, 2)
                    Text(
                        kind(c).map { trFormat("%@, soit %@ %% de ce dossier. Genre : %@", size, part, tr($0)) }
                            ?? trFormat("%@, soit %@ %% de ce dossier. Fichiers : %@", size, part, Fmt.n(Double(c.count)))
                    ).font(.caption).foregroundStyle(.secondary)
                } else {
                    Text(trFormat("Fichiers : %@", Fmt.n(Double(m.here?.files ?? 0)))).fontWeight(.medium)
                    Text(said).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                }
            }
            Spacer()
            Button(tr("Montrer dans le Finder")) { m.reveal(m.picked.flatMap { cells[safe: $0] }) }
        }.frame(height: 36)
    }
    private var said: String {
        let denied = m.result?.denied ?? 0, hint = tr("Flèches pour choisir, Entrée pour entrer, ⌫ pour remonter, Espace pour montrer dans le Finder.")
        return denied == 0 ? hint : trFormat("Dossiers fermés à Bulle, non comptés : %d.", denied) + " " + hint
    }
}
