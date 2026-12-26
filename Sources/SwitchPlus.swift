import AppKit
import SwiftUI
import Vision

let previewOptions = OptGroup(name: "Aperçus et sélecteur", symbol: "macwindow.on.rectangle", list: [
    num("prev.size", "Taille des miniatures", "", 100, 70...180, 5, "%"),
    num("prev.delay", "Délai avant l'aperçu", "", 0.45, 0.1...1.5, 0.05, "s"),
    rows("prev.never", "Pas d'aperçu pour ces apps", "Un nom par ligne."),
    tog("prev.titles", "Titres seulement, sans miniature"),
    pick("prev.sort", "Ordre des fenêtres", "", ["Récentes d'abord", "Par titre", "Ordre fixe"]),
    tog("prev.minimized", "Fenêtres réduites en dernier", "", true),
    tog("prev.extras", "Commandes propres à l'app dans l'aperçu", "Lecture pour la musique, prochaine réunion pour Calendrier.", true),
    tog("prev.recent", "Derniers fichiers d'une app fermée", "Trouvés par Spotlight, au survol de son icône."),
    tog("prev.tabs", "Onglets du navigateur dans l'aperçu", "macOS demandera une fois l'autorisation de piloter chaque navigateur."),
    rows("prev.actions", "Actions rapides par app", "App = Nom > action. Exemple : Safari = Fenêtre privée > touche:⇧⌘N", "Safari = Fenêtre privée > touche:⇧⌘N\nGoogle Chrome = Navigation privée > touche:⇧⌘N"),
    rows("prev.private", "Apps sensibles", "Miniature floutée partout dans Bulle. Un nom par ligne.", "Mots de passe\n1Password\nBitwarden\nKeePassXC"),
    tog("prev.freeze", "Ne jamais actualiser la miniature des apps sensibles", "", true),
    pick("switch.view", "Sélecteur de fenêtres", "", ["En ligne", "En grille", "En liste"]),
    pick("switch.place", "Position du sélecteur", "", ["Au centre", "Près du curseur"]),
    tog("switch.sticky", "Garder le sélecteur ouvert sans tenir la touche"),
    tog("switch.apps", "Une seule carte par app"),
    tog("switch.hidden", "Montrer aussi les fenêtres réduites et des apps masquées"),
    tog("switch.here", "Seulement l'écran du curseur"),
    pick("switch.sort", "Ordre", "", ["Récentes d'abord", "Par titre", "Par app"]),
    tog("switch.closed", "Se souvenir des documents fermés", "Seulement en mémoire, pour les rouvrir. Demande l'accessibilité."),
])

enum Private2 {
    static func hidden(_ app: String) -> Bool { let q = LauncherModel.fold(app); return optL("prev.private").contains { LauncherModel.fold($0) == q } }
}

/// Fenêtres citées partout de la même façon.
enum WindowOrder {
    static func sorted(_ l: [WindowItem], _ how: Int) -> [WindowItem] {
        switch how {
        case 1: l.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        case 2: l.enumerated().sorted { ($0.element.app, $0.offset) < ($1.element.app, $1.offset) }.map(\.element)
        default: l
        }
    }
    static func matching(_ l: [WindowItem], _ q: String) -> [WindowItem] {
        let words = LauncherModel.fold(q).split(separator: " ")
        return words.isEmpty ? l : l.filter { w in let t = LauncherModel.fold(w.app + " " + w.title); return words.allSatisfy { t.contains($0) } }
    }
    static func onePerApp(_ l: [WindowItem]) -> [WindowItem] { var seen = Set<pid_t>(); return l.filter { seen.insert($0.pid).inserted } }
    /// Fenêtres réduites ou d'apps masquées, lues par l'accessibilité.
    static func away(known: Set<CGWindowID>) -> [WindowItem] {
        guard AXIsProcessTrusted() else { return [] }
        return NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }.flatMap { r in
            AppWindows.list(r).filter { $0.minimized || r.isHidden }.compactMap { w in
                let id = AppWindows.id(w.element)
                return id == 0 || known.contains(id) ? nil : WindowItem(id: id, pid: r.processIdentifier, app: r.localizedName ?? "", title: w.title, icon: r.icon, minimized: true)
            }
        }
    }
    static func element(_ i: WindowItem) -> AppWindow? { NSRunningApplication(processIdentifier: i.pid).flatMap { r in AppWindows.list(r).first { AppWindows.id($0.element) == i.id } } }
}

/// Fenêtre précédente, favorite, documents fermés.
enum Recall {
    private static var favorite: (pid: pid_t, id: CGWindowID)?
    static func mark() {
        guard let w = AppWindows.frontWindow, let p = NSWorkspace.shared.frontmostApplication?.processIdentifier else { return }
        favorite = (p, AppWindows.id(w)); Toast.show("star.fill", "Fenêtre marquée", seconds: 1.5)
    }
    static func go() {
        guard let f = favorite, let r = NSRunningApplication(processIdentifier: f.pid), let w = AppWindows.list(r).first(where: { AppWindows.id($0.element) == f.id }) else { Toast.show("star", "Aucune fenêtre marquée", seconds: 2); return }
        AppWindows.show(w)
    }
    static func previous() { let l = SwitcherModel.windows(); if l.count > 1 { SwitcherModel.focus(l[1]) } }

    private static var open: [CGWindowID: URL] = [:]
    private(set) static var closed: [URL] = []
    /// Relevé léger : seulement l'app qui passe devant, puis comparaison avec les fenêtres encore là.
    static func note(_ a: NSRunningApplication) {
        guard opt("switch.closed"), AXIsProcessTrusted() else { open = [:]; closed = []; return }
        DispatchQueue.global(qos: .utility).async {
            let docs = AppWindows.list(a).compactMap { w in AppWindows.get(w.element, kAXDocumentAttribute, as: String.self).flatMap(URL.init(string:)).map { (AppWindows.id(w.element), $0) } }
            let alive = Set((CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as? [[String: Any]] ?? []).compactMap { $0[kCGWindowNumber as String] as? CGWindowID })
            DispatchQueue.main.async {
                for (id, u) in open where !alive.contains(id) { closed.removeAll { $0 == u }; closed.insert(u, at: 0); open[id] = nil }
                closed = Array(closed.prefix(20))
                docs.forEach { open[$0.0] = $0.1 }
            }
        }
    }
    static func menu() {
        let m = Pop()
        if !opt("switch.closed") { m.add("Activer le souvenir des documents fermés") { setOpt("switch.closed", true) } }
        closed.forEach { u in m.add(u.lastPathComponent.removingPercentEncoding ?? u.lastPathComponent) { NSWorkspace.shared.open(u) } }
        if closed.isEmpty { m.add("Aucun document fermé pour l'instant", enabled: false) {} }
        m.popUp()
    }
}

/// Derniers fichiers ouverts avec une app, d'après Spotlight.
enum RecentDocs {
    static func find(_ app: URL, _ limit: Int = 8, then: @escaping ([URL]) -> Void) {
        Shell.run("/usr/bin/mdfind", ["-onlyin", NSHomeDirectory(), "kMDItemLastUsedDate >= $time.today(-30) && kMDItemContentTypeTree != 'public.folder' && kMDItemContentTypeTree != 'com.apple.application'"], timeout: 5) { d in
            let paths = String(decoding: d ?? Data(), as: UTF8.self).rows.filter { !$0.contains("/Library/") && !$0.contains("/.") }.prefix(600)
            DispatchQueue.global(qos: .userInitiated).async {
                // L'app par défaut de chaque extension n'est cherchée qu'une fois.
                var opener: [String: Bool] = [:], out: [(URL, Date)] = []
                for p in paths {
                    let u = URL(fileURLWithPath: p), e = u.pathExtension.lowercased()
                    let ok = opener[e] ?? (NSWorkspace.shared.urlForApplication(toOpen: u)?.standardizedFileURL == app.standardizedFileURL)
                    opener[e] = ok
                    if ok, let m = MDItemCreate(nil, p as CFString), let t = MDItemCopyAttribute(m, kMDItemLastUsedDate) as? Date { out.append((u, t)) }
                }
                let l = out.sorted { $0.1 > $1.1 }.prefix(limit).map(\.0)
                DispatchQueue.main.async { then(l) }
            }
        }
    }
    static func last(_ a: DockApp) {
        find(URL(fileURLWithPath: a.path), 1) { l in if let u = l.first { DockModel.shared.openFiles([u], with: a); Toast.show("doc", u.lastPathComponent, seconds: 2) } else { Toast.show("doc", "Aucun document récent pour \(a.name)") } }
    }
    static func menu(_ a: DockApp) {
        find(URL(fileURLWithPath: a.path), 12) { l in
            let m = Pop()
            l.forEach { u in m.add(u.lastPathComponent) { DockModel.shared.openFiles([u], with: a) }.image = NSWorkspace.shared.icon(forFile: u.path).fitted(16) }
            if l.isEmpty { m.add("Aucun document récent", enabled: false) {} }
            m.popUp()
        }
    }
}

/// Onglets de Safari et des navigateurs de la famille Chrome.
enum Tabs {
    struct Tab: Identifiable { var id: String { "\(window)-\(index)" }; let window: Int, index: Int, title: String, url: String }
    static let chrome: Set<String> = ["com.google.Chrome", "com.brave.Browser", "com.microsoft.edgemac", "com.vivaldi.Vivaldi", "org.chromium.Chromium", "company.thebrowser.Browser"]
    static func handles(_ id: String) -> Bool { id == "com.apple.Safari" || chrome.contains(id) }
    private static func script(_ s: String, _ then: @escaping (String?) -> Void) { Shell.run("/usr/bin/osascript", ["-e", s], timeout: 60) { then($0.map { String(decoding: $0, as: UTF8.self) }) } }
    /// Ouvre des adresses dans une nouvelle fenêtre du navigateur, en onglets.
    static func open(_ id: String, _ urls: [String]) {
        let l = urls.filter { ["http", "https"].contains(URL(string: $0)?.scheme ?? "") }.map { $0.replacingOccurrences(of: "\\", with: "%5C").replacingOccurrences(of: "\"", with: "%22") }
        guard handles(id), let first = l.first else { return }
        let rest = l.dropFirst()
        let lines = id == "com.apple.Safari"
            ? ["make new document with properties {URL:\"\(first)\"}"] + rest.map { "tell window 1 to make new tab with properties {URL:\"\($0)\"}" }
            : ["make new window", "set URL of active tab of window 1 to \"\(first)\""] + rest.map { "tell window 1 to make new tab with properties {URL:\"\($0)\"}" }
        script("tell application id \"\(id)\"\n\(lines.joined(separator: "\n"))\nend tell") { _ in }
    }
    /// `privately` à faux saute les fenêtres de navigation privée de Chrome.
    static func list(_ id: String, privately: Bool = true, then: @escaping ([Tab]) -> Void) {
        guard handles(id) else { then([]); return }
        let title = id == "com.apple.Safari" ? "name" : "title"
        script("""
        set o to ""
        tell application id "\(id)"
        repeat with w from 1 to count of windows
        \(privately || id == "com.apple.Safari" || id == "company.thebrowser.Browser" ? "if true then" : "if mode of window w is not \"incognito\" then")
        repeat with t from 1 to count of tabs of window w
        set o to o & w & tab & t & tab & (\(title) of tab t of window w) & tab & (URL of tab t of window w) & linefeed
        end repeat
        end if
        end repeat
        end tell
        return o
        """) { r in if r?.isEmpty == false { UserDefaults.standard.set(true, forKey: "ongletsAutorises") }; then(parse(r ?? "")) }
    }
    static func parse(_ s: String) -> [Tab] {
        s.split(separator: "\n").compactMap { l in
            let p = l.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
            return p.count >= 4 ? Int(p[0]).flatMap { w in Int(p[1]).map { Tab(window: w, index: $0, title: p[2], url: p[3]) } } : nil
        }
    }
    static func select(_ id: String, _ t: Tab) {
        let pickTab = id == "com.apple.Safari" ? "set current tab of window \(t.window) to tab \(t.index) of window \(t.window)" : "set active tab index of window \(t.window) to \(t.index)"
        script("tell application id \"\(id)\"\n\(pickTab)\nset index of window \(t.window) to 1\nactivate\nend tell") { _ in }
    }
    static func menu(_ a: DockApp) {
        list(a.id) { l in
            let m = Pop()
            for (w, tabs) in Dictionary(grouping: l, by: \.window).sorted(by: { $0.key < $1.key }) { if w > 1 { m.line() }; tabs.forEach { t in m.add(String((t.title.isEmpty ? t.url : t.title).prefix(60))) { select(a.id, t) } } }
            if l.isEmpty { m.add("Aucun onglet, ou accès refusé", enabled: false) {}; m.add("Ouvrir les réglages d'automatisation") { Run.settings("com.apple.preference.security?Privacy_Automation") } }
            m.popUp()
        }
    }
}

// MARK: - Bandeau de commandes sous les miniatures

struct PreviewExtras: View {
    var app: DockApp
    @ObservedObject private var agenda = Agenda.shared
    static func actions(_ app: DockApp) -> [(String, String)] {
        optPairs("prev.actions").filter { LauncherModel.fold($0.0) == LauncherModel.fold(app.name) }.compactMap { p in
            p.1.firstIndex(of: ">").map { (p.1[..<$0].trimmingCharacters(in: .whitespaces), p.1[p.1.index(after: $0)...].trimmingCharacters(in: .whitespaces)) }
        }
    }
    static func wanted(_ app: DockApp) -> Bool { opt("prev.extras") && (["com.apple.Music", "com.spotify.client", "com.apple.iCal"].contains(app.id) || !actions(app).isEmpty) || opt("prev.tabs") && Tabs.handles(app.id) }
    var body: some View {
        HStack(spacing: 8) {
            if ["com.apple.Music", "com.spotify.client"].contains(app.id) {
                b("backward.fill", "Précédent") { Media.shared.command("previous track") }; b("playpause.fill", "Lecture ou pause") { Media.shared.command("playpause") }; b("forward.fill", "Suivant") { Media.shared.command("next track") }
            }
            if app.id == "com.apple.iCal", let n = agenda.next { Text("\(n.title) · \(Agenda.when(n.start, now: Date()))").font(.bulle(size: 11, weight: .medium)).lineLimit(1) }
            if opt("prev.tabs"), Tabs.handles(app.id) { t("Onglets") { Tabs.menu(app) } }
            ForEach(Self.actions(app), id: \.0) { a in
                t(a.0) {
                    PreviewModel.shared.close(); if let r = DockModel.shared.instances(app).first { AppWindows.activate(r.processIdentifier) }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { Deed.run(a.1) }
                }
            }
        }.frame(height: 26)
    }
    private func b(_ s: String, _ n: String, _ run: @escaping () -> Void) -> some View {
        Button(action: run) { Image(systemName: s).font(.bulle(size: 12)).frame(width: 30, height: 24).tile(9) }.buttonStyle(PressStyle()).help(n).accessibilityLabel(n)
    }
    private func t(_ n: String, _ run: @escaping () -> Void) -> some View { Button(action: run) { Text(tr(n)).font(.bulle(size: 11, weight: .medium)).padding(.horizontal, 9).frame(height: 24).tile(9) }.buttonStyle(PressStyle()) }
}

// MARK: - Vue d'ensemble, texte dans les fenêtres, fenêtre à surveiller

final class Overview: ObservableObject {
    @Published var items: [WindowItem] = []
    @Published var thumbs: [CGWindowID: CGImage] = [:]
    @Published var texts: [CGWindowID: String] = [:]
    @Published var query = ""
    @Published var reading = false
    @Published var byDesk = UserDefaults.standard.bool(forKey: "vue.parBureau") { didSet { UserDefaults.standard.set(byDesk, forKey: "vue.parBureau") } }
    var away: Set<CGWindowID> = [], rooms: [Desk.Room] = [], homes: [CGWindowID: [Int]] = [:]

    func load() {
        let here = SwitcherModel.windows(), ids = Set(here.map(\.id))
        var all = here
        for w in CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? [] {
            guard let id = w[kCGWindowNumber as String] as? CGWindowID, !ids.contains(id), w[kCGWindowLayer as String] as? Int == 0, let title = w[kCGWindowName as String] as? String, !title.isEmpty,
                  let pid = w[kCGWindowOwnerPID as String] as? pid_t, let r = NSRunningApplication(processIdentifier: pid), r.activationPolicy == .regular,
                  let b = w[kCGWindowBounds as String] as? [String: CGFloat], b["Width"] ?? 0 > 160, b["Height"] ?? 0 > 120, Private.onSomeSpace(id) else { continue }
            all.append(WindowItem(id: id, pid: pid, app: r.localizedName ?? "", title: title, icon: r.icon)); away.insert(id)
        }
        items = all.filter { $0.pid != ProcessInfo.processInfo.processIdentifier }
        rooms = Desk.rooms(Private.displays()); homes = Dictionary(items.map { ($0.id, Private.spaceIDs($0.id)) }, uniquingKeysWith: { a, _ in a })
        Thumbs.capture(items.filter { !Private2.hidden($0.app) }.map(\.id), onScreenOnly: false, width: 640) { [weak self] in self?.thumbs[$0] = $1 }
    }
    /// Texte des fenêtres, lu sur le Mac à partir d'images prises pour l'occasion, jamais enregistrées.
    func read() {
        guard CGPreflightScreenCaptureAccess() else { Toast.show("hand.raised", "Autorise l'enregistrement de l'écran pour lire les fenêtres"); return }
        reading = true
        let l = items.filter { !Private2.hidden($0.app) }.map(\.id)
        Task {
            await Thumbs.capture(l, onScreenOnly: false, width: 1400) { [weak self] id, image in
                DispatchQueue.global(qos: .userInitiated).async {
                    let r = VNRecognizeTextRequest(); r.recognitionLevel = .accurate; r.recognitionLanguages = ["fr-FR", "en-US"]
                    try? VNImageRequestHandler(cgImage: image).perform([r])
                    let t = (r.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator: " ")
                    DispatchQueue.main.async { self?.texts[id] = t }
                }
            }?.value
            await MainActor.run { self.reading = false }
        }
    }
    var groups: [(String, [WindowItem])] {
        let q = LauncherModel.fold(query), l = q.isEmpty ? items : items.filter { LauncherModel.fold($0.app + " " + $0.title + " " + (texts[$0.id] ?? "")).contains(q) }
        if byDesk { return Self.sort(l, rooms, homes) }
        return Dictionary(grouping: l, by: \.app).sorted { $0.key.localizedStandardCompare($1.key) == .orderedAscending }.map { ($0.key, $0.value) }
    }
    /// Bureau affiché d'abord, puis les autres dans l'ordre. Une fenêtre présente partout n'apparaît qu'une fois, à part.
    static func sort(_ l: [WindowItem], _ rooms: [Desk.Room], _ at: [CGWindowID: [Int]]) -> [(String, [WindowItem])] {
        var out: [(String, [WindowItem])] = [], seen = Set<CGWindowID>()
        let all = rooms.count > 1 ? l.filter { (at[$0.id]?.count ?? 0) > 1 } : []; seen.formUnion(all.map(\.id))
        for r in rooms.filter(\.here) + rooms.filter({ !$0.here }) {
            let x = l.filter { !seen.contains($0.id) && at[$0.id]?.contains(r.id) == true }; seen.formUnion(x.map(\.id)); if !x.isEmpty { out.append((r.here ? r.name + " (affiché)" : r.name, x)) }
        }
        if !all.isEmpty { out.append(("Sur plusieurs bureaux", all)) }
        let rest = l.filter { !seen.contains($0.id) }; if !rest.isEmpty { out.append(("Réduites ou masquées", rest)) }
        return out
    }
    static func show() { let m = Overview(); m.load(); ToolWindow.show("Toutes les fenêtres", CGSize(width: 980, height: 660)) { OverviewView(m: m) } }
}
private struct OverviewView: View {
    @ObservedObject var m: Overview
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                TextField(tr("Chercher un titre, une app ou un texte affiché"), text: $m.query).textFieldStyle(.roundedBorder)
                Picker("Ranger par", selection: $m.byDesk) {
                    Text("Par app").tag(false); Text("Par bureau").tag(true)
                }.pickerStyle(.segmented).labelsHidden().fixedSize(); Button(m.reading ? tr("Lecture…") : tr("Lire aussi le contenu")) { m.read() }.disabled(m.reading)
            }
            ScrollView { LazyVStack(alignment: .leading, spacing: 16) { ForEach(m.groups, id: \.0) { name, l in
                        HStack {
                            if m.byDesk { Image(systemName: "rectangle.on.rectangle") } else if let i = l[0].icon { Image(nsImage: i).resizable().frame(width: 20, height: 20) }
                            Text(name).font(.headline); Text("\(l.count)").foregroundStyle(.secondary)
                        }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 210), spacing: 12)], spacing: 12) { ForEach(l) { w in
                    Button { ToolWindow.close("Toutes les fenêtres"); if m.away.contains(w.id) { if !Private.bringForward(w.pid, w.id) { AppWindows.activate(w.pid) } } else { SwitcherModel.focus(w) } } label: {
                        VStack(spacing: 6) {
                                        ZStack {
                                            if let t = m.thumbs[w.id] {
                                                Image(decorative: t, scale: 1).resizable().scaledToFit().clipShape(.rect(cornerRadius: 7))
                                            } else if let i = w.icon {
                                                Image(nsImage: i).resizable().frame(width: 54, height: 54)
                                            }
                                        }.frame(height: 120)
                            HStack(spacing: 4) { if m.away.contains(w.id) { Image(systemName: "rectangle.on.rectangle").help("Autre bureau") }; Text(w.title).lineLimit(1).truncationMode(.middle) }.font(.bulle(size: 12))
                        }.padding(8).frame(maxWidth: .infinity).tile(14)
                    }.buttonStyle(PressStyle())
                } }
            } } }
        }
    }
}

/// Miniature qui flotte et se met à jour, pour surveiller une fenêtre.
enum Watch {
    static func start(_ w: WindowItem? = nil) {
        guard CGPreflightScreenCaptureAccess() else { Toast.show("hand.raised", "Autorise l'enregistrement de l'écran pour surveiller une fenêtre"); return }
        guard let w = w ?? SwitcherModel.windows().first(where: { $0.pid != ProcessInfo.processInfo.processIdentifier }) else { return }
        let image = Box<CGImage?>(nil), f = w.frame ?? CGRect(x: 0, y: 0, width: 16, height: 10), k = 340 / max(f.width, 1)
        // Une image par seconde suffit, et ne coûte presque rien.
        let t = Timer(timeInterval: 1, repeats: true) { _ in Thumbs.capture([w.id], onScreenOnly: false, width: 700) { image.v = $1 } }
        RunLoop.main.add(t, forMode: .common); t.fire()
        ToolWindow.show("À surveiller : \(w.title.prefix(30))", CGSize(width: 340, height: f.height * k + 30), onClose: { t.invalidate() }) { WatchView(image: image) { SwitcherModel.focus(w) } }
    }
    private struct WatchView: View {
        @ObservedObject var image: Box<CGImage?>
        var open: () -> Void
        var body: some View {
            ZStack { if let i = image.v { Image(decorative: i, scale: 2).resizable().scaledToFit().clipShape(.rect(cornerRadius: 8)) } else { ProgressView() } }.frame(
                maxWidth: .infinity, maxHeight: .infinity
            ).onTapGesture(count: 2, perform: open).help("Double-clic : aller à la fenêtre")
        }
    }
}

var switchCommands: [Command] { [
    cmd("Toutes les fenêtres", "rectangle.3.group", "vue ensemble bureaux texte") { Overview.show() },
    cmd("Fenêtres de l'app active", "macwindow.on.rectangle", "selecteur") { SwitcherModel.shared.step(1, only: AppMenus.app?.processIdentifier, sticky: true) },
    cmd("Fenêtre précédente", "arrow.uturn.left", "revenir derniere") { Recall.previous() },
    cmd("Marquer cette fenêtre", "star", "favorite") { Recall.mark() },
    cmd("Aller à la fenêtre marquée", "star.fill", "favorite") { Recall.go() },
    cmd("Documents fermés récemment", "clock.arrow.circlepath", "rouvrir fenetre") { Recall.menu() },
    cmd("Surveiller cette fenêtre", "eye", "miniature flottante") { Watch.start() },
] }
