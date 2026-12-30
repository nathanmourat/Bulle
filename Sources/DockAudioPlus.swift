import AppKit
import Combine
import CoreAudio
import SwiftUI

// Volume d'une app à la molette sur son icône, et point sur celle qui utilise le micro.

enum AudioHooks {
    static func start() {
        AppMarks.shared.update()
        MicWatch.update()
        Drawer.shared.start()
        ScreenReturn.shared.update()
    }
}

var audioCommands: [Command] {
    [
        cmd("Monter le son de l'app active", "speaker.plus", "volume app molette fort") { AppWheel.step(0.1) },
        cmd("Baisser le son de l'app active", "speaker.minus", "volume app molette moins") { AppWheel.step(-0.1) },
        cmd("Tiroir : brouillon", "square.and.pencil", "note collante memo bord ecran glisser") { Drawer.shared.toggle(.note) },
        cmd("Tiroir : mini-terminal", "apple.terminal", "shell console zsh dossier finder bord ecran") { Drawer.shared.toggle(.terminal) },
        cmd("Replacer les fenêtres de cet écran", "macwindow.on.rectangle", "moniteur externe branchement debranchement place") { ScreenReturn.shared.again() },
        cmd("Raccourcis en conflit", "keyboard.badge.exclamationmark", "clavier combinaison double macos refuse") { ClashView.show() }
    ]
}

/// À quelle app appartient un programme qui joue ou écoute.
enum AudioApps {
    /// Identifiant le plus long qui contient celui du programme : « com.google.Chrome.helper » appartient à « com.google.Chrome ».
    static func match(_ bundle: String, _ apps: [String]) -> String? {
        apps.filter { !$0.isEmpty && (bundle == $0 || bundle.hasPrefix($0 + ".")) }.max { $0.count < $1.count }
    }
    static func owner(_ pid: pid_t, _ bundle: String, _ running: [NSRunningApplication] = NSWorkspace.shared.runningApplications) -> NSRunningApplication? {
        let l = running.filter { $0.activationPolicy == .regular }
        if let a = l.first(where: { $0.processIdentifier == pid }) { return a }
        if let id = match(bundle, l.compactMap(\.bundleIdentifier)) { return l.first { $0.bundleIdentifier == id } }
        // Le son d'une page de Safari sort d'un programme commun à macOS : lui seul sait qui l'a demandé.
        return Hungry.owner.map { $0(pid) }.flatMap { o in l.first { $0.processIdentifier == o } }
    }
    static func owner(_ o: AudioObjectID) -> NSRunningApplication? {
        guard let pid = CA.get(o, kAudioProcessPropertyPID, kAudioObjectPropertyScopeGlobal, pid_t(0)), pid != getpid() else { return nil }
        return owner(pid, CA.string(o, kAudioProcessPropertyBundleID) ?? "")
    }
}

// MARK: - Molette

enum AppWheel {
    /// Lecture et réglage du volume. Remplaçable pendant les essais, où rien ne doit s'entendre.
    struct Engine { var find: ([NSRunningApplication]) -> [AudioObjectID], get: (AudioObjectID) -> Double, set: (AudioObjectID, Double) -> Void }
    static var engine: Engine = {
        #if DEBUG
        if Unseen.on { return Engine(find: { _ in [] }, get: { _ in 1 }, set: { _, _ in }) }
        #endif
        return Engine(
            find: { l in
                Sound.shared.readApps()
                let names = Set(l.compactMap(\.localizedName))
                return Sound.shared.apps.filter { names.contains($0.name) }.map(\.id)
            }, get: { Double(Sound.shared.gains[$0] ?? 1) }, set: { Sound.shared.setGain($0, Float($1)) })
    }()
    static let size = CGSize(width: 200, height: 46)
    /// `value` : volume exact du geste. `sent` : celui donné au moteur, arrondi à 100 % quand il en est tout près.
    private static var now: (app: String, ids: [AudioObjectID], value: Double, sent: Double, at: Double)?

    static func wanted(_ f: NSEvent.ModifierFlags) -> Bool { [false, f.contains(.option), true][safe: optI("sound.wheel")] ?? false }
    /// 400 points de défilement pour aller de 0 à 100 %. Un volume déjà renforcé peut redescendre, pas monter plus haut.
    static func next(_ v: Double, _ d: Double) -> Double { min(max(v + d / 400, 0), max(1, v)) }
    /// À moins de 1 % de 100 %, c'est 100 % : le son de l'app ne passe alors plus par Bulle.
    /// Seule la valeur envoyée est arrondie. Arrondir celle du geste bloquait le volume à 100 % quand on défile lentement.
    static func near(_ v: Double) -> Double { abs(v - 1) < 0.01 ? 1 : v }
    /// Sur l'icône d'une app, le volume passe avant le défilement du dock. ⇧ fait défiler quand des icônes sont cachées.
    static func first(_ a: DockApp, _ f: NSEvent.ModifierFlags, hidden: Bool) -> Bool { a.kind == .app && wanted(f) && !(hidden && f.contains(.shift)) }

    /// Les programmes de l'app sont relus au début du geste, pas à chaque cran.
    @discardableResult static func turn(_ a: DockApp, _ apps: [NSRunningApplication], _ d: Double, fresh: Bool, at r: NSRect? = nil, _ edge: Edge = .bottom)
        -> Double?
    {
        let t = CACurrentMediaTime()
        if fresh || now?.app != a.id || t - (now?.at ?? 0) > 1.5 {
            let ids = apps.isEmpty ? [] : engine.find(apps), got = ids.map(engine.get).max() ?? 1
            // De petits gestes de moins de 1 % s'ajoutent : chacun repart de la valeur exacte du précédent.
            let kept = now.flatMap { $0.app == a.id && abs($0.sent - got) < 1e-4 && t - $0.at < 10 ? $0.value : nil }
            now = (a.id, ids, kept ?? got, got, t)
        }
        now?.at = t
        guard let n = now, !n.ids.isEmpty else { r.map { WheelGauge.show(a.name, nil, $0, edge) }; return nil }
        // Au premier instant, 1 → 1 : rien à régler, donc pas de question de macOS pour un simple effleurement.
        let exact = next(n.value, d), v = near(exact)
        now?.value = exact
        now?.sent = v
        if abs(v - n.sent) > 1e-6 { n.ids.forEach { engine.set($0, v) } }
        r.map { WheelGauge.show(a.name, v, $0, edge) }
        return v
    }
    /// Au clavier ou depuis une règle : l'app de devant.
    static func step(_ by: Double) {
        guard let a = AppMenus.app, let name = a.localizedName else { return }
        let ids = engine.find([a])
        guard !ids.isEmpty else { Toast.show("speaker.zzz", trFormat("%@ ne joue aucun son", name), seconds: 2); return }
        let v = near(next(ids.map(engine.get).max() ?? 1, by * 400))
        ids.forEach { engine.set($0, v) }
        Toast.show(WheelGauge.symbol(v), "\(name) : \(Int((v * 100).rounded())) %", level: Float(min(1, v)), seconds: 1.5)
    }
}

/// Jauge au-dessus de l'icône. Une seule fenêtre, libérée dès qu'elle disparaît.
final class WheelGauge: ObservableObject {
    private static let shared = WheelGauge()
    @Published fileprivate var name = ""
    @Published fileprivate var value: Double?
    @Published fileprivate var shown = false
    private var panel: GlassPanel?, hide: DispatchWorkItem?

    static func symbol(_ v: Double?) -> String {
        v.map { $0 <= 0 ? "speaker.slash.fill" : $0 < 0.34 ? "speaker.wave.1.fill" : $0 < 0.67 ? "speaker.wave.2.fill" : "speaker.wave.3.fill" }
            ?? "speaker.zzz.fill"
    }

    /// `r` : place juste au-dessus de l'icône, donnée par le dock.
    static func show(_ name: String, _ v: Double?, _ r: NSRect, _ edge: Edge) {
        let g = shared, margin: CGFloat = 20
        g.hide?.cancel()
        g.name = name
        g.value = v
        if g.panel == nil {
            DockModel.clicked()  // l'aperçu des fenêtres occupe la même place
            let p = GlassPanel(
                r.insetBy(dx: -margin, dy: -margin), level: NSWindow.Level(rawValue: NSWindow.Level.popUpMenu.rawValue + 1), root: WheelGaugeView(g: g))
            p.ignoresMouseEvents = true
            p.orderFrontRegardless()
            g.panel = p
        } else {
            g.panel?.setFrame(r.insetBy(dx: -margin, dy: -margin), display: true)
        }
        // Le nom de l'app est déjà dans la jauge : celui du dock se cache.
        Popups.shared.open = true
        if !g.shown { withAnimation(Motion.spring(0.25, 0.2)) { g.shown = true } }
        let w = DispatchWorkItem { g.close() }
        g.hide = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.1, execute: w)
    }
    private func close() {
        withAnimation(Motion.ease(0.2)) { shown = false }
        Popups.shared.open = LauncherModel.shared.shown || ControlModel.shared.shown || FolderModel.shared.shown || PreviewModel.shared.shown
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [self] in
            guard !shown else { return }
            panel?.orderOut(nil)
            panel?.contentView = nil
            panel = nil
        }
    }
    #if DEBUG
    static func sample(_ n: String, _ v: Double?) -> WheelGauge {
        let g = WheelGauge()
        g.name = n
        g.value = v
        g.shown = true
        return g
    }
    #endif
}
struct WheelGaugeView: View {
    @ObservedObject var g: WheelGauge
    var body: some View {
        HStack(spacing: 9) {
            Image(systemName: WheelGauge.symbol(g.value)).font(.bulle(size: 14, weight: .semibold)).frame(width: 22)
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(g.name).font(.bulle(size: 11, weight: .semibold)).lineLimit(1)
                    Spacer(minLength: 4)
                    if let v = g.value { Text(verbatim: "\(Int((v * 100).rounded())) %").font(.bulle(size: 11)).monospacedDigit() }
                }
                if let v = g.value {
                    GeometryReader { r in
                        Capsule().fill(Look.ink.opacity(0.22))
                        Capsule().fill(Look.ink).frame(width: max(4, r.size.width * min(1, v)))
                    }.frame(height: 5)
                } else {
                    Text(tr("Ne joue aucun son")).font(.bulle(size: 10)).opacity(0.8).lineLimit(1)
                }
            }
        }
        .padding(.horizontal, 13)
        .frame(width: AppWheel.size.width, height: AppWheel.size.height)
        .bulleGlass(RoundedRectangle(cornerRadius: 16, style: .continuous), tint: 0.45)
        .unfold(g.shown, from: 0.9, open: (0.25, 0.2), close: 0.2)
        .opacity(g.shown ? 1 : 0)
        .padding(20)
    }
}

// MARK: - Marques sur les icônes

/// Rempli seulement quand une des deux options est allumée.
final class AppMarks: ObservableObject {
    static let shared = AppMarks()
    /// Identifiants des apps qui écoutent le micro.
    @Published private(set) var mic: Set<String> = []
    /// Volume des apps qui ne sont pas à 100 %.
    @Published private(set) var gains: [String: Double] = [:]
    private var link: AnyCancellable?, ended: Any?
    /// App ouverte à qui appartient un programme audio. Remplaçable pendant les essais.
    var owner: (AudioObjectID) -> String? = { AudioApps.owner($0)?.bundleIdentifier }

    func update() {
        link = nil
        let c = NSWorkspace.shared.notificationCenter
        ended.map(c.removeObserver)
        ended = nil
        guard opt("sound.icons") else { if !gains.isEmpty { gains = [:] }; return }
        link = Sound.shared.$gains.receive(on: RunLoop.main).sink { [weak self] in self?.read($0) }
        // Une app quittée emporte son volume : relancée, elle joue de nouveau à 100 %.
        ended = c.addObserver(forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main) { [weak self] _ in
            guard !Sound.shared.gains.isEmpty else { return }
            self?.read(Sound.shared.gains)
            // Son programme audio disparaît un instant après elle.
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { Sound.shared.readApps() }
        }
    }
    private func read(_ g: [AudioObjectID: Float]) { set(gains: Dictionary(g.compactMap { o, v in owner(o).map { ($0, Double(v)) } }, uniquingKeysWith: max)) }
    func set(gains g: [String: Double]) { if g != gains { gains = g } }
    func set(mic m: Set<String>) { if m != mic { withAnimation(Motion.ease(0.2)) { mic = m } } }
}
struct SoundMark: View {
    @ObservedObject private var m = AppMarks.shared
    let ids: [String], size: CGFloat
    var body: some View {
        let live = ids.contains(where: m.mic.contains), v = ids.lazy.compactMap { m.gains[$0] }.first
        ZStack {
            if live {
                Image(systemName: "mic.fill").font(.system(size: stepped(max(7, size * 0.15)), weight: .bold)).foregroundStyle(.white).frame(
                    width: size * 0.28, height: size * 0.28
                )
                .background(.orange, in: .circle).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).offset(
                    x: -size * 0.04, y: -size * 0.04
                )
                .accessibilityLabel(tr("utilise le micro"))
            }
            if let v {
                ZStack(alignment: .leading) {
                    Capsule().fill(.black.opacity(0.55))
                    Capsule().fill(.white).frame(width: size * 0.5 * min(1, max(0.04, v)))
                }
                .frame(width: size * 0.5, height: 3.5).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom).offset(y: -size * 0.08)
                .accessibilityLabel(trFormat("volume %d %%", Int((v * 100).rounded())))
            }
        }.allowsHitTesting(false)
    }
}

/// Appelée par CoreAudio, sur son propre fil. Une fonction simple : Swift refait un bloc à chaque appel, et macOS ne saurait plus lequel retirer.
private let micChanged: AudioObjectPropertyListenerProc = { _, _, _, _ in
    DispatchQueue.main.async { MicWatch.soon() }
    return noErr
}

/// macOS prévient quand un programme commence ou cesse d'écouter le micro. Rien n'est installé tant que l'option est éteinte.
enum MicWatch {
    private static var on = false, heard = Set<AudioObjectID>(), work: DispatchWorkItem?
    #if DEBUG
    /// Avis reçus de macOS, comptés pour les essais.
    private(set) static var calls = 0
    #endif

    static func update() { set(opt("sound.micDot")) }
    static func set(_ wanted: Bool) { if wanted { start() } else { stop() } }
    private static func start() {
        guard !on else { return }
        on = true
        var a = CA.address(kAudioHardwarePropertyProcessObjectList)
        AudioObjectAddPropertyListener(CA.system, &a, micChanged, nil)
        read()
    }
    private static func stop() {
        work?.cancel()
        AppMarks.shared.set(mic: [])
        guard on else { return }
        on = false
        var a = CA.address(kAudioHardwarePropertyProcessObjectList), b = CA.address(kAudioProcessPropertyIsRunningInput)
        AudioObjectRemovePropertyListener(CA.system, &a, micChanged, nil)
        for o in heard { AudioObjectRemovePropertyListener(o, &b, micChanged, nil) }
        heard = []
    }
    /// Plusieurs avis arrivent ensemble : une seule lecture.
    fileprivate static func soon() {
        #if DEBUG
        calls += 1
        #endif
        work?.cancel()
        let w = DispatchWorkItem { read() }
        work = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15, execute: w)
    }
    private static func read() {
        guard on else { return }
        let l = Set(CA.ids(CA.system, kAudioHardwarePropertyProcessObjectList))
        var a = CA.address(kAudioProcessPropertyIsRunningInput)
        for o in l.subtracting(heard) { AudioObjectAddPropertyListener(o, &a, micChanged, nil) }
        heard = l
        let live = l.filter { CA.get($0, kAudioProcessPropertyIsRunningInput, kAudioObjectPropertyScopeGlobal, UInt32(0)) == 1 }
        AppMarks.shared.set(mic: Set(live.compactMap { AudioApps.owner($0)?.bundleIdentifier }))
    }
}
