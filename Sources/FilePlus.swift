import AppKit
import CryptoKit
import PDFKit
import SwiftUI
import UniformTypeIdentifiers

let folderOptions = OptGroup(name: "Dossiers et étagère", symbol: "folder", list: [
    pick("folder.view", "Affichage d'un dossier", "Chaque dossier garde ensuite son propre choix.", ["Liste", "Grille", "Éventail"]),
    num("folder.size", "Taille des vignettes", "", 30, 22...72, 2, "pt"),
    pick("folder.sort", "Tri", "", FolderSort.names),
    pick("folder.group", "Grouper", "", ["Non", "Par jour", "Par type"]),
    rows("folder.favorites", "Dossiers favoris", "Un chemin par ligne, affichés en haut du panneau.", "~/Downloads\n~/Documents"),
    tog("folder.latest", "Montrer le dernier fichier sur l'icône du dossier", then: { FolderWatch.shared.update() }),
    tog("folder.count", "Nombre de fichiers sur l'icône", then: { FolderWatch.shared.update() }),
    tog("folder.new", "Pastille quand un fichier arrive", "Elle part quand tu ouvres le dossier.", then: { FolderWatch.shared.update() }),
    tog("folder.play", "Lire les vidéos au survol, sans le son", "", true),
    tog("shelf.keep", "Étagère gardée après un redémarrage", then: { Shelves.shared.saveSoon() }),
    tog("shelf.shake", "Étagère seulement en secouant le fichier", "Sinon, elle s'ouvre dès qu'un fichier est glissé."),
    tog("shelf.night", "Vider l'étagère chaque soir à 23 h", "Les fichiers restent à leur place d'origine : seule la liste est vidée."),
    tog("trash.size", "Taille de la corbeille au survol", "Demande l'accès complet au disque, que macOS réserve aux apps que tu choisis."),
])

enum FolderSort {
    static let names = ["Plus récents", "Nom", "Taille", "Type"]
    static func sorted(_ l: [FolderFile], _ s: Int) -> [FolderFile] {
        switch s {
        case 1: l.sorted { $0.url.lastPathComponent.localizedStandardCompare($1.url.lastPathComponent) == .orderedAscending }
        case 2: l.sorted { $0.size > $1.size }
        case 3: l.sorted { ($0.url.pathExtension.lowercased(), $1.date) < ($1.url.pathExtension.lowercased(), $0.date) }
        default: l.sorted { $0.date > $1.date }
        }
    }
    /// Choix propres à un dossier.
    static func get(_ path: String, _ key: String) -> Int { ((UserDefaults.standard.dictionary(forKey: "dossiers") as? [String: [String: Int]])?[path]?[key]) ?? optI("folder." + key) }
    static func set(_ path: String, _ key: String, _ v: Int) {
        var d = UserDefaults.standard.dictionary(forKey: "dossiers") as? [String: [String: Int]] ?? [:]; d[path, default: [:]][key] = v; UserDefaults.standard.set(d, forKey: "dossiers")
    }
}

// MARK: - Opérations sur les fichiers : jamais d'écrasement, jamais de suppression

enum FileOps {
    static func free(_ dir: URL, _ name: String) -> URL {
        var u = dir.appending(path: name), n = 2
        let base = (name as NSString).deletingPathExtension, ext = (name as NSString).pathExtension
        while FileManager.default.fileExists(atPath: u.path) { u = dir.appending(path: "\(base) \(n)" + (ext.isEmpty ? "" : ".\(ext)")); n += 1 }
        return u
    }
    @discardableResult static func move(_ l: [URL], to dir: URL, copy: Bool = false) -> [URL] {
        l.compactMap { u in
            guard u.deletingLastPathComponent().standardizedFileURL != dir.standardizedFileURL || copy, !dir.path.hasPrefix(u.path + "/") else { return nil }
            let to = free(dir, u.lastPathComponent)
            do { if copy { try FileManager.default.copyItem(at: u, to: to) } else { try FileManager.default.moveItem(at: u, to: to) }; return to } catch { Journal.note("Fichiers", error.localizedDescription); return nil }
        }
    }
    static func rename(_ u: URL, _ name: String) -> URL? {
        guard !name.isEmpty, !name.contains("/"), !name.hasPrefix(".") else { return nil }
        let to = u.deletingLastPathComponent().appending(path: name)
        guard to != u, !FileManager.default.fileExists(atPath: to.path) || to.path.lowercased() == u.path.lowercased() else { return nil }
        return (try? FileManager.default.moveItem(at: u, to: to)) == nil ? nil : to
    }
    static func zip(_ l: [URL], then: @escaping (URL?) -> Void) {
        guard let f = l.first else { return }
        let dir = f.deletingLastPathComponent(), to = free(dir, (l.count == 1 ? f.deletingPathExtension().lastPathComponent : "Archive") + ".zip")
        // Plusieurs fichiers : réunis d'abord par des copies instantanées (APFS) dans un dossier temporaire.
        if l.count == 1 { Shell.run("/usr/bin/ditto", ["-c", "-k", "--sequesterRsrc", "--keepParent", f.path, to.path], timeout: 3600) { then($0 == nil ? nil : to) }; return }
        let tmp = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try? FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        move(l, to: tmp, copy: true)
        Shell.run("/usr/bin/ditto", ["-c", "-k", "--sequesterRsrc", tmp.path, to.path], timeout: 3600) { d in try? FileManager.default.removeItem(at: tmp); then(d == nil ? nil : to) }
    }
    static func unzip(_ u: URL, then: @escaping (URL?) -> Void) {
        let to = free(u.deletingLastPathComponent(), u.deletingPathExtension().lastPathComponent)
        Shell.run("/usr/bin/ditto", ["-x", "-k", u.path, to.path], timeout: 3600) { then($0 == nil ? nil : to) }
    }
    static func convert(_ u: URL, _ type: String) -> URL? {
        let dir = u.deletingLastPathComponent(), base = u.deletingPathExtension().lastPathComponent
        if type == "pdf" {
            guard let i = NSImage(contentsOf: u), let p = PDFPage(image: i) else { return nil }
            let d = PDFDocument(), to = free(dir, base + ".pdf")
            d.insert(p, at: 0)
            return d.write(to: to) ? to : nil
        }
        guard let t = UTType(filenameExtension: type), let s = CGImageSourceCreateWithURL(u as CFURL, nil), CGImageSourceGetCount(s) > 0 else { return nil }
        let to = free(dir, base + "." + type)
        guard let d = CGImageDestinationCreateWithURL(to as CFURL, t.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImageFromSource(d, s, CGImageSourceGetPrimaryImageIndex(s), [kCGImageDestinationLossyCompressionQuality: 0.9] as CFDictionary)
        return CGImageDestinationFinalize(d) ? to : nil
    }
    static func merge(_ l: [URL]) -> URL? {
        let out = PDFDocument()
        for u in l { guard let d = PDFDocument(url: u), !d.isLocked else { return nil }; for i in 0..<d.pageCount { if let p = d.page(at: i)?.copy() as? PDFPage { out.insert(p, at: out.pageCount) } } }
        guard let f = l.first, out.pageCount > 0 else { return nil }
        let to = free(f.deletingLastPathComponent(), "PDF réunis.pdf")
        return out.write(to: to) ? to : nil
    }
    /// Images du PDF réduites pour l'écran. Rien n'est gardé si le résultat n'est pas plus petit.
    static func shrink(_ u: URL) -> (URL, Double)? {
        guard let d = PDFDocument(url: u) else { return nil }
        let to = free(u.deletingLastPathComponent(), u.deletingPathExtension().lastPathComponent + " allégé.pdf")
        guard d.write(to: to, withOptions: [.optimizeImagesForScreenOption: true, .saveImagesAsJPEGOption: true]) else { return nil }
        let a = size(u), b = size(to)
        guard b > 0, b < a else { try? FileManager.default.removeItem(at: to); return nil }
        return (to, 1 - b / a)
    }
    static func size(_ u: URL) -> Double { Double((try? u.resourceValues(forKeys: [.totalFileSizeKey, .fileSizeKey]))?.fileSize ?? 0) }

    /// Nouveaux noms en série : # est remplacé par le numéro, * par l'ancien nom.
    static func series(_ names: [String], _ pattern: String) -> [String] {
        let w = max(1, String(names.count).count)
        return names.enumerated().map { i, n in
            let ext = (n as NSString).pathExtension, base = (n as NSString).deletingPathExtension, num = String(repeating: "0", count: max(0, w - String(i + 1).count)) + "\(i + 1)"
            var p = pattern.replacingOccurrences(of: "#", with: num).replacingOccurrences(of: "*", with: base)
            if !pattern.contains("#"), !pattern.contains("*") { p += " " + num }
            return p.replacingOccurrences(of: "/", with: "-") + (ext.isEmpty ? "" : "." + ext)
        }
    }
    /// Fichiers identiques : même taille, puis même empreinte.
    static func duplicates(in dir: URL) -> [[URL]] {
        let l = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey], options: .skipsHiddenFiles)) ?? []
        let bySize = Dictionary(grouping: l.filter { (try? $0.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true && size($0) > 0 }, by: size)
        return bySize.values.filter { $0.count > 1 }.flatMap { g in Dictionary(grouping: g) { hash($0) }.filter { $0.key != nil }.values }.filter { $0.count > 1 }.map {
            $0.sorted { ($0.lastPathComponent.count, $0.path) < ($1.lastPathComponent.count, $1.path) }
        }
    }
    /// Empreinte SHA-256, lue par morceaux : un gros fichier ne remplit pas la mémoire. `go` rend faux pour s'arrêter en route.
    static func hash(_ u: URL, go: () -> Bool = { true }) -> String? {
        guard let h = try? FileHandle(forReadingFrom: u) else { return nil }
        defer { try? h.close() }
        var s = SHA256(), more = true
        while more {
            guard go() else { return nil }
            let ok = autoreleasepool { () -> Bool in
                // À la fin du fichier, macOS rend nil et non un morceau vide ; une vraie erreur de lecture, elle, est levée.
                do { if let d = try h.read(upToCount: 1 << 20), !d.isEmpty { s.update(data: d) } else { more = false } } catch { return false }
                return true
            }
            guard ok else { return nil }
        }
        return s.finalize().map { String(format: "%02x", $0) }.joined()
    }
    static func kind(_ u: URL) -> String {
        if u.hasDirectoryPath { return "Dossiers" }
        guard let t = UTType(filenameExtension: u.pathExtension) else { return "Autres" }
        for (k, n) in [
            (UTType.image, "Images"), (.pdf, "PDF"), (.movie, "Vidéos"), (.audio, "Sons"), (.archive, "Archives"), (.diskImage, "Installateurs"), (.sourceCode, "Code"), (.spreadsheet, "Tableaux"),
            (.presentation, "Présentations"), (.text, "Textes")
        ] where t.conforms(to: k) { return n }
        return ["docx", "doc", "odt", "pages", "rtf"].contains(u.pathExtension.lowercased()) ? "Documents" : ["pkg"].contains(u.pathExtension.lowercased()) ? "Installateurs" : "Autres"
    }
    static let tags = ["Rouge", "Orange", "Jaune", "Vert", "Bleu", "Violet", "Gris"]
    static let tagColors: [Color] = [.bad, .orange, .yellow, .good, .blue, .purple, .gray]
    static func tags(_ u: URL) -> [String] { (try? u.resourceValues(forKeys: [.tagNamesKey]))?.tagNames ?? [] }
    static func setTags(_ u: URL, _ t: [String]) { try? (u as NSURL).setResourceValue(t, forKey: .tagNamesKey) }
    static func terminal(_ dir: URL) { NSWorkspace.shared.open([dir], withApplicationAt: URL(fileURLWithPath: "/System/Applications/Utilities/Terminal.app"), configuration: NSWorkspace.OpenConfiguration()) }
}

/// Que faire de ces fichiers ? Le même menu partout : dossier, étagère, recherche.
enum FileActions {
    static func popUp(_ u: [URL]) { let m = Pop(); fill(m, u); m.popUp() }
    static func fill(_ m: Pop, _ l: [URL], done: @escaping () -> Void = {}) {
        guard let f = l.first else { return }
        let one = l.count == 1, types = l.map { UTType(filenameExtension: $0.pathExtension) }
        m.add("Ouvrir", symbol: "arrow.up.forward.app") { l.forEach { NSWorkspace.shared.open($0) } }
        m.sub("Ouvrir avec") { s in
            for a in NSWorkspace.shared.urlsForApplications(toOpen: f).prefix(12) {
                s.add(a.deletingPathExtension().lastPathComponent) { NSWorkspace.shared.open(l, withApplicationAt: a, configuration: NSWorkspace.OpenConfiguration()) }
            }
        }
        m.add("Coup d'œil", symbol: "eye") { QuickLook.shared.show(f) }
        m.add("Afficher dans le Finder", symbol: "folder") { NSWorkspace.shared.activateFileViewerSelecting(l) }
        m.line()
        m.add(one ? "Copier" : "Copier les \(l.count) fichiers", symbol: "doc.on.doc") { let b = NSPasteboard.general; b.clearContents(); b.writeObjects(l as [NSURL]) }
        m.add("Copier le chemin", symbol: "point.topleft.down.to.point.bottomright.curvepath") { Clipboard.shared.copy(l.map(\.path).joined(separator: "\n")); Toast.show("doc.on.doc", "Chemin copié", seconds: 1.5) }
        m.add("Déplacer vers…", symbol: "arrow.right.doc.on.clipboard") {
            if let d = AskMore.folder("Où déplacer ?") { let n = FileOps.move(l, to: d); Toast.show("checkmark", "\(n.count) sur \(l.count) déplacé\(n.count > 1 ? "s" : "")", seconds: 2); done() }
        }
        m.sub("Déplacer vers un dossier du dock") { s in for d in DockModel.shared.folders where d.path.hasPrefix("/") { s.add(d.name) { FileOps.move(l, to: URL(fileURLWithPath: d.path)); done() } } }
        if one { m.add("Renommer…", symbol: "pencil") { if let n = Ask.text("Nouveau nom", "", f.lastPathComponent), FileOps.rename(f, n) == nil { Toast.show("xmark.octagon", "Nom refusé ou déjà pris") }; done() } }
        else { m.add("Renommer en série…", symbol: "pencil") { series(l); done() } }
        m.add("Envoyer par AirDrop", symbol: "dot.radiowaves.left.and.right") { NSSharingService(named: .sendViaAirDrop)?.perform(withItems: l) }
        m.add("Garder sur l'étagère", symbol: "tray.and.arrow.down") { IslandModel.shared.add(l) }
        pdfMenu(m, l, done); phoneMenu(m, l); dataMenu(m, l); codeMenu(m, l)
        m.sub("Étiquettes") { s in
            let now = FileOps.tags(f)
            for t in FileOps.tags { s.add(t, now.contains(t)) { l.forEach { u in var x = FileOps.tags(u); if now.contains(t) { x.removeAll { $0 == t } } else if !x.contains(t) { x.append(t) }; FileOps.setTags(u, x) }; done() } }
        }
        m.line()
        m.add(one ? "Compresser" : "Compresser les \(l.count)", symbol: "archivebox") { report("Compression…") { r in FileOps.zip(l) { r($0) } } }
        if one, types[0]?.conforms(to: .zip) == true { m.add("Décompresser", symbol: "archivebox") { report("Décompression…") { r in FileOps.unzip(f) { r($0) } } } }
        if types.allSatisfy({ $0?.conforms(to: .image) == true }) {
            m.sub("Convertir en") { s in for t in ["png", "jpeg", "heic", "pdf"] { s.add(t.uppercased()) { background("Conversion…") { l.compactMap { FileOps.convert($0, t) }.last } } } }
        }
        if types.allSatisfy({ $0?.conforms(to: .pdf) == true }) {
            if !one { m.add("Réunir les PDF", symbol: "doc.on.doc") { background("Réunion…") { FileOps.merge(l) } } }
            else { m.add("Alléger le PDF", symbol: "arrow.down.right.and.arrow.up.left") {
                Toast.show("arrow.down.right.and.arrow.up.left", "Allègement…", seconds: 60)
                    DispatchQueue.global(qos: .userInitiated).async {
                        let r = FileOps.shrink(f)
                        DispatchQueue.main.async { Toast.show(r == nil ? "equal.circle" : "checkmark", r.map { "PDF allégé de \(Int($0.1 * 100)) %" } ?? "Ce PDF ne peut pas être allégé davantage") }
                    }
            } }
        }
        if one { Assistant.menu(m, f) }
        if f.hasDirectoryPath { m.add("Ouvrir dans le Terminal", symbol: "terminal") { FileOps.terminal(f) } }
        if one, !f.hasDirectoryPath, f.pathExtension != "app" { m.add("Garder dans le dock", symbol: "dock.rectangle") { DockModel.shared.addToken(f.path) } }
        m.line()
        m.add("Mettre à la corbeille", symbol: "trash") { Trash.shared.add(l); done() }
    }
    static func series(_ l: [URL]) {
        guard let p = Ask.text("Renommer \(l.count) fichiers", "# : le numéro. * : l'ancien nom. Exemple : TP3 photo #", "* #") else { return }
        let new = FileOps.series(l.map(\.lastPathComponent), p)
        guard AskMore.confirm("Renommer \(l.count) fichiers ?", zip(l, new).prefix(4).map { "\($0.lastPathComponent) → \($1)" }.joined(separator: "\n"), ok: "Renommer") else { return }
        let ok = zip(l, new).filter { FileOps.rename($0, $1) != nil }.count
        Toast.show("pencil", "\(ok) sur \(l.count) renommés")
    }
    private static func report(_ wait: String, _ job: (@escaping (URL?) -> Void) -> Void) {
        Toast.show("hourglass", wait, seconds: 600)
        job { u in if let u { Toast.show("checkmark", u.lastPathComponent, seconds: 6, button: "Montrer") { NSWorkspace.shared.activateFileViewerSelecting([u]) } } else { Toast.show("xmark.octagon", "Cela n'a pas marché") } }
    }
    private static func background(_ wait: String, _ job: @escaping () -> URL?) { report(wait) { r in DispatchQueue.global(qos: .userInitiated).async { let u = job(); DispatchQueue.main.async { r(u) } } } }
}

// MARK: - Glisser plusieurs fichiers, clic, double-clic, clic droit

struct FileTouch: NSViewRepresentable {
    var urls: () -> [URL]
    var click: (NSEvent) -> Void
    var double: () -> Void = {}
    var menu: () -> NSMenu?
    final class V: NSView, NSDraggingSource {
        var t: FileTouch!
        private var from: NSPoint?
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func mouseDown(with e: NSEvent) { from = e.locationInWindow }
        override func mouseUp(with e: NSEvent) { guard from != nil else { return }; from = nil; if e.clickCount == 2 { t.double() } else { t.click(e) } }
        override func mouseDragged(with e: NSEvent) {
            guard let f = from, hypot(e.locationInWindow.x - f.x, e.locationInWindow.y - f.y) > 5 else { return }
            from = nil
            let p = convert(e.locationInWindow, from: nil)
            beginDraggingSession(with: t.urls().enumerated().map { i, u in
                let d = NSDraggingItem(pasteboardWriter: u as NSURL)
                d.setDraggingFrame(NSRect(x: p.x - 20 + CGFloat(min(i, 5)) * 5, y: p.y - 20 + CGFloat(min(i, 5)) * 5, width: 40, height: 40), contents: NSWorkspace.shared.icon(forFile: u.path))
                return d
            }, event: e, source: self)
        }
        override func menu(for event: NSEvent) -> NSMenu? { t.menu() }
        func draggingSession(_ s: NSDraggingSession, sourceOperationMaskFor c: NSDraggingContext) -> NSDragOperation { [.copy, .move, .link, .generic] }
    }
    func makeNSView(context: Context) -> V { let v = V(); v.t = self; return v }
    func updateNSView(_ v: V, context: Context) { v.t = self }
}

// MARK: - Icônes de dossiers vivantes

/// Surveille les dossiers du dock : dernier fichier, nombre, nouveautés. Ne lit que lorsqu'un dossier change.
final class FolderWatch: ObservableObject {
    static let shared = FolderWatch()
    struct Info: Equatable { var count = 0; var latest: URL?; var fresh = 0 }
    @Published private(set) var info: [String: Info] = [:]
    private var sources: [String: DispatchSourceFileSystemObject] = [:]
    static var wanted: Bool { opt("folder.latest") || opt("folder.count") || opt("folder.new") }

    func update() {
        let paths = Self.wanted ? Set(DockModel.shared.folders.map(\.path).filter { $0.hasPrefix("/") }) : []
        for (p, s) in sources where !paths.contains(p) { s.cancel(); sources[p] = nil; info[p] = nil }
        for p in paths where sources[p] == nil {
            let fd = Darwin.open(p, O_EVTONLY)
            guard fd >= 0 else { continue }
            let s = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: .write, queue: .main)
            s.setEventHandler { [weak self] in self?.read(p, first: false) }
            s.setCancelHandler { Darwin.close(fd) }
            s.resume()
            sources[p] = s
            read(p, first: true)
        }
    }
    func seen(_ p: String) { if info[p]?.fresh ?? 0 > 0 { info[p]?.fresh = 0 } }
    private func read(_ p: String, first: Bool) {
        DispatchQueue.global(qos: .utility).async {
            let l = ((try? FileManager.default.contentsOfDirectory(at: URL(fileURLWithPath: p), includingPropertiesForKeys: [.addedToDirectoryDateKey], options: .skipsHiddenFiles)) ?? []).filter {
                !["download", "crdownload", "part"].contains($0.pathExtension)
            }
            let last = l.map { ($0, (try? $0.resourceValues(forKeys: [.addedToDirectoryDateKey]))?.addedToDirectoryDate ?? .distantPast) }.max { $0.1 < $1.1 }?.0
            DispatchQueue.main.async {
                let old = self.info[p]
                self.info[p] = Info(count: l.count, latest: last, fresh: first ? 0 : (old?.fresh ?? 0) + max(0, l.count - (old?.count ?? l.count)))
            }
        }
    }
}

struct FolderIcon: View {
    @ObservedObject private var watch = FolderWatch.shared
    var folder: DockFolder
    var size: CGFloat
    var body: some View {
        let i = watch.info[folder.path]
        IconImage(image: folder.icon, size: size)
            .overlay(alignment: .bottomTrailing) { if opt("folder.latest"), let l = i?.latest { Image(nsImage: NSWorkspace.shared.icon(forFile: l.path)).resizable().frame(width: size * 0.5, height: size * 0.5).shadow(radius: 2) } }
            .overlay(alignment: .topTrailing) {
                if opt("folder.new"), let n = i?.fresh, n > 0 { bubble("\(n)", .bad) } else if opt("folder.count"), let n = i?.count, n > 0 { bubble(n > 999 ? "999+" : "\(n)", .black.opacity(0.65)) }
            }
    }
    private func bubble(_ t: String, _ c: Color) -> some View {
        Text(t).font(.bulle(size: max(9, size * 0.2), weight: .semibold)).foregroundStyle(.white).padding(.horizontal, 5).frame(minWidth: size * 0.34, minHeight: size * 0.34).background(
            c, in: .capsule
        ).fixedSize().offset(x: 4, y: -3)
    }
}

/// Apparence d'un dossier du dock : symbole et couleur choisis.
enum FolderLook {
    static func icon(_ path: String) -> NSImage? {
        guard let s = (UserDefaults.standard.dictionary(forKey: "dossiersIcones") as? [String: String])?[path] else { return path.hasPrefix("smart:") ? DockDeed.icon("magnifyingglass", path) : nil }
        let p = s.split(separator: "|").map(String.init)
        guard p.count == 2, let c = Opts.rgb(p[1]) else { return nil }
        return NSImage(size: NSSize(width: 128, height: 128), flipped: false) { r in
            NSColor(c.color).setFill()
            NSBezierPath(roundedRect: NSRect(x: 10, y: 18, width: 108, height: 78), xRadius: 14, yRadius: 14).fill()
            NSBezierPath(roundedRect: NSRect(x: 10, y: 78, width: 50, height: 30), xRadius: 10, yRadius: 10).fill()
            if let i = NSImage(systemSymbolName: p[0], accessibilityDescription: nil)?.withSymbolConfiguration(.init(pointSize: 40, weight: .semibold).applying(.init(paletteColors: [.white]))) {
                i.draw(in: NSRect(x: 64 - i.size.width / 2, y: 56 - i.size.height / 2, width: i.size.width, height: i.size.height))
            }
            return true
        }.fitted(128)
    }
    static func set(_ path: String, _ v: String?) {
        var d = UserDefaults.standard.dictionary(forKey: "dossiersIcones") as? [String: String] ?? [:]
        d[path] = v
        UserDefaults.standard.set(d, forKey: "dossiersIcones")
        DockModel.each { $0.folders = [] }
        DockModel.refreshAll()
    }
    static let symbols = ["book.fill", "graduationcap.fill", "briefcase.fill", "bolt.fill", "photo.fill", "music.note", "hammer.fill", "star.fill", "heart.fill", "doc.fill", "arrow.down", "gamecontroller.fill"]
    static let colors = [("Bleu", "3478F6"), ("Vert", "34A853"), ("Orange", "F2994A"), ("Rouge", "EB5757"), ("Violet", "9B51E0"), ("Gris", "7F8C8D")]
    static func menu(_ m: Pop, _ path: String) {
        let now = (UserDefaults.standard.dictionary(forKey: "dossiersIcones") as? [String: String])?[path]?.split(separator: "|").map(String.init) ?? ["folder.fill", "3478F6"]
        m.sub("Symbole") { s in symbols.forEach { y in s.add(y.split(separator: ".")[0].capitalized, symbol: y) { set(path, "\(y)|\(now[1])") } } }
        m.sub("Couleur") { s in colors.forEach { c in s.add(c.0) { set(path, "\(now[0])|\(c.1)") } } }
        m.add("Icône d'origine") { set(path, nil) }
    }
}

/// Dossier intelligent : « smart:Nom|requête Spotlight ».
enum SmartFolder {
    static func parts(_ p: String) -> (name: String, query: String)? { let a = p.dropFirst(6).split(separator: "|", maxSplits: 1).map(String.init); return p.hasPrefix("smart:") && a.count == 2 ? (a[0], a[1]) : nil }
    static let ready = [
        ("PDF de la semaine", "kMDItemContentType == 'com.adobe.pdf' && kMDItemFSContentChangeDate >= $time.today(-7)"),
        ("Images du jour", "kMDItemContentTypeTree == 'public.image' && kMDItemFSContentChangeDate >= $time.today"),
        ("Modifiés aujourd'hui", "kMDItemFSContentChangeDate >= $time.today && kMDItemContentTypeTree != 'public.folder'"), ("Gros fichiers", "kMDItemFSSize > 500000000"),
        ("Présentations", "kMDItemContentTypeTree == 'public.presentation'"), ("Tableaux", "kMDItemContentTypeTree == 'public.spreadsheet'")
    ]
    static func files(_ q: String) -> [URL] {
        let p = Spotlight(q, in: NSHomeDirectory())
        let late = DispatchWorkItem { p.stop() }
        DispatchQueue.global().asyncAfter(deadline: .now() + 6, execute: late)
        defer { late.cancel() }
        return p.paths().filter { !$0.hasPrefix(NSHomeDirectory() + "/Library/") && !$0.contains("/.") && !$0.contains("/node_modules/") }.prefix(400).map { URL(fileURLWithPath: $0) }
    }
    static func menu(_ m: Pop) {
        ready.forEach { r in m.add(r.0) { DockModel.shared.setFolder("smart:\(r.0)|\(r.1)", true) } }
        m.line()
        m.add("Personnalisé…") {
            if let w = Ask.text("Fichiers dont le nom contient", "", ""), !w.isEmpty {
                let q = w.replacingOccurrences(of: "'", with: "").replacingOccurrences(of: "|", with: " "); DockModel.shared.setFolder("smart:\(q)|kMDItemFSName == '*\(q)*'cd", true)
            }
        }
    }
}

// MARK: - Étagères

struct ShelfList: Codable, Equatable, Identifiable { var id = UUID(); var name = "Étagère"; var files: [String] = [] }

/// Étagères nommées. Celle affichée vit dans IslandModel ; les autres attendent ici.
final class Shelves: Stored<ShelfList> {
    static let shared = Shelves("etageres", like: ShelfList())
    var current: String { get { UserDefaults.standard.string(forKey: "etagere") ?? "Étagère" } set { UserDefaults.standard.set(newValue, forKey: "etagere") } }
    private var work: DispatchWorkItem?
    func start() {
        if opt("shelf.keep") || list.count > 1, let s = list.first(where: { $0.name == current }) {
            IslandModel.shared.files = s.files.map { URL(fileURLWithPath: $0) }.filter { FileManager.default.fileExists(atPath: $0.path) }
        }
    }
    func saveSoon() { work?.cancel(); let w = DispatchWorkItem { [weak self] in self?.keep() }; work = w; DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: w) }
    private func keep() {
        guard opt("shelf.keep") || list.count > 1 else { if !list.isEmpty { list = [] }; return }
        let f = IslandModel.shared.files.map(\.path)
        if let i = list.firstIndex(where: { $0.name == current }) { if list[i].files != f { list[i].files = f } } else { list.append(ShelfList(name: current, files: f)) }
    }
    func select(_ name: String) {
        if !list.contains(where: { $0.name == current }) { list.append(ShelfList(name: current)) }
        if !list.contains(where: { $0.name == name }) { list.append(ShelfList(name: name)) }
        keep()
        current = name
        withAnimation(Motion.spring(0.3)) { IslandModel.shared.files = (list.first { $0.name == name }?.files ?? []).map { URL(fileURLWithPath: $0) }.filter { FileManager.default.fileExists(atPath: $0.path) } }
    }
    /// Texte, lien ou image déposés : gardés en fichiers dans le dossier de Bulle.
    static let folder: URL = { let u = Store.folder.appending(path: "etagere"); try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true); return u }()
    static func store(_ providers: [NSItemProvider]) {
        if providers.contains(where: { $0.hasItemConformingToTypeIdentifier("public.file-url") }) { loadURLs(providers) { IslandModel.shared.add($0) }; return }
        for p in providers {
            if p.hasItemConformingToTypeIdentifier("public.image") {
                p.loadDataRepresentation(forTypeIdentifier: "public.image") { d, _ in
                    guard let d, let s = CGImageSourceCreateWithData(d as CFData, nil), let t = CGImageSourceGetType(s) else { return }
                    save(d, "Image." + (UTType(t as String)?.preferredFilenameExtension ?? "png"))
                }
            } else if p.hasItemConformingToTypeIdentifier("public.url") {
                _ = p.loadObject(ofClass: URL.self) { u, _ in if let u, let d = try? PropertyListSerialization.data(fromPropertyList: ["URL": u.absoluteString], format: .xml, options: 0) { save(d, (u.host() ?? "Lien") + ".webloc") } }
            } else if p.canLoadObject(ofClass: String.self) {
                _ = p.loadObject(ofClass: String.self) { s, _ in
                    if let s {
                        save(
                            Data(s.utf8),
                            String(s.trimmingCharacters(in: .whitespacesAndNewlines).prefix(24)).replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: "\n", with: " ") + ".txt")
                    }
                }
            }
        }
    }
    private static func save(_ d: Data, _ name: String) { DispatchQueue.main.async { let u = FileOps.free(folder, name.hasPrefix(".") ? "Texte" + name : name); if (try? d.write(to: u)) != nil { IslandModel.shared.add([u]) } } }

    func menu(_ m: Pop) {
        let l = IslandModel.shared.files
        m.sub("Étagère : \(current)") { s in
            Set(list.map(\.name) + [current]).sorted().forEach { n in s.add(n, n == current) { self.select(n) } }; s.line()
            s.add("Nouvelle étagère…") { if let n = Ask.text("Nom de l'étagère", "", "Projet") { self.select(n) } }
        }
        guard !l.isEmpty else { return }
        m.line()
        FileActions.fill(m, l) { IslandModel.shared.files = IslandModel.shared.files.filter { FileManager.default.fileExists(atPath: $0.path) } }
    }
}

// MARK: - Téléchargements et corbeille

enum Tidy {
    static let downloads = FileManager.default.homeDirectoryForCurrentUser.appending(path: "Downloads")

    static func duplicates() {
        Toast.show("doc.on.doc", "Recherche des doublons…", seconds: 120)
        DispatchQueue.global(qos: .userInitiated).async {
            let g = FileOps.duplicates(in: downloads), extra = g.flatMap { $0.dropFirst() }, size = extra.map(FileOps.size).reduce(0, +)
            DispatchQueue.main.async {
                guard !extra.isEmpty else { Toast.show("checkmark", "Aucun doublon dans Téléchargements"); return }
                Toast.dismiss()
                if AskMore.confirm(
                    "\(extra.count) doublon\(extra.count > 1 ? "s" : "") dans Téléchargements",
                    "\(Fmt.bytes(size)) en trop : \(extra.prefix(6).map(\.lastPathComponent).joined(separator: ", "))\(extra.count > 6 ? "…" : ""). Un exemplaire de chaque reste. Les autres vont à la corbeille, d'où tu peux les reprendre.",
                    ok: "Mettre à la corbeille")
                {
                    Trash.shared.add(extra)
                }
            }
        }
    }
    /// Seulement après accord, avec le détail. Les dossiers ne bougent pas.
    static func sort(_ dir: URL = downloads) {
        let l = ((try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.isDirectoryKey], options: .skipsHiddenFiles)) ?? []).filter {
            !$0.hasDirectoryPath && !["download", "crdownload", "part"].contains($0.pathExtension)
        }
        let g = Dictionary(grouping: l, by: FileOps.kind)
        guard !l.isEmpty else { Toast.show("checkmark", "Rien à ranger"); return }
        guard
            AskMore.confirm(
                "Ranger \(l.count) fichiers par type ?",
                g.sorted { $0.value.count > $1.value.count }.map { "\($0.key) : \($0.value.count)" }.joined(separator: "\n")
                    + "\n\nUn dossier par type, dans « \(dir.lastPathComponent) ». Rien n'est supprimé.", ok: "Ranger")
        else { return }
        TidyLog.shared.told(TidyLog.shared.run("Ranger par type", g.flatMap { k, l in l.map { ($0, dir.appending(path: k)) } }))
    }
    static func forgotten() {
        let old = Date().addingTimeInterval(-14 * 86400), k: Set<URLResourceKey> = [.addedToDirectoryDateKey, .contentAccessDateKey]
        let l = ((try? FileManager.default.contentsOfDirectory(at: downloads, includingPropertiesForKeys: Array(k), options: .skipsHiddenFiles)) ?? []).filter { u in
            guard let a = (try? u.resourceValues(forKeys: k))?.addedToDirectoryDate, a < old, let m = MDItemCreate(nil, u.path as CFString) else { return false }
            return MDItemCopyAttribute(m, kMDItemLastUsedDate) == nil
        }
        if l.isEmpty { Toast.show("checkmark", "Aucun téléchargement oublié"); return }
        ToolWindow.show("Téléchargés et jamais ouverts", CGSize(width: 460, height: 440)) { FileListView(files: l) }
    }

    /// macOS réserve la corbeille aux apps qui ont l'accès complet au disque.
    static func trashed() -> [URL]? { try? FileManager.default.contentsOfDirectory(at: FileManager.default.homeDirectoryForCurrentUser.appending(path: ".Trash"), includingPropertiesForKeys: [.fileSizeKey], options: .skipsHiddenFiles) }
    static func restore() {
        guard let l = trashed() else {
            if AskMore.confirm("Bulle ne peut pas lire la corbeille", "macOS le permet seulement avec l'accès complet au disque. Tu peux aussi ouvrir la corbeille et choisir « Remettre ».", ok: "Ouvrir la corbeille") { Trash.shared.open() }
            return
        }
        guard !l.isEmpty else { Toast.show("trash", "La corbeille est vide"); return }
        ToolWindow.show("Reprendre un fichier", CGSize(width: 460, height: 440)) {
            FileListView(files: l, action: "Reprendre…") { u in if let d = AskMore.folder("Où remettre « \(u.lastPathComponent) » ?") { FileOps.move([u], to: d); Trash.shared.refresh() } }
        }
    }
    static func trashSize() -> String? { trashed().map { Fmt.bytes($0.map { u in u.hasDirectoryPath ? folderSize(u) : FileOps.size(u) }.reduce(0, +)) } }
    static func folderSize(_ u: URL, limit: Int = 200_000) -> Double {
        var t = 0.0, n = 0
        guard let e = FileManager.default.enumerator(at: u, includingPropertiesForKeys: [.totalFileAllocatedSizeKey]) else { return 0 }
        for case let f as URL in e { t += Double((try? f.resourceValues(forKeys: [.totalFileAllocatedSizeKey]))?.totalFileAllocatedSize ?? 0); n += 1; if n > limit { break } }
        return t
    }
}

struct FileListView: View {
    @StateObject private var gone = Box(Set<URL>())
    var files: [URL]
    var action = "Ouvrir"
    var run: (URL) -> Void = { NSWorkspace.shared.open($0) }
    var body: some View {
        List { ForEach(files.filter { !gone.v.contains($0) }, id: \.self) { u in
                HStack {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: u.path)).resizable().frame(width: 28, height: 28)
                    VStack(alignment: .leading) {
                        Text(u.lastPathComponent).lineLimit(1).truncationMode(.middle); Text(Fmt.bytes(FileOps.size(u))).font(.caption).foregroundStyle(.secondary)
                    }; Spacer()
                    Button(tr(action)) {
                        run(u); if !FileManager.default.fileExists(atPath: u.path) { gone.v.insert(u) }
                    }
                }
                .contextMenu { Button("Montrer dans le Finder") { NSWorkspace.shared.activateFileViewerSelecting([u]) }; Button("Mettre à la corbeille") { Trash.shared.add([u]); gone.v.insert(u) } }
        } }.scrollContentBackground(.hidden)
    }
}

var fileCommands: [Command] { [
    cmd("Doublons dans Téléchargements", "doc.on.doc", "fichiers identiques nettoyer") { Tidy.duplicates() },
    cmd("Ranger le bureau par type…", "menubar.dock.rectangle", "trier nettoyer") { Tidy.sort(FileManager.default.homeDirectoryForCurrentUser.appending(path: "Desktop")) },
    cmd("Ranger Téléchargements par type…", "folder.badge.gearshape", "trier nettoyer") { Tidy.sort() },
    cmd("Téléchargements jamais ouverts", "clock.badge.questionmark", "oublies fichiers") { Tidy.forgotten() },
    cmd("Reprendre un fichier dans la corbeille…", "arrow.uturn.up", "restaurer corbeille") { Tidy.restore() },
    cmd("Vider l'étagère", "tray", "etagere") { IslandModel.shared.clear() },
    cmd("Ajouter un dossier intelligent…", "folder.badge.questionmark", "dossier dock") { let m = Pop(); SmartFolder.menu(m); m.popUp() },
    cmd("Ajouter au dock…", "plus.rectangle.on.rectangle", "dock epingler site fichier reglage raccourci") { let m = Pop(); DockDeed.menu(m); m.popUp() },
] }
