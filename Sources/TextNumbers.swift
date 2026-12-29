import Foundation

// Les nombres d'un texte : les trouver, les additionner, changer leur virgule.
// Fonctions pures, sans interface : elles tournent aussi hors du fil principal.

extension Character {
    /// Un chiffre de 0 à 9. `isNumber` accepte aussi « ² », « ½ » et les chiffres d'autres écritures.
    var plainDigit: Bool { self >= "0" && self <= "9" && unicodeScalars.count == 1 }
    /// Espace insécable, normale ou fine.
    var tightSpace: Bool { self == "\u{a0}" || self == "\u{202f}" }
    /// Signes qui ne servent qu'aux milliers entre deux chiffres : espaces insécables, espace fine d'un PDF, apostrophe suisse.
    var thousandsSign: Bool { tightSpace || self == "\u{2009}" || self == "\u{2007}" || self == "'" || self == "’" }
}

enum TextNumbers {
    /// whole : 12 ; point : 12.5 ; comma : 12,5 ; english : 1,234.56 ; french : 1.234,56 ; tail : .5
    enum Style { case whole, point, comma, english, french, tail }
    struct Hit: Equatable { let range: Range<Int>; let value: Double; let style: Style }

    /// Unités qui peuvent suivre un nombre sans espace, en plus de celles des calculs.
    private static let extra: Set<String> = ["°C", "°F", "°", "€", "ko", "Mo", "Go", "To", "Kio", "Mio", "Gio", "kWc", "Wc", "mm²", "cm²", "m²", "m³", "x"]
    static let money: Set<String> = ["€", "$", "£", "k€", "M€", "EUR", "USD", "CHF", "euro", "euros", "dollar", "dollars"]
    static func unit(_ s: String) -> Bool { s == "%" || money.contains(s) || extra.contains(s) || Quantity.units[s] != nil }
    /// Le mot ou l'unité qui suit un nombre, et l'endroit où il commence.
    static func word(_ c: [Character], after end: Int) -> (String, Int) {
        var i = end
        while i < c.count, c[i] == " " || c[i].tightSpace { i += 1 }
        var j = i
        while j < c.count, c[j].isLetter || "°µΩ€$£%²³".contains(c[j]), j - i < 12 { j += 1 }
        return (String(c[i..<j]), i)
    }

    /// Mots à ne jamais toucher : adresses web, adresses e-mail, chemins de fichiers.
    static func shielded(_ c: [Character]) -> [Range<Int>] {
        var out: [Range<Int>] = [], i = 0
        while i < c.count {
            guard !c[i].isWhitespace else { i += 1; continue }
            var j = i
            while j < c.count, !c[j].isWhitespace { j += 1 }
            let w = c[i..<j], slash = w.first == "/" || w.first == "~" && w.dropFirst().first == "/"
            if slash && w.count > 1 || w.contains("@") || w.contains("\\") || String(w).contains("://") || String(w.prefix(4)).lowercased() == "www." {
                out.append(i..<j)
            }
            i = j
        }
        return out
    }

    /// Dates, heures, versions, adresses IP, numéros de téléphone et identifiants ne sont pas des nombres.
    /// `cell` : le texte est une case de tableau.
    static func scan(_ c: [Character], cell: Bool = false) -> [Hit] {
        var out: [Hit] = []
        let joins = TextThousands.joins(c, cell: cell)
        walk(c) { i in
            var r = Run(c, i, joins[i])
            out += r.read().filter { !TextRefs.label(c, $0) }
            return r.end
        }
        return out
    }
    /// Chaque endroit où un nombre peut commencer, sans les adresses, les dates ni les téléphones. `f` rend l'endroit où reprendre.
    static func walk(_ c: [Character], _ f: (Int) -> Int) {
        var i = 0, shield = shielded(c)[...]
        while i < c.count {
            guard c[i].plainDigit else { i += 1; continue }
            while let s = shield.first, s.upperBound <= i { shield.removeFirst() }
            if let s = shield.first, s.contains(i) { i = s.upperBound; continue }
            if let end = sequence(c, i) { i = end; continue }
            i = max(f(i), i + 1)
        }
    }

    /// Fin d'une date ISO, d'un téléphone ou d'une adresse MAC : au moins trois groupes de chiffres reliés par le même signe.
    private static func sequence(_ c: [Character], _ i: Int) -> Int? {
        if let end = clock(c, i) { return end }
        let plus = i > 0 && c[i - 1] == "+"
        for sign: Character in ["-", "/", " ", ":"] {
            // Une longue suite de nombres séparés par des espaces ne doit pas être relue en entier depuis chacun d'eux.
            if sign == " ", !plus, c[i] != "0" { continue }
            var j = i, groups: [Int] = []
            while sign != " " || groups.count < 40 {
                let a = j
                while j < c.count, c[j].plainDigit { j += 1 }
                groups.append(j - a)
                guard j + 1 < c.count, c[j] == sign, c[j + 1].plainDigit else { break }
                j += 1
            }
            guard groups.count > 2 else { continue }
            // Avec des espaces, seul un numéro de téléphone compte : « 06 12 34 56 78 » ou « +33 6 12 34 56 78 ».
            guard sign == " " else { return j }
            let pairs = groups.dropFirst().filter { $0 == 2 }.count
            if groups.count > 3, pairs >= 3, plus || c[i] == "0" { return j }
        }
        return nil
    }

    /// « 15 h 30 » : une heure ou une durée. « 6 h 30 kWh » reste deux nombres.
    private static func clock(_ c: [Character], _ i: Int) -> Int? {
        func skip(_ k: Int) -> Int { k < c.count && (c[k] == " " || c[k].tightSpace) ? k + 1 : k }
        var j = i
        while j < c.count, c[j].plainDigit { j += 1 }
        let h = skip(j), m = skip(h + 1)
        guard j - i < 3, h < c.count, c[h] == "h", m + 1 < c.count, c[m].plainDigit, c[m + 1].plainDigit else { return nil }
        guard m + 2 == c.count || !c[m + 2].plainDigit && !",.".contains(c[m + 2]) || m + 3 == c.count, !unit(word(c, after: m + 2).0) else { return nil }
        return m + 2
    }

    /// Un nombre et ce qui l'entoure.
    private struct Run {
        let c: [Character], start: Int, joined: Int?
        private(set) var end: Int
        private var groups: [Range<Int>] = [], signs: [Character] = []
        /// `joined` : fin de la partie entière quand ses milliers sont séparés par des espaces ordinaires.
        init(_ c: [Character], _ i: Int, _ joined: Int?) { self.c = c; start = i; end = i; self.joined = joined }

        private func at(_ i: Int) -> Character? { c.indices.contains(i) ? c[i] : nil }
        private func digit(_ i: Int) -> Bool { at(i)?.plainDigit ?? false }
        private func word(_ ch: Character?) -> Bool { ch.map { $0.isLetter || $0 == "_" } ?? false }
        private func three(_ i: Int) -> Bool { digit(i) && digit(i + 1) && digit(i + 2) && !digit(i + 3) }
        private mutating func group() { let a = end; while digit(end) { end += 1 }; groups.append(a..<end) }
        private func number(_ s: String) -> Double? { Double(s).flatMap { $0.isFinite ? $0 : nil } }
        private func text(_ r: Range<Int>) -> String { String(c[r]) }

        mutating func read() -> [Hit] {
            group()
            if let joined {
                end = joined
            } else if groups[0].count <= 3 {
                while let s = at(end), s.thousandsSign, three(end + 1) { end += 4 }
            }
            groups[0] = start..<end
            while let s = at(end), s == "." || s == ",", digit(end + 1) { signs.append(s); end += 1; group() }
            guard let v = value() else { return list() }
            let whole = exponent(v.0)
            guard fits() else { return [] }
            return [Hit(range: start..<end, value: negative ? -whole : whole, style: v.1)]
        }

        private func value() -> (Double, Style)? {
            let first = String(c[groups[0]].filter(\.plainDigit)), tail = groups.last.map(text) ?? ""
            let thousands = groups[0].count <= 3 && groups.dropFirst().dropLast().allSatisfy { $0.count == 3 }
            switch signs {
            case []:
                // « 007 » ou « 0692123456 » : un code, pas une quantité.
                if first.count > 1, first.first == "0" { return nil }
                if at(start - 1) == ".", !word(at(start - 2)), !digit(start - 2), at(start - 2) != "." { return number("0." + first).map { ($0, .tail) } }
                return number(first).map { ($0, .whole) }
            case ["."]: return number(first + "." + tail).map { ($0, .point) }
            case [","]: return number(first + "." + tail).map { ($0, .comma) }
            default:
                let body = signs.dropLast(), joined = groups.dropLast().map(text).joined()
                if signs.allSatisfy({ $0 == "," }), thousands, groups.last?.count == 3 { return number(joined + tail).map { ($0, .english) } }
                if thousands, signs.last == ".", body.allSatisfy({ $0 == "," }) { return number(joined + "." + tail).map { ($0, .english) } }
                if thousands, signs.last == ",", body.allSatisfy({ $0 == "." }) { return number(joined + "." + tail).map { ($0, .french) } }
                return nil
            }
        }
        /// « 1,2,3 » : trois nombres. « 1.2.3 » : une version, donc rien.
        private func list() -> [Hit] {
            guard signs.count > 1, signs.allSatisfy({ $0 == "," }), !word(at(start - 1)), !word(at(end)) else { return [] }
            return groups.compactMap { g in number(text(g)).map { Hit(range: g, value: $0, style: .whole) } }
        }
        private mutating func exponent(_ v: Double) -> Double {
            guard at(end) == "e" || at(end) == "E" else { return v }
            var j = end + 1
            if at(j) == "-" || at(j) == "+" { j += 1 }
            let from = j
            while digit(j) { j += 1 }
            guard j > from, j - from < 5, !word(at(j)), let x = number("\(v)e" + String(c[(end + 1)..<j])) else { return v }
            end = j
            return x
        }
        private var negative: Bool {
            guard let s = at(start - 1), s == "-" || s == "−" else { return false }
            guard let b = at(start - 2) else { return true }
            return b.isWhitespace || "([{=;:,/*×<>~≈|\"«".contains(b)
        }
        private func fits() -> Bool {
            let before = at(start - 1), more = at(start - 2)
            if word(before) || before == "#" || before == "\\" { return false }
            if before == "°", more == "n" || more == "N" { return false }
            if before == " ", more == "°", at(start - 3) == "n" || at(start - 3) == "N" { return false }
            if before == "-", word(more) { return false }
            if before == ":", more?.plainDigit ?? false { return false }
            if before == "/", more.map({ $0.plainDigit || $0.isLetter || $0 == "/" }) ?? false { return false }
            if before == "." || before == ",", word(more) || (more?.plainDigit ?? false) || more == "." { return false }
            guard let next = at(end) else { return true }
            if ":/".contains(next), digit(end + 1) { return false }
            if ".-".contains(next), word(at(end + 1)) { return false }
            guard word(next) || "°µΩ€".contains(next) else { return true }
            var j = end
            while let x = at(j), x.isLetter || "°µΩ€²³_".contains(x), j - end < 7 { j += 1 }
            // « 12h30 » est une heure, « 3D » ou « 2nde » des mots. « 5m2 » reste une surface.
            if digit(j), !(at(j) == "2" || at(j) == "3") || digit(j + 1) || word(at(j + 1)) { return false }
            return TextNumbers.unit(text(end..<j))
        }
    }

    static func values(_ s: String) -> [Double] { scan(Array(s)).map(\.value) }
    /// Mots d'un texte, un nombre écrit en plusieurs groupes comptant pour un seul.
    static func words(_ s: String) -> Int {
        let c = Array(s)
        return s.split(whereSeparator: \.isWhitespace).count - TextThousands.joins(c).reduce(0) { $0 + c[$1.key..<$1.value].filter { $0 == " " }.count }
    }
    /// Un tableur écrit aussi les nombres négatifs « - 12,50 € », « - 3 kW » ou « (12,50 €) ».
    static func signed(_ c: [Character], _ h: [Hit]) -> [Double] {
        guard h.count == 1, let one = h.first, one.value > 0 else { return h.map(\.value) }
        func signs(_ r: Range<Int>) -> String { String(c[r].filter { !$0.isWhitespace && !"€$£".contains($0) }) }
        let before = signs(0..<one.range.lowerBound), after = signs(one.range.upperBound..<c.count)
        let tail = String(c[one.range.upperBound...].filter { !$0.isWhitespace })
        let less = ["-", "−", "–"].contains(before) && (tail.isEmpty || unit(tail)) || before == "(" && after == ")" && one.style != .whole
        return [less ? -one.value : one.value]
    }

    /// Un nombre anglais écrit en français, avec l'espace fine de macOS pour les milliers. La même règle sert aux tableaux tirés d'un PDF.
    static func french(_ t: String) -> String { t.replacingOccurrences(of: ",", with: "\u{202f}").replacingOccurrences(of: ".", with: ",") }
    /// 12.5 devient 12,5 et 1,234.56 devient 1 234,56. Une écriture ambiguë reste comme elle est, une version ou un numéro de figure aussi.
    static func toComma(_ s: String) -> String {
        var named: Range<Int>?
        return change(s) { c, h, t in
            switch h.style {
            case .point:
                if TextRefs.names(c, h.range, after: named) { named = h.range; return nil }
                return french(t)
            case .english where t.contains("."): return french(t)
            default: return nil
            }
        }
    }
    /// 12,5 devient 12.5 et 1 234,56 devient 1234.56.
    static func toPoint(_ s: String) -> String {
        change(s) { _, h, t in
            switch h.style {
            case .comma: String(t.filter { $0 != " " && !$0.thousandsSign }).replacingOccurrences(of: ",", with: ".")
            case .french: t.replacingOccurrences(of: ".", with: "").replacingOccurrences(of: ",", with: ".")
            default: nil
            }
        }
    }
    /// Les lignes d'un texte fait de nombres, coupées aux espaces qui ne sont pas des milliers.
    static func split(_ lines: [String]) -> [[String]] {
        let joins = TextThousands.joins(Array(lines.joined(separator: "\n")))
        var from = 0
        return lines.map { l in
            let c = Array(l)
            var row: [String] = [], now = "", keep = 0
            for (i, ch) in c.enumerated() {
                if let e = joins[from + i] { keep = e - from }
                // Une espace insécable suivie de trois chiffres groupe toujours.
                let tight = ch.tightSpace && short(c, i) && three(c, i + 1)
                if ch == " " || ch.tightSpace, i >= keep, !tight {
                    if !now.isEmpty { row.append(now); now = "" }
                } else {
                    now.append(ch)
                }
            }
            if !now.isEmpty { row.append(now) }
            from += c.count + 1
            return row
        }
    }
    /// Un à trois chiffres juste avant `i`.
    private static func short(_ c: [Character], _ i: Int) -> Bool { i > 0 && c[i - 1].plainDigit && !(i > 3 && c[(i - 4)..<i].allSatisfy(\.plainDigit)) }
    private static func three(_ c: [Character], _ i: Int) -> Bool {
        i + 2 < c.count && c[i...(i + 2)].allSatisfy(\.plainDigit) && !(i + 3 < c.count && c[i + 3].plainDigit)
    }
    /// Vrai si le groupe de trois chiffres en `a` continue un nombre : « 1 050,00 ».
    private static func grouped(_ c: [Character], _ a: Int) -> Bool {
        a > 1 && (c[a - 1] == " " || c[a - 1].thousandsSign) && short(c, a - 1) && three(c, a)
    }
    /// Vrai si la virgule en `k` ne peut pas séparer deux colonnes : « 1 250,50 » ou « 60,05 ».
    static func surely(_ c: [Character], _ k: Int) -> Bool {
        var a = k
        while a > 0, c[a - 1].plainDigit { a -= 1 }
        return grouped(c, a) || k + 2 < c.count && c[k + 1] == "0" && c[k + 2].plainDigit
    }
    /// Vrai si la virgule en `k` appartient à un nombre : « 12,5 », « 1.234,56 » ou « 1,234.56 ». « 01-02,12 » et « 10.5,20.3 » en séparent deux.
    /// `end` : jusqu'où la réponse vaut aussi pour les virgules suivantes, qui sont dans la même suite de chiffres.
    static func decimal(_ c: [Character], _ k: Int) -> (yes: Bool, end: Int) {
        func digit(_ i: Int) -> Bool { c.indices.contains(i) && c[i].plainDigit }
        guard digit(k - 1), digit(k + 1) else { return (false, k) }
        var a = k - 1, b = k + 1
        while digit(a - 1) || a > 1 && ".,".contains(c[a - 1]) && digit(a - 2), k - a < 40 { a -= 1 }
        while digit(b) || b + 1 < c.count && ".,".contains(c[b]) && digit(b + 1), b - k < 40 { b += 1 }
        let before = a > 0 ? c[a - 1] : " "
        // Une date, une heure ou un code collés : « 2026-12-28,5 », « A1,5 », « 007,5 ».
        if before.isLetter || before == "_" || ":/-".contains(before) && digit(a - 2) { return (false, b) }
        if b < c.count, ":/-".contains(c[b]), digit(b + 1) { return (false, b) }
        if c[a] == "0", digit(a + 1), !grouped(c, a) { return (false, b) }
        let groups = c[a..<b].split(omittingEmptySubsequences: false) { !$0.plainDigit }, signs = c[a..<b].filter { !$0.plainDigit }
        if signs == [","] { return (true, b) }
        guard let first = groups.first, let last = signs.last, first.count < 4, groups.dropFirst().dropLast().allSatisfy({ $0.count == 3 })
        else { return (false, b) }
        let others = Set(signs.dropLast())
        if others.count == 1, others.first != last { return (true, b) }
        // « 1,000,000 » : des milliers anglais. « 1,200,300 » : plutôt trois colonnes.
        return (others == [","] && last == "," && groups.last?.count == 3 && groups.dropFirst().contains { $0.first == "0" }, b)
    }
    private static func change(_ s: String, _ f: ([Character], Hit, String) -> String?) -> String {
        let c = Array(s)
        var out = "", from = 0
        for h in scan(c) {
            guard let n = f(c, h, String(c[h.range])) else { continue }
            out += String(c[from..<h.range.lowerBound]) + n
            from = h.range.upperBound
        }
        return from == 0 ? s : out + String(c[from...])
    }
}

/// Les nombres lus dans un texte ou un tableau, et ce qu'il faut savoir avant de croire leur somme.
struct NumberList: Equatable {
    private(set) var values: [Double] = []
    /// Premier nombre comme « 312 500 », où rien ne prouve que l'espace sépare des milliers.
    private(set) var spaced: String?
    private(set) var units: [String] = []

    /// `cell` : chaque morceau est une case de tableau.
    init(_ parts: [String], cell: Bool) {
        var sure = false
        for p in parts {
            let c = Array(p), hits = TextNumbers.scan(c, cell: cell)
            values += cell ? TextNumbers.signed(c, hits) : hits.map(\.value)
            for h in hits {
                let t = String(c[h.range]), u = TextNumbers.word(c, after: h.range.upperBound).0
                if t.contains(" 0") { sure = true }
                if spaced == nil, h.style == .whole, t.contains(" "), !TextNumbers.unit(u) { spaced = t }
                if units.count < 6, u != "x", TextNumbers.unit(u), !units.contains(u) { units.append(u) }
            }
        }
        if sure { spaced = nil }
    }
    var warnings: [String] {
        (spaced.map { [trFormat("« %@ » est lu comme un seul nombre.", $0)] } ?? [])
            + (units.count > 1 ? [trFormat("Unités différentes (%@) : rien n'est converti avant l'addition.", units.joined(separator: ", "))] : [])
    }
}

/// Somme, moyenne, écarts types, médiane, extrêmes.
struct NumberStats: Equatable {
    let count: Int, sum, mean, sample, population, median, min, max: Double
    init?(_ all: [Double]) {
        let v = all.filter(\.isFinite)
        guard let s = Science.Stats(v) else { return nil }
        let n = Double(v.count)
        count = v.count
        sum = v.reduce(0, +)
        mean = s.mean
        sample = s.deviation
        population = v.count > 1 ? s.deviation * ((n - 1) / n).squareRoot() : 0
        median = s.median
        min = s.min
        max = s.max
    }
    /// Nom affiché et valeur, dans l'ordre de lecture.
    var rows: [(name: String, value: Double)] {
        var l = [("Somme", sum), ("Moyenne arithmétique", mean), ("Médiane", median), ("Minimum", min), ("Maximum", max)]
        if count > 1 { l += [("Écart type (échantillon, n-1)", sample), ("Écart type (population, n)", population)] }
        return l.map { (name: $0.0, value: $0.1) }
    }
    static func text(_ v: Double) -> String { Calc.format(v, grouping: true, digits: 7) }
    var report: String { ([trFormat("Nombres : %ld", count)] + rows.map { tr($0.name) + " : " + NumberStats.text($0.value) }).joined(separator: "\n") }
}
