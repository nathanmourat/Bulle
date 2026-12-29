import AppKit
import SwiftUI

// Qui écoute sur un port, qui tient un fichier ou un disque, et comment l'arrêter proprement.

enum CodeAsk {
    /// Question posée avant d'arrêter ou de déplacer quelque chose. Remplaçable pendant les essais.
    static var confirm: (_ title: String, _ info: String, _ ok: String) -> Bool = { AskMore.confirm($0, $1, ok: $2, danger: true) }
}

enum Programs {
    struct Info: Equatable { let start: Double, uid: uid_t }

    /// Heure de départ et propriétaire. L'heure distingue deux programmes qui ont reçu le même numéro l'un après l'autre.
    static func info(_ p: pid_t) -> Info? {
        var i = proc_bsdinfo()
        let n = Int32(MemoryLayout<proc_bsdinfo>.size)
        guard p > 0, proc_pidinfo(p, PROC_PIDTBSDINFO, 0, &i, n) == n else { return nil }
        return Info(start: Double(i.pbi_start_tvsec) + Double(i.pbi_start_tvusec) / 1e6, uid: i.pbi_uid)
    }

    /// Commande complète, telle qu'elle a été lancée.
    static func arguments(_ p: pid_t) -> [String] { raw(p).map { split($0) } ?? [] }
    private static func raw(_ p: pid_t) -> [UInt8]? {
        var id = [CTL_KERN, KERN_PROCARGS2, p], size = 0
        guard sysctl(&id, 3, nil, &size, nil, 0) == 0, size > 4, size < 4_000_000 else { return nil }
        var b = [UInt8](repeating: 0, count: size)
        guard sysctl(&id, 3, &b, &size, nil, 0) == 0 else { return nil }
        return Array(b.prefix(size))
    }
    /// Numéros de tous les programmes de l'utilisateur, sauf Bulle.
    static func mine() -> [pid_t] {
        var b = [pid_t](repeating: 0, count: 4096)
        let n = proc_listpids(UInt32(PROC_UID_ONLY), getuid(), &b, Int32(b.count * 4))
        return b.prefix(max(0, Int(n)) / 4).filter { $0 > 0 && $0 != getpid() }
    }
    /// Où tournent ces programmes et ce qu'ils citent : dossier de travail, arguments, variables. Reste en mémoire, rien n'est gardé.
    static func traces() -> [String] {
        mine().flatMap { p -> [String] in
            guard let b = raw(p) else { return [] }
            // En tête : le chemin lancé, puis les arguments et les variables.
            let here = Server.folder(p), all = [String(decoding: b.dropFirst(4).prefix { $0 != 0 }, as: UTF8.self)] + split(b, most: .max)
            // « .venv/bin/python » s'entend depuis le dossier de travail.
            let near = all.prefix(8).filter { $0.contains("/") && !$0.hasPrefix("/") && !$0.hasPrefix("-") && !$0.contains("=") }
            return [here] + all + near.map { ((here + "/" + $0) as NSString).standardizingPath }
        }
    }

    /// Le noyau range : nombre d'arguments sur 4 octets, chemin, zéros, puis les arguments séparés par un zéro.
    /// Les variables suivent les arguments : `most` les prend aussi.
    static func split(_ b: [UInt8], most: Int? = nil) -> [String] {
        guard b.count > 4 else { return [] }
        let count = most ?? min(Int(b[0]) | Int(b[1]) << 8 | Int(b[2]) << 16, 4096)
        var i = 4
        while i < b.count, b[i] != 0 { i += 1 }
        while i < b.count, b[i] == 0 { i += 1 }
        var out: [String] = []
        while out.count < count, i < b.count {
            let end = b[i...].firstIndex(of: 0) ?? b.count
            out.append(String(decoding: b[i..<end], as: UTF8.self))
            i = end + 1
        }
        return out
    }
    static func command(_ p: pid_t) -> String {
        var l = arguments(p)
        guard let first = l.first else { return "" }
        l[0] = (first as NSString).lastPathComponent
        return l.joined(separator: " ").replacingOccurrences(of: "\n", with: " ")
    }

    static func system(_ path: String) -> Bool { ["/System/", "/usr/libexec/", "/usr/sbin/", "/sbin/", "/Library/Apple/"].contains { path.hasPrefix($0) } }

    /// Pourquoi Bulle ne propose pas d'arrêter ce programme. Nil : elle peut le proposer.
    static func untouchable(_ p: pid_t) -> String? {
        if p == getpid() { return "C'est Bulle elle-même." }
        guard let i = info(p) else { return "Ce programme n'existe plus, ou appartient à un autre compte." }
        if i.uid != getuid() { return "Ce programme appartient à un autre compte." }
        return system(Server.path(p)) ? "Ce programme fait partie de macOS." : nil
    }

    /// Demande, envoie SIGTERM, puis propose de forcer si le programme n'a pas obéi en trois secondes.
    /// `start` : heure de départ lue avec la liste. Si elle a changé, le numéro est passé à un autre programme : rien n'est arrêté.
    static func stop(_ p: pid_t, _ name: String, _ why: String, start: Double, done: @escaping () -> Void = {}) {
        guard let was = info(p), was.start == start else {
            Toast.show("checkmark", trFormat("%@ avait déjà fini", name), seconds: 4)
            done()
            return
        }
        if let no = untouchable(p) { Toast.show("hand.raised", no); return }
        let app = NSRunningApplication(processIdentifier: p).flatMap { $0.activationPolicy == .regular ? $0 : nil }
        let info = app == nil ? why : tr("C'est une app ouverte. La quitter ferme aussi ses fenêtres.")
        guard CodeAsk.confirm(trFormat("Arrêter %@ ?", name), info, "Arrêter") else { return }
        guard Self.info(p) == was else { done(); return }  // le temps de répondre, le numéro a pu passer à un autre
        if let app { app.terminate() } else if kill(p, SIGTERM) != 0 { Toast.show("xmark.octagon", "macOS refuse d'arrêter ce programme"); return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: done)
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
            guard Self.info(p) == was else { Toast.show("checkmark", trFormat("%@ est arrêté", name), seconds: 3); done(); return }
            Toast.show("hourglass", trFormat("%@ tourne encore", name), seconds: 12, button: "Forcer l'arrêt") {
                if Self.info(p) == was { kill(p, SIGKILL) }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: done)
            }
        }
    }
}

// MARK: - CodePorts, dans la recherche

enum CodePorts {
    /// « :8000 » ou « port 8000 ».
    static func wanted(_ raw: String) -> Int? {
        let t: Substring
        if raw.hasPrefix(":") { t = raw.dropFirst() } else if raw.lowercased().hasPrefix("port ") { t = raw.dropFirst(5) } else { return nil }
        let d = t.trimmingCharacters(in: CharacterSet(charactersIn: " :"))
        guard (1...5).contains(d.count), d.utf8.allSatisfy({ (48...57).contains($0) }), let n = Int(d), (1...65535).contains(n) else { return nil }
        return n
    }
    static func open(_ n: Int) { if let u = URL(string: "http://localhost:\(n)") { NSWorkspace.shared.open(u) } }

    static func look(_ n: Int, _ then: @escaping ([Server]) -> Void) {
        // lsof répond « erreur » quand personne n'écoute : pas de sortie veut dire personne.
        Shell.run("/usr/sbin/lsof", ["-nP", "-iTCP:\(n)", "-sTCP:LISTEN", "-F", "pcLn"], timeout: 10) { d in
            DispatchQueue.global(qos: .userInitiated).async {
                let l = Server.parse(String(decoding: d ?? Data(), as: UTF8.self)).map { s in
                    var x = s
                    x.path = Server.path(s.pid)
                    x.folder = Server.folder(s.pid)
                    x.start = Programs.info(s.pid)?.start ?? 0
                    return x
                }
                DispatchQueue.main.async { then(l) }
            }
        }
    }

    static func waiting(_ n: Int) -> Entry {
        SearchMore.entry("port", trFormat("Port %d", n), "network", tr("Recherche du programme qui écoute…")) { open(n) }
    }
    static func answers(_ n: Int, _ l: [Server]) -> [Entry] {
        guard !l.isEmpty else {
            let info = tr("Entrée pour voir tous les serveurs. Ceux d'un autre compte ne sont pas visibles.")
            return [SearchMore.entry("port", trFormat("Personne n'écoute sur le port %d", n), "network.slash", info) { ServersView.show() }]
        }
        return l.prefix(4).enumerated().flatMap { i, s -> [Entry] in
            let id = i == 0 ? "port" : "port:\(s.pid)"
            let place = s.folder.isEmpty || s.folder == "/" ? nil : (s.folder as NSString).abbreviatingWithTildeInPath
            let detail = ["PID \(s.pid)", Programs.command(s.pid).nilIfEmpty.map { String($0.prefix(160)) }, place].compactMap { $0 }.joined(separator: " · ")
            var out = [
                SearchMore.entry(id, trFormat("%@ écoute sur le port %d", s.name, n), "network", detail, value: detail) { open(n) },
                SearchMore.entry("portpid:\(s.pid)", trFormat("Copier le PID %d", Int(s.pid)), "number", s.name, value: "\(s.pid)") {
                    CodeBoard.copy("\(s.pid)")
                }
            ]
            if Programs.untouchable(s.pid) == nil {
                let why = [trFormat("Port %d", n), place].compactMap { $0 }.joined(separator: ", ")
                out.append(
                    SearchMore.entry("portstop:\(s.pid)", trFormat("Arrêter %@…", s.name), "stop.circle", tr("Demande au programme de se fermer proprement"))
                    {
                        Programs.stop(s.pid, s.name, why, start: s.start)
                    })
            }
            return out
        }
    }
}

// MARK: - Qui utilise ce fichier ou ce disque

struct Holder: Identifiable, Equatable {
    let pid: pid_t, name: String, user: String
    var files: [String] = []
    /// Il s'est placé dans ce dossier, comme un terminal après « cd ».
    var inside = false
    /// Heure de départ : elle distingue deux programmes qui ont reçu le même numéro l'un après l'autre.
    var start = 0.0
    var id: pid_t { pid }

    /// Le même fichier se dit de deux façons : /Users/… et /System/Volumes/Data/Users/…
    static func plain(_ p: String) -> String { p.hasPrefix("/System/Volumes/Data/") ? String(p.dropFirst(20)) : p }

    /// Sortie de « lsof -F pcLfn ». Garde ce qui touche `target` ou ce qu'il contient.
    static func parse(_ s: String, under target: String) -> [Holder] {
        let root = target.count > 1 && target.hasSuffix("/") ? String(target.dropLast()) : target, inner = root == "/" ? "/" : root + "/"
        var out: [Holder] = [], now = Holder(pid: 0, name: "", user: ""), kind = "", name = "", user = "", pid: pid_t = 0
        func close() { if now.pid > 0, !now.files.isEmpty { out.append(now) } }
        for l in s.split(separator: "\n") {
            let v = String(l.dropFirst())
            switch l.first {
            case "p": close(); pid = pid_t(v) ?? 0; name = ""; user = ""; now = Holder(pid: 0, name: "", user: "")
            case "c": name = letters(v)
            case "L": user = v
            case "f": kind = v
            case "n":
                let path = plain(letters(v))
                guard path == root || path.hasPrefix(inner) else { continue }
                if now.pid != pid { now = Holder(pid: pid, name: name, user: user) }
                if kind == "cwd" { now.inside = true }
                if now.files.count < 200, !now.files.contains(path) { now.files.append(path) }
            default: break
            }
        }
        close()
        return out.sorted { ($0.name.lowercased(), $0.pid) < ($1.name.lowercased(), $1.pid) }
    }
    /// lsof écrit parfois une lettre accentuée « \xc3\xa9 ».
    static func letters(_ s: String) -> String {
        guard s.contains("\\x") else { return s }
        var out: [UInt8] = [], b = Array(s.utf8)[...]
        while let c = b.first {
            if c == 92, b.dropFirst().first == 120, let v = UInt8(String(decoding: b.dropFirst(2).prefix(2), as: UTF8.self), radix: 16) {
                out.append(v)
                b = b.dropFirst(4)
            } else {
                out.append(c)
                b = b.dropFirst()
            }
        }
        return String(decoding: out, as: UTF8.self)
    }
}

final class Holders: ObservableObject {
    @Published private(set) var list: [Holder] = []
    @Published private(set) var busy = false
    @Published private(set) var target: URL?
    private var turn = 0
    var disk: Bool { target.map { t in Maintenance.volumes.contains { $0.path == t.path } } ?? false }

    func look(_ u: URL) {
        target = u
        reload()
    }
    func reload() {
        guard let u = target else { return }
        busy = true
        turn += 1
        let mine = turn, path = Holder.plain((u.path as NSString).resolvingSymlinksInPath)
        // Sans la langue, lsof abîme les accents ; il rend une erreur dès qu'un seul fichier échappe à sa lecture.
        let real =
            path.withCString { p in
                realpath(p, nil).map { r in
                    defer { free(r) }; return Holder.plain(String(cString: r))
                }
            } ?? path
        Shell.run("/bin/sh", ["-c", "LC_ALL=en_US.UTF-8 /usr/sbin/lsof -nP -w -F pcLfn 2>/dev/null; true"], timeout: 30) { d in
            DispatchQueue.global(qos: .userInitiated).async {
                let l = Holder.parse(String(decoding: d ?? Data(), as: UTF8.self), under: real).map { h in
                    var x = h
                    x.start = Programs.info(h.pid)?.start ?? 0
                    return x
                }
                DispatchQueue.main.async {
                    guard mine == self.turn else { return }
                    self.list = l
                    self.busy = false
                }
            }
        }
    }
    static func show(_ u: URL? = nil) {
        let m = Holders()
        if let u { m.look(u) }
        ToolWindow.show("Qui utilise ce fichier ou ce disque", CGSize(width: 620, height: 460)) { HoldersView(m: m) }
    }
}

struct HoldersView: View {
    @ObservedObject var m: Holders
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                if let t = m.target {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: t.path)).resizable().frame(width: 28, height: 28).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(t.lastPathComponent).font(.headline).lineLimit(1)
                        Text((t.path as NSString).abbreviatingWithTildeInPath).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                    }
                } else {
                    Text(tr("Choisis un fichier, un dossier ou un disque qui refuse de s'éjecter.")).font(.headline)
                }
                Spacer()
                Button(tr("Choisir…")) { choose() }
                if m.target != nil { Button(tr("Actualiser")) { m.reload() }.disabled(m.busy) }
            }
            if m.target == nil {
                HStack(spacing: 8) {
                    ForEach(Maintenance.volumes, id: \.self) { v in
                        Button(v.lastPathComponent) { m.look(v) }.accessibilityLabel(trFormat("Regarder le disque %@", v.lastPathComponent))
                    }
                }
            }
            if m.busy {
                ProgressView().controlSize(.small)
            } else if m.target != nil {
                Text(m.list.isEmpty ? tr("Aucun de tes programmes ne l'utilise.") : trFormat("Programmes qui l'utilisent : %d", m.list.count)).fontWeight(
                    .medium)
            }
            ScrollView { LazyVStack(spacing: 6) { ForEach(m.list) { row($0) } } }
            HStack {
                Text(tr("macOS ne montre que tes programmes. Spotlight ou Time Machine peuvent aussi retenir un disque.")).font(.caption).foregroundStyle(
                    .secondary)
                Spacer()
                if m.disk, let t = m.target { Button(tr("Éjecter")) { Maintenance.eject([t]) } }
            }
        }
    }
    private func choose() {
        let p = NSOpenPanel()
        p.canChooseDirectories = true
        p.canChooseFiles = true
        p.message = tr("Choisis un fichier, un dossier ou un disque.")
        NSApp.activate()
        if p.runModal() == .OK, let u = p.url { m.look(u) }
    }
    private func row(_ h: Holder) -> some View {
        let first = h.files.first.map { ($0 as NSString).abbreviatingWithTildeInPath } ?? "", no = Programs.untouchable(h.pid)
        return HStack(spacing: 10) {
            Image(systemName: h.inside ? "terminal" : "doc").frame(width: 22).foregroundStyle(.secondary).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    Text(h.name).fontWeight(.medium); Text(verbatim: "PID \(h.pid)").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                }.lineLimit(1)
                Text(
                    h.inside && h.files.count == 1
                        ? tr("S'est placé dans ce dossier") : h.files.count > 1 ? trFormat("%@, et %d de plus", first, h.files.count - 1) : first
                )
                .font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            }
            Spacer()
            Button(tr("Arrêter…")) { Programs.stop(h.pid, h.name, first, start: h.start) { m.reload() } }
                .disabled(no != nil).help(no.map(tr) ?? tr("Demande au programme de se fermer proprement")).accessibilityLabel(trFormat("Arrêter %@", h.name))
        }.padding(9).tile(12).help(h.files.prefix(20).joined(separator: "\n"))
    }
}
