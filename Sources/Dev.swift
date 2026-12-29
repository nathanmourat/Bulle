import AppKit
import SwiftUI

// Outils pour coder : état des dépôts Git et serveurs ouverts sur ce Mac.

let devOptions = OptGroup(name: "Code", symbol: "chevron.left.forwardslash.chevron.right", list: [
    rows("dev.roots", "Dossiers où chercher les dépôts Git", "Un chemin par ligne. Bulle descend de trois niveaux.", "~/Projets\n~/Projects\n~/Developer\n~/Code\n~/dev\n~/src\n~/GitHub"),
    pick("dev.editor", "Ouvrir un dépôt avec", "", ["Le Finder", "Terminal", "Visual Studio Code", "Xcode", "Cursor", "Zed"]),
    tog("dev.system", "Montrer aussi les serveurs de macOS"),
    pick("dev.csv", "Séparateur des tableaux CSV créés", "Excel en français attend le point-virgule.", ["Point-virgule", "Virgule", "Tabulation"]),
    tog("dev.comma", "Nombres à virgule dans les CSV", "1.5 en JSON devient 1,5 dans le tableau, et l'inverse au retour."),
])

struct Repo: Identifiable, Equatable {
    let path: String; var branch = "", ahead = 0, behind = 0, changed = 0, fresh = 0, clash = 0, upstream = false, stash = 0, last = 0.0, ok = true
    var id: String { path }; var name: String { (path as NSString).lastPathComponent }
    var calm: Bool { ok && ahead + behind + changed + fresh + clash == 0 }
    /// Sortie de « git status --porcelain=v2 --branch --show-stash ».
    mutating func read(_ s: String) {
        for l in s.split(separator: "\n") {
            let w = l.split(separator: " ")
            if l.hasPrefix("# branch.head ") { branch = String(l.dropFirst(14)) } else if l.hasPrefix("# branch.upstream ") { upstream = true }
            else if l.hasPrefix("# branch.ab "), w.count == 4 { ahead = Int(w[2].dropFirst()) ?? 0; behind = Int(w[3].dropFirst()) ?? 0 }
            else if l.hasPrefix("# stash "), w.count == 3 { stash = Int(w[2]) ?? 0 }
            else if l.hasPrefix("1 ") || l.hasPrefix("2 ") { changed += 1 } else if l.hasPrefix("u ") { clash += 1 } else if l.hasPrefix("? ") { fresh += 1 }
        }
    }
    func s(_ n: Int, _ one: String, _ many: String) -> String? { n == 0 ? nil : "\(n) \(n > 1 ? many : one)" }
    var words: String {
        if !ok { return "Git n'a pas pu le lire" }
        let l = [
            s(clash, "conflit", "conflits"), s(changed, "fichier modifié", "fichiers modifiés"), s(fresh, "nouveau fichier", "nouveaux fichiers"), s(ahead, "version à envoyer", "versions à envoyer"),
            s(behind, "version à recevoir", "versions à recevoir"), s(stash, "mise de côté", "mises de côté")
        ].compactMap { $0 }
        return l.isEmpty ? (upstream ? "À jour" : "À jour, sans dépôt distant") : l.joined(separator: ", ") + (upstream ? "" : ", sans dépôt distant")
    }
}

final class Repos: ObservableObject {
    static let shared = Repos()
    @Published private(set) var list: [Repo] = []
    @Published private(set) var busy = false
    /// Sans les outils d'Apple, /usr/bin/git ouvrirait une fenêtre d'installation.
    static var git: String? {
        ["/opt/homebrew/bin/git", "/usr/local/bin/git", "/Library/Developer/CommandLineTools/usr/bin/git", "/Applications/Xcode.app/Contents/Developer/usr/bin/git"].first {
            FileManager.default.isExecutableFile(atPath: $0)
        }
    }

    static func find(_ roots: [String], deep: Int = 3) -> [String] {
        let fm = FileManager.default; var out: [String] = [], skip: Set = ["node_modules", "Library", "build", "vendor", "Pods", "venv", "target"]; skip.insert(".Trash")
        func walk(_ p: String, _ left: Int) {
            guard out.count < 300 else { return }; if fm.fileExists(atPath: p + "/.git") { out.append(p); return }; guard left > 0 else { return }
            for n in (try? fm.contentsOfDirectory(atPath: p))?.sorted() ?? [] where !n.hasPrefix(".") && !skip.contains(n) {
                var d: ObjCBool = false; let x = p + "/" + n; if fm.fileExists(atPath: x, isDirectory: &d), d.boolValue, (try? fm.destinationOfSymbolicLink(atPath: x)) == nil { walk(x, left - 1) }
            }
        }
        var seen = Set<String>(); for r in roots { let p = NSString(string: r).expandingTildeInPath; if seen.insert(p.lowercased()).inserted, fm.fileExists(atPath: p) { walk(p, deep) } }
        return Array(Set(out)).sorted()
    }
    /// `late` : arrêté par Bulle avant la fin. `err` : ce que Git a écrit comme erreur, en anglais.
    struct Reply { var out = "", err = "", code: Int32 = -1, late = false; var ok: Bool { code == 0 && !late } }
    /// Délai d'une lecture, en secondes. Raccourci pendant les essais.
    static var patience = 15.0
    static func run(_ dir: String, _ a: [String], online: Bool = false) -> String? {
        let r = call(dir, a, online: online, limit: online ? 40 : patience)
        return r.ok ? r.out : nil
    }
    /// Un dépôt venu d'ailleurs peut demander à lancer un programme pendant une simple lecture : la surveillance de fichiers et les crochets sont coupés.
    /// `limit` nil : aucun délai. Un travail qui écrit des fichiers ne doit jamais être arrêté au milieu.
    static func call(_ dir: String, _ a: [String], online: Bool = false, limit: Double?) -> Reply {
        var r = Reply()
        guard let git else { return r }
        let t = Process(), o = Pipe(), log = FileManager.default.temporaryDirectory.appending(path: "bulle-git-\(UUID().uuidString)")
        t.executableURL = URL(fileURLWithPath: git)
        t.arguments = ["-C", dir, "-c", "core.fsmonitor=false", "-c", "core.hooksPath=/dev/null", "-c", "core.quotePath=false"] + a
        var e = ProcessInfo.processInfo.environment
        e["GIT_TERMINAL_PROMPT"] = "0"
        e["GIT_OPTIONAL_LOCKS"] = "0"
        e["LC_ALL"] = "C"
        if online { e["GIT_SSH_COMMAND"] = "ssh -oBatchMode=yes -oConnectTimeout=8" }
        t.environment = e
        t.standardOutput = o
        t.standardInput = FileHandle.nullDevice
        t.standardError = FileHandle.nullDevice
        // Les erreurs passent par un fichier : un second tuyau plein bloquerait Git, et fermer Bulle au milieu l'arrêterait.
        if limit == nil, FileManager.default.createFile(atPath: log.path, contents: nil), let f = try? FileHandle(forWritingTo: log) { t.standardError = f }
        defer { if limit == nil { try? FileManager.default.removeItem(at: log) } }
        guard (try? t.run()) != nil else { return r }
        let late = StopFlag(), stop = DispatchWorkItem { if t.isRunning { late.raise(); t.terminate() } }
        if let limit { DispatchQueue.global().asyncAfter(deadline: .now() + limit, execute: stop) }
        r.out = String(decoding: o.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        t.waitUntilExit()
        stop.cancel()
        r.code = t.terminationReason == .exit ? t.terminationStatus : -1
        r.late = late.up
        if limit == nil { r.err = String(decoding: (try? Data(contentsOf: log)) ?? Data(), as: UTF8.self) }
        return r
    }
    static func state(_ p: String) -> Repo {
        var r = Repo(path: p); guard let s = run(p, ["status", "--porcelain=v2", "--branch", "--show-stash"]) else { r.ok = false; return r }
        r.read(s); r.last = run(p, ["log", "-1", "--format=%ct"]).flatMap { Double($0.trimmingCharacters(in: .whitespacesAndNewlines)) } ?? 0; return r
    }
    static func sort(_ l: [Repo]) -> [Repo] { l.sorted { ($0.calm ? 1 : 0, -$0.last, $0.path) < ($1.calm ? 1 : 0, -$1.last, $1.path) } }
    /// En ligne : demande d'abord aux dépôts distants ce qu'il y a de neuf. Rien n'est fusionné.
    func load(online: Bool = false) {
        guard !busy else { return }; busy = true; let roots = optL("dev.roots")
        if online { if Web.blocked { busy = false; Toast.show("wifi.slash", "Les connexions de Bulle sont coupées"); return }; Journal.note("Git", "lecture des dépôts distants") }
        DispatchQueue.global(qos: .utility).async {
            let l = Self.find(roots); var out = [Repo?](repeating: nil, count: l.count); let lock = NSLock()
            DispatchQueue.concurrentPerform(iterations: l.count) { i in if online { _ = Self.run(l[i], ["fetch", "--quiet", "--no-recurse-submodules"], online: true) }; let r = Self.state(l[i]); lock.lock(); out[i] = r; lock.unlock() }
            let s = Self.sort(out.compactMap { $0 }); DispatchQueue.main.async { self.list = s; self.busy = false }
        }
    }
    static func open(_ r: Repo, _ how: Int? = nil) {
        let k = how ?? optI("dev.editor"), u = URL(fileURLWithPath: r.path)
        guard k > 0, let a = [1: "com.apple.Terminal", 2: "com.microsoft.VSCode", 3: "com.apple.dt.Xcode", 4: "com.todesktop.230313mzl4w4u92", 5: "dev.zed.Zed"][k] else { NSWorkspace.shared.open(u); return }
        guard let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: a) else { Toast.show("questionmark.app", "Cette app n'est pas installée. Choisis-en une autre dans les réglages, page Code"); return }
        NSWorkspace.shared.open([u], withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration())
    }
}

struct ReposView: View {
    @ObservedObject private var r = Repos.shared
    @StateObject private var all = Box(true)
    static func show() { Repos.shared.load(); ToolWindow.show("Dépôts Git", CGSize(width: 660, height: 560)) { ReposView() } }
    var body: some View {
        let l = r.list.filter { all.v || !$0.calm }, busy = r.list.filter { !$0.calm }.count
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(
                    Repos.git == nil
                        ? "Git n'est pas installé." : r.list.isEmpty ? (r.busy ? "Recherche…" : "Aucun dépôt trouvé.") : "\(r.list.count) dépôt\(r.list.count > 1 ? "s" : ""), \(busy) à regarder"
                ).font(.headline); Spacer(); Toggle("Montrer ceux à jour", isOn: $all.v); Button("Actualiser") { r.load() }.disabled(r.busy)
                Button("Vérifier en ligne") { r.load(online: true) }.disabled(r.busy)
            }
            ScrollView { LazyVStack(spacing: 6) { ForEach(l) { x in row(x) } } }
            HStack {
                Text("Bulle n'envoie et ne fusionne rien. Elle change de branche seulement si tu le demandes.").font(.caption).foregroundStyle(.secondary); Spacer()
                Button("Ajouter un dossier…") {
                    if let u = AskMore.folder("Dossier qui contient des dépôts Git") { setOpt("dev.roots", (optL("dev.roots") + [u.path]).joined(separator: "\n")); r.load() }
                }
            }
        }
    }
    private func row(_ x: Repo) -> some View {
        HStack(spacing: 10) {
            Image(
                systemName: !x.ok || x.clash > 0
                    ? "exclamationmark.triangle.fill" : x.calm ? "checkmark.circle" : x.behind > 0 ? "arrow.down.circle" : x.changed + x.fresh > 0 ? "pencil.circle" : "arrow.up.circle"
            ).foregroundStyle(!x.ok || x.clash > 0 ? .red : x.calm ? .green : .orange).frame(width: 22)
            VStack(alignment: .leading, spacing: 2) {
                HStack { Text(x.name).fontWeight(.medium); Text(x.branch).font(.caption.monospaced()).padding(.horizontal, 6).padding(.vertical, 1).background(.quaternary, in: .rect(cornerRadius: 5)) }.lineLimit(1)
                Text(x.words).font(.caption).foregroundStyle(.secondary).lineLimit(2)
            }
            Spacer(); if x.last > 0 { Text(Date(timeIntervalSince1970: x.last).formatted(.relative(presentation: .named))).font(.caption).foregroundStyle(.secondary) }
            Button("Ouvrir") { Repos.open(x) }
            Menu {
                Button("Montrer dans le Finder") { Repos.open(x, 0) }; Button("Ouvrir dans Terminal") { Repos.open(x, 1) }; Button("Copier le chemin") { Clipboard.shared.copy(x.path) }
                Button(tr("Mini-terminal ici")) { Drawer.shared.open(.terminal, at: x.path) }
                Button(tr("Changer de branche…")) { Branches.menu(x) }.disabled(!x.ok)
            } label: {
                Image(systemName: "ellipsis.circle")
            }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().accessibilityLabel("Actions pour \(x.name)")
        }.padding(9).tile(12).help(x.path)
    }
}

// MARK: - Serveurs locaux

struct Server: Identifiable, Equatable {
    let pid: pid_t, name: String, user: String; var ports: [Int] = [], open = false, folder = "", path = ""
    /// Heure de départ : le même numéro peut passer à un autre programme du même nom.
    var start = 0.0
    var id: pid_t { pid }
    var system: Bool { ["/System/", "/usr/libexec/", "/usr/sbin/", "/Library/Apple/"].contains { path.hasPrefix($0) } }
    /// Sortie de « lsof -F pcLn » : p numéro, c nom, L utilisateur, n adresse.
    static func parse(_ s: String) -> [Server] {
        var out: [Server] = [], pid: pid_t = 0, name = "", user = "", ports: Set<Int> = [], open = false
        func close() { if pid > 0, !ports.isEmpty { out.append(Server(pid: pid, name: name, user: user, ports: ports.sorted(), open: open)) }; ports = []; open = false }
        for l in s.split(separator: "\n") { let v = String(l.dropFirst())
            switch l.first { case "p": close(); pid = pid_t(v) ?? 0; name = ""; user = ""
            case "c": name = v.replacingOccurrences(of: "\\x20", with: " "); case "L": user = v
            case "n": if let i = v.lastIndex(of: ":"), let p = Int(v[v.index(after: i)...]) { ports.insert(p); if !v.hasPrefix("127.") && !v.hasPrefix("[::1]") && !v.hasPrefix("localhost") { open = true } }
            default: break } }
        close(); return out
    }
    static func path(_ p: pid_t) -> String { var b = [CChar](repeating: 0, count: 4096); return proc_pidpath(p, &b, 4096) > 0 ? String(cString: b) : "" }
    /// Dossier de travail : il dit de quel projet vient un « node » ou un « python ».
    static func folder(_ p: pid_t) -> String {
        var i = proc_vnodepathinfo(); let n = Int32(MemoryLayout<proc_vnodepathinfo>.size); guard proc_pidinfo(p, PROC_PIDVNODEPATHINFO, 0, &i, n) == n else { return "" }
        return withUnsafePointer(to: &i.pvi_cdir.vip_path) { $0.withMemoryRebound(to: CChar.self, capacity: 1024) { String(cString: $0) } }
    }
}
final class Servers: ObservableObject {
    static let shared = Servers()
    @Published private(set) var list: [Server] = []
    func load() {
        Shell.run("/usr/sbin/lsof", ["-nP", "-iTCP", "-sTCP:LISTEN", "-F", "pcLn"], timeout: 15) { d in
            let l = Server.parse(String(decoding: d ?? Data(), as: UTF8.self)).map { s in var x = s; x.path = Server.path(s.pid); x.folder = Server.folder(s.pid); x.start = Programs.info(s.pid)?.start ?? 0; return x }.sorted { ($0.ports.first ?? 0) < ($1.ports.first ?? 0) }
            DispatchQueue.main.async { if l != self.list { self.list = l } }
        }
    }
    /// Demande poliment, puis propose de forcer si le programme n'a pas obéi.
    func stop(_ s: Server) {
        // Relu à chaque étape : le numéro a pu passer à un autre programme, même du même nom.
        func same() -> Bool { Programs.info(s.pid)?.start == s.start && Server.path(s.pid) == s.path }
        guard same() else { load(); return }
        if let a = NSRunningApplication(processIdentifier: s.pid), a.activationPolicy == .regular {
            guard AskMore.confirm("Quitter \(a.localizedName ?? s.name) ?", "Ce serveur appartient à une app ouverte. La quitter ferme aussi ses fenêtres.", ok: "Quitter"), same() else { return }
            a.terminate()
        }
        else {
            guard
                AskMore.confirm(
                    "Arrêter \(s.name) ?", "Port \(s.ports.map(String.init).joined(separator: ", "))" + (s.folder.isEmpty || s.folder == "/" ? "" : ", dossier \(s.folder)") + ".", ok: "Arrêter")
            else { return }; guard same() else { load(); return }; guard kill(s.pid, SIGTERM) == 0 else { Toast.show("xmark.octagon", "macOS refuse d'arrêter ce programme"); return }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
            self.load(); guard same() else { Toast.show("checkmark", "\(s.name) est arrêté", seconds: 3); return }
            Toast.show("hourglass", "\(s.name) tourne encore", seconds: 12, button: "Forcer l'arrêt") { if same() { kill(s.pid, SIGKILL) }; DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { self.load() } }
        }
    }
}
struct ServersView: View {
    @ObservedObject private var s = Servers.shared
    @StateObject private var system = Box(opt("dev.system"))
    private let tick = Timer.publish(every: 4, on: .main, in: .common).autoconnect()
    static func show() { Servers.shared.load(); ToolWindow.show("Serveurs locaux", CGSize(width: 640, height: 500)) { ServersView() } }
    var body: some View {
        let l = s.list.filter { (system.v || !$0.system) && $0.pid != getpid() }
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(l.isEmpty ? "Aucun serveur ouvert." : "\(l.count) programme\(l.count > 1 ? "s" : "") en écoute").font(.headline); Spacer()
                Toggle(
                    "Ceux de macOS aussi",
                    isOn: Binding(
                        get: { system.v },
                        set: {
                            system.v = $0; setOpt("dev.system", $0)
                        }))
            }
            ScrollView { LazyVStack(spacing: 6) { ForEach(l) { row($0) } } }
            Text("Orange : joignable depuis les autres appareils du réseau, sauf si le pare-feu le bloque.").font(.caption).foregroundStyle(.secondary)
        }.onReceive(tick) { _ in s.load() }
    }
    private func row(_ x: Server) -> some View {
        HStack(spacing: 10) {
            Image(systemName: x.open ? "network" : "desktopcomputer").foregroundStyle(x.open ? .orange : .secondary).frame(width: 22).accessibilityLabel(x.open ? "Ouvert sur le réseau" : "Ce Mac seulement")
            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    Text(x.name).fontWeight(.medium)
                    Text(x.ports.prefix(6).map(String.init).joined(separator: ", ") + (x.ports.count > 6 ? "…" : "")).font(.callout.monospacedDigit()).foregroundStyle(.secondary)
                }.lineLimit(1)
                if !x.folder.isEmpty, x.folder != "/" { Text((x.folder as NSString).abbreviatingWithTildeInPath).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle) }
            }
            Spacer(); if let p = x.ports.first { Button("Ouvrir") { if let u = URL(string: "http://localhost:\(p)") { NSWorkspace.shared.open(u) } } }
            Button("Arrêter…") { s.stop(x) }.disabled(x.user != NSUserName()).accessibilityLabel("Arrêter \(x.name)")
        }.padding(9).tile(12)
    }
}

var devCommands: [Command] { [cmd("Dépôts Git", "arrow.triangle.branch", "code repo branche modifie envoyer retard commit push") { ReposView.show() }, cmd("Serveurs locaux", "network", "ports localhost lsof arreter code") { ServersView.show() }] }
