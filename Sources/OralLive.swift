import AppKit
import SwiftUI

/// La répétition en cours : chronomètre, diapos comptées au clavier, voix enregistrée si demandé.
final class Oral: ObservableObject {
    static let shared = Oral()
    static let plans = Stored<OralPlan>("soutenances", like: OralPlan()), runs = Stored<OralRun>("repetitions", like: OralRun())

    @Published private(set) var on = false
    /// Une fois par seconde pendant la répétition : c'est ce qui rafraîchit la barre.
    @Published private(set) var elapsed = 0.0
    /// Secondes avant le départ, 0 une fois parti.
    @Published private(set) var before = 0
    @Published private(set) var slide = 1
    @Published private(set) var part = 1
    @Published private(set) var paused = false
    private(set) var plan = OralPlan(), schedule = OralPlan.Schedule(), recording = false
    private var clock = OralClock(0), timer: Timer?, monitor: Any?, panel: GlassPanel?, last = 0, offset = 0.0, voice: URL?
    private var now: Double { CACurrentMediaTime() }
    /// La voix a pu être arrêtée ailleurs, et un autre enregistrement lancé : il n'appartient pas à la répétition.
    private var mine: Bool { recording && voice != nil && Recorder.shared.file == voice }

    // MARK: Départ et fin

    func start(_ p: OralPlan) {
        guard !on else { panel?.orderFrontRegardless(); return }
        plan = p
        schedule = p.schedule
        last = p.last
        (elapsed, slide, part, paused, recording, offset, voice) = (0, 1, 1, false, false, 0, nil)
        before = max(0, optI("oral.wait"))
        #if DEBUG
        if Album.folder != nil { sample(); return }
        #endif
        guard p.record else { go(); return }
        // Un cours est déjà en train de s'enregistrer : la répétition ne doit pas l'arrêter en se terminant.
        guard !Recorder.shared.recording else {
            Toast.show("record.circle", "Un autre enregistrement est en cours : ta voix n'est pas gardée"); go(); return
        }
        Recorder.shared.begin(tr("Soutenance")) { [weak self] u in
            guard let self, !self.on else { return }
            self.voice = u
            self.recording = u != nil
            self.go()
        }
    }
    private func go() {
        on = true
        if before == 0 { launch() }
        listen()
        show()
        let t = Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.beat() }
        t.tolerance = 0.05
        RunLoop.main.add(t, forMode: .common)      // la barre avance aussi pendant qu'un menu est ouvert
        timer = t
    }
    private func launch() {
        clock = OralClock(now)
        offset = recording ? Recorder.shared.time : 0
    }
    private func beat() {
        if before > 0 { before -= 1; if before == 0 { launch() }; return }
        elapsed = clock.elapsed(now)
    }
    /// Arrête tout. `keep` : montre le bilan et le garde.
    func stop(keep: Bool = true) {
        guard on else { return }
        timer?.invalidate()
        timer = nil
        if let m = monitor { NSEvent.removeMonitor(m); monitor = nil }
        panel?.close()
        panel = nil
        on = false
        let started = before == 0
        if mine { Recorder.shared.finish() }
        recording = false
        guard keep, started else { return }
        clock.finish(now)
        let r = OralRun(
            name: plan.name, minutes: plan.minutes, slides: plan.slides, text: plan.text, seconds: clock.elapsed(now), visits: clock.visits,
            audio: voice?.path ?? "", offset: offset)
        Self.runs.list = Array(([r] + Self.runs.list).prefix(60))
        OralReport.show(r)
    }

    // MARK: Pendant

    func turn(_ by: Int) {
        guard on, before == 0 else { return }
        clock.turn(by, now, last: last)
        slide = clock.slide
        elapsed = clock.elapsed(now)
    }
    /// Sans numéros de diapos dans le plan, c'est l'utilisateur qui dit quand il change de partie.
    func nextPart(_ by: Int = 1) {
        guard on, before == 0, !schedule.numbered else { return }
        part = min(max(1, part + by), max(1, schedule.parts.count))
        elapsed = clock.elapsed(now)
    }
    func pause() {
        guard on, before == 0 else { return }
        clock.pause(!clock.paused, now)
        paused = clock.paused
        if mine { Recorder.shared.pause(paused) }
        elapsed = clock.elapsed(now)
    }
    var gap: Double? { before > 0 ? nil : schedule.gap(schedule.numbered ? slide : part, elapsed) }
    var place: String { schedule.part(schedule.numbered ? slide : part) }

    // MARK: Touches de diapo

    /// Flèches, espace, page suivante et précédente, retour. Une télécommande de présentation envoie les mêmes.
    static func step(_ key: UInt16) -> Int { [124, 125, 49, 121, 36, 76].contains(key) ? 1 : [123, 126, 116, 51].contains(key) ? -1 : 0 }
    static func presents(_ id: String?, _ name: String?, _ more: [String]) -> Bool {
        let i = (id ?? "").lowercased(), n = LauncherModel.fold(name ?? "")
        return i.hasPrefix("com.apple.") && i.hasSuffix("keynote") || i == "com.microsoft.powerpoint" || i == "com.apple.preview"
            || !n.isEmpty && more.contains { LauncherModel.fold($0) == n }
    }
    /// L'écoute des touches n'existe que pendant la répétition, et ne regarde que ces quelques touches.
    private func listen() {
        #if DEBUG
        if Unseen.on { return }
        #endif
        guard AXIsProcessTrusted() else {
            Toast.show("hand.raised", "Sans l'accessibilité, Bulle ne compte pas les diapos. Utilise les flèches de la barre.", seconds: 8); return
        }
        monitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] e in
            let by = Self.step(e.keyCode)
            guard by != 0, !e.isARepeat, e.modifierFlags.intersection([.command, .control, .option]).isEmpty,
                let a = NSWorkspace.shared.frontmostApplication,
                Self.presents(a.bundleIdentifier, a.localizedName, optL("oral.apps"))
            else { return }
            self?.turn(by)
        }
    }

    // MARK: Barre

    static let size = CGSize(width: 640, height: 46)
    private func screen() -> NSScreen? {
        let mouse = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? .main
        return optI("oral.screen") == 1 ? mouse : NSScreen.screens.first { CGDisplayIsBuiltin(Display.id($0)) != 0 } ?? mouse
    }
    private func show() {
        guard let s = screen() else { return }
        let top = s.frame.maxY - max(s.safeAreaInsets.top, 6) - Self.size.height, w = min(Self.size.width, s.frame.width - 20)
        let r = NSRect(x: s.frame.midX - w / 2, y: optI("oral.side") == 1 ? s.frame.minY + 8 : top, width: w, height: Self.size.height)
        #if DEBUG
        let at = Unseen.on ? CGPoint(x: -30_000, y: -30_000) : r.origin      // un essai ne pose rien sur l'écran
        #else
        let at = r.origin
        #endif
        // Au-dessus d'un diaporama en plein écran, qui se place lui-même très haut.
        let p = GlassPanel(NSRect(origin: at, size: r.size), level: .init(rawValue: Int(CGShieldingWindowLevel()) + 1), root: OralBar(oral: self))
        p.title = tr("Barre de soutenance")
        if opt("oral.hide") { p.sharingType = .none }
        p.isMovableByWindowBackground = true
        p.orderFrontRegardless()
        panel = p
    }

    #if DEBUG
    /// Essai : la barre au milieu d'une répétition, dessinée dans l'album.
    private func sample() {
        (before, slide, elapsed, recording) = (0, 5, 285, true)
        Album.add(
            "Barre de soutenance", CGSize(width: Self.size.width + 20, height: 80),
            OralBar(oral: self).foregroundStyle(.white).environment(\.colorScheme, .dark))
        recording = false
    }
    var bar: NSWindow? { panel }
    #endif
}

/// Barre fine posée sur l'écran : temps, avance ou retard, diapo.
struct OralBar: View {
    @ObservedObject var oral: Oral
    var body: some View {
        let total = oral.plan.total, late = oral.elapsed > total
        HStack(spacing: 10) {
            button(oral.paused ? "Reprendre" : "Pause", oral.paused ? "play.fill" : "pause.fill") { oral.pause() }
            if oral.before > 0 {
                Text(trFormat("Départ dans %ld s", oral.before)).font(.bulle(size: 13, weight: .semibold)).monospacedDigit()
                Spacer()
            } else {
                Text(OralRun.clock(oral.elapsed) + " / " + OralRun.clock(total)).font(.bulle(size: 13, weight: .semibold)).monospacedDigit()
                    .foregroundStyle(late ? Color.bad : Look.ink).fixedSize()
                line(total)
                Text(where_).font(.bulle(size: 11)).lineLimit(1).truncationMode(.middle)
                if let g = oral.gap {
                    Text(OralRun.say(g)).font(.bulle(size: 11, weight: .semibold)).foregroundStyle(g > 15 ? Color.bad : g < -15 ? .orange : .good)
                        .lineLimit(1).fixedSize()
                }
            }
            HStack(spacing: 2) {
                if oral.schedule.numbered || oral.schedule.parts.isEmpty {
                    button("Diapo précédente", "chevron.left") { oral.turn(-1) }
                    button("Diapo suivante", "chevron.right") { oral.turn(1) }
                } else {
                    button("Partie suivante", "forward.end.fill") { oral.nextPart() }
                }
                if oral.recording {
                    Image(systemName: "record.circle").foregroundStyle(Color.bad).font(.system(size: 12)).accessibilityLabel(tr("Voix enregistrée")).help(
                        "Voix enregistrée")
                }
                button("Terminer", "stop.fill") { oral.stop() }
            }
        }
        .padding(.horizontal, 12).frame(height: 32).bulleGlass(Capsule(), tint: 0.6).padding(.horizontal, 6).frame(
            maxWidth: .infinity, maxHeight: .infinity)
    }
    private var where_: String {
        let s = trFormat("diapo %ld", oral.slide)
        return oral.place.isEmpty ? s : oral.place + " · " + s
    }
    /// Le temps passé, avec un trait à chaque changement de partie.
    private func line(_ total: Double) -> some View {
        Canvas { c, size in
            let h: CGFloat = 4, y = (size.height - h) / 2, x = min(1, oral.elapsed / total) * size.width
            c.fill(Path(roundedRect: CGRect(x: 0, y: y, width: size.width, height: h), cornerRadius: 2), with: .color(Look.ink.opacity(0.25)))
            c.fill(Path(roundedRect: CGRect(x: 0, y: y, width: x, height: h), cornerRadius: 2), with: .color(oral.elapsed > total ? .bad : .good))
            for p in oral.schedule.parts.dropFirst() where p.start < total {
                c.fill(Path(CGRect(x: p.start / total * size.width - 0.75, y: y - 3, width: 1.5, height: h + 6)), with: .color(Look.ink.opacity(0.7)))
            }
        }.frame(minWidth: 60, maxWidth: .infinity).frame(height: 14).accessibilityHidden(true)
    }
    private func button(_ n: String, _ s: String, _ run: @escaping () -> Void) -> some View {
        Button(action: run) { Image(systemName: s).font(.system(size: 11, weight: .semibold)).frame(width: 22, height: 24).contentShape(.rect) }
            .buttonStyle(PressStyle()).accessibilityLabel(tr(n)).help(tr(n))
    }
}
