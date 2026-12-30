import AppKit
import Combine
import ServiceManagement
import SwiftUI

// MARK: - Rangement dans Applications

/// Ouverte depuis Téléchargements ou depuis l'image disque, Bulle tourne dans une copie que macOS protège : elle ne peut ni se mettre à jour, ni se retrouver facilement.
enum Settle {
    static func placed(_ path: String) -> Bool { !path.contains("/AppTranslocation/") && path.split(separator: "/").dropLast().contains("Applications") }
    static var here: Bool { placed(Bundle.main.bundlePath) }
    enum Outcome: Equatable { case moved(URL), already(URL), other, failed }

    /// Le premier dossier où écrire : celui de tout le Mac, sinon celui du compte.
    static func folder(_ l: [URL]) -> URL? {
        let fm = FileManager.default
        return l.first { d in
            if !fm.fileExists(atPath: d.path) { try? fm.createDirectory(at: d, withIntermediateDirectories: false) }
            return fm.isWritableFile(atPath: d.path)
        }
    }
    /// Copie l'app à côté de sa place, la vérifie, puis la met en place. Une version plus ancienne va à la corbeille, une autre app du même nom ne bouge pas.
    static func copy(_ u: URL, to dir: URL, valid: (URL) -> Bool, bin: (URL) throws -> Void) -> Outcome {
        let fm = FileManager.default, to = dir.appending(path: "Bulle.app"), fresh = dir.appending(path: ".Bulle-nouvelle.app")
        func id(_ a: URL) -> String? { NSDictionary(contentsOf: a.appending(path: "Contents/Info.plist"))?["CFBundleIdentifier"] as? String }
        let there = fm.fileExists(atPath: to.path)
        if there {
            guard let mine = id(u), id(to) == mine else { return .other }
            if !Versions.newer(Versions.version(u), than: Versions.version(to)), valid(to) { return .already(to) }
        }
        do {
            try? fm.removeItem(at: fresh)
            try fm.copyItem(at: u, to: fresh)
            guard valid(fresh) else { try? fm.removeItem(at: fresh); return .failed }
            release(fresh)
            if there { try bin(to) }
            try fm.moveItem(at: fresh, to: to)
            return .moved(to)
        } catch { try? fm.removeItem(at: fresh); Journal.note("Rangement", error.localizedDescription); return .failed }
    }
    /// Retire la marque « téléchargé » de la copie : elle vient d'une Bulle que l'utilisateur a déjà autorisée. Avec la marque, macOS l'ouvrirait encore depuis un dossier caché.
    private static func release(_ app: URL) {
        let all = FileManager.default.enumerator(atPath: app.path)?.compactMap { $0 as? String } ?? []
        for p in [app.path] + all.map({ app.path + "/" + $0 }) { removexattr(p, "com.apple.quarantine", XATTR_NOFOLLOW) }
    }

    /// Remplacé pendant les essais.
    static var run: () -> Void = {
        let home = FileManager.default.homeDirectoryForCurrentUser, d = UserDefaults.standard
        guard let dir = folder([URL(fileURLWithPath: "/Applications"), home.appending(path: "Applications")]) else { return byHand() }
        func leave(_ app: URL) {
            // L'ouverture avec le Mac suit l'app à sa nouvelle place.
            if SMAppService.mainApp.status == .enabled { try? SMAppService.mainApp.unregister(); d.set(true, forKey: "ouvertureARemettre") }
            d.set(true, forKey: "accueilReprendre")
            Relaunch.quietly(at: app.path)
        }
        switch copy(Bundle.main.bundleURL, to: dir, valid: { Versions.info($0) != nil }, bin: { try FileManager.default.trashItem(at: $0, resultingItemURL: nil) }) {
        case .moved(let app): leave(app)
        case .already(let app):
            if AskMore.confirm("Bulle est déjà dans Applications", "Cette copie se ferme et celle d'Applications s'ouvre.", ok: "L'ouvrir") { leave(app) }
        case .other: _ = AskMore.confirm("Une autre app nommée Bulle est dans Applications", "Bulle n'y touche pas. Renomme-la, puis recommence.", ok: "Compris")
        case .failed: byHand()
        }
    }
    private static func byHand() {
        if AskMore.confirm("Bulle n'a pas pu se ranger toute seule", "Quitte Bulle, puis glisse-la dans le dossier Applications avec le Finder.", ok: "Ouvrir Applications") { NSWorkspace.shared.open(URL(fileURLWithPath: "/Applications")) }
    }
    /// Pour ceux qui ont déjà passé l'accueil : un message par version, pas plus.
    static func offer() {
        #if !DEBUG
        let d = UserDefaults.standard
        guard !here, Bundle.main.bundlePath.hasSuffix(".app"), d.string(forKey: "rangementDit") != Versions.now else { return }
        d.set(Versions.now, forKey: "rangementDit")
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { Toast.show("folder.badge.plus", "Bulle n'est pas dans Applications", seconds: 20, button: "La ranger") { run() } }
        #endif
    }
}

/// Ouverture avec le Mac.
enum Login {
    static var on: Bool { SMAppService.mainApp.status == .enabled }
    static func set(_ v: Bool) {
        do { if v { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() } } catch { Journal.note("Ouverture", error.localizedDescription) }
        if v, SMAppService.mainApp.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
    }
}

// MARK: - Dock d'Apple

/// Le Dock d'Apple, seulement lu. Bulle ne le change jamais.
enum AppleDock {
    struct Look: Equatable { var hidden: Bool, edge: Edge }
    /// Remplacé pendant les essais.
    static var read: () -> Look = {
        let id = "com.apple.dock" as CFString
        CFPreferencesAppSynchronize(id)
        let side = CFPreferencesCopyAppValue("orientation" as CFString, id) as? String
        return Look(hidden: CFPreferencesCopyAppValue("autohide" as CFString, id) as? Bool ?? false, edge: side == "left" ? .left : side == "right" ? .right : .bottom)
    }
    static func covered(_ l: Look, by mine: Edge) -> Bool { !l.hidden && l.edge == mine }
    /// Un côté où Bulle ne croise pas le Dock d'Apple.
    static func free(_ l: Look) -> Edge { l.edge == .left ? .right : .left }
}

// MARK: - Accueil

/// Les trois réglages qui évitent les ennuis du premier jour.
struct FirstSteps: View {
    @ObservedObject private var prefs = Prefs.shared
    @StateObject private var dock = Box(AppleDock.read())
    @StateObject private var login = Box(false)
    private let clock = Timer.publish(every: 2, on: .main, in: .common).autoconnect()
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            row(Settle.here, "Bulle dans Applications", "Tu la rouvres avec Spotlight en tapant « Bulle », et ses mises à jour peuvent s'installer.") {
                if !Settle.here { Button("Ranger…") { Settle.run() } }
            }
            row(login.v, "Ouvrir Bulle avec le Mac", Settle.here ? "Elle est là à chaque démarrage, sans rien relancer." : "Range d'abord Bulle dans Applications.") {
                Toggle("Ouvrir Bulle avec le Mac", isOn: Binding(get: { login.v }, set: { Login.set($0); login.v = Login.on })).labelsHidden().toggleStyle(.switch).disabled(!Settle.here && !login.v)
            }
            let covered = !prefs.companion && AppleDock.covered(dock.v, by: prefs.edge)
            row(!covered, "Un seul dock à la fois", dockText(covered)) {
                if covered { Button("Mettre Bulle sur le côté") { prefs.edge = AppleDock.free(dock.v) } }
            }
        }
        .onAppear(perform: look)
        .onReceive(clock) { _ in look() }
    }
    /// macOS met jusqu'à 40 ms à répondre : jamais sur le fil principal.
    private func look() {
        DispatchQueue.global(qos: .userInitiated).async {
            let l = AppleDock.read(), o = Login.on
            DispatchQueue.main.async {
                if l != dock.v { dock.v = l }
                if o != login.v { login.v = o }
            }
        }
    }
    private func dockText(_ covered: Bool) -> String {
        if prefs.companion { return dock.v.hidden ? "Bulle complète le Dock d'Apple, qui est masqué. ⌥⌘D le fait revenir." : "Bulle complète le Dock d'Apple, sans le recouvrir." }
        if covered { return "Bulle recouvre le Dock d'Apple, sans jamais le modifier. Pour le masquer, appuie sur ⌥⌘D. Le même raccourci le fait revenir." }
        return dock.v.hidden ? "Le Dock d'Apple est masqué. ⌥⌘D le fait revenir." : "Le Dock d'Apple et Bulle sont sur deux bords différents."
    }
    private func row<V: View>(_ ok: Bool, _ name: String, _ text: String, @ViewBuilder _ act: () -> V) -> some View {
        HStack(alignment: .top) {
            Image(systemName: ok ? "checkmark.circle.fill" : "circle").foregroundStyle(ok ? .good : .secondary)
            VStack(alignment: .leading, spacing: 2) { Text(tr(name)).font(.headline); Text(tr(text)).font(.callout).fixedSize(horizontal: false, vertical: true) }
            Spacer()
            act()
        }
    }
}
