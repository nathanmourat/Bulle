import Foundation

/// Espaces, caractères invisibles et lignes : le ménage qui ne change aucun mot.
enum TextSpaces {
    /// Signes sans dessin, souvent venus d'un PDF ou d'une page web.
    private static let ghosts: Set<UInt32> = [
        0xAD, 0x180E, 0x200B, 0x2060, 0xFEFF, 0xFFFC, 0x202A, 0x202B, 0x202C, 0x202D, 0x202E, 0x2066, 0x2067, 0x2068, 0x2069
    ]
    /// Ceux-ci servent aux émojis composés et à d'autres écritures : retirés seulement dans du texte latin.
    private static let joiners: Set<UInt32> = [0x200C, 0x200D, 0x200E, 0x200F]

    private static func latin(_ s: UnicodeScalar?) -> Bool { s.map { $0.value < 0x250 || (0x2000...0x206F).contains($0.value) } ?? true }

    static func visible(_ s: String) -> String {
        let u = Array(s.unicodeScalars)
        var out = String.UnicodeScalarView()
        for (i, x) in u.enumerated() {
            let v = x.value
            if ghosts.contains(v) || v < 32 && v != 9 && v != 10 && v != 13 || v == 127 { continue }
            if joiners.contains(v), latin(i > 0 ? u[i - 1] : nil), latin(i + 1 < u.count ? u[i + 1] : nil) { continue }
            switch v {
            case 0x2028, 0x2029, 0x85: out.append("\n")
            case 0x2000...0x200A, 0x3000, 0x205F: out.append(" ")
            default: out.append(x)
            }
        }
        return String(out).replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
    }
    /// Espaces doubles, espaces en fin de ligne et caractères invisibles. Les retraits en début de ligne et les tabulations restent.
    static func clean(_ s: String) -> String {
        visible(s).components(separatedBy: "\n").map { line in
            let start = line.prefix { $0 == " " || $0 == "\t" }
            var out = String(start), last: Character = "x"
            for ch in line.dropFirst(start.count) {
                if ch == " ", last == " " || last.tightSpace { continue }
                if ch.tightSpace, last == " " { out.removeLast() }
                out.append(ch)
                last = ch
            }
            while let e = out.last, e == " " || e.tightSpace { out.removeLast() }
            return out
        }.joined(separator: "\n")
    }

    private static func lines(_ s: String) -> [String] { s.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n") }
    /// Un retour à la ligne final n'est pas une ligne vide à ranger en tête.
    private static func split(_ s: String) -> ([String], String) {
        let l = lines(s)
        return l.count > 1 && l.last == "" ? (Array(l.dropLast()), "\n") : (l, "")
    }
    /// Un nombre et ce qui l'entoure : « 1,25 kW » donne 1,25 et « kW ». « - 3 € » vaut -3, sauf si le tiret est une puce.
    private static func measure(_ line: String, bullets: Bool) -> (Double, String)? {
        let c = Array(line), h = TextNumbers.scan(c, cell: true)
        guard h.count == 1, let one = h.first else { return nil }
        let around = String(c[..<one.range.lowerBound] + c[one.range.upperBound...]).filter { !$0.isWhitespace && $0 != "-" && $0 != "−" }
        return around.isEmpty || TextNumbers.unit(around) ? (bullets ? one.value : TextNumbers.signed(c, h).first ?? one.value, around) : nil
    }
    /// Ordre du dictionnaire. Des lignes qui sont toutes des nombres, avec la même unité ou sans, se rangent par valeur.
    static func sorted(_ s: String, down: Bool = false) -> String {
        let (l, end) = split(s), bullets = l.allSatisfy { $0.contains(/^\s*[-−]\s/) }
        let m = l.map { measure($0, bullets: bullets) }, same = m.allSatisfy { $0?.1 == m.first??.1 }
        let v = same ? m.map { $0?.0 } : l.map { Double(fr: $0) }
        let r =
            v.allSatisfy { $0 != nil }
            ? zip(l, v).sorted { ($0.1 ?? 0) < ($1.1 ?? 0) }.map(\.0) : l.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        return (down ? r.reversed() : r).joined(separator: "\n") + end
    }
    /// Garde la première de chaque ligne. Les lignes vides restent : elles séparent des paragraphes.
    static func unique(_ s: String) -> String {
        let (l, end) = split(s)
        var seen = Set<String>()
        return l.filter { x in
            let t = x.trimmingCharacters(in: .whitespaces)
            return t.isEmpty || seen.insert(t).inserted
        }.joined(separator: "\n") + end
    }
}

/// Typographie française. Ne touche ni aux adresses, ni aux heures, ni au code.
enum TextTypo {
    static let thin: Character = "\u{202f}", tight: Character = "\u{a0}"
    private static let units: Set<String> = [
        "W", "kW", "MW", "GW", "Wh", "kWh", "MWh", "GWh", "TWh", "Wc", "kWc", "MWc", "VA", "kVA", "V", "mV", "kV", "A", "mA", "kA", "Ah", "mAh", "Hz",
        "kHz", "MHz", "GHz", "Ω", "kΩ", "MΩ", "°C", "°F", "K",
        "J", "kJ", "MJ", "GJ", "N", "kN", "Pa", "hPa", "kPa", "MPa", "bar", "mbar", "s", "ms", "µs", "min", "h", "m", "mm", "cm", "km", "µm", "nm", "g",
        "kg", "mg", "t", "L", "mL", "cL", "m²", "m³", "cm²", "mm²", "km²",
        "ko", "Mo", "Go", "To", "€", "dB", "lx", "lm", "F", "µF", "nF", "pF", "mol", "rad", "tr"
    ]
    /// Lignes laissées telles quelles.
    private static let codeSigns = ["=>", "->", "==", "!=", "&&", "||", "();", "</", "/>", "::", "${", "\\begin", "\\frac", ":=", "+=", "{\"", "\": "]

    static func looksLikeCode(_ line: String) -> Bool {
        if codeSigns.contains(where: line.contains) { return true }
        let t = line.trimmingCharacters(in: .whitespaces)
        return t.hasSuffix(");") || t.hasSuffix("{") || t.hasSuffix("}") || t.hasPrefix("#include") || t.hasPrefix("import ") || t.hasPrefix("$ ")
    }

    static func french(_ raw: String) -> String {
        let text = TextSpaces.visible(raw)
        guard !ClipKind.code(text) else { return raw }
        var fence = false
        return text.components(separatedBy: "\n").map { l in
            if l.trimmingCharacters(in: .whitespaces).hasPrefix("```") { fence.toggle(); return l }
            return fence || looksLikeCode(l) ? l : line(TextSpaces.clean(l))
        }.joined(separator: "\n")
    }

    /// Endroits à recopier sans y toucher : adresses, code entre accents graves, entités HTML.
    private static func kept(_ c: [Character]) -> [Bool] {
        var out = [Bool](repeating: false, count: c.count)
        for r in TextNumbers.shielded(c) {
            // La ponctuation qui suit une adresse appartient à la phrase.
            var end = r.upperBound
            while end > r.lowerBound, ";?!\"»),".contains(c[end - 1]) { end -= 1 }
            for i in r.lowerBound..<end { out[i] = true }
        }
        var open: Int?
        for (i, ch) in c.enumerated() where ch == "`" { if let a = open { for k in a...i { out[k] = true }; open = nil } else { open = i } }
        for (i, ch) in c.enumerated() where ch == "&" {
            var j = i + 1
            while j < c.count, j - i < 10, c[j].isLetter || c[j].plainDigit || c[j] == "#" { j += 1 }
            if j < c.count, c[j] == ";", j > i + 1 { for k in i...j { out[k] = true } }
        }
        return out
    }

    private static func line(_ s: String) -> String {
        let c = Array(s), keep = kept(c)
        var out: [Character] = [], open = false, i = 0
        out.reserveCapacity(c.count + 16)
        func at(_ k: Int) -> Character? { c.indices.contains(k) ? c[k] : nil }
        func blank(_ x: Character?) -> Bool { x.map(\.isWhitespace) ?? true }
        func strip() { while let l = out.last, l == " " || l.tightSpace { out.removeLast() } }
        func skipBlanks() { while let x = at(i), x == " " || x.tightSpace { i += 1 } }
        /// La fin d'une phrase, d'une citation ou d'une parenthèse.
        func ends(_ x: Character?) -> Bool { x.map { $0.isWhitespace || "»)]}?!.…,;\"”*_".contains($0) } ?? true }
        func put(_ space: Character, _ ch: Character) { strip(); if let l = out.last, !"([«".contains(l), l != space { out.append(space) }; out.append(ch) }

        while i < c.count {
            let ch = c[i], next = at(i + 1)
            i += 1
            if keep[i - 1] { out.append(ch); continue }
            switch ch {
            case "\"" where !open:
                let before = out.last, ahead = c[i...].enumerated().contains { $0.element == "\"" && !keep[i + $0.offset] }
                guard ahead, before.map({ $0.isWhitespace || "([-«/'’".contains($0) }) ?? true else { out.append(ch); continue }
                open = true
                out += ["«", tight]
                skipBlanks()
            case "\"":
                open = false
                put(tight, "»")
            case "“", "«":
                open = false
                out += ["«", tight]
                skipBlanks()
            case "”", "»": put(tight, "»")
            case ";" where ends(next): put(thin, ch)
            case "?", "!":
                let last = out.last
                if last == "?" || last == "!" || last == "(" || last == "[" || !ends(next) { out.append(ch) } else { put(thin, ch) }
            case ":" where blank(next) && !out.isEmpty && out.last != ":": put(tight, ch)
            case "%" where !(next.map { $0.isLetter || $0.plainDigit } ?? false):
                let last = out.last { $0 != " " && !$0.tightSpace }
                if last?.plainDigit ?? false { put(tight, ch) } else { out.append(ch) }
            default:
                guard ch.isLetter || "°µΩ€".contains(ch), let u = unit(c, i - 1, out) else { out.append(ch); continue }
                strip()
                out.append(tight)
                out += Array(u)
                i += u.count - 1
            }
        }
        return String(out)
    }

    /// L'unité qui commence ici, si elle suit un vrai nombre.
    private static func unit(_ c: [Character], _ i: Int, _ out: [Character]) -> String? {
        var k = out.count, spaced = false
        while k > 0, out[k - 1] == " " || out[k - 1].tightSpace { k -= 1; spaced = true }
        guard k > 0, out[k - 1].plainDigit else { return nil }
        var j = i
        while j < c.count, c[j].isLetter || "°µΩ€²³".contains(c[j]), j - i < 5 { j += 1 }
        guard j == c.count || !(c[j].isLetter || c[j].plainDigit || c[j] == "_") else { return nil }
        let u = String(c[i..<j])
        guard units.contains(u) else { return nil }
        var a = k, decimal = false
        while a > 0, out[a - 1].plainDigit || out[a - 1] == "," || out[a - 1] == "." { if !out[a - 1].plainDigit { decimal = true }; a -= 1 }
        // « A4 », « v2 s » : le chiffre appartient à un nom.
        if a > 0, out[a - 1].isLetter || out[a - 1] == "_" || out[a - 1] == "-" && a > 1 && out[a - 2].isLetter { return nil }
        // Une lettre collée peut désigner autre chose (« bâtiment 3A ») : on ne sépare que les cas sûrs.
        if !spaced, u.count == 1, !decimal, !"WVΩ€K".contains(u) { return nil }
        return u
    }
}
