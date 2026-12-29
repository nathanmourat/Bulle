import AppKit
import AVFoundation
import CoreLocation
import CryptoKit
import EventKit
import LocalAuthentication
import MapKit
import SwiftUI

let planOptions = OptGroup(name: "Agenda et notes", symbol: "calendar", list: [
    rows("plan.hidden", "Calendriers à masquer", "Un nom par ligne.", then: { Agenda.shared.refresh(); Agenda.shared.loadDay() }),
    tog("plan.dot", "Couleur du calendrier devant le prochain événement", "", true),
    num("plan.alert", "Alerte plein écran avant un événement", "0 : jamais.", 0, 0...30, 1, "min avant"),
    tog("plan.travel", "Prévenir de l'heure de départ", "Calcule le trajet avec Plans quand l'événement a une adresse. Envoie ta position et cette adresse à Apple."),
    pick("plan.by", "Moyen de transport", "", ["Voiture", "À pied", "Transports en commun"]),
    field("plan.dayStart", "Début de ta journée", "Pour chercher un créneau libre.", "08:00"), field("plan.dayEnd", "Fin de ta journée", "", "19:00"),
    rows("plan.apps", "Rappels liés à une app", "App = texte. Affiché à l'ouverture de l'app."),
        num("pomo.work", "Pomodoro : travail", "", 25, 5...90, 5, "min"), num("pomo.rest", "Pomodoro : pause", "", 5, 1...30, 1, "min"),
        num("pomo.long", "Pomodoro : longue pause", "", 15, 5...60, 5, "min"), num("pomo.count", "Séances avant la longue pause", "", 4, 2...8),
    tog("pomo.focus", "Basculer Concentration avec le Pomodoro", "Utilise le raccourci choisi dans les réglages."),
    rows("pomo.sites", "Sites bloqués pendant le travail", "Un nom de site par ligne. Le navigateur se masque quand son onglet actif y est."),
    tog("pomo.dark", "Assombrir l'écran pendant la pause", "Un bouton permet de passer la pause."),
    num("plan.eyes", "Repos des yeux", "Toutes les … minutes, regarder au loin pendant 20 secondes. 0 : jamais.", 0, 0...60, 5, "min"),
    num("plan.stand", "Rappel de se lever", "0 : jamais.", 0, 0...180, 10, "min"),
    pick("timer.sound", "Son de fin de minuteur", "", ["Verre", "Ping", "Sous-marin", "Tambour", "Aucun"]),
    tog("timer.flash", "Faire clignoter l'écran à la fin d'un minuteur"),
    rows("timer.favorites", "Minuteurs favoris", "Nom = minutes.", "Thé = 4\nPâtes = 9\nSieste = 20"),
    rows("timer.chains", "Minuteurs enchaînés", "Nom = étape minutes ; étape minutes. Pratique pour un TP.", "TP = Montage 20 ; Mesures 60 ; Rangement 10"),
    rows("plan.alarms", "Réveils", "07:30 = liste de musique, ou son d'ambiance (Pluie, Vagues…). Le Mac doit être allumé et pas en veille."),
    field("note.folder", "Dossier des notes", "Des fichiers Markdown, lisibles partout. Tu peux choisir un coffre Obsidian. Vide : dossier de Bulle.", "", then: { Notebook.shared.reload() }),
    tog("note.daily", "Créer une note chaque jour"),
    tog("note.apps", "Montrer la note liée à une app quand elle s'ouvre"),
    field("plan.shop", "Liste de courses", "Nom d'une liste de Rappels, partagée ou non.", "Courses"),
])

// MARK: - Dates en langage courant

enum Phrase {
    struct Plan: Equatable { var title: String; var start: Date; var minutes: Int; var allDay: Bool }
    static let days = ["lundi": 2, "mardi": 3, "mercredi": 4, "jeudi": 5, "vendredi": 6, "samedi": 7, "dimanche": 1],
        months = ["janvier", "fevrier", "mars", "avril", "mai", "juin", "juillet", "aout", "septembre", "octobre", "novembre", "decembre"]
    /// « TD thermique jeudi 14h-16h », « dentiste demain à 9h30 », « rendu le 12 mars ».
    static func parse(_ raw: String, now: Date = Date()) -> Plan? {
        let c = Calendar.current; var words = raw.split(separator: " ").map(String.init), day: Date?, from: Int?, to: Int?, i = 0; let today = c.startOfDay(for: now)
        func clock(_ s: String) -> Int? { guard let m = s.wholeMatch(of: once(/(\d{1,2})(?:h|:)(\d{2})?/)), let h = Int(m.1), h < 24 else { return nil }; let q = m.2.flatMap { Int($0) } ?? 0; return q < 60 ? h * 60 + q : nil }
        func f(_ k: Int) -> String { k < words.count ? LauncherModel.fold(words[k]).trimmingCharacters(in: CharacterSet(charactersIn: ",.")) : "" }
        while i < words.count {
            var n = 0; let w = f(i)
            if day == nil {
                if w == "aujourd'hui" || w == "aujourd’hui" {
                    day = today; n = 1
                } else if w == "demain" {
                    day = c.date(byAdding: .day, value: 1, to: today); n = 1
                } else if w == "apres-demain" {
                    day = c.date(byAdding: .day, value: 2, to: today); n = 1
                }
                else if let d = days[w] { var k = (d - c.component(.weekday, from: now) + 7) % 7; if k == 0 { k = 7 }; n = 1; if f(i + 1) == "prochain" { n = 2 }; day = c.date(byAdding: .day, value: k, to: today) }
                else if w == "dans", let k = Int(f(i + 1)), (0...99_999).contains(k), f(i + 2).hasPrefix("jour") { day = c.date(byAdding: .day, value: k, to: today); n = 3 }
                else { let s = w == "le" ? 1 : 0
                    if let d = Int(f(i + s).replacingOccurrences(of: "1er", with: "1")), (1...31).contains(d), let m = months.firstIndex(of: f(i + s + 1)) {
                        let y = Int(f(i + s + 2)).flatMap { $0 > 2000 && $0 < 2200 ? $0 : nil }; day = date(d, m + 1, y); n = s + 2 + (y == nil ? 0 : 1)
                    }
                    else if let x = f(i + s).wholeMatch(of: once(/(\d{1,2})\/(\d{1,2})(?:\/(\d{4}))?/)), let d = Int(x.1), let m = Int(x.2) { day = date(d, m, x.3.flatMap { Int($0) }); if day != nil { n = s + 1 } }
                }
            }
            if n == 0, from == nil { let s = ["a", "de", "vers"].contains(w) ? 1 : 0
                if let r = f(i + s).firstMatch(of: once(/^(\d{1,2}(?:h|:)\d{0,2})-(\d{1,2}(?:h|:)\d{0,2})$/)), let a = clock(String(r.1)), let b = clock(String(r.2)) { from = a; to = b; n = s + 1 }
                else if let a = clock(f(i + s)) { from = a; n = s + 1; if ["a", "-"].contains(f(i + n)), let b = clock(f(i + n + 1)) { to = b; n += 2 } } }
            if n > 0 { words.removeSubrange(i..<min(i + n, words.count)) } else { i += 1 }
        }
        func date(_ d: Int, _ m: Int, _ y: Int?) -> Date? {
            guard (1...12).contains(m) else { return nil }; let base = y ?? c.component(.year, from: now)
            guard let r = c.date(from: DateComponents(year: base, month: m, day: d)), c.component(.day, from: r) == d else { return nil }
            return y == nil && r < today ? c.date(from: DateComponents(year: base + 1, month: m, day: d)) : r
        }
        guard day != nil || from != nil else { return nil }
        let title = words.joined(separator: " ").trimmingCharacters(in: .whitespaces); guard !title.isEmpty else { return nil }
        guard let from else { return Plan(title: title, start: day!, minutes: 1440, allDay: true) }
        var base = day ?? today; if day == nil, c.date(bySettingHour: from / 60, minute: from % 60, second: 0, of: base)! < now { base = c.date(byAdding: .day, value: 1, to: base)! }
        return Plan(title: title, start: c.date(bySettingHour: from / 60, minute: from % 60, second: 0, of: base)!, minutes: to.map { $0 > from ? $0 - from : $0 + 1440 - from } ?? 60, allDay: false)
    }
    /// Trous d'au moins `minutes` entre des rendez-vous, dans une journée.
    static func free(_ busy: [(Date, Date)], from: Date, to: Date, minutes: Double) -> [(Date, Date)] {
        var out: [(Date, Date)] = [], t = from
        for (a, b) in busy.sorted(by: { $0.0 < $1.0 }) { if min(a, to).timeIntervalSince(t) >= minutes * 60 { out.append((t, min(a, to))) }; t = max(t, b); if t >= to { break } }
        if to.timeIntervalSince(t) >= minutes * 60 { out.append((t, to)) }
        return out
    }
}

// MARK: - Agenda

extension Agenda {
    var calendars: [EKCalendar]? { let h = Set(optL("plan.hidden").map(LauncherModel.fold)); return h.isEmpty ? nil : store.calendars(for: .event).filter { !h.contains(LauncherModel.fold($0.title)) } }
    func events(_ a: Date, _ b: Date) -> [EKEvent] {
        guard eventsAllowed else { return [] }; if let c = calendars, c.isEmpty { return [] }
        return store.events(matching: store.predicateForEvents(withStart: a, end: b, calendars: calendars)).filter { $0.status != .canceled }
    }
    func remind(_ title: String, _ at: Date?, list: String? = nil, place: (String, CLLocation)? = nil) {
        guard remindersAllowed else { askReminders(); return }
        let r = EKReminder(eventStore: store); r.title = title
        r.calendar = list.flatMap { l in store.calendars(for: .reminder).first { LauncherModel.fold($0.title) == LauncherModel.fold(l) } } ?? store.defaultCalendarForNewReminders()
        if let at { r.dueDateComponents = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: at); r.addAlarm(EKAlarm(absoluteDate: at)) }
        if let place { let l = EKStructuredLocation(title: place.0); l.geoLocation = place.1; l.radius = 150; let a = EKAlarm(); a.structuredLocation = l; a.proximity = .enter; r.addAlarm(a) }
        do { try store.save(r, commit: true); Toast.show("checklist", "Rappel ajouté : \(title)", seconds: 3); loadDay() } catch { Toast.show("xmark.octagon", "Rappels a refusé") }
    }
    func snooze(_ r: EKReminder, _ minutes: Double = 60) {
        let d = Date().addingTimeInterval(minutes * 60); r.dueDateComponents = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: d); r.alarms?.forEach(r.removeAlarm); r.addAlarm(EKAlarm(absoluteDate: d))
        if (try? store.save(r, commit: true)) != nil { Toast.show("clock.arrow.circlepath", "Reporté à \(d.formatted(date: .omitted, time: .shortened))", seconds: 3); loadDay() }
    }
    func snoozeMenu(_ r: EKReminder) {
        let m = Pop(); for (n, v) in [("Dans 15 minutes", 15.0), ("Dans une heure", 60), ("Dans 3 heures", 180), ("Demain", 1440)] { m.add(n) { self.snooze(r, v) } }; m.line()
        m.add("Terminé") { self.complete(r) }; m.popUp()
    }
    private func hour(_ k: String, _ d: Date) -> Date { let p = optS(k).split(separator: ":").compactMap { Int($0) }; return Calendar.current.date(bySettingHour: min(p.first ?? 8, 23), minute: min(p[safe: 1] ?? 0, 59), second: 0, of: d)! }
    /// Créneaux libres des jours ouvrés à venir.
    func gaps(_ minutes: Double, days: Int = 7, weekend: Bool = false) -> [(Date, Date)] {
        let c = Calendar.current
        return (0..<days).flatMap { i -> [(Date, Date)] in
            let d = c.date(byAdding: .day, value: i, to: c.startOfDay(for: Date()))!; guard weekend || !c.isDateInWeekend(d) else { return [] }
            let a = max(hour("plan.dayStart", d), i == 0 ? Date() : .distantPast), b = hour("plan.dayEnd", d); guard a < b else { return [] }
            return Phrase.free(events(a, b).filter { !$0.isAllDay && $0.availability != .free }.map { ($0.startDate, $0.endDate) }, from: a, to: b, minutes: minutes)
        }
    }
    static func say(_ l: [(Date, Date)]) -> String {
        let c = Calendar.current, g = Dictionary(grouping: l) { c.startOfDay(for: $0.0) }, t = Date.FormatStyle.dateTime.hour().minute()
        return g.keys.sorted().map { d in d.formatted(.dateTime.weekday(.wide).day().month(.wide)).capitalized + " : " + g[d]!.map { "\($0.0.formatted(t)) à \($0.1.formatted(t))" }.joined(separator: ", ") }.joined(separator: "\n")
    }
    func showGaps() {
        guard eventsAllowed else { ask(); return }
        guard let s = Ask.text("Trouver un créneau de combien de minutes ?", "Dans les 7 prochains jours, hors week-end", "60"), let n = Double(fr: s), n > 0 else { return }
        let l = gaps(n); ToolText.show("Mes disponibilités", l.isEmpty ? "Aucun créneau de cette durée." : Self.say(l))
    }

    // Alerte plein écran et départ
    private static var warned = Set<String>(), veils: [Veil] = []
    func watch() {
        guard let n = next else { return }
        let left = n.start.timeIntervalSinceNow / 60, ahead = optN("plan.alert"), k = n.title + n.start.description
        if ahead > 0, left > 0, left <= ahead, Self.warned.insert(k).inserted {
            Self.veils = NSScreen.screens.map { s in
                let v = Veil(s.frame, clicks: true, AlertView(n: n)); v.keys = true; v.escape = Self.dismiss; v.orderFrontRegardless(); return v
            }; Self.veils.first?.makeKey()
        }
        if opt("plan.travel"), let p = n.place, n.link == nil, left > 0, left < 180, !Self.warned.contains("trajet" + k), Int(left) % 10 == 0 || left < 30 { travel(p, n, k) }
    }
    static func dismiss() { veils.forEach { $0.close() }; veils = [] }
    private func travel(_ place: String, _ n: Next, _ k: String) {
        guard !Web.blocked else { return }
        let r = MKLocalSearch.Request(); r.naturalLanguageQuery = place; Journal.note("Plans (Apple)", "temps de trajet")
        MKLocalSearch(request: r).start { x, _ in
            guard let to = x?.mapItems.first else { return }
            let q = MKDirections.Request(); q.source = .forCurrentLocation(); q.destination = to; q.transportType = [.automobile, .walking, .transit][optI("plan.by")]
            MKDirections(request: q).calculateETA { e, _ in
                guard let e else { return }
                let go = n.start.addingTimeInterval(-e.expectedTravelTime - 300)
                if go.timeIntervalSinceNow < 600, Self.warned.insert("trajet" + k).inserted {
                    Toast.show(
                        "figure.walk",
                        go < Date()
                            ? "Pars maintenant pour « \(n.title) » : \(Int(e.expectedTravelTime / 60)) min de trajet"
                            : "Départ à \(go.formatted(date: .omitted, time: .shortened)) pour « \(n.title) »", seconds: 15)
                }
            }
        }
    }
    private struct AlertView: View { let n: Next; var body: some View { ZStack { Color.black.opacity(0.82); VStack(spacing: 22) {
        Text(n.title).font(.bulle(size: 54, weight: .bold)).multilineTextAlignment(.center); Text("\(Agenda.when(n.start, now: Date()))" + (n.place.map { " · \($0)" } ?? "")).font(.title)
                    HStack(spacing: 16) {
                        if let l = n.link {
                            Button("Rejoindre") {
                                NSWorkspace.shared.open(l); Agenda.dismiss()
                            }.controlSize(.extraLarge).keyboardShortcut(.defaultAction)
                        }; Button("Fermer") { Agenda.dismiss() }.controlSize(.extraLarge).keyboardShortcut(.cancelAction)
                    }
    }.foregroundStyle(.white).padding(60) } } }
}
struct WeekView: View {
    @StateObject private var from = Box(Studies.monday)
    private let start = 7, end = 21
    static func show() { guard Agenda.shared.eventsAllowed else { Agenda.shared.ask(); return }; ToolWindow.show("Semaine", CGSize(width: 900, height: 620)) { WeekView() } }
    var body: some View {
        let c = Calendar.current, l = Agenda.shared.events(from.v, c.date(byAdding: .day, value: 7, to: from.v)!)
        VStack {
            HStack {
                Button {
                    from.v = c.date(byAdding: .day, value: -7, to: from.v)!
                } label: {
                    Image(systemName: "chevron.left")
                }.accessibilityLabel("Semaine précédente"); Text("Semaine du \(from.v.formatted(.dateTime.day().month(.wide)))").font(.headline)
                Button {
                    from.v = c.date(byAdding: .day, value: 7, to: from.v)!
                } label: {
                    Image(systemName: "chevron.right")
                }.accessibilityLabel("Semaine suivante"); Spacer(); Button("Aujourd'hui") { from.v = Studies.monday }
            }
            GeometryReader { g in
                let w = (g.size.width - 40) / 7, h = (g.size.height - 44) / CGFloat(end - start)
                ZStack(alignment: .topLeading) {
                    ForEach(start..<end, id: \.self) { x in
                        Text("\(x) h").font(.caption2).foregroundStyle(.secondary).offset(y: 40 + CGFloat(x - start) * h)
                        Rectangle().fill(.gray.opacity(0.18)).frame(height: 1).offset(x: 34, y: 46 + CGFloat(x - start) * h)
                    }
                    ForEach(0..<7, id: \.self) { i in
                        let d = c.date(byAdding: .day, value: i, to: from.v)!, mine = l.filter { !$0.isAllDay && c.isDate($0.startDate, inSameDayAs: d) }
                        VStack(spacing: 1) {
                            Text(d.formatted(.dateTime.weekday(.abbreviated).day())).font(.caption.bold()).foregroundStyle(c.isDateInToday(d) ? Color.accentColor : .primary)
                            Text(l.filter { $0.isAllDay && $0.startDate < d.addingTimeInterval(86000) && $0.endDate > d }.compactMap(\.title).joined(separator: ", ")).font(.caption2).lineLimit(1)
                        }.frame(width: w - 4).offset(x: 38 + CGFloat(i) * w)
                        ForEach(Array(mine.enumerated()), id: \.offset) { k, e in
                            let a = Double(c.component(.hour, from: e.startDate)) + Double(c.component(.minute, from: e.startDate)) / 60,
                                len = max(0.45, e.endDate.timeIntervalSince(e.startDate) / 3600), same = mine.filter { $0.startDate < e.endDate && $0.endDate > e.startDate },
                                n = CGFloat(max(1, same.count)), p = CGFloat(same.firstIndex(of: e) ?? 0)
                            VStack(alignment: .leading, spacing: 0) {
                                Text(e.title ?? "").font(.caption.bold()); if let s = e.location?.nilIfEmpty { Text(s).font(.caption2) }
                            }.lineLimit(2).padding(3).frame(width: (w - 5) / n, height: max(16, CGFloat(len) * h - 2), alignment: .topLeading).background(
                                Color(nsColor: e.calendar?.color ?? .systemBlue).opacity(0.35), in: .rect(cornerRadius: 5)
                            ).offset(x: 38 + CGFloat(i) * w + p * (w - 5) / n, y: 46 + CGFloat(max(a, Double(start)) - Double(start)) * h).help(
                                "\(e.startDate.formatted(date: .omitted, time: .shortened)) à \(e.endDate.formatted(date: .omitted, time: .shortened))")
                        }
                    }
                }
            }
        }
    }
}

// MARK: - Minuteurs

enum TimerMore {
    private static let key = "minuteursEnCours"
    struct Kept: Codable, Equatable { var label = "", end = 0.0, total = 0.0, pomodoro = false, round = 0, working = false }
    static func save(_ l: [Countdown.Item], round: Int, working: Bool) {
        if !Countdown.silent {
            UserDefaults.standard.set(
                try? JSONEncoder().encode(l.map { Kept(label: $0.label, end: $0.end.timeIntervalSince1970, total: $0.total, pomodoro: $0.pomodoro, round: round, working: working) }), forKey: key)
        }
    }
    static func restore() {
        guard let d = UserDefaults.standard.data(forKey: key), let l = try? JSONDecoder().decode([Kept].self, from: d) else { return }
        for k in l where k.end > Date().timeIntervalSince1970 { Countdown.shared.resume(k) }
    }
    static func ring() {
        let n = ["Glass", "Ping", "Submarine", "Basso", ""][optI("timer.sound")]
        if !Countdown.silent, !n.isEmpty { for k in 0..<3 { DispatchQueue.main.asyncAfter(deadline: .now() + Double(k) * 1.2) { NSSound(named: n)?.play() } } }
        if opt("timer.flash") {
            let v = NSScreen.screens.map { Veil($0.frame, Color.orange.opacity(0.35)) }
            for k in 0..<6 {
                DispatchQueue.main.asyncAfter(deadline: .now() + Double(k) * 0.5) {
                    v.forEach { k % 2 == 0 ? $0.orderFrontRegardless() : $0.orderOut(nil) }; if k == 5 { v.forEach { $0.close() } }
                }
            }
        }
    }
    /// « Montage 20 ; Mesures 60 »
    static func chain(_ s: String) -> [(String, Double)] {
        s.split(separator: ";").compactMap { x in
            let w = x.split(separator: " ").map(String.init); guard let m = w.last.flatMap({ Double(fr: $0) }), m > 0 else { return nil }
            return (w.dropLast().joined(separator: " ").nilIfEmpty ?? "Étape", min(m, 10_080))
        }
    }
    static var steps: [(String, Double)] = []
    static func run(_ s: String) { steps = chain(s); step() }
    static func step() { guard !steps.isEmpty else { return }; let s = steps.removeFirst(); Countdown.shared.start(minutes: s.1, label: s.0, step: true) }

    // Pauses
    private static var veils: [Veil] = []
    static func phase(working: Bool) {
        if opt("pomo.focus") { Focus.toggle() }
        end(); guard !working, opt("pomo.dark") else { return }
        veils = NSScreen.screens.map { let v = Veil($0.frame, clicks: true, RestView()); v.keys = true; v.escape = end; v.orderFrontRegardless(); return v }
    }
    static func end() { veils.forEach { $0.close() }; veils = [] }
    private struct RestView: View {
        @ObservedObject private var c = Countdown.shared
        var body: some View {
            ZStack {
                Color.black.opacity(0.88)
                VStack(spacing: 20) {
                    Text("Pause").font(.bulle(size: 60, weight: .bold)); if let i = c.items.first(where: \.pomodoro) { Text(c.left(i)).font(.largeTitle).monospacedDigit() }
                    Text("Lève-toi, bois un verre d'eau, regarde au loin."); Button("Passer") { TimerMore.end() }.controlSize(.large)
                }.foregroundStyle(.white)
            }
        }
    }

    private static var eyes = Date(), stand = Date(), rang = ""
    static func minute() {
        let now = Date(), idle = Saver.idle; if idle > 300 { eyes = now; stand = now }
        let e = optN("plan.eyes"), s = optN("plan.stand")
        if e > 0, now.timeIntervalSince(eyes) >= e * 60 { eyes = now; if !Stage.on { Toast.show("eye", "Regarde à plus de 6 mètres pendant 20 secondes", seconds: 20) } }
        if s > 0, now.timeIntervalSince(stand) >= s * 60 { stand = now; if !Stage.on { Toast.show("figure.stand", "Tu es assis depuis longtemps : lève-toi un peu", seconds: 9) } }
        let t = Calendar.current.dateComponents([.hour, .minute], from: now), m = (t.hour ?? 0) * 60 + (t.minute ?? 0), stamp = "\(Energy.stamp.string(from: now)) \(m)"
        if rang != stamp, let a = optPairs("plan.alarms").first(where: { Alarm.minutes($0.0) == m }) { rang = stamp; Alarm.ring(a.1) }
        if Countdown.shared.isWorking { block() }
    }
    private static let browsers = [
        "com.apple.Safari": "URL of front document", "com.google.Chrome": "URL of active tab of front window", "com.brave.Browser": "URL of active tab of front window",
        "com.microsoft.edgemac": "URL of active tab of front window", "company.thebrowser.Browser": "URL of active tab of front window"
    ]
    static func blocked(_ url: String, _ l: [String]) -> Bool {
        guard let h = URL(string: url)?.host?.lowercased() else { return false }
        return l.contains {
            let s = $0.lowercased().replacingOccurrences(of: "www.", with: ""); return h == s || h.hasSuffix("." + s)
        }
    }
    static func block() {
        let l = optL("pomo.sites"); guard !l.isEmpty, Countdown.shared.isWorking, let a = NSWorkspace.shared.frontmostApplication, let id = a.bundleIdentifier, let q = browsers[id] else { return }
        Run.script("tell application id \"\(id)\" to return \(q)") { if let u = $0?.stringValue, blocked(u, l) { a.hide(); Toast.show("hand.raised", "Site bloqué pendant le Pomodoro", seconds: 4) } }
    }
}
enum Alarm {
    static func minutes(_ s: String) -> Int? { s.trimmingCharacters(in: .whitespaces).wholeMatch(of: once(/(\d{1,2})[:h](\d{2})/)).flatMap { m in Int(m.1).flatMap { h in Int(m.2).map { h * 60 + $0 } } } }
    /// Commence doucement et monte en une minute.
    static func ring(_ what: String) {
        guard !Countdown.silent else { return }
        let goal = max(0.3, Status.shared.volume); Status.shared.setVolume(0.05)
        if Ambience.kinds.contains(what) { Ambience.shared.play(what) } else { MusicPlus.open(what) }
        for i in 1...20 { DispatchQueue.main.asyncAfter(deadline: .now() + Double(i) * 3) { if on { Status.shared.setVolume(min(goal, 0.05 + (goal - 0.05) * Float(i) / 20)) } } }
        on = true; Toast.show("alarm", "Il est \(Date().formatted(date: .omitted, time: .shortened))", seconds: 600, button: "Arrêter") { on = false; Ambience.shared.stop(); Media.shared.command("pause") }
    }
    private static var on = false
}
struct Stopwatch: View {
    @StateObject private var start = Box<Date?>(nil)
    @StateObject private var kept = Box(0.0)
    @StateObject private var laps = Box<[Double]>([])
    static func show() { ToolWindow.show("Chronomètre", CGSize(width: 340, height: 420)) { Stopwatch() } }
    static func text(_ s: Double) -> String { String(format: "%02d:%02d,%02d", Int(near: s) / 60, Int(near: s) % 60, Int(near: s * 100) % 100) }
    private func now(_ d: Date) -> Double { kept.v + (start.v.map { d.timeIntervalSince($0) } ?? 0) }
    var body: some View { VStack(spacing: 14) {
        TimelineView(.animation(minimumInterval: 0.05, paused: start.v == nil)) { t in Text(Self.text(now(max(t.date, Date())))).font(.bulle(size: 46, weight: .light)).monospacedDigit() }
            HStack {
                Button(start.v == nil ? "Démarrer" : "Arrêter") { if let s = start.v { kept.v += Date().timeIntervalSince(s); start.v = nil } else { start.v = Date() } }.keyboardShortcut(
                    .space, modifiers: [])
                Button("Tour") { laps.v.append(now(Date())) }.disabled(start.v == nil).keyboardShortcut(.return, modifiers: [])
                Button("Remettre à zéro") {
                    start.v = nil; kept.v = 0; laps.v = []
                }
            }
            List {
                ForEach(Array(laps.v.enumerated()).reversed(), id: \.offset) { i, v in
                    HStack {
                        Text("Tour \(i + 1)"); Spacer(); Text(Self.text(v - (i > 0 ? laps.v[i - 1] : 0))).monospacedDigit(); Text(Self.text(v)).monospacedDigit().foregroundStyle(.secondary)
                    }
                }
            }.scrollContentBackground(.hidden)
        Button("Copier les tours") { Clipboard.shared.copy(laps.v.map(Self.text).joined(separator: "\n")) }.disabled(laps.v.isEmpty)
    } }
}

// MARK: - Notes

final class Notebook: ObservableObject {
    static let shared = Notebook()
    struct Item: Identifiable, Equatable { let url: URL; let date: Date; var locked: Bool { url.pathExtension == "coffre" }; var title: String { url.deletingPathExtension().lastPathComponent }; var id: String { url.path } }
    @Published var items: [Item] = []
    @Published var current: URL?
    @Published var text = "" { didSet { if !loading, text != oldValue { changed() } } }
    private var loading = false, pending: DispatchWorkItem?, saved: [String: Date] = [:], opened = Set<String>()
    static var folder: URL {
        let f = NSString(string: optS("note.folder")).expandingTildeInPath; let u = f.isEmpty ? Store.folder.appending(path: "Notes") : URL(fileURLWithPath: f)
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true); return u
    }
    static func clean(_ s: String) -> String { String(s.map { "/:\\?*|\"<>".contains($0) ? "-" : $0 }).trimmingCharacters(in: CharacterSet(charactersIn: ". ")).prefix(90).description }

    func reload() {
        let l = (try? FileManager.default.contentsOfDirectory(at: Self.folder, includingPropertiesForKeys: [.contentModificationDateKey], options: .skipsHiddenFiles)) ?? []
        items = l.filter { ["md", "coffre"].contains($0.pathExtension) }.map { Item(url: $0, date: (try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast) }.sorted { $0.date > $1.date }
    }
    func matching(_ q: String) -> [Item] {
        let q = LauncherModel.fold(q)
        return q.isEmpty ? items : items.filter { LauncherModel.fold($0.title).contains(q) || !$0.locked && LauncherModel.fold((try? String(contentsOf: $0.url, encoding: .utf8)) ?? "").contains(q) }
    }
    func select(_ i: Item) {
        flush()
        func put(_ s: String) { loading = true; text = s; loading = false; current = i.url }
        if !i.locked { put((try? String(contentsOf: i.url, encoding: .utf8)) ?? ""); return }
        Self.unlock { ok in guard ok, let k = ClipVault.secret(), let d = try? Data(contentsOf: i.url), let p = ClipVault.open(d, k) else { Toast.show("lock", "Note verrouillée"); return }; put(String(decoding: p, as: UTF8.self)) }
    }
    static func unlock(_ then: @escaping (Bool) -> Void) { LAContext().evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "ouvrir une note verrouillée") { ok, _ in DispatchQueue.main.async { then(ok) } } }
    private func changed() { pending?.cancel(); let w = DispatchWorkItem { [weak self] in self?.write() }; pending = w; DispatchQueue.main.asyncAfter(deadline: .now() + 0.8, execute: w) }
    func flush() { if let p = pending { p.cancel(); write() } }
    private func write() {
        pending = nil; guard let u = current else { return }
        version(u)
        let d = Data(text.utf8)
        if u.pathExtension == "coffre" {
            guard let k = ClipVault.secret(), let s = ClipVault.seal(d, k) else { Toast.show("lock", "Note non enregistrée : la clé est introuvable"); return }; try? s.write(to: u, options: .atomic)
        } else if (try? d.write(to: u, options: .atomic)) == nil {
            Toast.show("xmark.octagon", "La note n'a pas pu être enregistrée")
        }
    }
    private static var past: URL { Store.folder.appending(path: "Versions des notes") }
    /// Une copie de l'ancienne version, au plus toutes les 10 minutes, 30 par note.
    private func version(_ u: URL) {
        guard Date().timeIntervalSince(saved[u.path] ?? .distantPast) > 600, FileManager.default.fileExists(atPath: u.path) else { return }
        saved[u.path] = Date(); let d = Self.past.appending(path: u.deletingPathExtension().lastPathComponent); try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd HH.mm.ss"; try? FileManager.default.copyItem(at: u, to: d.appending(path: f.string(from: Date()) + "." + u.pathExtension))
        let l = versions(u); for x in l.dropFirst(30) { try? FileManager.default.removeItem(at: x) }
    }
    func versions(_ u: URL) -> [URL] {
        ((try? FileManager.default.contentsOfDirectory(at: Self.past.appending(path: u.deletingPathExtension().lastPathComponent), includingPropertiesForKeys: nil)) ?? []).sorted {
            $0.lastPathComponent > $1.lastPathComponent
        }
    }

    /// Ouvre une note, ou la crée avec ce début.
    func open(titled t: String, _ start: String = "", show: Bool = true) {
        let u = Self.folder.appending(path: Self.clean(t) + ".md")
        if !FileManager.default.fileExists(atPath: u.path) { try? Data(start.utf8).write(to: u) }
        reload(); if let i = items.first(where: { $0.url.lastPathComponent == u.lastPathComponent }) { select(i) }
        if show { NotebookView.show() }
    }
    /// Ajoute une ligne sans ouvrir la note.
    func append(_ line: String, to t: String) {
        if current?.lastPathComponent == Self.clean(t) + ".md" { flush(); text += (text.hasSuffix("\n") || text.isEmpty ? "" : "\n") + line + "\n"; flush(); return }
        let u = Self.folder.appending(path: Self.clean(t) + ".md"), old = (try? String(contentsOf: u, encoding: .utf8)) ?? "# \(t)\n\n"
        if FileManager.default.fileExists(atPath: u.path), old == "# \(t)\n\n", (try? Data(contentsOf: u).count) ?? 0 > old.utf8.count { Toast.show("xmark.octagon", "Cette note est illisible : rien n'est changé"); return }
        if (try? Data((old + (old.hasSuffix("\n") ? "" : "\n") + line + "\n").utf8).write(to: u, options: .atomic)) != nil {
            Toast.show("checkmark", "Ajouté à « \(t) »", seconds: 2)
        } else {
            Toast.show("xmark.octagon", "Rien n'a pu être ajouté")
        }
    }
    func lock(_ i: Item) {
        flush(); guard let k = ClipVault.secret() else { return }
        if i.locked { Self.unlock { ok in guard ok, let d = try? Data(contentsOf: i.url), let p = ClipVault.open(d, k) else { return }; self.swap(i, p, "md") } }
        else if AskMore.confirm(
            "Verrouiller « \(i.title) » ?", "La note sera chiffrée et ne s'ouvrira qu'avec Touch ID ou ton mot de passe, sur ce Mac seulement. Ses anciennes versions vont à la corbeille.",
            ok: "Verrouiller", danger: false), let d = try? Data(contentsOf: i.url), let s = ClipVault.seal(d, k)
        {
            swap(i, s, "coffre"); try? FileManager.default.trashItem(at: Self.past.appending(path: i.title), resultingItemURL: nil)
        }
    }
    private func swap(_ i: Item, _ d: Data, _ e: String) {
        let n = i.url.deletingPathExtension().appendingPathExtension(e)
        guard !FileManager.default.fileExists(atPath: n.path), (try? d.write(to: n, options: .atomic)) != nil, (try? Data(contentsOf: n)) == d else { Toast.show("lock", "Rien n'est changé"); return }
        try? FileManager.default.removeItem(at: i.url); if current == i.url { current = nil; text = "" }; reload()
    }
    /// Lignes finissant par « = » : le résultat s'écrit derrière.
    static func compute(_ s: String) -> String {
        s.components(separatedBy: "\n").map { l in
            guard let m = l.firstMatch(of: once(/^(.*?)([^:]+)=\s*$/)), let v = Calc.answer(String(m.2).trimmingCharacters(in: .whitespaces)) else { return l }
            return l.trimmingCharacters(in: .whitespaces) + " " + v.text
        }.joined(separator: "\n")
    }
    static func toggle(_ s: String, line: Int) -> String {
        var l = s.components(separatedBy: "\n"); guard l.indices.contains(line) else { return s }
        if l[line].contains("- [ ]") { l[line] = l[line].replacingOccurrences(of: "- [ ]", with: "- [x]") } else { l[line] = l[line].replacingOccurrences(of: "- [x]", with: "- [ ]") }
        return l.joined(separator: "\n")
    }
    func daily() { let t = Energy.stamp.string(from: Date()); open(titled: t, "# \(Date().formatted(.dateTime.weekday(.wide).day().month(.wide).year()).capitalized)\n\n## À faire\n\n- [ ] \n\n## Notes\n\n") }
    private var day = ""
    func minute() {
        let t = Energy.stamp.string(from: Date())
        if opt("note.daily"), day != t {
            day = t; let u = Self.folder.appending(path: t + ".md")
            if !FileManager.default.fileExists(atPath: u.path) {
                try? Data("# \(Date().formatted(.dateTime.weekday(.wide).day().month(.wide).year()).capitalized)\n\n- [ ] \n".utf8).write(to: u); reload()
            }
        }
    }
    func activated(_ a: NSRunningApplication) {
        let n = a.localizedName ?? ""
        for (k, v) in optPairs("plan.apps") where LauncherModel.fold(k) == LauncherModel.fold(n) && opened.insert("rappel" + n).inserted { Toast.show("bell", v, seconds: 8) }
        if opt("note.apps"), opened.insert(n).inserted, FileManager.default.fileExists(atPath: Self.folder.appending(path: Self.clean("App \(n)") + ".md").path) { open(titled: "App \(n)") }
    }
    func toNotes() {
        flush(); func q(_ s: String) -> String { "\"" + s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\"" }
        let h = text.split(separator: "\n", omittingEmptySubsequences: false).map { "<div>\($0.isEmpty ? "<br>" : $0.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;"))</div>" }.joined()
        Run.script("tell application \"Notes\" to make new note with properties {body:\(q(h))}") { Toast.show($0 == nil ? "xmark" : "checkmark", $0 == nil ? "Notes a refusé" : "Copiée dans Notes", seconds: 3) }
    }
}
struct NotebookView: View {
    @ObservedObject private var n = Notebook.shared
    @StateObject private var q = Box("")
    @StateObject private var read = Box(false)
    static func show() { Notebook.shared.reload(); ToolWindow.show("Notes", CGSize(width: 760, height: 560), onClose: { Notebook.shared.flush() }) { NotebookView() } }
    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading) {
                TextField("Rechercher", text: $q.v).textFieldStyle(.roundedBorder)
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        ForEach(n.matching(q.v)) { i in
                            Button {
                                n.select(i)
                            } label: {
                                HStack {
                                    if i.locked { Image(systemName: "lock.fill").font(.caption) }
                                    VStack(alignment: .leading) {
                                        Text(i.title).lineLimit(1); Text(i.date.formatted(.relative(presentation: .named))).font(.caption2).foregroundStyle(.secondary)
                                    }; Spacer()
                                }.padding(6).background(n.current == i.url ? Color.accentColor.opacity(0.25) : .clear, in: .rect(cornerRadius: 7)).contentShape(.rect)
                            }.buttonStyle(.plain)
                        }
                    }
                }
                HStack { Button("Nouvelle") { if let t = Ask.text("Titre de la note", "", "") { n.open(titled: t, "# \(t)\n\n", show: false) } }; Button("Du jour") { n.daily() } }
            }.frame(width: 200)
            VStack(alignment: .leading) {
                if n.current != nil {
                    HStack(spacing: 6) {
                        Picker("", selection: $read.v) { Text("Écrire").tag(false); Text("Lire").tag(true) }.pickerStyle(.segmented).labelsHidden().frame(width: 130)
                        ForEach([("bold", "**gras**"), ("italic", "*italique*"), ("number", "\n## Titre\n"), ("checklist", "\n- [ ] "), ("list.bullet", "\n- ")], id: \.0) { s, t in
                            Button {
                                n.text += t
                            } label: {
                                Image(systemName: s)
                            }.help(t.trimmingCharacters(in: .whitespacesAndNewlines)).accessibilityLabel(t)
                        }
                        Button { image() } label: { Image(systemName: "photo") }.help("Ajouter une image").accessibilityLabel("Ajouter une image")
                        Button("Calculer") { n.text = Notebook.compute(n.text) }.help("Écrit le résultat des lignes finissant par =")
                        Spacer()
                        Button { more() } label: { Image(systemName: "ellipsis.circle") }.accessibilityLabel("Autres actions")
                    }
                    if read.v {
                        ScrollView { MarkdownView(text: n.text, folder: Notebook.folder) { n.text = Notebook.toggle(n.text, line: $0) }.frame(maxWidth: .infinity, alignment: .leading) }
                    } else {
                        TextEditor(text: $n.text).font(.bulle(size: 14)).scrollContentBackground(.hidden)
                    }
                } else { Text("Choisis une note ou crées-en une.").foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity) }
            }
        }
    }
    private func image() {
        guard let u = AskMore.files("Quelle image ?", many: false).first else { return }; let d = Notebook.folder.appending(path: "Images")
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true); let to = FileOps.free(d, u.lastPathComponent)
        if (try? FileManager.default.copyItem(at: u, to: to)) != nil { n.text += "\n![](Images/\(to.lastPathComponent.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? ""))\n" }
    }
    private func more() {
        guard let u = n.current, let i = n.items.first(where: { $0.url == u }) else { return }
        let m = Pop(); m.add("Copier vers l'app Notes") { n.toNotes() }; m.add("Montrer dans le Finder") { NSWorkspace.shared.activateFileViewerSelecting([u]) }
        m.add(i.locked ? "Retirer le verrou" : "Verrouiller par Touch ID…") { n.lock(i) }
        if !i.locked {
            m.sub("Versions précédentes") { s in
                let l = n.versions(u); if l.isEmpty { s.add("Aucune", enabled: false) {} }
                for v in l.prefix(20) {
                    s.add(v.deletingPathExtension().lastPathComponent) {
                        if let t = try? String(contentsOf: v, encoding: .utf8) {
                            ToolText.show("Version du \(v.deletingPathExtension().lastPathComponent)", t)
                            Toast.show("clock.arrow.circlepath", "Reprendre cette version ?", seconds: 15, button: "Reprendre") { n.text = t }
                        }
                    }
                }
            }
        }
        m.line()
        m.add("Mettre à la corbeille…") {
            if AskMore.confirm("Mettre « \(i.title) » à la corbeille ?", "", ok: "Corbeille", danger: true) {
                n.flush(); if (try? FileManager.default.trashItem(at: u, resultingItemURL: nil)) != nil { n.current = nil; n.text = ""; n.reload() }
            }
        }
        m.popUp()
    }
}
/// Titres, listes, cases à cocher et images ; le reste suit le Markdown de Swift.
struct MarkdownView: View {
    let text: String, folder: URL, check: (Int) -> Void
    var body: some View { VStack(alignment: .leading, spacing: 6) { ForEach(Array(text.components(separatedBy: "\n").enumerated()), id: \.offset) { i, l in line(i, l) } } }
    @ViewBuilder private func line(_ i: Int, _ l: String) -> some View {
        let t = l.trimmingCharacters(in: .whitespaces)
        if let m = t.firstMatch(of: once(/^(#{1,4}) (.+)/)) { Text(md(String(m.2))).font([Font.title, .title2, .title3, .headline][m.1.count - 1].bold()) }
        else if t.hasPrefix("- [ ]") || t.hasPrefix("- [x]") {
            Button {
                check(i)
            } label: {
                HStack(alignment: .top) {
                    Image(systemName: t.hasPrefix("- [x]") ? "checkmark.square.fill" : "square"); Text(md(String(t.dropFirst(5)))).strikethrough(t.hasPrefix("- [x]"))
                }
            }.buttonStyle(.plain)
        }
        else if t.hasPrefix("- ") { HStack(alignment: .top) { Text("•"); Text(md(String(t.dropFirst(2)))) } }
        else if let m = t.firstMatch(of: once(/^!\[.*\]\((.+)\)$/)), let p = String(m.1).removingPercentEncoding, !p.contains("://"), let im = SmallImage.read(folder.appending(path: p), side: 700) {
            Image(nsImage: im).resizable().scaledToFit().frame(maxHeight: 320)
        }
        else { Text(md(l)).textSelection(.enabled) }
    }
    private func md(_ s: String) -> AttributedString { (try? AttributedString(markdown: s, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(s) }
}

/// Phrases tapées dans la recherche : « événement … », « rappel … », « note … », « courses … », « journal … ».
enum PlanSearch {
    static func entries(_ head: String, _ rest: String) -> [Entry] {
        func e(_ id: String, _ n: String, _ s: String, _ d: String, _ run: @escaping () -> Void) -> Entry { SearchMore.entry(id, n, s, d, run) }
        switch head {
        case "evenement", "rdv", "agenda", "cal":
            guard let p = Phrase.parse(rest) else { return [e("plan", "Ajouter au calendrier", "calendar.badge.plus", "Exemple : rdv dentiste jeudi 14h30") {}] }
            return [
                e(
                    "plan", p.title, "calendar.badge.plus",
                    p.allDay ? "Journée du \(p.start.formatted(date: .complete, time: .omitted))" : "\(p.start.formatted(date: .complete, time: .shortened)), \(Fmt.hm(p.minutes))"
                ) { Agenda.shared.create(p.title, p.start, minutes: p.minutes, allDay: p.allDay) }
            ]
        case "rappel", "rappelle":
            let p = Phrase.parse(rest), at = p.map { $0.allDay ? Calendar.current.date(bySettingHour: 9, minute: 0, second: 0, of: $0.start)! : $0.start }
            return [
                e("rappel", p?.title ?? rest, "checklist", at.map { "Rappel \($0.formatted(date: .complete, time: .shortened))" } ?? "Rappel sans date") { Agenda.shared.remind(p?.title ?? rest, at) }
            ]
        case "note", "idee": return [e("idee", rest, "square.and.pencil", "Ajouter à la note « Idées »") { Notebook.shared.append("- \(Date().formatted(date: .numeric, time: .shortened)) : \(rest)", to: "Idées") }]
        case "tache", "todo":
            let t = Todo.parse(rest)
            return [
                e(
                    "tache", t.title, "checkmark.circle",
                    (["Ajouter aux tâches", Fmt.hm(t.length)] + (t.due > 0 ? ["pour le " + Date(timeIntervalSince1970: t.due).formatted(date: .abbreviated, time: .omitted)] : [])
                        + (t.project.isEmpty ? [] : [t.project])).joined(separator: ", ")
                ) { Todos.shared.add(rest) }
            ]
        case "courses":
            return [
                e("courses", rest, "cart", "Ajouter à la liste « \(optS("plan.shop")) » de Rappels") {
                    for x in rest.split(separator: ",") { Agenda.shared.remind(x.trimmingCharacters(in: .whitespaces), nil, list: optS("plan.shop")) }
                }
            ]
        case "journal": return [e("journal", rest, "book.closed", "Ajouter à ton journal") { Notebook.shared.append("**\(Date().formatted(date: .complete, time: .omitted))** : \(rest)", to: "Journal") }]
        default: return []
        }
    }
}
var planCommands: [Command] {
    let n = Notebook.shared
    return [cmd("Semaine", "calendar", "agenda emploi du temps vue") { WeekView.show() }, cmd("Trouver un créneau libre…", "calendar.badge.clock", "disponibilites agenda") { Agenda.shared.showGaps() },
        cmd("Copier mes disponibilités", "doc.on.doc", "creneaux agenda") {
            guard Agenda.shared.eventsAllowed else { Agenda.shared.ask(); return }; Clipboard.shared.copy(Agenda.say(Agenda.shared.gaps(60)))
            Toast.show("doc.on.doc", "Disponibilités copiées", seconds: 2)
        },
        cmd("Rappel en arrivant quelque part…", "mappin.and.ellipse", "lieu adresse") {
            guard let t = Ask.text("Quel rappel ?", "", ""), let p = Ask.text("À quelle adresse ?", "Apple Plans la cherche. L'iPhone lié au même compte t'alertera en arrivant.", "") else { return }
            let r = MKLocalSearch.Request(); r.naturalLanguageQuery = p; Journal.note("Plans (Apple)", "adresse d'un rappel")
            MKLocalSearch(request: r).start { x, _ in
                if let i = x?.mapItems.first { Agenda.shared.remind(t, nil, place: (i.name ?? p, i.location)) } else { Toast.show("mappin.slash", "Adresse introuvable") }
            }
        },
        cmd("Notes", "note.text", "markdown obsidian") { NotebookView.show() },
        cmd("Nouvelle note…", "square.and.pencil", "ecrire") { if let t = Ask.text("Titre de la note", "", "") { n.open(titled: t, "# \(t)\n\n") } },
        cmd("Note du jour", "calendar.day.timeline.left", "journal") { n.daily() },
        cmd("Noter une idée…", "lightbulb", "capture ligne rapide") {
            if let t = Ask.text("Ton idée", "Elle s'ajoute à la note « Idées »", "") { n.append("- \(Date().formatted(date: .numeric, time: .shortened)) : \(t)", to: "Idées") }
        },
        cmd("Une phrase pour aujourd'hui…", "book.closed", "journal") {
            if let t = Ask.text("Ta phrase du jour", "Elle s'ajoute à la note « Journal »", "") { n.append("**\(Date().formatted(date: .complete, time: .omitted))** : \(t)", to: "Journal") }
        },
        cmd("Note de cette app", "macwindow.badge.plus", "liee") { if let a = NSWorkspace.shared.frontmostApplication?.localizedName { n.open(titled: "App \(a)", "# \(a)\n\n") } },
        cmd("Note du prochain événement", "calendar.badge.plus", "reunion cours") {
            if let e = Agenda.shared.next {
                let t = "\(Energy.stamp.string(from: e.start)) \(e.title)"; n.open(titled: t, "# \(e.title)\n\n\(e.start.formatted(date: .complete, time: .shortened))\n\n")
            } else {
                Toast.show("calendar", "Rien de prévu dans les 24 heures")
            }
        },
     cmd("Chronomètre", "stopwatch", "tours") { Stopwatch.show() }]
    + optPairs("timer.favorites").compactMap { k, v in Double(fr: v).map { m in cmd("Minuteur « \(k) »", "timer", "\(v) min") { Countdown.shared.start(minutes: m, label: k) } } }
    + optPairs("timer.chains").map { k, v in cmd("Enchaîner « \(k) »", "timer.square", "etapes tp") { TimerMore.run(v) } }
}
