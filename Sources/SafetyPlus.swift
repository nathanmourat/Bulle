import AppKit
import CryptoKit
import LocalAuthentication
import Security
import SwiftUI

let safetyOptions = OptGroup(name: "Fiabilité et vie privée", symbol: "lock.shield", list: [
    tog("safety.offline", "Couper toute connexion de Bulle", "Météo, flux, taux, citations : plus rien ne part de Bulle vers Internet."),
    tog("safety.backup", "Sauvegarder mes réglages chaque jour", "Les 14 dernières sauvegardes restent sur ce Mac.", true),
    tog("safety.updates", "Chercher les nouvelles versions de Bulle", "À l'ouverture puis une fois par jour, sur GitHub. Rien ne s'installe sans ton clic.", true),
    field("safety.repo", "Dépôt des versions", "", Bundle.main.object(forInfoDictionaryKey: "BulleRepo") as? String ?? "", "nom/Bulle"),
    tog("safety.sync", "Partager mes réglages entre mes Mac", "Un fichier dans iCloud Drive. Bulle demande avant de reprendre ceux d'un autre Mac."),
    tog("safety.lockSettings", "Touch ID pour ouvrir les réglages"),
    rows("safety.locked", "Apps à déverrouiller par Touch ID", "Un nom par ligne. Une gêne pour les curieux, pas un coffre-fort : quitter Bulle suffit à l'éviter."),
    tog("safety.callHide", "Masquer notes et copies pendant un partage d'écran", "Reconnaît le partage de Zoom et l'enregistrement d'écran de macOS. Pour les autres apps, utilise « Bloquer les captures »."),
    tog("safety.blur", "Mode discret : flouter les aperçus de fenêtres"),
    tog("safety.hideCapture", "Bloquer les captures des panneaux de Bulle", "Les panneaux n'apparaissent plus dans la plupart des captures et des partages d'écran.", then: { Safe.shield() }),
    num("safety.wipe", "Vider le presse-papiers après", "0 : jamais.", 0, 0...3600, 30, "s"),
    tog("safety.watchStart", "Alerte quand une app s'ajoute au démarrage", "", true),
    rows("safety.start", "Apps à lancer après le démarrage du Mac", "App = secondes d'attente."),
    tog("safety.hung", "Signaler une app qui ne répond plus"),
    tog("safety.crash", "Proposer de relancer une app plantée"),
    num("safety.backupAge", "Alerte si la sauvegarde du Mac date de plus de", "0 : jamais. Ne sert qu'avec Time Machine.", 0, 0...90, 1, "jours"),
    num("safety.disk", "Alerte quand il reste moins de", "0 : jamais.", 10, 0...200, 5, "Go"),
    tog("safety.smart", "Surveiller la santé du disque", "", true),
])

// MARK: - Sauvegardes des réglages

enum Backups {
    static let folder = Store.folder.appending(path: "Sauvegardes")
    private static let skip: Set<String> = ["energie.json", "autre-mac.json", "images-vues.json", "captures-texte.json", "energie-apps.json", "qualite-reseau.json"]
    /// Réglages et listes ; ni images, ni signature, ni copies chiffrées.
    static func files(_ d: URL = Store.folder) -> [URL] {
        ((try? FileManager.default.contentsOfDirectory(at: d, includingPropertiesForKeys: nil)) ?? []).filter { ["json", "txt"].contains($0.pathExtension) && !skip.contains($0.lastPathComponent) }
    }
    static var list: [URL] { ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)) ?? []).filter(\.hasDirectoryPath).sorted { $0.lastPathComponent > $1.lastPathComponent } }
    @discardableResult static func make(_ why: String = "") -> URL? {
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd HH.mm.ss"
        let d = folder.appending(path: f.string(from: Date()) + (why.isEmpty ? "" : " \(why)")), fm = FileManager.default
        do {
            try fm.createDirectory(at: d, withIntermediateDirectories: true)
            try Prefs.pack(.standard, Bundle.main.bundleIdentifier ?? "").write(to: d.appending(path: "reglages.plist"))
            for x in files() { try fm.copyItem(at: x, to: d.appending(path: x.lastPathComponent)) }
        } catch { Journal.note("Sauvegarde", "échec : \(error.localizedDescription)"); try? fm.removeItem(at: d); return nil }
        for x in list.dropFirst(14) { try? fm.removeItem(at: x) }
        return d
    }
    static func daily() {
        guard opt("safety.backup") else { return }
        let day = Energy.stamp.string(from: Date()); guard list.first?.lastPathComponent.hasPrefix(day) != true else { return }
        make()
    }
    static func restore(_ d: URL) {
        guard let raw = try? Data(contentsOf: d.appending(path: "reglages.plist")), let p = Prefs.unpack(raw) else { Toast.show("xmark.octagon", "Cette sauvegarde est illisible"); return }
        guard AskMore.confirm("Reprendre les réglages du \(d.lastPathComponent) ?", "Bulle sauvegarde d'abord les réglages actuels, puis se relance.", ok: "Reprendre") else { return }
        guard make("avant retour") != nil else { Toast.show("xmark.octagon", "Impossible de sauvegarder l'état actuel : rien n'est changé"); return }
        Relaunch.quietly {
            Prefs.restore(p, .standard, Bundle.main.bundleIdentifier ?? "")
            for x in files(d) { let to = Store.folder.appending(path: x.lastPathComponent); if let c = try? Data(contentsOf: x) { try? c.write(to: to, options: .atomic) } }
        }
    }
    static func menu() {
        let m = Pop(); let l = list; if l.isEmpty { m.add("Aucune sauvegarde", enabled: false) {} }; for d in l { m.add(d.lastPathComponent) { restore(d) } }; m.line()
        m.add("Sauvegarder maintenant") { Toast.show(make() == nil ? "xmark.octagon" : "checkmark", list.isEmpty ? "Échec" : "Réglages sauvegardés", seconds: 2) }; m.popUp()
    }
}
enum Relaunch {
    /// Écrit tout, laisse `change` modifier les fichiers, puis sort sans que rien ne réécrive derrière.
    static func quietly(_ change: () -> Void = {}, open: Bool = true, at app: String = Bundle.main.bundlePath) {
        Note.shared.flush(); Flush.now(); Hooks.onQuit.forEach { $0() }; Watchdog.stop()
        change(); UserDefaults.standard.synchronize()
        if open {
            let p = Process(); p.executableURL = URL(fileURLWithPath: "/bin/sh")
            p.arguments = ["-c", "while kill -0 \"$1\" 2>/dev/null; do sleep 0.2; done; /usr/bin/open \"$2\"", "bulle", "\(ProcessInfo.processInfo.processIdentifier)", app]
            try? p.run()
        }
        exit(0)
    }
}

// MARK: - Versions

enum Versions {
    static var now: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0" }
    private static let old = Store.folder.appending(path: "Version précédente/Bulle.app")
    static func newer(_ a: String, than b: String) -> Bool { a.trimmingCharacters(in: .letters).compare(b.trimmingCharacters(in: .letters), options: .numeric) == .orderedDescending }
    static func info(_ u: URL) -> [String: Any]? {
        var c: SecStaticCode?, i: CFDictionary?
        guard SecStaticCodeCreateWithPath(u as CFURL, [], &c) == errSecSuccess, let c, SecStaticCodeCheckValidity(c, SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSStrictValidate), nil) == errSecSuccess,
              SecCodeCopySigningInformation(c, SecCSFlags(rawValue: kSecCSSigningInformation), &i) == errSecSuccess else { return nil }
        return i as? [String: Any]
    }
    static func certificate(_ u: URL = Bundle.main.bundleURL) -> SecCertificate? { (info(u)?[kSecCodeInfoCertificates as String] as? [SecCertificate])?.first }
    static var expiry: Date? {
        guard let c = certificate(), let v = SecCertificateCopyValues(c, [kSecOIDX509V1ValidityNotAfter] as CFArray, nil) as? [String: Any],
            let e = v[kSecOIDX509V1ValidityNotAfter as String] as? [String: Any], let s = e[kSecPropertyKeyValue as String] as? Double
        else { return nil }
        return Date(timeIntervalSinceReferenceDate: s)
    }
    /// Pourquoi refuser cette copie, ou nil si elle est bonne : même certificat, même app, et la version annoncée.
    static func refusal(_ u: URL, wanted: String? = nil) -> String? {
        guard let a = certificate(u), let b = certificate(), KeyChange.accepts(SecCertificateCopyData(a) as Data, current: SecCertificateCopyData(b) as Data, announced: KeyChange.announced),
            Bundle(url: u)?.bundleIdentifier == Bundle.main.bundleIdentifier
        else { return "Refusé : cette app n'a pas la même signature que ta Bulle" }
        guard let wanted else { return nil }
        let v = version(u); return v == wanted && newer(v, than: now) ? nil : "Refusé : le fichier contient Bulle \(v), pas la \(wanted) annoncée"
    }
    /// Lu dans le fichier : Bundle garde en mémoire une app déjà ouverte au même endroit.
    static func version(_ u: URL) -> String { NSDictionary(contentsOf: u.appending(path: "Contents/Info.plist"))?["CFBundleShortVersionString"] as? String ?? "?" }
    /// Remplace Bulle par une copie déjà vérifiée et relance ; la version actuelle est gardée de côté. Renvoie la raison d'un échec.
    static func swap(_ u: URL, then: () -> Void = {}) -> String? {
        let me = Bundle.main.bundleURL, fm = FileManager.default
        guard Backups.make("avant version \(version(u))") != nil else { return "Réglages non sauvegardés : rien n'est changé" }
        let fresh = me.deletingLastPathComponent().appending(path: ".Bulle-nouvelle.app"), kept = old.deletingLastPathComponent().appending(path: "Bulle-\(UUID().uuidString).app")
        do {
            try? fm.removeItem(at: fresh); try fm.copyItem(at: u, to: fresh); try fm.createDirectory(at: old.deletingLastPathComponent(), withIntermediateDirectories: true); try fm.copyItem(at: me, to: kept)
            _ = try fm.replaceItemAt(me, withItemAt: fresh)
        } catch { try? fm.removeItem(at: fresh); try? fm.removeItem(at: kept); return "Installation impossible : \(error.localizedDescription)" }
        try? fm.removeItem(at: old); try? fm.moveItem(at: kept, to: old)
        UserDefaults.standard.set(version(me), forKey: "versionEssayee")
        then(); Relaunch.quietly({}, open: !Trial.watch(old: old))
        return nil
    }
    static func install(_ u: URL, _ question: String) {
        if let why = refusal(u) { Toast.show("xmark.shield", why, seconds: 8); return }
        guard AskMore.confirm(question, "Bulle \(now) est remplacée par Bulle \(version(u)), puis se relance. Tes réglages restent en place, et tu pourras revenir en arrière.", ok: "Installer") else { return }
        if let why = swap(u) { Toast.show("xmark.octagon", why, seconds: 8) }
    }
    static func choose() { if let u = AskMore.files("Choisis la nouvelle Bulle.app", many: false).first { install(u, "Installer cette version ?") } }
    static func back() { guard FileManager.default.fileExists(atPath: old.path) else { Toast.show("clock.arrow.circlepath", "Aucune version précédente gardée"); return }; install(old, "Revenir à la version précédente ?") }
}

// MARK: - Mode sans échec et verrous

enum Safe {
    /// Majuscule tenue au lancement, demande faite avant, ou plusieurs plantages de suite.
    static let mode: Bool = {
        let d = UserDefaults.standard, asked = d.bool(forKey: "sansEchec"); d.removeObject(forKey: "sansEchec")
        return asked || NSEvent.modifierFlags.contains(.shift) || (d.array(forKey: "relances") as? [Double] ?? []).filter { Date().timeIntervalSince1970 - $0 < 600 }.count >= 2
    }()
    static func restart() { UserDefaults.standard.set(true, forKey: "sansEchec"); Prefs.restart() }
    static func unlock(_ why: String, _ then: @escaping (Bool) -> Void) { LAContext().evaluatePolicy(.deviceOwnerAuthentication, localizedReason: why) { ok, _ in DispatchQueue.main.async { then(ok) } } }
    static func shield() { for w in NSApp.windows { w.sharingType = opt("safety.hideCapture") ? .none : .readOnly } }
    static var sharing: Bool { opt("safety.callHide") && NSWorkspace.shared.runningApplications.contains { ["CptHost", "screencaptureui"].contains($0.localizedName ?? "") || $0.bundleIdentifier == "us.zoom.CptHost" } }
    private static var free = Set<pid_t>()
    static func guardApp(_ a: NSRunningApplication) {
        let n = LauncherModel.fold(a.localizedName ?? ""); guard !free.contains(a.processIdentifier), optL("safety.locked").contains(where: { LauncherModel.fold($0) == n }) else { return }
        a.hide(); unlock("ouvrir \(a.localizedName ?? "cette app")") { if $0 { free.insert(a.processIdentifier); a.unhide(); a.activate() } }
    }
    /// Tout cacher d'un coup, puis tout remettre.
    static var hidden = false
    static func panic() {
        hidden.toggle()
        if hidden {
            ToolWindow.closeAll(); ControlModel.shared.close(); LauncherModel.shared.close()
            for w in NSApp.windows where w.isVisible && w.level.rawValue < NSWindow.Level.statusBar.rawValue + 200 {
                w.alphaValue = 0; w.ignoresMouseEvents = true; w.setAccessibilityElement(false); kept.append(w)
            }
        }
        else { kept.forEach { $0.alphaValue = 1; $0.ignoresMouseEvents = false }; kept = []; NotificationCenter.default.post(name: .init("bulle.visibilite"), object: nil); Prefs.shared.rebuild() }
    }
    private static var kept: [NSWindow] = []
    static func eraseAll() {
        guard
            AskMore.confirm(
                "Effacer toutes les données de Bulle ?",
                "Réglages, profils, widgets, notes et historiques vont dans la corbeille ou sont remis à zéro. La signature locale reste, sinon macOS redemanderait toutes les autorisations. Le dossier de notes que tu as choisi toi-même n'est pas touché.",
                ok: "Tout effacer", danger: true)
        else { return }
        guard let t = Ask.text("Dernière vérification", "Écris EFFACER pour confirmer", ""), t.trimmingCharacters(in: .whitespaces) == "EFFACER" else { return }
        Relaunch.quietly({
                for u in (try? FileManager.default.contentsOfDirectory(at: Store.folder, includingPropertiesForKeys: nil)) ?? []
                where u.lastPathComponent != "signature" && !u.lastPathComponent.hasPrefix("arret-") { try? FileManager.default.trashItem(at: u, resultingItemURL: nil) }
            UserDefaults.standard.removePersistentDomain(forName: Bundle.main.bundleIdentifier ?? "")
        }, open: false)
    }
}

// MARK: - Surveillance

enum Guardian {
    private static var told: [String: String] = [:]
    private static func once(_ k: String, _ v: String = Energy.stamp.string(from: Date())) -> Bool { defer { told[k] = v }; return told[k] != v }
    static let agents = [NSHomeDirectory() + "/Library/LaunchAgents", "/Library/LaunchAgents", "/Library/LaunchDaemons"]
    static func startItems() -> [URL] { agents.flatMap { ((try? FileManager.default.contentsOfDirectory(at: URL(fileURLWithPath: $0), includingPropertiesForKeys: nil)) ?? []).filter { $0.pathExtension == "plist" } } }

    static func start() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { Upgrade.welcome() }
        launches(); Hooks.everyMinute.append(minute); Hooks.onActivate.append(Safe.guardApp)
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main) { n in
            if opt("safety.crash"), let a = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication { crashed(a) }
        }
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 20) {
            let ok = Versions.info(Bundle.main.bundleURL) != nil, end = Versions.expiry
            DispatchQueue.main.async {
                if !ok, Bundle.main.bundlePath.hasSuffix(".app") { Journal.note("Signature", "invalide"); Toast.show("xmark.shield", "La signature de Bulle est abîmée : réinstalle-la", seconds: 12) }
                if let end, end.timeIntervalSinceNow < 30 * 86400 { Toast.show("signature", "Le certificat local de Bulle expire \(end.formatted(.relative(presentation: .named)))", seconds: 12) }
                SelfCheck.afterUpdate()
            }
        }
    }
    static func minute() {
        Backups.daily(); Sync.minute()
        let m = Calendar.current.component(.minute, from: Date())
        if opt("safety.updates"), once("version") { Upgrade.shared.look(quiet: true) }
        if opt("safety.hung") { hung() }
        guard m % 10 == 0 else { return }
        let free = Double((try? URL(fileURLWithPath: "/").resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage ?? 0) ?? 0) / 1e9
        if optN("safety.disk") > 0, free > 0, free < optN("safety.disk"), once("disque") { Toast.show("internaldrive", "Il ne reste que \(Fmt.n(free, 2)) Go sur le disque", seconds: 12, button: "Voir") { Maintenance.bigFolders() } }
        if opt("safety.watchStart") {
            let l = Set(startItems().map(\.path)), old = UserDefaults.standard.stringArray(forKey: "demarrages").map(Set.init)
            if let old { for x in l.subtracting(old) { Toast.show("power", "Un programme s'est ajouté au démarrage : \((x as NSString).lastPathComponent)", seconds: 15, button: "Voir") { StartView.show() } } }
            if l != old { UserDefaults.standard.set(Array(l), forKey: "demarrages") }
        }
        if opt("safety.smart"), once("smart") {
            Shell.run("/usr/sbin/diskutil", ["info", "-plist", "disk0"], timeout: 20) { d in
                if let p = d.flatMap({ try? PropertyListSerialization.propertyList(from: $0, format: nil) }) as? [String: Any], let s = p["SMARTStatus"] as? String, s != "Verified",
                    s != "Not Supported"
                {
                    Toast.show("externaldrive.badge.exclamationmark", "Le disque signale un problème (\(s)). Sauvegarde tes fichiers.", seconds: 30)
                }
            }
        }
        if optN("safety.backupAge") > 0, once("tm") { Shell.run("/usr/bin/tmutil", ["latestbackup"], timeout: 20) { d in
                guard let m = String(decoding: d ?? Data(), as: UTF8.self).firstMatch(of: /(\d{4}-\d{2}-\d{2})-\d{6}/), let x = Energy.stamp.date(from: String(m.1)) else {
                    Toast.show("clock.arrow.circlepath", "Aucune sauvegarde Time Machine trouvée", seconds: 9); return
                }
            let n = Int(Date().timeIntervalSince(x) / 86400); if n > optI("safety.backupAge") { Toast.show("clock.arrow.circlepath", "Dernière sauvegarde du Mac il y a \(n) jours", seconds: 9) } } }
    }
    /// L'app de devant n'a pas répondu deux minutes de suite.
    private static var stuck: [pid_t: Int] = [:]
    static func hung() {
        guard AXIsProcessTrusted(), let a = NSWorkspace.shared.frontmostApplication, a != .current else { return }
        DispatchQueue.global(qos: .utility).async {
            let e = AXUIElementCreateApplication(a.processIdentifier); AXUIElementSetMessagingTimeout(e, 3); var v: CFTypeRef?
            let bad = AXUIElementCopyAttributeValue(e, kAXRoleAttribute as CFString, &v) == .cannotComplete
            DispatchQueue.main.async {
                stuck[a.processIdentifier] = bad ? (stuck[a.processIdentifier] ?? 0) + 1 : 0
                if stuck[a.processIdentifier] == 2 {
                    Toast.show("hourglass", "\(a.localizedName ?? "L'app") ne répond plus", seconds: 20, button: "Forcer à quitter") {
                        if AskMore.confirm("Forcer \(a.localizedName ?? "l'app") à quitter ?", "Ce qui n'est pas enregistré sera perdu.", ok: "Forcer", danger: true) { a.forceTerminate() }
                    }
                }
            }
        }
    }
    /// macOS écrit un rapport quand une app plante : c'est la seule preuve publique.
    private static func crashed(_ a: NSRunningApplication) {
        guard let u = a.bundleURL, let n = a.executableURL?.lastPathComponent else { return }; let from = Date().addingTimeInterval(-20)
        DispatchQueue.main.asyncAfter(deadline: .now() + 8) {
            let l = (try? FileManager.default.contentsOfDirectory(at: URL(fileURLWithPath: NSHomeDirectory() + "/Library/Logs/DiagnosticReports"), includingPropertiesForKeys: [.creationDateKey])) ?? []
            guard l.contains(where: { $0.lastPathComponent.hasPrefix(n) && ((try? $0.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantPast) > from }) else { return }
            Toast.show("exclamationmark.triangle", "\(a.localizedName ?? n) a planté", seconds: 15, button: "Relancer") { NSWorkspace.shared.openApplication(at: u, configuration: NSWorkspace.OpenConfiguration()) }
        }
    }
    static var boot: Double { var t = timeval(), n = MemoryLayout<timeval>.size; sysctlbyname("kern.boottime", &t, &n, nil, 0); return Double(t.tv_sec) }
    private static func launches() {
        let d = UserDefaults.standard, b = boot, new = abs(d.double(forKey: "demarrage") - b) > 60; d.set(b, forKey: "demarrage")
        guard new, Date().timeIntervalSince1970 - b < 1800 else { return }
        for (n, s) in optPairs("safety.start") { DispatchQueue.main.asyncAfter(deadline: .now() + max(0, Double(fr: s) ?? 10)) { Deed.run(n) } }
    }
    /// Un réglage du mauvais type revient à sa valeur d'origine ; un fichier illisible est mis de côté, jamais effacé.
    static func repair() {
        let d = UserDefaults.standard
        for g in Opts.groups { for o in g.list { if let v = d.object(forKey: "o." + o.id), !o.accepts(v) { d.removeObject(forKey: "o." + o.id); Journal.note("Réparation", "réglage « \(o.name) » remis à sa valeur d'origine") } } }
        for u in Backups.files() where u.pathExtension == "json" {
            if let x = try? Data(contentsOf: u), !x.isEmpty, (try? JSONSerialization.jsonObject(with: x, options: .fragmentsAllowed)) == nil {
                let to = FileOps.free(Store.folder, u.lastPathComponent + ".abime")
                if (try? FileManager.default.moveItem(at: u, to: to)) != nil {
                    Journal.note("Réparation", "\(u.lastPathComponent) illisible, mis de côté")
                    Toast.show("bandage", "Un fichier abîmé a été mis de côté. Tes sauvegardes sont dans les réglages.", seconds: 10)
                }
            }
        }
    }
}
/// Vérifie que ce dont Bulle dépend existe encore, après une mise à jour de macOS.
enum SelfCheck {
    static func run() -> [(String, Bool)] {
        func has(_ l: String, _ s: String) -> Bool { dlopen(l, RTLD_LAZY).flatMap { dlsym($0, s) } != nil }
        let sky = "/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight"
        return [
            ("Fenêtres visibles", (CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [Any])?.isEmpty == false), ("Bureaux", has(sky, "SLSCopyManagedDisplaySpaces")),
            ("Luminosité", has("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", "DisplayServicesGetBrightness")),
            ("Batterie", Energy.stamp.string(from: Date()).count == 10),
            ("Outils de macOS", ["/usr/sbin/screencapture", "/usr/bin/shortcuts", "/usr/bin/pmset", "/usr/sbin/networksetup"].allSatisfy(FileManager.default.isExecutableFile)),
            ("Calculs", Calc.answer("2*3+1")?.copy == "7"),
                ("Réglages", (try? Prefs.pack(.standard, Bundle.main.bundleIdentifier ?? "")).flatMap(Prefs.unpack) != nil), ("Widgets", Widgets.shared.damaged.isEmpty), ("Signature", Versions.info(Bundle.main.bundleURL) != nil)]
    }
    static func afterUpdate() {
        let v = ProcessInfo.processInfo.operatingSystemVersionString, d = UserDefaults.standard, old = d.string(forKey: "macosVu"); d.set(v, forKey: "macosVu")
        guard let old, old != v else { return }; let bad = run().filter { !$0.1 }.map(\.0)
        Toast.show(bad.isEmpty ? "checkmark.seal" : "exclamationmark.triangle", bad.isEmpty ? "macOS a changé de version : Bulle marche toujours" : "macOS a changé : à vérifier, \(bad.joined(separator: ", "))", seconds: 10)
    }
    static func show() { ToolText.show("Vérification de Bulle", run().map { ($0.1 ? "✓ " : "✗ ") + $0.0 }.joined(separator: "\n") + "\n\nmacOS \(ProcessInfo.processInfo.operatingSystemVersionString)\nBulle \(Versions.now)") }
}
enum Sync {
    private static let dir = URL(fileURLWithPath: NSHomeDirectory() + "/Library/Mobile Documents/com~apple~CloudDocs"), file = dir.appending(path: "Bulle/reglages.plist")
    private static var me: String { let d = UserDefaults.standard; if let s = d.string(forKey: "NSBulleMac") { return s }; let s = UUID().uuidString; d.set(s, forKey: "NSBulleMac"); return s }
    private static var last: Data?, asked: Date?
    static func minute() {
        guard opt("safety.sync"), FileManager.default.fileExists(atPath: dir.path),
            var mine = try? PropertyListSerialization.propertyList(from: Prefs.pack(.standard, Bundle.main.bundleIdentifier ?? ""), format: nil) as? [String: Any]
        else { return }
        let seen = UserDefaults.standard.double(forKey: "NSBulleSync"), at = (try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
        if let d = try? Data(contentsOf: file), let p = try? PropertyListSerialization.propertyList(from: d, format: nil) as? [String: Any], p["mac"] as? String != me, at.timeIntervalSince1970 > seen + 1 {
            guard asked != at else { return }; asked = at
            Toast.show("icloud.and.arrow.down", "Un autre Mac a changé les réglages de Bulle", seconds: 30, button: "Les reprendre") {
                guard let n = Prefs.unpack(d), Backups.make("avant iCloud") != nil else { return }
                Relaunch.quietly { Prefs.restore(n.filter { $0.key != "mac" }, .standard, Bundle.main.bundleIdentifier ?? ""); UserDefaults.standard.set(at.timeIntervalSince1970, forKey: "NSBulleSync") }
            }
            return
        }
        mine["mac"] = me; mine = mine.filter { !["demarrages", "demarrage", "macosVu", "usageApps", "usageDates", "minuteursEnCours"].contains($0.key) }
        guard let out = try? PropertyListSerialization.data(fromPropertyList: mine, format: .xml, options: 0), out != last else { return }
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        if (try? out.write(to: file, options: .atomic)) != nil { last = out; UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: "NSBulleSync") }
    }
}

// MARK: - Fenêtres

struct StartView: View {
    @StateObject private var l = Box(Guardian.startItems())
    static func show() { ToolWindow.show("Programmes lancés au démarrage", CGSize(width: 560, height: 500)) { StartView() } }
    var body: some View { VStack(alignment: .leading) {
        Text("Fichiers de lancement posés par tes apps. Les apps ouvertes à l'ouverture de session se règlent dans macOS.").font(.caption).foregroundStyle(.secondary)
            List(l.v, id: \.path) { u in
                HStack {
                    VStack(alignment: .leading) {
                        Text(u.deletingPathExtension().lastPathComponent); Text(u.path.hasPrefix(NSHomeDirectory()) ? "Pour toi" : "Pour tout le Mac").font(.caption).foregroundStyle(.secondary)
                    }; Spacer(); Button("Montrer") { NSWorkspace.shared.activateFileViewerSelecting([u]) }
                    if u.path.hasPrefix(NSHomeDirectory()) { Button("Désactiver") { off(u, true) }; Button("Activer") { off(u, false) } }
                }
            }.scrollContentBackground(.hidden)
        Button("Ouverture dans les réglages de macOS") { Run.settings("com.apple.LoginItems-Settings.extension") }
    } }
    private func off(_ u: URL, _ stop: Bool) {
        guard let p = NSDictionary(contentsOf: u), let label = p["Label"] as? String else { return }
        Shell.run("/bin/launchctl", [stop ? "disable" : "enable", "gui/\(getuid())/\(label)"], timeout: 10) {
            Toast.show("power", $0 == nil ? "macOS a refusé" : stop ? "Ne se lancera plus au prochain démarrage" : "Se lancera au prochain démarrage", seconds: 4)
        }
    }
}
enum Uninstall {
    /// Fichiers rangés au nom exact de l'app ou à son identifiant, rien de plus large.
    static func related(_ id: String, _ name: String, home: String = NSHomeDirectory()) -> [URL] {
        guard id.split(separator: ".").count > 1 else { return [] }
        let lib = home + "/Library/", fm = FileManager.default; var out: [String] = []
        for d in ["Application Support", "Caches", "Logs", "WebKit", "HTTPStorages"] { out += [lib + d + "/" + id] + (name.count > 2 && d != "WebKit" ? [lib + d + "/" + name] : []) }
        out += [lib + "Preferences/\(id).plist", lib + "Containers/\(id)", lib + "Saved Application State/\(id).savedState", lib + "Application Scripts/\(id)", lib + "LaunchAgents/\(id).plist", lib + "Cookies/\(id).binarycookies"]
        return out.filter(fm.fileExists).map { URL(fileURLWithPath: $0) }
    }
    static func ask() { if let u = AskMore.files("Quelle app désinstaller ?", many: false).first { run(u) } }
    static func run(_ u: URL) {
        guard u.pathExtension == "app", let id = Bundle(url: u)?.bundleIdentifier, !id.hasPrefix("com.apple."), !u.path.hasPrefix("/System"), id != Bundle.main.bundleIdentifier else {
            Toast.show("xmark.octagon", "Cette app ne peut pas être désinstallée d'ici"); return
        }
        let n = u.deletingPathExtension().lastPathComponent, l = [u] + related(id, n)
        Task { @MainActor in
            let sizes = await Task.detached { l.map { Tidy.folderSize($0) } }.value
            guard
                AskMore.confirm(
                    "Mettre \(n) et ses fichiers à la corbeille ?",
                    zip(l, sizes).map { "\($0.0.path.replacingOccurrences(of: NSHomeDirectory(), with: "~")) (\(Fmt.bytes($0.1)))" }.joined(separator: "\n")
                        + "\n\nTotal : \(Fmt.bytes(sizes.reduce(0, +))). Ses réglages et données partent avec. Tu peux tout récupérer tant que la corbeille n'est pas vidée.", ok: "Corbeille",
                    danger: true)
            else { return }
            NSRunningApplication.runningApplications(withBundleIdentifier: id).forEach { $0.terminate() }
            try? await Task.sleep(for: .seconds(1.5))
            guard NSRunningApplication.runningApplications(withBundleIdentifier: id).isEmpty else { Toast.show("xmark.octagon", "\(n) est encore ouverte : quitte-la d'abord"); return }
            let bad = l.filter { (try? FileManager.default.trashItem(at: $0, resultingItemURL: nil)) == nil }
            Toast.show(bad.isEmpty ? "trash" : "exclamationmark.triangle", bad.isEmpty ? "\(n) est dans la corbeille" : "macOS a refusé pour : " + bad.map(\.lastPathComponent).joined(separator: ", "), seconds: 8)
        }
    }
    static func forgotten() {
        Toast.show("magnifyingglass", "Recherche des gros fichiers…", seconds: 30)
        let f = ISO8601DateFormatter(), d = f.string(from: Date().addingTimeInterval(-180 * 86400))
        Spotlight.find("kMDItemFSSize > 200000000 && (kMDItemLastUsedDate < $time.iso(\(d)) || kMDItemFSContentChangeDate < $time.iso(\(d)))") { found in
            let paths = found.filter { !$0.contains("/Library/") }
            func weigh(_ p: String) -> (String, Double) { let v = try? URL(fileURLWithPath: p).resourceValues(forKeys: [.totalFileSizeKey, .fileSizeKey]); return (p, Double(v?.fileSize ?? 0)) }
            let sized: [(String, Double)] = paths.map(weigh), big = sized.filter { (x: (String, Double)) -> Bool in x.1 > 2e8 }, l = big.sorted { (a: (String, Double), b: (String, Double)) -> Bool in a.1 > b.1 }
            DispatchQueue.main.async {
            Toast.dismiss()
            ToolWindow.show("Gros fichiers oubliés", CGSize(width: 600, height: 480)) { VStack(alignment: .leading) {
                Text("Plus de 200 Mo, pas utilisés ou pas modifiés depuis 6 mois.").font(.caption).foregroundStyle(.secondary)
                    List(l.prefix(100), id: \.0) { x in
                        HStack {
                            Text(x.0.replacingOccurrences(of: NSHomeDirectory(), with: "~")).lineLimit(1).truncationMode(.middle); Spacer(); Text(Fmt.bytes(x.1)).monospacedDigit()
                            Button("Montrer") { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: x.0)]) }
                        }
                    }.scrollContentBackground(.hidden)
            } }
            }
        }
    }
}
/// Chaque autorisation, ce qu'elle apporte et ce qui marche sans elle.
struct Welcome: View {
    @ObservedObject private var p = Permissions.shared
    static let why: [String: (String, String)] = [
        "Accessibility": ("Clique une app pour choisir une de ses fenêtres, place une fenêtre à gauche, vois ses pastilles.", "le dock, la recherche, les widgets et le centre de contrôle"),
        "ScreenCapture": ("Passe sur une app pour voir ses fenêtres en miniature, capture une zone.", "les aperçus montrent le titre et l'icône"),
        "Location": ("macOS cache le nom des réseaux Wi-Fi sans elle.", "tout le reste, avec le Wi-Fi sans son nom"),
        "Calendar": ("« Réunion dans 12 min » s'affiche à côté de l'heure.", "tout sauf l'agenda"), "Reminders": ("Coche tes rappels du jour depuis le centre de contrôle.", "tout sauf les rappels"),
        "Pasteboard": ("Retrouve ce que tu as copié il y a une heure.", "tout sauf l'historique des copies")]
    static func show() { UserDefaults.standard.set(true, forKey: "accueilVu"); Permissions.shared.refresh(); ToolWindow.show("Bienvenue dans Bulle", CGSize(width: 560, height: 680)) { Welcome() } }
    static func first() {
        let d = UserDefaults.standard, back = d.bool(forKey: "accueilReprendre")
        d.removeObject(forKey: "accueilReprendre")
        if d.bool(forKey: "ouvertureARemettre") { d.removeObject(forKey: "ouvertureARemettre"); Login.set(true) }
        if back || !d.bool(forKey: "accueilVu") && d.object(forKey: "autorisationsVues") == nil { DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { show() } } else { Settle.offer() }
    }
    var body: some View { VStack(alignment: .leading, spacing: 12) {
        FirstSteps()
        Divider()
        Text("Chaque autorisation est facultative. Donne seulement celles qui te servent, tu pourras changer d'avis.").font(.callout)
            ScrollView {
                ForEach(p.rows) { r in
                    HStack(alignment: .top) {
                        Image(systemName: r.ok ? "checkmark.circle.fill" : "circle").foregroundStyle(r.ok ? .good : .secondary)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(r.name).font(.headline); Text("Exemple : " + (Self.why[r.service]?.0 ?? r.use)).font(.callout)
                            Text("Sans elle : " + (Self.why[r.service]?.1 ?? "le reste marche")).font(.caption).foregroundStyle(.secondary)
                        }; Spacer(); if !r.ok { Button("Autoriser…", action: r.ask) }
                    }.padding(.vertical, 5)
                }
            }
        HStack { Button("Revoir l'état") { p.refresh() }; Button("Mode d'emploi") { Manual.show() }; Spacer(); Button("Terminer") { ToolWindow.close("Bienvenue dans Bulle") }.keyboardShortcut(.defaultAction) }
    } }
}
struct Manual: View {
    private static let text = Bundle.main.url(forResource: "README", withExtension: "md").flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? "Mode d'emploi absent de cette copie de Bulle."
    /// Un chapitre par titre « ## ».
    static func parts(_ s: String) -> [(String, String)] {
        let p = s.replacing(#/(?s)\n### En images\n.*?(?=\n## )/#, with: "").replacing(#/<\/?[a-z][^>\n]*>/#, with: "").replacingOccurrences(of: "\n---\n", with: "\n").components(separatedBy: "\n## ")
            .filter { !$0.hasPrefix("Sommaire") }
        return [("Présentation", p[0].trimmingCharacters(in: .whitespacesAndNewlines))]
            + p.dropFirst().map { x in
                let l = x.split(separator: "\n", maxSplits: 1, omittingEmptySubsequences: false); return (String(l[0]), l.count > 1 ? String(l[1]) : "")
            }
    }
    static func show() { ToolWindow.show("Mode d'emploi", CGSize(width: 820, height: 620)) { Manual() } }
    @StateObject private var at = Box(0)
    @StateObject private var q = Box("")
    var body: some View { let all = Self.parts(Self.text), l = all.indices.filter { q.v.isEmpty || LauncherModel.fold(all[$0].0 + all[$0].1).contains(LauncherModel.fold(q.v)) }
        HStack {
            VStack {
                TextField("Rechercher", text: $q.v).textFieldStyle(.roundedBorder)
                ScrollView {
                    VStack(alignment: .leading) {
                        ForEach(l, id: \.self) { i in
                            Button {
                                at.v = i
                            } label: {
                                Text(all[i].0).frame(maxWidth: .infinity, alignment: .leading).padding(6).background(at.v == i ? Color.accentColor.opacity(0.25) : .clear, in: .rect(cornerRadius: 7))
                                    .contentShape(.rect)
                            }.buttonStyle(.plain)
                        }
                    }
                }
            }.frame(width: 210)
            ScrollView { MarkdownView(text: all[l.contains(at.v) ? at.v : l.first ?? 0].1, folder: Store.folder) { _ in }.frame(maxWidth: .infinity, alignment: .leading).padding(.trailing, 8) } }
    }
}
struct SafetySection: View {
    @ObservedObject private var j = Journal.shared
    var body: some View {
        Section("Outils") {
            HStack { Button("Sauvegardes…") { Backups.menu() }; Button("Accueil et autorisations") { Welcome.show() }; Button("Mode d'emploi") { Manual.show() }; Button("Vérifier Bulle") { SelfCheck.show() } }
            HStack { Button("Chercher une mise à jour…") { Upgrade.shared.look() }; Button("Installer un fichier…") { Versions.choose() }; Button("Version précédente") { Versions.back() }; Button("Mode sans échec") { Safe.restart() } }
            LabeledContent("Certificat local valable jusqu'au", value: Versions.expiry?.formatted(date: .long, time: .omitted) ?? "pas de certificat")
            Button("Effacer toutes les données de Bulle…", role: .destructive) { Safe.eraseAll() }
        }
        Section("Journal") {
            Text("Connexions, erreurs et réparations depuis l'ouverture de Bulle.").font(.caption).foregroundStyle(.secondary)
            ForEach(j.lines.prefix(60)) { l in LabeledContent { Text(l.what).multilineTextAlignment(.trailing) } label: { Text(l.who); Text(l.at.formatted(date: .omitted, time: .standard)) } }
            HStack { Button("Relire puis partager…") { Issue.show() }; Button("Vider") { j.clear() } }
        }
    }
}
/// Le texte se relit et se corrige avant tout envoi, que seul l'utilisateur fait.
struct Issue: View {
    @StateObject private var t = Box("Ce qui s'est passé :\n\n\nÉtat de Bulle :\n" + Doctor.report() + "\n\nJournal :\n" + Journal.text)
    static func show() { ToolWindow.show("Signaler un problème", CGSize(width: 600, height: 560)) { Issue() } }
    var body: some View {
        VStack(alignment: .leading) {
            Text("Relis et retire ce que tu ne veux pas partager. Rien ne part tout seul.").font(.callout)
            TextEditor(text: $t.v).font(.bulle(size: 12, design: .monospaced)).scrollContentBackground(.hidden)
            HStack {
                Button("Copier") {
                    Clipboard.shared.copy(t.v); Toast.show("doc.on.doc", "Copié", seconds: 2)
                }; Button("Enregistrer…") { if let u = AskMore.save("Signalement Bulle.txt") { try? Data(t.v.utf8).write(to: u) } }
            }
        }
    }
}
var safetyCommands: [Command] {
    [
        cmd("Sauvegardes des réglages", "clock.arrow.circlepath", "retour arriere restaurer") { Backups.menu() },
        cmd("Chercher une nouvelle version de Bulle", "arrow.down.circle", "mise a jour maj update installer") { Upgrade.shared.look() },
        cmd("Installer une version de Bulle…", "square.and.arrow.down", "mise a jour") { Versions.choose() },
        cmd("Revenir à la version précédente de Bulle", "arrow.uturn.backward", "mise a jour") { Versions.back() },
        cmd("Relancer Bulle en mode sans échec", "bandage", "depannage") { Safe.restart() }, cmd("Mode d'emploi de Bulle", "book", "aide documentation") { Manual.show() },
        cmd("Accueil et autorisations", "hand.raised", "premier lancement") { Welcome.show() }, cmd("Vérifier Bulle", "checkmark.seal", "test sante") { SelfCheck.show() },
     cmd("Signaler un problème de Bulle…", "exclamationmark.bubble", "journal erreur") { Issue.show() }, cmd("Tout masquer ou remettre", "eye.slash", "urgence panique cacher") { Safe.panic() },
        cmd("Couper ou remettre les connexions de Bulle", "network.slash", "internet hors ligne") {
            setOpt("safety.offline", !opt("safety.offline")); Toast.show("network.slash", opt("safety.offline") ? "Bulle ne se connecte plus à Internet" : "Connexions de Bulle permises", seconds: 3)
        },
     cmd("Mode discret", "eye.trianglebadge.exclamationmark", "flouter apercus") { setOpt("safety.blur", !opt("safety.blur")); Toast.show("eye", opt("safety.blur") ? "Aperçus floutés" : "Aperçus nets", seconds: 2) },
        cmd("Programmes lancés au démarrage", "power", "ouverture session agents") { StartView.show() }, cmd("Désinstaller une app…", "trash", "supprimer fichiers") { Uninstall.ask() },
        cmd("Gros fichiers oubliés", "externaldrive", "place disque") { Uninstall.forgotten() },
        cmd("Reprendre les apps du Dock macOS…", "dock.rectangle", "importer") {
            let l = Profiles.systemDockApps()
            if AskMore.confirm("Ajouter les \(l.count) apps du Dock macOS à ce profil ?", "Rien n'est retiré, et le Dock de macOS ne change pas.") {
                Profiles.shared.list[Profiles.shared.index(nil)].apps += l.filter { !Profiles.shared.list[Profiles.shared.index(nil)].apps.contains($0) }; Profiles.shared.commit()
            }
        }
    ]
}
