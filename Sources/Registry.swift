import AppKit
import SwiftUI

/// Traduction : le texte français sert de clé.
func tr(_ s: String) -> String { Lang.table[s] ?? Bundle.main.localizedString(forKey: s, value: s, table: nil) }
/// Phrase traduite avec des trous : trWith("Page {1} sur {2}", 3, 12). Remplie en un seul passage : un nom de fichier qui contient « {2} » reste tel quel.
func trWith(_ s: String, _ v: Any...) -> String {
    var out = "", rest = tr(s)[...]
    while let m = rest.firstMatch(of: /\{(\d{1,2})\}/) {
        out += rest[..<m.range.lowerBound]
        out += Int(m.1).flatMap { v[safe: $0 - 1] }.map { "\($0)" } ?? String(m.0)
        rest = rest[m.range.upperBound...]
    }
    return out + rest
}
/// Phrase traduite au format de macOS : « %ld lignes », « %@ ».
func trFormat(_ model: String, _ values: CVarArg...) -> String { String(format: tr(model), arguments: values) }
enum Lang {
    /// Traductions personnelles : ~/Library/Application Support/Bulle/traductions.json, { "texte français": "autre texte" }.
    static let file = Store.folder.appending(path: "traductions.json")
    static var table: [String: String] = (try? JSONDecoder().decode([String: String].self, from: Data(contentsOf: file))) ?? [:]
    static let french = Bundle.main.preferredLocalizations.first.map { $0 == "fr" } ?? true
    static func edit() {
        if !FileManager.default.fileExists(atPath: file.path) {
            let e = JSONEncoder(); e.outputFormatting = [.prettyPrinted, .sortedKeys]
            try? e.encode(Dictionary(Command.all.map { ($0.name, $0.name) }, uniquingKeysWith: { a, _ in a })).write(to: file)
        }
        NSWorkspace.shared.open([file], withApplicationAt: URL(fileURLWithPath: "/System/Applications/TextEdit.app"), configuration: NSWorkspace.OpenConfiguration())
    }
}

/// Points d'accroche des thèmes : chacun ajoute ce qu'il doit faire chaque minute ou quand une app passe devant.
enum Hooks {
    static var everyMinute = Beats { if opt("shelf.night"), Calendar.current.dateComponents([.hour, .minute], from: Date()) == DateComponents(hour: 23, minute: 0) { IslandModel.shared.clear() } }
    static var onLaunch: [(NSRunningApplication) -> Void] = []
    static var onProfile: [(String) -> Void] = []
    static var onQuit: [() -> Void] = []
    static var onActivate: [(NSRunningApplication) -> Void] = []
    static func minute() { everyMinute.fire() }
    static func activated(_ a: NSRunningApplication) { onActivate.forEach { $0(a) } }
}

/// Secousse pendant un glisser : trois changements de sens rapides.
final class Shake {
    static let shared = Shake()
    private var last: CGPoint?, dir = 0.0, turns: [Date] = [], on = false
    func reset() { last = nil; dir = 0; turns = []; on = false }
    func feel(_ p: CGPoint, _ now: Date = Date()) -> Bool {
        defer { last = p }
        guard !on, let l = last, abs(p.x - l.x) > 4 else { return on }
        let d: Double = p.x > l.x ? 1 : -1
        if dir != 0, d != dir { turns = turns.filter { now.timeIntervalSince($0) < 0.8 } + [now] }
        dir = d
        if turns.count >= 3 { on = true }
        return on
    }
}

func cmd(_ name: String, _ symbol: String, _ words: String = "", _ run: @escaping () -> Void) -> Command { Command(name: name, symbol: symbol, words: words, action: run) }

/// Une action écrite en texte : la même forme sert aux widgets, aux règles, aux raccourcis, aux tuiles et aux liens bulle://.
enum Deed {
    static let help = "Une app, un site (https://…), un fichier (/…), ou une commande de Bulle. Aussi : raccourci:Nom, reglage:Nom, profil:Nom, disposition:Nom, attendre:5, message:Texte, script:commande."

    static func find(_ s: String) -> Command? {
        let q = LauncherModel.fold(s), all = Command.index
        return (all.first { $0.name == q } ?? all.first { $0.name.trimmingCharacters(in: CharacterSet(charactersIn: "…. ")) == q })?.command
    }

    /// Préfixes ajoutés par les thèmes : « touche:⌘S », « menu:Fichier > Enregistrer »…
    static var more: [String: (say: (String) -> String, run: (String) -> Void)] = [
        "touche": ({ "taper \($0)" }, { Keystroke.send($0) }),
        "zone": ({ "placer la fenêtre : \($0)" }, { if let z = Zones.find($0) { Placer.put(z) } }),
        "menu": ({ "choisir la commande de menu « \($0) »" }, { MenuTree.press($0) }),
        "suite": ({ "rejouer la suite « \($0) »" }, { MenuUse.play($0) }),
    ]
    /// Ce qu'un lien venu du web ne peut jamais demander.
    static let guarded: Set<String> = ["script", "touche", "menu", "suite", "raccourci"]

    /// Une suite : « action ; attendre:3 ; action ».
    static func run(_ s: String, trusted: Bool = true) { chain(s.components(separatedBy: " ; ").flatMap { $0.split(separator: "\n") }.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }, trusted) }

    private static func chain(_ list: [String], _ trusted: Bool) {
        guard let first = list.first else { return }
        let rest = Array(list.dropFirst())
        if let s = first.wholeMatch(of: /attendre:\s*([\d.,]+)\s*s?/).flatMap({ Double(fr: String($0.1)) }) { DispatchQueue.main.asyncAfter(deadline: .now() + min(s, 86_400)) { chain(rest, trusted) }; return }
        one(first, trusted)
        if !rest.isEmpty { DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { chain(rest, trusted) } }
    }

    /// Ce que l'action ferait, sans rien faire.
    static func describe(_ s: String) -> String {
        let p = s.split(separator: ":", maxSplits: 1).map(String.init)
        guard !p.isEmpty else { return "INCONNU : « \(s) »" }
        switch p[0].lowercased() {
        case "http", "https", "mailto": return "ouvrir \(s)"
        case "raccourci" where p.count > 1: return "lancer le raccourci « \(p[1]) »"
        case "script" where p.count > 1: return "lancer la commande « \(p[1]) »"
        case "message" where p.count > 1: return "afficher « \(p[1]) »"
        case "attendre" where p.count > 1: return "attendre \(p[1]) s"
        case "profil" where p.count > 1: return "passer au profil « \(p[1]) »"
        case "disposition" where p.count > 1: return "appliquer la disposition « \(p[1]) »"
        case "reglage" where p.count > 1: return "ouvrir le réglage « \(p[1]) »"
        default: if p.count > 1, let m = more[p[0].lowercased()] { return m.say(p[1].trimmingCharacters(in: .whitespaces)) }
        }
        if s.hasPrefix("/") || s.hasPrefix("~") { return "ouvrir \(s)" }
        if let c = find(s) { return "commande « \(c.name) »" }
        return app(s) == nil ? "INCONNU : « \(s) »" : "ouvrir l'app \(s)"
    }
    static func known(_ s: String) -> Bool { !describe(s).hasPrefix("INCONNU") }

    static func app(_ name: String) -> String? {
        if let e = LauncherModel.shared.named(name.hasSuffix(".app") ? String(name.dropLast(4)) : name) { return e.id }
        return NSWorkspace.shared.urlForApplication(withBundleIdentifier: name)?.path
    }

    private static func one(_ s: String, _ trusted: Bool) {
        // Un lien bulle:// peut venir de n'importe quelle page web : jamais de script, et toujours une question.
        if !trusted {
            guard !guarded.contains(s.split(separator: ":").first.map { $0.trimmingCharacters(in: .whitespaces).lowercased() } ?? ""), known(s),
                AskMore.confirm("Un lien demande une action à Bulle", "Il veut : \(describe(s)).", ok: "Autoriser")
            else { return }
        }
        let p = s.split(separator: ":", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }, arg = p.count > 1 ? p[1] : ""
        guard !p.isEmpty else { return }
        switch p[0].lowercased() {
        case "http", "https", "mailto", "facetime", "tel": if let u = URL(string: s) { NSWorkspace.shared.open(u) }
        case "raccourci": Shell.run("/usr/bin/shortcuts", ["run", arg], timeout: 600) { if $0 == nil { Toast.show("xmark.octagon", "Le raccourci « \(arg) » a échoué") } }
        case "script": Shell.run("/bin/zsh", ["-lc", arg], timeout: 600) { d in
            let t = String(decoding: d ?? Data(), as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            if d == nil { Toast.show("xmark.octagon", "La commande a échoué"); Journal.note("Script", arg) } else if !t.isEmpty { Toast.show("terminal", String(t.prefix(140))) }
        }
        case "message": Toast.show("bubble.left.fill", arg)
        case "profil": if let x = Profiles.shared.list.first(where: { LauncherModel.fold($0.name) == LauncherModel.fold(arg) }) { Profiles.shared.select(x.id) }
        case "disposition": if let l = Layouts.shared.list.first(where: { LauncherModel.fold($0.name) == LauncherModel.fold(arg) }) { Layouts.shared.apply(l) }
        case "reglage": Run.settings(MacPanes.find(arg)?.id ?? arg)
        default:
            if p.count > 1, let m = more[p[0].lowercased()] { m.run(arg); return }
            if s.hasPrefix("/") || s.hasPrefix("~") { NSWorkspace.shared.open(URL(fileURLWithPath: (s as NSString).expandingTildeInPath)) }
            else if let c = find(s) { c.run() } else if let a = app(s) { DockModel.shared.open(a) }
            else { Toast.show("questionmark.circle", "Action inconnue : \(s)") }
        }
    }
}

/// Pages des réglages de macOS, cherchables et épinglables.
enum MacPanes {
    static let list: [(name: String, id: String, words: String)] = [
        ("Wi-Fi", "com.apple.wifi-settings-extension", "wifi reseau internet network"), ("Bluetooth", "com.apple.BluetoothSettings", "casque souris headphones"), ("Réseau", "com.apple.Network-Settings.extension", "ethernet dns proxy vpn network"),
        ("Batterie", "com.apple.Battery-Settings.extension", "energie charge limite battery power"), ("Général", "com.apple.systempreferences.GeneralSettings", "general"),
        ("Mise à jour de logiciels", "com.apple.Software-Update-Settings.extension", "macos version software update"),
        ("Stockage", "com.apple.settings.Storage", "disque espace storage"), ("Partage", "com.apple.Sharing-Settings.extension", "fichiers ecran connexion sharing"), ("Time Machine", "com.apple.Time-Machine-Settings.extension", "sauvegarde backup"),
        ("Ouverture", "com.apple.LoginItems-Settings.extension", "demarrage login items startup"), ("Langue et région", "com.apple.Localization-Settings.extension", "format date language region"), ("Date et heure", "com.apple.Date-Time-Settings.extension", "fuseau date time heure"),
        ("Accessibilité", "com.apple.Accessibility-Settings.extension", "voiceover zoom contraste accessibility"), ("Apparence", "com.apple.Appearance-Settings.extension", "sombre clair accent appearance dark mode"),
        ("Centre de contrôle", "com.apple.ControlCenter-Settings.extension", "barre menus control center"),
        ("Bureau et Dock", "com.apple.Desktop-Settings.extension", "stage manager coins desktop"), ("Moniteurs", "com.apple.Displays-Settings.extension", "ecran resolution night shift true tone display monitor screen"),
        ("Fond d'écran", "com.apple.Wallpaper-Settings.extension", "image wallpaper background"),
        ("Notifications", "com.apple.Notifications-Settings.extension", "alertes"), ("Souris", "com.apple.Mouse-Settings.extension", "mouse"), ("Son", "com.apple.Sound-Settings.extension", "audio sortie entree sound output input volume"), ("Concentration", "com.apple.Focus-Settings.extension", "ne pas deranger focus do not disturb"),
        ("Temps d'écran", "com.apple.Screen-Time-Settings.extension", "screen time"), ("Écran verrouillé", "com.apple.Lock-Screen-Settings.extension", "veille lock screen"),
        ("Confidentialité et sécurité", "com.apple.settings.PrivacySecurity.extension", "autorisations camera micro privacy security"),
        ("Touch ID et mot de passe", "com.apple.Touch-ID-Settings.extension", "empreinte password fingerprint"), ("Clavier", "com.apple.Keyboard-Settings.extension", "raccourcis saisie keyboard shortcuts"),
        ("Trackpad", "com.apple.Trackpad-Settings.extension", "gestes"),
        ("Imprimantes et scanners", "com.apple.Print-Scan-Settings.extension", "impression printer scanner"), ("AirDrop et Handoff", "com.apple.AirDrop-Handoff-Settings.extension", "partage iphone")]
    static func find(_ s: String) -> (name: String, id: String, words: String)? { let q = LauncherModel.fold(s); return list.first { LauncherModel.fold($0.name) == q } }
    static func matching(_ q: String) -> [(name: String, id: String, words: String)] { list.filter { let w = LauncherModel.fold($0.name + " " + $0.words); return w.hasPrefix(q) || w.contains(" " + q) } }
}

// MARK: - Lignes de réglages

struct OptRows: View {
    @ObservedObject private var o = Opts.shared
    var group: OptGroup
    var filter = ""
    /// Les lignes visibles d'abord (17 remplissent la fenêtre), le reste à l'image suivante : la page s'affiche plus vite.
    static var first = 17
    @StateObject private var whole = Box(false)
    var body: some View {
        let l = group.list.filter { filter.isEmpty || OptRows.hit($0, filter) }
        Section(tr(group.name)) { ForEach(whole.v ? l : Array(l.prefix(Self.first))) { OptRow(o: $0) } }
            .onAppear { if !whole.v { DispatchQueue.main.asyncAfter(deadline: .now() + 0.03) { whole.v = true } } }
    }
    static func hit(_ o: Opt, _ q: String) -> Bool { LauncherModel.fold(tr(o.name) + " " + tr(o.help) + " " + o.name).contains(LauncherModel.fold(q)) }
}

struct OptRow: View {
    @ObservedObject private var store = Opts.shared
    var o: Opt
    var body: some View {
        control.help(tr(o.help.isEmpty ? o.name : o.help))
            .contextMenu { Button(tr("Valeur d'origine")) { store.reset(o.id) }.disabled(store.isStandard(o.id)) }
    }
    private func bind<T>(_ get: @escaping () -> T) -> Binding<T> { Binding(get: get, set: { store.set(o.id, $0) }) }
    @ViewBuilder private var label: some View {
        Text(tr(o.name))
        if !o.help.isEmpty { Text(tr(o.help)).font(.caption).foregroundStyle(.secondary) }
    }
    @ViewBuilder private var control: some View {
        switch o.kind {
        case .toggle: Toggle(isOn: bind { opt(o.id) }) { label }
        case .number(let r, let step, let unit):
            LabeledContent {
                HStack {
                    Slider(value: Binding(get: { min(max(optN(o.id), r.lowerBound), r.upperBound) }, set: { store.set(o.id, ($0 / step).rounded() * step) }), in: r).labelsHidden().frame(minWidth: 120).accessibilityLabel(tr(o.name))
                    Text("\(Fmt.n(optN(o.id), 5)) \(tr(unit))").monospacedDigit().foregroundStyle(.secondary).frame(width: 76, alignment: .trailing)
                }
            } label: { label }
        case .choice(let l): Picker(selection: bind { optI(o.id) }) { ForEach(l.indices, id: \.self) { Text(tr(l[$0])).tag($0) } } label: { label }
        case .text(let prompt):
            LabeledContent {
                HStack {
                    if KeyClash.asksKey(o) { KeyAlertAlone(id: "reglage:" + o.id) }
                    TextField("", text: bind { optS(o.id) }, prompt: Text(tr(prompt))).labelsHidden().multilineTextAlignment(.trailing)
                }
            } label: { label }
        case .lines:
            VStack(alignment: .leading, spacing: 4) {
                label
                TextEditor(text: bind { optS(o.id) }).font(.bulle(size: 12, design: .monospaced)).frame(height: 74).scrollContentBackground(.hidden).padding(4).background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 6))
            }
        case .color: ColorPicker(selection: Binding(get: { optC(o.id) }, set: { store.set(o.id, Opts.hex(RGB($0))) }), supportsOpacity: false) { label }
        }
    }
}
