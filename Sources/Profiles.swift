import AppKit
import SwiftUI

/// Un dock complet. `apps` contient des chemins, des séparateurs (« sep:… ») et des groupes (« group:… »).
struct Profile: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var apps: [String]
    var folders: [String] = []
    var groups: [DockGroup]?
    var rule: ProfileRule?
}

struct DockGroup: Codable, Equatable { var id: String; var name: String; var apps: [String] }

/// Quand activer un profil tout seul : plage horaire, réseau Wi-Fi, ou les deux.
struct ProfileRule: Codable, Equatable {
    var hours = false
    var from = 480                // minutes depuis minuit
    var to = 1080
    var weekdaysOnly = true
    var ssid = ""

    func matches(_ date: Date, ssid now: String?) -> Bool {
        guard hours || !ssid.isEmpty else { return false }
        if !ssid.isEmpty, ssid != now { return false }
        guard hours else { return true }
        let c = Calendar.current.dateComponents([.hour, .minute, .weekday], from: date), m = (c.hour ?? 0) * 60 + (c.minute ?? 0)
        if weekdaysOnly, [1, 7].contains(c.weekday ?? 1) { return false }
        return from <= to ? (from..<to).contains(m) : m >= from || m < to
    }
}

final class Profiles: ObservableObject {
    static let shared = Profiles()
    @Published var list: [Profile] = []
    @Published private(set) var current = UUID()

    func start() {
        (list, current) = Early.profiles ?? Self.read()
        save()
    }
    /// Ne touche qu'aux réglages : se lit aussi hors du fil principal.
    static func read() -> (list: [Profile], current: UUID) {
        let d = UserDefaults.standard
        var l = d.data(forKey: "profiles").flatMap { try? JSONDecoder().decode([Profile].self, from: $0) } ?? []
        if l.isEmpty { l = [Profile(name: "Principal", apps: d.stringArray(forKey: "pinned") ?? systemDockApps())] }     // « pinned » : liste de la version 1
        return (l, l.first { $0.id.uuidString == d.string(forKey: "profile") }?.id ?? l[0].id)
    }

    func index(_ id: UUID?) -> Int { list.firstIndex { $0.id == id ?? current } ?? 0 }

    func select(_ id: UUID) {
        guard current != id, list.contains(where: { $0.id == id }) else { return }
        current = id
        commit()
        let n = list[index(nil)].name
        Hooks.onProfile.forEach { $0(n) }
    }

    func duplicate() {
        var p = list[index(nil)]
        p.id = UUID()
        p.name = "Profil \(list.count + 1)"
        p.rule = nil
        list.append(p)
        current = p.id
        commit()
    }

    func delete(_ id: UUID) {
        guard list.count > 1 else { return }
        list.removeAll { $0.id == id }
        if current == id { current = list[0].id }
        commit()
    }

    func commit() {
        save()
        withAnimation(Motion.spring(0.4, 0.25)) { DockModel.refreshAll() }
    }

    func save() {
        UserDefaults.standard.set(try? JSONEncoder().encode(list), forKey: "profiles")
        UserDefaults.standard.set(current.uuidString, forKey: "profile")
    }

    /// Premier lancement : reprend les apps du Dock macOS (lecture seule).
    static func systemDockApps() -> [String] {
        let tiles = CFPreferencesCopyAppValue("persistent-apps" as CFString, "com.apple.dock" as CFString) as? [[String: Any]] ?? []
        let paths = tiles.compactMap { tile -> String? in
            guard let data = tile["tile-data"] as? [String: Any], data["bundle-identifier"] as? String != "com.apple.apps.launcher",
                  let file = data["file-data"] as? [String: Any], let s = file["_CFURLString"] as? String,
                  let path = URL(string: s)?.path, FileManager.default.fileExists(atPath: path) else { return nil }
            return path
        }
        return paths.isEmpty ? ["/Applications/Safari.app", "/System/Applications/Messages.app", "/System/Applications/Notes.app"] : paths
    }
}

/// Change de profil au début et à la fin d'une règle, jamais pendant : un choix fait à la main reste.
enum AutoProfile {
    private static var active: UUID?
    private static var before: UUID?

    static func evaluate() {
        let p = Profiles.shared
        let match = p.list.first { let w = ProfileExtras.shared[$0.id].when; return $0.rule?.matches(Date(), ssid: Net.shared.ssid) == true || !w.isEmpty && Cond.check(w) }?.id
        guard match != active else { return }
        if let match {
            if active == nil { before = p.current }
            p.select(match)
        } else if let before, p.current == active { p.select(before) }
        active = match
    }
}

struct DockApp: Identifiable, Equatable {
    enum Kind { case app, separator, group, deed, file, clock }
    let id: String       // identifiant de bundle, sinon chemin ; « sep:… » ou « group:… »
    let path: String
    let name: String
    let icon: NSImage
    var pinned: Bool
    var running: Bool
    var kind = Kind.app
    var members: [DockApp] = []
    static func == (a: DockApp, b: DockApp) -> Bool {
        a.id == b.id && a.pinned == b.pinned && a.running == b.running && a.name == b.name && a.icon === b.icon && a.members == b.members
    }
}

/// Ce qui se trouve sous un clic droit.
enum DockTarget { case app(DockApp), folder(DockFolder), trash, bar }

/// Contenu du dock d'un écran : le profil actif, ou celui réservé à cet écran.
final class DockModel: ObservableObject {
    static let shared = DockModel()
    private static let all = NSHashTable<DockModel>.weakObjects()
    private static var cache: [String: (id: String, name: String, icon: NSImage)] = [:]
    private static var watch: NSKeyValueObservation?
    static var clicked: () -> Void = {}

    let fixed: UUID?
    @Published var apps: [DockApp] = []
    private(set) var full: [DockApp] = []               // toutes les icônes, même celles hors de la partie visible
    @Published var first = 0                            // première visible quand le dock défile
    @Published var selected: Set<String> = []
    @Published var folders: [DockFolder] = []
    @Published var launching: Set<String> = []
    @Published var windows: [String: Int] = [:]          // fenêtres visibles par app

    init(fixed: UUID? = nil) {
        self.fixed = fixed
        Self.all.add(self)
    }

    private var slot: Int { Profiles.shared.index(fixed) }
    private var profile: Profile {
        get { Profiles.shared.list[slot] }
        set { Profiles.shared.list[slot] = newValue }
    }

    /// Largeur relative de chaque case : lanceur, apps, dossiers, corbeille.
    var units: [CGFloat] { [1] + apps.map { $0.kind == .separator ? 0.3 * Self.width($0.id) : $0.kind == .clock ? 2.4 : 1 } + Array(repeating: 1, count: folders.count + 1) }
    var cells: Int { apps.count + folders.count + 2 }

    static func each(_ body: (DockModel) -> Void) { all.allObjects.forEach(body) }
    static func refreshAll() { each { $0.refresh() } }

    static func start() {
        // La notification de fermeture arrive parfois avant la mise à jour de cette liste : on suit la liste elle-même.
        watch = NSWorkspace.shared.observe(\.runningApplications) { _, _ in
            DispatchQueue.main.async { withAnimation(Motion.spring(0.4, 0.25)) { refreshAll() } }
        }
        let c = NSWorkspace.shared.notificationCenter
        for n in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            c.addObserver(forName: n, object: nil, queue: .main) { note in
                if let a = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication, let id = a.bundleIdentifier {
                    each { $0.launching.remove(id) }
                    if n == NSWorkspace.didTerminateApplicationNotification, a.activationPolicy == .regular || cache[a.bundleURL?.path ?? ""] != nil, let path = a.bundleURL?.path, id != Bundle.main.bundleIdentifier {
                        UserDefaults.standard.set(Array(([path] + recents.filter { $0 != path }).prefix(6)), forKey: "appsRecentes")
                    }
                }
                withAnimation(Motion.spring(0.4, 0.25)) { refreshAll() }
            }
        }
    }

    static func width(_ sep: String) -> CGFloat { CGFloat((UserDefaults.standard.dictionary(forKey: "separateurs") as? [String: Double])?[sep] ?? 1) }
    static func setWidth(_ sep: String, _ w: Double) {
        var d = UserDefaults.standard.dictionary(forKey: "separateurs") as? [String: Double] ?? [:]; d[sep] = w == 1 ? nil : w; UserDefaults.standard.set(d, forKey: "separateurs")
        each { $0.objectWillChange.send() }
    }

    private static var recents: [String] { UserDefaults.standard.stringArray(forKey: "appsRecentes") ?? [] }

    // MARK: Icônes

    private static let icons: URL = {
        let u = Store.folder.appending(path: "icones")
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }()

    private static func iconFile(_ id: String) -> URL { icons.appending(path: id.replacingOccurrences(of: "/", with: "_") + ".png") }
    static func hasCustomIcon(_ id: String) -> Bool { FileManager.default.fileExists(atPath: iconFile(id).path) }

    static func setIcon(_ app: DockApp, _ image: NSImage?) {
        let file = iconFile(app.id)
        if let image, let tiff = image.fitted(128).tiffRepresentation, let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) { try? png.write(to: file) }
        else { try? FileManager.default.removeItem(at: file) }
        cache[app.path] = nil
        refreshAll()
    }

    typealias Info = (id: String, name: String, icon: NSImage)
    static func info(_ path: String) -> Info {
        if let c = cache[path] { return c }
        let result = Early.icon(path) ?? read(path)
        cache[path] = result
        return result
    }
    /// Lit le disque seulement, sans toucher au cache : appelé aussi hors du fil principal.
    static func read(_ path: String) -> Info {
        var name = FileManager.default.displayName(atPath: path)
        if name.hasSuffix(".app") { name.removeLast(4) }
        let id = Bundle(path: path)?.bundleIdentifier ?? path
        let icon = NSImage(contentsOf: iconFile(id)) ?? NSWorkspace.shared.icon(forFile: path)
        return (id, name, icon.fitted(128))
    }

    fileprivate static var mosaics: [String: NSImage] = [:]
    private static func mosaic(_ members: [DockApp]) -> NSImage {
        let key = members.prefix(4).map(\.id).joined(separator: "|")
        if let m = mosaics[key] { return m }
        let image = NSImage(size: NSSize(width: 128, height: 128), flipped: true) { r in
            NSColor.white.withAlphaComponent(0.2).setFill()
            NSBezierPath(roundedRect: r.insetBy(dx: 6, dy: 6), xRadius: 30, yRadius: 30).fill()
            for (i, m) in members.prefix(4).enumerated() {
                m.icon.draw(in: NSRect(x: 18 + CGFloat(i % 2) * 48, y: 18 + CGFloat(i / 2) * 48, width: 44, height: 44), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
            }
            return true
        }.fitted(128)
        mosaics[key] = image
        return image
    }

    // MARK: Liste

    func refresh() {
        let running = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular && !$0.isTerminated }
        let ids = Set(running.compactMap(\.bundleIdentifier))
        var seen = Set<String>(), list: [DockApp] = []
        func make(_ path: String, pinned: Bool) -> DockApp? {
            guard FileManager.default.fileExists(atPath: path) else { return nil }
            let i = Self.info(path)
            guard seen.insert(i.id).inserted else { return nil }
            return DockApp(id: i.id, path: path, name: i.name, icon: i.icon, pinned: pinned, running: ids.contains(i.id), kind: path.hasSuffix(".app") || ids.contains(i.id) ? .app : .file)
        }
        for token in profile.apps {
            if token.hasPrefix("sep:") {
                list.append(DockApp(id: token, path: token, name: "Séparateur", icon: NSImage(), pinned: true, running: false, kind: .separator))
            } else if token.hasPrefix("clock:") {
                list.append(DockApp(id: token, path: token, name: "Horloge", icon: NSImage(), pinned: true, running: false, kind: .clock))
            } else if let d = DockDeed.parts(token) {
                let icon = Self.mosaics[token] ?? DockDeed.icon(d.symbol, d.name)
                Self.mosaics[token] = icon
                list.append(DockApp(id: token, path: token, name: d.name, icon: icon, pinned: true, running: false, kind: .deed))
            } else if token.hasPrefix("group:") {
                guard let g = profile.groups?.first(where: { $0.id == token }) else { continue }
                let members = g.apps.compactMap { make($0, pinned: true) }
                guard !members.isEmpty else { continue }
                list.append(DockApp(id: token, path: token, name: g.name, icon: Self.mosaic(members), pinned: true, running: members.contains(where: \.running), kind: .group, members: members))
            } else if let a = make(token, pinned: true) { list.append(a) }
        }
        let kept = list.count
        var loose: [DockApp] = []
        for app in running {
            guard let path = app.bundleURL?.path, app.bundleIdentifier != Bundle.main.bundleIdentifier, let a = make(path, pinned: false) else { continue }
            loose.append(a)
        }
        let most = optI("dock.openMax")
        if most > 0, loose.count > most {
            let rest = Array(loose[most...])
            loose = Array(loose[..<most]) + [DockApp(id: "group:plus", path: "group:plus", name: "Plus", icon: Self.mosaic(rest), pinned: false, running: true, kind: .group, members: rest)]
        }
        if opt("dock.section"), kept > 0, !loose.isEmpty { list.append(DockApp(id: "sep:auto", path: "sep:auto", name: "Séparateur", icon: NSImage(), pinned: false, running: false, kind: .separator)) }
        list += loose
        if Prefs.shared.recents { list += Self.recents.compactMap { make($0, pinned: false) }.prefix(3) }
        full = list
        let shown = optI("dock.visibleMax")
        if shown > 0, list.count > shown { first = min(max(first, 0), list.count - shown); list = Array(list[first..<(first + shown)]) } else { first = 0 }
        if list != apps { apps = list }
        var dirs = profile.folders.filter { $0.hasPrefix("smart:") || FileManager.default.fileExists(atPath: $0) }
        if self === DockModel.shared, opt("usb.dock") { dirs += Maintenance.volumes.map(\.path).filter { !dirs.contains($0) } }
        if dirs != folders.map(\.path) {
            folders = dirs.map { DockFolder(path: $0, name: SmartFolder.parts($0)?.name ?? FileManager.default.displayName(atPath: $0), icon: FolderLook.icon($0) ?? NSWorkspace.shared.icon(forFile: $0).fitted(128)) }
            if self === DockModel.shared { DispatchQueue.main.async { FolderWatch.shared.update() } }
        }
    }

    func setFolder(_ path: String, _ on: Bool) {
        profile.folders.removeAll { $0 == path }
        if on { profile.folders.append(path) }
        Profiles.shared.commit()
    }

    private func detach(_ path: String) {
        let id = Self.info(path).id
        func same(_ p: String) -> Bool { p == path || (p.hasPrefix("/") && Self.info(p).id == id) }
        profile.apps.removeAll(where: same)
        for i in (profile.groups ?? []).indices { profile.groups?[i].apps.removeAll(where: same) }
        dropEmptyGroups()
    }

    private func dropEmptyGroups() {
        for g in profile.groups ?? [] where g.apps.isEmpty { profile.apps.removeAll { $0 == g.id } }
        profile.groups?.removeAll { $0.apps.isEmpty }
    }

    func setPinned(_ path: String, _ on: Bool, at place: Int? = nil) {
        let before = place.flatMap { apps[safe: $0]?.path }
        detach(path)
        if on { profile.apps.insert(path, at: before.flatMap { profile.apps.firstIndex(of: $0) } ?? profile.apps.count) }
        Profiles.shared.commit()
    }
    func addToken(_ t: String) { guard !profile.apps.contains(t) else { return }; profile.apps.append(t); Profiles.shared.commit() }

    /// Réordonne les éléments gardés. Reçoit aussi le nom et l'identifiant de chacun.
    func arrange(_ order: ([String], (String) -> String, (String) -> String) -> [String]) {
        let all = Dictionary(full.map { ($0.path, $0) }, uniquingKeysWith: { a, _ in a })
        let new = order(profile.apps, { all[$0]?.name ?? $0 }, { all[$0]?.id ?? $0 })
        guard new != profile.apps, new.sorted() == profile.apps.sorted() else { return }
        keepUndo()
        profile.apps = new
        Profiles.shared.commit()
    }

    // Plusieurs icônes choisies avec ⇧ + clic.
    func gather(around id: String) {
        guard selected.contains(id), selected.count > 1 else { return }
        let paths = full.filter { selected.contains($0.id) && $0.pinned }.map(\.path)
        guard let anchor = full.first(where: { $0.id == id })?.path, let i = profile.apps.firstIndex(of: anchor) else { return }
        let before = profile.apps[..<i].filter { !paths.contains($0) }.count
        profile.apps.removeAll { paths.contains($0) }
        profile.apps.insert(contentsOf: paths, at: min(before, profile.apps.count))
        Profiles.shared.commit()
    }
    func groupSelection() {
        let l = full.filter { selected.contains($0.id) && $0.kind == .app }
        selected = []
        guard let f = l.first else { return }
        keepUndo()
        if !f.pinned { setPinned(f.path, true) }
        addToGroup(f, nil)
        if let g = profile.groups?.last?.id { l.dropFirst().forEach { addToGroup($0, g) } }
    }
    func removeSelection() { let l = full.filter { selected.contains($0.id) && $0.pinned }; selected = []; keepUndo(); l.forEach { remove($0, undo: false) }; Self.offerUndo("\(l.count) éléments retirés") }

    func remove(_ app: DockApp, undo: Bool = true) {
        if undo { keepUndo(); Self.offerUndo("« \(app.name) » retiré du dock") }
        if app.kind == .app || app.kind == .file { setPinned(app.path, false); return }
        profile.apps.removeAll { $0 == app.id }
        profile.groups?.removeAll { $0.id == app.id }
        Profiles.shared.commit()
    }

    func addSeparator(after app: DockApp) {
        let i = profile.apps.firstIndex(of: app.path) ?? profile.apps.count - 1
        profile.apps.insert("sep:" + UUID().uuidString, at: i + 1)
        Profiles.shared.commit()
    }

    var groups: [DockGroup] { profile.groups ?? [] }

    /// group == nil : nouveau groupe, à la place de l'app.
    func addToGroup(_ app: DockApp, _ group: String?) {
        let place = profile.apps.firstIndex(of: app.path) ?? profile.apps.count
        detach(app.path)
        if let group, let i = profile.groups?.firstIndex(where: { $0.id == group }) { profile.groups?[i].apps.append(app.path) }
        else {
            let g = DockGroup(id: "group:" + UUID().uuidString, name: "Groupe", apps: [app.path])
            profile.groups = (profile.groups ?? []) + [g]
            profile.apps.insert(g.id, at: min(place, profile.apps.count))
        }
        Profiles.shared.commit()
    }

    func removeFromGroup(_ app: DockApp) { setPinned(app.path, true) }

    func ungroup(_ group: DockApp) {
        guard let g = profile.groups?.first(where: { $0.id == group.id }), let i = profile.apps.firstIndex(of: g.id) else { return }
        profile.apps.replaceSubrange(i...i, with: g.apps)
        profile.groups?.removeAll { $0.id == g.id }
        Profiles.shared.commit()
    }

    func renameGroup(_ id: String, _ name: String) {
        guard let i = profile.groups?.firstIndex(where: { $0.id == id }) else { return }
        profile.groups?[i].name = name
        Profiles.shared.commit()
    }

    /// Déplace un élément gardé à la place de celui qui est survolé.
    func move(_ app: DockApp, to index: Int) {
        guard apps.indices.contains(index), apps[index].id != app.id, apps[index].pinned,
              let from = profile.apps.firstIndex(of: app.path), let to = profile.apps.firstIndex(of: apps[index].path) else { return }
        profile.apps.insert(profile.apps.remove(at: from), at: to)
        Profiles.shared.save()
        Access.tap()
        withAnimation(Motion.spring(0.3, 0.2)) { refresh() }
    }

    // MARK: Ouvrir

    /// Ouvre la n-ième app du dock (1 = la première après le lanceur).
    func openNumber(_ n: Int) {
        let list = apps.filter { $0.kind == .app }
        if list.indices.contains(n - 1) { click(list[n - 1]) }
    }

    func instances(_ app: DockApp) -> [NSRunningApplication] {
        app.kind == .group ? app.members.flatMap(instances) : NSRunningApplication.runningApplications(withBundleIdentifier: app.id)
    }

    /// Clic : ouvre, met au premier plan, ou masque si l'app est déjà devant.
    func click(_ app: DockApp) {
        Self.clicked()
        switch app.kind {
        case .deed: if let d = DockDeed.parts(app.path) { Deed.run(d.action) }; return
        case .file: NSWorkspace.shared.open(URL(fileURLWithPath: app.path)); return
        case .clock: ControlModel.open(.agenda); return
        default: break
        }
        if let r = instances(app).first, r.isActive {
            switch optI("dock.active") {
            case 1: if AXIsProcessTrusted() { AppWindows.list(r).filter { !$0.minimized }.forEach(AppWindows.minimize) } else { r.hide() }
            case 2: AppWindows.cycle(app, 1)
            case 3: break
            default: r.hide()
            }
            return
        }
        open(app.path, id: app.running ? nil : app.id)
    }

    func open(_ path: String, id: String? = nil) {
        if let id {
            Self.each { $0.launching.insert(id) }
            DispatchQueue.main.asyncAfter(deadline: .now() + 10) { Self.each { $0.launching.remove(id) } }
        }
        let c = NSWorkspace.OpenConfiguration()
        c.activates = true
        NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: path), configuration: c) { _, error in
            guard error != nil, let id else { return }
            DispatchQueue.main.async { Self.each { $0.launching.remove(id) } }
        }
    }

    func openFiles(_ urls: [URL], with app: DockApp) {
        NSWorkspace.shared.open(urls, withApplicationAt: URL(fileURLWithPath: app.path), configuration: NSWorkspace.OpenConfiguration())
    }
}
