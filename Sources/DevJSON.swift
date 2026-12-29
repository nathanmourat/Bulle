import Foundation

// JSON lu et écrit sans rien perdre : l'ordre des clés et les grands nombres restent tels quels.
// JSONSerialization arrondit un identifiant de 19 chiffres et mélange les clés, d'où ce lecteur.

indirect enum JSONValue: Equatable {
    case null, bool(Bool), number(String), text(String), list([JSONValue]), object([Pair])
    struct Pair: Equatable { let key: String; let value: JSONValue }

    /// Taille au-delà de laquelle Bulle refuse : 5 Mo de texte.
    static let limit = 5_000_000
    static let deepest = 200
    /// L'écriture s'arrête là : une longue liste au fond de 200 niveaux deviendrait surtout des espaces, par centaines de mégaoctets.
    static let longest = 40_000_000

    static func read(_ s: String) throws -> JSONValue {
        var r = JSONReader(s)
        return try r.whole()
    }

    /// Ce que contient la racine, en mots.
    var summary: String {
        switch self {
        case .list(let l): trFormat("Une liste, éléments : %d", l.count)
        case .object(let p): trFormat("Un objet, clés : %d", p.count)
        case .text: tr("Un texte seul")
        case .number: tr("Un nombre seul")
        case .bool: tr("Vrai ou faux")
        case .null: tr("Une valeur vide")
        }
    }

    // MARK: Écriture

    /// Sur plusieurs lignes, deux espaces par niveau ; ou d'un seul tenant.
    func written(compact: Bool = false) -> String {
        var out = ""
        write(&out, 0, compact)
        return out
    }
    private func write(_ out: inout String, _ level: Int, _ compact: Bool) {
        guard out.utf8.count < Self.longest else { return }
        switch self {
        case .null: out += "null"
        case .bool(let b): out += b ? "true" : "false"
        case .number(let n): out += n
        case .text(let t): Self.quote(t, &out)
        case .list(let l):
            guard !l.isEmpty else { out += "[]"; return }
            out += "["
            for (i, v) in l.enumerated() {
                Self.turn(&out, i == 0, level + 1, compact)
                v.write(&out, level + 1, compact)
            }
            if !compact { out += "\n" + String(repeating: "  ", count: level) }
            out += "]"
        case .object(let p):
            guard !p.isEmpty else { out += "{}"; return }
            out += "{"
            for (i, x) in p.enumerated() {
                Self.turn(&out, i == 0, level + 1, compact)
                Self.quote(x.key, &out)
                out += compact ? ":" : ": "
                x.value.write(&out, level + 1, compact)
            }
            if !compact { out += "\n" + String(repeating: "  ", count: level) }
            out += "}"
        }
    }
    private static func turn(_ out: inout String, _ first: Bool, _ level: Int, _ compact: Bool) {
        guard out.utf8.count < longest else { return }
        if !first { out += "," }
        if !compact { out += "\n" + String(repeating: "  ", count: level) }
    }
    private static func quote(_ s: String, _ out: inout String) {
        out += "\""
        for u in s.unicodeScalars {
            switch u {
            case "\"": out += "\\\""
            case "\\": out += "\\\\"
            case "\n": out += "\\n"
            case "\r": out += "\\r"
            case "\t": out += "\\t"
            default:
                if u.value < 0x20 { out += String(format: "\\u%04x", u.value) } else { out.unicodeScalars.append(u) }
            }
        }
        out += "\""
    }
}

/// Où le texte cesse d'être du JSON, et pourquoi.
struct JSONError: Error, Equatable {
    let line: Int, column: Int, why: String
    var said: String { line == 0 ? tr(why) : trFormat("Ligne %d, colonne %d : %@", line, column, tr(why)) }
}

struct JSONReader {
    private let b: [UInt8]
    private var i = 0
    init(_ s: String) { b = Array(s.utf8) }

    mutating func whole() throws -> JSONValue {
        guard b.count <= JSONValue.limit else { throw JSONError(line: 0, column: 0, why: "Ce texte dépasse 5 Mo.") }
        if b.starts(with: [0xEF, 0xBB, 0xBF]) { i = 3 }
        space()
        guard i < b.count else { throw JSONError(line: 0, column: 0, why: "Le texte est vide.") }
        let v = try value(0)
        space()
        if i < b.count { throw fail("il reste du texte après la fin") }
        return v
    }

    private func fail(_ why: String, at p: Int? = nil) -> JSONError {
        let end = min(p ?? i, b.count)
        let before = b[0..<end]
        let line = before.reduce(1) { $0 + ($1 == 10 ? 1 : 0) }
        let start = before.lastIndex(of: 10).map { $0 + 1 } ?? 0
        // Les octets de suite d'une lettre accentuée ne comptent pas comme des colonnes.
        let column = b[start..<end].reduce(1) { $0 + ($1 & 0xC0 == 0x80 ? 0 : 1) }
        return JSONError(line: line, column: column, why: why)
    }
    private mutating func space() { while i < b.count, [32, 9, 10, 13].contains(b[i]) { i += 1 } }

    private mutating func value(_ depth: Int) throws -> JSONValue {
        guard depth < JSONValue.deepest else { throw fail("plus de 200 niveaux imbriqués") }
        guard i < b.count else { throw fail("il manque la fin") }
        switch b[i] {
        case UInt8(ascii: "{"): return try object(depth)
        case UInt8(ascii: "["): return try list(depth)
        case UInt8(ascii: "\""): return .text(try string())
        case UInt8(ascii: "'"): throw fail("les textes s'écrivent entre guillemets doubles")
        case UInt8(ascii: "/"): throw fail("les commentaires n'existent pas en JSON")
        case UInt8(ascii: "-"), 48...57: return .number(try number())
        default:
            for (w, v) in [("true", JSONValue.bool(true)), ("false", .bool(false)), ("null", .null)] where b[i...].starts(with: w.utf8) {
                i += w.utf8.count
                return v
            }
            throw fail("valeur inconnue : un texte se met entre guillemets")
        }
    }

    private mutating func object(_ depth: Int) throws -> JSONValue {
        i += 1
        var out: [JSONValue.Pair] = []
        space()
        if i < b.count, b[i] == UInt8(ascii: "}") { i += 1; return .object(out) }
        while true {
            space()
            guard i < b.count else { throw fail("il manque une accolade fermante") }
            guard b[i] == UInt8(ascii: "\"") else {
                throw fail(b[i] == UInt8(ascii: "}") ? "une virgule de trop avant l'accolade" : "une clé s'écrit entre guillemets doubles")
            }
            let k = try string()
            space()
            guard i < b.count, b[i] == UInt8(ascii: ":") else { throw fail("il manque les deux-points après la clé") }
            i += 1
            space()
            out.append(.init(key: k, value: try value(depth + 1)))
            space()
            guard i < b.count else { throw fail("il manque une accolade fermante") }
            if b[i] == UInt8(ascii: "}") { i += 1; return .object(out) }
            guard b[i] == UInt8(ascii: ",") else { throw fail("il manque une virgule ou une accolade fermante") }
            i += 1
        }
    }

    private mutating func list(_ depth: Int) throws -> JSONValue {
        i += 1
        var out: [JSONValue] = []
        space()
        if i < b.count, b[i] == UInt8(ascii: "]") { i += 1; return .list(out) }
        while true {
            space()
            if i < b.count, b[i] == UInt8(ascii: "]") { throw fail("une virgule de trop avant le crochet") }
            out.append(try value(depth + 1))
            space()
            guard i < b.count else { throw fail("il manque un crochet fermant") }
            if b[i] == UInt8(ascii: "]") { i += 1; return .list(out) }
            guard b[i] == UInt8(ascii: ",") else { throw fail("il manque une virgule ou un crochet fermant") }
            i += 1
        }
    }

    /// Gardé en texte : 9007199254740993 et 1.50 ressortent sans changer.
    private mutating func number() throws -> String {
        let start = i
        func digit() -> Bool { i < b.count && (48...57).contains(b[i]) }
        if b[i] == UInt8(ascii: "-") { i += 1 }
        guard digit() else { throw fail("nombre mal écrit", at: start) }
        if b[i] == 48 { i += 1; if digit() { throw fail("un nombre ne commence pas par zéro", at: start) } } else { while digit() { i += 1 } }
        if i < b.count, b[i] == UInt8(ascii: ".") {
            i += 1
            guard digit() else { throw fail("nombre mal écrit", at: start) }
            while digit() { i += 1 }
        }
        if i < b.count, b[i] == UInt8(ascii: "e") || b[i] == UInt8(ascii: "E") {
            i += 1
            if i < b.count, b[i] == UInt8(ascii: "+") || b[i] == UInt8(ascii: "-") { i += 1 }
            guard digit() else { throw fail("nombre mal écrit", at: start) }
            while digit() { i += 1 }
        }
        return String(decoding: b[start..<i], as: UTF8.self)
    }

    private mutating func string() throws -> String {
        let open = i
        i += 1
        var out: [UInt8] = []
        while i < b.count {
            let c = b[i]
            if c == UInt8(ascii: "\"") { i += 1; return String(decoding: out, as: UTF8.self) }
            if c < 0x20 { throw fail(c == 10 || c == 13 ? "un texte passe à la ligne : il faut écrire \\n" : "caractère invisible dans un texte") }
            guard c == UInt8(ascii: "\\") else { out.append(c); i += 1; continue }
            i += 1
            guard i < b.count else { break }
            switch b[i] {
            case UInt8(ascii: "\""), UInt8(ascii: "\\"), UInt8(ascii: "/"): out.append(b[i])
            case UInt8(ascii: "n"): out.append(10)
            case UInt8(ascii: "r"): out.append(13)
            case UInt8(ascii: "t"): out.append(9)
            case UInt8(ascii: "b"): out.append(8)
            case UInt8(ascii: "f"): out.append(12)
            case UInt8(ascii: "u"): out += Array(String(Character(try escape())).utf8)
            default: throw fail("caractère inconnu après une barre oblique inverse")
            }
            i += 1
        }
        throw fail("il manque un guillemet fermant", at: open)
    }

    /// Quatre chiffres après \u, et la seconde moitié d'une paire pour un émoji. Une moitié seule devient « � ».
    private mutating func escape() throws -> Unicode.Scalar {
        func four(_ p: Int) -> UInt32? {
            guard p + 4 <= b.count else { return nil }
            let s = String(decoding: b[p..<(p + 4)], as: UTF8.self)
            return s.utf8.allSatisfy { Character(Unicode.Scalar($0)).isHexDigit } ? UInt32(s, radix: 16) : nil
        }
        guard let a = four(i + 1) else { throw fail("il faut quatre chiffres après \\u") }
        i += 4
        if (0xD800..<0xDC00).contains(a), i + 2 < b.count, b[i + 1] == UInt8(ascii: "\\"), b[i + 2] == UInt8(ascii: "u"),
            let z = four(i + 3), (0xDC00..<0xE000).contains(z)
        {
            i += 6
            return Unicode.Scalar(0x10000 + (a - 0xD800) << 10 + (z - 0xDC00)) ?? "\u{fffd}"
        }
        return Unicode.Scalar(a) ?? "\u{fffd}"
    }
}
