import AppKit
import SwiftUI

// Suivre un programme déjà lancé : macOS réveille Bulle quand il s'arrête, sans aucune lecture répétée.

struct Followed: Identifiable, Equatable {
    let pid: pid_t, name: String, start: Double
    var id: pid_t { pid }
}

final class Follow: ObservableObject {
    static let shared = Follow()
    @Published private(set) var list: [Followed] = []
    private var sources: [pid_t: DispatchSourceProcess] = [:]
    /// Message de fin, remplacé pendant les essais.
    var tell: (String) -> Void = { s in Toast.show("flag.checkered", s, seconds: 20) }

    /// « python3 calcul.py » plutôt que « python3 » seul.
    static func title(_ a: [String], or path: String) -> String {
        let first = ((a.first ?? path) as NSString).lastPathComponent, script = a.dropFirst().first { !$0.hasPrefix("-") }
        let s = [first, script.map { ($0 as NSString).lastPathComponent }].compactMap { $0 }.joined(separator: " ")
        return s.isEmpty ? tr("Programme") : String(s.prefix(60))
    }

    /// `start` : heure de départ lue avec la liste. Le numéro a pu passer à un autre programme depuis.
    @discardableResult func add(_ p: pid_t, start: Double? = nil) -> Bool {
        if list.contains(where: { $0.pid == p }) { Toast.show("eye", "Ce programme est déjà suivi", seconds: 3); return true }
        guard p > 0, let i = Programs.info(p), start == nil || i.start == start else {
            Toast.show("questionmark.circle", trFormat("Aucun programme en cours ne porte le numéro %d", Int(p))); return false
        }
        let x = Followed(pid: p, name: Self.title(Programs.arguments(p), or: Server.path(p)), start: i.start)
        let s = DispatchSource.makeProcessSource(identifier: p, eventMask: .exit, queue: .main)
        s.setEventHandler { [weak self] in self?.ended(x) }
        sources[p] = s
        list.append(x)
        s.resume()
        // Il a pu finir pendant l'installation, ou céder son numéro à un autre.
        if Programs.info(p)?.start != i.start { ended(x); return true }
        Toast.show("eye", trFormat("Bulle suit « %@ » et te préviendra à la fin", x.name), seconds: 3)
        return true
    }
    func remove(_ p: pid_t) {
        sources.removeValue(forKey: p)?.cancel()
        list.removeAll { $0.pid == p }
    }
    private func ended(_ x: Followed) {
        guard sources[x.pid] != nil else { return }
        remove(x.pid)
        // macOS ne donne le code de sortie qu'au programme qui a lancé celui-ci.
        tell(
            trFormat(
                "« %@ » a fini en %@. Code de sortie : inconnu, macOS le réserve au terminal qui l'a lancé.", x.name,
                Self.lasted(Date().timeIntervalSince1970 - x.start)))
    }

    static func lasted(_ seconds: Double) -> String {
        let s = Int(near: max(0, seconds))
        if seconds < 10 { return String(format: "%.1f s", max(0, seconds)).replacingOccurrences(of: ".", with: ",") }
        if s < 60 { return "\(s) s" }
        if s < 3600 { return "\(s / 60) min \(s % 60) s" }
        return s < 86_400 ? "\(s / 3600) h \(String(format: "%02d", s / 60 % 60))" : trFormat("%d j %d h", s / 86_400, s / 3600 % 24)
    }
}

/// Près de l'heure, seulement pendant un suivi : un anneau et le temps écoulé.
struct FollowPiece: View {
    @ObservedObject private var f = Follow.shared
    @ObservedObject private var status = Status.shared
    var body: some View {
        if let x = f.list.first {
            let long = status.now.timeIntervalSince1970 - x.start
            VStack(spacing: 1) {
                FollowRing(turn: long).frame(width: 17, height: 17)
                Text(verbatim: f.list.count > 1 ? "×\(f.list.count)" : Self.short(long)).font(.bulle(size: 8.5, weight: .semibold)).monospacedDigit()
                    .lineLimit(1).fixedSize()
            }
            .help(f.list.map { "\($0.name) : \(Follow.lasted(status.now.timeIntervalSince1970 - $0.start))" }.joined(separator: "\n"))
            .button(tr("Programmes suivis")) { FollowView.show() }
        }
    }
    static func short(_ s: Double) -> String { let m = Int(near: max(0, s)) / 60; return m < 1 ? "<1 min" : m < 60 ? "\(m) min" : "\(m / 60) h" }
}
/// L'anneau fait un tour par heure. Il avance avec l'horloge du dock, une fois par minute : rien ne tourne en continu.
struct FollowRing: View {
    let turn: Double
    var body: some View {
        ZStack {
            Circle().stroke(Look.ink.opacity(0.25), lineWidth: 2.6)
            Circle().trim(from: 0, to: max(0.04, (max(0, turn) / 3600).truncatingRemainder(dividingBy: 1))).stroke(
                Color.good, style: StrokeStyle(lineWidth: 2.6, lineCap: .round)
            ).rotationEffect(.degrees(-90))
        }.accessibilityHidden(true)
    }
}

/// Programmes de l'utilisateur, les plus gourmands d'abord.
final class FollowList: ObservableObject {
    struct Row: Identifiable, Equatable { let pid: pid_t, name: String, cpu: Double, start: Double; var id: pid_t { pid } }
    @Published private(set) var rows: [Row] = []
    @Published private(set) var busy = false
    @Published var filter = ""
    /// Outils connus pour durer, montrés en premier.
    static let long: Set<String> = [
        "python", "python3", "swiftc", "swift-build", "swift-frontend", "cargo", "rustc", "make", "ninja", "cmake", "node", "npm", "ffmpeg", "clang", "gcc",
        "java", "ruby", "rsync", "curl", "Rscript", "julia",
        "simpleFoam", "pimpleFoam", "icoFoam", "blockMesh", "snappyHexMesh", "octave", "latexmk", "pdflatex", "zip", "tar", "git"
    ]
    static func known(_ name: String) -> Bool {
        let n = name.split(separator: " ").first.map(String.init) ?? name
        return long.contains(n) || n.lowercased().hasPrefix("python") || n.hasSuffix("Foam")
    }
    #if DEBUG
    func sample(_ l: [(String, Double, Double)]) {
        rows = l.enumerated().map { Row(pid: pid_t(4000 + $0), name: $1.0, cpu: $1.1, start: Date().timeIntervalSince1970 - $1.2) }
    }
    #endif
    func load() {
        busy = true
        Machine.processes { [weak self] l in
            DispatchQueue.global(qos: .userInitiated).async {
                let me = getuid(), mine = getpid()
                let out = l.compactMap { p -> Row? in
                    let path = Server.path(p.id)
                    guard p.id != mine, !path.isEmpty, !Programs.system(path), let i = Programs.info(p.id), i.uid == me else { return nil }
                    // Les morceaux internes des apps ne sont pas des commandes : seule l'app elle-même est gardée.
                    // Les compilateurs rangés dans Xcode.app, eux, en sont.
                    let inner = !path.contains(".app/Contents/MacOS/") || path.components(separatedBy: ".app/").count > 2
                    if path.contains(".app/"), !path.contains(".app/Contents/Developer/"), inner { return nil }
                    return Row(pid: p.id, name: Follow.title(Programs.arguments(p.id), or: path), cpu: p.cpu, start: i.start)
                }.sorted { (Self.known($0.name) ? 0 : 1, -$0.cpu, $0.name) < (Self.known($1.name) ? 0 : 1, -$1.cpu, $1.name) }
                DispatchQueue.main.async {
                    self?.rows = out; self?.busy = false
                }
            }
        }
    }
}

struct FollowView: View {
    @ObservedObject private var f = Follow.shared
    @ObservedObject var l: FollowList
    static func show() {
        let l = FollowList()
        l.load()
        ToolWindow.show("Suivre un programme", CGSize(width: 580, height: 540)) { FollowView(l: l) }
    }
    var body: some View {
        let now = Date().timeIntervalSince1970, q = LauncherModel.fold(l.filter)
        let rows = l.rows.filter { r in !f.list.contains { $0.pid == r.pid } && (q.isEmpty || LauncherModel.fold(r.name).contains(q) || "\(r.pid)" == q) }
        VStack(alignment: .leading, spacing: 10) {
            ForEach(f.list) { x in
                HStack(spacing: 10) {
                    FollowRing(turn: now - x.start).frame(width: 18, height: 18)
                    Text(x.name).fontWeight(.medium).lineLimit(1)
                    Text(Follow.lasted(now - x.start)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    Spacer()
                    Button(tr("Ne plus suivre")) { f.remove(x.pid) }.accessibilityLabel(trFormat("Ne plus suivre %@", x.name))
                }.padding(9).tile(12, active: false)
            }
            HStack {
                TextField(tr("Filtrer"), text: $l.filter, prompt: Text(tr("Nom ou numéro du programme"))).textFieldStyle(.roundedBorder).labelsHidden()
                    .accessibilityLabel(tr("Filtrer"))
                Button(tr("Actualiser")) { l.load() }.disabled(l.busy)
            }
            ScrollView {
                LazyVStack(spacing: 5) {
                    ForEach(rows.prefix(200)) { r in
                        HStack(spacing: 10) {
                            Text(r.name).lineLimit(1).truncationMode(.middle)
                            Text(verbatim: "PID \(r.pid)").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                            Spacer()
                            Text(Follow.lasted(now - r.start)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                            Button(tr("Suivre")) { f.add(r.pid, start: r.start) }.accessibilityLabel(trFormat("Suivre %@, numéro %d", r.name, Int(r.pid)))
                        }.padding(.horizontal, 10).padding(.vertical, 6).tile(10)
                    }
                }
            }
            Text(
                tr(
                    "Bulle prévient à la fin et donne la durée. Pour avoir aussi le code de sortie, lance la commande avec « bulle --fini commande ». Depuis un terminal, « bulle suivre 1234 » suit un programme déjà lancé."
                )
            )
            .font(.caption).foregroundStyle(.secondary)
        }
    }
}
