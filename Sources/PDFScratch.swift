import AppKit

/// Copies provisoires de l'atelier PDF et du pont téléphone. Elles peuvent être privées : un contrat, une photo, un dossier compressé.
/// Leur nom porte le numéro du programme qui les a faites. Bulle efface les siennes en quittant, et au démarrage celles d'une Bulle
/// arrêtée brutalement. Rien d'autre n'est touché dans le dossier temporaire.
enum Scratch {
    enum Kind: String, CaseIterable { case studio = "atelier", bridge = "pont", inbox = "recu", copy = "copie" }
    static var folder = FileManager.default.temporaryDirectory
    private static let mine = ProcessInfo.processInfo.processIdentifier
    private static let lock = NSLock()
    /// Dossiers donnés par macOS pour écrire un fichier à côté de sa place : leur nom n'est pas de nous.
    private static var lent = Set<URL>()

    static func url(_ k: Kind, _ ending: String = "") -> URL { folder.appending(path: "bulle-\(k.rawValue)-\(mine)-\(UUID().uuidString)\(ending)") }
    static func lend(_ u: URL) { lock.withLock { _ = lent.insert(u) } }
    static func giveBack(_ u: URL) {
        try? FileManager.default.removeItem(at: u)
        lock.withLock { _ = lent.remove(u) }
    }

    /// Numéro du programme qui a créé ce fichier, seulement si le nom a exactement notre forme.
    static func owner(_ name: String) -> pid_t? {
        let form = /bulle-([a-z]+)-(\d{1,9})-[0-9A-F]{8}-[0-9A-F]{4}-[0-9A-F]{4}-[0-9A-F]{4}-[0-9A-F]{12}(\.pdf)?/
        guard let m = name.wholeMatch(of: form), Kind(rawValue: String(m.1)) != nil else { return nil }
        return pid_t(m.2)
    }
    /// Vrai si ce numéro est celui d'une Bulle en marche : macOS le redonne plus tard à un autre programme.
    static func alive(_ p: pid_t) -> Bool {
        var b = [CChar](repeating: 0, count: 4096)
        guard p > 0, proc_pidpath(p, &b, UInt32(b.count)) > 0 else { return false }
        return URL(fileURLWithPath: String(cString: b)).lastPathComponent == "Bulle"
    }
    private static func remove(_ dir: URL, _ gone: (pid_t) -> Bool) {
        for n in (try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? [] {
            if let p = owner(n), gone(p) { try? FileManager.default.removeItem(at: dir.appending(path: n)) }
        }
    }
    /// Au démarrage : ce qu'une Bulle qui ne tourne plus a laissé.
    static func sweep(_ dir: URL) { remove(dir) { $0 != mine && !alive($0) } }
    /// En quittant : le pont se ferme, puis tout ce que cette Bulle a créé s'en va.
    static func quit() {
        PhoneBridge.current?.stop()
        remove(folder) { $0 == mine }
        for u in lock.withLock({ lent }) { try? FileManager.default.removeItem(at: u) }
    }
    static func start() {
        Hooks.onQuit.append(quit)
        let dir = folder
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 15) { sweep(dir) }
    }
}
