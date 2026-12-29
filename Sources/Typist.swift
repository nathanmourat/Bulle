import AppKit
import Carbon.HIToolbox
import SwiftUI

/// Une frappe : une vraie touche quand le clavier sait écrire ce signe, sinon le signe lui-même.
/// Une machine virtuelle ne lit que les numéros de touches : sans eux, elle écrirait toujours la même lettre.
struct Stroke: Equatable {
    var key: CGKeyCode = 0, shift = false, option = false, text = ""

    /// Signes que la disposition du clavier écrit en une touche, avec ou sans Majuscule et Option.
    static func table(_ layout: TISInputSource? = nil) -> [Character: Stroke] {
        guard let source = layout ?? TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
            let raw = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData)
        else { return [:] }
        let data = Unmanaged<CFData>.fromOpaque(raw).takeUnretainedValue() as Data
        var out: [Character: Stroke] = [:]
        data.withUnsafeBytes { p in
            guard let l = p.bindMemory(to: UCKeyboardLayout.self).baseAddress else { return }
            for (shift, option) in [(false, false), (true, false), (false, true), (true, true)] {
                let mods = UInt32((shift ? shiftKey : 0) | (option ? optionKey : 0)) >> 8
                for k in UInt16(0)..<UInt16(51) where k != 36 && k != 48 {
                    var dead: UInt32 = 0, n = 0, u = [UniChar](repeating: 0, count: 4)
                    guard UCKeyTranslate(l, k, UInt16(kUCKeyActionDown), mods, UInt32(LMGetKbdType()), 0, &dead, 4, &n, &u) == noErr, dead == 0, n == 1
                    else { continue }
                    let s = String(utf16CodeUnits: u, count: n)
                    if let c = s.first, u[0] >= 32, out[c] == nil { out[c] = Stroke(key: CGKeyCode(k), shift: shift, option: option, text: s) }
                }
            }
        }
        return out
    }

    /// `lines` : 0 touche Retour, 1 Majuscule et Retour, 2 une espace.
    static func plan(_ t: String, _ table: [Character: Stroke], lines: Int) -> [Stroke] {
        t.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n").flatMap { c -> [Stroke] in
            switch c {
            case "\n": return [lines == 2 ? table[" "] ?? Stroke(text: " ") : Stroke(key: CGKeyCode(kVK_Return), shift: lines == 1)]
            case "\t": return [Stroke(key: CGKeyCode(kVK_Tab))]
            default:
                if let s = table[c] { return [s] }
                // macOS accepte une vingtaine d'unités par frappe : un émoji composé peut en demander plus.
                let u = Array(String(c).utf16)
                guard u.first.map({ $0 >= 32 }) ?? false else { return [] }
                return stride(from: 0, to: u.count, by: 18).map { Stroke(text: String(decoding: u[$0..<min($0 + 18, u.count)], as: UTF16.self)) }
            }
        }
    }
    var moves: Bool { text.isEmpty }
}

/// Ce dont la frappe a besoin du Mac. Les essais le remplacent par des mains simulées.
struct Hands {
    var send: (Stroke) -> Void
    var mouse: () -> CGPoint
    var front: () -> pid_t?
    /// Vrai si un champ protégé est actif.
    var secret: () -> Bool
    /// Vrai une fois si Échap vient d'être tapé.
    var escape: () -> Bool
    var modifiers: () -> Bool

    static let mark: Int64 = 0x42756C6C65      // la même que les abréviations : Bulle ne s'écoute pas elle-même
    private static func post(_ key: CGKeyCode, _ down: Bool, _ f: CGEventFlags, _ text: String = "") {
        guard let e = CGEvent(keyboardEventSource: nil, virtualKey: key, keyDown: down) else { return }
        let u = Array(text.utf16)
        if !u.isEmpty { e.keyboardSetUnicodeString(stringLength: u.count, unicodeString: u) }
        e.flags = f
        e.setIntegerValueField(.eventSourceUserData, value: mark)
        e.post(tap: .cghidEventTap)
    }
    static func press(_ s: Stroke) {
        #if DEBUG
        if Unseen.on { return }
        #endif
        var f: CGEventFlags = []
        // Majuscule et Option sont vraiment enfoncées : une machine virtuelle suit les touches, pas les drapeaux.
        if s.shift { f.insert(.maskShift); post(CGKeyCode(kVK_Shift), true, f) }
        if s.option { f.insert(.maskAlternate); post(CGKeyCode(kVK_Option), true, f) }
        post(s.key, true, f, s.text)
        post(s.key, false, f, s.text)
        if s.option { f.remove(.maskAlternate); post(CGKeyCode(kVK_Option), false, f) }
        if s.shift { f.remove(.maskShift); post(CGKeyCode(kVK_Shift), false, f) }
    }
}

/// « Coller en tapant » : écrit un texte lettre par lettre, pour les champs qui refusent ⌘V.
final class Typist: ObservableObject {
    static let shared = Typist()
    enum Halt: Equatable { case mouse, escape, app, secret, none }
    private(set) var left: [Stroke] = []
    private(set) var total = 0
    private(set) var halt = Halt.none
    private var job: Task<Void, Never>?, monitors: [Any] = [], escaped = false, agreed = false
    var running: Bool { job != nil }

    func paste() { if let t = SelectionBar.lastText() { begin(t) } }

    func begin(_ t: String) {
        #if DEBUG
        if Unseen.on { return }
        #endif
        guard AXIsProcessTrusted() else { Toast.show("hand.raised", "Autorise d'abord Bulle dans Accessibilité"); return }
        stop()
        let l = Stroke.plan(t, Stroke.table(), lines: optI("type.lines"))
        guard !l.isEmpty else { Toast.show("keyboard", "Aucun texte à taper"); return }
        let seconds = Double(l.count) / max(1, optN("type.speed"))
        if seconds > 60,
            !AskMore.confirm(
                "Taper ce long texte ?",
                trFormat(
                    "%ld caractères, environ %@. Pendant ce temps, laisse la souris et l'app en place.", l.count, Fmt.hm(Int((seconds / 60).rounded(.up)))),
                ok: "Taper")
        {
            return
        }
        left = l
        total = l.count
        go()
    }

    /// Compte à rebours, puis frappe dans l'app qui est devant à ce moment-là.
    private func go() {
        // L'accord vaut pour un champ, pas pour la suite du texte : après une pause, « Reprendre » peut viser une autre app.
        agreed = false
        let wait = max(0.3, optN("type.delay"))
        Toast.show("keyboard", trFormat("Clique dans le champ : je tape dans %@ s. Échap arrête.", Fmt.n(wait)), seconds: wait + 1)
        listen()
        job = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(wait))
            guard let self, !Task.isCancelled else { return }
            if self.escaped { self.refuse("Rien n'est tapé", pause: "Arrêté."); return }
            guard let app = AppMenus.app, NSWorkspace.shared.frontmostApplication?.processIdentifier == app.processIdentifier else {
                self.refuse("Aucune app devant : rien n'est tapé", pause: "Aucune app devant."); return
            }
            guard Self.target() != nil else {
                self.refuse("Le curseur est dans une fenêtre de Bulle : rien n'est tapé", pause: "Le curseur est dans une fenêtre de Bulle."); return
            }
            if self.secretField(app.processIdentifier) {
                guard await self.permission(app) else { self.refuse("Rien n'est tapé", pause: "Arrêté devant un champ protégé."); return }
                // La saisie protégée de macOS cache les touches aux autres programmes, Échap compris.
                Toast.show(
                    "keyboard", "Champ protégé : Échap n'y arrête pas la frappe. Bouge la souris pour arrêter.",
                    seconds: 3 + Double(self.left.count) / max(1, optN("type.speed")))
            }
            let end = await self.run(self.hands(app.processIdentifier), pause: 1 / max(1, optN("type.speed")))
            // Arrêtée d'ailleurs : une autre frappe a peut-être déjà pris la suite.
            guard !Task.isCancelled else { return }
            self.halt = end
            self.quiet()
            self.job = nil
            self.tell()
        }
    }
    /// L'app qui recevra les touches. Nil si une fenêtre de Bulle tient le clavier : la recherche et le tiroir le prennent sans passer devant.
    static func target() -> pid_t? { NSApp.keyWindow == nil ? NSWorkspace.shared.frontmostApplication?.processIdentifier : nil }
    private func secretField(_ pid: pid_t) -> Bool { IsSecureEventInputEnabled() || Selected.focused(pid).map(Selected.secret) ?? false }
    /// Un mot de passe se tape seulement si l'utilisateur vient de le dire.
    @MainActor private func permission(_ app: NSRunningApplication) async -> Bool {
        guard
            AskMore.confirm(
                "Taper dans un champ protégé ?", "Le champ actif ressemble à un mot de passe. Ce qui est tapé ne se verra pas à l'écran.",
                ok: "Taper quand même", danger: true)
        else { return false }
        agreed = true
        app.activate()
        try? await Task.sleep(for: .milliseconds(500))
        return NSWorkspace.shared.frontmostApplication?.processIdentifier == app.processIdentifier
    }
    private func hands(_ pid: pid_t) -> Hands {
        Hands(
            send: Hands.press, mouse: { NSEvent.mouseLocation }, front: Self.target,
            secret: { [weak self] in !(self?.agreed ?? false) && (self?.secretField(pid) ?? true) },
            escape: { [weak self] in
                defer { self?.escaped = false }; return self?.escaped ?? true
            },
            modifiers: { !CGEventSource.flagsState(.combinedSessionState).intersection([.maskCommand, .maskControl, .maskAlternate, .maskShift]).isEmpty })
    }
    /// Échap n'est écouté que pendant le compte à rebours et la frappe.
    private func listen() {
        quiet()
        escaped = false
        let heard: (NSEvent) -> Void = { [weak self] e in
            if e.keyCode == 53, e.cgEvent?.getIntegerValueField(.eventSourceUserData) != Hands.mark { self?.escaped = true }
        }
        monitors = [
            NSEvent.addGlobalMonitorForEvents(matching: .keyDown, handler: heard),
            NSEvent.addLocalMonitorForEvents(matching: .keyDown) {
                heard($0); return $0
            }
        ].compactMap { $0 }
    }
    private func quiet() { monitors.forEach(NSEvent.removeMonitor); monitors = [] }

    /// Tape ce qui reste. S'arrête dès que la souris bouge, qu'Échap est tapé, que l'app change ou qu'un champ protégé devient actif.
    @MainActor func run(_ h: Hands, pause: Double) async -> Halt {
        let start = h.mouse()
        guard let app = h.front() else { return .app }
        // Le raccourci qui a lancé la frappe est peut-être encore tenu : ⌘ + lettre ferait tout autre chose.
        for _ in 0..<60 where h.modifiers() { try? await Task.sleep(for: .milliseconds(50)) }
        if h.modifiers() { return .escape }
        var check = true
        while let s = left.first {
            if Task.isCancelled || h.escape() { return .escape }
            let m = h.mouse()
            if hypot(m.x - start.x, m.y - start.y) > 10 { return .mouse }
            if h.front() != app { return .app }
            // Tabulation et Retour changent de champ : le suivant peut être un mot de passe.
            if check || left.count % 20 == 0, h.secret() { return .secret }
            h.send(s)
            left.removeFirst()
            check = s.moves
            try? await Task.sleep(for: .seconds(s.moves ? max(pause, 0.12) : pause))
        }
        return .none
    }

    /// En pause : la suite du texte attend un clic sur « Reprendre ».
    private func rest(_ why: String) {
        let done = total - left.count
        Toast.show("pause.circle", trFormat("%@ %ld caractères tapés sur %ld.", tr(why), done, total), seconds: 60, button: "Reprendre") { [weak self] in
            self?.go()
        }
    }
    private func tell() {
        switch halt {
        case .none: left = []; Toast.show("checkmark", trFormat("Texte tapé : %ld caractères", total), seconds: 3)
        case .mouse: rest("En pause, la souris a bougé.")
        case .escape: rest("Arrêté.")
        case .app: rest("Arrêté, l'app de devant a changé.")
        case .secret: rest("Arrêté devant un champ protégé.")
        }
    }
    /// La frappe ne peut pas commencer. Après « Reprendre », le début est déjà tapé : la suite reste en attente.
    private func refuse(_ why: String, pause: String) {
        guard left.count < total else { finish(why); return }
        job = nil
        quiet()
        rest(pause)
    }
    private func finish(_ why: String) { job = nil; quiet(); left = []; Toast.show("keyboard", why) }
    func stop(say: Bool = false) {
        let was = running
        job?.cancel()
        job = nil
        quiet()
        left = []
        if say { Toast.show("keyboard", was ? "Frappe arrêtée" : "Aucune frappe en cours") }
    }
    #if DEBUG
    /// Essai : un refus après `done` signes déjà tapés. Rend ce qui reste à taper.
    func refused(_ l: [Stroke], done: Int) -> Int {
        (left, total) = (Array(l.dropFirst(done)), l.count)
        defer { left = [] }
        refuse("Rien n'est tapé", pause: "Aucune app devant.")
        return left.count
    }
    /// Essai : tape avec des mains simulées, sans rien envoyer au Mac.
    @MainActor func rehearse(_ l: [Stroke], _ h: Hands) async -> (Halt, Int) {
        left = l
        total = l.count
        let r = await run(h, pause: 0)
        defer { left = [] }
        return (r, left.count)
    }
    #endif
}
