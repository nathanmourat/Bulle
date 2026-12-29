import Foundation

/// Un repère de temps dans une note : [12:40], ou [1:02:40] après une heure.
enum Stamp {
    static let star = "★"
    static func text(_ t: Double) -> String {
        let s = Int(near: max(0, t).rounded(.down))
        return s >= 3600 ? String(format: "[%ld:%02ld:%02ld]", s / 3600, s / 60 % 60, s % 60) : String(format: "[%02ld:%02ld]", s / 60, s % 60)
    }
    private static let shape = try? NSRegularExpression(pattern: "\\[(?:(\\d{1,2}):)?(\\d{1,3}):(\\d{2})\\]")
    /// Les repères d'un texte, avec leur place et leur temps en secondes.
    static func find(_ s: String, in part: NSRange? = nil) -> [(range: NSRange, time: Double)] {
        let n = s as NSString, all = NSRange(location: 0, length: n.length)
        return (shape?.matches(in: s, range: part.map { NSIntersectionRange($0, all) } ?? all) ?? []).compactMap { m in
            func v(_ i: Int) -> Int { let r = m.range(at: i); return r.location == NSNotFound ? 0 : Int(n.substring(with: r)) ?? 0 }
            guard v(3) < 60, m.range(at: 1).location == NSNotFound || v(2) < 60 else { return nil }
            return (m.range, Double(v(1) * 3600 + v(2) * 60 + v(3)))
        }
    }
    /// Les lignes marquées d'une étoile, pour y revenir vite.
    static func stars(_ s: String) -> [(time: Double, line: String)] {
        s.components(separatedBy: "\n").compactMap { l in
            guard l.contains(star), let f = find(l).first else { return nil }
            let rest = (l as NSString).replacingCharacters(in: f.range, with: "").replacingOccurrences(of: star, with: "").trimmingCharacters(
                in: .whitespaces)
            return (f.time, rest)
        }
    }
    /// Où l'écoute commence : un peu avant le repère, pour entendre le début de la phrase.
    static func start(_ t: Double, back: Double) -> Double { max(0, t - max(0, back)) }
}

/// Un mot entendu, avec son heure dans l'enregistrement. Noms courts : une heure de cours en compte dix mille.
struct Heard: Codable, Equatable { var t = 0.0, d = 0.0, m = "" }

enum HeardWords {
    private struct File: Codable { var langue = "", mots: [Heard] = [] }
    static let limit = 400_000
    static func side(_ audio: URL) -> URL { audio.deletingPathExtension().appendingPathExtension("mots.json") }
    static func read(_ audio: URL) -> [Heard]? { (try? Data(contentsOf: side(audio))).flatMap(decode) }
    static func decode(_ d: Data) -> [Heard]? {
        guard let f = try? JSONDecoder().decode(File.self, from: d) else { return nil }
        return Array(f.mots.filter { $0.t.isFinite && $0.t >= 0 && $0.d.isFinite }.prefix(limit))
    }
    static func write(_ l: [Heard], _ audio: URL, language: String) -> Bool {
        (try? JSONEncoder().encode(File(langue: language, mots: l)).write(to: side(audio), options: .atomic)) != nil
    }

    /// Réunit deux réponses de la dictée. Selon les cas, macOS envoie la suite, le texte entier repris depuis le début,
    /// ou une suite dont l'heure repart de zéro.
    static func join(_ old: [Heard], _ new: [Heard]) -> [Heard] {
        guard let a = old.first, let z = old.last else { return new }
        guard let b = new.first else { return old }
        if b.t >= z.t { return old + new }
        if new.count >= old.count, LauncherModel.fold(a.m) == LauncherModel.fold(b.m), abs(a.t - b.t) < 1 { return new }
        let shift = z.t + z.d
        return old + new.map { Heard(t: $0.t + shift, d: $0.d, m: $0.m) }
    }
    static func shifted(_ l: [Heard], by t: Double) -> [Heard] {
        l.map { Heard(t: (($0.t + t) * 100).rounded() / 100, d: ($0.d * 100).rounded() / 100, m: $0.m) }
    }

    struct Found: Identifiable, Equatable { let time: Double, before: String, hit: String, after: String; var id: Double { time } }
    private static func pieces(_ s: String) -> [String] { LauncherModel.fold(s).split { !$0.isLetter && !$0.isNumber }.map(String.init) }
    /// Les passages où ces mots se suivent. Le dernier mot peut n'être que commencé.
    static func search(_ q: String, _ l: [Heard], max: Int = 200) -> [Found] {
        let want = pieces(q)
        guard let last = want.last else { return [] }
        // « l'énergie » compte pour deux morceaux : « énergie » le trouve.
        var flat: [(String, Int)] = []
        for (i, w) in l.enumerated() { for p in pieces(w.m) { flat.append((p, i)) } }
        guard flat.count >= want.count else { return [] }
        var out: [Found] = [], seen = -1
        for k in 0...(flat.count - want.count) where out.count < max {
            guard flat[k + want.count - 1].0.hasPrefix(last), want.dropLast().enumerated().allSatisfy({ flat[k + $0.offset].0 == $0.element }) else {
                continue
            }
            let a = flat[k].1, b = flat[k + want.count - 1].1
            guard a > seen else { continue }
            seen = b
            func say(_ r: Range<Int>) -> String { l[r.clamped(to: 0..<l.count)].map(\.m).joined(separator: " ") }
            out.append(
                Found(
                    time: l[a].t, before: say(Swift.max(0, a - 7)..<a), hit: say(a..<(b + 1)), after: say((b + 1)..<Swift.max(b + 1, min(l.count, b + 8)))))
        }
        return out
    }
    /// Texte suivi, coupé en paragraphes aux silences de plus d'une seconde et demie.
    static func prose(_ l: [Heard]) -> String {
        var out = "", end = 0.0
        for w in l {
            if out.isEmpty || w.t - end > 1.5 { out += (out.isEmpty ? "" : "\n\n") + Stamp.text(w.t) + " " } else { out += " " }
            out += w.m
            end = w.t + w.d
        }
        return out
    }

    /// Où couper un long enregistrement : l'endroit le plus calme de la fin du morceau, pour ne pas trancher un mot.
    static func quiet(_ levels: [Float], from: Int) -> Int {
        guard !levels.isEmpty else { return 0 }
        let a = min(max(0, from), levels.count - 1)
        return levels[a...].indices.min { levels[$0] < levels[$1] } ?? levels.count - 1
    }
}
