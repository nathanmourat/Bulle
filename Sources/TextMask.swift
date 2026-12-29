import Foundation
import NaturalLanguage

/// Données personnelles d'un texte, trouvées sur le Mac. Une aide à la relecture : rien ne garantit que tout est trouvé.
enum TextMask {
    enum Kind: String, CaseIterable, Identifiable {
        case email, phone, ip, path, key, bank, place, name
        var id: String { rawValue }
        var tag: String {
            switch self {
            case .email: "[EMAIL]"
            case .phone: "[TÉL]"
            case .ip: "[IP]"
            case .path: "[CHEMIN]"
            case .key: "[CLÉ]"
            case .bank: "[NUMÉRO]"
            case .place: "[ADRESSE]"
            case .name: "[NOM]"
            }
        }
        var title: String {
            switch self {
            case .email: "Adresses e-mail"
            case .phone: "Numéros de téléphone"
            case .ip: "Adresses réseau"
            case .path: "Chemins personnels"
            case .key: "Clés et mots de passe"
            case .bank: "Numéros de carte, de compte ou de sécurité sociale"
            case .place: "Adresses postales"
            case .name: "Noms de personnes"
            }
        }
    }
    struct Hit: Identifiable, Equatable {
        let id: Int, range: NSRange, kind: Kind, text: String
    }
    static let limit = 200_000

    private static func rx(_ p: String, _ o: NSRegularExpression.Options = []) -> NSRegularExpression? { try? NSRegularExpression(pattern: p, options: o) }
    private static let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType([.phoneNumber, .address]).rawValue)

    /// Formes connues de clés, puis « mot de passe : … ». Le groupe 1, s'il existe, est la seule partie masquée.
    private static let keys: [NSRegularExpression] = [
        rx("-----BEGIN [A-Z ]{0,30}PRIVATE KEY-----[\\s\\S]{0,8000}?(?:-----END [A-Z ]{0,30}PRIVATE KEY-----|\\z)"),
        rx("\\b(?:sk|pk|rk)[-_][A-Za-z0-9_-]{16,200}+"), rx("\\b(?:gh[opsur]|glpat|npm|hf|xox[abprs]|github_pat)[-_][A-Za-z0-9_-]{16,200}+"),
        rx("\\bA(?:KIA|SIA)[A-Z0-9]{16}\\b"), rx("\\bAIza[A-Za-z0-9_-]{30,60}+"), rx("\\bGOCSPX-[A-Za-z0-9_-]{20,60}+"),
        rx("\\bya29\\.[A-Za-z0-9_-]{20,2000}+"),
        rx("\\bSG\\.[A-Za-z0-9_-]{16,40}+\\.[A-Za-z0-9_-]{30,80}+"), rx("\\b(?:xapp-|whsec_)[A-Za-z0-9_-]{16,300}+"),
        rx("\\beyJ[A-Za-z0-9_-]{8,2000}+\\.[A-Za-z0-9_-]{8,4000}+(?:\\.[A-Za-z0-9_-]{4,2000}+)?"),
        // L'adresse d'un robot Slack suffit pour écrire à sa place.
        rx("\\bhooks\\.slack\\.com/services/([A-Za-z0-9/]{20,100}+)"), rx("\\bBearer\\s{1,3}([A-Za-z0-9._~+/=-]{12,2000}+)"),
        rx(
            "(?:api[ _-]?key|access[ _-]?key|token|secret|passwd|password|"
                + "mot de passe|mdp|cl[ée] api|passphrase)[\"']?\\s{0,3}[:=]\\s{0,3}[\"']?([^\\s\"',;]{4,300}+)",
            .caseInsensitive),
        rx("://[^\\s/:@]{1,80}:([^\\s/@]{1,200})@")
    ].compactMap { $0 }
    /// « Authorization: Basic … » : le nom et le mot de passe, à peine déguisés.
    private static let basic = rx("\\bBasic\\s{1,3}([A-Za-z0-9+/_-]{4,2000}+={0,2})", .caseInsensitive)
    private static let long = rx("\\b[A-Za-z0-9_-]{32,300}+\\b")
    /// Avec / et + : les clés secrètes d'AWS et le base 64. Un chemin ou une adresse y ressemble, d'où un contrôle à part.
    private static let slashed = rx("(?<![A-Za-z0-9+/=_-])[A-Za-z0-9+/]{32,300}+={0,2}(?![A-Za-z0-9+/=_-])")
    /// Entre deux groupes : espace ordinaire, insécable ou fine (PDF, sites de banque), point ou tiret.
    private static let gap = "[ \u{a0}\u{202f}\u{2009}.-]?"
    private static let phones = [
        rx("(?<![\\d.,])(?:(?:\\+|00)\\d{1,3}\(gap)(?:\\(0\\)\(gap))?\\d{1,3}|0\\d)(?:\(gap)\\d{2,3}){3,5}(?![\\d.,]\\d|\\d)"),
        rx("(?<![\\d/])0\\d(?:/\\d{2}){4}(?![\\d/])")
    ].compactMap { $0 }
    private static let ip4 = rx("(?<![\\w.])(?:\\d{1,3}\\.){3}\\d{1,3}(?![\\w]|\\.\\d)"),
        ip6 = rx("[0-9A-Fa-f:]{3,60}+")
    private static let mac = rx("\\b[0-9A-Fa-f]{2}(?:[:-][0-9A-Fa-f]{2}){5}\\b")
    private static let bank = [
        rx("\\b[A-Z]{2}\\d{2}(?:\(gap)[A-Z0-9]{4}){3,7}(?:\(gap)[A-Z0-9]{1,3})?\\b"),
        rx("(?<!\\d)[12]\(gap)\\d{2}\(gap)(?:0[1-9]|1[0-2]|[2-9]\\d)\(gap)(?:\\d{2}|2[AB])\(gap)\\d{3}\(gap)\\d{3}(?:\(gap)\\d{2})?(?!\\d)")
    ].compactMap { $0 }
    private static let card = rx("(?<![\\d.,])\\d(?:[ \u{a0}\u{202f}\u{2009}-]?\\d){12,18}(?![\\d.,]\\d|\\d)")
    private static let home = rx("(?:/Users/|/home/|[A-Za-z]:\\\\Users\\\\)([^\\s/\\\\\"'<>|:;,()\\[\\]]{1,64})")

    static func find(_ s: String, names: Bool = true) -> [Hit] {
        let n = s as NSString
        guard n.length > 0, n.length <= limit else { return [] }
        let all = NSRange(location: 0, length: n.length)
        var found: [(NSRange, Kind)] = []
        func every(_ r: NSRegularExpression?, _ k: Kind, _ ok: (String) -> Bool = { _ in true }) {
            for m in r?.matches(in: s, range: all) ?? [] {
                let g = m.numberOfRanges > 1 && m.range(at: 1).location != NSNotFound ? m.range(at: 1) : m.range
                if g.length > 0, ok(n.substring(with: g)) { found.append((g, k)) }
            }
        }
        // Les clés passent d'abord : une clé peut contenir une suite de chiffres qui ressemble à un téléphone.
        keys.forEach { every($0, .key) }
        every(basic, .key) { Data(base64Encoded: $0 + String(repeating: "=", count: (4 - $0.count % 4) % 4)).map { $0.contains(58) } ?? false }
        every(long, .key, random)
        found += emails(n).map { ($0, .email) }
        let (paths, people) = folders(n, all)
        found += paths.map { ($0, .path) }
        every(ip4, .ip) { $0.split(separator: ".").allSatisfy { (Int($0) ?? 999) < 256 } }
        for m in ip6?.matches(in: s, range: all) ?? [] { if let r = sixth(n, m.range) { found.append((r, .ip)) } }
        every(mac, .ip)
        found += TextAccounts.find(n).map { ($0, .bank) }
        bank.forEach { r in every(r, .bank) { $0.filter(\.isNumber).count > 9 } }
        every(card, .bank, TextAccounts.luhn)
        // « 01-02-2026 10:30 » : une date et une heure ont autant de chiffres qu'un téléphone.
        phones.forEach { r in
            every(r, .phone) { (9...15).contains($0.filter(\.isNumber).count) && $0.prefixMatch(of: /[0-3]\d[-. ][01]\d[-. ](?:19|20)\d\d\b/) == nil }
        }
        every(slashed, .key, scrambled)
        for m in detector?.matches(in: s, range: all) ?? [] {
            if m.resultType == .phoneNumber, n.substring(with: m.range).filter(\.isNumber).count > 7 { found.append((m.range, .phone)) }
            if m.resultType == .address, m.range.length > 9 { found.append((m.range, .place)) }
        }
        // Le nom de session lu dans un chemin se retrouve souvent ailleurs : « nathan@MacBook ».
        for p in people where p.count > 2 && p.lowercased() != "shared" {
            every(rx("(?<![\\p{L}\\d])" + NSRegularExpression.escapedPattern(for: p) + "(?![\\p{L}\\d])", .caseInsensitive), .name)
        }
        if names { found += persons(s) }
        return merge(found, n)
    }

    /// Chaque endroit du texte n'est masqué qu'une fois : le premier trouvé garde la place.
    private static func merge(_ l: [(NSRange, Kind)], _ n: NSString) -> [Hit] {
        var taken = IndexSet(), out: [(NSRange, Kind)] = []
        for (r, k) in l where !taken.intersects(integersIn: r.location..<(r.location + r.length)) {
            taken.insert(integersIn: r.location..<(r.location + r.length))
            out.append((r, k))
        }
        return out.sorted { $0.0.location < $1.0.location }.enumerated().map {
            Hit(id: $0.offset, range: $0.element.0, kind: $0.element.1, text: n.substring(with: $0.element.0))
        }
    }

    /// Autour de chaque « @ », sans expression régulière : le temps ne dépend pas du texte.
    private static func emails(_ n: NSString) -> [NSRange] {
        var out: [NSRange] = [], from = 0
        let local = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "._%+-")),
            host = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: ".-"))
        func has(_ set: CharacterSet, _ i: Int) -> Bool { UnicodeScalar(n.character(at: i)).map(set.contains) ?? false }
        while from < n.length {
            let a = n.range(of: "@", range: NSRange(location: from, length: n.length - from))
            guard a.location != NSNotFound else { break }
            var i = a.location, j = a.location + 1
            while i > 0, a.location - i < 64, has(local, i - 1) { i -= 1 }
            while j < n.length, j - a.location < 250, has(host, j) { j += 1 }
            while j > a.location + 1, ".-".contains(Character(UnicodeScalar(UInt8(clamping: n.character(at: j - 1))))) { j -= 1 }
            let domain = n.substring(with: NSRange(location: a.location + 1, length: j - a.location - 1)), end = domain.split(separator: ".").last ?? ""
            if i < a.location, domain.contains("."), end.count > 1, end.allSatisfy(\.isLetter) { out.append(NSRange(location: i, length: j - i)) }
            from = max(j, a.location + 1)
        }
        return out
    }

    /// Chemins entiers et noms de session. Un chemin entre guillemets, ou avec des espaces suivies d'un autre dossier, est pris jusqu'au bout.
    private static func folders(_ n: NSString, _ all: NSRange) -> ([NSRange], Set<String>) {
        var out: [NSRange] = [], names = Set<String>()
        for m in home?.matches(in: n as String, range: all) ?? [] {
            guard out.last.map({ m.range.location >= $0.location + $0.length }) ?? true else { continue }
            names.insert(n.substring(with: m.range(at: 1)))
            let quote: Character? = m.range.location > 0 ? Character(UnicodeScalar(UInt8(clamping: n.character(at: m.range.location - 1)))) : nil
            var end = m.range.location + m.range.length
            while end < n.length, end - m.range.location < 2000 {
                let ch = Character(UnicodeScalar(n.character(at: end)) ?? "x")
                if ch == "\n" || ch == "\r" || ch == "\t" { break }
                if quote == "\"" || quote == "'" {
                    if ch == quote { break }
                } else if "\"'<>|:;,()".contains(ch) {
                    break
                } else if ch == " ", n.character(at: end - 1) != 92 {
                    // « Application Support/Bulle » : le mot suivant contient une barre, le chemin continue.
                    let rest = n.substring(with: NSRange(location: end + 1, length: min(120, n.length - end - 1))).prefix { !$0.isWhitespace }
                    guard rest.dropFirst().contains(where: { $0 == "/" || $0 == "\\" }), rest.first != "/", !rest.contains("://") else { break }
                }
                end += 1
            }
            while end > m.range.location + m.range.length, n.character(at: end - 1) == 46 { end -= 1 }
            out.append(NSRange(location: m.range.location, length: end - m.range.location))
        }
        return (out, names)
    }

    /// Une adresse IPv6 dans une suite de chiffres et de « : ». Une étiquette collée devant ne compte pas : « addr:fe80::1 ».
    private static func sixth(_ n: NSString, _ r: NSRange) -> NSRange? {
        func glued(_ i: Int) -> Bool {
            guard i >= 0, i < n.length, let x = UnicodeScalar(n.character(at: i)) else { return false }
            return x == "_" || CharacterSet.alphanumerics.contains(x)
        }
        func valid(_ r: NSRange) -> Bool {
            let s = n.substring(with: r)
            var a = in6_addr()
            return s.filter { $0 == ":" }.count > 1 && s.contains(where: \.isHexDigit) && inet_pton(AF_INET6, s, &a) == 1
        }
        var end = r.location + r.length
        guard !glued(end) else { return nil }
        // « fe80::1: injoignable » : les deux-points de la phrase. « fe80::1%en0 » : la carte réseau fait partie de l'adresse.
        if r.length > 3, n.character(at: end - 1) == 58, n.character(at: end - 2) != 58 { end -= 1 }
        var out = NSRange(location: r.location, length: end - r.location)
        if glued(r.location - 1) || !valid(out) {
            let first = n.range(of: ":", range: out)
            guard first.location != NSNotFound, first.location + 1 < end else { return nil }
            out = NSRange(location: first.location + 1, length: end - first.location - 1)
            guard valid(out) else { return nil }
        }
        if end < n.length, n.character(at: end) == 37 {
            var j = end + 1
            while j < n.length, j - end < 9, glued(j) { j += 1 }
            out.length += j - end
        }
        return out
    }
    /// Longue suite sans mots : lettres et chiffres mélangés, peu de répétitions.
    private static func random(_ s: String) -> Bool {
        let digits = s.filter(\.isNumber).count, letters = s.filter(\.isLetter).count
        guard digits > 4, letters > 4 else { return false }
        let n = Double(s.count), counts = Dictionary(s.map { ($0, 1.0) }, uniquingKeysWith: +)
        return -counts.values.reduce(0) { $0 + $1 / n * log2($1 / n) } > 3
    }
    /// Dans une clé tirée au hasard, majuscules, minuscules et chiffres alternent sans cesse. Dans un chemin, les mots font de longues suites.
    private static func scrambled(_ s: String) -> Bool {
        let kinds = s.map { $0.isUppercase ? 0 : $0.isLowercase ? 1 : $0.isNumber ? 2 : 3 }
        guard Set(kinds).isSuperset(of: [0, 1, 2]) else { return false }
        // Une clé a peu de barres : le hasard n'en met qu'une tous les 64 signes. Au-delà d'une sur 16, c'est un chemin de noms courts,
        // et ses barres ne comptent plus : « PV2026/Bat3/Lot2 » n'est pas une clé.
        let path = s.filter { $0 == "/" }.count * 16 > s.count
        let changes = zip(kinds, kinds.dropFirst()).filter { $0 != $1 && !(path && ($0 == 3 || $1 == 3)) }.count
        return Double(changes) > 0.38 * Double(s.count)
    }
    /// Politesses que macOS prend pour le début d'un nom : « Bonjour Léa Martin ».
    private static let greetings: Set<String> = [
        "bonjour", "bonsoir", "salut", "coucou", "hello", "hi", "hey", "dear", "cher", "chère", "chers", "chères", "merci", "madame", "monsieur",
        "mesdames", "messieurs", "mademoiselle", "mme", "mlle", "m", "mr", "mrs", "ms", "cordialement", "amicalement", "bisous", "hola", "buenos",
        "buenas", "días", "tardes", "gracias", "señor", "señora", "querido", "querida", "thanks", "à"
    ]
    /// Le nom sans la politesse. Nil s'il ne reste rien.
    static func surname(_ s: String, _ r: Range<String.Index>) -> Range<String.Index>? {
        var from = r.lowerBound
        while from < r.upperBound {
            let end = s[from..<r.upperBound].firstIndex { $0.isWhitespace || ",.".contains($0) } ?? r.upperBound
            guard end == from || greetings.contains(s[from..<end].lowercased()) else { break }
            from = end < r.upperBound ? s.index(after: end) : end
        }
        return from < r.upperBound ? from..<r.upperBound : nil
    }
    private static func persons(_ s: String) -> [(NSRange, Kind)] {
        let t = NLTagger(tagSchemes: [.nameType])
        t.string = s
        var out: [(NSRange, Kind)] = []
        t.enumerateTags(in: s.startIndex..<s.endIndex, unit: .word, scheme: .nameType, options: [.omitWhitespace, .omitPunctuation, .joinNames]) { tag, r in
            if tag == .personalName, let r = surname(s, r), s[r].count > 1 { out.append((NSRange(r, in: s), .name)) }
            return true
        }
        return out
    }

    static func apply(_ s: String, _ hits: [Hit], without: Set<Int> = []) -> String {
        let n = NSMutableString(string: s)
        for h in hits.reversed() where !without.contains(h.id) && h.range.location + h.range.length <= n.length {
            n.replaceCharacters(in: h.range, with: h.kind.tag)
        }
        return n as String
    }
    /// « 2 adresses e-mail, 1 numéro » : ce qui a été trouvé, sans en montrer le contenu.
    static func summary(_ hits: [Hit]) -> String {
        Kind.allCases.compactMap { k in
            let n = hits.filter { $0.kind == k }.count
            return n == 0 ? nil : tr(k.title).lowercased() + " (\(n))"
        }.joined(separator: ", ")
    }
}
