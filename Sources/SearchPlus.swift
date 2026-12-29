import AppKit
import Contacts
import EventKit
import NaturalLanguage
import QuickLookThumbnailing
import SwiftUI
import Translation

private let again: () -> Void = { LauncherModel.shared.search() }
let searchOptions = OptGroup(name: "Recherche", symbol: "magnifyingglass", list: [
    pick("search.size", "Taille de la fenêtre", "", ["Normale", "Grande", "Très grande"]),
    tog("search.move", "Déplacer la fenêtre à la souris", "Elle se rouvre là où tu l'as laissée."),
    tog("search.preview", "Aperçu permanent à droite"),
    tog("search.habits", "Classer selon tes habitudes", "", true, then: again),
    tog("search.typos", "Tolérer les fautes de frappe", "", true, then: again),
    tog("search.content", "Chercher aussi dans le texte des documents", "Utilise l'index de macOS.", then: again),
    field("search.folder", "Chercher seulement dans", "Chemin d'un dossier. Vide : tout ton dossier personnel.", "", "~/Documents", then: again),
    rows("search.exclude", "Dossiers à ignorer", "Un chemin ou un nom de dossier par ligne.", "", then: again),
    tog("search.history", "Garder les dernières recherches", "", true),
    rows("search.aliases", "Synonymes", "mot = nom d'app, chemin de fichier ou adresse. Exemple : cours = ~/Documents/Cours", "", then: again),
    rows("search.words", "Mots magiques", "mot = action ; action. Mêmes actions que les raccourcis personnels.", "", then: again),
    rows("search.sites", "Tes sites", "mot = Nom adresse. La recherche est ajoutée à la fin de l'adresse.", "", then: again),
    tog("search.lastSite", "Proposer le dernier site utilisé en premier", "", true, then: again),
    tog("search.suggest", "Suggestions du web pendant la frappe", "Envoie à Google ce que tu tapes, lettre après lettre.", then: again),
    tog("search.windows", "Fenêtres ouvertes", "", true, then: again),
    tog("search.tabs", "Onglets de Safari, Chrome et Brave", "macOS demande l'accord une fois par navigateur.", then: again),
    tog("search.bookmarks", "Favoris des navigateurs", "Chrome, Brave, Edge, Vivaldi et Arc. Ceux de Safari demandent l'accès complet au disque.", then: again),
    tog("search.past", "Historique des navigateurs", "Pages déjà vues dans Chrome, Brave, Edge, Vivaldi, Arc et Firefox, lues sur ce Mac seulement. Safari demande l'accès complet au disque.", then: again),
    tog("see.on", "Images retrouvées par ce qu'on y voit", "Bulle lit tes images sur ce Mac, sur secteur, par petits lots. Rien n'est envoyé.", then: { if opt("see.on") { Seen.shared.scan(80) } else { Seen.shared.forget() } }),
    rows("see.folders", "Dossiers d'images à lire", "Un dossier par ligne. macOS peut demander ton accord pour chacun.", "~/Pictures\n~/Desktop\n~/Downloads"),
    tog("search.contacts", "Contacts", "", then: { if opt("search.contacts") { CNContactStore().requestAccess(for: .contacts) { _, _ in } } }),
    tog("search.events", "Événements et rappels", "Si Bulle a déjà accès au calendrier.", true, then: again),
])

// MARK: - Rapprochement des mots

enum Match {
    /// Nombre de lettres à changer, ajouter, ôter ou échanger. S'arrête au-delà de `max`.
    static func distance(_ a: [Character], _ b: [Character], max: Int) -> Int {
        guard abs(a.count - b.count) <= max else { return max + 1 }
        if a.isEmpty || b.isEmpty { return Swift.max(a.count, b.count) }
        var old = [Int](), last = Array(0...b.count)
        for i in 1...a.count {
            var row = [i] + Array(repeating: 0, count: b.count)
            for j in 1...b.count {
                row[j] = min(last[j] + 1, row[j - 1] + 1, last[j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1))
                if i > 1, j > 1, a[i - 1] == b[j - 2], a[i - 2] == b[j - 1] { row[j] = min(row[j], old[j - 2] + 1) }
            }
            if row.min()! > max { return max + 1 }
            old = last; last = row
        }
        return last[b.count]
    }
    static func initials(_ name: String) -> String {
        var out = "", before: Character = " "
        for c in name { if c.isLetter || c.isNumber, !(before.isLetter || before.isNumber) || c.isUppercase && before.isLowercase { out.append(c) }; before = c }
        return LauncherModel.fold(out)
    }
    /// Ce qui ne dépend que du nom : calculé à la première recherche, puis gardé.
    private struct Ready { let words: [Substring], letters: [[Character]], initials: String }
    private static var ready: [String: Ready] = [:]
    private static func prepare(_ n: String, _ name: String) -> Ready {
        let key = n + "\u{1}" + name
        if let r = ready[key] { return r }
        if ready.count > 20_000 { ready = [:] }
        let w = n.split(whereSeparator: { " -".contains($0) }), r = Ready(words: w, letters: w.map(Array.init) + [Array(n)], initials: initials(name))
        ready[key] = r
        return r
    }
    /// 0 : meilleur. nil : aucun rapport. `q` et `n` déjà sans accents ni majuscules.
    static func rank(_ q: String, _ n: String, _ name: String, typos: Bool) -> Int? {
        if n.hasPrefix(q) { return 0 }
        let known = prepare(n, name), long = q.count
        if known.words.contains(where: { $0.hasPrefix(q) }) { return 1 }
        if long >= 2, known.initials.hasPrefix(q) { return 1 }
        if n.contains(q) { return 2 }
        guard typos, long >= 4 else { return nil }
        let max = long >= 8 ? 2 : 1, a = Array(q)
        return known.letters.contains { w in
            w.count >= 3 && (distance(a, w, max: max) <= max || w.count > a.count && distance(a, Array(w.prefix(a.count)), max: max) <= max)
        } ? 3 : nil
    }
}

/// Ce que tu ouvres le plus souvent, avec un poids qui baisse au fil des jours.
enum Habits {
    private static var uses = UserDefaults.standard.dictionary(forKey: "habitudes") as? [String: [Double]] ?? [:]
    private static var picks = UserDefaults.standard.dictionary(forKey: "habitudesMots") as? [String: String] ?? [:]
    static func note(_ id: String, _ q: String) {
        uses[id] = [score(id) + 1, Date().timeIntervalSince1970]
        if uses.count > 400 { uses = Dictionary(uniqueKeysWithValues: uses.sorted { $0.value[1] > $1.value[1] }.prefix(300).map { ($0.key, $0.value) }) }
        if !q.isEmpty { picks[q] = id; if picks.count > 400 { picks.removeAll() } }
        UserDefaults.standard.set(uses, forKey: "habitudes"); UserDefaults.standard.set(picks, forKey: "habitudesMots")
    }
    static func score(_ id: String) -> Double { uses[id].map { $0[0] * pow(0.5, (Date().timeIntervalSince1970 - $0[1]) / (14 * 86400)) } ?? 0 }
    static func chosen(_ q: String) -> String? { picks[q] }
    static func forget(_ id: String? = nil) {
        if let id { uses[id] = nil; picks = picks.filter { $0.value != id } } else { uses = [:]; picks = [:] }
        UserDefaults.standard.set(uses, forKey: "habitudes"); UserDefaults.standard.set(picks, forKey: "habitudesMots")
    }
}

final class SearchHistory: ObservableObject {
    static let shared = SearchHistory()
    @Published private(set) var list = UserDefaults.standard.stringArray(forKey: "recherches") ?? []
    func note(_ q: String) {
        let t = q.trimmingCharacters(in: .whitespaces)
        guard opt("search.history"), t.count > 2, !SearchMore.secret(t) else { return }
        list = Array(([t] + list.filter { $0 != t }).prefix(30)); UserDefaults.standard.set(list, forKey: "recherches")
    }
    func clear() { list = []; UserDefaults.standard.removeObject(forKey: "recherches"); Habits.forget() }
}

// MARK: - Fichiers

enum FileFilter: String, CaseIterable, Identifiable {
    case pdf = "PDF", image = "Images", folder = "Dossiers", text = "Documents", week = "Cette semaine", content = "Contenu"
    var id: String { rawValue }
    var rule: String {
        switch self {
        case .pdf: "kMDItemContentTypeTree == 'com.adobe.pdf'"
        case .image: "kMDItemContentTypeTree == 'public.image'"
        case .folder: "kMDItemContentTypeTree == 'public.folder'"
        case .text: "(kMDItemContentTypeTree == 'public.composite-content' || kMDItemContentTypeTree == 'public.text')"
        case .week: "kMDItemContentModificationDate >= $time.now(-604800)"
        case .content: ""
        }
    }
    static func query(_ raw: String, _ f: Set<FileFilter>, content: Bool) -> String {
        let words = raw.split(separator: " ").map { $0.replacingOccurrences(of: "\\", with: "").replacingOccurrences(of: "\"", with: "").replacingOccurrences(of: "*", with: "") }.filter { !$0.isEmpty }
        let names = words.map { w in content ? "(kMDItemFSName == \"*\(w)*\"cd || kMDItemTextContent == \"\(w)*\"cd)" : "kMDItemFSName == \"*\(w)*\"cd" }
        return (names + allCases.filter { f.contains($0) && !$0.rule.isEmpty }.map(\.rule)).joined(separator: " && ")
    }
    static var root: String { let p = (optS("search.folder") as NSString).expandingTildeInPath; return p.isEmpty || !FileManager.default.fileExists(atPath: p) ? NSHomeDirectory() : p }
    static func excluded(_ p: String, _ l: [String]) -> Bool {
        l.contains { x in
            x.contains("/")
                ? p.hasPrefix(((x as NSString).expandingTildeInPath as NSString).appendingPathComponent("")) || p.hasPrefix((x as NSString).expandingTildeInPath + "/") : p.contains("/" + x + "/")
        }
    }
}

// MARK: - Réponses immédiates

enum SearchMore {
    static func entry(_ id: String, _ name: String, _ symbol: String, _ detail: String, icon: NSImage? = nil, value: String = "", _ run: @escaping () -> Void) -> Entry {
        Entry(id: id, name: name, kind: .command, icon: icon, symbol: symbol, detail: detail, value: value, run: run)
    }
    static func copy(_ id: String, _ name: String, _ symbol: String, _ detail: String, _ text: String, icon: NSImage? = nil) -> Entry {
        entry(id, name, symbol, detail, icon: icon, value: text) {
            Clipboard.shared.copy(text); Toast.show("doc.on.doc", "Copié", seconds: 2)
        }
    }

    static func instant(_ raw: String, _ q: String) -> [Entry] {
        var out = Chain.entries(raw) + SelectionSearch.entries(raw, q) + CodeSearch.entries(raw, q)
        let p = raw.split(separator: " ", maxSplits: 1).map(String.init); guard !p.isEmpty else { return out }
        let head = LauncherModel.fold(p[0]), rest = p.count > 1 ? p[1] : ""
        for (k, v) in optPairs("search.aliases") where LauncherModel.fold(k) == q { if let e = target(k, v) { out.append(e) } }
        for (k, v) in optPairs("search.words") where LauncherModel.fold(k) == q {
            out.append(entry("magie:" + k, k, "wand.and.stars", v.replacingOccurrences(of: " ; ", with: ", puis ")) { Deed.run(v) })
        }
        if raw.hasPrefix(">"), raw.count > 2 {
            let c = String(raw.dropFirst()).trimmingCharacters(in: .whitespaces)
            out.append(entry("terminal", c, "terminal", "Entrée pour lancer dans le terminal et voir le résultat") { Console.run(c) })
        }
        guard !rest.isEmpty else { return out + codes(raw, q) }
        out += PlanSearch.entries(head, rest)
        switch head {
        case "raccourci", "rac":
            let a = rest.split(separator: ":", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            guard !a.isEmpty else { break }
            out.append(entry("raccourci", "Raccourci « \(a[0]) »", "square.stack.3d.up", a.count > 1 ? "Avec le texte : \(a[1])" : "Ajoute « : texte » pour lui donner un texte") { Console.shortcut(a[0], a[safe: 1]) })
        case "brew":
            let a = rest.split(separator: " ").map(String.init)
            if a.allSatisfy({ $0.wholeMatch(of: once(/[A-Za-z0-9@._\/+-]+/)) != nil }) { out.append(entry("brew", "brew " + rest, "mug", "Entrée pour lancer Homebrew") { Console.brew(a) }) }
        case "conjuguer", "conj":
            if let t = Verbs.table(rest.lowercased()) {
                out.append(entry("conj", Verbs.short(t), "text.book.closed", "Entrée pour tous les temps") { ToolText.show("Conjugaison de \(rest.lowercased())", Verbs.text(t)) })
            }
        case "synonyme", "synonymes", "syn":
            if let l = near(rest) {
                out.append(copy("syn", l.prefix(6).joined(separator: ", "), "text.badge.plus", "Mots de sens proche, calculés sur le Mac (ce n'est pas un dictionnaire)", l.joined(separator: ", ")))
            }
        case "contraire", "contraires", "antonyme": out.append(entry("contraire", "Contraires de « \(rest) »", "arrow.left.arrow.right", "Ouvre le Wiktionnaire") { site("https://fr.wiktionary.org/wiki/", rest) })
        case "ortho", "orthographe", "ecrire":
            let c = NSSpellChecker.shared, r = NSRange(location: 0, length: (rest as NSString).length)
            let bad = c.checkSpelling(of: rest, startingAt: 0, language: "fr", wrap: false, inSpellDocumentWithTag: 0, wordCount: nil).length > 0
            if !bad { out.append(copy("ortho", "« \(rest) » est bien écrit", "checkmark.seal", "Entrée pour copier", rest)) }
            else { for g in (c.guesses(forWordRange: r, in: rest, language: "fr", inSpellDocumentWithTag: 0) ?? []).prefix(4) { out.append(copy("ortho:" + g, g, "character.cursor.ibeam", "Orthographe proposée", g)) } }
        case "note", "notes": out.append(entry("notes", "Chercher « \(rest) » dans Notes", "note.text", "Ouvre l'app Notes") { Apps.notes(rest) })
        case "photo", "photos": out.append(entry("photos", "Chercher « \(rest) » dans Photos", "photo.on.rectangle", "Par contenu : chien, plage, reçu…") { Apps.photos(rest) })
        case "ouvre", "ouvrir": break
        default: break
        }
        let mine = optPairs("search.sites").compactMap { k, v -> (String, String, String)? in v.range(of: "http").map { (k, String(v[..<$0.lowerBound]).trimmingCharacters(in: .whitespaces), String(v[$0.lowerBound...])) } }
        if let s = mine.first(where: { LauncherModel.fold($0.0) == head }) {
            out.append(
                entry("monsite", "\(s.1.isEmpty ? s.0 : s.1) : \(rest)", "arrow.up.right.square", "Ouvrir dans le navigateur") {
                    UserDefaults.standard.set([s.1, s.2], forKey: "dernierSite"); site(s.2, rest)
                })
        }
        return out + codes(raw, q)
    }
    static func site(_ base: String, _ q: String) { if let e = q.addingPercentEncoding(withAllowedCharacters: .alphanumerics), let u = URL(string: base + e), ["http", "https"].contains(u.scheme) { NSWorkspace.shared.open(u) } }
    static func last(_ raw: String) -> Entry? {
        guard opt("search.lastSite"), let l = UserDefaults.standard.stringArray(forKey: "dernierSite"), l.count == 2 else { return nil }
        return entry("dernier", "Chercher « \(raw) » sur \(l[0])", "clock.arrow.circlepath", "Dernier site utilisé") { site(l[1], raw) }
    }
    private static func target(_ k: String, _ v: String) -> Entry? {
        if v.hasPrefix("http"), let u = URL(string: v) { return entry("alias:" + k, k, "link", v) { NSWorkspace.shared.open(u) } }
        let path = (v as NSString).expandingTildeInPath
        if path.hasPrefix("/"), FileManager.default.fileExists(atPath: path) { return LauncherModel.file(path) }
        return LauncherModel.shared.named(v)
    }
    /// Émojis, caractères et couleurs.
    private static func codes(_ raw: String, _ q: String) -> [Entry] {
        var out: [Entry] = []
        if let c = Colors.find(raw) { out.append(copy("couleur", c.name, "paintpalette", "#\(Opts.hex(c.rgb)) · rgb(\(Int(c.rgb.r * 255)), \(Int(c.rgb.g * 255)), \(Int(c.rgb.b * 255)))", "#" + Opts.hex(c.rgb), icon: Colors.swatch(c.rgb))) }
        guard q.count >= 3 else { return out }
        let wants = q.hasPrefix("emoji "), t = wants ? String(q.dropFirst(6)) : q
        for (s, n) in Symbols.matching(t).prefix(3) { out.append(copy("signe:" + s, s, "character", n + " · Entrée pour copier", s, icon: Symbols.image(s))) }
        for (s, n) in Emoji.matching(t).prefix(wants ? 12 : 3) { out.append(copy("emoji:" + s, n.prefix(1).uppercased() + n.dropFirst(), "face.smiling", "Émoji · Entrée pour copier", s, icon: Symbols.image(s))) }
        return out
    }
    static func near(_ w: String) -> [String]? {
        let t = w.lowercased().trimmingCharacters(in: .whitespaces)
        guard let e = NLEmbedding.wordEmbedding(for: .french) else { return nil }
        let l = e.neighbors(for: t, maximumCount: 14).map(\.0).filter { $0 != t }
        return l.isEmpty ? nil : l
    }

    // MARK: Réponses qui arrivent un peu après

    /// Premiers mots suivis d'un texte personnel : à masquer, à taper, à corriger, à coder.
    /// Ce texte ne part pas vers les suggestions du web, ne se cherche pas dans les fichiers et ne reste pas dans l'historique des recherches.
    private static let secrets: Set<String> = ["anonymiser", "taper", "typo", "base64", "b64"]
    static func secret(_ raw: String) -> Bool { starts(raw, secrets) }
    /// Le premier mot est dans la liste, et un texte le suit.
    private static func starts(_ raw: String, _ l: Set<String>) -> Bool {
        let t = raw.drop { $0 == " " }
        guard let i = t.firstIndex(of: " "), t.utf8.distance(from: t.startIndex, to: i) <= 20 else { return false }
        return l.contains(LauncherModel.fold(String(t[..<i]))) && t[i...].contains { $0 != " " }
    }

    static let order = ["trad", "fenetres", "onglets", "favoris", "images", "historique", "contacts", "agenda", "suggestions"]
    static func later(_ raw: String, _ q: String, _ put: @escaping (String, [Entry]) -> Void) {
        if CodeSearch.later(raw, { put("code", $0) }) || secret(raw) { return }
        let p = raw.split(separator: " ", maxSplits: 1).map(String.init)
        if p.count == 2, ["trad", "traduire", "traduis"].contains(LauncherModel.fold(p[0])) {
            Task { @MainActor in
                let r = await Translate.run(p[1])
                put(
                    "trad",
                    [
                        r.map { copy("trad", $0, "character.bubble", "Traduit sur le Mac · Entrée pour copier", $0) }
                            ?? entry("trad", "Traduction indisponible", "character.bubble", "Télécharge les langues : Réglages > Général > Langue et région > Langues de traduction") {
                                Run.settings("com.apple.Localization-Settings.extension")
                            }
                    ])
            }
            return
        }
        guard q.count >= 2 else { return }
        if opt("search.windows"), AXIsProcessTrusted() {
            put(
                "fenetres",
                WindowOrder.matching(SwitcherModel.windows(), raw).prefix(3).map { w in
                    entry("fenetre:\(w.id)", w.title.isEmpty ? w.app : w.title, "macwindow", "Fenêtre de \(w.app)", icon: w.icon) { SwitcherModel.focus(w) }
                })
        }
        if opt("search.events") {
            put(
                "agenda",
                Agenda.shared.find(q).prefix(3).map { e in
                    entry("evenement:\(e.id)", e.title, e.done ? "checklist" : "calendar", e.detail) {
                        NSWorkspace.shared.open(URL(fileURLWithPath: e.done ? "/System/Applications/Reminders.app" : "/System/Applications/Calendar.app"))
                    }
                })
        }
        guard q.count >= 3 else { return }
        if opt("search.tabs") {
            for r in NSWorkspace.shared.runningApplications {
                if let id = r.bundleIdentifier, Tabs.handles(id) {
                    Tabs.list(id) { l in
                        put(
                            "onglets",
                            l.filter { LauncherModel.fold($0.title + " " + $0.url).contains(q) }.prefix(3).map { t in
                                entry("onglet:" + id + t.id, t.title, "square.on.square", "Onglet de \(r.localizedName ?? "") · \(URL(string: t.url)?.host() ?? "")", icon: r.icon) {
                                    Tabs.select(id, t)
                                }
                            })
                    }
                }
            }
        }
        if opt("search.bookmarks") {
            DispatchQueue.global(qos: .userInitiated).async {
                let l = Bookmarks.all().filter { LauncherModel.fold($0.name + " " + $0.url).contains(q) }.prefix(3)
                DispatchQueue.main.async { put("favoris", l.map { b in entry("favori:" + b.url, b.name, "bookmark", b.url) { if let u = URL(string: b.url) { NSWorkspace.shared.open(u) } } }) }
            }
        }
        if opt("see.on"), !Safe.sharing {
            Task { @MainActor in
                put(
                    "images",
                    await Seen.shared.find(raw).prefix(4).map { x in
                        var e = LauncherModel.file(x.path); e.detail = LauncherModel.fold(x.words).contains(q) ? "Image où ce mot est écrit" : "Image trouvée par son contenu"; return e
                    })
            }
        }
        if opt("search.past"), !Safe.sharing {
            DispatchQueue.global(qos: .userInitiated).async {
                let l = Past.search(raw).prefix(4)
                DispatchQueue.main.async {
                    put(
                        "historique",
                        l.map { v in
                            entry("vu:" + v.url, v.title, "clock.arrow.circlepath", "Déjà vu dans \(v.browser) · " + (URL(string: v.url)?.host() ?? "")) {
                                if let u = URL(string: v.url) { NSWorkspace.shared.open(u) }
                            }
                        })
                }
            }
        }
        if opt("search.contacts"), CNContactStore.authorizationStatus(for: .contacts) == .authorized {
            DispatchQueue.global(qos: .userInitiated).async {
                let keys = [CNContactGivenNameKey, CNContactFamilyNameKey, CNContactOrganizationNameKey, CNContactPhoneNumbersKey, CNContactEmailAddressesKey] as [CNKeyDescriptor]
                let l = (try? CNContactStore().unifiedContacts(matching: CNContact.predicateForContacts(matchingName: raw), keysToFetch: keys)) ?? []
                DispatchQueue.main.async { put("contacts", l.prefix(3).map { c in
                    let info = [c.phoneNumbers.first?.value.stringValue, c.emailAddresses.first.map { $0.value as String }].compactMap { $0 }
                            return entry(
                                "contact:" + c.identifier, [c.givenName, c.familyName].filter { !$0.isEmpty }.joined(separator: " ").nilIfEmpty ?? c.organizationName, "person.crop.circle",
                                info.joined(separator: " · ").nilIfEmpty ?? "Contact", value: info.first ?? ""
                            ) { if let u = URL(string: "addressbook://" + c.identifier) { NSWorkspace.shared.open(u) } }
                }) }
            }
        }
        // Chercher dans ses propres enregistrements ne regarde pas le web non plus.
        if opt("search.suggest"), !raw.hasPrefix(">"), !starts(raw, SelectionSearch.recordings) {
            Task { @MainActor in
                guard let u = Web.url("https://suggestqueries.google.com/complete/search", ["client": "firefox", "hl": "fr", "q": raw]),
                    let r = await Web.json(u, "suggestions de recherche") as? [Any], let l = r[safe: 1] as? [String]
                else { return }
                put("suggestions", l.filter { $0 != raw }.prefix(4).map { s in entry("suggestion:" + s, s, "magnifyingglass", "Suggestion du web") { site("https://www.google.com/search?q=", s) } })
            }
        }
    }
}

enum Translate {
    @MainActor static func run(_ s: String, to: String? = nil) async -> String? {
        let r = NLLanguageRecognizer(); r.languageHints = [.french: 0.5, .english: 0.4]; r.processString(s)
        let from = r.dominantLanguage?.rawValue ?? "en", target = to ?? (from == "fr" ? "en" : "fr")
        guard from != target else { return s }
        let t = TranslationSession(installedSource: Locale.Language(identifier: from), target: Locale.Language(identifier: target))
        return try? await t.translate(s).targetText
    }
}

enum Bookmarks {
    struct Item: Equatable { let name, url: String }
    static func files() -> [URL] {
        let h = FileManager.default.homeDirectoryForCurrentUser, s = h.appending(path: "Library/Application Support")
        return ["Google/Chrome", "BraveSoftware/Brave-Browser", "Microsoft Edge", "Vivaldi", "Arc/User Data"].flatMap { p -> [URL] in
            let u = s.appending(path: p); return ((try? FileManager.default.contentsOfDirectory(atPath: u.path)) ?? []).filter { $0 == "Default" || $0.hasPrefix("Profile ") }.map { u.appending(path: $0 + "/Bookmarks") }
        } + [h.appending(path: "Library/Safari/Bookmarks.plist")]          // refusé sans l'accès complet au disque, sans message
    }
    static func read(_ d: Data) -> [Item] {
        var out: [Item] = []
        func web(_ u: String, _ n: String?) { if u.hasPrefix("http") { out.append(Item(name: n.flatMap { $0.isEmpty ? nil : $0 } ?? u, url: u)) } }
        func chrome(_ d: [String: Any]) { if let u = d["url"] as? String { web(u, d["name"] as? String) }; (d["children"] as? [[String: Any]])?.forEach(chrome) }
        func safari(_ d: [String: Any]) { if let u = d["URLString"] as? String { web(u, (d["URIDictionary"] as? [String: Any])?["title"] as? String) }; (d["Children"] as? [[String: Any]])?.forEach(safari) }
        if d.starts(with: Data("bplist".utf8)) { if let p = try? PropertyListSerialization.propertyList(from: d, format: nil) as? [String: Any] { safari(p) } }
        else if let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any], let r = j["roots"] as? [String: Any] { r.keys.sorted().compactMap { r[$0] as? [String: Any] }.forEach(chrome) }
        return out
    }
    private static var cache: (at: Date, list: [Item]) = (.distantPast, []); private static let lock = NSLock()
    /// Gardés une minute : une frappe ne relit pas tous les fichiers.
    static func all() -> [Item] {
        lock.lock(); defer { lock.unlock() }
        if Date().timeIntervalSince(cache.at) > 60 { var seen = Set<String>(); cache = (Date(), files().compactMap { try? Data(contentsOf: $0) }.flatMap(read).filter { seen.insert($0.url).inserted }) }
        return cache.list
    }
}

enum Apps {
    private static func quoted(_ s: String) -> String { "\"" + s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\"" }
    static func notes(_ q: String) {
        Shell.run(
            "/usr/bin/osascript",
            [
                "-e",
                "tell application \"Notes\"\nset l to notes whose name contains \(quoted(q)) or plaintext contains \(quoted(q))\nset r to \"\"\nrepeat with n in l\nset r to r & (id of n) & tab & (name of n) & linefeed\nend repeat\nreturn r\nend tell"
            ], timeout: 60
        ) { d in
            guard let d else { Toast.show("note.text", "Notes n'a pas répondu, ou l'accord manque dans Confidentialité > Automatisation"); return }
            let l = String(decoding: d, as: UTF8.self).split(separator: "\n").compactMap { x -> (String, String)? in let p = x.split(separator: "\t", maxSplits: 1).map(String.init); return p.count == 2 ? (p[0], p[1]) : nil }
            guard !l.isEmpty else { Toast.show("note.text", "Aucune note ne contient « \(q) »"); return }
            let m = Pop()
            for (id, name) in l.prefix(25) { m.add(name, symbol: "note.text") { Shell.run("/usr/bin/osascript", ["-e", "tell application \"Notes\"\nshow note id \(quoted(id))\nactivate\nend tell"], timeout: 30) { _ in } } }
            m.popUp()
        }
    }
    static func photos(_ q: String) {
        Shell.run("/usr/bin/osascript", ["-e", "tell application \"Photos\"\nset l to search for \(quoted(q))\nif (count of l) is 0 then return 0\nactivate\nspotlight item 1 of l\nreturn count of l\nend tell"], timeout: 120) { d in
            let n = d.flatMap { Int(String(decoding: $0, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)) }
            Toast.show("photo", n == nil ? "Photos n'a pas répondu" : n == 0 ? "Aucune photo pour « \(q) »" : "\(n!) photos : la première est affichée", seconds: 4)
        }
    }
}

/// Commandes du terminal lancées à la main, avec leur résultat dans une fenêtre.
enum Console {
    static func run(_ c: String) {
        Toast.show("terminal", "En cours…", seconds: 120)
        Shell.run("/bin/zsh", ["-lc", c + " 2>&1; echo; echo \"[code $?]\""], timeout: 120) { d in
            Toast.dismiss()
            ToolText.show(
                "> " + c.prefix(50), d.map { String(decoding: $0, as: UTF8.self) } ?? "La commande a dépassé deux minutes ou n'a pas pu démarrer.", mono: true, size: CGSize(width: 680, height: 480))
        }
    }
    static func brew(_ a: [String]) {
        let path = ["/opt/homebrew/bin/brew", "/usr/local/bin/brew"].first { FileManager.default.isExecutableFile(atPath: $0) }
        guard let path else { Toast.show("mug", "Homebrew n'est pas installé"); return }
        if ["install", "upgrade", "uninstall", "remove", "update", "reinstall"].contains(a[0]), !AskMore.confirm("Lancer brew \(a.joined(separator: " ")) ?", "Homebrew va modifier les outils installés sur ce Mac.") { return }
        Toast.show("mug", "Homebrew travaille…", seconds: 900)
        Shell.run(path, a, timeout: 900) { d in
            Toast.dismiss()
            ToolText.show(
                "brew " + a.joined(separator: " "), d.map { String(decoding: $0, as: UTF8.self) }.flatMap(\.nilIfEmpty) ?? "Terminé, sans message.", mono: true, size: CGSize(width: 680, height: 480))
        }
    }
    static func shortcut(_ name: String, _ text: String?) {
        var a = ["run", name], file: URL?
        if let text { let f = FileManager.default.temporaryDirectory.appending(path: "bulle-\(UUID().uuidString).txt"); try? Data(text.utf8).write(to: f); file = f; a += ["-i", f.path] }
        let out = FileManager.default.temporaryDirectory.appending(path: "bulle-\(UUID().uuidString).txt")
        Shell.run("/usr/bin/shortcuts", a + ["-o", out.path, "--output-type", "public.utf8-plain-text"], timeout: 120) { d in
            file.map { try? FileManager.default.removeItem(at: $0) }
            guard d != nil else { Toast.show("square.stack.3d.up", "Le raccourci « \(name) » a échoué"); return }
            if let t = try? String(contentsOf: out, encoding: .utf8), !t.isEmpty {
                Clipboard.shared.copy(t); Toast.show("square.stack.3d.up", "Résultat copié : " + t.prefix(80), seconds: 4)
            } else {
                Toast.show("checkmark", "Raccourci « \(name) » terminé", seconds: 2)
            }
            try? FileManager.default.removeItem(at: out)
        }
    }
}

// MARK: - Émojis, caractères, couleurs

enum Emoji {
    /// Noms français fournis par macOS. `words` : chaque mot précédé d'un zéro, en octets, pour chercher un début de mot sans découper à chaque lettre.
    private struct Known { let sign, name: String; let plain, words: [UInt8]; let length: Int }
    private static let all: [Known] = {
        let f = "/System/Library/PrivateFrameworks/CoreEmoji.framework/Resources/fr.lproj/AppleName.strings"
        return ((NSDictionary(contentsOfFile: f) as? [String: String]) ?? [:]).map { k, v in
            let p = LauncherModel.fold(v)
            return Known(sign: k, name: v, plain: Array(p.utf8), words: p.split(whereSeparator: { !$0.isLetter }).flatMap { [0] + Array($0.utf8) }, length: p.count)
        }.sorted { ($0.name.count, $0.sign) < ($1.name.count, $1.sign) }
    }()
    static func warm() { _ = all.count }
    static func matching(_ q: String) -> [(String, String)] {
        // Un mot ne contient que des lettres : un chiffre ou un signe tapé n'en commence aucun.
        let word = !q.isEmpty && q.allSatisfy(\.isLetter) ? [0] + Array(q.utf8) : nil, loose = q.contains(" ")
        guard word != nil || loose else { return [] }
        // Rang et place seulement : trier les fiches entières coûtait plus que les trouver.
        let typed = Array(q.utf8)
        var found: [(rank: Int, at: Int)] = []
        for (i, e) in all.enumerated() where word.map({ Bytes.holds(e.words, $0) }) ?? false || loose && Bytes.holds(e.plain, typed) {
            found.append((e.length + (e.plain.starts(with: typed) ? 0 : 10_000), i))
        }
        return found.sorted { ($0.rank, $0.at) < ($1.rank, $1.at) }.prefix(40).map { (all[$0.at].sign, all[$0.at].name) }
    }
}
enum Bytes {
    static func holds(_ all: [UInt8], _ part: [UInt8]) -> Bool { !part.isEmpty && memmem(all, all.count, part, part.count) != nil }
}
enum Symbols {
    static let table: [(String, String)] = """
    → flèche droite|← flèche gauche|↑ flèche haut|↓ flèche bas|↔ flèche double|⇒ implique|⇔ équivalent|° degré|± plus ou moins|× multiplié|÷ divisé|≈ environ égal|≠ différent|≤ inférieur ou égal|≥ supérieur ou égal|∞ infini|√ racine|∑ somme|∏ produit|∫ intégrale|∂ dérivée partielle|∇ nabla|∆ delta majuscule|Ω oméga ohm|µ micro|π pi|α alpha|β bêta|γ gamma|δ delta|ε epsilon|η êta rendement|θ thêta|λ lambda|ρ rhô|σ sigma|τ tau|φ phi|ψ psi|ω oméga minuscule|² exposant deux carré|³ exposant trois cube|½ un demi|¼ un quart|¾ trois quarts|‰ pour mille|€ euro|£ livre|¥ yen|© copyright|® marque déposée|™ trademark|§ paragraphe|¶ pied de mouche|• puce|… points de suspension|– tiret demi cadratin|— tiret cadratin|« guillemet ouvrant|» guillemet fermant|“ guillemet anglais ouvrant|” guillemet anglais fermant|’ apostrophe|œ e dans l'o|Œ e dans l'o majuscule|æ e dans l'a|É e accent aigu majuscule|È e accent grave majuscule|À a accent grave majuscule|Ç c cédille majuscule|✓ coche|✗ croix|★ étoile pleine|☆ étoile vide|⌘ commande|⌥ option|⌃ contrôle|⇧ majuscule touche|⏎ entrée|⌫ effacer|∈ appartient|∉ n'appartient pas|⊂ inclus|∪ union|∩ intersection|∅ ensemble vide|∀ pour tout|∃ il existe|ℝ réels|ℕ naturels|ℤ entiers relatifs|ℂ complexes|∥ parallèle|⊥ perpendiculaire|∠ angle|₂ indice deux|₀ indice zéro
    """.split(separator: "|").map { let p = $0.split(separator: " ", maxSplits: 1); return (String(p[0]), p.count > 1 ? String(p[1]) : "") }
    private static let folded = table.map { ($0.0, $0.1, LauncherModel.fold($0.1)) }
    static func matching(_ q: String) -> [(String, String)] { folded.filter { $0.2.hasPrefix(q) || $0.2.contains(" " + q) }.map { ($0.0, $0.1) } }
    static func image(_ s: String) -> NSImage {
        NSImage(size: NSSize(width: 38, height: 38), flipped: false) { r in
            let t = NSAttributedString(string: s, attributes: [.font: NSFont.systemFont(ofSize: 27), .foregroundColor: !Look.light ? NSColor.white : NSColor.black]), z = t.size()
            t.draw(at: NSPoint(x: r.midX - z.width / 2, y: r.midY - z.height / 2)); return true
        }
    }
}
enum Colors {
    static let names: [(String, String)] = [
        ("rouge", "FF0000"), ("vert", "008000"), ("bleu", "0000FF"), ("jaune", "FFFF00"), ("orange", "FFA500"), ("violet", "8000FF"), ("rose", "FFC0CB"), ("marron", "800000"), ("noir", "000000"),
        ("blanc", "FFFFFF"), ("gris", "808080"), ("gris clair", "D3D3D3"), ("gris foncé", "404040"),
        ("cyan", "00FFFF"), ("magenta", "FF00FF"), ("turquoise", "40E0D0"), ("indigo", "4B0082"), ("beige", "F5F5DC"), ("bleu marine", "000080"), ("bleu ciel", "87CEEB"), ("bleu roi", "4169E1"),
        ("vert olive", "808000"), ("vert citron", "32CD32"), ("vert émeraude", "50C878"), ("saumon", "FA8072"), ("corail", "FF7F50"), ("or", "FFD700"), ("argent", "C0C0C0"), ("bordeaux", "6D071A"),
        ("lavande", "E6E6FA"), ("ocre", "CC7722"), ("kaki", "94812B"), ("menthe", "98FF98")
    ]
    static func find(_ raw: String) -> (name: String, rgb: RGB)? {
        let q = LauncherModel.fold(raw)
        if let n = names.first(where: { LauncherModel.fold($0.0) == q }), let c = Opts.rgb(n.1) { return (n.0.prefix(1).uppercased() + n.0.dropFirst(), c) }
        if let m = raw.wholeMatch(of: once(/#([0-9A-Fa-f]{6})/)), let c = Opts.rgb(String(m.1)) { return ("Couleur " + raw.uppercased(), c) }
        if let m = q.wholeMatch(of: once(/rgb\(?\s*(\d{1,3})[ ,;]+(\d{1,3})[ ,;]+(\d{1,3})\s*\)?/)), let r = Double(m.1), let g = Double(m.2), let b = Double(m.3), max(r, g, b) <= 255 {
            return ("Couleur", RGB(r: r / 255, g: g / 255, b: b / 255))
        }
        return nil
    }
    static func swatch(_ c: RGB) -> NSImage {
        NSImage(size: NSSize(width: 38, height: 38), flipped: false) { r in
            NSColor(srgbRed: c.r, green: c.g, blue: c.b, alpha: 1).setFill(); let p = NSBezierPath(roundedRect: r.insetBy(dx: 2, dy: 2), xRadius: 9, yRadius: 9); p.fill()
            NSColor.gray.withAlphaComponent(0.5).setStroke(); p.stroke(); return true
        }
    }
}

// MARK: - Conjugaison

enum Verbs {
    struct Table { let verb: String; let tenses: [(String, [String])] }
    private struct Odd { let now: [String]; let later: String; let done: String; var sub: (String, String)? = nil }
    /// Présent (6 formes), radical du futur, participe, radicaux du subjonctif s'ils sont particuliers.
    private static let odd: [String: Odd] = {
        func o(_ s: String, _ f: String, _ p: String, _ a: String? = nil, _ b: String? = nil) -> Odd { Odd(now: s.split(separator: " ").map(String.init), later: f, done: p, sub: a.map { ($0, b ?? $0) }) }
        return ["avoir": o("ai as a avons avez ont", "aur", "eu"), "être": o("suis es est sommes êtes sont", "ser", "été"), "aller": o("vais vas va allons allez vont", "ir", "allé", "aill", "all"),
            "faire": o("fais fais fait faisons faites font", "fer", "fait", "fass"), "pouvoir": o("peux peux peut pouvons pouvez peuvent", "pourr", "pu", "puiss"),
            "vouloir": o("veux veux veut voulons voulez veulent", "voudr", "voulu", "veuill", "voul"),
            "devoir": o("dois dois doit devons devez doivent", "devr", "dû"), "savoir": o("sais sais sait savons savez savent", "saur", "su", "sach"),
            "voir": o("vois vois voit voyons voyez voient", "verr", "vu"), "recevoir": o("reçois reçois reçoit recevons recevez reçoivent", "recevr", "reçu"),
            "venir": o("viens viens vient venons venez viennent", "viendr", "venu"), "tenir": o("tiens tiens tient tenons tenez tiennent", "tiendr", "tenu"), "prendre": o("prends prends prend prenons prenez prennent", "prendr", "pris"),
            "mettre": o("mets mets met mettons mettez mettent", "mettr", "mis"), "battre": o("bats bats bat battons battez battent", "battr", "battu"),
            "dire": o("dis dis dit disons dites disent", "dir", "dit"), "lire": o("lis lis lit lisons lisez lisent", "lir", "lu"), "crire": o("cris cris crit crivons crivez crivent", "crir", "crit"),
            "boire": o("bois bois boit buvons buvez boivent", "boir", "bu"), "croire": o("crois crois croit croyons croyez croient", "croir", "cru"),
            "naître": o("nais nais naît naissons naissez naissent", "naîtr", "né"), "aître": o("ais ais aît aissons aissez aissent", "aîtr", "u"),
            "vivre": o("vis vis vit vivons vivez vivent", "vivr", "vécu"), "suivre": o("suis suis suit suivons suivez suivent", "suivr", "suivi"),
            "mourir": o("meurs meurs meurt mourons mourez meurent", "mourr", "mort"), "courir": o("cours cours court courons courez courent", "courr", "couru"),
            "partir": o("pars pars part partons partez partent", "partir", "parti"), "sortir": o("sors sors sort sortons sortez sortent", "sortir", "sorti"),
            "dormir": o("dors dors dort dormons dormez dorment", "dormir", "dormi"), "servir": o("sers sers sert servons servez servent", "servir", "servi"),
            "sentir": o("sens sens sent sentons sentez sentent", "sentir", "senti"), "mentir": o("mens mens ment mentons mentez mentent", "mentir", "menti"),
            "vrir": o("vre vres vre vrons vrez vrent", "vrir", "vert"), "ffrir": o("ffre ffres ffre ffrons ffrez ffrent", "ffrir", "ffert"),
            "cueillir": o("cueille cueilles cueille cueillons cueillez cueillent", "cueiller", "cueilli"),
            "duire": o("duis duis duit duisons duisez duisent", "duir", "duit"), "truire": o("truis truis truit truisons truisez truisent", "truir", "truit"),
            "aindre": o("ains ains aint aignons aignez aignent", "aindr", "aint"), "eindre": o("eins eins eint eignons eignez eignent", "eindr", "eint"),
            "oindre": o("oins oins oint oignons oignez oignent", "oindr", "oint"),
            "résoudre": o("résous résous résout résolvons résolvez résolvent", "résoudr", "résolu"), "valoir": o("vaux vaux vaut valons valez valent", "vaudr", "valu", "vaill", "val"),
            "rire": o("ris ris rit rions riez rient", "rir", "ri"), "plaire": o("plais plais plaît plaisons plaisez plaisent", "plair", "plu"),
            "taire": o("tais tais tait taisons taisez taisent", "tair", "tu"),
            "rompre": o("romps romps rompt rompons rompez rompent", "rompr", "rompu"), "conclure": o("conclus conclus conclut concluons concluez concluent", "conclur", "conclu"),
            "suffire": o("suffis suffis suffit suffisons suffisez suffisent", "suffir", "suffi"), "vaincre": o("vaincs vaincs vainc vainquons vainquez vainquent", "vaincr", "vaincu"),
            "endre": o("ends ends end endons endez endent", "endr", "endu"), "ondre": o("onds onds ond ondons ondez ondent", "ondr", "ondu"),
            "erdre": o("erds erds erd erdons erdez erdent", "erdr", "erdu"), "ordre": o("ords ords ord ordons ordez ordent", "ordr", "ordu")
        ]
    }()
    private static let withBe: Set<String> = [
        "aller", "venir", "devenir", "revenir", "parvenir", "intervenir", "survenir", "partir", "repartir", "sortir", "mourir", "naître", "arriver", "entrer", "rentrer", "rester", "tomber",
        "retourner", "monter", "descendre"
    ]
    private static let who = ["je", "tu", "il", "nous", "vous", "ils"]

    static func table(_ raw: String) -> Table? {
        let v = raw.trimmingCharacters(in: .whitespaces)
        guard v.count > 3, !v.contains(" "), v.hasSuffix("er") || v.hasSuffix("ir") || v.hasSuffix("re") || v.hasSuffix("oir") else { return nil }
        let now: [String], fut: String, done: String
        var sub: (String, String)?
        if let k = odd.keys.filter({ v == $0 || v.hasSuffix($0) && !["avoir", "être", "aller", "naître"].contains($0) }).max(by: { $0.count < $1.count }), let o = odd[k] {
            let p = String(v.dropLast(k.count))
            var forms = o.now
            // prédire, interdire… : vous prédisez ; seuls dire et redire font « dites ».
            if k == "dire", !["", "re"].contains(p) { forms[4] = "disez" }
            now = forms.map { p + $0 }; fut = p + (k == "voir" && ["pré", "pour"].contains(p) ? "voir" : o.later)
            done = k == "aître" ? (v.hasSuffix("connaître") || v.hasSuffix("paraître") ? p + "u" : p + "u") : p + o.done
            sub = o.sub.map { (p + $0.0, p + $0.1) }
        } else if v.hasSuffix("er") {
            let r = String(v.dropLast(2)), c = Array(r)
            var strong = r, soft = r
            let n = c.count, vowelBefore = n >= 2 ? c[n - 2] : " "
            if r.hasSuffix("c") { soft = r.dropLast() + "ç" } else if r.hasSuffix("g") { soft = r + "e" }
            if v.hasSuffix("oyer") || v.hasSuffix("uyer") || v.hasSuffix("ayer") { strong = r.dropLast() + "i" }
            else if n >= 2, vowelBefore == "e", !"aeiou".contains(c[n - 1]) {
                // appeler, jeter doublent ; les autres prennent un accent grave.
                if ["appel", "rappel", "épel", "jet", "rejet", "projet", "renouvel", "ficel", "feuillet", "étincel"].contains(r) { strong = r + String(c[n - 1]) } else { strong = String(c[..<(n - 2)]) + "è" + String(c[n - 1]) }
            } else if let i = c.lastIndex(of: "é"), i < n - 1, c[(i + 1)...].allSatisfy({ !"aeiouyé".contains($0) || $0 == "u" && i + 2 < n }) { strong = String(c[..<i]) + "è" + String(c[(i + 1)...]) }
            now = [strong + "e", strong + "es", strong + "e", soft + "ons", r + "ez", strong + "ent"]
            fut = r.contains("é") && strong.contains("è") && !strong.hasSuffix("i") && vowelBefore != "e" ? r + "er" : v == "envoyer" || v == "renvoyer" ? v.dropLast(4) + "err" : strong + "er"
            done = r + "é"
        } else if v.hasSuffix("ir"), !v.hasSuffix("oir") {
            let r = String(v.dropLast(2))
            now = ["is", "is", "it", "issons", "issez", "issent"].map { r + $0 }; fut = v; done = r + "i"
        } else { return nil }

        let base = v == "être" ? "ét" : String(now[3].dropLast(3)), hard = v.hasSuffix("cer") || v.hasSuffix("ger") ? String(v.dropLast(2)) : base
        let past = zip(["ais", "ais", "ait", "ions", "iez", "aient"], [base, base, base, hard, hard, base]).map { $1 + $0 }
        let future = ["ai", "as", "a", "ons", "ez", "ont"].map { fut + $0 }, cond = ["ais", "ais", "ait", "ions", "iez", "aient"].map { fut + $0 }
        let subj: [String] = v == "être" ? ["sois", "sois", "soit", "soyons", "soyez", "soient"] : v == "avoir" ? ["aie", "aies", "ait", "ayons", "ayez", "aient"] : {
            let a = sub?.0 ?? String(now[5].dropLast(v.hasSuffix("er") || now[5].hasSuffix("ent") ? 3 : 2)), b = sub?.1 ?? hard
            return [a + "e", a + "es", a + "e", b + "ions", b + "iez", a + "ent"]
        }()
        let be = withBe.contains(v), aux = be ? ["suis", "es", "est", "sommes", "êtes", "sont"] : ["ai", "as", "a", "avons", "avez", "ont"]
        return Table(verb: v, tenses: [("Présent", now), ("Imparfait", past), ("Futur", future), ("Conditionnel", cond), ("Subjonctif", subj), ("Passé composé", aux.enumerated().map { $1 + " " + done + (be && $0 > 2 ? "s" : "") })])
    }
    private static func line(_ i: Int, _ f: String) -> String { let v = "aeiouyhéèêâîôûà".contains(f.first ?? " "); return (i == 0 && v ? "j'" : who[i] + " ") + f }
    static func short(_ t: Table) -> String { t.tenses[0].1.enumerated().map(line).joined(separator: ", ") }
    static func text(_ t: Table) -> String {
        t.tenses.map { n, f in n.uppercased() + "\n" + f.enumerated().map { (n == "Subjonctif" ? ($0 == 2 || $0 == 5 ? "qu'" : "que ") : "") + line($0, $1) }.joined(separator: "\n") }.joined(
            separator: "\n\n") + "\n\nRègles appliquées par Bulle : à vérifier pour un verbe rare."
    }
}

// MARK: - Actions sur un résultat, aperçu

enum EntryActions {
    static func popUp(_ e: Entry) {
        let m = LauncherModel.shared, pop = Pop()
        let files = (m.marked.isEmpty ? [e] : m.visible.filter { m.marked.contains($0.id) }).filter { $0.kind == .file || $0.kind == .app }.map { URL(fileURLWithPath: $0.id) }
        if !files.isEmpty { FileActions.fill(pop, files) { m.marked = []; m.search() } }
        else {
            pop.add("Lancer", symbol: "return") { m.open(e) }
            let t = e.value.nilIfEmpty ?? e.clip?.text ?? e.name
            pop.add("Copier", symbol: "doc.on.doc") { Clipboard.shared.copy(t) }
            if let c = e.clip { ClipActions.fill(pop, c) }
        }
        pop.add("Enchaîner…", symbol: "arrow.triangle.branch") {
            if files.isEmpty { m.query = (e.value.nilIfEmpty ?? e.clip?.text ?? e.name).replacingOccurrences(of: "\n", with: " ") + " > " } else { Chain.held = files; m.query = "choix > " }
        }
        pop.line()
        if e.kind == .app { pop.add("Garder dans le dock", symbol: "dock.rectangle") { DockModel.shared.setPinned(e.id, true) } }
        if e.kind == .app || e.kind == .file {
            pop.add("Donner un synonyme…", symbol: "character.textbox") {
                if let k = Ask.text("Mot pour « \(e.name) »", "Taper ce mot dans la recherche le trouvera.", ""), !k.isEmpty {
                    setOpt("search.aliases", optS("search.aliases") + "\n\(k) = \(e.kind == .app ? e.name : e.id)")
                }
            }
        }
        pop.add("Oublier ce choix dans le classement", symbol: "arrow.counterclockwise") { Habits.forget(e.id); m.search() }
        pop.popUp()
    }
}

struct EntryPreview: View {
    let entry: Entry?
    @StateObject private var image = Box<NSImage?>(nil)
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let e = entry {
                if let i = image.v ?? picture(e) { Image(nsImage: i).resizable().scaledToFit().frame(maxWidth: .infinity, maxHeight: 260).clipShape(.rect(cornerRadius: 10)) }
                Text(e.name).font(.bulle(size: 14, weight: .semibold)).lineLimit(3)
                ScrollView { Text(text(e)).font(.bulle(size: 12)).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading) }
            }
            Spacer(minLength: 0)
        }
        .padding(14).frame(width: 290).frame(maxHeight: .infinity).tile(20)
        .task(id: entry?.id) {
            image.v = nil
            guard let e = entry, e.kind == .file || e.kind == .app else { return }
            let r = QLThumbnailGenerator.Request(fileAt: URL(fileURLWithPath: e.id), size: CGSize(width: 260, height: 260), scale: 2, representationTypes: .thumbnail)
            if let t = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: r), !Task.isCancelled { image.v = t.nsImage }
        }
    }
    private func picture(_ e: Entry) -> NSImage? { if case .image(let d)? = e.clip?.content { NSImage(data: d) } else { e.icon } }
    private func text(_ e: Entry) -> String {
        if let t = e.clip?.text { return String(t.prefix(4000)) }
        if e.kind == .file || e.kind == .app {
            let u = URL(fileURLWithPath: e.id), v = try? u.resourceValues(forKeys: [.contentModificationDateKey, .localizedTypeDescriptionKey])
            return [
                v?.localizedTypeDescription, u.hasDirectoryPath ? nil : Fmt.bytes(FileOps.size(u)), v?.contentModificationDate.map { "Modifié " + $0.formatted(.relative(presentation: .named)) },
                e.id.replacingOccurrences(of: NSHomeDirectory(), with: "~")
            ].compactMap { $0 }.joined(separator: "\n")
        }
        return e.value.nilIfEmpty ?? e.detail ?? ""
    }
}

enum LauncherFrame {
    static var size: CGSize {
        let s = [CGSize(width: 540, height: 580), CGSize(width: 660, height: 680), CGSize(width: 800, height: 780)][safe: optI("search.size")] ?? CGSize(width: 540, height: 580)
        return CGSize(width: s.width + (opt("search.preview") ? 302 : 0), height: s.height)
    }
    static var origin: NSPoint? {
        get {
            guard opt("search.move"), let s = UserDefaults.standard.string(forKey: "rechercheOrigine") else { return nil }; let p = NSPointFromString(s)
            return NSScreen.screens.contains { $0.visibleFrame.insetBy(dx: -200, dy: -200).contains(p) } ? p : nil
        }
        set { newValue.map { UserDefaults.standard.set(NSStringFromPoint($0), forKey: "rechercheOrigine") } }
    }
}

var searchCommands: [Command] {
    [cmd("Vider l'historique des recherches", "clock.badge.xmark", "effacer oublier") { SearchHistory.shared.clear(); Toast.show("checkmark", "Recherches et habitudes oubliées", seconds: 2) },
     cmd("Dicter dans la recherche", "mic", "voix parler") { Deed.run("launcher"); DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { NSApp.sendAction(Selector(("startDictation:")), to: nil, from: nil) } }]
}
