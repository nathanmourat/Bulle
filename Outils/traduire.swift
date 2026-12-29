// Traduit les textes de Bulle avec les modèles hors ligne d'Apple. Rien n'est envoyé sur internet.
// swiftc -o /tmp/traduire Outils/traduire.swift && /tmp/traduire en & /tmp/traduire es & wait    (depuis le dossier du projet, dix minutes la première fois)
// Langues/corrections.<langue>.json passe avant la machine ; seuls les textes nouveaux sont traduits.
import Foundation
import Translation

func literals(_ s: String) -> [String] {
    var out: [String] = [], cur = "", inside = false, skip = false; let c = Array(s); var i = 0
    while i < c.count {
        if !inside {
            if c[i] == "/", i + 1 < c.count, c[i + 1] == "/", i == 0 || c[i - 1] != ":" { while i < c.count, c[i] != "\n" { i += 1 } }
            else if c[i] == "\"" { if i + 2 < c.count, c[i + 1] == "\"", c[i + 2] == "\"" { i += 3; while i + 2 < c.count, !(c[i] == "\"" && c[i + 1] == "\"" && c[i + 2] == "\"") { i += 1 }; i += 2 } else { inside = true; cur = ""; skip = false } }
        } else if c[i] == "\\", i + 1 < c.count {
            if c[i + 1] == "(" { skip = true; var d = 0; i += 1; repeat { if c[i] == "(" { d += 1 } else if c[i] == ")" { d -= 1 }; i += 1 } while d > 0 && i < c.count; i -= 1 }
            else { cur.append(c[i + 1] == "n" ? "\n" : c[i + 1]); i += 1 }
        } else if c[i] == "\"" { inside = false; if !skip { out.append(cur) } } else { cur.append(c[i]) }
        i += 1
    }
    return out
}
/// Un texte pour l'utilisateur : une majuscule ou un guillemet au début, au moins deux lettres minuscules, pas un identifiant.
func shown(_ s: String) -> Bool { guard let f = s.first, f.isUppercase || "«".contains(f), s.count > 2, s.count < 600, s.filter(\.isLowercase).count > 1, !s.contains("://"), !s.hasPrefix("AX"), !s.hasPrefix("kC"), !s.contains("</") else { return false }; return s.contains(" ") || s.allSatisfy { $0.isLetter || $0 == "…" || $0 == "-" || $0 == "'" } && !s.dropFirst().contains(where: \.isUppercase) }
func quote(_ s: String) -> String { "\"" + s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"").replacingOccurrences(of: "\n", with: "\\n") + "\"" }

let fm = FileManager.default
var all: Set<String> = []
for f in try fm.contentsOfDirectory(atPath: "Sources") where f.hasSuffix(".swift") && !["Essais.swift", "Bench.swift", "Album.swift"].contains(f) && !f.hasPrefix("Tests") { all.formUnion(literals(try String(contentsOfFile: "Sources/" + f, encoding: .utf8)).filter(shown)) }
print(all.count, "textes")
for lang in CommandLine.arguments.count > 1 ? Array(CommandLine.arguments.dropFirst()) : ["en", "es"] {
    let path = "Langues/\(lang).strings"
    var done = (NSDictionary(contentsOfFile: path) as? [String: String] ?? [:]).filter { all.contains($0.key) }
    let fixes = (try? JSONDecoder().decode([String: String].self, from: Data(contentsOf: URL(fileURLWithPath: "Langues/corrections.\(lang).json")))) ?? [:]
    let new = all.filter { done[$0] == nil && fixes[$0] == nil }.sorted()
    let t = TranslationSession(installedSource: .init(identifier: "fr"), target: .init(identifier: lang))
    for part in stride(from: 0, to: new.count, by: 60).map({ Array(new[$0..<min($0 + 60, new.count)]) }) {
        for r in try await t.translations(from: part.map { .init(sourceText: $0, clientIdentifier: $0) }) { if let k = r.clientIdentifier { done[k] = r.targetText.replacingOccurrences(of: "Bubble", with: "Bulle").replacingOccurrences(of: "Burbuja", with: "Bulle") } }
    }
    // Un mot seul : la machine écrit « to copy » ou oublie la majuscule.
    for (k, v) in done {
        var t = v.replacingOccurrences(of: "...", with: "…")
        if lang == "en", t.hasPrefix("to "), !k.hasPrefix("À ") { t = String(t.dropFirst(3)) }
        if let f = k.first, f.isUppercase, let g = t.first, g.isLowercase { t = g.uppercased() + t.dropFirst() }
        done[k] = t
    }
    for (k, v) in fixes { done[k] = v }
    try ("/* Fait par Outils/traduire.swift. Corriger dans corrections.\(lang).json. */\n" + done.sorted { $0.key < $1.key }.map { "\(quote($0.key)) = \(quote($0.value));" }.joined(separator: "\n") + "\n").write(toFile: path, atomically: true, encoding: .utf8)
    print(lang, new.count, "traduits,", done.count, "en tout")
}
