import AppKit
import EventKit
import SwiftUI

/// Prochain événement des 24 prochaines heures.
final class Agenda: ObservableObject {
    static let shared = Agenda()
    struct Next: Equatable { let title: String; let start: Date; var link: URL?; var place: String?; var color: Color? }
    struct Item: Identifiable { let id: String; let title: String; let time: String; let color: Color; let past: Bool; let link: URL? }
    @Published var next: Next?
    @Published var today: [Item] = []
    @Published var reminders: [EKReminder] = []
    /// Ouvert à son premier usage : le dock n'attend pas le calendrier de macOS pour se dessiner.
    lazy var store = EKEventStore()

    func start() {
        NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: store, queue: .main) { [weak self] _ in self?.refresh() }
        if Prefs.shared.agenda, EKEventStore.authorizationStatus(for: .event) == .notDetermined { ask() } else { refresh() }
    }

    func ask() {
        #if DEBUG       // mesure du démarrage : ni question de macOS, ni effet hors de Bulle
        if Unseen.on { return }
        #endif
        guard EKEventStore.authorizationStatus(for: .event) == .notDetermined else {
            Run.settings("com.apple.preference.security?Privacy_Calendars")
            return
        }
        store.requestFullAccessToEvents { _, _ in DispatchQueue.main.async { self.refresh() } }
    }

    /// Appelé chaque minute : un événement reste affiché 10 min après son début.
    func refresh() {
        guard Prefs.shared.agenda, EKEventStore.authorizationStatus(for: .event) == .fullAccess else { if next != nil { next = nil }; return }
        let now = Date()
        let events = events(now, now.addingTimeInterval(86_400))
        let e = events.filter { !$0.isAllDay && $0.status != .canceled && $0.startDate > now.addingTimeInterval(-600) }
            .min { $0.startDate < $1.startDate }
        let new = e.map { Next(title: $0.title ?? "Événement", start: $0.startDate, link: Self.link($0), place: $0.location?.nilIfEmpty, color: Color(nsColor: $0.calendar?.color ?? .systemBlue)) }
        if new != next { next = new }
    }

    static func when(_ start: Date, now: Date) -> String {
        let minutes = Int((start.timeIntervalSince(now) / 60).rounded(.up))
        if minutes <= 0 { return "en cours" }
        if minutes < 60 { return "dans \(minutes) min" }
        let hour = start.formatted(.dateTime.hour().minute())
        return Calendar.current.isDate(start, inSameDayAs: now) ? "à \(hour)" : "demain à \(hour)"
    }

    /// Lien de visio trouvé dans l'adresse, le lieu ou les notes de l'événement.
    static func link(_ e: EKEvent) -> URL? {
        let text = [e.url?.absoluteString, e.location, e.notes].compactMap { $0 }.joined(separator: " ")
        let hosts = ["zoom.us/", "meet.google.com/", "teams.microsoft.com/", "teams.live.com/", "webex.com/", "bbb.", "bigbluebutton", "whereby.com/", "meet.jit.si/"]
        guard let d = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else { return nil }
        return d.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap(\.url).first { u in u.scheme == "https" && hosts.contains { u.absoluteString.contains($0) } }
    }

    /// Journée affichée dans le centre de contrôle.
    func loadDay() {
        if EKEventStore.authorizationStatus(for: .event) == .fullAccess {
            let c = Calendar.current, start = c.startOfDay(for: Date()), end = c.date(byAdding: .day, value: 1, to: start)!
            today = events(start, end).filter { $0.status != .canceled }
                .sorted { ($0.isAllDay ? 0 : 1, $0.startDate) < ($1.isAllDay ? 0 : 1, $1.startDate) }
                .map { e in
                    let f = Date.FormatStyle.dateTime.hour().minute()
                    return Item(id: (e.eventIdentifier ?? "") + e.startDate.description, title: e.title ?? "Événement", time: e.isAllDay ? "Journée" : "\(e.startDate.formatted(f)) – \(e.endDate.formatted(f))",
                                color: Color(nsColor: e.calendar?.color ?? .systemBlue), past: !e.isAllDay && e.endDate < Date(), link: Self.link(e))
                }
        }
        if remindersAllowed { loadReminders() }
    }

    /// Nombre d'événements par jour du mois.
    func load(month start: Date) -> [Int: Int] {
        guard eventsAllowed, let end = Calendar.current.date(byAdding: .month, value: 1, to: start) else { return [:] }
        return events(start, end).filter { $0.status != .canceled && $0.startDate >= start }
            .reduce(into: [:]) { $0[Calendar.current.component(.day, from: $1.startDate), default: 0] += 1 }
    }

    #if DEBUG
    private var hidden: Bool { Album.folder != nil }       // rien de personnel dans l'album d'essai
    #else
    private var hidden: Bool { false }
    #endif
    var eventsAllowed: Bool { !hidden && EKEventStore.authorizationStatus(for: .event) == .fullAccess }
    var remindersAllowed: Bool { !hidden && EKEventStore.authorizationStatus(for: .reminder) == .fullAccess }

    func askReminders() {
        guard EKEventStore.authorizationStatus(for: .reminder) == .notDetermined else { Run.settings("com.apple.preference.security?Privacy_Reminders"); return }
        store.requestFullAccessToReminders { _, _ in DispatchQueue.main.async { self.loadReminders() } }
    }

    /// Rappels en retard et du jour.
    private func loadReminders() {
        let end = Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: Date()))
        store.fetchReminders(matching: store.predicateForIncompleteReminders(withDueDateStarting: nil, ending: end, calendars: nil)) { list in
            DispatchQueue.main.async { self.reminders = Array((list ?? []).prefix(20)) }
        }
    }

    func complete(_ r: EKReminder) {
        r.isCompleted = true
        do { try store.save(r, commit: true); withAnimation(Motion.spring(0.3)) { reminders.removeAll { $0.calendarItemIdentifier == r.calendarItemIdentifier } } }
        catch { r.isCompleted = false; Toast.show("xmark.octagon", "Rappel non modifié") }
    }

    struct Hit { let id, title, detail: String; let done: Bool; let date: Date? }
    /// Événements d'un trimestre passé à un an, et rappels ouverts.
    func find(_ q: String) -> [Hit] {
        var out: [Hit] = []
        if eventsAllowed {
            let now = Date(), l = store.events(matching: store.predicateForEvents(withStart: now.addingTimeInterval(-90 * 86400), end: now.addingTimeInterval(365 * 86400), calendars: nil))
            out = l.filter { LauncherModel.fold($0.title ?? "").contains(q) }.sorted { abs($0.startDate.timeIntervalSince(now)) < abs($1.startDate.timeIntervalSince(now)) }.prefix(5).map {
                Hit(
                    id: ($0.eventIdentifier ?? "") + "\($0.startDate.timeIntervalSince1970)", title: $0.title ?? "",
                    detail: $0.startDate.formatted(date: .abbreviated, time: $0.isAllDay ? .omitted : .shortened), done: false, date: $0.startDate)
            }
        }
        return out + reminders.filter { LauncherModel.fold($0.title ?? "").contains(q) }.prefix(3).map { Hit(id: $0.calendarItemIdentifier, title: $0.title ?? "", detail: "Rappel", done: true, date: nil) }
    }
    /// Ajoute un événement au calendrier par défaut.
    @discardableResult func create(_ title: String, _ start: Date, minutes: Int, allDay: Bool = false, calendar: String = "", alarm: Int? = nil, place: String = "") -> Bool {
        guard eventsAllowed else { ask(); return false }
        let e = EKEvent(eventStore: store)
        e.title = title; e.startDate = start; e.endDate = start.addingTimeInterval(Double(minutes) * 60); e.isAllDay = allDay
        e.calendar = store.calendars(for: .event).first { $0.title == calendar && $0.allowsContentModifications } ?? store.defaultCalendarForNewEvents
        if !place.isEmpty { e.location = place }
        if let alarm { e.addAlarm(EKAlarm(relativeOffset: -Double(alarm) * 60)) }
        do { try store.save(e, span: .thisEvent); Toast.show("calendar.badge.plus", "« \(title) » ajouté le \(start.formatted(date: .abbreviated, time: allDay ? .omitted : .shortened))", seconds: 4); return true }
        catch { Toast.show("calendar.badge.exclamationmark", "Le calendrier a refusé cet événement"); return false }
    }

    func open() { NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Calendar.app")) }
}
