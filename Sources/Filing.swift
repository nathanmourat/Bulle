import AppKit
import SwiftUI
import UniformTypeIdentifiers

// Fichiers : deux volets, règles de rangement avec aperçu, annulation. Groupes d'onglets.

var filingCommands: [Command] {[
    cmd("Fichiers à deux volets", "rectangle.split.2x1", "gestionnaire copier deplacer finder commander") { PanesView.show() },
    cmd("Règles de rangement", "folder.badge.gearshape", "trier automatique telechargements bureau apercu") { TidyRulesView.show() },
    cmd("Annuler le dernier rangement", "arrow.uturn.backward", "defaire fichiers deplaces ranger") { TidyLog.shared.undo() },
    cmd("Enregistrer mes onglets en groupe…", "square.on.square.badge.person.crop", "navigateur safari chrome sauver") { TabGroups.shared.save() },
    cmd("Groupes d'onglets", "square.on.square", "rouvrir navigateur safari chrome") { TabGroupsView.show() },
] + TabGroups.shared.list.map { g in cmd("Onglets : \(g.name)", "square.on.square", "groupe rouvrir") { TabGroups.shared.open(g) } }}

// MARK: - Mémoire des rangements

struct TidyBatch: Codable, Equatable, Identifiable {
    struct Move: Codable, Equatable { var from = "", to = "" }
    var id = UUID(), date = Date.distantPast, title = "", moves: [Move] = [], made: [String] = []
}
final class TidyLog: Stored<TidyBatch> {
    static let shared = TidyLog("rangements", like: TidyBatch())
    /// Déplace, retient, et rend le nombre de fichiers rangés.
    @discardableResult func run(_ title: String, _ plan: [(file: URL, dir: URL)]) -> Int {
        var b = TidyBatch(date: Date(), title: title)
        for (f, d) in plan {
            var new: [String] = [], p = d
            while !FileManager.default.fileExists(atPath: p.path), p.path != "/" { new.append(p.path); p = p.deletingLastPathComponent() }
            guard (try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)) != nil else { continue }
            b.made += new
            if let n = FileOps.move([f], to: d).first { b.moves.append(.init(from: f.path, to: n.path)) }
        }
        if !b.moves.isEmpty { list.insert(b, at: 0); if list.count > 20 { list.removeLast(list.count - 20) } }
        return b.moves.count
    }
    /// Remet chaque fichier à sa place si elle est encore libre. Ne remplace et n'efface aucun fichier.
    static func back(_ b: TidyBatch) -> (done: Int, stuck: [TidyBatch.Move]) {
        let fm = FileManager.default; var done = 0, stuck: [TidyBatch.Move] = []
        for m in b.moves.reversed() {
            guard fm.fileExists(atPath: m.to), !fm.fileExists(atPath: m.from), (try? fm.moveItem(atPath: m.to, toPath: m.from)) != nil else { stuck.append(m); continue }
            done += 1
        }
        // rmdir refuse un dossier qui contient quelque chose.
        for d in Set(b.made).sorted(by: { $0.count > $1.count }) { rmdir(d) }
        return (done, stuck)
    }
    func undo() {
        guard let b = list.first else { Toast.show("arrow.uturn.backward", "Aucun rangement à annuler"); return }
        let r = Self.back(b); list.removeFirst()
        Toast.show(
            r.stuck.isEmpty ? "arrow.uturn.backward" : "exclamationmark.triangle",
            r.stuck.isEmpty
                ? "\(r.done) fichier\(r.done > 1 ? "s" : "") remis à leur place" : "\(r.done) remis, \(r.stuck.count) laissé\(r.stuck.count > 1 ? "s" : "") : déplacé depuis, ou place déjà prise",
            seconds: 6)
    }
    func told(_ n: Int) { if n > 0 { Toast.show("folder", "\(n) fichier\(n > 1 ? "s" : "") rangé\(n > 1 ? "s" : "")", seconds: 15, button: "Annuler") { self.undo() } } }
}

// MARK: - Règles

struct TidyRule: Codable, Equatable, Identifiable {
    var id = UUID(), on = true, dossier = "~/Downloads", genre = "", contient = "", jours = 0, vers = "Images", auto = false, vu = ""
    /// Ce qui a été montré dans l'aperçu : une règle modifiée doit être revue avant d'agir seule.
    var sign: String { [dossier, genre, contient, "\(jours)", vers].joined(separator: "\u{1}") }
    var alone: Bool { on && auto && vu == sign }
}
final class TidyRules: Stored<TidyRule> {
    static let shared = TidyRules("regles-rangement", like: TidyRule())
    typealias File = (url: URL, date: Date)
    static let kinds = ["Images", "PDF", "Documents", "Textes", "Tableaux", "Présentations", "Vidéos", "Sons", "Archives", "Installateurs", "Code", "Autres"]
    private static let growing: Set<String> = ["download", "crdownload", "part", "partial", "tmp", "opdownload"]

    static func path(_ s: String) -> URL { URL(fileURLWithPath: (s as NSString).expandingTildeInPath).standardizedFileURL }
    static func dir(_ r: TidyRule, _ f: File) -> URL? {
        let c = Calendar.current.dateComponents([.year, .month], from: f.date)
        let s = r.vers.replacingOccurrences(of: "{année}", with: "\(c.year ?? 0)").replacingOccurrences(of: "{mois}", with: String(format: "%02d", c.month ?? 0)).replacingOccurrences(
            of: "{type}", with: FileOps.kind(f.url)
        ).replacingOccurrences(of: "{extension}", with: f.url.pathExtension.lowercased().nilIfEmpty ?? "sans extension").trimmingCharacters(in: .whitespaces)
        guard !s.isEmpty, !s.components(separatedBy: "/").contains("..") else { return nil }
        return s.hasPrefix("/") || s.hasPrefix("~") ? path(s) : path(r.dossier).appending(path: s).standardizedFileURL
    }
    static func fits(_ r: TidyRule, _ f: File, _ now: Date) -> Bool {
        let e = f.url.pathExtension.lowercased(), n = f.url.lastPathComponent
        guard !n.hasPrefix("."), !growing.contains(e), !f.url.hasDirectoryPath, now.timeIntervalSince(f.date) >= Double(r.jours) * 86_400 else { return false }
        let words = r.contient.split(separator: ",").map { LauncherModel.fold($0.trimmingCharacters(in: .whitespaces)) }.filter { !$0.isEmpty }
        return (r.genre.isEmpty || FileOps.kind(f.url) == r.genre) && (words.isEmpty || words.contains { LauncherModel.fold(n).contains($0) })
    }
    /// La première règle qui convient décide pour chaque fichier.
    static func plan(_ rules: [TidyRule], _ files: (URL) -> [File], now: Date = Date()) -> [(file: URL, dir: URL)] {
        var taken = Set<URL>(), out: [(file: URL, dir: URL)] = []
        for r in rules { for f in files(path(r.dossier)) where !taken.contains(f.url) && fits(r, f, now) {
            guard let d = dir(r, f), d.path != f.url.deletingLastPathComponent().standardizedFileURL.path else { continue }
            taken.insert(f.url); out.append((f.url, d))
        } }
        return out
    }
    static func files(_ d: URL) -> [File] {
        guard d.path != "/", d.path != NSHomeDirectory() else { return [] }
        let k: Set<URLResourceKey> = [.isRegularFileKey, .addedToDirectoryDateKey, .contentModificationDateKey]
        return ((try? FileManager.default.contentsOfDirectory(at: d, includingPropertiesForKeys: Array(k), options: .skipsHiddenFiles)) ?? []).compactMap { u in
            guard let v = try? u.resourceValues(forKeys: k), v.isRegularFile == true else { return nil }
            return (u.standardizedFileURL, v.addedToDirectoryDate ?? v.contentModificationDate ?? Date())
        }
    }
    func preview(_ l: [TidyRule]) {
        let l = l.filter(\.on), p = Self.plan(l, Self.files)
        for r in l { if let i = list.firstIndex(where: { $0.id == r.id }) { list[i].vu = r.sign } }
        TidyPreview.show(p)
    }
    /// Un fichier qui vient d'arriver attend deux minutes : il est peut-être encore en cours d'écriture.
    static func minute() {
        let l = shared.list.filter(\.alone); guard !l.isEmpty, Calendar.current.component(.minute, from: Date()) % 10 == 0 else { return }
        DispatchQueue.global(qos: .utility).async {
            let p = plan(l, files).filter { Date().timeIntervalSince((try? $0.file.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? Date()) > 120 }
            if !p.isEmpty { DispatchQueue.main.async { TidyLog.shared.told(TidyLog.shared.run("Rangement automatique", p)) } }
        }
    }
}

struct TidyRulesView: View {
    @ObservedObject private var store = TidyRules.shared
    @ObservedObject private var log = TidyLog.shared
    static func show() { ToolWindow.show("Règles de rangement", CGSize(width: 640, height: 580)) { TidyRulesView() } }
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("La première règle qui convient décide. Rien ne bouge avant que tu aies vu l'aperçu.").foregroundStyle(.secondary)
            ScrollView { VStack(spacing: 10) { ForEach($store.list) { $r in row($r) } } }
            HStack {
                Button("Ajouter une règle") { store.list.append(TidyRule()) }
                Menu("Exemples") {
                    Button("Images de Téléchargements par année") { store.list.append(TidyRule(genre: "Images", vers: "Images/{année}")) }
                    Button("Installateurs de plus de 30 jours") { store.list.append(TidyRule(genre: "Installateurs", jours: 30, vers: "Anciens installateurs")) }
                    Button("Captures du bureau par mois") { store.list.append(TidyRule(dossier: "~/Desktop", genre: "Images", contient: "capture, screenshot", vers: "Captures/{année}-{mois}")) }
                    Button("PDF de cours vers Documents") { store.list.append(TidyRule(genre: "PDF", contient: "cours, td, tp", vers: "~/Documents/Cours")) }
                }.fixedSize()
                Spacer()
                if let b = log.list.first { Button("Annuler le dernier rangement") { log.undo() }.help("\(b.title), \(b.moves.count) fichiers, \(b.date.formatted(date: .abbreviated, time: .shortened))") }
                Button("Voir l'aperçu") { store.preview(store.list) }.buttonStyle(.borderedProminent).disabled(!store.list.contains(where: \.on))
            }
        }
    }
    private func row(_ r: Binding<TidyRule>) -> some View {
        let v = r.wrappedValue
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Toggle("Active", isOn: r.on).labelsHidden().accessibilityLabel("Règle active")
                Text("Dans"); Text((v.dossier as NSString).abbreviatingWithTildeInPath).fontWeight(.medium).lineLimit(1).truncationMode(.middle)
                Button("Choisir…") { if let u = AskMore.folder("Quel dossier ranger ?") { r.wrappedValue.dossier = (u.path as NSString).abbreviatingWithTildeInPath } }
                Spacer()
                Button { store.list.removeAll { $0.id == v.id } } label: { Image(systemName: "minus.circle") }.buttonStyle(.plain).accessibilityLabel("Retirer la règle")
            }
            HStack {
                Picker("Type", selection: r.genre) { Text("Tous").tag(""); ForEach(TidyRules.kinds, id: \.self) { Text($0).tag($0) } }.fixedSize()
                TextField("Le nom contient (un mot, un autre)", text: r.contient)
                Stepper(v.jours == 0 ? "Tout âge" : "Après \(v.jours) j", value: r.jours, in: 0...365, step: v.jours < 7 ? 1 : 7).fixedSize()
            }
            HStack { Text("Vers"); TextField("Images/{année}", text: r.vers).help("Dossier créé dans le dossier rangé, ou chemin complet. Tu peux écrire {année}, {mois}, {type} et {extension}.") }
            Toggle(v.vu == v.sign ? "Ranger tout seul, toutes les dix minutes" : "Ranger tout seul : regarde d'abord l'aperçu", isOn: Binding(get: { v.auto && v.vu == v.sign }, set: { r.wrappedValue.auto = $0 })).disabled(v.vu != v.sign)
        }.padding(12).tile(14)
    }
}

struct TidyPreview: View {
    let plan: [(file: URL, dir: URL)]
    @StateObject private var off = Box(Set<URL>())
    static func show(_ p: [(file: URL, dir: URL)]) { ToolWindow.show("Aperçu du rangement", CGSize(width: 620, height: 520)) { TidyPreview(plan: p) } }
    var body: some View {
        let n = plan.count - off.v.count
        VStack(alignment: .leading, spacing: 10) {
            if plan.isEmpty { Text("Aucun fichier ne correspond à tes règles pour l'instant.").frame(maxWidth: .infinity, maxHeight: .infinity) }
            else {
                Text("Décoche ce qui doit rester. Aucun fichier n'est effacé ni remplacé.").foregroundStyle(.secondary)
                List(plan, id: \.file) { x in
                    HStack {
                        Toggle("Ranger", isOn: Binding(get: { !off.v.contains(x.file) }, set: { if $0 { off.v.remove(x.file) } else { off.v.insert(x.file) } })).labelsHidden().accessibilityLabel("Ranger \(x.file.lastPathComponent)")
                        Image(nsImage: NSWorkspace.shared.icon(forFile: x.file.path)).resizable().frame(width: 22, height: 22)
                        Text(x.file.lastPathComponent).lineLimit(1).truncationMode(.middle)
                        Spacer(); Image(systemName: "arrow.right").foregroundStyle(.secondary)
                        Text((x.dir.path as NSString).abbreviatingWithTildeInPath).foregroundStyle(.secondary).lineLimit(1).truncationMode(.head).frame(maxWidth: 230, alignment: .trailing)
                    }
                }.scrollContentBackground(.hidden)
            }
            HStack {
                Spacer(); Button("Fermer") { ToolWindow.close("Aperçu du rangement") }
                if !plan.isEmpty {
                    Button("Ranger \(n) fichier\(n > 1 ? "s" : "")") {
                        let l = plan.filter { !off.v.contains($0.file) }; ToolWindow.close("Aperçu du rangement"); TidyLog.shared.told(TidyLog.shared.run("Règles de rangement", l))
                    }.buttonStyle(.borderedProminent).disabled(n == 0)
                }
            }
        }
    }
}

// MARK: - Deux volets

final class FilePane: ObservableObject {
    struct Item: Identifiable, Equatable { var id: URL { url }; let url: URL, dir: Bool, size: Int, date: Date }
    @Published private(set) var dir: URL
    @Published private(set) var items: [Item] = []
    @Published var picked: Set<URL> = []
    @Published var filter = ""
    @Published var order = 0 { didSet { load() } }
    @Published var hidden = false { didSet { load() } }
    @Published private(set) var refused = false
    private var eye: DispatchSourceFileSystemObject?, past: [URL] = [], wait: DispatchWorkItem?
    private let key: String
    init(_ key: String, _ start: URL) { self.key = key; dir = UserDefaults.standard.string(forKey: key).map { URL(fileURLWithPath: $0) }.flatMap { FileManager.default.fileExists(atPath: $0.path) ? $0 : nil } ?? start }

    static func read(_ d: URL, hidden: Bool, order: Int) -> [Item]? {
        let k: [URLResourceKey] = [.isDirectoryKey, .isPackageKey, .fileSizeKey, .contentModificationDateKey]
        guard let l = try? FileManager.default.contentsOfDirectory(at: d, includingPropertiesForKeys: k, options: hidden ? [] : .skipsHiddenFiles) else { return nil }
        return l.map { u in
            let v = try? u.resourceValues(forKeys: Set(k))
            return Item(url: u, dir: v?.isDirectory == true && v?.isPackage != true, size: v?.fileSize ?? 0, date: v?.contentModificationDate ?? .distantPast)
        }.sorted { a, b in
            if a.dir != b.dir { return a.dir }
            switch order {
            case 1 where a.date != b.date: return a.date > b.date
            case 2 where a.size != b.size: return a.size > b.size
            default: return a.url.lastPathComponent.localizedStandardCompare(b.url.lastPathComponent) == .orderedAscending
            }
        }
    }
    func go(_ u: URL, keep: Bool = true) {
        if keep, u != dir { past.append(dir) }
        dir = u; picked = []; filter = ""; UserDefaults.standard.set(u.path, forKey: key); watch(); load()
    }
    var canBack: Bool { !past.isEmpty }
    func back() { if let u = past.popLast() { go(u, keep: false) } }
    func up() { if dir.path != "/" { go(dir.deletingLastPathComponent()) } }
    func load() {
        let d = dir, h = hidden, o = order
        DispatchQueue.global(qos: .userInitiated).async {
            let l = Self.read(d, hidden: h, order: o)
            DispatchQueue.main.async {
                guard d == self.dir else { return }; self.refused = l == nil; if self.items != l ?? [] { self.items = l ?? [] }; self.picked.formIntersection(self.items.map(\.url))
            }
        }
    }
    /// Le volet suit ce qui change dans le dossier, même depuis le Finder.
    func watch() {
        stop(); let fd = Darwin.open(dir.path, O_EVTONLY); guard fd >= 0 else { return }
        let s = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: [.write, .delete, .rename], queue: .main)
        s.setEventHandler { [weak self] in self?.wait?.cancel(); let w = DispatchWorkItem { self?.load() }; self?.wait = w; DispatchQueue.main.asyncAfter(deadline: .now() + 0.2, execute: w) }
        s.setCancelHandler { close(fd) }; s.resume(); eye = s
    }
    func stop() { eye?.cancel(); eye = nil }
    var shown: [Item] { let q = LauncherModel.fold(filter); return q.isEmpty ? items : items.filter { LauncherModel.fold($0.url.lastPathComponent).contains(q) } }
}
final class Panes: ObservableObject {
    let left = FilePane("volet.gauche", FileManager.default.homeDirectoryForCurrentUser), right = FilePane("volet.droit", FileManager.default.homeDirectoryForCurrentUser)
    @Published var side = 0
    var here: FilePane { side == 0 ? left : right }
    var there: FilePane { side == 0 ? right : left }
    func start() { for p in [left, right] { p.watch(); p.load() } }
    func stop() { left.stop(); right.stop() }
    func send(_ l: [URL], to p: FilePane, copy: Bool) {
        guard !l.isEmpty else { return }; let d = p.dir
        DispatchQueue.global(qos: .userInitiated).async {
            let same = l.filter { $0.deletingLastPathComponent().standardizedFileURL == d.standardizedFileURL }, go = copy ? l : l.filter { !same.contains($0) }
            var moves: [TidyBatch.Move] = []; for u in go { if let n = FileOps.move([u], to: d, copy: copy).first { moves.append(.init(from: u.path, to: n.path)) } }
            DispatchQueue.main.async {
                if !copy, !moves.isEmpty { TidyLog.shared.list.insert(TidyBatch(date: Date(), title: "Deux volets", moves: moves), at: 0) }
                self.left.load(); self.right.load(); let n = moves.count
                if n < go.count { Toast.show("exclamationmark.triangle", "\(n) sur \(go.count) : macOS a refusé le reste", seconds: 5) }
                else if copy { Toast.show("doc.on.doc", "\(n) copié\(n > 1 ? "s" : "") dans « \(d.lastPathComponent) »", seconds: 3) }
                else if n > 0 { Toast.show("arrow.right", "\(n) déplacé\(n > 1 ? "s" : "") dans « \(d.lastPathComponent) »", seconds: 8, button: "Annuler") { TidyLog.shared.undo(); self.left.load(); self.right.load() } }
            }
        }
    }
    func folder() {
        if let n = Ask.text("Nom du dossier", "", "Nouveau dossier"), !n.isEmpty, !n.contains("/"), !n.hasPrefix(".") {
            let u = FileOps.free(here.dir, n)
            if (try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: false)) == nil { Toast.show("xmark.octagon", "macOS a refusé de créer ce dossier") }; here.load()
        }
    }
}

struct PanesView: View {
    @StateObject var work: Panes
    static func show() { let p = Panes(); ToolWindow.show("Fichiers à deux volets", CGSize(width: 980, height: 620), onClose: p.stop) { PanesView(work: p) }; p.start() }
    private static func key(_ n: Int) -> KeyEquivalent { KeyEquivalent(Character(UnicodeScalar(n)!)) }
    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 12) { PaneView(pane: work.left, work: work, side: 0); PaneView(pane: work.right, work: work, side: 1) }
            Bar(work: work, here: work.here)
        }
    }
    struct Bar: View {
        @ObservedObject var work: Panes
        @ObservedObject var here: FilePane
        var body: some View {
            let l = Array(here.picked), arrow = work.side == 0 ? "arrow.right" : "arrow.left"
            HStack {
                Button { work.send(l, to: work.there, copy: true) } label: { Label("Copier (F5)", systemImage: "doc.on.doc") }.keyboardShortcut(PanesView.key(NSF5FunctionKey), modifiers: []).disabled(l.isEmpty)
                Button { work.send(l, to: work.there, copy: false) } label: { Label("Déplacer (F6)", systemImage: arrow) }.keyboardShortcut(PanesView.key(NSF6FunctionKey), modifiers: []).disabled(l.isEmpty)
                Button { work.folder() } label: { Label("Nouveau dossier (F7)", systemImage: "folder.badge.plus") }.keyboardShortcut(PanesView.key(NSF7FunctionKey), modifiers: [])
                Spacer()
                Button { if let u = l.first { QuickLook.shared.show(u) } } label: { Label("Aperçu", systemImage: "eye") }.keyboardShortcut("y", modifiers: .command).disabled(l.count != 1)
                Button { FileActions.popUp(l) } label: { Label("Actions", systemImage: "ellipsis.circle") }.disabled(l.isEmpty)
                Button { Trash.shared.add(l); here.load() } label: { Label("Corbeille", systemImage: "trash") }.keyboardShortcut(.delete, modifiers: .command).disabled(l.isEmpty)
            }
        }
    }
}
struct PaneView: View {
    @ObservedObject var pane: FilePane
    @ObservedObject var work: Panes
    let side: Int
    private static let places: [(String, String)] = [
        ("Dossier personnel", "~"), ("Bureau", "~/Desktop"), ("Documents", "~/Documents"), ("Téléchargements", "~/Downloads"), ("Images", "~/Pictures"), ("Applications", "/Applications"),
        ("Disques", "/Volumes")
    ]
    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 6) {
                Button { pane.back() } label: { Image(systemName: "chevron.left") }.disabled(!pane.canBack).accessibilityLabel("Dossier précédent")
                Button { pane.up() } label: { Image(systemName: "chevron.up") }.disabled(pane.dir.path == "/").accessibilityLabel("Dossier parent")
                Menu(pane.dir.path == NSHomeDirectory() ? "Dossier personnel" : pane.dir.lastPathComponent) {
                    ForEach(Self.places, id: \.1) { p in Button(p.0) { pane.go(URL(fileURLWithPath: (p.1 as NSString).expandingTildeInPath)) } }
                    Divider(); Button("Choisir…") { if let u = AskMore.folder("Quel dossier ouvrir ?") { pane.go(u) } }
                    Button("Même dossier que l'autre volet") { pane.go((side == 0 ? work.right : work.left).dir) }
                }
                TextField("Filtrer", text: $pane.filter).textFieldStyle(.roundedBorder).frame(width: 110)
                Menu {
                    Picker("Trier", selection: $pane.order) {
                        Text("Nom").tag(0); Text("Date").tag(1); Text("Taille").tag(2)
                    }.pickerStyle(.inline); Toggle("Fichiers cachés", isOn: $pane.hidden)
                } label: {
                    Image(systemName: "arrow.up.arrow.down")
                }.menuIndicator(.hidden).fixedSize().accessibilityLabel("Tri et affichage")
            }
            List(pane.shown, selection: Binding(get: { pane.picked }, set: { pane.picked = $0; if work.side != side { work.side = side } })) { i in
                HStack(spacing: 7) {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: i.url.path)).resizable().frame(width: 18, height: 18)
                    Text(i.url.lastPathComponent).lineLimit(1).truncationMode(.middle); Spacer()
                    Text(i.dir ? "" : Fmt.bytes(Double(i.size))).font(.caption).foregroundStyle(.secondary)
                    Text(i.date.formatted(.dateTime.day().month(.twoDigits).year(.twoDigits))).font(.caption).monospacedDigit().foregroundStyle(.secondary)
                }.draggable(i.url)
            }
            .contextMenu(forSelectionType: URL.self) { l in
                if !l.isEmpty { Button("Toutes les actions…") { DispatchQueue.main.async { FileActions.popUp(Array(l)) } } }
            } primaryAction: { l in
                if l.count == 1, let u = l.first, pane.items.first(where: { $0.url == u })?.dir == true { pane.go(u) } else { l.forEach { NSWorkspace.shared.open($0) } }
            }
            .dropDestination(for: URL.self) { l, _ in work.send(l.filter(\.isFileURL), to: pane, copy: NSEvent.modifierFlags.contains(.option)); return true }
            .scrollContentBackground(.hidden)
            .overlay { if pane.refused { VStack(spacing: 8) { Text("macOS ne laisse pas Bulle lire ce dossier."); Button("Ouvrir les réglages d'accès") { Run.settings("com.apple.preference.security?Privacy_FilesAndFolders") } } } }
            Text(pane.picked.isEmpty ? "\(pane.shown.count) éléments" : "\(pane.picked.count) sur \(pane.shown.count)").font(.caption).foregroundStyle(.secondary)
        }
        .padding(10).tile(16).overlay { RoundedRectangle(cornerRadius: 16).strokeBorder(Color.accentColor.opacity(work.side == side ? 0.8 : 0), lineWidth: 1.5).allowsHitTesting(false) }
        .simultaneousGesture(TapGesture().onEnded { work.side = side })
    }
}

// MARK: - Groupes d'onglets

struct TabGroup: Codable, Equatable, Identifiable {
    struct Page: Codable, Equatable { var title = "", url = "" }
    var id = UUID(), name = "", date = Date.distantPast, browser = "", pages: [Page] = []
    /// Seulement des pages web, une fois chacune.
    static func pages(_ l: [Tabs.Tab]) -> [Page] { var s = Set<String>(); return l.filter { ["http", "https"].contains(URL(string: $0.url)?.scheme ?? "") && s.insert($0.url).inserted }.map { Page(title: $0.title, url: $0.url) } }
}
final class TabGroups: Stored<TabGroup> {
    static let shared = TabGroups("onglets", like: TabGroup())
    func save(into g: TabGroup? = nil) {
        let l = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular && $0.bundleIdentifier.map(Tabs.handles) == true }
        guard !l.isEmpty else { Toast.show("square.on.square", "Ouvre d'abord Safari, Chrome, Brave, Edge, Vivaldi ou Arc"); return }
        if l.count == 1 { take(l[0], g) } else { let m = Pop(); for a in l { m.add("Onglets de \(a.localizedName ?? "ce navigateur")") { self.take(a, g) } }; m.popUp() }
    }
    private func take(_ a: NSRunningApplication, _ g: TabGroup?) {
        guard let id = a.bundleIdentifier else { return }
        Tabs.list(id, privately: false) { l in
            let p = TabGroup.pages(l)
            guard !p.isEmpty else { Toast.show("square.on.square", "Aucun onglet lisible. L'accord se donne dans Confidentialité et sécurité > Automatisation", seconds: 6); return }
            if let g { if let i = self.list.firstIndex(where: { $0.id == g.id }) { self.list[i].pages = p; self.list[i].browser = id; self.list[i].date = Date() } }
            else {
                let info =
                    "\(p.count) onglets de \(a.localizedName ?? "")."
                    + (id == "com.apple.Safari" ? " Safari ne dit pas quelles fenêtres sont privées : ferme-les avant si tu ne veux pas les garder." : " Les fenêtres privées sont laissées de côté.")
                guard let n = Ask.text("Nom du groupe", info, "Groupe du \(Date().formatted(date: .abbreviated, time: .omitted))"), !n.isEmpty else { return }
                self.list.insert(TabGroup(name: n, date: Date(), browser: id, pages: p), at: 0)
            }
            Command.forget(); Toast.show("checkmark", "\(p.count) onglets enregistrés", seconds: 3)
        }
    }
    func open(_ g: TabGroup) {
        guard g.pages.count <= 25 || AskMore.confirm("Ouvrir \(g.pages.count) onglets ?", "« \(g.name) »", ok: "Ouvrir") else { return }
        if NSWorkspace.shared.urlForApplication(withBundleIdentifier: g.browser) != nil { Tabs.open(g.browser, g.pages.map(\.url)) } else { g.pages.compactMap { URL(string: $0.url) }.forEach { NSWorkspace.shared.open($0) } }
    }
}
struct TabGroupsView: View {
    @ObservedObject private var store = TabGroups.shared
    static func show() { ToolWindow.show("Groupes d'onglets", CGSize(width: 540, height: 500)) { TabGroupsView() } }
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if store.list.isEmpty { Text("Aucun groupe. Ouvre les pages dont tu as besoin, puis enregistre-les d'un coup.").foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity) }
            else { ScrollView { VStack(spacing: 8) { ForEach(store.list) { g in
                DisclosureGroup {
                    VStack(alignment: .leading, spacing: 4) { ForEach(g.pages, id: \.url) { p in HStack {
                        Button { if let u = URL(string: p.url) { NSWorkspace.shared.open(u) } } label: { Text(p.title.isEmpty ? p.url : p.title).lineLimit(1).truncationMode(.middle) }.buttonStyle(.link).help(p.url)
                        Spacer()
                                            Button {
                                                if let i = store.list.firstIndex(where: { $0.id == g.id }) { store.list[i].pages.removeAll { $0.url == p.url } }
                                            } label: {
                                                Image(systemName: "xmark")
                                            }.buttonStyle(.plain).accessibilityLabel("Retirer \(p.title)")
                    } } }.padding(.top, 6)
                } label: { HStack {
                    VStack(alignment: .leading, spacing: 2) { Text(g.name).fontWeight(.semibold); Text("\(g.pages.count) onglets, \(g.date.formatted(date: .abbreviated, time: .omitted))").font(.caption).foregroundStyle(.secondary) }
                    Spacer()
                    Button("Rouvrir") { store.open(g) }.accessibilityLabel("Rouvrir \(g.name)")
                    Menu("Autres actions") {
                        Button("Remplacer par les onglets ouverts") { store.save(into: g) }
                        Button("Copier les adresses") { Clipboard.shared.copy(g.pages.map(\.url).joined(separator: "\n")); Toast.show("doc.on.doc", "\(g.pages.count) adresses copiées", seconds: 2) }
                        Button("Renommer…") { if let n = Ask.text("Nouveau nom", "", g.name), !n.isEmpty, let i = store.list.firstIndex(where: { $0.id == g.id }) { store.list[i].name = n; Command.forget() } }
                        Button("Retirer de la liste") { store.list.removeAll { $0.id == g.id }; Command.forget() }
                    }.menuStyle(.borderlessButton).fixedSize().accessibilityLabel("Autres actions pour \(g.name)")
                } }.padding(10).tile(14)
            } } } }
            Button("Enregistrer mes onglets…") { store.save() }.buttonStyle(.borderedProminent)
        }
    }
}
