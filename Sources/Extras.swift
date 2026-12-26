import AppKit
import SwiftUI
import Vision

// MARK: - Examen, météo, devises

enum Exam {
    static func label(_ now: Date) -> String? {
        let p = Prefs.shared
        guard !p.examName.isEmpty else { return nil }
        let c = Calendar.current, d = c.dateComponents([.day], from: c.startOfDay(for: now), to: c.startOfDay(for: p.examDate)).day ?? -1
        return d < 0 ? nil : d == 0 ? "\(p.examName) aujourd'hui" : "\(p.examName) J-\(d)"
    }
}

/// open-meteo.com : sans compte ni clé. Seul le nom de la ville choisie est envoyé.
final class Weather: ObservableObject {
    static let shared = Weather()
    struct Now: Equatable { var temperature: Int; var symbol: String; var text: String }
    @Published var now: Now?
    private var last = Date.distantPast
    private var place: (city: String, lat: Double, lon: Double)?

    func reload() { Forecast.forget(); refresh(force: true) }
    func refresh(force: Bool = false) {
        let city = Prefs.shared.city.trimmingCharacters(in: .whitespaces)
        guard !city.isEmpty else { if now != nil { now = nil }; return }
        guard force || Date().timeIntervalSince(last) > 1800 else { return }
        last = Date()
        Task { @MainActor in
            if force { try? await Task.sleep(for: .seconds(1)); guard city == Prefs.shared.city.trimmingCharacters(in: .whitespaces) else { return } }     // fin de la frappe
            if place?.city != city {
                guard let r = await get("https://geocoding-api.open-meteo.com/v1/search", ["name": city, "count": "1", "language": "fr"]),
                      let p = (r["results"] as? [[String: Any]])?.first, let la = p["latitude"] as? Double, let lo = p["longitude"] as? Double else { now = nil; return }
                place = (city, la, lo)
            }
            guard let place, let r = await get("https://api.open-meteo.com/v1/forecast", ["latitude": "\(place.lat)", "longitude": "\(place.lon)", "current": "temperature_2m,weather_code,is_day"].merging(Forecast.units) { a, _ in a }),
                  let c = r["current"] as? [String: Any], let t = c["temperature_2m"] as? Double, let code = c["weather_code"] as? Int else { last = Date().addingTimeInterval(-1500); return }
            let (symbol, text) = Self.describe(code, day: c["is_day"] as? Int != 0)
            now = Now(temperature: Int(t.rounded()), symbol: symbol, text: "\(city) : \(text)")
        }
    }

    private func get(_ base: String, _ query: [String: String]) async -> [String: Any]? {
        var u = URLComponents(string: base)!
        u.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) }
        guard let url = u.url, let data = await Web.data(url, "météo") else { return nil }
        return try? JSONSerialization.jsonObject(with: data) as? [String: Any]
    }

    static func describe(_ code: Int, day: Bool) -> (String, String) {
        switch code {
        case 0: (day ? "sun.max.fill" : "moon.stars.fill", "ciel clair")
        case 1, 2: (day ? "cloud.sun.fill" : "cloud.moon.fill", "peu nuageux")
        case 3: ("cloud.fill", "couvert")
        case 45, 48: ("cloud.fog.fill", "brouillard")
        case 51...57: ("cloud.drizzle.fill", "bruine")
        case 61...67, 80...82: ("cloud.rain.fill", "pluie")
        case 71...77, 85, 86: ("cloud.snow.fill", "neige")
        case 95...99: ("cloud.bolt.rain.fill", "orage")
        default: ("cloud.fill", "nuageux")
        }
    }
}

/// Taux du jour de la Banque centrale européenne, lus seulement quand une conversion de devises est tapée.
final class Currency {
    static let shared = Currency()
    private(set) var perEuro: [String: Double] = UserDefaults.standard.dictionary(forKey: "taux") as? [String: Double] ?? [:]
    private var last = UserDefaults.standard.double(forKey: "tauxLe")
    private var loading = false
    private static let names = ["€": "EUR", "euro": "EUR", "euros": "EUR", "$": "USD", "dollar": "USD", "dollars": "USD", "£": "GBP", "livre": "GBP", "livres": "GBP", "¥": "JPY", "yen": "JPY", "yens": "JPY", "chf": "CHF"]

    static func code(_ s: String) -> String? {
        let l = s.lowercased()
        if let n = names[l] { return n }
        let c = s.uppercased()
        return c == "EUR" || c.count == 3 && (shared.perEuro[c] != nil || ["USD", "GBP", "JPY", "CHF", "CAD", "AUD", "CNY", "SEK", "NOK", "DKK", "PLN", "INR", "BRL", "MXN", "ZAR", "TRY", "KRW", "NZD", "SGD", "HKD"].contains(c)) ? c : nil
    }

    func convert(_ v: Double, _ from: String, _ to: String, reload: @escaping () -> Void) -> Double? {
        if Date().timeIntervalSince1970 - last > 43_200 { load(reload) }
        guard let a = from == "EUR" ? 1 : perEuro[from], let b = to == "EUR" ? 1 : perEuro[to] else { return nil }
        return v / a * b
    }

    private func load(_ done: @escaping () -> Void) {
        guard !loading, !Web.blocked, let url = URL(string: "https://www.ecb.europa.eu/stats/eurofxref/eurofxref-daily.xml") else { return }
        loading = true
        Journal.note("Réseau", "www.ecb.europa.eu : taux de change")
        URLSession.shared.dataTask(with: url) { data, _, _ in      // vérifié : Web.blocked et journal au-dessus
            var found: [String: Double] = [:]
            let text = String(decoding: data ?? Data(), as: UTF8.self)
            for m in text.matches(of: /currency=['"]([A-Z]{3})['"] rate=['"]([0-9.]+)['"]/) { found[String(m.1)] = Double(m.2) }
            DispatchQueue.main.async {
                self.loading = false
                guard !found.isEmpty else { return }
                self.perEuro = found
                self.last = Date().timeIntervalSince1970
                UserDefaults.standard.set(found, forKey: "taux")
                UserDefaults.standard.set(self.last, forKey: "tauxLe")
                done()
            }
        }.resume()
    }
}

// MARK: - Texte d'une zone de l'écran

enum ScreenText {
    static func copy() { grab(Reader.read) }
    /// Zone choisie à la souris. Rien si on annule.
    static func grab(_ then: @escaping (CGImage) -> Void) {
        let file = FileManager.default.temporaryDirectory.appending(path: "bulle-\(UUID().uuidString).png")
        Shell.run("/usr/sbin/screencapture", ["-i", "-x", file.path], timeout: 120) { _ in
            guard let image = NSImage(contentsOf: file)?.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return }      // sélection annulée
            try? FileManager.default.removeItem(at: file)
            then(image)
        }
    }
    static func read(_ image: CGImage) {
        recognize(image) { text in
            guard !text.isEmpty else { Toast.show("text.viewfinder", "Aucun texte trouvé"); return }
            Clipboard.shared.copy(text)
            Toast.show("text.viewfinder", "Texte copié (\(text.count) caractères)", seconds: 3)
        }
    }
    static func recognize(_ image: CGImage, _ then: @escaping (String) -> Void) {
        // La toute première lecture peut prendre une demi-minute : macOS prépare ses modèles.
        let wait = DispatchWorkItem { Toast.show("text.viewfinder", "Lecture du texte…", seconds: 60) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6, execute: wait)
        DispatchQueue.global(qos: .userInitiated).async {
            let r = VNRecognizeTextRequest()
            r.recognitionLevel = .accurate
            r.recognitionLanguages = ["fr-FR", "en-US"]
            r.usesLanguageCorrection = true
            try? VNImageRequestHandler(cgImage: image).perform([r])
            let text = (r.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n")
            DispatchQueue.main.async { wait.cancel(); then(text) }
        }
    }
}

// MARK: - Concentration

/// macOS ne donne aucune fonction publique pour ce mode : Bulle lance un raccourci de l'app Raccourcis.
enum Focus {
    static func toggle() {
        let name = Prefs.shared.focusShortcut
        guard !name.isEmpty else {
            Toast.show("moon.fill", "Choisis un raccourci « Concentration » dans les réglages de Bulle", seconds: 7)
            return
        }
        Shell.run("/usr/bin/shortcuts", ["run", name], timeout: 30) { if $0 == nil { Toast.show("moon", "Le raccourci « \(name) » a échoué") } }
    }
}

// MARK: - Note rapide

final class Note: ObservableObject {
    static let shared = Note()
    private static let file = Store.folder.appending(path: "note.txt")
    private var save: DispatchWorkItem?
    @Published var text = (try? String(contentsOf: file, encoding: .utf8)) ?? "" {
        didSet {
            save?.cancel()
            let t = text, work = DispatchWorkItem { try? t.write(to: Self.file, atomically: true, encoding: .utf8) }
            save = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6, execute: work)
        }
    }
    func flush() { save?.perform() }
}

// MARK: - Commandes de la recherche

struct Command {
    let name: String
    let symbol: String
    let words: String
    let action: () -> Void
    func run() { if opt("lab.dev") { Journal.note("Commande", name) }; action() }

    static var settings: () -> Void = {}
    /// Commandes ajoutées par chaque thème.
    static let more: [() -> [Command]] = [
        { widgetCommands }, { studyCommands }, { dockCommands }, { lookCommands }, { fileCommands }, { placeCommands }, { switchCommands }, { menuCommands }, { searchCommands }, { calcCommands },
        { clipCommands }, { systemCommands }, { powerCommands }, { netCommands }, { accessoryCommands }, { soundCommands }, { screenCommands }, { classCommands }, { planCommands }, { safetyCommands },
        { captureCommands }, { autoCommands }, { messageCommands }, { accessCommands }, { workspaceCommands }, { shareCommands }, { findCommands }, { clipAutoCommands }, { filingCommands },
        { qualityCommands }, { hungryCommands }, { vaultCommands }, { taskCommands }, { ruleCommands }, { devCommands }, { assistantCommands }, { labCommands }
    ]
    static var all: [Command] {
        var list: [Command] = [
            Command(name: "Mettre en veille", symbol: "moon.fill", words: "veille dormir sleep") { Run.process("/usr/bin/pmset", ["sleepnow"]) },
            Command(name: "Verrouiller l'écran", symbol: "lock.fill", words: "verrouiller lock") { Private.lockScreen() },
            Command(name: "Redémarrer…", symbol: "arrow.clockwise", words: "redemarrer reboot restart") { Session.restart() },
            Command(name: "Éteindre…", symbol: "power", words: "eteindre arreter shutdown") { Session.shutDown() },
            Command(name: "Vider la corbeille…", symbol: "trash", words: "vider corbeille trash") { Trash.shared.empty() },
            Command(name: "Afficher le bureau", symbol: "menubar.dock.rectangle", words: "bureau desktop") { Private.showDesktop() },
            Command(name: "Copier le texte d'une zone de l'écran", symbol: "text.viewfinder", words: "texte ocr capture") { ScreenText.copy() },
            Command(name: "Couper ou activer le micro", symbol: "mic.slash.fill", words: "micro mute") { Sound.shared.toggleMic() },
            Command(name: "Activer ou couper le Wi-Fi", symbol: "wifi", words: "wifi wi-fi") { Status.shared.toggleWifi() },
            Command(name: "Réglages de Bulle", symbol: "gearshape.fill", words: "reglages bulle preferences options theme") { Command.settings() },
            Command(name: "Choisir un réseau Wi-Fi", symbol: "wifi", words: "wifi wi-fi reseau internet") { ControlModel.open(.wifi) },
            Command(name: "Connecter un appareil Bluetooth", symbol: "headphones", words: "bluetooth casque airpods") { ControlModel.open(.bluetooth) },
            Command(name: "Choisir la sortie du son", symbol: "hifispeaker.fill", words: "son audio sortie enceinte volume") { ControlModel.open(.sound) },
            Command(name: "Note rapide", symbol: "note.text", words: "note memo") { ControlModel.open(.note) },
            Command(name: "Ajouter une image ou un GIF au bureau…", symbol: "photo.badge.plus", words: "widget image gif photo ajouter") { Widgets.shared.choose() },
            Command(name: "Coller une image sur le bureau", symbol: "photo.on.rectangle", words: "widget image coller") { Widgets.shared.paste() },
            Command(name: "Afficher ou masquer les widgets", symbol: "photo.stack", words: "widget image gif masquer") { Prefs.shared.showWidgets.toggle() },
            Command(name: "Démarrer un Pomodoro", symbol: "timer", words: "pomodoro travail") { Countdown.shared.startPomodoro() },
            Command(name: "Concentration", symbol: "moon.circle.fill", words: "concentration focus ne pas deranger") { Focus.toggle() },
            Command(name: "Enregistrer la disposition des fenêtres…", symbol: "macwindow.on.rectangle", words: "disposition enregistrer fenetres") { Layouts.shared.capture() },
        ]
        list += more.flatMap { $0() }
        list += Layouts.shared.list.map { l in Command(name: "Disposition « \(l.name) »", symbol: "macwindow.on.rectangle", words: "disposition \(l.name)") { Layouts.shared.apply(l) } }
        list += Profiles.shared.list.map { p in Command(name: "Profil « \(p.name) »", symbol: "rectangle.stack", words: "profil \(p.name)") { Profiles.shared.select(p.id) } }
        return list
    }

    private static var cache: (at: Double, list: [(command: Command, words: String, name: String)]) = (0, [])
    /// Index gardé quelques secondes : la liste entière n'est pas refaite à chaque lettre tapée.
    static var index: [(command: Command, words: String, name: String)] {
        let t = CACurrentMediaTime()
        if cache.list.isEmpty || t - cache.at > 5 { cache = (t, all.map { c in (c, LauncherModel.fold(c.name + " " + (Lang.french ? "" : tr(c.name) + " ") + c.words), LauncherModel.fold(c.name)) }) }
        return cache.list
    }
    static func forget() { cache = (0, []) }
    static func matching(_ q: String) -> [Command] {
        guard q.count >= 3 else { return [] }
        let middle = " " + q
        return index.filter { $0.words.hasPrefix(q) || $0.words.contains(middle) }.map(\.command)
    }
}

enum Session {
    // Ces deux codes affichent la confirmation habituelle de macOS.
    static func restart() { Run.script("tell application \"loginwindow\" to «event aevtrrst»") }
    static func shutDown() { Run.script("tell application \"loginwindow\" to «event aevtrsdn»") }
}

// MARK: - Autorisations bloquées et diagnostic

enum Doctor {
    /// Accordée un jour puis refusée sans action de l'utilisateur : l'entrée de macOS vise sans doute une ancienne signature.
    static func note(_ service: String, _ ok: Bool) {
        guard ok else { return }
        var seen = UserDefaults.standard.stringArray(forKey: "autorisationsVues") ?? []
        if !seen.contains(service) { seen.append(service); UserDefaults.standard.set(seen, forKey: "autorisationsVues") }
    }
    static func blocked(_ service: String, _ ok: Bool) -> Bool { !ok && UserDefaults.standard.stringArray(forKey: "autorisationsVues")?.contains(service) == true }

    /// Efface seulement l'entrée de Bulle, pour que macOS repose la question.
    static func repair(_ service: String, then ask: @escaping () -> Void) {
        let a = NSAlert()
        a.messageText = "Réparer cette autorisation ?"
        a.informativeText = "Bulle efface sa propre entrée dans macOS, puis refait la demande. Les autres apps ne sont pas touchées. Tu devras accepter de nouveau."
        a.addButton(withTitle: "Réparer")
        a.addButton(withTitle: "Annuler")
        guard a.runModal() == .alertFirstButtonReturn, let id = Bundle.main.bundleIdentifier else { return }
        Shell.run("/usr/bin/tccutil", ["reset", service, id]) { ok in if ok == nil { Toast.show("xmark.octagon", "La réparation a échoué") } else { ask() } }
    }

    /// Ni nom de réseau, ni nom de fichier, ni contenu.
    static func report() -> String {
        Usage.shared.refresh()
        let p = Prefs.shared, perms = Permissions.shared
        perms.refresh()
        let crashes = ((try? FileManager.default.contentsOfDirectory(atPath: NSHomeDirectory() + "/Library/Logs/DiagnosticReports")) ?? []).filter { $0.hasPrefix("Bulle") }.count
        return """
        Bulle \(Lab.version) · macOS \(ProcessInfo.processInfo.operatingSystemVersionString)
        Écrans : \(NSScreen.screens.map { "\(Int($0.frame.width))×\(Int($0.frame.height)) à \($0.maximumFramesPerSecond) Hz" }.joined(separator: ", "))
        Mémoire : \(Int(Usage.shared.memory)) Mo · mode léger : \(Pulse.shared.eco ? "oui" : "non") · plantages enregistrés : \(crashes) · ouverture : \(Fmt.n(Boot.length * 1000, 3)) ms
        Dock : \(p.edge.name.lowercased()), \(DockModel.shared.cells) cases, icônes \(Int(p.iconSize)) pt, loupe \(Int(p.magnify * 100)) %, thème \(p.theme.name.lowercased())
        Autorisations : \(perms.rows.map { "\($0.name) \($0.ok ? "oui" : Doctor.blocked($0.service, $0.ok) ? "BLOQUÉE" : "non")" }.joined(separator: ", "))
        """
    }
}
