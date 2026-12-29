import Foundation

// Tableaux en texte : CSV avec « ; », « , » ou tabulation, et passage de JSON à CSV dans les deux sens.

enum CodeCSV {
    /// Dans cet ordre à égalité : « 1,5;2,5 » se coupe aussi bien aux virgules, et c'est le point-virgule qui a raison.
    static let separators: [Character] = [";", "\t", ",", "|"]
    static let maxRows = 200_000, maxCells = 3_000_000

    /// Celui qui coupe les premières lignes en un même nombre de cases. Ce qui est entre guillemets ne compte pas.
    static func separator(_ s: String) -> Character {
        var best: (Character, Int) = (";", 0)
        for c in separators {
            guard let rows = try? read(String(s.prefix(20_000)), sep: c, limit: 12), let first = rows.first?.count, first > 1 else { continue }
            // La dernière ligne de l'extrait peut être coupée au milieu.
            let seen = rows.count > 2 ? rows.dropLast() : rows[...]
            let score = seen.filter { $0.count == first }.count * 1000 / seen.count
            if score > best.1 { best = (c, score) }
        }
        return best.0
    }

    /// Une case entre guillemets peut contenir le séparateur, un retour à la ligne, et des guillemets doublés.
    static func read(_ s: String, sep: Character? = nil, limit: Int = maxRows) throws -> [[String]] {
        guard s.utf8.count <= JSONValue.limit else { throw JSONError(line: 0, column: 0, why: "Ce texte dépasse 5 Mo.") }
        let cut = (sep ?? separator(s)).unicodeScalars.first ?? ";"
        var rows: [[String]] = [], row: [String] = [], cell = String.UnicodeScalarView()
        var inside = false, quoted = false, line = 1, opened = 1, cells = 0
        let u = Array(s.unicodeScalars)
        var i = u.first == "\u{feff}" ? 1 : 0
        func close() throws {
            row.append(String(cell))
            cell = String.UnicodeScalarView()
            cells += 1
            if cells > maxCells { throw JSONError(line: 0, column: 0, why: "Ce tableau est trop grand pour Bulle.") }
        }
        /// Une ligne vide est sautée, sauf si sa case vide est écrite entre guillemets.
        func turn() throws {
            try close()
            if row != [""] || quoted { rows.append(row) }
            row = []
            quoted = false
        }
        while i < u.count {
            let c = u[i]
            if inside {
                if c == "\"" {
                    if i + 1 < u.count, u[i + 1] == "\"" { cell.append("\""); i += 1 } else { inside = false }
                } else {
                    if c == "\n" { line += 1 }
                    cell.append(c)
                }
            } else if c == "\"", cell.isEmpty {
                inside = true
                quoted = true
                opened = line
            } else if c == cut {
                try close()
            } else if c == "\n" || c == "\r" {
                if c == "\r", i + 1 < u.count, u[i + 1] == "\n" { i += 1 }
                line += 1
                try turn()
                if rows.count >= limit { return rows }
            } else {
                cell.append(c)
            }
            i += 1
        }
        if inside { throw JSONError(line: opened, column: 1, why: "il manque un guillemet fermant") }
        if !cell.isEmpty || !row.isEmpty || quoted { try turn() }
        return rows
    }

    static func write(_ rows: [[String]], sep: String) -> String {
        rows.map { r in
            // Une ligne d'une seule case vide ressemblerait à une ligne sautée.
            if r == [""] { return "\"\"" }
            return r.map { cell(String($0), sep) }.joined(separator: sep)
        }.joined(separator: "\n")
    }
    private static func cell(_ c: String, _ sep: String) -> String {
        let risky = c.unicodeScalars.contains { $0 == "\"" || $0 == "\n" || $0 == "\r" || $0 == sep.unicodeScalars.first }
        guard risky || c.first == " " || c.last == " " else { return c }
        // Signe par signe : un guillemet suivi d'un accent isolé ne compte que pour un caractère, et ne serait pas doublé.
        var out = String.UnicodeScalarView("\"".unicodeScalars)
        for s in c.unicodeScalars { out.append(s); if s == "\"" { out.append(s) } }
        out.append("\"")
        return String(out)
    }
}

enum JSONTable {
    /// Une liste d'objets devient un tableau : une ligne par objet, une colonne par clé, « adresse.ville » pour un objet dans l'objet.
    /// Une liste dans une case reste écrite en JSON.
    static func rows(_ v: JSONValue, comma: Bool = false) throws -> [[String]] {
        let items: [JSONValue]
        switch v {
        case .list(let l): items = l
        case .object: items = [v]
        default: throw JSONError(line: 0, column: 0, why: "Il faut une liste ou un objet pour faire un tableau.")
        }
        guard !items.isEmpty else { throw JSONError(line: 0, column: 0, why: "La liste est vide.") }
        guard items.count <= CodeCSV.maxRows else { throw JSONError(line: 0, column: 0, why: "Ce tableau est trop grand pour Bulle.") }
        let objects = items.filter { if case .object = $0 { true } else { false } }.count
        if objects == 0 { return plain(items, comma) }
        guard objects == items.count else { throw JSONError(line: 0, column: 0, why: "La liste mélange des objets et des valeurs seules.") }

        var columns: [[String]: Int] = [:], names: [[String]] = [], lines: [[Int: String]] = []
        for x in items {
            var line: [Int: String] = [:]
            flat(x, []) { path, value in
                let k = columns[path] ?? names.count
                if k == names.count { columns[path] = k; names.append(path) }
                line[k] = text(value, comma)
            }
            lines.append(line)
            guard names.count <= 2000, names.count * items.count <= CodeCSV.maxCells else {
                throw JSONError(line: 0, column: 0, why: "Ce tableau est trop grand pour Bulle.")
            }
        }
        guard !names.isEmpty else { throw JSONError(line: 0, column: 0, why: "Les objets sont vides.") }
        return [names.map { $0.joined(separator: ".") }] + lines.map { l in names.indices.map { l[$0] ?? "" } }
    }
    private static func plain(_ l: [JSONValue], _ comma: Bool) -> [[String]] {
        let grid = l.allSatisfy { if case .list = $0 { true } else { false } }
        guard grid else { return [[tr("valeur")]] + l.map { [text($0, comma)] } }
        return l.map { r in if case .list(let c) = r { c.map { text($0, comma) } } else { [] } }
    }
    private static func flat(_ v: JSONValue, _ path: [String], _ put: ([String], JSONValue) -> Void) {
        if case .object(let p) = v, !p.isEmpty || path.isEmpty { p.forEach { flat($0.value, path + [$0.key], put) } } else { put(path, v) }
    }
    private static func text(_ v: JSONValue, _ comma: Bool) -> String {
        switch v {
        case .null: ""
        case .bool(let b): b ? "true" : "false"
        case .number(let n): comma ? n.replacingOccurrences(of: ".", with: ",") : n
        case .text(let t): t
        default: v.written(compact: true)
        }
    }

    /// La première ligne donne les clés. Une case vide devient null, un nombre écrit comme en JSON reste un nombre.
    static func value(_ rows: [[String]], comma: Bool = false) throws -> JSONValue {
        guard let head = rows.first, rows.count > 1 else {
            throw JSONError(line: 0, column: 0, why: "Il faut une ligne de titres et au moins une ligne de valeurs.")
        }
        let width = rows.map(\.count).max() ?? 0
        guard width <= 2000, width * rows.count <= CodeCSV.maxCells else { throw JSONError(line: 0, column: 0, why: "Ce tableau est trop grand pour Bulle.") }
        var names: [String] = [], used = Set<String>()
        for i in 0..<width {
            let raw = (head[safe: i] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let base = raw.isEmpty ? trFormat("colonne %d", i + 1) : raw
            var name = base, k = 2
            while !used.insert(name).inserted { name = "\(base) (\(k))"; k += 1 }
            names.append(name)
        }
        return .list(
            rows.dropFirst().map { r in
                .object(names.enumerated().map { .init(key: $1, value: cell(r[safe: $0] ?? "", comma)) })
            })
    }
    private static func cell(_ s: String, _ comma: Bool) -> JSONValue {
        if s.isEmpty { return .null }
        if s == "true" || s == "false" { return .bool(s == "true") }
        let n = comma ? s.replacingOccurrences(of: ",", with: ".") : s
        // « 0692… » garde son zéro : ce n'est pas un nombre en JSON.
        guard n.utf8.count < 400, let c = n.utf8.first, c == 45 || (48...57).contains(c), case .number(let v)? = try? JSONValue.read(n), v == n else {
            return .text(s)
        }
        return .number(v)
    }
}
