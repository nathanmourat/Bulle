import Foundation

/// Numéros de compte et de carte, reconnus à leur clé de contrôle : ils se retrouvent en minuscules, coupés par n'importe quelle espace,
/// ou suivis d'une date d'expiration. Le texte est lu groupe par groupe, en temps proportionnel à sa longueur.
enum TextAccounts {
    /// Un groupe de lettres et de chiffres, et ce qui le sépare du précédent : rien d'autre qu'un signe.
    private struct Part { let range: NSRange, digits: Bool, near: Bool }

    static func find(_ n: NSString) -> [NSRange] {
        let l = parts(n)
        var out: [NSRange] = [], i = 0
        while i < l.count {
            if let k = iban(n, l, i) ?? card(n, l, i) {
                out.append(NSRange(location: l[i].range.location, length: l[k].range.location + l[k].range.length - l[i].range.location))
                i = k + 1
            } else {
                i += 1
            }
        }
        return out
    }
    private static func parts(_ n: NSString) -> [Part] {
        var out: [Part] = [], i = 0, last = -2
        func kind(_ x: unichar) -> Int { x >= 48 && x <= 57 ? 1 : x >= 65 && x <= 90 || x >= 97 && x <= 122 ? 2 : 0 }
        while i < n.length {
            guard kind(n.character(at: i)) > 0 else { i += 1; continue }
            var j = i, digits = true
            while j < n.length, case let k = kind(n.character(at: j)), k > 0 { if k == 2 { digits = false }; j += 1 }
            let near = last == i - 1 && [32, 0xA0, 0x202F, 0x2009, 45, 46].contains(n.character(at: last))
            // Les longs groupes ne sont ni un compte ni une carte, mais ils coupent la suite.
            out.append(Part(range: NSRange(location: i, length: j - i), digits: digits, near: near))
            last = j
            i = j
        }
        return out
    }
    /// Deux lettres, deux chiffres, puis jusqu'à 34 signes : le dernier groupe pour lequel la clé tombe juste.
    private static func iban(_ n: NSString, _ l: [Part], _ i: Int) -> Int? {
        let head = l[i].range
        guard !l[i].digits, head.length >= 4, head.length <= 34 else { return nil }
        let first = Array(n.substring(with: head).utf8)
        guard first[0] > 57, first[1] > 57, first[2] < 58, first[3] < 58 else { return nil }
        var s = "", best: Int?, k = i
        while k < l.count, k == i || l[k].near, s.count + l[k].range.length <= 34 {
            s += n.substring(with: l[k].range)
            if s.count > 14, s.filter(\.isNumber).count > 9, valid(s) { best = k }
            k += 1
        }
        return best
    }
    /// Clé d'un IBAN : les quatre premiers signes passent à la fin, A vaut 10, et le reste par 97 est 1.
    static func valid(_ s: String) -> Bool {
        let u = Array(s.uppercased().utf8)
        guard (15...34).contains(u.count) else { return false }
        return (u[4...] + u[..<4]).reduce(0) { r, x in x < 58 ? (r * 10 + Int(x) - 48) % 97 : (r * 100 + Int(x) - 55) % 97 } == 1
    }
    /// Une carte s'écrit en quatre fois quatre chiffres, ou 4-6-5 pour American Express. « 12/27 » ou un code peuvent la suivre.
    private static func card(_ n: NSString, _ l: [Part], _ i: Int) -> Int? {
        guard l[i].digits, l[i].range.length == 4 else { return nil }
        for shape in [[4, 4, 4, 4], [4, 6, 5], [4, 6, 4]] {
            let end = i + shape.count - 1
            guard end < l.count, l[(i + 1)...end].allSatisfy(\.near), zip(l[i...end], shape).allSatisfy({ $0.digits && $0.range.length == $1 })
            else { continue }
            if luhn(l[i...end].map { n.substring(with: $0.range) }.joined()) { return end }
        }
        return nil
    }
    /// Clé de contrôle des cartes bancaires : une suite de chiffres quelconque ne la respecte qu'une fois sur dix.
    static func luhn(_ s: String) -> Bool {
        let d = s.compactMap(\.wholeNumberValue)
        guard (13...19).contains(d.count), Set(d).count > 1 else { return false }
        return d.reversed().enumerated().reduce(0) { t, x in
            let v = x.offset % 2 == 1 ? x.element * 2 : x.element
            return t + (v > 9 ? v - 9 : v)
        } % 10 == 0
    }
}
