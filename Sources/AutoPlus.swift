import AppKit
import Carbon.HIToolbox
import Combine
import SwiftUI

let autoOptions = OptGroup(name: "Automatisation", symbol: "bolt", list: [
    tog("auto.paused", "Suspendre toutes les règles"),
    tog("auto.told", "Afficher un message quand une règle se déclenche"),
    tog("auto.habits", "Proposer des règles selon mes habitudes", "Bulle compte les apps ouvertes à chaque heure, sur ce Mac seulement.", then: { Routine.reset() }),
    field("auto.leader", "Raccourci en deux temps", "Une combinaison, puis une lettre.", "", "⌃⌥L", then: { Leader.changed() }),
    rows("auto.leaderKeys", "Lettres du raccourci en deux temps", "Lettre = action.", "N = Nouvelle note…\nC = Capturer une zone\nS = Semaine"),
    tog("auto.caps", "Verr. Maj ouvre le raccourci en deux temps", "La touche ne verrouille plus les majuscules tant que Bulle tourne. Tout revient à la fermeture de Bulle.", then: { Leader.register() }),
    field("auto.radial", "Raccourci du menu circulaire", "", "", "⌃⌥R", then: { Leader.changed() }),
        rows(
            "auto.radialKeys", "Actions du menu circulaire", "Huit au plus, une par ligne. Nom = action, ou l'action seule.",
            "Centre = zone:centre\nCapture = Capturer une zone\nNotes = Notes\nTexte = Copier le texte d'une zone de l'écran\nSemaine = Semaine"),
    rows("auto.morning", "Routine du matin", "Une action par ligne.", "Semaine\nMes études"), rows("auto.evening", "Routine du soir", "Une action par ligne.", "Bilan de ma semaine de travail"),
    tog("auto.links", "Accepter les liens bulle://", "Bulle demande toujours avant d'agir, sauf pour sa propre commande du terminal.", true),
])

struct Rule: Codable, Equatable, Identifiable { var id = UUID(); var name = "", on = true, event = "heure", value = "", when = "", deed = "", fired = 0 }

/// Conditions : « wifi:Maison et (heure:8h-18h ou batterie<30) et non jour:dimanche ».
struct Cond {
    /// Nil si la phrase est mal écrite ; une phrase vide est toujours vraie.
    static func eval(_ s: String, _ f: (String) -> Bool?) -> Bool? {
        let t = s.replacingOccurrences(of: "(", with: " ( ").replacingOccurrences(of: ")", with: " ) ").split(separator: " ").map(String.init); if t.isEmpty { return true }
        var i = 0; func low(_ k: Int) -> String { k < t.count ? LauncherModel.fold(t[k]) : "" }
        func or() -> Bool? { guard var a = and() else { return nil }; while low(i) == "ou" { i += 1; guard let b = and() else { return nil }; a = a || b }; return a }
        func and() -> Bool? { guard var a = one() else { return nil }; while low(i) == "et" { i += 1; guard let b = one() else { return nil }; a = a && b }; return a }
        func one() -> Bool? {
            if low(i) == "non" || low(i) == "pas" { i += 1; return one().map { !$0 } }
            if low(i) == "(" { i += 1; let r = or(); guard low(i) == ")" else { return nil }; i += 1; return r }
            var w: [String] = []; while i < t.count, !["et", "ou", "(", ")"].contains(low(i)) { w.append(t[i]); i += 1 }
            return w.isEmpty ? nil : f(w.joined(separator: " "))
        }
        let r = or(); return i == t.count ? r : nil
    }
    static let help =
        "wifi:Nom, app:Nom (devant), ouverte:Nom, jour:lundi,mardi, heure:8h-18h, batterie<30, secteur, profil:Nom, ecran:Nom, bureau:2, appareil:Nom, evenement:mot, reunion. À combiner avec « et », « ou », « non » et des parenthèses."
    /// L'état réel du Mac.
    static func now(_ s: String) -> Bool? {
        let q = LauncherModel.fold(s)
        if let m = q.wholeMatch(of: /batterie\s*([<>])\s*(\d+)\s*%?/), let n = Int(m.2) { guard let p = Power.shared.percent else { return false }; return m.1 == "<" ? p < n : p > n }
        if q == "secteur" { return Power.shared.plugged }; if q == "reunion" { return Meeting.now }
        guard let i = q.firstIndex(of: ":") else { return nil }; let k = q[..<i].trimmingCharacters(in: .whitespaces), v = q[q.index(after: i)...].trimmingCharacters(in: .whitespaces); guard !v.isEmpty else { return nil }
        func like(_ x: String?) -> Bool { x.map { LauncherModel.fold($0).contains(v) } ?? false }
        switch k {
        case "wifi": return like(Net.shared.ssid)
        case "app": return like(NSWorkspace.shared.frontmostApplication?.localizedName)
        case "ouverte": return NSWorkspace.shared.runningApplications.contains { $0.activationPolicy == .regular && like($0.localizedName) }
        case "bureau": return Desk.state.map { "\($0.now)" == v }
        case "heure": return Hours.now([v], Date()); case "profil": return like(Profiles.shared.list[Profiles.shared.index(nil)].name); case "ecran": return NSScreen.screens.contains { like($0.localizedName) }
        case "appareil": return Bluetooth.shared.devices.contains { $0.connected && like($0.name) }; case "evenement": return Meeting.list().contains { like($0) }
        case "jour": let d = v.split(whereSeparator: { ", ".contains($0) }).compactMap { Phrase.days[String($0)] }; return d.isEmpty ? nil : d.contains(Calendar.current.component(.weekday, from: Date()))
        default: return nil
        }
    }
    static func check(_ s: String) -> Bool { eval(s, now) ?? false }
    static func valid(_ s: String) -> Bool { eval(s, now) != nil }
}
enum Meeting {
    private static var cache: (minute: Int, list: [String]) = (0, [])
    /// Événements en cours, relus une fois par minute au plus.
    static func list() -> [String] {
        let d = Date(), m = Int(d.timeIntervalSince1970 / 60)
        if cache.minute != m { cache = (m, Agenda.shared.events(d.addingTimeInterval(-1), d).filter { !$0.isAllDay && $0.availability != .free }.map { $0.title ?? "" }) }
        return cache.list
    }
    static var now: Bool { !list().isEmpty }
}

final class Rules: Stored<Rule> {
    static let shared = Rules("regles", like: Rule())
    static let events: [(String, String, String)] = [
        ("heure", "À une heure", "07:30, ou vendredi 17:00"), ("ouvre", "Une app s'ouvre", "Nom de l'app"), ("ferme", "Une app se ferme", "Nom de l'app"),
        ("devant", "Une app passe devant", "Nom de l'app"), ("secteur", "Le chargeur est branché", ""), ("batterie", "Le chargeur est débranché", ""),
        ("wifi", "Le réseau Wi-Fi change", "Nom, ou vide pour tous"), ("reveil", "Le Mac se réveille", ""), ("veille", "Avant la veille", ""),
        ("fichier", "Un fichier arrive dans un dossier", "~/Downloads, ou ~/Downloads/*.pdf"), ("inactif", "Mac inactif depuis", "10 (minutes)"),
        ("appareil", "Un appareil Bluetooth se connecte", "Nom"), ("ecran", "Un écran est branché", "Nom, ou vide"), ("profil", "Un profil est choisi", "Nom")
    ]
    private var plugged: Bool?, ssid: String?, devices: Set<String> = [], screens: Set<String> = [], idle = Set<UUID>(), watches: [String: (DispatchSourceFileSystemObject, Set<String>)] = [:], stamp = ""

    static func same(_ a: String, _ b: String) -> Bool { LauncherModel.fold(a) == LauncherModel.fold(b) }
    /// « 7h30 », « vendredi 17:00 », « lundi,mardi 8:00 »
    static func due(_ v: String, _ day: Int, _ minute: Int) -> Bool {
        let p = v.split(separator: " ").map(String.init); guard let l = p.last, let m = Alarm.minutes(l), m == minute else { return false }
        let d = p.dropLast().flatMap { $0.split(separator: ",") }.compactMap { Phrase.days[LauncherModel.fold(String($0))] }; return p.count == 1 || d.contains(day)
    }
    static func file(_ v: String) -> (String, String) {
        let p = NSString(string: v).expandingTildeInPath
        return (p as NSString).lastPathComponent.contains("*") ? ((p as NSString).deletingLastPathComponent, (p as NSString).lastPathComponent) : (p, "*")
    }

    func fire(_ e: String, _ ok: (String) -> Bool = { _ in true }) { guard !opt("auto.paused"), !Safe.mode else { return }; for r in list where r.on && r.event == e && ok(r.value) { run(r) } }
    private var last: [UUID: Date] = [:]
    func run(_ r: Rule) {
        guard Cond.check(r.when) else { return }
        // Deux règles qui se répondent ne tournent pas en rond.
        guard Date().timeIntervalSince(last[r.id] ?? .distantPast) > 3 else { return }; last[r.id] = Date()
        if let i = list.firstIndex(where: { $0.id == r.id }) { list[i].fired += 1 }
        Journal.note("Règle", "« \(r.name) » : \(r.deed)"); if opt("auto.told") { Toast.show("bolt", r.name, seconds: 3) }; Deed.run(r.deed)
    }
    func test(_ r: Rule) -> String {
        let e = Self.events.first { $0.0 == r.event }
        return [
            "Quand : \(e?.1 ?? "?") \(r.value)",
            Cond.eval(r.when, Cond.now).map { r.when.isEmpty ? "Condition : aucune" : $0 ? "Condition : vraie en ce moment" : "Condition : fausse en ce moment, la règle ne ferait rien" }
                ?? "Condition : mal écrite, la règle ne marchera pas"
        ].joined(separator: "\n") + "\n\nElle ferait :\n"
            + r.deed.components(separatedBy: " ; ").flatMap { $0.split(separator: "\n") }.map { "• " + Deed.describe($0.trimmingCharacters(in: .whitespaces)) }.joined(separator: "\n")
            + "\n\nRien n'a été lancé."
    }
    func start() {
        plugged = Power.shared.plugged; ssid = Net.shared.ssid; screens = Set(NSScreen.screens.map(\.localizedName))
        let c = NSWorkspace.shared.notificationCenter
        Hooks.onLaunch.append { a in
            self.fire("ouvre") { Self.same($0, a.localizedName ?? "") }; Routine.note(a)
        }
        Hooks.onActivate.append { a in
            self.fire("devant") { Self.same($0, a.localizedName ?? "") }; AutoProfile.evaluate()
        }; Hooks.onProfile.append { n in self.fire("profil") { Self.same($0, n) } }
        c.addObserver(forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main) { n in
            if let a = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication { self.fire("ferme") { Self.same($0, a.localizedName ?? "") } }
        }
        c.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { _ in self.fire("reveil") }; c.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { _ in self.fire("veille") }
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { _ in
            let n = Set(NSScreen.screens.map(\.localizedName)); for s in n.subtracting(self.screens) { self.fire("ecran") { $0.isEmpty || LauncherModel.fold(s).contains(LauncherModel.fold($0)) } }
            self.screens = n; AutoProfile.evaluate()
        }
        watch(); subs.append($list.dropFirst().debounce(for: 0.6, scheduler: RunLoop.main).sink { _ in self.watch() })
        subs.append(Power.shared.$plugged.dropFirst().removeDuplicates().sink { p in DispatchQueue.main.async { if let o = self.plugged, o != p { self.fire(p ? "secteur" : "batterie") }; self.plugged = p; AutoProfile.evaluate() } })
        subs.append(
            Bluetooth.shared.$devices.sink { l in
                let n = Set(l.filter(\.connected).map(\.name))
                DispatchQueue.main.async {
                    if !self.devices.isEmpty || self.ready { for d in n.subtracting(self.devices) { self.fire("appareil") { LauncherModel.fold(d).contains(LauncherModel.fold($0)) } } }
                    self.devices = n; self.ready = true; AutoProfile.evaluate()
                }
            })
    }
    private var subs: [Any] = [], ready = false
    func minute() {
        let c = Calendar.current.dateComponents([.hour, .minute, .weekday], from: Date()), m = (c.hour ?? 0) * 60 + (c.minute ?? 0), s = "\(c.weekday ?? 0) \(m)"
        if s != stamp { stamp = s; fire("heure") { Self.due($0, c.weekday ?? 0, m) } }
        if Net.shared.ssid != ssid { ssid = Net.shared.ssid; if let w = ssid { fire("wifi") { $0.isEmpty || Self.same($0, w) } } }
        if list.contains(where: { $0.on && $0.event == "appareil" }) || ProfileExtras.shared.list.contains(where: { $0.when.contains("appareil") }) { Bluetooth.shared.refresh() }
        let i = Saver.idle; for r in list where r.on && r.event == "inactif" { let n = Double(fr: r.value) ?? 10; if i >= n * 60 { if idle.insert(r.id).inserted, !opt("auto.paused") { run(r) } } else { idle.remove(r.id) } }
        ProfileExtras.shared.minute(); Routine.minute()
    }
    private func names(_ p: String) -> Set<String> { Set((try? FileManager.default.contentsOfDirectory(atPath: p)) ?? []) }
    private func watch() {
        let want = Set(list.filter { $0.on && $0.event == "fichier" && !$0.value.isEmpty }.map { Self.file($0.value).0 })
        for (p, w) in watches where !want.contains(p) { w.0.cancel(); watches[p] = nil }
        for p in want where watches[p] == nil { let fd = Darwin.open(p, O_EVTONLY); guard fd >= 0 else { continue }; let s = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: .write, queue: .main)
            s.setEventHandler { [weak self] in
                guard let self, let o = self.watches[p] else { return }
                let n = self.names(p), new = n.subtracting(o.1).filter { !$0.hasPrefix(".") && !["download", "crdownload", "part"].contains(($0 as NSString).pathExtension) }; self.watches[p]?.1 = n
                for f in new {
                    self.fire("fichier") {
                        let v = Self.file($0); return v.0 == p && (v.1 == "*" || fnmatch(v.1, f, FNM_CASEFOLD) == 0)
                    }
                }
            }
            s.setCancelHandler { Darwin.close(fd) }; s.resume(); watches[p] = (s, names(p)) }
    }
}
struct RulesSection: View {
    @ObservedObject private var r = Rules.shared
    var body: some View {
        Section("Règles : quand ceci arrive, faire cela") {
            ForEach($r.list) { $x in VStack(alignment: .leading) {
                    HStack {
                        Toggle("", isOn: $x.on).labelsHidden().accessibilityLabel("Règle active"); TextField("Nom", text: $x.name).labelsHidden()
                        Text(x.fired == 0 ? "" : "\(x.fired) fois").font(.caption).foregroundStyle(.secondary); Button("Essayer") { ToolText.show("Essai de « \(x.name) »", r.test(x)) }
                        Button {
                            let id = x.id; r.list.removeAll { $0.id == id }
                        } label: {
                            Image(systemName: "minus.circle")
                        }.buttonStyle(.plain).accessibilityLabel("Retirer la règle")
                    }
                Picker("Quand", selection: $x.event) { ForEach(Rules.events, id: \.0) { Text(tr($0.1)).tag($0.0) } }
                if let e = Rules.events.first(where: { $0.0 == x.event }), !e.2.isEmpty { TextField("Précision", text: $x.value, prompt: Text(e.2)) }
                    TextField("Seulement si", text: $x.when, prompt: Text("wifi:Maison et non jour:dimanche")).foregroundStyle(Cond.valid(x.when) ? Color.primary : .bad)
                    TextField("Faire", text: $x.deed, prompt: Text("Action ; attendre:3 ; action"))
            } }
            HStack {
                Button("Éditeur à blocs…") { RuleEditor.show() }; Button("Règles prêtes…") { RuleLibrary.show() }
                Button("Ajouter une règle") { r.list.append(Rule(name: "Règle \(r.list.count + 1)")) }
                Button("Ajouter un script…") {
                    if let u = AskMore.files("Quel script ?", many: false).first {
                        r.list.append(Rule(name: u.lastPathComponent, on: false, deed: "script:'\(u.path.replacingOccurrences(of: "'", with: "'\\''"))'"))
                    }
                }
            }
            Text("Conditions possibles : " + Cond.help).font(.caption).foregroundStyle(.secondary); Text(Deed.help).font(.caption).foregroundStyle(.secondary)
        }
        Section("Terminal et Raccourcis") {
            Text(
                "La commande « bulle » lance une action depuis le terminal, ou depuis l'app Raccourcis avec « Exécuter un script shell ». Les liens bulle://do?action=… marchent aussi avec « Ouvrir l'URL »."
            ).font(.caption).foregroundStyle(.secondary)
            HStack { Button("Installer la commande « bulle »") { Remote.install() }; Button("Copier un exemple") { Clipboard.shared.copy("bulle \"Note du jour\""); Toast.show("terminal", "Exemple copié", seconds: 2) } }
        }
    }
}

// MARK: - Profils enrichis

struct ProfileExtra: Codable, Equatable { var id = UUID(); var when = "", color = "", symbol = "", theme = "", layout = "", open = false, key = -1, mods = 0, minutes = 0 }
final class ProfileExtras: Stored<ProfileExtra> {
    static let shared = ProfileExtras("profils-plus", like: ProfileExtra())
    subscript(_ id: UUID) -> ProfileExtra { get { list.first { $0.id == id } ?? ProfileExtra(id: id) } set { if let i = list.firstIndex(where: { $0.id == id }) { list[i] = newValue } else { list.append(newValue) } } }
    private var before: UUID?, now: UUID?, ends: Date?, ids: [UInt32] = []
    func start() {
        now = Profiles.shared.current; register()
        Hooks.onProfile.append { [weak self] _ in self?.changed() }
    }
    private func changed() {
        before = now; now = Profiles.shared.current; let p = Profiles.shared.list[Profiles.shared.index(nil)], x = self[p.id]
        ends = x.minutes > 0 ? Date().addingTimeInterval(Double(x.minutes) * 60) : nil
        if let t = Themes.shared.list.first(where: { $0.name == x.theme }) { Themes.shared.apply(t) }
        if x.open { for a in p.apps where a.hasSuffix(".app") { NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: a), configuration: { let c = NSWorkspace.OpenConfiguration(); c.activates = false; return c }()) } }
        if let l = Layouts.shared.list.first(where: { $0.name == x.layout }) { DispatchQueue.main.asyncAfter(deadline: .now() + (x.open ? 4 : 0.3)) { Layouts.shared.apply(l) } }
        CustomKeys.shared.register()
        if !x.symbol.isEmpty { Toast.show(x.symbol, p.name, seconds: 2) }
    }
    func back() { if let b = before { Profiles.shared.select(b) } else { Toast.show("arrow.uturn.backward", "Aucun profil précédent", seconds: 2) } }
    func minute() { if let e = ends, e < Date() { ends = nil; back() } }
    func limit() {
        guard let t = Ask.text("Garder ce profil combien de minutes ?", "Bulle revient ensuite au profil précédent.", "60"), let n = Double(fr: t), n > 0 else { return }
        ends = Date().addingTimeInterval(n * 60); if before == nil { before = Profiles.shared.list.first { $0.id != now }?.id }; Toast.show("timer", "Profil gardé \(Int(near: n)) minutes", seconds: 3)
    }
    func register() { ids.forEach(HotKeys.unregister); ids = list.filter { $0.key >= 0 }.map { x in HotKeys.register(x.key, x.mods) { Profiles.shared.select(x.id) } } }
    func closeOthers() {
        let p = Profiles.shared.list[Profiles.shared.index(nil)], keep = Set((p.apps + (p.groups ?? []).flatMap(\.apps)).filter { $0.hasPrefix("/") }.map { DockModel.info($0).id })
        let l = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular && $0 != .current && $0.bundleIdentifier != "com.apple.finder" && !keep.contains($0.bundleIdentifier ?? "") }
        guard !l.isEmpty else { Toast.show("checkmark", "Aucune app hors de ce profil", seconds: 3); return }
        if AskMore.confirm(
            "Quitter \(l.count) apps hors du profil « \(p.name) » ?", l.compactMap(\.localizedName).joined(separator: ", ") + "\n\nChaque app te demandera d'enregistrer ce qui ne l'est pas.",
            ok: "Quitter")
        {
            l.forEach { $0.terminate() }
        }
    }
    func share() {
        let p = Profiles.shared.list[Profiles.shared.index(nil)]
        guard let d = try? JSONEncoder().encode(p), let e = try? JSONEncoder().encode(self[p.id]), let u = AskMore.save("\(p.name).bulleprofil") else { return }
        try? PropertyListSerialization.data(fromPropertyList: ["profilBulle": 1, "profil": d, "plus": e], format: .xml, options: 0).write(to: u)
    }
    static func unpack(_ d: Data) -> (Profile, ProfileExtra)? {
        guard let p = try? PropertyListSerialization.propertyList(from: d, format: nil) as? [String: Any], p["profilBulle"] != nil, let a = p["profil"] as? Data, var x = try? JSONDecoder().decode(Profile.self, from: a) else { return nil }
        // Un profil reçu n'apporte ni action écrite, ni ouverture automatique.
        x.apps = x.apps.filter { ($0.hasPrefix("/") && $0.hasSuffix(".app")) || $0.hasPrefix("sep:") || $0.hasPrefix("clock:") || $0.hasPrefix("group:") }; x.folders = x.folders.filter { $0.hasPrefix("/") }; x.id = UUID(); x.rule = nil
        var y = Loose.one(p["plus"] as? Data, like: ProfileExtra()); y.id = x.id; y.open = false; y.when = ""; y.key = -1; return (x, y)
    }
    func open() {
        guard let u = AskMore.files("Choisis un profil de Bulle", many: false).first else { return }
        guard let d = try? Data(contentsOf: u), let (p, x) = Self.unpack(d) else { Toast.show("xmark.octagon", "Ce fichier n'est pas un profil de Bulle"); return }; Profiles.shared.list.append(p)
        self[p.id] = x; Profiles.shared.commit(); Toast.show("rectangle.stack.badge.plus", "Profil « \(p.name) » ajouté", seconds: 3)
    }
}
struct ProfileExtraRows: View {
    let id: UUID
    @ObservedObject private var x = ProfileExtras.shared
    private func b<T>(_ k: WritableKeyPath<ProfileExtra, T>) -> Binding<T> { Binding(get: { x[id][keyPath: k] }, set: { x[id][keyPath: k] = $0 }) }
    var body: some View { DisclosureGroup("Plus de réglages") {
            Picker(
                "Bureau virtuel",
                selection: Binding(
                    get: { Desk.number(x[id].when) },
                    set: {
                        x[id].when = $0 == 0 ? "" : "bureau:\($0)"; AutoProfile.evaluate()
                    })
            ) {
                Text("Tous").tag(0); ForEach(1..<max(Desk.state?.count ?? 1, Desk.number(x[id].when)) + 1, id: \.self) { Text("Bureau \($0)").tag($0) }
            }.help("Ce dock s'affiche seulement sur ce bureau. Ailleurs, le précédent revient.")
        TextField("L'activer quand", text: b(\.when), prompt: Text("ecran:LG ou evenement:cours")).foregroundStyle(Cond.valid(x[id].when) ? Color.primary : .bad)
        LabeledContent("Raccourci") {
            HStack {
                KeyAlertAlone(id: "profil:\(id)")
                KeyRecorder(value: Shortcut(key: x[id].key, mods: x[id].mods)) { s in x[id].key = s.key; x[id].mods = s.mods; x.register() }
            }
        }
            Picker("Symbole", selection: b(\.symbol)) {
                Text("Aucun").tag("")
                ForEach(["house", "briefcase", "graduationcap", "book", "gamecontroller", "moon", "paintbrush", "hammer", "music.note", "leaf"], id: \.self) {
                    Label($0, systemImage: $0).labelStyle(.iconOnly).tag($0)
                }
            }
        ColorPicker("Couleur", selection: Binding(get: { (Opts.rgb(x[id].color) ?? RGB()).color }, set: { x[id].color = Opts.hex(RGB($0)) }), supportsOpacity: false)
            Picker("Thème", selection: b(\.theme)) {
                Text("Ne pas changer").tag(""); ForEach(Themes.shared.list) { Text($0.name).tag($0.name) }
            }
            Picker("Disposition des fenêtres", selection: b(\.layout)) {
                Text("Ne pas changer").tag(""); ForEach(Layouts.shared.list.map(\.name), id: \.self) { Text($0).tag($0) }
            }
        Toggle("Ouvrir ses apps", isOn: b(\.open)); Stepper("Revenir au profil précédent après : \(x[id].minutes == 0 ? "jamais" : Fmt.hm(x[id].minutes))", value: b(\.minutes), in: 0...600, step: 15)
        Text("Conditions : " + Cond.help + " Pour suivre un mode Concentration, crée dans Raccourcis une automatisation qui lance « bulle profil:Nom ».").font(.caption).foregroundStyle(.secondary)
    } }
}

// MARK: - Clavier en deux temps et menu circulaire

enum Leader {
    private static var ids: [UInt32] = [], panel: Veil?, monitor: Any?, capsOn = false
    static func parse(_ s: String) -> Shortcut? {
        var m = 0, r = s.trimmingCharacters(in: .whitespaces); for (c, v) in [("⌃", controlKey), ("⌥", optionKey), ("⇧", shiftKey), ("⌘", cmdKey)] where r.contains(c) { m |= v; r = r.replacingOccurrences(of: c, with: "") }
        guard r.count == 1, m != 0, r.first!.isLetter || r.first!.isNumber else { return nil }; return Shortcut(key: Shortcut.key(r.uppercased()), mods: m)
    }
    /// Le raccourci de la sélection cède ⌃⌥A au raccourci en deux temps, et le reprend. macOS refuse deux fois la même combinaison :
    /// les raccourcis de Bulle sont donc refaits entre le moment où celui-ci est rendu et celui où il est redemandé.
    static func changed() {
        ids.forEach(HotKeys.unregister); ids = []
        Prefs.shared.shortcutsChanged()
        register()
    }
    static func register() {
        #if DEBUG
        if Unseen.on { return }      // un essai ne prend aucune touche au Mac
        #endif
        ids.forEach(HotKeys.unregister); ids = []
        if let k = parse(optS("auto.leader")), k.key >= 0 { ids.append(HotKeys.register(k.key, k.mods, start)) }; if let k = parse(optS("auto.radial")), k.key >= 0 { ids.append(HotKeys.register(k.key, k.mods, Radial.show)) }
        caps(opt("auto.caps")); if capsOn { ids.append(HotKeys.register(kVK_F18, 0, start)) }
    }
    /// Verr. Maj devient F18, seulement tant que Bulle tourne. Les autres échanges de touches de l'utilisateur sont gardés.
    static func caps(_ on: Bool) {
        guard on != capsOn else { return }; capsOn = on; let src = 0x700000039
        let p = Process(), out = Pipe(); p.executableURL = URL(fileURLWithPath: "/usr/bin/hidutil"); p.arguments = ["property", "--get", "UserKeyMapping"]; p.standardOutput = out
        guard (try? p.run()) != nil else { return }; let d = out.fileHandleForReading.readDataToEndOfFile(); p.waitUntilExit()
        let old = ((try? PropertyListSerialization.propertyList(from: d, format: nil)) as? [[String: Any]] ?? []).compactMap { e -> (Int, Int)? in
            func n(_ k: String) -> Int? { (e[k] as? NSNumber)?.intValue ?? (e[k] as? String).flatMap { Int($0) } }
            return n("HIDKeyboardModifierMappingSrc").flatMap { a in n("HIDKeyboardModifierMappingDst").map { (a, $0) } }
        }.filter { $0.0 != src }
        let all = old + (on ? [(src, 0x70000006D)] : []), q = Process(); q.executableURL = p.executableURL
        q.arguments = [
            "property", "--set", "{\"UserKeyMapping\":[" + all.map { "{\"HIDKeyboardModifierMappingSrc\":\($0.0),\"HIDKeyboardModifierMappingDst\":\($0.1)}" }.joined(separator: ",") + "]}"
        ]; q.standardOutput = Pipe(); try? q.run(); q.waitUntilExit()
    }
    static func start() {
        stop(); let l = optPairs("auto.leaderKeys"), s = NSScreen.main?.frame ?? .zero, h = Double(l.count) * 26 + 44
        let v = Veil(
            CGRect(x: s.midX - 170, y: s.midY - h / 2, width: 340, height: h), clicks: true,
            VStack(alignment: .leading, spacing: 6) {
                Text("Tape une lettre").font(.headline)
                ForEach(l, id: \.0) { k, d in
                    HStack {
                        Text(k).font(.body.monospaced().bold()).frame(width: 28); Text(d).lineLimit(1)
                    }
                }
            }.padding(14).frame(maxWidth: .infinity, alignment: .leading).background(.black.opacity(0.78), in: .rect(cornerRadius: 16)).foregroundStyle(.white))
        v.keys = true; v.escape = stop; v.orderFrontRegardless(); v.makeKey(); panel = v
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { e in
            let c = LauncherModel.fold(e.charactersIgnoringModifiers ?? ""); stop(); if let d = l.first(where: { LauncherModel.fold($0.0) == c }) { DispatchQueue.main.async { Deed.run(d.1) } }
            return nil
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 6) { if panel === v { stop() } }
    }
    static func stop() { if let m = monitor { NSEvent.removeMonitor(m) }; monitor = nil; panel?.close(); panel = nil }
}
struct Radial: View {
    private static var panel: Veil?
    static var items: [(String, String)] {
        optL("auto.radialKeys").prefix(8).map { l in
            if let i = l.firstIndex(of: "=") { return (l[..<i].trimmingCharacters(in: .whitespaces), l[l.index(after: i)...].trimmingCharacters(in: .whitespaces)) }; return (l, l)
        }
    }
    static func hide() { panel?.close(); panel = nil }
    static func show() {
        hide(); let p = NSEvent.mouseLocation, v = Veil(CGRect(x: p.x - 150, y: p.y - 150, width: 300, height: 300), clicks: true, Radial()); v.keys = true; v.escape = hide; v.orderFrontRegardless()
        v.makeKey(); panel = v
    }
    /// Part de cercle sous le curseur, la première en haut, dans le sens des aiguilles d'une montre.
    static func sector(_ d: CGSize, _ n: Int) -> Int? {
        guard n > 0, hypot(d.width, d.height) > 34 else { return nil }; let a = atan2(d.width, -d.height), t = 2 * Double.pi
        return Int(((a + t + t / Double(n) / 2).truncatingRemainder(dividingBy: t)) / (t / Double(n))) % n
    }
    @StateObject private var over = Box<Int?>(nil)
    var body: some View { let l = Self.items; ZStack { Circle().fill(.black.opacity(0.7)); Circle().fill(.black.opacity(0.5)).frame(width: 68); Image(systemName: "xmark").foregroundStyle(.white.opacity(0.7))
            ForEach(Array(l.enumerated()), id: \.offset) { i, x in
                let a = 2 * Double.pi * Double(i) / Double(l.count)
                Text(x.0).font(.bulle(size: 12, weight: .semibold)).multilineTextAlignment(.center).lineLimit(2).frame(width: 74).padding(.vertical, 6).background(
                    over.v == i ? Color.accentColor : .clear, in: .rect(cornerRadius: 9)
                ).foregroundStyle(.white).offset(x: sin(a) * 98, y: -cos(a) * 98).accessibilityAddTraits(.isButton)
            }
    }.contentShape(.circle).onContinuousHover { h in if case .active(let p) = h { over.v = Self.sector(CGSize(width: p.x - 150, height: p.y - 150), l.count) } else { over.v = nil } }
        .onTapGesture { p in let i = Self.sector(CGSize(width: p.x - 150, height: p.y - 150), l.count); Self.hide(); if let i { DispatchQueue.main.async { Deed.run(l[i].1) } } } }
}

// MARK: - Terminal et liens

enum Remote {
    private static let file = Store.folder.appending(path: "cle-terminal")
    /// Clé lisible par l'utilisateur seul : elle distingue sa propre commande d'un lien venu du web.
    static func key() -> String {
        if let s = try? String(contentsOf: file, encoding: .utf8), s.count > 20 { return s }
        let s = UUID().uuidString + UUID().uuidString; FileManager.default.createFile(atPath: file.path, contents: Data(s.utf8), attributes: [.posixPermissions: 0o600]); return s
    }
    static func parse(_ u: URL) -> (String, String)? {
        guard u.scheme?.lowercased() == "bulle", let c = URLComponents(url: u, resolvingAgainstBaseURL: false) else { return nil }
        let q = Dictionary((c.queryItems ?? []).map { ($0.name, $0.value ?? "") }, uniquingKeysWith: { a, _ in a })
        let a = q["action"] ?? (u.host(percentEncoded: false) ?? "") + u.path(percentEncoded: false); return a.isEmpty || a == "do" ? nil : (a, q["cle"] ?? "")
    }
    static func open(_ u: URL) { guard opt("auto.links"), let (a, k) = parse(u) else { return }; let mine = !k.isEmpty && (try? String(contentsOf: file, encoding: .utf8)) == k; Journal.note("Lien", a); Deed.run(a, trusted: mine) }
    static let script = """
    #!/bin/zsh
    # Lance une action de Bulle : bulle "Note du jour", bulle profil:Travail, bulle --liste
    dossier="$HOME/Library/Application Support/Bulle"
    if [[ -z "$1" || "$1" == "--aide" ]]; then echo 'Usage : bulle "action" | suivre <pid> | --liste | --fini commande'; exit 0; fi
    if [[ "$1" == "--liste" ]]; then cat "$dossier/commandes.txt"; exit 0; fi
    if [[ "$1" == "--fini" ]]; then shift; debut=$SECONDS; "$@"; code=$?; set -- "message:$1 : $([[ $code == 0 ]] && echo terminé || echo "échec, code $code") en $((SECONDS - debut)) s"; fi
    if [[ "$1" == "suivre" ]]; then
      [[ "$2" == <1-> ]] || { echo 'Usage : bulle suivre <pid>   (le numéro donné par « ps » ou « pgrep »)' >&2; exit 2 }
      kill -0 "$2" 2>/dev/null || { echo "Aucun de tes programmes en cours ne porte le numéro $2" >&2; exit 1 }
      set -- "suivre:$2"
    fi
    action=$(printf '%s' "$1" | /usr/bin/xxd -p | tr -d '\\n' | sed 's/../%&/g')
    /usr/bin/open -g "bulle://do?cle=$(<"$dossier/cle-terminal")&action=$action"
    exit ${code:-0}
    """
    static func install() {
        let dir = URL(fileURLWithPath: NSHomeDirectory() + "/.local/bin"), u = dir.appending(path: "bulle")
        if let old = try? String(contentsOf: u, encoding: .utf8), !old.contains("action de Bulle") { Toast.show("xmark.octagon", "Une autre commande « bulle » existe déjà : rien n'est changé"); return }
        _ = key(); try? Data(Command.all.map(\.name).joined(separator: "\n").utf8).write(to: Store.folder.appending(path: "commandes.txt"))
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true); try Data(script.utf8).write(to: u, options: .atomic)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: u.path)
            ToolText.show(
                "Commande « bulle »",
                "Installée dans ~/.local/bin/bulle.\n\nbulle \"Note du jour\"\nbulle profil:Travail\nbulle --fini make        prévient à la fin d'une longue commande, avec son code de sortie\nbulle suivre 1234        prévient à la fin d'un programme déjà lancé\nbulle --liste\n\nSi le terminal ne la trouve pas, ajoute ce dossier à ton PATH :\nexport PATH=\"$HOME/.local/bin:$PATH\"",
                mono: true)
        } catch { Toast.show("xmark.octagon", "Installation impossible") }
    }
}

/// Apps ouvertes à la même heure plusieurs jours de suite.
enum Routine {
    static func reset() { if !opt("auto.habits") { UserDefaults.standard.removeObject(forKey: "habitudes") } }
    static func note(_ a: NSRunningApplication) {
        guard opt("auto.habits"), a.activationPolicy == .regular, let n = a.localizedName else { return }
        var d = UserDefaults.standard.dictionary(forKey: "habitudes") as? [String: [String]] ?? [:]; let k = "\(Calendar.current.component(.hour, from: Date()))|\(n)", day = Energy.stamp.string(from: Date())
        if d[k]?.contains(day) != true { d[k, default: []].append(day); d[k] = d[k]?.suffix(20).map { $0 }; UserDefaults.standard.set(d, forKey: "habitudes") }
    }
    static func find(_ d: [String: [String]], today: Date) -> [(Int, String)] {
        let from = Energy.stamp.string(from: today.addingTimeInterval(-10 * 86400))
        return d.compactMap { k, v in
            let p = k.split(separator: "|", maxSplits: 1); guard p.count == 2, let h = Int(p[0]), Set(v.filter { $0 >= from }).count >= 5 else { return nil }; return (h, String(p[1]))
        }.sorted { ($0.0, $0.1) < ($1.0, $1.1) }
    }
    static func minute() {
        guard opt("auto.habits"), Calendar.current.component(.minute, from: Date()) == 30 else { return }
        let told = Set(UserDefaults.standard.stringArray(forKey: "habitudesDites") ?? [])
        guard let (h, n) = find(UserDefaults.standard.dictionary(forKey: "habitudes") as? [String: [String]] ?? [:], today: Date()).first(where: { !told.contains("\($0.0)|\($0.1)") }) else { return }
        UserDefaults.standard.set(Array(told) + ["\(h)|\(n)"], forKey: "habitudesDites")
        Toast.show("lightbulb", "Tu ouvres souvent \(n) vers \(h) h. En faire une règle ?", seconds: 15, button: "Créer") { Rules.shared.list.append(Rule(name: "Ouvrir \(n)", event: "heure", value: String(format: "%02d:00", h), deed: n)) }
    }
}
var autoCommands: [Command] {
    [
        cmd("Règles d'automatisation", "bolt", "quand alors") {
            SettingsTab.shared.v = .group(autoOptions.name); Command.settings()
        },
        cmd("Suspendre ou reprendre les règles", "bolt.slash", "automatisation pause") {
            setOpt("auto.paused", !opt("auto.paused")); Toast.show("bolt", opt("auto.paused") ? "Règles suspendues" : "Règles actives", seconds: 2)
        },
        cmd("Règles déclenchées", "list.bullet.rectangle", "journal automatisation") {
            ToolText.show(
                "Règles déclenchées",
                Journal.shared.lines.filter { $0.who == "Règle" }.map { "\($0.at.formatted(date: .omitted, time: .standard))  \($0.what)" }.joined(separator: "\n").nilIfEmpty
                    ?? "Aucune depuis l'ouverture de Bulle.")
        },
     cmd("Menu circulaire", "circle.grid.cross", "actions curseur") { Radial.show() }, cmd("Routine du matin", "sunrise", "") { Deed.run(optS("auto.morning")) }, cmd("Routine du soir", "sunset", "") { Deed.run(optS("auto.evening")) },
        cmd("Profil précédent", "arrow.uturn.backward", "retour") { ProfileExtras.shared.back() }, cmd("Limiter la durée de ce profil…", "timer", "minutes") { ProfileExtras.shared.limit() },
        cmd("Quitter les apps hors de ce profil…", "xmark.app", "fermer") { ProfileExtras.shared.closeOthers() },
        cmd("Partager ce profil…", "square.and.arrow.up", "fichier exporter") { ProfileExtras.shared.share() },
        cmd("Ouvrir un profil reçu…", "square.and.arrow.down", "fichier importer") { ProfileExtras.shared.open() },
        cmd("Installer la commande « bulle » du terminal", "terminal", "cli raccourcis") { Remote.install() }
    ]
}
