import AppKit
import EventKit
import SwiftUI

// Tâches, projets, Gantt, placement automatique et vue du jour.

let taskOptions = OptGroup(name: "Tâches", symbol: "checkmark.circle", list: [
    num("task.chunk", "Séance la plus longue", "Une tâche plus longue est coupée en plusieurs séances.", 90, 30...240, 15, "min"),
    num("task.rest", "Pause entre deux séances", "", 10, 0...60, 5, "min"),
    num("task.length", "Durée d'une tâche sans durée", "", 60, 15...480, 15, "min"),
    num("task.perDay", "Heures de travail par jour, pour le Gantt", "", 4, 1...10, 1, "h"),
    field("task.calendar", "Calendrier où placer les séances", "Vide : le calendrier par défaut."),
    tog("task.weekend", "Placer aussi le week-end"),
])

struct Slot: Codable, Equatable { var start = 0.0, end = 0.0, event = "" }
struct Todo: Codable, Equatable, Identifiable {
    var id = UUID(), title = "", project = "", level = 0, minutes = 0, start = 0.0, due = 0.0, done = 0.0, after: [UUID] = [], slots: [Slot] = [], made = Date().timeIntervalSince1970
    static let levels = [(-1, "Basse"), (0, "Normale"), (1, "Haute"), (2, "Urgente")]
    var length: Int { minutes > 0 ? minutes : optI("task.length") }
    var late: Bool { done == 0 && due > 0 && due < Date().timeIntervalSince1970 }

    /// « Rapport thermique vendredi 17h pendant 2h30 !! #Stage » : titre, échéance, durée, priorité, projet.
    static func parse(_ raw: String, now: Date = Date()) -> Todo {
        var t = Todo(), s = " " + raw + " "
        if let m = s.firstMatch(of: /\s#([^\s#]+)/) { t.project = String(m.1).replacingOccurrences(of: "_", with: " "); s.removeSubrange(m.range) }
        if let m = s.firstMatch(of: /\s(!{1,2})(?=\s)/) { t.level = m.1.count; s.removeSubrange(m.range) }
        if let m = s.firstMatch(of: /(?i)\s(?:pendant|durée|duree)\s+(\d{1,4})\s*h\s*(\d{2})?(?=\s)/), let h = Int(m.1) { t.minutes = h * 60 + (m.2.flatMap { Int($0) } ?? 0); s.removeSubrange(m.range) }
        else if let m = s.firstMatch(of: /(?i)\s(?:pendant\s+)?(\d{1,5})\s*min(?:utes?)?(?=\s)/), let n = Int(m.1) { t.minutes = n; s.removeSubrange(m.range) }
        s = s.replacing(/\s+/, with: " ").trimmingCharacters(in: .whitespaces)
        if let p = Phrase.parse(s, now: now), !p.title.isEmpty { t.title = p.title; t.due = (p.allDay ? Calendar.current.date(bySettingHour: 23, minute: 59, second: 0, of: p.start)! : p.start).timeIntervalSince1970 } else { t.title = s }
        t.title = t.title.replacing(/(?i)\s+(pour|avant)$/, with: "")
        return t
    }
}

final class Todos: Stored<Todo> {
    static let shared = Todos("taches", like: Todo())
    static let hues: [Color] = [.blue, .orange, .green, .purple, .pink, .teal, .yellow, .indigo]
    var projects: [String] { Array(Set(list.map(\.project))).sorted { $0.isEmpty ? false : $1.isEmpty ? true : $0 < $1 } }
    static func hue(_ p: String) -> Color { p.isEmpty ? .gray : hues[(shared.projects.firstIndex(of: p) ?? 0) % hues.count] }
    func add(_ s: String) { let t = Todo.parse(s); if !t.title.isEmpty { list.append(t) } }
    func edit(_ id: UUID, _ f: (inout Todo) -> Void) { if let i = list.firstIndex(where: { $0.id == id }) { f(&list[i]) } }
    func toggle(_ id: UUID) { edit(id) { $0.done = $0.done > 0 ? 0 : Date().timeIntervalSince1970 } }
    func remove(_ id: UUID) { list.removeAll { $0.id == id }; for i in list.indices { list[i].after.removeAll { $0 == id } } }
    /// Une tâche ne peut pas attendre une tâche qui l'attend déjà.
    static func loops(_ l: [Todo], _ from: UUID, to: UUID) -> Bool {
        var seen: Set<UUID> = [], stack = [to]
        while let x = stack.popLast() { if x == from { return true }; if seen.insert(x).inserted { stack += l.first { $0.id == x }?.after ?? [] } }
        return false
    }

    // MARK: Placement

    struct Piece: Equatable { let task: UUID; let start, end: Date }
    struct Plan: Equatable { var pieces: [Piece] = [], late: [UUID] = [], left: [UUID] = [] }
    /// Remplit les trous du calendrier : d'abord ce qui presse, jamais avant une tâche attendue, par séances courtes.
    static func place(_ l: [Todo], _ gaps: [(Date, Date)], chunk: Int, rest: Int) -> Plan {
        var out = Plan(), need: [UUID: Double] = [:], free: [UUID: Date] = [:]; let open = l.filter { $0.done == 0 }
        for t in open {
            let kept = t.slots.reduce(0) { $0 + max(0, $1.end - $1.start) }; need[t.id] = max(0, Double(t.length) * 60 - kept)
            if need[t.id] == 0, let e = t.slots.map(\.end).max() { free[t.id] = Date(timeIntervalSince1970: e) }
        }
        let known = Set(open.map(\.id))
        func ready(_ t: Todo, _ at: Date) -> Bool { t.start <= at.timeIntervalSince1970 && t.after.allSatisfy { !known.contains($0) || free[$0].map { $0 <= at } == true } }
        func weight(_ t: Todo, _ at: Date) -> Double { (t.due > 0 ? (t.due - at.timeIntervalSince1970) / 86_400 : 30) - Double(t.level) * 3 }
        for (a, b) in gaps.sorted(by: { $0.0 < $1.0 }) {
            var at = a
            while b.timeIntervalSince(at) >= 15 * 60 {
                let now = at, l = open.filter { need[$0.id]! > 0 && ready($0, now) }
                guard let t = l.min(by: { (weight($0, now), $0.made) < (weight($1, now), $1.made) }) else {
                    // Rien de prêt : on saute au prochain moment où une tâche se libère.
                    guard let n = open.filter({ need[$0.id]! > 0 }).flatMap({ t in [Date(timeIntervalSince1970: t.start)] + t.after.compactMap { free[$0] } }).filter({ $0 > now }).min(), n < b else { break }; at = n; continue
                }
                let len = min(need[t.id]!, Double(chunk) * 60, b.timeIntervalSince(at)), end = at.addingTimeInterval(len)
                out.pieces.append(Piece(task: t.id, start: at, end: end)); need[t.id]! -= len
                if need[t.id]! < 1 { need[t.id] = 0; free[t.id] = end; if t.due > 0, end.timeIntervalSince1970 > t.due { out.late.append(t.id) } }
                at = end.addingTimeInterval(Double(rest) * 60)
            }
        }
        out.left = open.filter { need[$0.id]! > 0 }.map(\.id); return out
    }
    /// Trous des quatorze prochains jours, sans marcher sur les séances déjà placées.
    func gaps() -> [(Date, Date)] {
        let busy = list.flatMap(\.slots).filter { $0.event.isEmpty }.map { (Date(timeIntervalSince1970: $0.start), Date(timeIntervalSince1970: $0.end)) }
        return Agenda.shared.gaps(15, days: 14, weekend: opt("task.weekend")).flatMap { a, b in Phrase.free(busy.filter { $0.0 < b && $0.1 > a }, from: a, to: b, minutes: 15) }
    }
    func apply(_ p: Plan, calendar: Bool) {
        for x in p.pieces { edit(x.task) { t in
            var s = Slot(start: x.start.timeIntervalSince1970, end: x.end.timeIntervalSince1970)
            if calendar { s.event = Agenda.shared.put(t.title, x.start, x.end, optS("task.calendar")) ?? "" }
            t.slots.append(s)
        } }
        Toast.show("calendar.badge.checkmark", "\(p.pieces.count) séance\(p.pieces.count > 1 ? "s" : "") placée\(p.pieces.count > 1 ? "s" : "")", seconds: 4)
    }
    /// Retire les séances à venir, et seulement les événements que Bulle avait créés.
    func clear() { let now = Date().timeIntervalSince1970; for i in list.indices { for s in list[i].slots where s.start > now && !s.event.isEmpty { Agenda.shared.drop(s.event) }; list[i].slots.removeAll { $0.start > now } } }

    // MARK: Gantt

    struct Bar: Equatable { let task: UUID; let start, end: Date; let late: Bool }
    /// Début : date choisie, ou fin des tâches attendues. Fin : échéance, ou durée au rythme choisi.
    static func bars(_ l: [Todo], hours: Double, now: Date = Date()) -> [Bar] {
        let c = Calendar.current, by = Dictionary(uniqueKeysWithValues: l.map { ($0.id, $0) }); var made: [UUID: Bar] = [:]
        func bar(_ t: Todo, _ deep: Int) -> Bar {
            if let b = made[t.id] { return b }
            let wait = deep > 60 ? [] : t.after.compactMap { by[$0] }.map { bar($0, deep + 1).end }, days = max(1, Int((Double(t.length) / 60 / hours).rounded(.up)))
            var a =
                t.start > 0
                ? Date(timeIntervalSince1970: t.start)
                : t.due > 0 && wait.isEmpty ? c.date(byAdding: .day, value: 1 - days, to: Date(timeIntervalSince1970: t.due))! : Date(timeIntervalSince1970: t.made)
            a = c.startOfDay(for: a)
            if let w = wait.max(), w > a { a = w }
            let end = c.date(byAdding: .day, value: days, to: a)!, limit = t.due > 0 ? c.date(byAdding: .day, value: 1, to: c.startOfDay(for: Date(timeIntervalSince1970: t.due)))! : nil
            let b = Bar(task: t.id, start: a, end: t.start > 0 && limit.map { $0 > end } == true ? limit! : end, late: t.done == 0 && limit.map { end > $0 || $0 <= now } == true); made[t.id] = b; return b
        }
        return l.map { bar($0, 0) }
    }
}

extension Agenda {
    /// Écrit une séance et rend son repère, pour pouvoir la retirer plus tard.
    func put(_ title: String, _ a: Date, _ b: Date, _ calendar: String) -> String? {
        guard eventsAllowed else { return nil }
        let e = EKEvent(eventStore: store); e.title = title; e.startDate = a; e.endDate = b; e.notes = "Placé par Bulle"
        e.calendar = store.calendars(for: .event).first { !calendar.isEmpty && $0.title == calendar && $0.allowsContentModifications } ?? store.defaultCalendarForNewEvents
        return (try? store.save(e, span: .thisEvent)) == nil ? nil : e.eventIdentifier
    }
    func drop(_ id: String) { if eventsAllowed, let e = store.event(withIdentifier: id), e.notes == "Placé par Bulle" { try? store.remove(e, span: .thisEvent) } }
}

// MARK: - Fenêtre des tâches

struct TasksView: View {
    @ObservedObject private var b = Todos.shared
    @StateObject private var text = Box("")
    @StateObject private var tab = Box(0)
    @StateObject private var project = Box<String?>(nil)
    @StateObject private var open = Box<UUID?>(nil)
    @StateObject private var past = Box(false)
    static func show(_ tab: Int = 0) { ToolWindow.show("Tâches et projets", CGSize(width: 860, height: 620)) { TasksView(tab: Box(tab)) } }
    init(tab t: Box<Int> = Box(0)) { _tab = StateObject(wrappedValue: t) }
    private var shown: [Todo] { b.list.filter { (project.v == nil || $0.project == project.v) && (past.v || $0.done == 0) } }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                TextField("Rapport thermique vendredi pendant 2h !! #Stage", text: $text.v).textFieldStyle(.roundedBorder).onSubmit(add)
                Button("Ajouter", action: add).disabled(text.v.isEmpty)
            }
            Text("Une date, « pendant 2h » ou « 45 min », ! ou !! pour la priorité, # pour le projet.").font(.caption).foregroundStyle(.secondary)
            HStack {
                Picker("Vue", selection: $tab.v) { Text("Liste").tag(0); Text("Gantt").tag(1) }.pickerStyle(.segmented).labelsHidden().fixedSize()
                Picker("Projet", selection: $project.v) { Text("Tous les projets").tag(String?.none); ForEach(b.projects, id: \.self) { Text($0.isEmpty ? "Sans projet" : $0).tag(String?.some($0)) } }.labelsHidden().fixedSize()
                Toggle("Terminées", isOn: $past.v); Spacer()
                Button("Placer dans mon agenda…") { PlaceView.show() }.disabled(b.list.allSatisfy { $0.done > 0 })
            }
            if shown.isEmpty { Text(b.list.isEmpty ? "Écris ta première tâche au-dessus." : "Rien ici. Tout est fait.").foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity) }
            else if tab.v == 1 { GanttView(list: shown) } else { rows }
        }
    }
    private var rows: some View {
        ScrollView { LazyVStack(alignment: .leading, spacing: 6) { ForEach(b.projects.filter { p in shown.contains { $0.project == p } }, id: \.self) { p in
            let all = b.list.filter { $0.project == p }, done = all.filter { $0.done > 0 }.count
                    HStack {
                        Circle().fill(Todos.hue(p)).frame(width: 9); Text(p.isEmpty ? "Sans projet" : p).font(.headline); Text("\(done) sur \(all.count)").font(.caption).foregroundStyle(.secondary)
                        ProgressView(value: Double(done), total: Double(max(all.count, 1))).frame(width: 90).accessibilityHidden(true)
                    }.padding(.top, 8)
            ForEach(shown.filter { $0.project == p }.sorted { ($0.done > 0 ? 1 : 0, -$0.level, $0.due > 0 ? $0.due : .infinity) < ($1.done > 0 ? 1 : 0, -$1.level, $1.due > 0 ? $1.due : .infinity) }) { row($0) }
        } } }
    }
    private func row(_ t: Todo) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Button {
                    b.toggle(t.id)
                } label: {
                    Image(systemName: t.done > 0 ? "checkmark.circle.fill" : "circle").foregroundStyle(t.level == 2 ? .red : t.level == 1 ? .orange : .primary)
                }.buttonStyle(.plain).accessibilityLabel(t.done > 0 ? "Rouvrir \(t.title)" : "Terminer \(t.title)")
                Text(t.title).strikethrough(t.done > 0).lineLimit(1); Spacer()
                if !t.slots.isEmpty { Label("\(t.slots.count)", systemImage: "calendar").font(.caption).foregroundStyle(.secondary).help("Séances placées") }
                Text(Fmt.hm(t.length)).font(.caption).foregroundStyle(.secondary)
                if t.due > 0 { Text(Date(timeIntervalSince1970: t.due).formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))).font(.caption.weight(.medium)).foregroundStyle(t.late ? Color.bad : .secondary) }
                Button { open.v = open.v == t.id ? nil : t.id } label: { Image(systemName: "chevron.down").rotationEffect(.degrees(open.v == t.id ? 180 : 0)) }.buttonStyle(.plain).accessibilityLabel("Détails de \(t.title)")
            }
            if open.v == t.id { detail(t) }
        }.padding(10).tile(12)
    }
    private func bind<T>(_ id: UUID, _ k: WritableKeyPath<Todo, T>, _ first: T) -> Binding<T> { Binding(get: { b.list.first { $0.id == id }?[keyPath: k] ?? first }, set: { v in b.edit(id) { $0[keyPath: k] = v } }) }
    private func date(_ t: Todo, _ k: WritableKeyPath<Todo, Double>, _ n: String) -> some View {
        HStack {
            Toggle(
                n,
                isOn: Binding(
                    get: { t[keyPath: k] > 0 }, set: { v in b.edit(t.id) { $0[keyPath: k] = v ? Calendar.current.startOfDay(for: Date()).timeIntervalSince1970 + (k == \.due ? 86_340 : 0) : 0 } }))
            if t[keyPath: k] > 0 {
                DatePicker(
                    n, selection: Binding(get: { Date(timeIntervalSince1970: t[keyPath: k]) }, set: { v in b.edit(t.id) { $0[keyPath: k] = v.timeIntervalSince1970 } }),
                    displayedComponents: k == \.due ? [.date, .hourAndMinute] : .date
                ).labelsHidden()
            }
        }
    }
    private func detail(_ t: Todo) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack { TextField("Titre", text: bind(t.id, \.title, "")); TextField("Projet", text: bind(t.id, \.project, "")).frame(width: 150) }.textFieldStyle(.roundedBorder)
            HStack {
                Picker("Priorité", selection: bind(t.id, \.level, 0)) { ForEach(Todo.levels, id: \.0) { Text($0.1).tag($0.0) } }.fixedSize()
                Stepper("Durée : \(Fmt.hm(t.length))", value: Binding(get: { t.length }, set: { v in b.edit(t.id) { $0.minutes = v } }), in: 15...6000, step: 15)
            }
            HStack { date(t, \.start, "Pas avant le"); date(t, \.due, "Pour le") }
            HStack {
                Menu("Attend une autre tâche") {
                    ForEach(b.list.filter { $0.id != t.id && $0.done == 0 && $0.project == t.project }) { o in
                        Button((t.after.contains(o.id) ? "✓ " : "") + o.title) {
                            b.edit(t.id) {
                                if $0.after.contains(o.id) {
                                    $0.after.removeAll { $0 == o.id }
                                } else if !Todos.loops(b.list, t.id, to: o.id) {
                                    $0.after.append(o.id)
                                } else {
                                    Toast.show("arrow.triangle.2.circlepath", "Ces deux tâches s'attendraient l'une l'autre")
                                }
                            }
                        }
                    }
                }.fixedSize()
                if !t.after.isEmpty { Text(t.after.compactMap { i in b.list.first { $0.id == i }?.title }.joined(separator: ", ")).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
                Spacer(); Button("Supprimer") { let old = b.list; b.remove(t.id); Toast.show("trash", "« \(t.title) » supprimée", seconds: 8, button: "Annuler") { Todos.shared.list = old } }
            }
        }.padding(.leading, 26)
    }
    private func add() { b.add(text.v); text.v = "" }
}

struct GanttView: View {
    let list: [Todo]
    @StateObject private var drag = Box<(id: UUID, days: Int)?>(nil)
    private let row = 30.0, name = 190.0, step = 26.0, top = 34.0
    private struct Chart { var tasks: [Todo], bars: [Todos.Bar], from: Date, days: Int, place: [UUID: Int] }

    private func chart() -> Chart {
        let c = Calendar.current, today = c.startOfDay(for: Date())
        func when(_ t: Todo) -> Double { t.start > 0 ? t.start : t.due }
        let l = list.sorted { a, b in a.project != b.project ? a.project < b.project : when(a) != when(b) ? when(a) < when(b) : a.made < b.made }
        let bars = Todos.bars(l, hours: optN("task.perDay")), first = min(bars.map(\.start).min() ?? today, today), last = bars.map(\.end).max() ?? today
        let from = c.date(byAdding: .day, value: -2, to: first)!, n = c.dateComponents([.day], from: from, to: last).day ?? 0
        return Chart(tasks: l, bars: bars, from: from, days: min(max(n + 6, 24), 400), place: Dictionary(uniqueKeysWithValues: bars.enumerated().map { ($0.element.task, $0.offset) }))
    }
    private func x(_ d: Date, _ k: Chart) -> Double { d.timeIntervalSince(k.from) / 86_400 * step }
    private func middle(_ i: Int) -> Double { top + (Double(i) + 0.5) * row }

    var body: some View {
        let k = chart()
        VStack(alignment: .leading, spacing: 8) {
            ScrollView(.vertical) { HStack(alignment: .top, spacing: 0) {
                VStack(alignment: .leading, spacing: 0) { Color.clear.frame(height: top); ForEach(k.tasks) { label($0) } }.frame(width: name, alignment: .leading)
                ScrollView(.horizontal) { ZStack(alignment: .topLeading) {
                    Canvas { g, size in grid(g, size, k); links(g, k) }.frame(width: Double(k.days) * step, height: top + Double(k.tasks.count) * row).accessibilityHidden(true)
                    ForEach(Array(k.tasks.enumerated()), id: \.element.id) { i, t in bar(t, k.bars[i], i, k) }
                } }
            } }
            Text("Glisse une barre pour changer son début. En rouge : l'échéance ne tient pas.").font(.caption).foregroundStyle(.secondary)
        }
    }
    private func label(_ t: Todo) -> some View { HStack(spacing: 6) { Circle().fill(Todos.hue(t.project)).frame(width: 7); Text(t.title).lineLimit(1).strikethrough(t.done > 0) }.font(.caption).frame(height: row) }
    private func grid(_ g: GraphicsContext, _ size: CGSize, _ k: Chart) {
        let c = Calendar.current, today = c.startOfDay(for: Date())
        for i in 0..<k.days {
            let d = c.date(byAdding: .day, value: i, to: k.from)!, p = Double(i) * step, number = c.component(.day, from: d)
            if c.isDateInWeekend(d) { g.fill(Path(CGRect(x: p, y: top, width: step, height: size.height)), with: .color(.primary.opacity(0.05))) }
            g.draw(Text("\(number)").font(.caption2).foregroundStyle(d == today ? Color.accentColor : .secondary), at: CGPoint(x: p + step / 2, y: 25))
            if number == 1 || i == 0 { g.draw(Text(d.formatted(.dateTime.month(.wide))).font(.caption2.bold()), at: CGPoint(x: p + 2, y: 9), anchor: .leading) }
        }
        g.fill(Path(CGRect(x: x(Date(), k), y: top, width: 1.5, height: size.height)), with: .color(.accentColor))
    }
    private func links(_ g: GraphicsContext, _ k: Chart) {
        for (i, t) in k.tasks.enumerated() { for a in t.after {
            guard let n = k.place[a] else { continue }
            let s = CGPoint(x: x(k.bars[n].end, k), y: middle(n)), e = CGPoint(x: x(k.bars[i].start, k), y: middle(i)); var p = Path(); p.move(to: s)
            p.addCurve(to: e, control1: CGPoint(x: s.x + 14, y: s.y), control2: CGPoint(x: e.x - 14, y: e.y)); g.stroke(p, with: .color(.secondary), lineWidth: 1.2)
        } }
    }
    private func bar(_ t: Todo, _ b: Todos.Bar, _ i: Int, _ k: Chart) -> some View {
        let move = drag.v?.id == t.id ? Double(drag.v?.days ?? 0) * step : 0, a = x(b.start, k), wide = max(8, x(b.end, k) - a - 3), last = b.end.addingTimeInterval(-60)
        let said = "\(t.title), du \(b.start.formatted(.dateTime.day().month(.wide))) au \(last.formatted(.dateTime.day().month(.wide)))" + (b.late ? ", en retard sur l'échéance" : "")
        let move2 = DragGesture().onChanged { v in drag.v = (t.id, Int((v.translation.width / step).rounded())) }.onEnded { _ in
            if let d = drag.v?.days, d != 0 { Todos.shared.edit(t.id) { $0.start = Calendar.current.date(byAdding: .day, value: d, to: b.start)!.timeIntervalSince1970 } }; drag.v = nil }
        return RoundedRectangle(cornerRadius: 6).fill(b.late ? Color.red : Todos.hue(t.project)).opacity(t.done > 0 ? 0.35 : 0.85).frame(width: wide, height: row - 10).offset(x: a + move + 1, y: middle(i) - row / 2 + 5)
            .help(said).gesture(move2).accessibilityElement().accessibilityLabel(said)
    }
}

struct PlaceView: View {
    @StateObject private var plan = Box(Todos.Plan())
    @StateObject private var calendar = Box(false)
    static func show() { ToolWindow.show("Placer mes tâches", CGSize(width: 560, height: 560)) { PlaceView() } }
    var body: some View {
        let b = Todos.shared, p = plan.v, name = { (i: UUID) in b.list.first { $0.id == i }?.title ?? "" }, c = Calendar.current
        VStack(alignment: .leading, spacing: 12) {
            Text("Voici ce que Bulle propose pour les quatorze prochains jours. Rien n'est écrit avant ton accord.").foregroundStyle(.secondary)
            if !Agenda.shared.eventsAllowed { HStack { Text("Sans accès au calendrier, Bulle ne voit pas tes cours."); Button("Donner l'accès") { Agenda.shared.ask() } } }
            ScrollView { VStack(alignment: .leading, spacing: 6) {
                ForEach(Dictionary(grouping: p.pieces) { c.startOfDay(for: $0.start) }.sorted { $0.key < $1.key }, id: \.key) { d, l in
                    Text(d.formatted(.dateTime.weekday(.wide).day().month(.wide)).topped).font(.headline).padding(.top, 6)
                        ForEach(l, id: \.start) { x in
                            HStack {
                                Text("\(x.start.formatted(date: .omitted, time: .shortened)) à \(x.end.formatted(date: .omitted, time: .shortened))").monospacedDigit().foregroundStyle(.secondary)
                                Text(name(x.task)).lineLimit(1); Spacer()
                            }.padding(8).tile(10)
                        }
                }
                if p.pieces.isEmpty { Text("Aucune séance à placer.").foregroundStyle(.secondary) }
            } }
            if !p.late.isEmpty { Text("Trop tard pour l'échéance : " + p.late.map(name).joined(separator: ", ")).foregroundStyle(.orange) }
            if !p.left.isEmpty { Text("Pas assez de place pour : " + p.left.map(name).joined(separator: ", ")).foregroundStyle(.orange) }
            Toggle("Écrire aussi les séances dans Calendrier", isOn: $calendar.v).disabled(!Agenda.shared.eventsAllowed)
            HStack {
                Button("Retirer les séances à venir") {
                    Todos.shared.clear(); load()
                }; Spacer()
                Button("Placer") {
                    Todos.shared.apply(plan.v, calendar: calendar.v); ToolWindow.close("Placer mes tâches"); DayView.show()
                }.buttonStyle(.borderedProminent).disabled(p.pieces.isEmpty)
            }
        }.onAppear(perform: load)
    }
    private func load() { plan.v = Todos.place(Todos.shared.list, Todos.shared.gaps(), chunk: optI("task.chunk"), rest: optI("task.rest")) }
}

// MARK: - Vue du jour

struct DayItem: Identifiable, Equatable {
    enum Kind: Int { case event, slot, reminder, due, task }
    var id = "", kind = Kind.event, title = "", start: Date?, end: Date?, place = "", color = Color.blue, done = false
    /// Avec une heure d'abord, dans l'ordre ; ensuite la journée entière et le reste.
    static func sort(_ l: [DayItem]) -> [DayItem] { l.sorted { ($0.start ?? .distantFuture, $0.kind.rawValue, $0.title) < ($1.start ?? .distantFuture, $1.kind.rawValue, $1.title) } }
    static func own(_ todos: [Todo], _ dues: [Due], _ day: Date) -> [DayItem] {
        let c = Calendar.current, a = c.startOfDay(for: day), b = c.date(byAdding: .day, value: 1, to: a)!, r = a.timeIntervalSince1970..<b.timeIntervalSince1970, today = c.isDateInToday(day)
        return todos.flatMap { t -> [DayItem] in
            let s = t.slots.filter { r.contains($0.start) && $0.event.isEmpty }.enumerated().map {
                DayItem(
                    id: "s\(t.id)\($0.offset)", kind: .slot, title: t.title, start: Date(timeIntervalSince1970: $0.element.start), end: Date(timeIntervalSince1970: $0.element.end), place: t.project,
                    color: Todos.hue(t.project), done: t.done > 0)
            }
            let mine = t.due > 0 && (r.contains(t.due) || today && t.due < r.lowerBound && t.done == 0)
            return s + (mine ? [DayItem(id: "t\(t.id)", kind: .task, title: t.title, place: t.due < r.lowerBound ? "En retard" : t.project, color: Todos.hue(t.project), done: t.done > 0)] : [])
        }
            + dues.filter { r.contains($0.date.timeIntervalSince1970) || today && $0.progress < 1 && $0.date < a }.map {
                DayItem(id: "r\($0.id)", kind: .due, title: $0.title, place: ($0.date < a ? "En retard. " : "") + $0.course, color: .orange, done: $0.progress >= 1)
            }
    }
}
struct DayView: View {
    @ObservedObject private var agenda = Agenda.shared
    @ObservedObject private var todos = Todos.shared
    @ObservedObject private var dues = Studies.shared.dues
    @StateObject private var day = Box(Calendar.current.startOfDay(for: Date()))
    static func show() { Agenda.shared.loadDay(); ToolWindow.show("Ma journée", CGSize(width: 560, height: 640)) { DayView() } }
    private var items: [DayItem] {
        let c = Calendar.current, a = day.v, b = c.date(byAdding: .day, value: 1, to: a)!
        let e =
            agenda.eventsAllowed
            ? agenda.events(a, b).filter { $0.status != .canceled }.map {
                DayItem(
                    id: ($0.eventIdentifier ?? "") + $0.startDate.description, kind: .event, title: $0.title ?? "Événement", start: $0.isAllDay ? nil : $0.startDate,
                    end: $0.isAllDay ? nil : $0.endDate, place: $0.isAllDay ? "Toute la journée" : $0.location ?? "", color: Color(nsColor: $0.calendar?.color ?? .systemBlue))
            } : []
        let r = agenda.remindersAllowed ? agenda.reminders.compactMap { x -> DayItem? in
            guard let k = x.dueDateComponents, let d = c.date(from: k), d < b, d >= a || c.isDateInToday(a) else { return nil }
            return DayItem(id: "p" + x.calendarItemIdentifier, kind: .reminder, title: x.title ?? "", start: k.hour == nil || d < a ? nil : d, place: d < a ? "En retard" : "Rappel", color: .purple, done: x.isCompleted)
        } : []
        return DayItem.sort(e + r + DayItem.own(todos.list, dues.list, a))
    }
    private func hours(_ l: [DayItem]) -> Int {
        var t = 0.0; for x in l where x.kind != .reminder { if let a = x.start, let b = x.end { t += b.timeIntervalSince(a) } }
        return Int(t / 60)
    }
    private func move(_ n: Int) { day.v = Calendar.current.date(byAdding: .day, value: n, to: day.v)! }
    var body: some View {
        let l = items, timed = l.filter { $0.start != nil }, rest = l.filter { $0.start == nil }, todo = rest.filter { !$0.done }.count, busy = hours(timed)
        VStack(alignment: .leading, spacing: 12) {
            head
            Text(l.isEmpty ? "Rien de prévu." : "\(Fmt.hm(busy)) occupées, \(todo) à faire sans heure.").foregroundStyle(.secondary)
            access
            ScrollView { VStack(alignment: .leading, spacing: 6) {
                ForEach(Array(timed.enumerated()), id: \.element.id) { i, x in if first(i, timed) { now }; row(x) }
                if !rest.isEmpty { Text("Sans heure").font(.headline).padding(.top, 8); ForEach(rest) { row($0) } }
            } }
        }
    }
    /// Premier élément encore à venir : la ligne « Maintenant » passe juste avant.
    private func first(_ i: Int, _ l: [DayItem]) -> Bool {
        guard Calendar.current.isDateInToday(day.v), let s = l[i].start, s > Date() else { return false }
        return i == 0 || (l[i - 1].start ?? .distantPast) <= Date()
    }
    private var now: some View { HStack { Text("Maintenant").font(.caption.bold()); Rectangle().frame(height: 1.5) }.foregroundStyle(Color.accentColor) }
    private var head: some View {
        HStack {
            Button { move(-1) } label: { Image(systemName: "chevron.left") }.accessibilityLabel("Jour précédent")
            Text(day.v.formatted(.dateTime.weekday(.wide).day().month(.wide)).topped).font(.title3.bold())
            Button { move(1) } label: { Image(systemName: "chevron.right") }.accessibilityLabel("Jour suivant")
            if !Calendar.current.isDateInToday(day.v) { Button("Aujourd'hui") { day.v = Calendar.current.startOfDay(for: Date()) } }
            Spacer(); Button("Tâches") { TasksView.show() }
        }
    }
    @ViewBuilder private var access: some View {
        if !agenda.eventsAllowed || !agenda.remindersAllowed { HStack {
            Text("Donne accès à ton calendrier et à tes rappels pour tout voir ici.").font(.caption)
            if !agenda.eventsAllowed { Button("Calendrier") { agenda.ask() } }
            if !agenda.remindersAllowed { Button("Rappels") { agenda.askReminders() } }
        } }
    }
    private func row(_ x: DayItem) -> some View {
        HStack(spacing: 10) {
            RoundedRectangle(cornerRadius: 2).fill(x.color).frame(width: 4, height: 30)
            if let s = x.start { Text(s.formatted(date: .omitted, time: .shortened)).monospacedDigit().frame(width: 52, alignment: .leading) }
            VStack(alignment: .leading, spacing: 2) {
                Text(x.title).lineLimit(1).strikethrough(x.done)
                let more = [x.end.map { "jusqu'à \($0.formatted(date: .omitted, time: .shortened))" }, x.place.nilIfEmpty].compactMap { $0 }.joined(separator: ", ")
                if !more.isEmpty { Text(more).font(.caption).foregroundStyle(x.place.hasPrefix("En retard") ? Color.bad : .secondary).lineLimit(1) }
            }
            Spacer(); Image(systemName: ["calendar", "hammer", "checklist", "tray.and.arrow.up", "checkmark.circle"][x.kind.rawValue]).foregroundStyle(.secondary).accessibilityHidden(true)
            if x.kind == .task || x.kind == .slot, let t = Todos.shared.list.first(where: { x.id.dropFirst().hasPrefix($0.id.uuidString) }) {
                Button {
                    Todos.shared.toggle(t.id)
                } label: {
                    Image(systemName: t.done > 0 ? "checkmark.square.fill" : "square")
                }.buttonStyle(.plain).accessibilityLabel("Terminer \(x.title)")
            }
        }.padding(8).tile(12)
    }
}

var taskCommands: [Command] { [
    cmd("Tâches et projets", "checkmark.circle", "todo liste priorite") { TasksView.show() }, cmd("Diagramme de Gantt", "chart.bar.xaxis", "projet planning taches") { TasksView.show(1) },
    cmd("Ma journée", "sun.max", "agenda rappels rendus aujourd'hui") { DayView.show() }, cmd("Placer mes tâches…", "calendar.badge.plus", "creneaux automatique planifier") { PlaceView.show() },
        cmd("Nouvelle tâche…", "plus.circle", "todo ajouter") {
            if let s = Ask.text("Nouvelle tâche", "Exemple : Rapport thermique vendredi pendant 2h !! #Stage", "") {
                Todos.shared.add(s); if let t = Todos.shared.list.last { Toast.show("checkmark.circle", "« \(t.title) » ajoutée", seconds: 3) }
            }
        }
] }

extension String { /// Majuscule au premier mot seulement : « Samedi 26 décembre ».
    var topped: String { prefix(1).uppercased() + dropFirst() } }
