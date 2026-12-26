import AppKit
import CryptoKit
import Security
import SwiftUI

// MARK: - Mise à jour à l'essai

/// Après une mise à jour, un petit programme extérieur surveille la nouvelle Bulle.
/// Si elle s'arrête trois fois avant d'avoir tenu vingt secondes, il remet la version d'avant.
enum Trial {
    private static let flag = Store.folder.appending(path: "version-a-l-essai")
    static var running: Bool { FileManager.default.fileExists(atPath: flag.path) }

    /// $1 ancien processus, $2 app, $3 version gardée, $4 témoin, $5 nombre d'essais, $6 secondes d'attente par essai.
    static let script = """
    while kill -0 "$1" 2>/dev/null; do sleep 0.2; done
    n=0
    while [ "$n" -lt "$5" ]; do
      n=$((n + 1))
      /usr/bin/open "$2" || true
      s=0; seen=0
      while [ "$s" -lt "$6" ]; do
        sleep 1; s=$((s + 1))
        [ -e "$4" ] || exit 0
        if /usr/bin/pgrep -f "$2/Contents/MacOS/" >/dev/null; then seen=1
        elif [ "$seen" = 1 ] || [ "$s" -ge 8 ]; then break; fi
      done
      if /usr/bin/pgrep -f "$2/Contents/MacOS/" >/dev/null; then rm -f "$4"; exit 0; fi
    done
    [ -d "$3" ] || exit 1
    rm -rf "$2.retour"
    /usr/bin/ditto "$3" "$2.retour" || exit 1
    mv "$2" "$2.panne" && mv "$2.retour" "$2" && rm -rf "$2.panne"
    rm -f "$4"
    /usr/bin/open "$2" --args --retour
    """

    /// Lance la surveillance ; à appeler juste avant de quitter l'ancienne version.
    static func watch(old: URL) -> Bool {
        guard FileManager.default.createFile(atPath: flag.path, contents: Data(Versions.now.utf8)) else { return false }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", script, "bulle-essai", "\(ProcessInfo.processInfo.processIdentifier)", Bundle.main.bundlePath, old.path, flag.path, "3", "60"]
        if (try? p.run()) != nil { return true }
        end()
        return false
    }
    static func end() { try? FileManager.default.removeItem(at: flag) }

    /// Au lancement : la nouvelle version est acceptée après vingt secondes, ou si tu la quittes toi-même.
    static func start() {
        if CommandLine.arguments.contains("--retour") {
            let bad = UserDefaults.standard.string(forKey: "versionEssayee") ?? ""
            UserDefaults.standard.set(bad, forKey: "versionIgnoree")
            Journal.note("Mise à jour", "Bulle \(bad) s'arrêtait au démarrage : retour à la \(Versions.now)")
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                Toast.show("arrow.uturn.backward.circle", "La nouvelle version ne démarrait pas : Bulle est revenue à la précédente", seconds: 15)
            }
        }
        guard running else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 20) { end(); Watchdog.start() }
        Hooks.onQuit.append(end)
    }
}

// MARK: - Changement de clé de signature

/// Une version signée par l'ancienne clé annonce la suivante : son empreinte est dans son Info.plist, donc protégée par la signature.
enum KeyChange {
    static let key = "BulleClesSuivantes"
    static func print(_ certificate: Data) -> String { SHA256.hash(data: certificate).map { String(format: "%02x", $0) }.joined() }
    /// Vrai si la copie est signée par la même clé, ou par une clé annoncée par cette Bulle.
    static func accepts(_ new: Data, current: Data, announced: [String]) -> Bool { new == current || announced.map { $0.lowercased() }.contains(print(new)) }
    static var announced: [String] { Bundle.main.object(forInfoDictionaryKey: key) as? [String] ?? [] }
}

// MARK: - Santé de Bulle : mémoire et processeur suivis sur une semaine

struct HealthPoint: Codable, Equatable { var t = 0.0, memory = 0.0, cpu = 0.0, start = 0.0 }

final class Health: Stored<HealthPoint> {
    static let shared = Health("sante", like: HealthPoint())
    private let start = Date().timeIntervalSince1970
    private var last: (at: Double, cpu: Double)?

    /// Un point toutes les dix minutes, une semaine gardée.
    func minute() {
        let now = Date().timeIntervalSince1970
        guard now - (last?.at ?? 0) >= 595 else { return }
        let u = Cost.usage
        defer { last = (now, u.cpu) }
        guard let l = last else { return }
        let p = HealthPoint(t: now, memory: (u.memory / 1_048_576).rounded(), cpu: ((u.cpu - l.cpu) / (now - l.at) * 1000).rounded() / 10, start: start)
        list = list.filter { now - $0.t < 7 * 86_400 } + [p]
        if let g = Self.growth(list.filter { $0.start == start }), g > 60 {
            Journal.note("Mémoire", "elle monte de \(Int(g)) Mo par jour : signale-le avec « Santé de Bulle »")
        }
    }
    /// Mégaoctets gagnés par jour, mesurés après la première heure. Rien avant six heures : trop court pour conclure.
    static func growth(_ l: [HealthPoint]) -> Double? {
        guard let first = l.first?.t else { return nil }
        let l = l.filter { $0.t - first > 3600 }
        guard let a = l.first, let z = l.last, z.t - a.t >= 6 * 3600 else { return nil }
        let x = l.map { ($0.t - a.t) / 86_400 }, y = l.map(\.memory), n = Double(l.count)
        let mx = x.reduce(0, +) / n, my = y.reduce(0, +) / n
        let top = zip(x, y).reduce(0.0) { $0 + ($1.0 - mx) * ($1.1 - my) }, low = x.reduce(0.0) { $0 + ($1 - mx) * ($1 - mx) }
        return low > 0 ? top / low : nil
    }
    static var verdict: String {
        let l = shared.list
        guard let z = l.last else { return "La première mesure arrive vingt minutes après l'ouverture de Bulle." }
        let now = l.filter { $0.start == z.start }
        guard let g = growth(now) else { return "Il faut au moins sept heures sans relancer Bulle pour savoir si sa mémoire monte." }
        let hours = Int((z.t - (now.first?.t ?? z.t)) / 3600)
        return abs(g) < 25 ? "Mémoire stable sur \(hours) h." : "Mémoire \(g > 0 ? "en hausse" : "en baisse") de \(Int(abs(g))) Mo par jour, mesurée sur \(hours) h."
    }
    static func show() { ToolWindow.show("Santé de Bulle", CGSize(width: 560, height: 420)) { HealthView() } }
}

struct HealthView: View {
    @ObservedObject private var h = Health.shared
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(tr("Mémoire, sur une semaine")).font(.bulle(size: 13, weight: .semibold))
            if h.list.count > 1 {
                Curve(values: h.list.map(\.memory), color: .cyan, slots: h.list.count - 1).frame(height: 110)
                Text(tr("Processeur, en % d'un cœur")).font(.bulle(size: 13, weight: .semibold))
                Curve(values: h.list.map(\.cpu), color: .orange, slots: h.list.count - 1).frame(height: 80)
                let m = h.list.map(\.memory)
                Text("De \(Int(m.min() ?? 0)) à \(Int(m.max() ?? 0)) Mo, \(Int(m.last ?? 0)) Mo maintenant").foregroundStyle(.secondary)
            }
            Text(tr(Health.verdict))
            Spacer(minLength: 0)
            Button(tr("Copier le rapport")) { Clipboard.shared.copy(Doctor.report() + "\n" + Health.verdict); Toast.show("doc.on.doc", "Copié", seconds: 1.5) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - Copie protégée de la clé de signature

/// Sans cette clé, plus aucune mise à jour de Bulle ne peut être acceptée par les Bulle déjà installées.
/// La copie est une image disque chiffrée en AES-256 : elle peut aller sur une clé USB ou un autre disque.
enum KeyBackup {
    static let folder = Store.folder.appending(path: "signature")
    static var present: Bool { FileManager.default.fileExists(atPath: folder.appending(path: "bulle.keychain-db").path) }

    /// Lance hdiutil avec le mot de passe sur son entrée, jamais dans ses arguments.
    private static func hdiutil(_ args: [String], _ password: String) -> Bool {
        let p = Process(), i = Pipe()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/hdiutil")
        p.arguments = args
        p.standardInput = i
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return false }
        i.fileHandleForWriting.write(Data(password.utf8))
        try? i.fileHandleForWriting.close()
        p.waitUntilExit()
        return p.terminationStatus == 0
    }
    /// Fabrique la copie, puis la rouvre pour comparer chaque fichier. Renvoie la raison d'un échec.
    static func make(_ from: URL, to: URL, _ password: String) -> String? {
        let fm = FileManager.default, tmp = fm.temporaryDirectory.appending(path: "bulle-cle-\(UUID().uuidString)")
        let image = tmp.appending(path: "cle.dmg"), mount = tmp.appending(path: "vue")
        defer { try? fm.removeItem(at: tmp) }
        guard (try? fm.createDirectory(at: mount, withIntermediateDirectories: true)) != nil,
              hdiutil(["create", "-encryption", "AES-256", "-stdinpass", "-srcfolder", from.path, "-volname", "Clé de Bulle", "-format", "UDZO", image.path], password) else { return "La copie n'a pas pu être créée" }
        guard hdiutil(["attach", "-stdinpass", "-readonly", "-nobrowse", "-mountpoint", mount.path, image.path], password) else { return "La copie créée ne s'ouvre pas" }
        let names = (try? fm.contentsOfDirectory(atPath: from.path))?.filter { !$0.hasPrefix(".") } ?? []
        let good = !names.isEmpty && names.allSatisfy { fm.contentsEqual(atPath: from.appending(path: $0).path, andPath: mount.appending(path: $0).path) }
        _ = hdiutil(["detach", mount.path], "")
        guard good else { return "La copie créée n'est pas identique" }
        do { if fm.fileExists(atPath: to.path) { _ = try fm.replaceItemAt(to, withItemAt: image) } else { try fm.moveItem(at: image, to: to) } } catch { return "Impossible d'écrire à cet endroit" }
        return nil
    }
    static func ask() {
        guard present else { Toast.show("key.slash", "La clé de signature n'est pas sur ce Mac"); return }
        let a = NSAlert(), one = NSSecureTextField(frame: NSRect(x: 0, y: 32, width: 280, height: 24)), two = NSSecureTextField(frame: NSRect(x: 0, y: 0, width: 280, height: 24))
        one.placeholderString = tr("Mot de passe, 10 caractères au moins"); two.placeholderString = tr("Le même, pour vérifier")
        let box = NSView(frame: NSRect(x: 0, y: 0, width: 280, height: 56))
        box.addSubview(one); box.addSubview(two); one.nextKeyView = two
        a.messageText = tr("Choisis un mot de passe pour la copie de la clé")
        a.informativeText = tr("Note-le ailleurs que sur ce Mac : sans lui, la copie ne s'ouvre pas, et personne ne peut le retrouver.")
        a.accessoryView = box
        a.addButton(withTitle: tr("Choisir l'endroit…")); a.addButton(withTitle: tr("Annuler"))
        a.window.initialFirstResponder = one
        NSApp.activate()
        guard a.runModal() == .alertFirstButtonReturn else { return }
        let pass = one.stringValue
        guard pass.count >= 10, pass == two.stringValue else { Toast.show("xmark.octagon", pass.count < 10 ? "Mot de passe trop court : rien n'est copié" : "Les deux mots de passe sont différents : rien n'est copié", seconds: 8); return }
        guard let to = AskMore.save("Clé de Bulle.dmg") else { return }
        Toast.show("key", "Copie de la clé en cours…")
        DispatchQueue.global(qos: .userInitiated).async {
            let why = make(folder, to: to, pass)
            DispatchQueue.main.async {
                if why == nil { UserDefaults.standard.set(Date(), forKey: "cleCopiee") }
                Toast.show(why == nil ? "key.fill" : "xmark.octagon", why ?? "Clé copiée et vérifiée. Garde ce fichier hors de ce Mac.", seconds: 10)
            }
        }
    }
}
