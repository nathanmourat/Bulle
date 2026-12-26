import AppKit
import SQLite3
import SwiftUI
import UniformTypeIdentifiers
import Vision

// Recherche : actions enchaînées, images retrouvées par ce qu'on y voit, historique des navigateurs.

var findCommands: [Command] {[
    cmd("Images par contenu", "photo.on.rectangle.angled", "chercher photo chien plage recu texte vision") { SeenView.show() },
    cmd("Enchaîner des actions", "arrow.triangle.branch", "pipeline suite recherche resultat") { ToolText.show("Enchaîner des actions", Chain.help) },
]}

// MARK: - Actions enchaînées

/// « 12*3 > copier », « copie > traduire anglais > coller », « /chemin/photo.heic > convertir png > étagère ».
enum Chain {
    enum Value: Equatable {
        case text(String), files([URL])
        var text: String { switch self { case .text(let t): t; case .files(let l): l.map(\.path).joined(separator: "\n") } }
        var short: String { switch self { case .text(let t): String(t.replacingOccurrences(of: "\n", with: " ").prefix(60)) + (t.count > 60 ? "…" : ""); case .files(let l): l.count == 1 ? l[0].lastPathComponent : "\(l.count) fichiers" } }
    }
    struct Verb {
        let names: [String], symbol: String, say: String
        var files = false, ends = false, arg = false
        /// Immédiat et sans effet : le résultat se voit pendant la frappe.
        var fast: ((String, String) -> String?)?
        var run: (@MainActor (Value, String) async -> Value?)?
    }
    typealias Step = (verb: Verb, arg: String)
    static let help =
        "Dans la recherche, écris « > » entre deux étapes. Le résultat de l'une devient l'entrée de la suivante.\n\n12,5*3 > copier\ncopie > traduire anglais > coller\ncopie > trier > uniques\nbonjour > majuscules > qr\n/chemin/photo.heic > convertir png > étagère\n\nLe premier mot peut être un calcul, un texte, un chemin de fichier, « copie » pour ta dernière copie, ou « choix » pour les fichiers choisis avec « Enchaîner… » dans le menu d'un résultat (⌘K).\n\nÉtapes : "
        + verbs.map { $0.names[0] }.joined(separator: ", ")
    static var held: [URL] = []

    private static func quick(_ n: [String], _ s: String, _ say: String, arg: Bool = false, _ f: @escaping (String, String) -> String?) -> Verb { Verb(names: n, symbol: s, say: say, arg: arg, fast: f) }
    private static func slow(_ n: [String], _ s: String, _ say: String, files: Bool = false, ends: Bool = false, arg: Bool = false, _ f: @escaping @MainActor (Value, String) async -> Value?) -> Verb {
        Verb(names: n, symbol: s, say: say, files: files, ends: ends, arg: arg, run: f)
    }
    private static func lines(_ t: String) -> [String] { t.components(separatedBy: "\n") }
    private static func ai(_ f: @escaping (String) async throws -> String) -> @MainActor (Value, String) async -> Value? {
        { v, _ in
            guard Brain.ready else { Toast.show("sparkles", Brain.missing, seconds: 6); return nil }
            do { return .text(try await f(v.text)) } catch { Toast.show("sparkles", Brain.say(error), seconds: 6); return nil }
        }
    }
    static let verbs: [Verb] = [
        slow(["copier"], "doc.on.doc", "Copier", ends: true) { v, _ in
            switch v {
            case .text(let t): Clipboard.shared.copy(t)
            case .files(let l): Clipboard.shared.copy(.files(l))
            }; Toast.show("doc.on.doc", "Copié", seconds: 2); return v
        },
        slow(["coller"], "doc.on.clipboard", "Coller dans l'app", ends: true) { v, _ in Clipboard.shared.paste(v.content); return v },
        quick(["majuscules"], "textformat.size.larger", "En majuscules") { t, _ in t.uppercased() },
        quick(["minuscules"], "textformat.size.smaller", "En minuscules") { t, _ in t.lowercased() },
        quick(["titre"], "textformat", "Casse de titre") { t, _ in TextTools.title(t) },
        quick(["compter"], "number", "Compter les mots") { t, _ in TextTools.count(t) },
        quick(["recoller"], "text.alignleft", "Recoller les lignes coupées") { t, _ in TextTools.unwrap(t) },
        quick(["trier"], "arrow.up.arrow.down", "Trier les lignes") { t, _ in lines(t).sorted { $0.localizedStandardCompare($1) == .orderedAscending }.joined(separator: "\n") },
        quick(["uniques"], "line.3.horizontal.decrease", "Retirer les lignes en double") { t, _ in var s = Set<String>(); return lines(t).filter { s.insert($0).inserted }.joined(separator: "\n") },
        quick(["nettoyer"], "eye.slash", "Retirer le suivi d'une adresse") { t, _ in TextTools.untrack(t) },
        quick(["calculer"], "equal", "Calculer") { t, _ in Calc.answer(t)?.copy },
        quick(["fois"], "multiply", "Multiplier", arg: true) { t, a in guard let x = Double(fr: t), let y = Double(fr: a) else { return nil }; return Fmt.n(x * y, 6) },
        quick(["remplacer"], "arrow.left.arrow.right", "Remplacer « a par b »", arg: true) { t, a in let p = a.components(separatedBy: " par "); return p.count == 2 && !p[0].isEmpty ? t.replacingOccurrences(of: p[0], with: p[1]) : nil },
        slow(["traduire", "traduis", "trad"], "character.bubble", "Traduire") { v, a in
            let to = ["anglais": "en", "francais": "fr", "espagnol": "es", "allemand": "de", "italien": "it", "portugais": "pt"][LauncherModel.fold(a)]
            guard let r = await Translate.run(v.text, to: to) else { Toast.show("character.bubble", "Langue absente : télécharge-la dans Réglages Système > Langue et région > Langues de traduction", seconds: 7); return nil }
            return .text(r)
        },
        slow(["corriger", "corrige"], "checkmark.seal", "Corriger l'orthographe", ai(Assistant.correct)),
        slow(["resumer", "résumer"], "text.append", "Résumer", ai { try await Assistant.long($0, "Résume ce texte en français, en quelques phrases claires, sans rien ajouter.") }),
        slow(["chercher"], "magnifyingglass", "Chercher sur le web, ou sur un site : chercher w", ends: true) { v, a in
            SearchMore.site(LauncherModel.sites.first { $0.key == a.lowercased() }?.url ?? "https://www.google.com/search?q=", String(v.text.prefix(500))); return v
        },
        slow(["qr"], "qrcode", "Montrer en code QR", ends: true) { v, _ in QR.show(v.text); return v },
        slow(["epingler", "épingler"], "pin", "Ranger dans mes textes", ends: true) { v, _ in Snippets.add(v.text); return v },
        slow(["chemin"], "point.topleft.down.to.point.bottomright.curvepath", "Prendre le chemin", files: true) { v, _ in .text(v.text) },
        slow(["texte"], "doc.text", "Lire le texte du document", files: true) { v, _ in
            guard case .files(let l) = v else { return nil }
            let t = await Task.detached { l.filter(Paper.reads).flatMap { Paper.pages($0) }.map(\.text).joined(separator: "\n\n") }.value
            return t.isEmpty ? nil : .text(t)
        },
        slow(["convertir"], "arrow.triangle.2.circlepath", "Convertir une image : convertir png", files: true, arg: true) { v, a in
            guard case .files(let l) = v, let k = ["png": "png", "jpg": "jpeg", "jpeg": "jpeg", "heic": "heic", "pdf": "pdf"][a.lowercased()] else { return nil }
            let r = await Task.detached { l.compactMap { FileOps.convert($0, k) } }.value
            return r.isEmpty ? nil : .files(r)
        },
        slow(["compresser", "zip"], "archivebox", "Compresser", files: true) { v, _ in
            guard case .files(let l) = v else { return nil }; return await withCheckedContinuation { c in FileOps.zip(l) { u in c.resume(returning: u.map { .files([$0]) }) } }
        },
        slow(["etagere", "étagère"], "tray.and.arrow.down", "Garder sur l'étagère", files: true, ends: true) { v, _ in if case .files(let l) = v { IslandModel.shared.add(l) }; return v },
        slow(["ouvrir"], "arrow.up.forward.app", "Ouvrir", files: true, ends: true) { v, _ in if case .files(let l) = v { l.forEach { NSWorkspace.shared.open($0) } }; return v },
        slow(["montrer"], "folder", "Montrer dans le Finder", files: true, ends: true) { v, _ in if case .files(let l) = v { NSWorkspace.shared.activateFileViewerSelecting(l) }; return v },
    ]
    /// « copier » vaut aussi pour des fichiers ; le reste dépend de ce qu'on tient.
    private static func fits(_ x: Verb, _ files: Bool) -> Bool { x.files == files || x.names[0] == "copier" }

    static func step(_ s: String) -> Step? {
        let t = s.trimmingCharacters(in: .whitespaces), p = t.split(separator: " ", maxSplits: 1).map(String.init)
        guard let head = p.first.map(LauncherModel.fold), let v = verbs.first(where: { $0.names.contains { LauncherModel.fold($0) == head } }) else { return nil }
        let a = p.count > 1 ? p[1] : ""
        return v.arg && a.isEmpty ? nil : (v, a)
    }
    static func source(_ s: String) -> Value? {
        let q = LauncherModel.fold(s), path = (s as NSString).expandingTildeInPath
        if q == "choix" { return held.isEmpty ? nil : .files(held) }
        if q == "copie" { guard !Safe.sharing, let c = Clipboard.shared.items.first else { return nil }; return switch c.content { case .text(let t): .text(t); case .files(let l): .files(l); case .image: nil } }
        if path.hasPrefix("/"), FileManager.default.fileExists(atPath: path) { return .files([URL(fileURLWithPath: path)]) }
        return .text(Calc.answer(s)?.copy.nilIfEmpty ?? s)
    }
    /// Étapes complètes, puis le début de la dernière si elle n'est pas finie.
    static func parse(_ raw: String) -> (from: Value, steps: [Step], rest: String?)? {
        guard !raw.hasPrefix(">") else { return nil }
        var p = raw.components(separatedBy: " > ").map { $0.trimmingCharacters(in: .whitespaces) }
        if let l = p.last, l.hasSuffix(" >") { p[p.count - 1] = String(l.dropLast(2)).trimmingCharacters(in: .whitespaces); p.append("") }
        guard p.count > 1, !p[0].isEmpty, let v = source(p[0]) else { return nil }
        var steps: [Step] = []
        for (i, s) in p.dropFirst().enumerated() {
            if let x = step(s) { steps.append(x) } else if i == p.count - 2 { return (v, steps, s) } else { return nil }
        }
        return (v, steps, nil)
    }
    /// Résultat des étapes immédiates, ou nil dès qu'une étape demande du temps ou agit.
    static func preview(_ v: Value, _ steps: [Step]) -> Value? {
        var v = v
        for s in steps { guard let f = s.verb.fast, case .text(let t) = v, let r = f(t, s.arg) else { return nil }; v = .text(r) }
        return v
    }
    static func entries(_ raw: String) -> [Entry] {
        guard raw.contains(" >"), let c = parse(raw) else { return [] }
        let said = c.steps.map { $0.verb.names[0] + ($0.arg.isEmpty ? "" : " " + $0.arg) }
        if let rest = c.rest {
            let q = LauncherModel.fold(rest), now = preview(c.from, c.steps), files: Bool = if case .files? = now ?? (c.steps.isEmpty ? c.from : nil) { true } else { false }
            let l = verbs.filter { !$0.arg && fits($0, files) && (q.isEmpty || $0.names.contains { LauncherModel.fold($0).hasPrefix(q) }) }
            guard !l.isEmpty, q.isEmpty || q.count > 1 else { return [] }
            return l.prefix(8).map { x in
                SearchMore.entry("suite:" + x.names[0], x.say, x.symbol, "\((now ?? c.from).short) > \((said + [x.names[0]]).joined(separator: " > "))") {
                    Task { @MainActor in await run(c.from, c.steps + [(x, "")]) }
                }
            }
        }
        let done = preview(c.from, c.steps), sign = c.steps.last?.verb.symbol ?? "arrow.triangle.branch"
        return [
            SearchMore.entry(
                "suite", done?.short ?? "\(c.from.short) > \(said.joined(separator: " > "))", sign,
                done == nil ? "Entrée pour lancer la suite" : "\(said.joined(separator: ", puis ")) · Entrée pour copier, ou continue avec « > »", value: done?.text ?? ""
            ) { Task { @MainActor in await run(c.from, c.steps) } }
        ]
    }
    @MainActor static func run(_ from: Value, _ steps: [Step]) async {
        var v = from
        for s in steps {
            let next: Value? = if let f = s.verb.fast { f(v.text, s.arg).map { .text($0) } } else { await s.verb.run?(v, s.arg) }
            guard let next else { Toast.show("xmark.octagon", "La suite s'est arrêtée à « \(s.verb.names[0]) »", seconds: 5); return }
            v = next
        }
        guard steps.last?.verb.ends != true else { return }
        Clipboard.shared.copy(v.content)
        if case .text(let t) = v, t.count > 80 { ToolText.show("Résultat", t) }
        Toast.show("doc.on.doc", "Résultat copié", seconds: 2)
    }
}
extension Chain.Value { var content: Clip.Content { switch self { case .text(let t): .text(t); case .files(let l): .files(l) } } }

// MARK: - Images par contenu

struct SeenImage: Codable, Equatable { var path = "", date = 0.0, what: [String] = [], words = "" }

/// Ce que macOS reconnaît dans tes images, calculé et gardé sur ce Mac.
final class Seen: ObservableObject {
    static let shared = Seen()
    @Published private(set) var count = 0
    @Published private(set) var left: Int?
    private var all: [String: SeenImage] = [:], loaded = false, busy = false, goal = 0
    private static let file = Store.folder.appending(path: "images-vues.json")
    private static let work = DispatchQueue(label: "bulle.images", qos: .utility)

    private func load() { guard !loaded else { return }; loaded = true; all = Dictionary(Loose.list(try? Data(contentsOf: Self.file), like: SeenImage()).map { ($0.path, $0) }) { $1 }; count = all.count }
    static var roots: [URL] { optL("see.folders").map { URL(fileURLWithPath: ($0 as NSString).expandingTildeInPath) }.filter { $0.path != "/" } }

    /// Un petit lot à la fois, sur secteur, pour ne jamais gêner.
    static func minute() { if opt("see.on"), Power.shared.plugged, !Pulse.shared.paused, Calendar.current.component(.minute, from: Date()) % 5 == 0 { shared.scan(80) } }
    func scan(_ limit: Int) {
        load(); goal = max(goal, limit); guard !busy, opt("see.on") else { return }
        busy = true; let limit = min(goal, 40), known = all, roots = Self.roots
        Self.work.async {
            let files = roots.flatMap(Self.images), here = Set(files.map(\.0.path)), new = files.filter { known[$0.0.path]?.date != $0.1 }
            // Un dossier illisible ou un disque débranché n'efface pas ce qui était connu.
            let gone = known.keys.filter { k in !here.contains(k) && !FileManager.default.fileExists(atPath: k) && FileManager.default.fileExists(atPath: (k as NSString).deletingLastPathComponent) }
            var out: [SeenImage] = []
            for (i, f) in new.prefix(limit).enumerated() {
                autoreleasepool { let (w, t) = Self.look(f.0); out.append(SeenImage(path: f.0.path, date: f.1, what: w, words: t)) }
                if i % 10 == 0 { let n = new.count - i; DispatchQueue.main.async { self.left = n } }
            }
            DispatchQueue.main.async {
                for x in out { self.all[x.path] = x }; gone.forEach { self.all[$0] = nil }
                self.busy = false; self.goal = new.count > out.count ? max(0, self.goal - limit) : 0; self.count = self.all.count; self.left = new.count > out.count ? new.count - out.count : nil
                guard !out.isEmpty || !gone.isEmpty else { return }
                let l = Array(self.all.values); Self.work.async { try? JSONEncoder().encode(l).write(to: Self.file, options: .atomic) }
                if self.goal > 0 { self.scan(0) }
            }
        }
    }
    static func images(_ root: URL) -> [(URL, Double)] {
        guard let e = FileManager.default.enumerator(at: root, includingPropertiesForKeys: [.contentModificationDateKey, .contentTypeKey], options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { return [] }
        var out: [(URL, Double)] = []
        for case let u as URL in e {
            guard let v = try? u.resourceValues(forKeys: [.contentModificationDateKey, .contentTypeKey]), v.contentType?.conforms(to: .image) == true, let d = v.contentModificationDate else { continue }
            out.append((u, d.timeIntervalSince1970)); if out.count >= 30_000 { break }
        }
        return out
    }
    static func look(_ u: URL) -> ([String], String) {
        guard let s = CGImageSourceCreateWithURL(u as CFURL, nil),
            let i = CGImageSourceCreateThumbnailAtIndex(
                s, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: 1280, kCGImageSourceCreateThumbnailWithTransform: true] as CFDictionary)
        else { return ([], "") }
        let see = VNClassifyImageRequest(), read = VNRecognizeTextRequest()
        read.recognitionLevel = .fast; read.recognitionLanguages = ["fr-FR", "en-US"]
        try? VNImageRequestHandler(cgImage: i).perform([see, read])
        let what = (see.results ?? []).filter { $0.hasMinimumRecall(0.01, forPrecision: 0.8) }.sorted { $0.confidence > $1.confidence }.prefix(12).map(\.identifier)
        return (Array(what), String((read.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator: " ").prefix(600)))
    }
    func forget() { all = [:]; count = 0; left = nil; try? FileManager.default.removeItem(at: Self.file) }

    /// Mots français → mots que macOS emploie pour décrire une image.
    static let french: [String: String] = [
        "chien": "dog canine", "chiot": "dog puppy", "chat": "cat feline", "chaton": "cat kitten", "cheval": "horse", "oiseau": "bird", "poisson": "fish", "papillon": "butterfly", "insecte": "insect",
        "animal": "animal mammal", "vache": "cow", "mouton": "sheep", "lapin": "rabbit", "tortue": "turtle tortoise", "araignee": "spider", "abeille": "bee",
        "plage": "beach shore", "mer": "ocean sea water", "ocean": "ocean", "eau": "water", "montagne": "mountain hill", "volcan": "volcano mountain", "foret": "forest tree", "arbre": "tree",
        "fleur": "flower blossom", "plante": "plant", "herbe": "grass", "ciel": "sky", "nuage": "cloud cloudy", "soleil": "sun", "coucher": "sunset", "lune": "moon", "neige": "snow", "pluie": "rain",
        "riviere": "river", "lac": "lake", "cascade": "waterfall", "desert": "desert", "nuit": "night", "feu": "fire", "jardin": "garden",
        "personne": "people person adult", "gens": "people crowd", "homme": "adult people", "femme": "adult people", "enfant": "child", "bebe": "baby", "foule": "crowd", "groupe": "people crowd",
        "mariage": "wedding", "fete": "celebration party", "concert": "concert", "danse": "dancing dance", "sport": "sport sports", "football": "soccer football", "foot": "soccer",
        "basket": "basketball", "tennis": "tennis", "velo": "bicycle cycling", "course": "running race", "natation": "swimming",
        "voiture": "car automobile vehicle", "moto": "motorcycle", "bus": "bus", "train": "train", "avion": "airplane aircraft", "bateau": "boat watercraft ship", "camion": "truck", "route": "road",
        "rue": "street", "ville": "city cityscape", "maison": "house", "immeuble": "building", "batiment": "building structure", "pont": "bridge", "chateau": "castle", "eglise": "church",
        "escalier": "stairs", "porte": "door", "fenetre": "window", "cuisine": "kitchen", "chambre": "bedroom", "bureau": "desk office",
        "nourriture": "food", "repas": "food meal", "gateau": "cake dessert", "dessert": "dessert", "pizza": "pizza", "pain": "bread", "fruit": "fruit", "pomme": "apple", "banane": "banana",
        "legume": "vegetable", "cafe": "coffee", "the": "tea", "boisson": "drink beverage", "verre": "glass drinking", "vin": "wine", "biere": "beer", "salade": "salad", "viande": "meat",
        "sushi": "sushi", "glace": "ice cream", "assiette": "plate",
        "document": "document", "papier": "document paper", "recu": "receipt document", "facture": "document receipt", "livre": "book", "carte": "map card", "tableau": "whiteboard chart painting",
        "graphique": "chart diagram", "schema": "diagram chart", "capture": "screenshot", "ecran": "screenshot screen monitor", "ordinateur": "computer laptop", "telephone": "phone",
        "clavier": "keyboard", "ecriture": "handwriting", "dessin": "drawing illustrations", "peinture": "painting", "affiche": "poster", "panneau": "sign", "code": "qr barcode", "logo": "logo",
        "vetement": "clothing", "chaussure": "shoes footwear", "chapeau": "hat", "lunettes": "eyeglasses sunglasses", "montre": "watch", "sac": "bag", "bijou": "jewelry", "jouet": "toy",
        "ballon": "ball balloon", "instrument": "musical_instrument", "guitare": "guitar", "piano": "piano", "lampe": "lamp", "chaise": "chair", "table": "table", "lit": "bed",
        "panneaux": "solar sign", "solaire": "solar"
    ]
    static func labels(_ q: String) -> [Set<String>]? {
        let l = q.split(separator: " ").map(String.init).filter { $0.count > 2 && !["une", "des", "les", "avec", "dans", "sur", "photo", "photos", "image", "images", "pour"].contains($0) }
        let m = l.compactMap { w in (french[w] ?? (w.hasSuffix("s") || w.hasSuffix("x") ? french[String(w.dropLast())] : nil)).map { Set($0.split(separator: " ").map(String.init)) } }
        return m.count == l.count && !l.isEmpty ? m : nil
    }
    private static func sees(_ x: SeenImage, _ want: Set<String>) -> Bool { x.what.contains { w in want.contains(w) || !want.isDisjoint(with: w.split(separator: "_").map(String.init)) } }
    /// Texte lu d'abord, puis ce qu'on y voit, du plus récent au plus ancien.
    static func match(_ l: [SeenImage], _ q: String, _ want: [Set<String>]?) -> [SeenImage] {
        let q = LauncherModel.fold(q)
        return l.compactMap { x -> (Int, SeenImage)? in
            if q.count > 2, LauncherModel.fold(x.words).contains(q) { return (0, x) }
            if let want, want.allSatisfy({ sees(x, $0) }) { return (1, x) }
            return nil
        }.sorted { ($0.0, -$0.1.date) < ($1.0, -$1.1.date) }.map(\.1)
    }
    @MainActor func find(_ q: String) async -> [SeenImage] {
        load(); let l = Array(all.values), f = LauncherModel.fold(q)
        var want = Self.labels(f)
        if want == nil, f.count > 2, let en = await Translate.run(f, to: "en") {
            want = en.lowercased().split(whereSeparator: { !$0.isLetter }).map(String.init).filter { $0.count > 2 && !["the", "and", "with"].contains($0) }.map { [$0] }.nilIfEmpty
        }
        return await Task.detached { Self.match(l, q, want).filter { FileManager.default.fileExists(atPath: $0.path) } }.value
    }
}
extension Array { var nilIfEmpty: [Element]? { isEmpty ? nil : self } }

struct SeenView: View {
    @ObservedObject private var seen = Seen.shared
    @StateObject private var q = Box("")
    @StateObject private var found = Box<[SeenImage]>([])
    static func show() { ToolWindow.show("Images par contenu", CGSize(width: 760, height: 580)) { SeenView() } }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                TextField("Chien, plage, facture, ou un mot écrit dans l'image", text: $q.v).textFieldStyle(.roundedBorder)
                if opt("see.on") { Button("Lire mes images maintenant") { seen.scan(2000) }.disabled(seen.left != nil) }
            }
            if !opt("see.on") {
                VStack(spacing: 12) {
                    Text("Bulle lit tes images sur ce Mac pour retrouver ce qu'on y voit et les mots écrits dedans. Rien n'est envoyé.").multilineTextAlignment(.center)
                    Text("Dossiers lus : \(Seen.roots.map(\.lastPathComponent).joined(separator: ", ")). Tu peux les changer dans les réglages de la recherche.").font(.caption).foregroundStyle(.secondary)
                    Button("Activer") { setOpt("see.on", true); q.objectWillChange.send(); seen.scan(2000) }.buttonStyle(.borderedProminent)
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                Text(seen.left.map { "\(seen.count) images lues, encore \($0)" } ?? "\(seen.count) images lues").font(.caption).foregroundStyle(.secondary)
                ScrollView { LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 12)], spacing: 12) { ForEach(found.v.prefix(200), id: \.path) { x in
                    Button { NSWorkspace.shared.open(URL(fileURLWithPath: x.path)) } label: {
                        VStack { PathThumb(path: x.path).frame(height: 110); Text((x.path as NSString).lastPathComponent).font(.caption).lineLimit(1).truncationMode(.middle) }.padding(8).tile(12)
                            }.buttonStyle(PressStyle()).contextMenu {
                                Button("Montrer dans le Finder") { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: x.path)]) }
                                Button("Copier le fichier") { Clipboard.shared.copy(.files([URL(fileURLWithPath: x.path)])) }
                            }
                } } }
                if found.v.isEmpty, q.v.count > 2 { Text("Aucune image trouvée pour « \(q.v) »").foregroundStyle(.secondary).frame(maxWidth: .infinity) }
            }
        }.task(id: q.v + "\(seen.count)") { try? await Task.sleep(for: .milliseconds(250)); if !Task.isCancelled { let r = q.v.count < 2 ? [] : await seen.find(q.v); if !Task.isCancelled { found.v = r } } }
    }
}
struct PathThumb: View {
    let path: String
    @StateObject private var image = Box<NSImage?>(nil)
    var body: some View {
        ZStack { if let i = image.v { Image(nsImage: i).resizable().scaledToFit().clipShape(.rect(cornerRadius: 8)) } else { Color.clear } }.frame(maxWidth: .infinity)
            .task(id: path) {
                let p = path
                image.v = await Task.detached {
                    CGImageSourceCreateWithURL(URL(fileURLWithPath: p) as CFURL, nil).flatMap {
                        CGImageSourceCreateThumbnailAtIndex(
                            $0, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: 300, kCGImageSourceCreateThumbnailWithTransform: true] as CFDictionary)
                    }.map { NSImage(cgImage: $0, size: .zero) }
                }.value
            }
    }
}

// MARK: - Historique des navigateurs

/// Lu à la demande, dans les fichiers des navigateurs, sans copie ni envoi. La navigation privée n'y figure pas.
enum Past {
    struct Visit: Equatable { let title: String, url: String, browser: String }
    enum Format: String {
        case chrome = "SELECT url, title FROM urls WHERE hidden = 0 AND %@ ORDER BY last_visit_time DESC LIMIT ?", safari =
            "SELECT url, title FROM (SELECT i.url AS url, v.title AS title, v.visit_time AS t FROM history_items i JOIN history_visits v ON v.history_item = i.id) WHERE title <> '' AND %@ GROUP BY url ORDER BY max(t) DESC LIMIT ?",
            firefox = "SELECT url, title FROM moz_places WHERE hidden = 0 AND %@ ORDER BY last_visit_date DESC LIMIT ?"
    }
    static func files() -> [(String, URL, Format)] {
        let h = FileManager.default.homeDirectoryForCurrentUser, s = h.appending(path: "Library/Application Support")
        func dirs(_ u: URL) -> [URL] { (try? FileManager.default.contentsOfDirectory(at: u, includingPropertiesForKeys: nil)) ?? [] }
        var out: [(String, URL, Format)] = [("Safari", h.appending(path: "Library/Safari/History.db"), .safari)]
        for (n, p) in [("Chrome", "Google/Chrome"), ("Brave", "BraveSoftware/Brave-Browser"), ("Edge", "Microsoft Edge"), ("Vivaldi", "Vivaldi"), ("Arc", "Arc/User Data")] {
            out += dirs(s.appending(path: p)).filter { $0.lastPathComponent == "Default" || $0.lastPathComponent.hasPrefix("Profile ") }.map { (n, $0.appending(path: "History"), .chrome) }
        }
        out += dirs(s.appending(path: "Firefox/Profiles")).map { ("Firefox", $0.appending(path: "places.sqlite"), .firefox) }
        return out.filter { FileManager.default.isReadableFile(atPath: $0.1.path) }
    }
    /// Lecture seule et sans verrou : le navigateur ouvert n'est pas gêné.
    static func read(_ u: URL, _ f: Format, _ words: [String], _ limit: Int = 6) -> [(String, String)] {
        var db: OpaquePointer?, st: OpaquePointer?
        guard var c = URLComponents(url: u, resolvingAgainstBaseURL: false) else { return [] }; c.queryItems = [.init(name: "mode", value: "ro"), .init(name: "immutable", value: "1")]
        defer { sqlite3_finalize(st); sqlite3_close(db) }
        let each = words.map { _ in "(title LIKE ? ESCAPE '!' OR url LIKE ? ESCAPE '!')" }.joined(separator: " AND ")
        guard !words.isEmpty, let s = c.string, sqlite3_open_v2(s, &db, SQLITE_OPEN_READONLY | SQLITE_OPEN_URI, nil) == SQLITE_OK,
            sqlite3_prepare_v2(db, f.rawValue.replacingOccurrences(of: "%@", with: each), -1, &st, nil) == SQLITE_OK
        else { return [] }
        let keep = unsafeBitCast(-1, to: sqlite3_destructor_type.self); var n: Int32 = 1
        for w in words { let t = "%" + w.replacingOccurrences(of: "!", with: "!!").replacingOccurrences(of: "%", with: "!%").replacingOccurrences(of: "_", with: "!_") + "%"; for _ in 0..<2 { sqlite3_bind_text(st, n, t, -1, keep); n += 1 } }
        sqlite3_bind_int(st, n, Int32(limit))
        var out: [(String, String)] = []
        while sqlite3_step(st) == SQLITE_ROW { if let a = sqlite3_column_text(st, 0) { out.append((String(cString: a), sqlite3_column_text(st, 1).map { String(cString: $0) } ?? "")) } }
        return out
    }
    static func search(_ raw: String) -> [Visit] {
        let w = raw.split(separator: " ").prefix(5).map(String.init); var seen = Set<String>()
        return files().flatMap { b, u, f in read(u, f, w).filter { $0.0.hasPrefix("http") }.map { Visit(title: $0.1.nilIfEmpty ?? $0.0, url: $0.0, browser: b) } }.filter { seen.insert($0.url).inserted }
    }
}
