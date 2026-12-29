import AppKit
import SwiftUI

// Outils de code dans la recherche : ports, JSON et CSV, base 64, adresses web, dates techniques, empreintes, expressions régulières.
// Les fenêtres sont dans DevLab, RegexLab, DiskMap, BuildCleaner et Follow.

enum CodeHooks {
    static func start() {
        Deed.more["suivre"] = (
            { "suivre le programme numéro \($0)" },
            { s in
                guard let p = pid_t(s.trimmingCharacters(in: .whitespaces)) else {
                    Toast.show("questionmark.circle", "Il faut le numéro du programme : bulle suivre 1234"); return
                }
                Follow.shared.add(p)
            }
        )
    }
}

var codeCommands: [Command] {
    #if DEBUG
    let samples = TestsSamples.commands
    #else
    let samples: [Command] = []
    #endif
    return samples + [
        cmd("JSON et CSV", "curlybraces", "convertir mettre en forme valider tableau json csv code") {
            JSONLab.show(CodeBoard.text.flatMap { CodeSearch.looksJSON($0) ? $0 : nil })
        },
        cmd("Testeur d'expressions régulières", "text.magnifyingglass", "regex regexp motif groupe remplacer code") { RegexLab.show() },
        cmd("Empreinte d'un fichier", "checkmark.seal", "sha256 sha-256 somme de controle verifier telechargement") { HashLab.show() },
        cmd("Qui utilise ce fichier ou ce disque…", "externaldrive.badge.questionmark", "ejecter verrouille occupe lsof disque externe") { Holders.show() },
        cmd("Carte de l'espace disque", "square.split.2x2", "place stockage gros fichiers treemap rectangles") { DiskMap.show() },
        cmd("Nettoyer les dossiers de compilation", "trash.slash", "node_modules target build venv pycache place code projets") { CleanerModel.show() },
        cmd("Suivre un programme", "eye", "script long fini prevenir python cargo pid terminal") { FollowView.show() },
        cmd("Terminal dans le dossier du Finder", "terminal", "ouvrir ici shell code") { FinderPlace.folder { FileOps.terminal(URL(fileURLWithPath: $0)) } }
    ]
}

/// Ajouts au menu des fichiers.
func codeMenu(_ m: Pop, _ l: [URL]) {
    guard l.count == 1, let f = l.first else { return }
    m.sub("Outils de code et de disque") { s in
        if f.hasDirectoryPath {
            s.add("Carte de l'espace disque", symbol: "square.split.2x2") { DiskMap.show(f.path) }
        } else {
            s.add("Empreinte SHA-256", symbol: "checkmark.seal") { HashLab.show(f) }
            if ["json", "csv", "tsv", "geojson"].contains(f.pathExtension.lowercased()) {
                s.add("Convertir entre JSON et CSV", symbol: "curlybraces") {
                    JSONLab.show().open(f)
                }
            }
        }
        s.add("Qui l'utilise", symbol: "externaldrive.badge.questionmark") { Holders.show(f) }
    }
}

/// Dossier de la fenêtre du Finder qui est devant. Le dossier personnel si le Finder ne répond pas ou si l'accord manque.
enum FinderPlace {
    static func folder(_ then: @escaping (String) -> Void) {
        #if DEBUG
        if Unseen.on { then(NSTemporaryDirectory()); return }
        #endif
        var told = false
        func tell(_ s: String?) {
            guard !told else { return }
            told = true
            let p = s?.trimmingSuffix("/") ?? ""
            then(BuildCleaner.realFolder(p) ? p : NSHomeDirectory())
        }
        Run.script("tell application \"Finder\" to get POSIX path of (insertion location as alias)") { tell($0?.stringValue) }
        // La question de macOS peut rester sans réponse : on n'attend pas plus de deux secondes.
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { tell(nil) }
    }
}

// MARK: - Recherche

/// Appelé à chaque lettre : tout sort au premier mot si le texte n'est pas pour ces outils.
enum CodeSearch {
    private static let heads: Set<String> = ["port", "ts", "timestamp", "base64", "b64", "url", "json", "csv", "sha256", "sha", "regex", "regexp"]

    /// Mot de tête et reste, sans rien calculer d'autre.
    static func cut(_ raw: String) -> (head: String, rest: String)? {
        guard let c = raw.utf8.first, c != 58 else { return nil }
        let end = raw.firstIndex(of: " ") ?? raw.endIndex
        guard raw.utf8.distance(from: raw.startIndex, to: end) <= 9 else { return nil }
        let h = raw[..<end].lowercased()
        return heads.contains(h) ? (h, raw[end...].trimmingCharacters(in: .whitespaces)) : nil
    }
    static func looksJSON(_ s: String) -> Bool {
        let t = s.prefix(200).trimmingCharacters(in: .whitespacesAndNewlines)
        return t.hasPrefix("{") || t.hasPrefix("[")
    }

    static func entries(_ raw: String, _ q: String) -> [Entry] {
        if let n = CodePorts.wanted(raw) { return [CodePorts.waiting(n)] }
        guard let (head, rest) = cut(raw) else { return [] }
        return switch head {
        case "ts", "timestamp": stamps(rest)
        case "base64", "b64": rest.isEmpty ? [] : base64(rest)
        case "url": rest.isEmpty ? [] : web(rest)
        case "json", "csv": tables(head, rest)
        case "sha256", "sha": hashes(head, rest)
        case "regex", "regexp":
            [
                SearchMore.entry(
                    "regex", rest.isEmpty ? tr("Testeur d'expressions régulières") : trFormat("Essayer l'expression %@", rest), "text.magnifyingglass",
                    tr("Entrée pour ouvrir le testeur")
                ) { RegexLab.show(rest) }
            ]
        default: []
        }
    }
    /// Réponses qui demandent un moment. Vrai si le texte était pour ces outils : les autres recherches n'ont alors rien à chercher.
    static func later(_ raw: String, _ put: @escaping ([Entry]) -> Void) -> Bool {
        if let n = CodePorts.wanted(raw) { CodePorts.look(n) { put(CodePorts.answers(n, $0)) }; return true }
        guard let (head, rest) = cut(raw), !rest.isEmpty else { return false }
        // Le texte est pour ces outils : il ne part pas vers les suggestions du web, même si elles sont allumées (voir SearchMore.secret).
        guard head.hasPrefix("sha"), let f = file(rest), FileOps.size(f) <= 300_000_000 else { return true }
        DispatchQueue.global(qos: .userInitiated).async {
            let h = FileOps.hash(f)
            DispatchQueue.main.async { if let h { put([result("sha", h, "checkmark.seal", trFormat("SHA-256 de %@", f.lastPathComponent))]) } }
        }
        return true
    }

    private static func result(_ id: String, _ text: String, _ symbol: String, _ detail: String) -> Entry {
        SearchMore.entry(
            id, String(text.prefix(400)).replacingOccurrences(of: "\n", with: " "), symbol, detail + " · " + tr("Entrée pour copier"), value: text
        ) { CodeBoard.copy(text) }
    }

    private static func stamps(_ s: String) -> [Entry] {
        if s.isEmpty {
            return UnixStamp.parse("maintenant").map {
                [result("ts", "\(Int(near: $0.timeIntervalSince1970))", "clock", tr("Date technique de maintenant, en secondes"))]
            } ?? []
        }
        if let (d, unit) = UnixStamp.read(s) {
            return [
                result("ts", UnixStamp.local(d), "clock", trFormat("Heure de ce Mac, lue en %@", tr(unit.rawValue))),
                result("ts:utc", UnixStamp.utc(d), "globe", tr("Heure universelle"))
            ]
        }
        guard let d = UnixStamp.parse(s) else { return [] }
        // La date comprise s'affiche à côté : « 03/04/2026 » se lit autrement dans d'autres pays.
        let v = d.timeIntervalSince1970, said = UnixStamp.local(d)
        return [
            result("ts", "\(Int(near: v))", "clock", trFormat("En secondes, pour : %@", said)),
            result("ts:ms", "\(Int(near: v * 1000))", "clock", trFormat("En millisecondes, pour : %@", said))
        ]
    }
    private static func base64(_ s: String) -> [Entry] {
        let open = Coded.text(s).map { [result("b64:lu", $0, "lock.open", tr("Texte caché dans ce base 64"))] } ?? []
        return open + [result("b64", Coded.base64(s), "number.square", tr("En base 64"))]
    }
    private static func web(_ s: String) -> [Entry] {
        let open = Coded.unweb(s).map { [result("url:lu", $0, "link", tr("Adresse web décodée"))] } ?? []
        return open + [result("url", Coded.web(s), "link", tr("Codé pour une adresse web"))]
    }

    /// « json » seul travaille sur la dernière copie ; « json {…} » sur le texte tapé.
    private static func tables(_ head: String, _ rest: String) -> [Entry] {
        let typed = !rest.isEmpty
        guard typed || head == "json" || head == "csv", let t = typed ? rest : CodeBoard.text, !t.isEmpty else {
            return [SearchMore.entry("json", tr("JSON et CSV"), "curlybraces", tr("Copie d'abord un texte, ou ouvre la fenêtre")) { JSONLab.show() }]
        }
        if head == "csv" {
            return [SearchMore.entry("csv", tr("Convertir ce tableau en JSON"), "tablecells", tr("Entrée pour ouvrir")) { JSONLab.show(t, .json) }]
        }
        let csv = SearchMore.entry("json:csv", tr("Convertir ce JSON en CSV"), "tablecells", tr("Entrée pour ouvrir")) { JSONLab.show(t, .csv) }
        // Un long texte se lit dans la fenêtre, hors du fil principal.
        guard t.utf8.count <= 20_000 else {
            return [SearchMore.entry("json", tr("Mettre en forme le JSON copié"), "curlybraces", Fmt.bytes(Double(t.utf8.count))) { JSONLab.show(t) }, csv]
        }
        do {
            let v = try JSONValue.read(t)
            return [
                SearchMore.entry("json", tr("JSON valide"), "checkmark.seal", v.summary + " · " + tr("Entrée pour le mettre en forme")) { JSONLab.show(t) },
                csv
            ]
        } catch {
            let why = (error as? JSONError)?.said ?? ""
            // Pendant la frappe, ou si la copie n'a rien à voir, le JSON n'est pas encore fini : on ne crie pas à l'erreur.
            if typed {
                let start = looksJSON(t) ? t : nil, info = tr("Entrée pour ouvrir la fenêtre")
                return [SearchMore.entry("json", tr("JSON et CSV"), "curlybraces", info) { JSONLab.show(start) }]
            }
            return looksJSON(t)
                ? [SearchMore.entry("json", tr("Ce JSON a une erreur"), "exclamationmark.triangle", why) { JSONLab.show(t) }]
                : [SearchMore.entry("json", tr("JSON et CSV"), "curlybraces", tr("La dernière copie n'est pas du JSON")) { JSONLab.show() }]
        }
    }

    private static func file(_ s: String) -> URL? {
        let p = (s.trimmingCharacters(in: CharacterSet(charactersIn: "'\" ")).replacingOccurrences(of: "\\ ", with: " ") as NSString).expandingTildeInPath
        var folder: ObjCBool = false
        guard p.hasPrefix("/"), p.utf8.count < 1024, FileManager.default.fileExists(atPath: p, isDirectory: &folder), !folder.boolValue else { return nil }
        return URL(fileURLWithPath: p)
    }
    private static func hashes(_ head: String, _ rest: String) -> [Entry] {
        guard let f = file(rest) else {
            guard head == "sha256" || rest.isEmpty else { return [] }
            return [
                SearchMore.entry("sha", tr("Empreinte d'un fichier"), "checkmark.seal", tr("Écris le chemin du fichier, ou Entrée pour le choisir")) {
                    HashLab.show()
                }
            ]
        }
        return [
            SearchMore.entry("sha", trFormat("SHA-256 de %@", f.lastPathComponent), "checkmark.seal", tr("Entrée pour ouvrir le calcul")) { HashLab.show(f) }
        ]
    }
}

// MARK: - Branches Git

enum Branches {
    static func parse(_ s: String) -> [String] { s.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty } }
    /// Le nom après « refs/heads/ », et non le nom court : à côté d'une étiquette du même nom, Git l'écrirait « heads/v2 ».
    static func list(_ path: String) -> [String] {
        Repos.run(path, ["for-each-ref", "--format=%(refname:lstrip=2)", "--sort=-committerdate", "refs/heads"]).map(parse) ?? []
    }

    /// Nil si la branche est changée, sinon la raison. L'arbre doit être propre : rien de modifié, rien de nouveau, aucun conflit.
    static func change(_ path: String, to name: String) -> String? {
        let r = Repos.state(path), pending = r.changed + r.fresh + r.clash
        guard r.ok else { return tr("Git n'a pas pu lire ce dépôt.") }
        guard pending == 0 else {
            if let l = modules(path), l.moved.count + l.dirty.count + l.left.count == pending { return stuck(l) }
            return trFormat("Des fichiers ne sont pas enregistrés (%d). Fais un commit ou une mise de côté, puis recommence.", pending)
        }
        guard !name.hasPrefix("-"), list(path).contains(name) else { return tr("Cette branche n'existe pas sur ce Mac.") }
        // Sans « --no-overwrite-ignore », Git remplace sans rien dire un fichier ignoré, comme un .env. Les sous-modules, eux, ne bougent pas.
        // Aucun délai : arrêté au milieu, Git laisserait un mélange des deux branches.
        let safe = ["switch", "--quiet", "--no-guess", "--no-overwrite-ignore", "--no-recurse-submodules", name]
        let reply = Repos.call(path, safe, limit: nil), now = Repos.state(path)
        if reply.ok { return now.ok && now.branch != name ? tr("Git n'a pas changé de branche.") : nil }
        return refusal(reply.err, mixed: now.changed + now.fresh + now.clash)
    }

    /// Sous-modules que Git montre comme changés : `moved` à une autre version, `dirty` avec des fichiers pas enregistrés,
    /// `left` resté sur le disque alors que cette branche ne l'a pas. Un conseil ordinaire y ferait enregistrer la mauvaise version.
    private typealias Modules = (moved: [String], dirty: [String], left: [String])
    private static func modules(_ path: String) -> Modules? {
        guard let s = Repos.run(path, ["status", "--porcelain=v2"]) else { return nil }
        var l: Modules = ([], [], [])
        for line in s.split(separator: "\n") {
            // « 1 .M SC.U … chemin » : S pour sous-module, C autre version, M modifié, U nouveau. « . » : rien n'est encore choisi pour un commit.
            let w = line.split(separator: " ", maxSplits: 8).map(String.init)
            if w.count == 9, w[0] == "1", w[1].hasPrefix("."), w[2].hasPrefix("S") {
                if w[2].hasSuffix("..") { l.moved.append(w[8]) } else { l.dirty.append(w[8]) }
            } else if line.hasPrefix("? "), line.hasSuffix("/") {
                // Chez un sous-module, « .git » est un petit fichier qui mène à « .git/modules » du dépôt principal.
                let n = String(line.dropFirst(2).dropLast())
                if let s = try? String(contentsOfFile: path + "/" + n + "/.git", encoding: .utf8), s.contains("/modules/") { l.left.append(n) }
            }
        }
        return l
    }
    private static func few(_ l: [String]) -> String { l.prefix(3).joined(separator: ", ") + (l.count > 3 ? "…" : "") }
    private static func stuck(_ l: Modules) -> String {
        if !l.dirty.isEmpty {
            return trFormat(
                "Des fichiers ne sont pas enregistrés dans un sous-module : %@. Enregistre-les ou retire-les dans ce dossier, puis recommence.",
                few(l.dirty))
        }
        if !l.left.isEmpty { return left(l) }
        return trFormat(
            "Sous-modules à une autre version que celle de cette branche : %@. Dans le terminal, « git submodule update » les y remet. Si tu as changé leur version exprès, fais un commit.",
            few(l.moved))
    }
    private static func left(_ l: Modules) -> String {
        trFormat("Dossier resté d'un sous-module que cette branche n'a pas : %@. Mets-le ailleurs avant de changer de branche.", few(l.left))
    }
    /// Après un changement réussi : ce que Bulle n'a pas touché et que la branche attend. Nil s'il n'y a rien à dire.
    static func after(_ path: String) -> String? {
        guard let l = modules(path) else { return nil }
        if !l.moved.isEmpty { return trFormat("Sous-modules à mettre à jour : %@. Dans le terminal : git submodule update", few(l.moved)) }
        return l.left.isEmpty ? nil : left(l)
    }

    /// Ce que Git a répondu, en clair. `mixed` : fichiers déjà changés quand Git s'est arrêté en route.
    static func refusal(_ said: String, mixed: Int = 0) -> String {
        let l = said.split(separator: "\n").map(String.init)
        // Git écrit les fichiers en cause un par ligne, après une tabulation.
        let files = l.filter { $0.hasPrefix("\t") }.map { $0.trimmingCharacters(in: .whitespaces) }
        let some = few(files)
        let first = l.first { $0.hasPrefix("fatal: ") || $0.hasPrefix("error: ") }
        let why = first.map { String($0.drop { $0 != " " }.dropFirst().prefix(200)) } ?? ""
        if mixed > 0 {
            let how = trFormat("Git s'est arrêté en route. Fichiers déjà changés : %d. Vérifie-les avant de continuer.", mixed)
            return why.isEmpty ? how : how + " " + trFormat("Git dit : %@", why)
        }
        if files.isEmpty {
            if said.contains("already used by worktree") || said.contains("already checked out") {
                return tr("Cette branche est déjà ouverte dans un autre dossier de travail.")
            }
            return why.isEmpty ? tr("Git a refusé de changer de branche.") : trFormat("Git a refusé : %@", why)
        }
        if said.contains("local changes") { return trFormat("Git ne montre pas ces fichiers, mais ils ont été modifiés ici : %@. Rien n'a changé.", some) }
        return trFormat("Cette branche remplacerait des fichiers que Git ne garde pas : %@. Mets-les ailleurs, puis recommence.", some)
    }

    /// Les branches se lisent au clic, hors du fil principal, puis le menu s'ouvre.
    static func menu(_ r: Repo) {
        DispatchQueue.global(qos: .userInitiated).async {
            let l = list(r.path)
            DispatchQueue.main.async {
                let m = Pop()
                if l.isEmpty { m.add("Aucune branche sur ce Mac", enabled: false) {} }
                for b in l.prefix(40) { m.add(b, b == r.branch, enabled: b != r.branch, symbol: "arrow.triangle.branch") { go(r, b) } }
                m.popUp()
            }
        }
    }
    /// Dépôts dont la branche change en ce moment. Lu et écrit sur le fil principal.
    private static var busy = Set<String>()
    private static func go(_ r: Repo, _ name: String) {
        guard busy.insert(r.path).inserted else { Toast.show("hourglass", trFormat("%@ change déjà de branche", r.name), seconds: 4); return }
        // De gros fichiers peuvent prendre plusieurs minutes.
        let wait = DispatchWorkItem { Toast.show("hourglass", trFormat("%@ change de branche…", r.name), seconds: 600) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1, execute: wait)
        DispatchQueue.global(qos: .userInitiated).async {
            let no = change(r.path, to: name), more = no == nil ? after(r.path) : nil
            DispatchQueue.main.async {
                wait.cancel()
                busy.remove(r.path)
                if let no {
                    Toast.show("exclamationmark.triangle", "\(r.name) : \(no)", seconds: 12)
                } else {
                    let done = trFormat("%@ est sur la branche %@", r.name, name)
                    Toast.show("arrow.triangle.branch", more.map { done + ". " + $0 } ?? done, seconds: more == nil ? 3 : 12)
                }
                Repos.shared.load()
            }
        }
    }
}
