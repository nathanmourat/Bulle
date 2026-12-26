import AppKit
import SwiftUI

/// Mise à jour de Bulle depuis ses versions publiées sur GitHub. Le dépôt est public : ni compte, ni mot de passe.
final class Upgrade: ObservableObject {
    static let shared = Upgrade()
    struct Release: Equatable { let version, notes: String; let url: URL; let size: Int }
    enum Step: Equatable { case idle, looking, fetching, installing, latest, failed(String) }
    @Published private(set) var step = Step.idle
    @Published private(set) var release: Release?          // seulement si elle est plus récente que cette Bulle
    var busy: Bool { [.looking, .fetching, .installing].contains(step) }

    /// Adresse de la dernière version publiée ; un dossier local pour les essais de panne.
    private static func address(_ repo: String) -> URL? {
        #if DEBUG
        if let i = CommandLine.arguments.firstIndex(of: "--github"), let d = CommandLine.arguments[safe: i + 1] { return URL(fileURLWithPath: d).appending(path: "derniere.json") }
        #endif
        return URL(string: "https://api.github.com/repos/\(repo)/releases/latest")
    }
    private static func trusted(_ u: URL) -> Bool {
        #if DEBUG
        if u.isFileURL { return true }
        #endif
        return u.scheme == "https" && u.host() == "github.com"
    }

    /// La réponse de GitHub, ou nil si elle ne contient pas d'app à installer.
    static func parse(_ d: Data) -> Release? {
        guard let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any], let tag = j["tag_name"] as? String, tag.wholeMatch(of: /v?\d+(\.\d+)*/) != nil else { return nil }
        let v = tag.trimmingCharacters(in: .letters)
        guard let a = (j["assets"] as? [[String: Any]])?.first(where: { $0["name"] as? String == "Bulle-\(v).zip" }), let u = (a["browser_download_url"] as? String).flatMap(URL.init(string:)), trusted(u) else { return nil }
        return Release(version: v, notes: (j["body"] as? String ?? "").replacingOccurrences(of: "\r", with: ""), url: u, size: a["size"] as? Int ?? 0)
    }

    /// `quiet` : recherche automatique, qui ne parle que s'il y a du nouveau.
    func look(quiet: Bool = false) {
        guard !busy else { if !quiet { UpgradeView.show() }; return }
        let r = optS("safety.repo")
        if !quiet { UpgradeView.show() }
        guard !Web.blocked else { return fail("Les connexions de Bulle sont coupées dans les réglages.") }
        guard r.wholeMatch(of: /[\w.-]+\/[\w.-]+/) != nil, let from = Self.address(r) else { return fail("Le dépôt des versions n'est pas indiqué dans les réglages.") }
        step = .looking
        Journal.note("GitHub", "recherche d'une nouvelle version")
        let ask = URLRequest(url: from, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30)
        URLSession.shared.dataTask(with: ask) { d, a, _ in DispatchQueue.main.async {      // vérifié : Web.blocked et journal au-dessus
            guard let d, let a else { return self.fail(Net.shared.online ? "GitHub n'a pas répondu. Réessaie plus tard." : "Pas de connexion à Internet.") }
            switch (a as? HTTPURLResponse)?.statusCode ?? 200 {
            case 200: break
            case 404: return self.fail("Aucune version publiée trouvée : le dépôt est peut-être redevenu privé.")
            case 403, 429: return self.fail("GitHub limite les recherches pour l'instant. Réessaie dans une heure.")
            default: return self.fail("GitHub n'a pas répondu. Réessaie plus tard.")
            }
            guard let n = Self.parse(d) else { return self.fail("La dernière version publiée ne contient pas d'app à installer.") }
            guard Versions.newer(n.version, than: Versions.now) else { self.release = nil; self.step = .latest; return }
            self.release = n; self.step = .idle
            guard quiet, UserDefaults.standard.string(forKey: "versionIgnoree") != n.version else { return }
            Toast.show("arrow.down.circle.fill", "Bulle \(n.version) est disponible", seconds: 20, button: "Voir") { UpgradeView.show() }
        } }.resume()
    }
    #if DEBUG
    /// Exemple dessiné par l'album, sans rien demander à GitHub.
    func sample(_ notes: String?) { release = notes.map { Release(version: "9.9", notes: $0, url: URL(fileURLWithPath: "/"), size: 6_442_052) }; step = notes == nil ? .latest : .idle }
    #endif
    private func fail(_ s: String) { step = .failed(s); Journal.note("Mise à jour", s) }

    func skip() { if let v = release?.version { UserDefaults.standard.set(v, forKey: "versionIgnoree") }; UpgradeView.close() }

    /// Télécharge, vérifie, remplace, relance. Rien n'est touché tant que la nouvelle app n'est pas vérifiée.
    func install() {
        guard !busy, let r = release else { return }
        guard !Web.blocked else { return fail("Les connexions de Bulle sont coupées dans les réglages.") }
        let fm = FileManager.default, dir = fm.temporaryDirectory.appending(path: "bulle-maj-\(UUID().uuidString)")
        guard (try? fm.createDirectory(at: dir, withIntermediateDirectories: true)) != nil else { return fail("Impossible de préparer le téléchargement.") }
        func stop(_ s: String) { try? fm.removeItem(at: dir); fail(s) }
        step = .fetching
        Journal.note("GitHub", "téléchargement de Bulle \(r.version)")
        let zip = dir.appending(path: "Bulle.zip")
        URLSession.shared.downloadTask(with: r.url) { file, a, _ in      // vérifié : Web.blocked et journal au-dessus
            // Le fichier temporaire disparaît à la fin de cette fonction : on le range tout de suite.
            let ok = file.map { (try? fm.moveItem(at: $0, to: zip)) != nil } == true && ((a as? HTTPURLResponse)?.statusCode ?? 200) == 200
            DispatchQueue.main.async {
            guard ok else { return stop("Le téléchargement a échoué. Rien n'est changé.") }
            self.step = .installing
            Shell.run("/usr/bin/ditto", ["-x", "-k", zip.path, dir.path], timeout: 120) { d in
                let app = dir.appending(path: "Bulle.app")
                guard d != nil else { return stop("Le fichier téléchargé est abîmé. Rien n'est changé.") }
                if let why = Versions.refusal(app, wanted: r.version) { return stop(why) }
                UserDefaults.standard.set(r.notes, forKey: "nouveautes")
                if let why = Versions.swap(app, then: { try? fm.removeItem(at: dir) }) { stop(why) }
            }
            }
        }.resume()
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
