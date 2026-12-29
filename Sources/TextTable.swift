import Foundation

/// Un tableau trouvé dans un texte : tabulations, points-virgules, virgules, barres Markdown ou colonnes alignées par des espaces.
struct TextGrid: Equatable {
    var rows: [[String]]
    /// Séparateur de départ : "\t", ";", ",", "|" (Markdown) ou " " (colonnes alignées).
    var sep: Character
    static let maxRows = 20_000, maxColumns = 300, maxSize = 1_000_000

    var width: Int { rows.first?.count ?? 0 }
    func column(_ i: Int) -> [String] { rows.compactMap { $0[safe: i] } }
    /// Les nombres d'une colonne, ou de tout le tableau si `i` est négatif. Chaque case est lue seule, l'en-tête ne compte pas.
    func numbers(_ i: Int = -1) -> NumberList {
        let l = titled ? Array(rows.dropFirst()) : rows
        return NumberList(i < 0 ? l.flatMap { $0 } : l.compactMap { $0[safe: i] }, cell: true)
    }
    /// La première ligne est sûrement un en-tête : un nom au-dessus de nombres, et aucun nombre sauf des années. « A | 12 » ou « - | 12 » n'en sont pas.
    private var titled: Bool {
        guard rows.count > 1, headed, let top = rows.first else { return false }
        func year(_ s: String) -> Bool { s.count == 4 && Int(s).map((1900...2100).contains) ?? false }
        guard !top.contains(where: { TextGrid.amount($0) && !year($0) }) else { return false }
        let below = (0..<width).map { i in column(i).dropFirst().filter { !$0.isEmpty } }
        if zip(top, below).contains(where: { !$0.isEmpty && !TextGrid.numeric($0) && !$1.isEmpty && $1.allSatisfy(TextGrid.numeric) }) { return true }
        let named = zip(top, below).filter { TextGrid.numeric($0.0) }
        return !named.isEmpty && named.contains { !$0.1.allSatisfy(year) }
    }
    /// Un nombre, seul ou avec son signe et son unité : « 12 », « ≈ 12 kg ».
    private static func amount(_ s: String) -> Bool {
        let c = Array(s), h = TextNumbers.scan(c, cell: true)
        guard h.count == 1, let one = h.first else { return false }
        let before = c[..<one.range.lowerBound].filter { !$0.isWhitespace && !"+-−–±≈~<>(€$£".contains($0) }
        let after = String(c[one.range.upperBound...].filter { !$0.isWhitespace && $0 != ")" })
        return before.isEmpty && (after.isEmpty || TextNumbers.unit(after))
    }

    // MARK: Lire

    static func parse(_ raw: String) -> TextGrid? {
        guard raw.utf8.count <= maxSize, raw.contains(where: { "\t;,| ".contains($0) }) else { return nil }
        let text = raw.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        let lines = text.split(separator: "\n").map(String.init).filter { !$0.allSatisfy { $0 == " " || $0 == "\u{a0}" } }
        guard !lines.isEmpty, lines.count <= maxRows else { return nil }
        if text.contains("\t"), let g = tabbed(text) { return g }
        guard lines.count > 1 else { return nil }
        return markdown(lines) ?? semicolons(text, lines) ?? numbers(lines) ?? commas(text, lines) ?? aligned(lines)
    }

    /// Même largeur pour toutes les lignes ; les plus courtes sont complétées si elles sont rares.
    private static func square(_ r: [[String]], _ sep: Character, strict: Double) -> TextGrid? {
        let n = r.map(\.count).max() ?? 0
        guard n > 1, n <= maxColumns, Double(r.filter { $0.count == n }.count) >= Double(r.count) * strict else { return nil }
        return TextGrid(rows: r.map { $0 + Array(repeating: "", count: n - $0.count) }, sep: sep)
    }
    private static func trim(_ s: some StringProtocol) -> String { s.trimmingCharacters(in: .whitespacesAndNewlines) }

    private static func tabbed(_ t: String) -> TextGrid? {
        let r = cells(t, "\t")
        // Une tabulation en début de ligne est un retrait de code, pas une colonne.
        guard r.count == 1 || r.filter({ $0.count > 1 && !$0[0].isEmpty }).count * 2 > r.count else { return nil }
        return square(r, "\t", strict: r.count > 2 ? 0.5 : 0)
    }
    private static func semicolons(_ t: String, _ lines: [String]) -> TextGrid? {
        guard lines[0].contains(";") else { return nil }
        let r = cells(t, ";")
        // Un relevé de banque finit aussi ses lignes par « ; » : ce n'est du code que s'il en a les signes.
        if ClipKind.code(t), t.contains(where: { "(){}=".contains($0) }) || Set(r.map(\.count)).count > 1 || r[0].count < 3 { return nil }
        guard let g = square(r, ";", strict: 0.8), g.rows.contains(where: { !($0.last ?? "").isEmpty }) || g.width > 2 else { return nil }
        return g
    }
    private static func commas(_ t: String, _ lines: [String]) -> TextGrid? {
        guard lines[0].contains(","), !ClipKind.code(t), let g = split(t) else { return nil }
        // Des phrases ont aussi des virgules : au-delà de quelques mots par case, ce n'est plus un tableau.
        let all = g.rows.flatMap { $0 }, words = all.reduce(0) { $0 + $1.split(separator: " ").count }
        return Double(words) / Double(max(1, all.count)) <= 3.5 ? g : nil
    }
    /// « 12,5 € » sur chaque ligne est une liste de décimaux. « Pompe, 1,5 kW » a deux colonnes : la virgule du nombre n'en sépare pas.
    private static func split(_ t: String) -> TextGrid? {
        var c = Array(t), apart = 0, spaced = true, sure = false, quoted = false, decimals: [Int] = [], last = (yes: false, end: 0)
        for i in c.indices {
            if c[i] == "\"" { quoted.toggle() }
            guard c[i] == ",", !quoted else { continue }
            if i >= last.end { last = TextNumbers.decimal(c, i) }
            if last.yes { decimals.append(i); sure = sure || TextNumbers.surely(c, i); continue }
            apart += 1
            if i + 1 < c.count, !c[i + 1].isWhitespace { spaced = false }
        }
        guard apart > 0 else { return nil }
        let every = square(cells(t, ","), ",", strict: 1)
        guard !decimals.isEmpty else { return every }
        // Les virgules des nombres sont mises de côté le temps de couper.
        let mark: Character = "\u{1}"
        for i in decimals { c[i] = mark }
        let some = square(cells(String(c), ",").map { $0.map { $0.replacingOccurrences(of: String(mark), with: ",") } }, ",", strict: 1)
        // Dans un fichier CSV rien ne suit la virgule : « a,1,2 » a trois colonnes. Avec une espace, « a, 1,2 » en a deux. « a,1,05 » aussi.
        return spaced || sure ? some ?? every : every ?? some
    }
    /// Une virgule à la fin sépare : « 1,5, 2,5 » se coupe aux virgules.
    private static func number(_ s: String) -> Bool { s.contains(where: \.plainDigit) && s.last != "," }
    /// « 1 2 3 » puis « 4 5 6 » : une matrice écrite avec des espaces simples. « 1 250 » puis « 980 » : une seule colonne, donc pas un tableau.
    private static func numbers(_ lines: [String]) -> TextGrid? {
        guard lines.allSatisfy({ l in l.allSatisfy { $0 == " " || $0.tightSpace || $0.plainDigit || "+-.,eE%".contains($0) } }) else { return nil }
        let r = TextNumbers.split(lines)
        guard r.allSatisfy({ $0.allSatisfy(number) }) else { return nil }
        return square(r, " ", strict: 1)
    }
    private static func markdown(_ lines: [String]) -> TextGrid? {
        let l = lines.map(trim)
        guard l.allSatisfy({ $0.contains("|") }), l.contains(where: rule) else { return nil }
        let r = l.filter { !rule($0) }.map { line -> [String] in
            var out: [String] = [], now = "", escaped = false
            for ch in line {
                if escaped {
                    now += ch == "|" || ch == "\\" ? String(ch) : "\\" + String(ch); escaped = false
                } else if ch == "\\" {
                    escaped = true
                } else if ch == "|" {
                    out.append(trim(now)); now = ""
                } else {
                    now.append(ch)
                }
            }
            out.append(trim(now) + (escaped ? "\\" : ""))
            if line.hasPrefix("|") { out.removeFirst() }
            if line.hasSuffix("|"), out.last == "" { out.removeLast() }
            return out
        }
        return square(r, "|", strict: 0.5)
    }
    /// La ligne « |---|---:| » qui sépare l'en-tête.
    private static func rule(_ s: String) -> Bool { s.contains("--") && s.allSatisfy { "|-: ".contains($0) } }

    /// Colonnes séparées par deux espaces ou plus, ou par une bande vide commune à toutes les lignes.
    private static func aligned(_ lines: [String]) -> TextGrid? {
        let r = lines.map { l in l.split(separator: /[ \u{a0}]{2,}/).map(trim).filter { !$0.isEmpty } }
        if let g = square(r, " ", strict: 1) { return g }
        let c = lines.map(Array.init), n = c.map(\.count).max() ?? 0
        guard n <= 600, lines.count <= 2000, lines.contains(where: { trim($0).contains("  ") }) else { return nil }
        var cuts: [Range<Int>] = [], from: Int?
        for x in 0...n {
            let empty = x < n && c.allSatisfy { x >= $0.count || $0[x] == " " }
            if empty { from = from ?? x } else if let f = from { if x - f > 1, f > 0 { cuts.append(f..<x) }; from = nil }
        }
        guard !cuts.isEmpty else { return nil }
        let edges = [0] + cuts.map(\.upperBound) + [n]
        let rows = c.map { l in zip(edges, edges.dropFirst()).map { a, b in a < l.count ? trim(String(l[a..<min(b, l.count)])) : "" } }
        return square(rows, " ", strict: 1)
    }

    /// Cases séparées par un signe, avec les guillemets des tableurs : "a;b" et "" pour un guillemet.
    static func cells(_ t: String, _ sep: Character) -> [[String]] {
        var rows: [[String]] = [], row: [String] = [], now = "", quoted = false, was = false
        let c = Array(t)
        func close() { row.append(was ? now : trim(now)); now = ""; was = false }
        func end() { close(); if row.contains(where: { !$0.isEmpty }) { rows.append(row) }; row = [] }
        var i = 0
        while i < c.count {
            let ch = c[i]
            if quoted {
                if ch == "\"", i + 1 < c.count, c[i + 1] == "\"" { now.append(ch); i += 1 } else if ch == "\"" { quoted = false } else { now.append(ch) }
            } else if ch == "\"", trim(now).isEmpty {
                quoted = true; was = true; now = ""
            } else if ch == sep {
                close()
            } else if ch == "\n" {
                end()
            } else {
                now.append(ch)
            }
            i += 1
        }
        // Un guillemet jamais refermé : le texte n'est pas un export de tableur, on coupe simplement.
        if quoted { return t.split(separator: "\n").map { $0.split(separator: sep, omittingEmptySubsequences: false).map(trim) } }
        end()
        return rows
    }

    // MARK: Transformer

    var transposed: TextGrid { TextGrid(rows: (0..<width).map { i in rows.map { $0[safe: i] ?? "" } }, sep: sep) }

    /// Une virgule décimale dans un tableau séparé par des virgules le casserait : il passe au point-virgule.
    func decimals(comma: Bool) -> TextGrid {
        TextGrid(rows: rows.map { $0.map(comma ? TextNumbers.toComma : TextNumbers.toPoint) }, sep: comma && sep == "," ? ";" : sep)
    }

    /// Le même tableau avec des virgules décimales, ou nil si aucun nombre ne change : inutile alors de changer le séparateur.
    var commas: String? { let g = decimals(comma: true); return g.rows == rows ? nil : g.text }

    /// Points décimaux dans un texte. Entre « x,y » et « 1,2 », la virgule sépare deux colonnes : seules les cases se convertissent.
    static func points(_ s: String) -> String {
        guard let g = parse(s), g.sep == ",", !s.contains(", ") else { return TextNumbers.toPoint(s) }
        let new = g.decimals(comma: false)
        return new.rows == g.rows ? s : new.text
    }

    static func numeric(_ s: String) -> Bool {
        let c = Array(s), h = TextNumbers.scan(c, cell: true); return h.count == 1 && !c.contains { $0.isLetter && !"eEkWhVAMGo".contains($0) }
    }
    /// Une colonne de nombres s'aligne à droite.
    private var numericColumns: [Bool] {
        (0..<width).map { i in
            let l = column(i).dropFirst(headed ? 1 : 0).filter { !$0.isEmpty }
            return !l.isEmpty && l.allSatisfy(TextGrid.numeric)
        }
    }
    /// La première ligne sert d'en-tête, sauf si elle ne contient que des nombres.
    var headed: Bool { !(rows.first ?? []).allSatisfy { $0.isEmpty || TextGrid.numeric($0) } }

    // MARK: Écrire

    /// Le même genre de texte qu'au départ. Les colonnes alignées par des espaces repassent en tabulations.
    var text: String {
        switch sep {
        case "|": markdown
        case " ", "\t": tabs
        default: TextTools.csv(rows, String(sep))
        }
    }
    var tabs: String {
        rows.map { $0.map { $0.replacingOccurrences(of: "\t", with: " ").replacingOccurrences(of: "\n", with: " ") }.joined(separator: "\t") }.joined(
            separator: "\n")
    }

    var markdown: String {
        let right = numericColumns
        let safe = rows.map { $0.map { TextGrid.clean($0).replacingOccurrences(of: "\n", with: "<br>") } }
        let head = headed ? safe[0] : Array(repeating: "", count: width), body = headed ? Array(safe.dropFirst()) : safe
        // Une case très longue ne doit pas élargir toutes les autres.
        let size = (0..<width).map { i in min(40, max(3, ([head] + body).map { $0[i].count }.max() ?? 3)) }
        func line(_ r: [String]) -> String {
            "| "
                + r.indices.map { i in
                    let gap = String(repeating: " ", count: max(0, size[i] - r[i].count))
                    return right[i] ? gap + r[i] : r[i] + gap
                }.joined(separator: " | ") + " |"
        }
        let rule =
            "| " + size.indices.map { String(repeating: "-", count: size[$0] - (right[$0] ? 1 : 0)) + (right[$0] ? ":" : "") }.joined(separator: " | ")
            + " |"
        return ([line(head), rule] + body.map(line)).joined(separator: "\n")
    }
    private static func clean(_ s: String) -> String { s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "|", with: "\\|") }

    var latex: String {
        let columns = numericColumns.map { $0 ? "r" : "l" }.joined()
        let l = rows.map { "  " + $0.map(TextGrid.escaped).joined(separator: " & ") + " \\\\" }
        let head = headed && l.count > 1 ? [l[0], "  \\hline"] : [], body = headed && l.count > 1 ? Array(l.dropFirst()) : l
        return (["\\begin{tabular}{\(columns)}", "  \\hline"] + head + body + ["  \\hline", "\\end{tabular}"]).joined(separator: "\n")
    }
    /// Signes réservés de LaTeX, traités un par un : l'un ne doit pas transformer ce qu'a écrit l'autre.
    static func escaped(_ s: String) -> String {
        s.reduce(into: "") { out, ch in
            switch ch {
            case "&", "%", "$", "#", "_", "{", "}": out += "\\" + String(ch)
            case "\\": out += "\\textbackslash{}"
            case "~": out += "\\textasciitilde{}"
            case "^": out += "\\textasciicircum{}"
            case "\u{a0}": out += "~"
            case "\u{202f}": out += "\\,"
            case "\n", "\r\n", "\t": out += " "
            default: out.append(ch)
            }
        }
    }
}
