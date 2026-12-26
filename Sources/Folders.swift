import AppKit
import QuickLookThumbnailing
import SwiftUI
import UniformTypeIdentifiers

struct DockFolder: Identifiable, Equatable {
    let path: String
    let name: String
    let icon: NSImage
    var id: String { path }
    static func == (a: DockFolder, b: DockFolder) -> Bool { a.path == b.path }
}

struct FolderFile: Identifiable, Equatable {
    let url: URL
    let date: Date
    var size = 0.0
    var tags: [String] = []
    var id: String { url.path }
}

final class FolderModel: ObservableObject {
    static let shared = FolderModel()
    @Published var folder: DockFolder?
    @Published var group: DockApp?               // le même panneau montre un dossier ou un groupe d'apps
    @Published var model = DockModel.shared
    private var watcher: DispatchSourceFileSystemObject?
    @Published private(set) var all: [FolderFile] = []
    @Published var here = ""                     // dossier affiché, qui peut être un sous-dossier
    @Published var query = ""
    @Published var picked: Set<String> = []
    @Published var cursor = -1
    @Published var loading = false
    @Published var denied = false
    @Published var shown = false
    var close: () -> Void = {}
    static let limit = 60

    var sort: Int { FolderSort.get(folder?.path ?? "", "sort") }
    var view: Int { FolderSort.get(folder?.path ?? "", "view") }
    var grouped: Int { FolderSort.get(folder?.path ?? "", "group") }
    func choose(_ k: String, _ v: Int) { objectWillChange.send(); FolderSort.set(folder?.path ?? "", k, v) }

    var matching: [FolderFile] {
        let q = LauncherModel.fold(query)
        return FolderSort.sorted(q.isEmpty ? all : all.filter { LauncherModel.fold($0.url.lastPathComponent).contains(q) }, sort)
    }
    var files: [FolderFile] { Array(matching.prefix(Self.limit)) }

    /// Hors du fil principal : la première lecture attend la réponse à la demande d'autorisation de macOS.
    func load(_ f: DockFolder) {
        folder = f
        group = nil
        FolderWatch.shared.seen(f.path)
        go(f.path)
    }
    func go(_ path: String) {
        here = path; all = []; query = ""; picked = []; cursor = -1
        denied = false
        loading = true
        if path.hasPrefix("/") { watch(path) } else { stop() }
        read(path)
    }

    func load(_ g: DockApp, _ m: DockModel) { stop(); folder = nil; model = m; group = g }
    func stop() { watcher?.cancel(); watcher = nil }

    /// Un fichier ajouté ou supprimé apparaît tout de suite.
    private func watch(_ path: String) {
        stop()
        let fd = Darwin.open(path, O_EVTONLY)
        guard fd >= 0 else { return }
        let w = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: .write, queue: .main)
        w.setEventHandler { [weak self] in if let self { self.read(self.here) } }
        w.setCancelHandler { Darwin.close(fd) }
        w.resume()
        watcher = w
    }
    func reload() { read(here) }

    private func read(_ path: String) {
        DispatchQueue.global(qos: .userInitiated).async {
            let keys: Set<URLResourceKey> = [.addedToDirectoryDateKey, .contentModificationDateKey, .fileSizeKey, .tagNamesKey]
            let found = SmartFolder.parts(path).map { SmartFolder.files($0.query) } ?? (try? FileManager.default.contentsOfDirectory(at: URL(fileURLWithPath: path), includingPropertiesForKeys: Array(keys), options: .skipsHiddenFiles))
            let list = (found ?? []).map { url -> FolderFile in
                let v = try? url.resourceValues(forKeys: keys)
                return FolderFile(url: url, date: max(v?.addedToDirectoryDate ?? .distantPast, v?.contentModificationDate ?? .distantPast), size: Double(v?.fileSize ?? 0), tags: v?.tagNames ?? [])
            }
            DispatchQueue.main.async {
                guard self.here == path else { return }
                if self.all != list { self.all = list }
                self.denied = found == nil
                self.loading = false
            }
        }
    }

    func open(_ url: URL) {
        if url.hasDirectoryPath, !NSWorkspace.shared.isFilePackage(atPath: url.path) { withAnimation(Motion.spring(0.25)) { go(url.path(percentEncoded: false).trimmingSuffix("/")) }; return }
        NSWorkspace.shared.open(url)
        close()
    }
    func click(_ f: FolderFile, _ e: NSEvent) {
        let i = files.firstIndex(of: f) ?? 0
        if e.modifierFlags.contains(.command) { if picked.contains(f.id) { picked.remove(f.id) } else { picked.insert(f.id) }; cursor = i }
        else if e.modifierFlags.contains(.shift), files.indices.contains(cursor) { picked.formUnion(files[min(cursor, i)...max(cursor, i)].map(\.id)) }
        else { open(f.url) }
    }
    func chosen(_ f: FolderFile) -> [URL] { picked.contains(f.id) ? files.filter { picked.contains($0.id) }.map(\.url) : [f.url] }
    func move(_ d: Int, extend: Bool) {
        guard !files.isEmpty else { return }
        cursor = min(max(cursor + d, 0), files.count - 1)
        if extend { picked.insert(files[cursor].id) } else { picked = [files[cursor].id] }
    }
    var selection: [URL] { files.filter { picked.contains($0.id) }.map(\.url) }
    func newFolder() {
        guard here.hasPrefix("/") else { return }
        guard let n = Ask.text("Nom du nouveau dossier", "Dans « \((here as NSString).lastPathComponent) ».", "Nouveau dossier"), !n.contains("/") else { return }
        do { try FileManager.default.createDirectory(at: FileOps.free(URL(fileURLWithPath: here), n), withIntermediateDirectories: false) } catch { Toast.show("xmark.octagon", "Dossier non créé") }
    }
    /// Chemin depuis le dossier du dock.
    var trail: [(name: String, path: String)] {
        guard here.hasPrefix("/"), let root = folder?.path, here.hasPrefix(root), here != root else { return [] }
        var p = root, out = [(name: folder?.name ?? "", path: root)]
        for c in here.dropFirst(root.count).split(separator: "/") { p += "/" + c; out.append((String(c), p)) }
        return out
    }
}

/// Icône, ou vraie vignette pour les images, PDF et vidéos.
struct FileThumb: View {
    var url: URL
    var size: CGFloat
    @StateObject private var image = Box<NSImage?>(nil)
    @StateObject private var over = Box(false)
    private static let cache: NSCache<NSString, NSImage> = { let c = NSCache<NSString, NSImage>(); c.countLimit = 300; return c }()
    var body: some View {
        ZStack {
            if let i = image.v { Image(nsImage: i).resizable().scaledToFit() } else { Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable() }
            if over.v, opt("folder.play"), Widgets.isMovie(url) { MovieView(url: url).clipShape(.rect(cornerRadius: 4)) }
        }
        .frame(width: size, height: size)
        .onHover { over.v = $0 }
        .task(id: url) {
            guard let t = UTType(filenameExtension: url.pathExtension), t.conforms(to: .image) || t.conforms(to: .pdf) || t.conforms(to: .movie) else { return }
            let k = "\(url.path)|\(Int(size))" as NSString
            if let c = Self.cache.object(forKey: k) { image.v = c; return }
            guard let r = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: .init(fileAt: url, size: CGSize(width: size, height: size), scale: 2, representationTypes: .thumbnail)) else { return }
            Self.cache.setObject(r.nsImage, forKey: k); image.v = r.nsImage
        }
    }
}
private struct MovieView: NSViewRepresentable {
    var url: URL
    func makeNSView(context: Context) -> PictureView { let v = PictureView(frame: .zero); v.loadMovie(url, speed: 1); v.play(true); return v }
    func updateNSView(_ v: PictureView, context: Context) {}
    static func dismantleNSView(_ v: PictureView, coordinator: ()) { v.load(nil, pixels: 0) }
}

struct FolderView: View {
    static let size = CGSize(width: 360, height: 470)
    @ObservedObject var model = FolderModel.shared
    @FocusState private var typing: Bool

    var body: some View {
        Group { if let g = model.group { groupView(g) } else { folderView } }
            .padding(16)
            .frame(width: Self.size.width, height: model.group == nil ? Self.size.height : nil, alignment: .top)
            .bulleGlass(RoundedRectangle(cornerRadius: 30, style: .continuous), tint: Look.panel)
            .scaleEffect(model.shown ? 1 : 0.88, anchor: .bottom)
            .opacity(model.shown ? 1 : 0)
            .padding(20)
            .frame(maxHeight: .infinity, alignment: Prefs.shared.edge == .bottom ? .bottom : .center)
            .onChange(of: model.shown) { _, on in typing = on && model.group == nil }
    }

    private func groupView(_ g: DockApp) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(g.name).font(.bulle(size: 16, weight: .semibold)).lineLimit(1)
                Spacer()
                small("play.fill", "Tout ouvrir") { model.close(); g.members.forEach { a in model.model.open(a.path, id: a.running ? nil : a.id) } }
                if g.running { small("xmark", "Tout quitter") { model.close(); model.model.instances(g).forEach { $0.terminate() } } }
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 4), spacing: 10) {
                ForEach(g.members) { a in
                    Button { model.close(); model.model.click(a) } label: {
                        VStack(spacing: 5) { IconImage(image: a.icon, size: 54); Text(a.name).font(.bulle(size: 11)).lineLimit(1) }.frame(maxWidth: .infinity)
                    }
                    .buttonStyle(PressStyle())
                    .contextMenu {
                        if g.id != "group:plus" { Button("Sortir du groupe") { model.close(); model.model.removeFromGroup(a) } }
                        Button("Retirer du dock") { model.close(); model.model.setPinned(a.path, false) }
                    }
                }
            }
        }
    }
    private func small(_ s: String, _ name: String, _ run: @escaping () -> Void) -> some View {
        Button(action: run) { Image(systemName: s).font(.bulle(size: 12, weight: .semibold)).frame(width: 28, height: 28).tile(14) }.buttonStyle(PressStyle()).help(tr(name)).accessibilityLabel(
            tr(name))
    }

    private var folderView: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 7) {
                if let up = model.trail.dropLast().last { small("chevron.left", "Dossier précédent") { withAnimation(Motion.spring(0.25)) { model.go(up.path) } } }
                Text(model.trail.last?.name ?? model.folder?.name ?? "").font(.bulle(size: 16, weight: .semibold)).lineLimit(1)
                Spacer()
                if model.here.hasPrefix("/") { small("folder.badge.plus", "Nouveau dossier") { model.newFolder() } }
                small("ellipsis", "Affichage") { options() }
                if model.here.hasPrefix("/") { small("arrow.up.forward", "Ouvrir dans le Finder") { NSWorkspace.shared.open(URL(fileURLWithPath: model.here)); model.close() } }
            }
            if model.trail.count > 1 {
                HStack(spacing: 3) {
                    ForEach(model.trail, id: \.path) { t in
                        Button(t.name) { model.go(t.path) }.buttonStyle(.plain).lineLimit(1); if t.path != model.here { Image(systemName: "chevron.right").font(.bulle(size: 8)) }
                    }
                }.font(.bulle(size: 11)).opacity(0.8)
            }
            let fav = optL("folder.favorites").map { ($0 as NSString).expandingTildeInPath }.filter { FileManager.default.fileExists(atPath: $0) }
            if !fav.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(fav, id: \.self) { p in
                            Button(FileManager.default.displayName(atPath: p)) { model.go(p) }.buttonStyle(PressStyle()).font(.bulle(size: 11, weight: .medium)).padding(.horizontal, 9).padding(
                                .vertical, 4
                            ).tile(10, active: p == model.here)
                        }
                    }
                }
            }
            TextField(tr("Rechercher dans ce dossier"), text: $model.query).textFieldStyle(.plain).font(.bulle(size: 13)).focused($typing).padding(.horizontal, 11).padding(.vertical, 7).tile(12)
                .onKeyPress(phases: .down) { key($0) }
            if model.files.isEmpty { message } else { content }
            if model.all.count > model.files.count {
                Text(model.query.isEmpty ? "Les \(model.files.count) premiers sur \(model.all.count)" : "\(model.matching.count) trouvés sur \(model.all.count)").font(.bulle(size: 11)).opacity(0.7)
            }
        }
        .onDrop(of: [.fileURL], isTargeted: nil) { p in
            guard model.here.hasPrefix("/") else { return false }
            loadURLs(p) { FileOps.move($0, to: URL(fileURLWithPath: model.here), copy: NSEvent.modifierFlags.contains(.option)) }
            return true
        }
    }

    private func key(_ k: KeyPress) -> KeyPress.Result {
        switch k.key {
        case .downArrow: model.move(1, extend: k.modifiers.contains(.shift)); return .handled
        case .upArrow: model.move(-1, extend: k.modifiers.contains(.shift)); return .handled
        case .return:
            if model.selection.isEmpty, let f = model.files.first {
                model.open(f.url)
            } else if model.selection.count == 1 {
                model.open(model.selection[0])
            } else {
                model.selection.forEach { NSWorkspace.shared.open($0) }; model.close()
            }; return .handled
        case .space where model.query.isEmpty && !model.selection.isEmpty: QuickLook.shared.show(model.selection[0]); return .handled
        case .delete where model.query.isEmpty && model.trail.count > 1: model.go(model.trail[model.trail.count - 2].path); return .handled
        case "a" where k.modifiers.contains(.command) && model.query.isEmpty: model.picked = Set(model.files.map(\.id)); return .handled
        default: return .ignored
        }
    }

    private func options() {
        let m = Pop()
        for (i, n) in ["Liste", "Grille", "Éventail"].enumerated() { m.add(n, model.view == i) { model.choose("view", i) } }
        m.line()
        for (i, n) in FolderSort.names.enumerated() { m.add("Trier : \(n.lowercased())", model.sort == i) { model.choose("sort", i) } }
        m.line()
        for (i, n) in ["Sans groupe", "Par jour", "Par type"].enumerated() { m.add(n, model.grouped == i) { model.choose("group", i) } }
        if let f = model.folder { m.line(); m.sub("Icône du dossier") { FolderLook.menu($0, f.path) } }
        if model.here.hasPrefix("/") { m.add("Ouvrir dans le Terminal") { FileOps.terminal(URL(fileURLWithPath: model.here)); model.close() } }
        m.popUp()
    }

    private var message: some View {
        VStack(spacing: 10) {
            if model.denied {
                Text("Bulle n'a pas accès à ce dossier.")
                Button("Ouvrir les réglages") { Run.settings("com.apple.preference.security?Privacy_FilesAndFolders"); model.close() }
                    .buttonStyle(PressStyle()).padding(.horizontal, 12).padding(.vertical, 6).tile(12)
            } else {
                Text(model.loading ? "Lecture du dossier…" : model.query.isEmpty ? "Ce dossier est vide." : "Aucun fichier de ce nom.")
            }
        }
        .font(.bulle(size: 13)).opacity(0.85)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var sections: [(String, [FolderFile])] {
        guard model.grouped > 0 else { return [("", model.files)] }
        let c = Calendar.current
        func key(_ f: FolderFile) -> String { model.grouped == 2 ? FileOps.kind(f.url) : c.isDateInToday(f.date) ? "Aujourd'hui" : c.isDateInYesterday(f.date) ? "Hier" : f.date.formatted(.dateTime.day().month(.wide).year()) }
        var order: [String] = [], d: [String: [FolderFile]] = [:]
        for f in model.files { let k = key(f); if d[k] == nil { order.append(k) }; d[k, default: []].append(f) }
        return order.map { ($0, d[$0]!) }
    }

    @ViewBuilder private var content: some View {
        if model.view == 2 { fan } else {
            ScrollViewReader { r in
                ScrollView(showsIndicators: false) {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        ForEach(sections, id: \.0) { s in
                            if !s.0.isEmpty { Text(s.0).font(.bulle(size: 11, weight: .semibold)).opacity(0.7).padding(.top, 6) }
                            if model.view == 1 { LazyVGrid(columns: [GridItem(.adaptive(minimum: optN("folder.size") + 40))], spacing: 8) { ForEach(s.1) { cell($0) } } } else { ForEach(s.1) { row($0) } }
                        }
                    }
                }
                .onChange(of: model.cursor) { _, i in if model.files.indices.contains(i) { r.scrollTo(model.files[i].id) } }
            }
        }
    }
    private func touch(_ f: FolderFile) -> some View {
        FileTouch(urls: { model.chosen(f) }, click: { model.click(f, $0) }, menu: { let m = Pop(); FileActions.fill(m, model.chosen(f)) { model.reload() }; return m })
            .accessibilityElement().accessibilityLabel(f.url.lastPathComponent).accessibilityAddTraits(.isButton).accessibilityAction { model.open(f.url) }
    }
    private func dots(_ f: FolderFile) -> some View { HStack(spacing: 2) { ForEach(f.tags.compactMap { FileOps.tags.firstIndex(of: $0) }, id: \.self) { Circle().fill(FileOps.tagColors[$0]).frame(width: 7, height: 7) } } }

    private func row(_ f: FolderFile) -> some View {
        HStack(spacing: 10) {
            FileThumb(url: f.url, size: optN("folder.size"))
            VStack(alignment: .leading, spacing: 1) {
                Text(f.url.lastPathComponent).font(.bulle(size: 13, weight: .medium)).lineLimit(1).truncationMode(.middle)
                Text(f.date, format: .relative(presentation: .named)).font(.bulle(size: 11)).opacity(0.7)
            }
            Spacer(minLength: 0)
            dots(f)
            if f.url.hasDirectoryPath { Image(systemName: "chevron.right").font(.bulle(size: 10)).opacity(0.6) }
        }
        .padding(.horizontal, 6).padding(.vertical, 5)
        .background(model.picked.contains(f.id) ? Color.accentColor.opacity(0.55) : .clear, in: .rect(cornerRadius: 9))
        .overlay { touch(f) }
    }
    private func cell(_ f: FolderFile) -> some View {
        VStack(spacing: 4) { FileThumb(url: f.url, size: optN("folder.size") + 16); Text(f.url.lastPathComponent).font(.bulle(size: 10.5)).lineLimit(2).multilineTextAlignment(.center); dots(f) }
            .padding(5).frame(maxWidth: .infinity)
            .background(model.picked.contains(f.id) ? Color.accentColor.opacity(0.55) : .clear, in: .rect(cornerRadius: 9))
            .overlay { touch(f) }
    }
    private var fan: some View {
        let l = Array(model.files.prefix(8).enumerated())
        return VStack(alignment: .leading, spacing: 3) { ForEach(l.reversed(), id: \.element.id) { i, f in
            HStack { FileThumb(url: f.url, size: 36); Text(f.url.lastPathComponent).font(.bulle(size: 12.5, weight: .medium)).lineLimit(1).truncationMode(.middle).padding(.horizontal, 9).padding(.vertical, 3).tile(9) }
                .overlay { touch(f) }.rotationEffect(.degrees(Double(i) * 1.3), anchor: .leading).offset(x: pow(Double(i), 1.6) * 2.2)
        } }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading).clipped()
    }
}
