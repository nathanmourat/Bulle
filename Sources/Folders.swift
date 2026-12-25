import AppKit
import SwiftUI

struct DockFolder: Identifiable, Equatable {
    let path: String
    let name: String
    let icon: NSImage
    var id: String { path }
    static func == (a: DockFolder, b: DockFolder) -> Bool { a.path == b.path }
}

struct FolderFile: Identifiable {
    let url: URL
    let date: Date
    let icon: NSImage
    var id: String { url.path }
}

final class FolderModel: ObservableObject {
    static let shared = FolderModel()
    @Published var folder: DockFolder?
    @Published var group: DockApp?               // le même panneau montre un dossier ou un groupe d'apps
    @Published var model = DockModel.shared
    private var watcher: DispatchSourceFileSystemObject?
    @Published var files: [FolderFile] = []
    @Published var total = 0
    @Published var loading = false
    @Published var denied = false
    @Published var shown = false
    var close: () -> Void = {}
    static let limit = 30

    /// Hors du fil principal : la première lecture attend la réponse à la demande d'autorisation de macOS.
    func load(_ f: DockFolder) {
        folder = f
        group = nil
        files = []
        total = 0
        denied = false
        loading = true
        watch(f.path)
        read(f)
    }

    func load(_ g: DockApp, _ m: DockModel) { stop(); folder = nil; model = m; group = g }
    func stop() { watcher?.cancel(); watcher = nil }

    /// Un fichier ajouté ou supprimé apparaît tout de suite.
    private func watch(_ path: String) {
        stop()
        let fd = Darwin.open(path, O_EVTONLY)
        guard fd >= 0 else { return }
        let w = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: .write, queue: .main)
        w.setEventHandler { [weak self] in if let self, let f = self.folder { self.read(f) } }
        w.setCancelHandler { Darwin.close(fd) }
        w.resume()
        watcher = w
    }

    private func read(_ f: DockFolder) {
        DispatchQueue.global(qos: .userInitiated).async {
            let keys: Set<URLResourceKey> = [.addedToDirectoryDateKey, .contentModificationDateKey]
            let found = try? FileManager.default.contentsOfDirectory(at: URL(fileURLWithPath: f.path), includingPropertiesForKeys: Array(keys), options: .skipsHiddenFiles)
            let dated = (found ?? []).map { url -> (URL, Date) in
                let v = try? url.resourceValues(forKeys: keys)
                return (url, max(v?.addedToDirectoryDate ?? .distantPast, v?.contentModificationDate ?? .distantPast))
            }
            let recent = dated.sorted { $0.1 > $1.1 }.prefix(Self.limit).map {
                FolderFile(url: $0.0, date: $0.1, icon: NSWorkspace.shared.icon(forFile: $0.0.path).fitted(30))
            }
            DispatchQueue.main.async {
                guard self.folder == f else { return }
                self.files = recent
                self.total = dated.count
                self.denied = found == nil
                self.loading = false
            }
        }
    }

    func open(_ url: URL) {
        NSWorkspace.shared.open(url)
        close()
    }
}

struct FolderView: View {
    static let size = CGSize(width: 340, height: 440)
    @ObservedObject var model = FolderModel.shared

    var body: some View {
        Group { if let g = model.group { groupView(g) } else { folderView } }
            .padding(16)
            .frame(width: Self.size.width, height: model.group == nil ? Self.size.height : nil, alignment: .top)
            .bulleGlass(RoundedRectangle(cornerRadius: 30, style: .continuous), tint: Look.panel)
            .scaleEffect(model.shown ? 1 : 0.88, anchor: .bottom)
            .opacity(model.shown ? 1 : 0)
            .padding(20)
            .frame(maxHeight: .infinity, alignment: Prefs.shared.edge == .bottom ? .bottom : .center)
    }

    private func groupView(_ g: DockApp) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(g.name).font(.system(size: 16, weight: .semibold)).lineLimit(1)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 4), spacing: 10) {
                ForEach(g.members) { a in
                    Button { model.close(); model.model.click(a) } label: {
                        VStack(spacing: 5) { IconImage(image: a.icon, size: 54); Text(a.name).font(.system(size: 11)).lineLimit(1) }.frame(maxWidth: .infinity)
                    }
                    .buttonStyle(PressStyle())
                    .contextMenu {
                        Button("Sortir du groupe") { model.close(); model.model.removeFromGroup(a) }
                        Button("Retirer du dock") { model.close(); model.model.setPinned(a.path, false) }
                    }
                }
            }
        }
    }

    private var folderView: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(model.folder?.name ?? "").font(.system(size: 16, weight: .semibold)).lineLimit(1)
                Spacer()
                Button("Ouvrir") { if let f = model.folder { model.open(URL(fileURLWithPath: f.path)) } }
                    .buttonStyle(PressStyle()).font(.system(size: 12, weight: .medium))
                    .padding(.horizontal, 12).padding(.vertical, 6).tile(12)
            }
            if model.files.isEmpty { message } else { list }
            if model.total > model.files.count {
                Text("Les \(model.files.count) plus récents sur \(model.total)").font(.system(size: 11)).opacity(0.7)
            }
        }
    }

    private var message: some View {
        VStack(spacing: 10) {
            if model.denied {
                Text("Bulle n'a pas accès à ce dossier.")
                Button("Ouvrir les réglages") { Run.settings("com.apple.preference.security?Privacy_FilesAndFolders"); model.close() }
                    .buttonStyle(PressStyle()).padding(.horizontal, 12).padding(.vertical, 6).tile(12)
            } else {
                Text(model.loading ? "Lecture du dossier…" : "Ce dossier est vide.")
            }
        }
        .font(.system(size: 13)).opacity(0.85)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var list: some View {
        ScrollView(showsIndicators: false) {
            VStack(spacing: 2) {
                ForEach(model.files) { f in
                    Button { model.open(f.url) } label: {
                        HStack(spacing: 10) {
                            Image(nsImage: f.icon).resizable().frame(width: 30, height: 30)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(f.url.lastPathComponent).font(.system(size: 13, weight: .medium)).lineLimit(1).truncationMode(.middle)
                                Text(f.date, format: .relative(presentation: .named)).font(.system(size: 11)).opacity(0.7)
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 6).padding(.vertical, 5)
                    }
                    .buttonStyle(PressStyle())
                    .onDrag { NSItemProvider(object: f.url as NSURL) }
                }
            }
        }
    }
}
