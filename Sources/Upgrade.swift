import AppKit
import SwiftUI

/// Mise à jour de Bulle depuis ses versions publiées sur GitHub. Le dépôt est privé : tout passe par l'outil « gh »,
/// déjà connecté au compte de l'utilisateur. Bulle ne voit et ne garde aucun mot de passe.
final class Upgrade: ObservableObject {
    static let shared = Upgrade()
    struct Release: Equatable { let version, notes, asset, repo, tag: String; let size: Int }
    enum Step: Equatable { case idle, looking, fetching, installing, latest, failed(String) }
    @Published private(set) var step = Step.idle
    @Published private(set) var release: Release?          // seulement si elle est plus récente que cette Bulle
    var busy: Bool { [.looking, .fetching, .installing].contains(step) }

    static var gh: String? {
        #if DEBUG       // faux « gh » des essais de panne
        if let i = CommandLine.arguments.firstIndex(of: "--gh") { return CommandLine.arguments[safe: i + 1] }
        #endif
        return ["/opt/homebrew/bin/gh", "/usr/local/bin/gh"].first(where: FileManager.default.isExecutableFile)
    }

    /// La réponse de GitHub, ou nil si elle ne contient pas d'app à installer. L'étiquette sert d'argument : elle doit être un numéro.
    static func parse(_ d: Data, repo: String) -> Release? {
        guard let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any], let tag = j["tagName"] as? String, tag.wholeMatch(of: /v?\d+(\.\d+)*/) != nil else { return nil }
        let v = tag.trimmingCharacters(in: .letters), name = "Bulle-\(v).zip"
        guard let a = (j["assets"] as? [[String: Any]])?.first(where: { $0["name"] as? String == name }) else { return nil }
        return Release(version: v, notes: (j["body"] as? String ?? "").replacingOccurrences(of: "\r", with: ""), asset: name, repo: repo, tag: tag, size: a["size"] as? Int ?? 0)
    }

    /// `quiet` : recherche automatique, qui ne parle que s'il y a du nouveau.
    func look(quiet: Bool = false) {
        guard !busy else { if !quiet { UpgradeView.show() }; return }
        let r = optS("safety.repo")
        if !quiet { UpgradeView.show() }
        guard !Web.blocked else { return fail("Les connexions de Bulle sont coupées dans les réglages.") }
        guard r.wholeMatch(of: /[\w.-]+\/[\w.-]+/) != nil else { return fail("Le dépôt des versions n'est pas indiqué dans les réglages.") }
        guard let gh = Self.gh else { return fail("Il manque l'outil « gh », qui lit ton dépôt privé. Il s'installe avec : brew install gh") }
        step = .looking
        Journal.note("GitHub", "recherche d'une nouvelle version")
        Shell.run(gh, ["release", "view", "--repo", r, "--json", "tagName,body,assets"], timeout: 30) { d in
            guard let d else { return self.fail(Net.shared.online ? "GitHub n'a pas répondu. Vérifie que « gh » est connecté à ton compte : gh auth status" : "Pas de connexion à Internet.") }
            guard let n = Self.parse(d, repo: r) else { return self.fail("La dernière version publiée ne contient pas d'app à installer.") }
            guard Versions.newer(n.version, than: Versions.now) else { self.release = nil; self.step = .latest; return }
            self.release = n; self.step = .idle
            guard quiet, UserDefaults.standard.string(forKey: "versionIgnoree") != n.version else { return }
            Toast.show("arrow.down.circle.fill", "Bulle \(n.version) est disponible", seconds: 20, button: "Voir") { UpgradeView.show() }
        }
    }
    #if DEBUG
    /// Exemple dessiné par l'album, sans rien demander à GitHub.
    func sample(_ notes: String?) { release = notes.map { Release(version: "9.9", notes: $0, asset: "", repo: "", tag: "", size: 6_442_052) }; step = notes == nil ? .latest : .idle }
    #endif
    private func fail(_ s: String) { step = .failed(s); Journal.note("Mise à jour", s) }

    func skip() { if let v = release?.version { UserDefaults.standard.set(v, forKey: "versionIgnoree") }; UpgradeView.close() }

    /// Télécharge, vérifie, remplace, relance. Rien n'est touché tant que la nouvelle app n'est pas vérifiée.
    func install() {
        guard !busy, let r = release, let gh = Self.gh else { return }
        guard !Web.blocked else { return fail("Les connexions de Bulle sont coupées dans les réglages.") }
        let fm = FileManager.default, dir = fm.temporaryDirectory.appending(path: "bulle-maj-\(UUID().uuidString)")
        guard (try? fm.createDirectory(at: dir, withIntermediateDirectories: true)) != nil else { return fail("Impossible de préparer le téléchargement.") }
        func stop(_ s: String) { try? fm.removeItem(at: dir); fail(s) }
        step = .fetching
        Journal.note("GitHub", "téléchargement de Bulle \(r.version)")
        Shell.run(gh, ["release", "download", r.tag, "--repo", r.repo, "--pattern", r.asset, "--dir", dir.path], timeout: 600) { d in
            guard d != nil else { return stop("Le téléchargement a échoué. Rien n'est changé.") }
            self.step = .installing
            Shell.run("/usr/bin/ditto", ["-x", "-k", dir.appending(path: r.asset).path, dir.path], timeout: 120) { d in
                let app = dir.appending(path: "Bulle.app")
                guard d != nil else { return stop("Le fichier téléchargé est abîmé. Rien n'est changé.") }
                if let why = Versions.refusal(app, wanted: r.version) { return stop(why) }
                UserDefaults.standard.set(r.notes, forKey: "nouveautes")
                if let why = Versions.swap(app, then: { try? fm.removeItem(at: dir) }) { stop(why) }
            }
        }
    }

    /// Au premier lancement d'une version différente de la dernière vue.
    static func welcome() {
        let d = UserDefaults.standard, old = d.string(forKey: "versionVue"), now = Versions.now
        d.set(now, forKey: "versionVue")
        guard let old, Versions.newer(now, than: old) else { return }
        let notes = d.string(forKey: "nouveautes") ?? ""
        Toast.show("sparkles", "Bulle est passée à la version \(now)", seconds: 12, button: notes.isEmpty ? nil : "Nouveautés") { ToolText.show("Nouveautés de Bulle", notes) }
    }
}

struct UpgradeView: View {
    private static weak var window: ToolWindow?
    static func show() { window = ToolWindow.show("Mise à jour de Bulle", CGSize(width: 440, height: 380)) { UpgradeView() } }
    static func close() { window?.close() }
    @ObservedObject private var u = Upgrade.shared
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 52, height: 52)
                VStack(alignment: .leading, spacing: 2) {
                    Text(u.release.map { tr("Bulle \($0.version) est disponible") } ?? "Bulle \(Versions.now)").font(.bulle(size: 17, weight: .semibold))
                    Text(line).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            if let r = u.release {
                ScrollView { MarkdownView(text: r.notes, folder: Store.folder) { _ in }.frame(maxWidth: .infinity, alignment: .leading) }
                HStack {
                    Button("Ignorer cette version") { u.skip() }
                    Spacer()
                    Button("Plus tard") { Self.close() }
                    Button("Installer et relancer") { u.install() }.buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
                }.disabled(u.busy)
            } else {
                Spacer()
                HStack { Spacer(); Button("Chercher à nouveau") { u.look() }.disabled(u.busy) }
            }
        }
        .overlay(alignment: .topTrailing) { if u.busy { ProgressView().controlSize(.small) } }
    }
    private var line: String {
        switch u.step {
        case .looking: tr("Recherche en cours…")
        case .fetching: tr("Téléchargement…")
        case .installing: tr("Vérification et installation…")
        case .latest: tr("C'est la dernière version.")
        case .failed(let s): tr(s)
        case .idle: u.release.map { tr("Tu as la \(Versions.now).") + " " + Fmt.bytes(Double($0.size)) } ?? ""
        }
    }
}
