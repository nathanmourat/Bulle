import AppKit
import SwiftUI

// MARK: - Animations (vitesse réglable, « Réduire les animations » respecté)

enum Motion {
    static var reduced: Bool { opt("access.still") || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
    static func spring(_ duration: Double, _ bounce: Double = 0) -> Animation {
        reduced ? .easeOut(duration: 0.08) : .spring(duration: duration / Prefs.shared.speed, bounce: bounce)
    }
    static func ease(_ duration: Double) -> Animation { .easeOut(duration: reduced ? 0.08 : duration / Prefs.shared.speed) }
}

// MARK: - Rythme : une seule horloge, ralentie sur batterie, arrêtée quand l'écran dort

final class Pulse {
    static let shared = Pulse()
    private var timer: Timer?
    private var clock: Timer?
    private var count = 0
    private var interval = 0.0
    private var lastMinute = 0
    private(set) var paused = false
    /// Toutes les 3 s (6 s en mode léger) : filet de sécurité, l'essentiel arrive par notification.
    var tick: () -> Void = {}
    var minute: () -> Void = {}

    /// Batterie basse, au seuil choisi.
    var weak: Bool { !Power.shared.plugged && (Power.shared.percent ?? 100) <= optI("power.pauseAt") }
    var eco: Bool { Prefs.shared.eco && (!Power.shared.plugged || ProcessInfo.processInfo.isLowPowerModeEnabled) }

    func start() {
        let w = NSWorkspace.shared.notificationCenter, d = DistributedNotificationCenter.default()
        for n in [NSWorkspace.screensDidSleepNotification, NSWorkspace.sessionDidResignActiveNotification] {
            w.addObserver(forName: n, object: nil, queue: .main) { [weak self] _ in self?.pause() }
        }
        for n in [NSWorkspace.screensDidWakeNotification, NSWorkspace.sessionDidBecomeActiveNotification] {
            w.addObserver(forName: n, object: nil, queue: .main) { [weak self] _ in self?.resume() }
        }
        d.addObserver(forName: .init("com.apple.screenIsLocked"), object: nil, queue: .main) { [weak self] _ in self?.pause() }
        d.addObserver(forName: .init("com.apple.screenIsUnlocked"), object: nil, queue: .main) { [weak self] _ in self?.resume() }
        run()
    }

    private func pause() { paused = true; timer?.invalidate(); clock?.invalidate(); timer = nil; Clipboard.shared.sleep() }
    private func resume() { paused = false; run(); Clipboard.shared.wake() }

    func run() {
        guard !paused else { return }
        timer?.invalidate()
        interval = eco ? 6 : 3
        timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in self?.beat() }
        timer?.tolerance = interval / 4
        beat()
        everyMinute()
    }

    private func beat() {
        tick()
        if count % 2 == 0 { Cost.time("corbeille") { Trash.shared.refresh() }; Cost.time("pastilles") { Badges.shared.refresh() } }
        count += 1
        if interval != (eco ? 6 : 3) { run() }
    }

    private func everyMinute() {
        clock?.invalidate()
        Status.shared.now = Date()
        // Réveil de l'écran, déverrouillage et changement de rythme passent tous ici : une seule fois par minute.
        let m = Int(Date().timeIntervalSince1970 / 60)
        if m != lastMinute { lastMinute = m; minute() }
        let next = 60 - Date().timeIntervalSince1970.truncatingRemainder(dividingBy: 60) + 0.05
        clock = Timer.scheduledTimer(withTimeInterval: next, repeats: false) { [weak self] _ in self?.everyMinute() }
    }
}

/// Travaux du démarrage : un par tour de boucle, dans l'ordre. Un clic, un raccourci ou la loupe passent entre deux.
enum Later {
    private static var list: [() -> Void] = []
    static func run(_ l: [() -> Void]) {
        let idle = list.isEmpty
        list += l
        if idle { next() }
    }
    private static func next() {
        guard !list.isEmpty else { return }
        DispatchQueue.main.async {
            let work = list.removeFirst()
            work()
            next()
        }
    }
}

// MARK: - Messages courts dans la pastille du haut

final class Toast: ObservableObject {
    static let shared = Toast()
    struct Item: Equatable { var symbol: String; var text: String; var level: Float?; var button: String? }
    private(set) var act: () -> Void = {}
    @Published var item: Item?
    private var hide: DispatchWorkItem?

    static func show(_ symbol: String, _ text: String, level: Float? = nil, seconds: Double = 5, button: String? = nil, act: @escaping () -> Void = {}) {
        let t = Toast.shared
        guard let text = Msg.pass(symbol, tr(text), level: level, button: button, act: act) else { return }
        t.hide?.cancel()
        // Un message avec un bouton revient après un simple message d'information.
        if let i = t.item, i.button != nil, button == nil, t.until.timeIntervalSinceNow > 3 { t.parked = (i, t.act, t.until) } else if button != nil { t.parked = nil }
        let seconds = level == nil ? seconds * optN("msg.time") / 100 : seconds
        t.until = Date().addingTimeInterval(seconds)
        withAnimation(Motion.spring(0.35, 0.25)) { t.act = act; t.item = Item(symbol: symbol, text: text, level: level, button: button) }
        let work = DispatchWorkItem { t.next() }
        t.hide = work
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
    }
    private var until = Date.distantPast, parked: (Item, () -> Void, Date)?
    private func next() {
        guard let (i, a, end) = parked, end.timeIntervalSinceNow > 1 else { parked = nil; withAnimation(Motion.spring(0.3)) { item = nil }; return }
        parked = nil; until = end; act = a
        withAnimation(Motion.spring(0.3)) { item = i }
        let work = DispatchWorkItem { [weak self] in self?.next() }
        hide = work
        DispatchQueue.main.asyncAfter(deadline: .now() + end.timeIntervalSinceNow, execute: work)
    }
    static func dismiss() { shared.parked = nil; shared.hide?.cancel(); withAnimation(Motion.spring(0.3)) { shared.item = nil } }
}

// MARK: - Outils

enum Shell {
    /// Trois programmes à la fois au plus : une rafale ne sature pas le Mac. Les longs travaux (archives, copies, dictée d'un raccourci)
    /// ont leur propre file, sinon trois d'entre eux bloqueraient les petites lectures.
    private static let short = lane("bulle.programmes"), long = lane("bulle.programmes.longs")
    private static func lane(_ n: String) -> OperationQueue {
        let q = OperationQueue()
        q.name = n
        q.maxConcurrentOperationCount = 3
        q.qualityOfService = .userInitiated
        return q
    }
    /// Lance un outil de macOS hors du fil principal et renvoie sa sortie (nil si échec ou délai dépassé).
    static func run(_ path: String, _ args: [String], timeout: Double = 20, then: @escaping (Data?) -> Void) {
        (timeout > 60 ? long : short).addOperation {
            let r = autoreleasepool { output(path, args, timeout) }
            DispatchQueue.main.async { then(r) }
        }
    }
    private static func output(_ path: String, _ args: [String], _ timeout: Double) -> Data? {
        let p = Process(), pipe = Pipe()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = args
        p.standardInput = FileHandle.nullDevice
        p.standardOutput = pipe
        p.standardError = pipe
        defer { try? pipe.fileHandleForReading.close() }
        guard (try? p.run()) != nil else { return nil }
        let kill = DispatchWorkItem { p.terminate() }
        DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: kill)
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        kill.cancel()
        return p.terminationStatus == 0 ? data : nil
    }

    static func json(_ path: String, _ args: [String], timeout: Double = 20, then: @escaping ([String: Any]) -> Void) {
        run(path, args, timeout: timeout) { then($0.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } ?? [:]) }
    }
}

enum Store {
    static let folder: URL = {
        var u = FileManager.default.homeDirectoryForCurrentUser.appending(path: "Library/Application Support/Bulle")
        #if DEBUG       // aucun essai ne lit ni n'écrit les vraies données : son dossier, ou un dossier provisoire
        let l = CommandLine.arguments
        if let i = l.firstIndex(where: { $0 == "--album" || $0 == "--donnees" }), let to = l[safe: i + 1] {
            u = URL(fileURLWithPath: to).appending(path: "donnees")
        } else if ["--tests", "--mesures", "--bizarre", "--vitesse", "--evasion", "--catalogue"].contains(where: l.contains) {
            u = FileManager.default.temporaryDirectory.appending(path: "bulle-essai-\(getpid())")
        }
        #endif
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }()
}

extension NSImage {
    /// Copie à la taille utile : une icône d'app complète garde sinon toutes ses versions en mémoire.
    func fitted(_ points: CGFloat) -> NSImage {
        let px = Int(points * 2)
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4,
                                         hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
              let c = NSGraphicsContext(bitmapImageRep: rep) else { return self }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = c
        c.imageInterpolation = .high
        let k = min(CGFloat(px) / max(size.width, 1), CGFloat(px) / max(size.height, 1)), w = size.width * k, h = size.height * k
        draw(in: NSRect(x: (CGFloat(px) - w) / 2, y: (CGFloat(px) - h) / 2, width: w, height: h))
        NSGraphicsContext.restoreGraphicsState()
        let out = NSImage(size: NSSize(width: points, height: points))
        out.addRepresentation(rep)
        return out
    }
}

/// Processeur et mémoire de Bulle, pour la fenêtre de réglages.
final class Usage: ObservableObject {
    static let shared = Usage()
    @Published var cpu = 0.0
    @Published var memory = 0.0
    private var last: (cpu: Double, at: Date)?

    func refresh() {
        var r = rusage()
        getrusage(RUSAGE_SELF, &r)
        let total = Double(r.ru_utime.tv_sec + r.ru_stime.tv_sec) + Double(r.ru_utime.tv_usec + r.ru_stime.tv_usec) / 1e6
        let now = Date()
        if let last, now.timeIntervalSince(last.at) > 0.5 { cpu = (total - last.cpu) / now.timeIntervalSince(last.at) * 100 }
        last = (total, now)
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let ok = withUnsafeMutablePointer(to: &info) { p in
            p.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) }
        }
        if ok == KERN_SUCCESS { memory = Double(info.phys_footprint) / 1_048_576 }
    }
}

/// Relance Bulle si elle plante. Un petit script attend la fin du processus ; une fermeture normale laisse un témoin.
enum Watchdog {
    /// Un témoin par lancement : sinon une réouverture rapide effacerait celui de l'ancien processus et le veilleur croirait à un plantage.
    private static let clean = Store.folder.appending(path: "arret-\(ProcessInfo.processInfo.processIdentifier)").path

    private static var watched = false
    /// Bulle garde l'autre bout ouvert sans jamais y écrire. Quand elle s'arrête, macOS le ferme et le veilleur se réveille.
    private static let rope = Pipe()
    /// $1 numéro de Bulle, $2 témoin d'un arrêt voulu, $3 l'app, $4 la commande qui ouvre.
    static let script = "read -r _; while kill -0 \"$1\" 2>/dev/null; do sleep 0.2; done; if [ -e \"$2\" ]; then rm -f \"$2\"; else \"$4\" \"$3\" --args --relance; fi"

    static func start() {
        guard Prefs.shared.relaunch, Bundle.main.bundlePath.hasSuffix(".app"), !CommandLine.arguments.contains("--donnees"), !watched, !Trial.running else { return }
        let d = UserDefaults.standard, now = Date().timeIntervalSince1970
        let recent = (d.array(forKey: "relances") as? [Double] ?? []).filter { now - $0 < 600 }
        d.set(recent, forKey: "relances")
        guard recent.count < 3 else { return }                      // pas de boucle si elle plante au démarrage
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", script, "bulle-veille", "\(ProcessInfo.processInfo.processIdentifier)", clean, Bundle.main.bundlePath, "/usr/bin/open"]
        p.standardInput = rope
        watched = (try? p.run()) != nil
        if CommandLine.arguments.contains("--relance") {
            d.set(recent + [now], forKey: "relances")
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { Toast.show("arrow.clockwise", "Bulle s'est relancée après un plantage") }
        }
    }

    static func stop() { if watched { FileManager.default.createFile(atPath: clean, contents: nil) } }
}

extension StringProtocol {
    /// Les lignes non vides. Types écrits en entier : la forme courte fait abandonner certains compilateurs.
    var rows: [String] {
        let parts: [SubSequence] = split(whereSeparator: { (c: Character) -> Bool in c == "\n" })
        return parts.map { (p: SubSequence) -> String in String(p) }
    }
}
