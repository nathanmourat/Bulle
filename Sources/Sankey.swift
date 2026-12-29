import CoreGraphics
import Foundation

/// Diagramme de Sankey écrit en texte, une ligne par flux : « Panneaux PV [100 kWh] Onduleur ».
/// Commentaires : ' ou // ou #. Couleur d'une étape : « :Onduleur #E76624 ».
struct Sankey {
    struct Flow: Equatable {
        var from: Int, to: Int, value: Double
        var back = false
    }
    var names: [String] = [], flows: [Flow] = [], unit = "", colors: [Int: String] = [:]
    /// Lignes non comprises, écarts et boucles, en phrases.
    var notes: [String] = []
    static let maxNodes = 120, maxFlows = 400

    /// Unités d'énergie et de puissance : un mélange de kWh et de MWh est ramené à la première unité lue.
    private static let scale: [String: (kind: Int, factor: Double)] = [
        "W": (0, 1), "kW": (0, 1e3), "MW": (0, 1e6), "GW": (0, 1e9), "TW": (0, 1e12), "Wh": (1, 1), "kWh": (1, 1e3), "MWh": (1, 1e6), "GWh": (1, 1e9),
        "TWh": (1, 1e12),
        "J": (1, 1 / 3600.0), "kJ": (1, 1 / 3.6), "MJ": (1, 1 / 3.6 * 1e3), "GJ": (1, 1 / 3.6 * 1e6), "TJ": (1, 1 / 3.6 * 1e9), "g": (2, 1), "kg": (2, 1e3),
        "t": (2, 1e6)
    ]

    static func parse(_ text: String) -> Sankey {
        var s = Sankey(), index: [String: Int] = [:], wrong: [Int] = []
        func node(_ n: String) -> Int? {
            let k = String(n.prefix(60))
            if let i = index[k] { return i }
            guard s.names.count < maxNodes else { return nil }
            index[k] = s.names.count
            s.names.append(k)
            return s.names.count - 1
        }
        var colors: [(String, String)] = [], full = false
        for (n, raw) in text.prefix(60_000).split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).enumerated() {
            let l = raw.trimmingCharacters(in: .whitespaces)
            if l.isEmpty || l.hasPrefix("'") || l.hasPrefix("//") || l.hasPrefix("#") { continue }
            if l.hasPrefix(":"), let i = l.lastIndex(of: "#") {
                if Opts.rgb(String(l[i...])) != nil {
                    colors.append(
                        (
                            l[l.index(after: l.startIndex)..<i].trimmingCharacters(in: .whitespaces),
                            String(l[l.index(after: i)...]).trimmingCharacters(in: .whitespaces).uppercased()
                        ))
                } else {
                    wrong.append(n + 1)
                }
                continue
            }
            guard let a = l.firstIndex(of: "["), let b = l[a...].firstIndex(of: "]") else {
                wrong.append(n + 1)
                continue
            }
            let from = l[..<a].trimmingCharacters(in: .whitespaces), to = l[l.index(after: b)...].trimmingCharacters(in: .whitespaces)
            guard !from.isEmpty, !to.isEmpty, let v = amount(String(l[l.index(after: a)..<b])), v.value > 0 else {
                wrong.append(n + 1)
                continue
            }
            var value = v.value
            if s.unit.isEmpty {
                s.unit = v.unit
            } else if !v.unit.isEmpty, v.unit != s.unit {
                guard let x = scale[v.unit], let y = scale[s.unit], x.kind == y.kind else {
                    s.notes.append(trWith("Ligne {1} : l'unité « {2} » ne se compare pas à « {3} ».", "\(n + 1)", v.unit, s.unit))
                    continue
                }
                value *= x.factor / y.factor
            }
            guard value.isFinite, value > 0, s.flows.count < maxFlows, let i = node(from), let j = node(to) else {
                full = true
                continue
            }
            if i == j {
                s.notes.append(trWith("Ligne {1} : « {2} » va vers elle-même, le flux est laissé de côté.", "\(n + 1)", from))
                continue
            }
            if let k = s.flows.firstIndex(where: { $0.from == i && $0.to == j }) {
                s.flows[k].value += value
            } else {
                s.flows.append(Flow(from: i, to: j, value: value))
            }
        }
        if !wrong.isEmpty {
            s.notes.insert(
                trWith("Lignes non comprises : {1}. Écris « Source [100 kWh] Cible ».", wrong.prefix(8).map(String.init).joined(separator: ", ")), at: 0)
        }
        if full { s.notes.append(trWith("Trop de flux : {1} étapes et {2} flux au plus.", "\(maxNodes)", "\(maxFlows)")) }
        for (n, c) in colors { if let i = index[n] { s.colors[i] = c } }
        s.loops()
        s.balance()
        return s
    }
    /// « 100 », « 1 250,5 kWh », « 40 % »
    private static func amount(_ s: String) -> (value: Double, unit: String)? {
        guard s.count < 40, let m = s.wholeMatch(of: /\s*(\d[\d.,\u{20}\u{a0}\u{202f}]*(?:[eE][+-]?\d{1,3})?)\s*([^\d\s][^\d]{0,14})?/) else { return nil }
        let n = String(m.1).trimmingCharacters(in: .whitespaces), signs = n.filter { ",.".contains($0) }
        // Un seul signe est la décimale, point ou virgule, comme partout dans Bulle : « 96.125 » vaut 96,125.
        let v = CSVBytes.value(n, signs == "." ? CSVSigns.dot : CSVSigns.comma)
        return v.isFinite ? (v, m.2.map { $0.trimmingCharacters(in: .whitespaces) } ?? "") : nil
    }

    /// Un flux qui referme une boucle ne compte pas dans l'ordre des colonnes : il repasse sous le diagramme.
    private mutating func loops() {
        var state = [Int](repeating: 0, count: names.count), next = [[Int]](repeating: [], count: names.count)
        for (k, f) in flows.enumerated() { next[f.from].append(k) }
        for start in names.indices where state[start] == 0 {
            var stack = [(node: start, at: 0)]
            state[start] = 1
            while let top = stack.last {
                guard top.at < next[top.node].count else {
                    state[top.node] = 2
                    stack.removeLast()
                    continue
                }
                stack[stack.count - 1].at += 1
                let k = next[top.node][top.at], to = flows[k].to
                if state[to] == 1 {
                    flows[k].back = true
                } else if state[to] == 0 {
                    state[to] = 1
                    stack.append((to, 0))
                }
            }
        }
        for f in flows where f.back {
            notes.append(trWith("Boucle : « {1} » revient vers « {2} ». Ce flux passe sous le diagramme.", names[f.from], names[f.to]))
        }
    }

    func entering(_ i: Int) -> Double { flows.reduce(0) { $0 + ($1.to == i ? $1.value : 0) } }
    func leaving(_ i: Int) -> Double { flows.reduce(0) { $0 + ($1.from == i ? $1.value : 0) } }
    /// Ce qui entre dans une étape doit en sortir. Un écart de plus de 0,5 % est signalé.
    private mutating func balance() {
        for i in names.indices {
            let a = entering(i), b = leaving(i), most = max(a, b)
            guard a > 0, b > 0, abs(a - b) > most * 0.005 else { continue }
            notes.append(
                trWith(
                    "« {1} » : {2} entrent, {3} sortent, écart {4} ({5} %).", names[i], text(a), text(b), text(abs(a - b)), Fmt.n(abs(a - b) / most * 100, 2))
            )
        }
    }
    /// Un nombre tapé se retrouve tel quel, jusqu'à dix chiffres. Un nombre calculé (une conversion, un tiers) en garde quatre.
    func text(_ v: Double) -> String {
        let digits = (4...10).first { abs((Double(String(format: "%.\($0 - 1)e", v)) ?? 0) - v) <= abs(v) * 1e-12 } ?? 4
        return Fmt.n(v, digits) + (unit.isEmpty ? "" : " " + unit)
    }

    /// Teinte d'une étape : la sienne si elle est écrite, gris pour les pertes, sinon les huit teintes dans l'ordre d'arrivée.
    func hues(dark: Bool) -> [String] {
        var k = 0
        return names.indices.map { i in
            if let c = colors[i] { return c }
            if names[i].folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).contains(/\b(pertes?|loss(es)?|perdu|dissipe)/) {
                return FigureInk.hex(FigureInk.gray, dark: dark)
            }
            defer { k += 1 }
            return FigureInk.hex(k, dark: dark)
        }
    }
}

// MARK: - Mise en place

/// Positions calculées une fois ; l'écran, le PNG et le SVG dessinent la même chose.
struct SankeyPlan {
    struct Node { var column = 0, x = 0.0, y = 0.0, height = 0.0 }
    struct Band { var from = 0, to = 0, value = 0.0, back = false, width = 0.0, x0 = 0.0, y0 = 0.0, x1 = 0.0, y1 = 0.0, low = 0.0 }
    var size = CGSize.zero, nodes: [Node] = [], bands: [Band] = [], columns = 0
    static let bar = 16.0, pad = 34.0, edge = 14.0, side = 150.0      // pad : la place d'une étiquette de deux lignes ; side : celles de droite

    init(_ s: Sankey, _ given: CGSize) {
        guard !s.flows.isEmpty else {
            size = given
            return
        }
        nodes = Array(repeating: Node(), count: s.names.count)
        let ahead = s.flows.filter { !$0.back }
        place(columnsOf: ahead, count: s.names.count)
        columns = (nodes.map(\.column).max() ?? 0) + 1
        let groups = (0..<columns).map { c in nodes.indices.filter { nodes[$0].column == c } }
        let weight = s.names.indices.map { max(s.entering($0), s.leaving($0)) }
        let most = groups.map(\.count).max() ?? 1, loops = s.flows.filter(\.back)
        // Assez haut pour que deux étiquettes ne se touchent jamais, même avec beaucoup d'étapes.
        var height = max(given.height, Double(most) * (Self.pad + 10) + 2 * Self.edge), scale = Double.infinity
        for g in groups {
            scale = min(scale, (height - 2 * Self.edge - Double(g.count - 1) * Self.pad - Double(g.count)) / max(1e-300, g.reduce(0) { $0 + weight[$1] }))
        }
        if !loops.isEmpty {
            let under = loops.reduce(0) { $0 + $1.value }
            scale *= 0.8
            height = max(height, height * 0.8 + under * scale + 14 * Double(loops.count + 1))
        }
        guard scale.isFinite, scale > 0 else {
            size = given
            nodes = []
            return
        }
        let margin = loops.isEmpty ? 0 : 26.0, left = Self.edge + margin, right = max(left + 60, given.width - Self.edge - margin - Self.bar - Self.side)
        for i in nodes.indices {
            nodes[i].x = columns > 1 ? left + (right - left) * Double(nodes[i].column) / Double(columns - 1) : left
            nodes[i].height = max(1, weight[i] * scale)
        }
        let floor = loops.isEmpty ? height - Self.edge : height - Self.edge - loops.reduce(0) { $0 + $1.value * scale + 12 }
        settle(groups, ahead, floor)
        size = CGSize(width: given.width, height: height)
        connect(s.flows, scale, nodes.map { $0.y + $0.height }.max() ?? floor)
    }

    /// Colonne d'une étape : la plus longue suite de flux qui y mène. Une étape finale se range à droite.
    private mutating func place(columnsOf flows: [Sankey.Flow], count: Int) {
        for _ in 0..<count {
            var moved = false
            for f in flows where nodes[f.to].column < nodes[f.from].column + 1 {
                nodes[f.to].column = nodes[f.from].column + 1
                moved = true
            }
            if !moved { break }
        }
        let last = nodes.map(\.column).max() ?? 0, starts = Set(flows.map(\.from)), ends = Set(flows.map(\.to))
        for i in nodes.indices where !starts.contains(i) && ends.contains(i) { nodes[i].column = last }
        // Une source se place juste avant sa première cible : son flux ne traverse pas les autres étapes.
        for i in nodes.indices where starts.contains(i) && !ends.contains(i) {
            nodes[i].column = max(0, (flows.filter { $0.from == i }.map { nodes[$0.to].column }.min() ?? 1) - 1)
        }
    }
    /// Chaque étape se rapproche de ses voisines, puis les colonnes sont remises en ordre sans chevauchement.
    private mutating func settle(_ groups: [[Int]], _ flows: [Sankey.Flow], _ floor: Double) {
        for g in groups {
            var y = Self.edge
            for i in g {
                nodes[i].y = y
                y += nodes[i].height + Self.pad
            }
        }
        for round in 0..<40 {
            let pull = pow(0.96, Double(round))
            for g in round % 2 == 0 ? groups : groups.reversed() {
                for i in g {
                    var sum = 0.0, all = 0.0
                    for f in flows where f.from == i || f.to == i {
                        let o = nodes[f.from == i ? f.to : f.from]
                        sum += (o.y + o.height / 2) * f.value
                        all += f.value
                    }
                    if all > 0 { nodes[i].y += (sum / all - nodes[i].height / 2 - nodes[i].y) * pull }
                }
                spread(g, floor)
            }
        }
    }
    private mutating func spread(_ g: [Int], _ floor: Double) {
        let l = g.sorted { (nodes[$0].y + nodes[$0].height / 2, $0) < (nodes[$1].y + nodes[$1].height / 2, $1) }
        var y = Self.edge
        for i in l {
            nodes[i].y = max(nodes[i].y, y)
            y = nodes[i].y + nodes[i].height + Self.pad
        }
        y = floor
        for i in l.reversed() {
            nodes[i].y = max(Self.edge, min(nodes[i].y, y - nodes[i].height))
            y = nodes[i].y - Self.pad
        }
    }
    /// Les flux d'une étape s'empilent dans l'ordre de leurs voisines : ils se croisent le moins possible.
    private mutating func connect(_ flows: [Sankey.Flow], _ scale: Double, _ bottom: Double) {
        bands = flows.map { Band(from: $0.from, to: $0.to, value: $0.value, back: $0.back, width: $0.value * scale) }
        for i in nodes.indices {
            var y = nodes[i].y
            for k in bands.indices.filter({ bands[$0].from == i }).sorted(by: {
                (bands[$0].back ? 1e9 : nodes[bands[$0].to].y) < (bands[$1].back ? 1e9 : nodes[bands[$1].to].y)
            }) {
                bands[k].x0 = nodes[i].x + Self.bar
                bands[k].y0 = y + bands[k].width / 2
                y += bands[k].width
            }
            y = nodes[i].y
            for k in bands.indices.filter({ bands[$0].to == i }).sorted(by: {
                (bands[$0].back ? 1e9 : nodes[bands[$0].from].y) < (bands[$1].back ? 1e9 : nodes[bands[$1].from].y)
            }) {
                bands[k].x1 = nodes[i].x
                bands[k].y1 = y + bands[k].width / 2
                y += bands[k].width
            }
        }
        var y = bottom + 10
        for k in bands.indices where bands[k].back {
            bands[k].low = y + bands[k].width / 2
            y += bands[k].width + 10
        }
        if y + Self.edge > size.height { size.height = y + Self.edge }
    }

    /// Le trait d'un flux, à dessiner avec son épaisseur. Même texte pour le SVG et l'écran.
    func path(_ b: Band) -> [(Character, [CGPoint])] {
        if !b.back {
            let m = (b.x0 + b.x1) / 2
            return [("M", [CGPoint(x: b.x0, y: b.y0)]), ("C", [CGPoint(x: m, y: b.y0), CGPoint(x: m, y: b.y1), CGPoint(x: b.x1, y: b.y1)])]
        }
        let r = 18.0, a = b.x0 + r, z = b.x1 - r
        return [
            ("M", [CGPoint(x: b.x0, y: b.y0)]), ("C", [CGPoint(x: a + r, y: b.y0), CGPoint(x: a + r, y: b.low), CGPoint(x: b.x0, y: b.low)]),
            ("L", [CGPoint(x: b.x1, y: b.low)]),
            ("C", [CGPoint(x: z - r, y: b.low), CGPoint(x: z - r, y: b.y1), CGPoint(x: b.x1, y: b.y1)])
        ]
    }
    /// Étiquette à droite de l'étape. Un nom plus long que la place libre est coupé par « … ».
    func label(_ i: Int) -> (at: CGPoint, letters: Int) {
        let n = nodes[i], next = nodes.map(\.x).filter { $0 > n.x + 1 }.min() ?? size.width
        return (CGPoint(x: n.x + Self.bar + 7, y: n.y + n.height / 2), max(6, Int((next - n.x - Self.bar - 14) / 7.1)))
    }
    static func cut(_ s: String, _ n: Int) -> String { s.count <= n ? s : s.prefix(max(1, n - 1)).trimmingCharacters(in: .whitespaces) + "…" }
}

extension Sankey {
    /// Fichier SVG autonome. Tout texte tapé par l'utilisateur est échappé.
    func svg(_ size: CGSize, dark: Bool) -> String {
        let p = SankeyPlan(self, size), hue = hues(dark: dark), ink = dark ? "#FFFFFF" : "#191919", paper = dark ? "#1A1A1A" : "#FFFFFF"
        func n(_ v: Double) -> String { String(format: "%.2f", v) }
        let w = n(p.size.width), h = n(p.size.height)
        var out = "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"\(w)\" height=\"\(h)\" viewBox=\"0 0 \(w) \(h)\""
        out += " font-family=\"Helvetica, Arial, sans-serif\" font-size=\"12\">\n<rect width=\"100%\" height=\"100%\" fill=\"\(paper)\"/>\n"
        out += "<g fill=\"none\" stroke-opacity=\"0.45\">\n"
        for b in p.bands {
            let d = p.path(b).map { String($0.0) + $0.1.map { "\(n($0.x)) \(n($0.y))" }.joined(separator: " ") }.joined()
            let title = Self.escape("\(names[b.from]) → \(names[b.to]) : \(text(b.value))")
            out += "<path d=\"\(d)\" stroke=\"#\(hue[b.from])\" stroke-width=\"\(n(max(1, b.width)))\"><title>\(title)</title></path>\n"
        }
        out += "</g>\n"
        for (i, x) in p.nodes.enumerated() {
            let l = p.label(i)
            out += "<rect x=\"\(n(x.x))\" y=\"\(n(x.y))\" width=\"\(n(SankeyPlan.bar))\" height=\"\(n(x.height))\" rx=\"2\" fill=\"#\(hue[i])\"/>\n"
            let name = Self.escape(SankeyPlan.cut(names[i], l.letters)), value = Self.escape(text(max(entering(i), leaving(i)))), x = n(l.at.x)
            out += "<text x=\"\(x)\" y=\"\(n(l.at.y - 2))\" font-weight=\"600\" fill=\"\(ink)\">\(name)</text>\n"
            out += "<text x=\"\(x)\" y=\"\(n(l.at.y + 12))\" font-size=\"11\" fill=\"\(ink)\">\(value)</text>\n"
        }
        return out + "</svg>\n"
    }
    /// Les cinq signes réservés, et les caractères de commande que le XML refuse.
    static func escape(_ s: String) -> String {
        let clean = String(String.UnicodeScalarView(s.unicodeScalars.filter { $0.value >= 32 && $0.value != 0xFFFE && $0.value != 0xFFFF || $0.value == 9 }))
        return clean.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;").replacingOccurrences(of: "'", with: "&apos;")
    }
}
