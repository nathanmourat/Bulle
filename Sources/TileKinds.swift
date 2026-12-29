import AppKit
import EventKit
import SwiftUI
import WebKit

struct Dial: View {
    var date: Date
    var body: some View {
        Canvas { c, s in
            let r = min(s.width, s.height) / 2, o = CGPoint(x: s.width / 2, y: s.height / 2), k = Calendar.current.dateComponents([.hour, .minute], from: date)
            func hand(_ a: Double, _ l: Double, _ w: Double, from: Double = 0) {
                var p = Path(); let v = CGPoint(x: sin(a), y: -cos(a)); p.move(to: CGPoint(x: o.x + v.x * r * from, y: o.y + v.y * r * from))
                p.addLine(to: CGPoint(x: o.x + v.x * r * l, y: o.y + v.y * r * l)); c.stroke(p, with: .color(Look.ink), style: .init(lineWidth: w, lineCap: .round))
            }
            for i in 0..<12 { hand(Double(i) / 6 * .pi, 0.97, i % 3 == 0 ? r * 0.05 : r * 0.025, from: 0.86) }
            let m = Double(k.minute ?? 0), h = Double((k.hour ?? 0) % 12) + m / 60
            hand(h / 6 * .pi, 0.5, r * 0.09); hand(m / 30 * .pi, 0.78, r * 0.06)
        }.accessibilityLabel(date.formatted(.dateTime.hour().minute()))
    }
}

struct AgendaTile: View {
    @ObservedObject var a = Agenda.shared
    @ObservedObject var s = Status.shared
    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(s.now.formatted(.dateTime.weekday(.wide).day().month(.wide).locale(Locale(identifier: "fr_FR")))).font(.bulle(size: 13, weight: .semibold))
            if !a.eventsAllowed { Button("Autoriser le calendrier…") { a.ask() } } else if a.today.isEmpty { Text("Rien aujourd'hui").font(.bulle(size: 12)).opacity(0.7) }
            ForEach(a.today.prefix(7)) { e in
                HStack(spacing: 7) {
                    Capsule().fill(e.color).frame(width: 3, height: 26)
                    VStack(alignment: .leading) {
                        Text(e.title).font(.bulle(size: 12, weight: .medium)).lineLimit(1); Text(e.time).font(.bulle(size: 10.5)).opacity(0.75)
                    }
                }.opacity(e.past ? 0.45 : 1)
            }
        }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).task(id: s.now) { a.loadDay() }
    }
}
struct NoteTile: View {
    var id: UUID, text: String
    var body: some View {
        TextEditor(text: Binding(get: { Widgets.shared[id]?.text ?? text }, set: { v in Widgets.shared.change(id, undo: false) { $0.text = v } })).font(.bulle(size: 14)).scrollContentBackground(
            .hidden
        ).accessibilityLabel("Note")
    }
}
struct MonthTile: View {
    @ObservedObject var s = Status.shared
    @ObservedObject var a = Agenda.shared
    var body: some View {
        let c = Weeks.calendar, start = c.dateInterval(of: .month, for: s.now)!.start, n = c.range(of: .day, in: .month, for: s.now)!.count,
            lead = (c.component(.weekday, from: start) - c.firstWeekday + 7) % 7, today = c.component(.day, from: s.now), busy = a.load(month: start)
        VStack(spacing: 6) {
            Text(s.now.formatted(.dateTime.month(.wide).year().locale(Locale(identifier: "fr_FR"))).capitalized).font(.bulle(size: 13, weight: .semibold))
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 2), count: 7), spacing: 3) {
                ForEach(0..<7, id: \.self) { Text(["D", "L", "M", "M", "J", "V", "S"][($0 + c.firstWeekday - 1) % 7]).font(.bulle(size: 10)).opacity(0.6) }
                // Identifiants distincts de ceux des sept jours : sinon la première semaine disparaît.
                ForEach(-lead..<0, id: \.self) { _ in Color.clear.frame(height: 22) }
                ForEach((1...n).map { $0 + 100 }, id: \.self) { k in
                    let d = k - 100
                    Text("\(d)").font(.bulle(size: 11, weight: d == today ? .bold : .regular)).frame(width: 23, height: 23).background(
                        d == today ? AnyShapeStyle(.bad) : AnyShapeStyle(Color.orange.opacity(min(0.75, Double(busy[d] ?? 0) * 0.18))), in: .circle
                    ).foregroundStyle(d == today ? .white : Look.ink)
                }
            }
        }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }
}
struct RemindersTile: View {
    @ObservedObject var a = Agenda.shared
    @ObservedObject var s = Status.shared
    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text("Rappels").font(.bulle(size: 13, weight: .semibold))
            if !a.remindersAllowed { Button("Autoriser les rappels…") { a.askReminders() } } else if a.reminders.isEmpty { Text("Tout est fait").font(.bulle(size: 12)).opacity(0.7) }
            ForEach(a.reminders.prefix(8), id: \.calendarItemIdentifier) { r in Button { a.complete(r) } label: { HStack { Image(systemName: "circle"); Text(r.title ?? "").lineLimit(1) }.font(.bulle(size: 12)) }.buttonStyle(.plain) }
        }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).task(id: s.now) { a.loadDay() }
    }
}
struct TimerTile: View {
    @ObservedObject var c = Countdown.shared
    var body: some View {
        VStack(spacing: 4) {
            if let i = c.items.first { Text(i.label).font(.bulle(size: 13, weight: .medium)); Text(c.left(i)).font(.bulle(size: 46, weight: .semibold, design: .rounded)).monospacedDigit().minimumScaleFactor(0.4) }
            else {
                HStack {
                    ForEach([5, 15, 25, 50], id: \.self) { m in
                        Button {
                            c.start(minutes: Double(m))
                        } label: {
                            Text("\(m)").font(.bulle(size: 15, weight: .semibold)).frame(width: 42, height: 42).tile(21)
                        }.buttonStyle(PressStyle()).accessibilityLabel("\(m) minutes")
                    }
                }
            }
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
struct BatteryTile: View {
    @ObservedObject var p = Power.shared
    @ObservedObject var b = Bluetooth.shared
    var body: some View {
        let l: [(String, String, Int)] = [("laptopcomputer", "Mac", p.percent ?? 0)] + b.devices.filter(\.connected).compactMap { d in d.battery.flatMap { $0.firstMatch(of: /(\d+)/) }.flatMap { Int($0.1) }.map { (d.symbol, d.name, $0) } }
        HStack(spacing: 14) { ForEach(l.prefix(4), id: \.1) { x in VStack(spacing: 6) {
                    ZStack {
                        Circle().stroke(Look.ink.opacity(0.18), lineWidth: 6)
                        Circle().trim(from: 0, to: Double(x.2) / 100).stroke(x.2 <= 20 ? .bad : .good, style: .init(lineWidth: 6, lineCap: .round)).rotationEffect(.degrees(-90))
                        Image(systemName: x.0).font(.bulle(size: 15))
                    }.frame(width: 52, height: 52)
            Text("\(x.2) %").font(.bulle(size: 11, weight: .semibold))
        }.accessibilityElement(children: .ignore).accessibilityLabel("\(x.1), \(x.2) %").help(x.1) } }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
struct MeterTile: View {
    var net: Bool
    @ObservedObject var m = Meter.shared
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if net {
                Text("↓ \(Net.rate(m.down.last ?? 0))").font(.bulle(size: 12, weight: .semibold)); Curve(values: m.down, color: .cyan)
                Text("↑ \(Net.rate(m.up.last ?? 0))").font(.bulle(size: 12, weight: .semibold)); Curve(values: m.up, color: .orange)
            } else {
                Text("Processeur \(Int((m.cpu.last ?? 0) * 100)) %").font(.bulle(size: 12, weight: .semibold)); Curve(values: m.cpu, top: 1)
                Text("Mémoire \(Int((m.memory.last ?? 0) * 100)) %").font(.bulle(size: 12, weight: .semibold)); Curve(values: m.memory, top: 1, color: .purple)
            }
        }.monospacedDigit()
    }
}
struct MusicTile: View {
    @ObservedObject var m = Media.shared
    var body: some View {
        HStack(spacing: 12) {
            Artwork(size: 78)
            VStack(alignment: .leading, spacing: 5) {
                Text(m.title.isEmpty ? "Rien en lecture" : m.title).font(.bulle(size: 14, weight: .semibold)).lineLimit(1); Text(m.artist).font(.bulle(size: 12)).opacity(0.75).lineLimit(1)
                Transport()
            }.frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
struct LyricsTile: View {
    @ObservedObject var m = Media.shared
    @StateObject var words = Box("")
    var body: some View {
        VStack(alignment: .leading) {
            Text(m.title.isEmpty ? "Paroles" : m.title).font(.bulle(size: 13, weight: .semibold))
            ScrollView {
                Text(words.v.isEmpty ? "L'app Musique ne donne pas de paroles pour ce morceau. Spotify n'en donne jamais aux autres apps." : words.v).font(.bulle(size: 13)).frame(
                    maxWidth: .infinity, alignment: .leading)
            }
        }
            .task(id: m.title) { words.v = ""; if m.app == "Music", !m.title.isEmpty { Run.script("tell application \"Music\" to return lyrics of current track") { words.v = $0?.stringValue ?? "" } } }
    }
}
struct CardTile: View {
    @ObservedObject var cards = Cards.shared
    @StateObject var back = Box(false)
    @StateObject var i = Box(0)
    var body: some View {
        let l = cards.due.isEmpty ? cards.list : cards.due
        if l.isEmpty { Button("Créer des fiches…") { Cards.show() } } else {
            let c = l[i.v % l.count]
            VStack(spacing: 8) {
                Button {
                    withAnimation(Motion.spring(0.35)) { back.v.toggle() }
                } label: {
                    Text(back.v ? c.back : c.front).font(.bulle(size: 15, weight: .medium)).multilineTextAlignment(.center).minimumScaleFactor(0.5).frame(maxWidth: .infinity, maxHeight: .infinity)
                }.buttonStyle(.plain)
                HStack {
                    Text(back.v ? "réponse" : c.deck).font(.bulle(size: 10)).opacity(0.6); Spacer()
                    if back.v {
                        Button("À revoir") {
                            cards.grade(c.id, false); back.v = false; i.v += 1
                        }
                        Button("Su") {
                            cards.grade(c.id, true); back.v = false; i.v += 1
                        }
                    }
                }.font(.bulle(size: 11)).buttonStyle(PressStyle())
            }
        }
    }
}
struct FolderTile: View {
    var path: String
    @ObservedObject var s = Status.shared
    var body: some View {
        let u = URL(fileURLWithPath: path), k: Set<URLResourceKey> = [.contentModificationDateKey]
        let l = ((try? FileManager.default.contentsOfDirectory(at: u, includingPropertiesForKeys: Array(k), options: .skipsHiddenFiles)) ?? []).map {
            ($0, (try? $0.resourceValues(forKeys: k).contentModificationDate) ?? .distantPast)
        }.sorted { $0.1 > $1.1 }.prefix(24).map(\.0)
        ScrollView(showsIndicators: false) { LazyVGrid(columns: [GridItem(.adaptive(minimum: 62))], spacing: 8) { ForEach(l, id: \.self) { f in
            VStack(spacing: 3) { Image(nsImage: NSWorkspace.shared.icon(forFile: f.path)).resizable().frame(width: 36, height: 36); Text(f.lastPathComponent).font(.bulle(size: 9.5)).lineLimit(2).multilineTextAlignment(.center) }
                .contentShape(.rect).onTapGesture { NSWorkspace.shared.open(f) }.onDrag { NSItemProvider(object: f as NSURL) }.accessibilityAddTraits(.isButton)
        } } }
    }
}
struct FileTile: View {
    var path: String
    @StateObject var text = Box("")
    @StateObject var watch = Box<DispatchSourceFileSystemObject?>(nil)
    var body: some View {
        ScrollView { Text(text.v.isEmpty ? "Fichier vide ou introuvable" : text.v).font(.bulle(size: 12)).frame(maxWidth: .infinity, alignment: .leading) }.onAppear(perform: start).onChange(of: path)
        { start() }.onDisappear {
            watch.v?.cancel(); watch.v = nil
        }
    }
    private func start() {
        watch.v?.cancel()
        text.v = String(((try? String(contentsOfFile: path, encoding: .utf8)) ?? "").prefix(20_000))
        let fd = Darwin.open(path, O_EVTONLY)
        guard fd >= 0 else { return }
        let s = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: [.write, .delete, .rename], queue: .main)
        s.setEventHandler { DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { start() } }       // un éditeur remplace souvent le fichier : on le rouvre
        s.setCancelHandler { Darwin.close(fd) }
        s.resume()
        watch.v = s
    }
}
struct WebTile: NSViewRepresentable {
    var url: URL, hour: Int
    final class Memory { var hour = -1; var url: URL? }
    func makeCoordinator() -> Memory { Memory() }
    func makeNSView(context: Context) -> WKWebView { let c = WKWebViewConfiguration(); c.websiteDataStore = .nonPersistent(); let v = WKWebView(frame: .zero, configuration: c); v.pageZoom = 0.7; return v }
    func updateNSView(_ v: WKWebView, context: Context) {
        let m = context.coordinator; if m.hour != hour || m.url != url { m.hour = hour; m.url = url; Journal.note("Réseau", "\(url.host() ?? "?") : page d'un widget"); v.load(URLRequest(url: url)) }
    }
}

enum GitHub {
    static func lines(_ repo: String) async -> [String]? {
        guard repo.wholeMatch(of: /[\w.-]+\/[\w.-]+/) != nil else { return ["Écris propriétaire/nom"] }
        func get(_ path: String) async -> [[String: Any]]? {
            if let u = URL(string: "https://api.github.com/repos/\(repo)/\(path)"), let j = await Web.json(u, "dépôt GitHub") as? [[String: Any]] { return j }
            guard !Web.blocked, let gh = ["/opt/homebrew/bin/gh", "/usr/local/bin/gh"].first(where: FileManager.default.isExecutableFile), let t = await Sh.text(gh, ["api", "repos/\(repo)/\(path)"]) else { return nil }
            return try? JSONSerialization.jsonObject(with: Data(t.utf8)) as? [[String: Any]]
        }
        guard let c = await get("commits?per_page=4") else { return nil }
        let i = await get("issues?state=open&per_page=4") ?? []
        return c.compactMap { (($0["commit"] as? [String: Any])?["message"] as? String)?.split(separator: "\n").first.map { "• " + $0 } }
            + (i.isEmpty ? ["Aucune tâche ouverte"] : ["Tâches ouvertes :"] + i.compactMap { ($0["title"] as? String).map { "○ " + $0 } })
    }
}

enum Disk {
    static func space(_ path: String = NSHomeDirectory()) -> (free: Double, total: Double) {
        let v = try? URL(fileURLWithPath: path).resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeAvailableCapacityKey, .volumeTotalCapacityKey])
        let a = Double(v?.volumeAvailableCapacityForImportantUsage ?? 0)
        return (a > 0 ? a : Double(v?.volumeAvailableCapacity ?? 0), Double(v?.volumeTotalCapacity ?? 0))
    }
}
