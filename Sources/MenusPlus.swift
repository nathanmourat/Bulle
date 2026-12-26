import AppKit
import SwiftUI

private let redo: () -> Void = { Style.reload() }
let menuOptions = OptGroup(name: "Menus des apps", symbol: "filemenu.and.selection", list: [
    pick("menu.place", "Où s'ouvre le menu", "", ["Au-dessus du dock", "Sous le curseur", "Au centre de l'écran"]),
    tog("menu.inline", "Menus en ligne dans le dock", "Fichier, Édition… écrits côte à côte, comme en haut de l'écran.", then: redo),
    tog("menu.hover", "Ouvrir au survol du bouton"),
    num("menu.size", "Taille du texte des menus", "0 : celle de macOS.", 0, 0...24, 1, "pt"),
    tog("menu.pins", "Commandes favorites en haut du menu", "", true),
    num("menu.recent", "Dernières commandes en haut du menu", "Par app. 0 : aucune.", 0, 0...10),
    tog("menu.unused", "Ranger les menus jamais utilisés dans « Autres »", "Après 30 commandes dans l'app."),
    tog("menu.symbols", "Icônes devant les menus Pomme et Services", "", true),
    tog("menu.ahead", "Préparer les menus de l'app active", "Lus à chaque changement d'app : la recherche de menus s'ouvre sans attente. Consomme un peu plus."),
    tog("menu.translate", "Traduire les commandes en anglais au survol"),
    tog("menu.explain", "Expliquer les commandes courantes au survol"),
    tog("menu.hints", "Rappeler le raccourci d'une commande souvent cliquée"),
    tog("menu.showApp", "Nom de l'app active près de l'heure", then: redo),
    tog("menu.showDoc", "Titre du document près de l'heure", "Avec un point quand il n'est pas enregistré.", then: redo),
    tog("menu.buttons", "Boutons de l'app active près de l'heure", "Différents selon l'app. Ils envoient des raccourcis clavier.", then: redo),
    rows("menu.sets", "Boutons par app", "App = symbole Nom action, séparés par |. « * » : toutes les autres apps. Noms de symboles : app SF Symbols.", ButtonSets.standard, then: redo),
    tog("menu.extras", "Icônes de la barre du haut reprises près de l'heure", "Celles que macOS laisse lire. Un clic ouvre leur menu à leur place d'origine.", then: redo),
    rows("menu.extrasList", "Icônes à reprendre", "Un nom d'app par ligne. Vide : toutes.", "", then: redo),
])

// MARK: - Lecture des menus d'une app

struct MenuCmd: Identifiable {
    let id: Int; let path: [String]; let keys: String; let enabled: Bool; let element: AXUIElement; let app: String; let pid: pid_t; var title: String { path.last ?? "" }
    var full: String { path.joined(separator: " > ") }
}

enum MenuTree {
    private static let keys = [kAXTitleAttribute, kAXEnabledAttribute, kAXMenuItemCmdCharAttribute, kAXMenuItemCmdModifiersAttribute, kAXMenuItemCmdVirtualKeyAttribute, kAXChildrenAttribute]
    /// Hors du fil principal. S'arrête après `limit` secondes : certaines apps ont des milliers d'entrées.
    static func read(_ app: NSRunningApplication, limit: Double = 4) -> [MenuCmd] {
        let e = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(e, 1)
        guard let bar = AppMenus.element(e, kAXMenuBarAttribute) else { return [] }
        let end = Date().addingTimeInterval(limit)
        var out: [MenuCmd] = []
        func walk(_ m: AXUIElement, _ path: [String], _ depth: Int) {
            for c in AppWindows.get(m, kAXChildrenAttribute, as: [AXUIElement].self) ?? [] {
                guard Date() < end else { return }
                var v: CFArray?
                guard AXUIElementCopyMultipleAttributeValues(c, keys as CFArray, AXCopyMultipleAttributeOptions(rawValue: 0), &v) == .success, let a = v as? [AnyObject], a.count == keys.count,
                    let t = a[0] as? String, !t.isEmpty
                else { continue }
                if let sub = (a[5] as? [AXUIElement])?.first { if depth < 4 { walk(sub, path + [t], depth + 1) }; continue }
                let char = (a[2] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? (a[4] as? Int).flatMap(name) ?? "", mods = a[3] as? Int ?? 8
                out.append(
                    MenuCmd(
                        id: out.count, path: path + [t], keys: char.isEmpty || mods & 31 == 8 && char.first?.isLetter == true ? "" : signs(mods) + char, enabled: a[1] as? Bool ?? true, element: c,
                        app: app.localizedName ?? "", pid: app.processIdentifier))
            }
        }
        // Le menu Pomme est le même partout : on ne le relit pas.
        for b in (AppWindows.get(bar, kAXChildrenAttribute, as: [AXUIElement].self) ?? []).dropFirst() {
            if let sub = AppWindows.get(b, kAXChildrenAttribute, as: [AXUIElement].self)?.first { walk(sub, [AppWindows.get(b, kAXTitleAttribute) ?? ""], 0) }
        }
        return out
    }
    static func signs(_ n: Int) -> String { (n & 4 != 0 ? "⌃" : "") + (n & 2 != 0 ? "⌥" : "") + (n & 1 != 0 ? "⇧" : "") + (n & 8 == 0 ? "⌘" : "") }
    private static func name(_ code: Int) -> String? {
        [
            36: "↩", 48: "⇥", 49: "Espace", 51: "⌫", 53: "⎋", 76: "⌤", 117: "⌦", 115: "↖", 119: "↘", 116: "⇞", 121: "⇟", 123: "←", 124: "→", 125: "↓", 126: "↑", 122: "F1", 120: "F2", 99: "F3",
            118: "F4", 96: "F5", 97: "F6", 98: "F7", 100: "F8", 101: "F9", 109: "F10", 103: "F11", 111: "F12"
        ][code]
    }

    static func matching(_ l: [MenuCmd], _ q: String) -> [MenuCmd] {
        let words = LauncherModel.fold(q).split(separator: " ")
        guard !words.isEmpty else { return l }
        return l.compactMap { c -> (MenuCmd, Int)? in
            let t = LauncherModel.fold(c.title), full = LauncherModel.fold(c.full + " " + c.app)
            guard words.allSatisfy({ full.contains($0) }) else { return nil }
            return (c, t == words.joined(separator: " ") ? 0 : t.hasPrefix(words[0]) ? 1 : t.contains(words[0]) ? 2 : 3)
        }.sorted { ($0.1, $0.0.path.count, $0.0.id) < ($1.1, $1.0.path.count, $1.0.id) }.map(\.0)
    }
    /// « Fichier > Enregistrer sous… », dans l'app de devant ou celle nommée avant « | ».
    static func press(_ spec: String) {
        let p = spec.split(separator: "|", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }, path = p.last ?? ""
        let app = p.count > 1 ? NSWorkspace.shared.runningApplications.first { LauncherModel.fold($0.localizedName ?? "") == LauncherModel.fold(p[0]) } : AppMenus.app
        guard let app, AXIsProcessTrusted() else { Toast.show("filemenu.and.selection", p.count > 1 ? "« \(p[0]) » n'est pas ouverte" : "Autorise l'accessibilité pour les menus"); return }
        DispatchQueue.global(qos: .userInitiated).async {
            let want = path.split(separator: ">").map { LauncherModel.fold($0.trimmingCharacters(in: .whitespaces)) }
            guard let c = find(app, want) else { DispatchQueue.main.async { Toast.show("filemenu.and.selection", "« \(path) » introuvable dans \(app.localizedName ?? "l'app")") }; return }
            MenuUse.used(app.bundleIdentifier ?? "", path)
            AXUIElementPerformAction(c, kAXPressAction as CFString)
        }
    }
    /// Descend directement au bon endroit, sans lire le reste.
    private static func find(_ app: NSRunningApplication, _ want: [String]) -> AXUIElement? {
        let e = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(e, 1)
        guard want.count > 1, var at = AppMenus.element(e, kAXMenuBarAttribute) else { return nil }
        for (i, w) in want.enumerated() {
            guard let hit = (AppWindows.get(at, kAXChildrenAttribute, as: [AXUIElement].self) ?? []).first(where: { LauncherModel.fold(AppWindows.get($0, kAXTitleAttribute) ?? "") == w }) else { return nil }
            if i == want.count - 1 { return hit }
            guard let sub = AppWindows.get(hit, kAXChildrenAttribute, as: [AXUIElement].self)?.first else { return nil }
            at = sub
        }
        return nil
    }
}

// MARK: - Favorites, dernières, suites

struct MenuPin: Codable, Equatable { var app = "", path = "" }
struct MenuSuite: Codable, Equatable, Identifiable { var id = UUID(); var name = ""; var steps: [String] = [] }

final class MenuPins: Stored<MenuPin> { static let shared = MenuPins("menusFavoris", like: MenuPin()) }
final class MenuSuites: Stored<MenuSuite> { static let shared = MenuSuites("menusSuites", like: MenuSuite()) }

enum MenuUse {
    private static var count = UserDefaults.standard.dictionary(forKey: "menusUsage") as? [String: [String: Int]] ?? [:]
    private(set) static var recent = UserDefaults.standard.dictionary(forKey: "menusRecents") as? [String: [String]] ?? [:]
    private(set) static var last: (app: String, path: String)?
    static var recording: [String]?
    private static let lock = NSLock()

    static func used(_ app: String, _ path: String, keys: String = "") {
        lock.lock(); defer { lock.unlock() }
        last = (app, path)
        recording?.append((NSRunningApplication.runningApplications(withBundleIdentifier: app).first?.localizedName ?? app) + " | " + path)
        count[app, default: [:]][path, default: 0] += 1
        recent[app] = Array(([path] + (recent[app] ?? []).filter { $0 != path }).prefix(10))
        // Une app garde au plus 200 commandes comptées.
        if let c = count[app], c.count > 200 { count[app] = Dictionary(uniqueKeysWithValues: c.sorted { $0.value > $1.value }.prefix(120).map { ($0.key, $0.value) }) }
        UserDefaults.standard.set(count, forKey: "menusUsage"); UserDefaults.standard.set(recent, forKey: "menusRecents")
        if opt("menu.hints"), !keys.isEmpty, let n = count[app]?[path], n == 5 || n == 20 {
            let t = path.components(separatedBy: " > ").last ?? path; DispatchQueue.main.async { Toast.show("keyboard", "\(keys) fait « \(t) » sans passer par le menu", seconds: 4) }
        }
    }
    static func unused(_ app: String, _ tops: [String]) -> Set<String> {
        let c = count[app] ?? [:]
        guard c.values.reduce(0, +) >= 30 else { return [] }
        let seen = Set(c.keys.compactMap { $0.components(separatedBy: " > ").first })
        return Set(tops.filter { !seen.contains($0) })
    }
    static func record() {
        if let r = recording {
            recording = nil
            guard !r.isEmpty else { Toast.show("record.circle", "Aucune commande enregistrée"); return }
            if let n = Ask.text("Nom de la suite", r.joined(separator: "\n"), "Suite \(MenuSuites.shared.list.count + 1)") { MenuSuites.shared.list.append(MenuSuite(name: n, steps: r)) }
        } else { recording = []; Toast.show("record.circle", "J'enregistre les commandes choisies dans les menus de Bulle. Relance cette commande pour finir.", seconds: 6) }
    }
    static func play(_ name: String) {
        guard let s = MenuSuites.shared.list.first(where: { LauncherModel.fold($0.name) == LauncherModel.fold(name) }) else { return }
        for (i, step) in s.steps.enumerated() { DispatchQueue.main.asyncAfter(deadline: .now() + Double(i) * 0.7) { MenuTree.press(step) } }
    }
}

// MARK: - Chercher une commande, tous les raccourcis

/// Dernière lecture des menus de quelques apps, gardée dix minutes. Fil principal seulement.
enum MenuCache {
    private static var kept: [pid_t: (at: Date, list: [MenuCmd])] = [:]
    static func get(_ p: pid_t, _ now: Date = Date()) -> [MenuCmd]? { kept[p].flatMap { now.timeIntervalSince($0.at) < 600 ? $0.list : nil } }
    static func put(_ p: pid_t, _ l: [MenuCmd], _ now: Date = Date()) {
        kept[p] = (now, l)
        if kept.count > 6, let old = kept.min(by: { $0.value.at < $1.value.at })?.key { kept[old] = nil }
    }
    /// Deux secondes après l'arrivée d'une app devant, si elle y est encore.
    static func ahead(_ a: NSRunningApplication) {
        guard opt("menu.ahead"), !Pulse.shared.eco, AXIsProcessTrusted(), get(a.processIdentifier) == nil else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
            guard a.isActive else { return }
            DispatchQueue.global(qos: .utility).async { let l = MenuTree.read(a, limit: 2); DispatchQueue.main.async { if !l.isEmpty { put(a.processIdentifier, l) } } }
        }
    }
}
final class MenuSearch: ObservableObject {
    @Published var all: [MenuCmd] = []
    @Published var query = "" { didSet { index = 0 } }
    @Published var index = 0
    @Published var loading = true
    let every: Bool
    let app: NSRunningApplication?
    init(every: Bool) {
        self.every = every
        app = AppMenus.app
        let apps = every ? NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular && $0.bundleIdentifier != Bundle.main.bundleIdentifier } : app.map { [$0] } ?? []
        // Une seule app : la dernière lecture s'affiche tout de suite, la nouvelle la remplace.
        if !every, let a = app, let old = MenuCache.get(a.processIdentifier) {
            all = old; loading = false
            DispatchQueue.global(qos: .userInitiated).async { [weak self] in let l = MenuTree.read(a); DispatchQueue.main.async { if !l.isEmpty { MenuCache.put(a.processIdentifier, l); self?.all = l } } }
            return
        }
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            for a in apps {
                let l = MenuTree.read(a, limit: every ? 1.5 : 4)
                DispatchQueue.main.async {
                    guard let self else { return }; let n = self.all.count
                    self.all += l.map { MenuCmd(id: $0.id + n, path: $0.path, keys: $0.keys, enabled: $0.enabled, element: $0.element, app: $0.app, pid: $0.pid) }
                }
            }
            DispatchQueue.main.async { self?.loading = false }
        }
    }
    var shown: [MenuCmd] { Array(MenuTree.matching(all, query).prefix(60)) }
    func run(_ c: MenuCmd) {
        ToolWindow.close(MenuSearchView.title)
        AppWindows.activate(c.pid)
        DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + 0.25) {
            MenuUse.used(NSRunningApplication(processIdentifier: c.pid)?.bundleIdentifier ?? "", c.full, keys: c.keys); AXUIElementPerformAction(c.element, kAXPressAction as CFString)
        }
    }
    static func show(every: Bool = false) {
        guard AXIsProcessTrusted() else { Toast.show("hand.raised", "Autorise l'accessibilité pour lire les menus des apps"); return }
        let m = MenuSearch(every: every)
        ToolWindow.show(MenuSearchView.title, CGSize(width: 560, height: 480)) { MenuSearchView(m: m) }
    }
}
struct MenuSearchView: View {
    static let title = "Commandes de menu"
    @ObservedObject var m: MenuSearch
    @FocusState private var typing: Bool
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            TextField(m.every ? "Commande, dans toutes les apps ouvertes" : "Commande de \(m.app?.localizedName ?? "l'app")", text: $m.query).textFieldStyle(.plain).font(.bulle(size: 18)).focused(
                $typing
            ).onAppear { DispatchQueue.main.async { typing = true } }
                .onKeyPress(.downArrow) { m.index = min(m.index + 1, max(0, m.shown.count - 1)); return .handled }
                .onKeyPress(.upArrow) { m.index = max(m.index - 1, 0); return .handled }
                .onKeyPress(.return) { if let c = m.shown[safe: m.index] { m.run(c) }; return .handled }
            Divider()
            if m.shown.isEmpty { Text(m.loading ? "Lecture des menus…" : "Aucune commande trouvée").foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity) }
            ScrollViewReader { p in
                ScrollView { LazyVStack(spacing: 1) { ForEach(Array(m.shown.enumerated()), id: \.element.id) { i, c in
                    HStack(spacing: 8) {
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(c.title).font(.bulle(size: 13, weight: .medium))
                                    Text((m.every ? c.app + " · " : "") + c.path.dropLast().joined(separator: " > ")).font(.bulle(size: 11)).foregroundStyle(.secondary)
                                }
                        Spacer(); Text(c.keys).monospaced().foregroundStyle(.secondary)
                    }
                    .opacity(c.enabled ? 1 : 0.45).padding(.horizontal, 10).padding(.vertical, 5).background(Color.accentColor.opacity(i == m.index ? 0.4 : 0), in: .rect(cornerRadius: 8)).contentShape(.rect)
                    .onTapGesture { m.run(c) }
                    .contextMenu {
                        Button("Épingler en haut du menu") { MenuPins.shared.list.append(MenuPin(app: NSRunningApplication(processIdentifier: c.pid)?.bundleIdentifier ?? "", path: c.full)) }
                        Button("Créer un raccourci clavier…") { CustomKeys.shared.add(c.title, "menu:\(c.app) | \(c.full)") }
                    }.id(c.id)
                } } }.onChange(of: m.index) { _, i in if let c = m.shown[safe: i] { p.scrollTo(c.id) } }
            }
            Text("↩ lancer · clic droit : épingler ou créer un raccourci").font(.caption).foregroundStyle(.secondary)
        }
    }
}
enum CheatSheet {
    static func show() {
        guard AXIsProcessTrusted(), let a = AppMenus.app else { Toast.show("hand.raised", "Autorise l'accessibilité pour lire les menus des apps"); return }
        DispatchQueue.global(qos: .userInitiated).async {
            let l = MenuTree.read(a).filter { !$0.keys.isEmpty }
            DispatchQueue.main.async {
                let g = Dictionary(grouping: l) { $0.path[0] }, order = l.map { $0.path[0] }.reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
                ToolWindow.show("Raccourcis de \(a.localizedName ?? "l'app")", CGSize(width: 860, height: 600)) {
                    ScrollView { LazyVGrid(columns: [GridItem(.adaptive(minimum: 250), spacing: 18, alignment: .top)], alignment: .leading, spacing: 18) { ForEach(order, id: \.self) { t in
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(t).font(.headline)
                                    ForEach(g[t] ?? []) { c in
                                        HStack {
                                            Text(c.title).lineLimit(1); Spacer(minLength: 6); Text(c.keys).monospaced().foregroundStyle(.secondary)
                                        }.font(.bulle(size: 12))
                                    }
                                }
                    } } }
                }
            }
        }
    }
}

// MARK: - Boutons de l'app active

enum ButtonSets {
    static let standard = """
    Safari = chevron.left Précédent touche:⌘← | chevron.right Suivant touche:⌘→ | arrow.clockwise Recharger touche:⌘R | plus Nouvel_onglet touche:⌘T
    Google Chrome = chevron.left Précédent touche:⌘← | chevron.right Suivant touche:⌘→ | arrow.clockwise Recharger touche:⌘R | plus Nouvel_onglet touche:⌘T
    Brave Browser = chevron.left Précédent touche:⌘← | chevron.right Suivant touche:⌘→ | arrow.clockwise Recharger touche:⌘R | plus Nouvel_onglet touche:⌘T
    Microsoft Word = square.and.arrow.down Enregistrer touche:⌘S | bold Gras touche:⌘G | textformat.size Titre_1 touche:⌥⌘1 | arrow.uturn.backward Annuler touche:⌘Z
    Microsoft Excel = square.and.arrow.down Enregistrer touche:⌘S | line.3.horizontal.decrease Filtrer touche:⇧⌘F | sum Somme touche:⇧⌘T | arrow.uturn.backward Annuler touche:⌘Z
    Microsoft PowerPoint = play.rectangle Présenter touche:⇧⌘↩ | plus.square.on.square Dupliquer touche:⌘D | square.and.arrow.down Enregistrer touche:⌘S
    * = square.and.arrow.down Enregistrer touche:⌘S | arrow.uturn.backward Annuler touche:⌘Z | arrow.uturn.forward Rétablir touche:⇧⌘Z | doc.on.doc Copier touche:⌘C | doc.on.clipboard Coller touche:⌘V
    """
    struct B: Identifiable, Equatable { let symbol, name, deed: String; var id: String { name } }
    static func of(_ app: String) -> [B] {
        let l = optPairs("menu.sets"), q = LauncherModel.fold(app)
        return parse((l.first { LauncherModel.fold($0.0) == q } ?? l.first { $0.0 == "*" })?.1 ?? "")
    }
    static func parse(_ s: String) -> [B] {
        s.components(separatedBy: " | ").compactMap { b in
            let p = b.trimmingCharacters(in: .whitespaces).split(separator: " ", maxSplits: 2).map(String.init)
            return p.count == 3 ? B(symbol: p[0], name: p[1].replacingOccurrences(of: "_", with: " "), deed: p[2]) : nil
        }
    }
}

/// Titre et état du document de devant. Lu seulement si l'une des options s'en sert.
final class FrontDoc: ObservableObject {
    static let shared = FrontDoc()
    @Published private(set) var app = ""
    @Published private(set) var title = ""
    @Published private(set) var edited = false
    @Published private(set) var isDocument = false
    @Published private(set) var extras: [Extra] = []
    struct Extra: Identifiable { let id: String; let name: String; let icon: NSImage?; let element: AXUIElement }
    static var wanted: Bool { opt("menu.showApp") || opt("menu.showDoc") || opt("menu.buttons") }

    func refresh() {
        guard Self.wanted else { if !app.isEmpty { app = ""; title = "" }; return }
        let a = AppMenus.app, name = a?.localizedName ?? ""
        if name != app { app = name }
        guard opt("menu.showDoc") || opt("menu.buttons"), let a, AXIsProcessTrusted() else { return }
        DispatchQueue.global(qos: .utility).async {
            let e = AXUIElementCreateApplication(a.processIdentifier)
            AXUIElementSetMessagingTimeout(e, 0.4)
            let w = AppMenus.element(e, kAXFocusedWindowAttribute), t: String = w.flatMap { AppWindows.get($0, kAXTitleAttribute) } ?? "", doc: String? = w.flatMap { AppWindows.get($0, kAXDocumentAttribute) }
            // L'état « non enregistré » est porté par le bouton de fermeture.
            let ed = w.flatMap { AppMenus.element($0, kAXCloseButtonAttribute) }.flatMap { AppWindows.get($0, "AXEdited", as: Bool.self) } ?? false
            DispatchQueue.main.async { if t != self.title { self.title = t }; if ed != self.edited { self.edited = ed }; if (doc != nil) != self.isDocument { self.isDocument = doc != nil } }
        }
    }

    /// Icônes de la barre du haut que leurs apps publient. macOS garde les siennes pour lui en partie.
    func readExtras() {
        guard opt("menu.extras"), AXIsProcessTrusted() else { if !extras.isEmpty { extras = [] }; return }
        let only = Set(optL("menu.extrasList").map(LauncherModel.fold))
        DispatchQueue.global(qos: .utility).async {
            var l: [Extra] = []
            for r in NSWorkspace.shared.runningApplications where r.bundleIdentifier != Bundle.main.bundleIdentifier {
                guard let n = r.localizedName, only.isEmpty || only.contains(LauncherModel.fold(n)) else { continue }
                let e = AXUIElementCreateApplication(r.processIdentifier)
                AXUIElementSetMessagingTimeout(e, 0.2)
                guard let bar = AppMenus.element(e, "AXExtrasMenuBar") else { continue }
                for (i, x) in (AppWindows.get(bar, kAXChildrenAttribute, as: [AXUIElement].self) ?? []).enumerated() {
                    let d: String = AppWindows.get(x, kAXDescriptionAttribute) ?? AppWindows.get(x, kAXTitleAttribute) ?? n
                    l.append(Extra(id: "\(n)\(i)", name: d.isEmpty ? n : d, icon: r.icon, element: x))
                }
            }
            DispatchQueue.main.async { if l.map(\.id) != self.extras.map(\.id) { self.extras = l } }
        }
    }
    func open(_ x: Extra) {
        // Si l'app publie son menu, on le montre ici ; sinon elle l'ouvre elle-même, à sa place d'origine.
        if let sub = AppWindows.get(x.element, kAXChildrenAttribute, as: [AXUIElement].self)?.first, AppWindows.get(sub, kAXRoleAttribute, as: String.self) == kAXMenuRole {
            AppMenus.mirror(sub).popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
        }
        else { DispatchQueue.global(qos: .userInitiated).async { AXUIElementPerformAction(x.element, kAXPressAction as CFString) } }
    }
}

struct AppTitlePiece: View {
    @ObservedObject private var f = FrontDoc.shared
    var body: some View {
        if !f.app.isEmpty, opt("menu.showApp") || opt("menu.showDoc") {
            VStack(alignment: .leading, spacing: 1) {
                if opt("menu.showApp") { Text(f.app).font(.bulle(size: 12, weight: .semibold)).lineLimit(1) }
                if opt("menu.showDoc"), !f.title.isEmpty {
                    HStack(spacing: 3) {
                        if f.edited { Circle().fill(.orange).frame(width: 6, height: 6).help("Pas enregistré") }; Text(f.title).font(.bulle(size: 10)).lineLimit(1).truncationMode(.middle)
                    }
                }
            }.frame(maxWidth: 140, alignment: .leading)
        }
    }
}
struct AppButtonsPiece: View {
    @ObservedObject private var f = FrontDoc.shared
    var body: some View {
        if opt("menu.buttons"), !f.app.isEmpty {
            HStack(spacing: 3) { ForEach(ButtonSets.of(f.app).filter { !($0.deed == "touche:⌘S" && f.isDocument && !f.edited) }) { b in
                    Image(systemName: b.symbol).font(.bulle(size: 12, weight: .medium)).frame(width: 25, height: 25).background(Look.ink.opacity(0.13), in: .rect(cornerRadius: 7)).button(b.name) {
                        Deed.run(b.deed); DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { f.refresh() }
                    }
            } }
        }
        if opt("menu.extras") { HStack(spacing: 3) { ForEach(f.extras) { x in Image(nsImage: x.icon ?? NSImage()).resizable().frame(width: 17, height: 17).frame(width: 23, height: 25).button(x.name) { f.open(x) } } } }
    }
}
struct InlineMenus: View {
    @ObservedObject private var f = Box2.shared
    final class Box2: ObservableObject {
        static let shared = Box2(); @Published var titles: [String] = []
        func refresh() {
            guard opt("menu.inline"), AXIsProcessTrusted(), let a = AppMenus.app else { return }
            DispatchQueue.global(qos: .utility).async {
                let t = AppMenus.titles(a); DispatchQueue.main.async { if t != self.titles { self.titles = t } }
            }
        }
    }
    var body: some View { HStack(spacing: 9) { ForEach(f.titles, id: \.self) { t in Text(t).font(.bulle(size: 12, weight: .medium)).fixedSize().button(t) { RunLoop.main.perform { AppMenus.open(t) } } } } }
}

// MARK: - Aide aux commandes

enum MenuWords {
    private static let table: [String: String] = Dictionary(uniqueKeysWithValues: """
    File=Fichier|Edit=Édition|View=Présentation|Window=Fenêtre|Help=Aide|Insert=Insertion|Format=Format|Tools=Outils|New=Nouveau|Open…=Ouvrir…|Open Recent=Ouvrir l'élément récent|Save=Enregistrer|Save As…=Enregistrer sous…|Close=Fermer|Close Window=Fermer la fenêtre|Print…=Imprimer…|Export…=Exporter…|Import…=Importer…|Undo=Annuler|Redo=Rétablir|Cut=Couper|Copy=Copier|Paste=Coller|Delete=Supprimer|Select All=Tout sélectionner|Find=Rechercher|Find…=Rechercher…|Replace…=Remplacer…|Find Next=Suivant|Zoom In=Agrandir|Zoom Out=Réduire|Actual Size=Taille réelle|Enter Full Screen=Plein écran|Minimize=Placer dans le Dock|Zoom=Réduire/agrandir|Bring All to Front=Tout mettre au premier plan|Preferences…=Préférences…|Settings…=Réglages…|Quit=Quitter|Hide=Masquer|Hide Others=Masquer les autres|Show All=Tout afficher|About=À propos|Check for Updates…=Rechercher les mises à jour…|New Tab=Nouvel onglet|New Window=Nouvelle fenêtre|Reload=Recharger|Back=Précédent|Forward=Suivant|Bookmarks=Signets|History=Historique|Downloads=Téléchargements|Extensions=Extensions|Developer=Développement|Duplicate=Dupliquer|Rename…=Renommer…|Share=Partager|Run=Exécuter|Build=Construire|Debug=Déboguer|Terminal=Terminal|Layer=Calque|Selection=Sélection|Image=Image|Filter=Filtre|Table=Tableau|Data=Données|Review=Révision|Align=Aligner|Arrange=Disposer|Group=Grouper|Ungroup=Dissocier|Lock=Verrouiller|Merge=Fusionner|Split=Diviser|Sort=Trier
    """.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: "|").map { let p = $0.split(separator: "=", maxSplits: 1); return (String(p[0]), String(p[1])) })
    private static let why: [String: String] = [
        "Dupliquer": "Crée une copie et laisse l'original intact.", "Revenir à": "Reprend une version plus ancienne du document.",
        "Coller et adapter le style": "Colle le texte sans sa mise en forme d'origine.", "Enregistrer sous…": "Crée un nouveau fichier sous un autre nom.",
        "Exporter…": "Enregistre dans un autre format, sans toucher au document.", "Services": "Actions d'autres apps sur ce que tu as sélectionné.",
        "Figer les volets": "Garde les titres visibles quand tu fais défiler.", "Suivi des modifications": "Marque chaque changement pour qu'on puisse l'accepter ou le refuser.",
        "Masquer les autres": "Cache toutes les apps sauf celle-ci.", "Tout mettre au premier plan": "Ramène toutes les fenêtres de l'app devant les autres.",
        "Placer dans le Dock": "Réduit la fenêtre.", "Substitutions": "Remplace seul les guillemets, tirets et abréviations.", "Transformations": "Met la sélection en majuscules ou en minuscules.",
        "Format d'impression…": "Taille et sens du papier."
    ]
    static func tip(_ t: String) -> String? {
        let a = opt("menu.translate") ? table[t] : nil, b = opt("menu.explain") ? why[t] ?? table[t].flatMap { why[$0] } : nil
        return [a, b].compactMap { $0 }.joined(separator: "\n").nilIfEmpty
    }
}
extension String { var nilIfEmpty: String? { isEmpty ? nil : self } }

/// Masquage de la barre du haut, par la voie officielle. Garde ce qu'il y avait avant.
enum TopBar {
    static func toggle() {
        Shell.run("/usr/bin/osascript", ["-e", "tell application \"System Events\" to tell dock preferences\nset v to autohide menu bar\nset autohide menu bar to not v\nreturn not v\nend tell"], timeout: 60) { d in
            guard let d else { Toast.show("hand.raised", "macOS a refusé : autorise Bulle à piloter « System Events » dans Confidentialité > Automatisation", seconds: 7); return }
            Toast.show("menubar.rectangle", String(decoding: d, as: UTF8.self).contains("true") ? "Barre du haut masquée" : "Barre du haut visible", seconds: 2)
        }
    }
}

var menuCommands: [Command] {
    [cmd("Chercher une commande de menu", "magnifyingglass", "menus palette app") { MenuSearch.show() },
     cmd("Chercher dans les menus de toutes les apps", "magnifyingglass.circle", "commandes palette") { MenuSearch.show(every: true) },
     cmd("Tous les raccourcis de l'app", "keyboard", "clavier aide memoire") { CheatSheet.show() },
        cmd("Répéter la dernière commande de menu", "repeat", "encore") {
            if let l = MenuUse.last { MenuTree.press((NSRunningApplication.runningApplications(withBundleIdentifier: l.app).first?.localizedName).map { $0 + " | " + l.path } ?? l.path) }
        },
     cmd("Enregistrer une suite de commandes de menu", "record.circle", "macro rejouer") { MenuUse.record() },
     cmd("Menu Pomme", "apple.logo", "systeme") { AppMenus.open(nil) },
     cmd("Menu Fichier", "doc", "app") { AppMenus.open("Fichier", "File") },
     cmd("Menu Édition", "pencil", "app") { AppMenus.open("Édition", "Edit", "Modifier") },
     cmd("Afficher ou masquer la barre du haut", "menubar.rectangle", "menus macos") { TopBar.toggle() }]
    + MenuSuites.shared.list.map { s in cmd("Suite « \(s.name) »", "play.circle", "menus macro") { MenuUse.play(s.name) } }
}

struct MenuListsSection: View {
    @ObservedObject private var pins = MenuPins.shared
    @ObservedObject private var suites = MenuSuites.shared
    var body: some View {
        if !pins.list.isEmpty {
            Section("Commandes épinglées") {
                ForEach(pins.list, id: \.path) { p in
                    HStack {
                        Text(p.path); Text(p.app).font(.caption).foregroundStyle(.secondary); Spacer()
                        Button {
                            pins.list.removeAll { $0 == p }
                        } label: {
                            Image(systemName: "minus.circle")
                        }.buttonStyle(.plain).accessibilityLabel("Retirer")
                    }
                }
            }
        }
        if !suites.list.isEmpty {
            Section("Suites de commandes") {
                ForEach(suites.list) { s in
                    HStack {
                        Text(s.name).help(s.steps.joined(separator: "\n")); Text("\(s.steps.count) étapes").font(.caption).foregroundStyle(.secondary); Spacer()
                        Button("Rejouer") { MenuUse.play(s.name) }
                        Button {
                            suites.list.removeAll { $0.id == s.id }
                        } label: {
                            Image(systemName: "minus.circle")
                        }.buttonStyle(.plain).accessibilityLabel("Retirer")
                    }
                }
            }
        }
        Button("Chercher une commande de menu…") { MenuSearch.show() }
    }
}
