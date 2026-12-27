import AppKit
import EventKit
import Combine
import SwiftUI

final class ControlModel: ObservableObject {
    /// Ouvre le centre de contrôle sur une page, depuis la recherche.
    static var open: (Page) -> Void = { _ in }
    static let shared = ControlModel()
    enum Page { case main, wifi, bluetooth, sound, battery, agenda, timers, note, windows, system }
    @Published var pinned = false
    @Published var cursor: Int?                  // tuile choisie aux flèches
    static func detach(_ p: Page, _ name: String) {
        shared.close(); shared.load(p)
        ToolWindow.show(name, CGSize(width: 390, height: 600)) { ScrollView(showsIndicators: false) { VStack(alignment: .leading, spacing: 8) { ControlView.content(p) } } }
    }
    /// Flèches, entrée et retour arrière. Vrai si la touche a servi.
    func key(_ code: Int) -> Bool {
        if page != .main { if code == 51 || code == 123 { go(.main); return true }; return false }
        let l = CtlTiles.shared.now, n = l.count, i = cursor
        switch code {
        case 124: cursor = min((i ?? -1) + 1, n - 1)
        case 123: cursor = max((i ?? 1) - 1, 0)
        case 125: cursor = min((i ?? -4) + 4, n - 1)
        case 126: cursor = max((i ?? 4) - 4, 0)
        case 36, 49: guard let t = l[safe: i ?? -1] else { return false }
            switch t.kind { case "net": go(.wifi); case "music": Media.shared.command("playpause"); case "timer": go(.timers); case "volume", "sound": go(.sound); case "light": break
            case "deed": close(); Deed.run(t.deed); default: if let d = CtlDef.of(t.kind) { if !d.stay { close() }; d.run() } }
        default: return false
        }
        return true
    }
    @Published var shown = false
    @Published var page = Page.main { didSet { if shown { load() } } }
    var close: () -> Void = {}

    func go(_ p: Page) { withAnimation(Motion.spring(0.3)) { page = p } }

    /// Chaque page ne lit ses données que lorsqu'elle est affichée.
    func load(_ p: Page? = nil) {
        switch p ?? page {
        case .main: Status.shared.refresh(); Media.shared.query()
        case .wifi: Net.shared.scan(); Net.shared.readVPN(); Net.shared.readCurrent()
        case .bluetooth: Bluetooth.shared.refresh()
        case .sound: Sound.shared.refresh(); Sound.shared.readApps()
        case .battery: Power.shared.refresh(); Power.shared.readHealth(); Bluetooth.shared.refresh()
        case .agenda: Agenda.shared.loadDay()
        case .timers, .note, .windows, .system: break
        }
    }
}

/// Minuteurs nommés et cycle Pomodoro (25/5, longue pause toutes les 4 séances).
final class Countdown: ObservableObject {
    static let shared = Countdown()
    static var silent = false                    // les tests ne doivent réveiller personne
    struct Item: Identifiable, Equatable { let id = UUID(); var label: String; var end: Date; var total: Double; var pomodoro = false; var step = false }
    @Published var items: [Item] = [] { didSet { TimerMore.save(items, round: round, working: working) } }
    var isWorking: Bool { working && items.contains(where: \.pomodoro) }
    @Published var now = Date()
    @Published var finished: String?
    private var timer: Timer?
    private(set) var round = 0
    private var working = false

    func start(minutes: Double, label: String = "Minuteur", pomodoro: Bool = false, step: Bool = false) {
        withAnimation(Motion.spring(0.4, 0.3)) { finished = nil; items.append(Item(label: label, end: Date().addingTimeInterval(minutes * 60), total: minutes * 60, pomodoro: pomodoro, step: step)) }
        now = Date()
        run()
    }
    func resume(_ k: TimerMore.Kept) {
        round = k.round; working = k.working
        items.append(Item(label: k.label, end: Date(timeIntervalSince1970: k.end), total: k.total, pomodoro: k.pomodoro)); run()
    }
    private func run() {
        guard timer == nil else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in self?.tick() }
    }

    func startPomodoro() {
        items.removeAll(where: \.pomodoro)
        round = 1
        working = true
        start(minutes: optN("pomo.work"), label: "Travail 1/\(optI("pomo.count"))", pomodoro: true)
        if opt("pomo.focus") { Focus.toggle() }
    }

    private func tick() {
        now = Date()
        for i in items where i.end <= now {
            withAnimation(Motion.spring(0.4)) { items.removeAll { $0.id == i.id }; finished = i.label }
            TimerMore.ring()
            if i.step { TimerMore.step() }
            DispatchQueue.main.asyncAfter(deadline: .now() + 12) { withAnimation(Motion.spring(0.4)) { if self.finished == i.label { self.finished = nil } } }
            if i.pomodoro { next() }
        }
        if items.isEmpty { timer?.invalidate(); timer = nil }
    }

    private func next() {
        let done = finished
        if working {
            working = false
            start(minutes: optN(round == optI("pomo.count") ? "pomo.long" : "pomo.rest"), label: round == optI("pomo.count") ? "Longue pause" : "Pause", pomodoro: true)
        } else {
            round = round % optI("pomo.count") + 1
            working = true
            start(minutes: optN("pomo.work"), label: "Travail \(round)/\(optI("pomo.count"))", pomodoro: true)
        }
        finished = done
        if !Self.silent { TimerMore.phase(working: working) }
    }

    func cancel(_ id: UUID) { withAnimation(Motion.spring(0.4)) { items.removeAll { $0.id == id } } }
    func left(_ i: Item) -> String { Self.format(Int(max(0, i.end.timeIntervalSince(now)).rounded(.up))) }
    static func format(_ s: Int) -> String { s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60) : String(format: "%d:%02d", s / 60, s % 60) }

    /// « 12 min pâtes », « minuteur 5 », « 1h30 révisions »
    static func parse(_ s: String) -> (minutes: Double, label: String)? {
        if let m = s.wholeMatch(of: /(?i)(?:minuteur|timer)\s+(\d{1,3})(?:\s*min)?(?:\s+(.+))?/), let v = Double(m.1), v > 0 { return (v, m.2.map(String.init) ?? "Minuteur") }
        if let m = s.wholeMatch(of: /(?i)(\d{1,3})\s*min(?:utes?)?(?:\s+(?!en )(.+))?/), let v = Double(m.1), v > 0 { return (v, m.2.map(String.init) ?? "Minuteur") }
        if let m = s.wholeMatch(of: /(?i)(\d{1,2})\s*h\s*(\d{2})(?:\s+(?!en )(.+))?/), let h = Double(m.1), let v = Double(m.2) { return (h * 60 + v, m.3.map(String.init) ?? "Minuteur") }
        return nil
    }
}

struct ControlView: View {
    static let size = CGSize(width: 410, height: 720)
    @ObservedObject var model = ControlModel.shared

    @ViewBuilder static func content(_ p: ControlModel.Page) -> some View {
        switch p {
        case .main: EmptyView()
        case .wifi: WifiPage()
        case .bluetooth: BluetoothPage()
        case .sound: SoundPage()
        case .battery: BatteryPage()
        case .agenda: AgendaPage()
        case .timers: TimersPage()
        case .note: NotePage()
        case .windows: WindowsPage()
        case .system: SystemPage()
        }
    }

    var body: some View {
        Group {
            switch model.page {
            case .main: MainPage()
            case .wifi: Page("Wi-Fi") { Self.content(.wifi) }
            case .bluetooth: Page("Bluetooth") { Self.content(.bluetooth) }
            case .sound: Page("Son") { Self.content(.sound) }
            case .battery: Page("Batterie") { Self.content(.battery) }
            case .agenda: Page("Aujourd'hui") { Self.content(.agenda) }
            case .timers: Page("Minuteurs") { Self.content(.timers) }
            case .note: Page("Note rapide") { Self.content(.note) }
            case .windows: Page("Fenêtres") { Self.content(.windows) }
            case .system: Page("Système") { Self.content(.system) }
            }
        }
        .padding(18)
        .frame(width: 370)
        .background { if opt("ctl.art") { CtlArt() } }
        .overlay(alignment: .topTrailing) {
            Button {
                model.pinned.toggle()
            } label: {
                Image(systemName: model.pinned ? "pin.fill" : "pin").font(.bulle(size: 10, weight: .bold)).opacity(model.pinned ? 1 : 0.45).frame(width: 22, height: 22)
            }.buttonStyle(PressStyle()).help(model.pinned ? "Ne plus garder ouvert" : "Garder ouvert").accessibilityLabel("Garder ouvert").padding(9)
        }
        .bulleGlass(RoundedRectangle(cornerRadius: 36, style: .continuous), tint: Look.panel)
        .scaleEffect(model.shown ? 1 : 0.88, anchor: .bottomTrailing)
        .opacity(model.shown ? 1 : 0)
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
    }
}

private struct CtlArt: View {
    @ObservedObject private var m = Media.shared
    var body: some View { if let a = m.artwork { Image(nsImage: a).resizable().scaledToFill().blur(radius: 34).opacity(0.45).clipShape(RoundedRectangle(cornerRadius: 36, style: .continuous)) } }
}

/// En-tête avec retour, contenu défilant.
private struct Page<C: View>: View {
    var title: String
    var content: C
    init(_ title: String, @ViewBuilder _ content: () -> C) { self.title = title; self.content = content() }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Button { ControlModel.shared.go(.main) } label: { Image(systemName: "chevron.left").font(.bulle(size: 13, weight: .bold)).frame(width: 30, height: 30).tile(15) }
                    .buttonStyle(PressStyle()).accessibilityLabel("Retour")
                Text(title).font(.bulle(size: 17, weight: .semibold))
                Spacer()
                Button {
                    ControlModel.detach(ControlModel.shared.page, title)
                } label: {
                    Image(systemName: "macwindow").font(.bulle(size: 12)).frame(width: 30, height: 30)
                }.buttonStyle(PressStyle()).help("Ouvrir dans sa fenêtre").accessibilityLabel("Ouvrir dans sa fenêtre").padding(.trailing, 14)
            }
            ScrollView(showsIndicators: false) { VStack(alignment: .leading, spacing: 8) { content }.frame(maxWidth: .infinity, alignment: .leading) }.frame(height: 500)
        }
    }
}

private struct Row<T: View>: View {
    var symbol: String
    var title: String
    var detail: String?
    var active = false
    var action: () -> Void
    @ViewBuilder var trailing: T
    var body: some View {
        Button(action: action) {
            HStack(spacing: 11) {
                Image(systemName: symbol).font(.bulle(size: 14, weight: .semibold)).frame(width: 32, height: 32)
                    .foregroundStyle(active ? .white : Look.ink).background(active ? .blue : Look.ink.opacity(0.16), in: .circle)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.bulle(size: 13, weight: .semibold)).lineLimit(1).truncationMode(.middle)
                    if let detail { Text(detail).font(.bulle(size: 11)).opacity(0.75).lineLimit(2) }
                }
                Spacer(minLength: 4)
                trailing
            }
            .padding(.horizontal, 10).padding(.vertical, 7).tile(16)
        }
        .buttonStyle(PressStyle())
    }
}
extension Row where T == EmptyView {
    init(_ symbol: String, _ title: String, _ detail: String? = nil, active: Bool = false, _ action: @escaping () -> Void) {
        self.init(symbol: symbol, title: title, detail: detail, active: active, action: action) { EmptyView() }
    }
}

private struct Head: View {
    var text: String
    init(_ t: String) { text = t }
    var body: some View { Text(text).font(.bulle(size: 12, weight: .semibold)).opacity(0.75).padding(.top, 6).padding(.leading, 4) }
}
private func info(_ t: String) -> some View { Text(t).font(.bulle(size: 12)).opacity(0.8).fixedSize(horizontal: false, vertical: true).padding(.horizontal, 4) }

// MARK: - Page principale

private struct MainPage: View {
    @ObservedObject var model = ControlModel.shared
    @ObservedObject var status = Status.shared
    @ObservedObject var media = Media.shared
    @ObservedObject var power = Power.shared
    @ObservedObject var sound = Sound.shared
    @ObservedObject var countdown = Countdown.shared
    @ObservedObject var net = Net.shared

    @ObservedObject var tiles = CtlTiles.shared
    @ObservedObject var awake = Awake.shared
    @StateObject private var query = Box("")

    var body: some View {
        let list = tiles.now, q = LauncherModel.fold(query.v)
        VStack(spacing: 12) {
            if opt("ctl.search") { TextField("Rechercher un réglage", text: $query.v).textFieldStyle(.plain).padding(.horizontal, 12).frame(height: 34).tile(17) }
            if !q.isEmpty {
                ScrollView { VStack(spacing: 6) {
                    ForEach(Command.matching(q).prefix(8), id: \.name) { c in Row(c.symbol, c.name) { model.close(); DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: c.run) } }
                    ForEach(MacPanes.matching(q).prefix(4), id: \.id) { p in Row("gearshape", "Réglage : " + p.name) { model.close(); Run.settings(p.id) } }
                } }.frame(height: 420)
            } else {
                TileFlow {
                    ForEach(Array(list.enumerated()), id: \.element.id) { i, t in
                        tile(t).overlay { if model.cursor == i { RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Color.accentColor, lineWidth: 2.5) } }.layoutValue(
                            key: Cols.self, value: t.cols
                        ).layoutValue(key: Tall.self, value: tall(t))
                    }
                }
            }
        }
    }
    private func tall(_ t: CtlTile) -> CGFloat { switch t.kind { case "net", "music": 132; case "light", "volume", "sound": 128; case "timer": 48; default: opt("ctl.compact") ? 44 : 62 } }
    @ViewBuilder private func tile(_ t: CtlTile) -> some View {
        switch t.kind {
        case "net":
            VStack(spacing: 8) {
                big(status.wifiSymbol, "Wi-Fi", status.wifiLabel, on: status.wifiOn, toggle: status.toggleWifi) { model.go(.wifi) }
                big("bluetooth", "Bluetooth", status.bluetooth ? "Activé" : "Désactivé", on: status.bluetooth, toggle: status.toggleBluetooth) { model.go(.bluetooth) }
            }
        case "music": music
        case "timer": timer
        case "light": if let b = status.brightness { LevelSlider(value: b, symbol: "sun.max.fill") { status.setBrightness($0) } } else { Color.clear }
        case "volume": LevelSlider(value: status.muted ? 0 : status.volume, symbol: status.volumeSymbol) { status.setVolume($0) }
        case "sound":
            VStack(spacing: 8) {
                small("hifispeaker.fill", sound.outputs.first { $0.id == sound.output }?.name ?? "Son") { model.go(.sound) }
                HStack(spacing: 8) {
                    small(status.muted ? "speaker.slash.fill" : "speaker.wave.2.fill", "Muet", active: status.muted) { status.toggleMute() }
                    small(sound.micMuted ? "mic.slash.fill" : "mic.fill", "Micro", active: sound.micMuted) { sound.toggleMic() }
                }
            }
        case "deed": small(t.symbol.isEmpty ? "star.fill" : t.symbol, t.name) { model.close(); Deed.run(t.deed) }
        default:
            if let d = CtlDef.of(t.kind) {
                small(d.symbol, d.name, active: d.on()) {
                    if !d.stay { model.close() }; d.run(); if d.stay { DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { model.objectWillChange.send() } }
                }
            } else {
                Color.clear
            }
        }
    }

    /// Le rond active ou coupe, le reste ouvre la liste.
    private func big(_ symbol: String, _ title: String, _ detail: String, on: Bool, toggle: @escaping () -> Void, open: @escaping () -> Void) -> some View {
        HStack(spacing: 9) {
            Button(action: toggle) { glyph(symbol, 16).foregroundStyle(on ? .white : Look.ink).frame(width: 38, height: 38).background(on ? .blue : Look.ink.opacity(0.2), in: .circle) }
                .buttonStyle(PressStyle()).accessibilityLabel(on ? "Couper \(title)" : "Activer \(title)")
            Button(action: open) {
                HStack {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(title).font(.bulle(size: 13, weight: .semibold))
                        Text(detail).font(.bulle(size: 10.5)).opacity(0.75).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right").font(.bulle(size: 10, weight: .bold)).opacity(0.6)
                }
                .frame(maxHeight: .infinity)
            }
            .buttonStyle(PressStyle())
        }
        .padding(.horizontal, 10).frame(maxWidth: .infinity, maxHeight: .infinity).tile(20)
    }

    @ViewBuilder private func glyph(_ symbol: String, _ size: CGFloat) -> some View {
        if symbol == "bluetooth" { BluetoothGlyph().stroke(style: .init(lineWidth: 1.8, lineCap: .round, lineJoin: .round)).frame(width: size * 0.6, height: size * 1.1) }
        else { Image(systemName: symbol).font(.bulle(size: size, weight: .semibold)) }
    }

    private var music: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Artwork(size: 38)
                Spacer()
                Bars(playing: media.playing)
            }
            Text(media.title.isEmpty ? "Rien en lecture" : media.title).font(.bulle(size: 13, weight: .semibold)).lineLimit(1)
            Text(media.artist.isEmpty ? "Spotify ou Musique" : media.artist).font(.bulle(size: 11)).opacity(0.75).lineLimit(1)
            Transport().frame(maxWidth: .infinity)
        }
        .padding(12).frame(maxWidth: .infinity, maxHeight: .infinity).tile(24)
    }

    private var timer: some View {
        HStack(spacing: 7) {
            Button { model.go(.timers) } label: {
                HStack(spacing: 8) {
                    Image(systemName: "timer").font(.bulle(size: 14, weight: .semibold)).foregroundStyle(.white).frame(width: 30, height: 30).background(.orange, in: .circle)
                    if let i = countdown.items.first { Text(countdown.left(i)).font(.bulle(size: 13, weight: .semibold)).monospacedDigit() }
                }
            }
            .buttonStyle(PressStyle()).accessibilityLabel("Minuteurs")
            ForEach([5, 10, 15, 30, 60], id: \.self) { m in
                Button { countdown.start(minutes: Double(m)) } label: { Text("\(m)").font(.bulle(size: 12, weight: .semibold)).frame(maxWidth: .infinity).frame(height: 28).tile(10) }
                    .buttonStyle(PressStyle()).accessibilityLabel("Minuteur \(m) minutes")
            }
        }
        .padding(9).tile(20)
    }

    private func small(_ symbol: String, _ title: String, active: Bool = false, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 6) {
                glyph(symbol, 16).frame(height: 20)
                if !opt("ctl.compact") { Text(title).font(.bulle(size: 10, weight: .medium)).lineLimit(1).minimumScaleFactor(0.8) }
            }
            .padding(.horizontal, 4)
            .frame(maxWidth: .infinity, maxHeight: .infinity).tile(18, active: active)
        }
        .buttonStyle(PressStyle()).help(title).accessibilityLabel(title)
    }
}

// MARK: - Wi-Fi

private struct WifiPage: View {
    @ObservedObject var net = Net.shared
    @ObservedObject var status = Status.shared
    @StateObject private var asking = Box<WifiNetwork?>(nil)
    @StateObject private var password = Box("")

    var body: some View {
        Row(symbol: status.wifiSymbol, title: "Wi-Fi", detail: status.wifiLabel, active: status.wifiOn, action: status.toggleWifi) { Text(status.wifiOn ? "Couper" : "Activer").font(.bulle(size: 11, weight: .medium)).opacity(0.8) }
        if status.wifiOn {
            if !net.located {
                info("macOS ne donne le nom des réseaux qu'aux apps qui ont accès à la position. Bulle s'en sert seulement pour cette liste.")
                Row("location.fill", "Autoriser l'accès à la position…") { net.askLocation() }
            } else {
                HStack {
                    Head(net.scanning ? "Recherche des réseaux…" : "Réseaux"); Spacer()
                    Button {
                        net.scan()
                    } label: {
                        Image(systemName: "arrow.clockwise").font(.bulle(size: 12, weight: .bold))
                    }.buttonStyle(PressStyle()).accessibilityLabel("Actualiser")
                }
                ForEach(net.networks) { n in
                    Row(symbol: "wifi", title: n.ssid, detail: detail(n), active: n.current, action: { tap(n) }) {
                        if net.joining == n.ssid { ProgressView().controlSize(.small) }
                        if n.secure { Image(systemName: "lock.fill").font(.bulle(size: 11)).opacity(0.7) }
                        Image(systemName: "cellularbars", variableValue: n.rssi >= -55 ? 1 : n.rssi >= -67 ? 0.75 : n.rssi >= -75 ? 0.5 : 0.25).font(.bulle(size: 12))
                    }
                    .overlay(AltClick { NetTools.menu(n) })
                    if asking.v == n {
                        HStack {
                            SecureField("Mot de passe", text: $password.v).textFieldStyle(.plain).onSubmit(join)
                            Button("Se connecter", action: join).buttonStyle(PressStyle()).font(.bulle(size: 12, weight: .semibold)).disabled(password.v.count < 8)
                        }
                        .padding(10).tile(14)
                    }
                }
            }
        }
        Head("Connexion")
        Row(
            symbol: "arrow.up.arrow.down", title: "↓ \(Net.rate(net.down))   ↑ \(Net.rate(net.up))",
            detail: net.speedTest ?? (net.testing ? "Mesure en cours, environ 15 s…" : "Toucher pour tester la vitesse"), action: net.test
        ) { if net.testing { ProgressView().controlSize(.small) } }
        if let ip = net.ip { Row("number", ip, "Adresse IP, toucher pour copier") { Clipboard.shared.copy(ip); Toast.show("doc.on.doc", "Adresse copiée", seconds: 2) } }
        if let c = Cable.speed() { Row("cable.connector", c, "Ethernet") { NetTools.order() } }
        NetMore()
        ForEach(net.vpns, id: \.id) { v in Row("lock.shield", v.name, v.on ? "VPN connecté" : "VPN déconnecté", active: v.on) { net.toggleVPN(v.id, !v.on) } }
        Row("personalhotspot", "Partage de connexion de l'iPhone…", "S'il n'apparaît pas au-dessus, macOS le propose dans ses réglages") { ControlModel.shared.close(); Run.settings("com.apple.wifi-settings-extension") }
    }

    private func detail(_ n: WifiNetwork) -> String? {
        net.failed == n.ssid ? "Connexion impossible" : n.current ? "Connecté" : net.joining == n.ssid ? "Connexion…" : n.known ? "Réseau connu" : n.enterprise ? "Réseau d'établissement : à configurer dans macOS" : nil
    }

    private func tap(_ n: WifiNetwork) {
        if n.current { return }
        if n.enterprise && !n.known { ControlModel.shared.close(); Run.settings("com.apple.wifi-settings-extension"); return }
        if !n.secure || (n.known && net.failed != n.ssid) { net.join(n) } else { password.v = ""; asking.v = asking.v == n ? nil : n }
    }

    private func join() {
        guard let n = asking.v, password.v.count >= 8 else { return }
        net.join(n, password: password.v)
        password.v = ""
        asking.v = nil
    }
}

// MARK: - Bluetooth et son

private struct BluetoothPage: View {
    @ObservedObject var bt = Bluetooth.shared
    @ObservedObject var status = Status.shared
    @ObservedObject var prefs = Prefs.shared
    var body: some View {
        Row(symbol: "dot.radiowaves.left.and.right", title: "Bluetooth", detail: status.bluetooth ? "Activé" : "Désactivé", active: status.bluetooth, action: status.toggleBluetooth) {
            Text(status.bluetooth ? "Couper" : "Activer").font(.bulle(size: 11, weight: .medium)).opacity(0.8)
        }
        if status.bluetooth {
            Head("Appareils jumelés")
            if bt.devices.isEmpty { info("Aucun appareil jumelé.") }
            if let d = bt.devices.first(where: { $0.connected && $0.symbol.contains("airpods") && $0.battery != nil }) { AirPanel(d: d) }
            ForEach(bt.devices) { d in
                Row(symbol: d.symbol, title: d.name, detail: bt.busy.contains(d.id) ? "Un instant…" : d.connected ? d.battery ?? "Connecté" : "Toucher pour connecter", active: d.connected, action: { bt.toggle(d.id) }) {
                    if bt.busy.contains(d.id) { ProgressView().controlSize(.small) }
                    Button { prefs.favoriteDevice = prefs.favoriteDevice == d.id ? "" : d.id } label: { Image(systemName: prefs.favoriteDevice == d.id ? "star.fill" : "star").font(.bulle(size: 13)).frame(width: 26, height: 26) }
                        .buttonStyle(PressStyle()).help("Favori : \(Action.headphones.shortcut.label) pour connecter").accessibilityLabel("Appareil favori")
                }.overlay(AltClick { BTMore.menu(d) })
            }
        }
        Row("plus", "Jumeler un nouvel appareil…") { ControlModel.shared.close(); Pairing.shared.start() }
    }
}

private struct SoundPage: View {
    @ObservedObject var sound = Sound.shared
    @ObservedObject var status = Status.shared
    private let tick = Timer.publish(every: 2, on: .main, in: .common).autoconnect()
    var body: some View {
        Level(value: status.muted ? 0 : status.volume, symbol: status.volumeSymbol) { status.setVolume($0) }
        Head("Sortie")
        ForEach(sound.outputs) { d in Row(d.bluetooth ? "headphones" : "hifispeaker.fill", d.name, active: d.id == sound.output) { sound.choose(d) } }
        Head("Micro")
        ForEach(sound.inputs) { d in Row("mic.fill", d.name, active: d.id == sound.input) { sound.chooseInput(d) } }
        Row(sound.micMuted ? "mic.slash.fill" : "mic.fill", sound.micMuted ? "Réactiver le micro" : "Couper le micro", Action.mic.shortcut.label, active: sound.micMuted) { sound.toggleMic() }
        Head("Volume par app")
        if sound.apps.isEmpty { info("Les apps qui jouent du son apparaissent ici.") }
        ForEach(sound.apps, id: \.id) { a in
            HStack(spacing: 10) {
                if let i = a.icon { Image(nsImage: i).resizable().frame(width: 26, height: 26) }
                VStack(alignment: .leading, spacing: 4) {
                    Text(a.name).font(.bulle(size: 12, weight: .semibold)).lineLimit(1)
                    Level(value: sound.gains[a.id] ?? 1, symbol: nil) { sound.setGain(a.id, $0) }
                }
            }
            .padding(8).tile(16).overlay(AltClick { AppSounds.menu(a.id, a.name) })
        }
        SoundMore()
        Color.clear.frame(height: 1).onReceive(tick) { _ in sound.readApps() }
    }
}

/// Curseur horizontal.
private struct Level: View {
    var value: Float
    var symbol: String?
    var set: (Float) -> Void
    var body: some View {
        HStack(spacing: 9) {
            if let symbol { Image(systemName: symbol).frame(width: 22) }
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(Look.ink.opacity(0.18))
                    Capsule().fill(Look.ink.opacity(0.9)).frame(width: max(8, g.size.width * CGFloat(min(max(value, 0), 1))))
                }
                .contentShape(.rect)
                .gesture(DragGesture(minimumDistance: 0).onChanged { set(Float(min(max($0.location.x / g.size.width, 0), 1))) })
            }
            .frame(height: 10)
            Text("\(Int((value * 100).rounded())) %").font(.bulle(size: 11, weight: .semibold)).monospacedDigit().frame(width: 42, alignment: .trailing)
        }
        .frame(height: 22)
    }
}

// MARK: - Batterie

private struct BatteryPage: View {
    @ObservedObject var power = Power.shared
    @ObservedObject var bt = Bluetooth.shared
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text("\(power.percent ?? 0) %").font(.bulle(size: 44, weight: .semibold)).monospacedDigit().foregroundStyle(power.color == .white ? Look.ink : power.color)
            VStack(alignment: .leading) {
                Text(power.charging ? "En charge" : power.plugged ? "Branchée" : "Sur batterie").font(.bulle(size: 13, weight: .semibold))
                if let r = power.remaining { Text(opt("power.clock") ? (power.plugged ? "pleine à \(r)" : "jusqu'à \(r)") : power.plugged ? "pleine dans \(r)" : "encore \(r)").font(.bulle(size: 12)).opacity(0.8) }
            }
        }
        .padding(.horizontal, 4)
        chart
        HStack(spacing: 8) {
            stat("Puissance", "\(String(format: "%.1f", power.watts).replacingOccurrences(of: ".", with: ",")) W")
            stat("Capacité", power.health.map { $0.filter(\.isNumber) + " %" } ?? "…")
            stat("Cycles", power.cycles.map(String.init) ?? "?")
        }
        BatteryMore()
        Row("leaf.fill", "Mode économie d'énergie", power.lowPower ? "Activé" : "Désactivé : macOS demandera ton mot de passe", active: power.lowPower) { power.toggleLowPower() }
        let others = bt.devices.filter { $0.connected && $0.battery != nil }
        if !others.isEmpty { Head("Appareils") }
        ForEach(others) { d in Row(d.symbol, d.name, d.battery) {} }
        Row("gearshape.fill", "Réglages de batterie…") { ControlModel.shared.close(); Run.settings("com.apple.Battery-Settings.extension") }
    }

    private func stat(_ name: String, _ value: String) -> some View {
        VStack(spacing: 2) { Text(value).font(.bulle(size: 15, weight: .semibold)).monospacedDigit(); Text(name).font(.bulle(size: 10.5)).opacity(0.75) }
            .frame(maxWidth: .infinity).padding(.vertical, 9).tile(16)
    }

    /// Dernières 24 h ; vert pendant la charge. Un trou de plus de 20 min (Mac éteint) coupe la courbe.
    private var chart: some View {
        VStack(alignment: .leading, spacing: 4) {
            Canvas { c, size in
                let end = Date().timeIntervalSince1970, start = end - 86_400
                func point(_ s: Power.Sample) -> CGPoint { CGPoint(x: (s.t - start) / 86_400 * size.width, y: size.height * (1 - Double(s.p) / 100)) }
                for y in [0.0, 0.5, 1.0] { var l = Path(); l.move(to: CGPoint(x: 0, y: size.height * y)); l.addLine(to: CGPoint(x: size.width, y: size.height * y)); c.stroke(l, with: .color(Look.ink.opacity(0.15)), lineWidth: 0.7) }
                for (a, b) in zip(power.history, power.history.dropFirst()) where b.t - a.t < 1200 {
                    var l = Path(); l.move(to: point(a)); l.addLine(to: point(b))
                    c.stroke(l, with: .color(b.c ? .good : Look.ink), style: .init(lineWidth: 2, lineCap: .round))
                }
            }
            .frame(height: 92)
            HStack { Text("il y a 24 h"); Spacer(); Text(power.history.count < 3 ? "La courbe se remplit au fil de la journée" : "maintenant") }.font(.bulle(size: 10)).opacity(0.7)
        }
        .padding(11).tile(18)
        .accessibilityElement().accessibilityLabel("Niveau de batterie sur 24 heures")
    }
}

// MARK: - Agenda, minuteurs, note, fenêtres

private struct AgendaPage: View {
    @ObservedObject var agenda = Agenda.shared
    var body: some View {
        if !agenda.eventsAllowed { Row("calendar", "Autoriser l'accès au calendrier…") { agenda.ask() } }
        else if agenda.today.isEmpty { info("Rien de prévu aujourd'hui.") }
        ForEach(agenda.today) { e in
            HStack(spacing: 10) {
                Capsule().fill(e.color).frame(width: 4, height: 30)
                VStack(alignment: .leading, spacing: 1) { Text(e.title).font(.bulle(size: 13, weight: .semibold)).lineLimit(2); Text(e.time).font(.bulle(size: 11)).opacity(0.75) }
                Spacer(minLength: 0)
                if let l = e.link {
                    Button("Rejoindre") {
                        NSWorkspace.shared.open(l); ControlModel.shared.close()
                    }.buttonStyle(PressStyle()).font(.bulle(size: 11, weight: .semibold)).padding(.horizontal, 10).frame(height: 26).tile(13, active: true)
                }
            }
            .padding(9).tile(16).opacity(e.past ? 0.55 : 1)
        }
        Head("Rappels")
        if !agenda.remindersAllowed { Row("checklist", "Autoriser l'accès aux rappels…") { agenda.askReminders() } }
        else if agenda.reminders.isEmpty { info("Aucun rappel pour aujourd'hui.") }
        ForEach(agenda.reminders, id: \.calendarItemIdentifier) { r in Row("circle", r.title ?? "Rappel", r.calendar?.title) { agenda.complete(r) }.overlay(AltClick { agenda.snoozeMenu(r) }) }
        Row("calendar.day.timeline.left", "Semaine") { ControlModel.shared.close(); WeekView.show() }
        Row("arrow.up.right", "Ouvrir Calendrier") { ControlModel.shared.close(); agenda.open() }
    }
}

private struct TimersPage: View {
    @ObservedObject var c = Countdown.shared
    @StateObject private var label = Box("")
    var body: some View {
        ForEach(c.items) { i in
            Row(symbol: i.pomodoro ? "brain.head.profile" : "timer", title: c.left(i), detail: i.label, active: true, action: {}) {
                Button { c.cancel(i.id) } label: { Image(systemName: "xmark").font(.bulle(size: 11, weight: .bold)).frame(width: 28, height: 28).tile(14) }.buttonStyle(PressStyle()).accessibilityLabel("Arrêter")
            }
        }
        Head("Nouveau minuteur")
        TextField("Nom (facultatif)", text: $label.v).textFieldStyle(.plain).padding(10).tile(14)
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 8) {
            ForEach([1, 3, 5, 10, 15, 20, 30, 45, 60, 90, 120, 180], id: \.self) { m in
                Button { c.start(minutes: Double(m), label: label.v.isEmpty ? "Minuteur" : label.v); label.v = "" } label: {
                    Text(m < 60 ? "\(m) min" : "\(m / 60) h\(m % 60 == 0 ? "" : " \(m % 60)")").font(.bulle(size: 12, weight: .semibold)).frame(maxWidth: .infinity).frame(height: 34).tile(12)
                }
                .buttonStyle(PressStyle())
            }
        }
        Row("brain.head.profile", "Pomodoro", "25 min de travail, 5 min de pause, longue pause après 4 séances") { c.startPomodoro() }
        ForEach(optPairs("timer.favorites"), id: \.0) { k, v in if let m = Double(fr: v) { Row("star", k, "\(v) min") { c.start(minutes: m, label: k) } } }
        ForEach(optPairs("timer.chains"), id: \.0) { k, v in Row("timer.square", k, TimerMore.chain(v).map { "\($0.0) \(Fmt.n($0.1))" }.joined(separator: ", ")) { TimerMore.run(v) } }
        Row("stopwatch", "Chronomètre") { Stopwatch.show() }
        info("Dans la recherche, tape par exemple « 12 min pâtes ».")
    }
}

private struct NotePage: View {
    @ObservedObject var note = Note.shared
    var body: some View {
        TextEditor(text: $note.text).font(.bulle(size: 14)).scrollContentBackground(.hidden).blur(radius: Safe.sharing ? 14 : 0).frame(height: 420).padding(10).tile(18)
        HStack {
            info("Enregistrée toute seule, sur ce Mac.")
            Spacer()
            Button("Toutes mes notes") { ControlModel.shared.close(); NotebookView.show() }.buttonStyle(PressStyle()).font(.bulle(size: 12, weight: .semibold))
            Button("Copier") { Clipboard.shared.copy(note.text); Toast.show("doc.on.doc", "Note copiée", seconds: 2) }.buttonStyle(PressStyle()).font(.bulle(size: 12, weight: .semibold)).disabled(note.text.isEmpty)
        }
    }
}

private struct WindowsPage: View {
    @ObservedObject var layouts = Layouts.shared
    private let symbols: [Action: String] = [
        .left: "rectangle.lefthalf.filled", .right: "rectangle.righthalf.filled", .top: "rectangle.tophalf.filled", .bottom: "rectangle.bottomhalf.filled", .full: "rectangle.fill",
        .center: "rectangle.center.inset.filled",
        .topLeft: "rectangle.inset.topleft.filled", .topRight: "rectangle.inset.topright.filled", .bottomLeft: "rectangle.inset.bottomleft.filled", .bottomRight: "rectangle.inset.bottomright.filled"]
    var body: some View {
        Head("Placer la fenêtre active")
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 5), spacing: 8) {
            ForEach(Action.windows) { a in
                Button { ControlModel.shared.close(); Snap.apply(a) } label: {
                    VStack(spacing: 4) { Image(systemName: symbols[a] ?? "rectangle").font(.bulle(size: 18)); Text(a.shortcut.label).font(.bulle(size: 9)).opacity(0.75) }.frame(maxWidth: .infinity).frame(height: 50).tile(12)
                }
                .buttonStyle(PressStyle()).help(a.name).accessibilityLabel(a.name)
            }
        }
        Head("Dispositions enregistrées")
        ForEach(layouts.list) { l in
            Row(symbol: "macwindow.on.rectangle", title: l.name, detail: "\(l.places.count) fenêtre\(l.places.count > 1 ? "s" : "")", action: { ControlModel.shared.close(); layouts.apply(l) }) {
                Button { layouts.list.removeAll { $0.id == l.id } } label: { Image(systemName: "minus.circle").font(.bulle(size: 14)).frame(width: 26, height: 26) }.buttonStyle(PressStyle()).accessibilityLabel("Supprimer")
            }
        }
        Row("plus", "Enregistrer la disposition actuelle…") { ControlModel.shared.close(); layouts.capture() }
    }
}

/// SF Symbols n'a pas de logo Bluetooth.
struct BluetoothGlyph: Shape {
    func path(in r: CGRect) -> Path {
        Path { p in
            p.move(to: CGPoint(x: r.minX, y: r.minY + r.height * 0.27))
            p.addLine(to: CGPoint(x: r.maxX, y: r.minY + r.height * 0.73))
            p.addLine(to: CGPoint(x: r.midX, y: r.maxY))
            p.addLine(to: CGPoint(x: r.midX, y: r.minY))
            p.addLine(to: CGPoint(x: r.maxX, y: r.minY + r.height * 0.27))
            p.addLine(to: CGPoint(x: r.minX, y: r.minY + r.height * 0.73))
        }
    }
}

struct LevelSlider: View {
    var value: Float
    var symbol: String
    var set: (Float) -> Void
    var body: some View {
        GeometryReader { g in
            let v = CGFloat(min(max(value, 0), 1))
            ZStack(alignment: .bottom) {
                Rectangle().fill(Look.ink.opacity(0.14))
                Rectangle().fill(Look.ink.opacity(0.95)).frame(height: g.size.height * v)
                VStack {
                    Text("\(Int((v * 100).rounded())) %").font(.bulle(size: 11, weight: .semibold)).monospacedDigit()
                        .foregroundStyle(v > 0.86 ? (Look.light ? .white : .black) : Look.ink)
                    Spacer()
                    Image(systemName: symbol).font(.bulle(size: 18, weight: .medium)).foregroundStyle(v > 0.2 ? (Look.light ? Color.white : .black.opacity(0.75)) : Look.ink)
                }
                .padding(.vertical, 12)
            }
            .clipShape(.rect(cornerRadius: 24, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(Look.ink.opacity(0.25), lineWidth: 0.8))
            .contentShape(.rect)
            .gesture(DragGesture(minimumDistance: 0).onChanged { set(Float(min(max(1 - $0.location.y / g.size.height, 0), 1))) })
        }
    }
}

// MARK: - Éléments de lecture partagés

struct Artwork: View {
    @ObservedObject var media = Media.shared
    var size: CGFloat
    var body: some View {
        Group {
            if let a = media.artwork { Image(nsImage: a).resizable().scaledToFill() }
            else { Image(systemName: "music.note").font(.bulle(size: size * 0.45)).frame(width: size, height: size).background(Look.ink.opacity(0.18)) }
        }
        .frame(width: size, height: size).clipShape(.rect(cornerRadius: size * 0.24, style: .continuous))
    }
}

struct Transport: View {
    @ObservedObject var media = Media.shared
    var body: some View {
        HStack(spacing: 22) {
            button("backward.end.fill", "previous track")
            button(media.playing ? "pause.fill" : "play.fill", "playpause")
            button("forward.end.fill", "next track")
        }
        .opacity(media.app.isEmpty ? 0.4 : 1)
    }
    private func button(_ symbol: String, _ command: String) -> some View {
        Button { media.command(command) } label: { Image(systemName: symbol).font(.bulle(size: 15)).frame(width: 24, height: 22) }
            .buttonStyle(PressStyle())
    }
}

/// Barres qui bougent pendant la lecture. L'animation est confiée à macOS (Core Animation) : redessiner la vue vingt fois par seconde
/// faisait recalculer tout le centre de contrôle, même fermé.
struct Bars: View {
    var playing: Bool
    var body: some View {
        Group {
            if playing, !Motion.reduced { Moving(color: NSColor(Look.ink)) }
            else { HStack(spacing: 3) { ForEach(0..<4, id: \.self) { i in Capsule().frame(width: 3.5, height: playing ? [12, 18, 9, 15][i] : 5) } } }
        }
        .frame(width: 23, height: 22).accessibilityHidden(true)
    }

    struct Moving: NSViewRepresentable {
        var color: NSColor
        func makeNSView(context: Context) -> Strip { Strip() }
        func updateNSView(_ v: Strip, context: Context) { v.paint(color) }
    }
    final class Strip: NSView {
        let bars = (0..<4).map { _ in CALayer() }
        override init(frame: NSRect) {
            super.init(frame: frame); wantsLayer = true
            for (i, b) in bars.enumerated() {
                b.frame = CGRect(x: CGFloat(i) * 6.5, y: 7.5, width: 3.5, height: 7); b.cornerRadius = 1.75; layer?.addSublayer(b)
                let a = CAKeyframeAnimation(keyPath: "bounds.size.height"), lap = Double.pi / (2.1 + Double(i) * 0.55)
                a.values = (0...20).map { 7 + 13 * abs(sin(Double.pi * Double($0) / 20 + Double(i))) }
                a.duration = lap; a.repeatCount = .infinity; a.isRemovedOnCompletion = false
                a.preferredFrameRateRange = CAFrameRateRange(minimum: 15, maximum: 30, preferred: 24)
                b.add(a, forKey: "danse")
            }
        }
        required init?(coder: NSCoder) { nil }
        override var intrinsicContentSize: NSSize { NSSize(width: 23, height: 22) }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
        func paint(_ c: NSColor) { CATransaction.begin(); CATransaction.setDisableActions(true); bars.forEach { $0.backgroundColor = c.cgColor }; CATransaction.commit() }
    }
}
