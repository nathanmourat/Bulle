import AppKit
import SwiftUI

// Dossiers de compilation à jeter : seulement ceux qu'un projet sait refaire, et seulement vers la corbeille. Au moindre doute, un dossier n'est pas proposé.

struct Leftover: Identifiable, Equatable {
    let path: String, kind: String, project: String
    var size: Int64 = 0
    /// Dernière activité du projet, en secondes depuis 1970. 0 : inconnue.
    var active = 0.0
    var id: String { path }
    var name: String { (path as NSString).lastPathComponent }
}

enum BuildCleaner {
    static let venvDays = 60.0
    /// Nom du dossier, et fichiers voisins dont un seul prouve que le projet sait le refaire.
    /// Pas de package.json pour « build » : electron-builder y attend des icônes et des droits écrits à la main.
    static let proofs: [String: [String]] = [
        "node_modules": ["package.json"], "target": ["Cargo.toml", "pom.xml"], ".build": ["Package.swift"],
        "build": ["CMakeLists.txt", "Makefile", "makefile", "pyproject.toml", "setup.py", "build.gradle", "build.gradle.kts", "meson.build"],
        ".venv": recipes, "venv": recipes
    ]
    /// Liste de paquets d'un environnement Python. Sans elle, personne ne sait ce qu'il faudrait réinstaller.
    private static let recipes = [
        "requirements.txt", "requirements.in", "pyproject.toml", "Pipfile", "setup.py", "setup.cfg", "environment.yml", "poetry.lock", "uv.lock"
    ]
    private static let venvs: Set<String> = [".venv", "venv"]
    static let words: [String: String] = [
        "node_modules": "Paquets JavaScript", "target": "Compilation Rust ou Maven", ".build": "Compilation Swift", "build": "Compilation",
        "__pycache__": "Python précompilé", ".pytest_cache": "Mémoire de pytest", ".venv": "Environnement Python", "venv": "Environnement Python"
    ]

    private static func names(_ dir: String) -> [String] { (try? FileManager.default.contentsOfDirectory(atPath: dir)) ?? [] }
    /// Vrai dossier, pas un lien : un lien peut mener n'importe où.
    static func realFolder(_ p: String) -> Bool {
        var s = stat()
        return lstat(p, &s) == 0 && s.st_mode & S_IFMT == S_IFDIR
    }

    // MARK: Preuves

    /// Ce dossier est-il régénérable ? `around` : noms des fichiers voisins.
    static func proven(_ dir: String, _ name: String, around: Set<String>) -> Bool {
        let p = dir + "/" + name
        guard realFolder(p) else { return false }
        // Une compilation Python ou une mémoire de pytest se reconnaît à son contenu.
        if name == "__pycache__" { let l = names(p); return !l.isEmpty && l.allSatisfy { $0.hasSuffix(".pyc") || $0 == ".DS_Store" } }
        if name == ".pytest_cache" { return FileManager.default.fileExists(atPath: p + "/CACHEDIR.TAG") }
        guard let l = proofs[name], l.contains(where: around.contains) else { return false }
        if venvs.contains(name) { return FileManager.default.fileExists(atPath: p + "/pyvenv.cfg") }
        return name == "build" || name == "target" ? BuildTraces.made(p) : true
    }

    /// Dépôt Git qui contient ce dossier, s'il y en a un.
    private static func repo(_ dir: String) -> String? {
        var p = dir
        while p.count > 1 {
            if FileManager.default.fileExists(atPath: p + "/.git") { return p }
            p = (p as NSString).deletingLastPathComponent
        }
        return nil
    }
    /// Dans un dépôt : suivi par Git, nouveau pour lui, ou impossible à savoir. Un dossier nouveau est du travail en cours, Bulle n'y touche pas.
    /// Python précompilé et mémoire de pytest : leur contenu suffit à les reconnaître, être nouveaux n'y change rien.
    static func watched(_ path: String) -> Bool {
        let dir = (path as NSString).deletingLastPathComponent, name = (path as NSString).lastPathComponent
        guard repo(dir) != nil else { return false }
        let fresh = ["--others", "--exclude-standard", "--directory", "--no-empty-directory"]
        guard let s = Repos.run(dir, ["ls-files", "-z", "--cached"] + (proofs[name] == nil ? [] : fresh) + ["--", name]) else { return true }
        return !s.isEmpty
    }
    /// Un dépôt rangé dedans est du travail à part. Seule exception : les copies que Swift range lui-même dans « .build/checkouts ».
    private static func holdsRepo(_ r: DiskResult) -> Bool {
        r.repos.contains { !($0.hasPrefix(r.path + "/checkouts/") && r.path.hasSuffix("/.build")) }
    }

    // MARK: Usage

    /// Dossiers, arguments et variables des programmes en cours. Remplaçable pendant les essais.
    static var running: () -> [String] = { Programs.traces() }
    /// Textes des tâches planifiées de ce Mac (launchd). Remplaçable pendant les essais, qui ne lisent jamais les vraies.
    static var planned: () -> [String] = {
        #if DEBUG
        if Unseen.on { return [] }
        #endif
        func flat(_ v: Any) -> [String] {
            if let s = v as? String { return [s] }
            if let l = v as? [Any] { return l.flatMap(flat) }
            return (v as? [String: Any])?.values.flatMap(flat) ?? []
        }
        return [NSHomeDirectory() + "/Library/LaunchAgents", "/Library/LaunchAgents", "/Library/LaunchDaemons"].flatMap { d in
            names(d).filter { $0.hasSuffix(".plist") }.flatMap { n -> [String] in
                guard let b = try? Data(contentsOf: URL(fileURLWithPath: d + "/" + n)) else { return [] }
                return (try? PropertyListSerialization.propertyList(from: b, format: nil)).map(flat) ?? []
            }
        }
    }
    /// Un seul bloc d'octets, sans doublon : le chercher coûte cent fois moins que de relire chaque texte.
    static func packed(_ l: [String]) -> [UInt8] { Array(Set(l.filter { $0.contains("/") }).joined(separator: "\0").utf8) }
    /// L'un de ces textes cite-t-il ce dossier, ou quelque chose dedans ? « /a/build2 » ne cite pas « /a/build ».
    static func cited(_ p: String, _ texts: [UInt8]) -> Bool {
        // macOS donne le vrai chemin d'un programme, sans lien : /private/tmp plutôt que /tmp.
        let real =
            realpath(p, nil).map { r in
                defer { free(r) }; return String(cString: r)
            } ?? p
        let forms = Set([p, real, (p as NSString).abbreviatingWithTildeInPath]), ends = Set("\0/:;'\" ".utf8)
        return texts.withUnsafeBytes { all in
            forms.contains { x in
                let name = Array(x.utf8)
                var at = 0
                while let base = all.baseAddress, let hit = memmem(base + at, all.count - at, name, name.count) {
                    at = base.distance(to: UnsafeRawPointer(hit)) + name.count
                    if at >= all.count || ends.contains(all[at]) { return true }
                }
                return false
            }
        }
    }

    /// Dernier changement. Une lecture récente compte aussi, mais son absence ne prouve rien : macOS ne note presque jamais les lectures.
    private static func touched(_ p: String) -> Double {
        var s = stat()
        guard lstat(p, &s) == 0 else { return 0 }
        let file = s.st_mode & S_IFMT == S_IFREG
        return Double(max(s.st_mtimespec.tv_sec, file ? s.st_atimespec.tv_sec : 0))
    }
    /// Date du fichier de travail le plus récent du projet, sans compter ce qui se régénère. `whole` faux : trop de fichiers, tout n'a pas été vu.
    static func activity(_ project: String) -> (last: Double, whole: Bool) {
        var last = 0.0, seen = 0, whole = true
        func walk(_ d: String, _ left: Int) {
            for n in names(d) {
                if n == ".DS_Store" || words[n] != nil || n == ".git" { continue }
                guard seen < 20_000 else { whole = false; return }
                let p = d + "/" + n
                var s = stat()
                guard lstat(p, &s) == 0 else { continue }
                seen += 1
                if s.st_mode & S_IFMT != S_IFDIR {
                    last = max(last, Double(s.st_mtimespec.tv_sec))
                } else if left > 0 {
                    walk(p, left - 1)
                } else {
                    whole = false
                }
            }
        }
        walk(project, 8)
        return (last, whole)
    }
    /// Dernier changement connu d'un environnement Python : ses fichiers d'entrée, ses paquets, ou le projet lui-même.
    private static func changed(_ venv: String, _ active: Double) -> Double {
        var l = [active, touched(venv), touched(venv + "/pyvenv.cfg"), touched(venv + "/bin"), touched(venv + "/bin/activate")]
        for v in names(venv + "/lib").prefix(4) { l.append(touched(venv + "/lib/\(v)/site-packages")) }
        return l.max() ?? 0
    }

    // MARK: Recherche

    /// Ce qui se lit une fois par recherche, puis une fois par nettoyage.
    private final class Look {
        let now: Double, halt: StopFlag, running = packed(BuildCleaner.running())
        lazy var planned = packed(BuildCleaner.planned())
        private var actives: [String: (last: Double, whole: Bool)] = [:]
        init(_ now: Double, _ halt: StopFlag) { self.now = now; self.halt = halt }
        func active(_ d: String) -> (last: Double, whole: Bool) {
            let v = actives[d] ?? activity(d)
            actives[d] = v
            return v
        }
    }
    /// Toutes les preuves, lues à l'instant. Le même examen sert à proposer un dossier et à le jeter. Nil si un doute reste.
    private static func examine(_ dir: String, _ name: String, _ around: Set<String>, _ l: Look) -> Leftover? {
        let p = dir + "/" + name
        guard proven(dir, name, around: around), !cited(p, l.running), !watched(p) else { return nil }
        let home = repo(dir) ?? dir, active = l.active(home)
        if venvs.contains(name) {
            guard active.whole, l.now - changed(p, active.last) >= venvDays * 86_400, !cited(dir, l.planned) else { return nil }
        }
        guard let r = DiskScan.run(p, halt: l.halt, most: 2000), !r.stopped, r.denied == 0, !holdsRepo(r) else { return nil }
        return Leftover(path: p, kind: name, project: home, size: r.root.size, active: active.last)
    }

    /// Parcourt les dossiers de code. `said` : dossier en cours.
    static func find(
        _ roots: [String], now: Double = Date().timeIntervalSince1970, halt: StopFlag = StopFlag(), deep: Int = 7, said: (String) -> Void = { _ in }
    ) -> [Leftover] {
        var out: [Leftover] = [], visited = 0
        let look = Look(now, halt)
        func walk(_ d: String, _ left: Int) {
            visited += 1
            guard !halt.up, out.count < 2000, visited < 100_000 else { return }
            if visited % 40 == 0 { said(d) }
            let l = names(d), around = Set(l)
            for n in l.sorted() {
                let p = d + "/" + n
                if words[n] != nil {
                    if let x = examine(d, n, around, look) { out.append(x); continue }
                    if halt.up { return }
                    if venvs.contains(n) || n == "node_modules" { continue }  // des milliers de dossiers qui ne sont pas les tiens
                }
                if left > 0, !n.hasPrefix("."), n != "Library", realFolder(p) { walk(p, left - 1) }
            }
        }
        var seen = Set<String>()
        for r in roots {
            let p = (r as NSString).expandingTildeInPath
            if seen.insert(p.lowercased()).inserted, realFolder(p) { walk(p, deep) }
        }
        var once = Set<String>()
        return out.filter { once.insert($0.path).inserted }.sorted { ($1.size, $0.path) < ($0.size, $1.path) }
    }

    /// Mise à la corbeille, remplacée pendant les essais.
    static var bin: (URL) throws -> Void = { try FileManager.default.trashItem(at: $0, resultingItemURL: nil) }
    /// Refait tout l'examen juste avant : le dossier a pu servir ou changer depuis la recherche. Rend ceux qui sont partis.
    static func throwAway(_ l: [Leftover]) -> [Leftover] {
        let look = Look(Date().timeIntervalSince1970, StopFlag())
        return l.filter { x in
            let dir = (x.path as NSString).deletingLastPathComponent
            guard examine(dir, x.kind, Set(names(dir)), look) != nil else { return false }
            do { try bin(URL(fileURLWithPath: x.path)); return true } catch {
                Journal.note("Nettoyage", "\(x.path) : \(error.localizedDescription)"); return false
            }
        }
    }
    static func question(_ l: [Leftover]) -> String {
        let some = l.prefix(8).map { ($0.path as NSString).abbreviatingWithTildeInPath + " (" + Fmt.bytes(Double($0.size)) + ")" }.joined(separator: "\n")
        return trFormat("Dossiers : %d", l.count) + "\n" + some + (l.count > 8 ? "\n" + trFormat("et %d de plus", l.count - 8) : "") + "\n\n"
            + (l.contains { venvs.contains($0.kind) }
                ? tr("Un environnement Python de cette liste n'a pas changé depuis 60 jours, mais Bulle ne peut pas savoir s'il a servi.") + "\n\n" : "")
            + tr("Tu peux les reprendre dans la corbeille tant qu'elle n'est pas vidée. La prochaine compilation sera plus longue.")
    }
}

final class CleanerModel: ObservableObject {
    @Published private(set) var list: [Leftover] = []
    @Published private(set) var busy = false
    @Published private(set) var now = ""
    @Published var chosen: Set<String> = []
    private var halt = StopFlag()

    var picked: [Leftover] { list.filter { chosen.contains($0.path) } }
    var total: Int64 { picked.reduce(0) { $0 + $1.size } }

    func look() {
        halt.raise()
        let mine = StopFlag(), roots = optL("dev.roots")
        halt = mine
        busy = true
        chosen = []
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            var last = 0.0
            let l = BuildCleaner.find(roots, halt: mine) { d in
                let t = CACurrentMediaTime()
                guard t - last > 0.15 else { return }
                last = t
                DispatchQueue.main.async { if !mine.up { self?.now = d } }
            }
            DispatchQueue.main.async {
                guard let self, !mine.up else { return }
                self.list = l
                self.busy = false
                self.now = ""
            }
        }
    }
    func stop() { halt.raise(); busy = false }
    func clean() {
        let l = picked
        guard !l.isEmpty, !busy,
            CodeAsk.confirm(trFormat("Mettre %@ à la corbeille ?", Fmt.bytes(Double(total))), BuildCleaner.question(l), "Mettre à la corbeille")
        else { return }
        busy = true
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let gone = BuildCleaner.throwAway(l), size = gone.reduce(0) { $0 + $1.size }
            DispatchQueue.main.async {
                let left = l.count - gone.count
                Toast.show(
                    "trash",
                    trFormat("À la corbeille : %@. La place se libère quand tu la vides.", Fmt.bytes(Double(size)))
                        + (left > 0 ? " " + trFormat("Refusés : %d.", left) : ""))
                guard let self else { return }
                let ids = Set(gone.map(\.path))
                self.list.removeAll { ids.contains($0.path) }
                self.chosen = []
                self.busy = false
            }
        }
    }
    static func show() {
        let m = CleanerModel()
        ToolWindow.show("Dossiers de compilation", CGSize(width: 720, height: 540), onClose: m.stop) { CleanerView(m: m) }
    }
}

struct CleanerView: View {
    @ObservedObject var m: CleanerModel
    @StateObject private var looked = Box(false)
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(title).font(.headline)
                Spacer()
                if m.busy {
                    ProgressView().controlSize(.small); Button(tr("Arrêter")) { m.stop() }
                } else {
                    Button(looked.v ? tr("Chercher de nouveau") : tr("Chercher")) {
                        looked.v = true; m.look()
                    }
                }
            }
            if m.busy, !m.now.isEmpty {
                Text((m.now as NSString).abbreviatingWithTildeInPath).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            }
            if m.list.isEmpty, !m.busy {
                VStack(alignment: .leading, spacing: 8) {
                    Text(tr("Bulle regarde ces dossiers, réglables à la page Code :")).foregroundStyle(.secondary)
                    ForEach(optL("dev.roots").prefix(10), id: \.self) { Text($0).font(.bulle(size: 12, design: .monospaced)) }
                    Text(
                        tr(
                            "Un dossier est proposé si le projet sait le refaire, si Git l'ignore et si rien dedans n'a l'air écrit à la main. Un environnement Python doit aussi avoir sa liste de paquets à côté et ne pas avoir changé depuis 60 jours, comme son projet. Au moindre doute, Bulle le laisse."
                        )
                    )
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }.padding(14).frame(maxWidth: .infinity, alignment: .leading).tile(12)
            }
            ScrollView { LazyVStack(spacing: 6) { ForEach(m.list) { row($0) } } }
            HStack {
                let all = !m.list.isEmpty && m.chosen.count == m.list.count
                Button(all ? tr("Tout décocher") : tr("Tout cocher")) { m.chosen = all ? [] : Set(m.list.map(\.path)) }.disabled(m.list.isEmpty)
                Button(tr("Ajouter un dossier…")) {
                    if let u = AskMore.folder("Dossier qui contient des projets") {
                        setOpt("dev.roots", (optL("dev.roots") + [u.path]).joined(separator: "\n"))
                    }
                }
                Spacer()
                if !m.chosen.isEmpty { Text(trFormat("Coché : %@", Fmt.bytes(Double(m.total)))).monospacedDigit() }
                Button(tr("Mettre à la corbeille…")) { m.clean() }.disabled(m.chosen.isEmpty || m.busy)
            }
        }
    }
    private var title: String {
        if m.busy { return tr("Recherche…") }
        if m.list.isEmpty { return looked.v ? tr("Rien à nettoyer.") : tr("Dossiers que tes projets savent refaire") }
        return trFormat("%@ récupérables", Fmt.bytes(Double(m.list.reduce(0) { $0 + $1.size })))
    }
    private func row(_ x: Leftover) -> some View {
        let on = m.chosen.contains(x.path), place = ((x.path as NSString).deletingLastPathComponent as NSString).abbreviatingWithTildeInPath
        return HStack(spacing: 10) {
            Toggle(isOn: Binding(get: { on }, set: { if $0 { m.chosen.insert(x.path) } else { m.chosen.remove(x.path) } })) { EmptyView() }
                .toggleStyle(.checkbox).labelsHidden().accessibilityLabel(trFormat("Cocher %@ de %@", x.name, (x.project as NSString).lastPathComponent))
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text((x.project as NSString).lastPathComponent).fontWeight(.medium)
                    Text(x.name).font(.caption.monospaced()).padding(.horizontal, 6).padding(.vertical, 1).background(.quaternary, in: .rect(cornerRadius: 5))
                    Text(tr(BuildCleaner.words[x.kind] ?? "")).font(.caption).foregroundStyle(.secondary)
                }.lineLimit(1)
                Text(place).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text(Fmt.bytes(Double(x.size))).monospacedDigit()
                Text(
                    x.active > 0
                        ? trFormat("Projet modifié %@", Date(timeIntervalSince1970: x.active).formatted(.relative(presentation: .named)))
                        : tr("Activité inconnue")
                ).font(.caption).foregroundStyle(.secondary)
            }
            Button {
                NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: x.path)])
            } label: {
                Image(systemName: "folder")
            }
            .buttonStyle(PressStyle()).help(tr("Montrer dans le Finder")).accessibilityLabel(trFormat("Montrer %@ dans le Finder", x.name))
        }.padding(9).tile(12)
    }
}
