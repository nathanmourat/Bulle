import AppKit
import SwiftUI

let workspaceOptions = OptGroup(name: "Espaces de travail", symbol: "rectangle.3.group", list: [
    tog("space.tabs", "Garder aussi les onglets", "Safari, Chrome et ses cousins. macOS demande une autorisation par navigateur. Les fenêtres privées de Chrome sont ignorées ; Safari ne permet pas de les reconnaître.", true),
    tog("space.hide", "Masquer les autres apps à l'ouverture d'un espace"),
    tog("space.session", "Se souvenir de la session", "Relève les fenêtres et documents ouverts toutes les cinq minutes, sur ce Mac seulement. Après un redémarrage, Bulle propose de les rouvrir."),
])

var workspaceCommands: [Command] {[
    cmd("Espaces de travail", "rectangle.3.group", "apps fichiers onglets fenetres rouvrir ensemble projet") { WorkspacesView.show() },
    cmd("Enregistrer l'espace de travail…", "rectangle.3.group.bubble", "apps fichiers onglets fenetres garder") { Workspaces.shared.capture() },
    cmd("Reprendre la session d'avant le redémarrage", "clock.arrow.circlepath", "restaurer rouvrir fenetres documents") { Session2.resume() },
] + Workspaces.shared.list.map { w in cmd("Espace : \(w.name)", "rectangle.3.group", "ouvrir travail") { Workspaces.shared.open(w) } }}

// MARK: - Bureau virtuel affiché

enum Desk {
    /// Numéro du bureau affiché (0 en plein écran) et nombre de bureaux, sur l'écran principal.
    static func read(_ displays: [[String: Any]]) -> (now: Int, count: Int)? {
        guard let d = displays.first, let l = d["Spaces"] as? [[String: Any]], let c = d["Current Space"] as? [String: Any] else { return nil }
        func id(_ s: [String: Any]) -> Int? { s["ManagedSpaceID"] as? Int ?? s["id64"] as? Int }
        let desks = l.filter { ($0["type"] as? Int ?? 0) == 0 }
        return ((desks.firstIndex { id($0) == id(c) } ?? -1) + 1, desks.count)
    }
    struct Room: Equatable { let id: Int, name: String, here: Bool }
    /// Tous les bureaux, dans l'ordre de Mission Control, plein écran compris.
    static func rooms(_ displays: [[String: Any]]) -> [Room] {
        displays.enumerated().flatMap { k, d -> [Room] in
            func id(_ s: [String: Any]?) -> Int? { s?["ManagedSpaceID"] as? Int ?? s?["id64"] as? Int }
            let now = id(d["Current Space"] as? [String: Any]), more = displays.count > 1 ? ", écran \(k + 1)" : ""; var n = 0, full = 0
            return (d["Spaces"] as? [[String: Any]] ?? []).compactMap { s in
                guard let i = id(s) else { return nil }
                if (s["type"] as? Int ?? 0) == 0 { n += 1; return Room(id: i, name: "Bureau \(n)\(more)", here: i == now) }
                full += 1; return Room(id: i, name: "Plein écran \(full)\(more)", here: i == now)
            }
        }
    }
    private static var cache: (at: Double, v: (now: Int, count: Int)?) = (0, nil)
    static var state: (now: Int, count: Int)? {
        let t = CACurrentMediaTime()
        if t - cache.at > 0.5 { cache = (t, read(Private.displays())) }
        return cache.v
    }
    static func start() {
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) { _ in cache.at = 0; AutoProfile.evaluate(); Widgets.shared.deskChanged() }
    }
    /// « bureau:2 » dans la condition d'un profil.
    static func number(_ when: String) -> Int { when.wholeMatch(of: /\s*bureau:\s*(\d+)\s*/).flatMap { Int($0.1) } ?? 0 }
}

// MARK: - Espaces de travail

struct Workspace: Codable, Equatable, Identifiable {
    struct Docs: Codable, Equatable { var app = "", files: [String] = [] }
    struct Web: Codable, Equatable { var browser = "", windows: [[String]] = [] }
    var id = UUID(), name = "", date = Date.distantPast, boot = 0
    var places: [WindowLayout.Place] = [], docs: [Docs] = [], tabs: [Web] = [], profile = ""
    var isEmpty: Bool { places.isEmpty && docs.isEmpty && tabs.isEmpty }
    var said: String {
        let a = Set(places.map(\.path)).count, d = docs.reduce(0) { $0 + $1.files.count }, t = tabs.flatMap(\.windows).reduce(0) { $0 + $1.count }
        return [(a, "app"), (places.count, "fenêtre"), (d, "document"), (t, "onglet")].filter { $0.0 > 0 }.map { "\($0.0) \($0.1)\($0.0 > 1 ? "s" : "")" }.joined(separator: ", ")
    }
}

final class Workspaces: Stored<Workspace> {
    static let shared = Workspaces("espaces", like: Workspace())

    /// Relevé hors du fil principal : une app lente ne bloque pas le dock.
    static func snapshot(tabs: Bool, then: @escaping (Workspace) -> Void) {
        let apps = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular && $0.bundleIdentifier != Bundle.main.bundleIdentifier }
        DispatchQueue.global(qos: .utility).async {
            var w = Workspace(date: Date(), boot: Session2.boot)
            for a in apps {
                guard let path = a.bundleURL?.path else { continue }
                let l = AppWindows.list(a)
                w.places += l.filter { !$0.minimized }.compactMap { x in AppWindows.frame(x.element).map { .init(bundle: a.bundleIdentifier ?? "", path: path, title: x.title, frame: $0) } }
                let files = l.compactMap { AppWindows.get($0.element, kAXDocumentAttribute, as: String.self).flatMap(URL.init(string:)) }.filter { $0.isFileURL && FileManager.default.fileExists(atPath: $0.path) }.map(\.path)
                if !files.isEmpty { w.docs.append(.init(app: path, files: Array(NSOrderedSet(array: files)) as? [String] ?? files)) }
            }
            DispatchQueue.main.async {
                w.profile = Profiles.shared.list[Profiles.shared.index(nil)].id.uuidString
                let ids = tabs ? apps.compactMap(\.bundleIdentifier).filter(Tabs.handles) : []
                guard !ids.isEmpty else { then(w); return }
                let wait = DispatchGroup()
                for id in Set(ids) {
                    wait.enter()
                    Tabs.list(id, privately: false) { l in
                        let g = Dictionary(grouping: l.filter { $0.url.hasPrefix("http") }, by: \.window).sorted { $0.key < $1.key }.map { $0.value.map(\.url) }
                        if !g.isEmpty { w.tabs.append(.init(browser: id, windows: g)) }
                        wait.leave()
                    }
                }
                wait.notify(queue: .main) { then(w) }
            }
        }
    }
    func capture(replacing old: Workspace? = nil) {
        guard AXIsProcessTrusted() else { Toast.show("hand.raised", "Autorise l'accessibilité pour lire les fenêtres"); return }
        Self.snapshot(tabs: opt("space.tabs")) { w in
            guard !w.isEmpty else { Toast.show("macwindow", "Aucune fenêtre à enregistrer"); return }
            var w = w
            if let old, let i = self.list.firstIndex(where: { $0.id == old.id }) { w.id = old.id; w.name = old.name; self.list[i] = w; Toast.show("checkmark", "« \(w.name) » mis à jour", seconds: 2); return }
            guard let n = Ask.text("Nom de l'espace de travail", w.said, "Espace \(self.list.count + 1)") else { return }
            w.name = n; self.list.append(w); Command.forget()
        }
    }

    /// Rouvre apps, documents et onglets, puis remet les fenêtres en place.
    func open(_ w: Workspace, hide: Bool = opt("space.hide")) {
        let fm = FileManager.default
        if let id = UUID(uuidString: w.profile), Profiles.shared.list.contains(where: { $0.id == id }) { Profiles.shared.select(id) }
        if hide {
            let keep = Set(w.places.map(\.path))
            NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular && !keep.contains($0.bundleURL?.path ?? "") && $0.bundleIdentifier != Bundle.main.bundleIdentifier }.forEach { $0.hide() }
        }
        let missing = Set(w.docs.flatMap(\.files)).filter { !fm.fileExists(atPath: $0) }.count
        for d in w.docs where fm.fileExists(atPath: d.app) {
            let urls = d.files.filter { fm.fileExists(atPath: $0) }.map { URL(fileURLWithPath: $0) }
            if !urls.isEmpty { NSWorkspace.shared.open(urls, withApplicationAt: URL(fileURLWithPath: d.app), configuration: NSWorkspace.OpenConfiguration()) }
        }
        for t in w.tabs { Tabs.list(t.browser) { now in let open = Set(now.map(\.url)); for g in t.windows where !g.allSatisfy(open.contains) { Tabs.open(t.browser, g) } } }
        let layout = WindowLayout(name: w.name, places: w.places.filter { fm.fileExists(atPath: $0.path) })
        DispatchQueue.main.asyncAfter(deadline: .now() + (w.docs.isEmpty && w.tabs.isEmpty ? 0 : 2)) { Layouts.shared.apply(layout) }
        Toast.show("rectangle.3.group", "Ouverture de « \(w.name) »" + (missing > 0 ? " : \(missing) document\(missing > 1 ? "s" : "") introuvable\(missing > 1 ? "s" : "")" : ""), seconds: 4)
    }
}

/// La session relevée pendant l'utilisation, gardée après un redémarrage.
enum Session2 {
    static let boot: Int = {
        var t = timeval(), n = MemoryLayout<timeval>.size
        return sysctlbyname("kern.boottime", &t, &n, nil, 0) == 0 ? t.tv_sec : 0
    }()
    private static let store = Stored<Workspace>("session", like: Workspace())      // [en cours, celle d'avant]
    /// Range une nouvelle session sans jamais écraser celle d'avant le redémarrage. À une minute près : l'horloge peut être recalée.
    static func keep(_ new: Workspace, in l: [Workspace]) -> [Workspace] {
        guard let now = l.first else { return [new] }
        return abs(now.boot - new.boot) < 60 ? [new] + l.dropFirst().prefix(1) : [new, now]
    }
    static var before: Workspace? { store.list.first { abs($0.boot - boot) >= 60 && !$0.isEmpty } }
    private static var minutes = 0
    static func start() {
        guard opt("space.session") else { return }
        if let b = before, Date().timeIntervalSince(b.date) < 7 * 86400, ProcessInfo.processInfo.systemUptime < 1800, UserDefaults.standard.integer(forKey: "sessionProposee") != boot {
            UserDefaults.standard.set(boot, forKey: "sessionProposee")
            DispatchQueue.main.asyncAfter(deadline: .now() + 6) { Toast.show("clock.arrow.circlepath", "Reprendre la session d'avant ? \(b.said)", seconds: 25, button: "Reprendre") { resume() } }
        }
    }
    static func minute() {
        guard opt("space.session"), AXIsProcessTrusted() else { return }
        minutes += 1
        // Les dix premières minutes, le Mac est encore en train de tout rouvrir.
        if minutes % 5 == 0 { save() }
    }
    static func save() { Workspaces.snapshot(tabs: opt("space.tabs") && UserDefaults.standard.bool(forKey: "ongletsAutorises")) { w in if !w.isEmpty { store.list = keep(w, in: store.list) } } }
    static func resume() {
        guard var b = before else {
            if opt("space.session") { Toast.show("clock", "Aucune session gardée d'avant le dernier redémarrage", seconds: 4) }
            else { Toast.show("clock", "Bulle ne garde pas encore la session", seconds: 8, button: "Activer") { setOpt("space.session", true) } }
            return
        }
        b.name = "Session d'avant"; b.profile = ""
        Workspaces.shared.open(b, hide: false)
    }
}

struct WorkspacesView: View {
    @ObservedObject private var store = Workspaces.shared
    static func show() { ToolWindow.show("Espaces de travail", CGSize(width: 520, height: 420)) { WorkspacesView() } }
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Un espace garde tes apps, documents, onglets et la place des fenêtres. Un clic rouvre tout.").foregroundStyle(.secondary)
            if store.list.isEmpty { Text("Aucun espace enregistré. Ouvre ce dont tu as besoin, puis enregistre.").padding(.vertical, 30).frame(maxWidth: .infinity) }
            ScrollView { VStack(spacing: 8) { ForEach(store.list) { w in
                HStack(spacing: 10) {
                    Image(systemName: "rectangle.3.group").font(.title3).frame(width: 30)
                    VStack(alignment: .leading, spacing: 2) { Text(w.name).fontWeight(.semibold); Text(w.said).font(.caption).foregroundStyle(.secondary) }
                    Spacer()
                    Button("Ouvrir") { store.open(w) }.accessibilityLabel("Ouvrir \(w.name)")
                    Menu("Autres actions") {
                        Button("Mettre à jour avec ce qui est ouvert") { store.capture(replacing: w) }
                        Button("Renommer…") { if let n = Ask.text("Nouveau nom", "", w.name), let i = store.list.firstIndex(where: { $0.id == w.id }) { store.list[i].name = n; Command.forget() } }
                        Button("Retirer de la liste") { store.list.removeAll { $0.id == w.id }; Command.forget() }
                    }.menuStyle(.borderlessButton).fixedSize().accessibilityLabel("Autres actions pour \(w.name)")
                }.padding(10).tile(14)
            } } }
            HStack { Button("Enregistrer ce qui est ouvert…") { store.capture() }; Spacer(); if Session2.before != nil { Button("Reprendre la session d'avant") { Session2.resume() } } }
        }
    }
}
