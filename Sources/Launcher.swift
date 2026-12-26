import AppKit
import CoreServices
import QuickLookUI
import SwiftUI

struct Entry: Identifiable {
    enum Kind { case app, file, web, calc, clip, command, word }
    let id: String
    let name: String
    let kind: Kind
    var icon: NSImage?
    var symbol = "globe"
    var detail: String?
    var value = ""                       // texte à copier
    var clip: Clip?
    var run: (() -> Void)?
}

final class LauncherModel: ObservableObject {
    static let shared = LauncherModel()
    @Published var query = "" { didSet { if query != oldValue { moved = false; search() } } }
    @Published var apps: [Entry] = []
    @Published var recents: [Entry] = []
    @Published var results: [Entry] = []
    @Published var selection = 0
    @Published var shown = false
    @Published var clips = false { didSet { selection = 0; search() } }      // affiche l'historique du presse-papiers
    @Published var openCount = 0          // redonne le focus au champ à chaque ouverture
    var close: () -> Void = {}
    private(set) var moved = false        // l'utilisateur parcourt la liste : Espace montre un aperçu
    private var process: Process?
    private var debounce: DispatchWorkItem?

    @Published var filters: Set<FileFilter> = [] { didSet { search() } }
    @Published var kind: ClipKind? { didSet { selection = 0; search() } }
    @Published var marked: Set<String> = []                                  // choisis avec ⌘ + clic
    private var base: [Entry] = [], tail: [Entry] = [], files: [Entry] = [], late: [String: [Entry]] = [:]
    private func compose() { var ids = Set<String>(); results = (base + files + SearchMore.order.flatMap { late[$0] ?? [] } + tail).filter { ids.insert($0.id).inserted } }

    var grid: Bool { query.isEmpty && !clips && filters.isEmpty }
    var visible: [Entry] { grid ? apps : results }

    private static let cache = Store.folder.appending(path: "apps.json")

    /// Affiche tout de suite la liste gardée, puis la met à jour en arrière-plan.
    func loadApps() {
        DispatchQueue.global(qos: .userInitiated).async {
            if let d = try? Data(contentsOf: Self.cache), let old = try? JSONDecoder().decode([[String]].self, from: d) {
                let list = old.filter { $0.count == 2 && FileManager.default.fileExists(atPath: $0[1]) }.map { Self.app($0[0], $0[1]) }
                DispatchQueue.main.async { if self.apps.isEmpty { self.apps = list } }
            }
            let roots = ["/Applications", "/System/Applications", "/System/Cryptexes/App/System/Applications", NSHomeDirectory() + "/Applications"]
            var found: [String: String] = [:]
            for root in roots {
                guard let walker = FileManager.default.enumerator(at: URL(fileURLWithPath: root), includingPropertiesForKeys: nil, options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { continue }
                for case let url as URL in walker {
                    if walker.level > 3 { walker.skipDescendants(); continue }
                    guard url.pathExtension == "app" else { continue }
                    var name = FileManager.default.displayName(atPath: url.path)
                    if name.hasSuffix(".app") { name.removeLast(4) }
                    if found[name] == nil { found[name] = url.path }
                }
            }
            let sorted = found.sorted { $0.key.localizedStandardCompare($1.key) == .orderedAscending }
            try? JSONEncoder().encode(sorted.map { [$0.key, $0.value] }).write(to: Self.cache, options: .atomic)
            let list = sorted.map { Self.app($0.key, $0.value) }
            DispatchQueue.main.async { if list.map(\.id) != self.apps.map(\.id) { self.apps = list } }
        }
    }

    private static func app(_ name: String, _ path: String) -> Entry { Entry(id: path, name: name, kind: .app, icon: NSWorkspace.shared.icon(forFile: path).fitted(58)) }

    /// Fichiers ouverts ces derniers jours, relus à chaque ouverture.
    func loadRecents() {
        Shell.run("/usr/bin/mdfind", ["-onlyin", NSHomeDirectory(), "kMDItemLastUsedDate >= $time.now(-604800) && kMDItemContentTypeTree != 'public.folder' && kMDItemContentTypeTree != 'com.apple.application'"], timeout: 4) { data in
            DispatchQueue.global(qos: .userInitiated).async {
                let list = String(decoding: data ?? Data(), as: UTF8.self).rows.filter(Self.personal).compactMap { p -> (String, Date)? in
                    guard let item = MDItemCreate(nil, p as CFString), let d = MDItemCopyAttribute(item, kMDItemLastUsedDate) as? Date else { return nil }
                    return (p, d)
                }.sorted { $0.1 > $1.1 }.prefix(5).map { Self.file($0.0) }
                DispatchQueue.main.async { if list.map(\.id) != self.recents.map(\.id) { self.recents = list } }
            }
        }
    }

    private static func personal(_ p: String) -> Bool {
        !p.hasPrefix(NSHomeDirectory() + "/Library/") && !p.contains("/.") && !p.contains("/node_modules/") && !p.hasSuffix(".app")
    }

    static func file(_ path: String) -> Entry { Entry(id: path, name: (path as NSString).lastPathComponent, kind: .file, icon: NSWorkspace.shared.icon(forFile: path).fitted(38)) }

    static func fold(_ s: String) -> String {
        let t = s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
        return t.utf8.contains(0xC5) || t.utf8.contains(0xC3) ? t.replacingOccurrences(of: "œ", with: "oe").replacingOccurrences(of: "æ", with: "ae") : t      // « coeur » trouve « cœur »
    }

    /// Premier mot → site. « yt panneaux solaires »
    static let sites: [(key: String, name: String, url: String)] = [
        ("yt", "YouTube", "https://www.youtube.com/results?search_query="), ("w", "Wikipédia", "https://fr.wikipedia.org/w/index.php?search="),
        ("gh", "GitHub", "https://github.com/search?q="), ("maps", "Plans", "https://maps.apple.com/?q="), ("wa", "WolframAlpha", "https://www.wolframalpha.com/input?i="),
        ("sch", "Google Scholar", "https://scholar.google.com/scholar?q="), ("hal", "HAL", "https://hal.science/search/index?q="), ("tr", "DeepL", "https://www.deepl.com/translator#fr/en/"),
        ("img", "Google Images", "https://www.google.com/search?udm=2&q="), ("sp", "Spotify", "https://open.spotify.com/search/")]

    private func special(_ raw: String) -> [Entry] {
        var out: [Entry] = []
        let parts = raw.split(separator: " ", maxSplits: 1).map(String.init)
        if parts.count == 2, let s = Self.sites.first(where: { $0.key == parts[0].lowercased() }), let q = parts[1].addingPercentEncoding(withAllowedCharacters: .alphanumerics), let url = URL(string: s.url + q) {
            out.append(Entry(id: "site", name: "\(s.name) : \(parts[1])", kind: .command, symbol: "arrow.up.right.square", detail: "Ouvrir dans le navigateur") { NSWorkspace.shared.open(url) })
        }
        if parts.count == 2, ["def", "définir", "definir", "dico"].contains(parts[0].lowercased()) {
            let word = parts[1] as NSString
            if let d = DCSCopyTextDefinition(nil, word, CFRange(location: 0, length: word.length))?.takeRetainedValue() as String? {
                out.append(Entry(id: "mot", name: parts[1], kind: .word, symbol: "character.book.closed.fill", detail: d.count > 420 ? d.prefix(420).split(separator: " ").dropLast().joined(separator: " ") + "…" : d, value: d))
            } else { out.append(Entry(id: "mot", name: "« \(parts[1]) » est absent du dictionnaire de macOS", kind: .word, symbol: "character.book.closed")) }
        }
        if let t = Countdown.parse(raw) {
            out.append(
                Entry(
                    id: "minuteur", name: "Minuteur de \(Countdown.format(Int(t.minutes * 60)))\(t.label == "Minuteur" ? "" : " : \(t.label)")", kind: .command, symbol: "timer",
                    detail: "Entrée pour démarrer"
                ) { Countdown.shared.start(minutes: t.minutes, label: t.label) })
        }
        return out
    }

    func search() {
        selection = 0
        debounce?.cancel()
        process?.terminate()
        process = nil
        let raw = query.trimmingCharacters(in: .whitespaces), q = Self.fold(raw), board = Clipboard.shared
        if clips {
            if Safe.sharing { results = []; return }        // écran partagé : rien de copié à montrer
            let pinned = Set(board.pins.compactMap(\.text))
            results = (board.pins + board.items.filter { !($0.text.map(pinned.contains) ?? false) }).filter { c in
                (kind == nil || ClipKind.of(c) == kind) && (q.isEmpty || Self.fold((c.text ?? c.title) + " " + (c.title2 ?? "") + " " + c.app).contains(q))
            }.map(Self.clip)
            return
        }
        base = []; tail = []; files = []; late = [:]
        guard filters.isEmpty else { results = []; if !raw.isEmpty || !filters.subtracting([.content]).isEmpty { later(raw) }; return }
        guard !raw.isEmpty else { results = []; return }
        let calc = Calc.answer(raw).map { [Entry(id: "calcul", name: $0.text, kind: .calc, symbol: "equal", detail: "Entrée pour copier le résultat", value: $0.copy)] } ?? []
        let science = Science.answers(raw).enumerated().map { i, f in
            Entry(
                id: "science:\(i)", name: f.name, kind: .command, symbol: f.symbol, detail: f.detail,
                run: { if let r = f.run { r() } else if !f.copy.isEmpty { Clipboard.shared.copy(f.copy); Toast.show("doc.on.doc", "Résultat copié", seconds: 2) } })
        }
        let panes = raw.count < 3 ? [] : MacPanes.matching(q).prefix(2).map { p in Entry(id: "reglage:" + p.id, name: "Réglage : " + p.name, kind: .command, symbol: "gearshape", detail: "Réglages Système") { Run.settings(p.id) } }
        let formulas = Formulas.shared.matching(raw).prefix(2).map { f in Entry(id: "formule:" + f.name, name: f.formula, kind: .command, symbol: "function", detail: f.name + " · " + f.note) { Clipboard.shared.copy(f.formula) } }
        let copied = raw.count < 2 ? [] : (board.pins + board.items).filter { Self.fold($0.text ?? $0.title).contains(q) }.prefix(2).map(Self.clip)
        let commands = Command.matching(q).prefix(4).map { c in Entry(id: "cmd:" + c.name, name: tr(c.name), kind: .command, symbol: c.symbol, detail: "Commande", run: c.run) }
        let typos = opt("search.typos"), habits = opt("search.habits"), chosen = habits ? Habits.chosen(q) : nil
        let ranked = apps.compactMap { a -> (Double, Entry)? in Match.rank(q, Self.fold(a.name), a.name, typos: typos).map { (a.id == chosen ? -10 : Double($0) - (habits ? min(Habits.score(a.id), 9) / 10 : 0), a) } }
        let matches = special(raw) + (science.isEmpty ? calc : science) + ranked.sorted { $0.0 < $1.0 }.prefix(5).map(\.1) + commands + panes + formulas
        let web = Entry(id: "web", name: "Rechercher « \(raw) » sur le web", kind: .web)
        base = SearchMore.instant(raw, q) + matches
        tail = copied + [Wish.entry(raw), SearchMore.last(raw)].compactMap { $0 } + [web]
        compose()
        guard raw.count >= 2 else { return }
        later(raw)
    }

    private func later(_ raw: String) {
        let q = Self.fold(raw), current = { [weak self] in self.map { !$0.clips && $0.query.trimmingCharacters(in: .whitespaces) == raw } ?? false }
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.findFiles(raw) { l in if current() { self.files = l; self.compose() } }
            if self.filters.isEmpty { SearchMore.later(raw, q) { k, l in if current() { self.late[k] = k == "onglets" ? (self.late[k] ?? []) + l : l; self.compose() } } }
        }
        debounce = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.18, execute: work)
    }

    private static func clip(_ c: Clip) -> Entry {
        Entry(id: (c.pinned ? "epingle:" : "copie:") + c.id.uuidString, name: c.title2 ?? c.title, kind: .clip, icon: c.icon(), symbol: c.pinned ? "pin.fill" : "doc.on.clipboard",
              detail: [c.app, Prefs.shared.pasteDirect && AXIsProcessTrusted() ? "Entrée pour coller" : "Entrée pour copier à nouveau"].filter { !$0.isEmpty }.joined(separator: " · "), clip: c)
    }

    /// Fichiers via l'index Spotlight.
    private func findFiles(_ q: String, then: @escaping ([Entry]) -> Void) {
        let p = Process(), pipe = Pipe()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/mdfind")
        let many = !filters.isEmpty, habits = opt("search.habits"), away = optL("search.exclude"), folders = filters.contains(.folder)
        p.arguments = ["-onlyin", FileFilter.root, FileFilter.query(q, filters, content: opt("search.content") || filters.contains(.content))]
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return }
        process = p
        DispatchQueue.global(qos: .userInitiated).async {
            var data = Data()
            while data.count < 200_000 {
                let chunk = pipe.fileHandleForReading.availableData
                if chunk.isEmpty { break }
                data.append(chunk)
            }
            p.terminate()
            // En étapes typées : d'un seul tenant, certains compilateurs abandonnent.
            let library = NSHomeDirectory() + "/Library/"
            func kept(_ f: String) -> Bool {
                let mine = folders ? !f.hasPrefix(library) && !f.contains("/.") : Self.personal(f)
                return mine && !FileFilter.excluded(f, away)
            }
            func rank(_ f: String) -> Double {
                let used: Double = habits ? -8 * min(Habits.score(f), 9) : 0
                return used + Double((f as NSString).lastPathComponent.count)
            }
            let found: [String] = String(decoding: data, as: UTF8.self).rows.filter(kept)
            let ranked: [(String, Double)] = found.map { (f: String) -> (String, Double) in (f, rank(f)) }
            let ordered = ranked.sorted { (a: (String, Double), b: (String, Double)) -> Bool in a.1 < b.1 }
            let paths: [String] = ordered.prefix(many ? 40 : 4).map { (x: (String, Double)) -> String in x.0 }
            let entries = paths.filter { FileManager.default.fileExists(atPath: $0) }.map(Self.file)
            DispatchQueue.main.async { then(entries) }
        }
    }

    func move(_ delta: Int) {
        guard !visible.isEmpty else { return }
        moved = true
        selection = min(max(selection + delta, 0), visible.count - 1)
    }

    func open(_ e: Entry) {
        if e.kind == .calc, e.value.isEmpty { return }            // taux de change en cours de lecture
        if NSEvent.modifierFlags.contains(.command), e.kind == .file || e.kind == .app, !NSEvent.modifierFlags.contains(.shift) { close(); NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: e.id)]); return }
        let q = Self.fold(query.trimmingCharacters(in: .whitespaces))
        if e.kind == .app || e.kind == .file { Habits.note(e.id, q) }
        if e.kind != .clip { SearchHistory.shared.note(query) }
        if let s = Self.sites.first(where: { e.id == "site" && query.lowercased().hasPrefix($0.key + " ") }) { UserDefaults.standard.set([s.name, s.url], forKey: "dernierSite") }
        close()
        switch e.kind {
        case .app: DockModel.shared.open(e.id)
        case .file: NSWorkspace.shared.open(URL(fileURLWithPath: e.id))
        case .calc:
            if let n = Calc.answer(query)?.variable { Calc.vars[n] = Calc.pending }
            Calc.last = Calc.pending; Clipboard.shared.copy(e.value); CalcHistory.shared.note(query, e.name)
        case .clip: if let c = e.clip { Clipboard.shared.paste(c.content) }
        case .command: DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { e.run?() }
        case .word: if !e.value.isEmpty, let w = e.name.addingPercentEncoding(withAllowedCharacters: .alphanumerics), let u = URL(string: "dict://" + w) { NSWorkspace.shared.open(u) }
        case .web:
            var c = URLComponents(string: "https://www.google.com/search")!
            c.queryItems = [URLQueryItem(name: "q", value: query)]
            if let url = c.url { NSWorkspace.shared.open(url) }
        }
    }

    /// Coup d'œil sur le fichier sélectionné. Vrai si un aperçu s'est ouvert.
    func quickLook() -> Bool {
        guard visible.indices.contains(selection) else { return false }
        let e = visible[selection]
        let file: URL? = e.kind == .file ? URL(fileURLWithPath: e.id) : { if case .files(let u)? = e.clip?.content { u.first } else { nil } }()
        guard let file else { return false }
        QuickLook.shared.show(file)
        return true
    }

    func openSelection() { if visible.indices.contains(selection) { open(visible[selection]) } }
}

/// Panneau Coup d'œil de macOS, au-dessus de la recherche.
final class QuickLook: NSObject, QLPreviewPanelDataSource {
    static let shared = QuickLook()
    private var url: URL?
    static var visible: Bool { QLPreviewPanel.sharedPreviewPanelExists() && QLPreviewPanel.shared().isVisible }

    func show(_ u: URL) {
        guard let p = QLPreviewPanel.shared() else { return }
        if p.isVisible { p.orderOut(nil); return }
        url = u
        p.dataSource = self
        p.level = NSWindow.Level(rawValue: NSWindow.Level.popUpMenu.rawValue + 1)
        p.hidesOnDeactivate = false
        p.reloadData()
        p.orderFrontRegardless()
    }
    static func hide() { if visible { QLPreviewPanel.shared().orderOut(nil) } }
    func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int { url == nil ? 0 : 1 }
    func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> (any QLPreviewItem)! { url as NSURL? }
}

struct LauncherView: View {
    @ObservedObject var model = LauncherModel.shared
    @ObservedObject private var clipboard = Clipboard.shared
    @FocusState private var focused: Bool
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 6), count: 5)

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 34, style: .continuous)
        VStack(spacing: 12) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass").font(.bulle(size: 17, weight: .semibold))
                TextField("Rechercher", text: $model.query, prompt: Text(model.clips ? "Rechercher dans le presse-papiers" : "Rechercher").foregroundStyle(Look.ink.opacity(0.65)))
                    .textFieldStyle(.plain).font(.bulle(size: 18)).focused($focused)
                    .onSubmit { model.openSelection() }
                    .onKeyPress(.downArrow) { model.move(model.grid ? 5 : 1); return .handled }
                    .onKeyPress(.upArrow) { model.move(model.grid ? -5 : -1); return .handled }
                    .onKeyPress(.rightArrow) { guard model.grid else { return .ignored }; model.move(1); return .handled }
                    .onKeyPress(.space) { model.moved && model.quickLook() ? .handled : .ignored }
                    .onKeyPress(characters: ["k"], phases: .down) { k in guard k.modifiers == .command, let e = model.visible[safe: model.selection] else { return .ignored }; EntryActions.popUp(e); return .handled }
                    .onKeyPress(characters: .decimalDigits, phases: .down) { k in
                        guard k.modifiers == .command, model.clips, let n = Int(String(k.key.character)), n > 0, let e = model.results[safe: n - 1] else { return .ignored }; model.open(e)
                        return .handled
                    }
                    .onKeyPress(characters: ["y"], phases: .down) { $0.modifiers == .command && model.quickLook() ? .handled : .ignored }
                    .onKeyPress(.leftArrow) { guard model.grid else { return .ignored }; model.move(-1); return .handled }
            }
            .padding(.horizontal, 16).frame(height: 44).tile(22)

            if !model.query.isEmpty || !model.filters.isEmpty || model.clips { chips }
            HStack(spacing: 12) {
            ScrollViewReader { proxy in
                ScrollView(showsIndicators: false) {
                    if model.grid { grid } else if model.clips && model.results.isEmpty { noClips } else { list }
                }
                .onChange(of: model.selection) { _, i in
                    if model.visible.indices.contains(i) { proxy.scrollTo(model.visible[i].id) }
                }
            }
            if opt("search.preview") { EntryPreview(entry: model.visible[safe: model.selection]) }
            }

            HStack(spacing: 10) {
                Button { model.clips.toggle() } label: {
                    Image(systemName: "clipboard.fill").font(.bulle(size: 14, weight: .semibold)).frame(width: 46, height: 32).tile(12, active: model.clips)
                }
                .buttonStyle(PressStyle()).help("Presse-papiers").accessibilityLabel("Presse-papiers")
                if model.clips && !clipboard.items.isEmpty {
                    Button("Effacer l'historique") { clipboard.clear(); model.clips = true }
                        .buttonStyle(PressStyle()).font(.bulle(size: 12, weight: .medium)).padding(.horizontal, 12).frame(height: 32).tile(12)
                }
                Spacer()
                footer("wifi", "Wi-Fi") { Run.settings("com.apple.wifi-settings-extension") }
                footer("gearshape.fill", "Réglages") { Run.settings() }
                footer("lock.fill", "Verrouiller") { Private.lockScreen() }
            }
        }
        .padding(18)
        .frame(width: LauncherFrame.size.width, height: LauncherFrame.size.height)
        .bulleGlass(shape, tint: Look.panel)
        .scaleEffect(model.shown ? 1 : 0.88, anchor: .bottomLeading)
        .opacity(model.shown ? 1 : 0)
        .padding(20)
        .onChange(of: model.openCount) { focused = true }
    }

    private var chips: some View {
        ScrollView(.horizontal, showsIndicators: false) { HStack(spacing: 6) {
            if model.clips { ForEach(ClipKind.chips) { k in chip(k.rawValue, model.kind == k) { model.kind = model.kind == k ? nil : k } } }
            else { ForEach(FileFilter.allCases) { f in chip(f.rawValue, model.filters.contains(f)) { if model.filters.contains(f) { model.filters.remove(f) } else { model.filters.insert(f) } } } }
        } }
    }
    private func chip(_ t: String, _ on: Bool, _ act: @escaping () -> Void) -> some View {
        Button(t, action: act).buttonStyle(PressStyle()).font(.bulle(size: 11.5, weight: .medium)).padding(.horizontal, 10).frame(height: 24).tile(12, active: on)
    }

    private var grid: some View {
        VStack(alignment: .leading, spacing: 10) {
            if !SearchHistory.shared.list.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) { HStack(spacing: 6) {
                    Image(systemName: "clock").font(.bulle(size: 11)).opacity(0.7)
                    ForEach(SearchHistory.shared.list.prefix(8), id: \.self) { t in chip(t, false) { model.query = t } }
                    chip("Effacer", false) { SearchHistory.shared.clear(); model.openCount += 1 }
                } }
            }
            if !model.recents.isEmpty {
                HStack(spacing: 8) {
                    ForEach(model.recents) { f in
                        Button { model.open(f) } label: {
                            HStack(spacing: 6) {
                                if let i = f.icon { Image(nsImage: i).resizable().frame(width: 20, height: 20) }
                                Text(f.name).font(.bulle(size: 10.5)).lineLimit(1).truncationMode(.middle)
                            }
                            .padding(.horizontal, 7).frame(maxWidth: .infinity).frame(height: 32).tile(11)
                        }
                        .buttonStyle(PressStyle()).help(f.id)
                    }
                }
            }
            appGrid
        }
    }

    private var appGrid: some View {
        LazyVGrid(columns: columns, spacing: 8) {
            ForEach(Array(model.apps.enumerated()), id: \.element.id) { i, app in
                Button { model.open(app) } label: {
                    VStack(spacing: 5) {
                        if let icon = app.icon { IconImage(image: icon, size: 58) }
                        Text(app.name).font(.bulle(size: 11)).lineLimit(1)
                    }
                    .frame(maxWidth: .infinity).padding(.vertical, 7).padding(.horizontal, 3)
                    .background(Look.ink.opacity(i == model.selection ? 0.18 : 0), in: .rect(cornerRadius: 16))
                }
                .buttonStyle(PressStyle())
                .overlay(AltClick { EntryActions.popUp(app) })
                .onDrag { ClipActions.provider(app) }
            }
        }
    }

    private var noClips: some View {
        VStack(spacing: 12) {
            if !Prefs.shared.clipboard {
                Text("L'historique est désactivé dans les réglages de Bulle.")
            } else if !Clipboard.allowed {
                Text("macOS doit d'abord autoriser Bulle à lire ce que tu copies.")
                Button("Autoriser…") { model.close(); clipboard.ask() }
                    .buttonStyle(PressStyle()).padding(.horizontal, 14).padding(.vertical, 8).tile(12)
            } else {
                Text(model.query.isEmpty ? "Rien de copié depuis l'ouverture de Bulle." : "Aucune copie ne correspond.")
            }
        }
        .font(.bulle(size: 14)).opacity(0.85).frame(maxWidth: .infinity).padding(.top, 150)
    }

    private var list: some View {
        VStack(spacing: 4) {
            ForEach(Array(model.results.enumerated()), id: \.element.id) { i, e in
                Button { if NSEvent.modifierFlags.contains(.command), e.kind == .file || e.kind == .clip { if model.marked.contains(e.id) { model.marked.remove(e.id) } else { model.marked.insert(e.id) } } else { model.open(e) } } label: {
                    HStack(spacing: 13) {
                        if let icon = e.icon {
                            Image(nsImage: icon).resizable().frame(width: 38, height: 38)
                        } else {
                            Image(systemName: e.symbol).font(.bulle(size: 18)).frame(width: 38, height: 38).tile(10)
                        }
                        VStack(alignment: .leading, spacing: 1) {
                            Text(e.name).font(.bulle(size: 15, weight: .medium)).lineLimit(1).truncationMode(.middle)
                            if let d = e.kind == .file ? (e.id as NSString).deletingLastPathComponent.replacingOccurrences(of: NSHomeDirectory(), with: "~") : e.detail {
                                Text(d).font(.bulle(size: 11)).opacity(0.75).lineLimit(e.kind == .word ? 8 : 1).truncationMode(e.kind == .word ? .tail : .middle).multilineTextAlignment(.leading)
                            }
                        }
                        Spacer(minLength: 0)
                        if model.marked.contains(e.id) { Image(systemName: "checkmark.circle.fill") }
                        if model.clips, i < 9 { Text("⌘\(i + 1)").font(.bulle(size: 11)).opacity(0.55) }
                        if model.clips, let c = e.clip, c.text != nil {
                            Button { clipboard.togglePin(c); model.search() } label: { Image(systemName: clipboard.isPinned(c) ? "pin.slash.fill" : "pin").font(.bulle(size: 13)).frame(width: 28, height: 28) }
                                .buttonStyle(PressStyle()).help(clipboard.isPinned(c) ? "Ne plus garder" : "Garder, même après fermeture").accessibilityLabel(clipboard.isPinned(c) ? "Ne plus garder" : "Garder")
                        }
                    }
                    .padding(.horizontal, 12).padding(.vertical, 8)
                    .background(Look.ink.opacity(i == model.selection ? 0.2 : 0), in: .rect(cornerRadius: 18, style: .continuous))
                }
                .buttonStyle(PressStyle())
                .overlay(AltClick { model.selection = i; EntryActions.popUp(e) })
                .onDrag { ClipActions.provider(e) }
            }
        }
    }

    private func footer(_ symbol: String, _ help: String, _ action: @escaping () -> Void) -> some View {
        Button { action(); model.close() } label: {
            Image(systemName: symbol).font(.bulle(size: 14, weight: .semibold)).frame(width: 46, height: 32).tile(12)
        }
        .buttonStyle(PressStyle()).help(help)
    }
}
