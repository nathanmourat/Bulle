import AppKit
import AVFoundation
import Carbon.HIToolbox
import Combine
import CryptoKit
import Network
import SwiftUI

let messageOptions = OptGroup(name: "Messages de Bulle", symbol: "bubble.left", list: [
    pick("msg.place", "Place des messages", "", ["En haut au centre", "En haut à gauche", "En haut à droite", "En bas à gauche", "En bas à droite"], then: { NotificationCenter.default.post(name: Msg.moved, object: nil) }),
    num("msg.size", "Taille des messages", "", 100, 80...170, 10, "%"), num("msg.time", "Durée des messages", "", 100, 50...300, 25, "%"),
    tog("msg.colors", "Une couleur par type de message"), tog("msg.thin", "Réduire les messages à une fine ligne colorée", "Passe la souris sur la ligne pour lire le message."),
    tog("msg.meeting", "Silence pendant une réunion", "Les messages vont dans l'historique. Les réponses à tes propres gestes restent affichées."), tog("msg.full", "Silence en plein écran"),
    tog("msg.group", "Regrouper les messages identiques", "", true), tog("msg.missed", "Rappeler à mon retour les messages manqués")]
    + Msg.kinds.map { k in tog("msg.off." + k.id, tr("Masquer : ") + tr(k.name).lowercased()) } + [
    rows("msg.sounds", "Son de chaque type", "Type = son de macOS, par exemple « Batterie = Submarine »."), rows("msg.voice", "Types lus à voix haute", "Un type par ligne, par exemple « Agenda »."),
            tog("msg.downloads", "Progression des téléchargements et des copies", "Pour les apps qui la partagent avec macOS.", then: { Transfers.shared.update() }),
            rows("msg.folders", "Dossiers suivis", "Un par ligne.", "~/Downloads\n~/Desktop\n~/Documents", then: { Transfers.shared.update() }),
    tog("msg.airdrop", "Arrivée d'un AirDrop", then: { Arrivals.shared.update() }), rows("msg.exports", "Fin d'un export vidéo dans ces dossiers", "Un dossier par ligne."),
    tog("msg.build", "Fin d'une longue compilation", "Xcode, make, cargo, LaTeX… Bulle affiche le temps passé, pas le pourcentage."),
    tog("msg.usb", "Proposer des actions au branchement d'un disque"), tog("msg.battery", "Niveau de batterie d'un accessoire connecté"),
    tog("msg.layout", "Afficher le changement de disposition du clavier"), tog("msg.caps", "Afficher le verrouillage des majuscules", then: { Msg.caps() }),
    tog("msg.notch", "Compte à rebours autour de l'encoche", "Ou en haut de l'écran s'il n'y a pas d'encoche.", then: { Ring.shared.update() }),
    num("msg.before", "Prévenir avant un événement", "0 : non.", 0, 0...30, 1, "min"),
            tog("msg.rain", "Alerte de pluie dans l'heure", "Pour la ville des réglages. Le nom de la ville est envoyé à open-meteo.com."),
            field("msg.vigilance", "Vigilance météo pour ce département", "Par exemple « Rhône ». La liste vient de meteoalarm.org ; ton département reste sur ce Mac."),
    field("msg.team", "Équipe suivie", "Résultat de son dernier match, depuis thesportsdb.com. Le nom de l'équipe leur est envoyé."), rows("msg.parcels", "Colis suivis", "Nom = numéro."),
            rows("msg.noBadge", "Apps sans pastille", "Une app par ligne."), tog("msg.dot", "Pastilles réduites à un point"),
            rows("msg.digest", "Résumé des pastilles à ces heures", "Une heure par ligne, par exemple 12:30."),
            rows("msg.blink", "Apps importantes", "Leur icône rebondit chaque minute tant qu'il reste une pastille."),
    tog("msg.updates", "Chercher chaque semaine les mises à jour de mes apps", "Demande à Homebrew, à l'App Store et au site de chaque app. L'identifiant des apps de l'App Store est envoyé à Apple."),
    field("msg.phone", "Raccourci pour écrire à mon iPhone", "Nom d'un raccourci de l'app Raccourcis qui envoie le texte reçu."),
            tog("msg.lan", "Recevoir des messages d'un autre Mac", "Sur le même réseau, avec Bulle et le même code.", then: { Lan.shared.update() }),
            field("msg.code", "Code partagé entre les deux Mac", "Au moins 8 caractères. Les messages sont chiffrés avec ce code.", then: { Lan.shared.update() })
])

// MARK: - Types, silence, historique

enum Msg {
    struct Kind { let id, name: String; let color: Color; let starts: [String] }
    static let moved = Notification.Name("bulle.messages.place")
    static let kinds = [
        Kind(id: "error", name: "Erreurs", color: .bad, starts: ["xmark.octagon", "exclamationmark", "hand.raised", "bandage"]),
        Kind(id: "battery", name: "Batterie", color: .good, starts: ["battery", "powerplug", "bolt.fill", "thermometer"]),
        Kind(id: "net", name: "Réseau", color: .blue, starts: ["wifi", "network", "lock.shield", "globe"]), Kind(id: "agenda", name: "Agenda", color: .orange, starts: ["calendar", "bell", "alarm", "timer", "figure", "car", "eye"]),
        Kind(id: "device", name: "Accessoires", color: .purple, starts: ["headphones", "airpods", "keyboard", "mouse", "magicmouse", "externaldrive", "cable", "beats", "gamecontroller"]),
        Kind(id: "sound", name: "Son", color: .pink, starts: ["speaker", "music", "mic"]),
        Kind(id: "file", name: "Fichiers", color: .teal, starts: ["doc", "folder", "arrow.down", "tray", "trash", "camera", "photo"]),
        Kind(id: "weather", name: "Météo", color: .cyan, starts: ["cloud", "sun", "umbrella", "wind", "snow"]), Kind(id: "other", name: "Divers", color: .gray, starts: [])
    ]
    static func kind(_ symbol: String) -> Kind { kinds.first { $0.starts.contains { symbol.hasPrefix($0) } } ?? kinds.last! }
    struct Past: Identifiable { let id = UUID(); let at = Date(); let symbol, text: String; var seen = true, count = 1; let button: String?; let act: () -> Void }
    final class Book: ObservableObject { @Published var list: [Past] = [] }
    static let book = Book()

    /// Un geste vient d'être fait : le message y répond, le silence ne s'applique pas.
    static var asked: Bool { Saver.idle < 2 }
    static func quiet(_ k: Kind, asked: Bool, meeting: Bool, full: Bool) -> Bool { k.id != "error" && !asked && (meeting && opt("msg.meeting") || full && opt("msg.full")) }
    static var full: Bool {
        guard let f = NSScreen.main?.frame, let a = NSWorkspace.shared.frontmostApplication else { return false }
        return WinList.get().contains {
            ($0["kCGWindowOwnerPID"] as? pid_t) == a.processIdentifier && ($0["kCGWindowLayer"] as? Int) == 0
                && ($0["kCGWindowBounds"] as? [String: CGFloat]).map { $0["Width"] == f.width && $0["Height"] == f.height } ?? false
        }
    }

    /// Décide si le message s'affiche, et le garde dans l'historique. Renvoie le texte à montrer, ou nil.
    static func pass(_ symbol: String, _ text: String, level: Float?, button: String?, act: @escaping () -> Void) -> String? {
        if level != nil { return opt("msg.off.sound") && symbol.hasPrefix("speaker") ? nil : text }          // une barre qui bouge ne se garde pas
        let k = kind(symbol); var show = !opt("msg.off." + k.id), out = text
        if show, opt("msg.meeting") || opt("msg.full"), quiet(k, asked: asked, meeting: opt("msg.meeting") && Meeting.now, full: opt("msg.full") && full) { show = false }
        if opt("msg.group"), let f = book.list.first, f.text == text, f.at.timeIntervalSinceNow > -20 { book.list[0].count += 1; out = "\(text) (\(book.list[0].count))" }
        else { book.list.insert(Past(symbol: symbol, text: text, seen: show && Saver.idle < 60, button: button, act: act), at: 0); if book.list.count > 200 { book.list.removeLast(50) } }
        guard show else { return nil }
        if !Countdown.silent {
            if let s = optPairs("msg.sounds").first(where: { LauncherModel.fold($0.0) == LauncherModel.fold(k.name) }) { NSSound(named: s.1)?.play() }
            if optL("msg.voice").contains(where: { LauncherModel.fold($0) == LauncherModel.fold(k.name) }) { voice.speak(AVSpeechUtterance(string: text)) }
        }
        return out
    }
    private static let voice = AVSpeechSynthesizer()
    static func menu(_ t: Toast.Item) {
        let m = Pop(), act = Toast.shared.act
        m.add("Copier ce message", symbol: "doc.on.doc") { Clipboard.shared.copy(t.text) }
        for n in [5, 15, 60] {
            m.add("Me le redire dans \(n) minutes", symbol: "clock") {
                Toast.dismiss(); DispatchQueue.main.asyncAfter(deadline: .now() + Double(n) * 60) { Toast.show(t.symbol, t.text, seconds: 15, button: t.button, act: act) }
            }
        }
        m.add("Ignorer", symbol: "xmark") { Toast.dismiss() }; m.line()
        let k = kind(t.symbol); m.add("Ne plus afficher : \(k.name.lowercased())", symbol: "bell.slash") { setOpt("msg.off." + k.id, true); Toast.dismiss() }
        m.add("Historique des messages", symbol: "clock.arrow.circlepath") { history() }; m.popUp()
    }
    static func history() { for i in book.list.indices { book.list[i].seen = true }; ToolWindow.show("Messages de Bulle", CGSize(width: 500, height: 480)) { HistoryView() } }
    private struct HistoryView: View {
        @ObservedObject private var b = Msg.book
        @StateObject private var q = Box("")
        var body: some View { VStack {
            HStack { TextField("Chercher", text: $q.v); Button("Vider") { b.list = [] } }
            if b.list.isEmpty { ContentUnavailableView("Aucun message", systemImage: "bubble.left").frame(maxHeight: .infinity) }
            else { List(b.list.filter { q.v.isEmpty || LauncherModel.fold($0.text).contains(LauncherModel.fold(q.v)) }) { p in HStack {
                            Image(systemName: p.symbol).foregroundStyle(kind(p.symbol).color).frame(width: 22)
                            VStack(alignment: .leading) {
                                Text(p.text).textSelection(.enabled)
                                Text(p.at.formatted(date: .omitted, time: .shortened) + (p.count > 1 ? ", \(p.count) fois" : "")).font(.caption).foregroundStyle(.secondary)
                            }
                Spacer(); if let t = p.button { Button(tr(t)) { p.act() } }; Button { Clipboard.shared.copy(p.text) } label: { Image(systemName: "doc.on.doc") }.accessibilityLabel("Copier")
            } } }
        }.padding() }
    }

    // Clavier
    private static var flags: [Any] = [], capsOn = false
    static func caps() {
        flags.forEach(NSEvent.removeMonitor); flags = []; capsOn = NSEvent.modifierFlags.contains(.capsLock); guard opt("msg.caps") else { return }
        let f: (NSEvent) -> Void = { e in let n = e.modifierFlags.contains(.capsLock); if n != capsOn { capsOn = n; Toast.show(n ? "capslock.fill" : "capslock", n ? "Majuscules verrouillées" : "Majuscules déverrouillées", seconds: 1.5) } }
        flags = [NSEvent.addGlobalMonitorForEvents(matching: .flagsChanged, handler: f), NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { f($0); return $0 }].compactMap { $0 }
    }
    static var layout: String {
        guard let s = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue(), let p = TISGetInputSourceProperty(s, kTISPropertyLocalizedName) else { return "" }
        return Unmanaged<CFString>.fromOpaque(p).takeUnretainedValue() as String
    }

    // Pastilles
    static func hiddenBadge(_ id: String) -> Bool { let l = optL("msg.noBadge"); return !l.isEmpty && l.contains { n in LauncherModel.fold(DockModel.shared.full.first { $0.id == id }?.name ?? id).contains(LauncherModel.fold(n)) } }
    static func badges(_ old: [String: String], _ new: [String: String]) {
        let day = Energy.stamp.string(from: Date()); var c = UserDefaults.standard.dictionary(forKey: "notifs") as? [String: [String: Int]] ?? [:], changed = false
        for (k, v) in new { let more = (Int(v) ?? 1) - (Int(old[k] ?? "0") ?? (old[k] == nil ? 0 : 1)); if more > 0, !old.isEmpty { c[day, default: [:]][k, default: 0] += more; changed = true } }
        if changed { for d in c.keys.sorted().dropLast(30) { c[d] = nil }; UserDefaults.standard.set(c, forKey: "notifs") }
    }
    static func name(_ id: String) -> String { DockModel.shared.full.first { $0.id == id }?.name ?? NSWorkspace.shared.urlForApplication(withBundleIdentifier: id)?.deletingPathExtension().lastPathComponent ?? id }
    static func counts() {
        let c = UserDefaults.standard.dictionary(forKey: "notifs") as? [String: [String: Int]] ?? [:]; var sum: [String: Int] = [:]; for d in c.values { for (k, n) in d { sum[k, default: 0] += n } }
        let t = c[Energy.stamp.string(from: Date())] ?? [:]
        ToolText.show(
            "Notifications par app",
            sum.isEmpty
                ? "Rien pour l'instant. Bulle compte ce que les pastilles des icônes laissent voir."
                : "Sur \(c.count) jour\(c.count > 1 ? "s" : ""), d'après les pastilles\n\n"
                    + sum.sorted { $0.value > $1.value }.map { "\(name($0.key)) : \($0.value), dont \(t[$0.key] ?? 0) aujourd'hui" }.joined(separator: "\n"))
    }
    static func digest() { let l = Badges.shared.labels; Toast.show("tray.full", l.isEmpty ? "Aucune pastille en attente" : l.sorted { $0.key < $1.key }.map { "\(name($0.key)) \($0.value)" }.joined(separator: ", "), seconds: 12) }

    private static var told: Set<String> = [], away = false, rainAt = 0.0
    static func minute() {
        let now = Date(), c = Calendar.current.dateComponents([.hour, .minute], from: now), m = (c.hour ?? 0) * 60 + (c.minute ?? 0), key = "\(Energy.stamp.string(from: now)) \(m)"
        if optL("msg.digest").contains(where: { Alarm.minutes($0) == m }), told.insert("resume" + key).inserted { digest() }
        let blink = optL("msg.blink"); if !blink.isEmpty { let l = Badges.shared.labels.keys.filter { id in blink.contains { LauncherModel.fold(name(id)) == LauncherModel.fold($0) } }; if !l.isEmpty { DockModel.rebounce(Array(l)) } }
        let idle = Saver.idle
        if idle > 300 {
            away = true
        } else if away, idle < 60 {
            away = false; let l = book.list.filter { !$0.seen }
            if opt("msg.missed"), let f = l.first {
                Toast.show("tray.full", l.count == 1 ? "Pendant ton absence : \(f.text)" : "\(l.count) messages pendant ton absence", seconds: 12, button: "Voir") { history() }
            }
        }
        let lead = optN("msg.before")
        if lead > 0 {
            for e in Agenda.shared.events(now, now.addingTimeInterval(lead * 60 + 30))
            where !e.isAllDay && e.startDate > now && told.insert("ev" + (e.eventIdentifier ?? "") + "\(e.startDate.timeIntervalSince1970)").inserted {
                let link = Agenda.link(e)
                Toast.show("calendar", "\(e.title ?? "Événement") dans \(max(1, Int((e.startDate.timeIntervalSince(now) / 60).rounded()))) min", seconds: 20, button: link == nil ? nil : "Rejoindre") {
                    if let link { NSWorkspace.shared.open(link) }
                }
            }
        }
        if m % 15 == 0 || rainAt == 0 { rainAt = now.timeIntervalSince1970; if opt("msg.rain") { rain() }; if m % 60 == 0 { vigilance(); score() } }
        if m == 10 * 60 { let p = optPairs("msg.parcels"); if !p.isEmpty { Toast.show("shippingbox", p.count == 1 ? "Suivre le colis « \(p[0].0) » ?" : "\(p.count) colis à suivre", seconds: 10, button: "Voir") { parcels() } } }
        if opt("msg.updates"), Calendar.current.component(.weekday, from: now) == 2, m == 11 * 60 { Updates.shared.look(quiet: true) }
        Builds.minute(); Exports.minute()
    }

    // Météo, sport, colis
    static func wet(_ v: [Double], _ now: Int = 0) -> Int? { (v.dropFirst(now).first ?? 0) >= 0.1 ? nil : v.dropFirst(now).prefix(5).firstIndex { $0 >= 0.1 }.map { ($0 - now) * 15 } }
    private static func rain() {
        Task { @MainActor in
            guard let p = await Forecast.place(""),
                let d = await Forecast.raw(p, ["minutely_15": "precipitation", "forecast_minutely_15": "5", "precipitation_unit": "mm"])?["minutely_15"] as? [String: Any],
                let v = d["precipitation"] as? [Double], let n = wet(v), told.insert("pluie\(Int(Date().timeIntervalSince1970 / 7200))").inserted
            else { return }; Toast.show("umbrella", "Pluie prévue dans \(n) minutes à \(p.name)", seconds: 12)
        }
    }
    struct Warning: Equatable { let area, level, what, until: String }
    static func warnings(_ xml: String, _ area: String) -> [Warning] {
        let levels = ["Moderate": "jaune", "Severe": "orange", "Extreme": "rouge"],
            words = [
                "avalanche": "avalanches", "wind": "vent", "rain": "pluie", "thunder": "orages", "snow": "neige et verglas", "flood": "crues", "high-temp": "canicule", "low-temp": "grand froid",
                "coastal": "vagues", "fog": "brouillard", "fire": "feux de forêt"
            ]
        return xml.components(separatedBy: "<entry>").dropFirst().compactMap { e in
            func tag(_ t: String) -> String { guard let a = e.range(of: "<cap:\(t)>"), let b = e.range(of: "</cap:\(t)>", range: a.upperBound..<e.endIndex) else { return "" }; return String(e[a.upperBound..<b.lowerBound]) }
            guard LauncherModel.fold(tag("areaDesc")) == LauncherModel.fold(area), let l = levels[tag("severity")] else { return nil }; let ev = tag("event").lowercased()
            return Warning(area: tag("areaDesc"), level: l, what: words.first { ev.contains($0.key) }?.value ?? ev, until: tag("expires"))
        }
    }
    static func vigilance(ask: Bool = false) {
        let a = optS("msg.vigilance"); guard !a.isEmpty else { if ask { Toast.show("cloud.bolt.rain", "Indique d'abord ton département dans les réglages des messages") }; return }
        Task { @MainActor in
            guard let u = URL(string: "https://feeds.meteoalarm.org/feeds/meteoalarm-legacy-atom-france"), let x = await Web.text(u, "vigilance météo") else {
                if ask { Toast.show("exclamationmark.triangle", "Vigilance météo injoignable") }; return
            }
            let iso = ISO8601DateFormatter(), l = warnings(x, a).filter { (iso.date(from: $0.until) ?? .distantFuture) > Date() }
            if ask {
                ToolText.show(
                    "Vigilance : \(a)",
                    l.isEmpty
                        ? "Aucune vigilance en cours pour ce nom de département."
                        : l.map { "\($0.level.capitalized) : \($0.what)" + (iso.date(from: $0.until).map { ", jusqu'au " + $0.formatted(date: .abbreviated, time: .shortened) } ?? "") }.joined(
                            separator: "\n"))
                return
            }
            for w in l where w.level != "jaune" && told.insert(w.what + w.until).inserted { Toast.show("cloud.bolt.rain", "Vigilance \(w.level) : \(w.what), \(w.area)", seconds: 20) }
        }
    }
    static func score(ask: Bool = false) {
        let t = optS("msg.team"); guard !t.isEmpty else { if ask { Toast.show("sportscourt", "Indique d'abord une équipe dans les réglages des messages") }; return }
        Task { @MainActor in
            guard let u = Web.url("https://www.thesportsdb.com/api/v1/json/123/searchteams.php", ["t": t]), let a = await Web.json(u, "équipe suivie") as? [String: Any],
                let id = (a["teams"] as? [[String: Any]])?.first?["idTeam"] as? String,
                let v = Web.url("https://www.thesportsdb.com/api/v1/json/123/eventslast.php", ["id": id]), let b = await Web.json(v, "dernier match") as? [String: Any],
                let e = (b["results"] as? [[String: Any]])?.first, let s = line(e)
            else { if ask { Toast.show("exclamationmark.triangle", "Aucun match trouvé pour \(t)") }; return }
            let d = UserDefaults.standard, id2 = e["idEvent"] as? String ?? s
            if ask || d.string(forKey: "matchVu") != id2 {
                let first = d.string(forKey: "matchVu") == nil; d.set(id2, forKey: "matchVu"); if ask || !first { Toast.show("sportscourt", s, seconds: 12) }
            }
        }
    }
    static func line(_ e: [String: Any]) -> String? {
        guard let h = e["strHomeTeam"] as? String, let a = e["strAwayTeam"] as? String, let x = e["intHomeScore"].flatMap({ $0 as? String ?? ($0 as? Int).map(String.init) }),
            let y = e["intAwayScore"].flatMap({ $0 as? String ?? ($0 as? Int).map(String.init) })
        else { return nil }; return "\(h) \(x) - \(y) \(a)"
    }
    /// Page de suivi du transporteur, devinée d'après la forme du numéro.
    static func carrier(_ n: String) -> (String, String) {
        let c = n.uppercased().filter { $0.isLetter || $0.isNumber }
        if c.hasPrefix("1Z"), c.count == 18 { return ("UPS", "https://www.ups.com/track?tracknum=\(c)") }
        if c.wholeMatch(of: /[A-Z]{2}\d{9}[A-Z]{2}/) != nil || c.wholeMatch(of: /\d[A-Z]\d{11}/) != nil { return ("La Poste", "https://www.laposte.fr/outils/suivre-vos-envois?code=\(c)") }
        if c.count == 8, c.allSatisfy(\.isNumber) { return ("Mondial Relay", "https://www.mondialrelay.fr/suivi-de-colis/") }
        if c.count == 10, c.allSatisfy(\.isNumber) { return ("DHL", "https://www.dhl.com/fr-fr/home/tracking.html?tracking-id=\(c)") }
        return ("17TRACK", "https://t.17track.net/fr#nums=\(c)")
    }
    static func parcels() {
        let p = optPairs("msg.parcels"); guard !p.isEmpty else { Toast.show("shippingbox", "Ajoute un colis dans les réglages des messages : Nom = numéro"); return }; let m = Pop()
        for (n, x) in p { let c = carrier(x); m.add("\(n) (\(c.0))", symbol: "shippingbox") { if let u = URL(string: c.1) { NSWorkspace.shared.open(u) } } }; m.popUp()
    }

    private static var subs: [Any] = [], known: Set<String>?
    static func start() {
        DistributedNotificationCenter.default().addObserver(forName: .init(kTISNotifySelectedKeyboardInputSourceChanged as String), object: nil, queue: .main) { _ in
            if opt("msg.layout") { let n = layout; DispatchQueue.main.async { if n != lastLayout { lastLayout = n; Toast.show("keyboard", n, seconds: 1.5) } } }
        }
        lastLayout = layout; caps(); Transfers.shared.update(); Arrivals.shared.update(); Lan.shared.update(); Twin.shared.update(); Ring.shared.update()
        subs.append(
            Bluetooth.shared.$devices.sink { l in
                let on = l.filter(\.connected), n = Set(on.map(\.id))
                if let k = known, opt("msg.battery") {
                    for d in on where !k.contains(d.id) {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                            let b = Bluetooth.shared.devices.first { $0.id == d.id }?.battery; Toast.show(d.symbol, d.name + (b.map { " : \($0)" } ?? ""), seconds: 4)
                        }
                    }
                }; known = n
            })
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didMountNotification, object: nil, queue: .main) { n in
            guard opt("msg.usb"), let u = n.userInfo?[NSWorkspace.volumeURLUserInfoKey] as? URL else { return }
            let v = try? u.resourceValues(forKeys: [.volumeAvailableCapacityKey, .volumeIsEjectableKey])
            Toast.show("externaldrive", "\(u.lastPathComponent) branché" + (v?.volumeAvailableCapacity.map { ", \(Fmt.bytes(Double($0))) libres" } ?? ""), seconds: 10, button: "Actions") {
                let m = Pop(); m.add("Ouvrir", symbol: "folder") { NSWorkspace.shared.open(u) }
                m.add("Analyser la place utilisée", symbol: "chart.pie") { NSWorkspace.shared.activateFileViewerSelecting([u]) }; m.add("Éjecter", symbol: "eject") { Maintenance.eject([u]) }
                m.popUp()
            }
        }
    }
    private static var lastLayout = ""
}

// MARK: - Téléchargements, copies, arrivées

/// macOS partage la progression publiée par les apps (navigateurs, Finder) pour les fichiers d'un dossier.
final class Transfers: ObservableObject {
    static let shared = Transfers()
    struct Item: Identifiable { let id: ObjectIdentifier; var name: String; var part: Double; var detail: String; let progress: Progress }
    @Published var items: [Item] = []
    private var subs: [Any] = [], began: [ObjectIdentifier: Date] = [:]
    func update() {
        subs.forEach(Progress.removeSubscriber); subs = []; items = []; guard opt("msg.downloads") else { return }
        for p in optL("msg.folders") { let u = URL(fileURLWithPath: NSString(string: p).expandingTildeInPath); guard (try? u.checkResourceIsReachable()) == true else { continue }
            subs.append(
                Progress.addSubscriber(forFileURL: u) { [weak self] p in
                    let o = p.observe(\.fractionCompleted, options: .initial) { p, _ in DispatchQueue.main.async { self?.set(p) } }
                    return {
                        o.invalidate(); DispatchQueue.main.async { self?.end(p) }
                    }
                })
        }
    }
    static func text(done: Int64, total: Int64, speed: Double) -> String {
        guard total > 0 else { return Fmt.bytes(Double(done)) }; let left = speed > 1 ? Double(total - done) / speed : 0
        return "\(Fmt.bytes(Double(done))) sur \(Fmt.bytes(Double(total)))" + (left > 1 ? left < 90 ? ", \(Int(left)) s" : ", \(Int(left / 60)) min" : "")
    }
    private func set(_ p: Progress) {
        let id = ObjectIdentifier(p), t = began[id] ?? { let d = Date(); began[id] = d; return d }(), dt = Date().timeIntervalSince(t), url = p.fileURL ?? p.userInfo[.fileURLKey] as? URL
        let i = Item(
            id: id, name: url?.lastPathComponent.replacingOccurrences(of: ".crdownload", with: "").replacingOccurrences(of: ".download", with: "") ?? "Transfert",
            part: min(1, max(0, p.fractionCompleted)), detail: Self.text(done: p.completedUnitCount, total: p.totalUnitCount, speed: dt > 1 ? Double(p.completedUnitCount) / dt : 0), progress: p)
        if let k = items.firstIndex(where: { $0.id == id }) { if Int(items[k].part * 100) != Int(i.part * 100) { items[k] = i } } else if dt < 3600 { items.append(i) }
    }
    private func end(_ p: Progress) {
        let id = ObjectIdentifier(p)
        if let i = items.first(where: { $0.id == id }), i.part > 0.98, let u = p.fileURL {
            Toast.show("arrow.down.circle.fill", "\(i.name) : terminé", seconds: 6, button: "Montrer") {
                NSWorkspace.shared.activateFileViewerSelecting([u.pathExtension == "crdownload" ? u.deletingPathExtension() : u])
            }
        }; items.removeAll { $0.id == id }; began[id] = nil
    }
}
struct TransfersView: View {
    @ObservedObject private var t = Transfers.shared
    var body: some View { ForEach(t.items.prefix(3)) { i in HStack(spacing: 10) {
        ZStack { Circle().stroke(Look.ink.opacity(0.2), lineWidth: 3); Circle().trim(from: 0, to: i.part).stroke(Look.ink, style: .init(lineWidth: 3, lineCap: .round)).rotationEffect(.degrees(-90)) }.frame(width: 22, height: 22)
                VStack(alignment: .leading, spacing: 1) {
                    Text(i.name).font(.bulle(size: 12, weight: .semibold)).lineLimit(1).truncationMode(.middle)
                    Text("\(Int(i.part * 100)) %, \(i.detail)").font(.bulle(size: 11)).monospacedDigit().opacity(0.75)
                }.frame(maxWidth: 230, alignment: .leading)
                if i.progress.isCancellable {
                    Button {
                        i.progress.cancel()
                    } label: {
                        Image(systemName: "xmark").font(.bulle(size: 10, weight: .bold)).frame(width: 24, height: 24).tile(12)
                    }.buttonStyle(PressStyle()).accessibilityLabel("Annuler le transfert")
                }
    }.padding(.horizontal, 14).frame(height: 46).bulleGlass(Capsule(), tint: 0.4) } }
}
/// AirDrop marque les fichiers reçus du nom de son service.
final class Arrivals {
    static let shared = Arrivals()
    private var source: DispatchSourceFileSystemObject?, known: Set<String> = []
    static func airdrop(_ q: String) -> Bool { q.split(separator: ";", omittingEmptySubsequences: false).dropFirst(2).first == "sharingd" }
    static func quarantine(_ u: URL) -> String { var b = [UInt8](repeating: 0, count: 512); let n = getxattr(u.path, "com.apple.quarantine", &b, 512, 0, 0); return n > 0 ? String(decoding: b[0..<n], as: UTF8.self) : "" }
    func update() {
        source?.cancel(); source = nil; guard opt("msg.airdrop") else { return }; let dir = Tidy.downloads, fd = Darwin.open(dir.path, O_EVTONLY); guard fd >= 0 else { return }
        func names() -> Set<String> { Set((try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []) }
        known = names(); let s = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: .write, queue: .main)
        s.setEventHandler { [weak self] in
            guard let self else { return }; let n = names(), new = n.subtracting(self.known); self.known = n; let l = new.map { dir.appending(path: $0) }.filter { Self.airdrop(Self.quarantine($0)) }
            if let f = l.first {
                Toast.show("arrow.down.circle.fill", l.count == 1 ? "AirDrop : \(f.lastPathComponent)" : "AirDrop : \(l.count) fichiers", seconds: 10, button: "Ouvrir") { NSWorkspace.shared.open(f) }
            }
        }
        s.setCancelHandler { Darwin.close(fd) }; s.resume(); source = s
    }
}
enum Exports {
    private static var sizes: [String: Int] = [:], ready = false
    static func minute() {
        let l = optL("msg.exports"); guard !l.isEmpty else { ready = false; sizes = [:]; return }; var now: [String: Int] = [:]
        for d in l {
            let u = URL(fileURLWithPath: NSString(string: d).expandingTildeInPath)
            for f in (try? FileManager.default.contentsOfDirectory(at: u, includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey], options: .skipsHiddenFiles)) ?? []
            where ["mp4", "mov", "m4v", "mkv"].contains(f.pathExtension.lowercased()) {
                let v = try? f.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
                if (v?.contentModificationDate ?? .distantPast).timeIntervalSinceNow > -86400 { now[f.path] = v?.fileSize ?? 0 }
            }
        }
        // La taille n'a plus bougé depuis une minute : l'export est fini.
        if ready {
            for (p, s) in now where s > 0 && sizes[p] == s && growing.contains(p) {
                growing.remove(p); Toast.show("film", "Export terminé : \((p as NSString).lastPathComponent)", seconds: 10, button: "Ouvrir") { NSWorkspace.shared.open(URL(fileURLWithPath: p)) }
            }; for (p, s) in now where sizes[p] != s { growing.insert(p) }
        }
        sizes = now; ready = true
    }
    private static var growing: Set<String> = []
}
enum Builds {
    static let names: Set<String> = ["xcodebuild", "make", "ninja", "cargo", "gradle", "swift-build", "latexmk", "pdflatex", "xelatex", "cmake", "arduino-cli", "platformio", "tsc", "webpack"]
    private static var seen: [String: Date] = [:]
    static func step(_ seen: [String: Date], _ running: Set<String>, _ now: Date) -> ([String: Date], [(String, Int)]) {
        var s = seen, done: [(String, Int)] = []; for (n, d) in seen where !running.contains(n) { s[n] = nil; let t = Int(now.timeIntervalSince(d)); if t >= 60 { done.append((n, t)) } }
        for n in running where s[n] == nil { s[n] = now }; return (s, done)
    }
    static func minute() {
        guard opt("msg.build") else { seen = [:]; return }
        Shell.run("/bin/ps", ["-Axco", "comm"]) { d in
            guard let d else { return }; let r = step(seen, Set(String(decoding: d, as: UTF8.self).split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }).intersection(names), Date())
            seen = r.0; for (n, t) in r.1 { Toast.show("hammer", "\(n) : terminé après environ \(Fmt.hm(max(1, t / 60)))", seconds: 10) }
        }
    }
}

// MARK: - Anneau autour de l'encoche

final class Ring {
    static let shared = Ring()
    private var veil: Veil?, sub: Any?
    func update() {
        veil?.close(); veil = nil; sub = nil; guard opt("msg.notch") else { return }
        sub = Countdown.shared.$items.map(\.isEmpty).removeDuplicates().sink { [weak self] e in DispatchQueue.main.async { self?.show(!e) } }
    }
    private func show(_ on: Bool) {
        veil?.close(); veil = nil; guard on, let s = NSScreen.main else { return }
        let n = Notch.rect(s) ?? CGRect(x: s.frame.midX - 90, y: s.frame.maxY - 6, width: 180, height: 6), v = Veil(n.insetBy(dx: -5, dy: 0).offsetBy(dx: 0, dy: -5).union(n), RingView()); v.orderFrontRegardless(); veil = v
    }
    struct Edge: Shape {
        func path(in r: CGRect) -> Path {
            let k = min(12, r.height / 2); var p = Path(); p.move(to: .init(x: 2, y: 0)); p.addLine(to: .init(x: 2, y: r.maxY - 2 - k))
            p.addQuadCurve(to: .init(x: 2 + k, y: r.maxY - 2), control: .init(x: 2, y: r.maxY - 2)); p.addLine(to: .init(x: r.maxX - 2 - k, y: r.maxY - 2))
            p.addQuadCurve(to: .init(x: r.maxX - 2, y: r.maxY - 2 - k), control: .init(x: r.maxX - 2, y: r.maxY - 2)); p.addLine(to: .init(x: r.maxX - 2, y: 0)); return p
        }
    }
    private struct RingView: View {
        @ObservedObject private var c = Countdown.shared
        var body: some View {
            let i = c.items.first
            TimelineView(.periodic(from: .now, by: 1)) { _ in
                Edge().trim(from: 0, to: i.map { i in max(0, min(1, i.end.timeIntervalSince(c.now) / max(1, i.total))) } ?? 0).stroke(.orange, style: .init(lineWidth: 3, lineCap: .round))
            }
        }
    }
}

// MARK: - Mises à jour des apps

final class Updates: ObservableObject {
    static let shared = Updates()
    struct Found: Identifiable { let id: String; let name, have, new, how: String; let open: () -> Void }
    @Published var list: [Found] = []
    @Published var busy = false
    static func newer(_ a: String, than b: String) -> Bool {
        let x = a.split { !$0.isNumber }.map { Int($0) ?? 0 }, y = b.split { !$0.isNumber }.map { Int($0) ?? 0 }; guard !x.isEmpty, !y.isEmpty else { return false }
        for i in 0..<max(x.count, y.count) { let p = i < x.count ? x[i] : 0, q = i < y.count ? y[i] : 0; if p != q { return p > q } }; return false
    }
    static func feed(_ xml: String) -> String? { let l = [/sparkle:shortVersionString="([^"]+)"/, /<sparkle:shortVersionString>([^<]+)</].flatMap { r in xml.matches(of: r).map { String($0.1) } }; return l.max { newer($1, than: $0) } }
    func look(quiet: Bool = false) {
        guard !busy else { return }; busy = true; if !quiet { ToolWindow.show("Mises à jour de mes apps", CGSize(width: 480, height: 420)) { UpdatesView() } }
        Task { @MainActor in
            var out: [Found] = []
            for u in (try? FileManager.default.contentsOfDirectory(at: URL(fileURLWithPath: "/Applications"), includingPropertiesForKeys: nil, options: .skipsHiddenFiles)) ?? [] where u.pathExtension == "app" {
                guard let b = Bundle(url: u), let id = b.bundleIdentifier, !id.hasPrefix("com.apple."), let have = b.infoDictionary?["CFBundleShortVersionString"] as? String else { continue }
                let name = u.deletingPathExtension().lastPathComponent
                if FileManager.default.fileExists(atPath: u.path + "/Contents/_MASReceipt/receipt") {
                    if let q = Web.url("https://itunes.apple.com/lookup", ["bundleId": id, "country": "fr"]), let r = await Web.json(q, "version de \(name)") as? [String: Any],
                        let f = (r["results"] as? [[String: Any]])?.first, let v = f["version"] as? String, Self.newer(v, than: have)
                    {
                        out.append(Found(id: id, name: name, have: have, new: v, how: "App Store") { NSWorkspace.shared.open(URL(string: "macappstore://showUpdatesPage")!) })
                    }
                }
                else if let s = b.infoDictionary?["SUFeedURL"] as? String, let q = URL(string: s), q.scheme == "https", let x = await Web.text(q, "version de \(name)"), let v = Self.feed(x),
                    Self.newer(v, than: have)
                {
                    out.append(Found(id: id, name: name, have: have, new: v, how: "dans l'app") { NSWorkspace.shared.open(u) })
                }
            }
            list = out; busy = false
            Brew.outdated { [weak self] l in
                guard let self else { return }
                for (n, a, b) in l where !self.list.contains(where: { LauncherModel.fold($0.name).replacingOccurrences(of: " ", with: "-") == n }) {
                    self.list.append(
                        Found(id: "brew" + n, name: n, have: a, new: b, how: "Homebrew") {
                            Clipboard.shared.copy("brew upgrade \(n)"); Toast.show("terminal", "Commande copiée : brew upgrade \(n)", seconds: 4)
                        })
                }
                if quiet, !self.list.isEmpty {
                    Toast.show("arrow.down.app", "\(self.list.count) mise\(self.list.count > 1 ? "s" : "") à jour d'apps", seconds: 12, button: "Voir") {
                        ToolWindow.show("Mises à jour de mes apps", CGSize(width: 480, height: 420)) { UpdatesView() }
                    }
                }
            }
        }
    }
    struct UpdatesView: View { @ObservedObject private var u = Updates.shared
        var body: some View {
            VStack {
                if u.busy {
                    ProgressView("Recherche…")
                } else if u.list.isEmpty {
                    ContentUnavailableView("Rien à mettre à jour", systemImage: "checkmark", description: Text("Certaines apps ne disent pas où trouver leur dernière version."))
                }
                List(u.list) { f in
                    HStack {
                        VStack(alignment: .leading) {
                            Text(f.name); Text("\(f.have) → \(f.new), \(f.how)").font(.caption).foregroundStyle(.secondary)
                        }; Spacer(); Button("Ouvrir", action: f.open)
                    }
                }
            }.padding()
        }
    }
}
enum Brew {
    static func parse(_ d: Data) -> [(String, String, String)] {
        guard let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { return [] }
        return ["casks", "formulae"].flatMap {
            (j[$0] as? [[String: Any]] ?? []).compactMap { x in
                guard let n = x["name"] as? String, let v = x["current_version"] as? String else { return nil }
                return (n, (x["installed_versions"] as? [String])?.first ?? x["installed_versions"] as? String ?? "?", v)
            }
        }
    }
    static func outdated(_ then: @escaping ([(String, String, String)]) -> Void) {
        guard let p = ["/opt/homebrew/bin/brew", "/usr/local/bin/brew"].first(where: FileManager.default.isExecutableFile) else { then([]); return }
        Shell.run(p, ["outdated", "--json=v2"], timeout: 90) { d in then(d.map { d in parse(d.firstIndex(of: 0x7B).map { Data(d[$0...]) } ?? d) } ?? []) }
    }
}

// MARK: - Message entre deux Mac

/// Service annoncé sur le réseau local seulement quand l'option est active. Contenu chiffré et daté avec le code partagé.
final class Lan {
    static let shared = Lan()
    private var listener: NWListener?, browser: NWBrowser?, found: Set<NWBrowser.Result> = [], seen: Set<String> = []
    static func key(_ code: String) -> SymmetricKey { SymmetricKey(data: HKDF<SHA256>.deriveKey(inputKeyMaterial: .init(data: Data(code.utf8)), salt: Data("bulle.messages.1".utf8), outputByteCount: 32)) }
    static func seal(_ t: String, _ code: String, _ now: Date = Date()) -> Data? {
        try? AES.GCM.seal(JSONEncoder().encode(["t": String(t.prefix(2000)), "d": "\(now.timeIntervalSince1970)", "n": UUID().uuidString]), using: key(code)).combined
    }
    static func open(_ d: Data, _ code: String, _ now: Date = Date()) -> (text: String, id: String)? {
        guard let b = try? AES.GCM.SealedBox(combined: d), let p = try? AES.GCM.open(b, using: key(code)), let j = try? JSONDecoder().decode([String: String].self, from: p), let t = j["t"],
            let n = j["n"], let s = Double(j["d"] ?? ""), abs(now.timeIntervalSince1970 - s) < 120
        else { return nil }; return (t, n)
    }
    private static var ready: Bool { optS("msg.code").count >= 8 }
    func update() {
        listener?.cancel(); listener = nil; guard opt("msg.lan"), Self.ready, !Safe.mode, let l = try? NWListener(using: .tcp) else { return }
        l.service = .init(name: "Bulle-" + String(UUID().uuidString.prefix(6)), type: "_bulle._tcp")
        l.newConnectionHandler = { [weak self] c in
            c.start(queue: .main)
            c.receive(minimumIncompleteLength: 1, maximumLength: 8192) { d, _, _, _ in
                c.cancel(); guard let self, let d, let m = Self.open(d, optS("msg.code")), self.seen.insert(m.id).inserted else { return }; if self.seen.count > 500 { self.seen = [m.id] }
                Toast.show("macbook.and.iphone", m.text, seconds: 20, button: "Copier") { Clipboard.shared.copy(m.text) }
            }
        }
        l.start(queue: .main); listener = l
    }
    func send(_ t: String) {
        guard Self.ready else { Toast.show("macbook", "Choisis d'abord le même code sur les deux Mac, dans les réglages des messages"); return }
        let b = NWBrowser(for: .bonjour(type: "_bulle._tcp", domain: nil), using: .tcp); browser = b; found = []; b.browseResultsChangedHandler = { [weak self] r, _ in self?.found = r }
        b.start(queue: .main); let mine = listener?.service?.name
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in guard let self else { return }; b.cancel(); var n = 0
            for r in self.found {
                if case .service(let name, _, _, _) = r.endpoint, name == mine { continue }; n += 1; let c = NWConnection(to: r.endpoint, using: .tcp)
                c.stateUpdateHandler = { s in
                    if case .ready = s, let d = Self.seal(t, optS("msg.code")) {
                        c.send(content: d, completion: .contentProcessed { _ in DispatchQueue.main.asyncAfter(deadline: .now() + 1) { c.cancel() } })
                    }
                }; c.start(queue: .main); DispatchQueue.main.asyncAfter(deadline: .now() + 8) { c.cancel() }
            }
            Toast.show("macbook", n == 0 ? "Aucun autre Mac avec Bulle sur ce réseau" : "Envoyé à \(n) Mac", seconds: 4) }
    }
}
var messageCommands: [Command] {
    [
        cmd("Historique des messages de Bulle", "clock.arrow.circlepath", "notifications passées manqué") { Msg.history() },
        cmd("Notifications par app", "app.badge", "compter pastilles") { Msg.counts() }, cmd("Résumé des pastilles", "tray.full", "notifications") { Msg.digest() },
        cmd("Vigilance météo", "cloud.bolt.rain", "alerte orage") { Msg.vigilance(ask: true) }, cmd("Dernier match de mon équipe", "sportscourt", "score foot résultat") { Msg.score(ask: true) },
        cmd("Suivre mes colis", "shippingbox", "livraison numéro") { Msg.parcels() },
     cmd("Mises à jour de mes apps", "arrow.down.app", "version nouvelle") { Updates.shared.look() },
     cmd("Écrire à mon autre Mac…", "macbook", "message réseau local") { if let t = Ask.text("Message pour l'autre Mac", "Il s'affiche dans sa pastille.", "") { Lan.shared.send(t) } },
        cmd("Écrire à mon iPhone…", "iphone", "notification raccourci") {
            let n = optS("msg.phone")
            if n.isEmpty {
                Toast.show("iphone", "Indique d'abord le raccourci à utiliser, dans les réglages des messages")
            } else if let t = Ask.text("Message pour l'iPhone", "Passe par ton raccourci « \(n) ».", "") {
                Console.shortcut(n, t)
            }
        }
    ]
}
