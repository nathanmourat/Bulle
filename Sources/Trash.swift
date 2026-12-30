import AppKit

/// Corbeille. Le vidage passe par le Finder : lui seul couvre aussi iCloud et les disques externes.
final class Trash: ObservableObject {
    static let shared = Trash()
    @Published var full = false
    @Published private(set) var size: String?

    private static let home = FileManager.default.homeDirectoryForCurrentUser
    private static let folders = [home.appending(path: ".Trash"),
                                  home.appending(path: "Library/Mobile Documents/com~apple~CloudDocs/.Trash")]

    /// macOS interdit de lister la corbeille sans accès complet au disque, mais pas de lire la taille du dossier :
    /// sur APFS elle vaut 32 octets par élément, « . » et « .. » compris.
    func refresh() {
        let now = Self.folders.contains { folder in
            var s = stat()
            guard stat(folder.path, &s) == 0 else { return false }
            let hidden = FileManager.default.fileExists(atPath: folder.appending(path: ".DS_Store").path) ? 1 : 0
            return Int(s.st_size) / 32 - 2 - hidden > 0
        }
        if now != full { full = now; measure() }
    }

    /// Taille, si l'option est active et la corbeille lisible.
    func measure() {
        guard opt("trash.size"), full else { if size != nil { size = nil }; return }
        DispatchQueue.global(qos: .utility).async { let s = Tidy.trashSize(); DispatchQueue.main.async { if s != self.size { self.size = s } } }
    }

    func open() {
        NSWorkspace.shared.open(Self.folders[0], configuration: NSWorkspace.OpenConfiguration()) { _, error in
            guard error != nil else { return }
            Run.script("tell application \"Finder\"\nactivate\nopen trash\nreturn true\nend tell") { if $0 == nil { Self.refused() } }
        }
    }
    static func settings() { Run.settings("com.apple.preference.security?Privacy_Automation") }
    private static func refused() {
        if AskMore.confirm("Bulle n'a pas pu ouvrir la corbeille", "Autorise Bulle à contrôler le Finder dans Réglages Système > Confidentialité et sécurité > Automatisation.", ok: "Ouvrir les réglages") { settings() }
    }

    func add(_ urls: [URL]) {
        NSWorkspace.shared.recycle(urls) { _, error in
            DispatchQueue.main.async {
                self.refresh()
                if let error { Self.alert("Impossible de tout mettre à la corbeille", error.localizedDescription) }
            }
        }
    }

    func empty(then: @escaping () -> Void = {}) {
        Run.script("tell application \"Finder\" to count items of trash") { result in
            guard let count = result?.int32Value else {
                Self.alert("Bulle n'a pas pu demander au Finder de vider la corbeille",
                           "Autorise Bulle à contrôler le Finder dans Réglages Système > Confidentialité et sécurité > Automatisation.")
                return
            }
            guard count > 0 else { Self.alert("La corbeille est déjà vide", ""); return }
            let a = NSAlert()
            a.alertStyle = .warning
            a.messageText = count == 1 ? "Supprimer définitivement l'élément de la corbeille ?"
                                       : "Supprimer définitivement les \(count) éléments de la corbeille ?"
            a.informativeText = "Cette action est irréversible."
            let ok = a.addButton(withTitle: "Vider la corbeille")
            ok.hasDestructiveAction = true
            ok.keyEquivalent = ""                       // Entrée ne doit pas supprimer
            a.addButton(withTitle: "Annuler").keyEquivalent = "\u{1b}"
            NSApp.activate()
            guard a.runModal() == .alertFirstButtonReturn else { return }
            Run.script("with timeout of 3600 seconds\ntell application \"Finder\" to empty trash\nend timeout") { _ in self.refresh(); then() }
        }
    }

    private static func alert(_ title: String, _ text: String) {
        let a = NSAlert()
        a.messageText = tr(title)
        a.informativeText = tr(text)
        NSApp.activate()
        a.runModal()
    }
}
