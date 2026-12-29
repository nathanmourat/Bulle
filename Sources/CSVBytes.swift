import Foundation

/// Les lignes et les cases d'un fichier, repérées par leur début et leur fin dans les octets.
final class CSVLines {
    let p: UnsafePointer<UInt8>, count: Int
    let from = UnsafeMutablePointer<Int>.allocate(capacity: CSVRead.maxColumns + 1), to = UnsafeMutablePointer<Int>.allocate(capacity: CSVRead.maxColumns + 1)
    private let quoted: Bool
    init(_ p: UnsafePointer<UInt8>, _ n: Int) {
        self.p = p
        count = n
        quoted = memchr(p, 34, n) != nil
    }
    deinit {
        from.deallocate()
        to.deallocate()
    }

    private func find(_ c: UInt8, _ a: Int, _ b: Int) -> Int {
        guard b > a, let q = memchr(p + a, Int32(c), b - a) else { return b }
        return UnsafePointer(q.assumingMemoryBound(to: UInt8.self)) - p
    }
    /// Ligne suivante, sans son retour. Un retour à la ligne entre guillemets fait partie de la case.
    func next(_ at: inout Int) -> (Int, Int)? {
        guard at < count else { return nil }
        let a = at
        var b = find(10, a, count)
        if quoted {
            var tries = 0
            while b < count, tries < 50, odd(a, b) {
                b = find(10, b + 1, count)
                tries += 1
            }
            if tries == 50 { b = find(10, a, count) }      // guillemet jamais refermé
        }
        at = b + 1
        if b > a, p[b - 1] == 13 { b -= 1 }
        return (a, b)
    }
    private func odd(_ a: Int, _ b: Int) -> Bool {
        var n = 0, i = find(34, a, b)
        while i < b {
            n += 1
            i = find(34, i + 1, b)
        }
        return n % 2 == 1
    }
    func sample(_ n: Int) -> [(Int, Int)] {
        var at = 0, out: [(Int, Int)] = []
        while out.count < n, let l = next(&at) { if l.1 > l.0 { out.append(l) } }
        return out
    }
    /// Coupe une ligne : les cases sont dans `from` et `to`, sans leurs guillemets. Rend leur nombre.
    func cells(_ a: Int, _ b: Int, _ s: CSVSplit) -> Int {
        var n = 0, i = a
        if s.collapse { while i < b, p[i] == s.byte { i += 1 } }
        while n < CSVRead.maxColumns {
            if quoted, i < b, p[i] == 34 {
                var e = find(34, i + 1, b)
                while e + 1 < b, p[e + 1] == 34 { e = find(34, e + 2, b) }      // "" : un guillemet dans le texte
                from[n] = i + 1
                to[n] = max(i + 1, min(e, b))
                i = find(s.byte, min(e + 1, b), b)
            } else {
                from[n] = i
                i = s.byte == 0 ? b : find(s.byte, i, b)
                to[n] = i
            }
            n += 1
            if i >= b { break }
            i += 1
            if s.collapse {
                while i < b, p[i] == s.byte { i += 1 }
                if i >= b { break }
            }
        }
        return n
    }
    func text(_ a: Int, _ b: Int) -> String { String(decoding: UnsafeBufferPointer(start: p + a, count: max(0, min(b - a, 400))), as: UTF8.self) }
    func strings(_ n: Int) -> [String] { (0..<n).map { text(from[$0], to[$0]).trimmingCharacters(in: .whitespaces) } }
}

enum CSVBytes {
    /// Encodages courants, ramenés à UTF-8.
    static func decode(_ d: Data) -> ([UInt8], String) {
        let head = [UInt8](d.prefix(4096))
        func tidy(_ b: [UInt8]) -> [UInt8] {      // anciens fichiers Mac : retour chariot seul
            b.contains(13) && !b.contains(10) ? b.map { $0 == 13 ? 10 : $0 } : b
        }
        if head.starts(with: [0xEF, 0xBB, 0xBF]) { return (tidy([UInt8](d.dropFirst(3))), "UTF-8 (BOM)") }
        let zeros = head.enumerated().filter { $0.element == 0 }, odd = zeros.filter { $0.offset % 2 == 1 }.count
        let little = head.starts(with: [0xFF, 0xFE]), big = head.starts(with: [0xFE, 0xFF])
        if little || big || zeros.count * 4 > head.count {
            let e: String.Encoding = big || !little && odd * 2 < zeros.count ? .utf16BigEndian : .utf16LittleEndian
            if let s = String(data: little || big ? d.dropFirst(2) : d, encoding: e) { return (tidy(Array(s.utf8)), "UTF-16") }
        }
        if String(data: d, encoding: .utf8) != nil { return (tidy([UInt8](d)), "UTF-8") }
        if let s = String(data: d, encoding: .windowsCP1252) ?? String(data: d, encoding: .isoLatin1) { return (tidy(Array(s.utf8)), "Windows-1252") }
        return (tidy([UInt8](d)), "?")
    }

    private static let powers: [Double] = (0...22).map { pow(10, Double($0)) }

    /// Le nombre d'une case. Case vide, « NaN », « NA » ou « - » : .nan. Illisible : .infinity.
    /// `signs` retient ce que la case dit du signe décimal, quel que soit `dec`.
    static func number(_ p: UnsafePointer<UInt8>, _ a: Int, _ b: Int, _ dec: UInt8, _ signs: UnsafeMutablePointer<CSVSigns>? = nil) -> Double {
        var i = a, j = b
        while i < j, p[i] == 32 || p[i] == 9 { i += 1 }
        while j > i, p[j - 1] == 32 || p[j - 1] == 9 { j -= 1 }
        if i >= j { return .nan }
        let start = i, minus = p[i] == 45
        if minus || p[i] == 43 { i += 1 }
        let first = i
        var m: UInt64 = 0, digits = 0, scale = -1, seen = false, lead = 0
        while i < j {
            let c = p[i]
            if c >= 48, c <= 57 {
                seen = true
                if digits == 18 { return slow(p, start, j, dec, signs) }
                m = m * 10 + UInt64(c - 48)
                if m > 0 { digits += 1 }
                if scale >= 0 { scale += 1 }
            } else if c == dec, scale < 0 {
                scale = 0
                lead = i - first
            } else {
                return slow(p, start, j, dec, signs)
            }
            i += 1
        }
        guard seen else { return slow(p, start, j, dec, signs) }
        if let signs {
            if scale < 0 {
                signs.pointee.add(whole: m)
            } else if scale == 3, lead > 0, lead < 4, p[first] != 48 {
                if signs.pointee.maybe == 0 { (signs.pointee.from, signs.pointee.to) = (a, b) }
                signs.pointee.add(maybe: dec, lead: Int(m / 1000))
            } else {
                signs.pointee.add(sure: dec)
            }
        }
        let v = scale > 0 ? (scale <= 22 ? Double(m) / powers[scale] : Double(m) * pow(10, Double(-scale))) : Double(m)
        return minus ? -v : v
    }
    private static let empty: Set<String> = ["", "nan", "na", "n/a", "#n/a", "null", "none", "nd", "-", "--", "---", "?", "vide", "missing"]

    /// Exposants, milliers, autre signe décimal, mots pour « rien » : plus lent, donc seulement si la lecture simple échoue.
    private static func slow(_ p: UnsafePointer<UInt8>, _ a: Int, _ b: Int, _ dec: UInt8, _ signs: UnsafeMutablePointer<CSVSigns>?) -> Double {
        guard b - a <= 64 else { return .infinity }
        let before = signs?.pointee.maybe ?? 0, v = value(String(decoding: UnsafeBufferPointer(start: p + a, count: b - a), as: UTF8.self), dec, signs)
        if before == 0, let signs, signs.pointee.maybe > 0 { (signs.pointee.from, signs.pointee.to) = (a, b) }
        return v
    }
    static func value(_ raw: String, _ dec: UInt8 = CSVSigns.dot, _ signs: UnsafeMutablePointer<CSVSigns>? = nil) -> Double {
        var s = raw.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "\u{2212}", with: "-")
        if s.count > 64 { return .infinity }
        if empty.contains(s.lowercased()) { return .nan }
        if s.hasSuffix("%") { s = String(s.dropLast()).trimmingCharacters(in: .whitespaces) }
        guard let f = s.first, f.isASCII, f.isNumber || "+-.,".contains(f) else { return .infinity }
        // Milliers séparés par une espace ou une apostrophe : « 12 345,6 ».
        if s.contains(where: { " \u{a0}\u{202f}'’".contains($0) }) {
            let parts = s.split(omittingEmptySubsequences: false) { " \u{a0}\u{202f}'’".contains($0) }
            guard parts.dropFirst().allSatisfy({ $0.prefix(while: \.isNumber).count == 3 }), parts[0].drop(while: { "+-".contains($0) }).count <= 3 else {
                return .infinity
            }
            s = parts.joined()
        }
        let commas = s.filter { $0 == "," }.count, dots = s.filter { $0 == "." }.count
        var sure: UInt8?, maybe: UInt8?, lead = 0
        if commas > 0, dots > 0 {
            // Les deux signes : le dernier est la décimale, l'autre sépare les milliers.
            let last = s.last { ",.".contains($0) }!
            sure = last == "," ? CSVSigns.comma : CSVSigns.dot
            s = s.replacingOccurrences(of: last == "," ? "." : ",", with: "").replacingOccurrences(of: ",", with: ".")
        } else if commas + dots > 0 {
            let sign: Character = commas > 0 ? "," : ".", byte = commas > 0 ? CSVSigns.comma : CSVSigns.dot
            let groups = s.split(separator: sign, omittingEmptySubsequences: false), head = groups[0].drop { "+-".contains($0) }
            // Des groupes de trois chiffres après un à trois autres, dont le premier n'est pas zéro : « 1,234 », jamais « 0,532 » ni « 1234,567 ».
            let thousands =
                groups.dropFirst().allSatisfy { $0.count == 3 && $0.allSatisfy(\.isNumber) } && (1...3).contains(head.count) && head.first != "0"
                && head.allSatisfy(\.isNumber)
            if groups.count > 2 {
                guard thousands else { return .infinity }
                sure = commas > 0 ? CSVSigns.dot : CSVSigns.comma
            } else if thousands {
                maybe = byte
                lead = Int(head) ?? 0
            } else {
                sure = byte
            }
            // « 1,234 » dans une colonne à point décimal : mille deux cent trente-quatre. Avec la virgule française : 1,234.
            let drop = groups.count > 2 || thousands && byte != dec
            s = s.replacingOccurrences(of: String(sign), with: drop ? "" : ".")
        }
        guard s.allSatisfy({ $0.isASCII && ($0.isNumber || "+-.eE".contains($0)) }), let v = Double(s) else { return .infinity }
        if let sure { signs?.pointee.add(sure: sure) }
        if let maybe { signs?.pointee.add(maybe: maybe, lead: lead) }
        if sure == nil, maybe == nil, abs(v) < 1e15 { signs?.pointee.add(whole: UInt64(abs(v))) }
        return v
    }
}

// MARK: - Dates et heures

/// Une date, une heure, ou les deux. Le jour compte depuis 1970, sans fuseau.
struct CSVStamp {
    var day = 0, seconds = 0.0, dated = false, timed = false
    var offset: Int?      // décalage écrit, en secondes : « Z », « +04:00 »
    var first = 0, second = 0      // les deux premiers nombres de « 03/04/2026 », pour deviner l'ordre
    var half = false      // heure écrite avec AM ou PM

    static func of(_ s: String) -> CSVStamp? {
        guard s.utf8.count < 40, let f = s.utf8.first, f >= 48, f <= 57 else { return nil }
        let b = Array(s.utf8)
        return b.withUnsafeBufferPointer { b in b.baseAddress.flatMap { read($0, 0, b.count, monthFirst: false, loose: true) } }
    }

    /// JJ/MM/AAAA, AAAA-MM-JJ, AAAAMMJJ, avec ou sans heure (12:30, 12:30:05,25, 12h30, 2:15 PM), T ou espace, Z ou +04:00.
    /// `loose` : une date à l'américaine passe quand même, pour deviner l'ordre à partir de l'échantillon ; son jour n'est alors pas utilisable.
    static func read(_ p: UnsafePointer<UInt8>, _ a: Int, _ b: Int, monthFirst: Bool, loose: Bool = false) -> CSVStamp? {
        var i = a, e = b
        while i < e, p[i] == 32 { i += 1 }
        while e > i, p[e - 1] == 32 { e -= 1 }
        var n = 0, d = 0
        func digits(_ most: Int) {
            n = 0
            d = 0
            while i < e, d < most, p[i] >= 48, p[i] <= 57 {
                n = n * 10 + Int(p[i] - 48)
                i += 1
                d += 1
            }
        }
        func on(_ s: StaticString) -> Bool {
            var k = 0
            while k < s.utf8CodeUnitCount {
                if i < e, p[i] == s.utf8Start[k] { return true }
                k += 1
            }
            return false
        }
        var out = CSVStamp()
        digits(8)
        guard d > 0 else { return nil }
        var y = 0, m = 0, j = 1
        if d == 8 {
            y = n / 10_000
            m = n / 100 % 100
            j = n % 100
            out.dated = true
        } else if d == 4, on("-/.") {
            y = n
            i += 1
            digits(2)
            m = n
            guard d > 0 else { return nil }
            if on("-/.") {
                i += 1
                digits(2)
                j = n
                guard d > 0 else { return nil }
            } else if i < e {
                return nil
            }
            out.dated = true
        } else if d <= 2, on("/-.") {
            out.first = n
            i += 1
            digits(2)
            out.second = n
            guard d > 0, on("/-.") else { return nil }
            i += 1
            digits(4)
            guard d == 2 || d == 4 else { return nil }
            y = d == 2 ? (n < 70 ? 2000 + n : 1900 + n) : n
            j = monthFirst ? out.second : out.first
            m = monthFirst ? out.first : out.second
            out.dated = true
        } else if d <= 2, on(":hH") {
            i -= d
        } else {
            return nil
        }
        if out.dated {
            guard y >= 1900, y <= 2200, j >= 1, j <= 31 else { return nil }
            if m < 1 || m > 12 || FigureClock.civil(FigureClock.days(y, m, j)).month != m {
                guard loose, out.first > 0, out.second > 12, out.first <= 12 else { return nil }
                m = 1
            }
            out.day = FigureClock.days(y, m, j)
            if i == e { return out }
            guard on(" T_:,") else { return nil }
            while on(" T_:,") { i += 1 }
        }
        digits(6)
        guard d > 0 else { return nil }
        var h = n, min = 0, s = 0.0
        if d == 4 {
            h = n / 100
            min = n % 100
        } else if d == 6 {
            h = n / 10_000
            min = n / 100 % 100
            s = Double(n % 100)
        } else if d > 2 || !on(":hH") {
            return nil
        } else {
            i += 1
            digits(2)
            min = n
            if on(":") {
                i += 1
                digits(2)
                s = Double(n)
                guard d > 0 else { return nil }
            }
        }
        if on(".,") {
            i += 1
            var k = 0.1
            while i < e, p[i] >= 48, p[i] <= 57 {
                s += Double(p[i] - 48) * k
                k /= 10
                i += 1
            }
        }
        while on(" ") { i += 1 }
        if on("aApP"), i + 1 < e, p[i + 1] | 32 == 109 {      // AM, PM
            let late = p[i] | 32 == 112
            guard h >= 1, h <= 12 else { return nil }
            h = h % 12 + (late ? 12 : 0)
            out.half = true
            i += 2
            while on(" ") { i += 1 }
        }
        guard h <= 24, min < 60, s < 61, h < 24 || min == 0 && s == 0 else { return nil }
        out.seconds = Double(h * 3600 + min * 60) + s
        out.timed = true
        if on("zZ") {
            out.offset = 0
            i += 1
        } else if on("+-") {
            let sign = p[i] == 45 ? -1 : 1
            i += 1
            digits(2)
            var z = n * 3600
            guard d == 2, n <= 14 else { return nil }
            if on(":") { i += 1 }
            digits(2)
            z += n * 60
            out.offset = sign * z
        }
        return i == e ? out : nil
    }

    /// Pas le plus courant d'une suite de dates, dans un sens ou dans l'autre.
    private static func pace(_ t: [Double]) -> Double {
        let size = zip(t.dropFirst(), t).map { abs($0 - $1) }.filter { $0 > 0 }.sorted()
        return size.isEmpty ? 0 : size[size.count / 2]
    }
    /// Ruptures d'une suite de dates : sauts de plus d'un pas et demi, et retours en arrière. La bonne lecture d'une date en a le moins.
    /// 1,6 et non 1,5 : trois mois font 92 jours et deux mois 59, là où trois jours et deux jours font pile 1,5.
    static func breaks(_ t: [Double]) -> Int {
        let d = zip(t.dropFirst(), t).map { $0 - $1 }, step = pace(t)
        guard t.count > 2, step > 0 else { return 0 }
        return d.filter { abs($0) > step * 1.6 }.count + min(d.filter { $0 < 0 }.count, d.filter { $0 > 0 }.count)
    }
    /// Un relevé par mois, un autre jour que le 1er : le 3 de chaque mois, c'est aussi le 1er, le 2, le 3 mars lus dans l'autre ordre.
    static func monthly(_ t: [Double]) -> Bool {
        guard t.count > 2, FigureClock.civil(Int(near: (t[0] / 86_400).rounded(.down))).day != 1 else { return false }
        return (27.5 * 86_400...31.5 * 86_400).contains(pace(t))
    }
    /// Vrai si les ruptures suffisent à choisir l'ordre sans le dire. Des mesures toutes les heures se suivent ou non.
    /// Quelques relevés, un par jour ou plus rares, peuvent se suivre par hasard dans le mauvais ordre : il faut un écart net.
    static func settled(_ t: [Double], _ a: Int, _ b: Int) -> Bool {
        t.count >= 10 && pace(t) < 86_400 ? a != b : min(a, b) == 0 && max(a, b) > 2
    }

    static func zone(_ s: Int) -> String {
        s == 0 ? "" : (s < 0 ? "-" : "+") + "\(abs(s) / 3600)" + (abs(s) % 3600 == 0 ? "" : ":\(FigureClock.two(abs(s) / 60 % 60))")
    }

    // MARK: Heure d'été

    /// Dernier dimanche d'un mois de 31 jours, à deux heures.
    private static func sunday(_ y: Int, _ m: Int) -> Double {
        let d = FigureClock.days(y, m, 31), w = ((d + 4) % 7 + 7) % 7      // 0 : dimanche
        return Double(d - w) * 86_400 + 7200
    }
    /// Règle européenne. Un fichier la suit s'il saute de 2 h à 3 h en mars, ou s'il repasse par 2 h en octobre. Sinon rien ne change.
    static func winter(_ t: inout [Double]) -> Bool {
        guard t.count > 3, let low = t.first, let high = t.last, low.isFinite, high > low, high - low < 40 * 366 * 86_400 else { return false }
        let years = FigureClock.civil(Int(near: low / 86_400)).year...FigureClock.civil(Int(near: high / 86_400)).year
        var changed = false
        let raw = t
        for y in years {
            let a = sunday(y, 3), b = sunday(y, 10)
            guard a < high, b > low else { continue }
            var before = false, inside = false, after = false, twice = false, last = -Double.infinity, i = 0
            raw.withUnsafeBufferPointer { r in
                while i < r.count {
                    let v = r[i]
                    if v >= a - 3600, v < a {
                        before = true
                    } else if v >= a, v < a + 3600 {
                        inside = true
                    } else if v >= a + 3600, v < a + 7200 {
                        after = true
                    }
                    if v >= b, v < b + 3600 {
                        if v <= last { twice = true }
                        last = v
                    }
                    i += 1
                }
            }
            guard before && after && !inside || twice else { continue }
            changed = true
            var back = false
            last = -.infinity
            for k in t.indices {
                let v = raw[k]
                if v >= a + 3600, v < b {
                    t[k] = v - 3600
                } else if v >= b, v < b + 3600 {
                    // Première des deux heures : encore l'été. Après un retour en arrière, ou répétée à l'identique : l'hiver.
                    if v < last { back = true }
                    if !back, v != last, twice { t[k] = v - 3600 }
                    last = v
                }
            }
        }
        return changed
    }
}
