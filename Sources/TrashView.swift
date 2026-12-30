import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Les fichiers de la corbeille, montrés dans Bulle avec de quoi les ressortir.
/// Avec l'accès complet au disque, Bulle les lit elle-même. Sinon elle les demande au Finder, comme pour vider la corbeille.
final class TrashShelf: ObservableObject {
    static let shared = TrashShelf()
    enum State: Equatable { case reading, ready([URL]), refused }
    enum Outcome: Equatable { case done(URL), taken, gone, refused }
    @Published private(set) var state = State.reading
    @Published private(set) var busy = Set<URL>()
    /// Vrai si Bulle lit la corbeille sans passer par le Finder.
    private(set) var direct = false

    /// Remplacés pendant les essais : ni la vraie corbeille, ni le vrai Finder.
    static var folders: () -> [URL] = {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let disks = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: nil, options: .skipHiddenVolumes) ?? []
        return [home.appending(path: ".Trash"), home.appending(path: "Library/Mobile Documents/com~apple~CloudDocs/.Trash")]
            + disks.filter { $0.path.hasPrefix("/Volumes/") }.map { $0.appending(path: ".Trashes/\(getuid())") }
    }
    static var ask: (String, @escaping (NSAppleEventDescriptor?) -> Void) -> Void = { Run.script($0, then: $1) }

    // MARK: Lecture

    /// Le plus récemment jeté d'abord. Nil si macOS ferme la corbeille à Bulle.
    static func files(_ folders: [URL]) -> [URL]? {
        func read(_ d: URL) -> [URL]? { try? FileManager.default.contentsOfDirectory(at: d, includingPropertiesForKeys: [.addedToDirectoryDateKey], options: .skipsHiddenFiles) }
        guard let first = folders.first, let main = read(first) else { return nil }
        let all = main + folders.dropFirst().flatMap { read($0) ?? [] }
        return all.map { ($0, (try? $0.resourceValues(forKeys: [.addedToDirectoryDateKey]))?.addedToDirectoryDate ?? .distantPast) }.sorted { $0.1 > $1.1 }.map(\.0)
    }
    static let listing = "with timeout of 60 seconds\ntell application \"Finder\" to get URL of every item of trash\nend timeout"
    /// La réponse du Finder : une liste d'adresses, vide si la corbeille l'est.
    static func parse(_ d: NSAppleEventDescriptor?) -> [URL]? {
        guard let d, d.descriptorType == typeAEList else { return nil }
        return d.numberOfItems == 0 ? [] : (1...d.numberOfItems).compactMap { d.atIndex($0)?.stringValue.flatMap(URL.init(string:)) }
    }
    func load() {
        let folders = Self.folders()
        DispatchQueue.global(qos: .userInitiated).async {
            let l = Self.files(folders)
            DispatchQueue.main.async {
                self.direct = l != nil
                if let l { self.state = .ready(l) } else { Self.ask(Self.listing) { self.state = Self.parse($0).map { .ready($0) } ?? .refused } }
            }
        }
    }
    func forget() { state = .reading; busy = [] }

    // MARK: Reprise

    static func quoted(_ s: String) -> String { "\"" + s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\"" }
    /// Le Finder ne remplace jamais un fichier du même nom : il répond « pris ».
    static func taking(_ address: String, to dir: URL) -> String {
        """
        set dossier to (POSIX file \(quoted(dir.path))) as text
        with timeout of 3600 seconds
        tell application "Finder"
            set adresses to URL of every item of trash
            set rang to 0
            repeat with i from 1 to count of adresses
                if item i of adresses is \(quoted(address)) then set rang to i
            end repeat
            if rang is 0 then return "absent"
            set fichier to item rang of trash
            if exists item (name of fichier) of folder dossier then return "pris"
            move fichier to folder dossier
            return "fait"
        end tell
        end timeout
        """
    }
    func take(_ u: URL, to dir: URL, then: @escaping (Outcome) -> Void) {
        guard !busy.contains(u) else { return }
        busy.insert(u)
        let end: (Outcome) -> Void = { o in
            self.busy.remove(u)
            switch o { case .done, .gone: if case .ready(let l) = self.state { self.state = .ready(l.filter { $0 != u }) }; default: break }
            Trash.shared.refresh()
            then(o)
        }
        if direct {
            DispatchQueue.global(qos: .userInitiated).async {
                let there = (try? FileManager.default.attributesOfItem(atPath: u.path)) != nil       // sans suivre un raccourci cassé
                let new = there ? FileOps.move([u], to: dir).first : nil
                DispatchQueue.main.async { end(!there ? .gone : new.map { .done($0) } ?? .refused) }
            }
        } else {
            Self.ask(Self.taking(u.absoluteString, to: dir)) { d in
                switch d?.stringValue {
                case "fait": end(.done(dir.appending(path: u.lastPathComponent)))
                case "pris": end(.taken)
                case "absent": end(.gone)
                default: end(.refused)
                }
            }
        }
    }
}

struct TrashView: View {
    static func show() {
        TrashShelf.shared.load()         // la réponse arrive au tour suivant, après la fermeture d'une fenêtre déjà ouverte
        ToolWindow.show("Corbeille", CGSize(width: 520, height: 480), onClose: { TrashShelf.shared.forget() }) { TrashView() }
    }
    @ObservedObject private var shelf = TrashShelf.shared
    @StateObject private var query = Box("")
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            switch shelf.state {
            case .reading: center { ProgressView(); Text("Lecture de la corbeille…").foregroundStyle(.secondary) }
            case .refused: refused
            case .ready(let l) where l.isEmpty: center { Image(systemName: "trash").font(.largeTitle).foregroundStyle(.secondary); Text("La corbeille est vide") }
            case .ready(let l): list(l)
            }
            HStack {
                Button("Ouvrir dans le Finder") { Trash.shared.open() }
                Button("Actualiser") { shelf.load() }
                Spacer()
                if case .ready(let l) = shelf.state, !l.isEmpty { Button("Vider la corbeille…") { Trash.shared.empty { shelf.load() } } }
            }
        }
    }
    private func center<V: View>(@ViewBuilder _ v: () -> V) -> some View { VStack(spacing: 8) { v() }.frame(maxWidth: .infinity, maxHeight: .infinity) }
    private var refused: some View {
        center {
            Image(systemName: "lock").font(.largeTitle).foregroundStyle(.secondary)
            Text("macOS n'a pas laissé Bulle lire la corbeille").font(.headline)
            Text("Autorise Bulle à contrôler le Finder dans Réglages Système > Confidentialité et sécurité > Automatisation.").font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
            Button("Ouvrir les réglages") { Trash.settings() }
        }
    }
    @ViewBuilder private func list(_ all: [URL]) -> some View {
        let q = LauncherModel.fold(query.v), l = q.isEmpty ? all : all.filter { LauncherModel.fold($0.lastPathComponent).contains(q) }
        TextField("Chercher un fichier", text: $query.v).textFieldStyle(.roundedBorder)
        if l.isEmpty { center { Text("Aucun fichier de ce nom").foregroundStyle(.secondary) } } else {
            List(l, id: \.self) { u in
                HStack {
                    Image(nsImage: icon(u)).resizable().frame(width: 28, height: 28)
                    Text(u.lastPathComponent).lineLimit(1).truncationMode(.middle)
                    Spacer()
                    if shelf.busy.contains(u) { ProgressView().controlSize(.small) } else {
                        Button("Sur le bureau") { take(u, to: FileManager.default.homeDirectoryForCurrentUser.appending(path: "Desktop")) }
                        Button("Ailleurs…") { if let d = AskMore.folder("Choisis où remettre ce fichier") { take(u, to: d) } }
                    }
                }
            }.scrollContentBackground(.hidden)
        }
    }
    /// Sans accès au fichier, son icône vient de son extension.
    private func icon(_ u: URL) -> NSImage {
        shelf.direct ? NSWorkspace.shared.icon(forFile: u.path) : NSWorkspace.shared.icon(for: UTType(filenameExtension: u.pathExtension) ?? (u.hasDirectoryPath ? .folder : .data))
    }
    private func take(_ u: URL, to dir: URL) {
        shelf.take(u, to: dir) { o in
            switch o {
            case .done(let new): Toast.show("arrow.uturn.up", trWith("« {1} » est sorti de la corbeille", new.lastPathComponent), seconds: 8, button: "Montrer") { NSWorkspace.shared.activateFileViewerSelecting([new]) }
            case .taken: Toast.show("doc.on.doc", "Un fichier du même nom est déjà à cet endroit : choisis un autre dossier", seconds: 8)
            case .gone: Toast.show("trash", "Ce fichier n'est plus dans la corbeille")
            case .refused: Toast.show("lock", "macOS a refusé de sortir ce fichier : fais-le glisser depuis la corbeille du Finder", seconds: 10, button: "Ouvrir dans le Finder") { Trash.shared.open() }
            }
        }
    }
}
