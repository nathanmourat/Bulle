import AppKit
import Carbon.HIToolbox

/// Emprunt du presse-papiers, pour lire ou remplacer une sélection : ce qui était copié est rendu, même si l'app répond tard.
/// Un seul emprunt à la fois : deux lectures croisées prendraient la copie de l'utilisateur pour la sélection.
@MainActor enum BoardLoan {
    /// Ce dont l'emprunt a besoin. Les essais donnent un presse-papiers privé et une app simulée.
    struct Desk {
        let board: NSPasteboard
        /// ⌘C puis ⌘V, envoyés à l'app.
        var copy: () -> Void = {}, paste: () -> Void = {}
        /// Vrai si l'utilisateur tape ⌘C ou ⌘X, ou vient de cliquer : une copie qui arrive à ce moment-là est la sienne.
        var touched: () -> Bool = { false }
        /// Vrai si le contenu actuel vient d'être copié par Bulle elle-même.
        var ours: () -> Bool = { false }
        /// L'historique de Bulle ne regarde pas entre `hold` et `release`. `release(true)` : il regarde ce qui vient d'arriver.
        var hold: () -> Void = {}, release: (Bool) -> Void = { _ in }
        /// Délai d'une app normale, puis délai laissé à une app lente (grand tableau, bureau à distance).
        var quick = 0.8, late = 5.0

        static func general(_ app: NSRunningApplication) -> Desk {
            let pid = app.processIdentifier
            return Desk(
                board: .general, copy: { Keystroke.send("⌘C", to: pid) }, paste: { Keystroke.send("⌘V", to: pid) },
                touched: {
                    CGEventSource.flagsState(.hidSystemState).contains(.maskCommand)
                        && copyKeys.contains { CGEventSource.keyState(.hidSystemState, key: CGKeyCode($0)) }
                        || CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: .leftMouseDown) < 0.1
                }, ours: { Clipboard.shared.written == NSPasteboard.general.changeCount }, hold: Clipboard.shared.hold,
                release: { Clipboard.shared.release(look: $0) })
        }
    }
    /// ⌘ seul ne dit rien : ⌘⇥ ou un raccourci de Bulle le tiennent aussi. La place de C et X dépend du clavier.
    private nonisolated static var copyKeys: [Int] {
        [("C", kVK_ANSI_C), ("X", kVK_ANSI_X)].map { l, usual in
            let k = Shortcut.key(l)
            return k < 0 ? usual : k
        }
    }
    private(set) static var busy = false
    private static var again = false
    private static var now: Double { CACurrentMediaTime() }
    /// ⌘C envoyés qui attendent leur réponse, et les textes qu'elle peut contenir. Un autre contenu n'est jamais effacé.
    private static var due = 0, known = Set<String>()
    /// Pendant la surveillance : ce qui doit revenir à sa place, et le dernier contenu déjà examiné.
    private static var watcher: Task<Void, Never>?, watched: Desk?, kept: BoardCopy?, seen = 0

    /// L'utilisateur vient-il de copier lui-même ?
    private struct Touch {
        /// Les touches d'un raccourci qui contient ⌘ et C sont encore enfoncées : elles comptent une fois relâchées.
        var held = false, last = -Double.infinity
        @MainActor mutating func look(_ d: Desk) { if !d.touched() { held = false } else if !held { last = now } }
        @MainActor var recent: Bool { now - last < 1 }
    }

    /// Le raccourci est frappé une seconde fois pendant une lecture. Si l'app n'a toujours rien donné, la copie lui est redemandée.
    static func insist() { again = true }

    /// La sélection de l'app, vide si elle n'a pas de texte, nil si elle n'a rien donné.
    /// `slow` est appelé une fois si l'app ne répond pas dans le délai normal.
    static func read(_ d: Desk, slow: () -> Void = {}) async -> String? {
        guard !busy else { insist(); return nil }
        begin(d)
        let old = BoardCopy.keep(d.board), n = d.board.changeCount
        var asked = now, told = false, touch = Touch()
        ask(d)
        while d.board.changeCount == n {
            if !told, now - asked > d.quick { told = true; again = false; slow() }
            if told, again { again = false; asked = now; touch = Touch(held: true); ask(d) }
            if told { touch.look(d) }
            if now - asked > d.quick + d.late { end(d); return nil }
            try? await Task.sleep(for: .milliseconds(30))
        }
        // L'utilisateur a copié lui-même pendant l'attente : sa copie reste, et entre dans l'historique.
        if touch.recent { end(d, look: true); return nil }
        let t = await text(d.board) ?? ""
        answered(t)
        old.give(back: d.board)
        finish(d, old)
        return t
    }

    enum Outcome { case pasted, changed }
    /// Colle un texte. `over` : la sélection attendue, relue avant de l'écraser. Si elle a changé, `instead` met le texte dans le presse-papiers.
    static func paste(_ t: String, over: String?, _ d: Desk, pause: Double, instead: () -> Void) async -> Outcome {
        for _ in 0..<70 where busy { try? await Task.sleep(for: .milliseconds(100)) }
        begin(d)
        let b = d.board, old = BoardCopy.keep(b)
        if let over {
            let n = b.changeCount, from = now
            ask(d)
            while b.changeCount == n, now - from < d.quick { try? await Task.sleep(for: .milliseconds(30)) }
            let came = b.changeCount != n, found = came ? await text(b) : nil
            if came { answered(found ?? "") }
            guard same(found, over) else {
                if came { old.give(back: b) }
                let late = (due, known.union([over]))
                end(d)
                instead()
                // Une réponse en retard écraserait le résultat qui vient d'être copié.
                if late.0 > 0 { (due, known) = late; d.hold(); watch(d, BoardCopy.keep(b)) }
                return .changed
            }
        }
        BoardCopy.pass(t, b)
        let mine = b.changeCount
        d.paste()
        // L'app lit le presse-papiers à son rythme : le rendre trop tôt collerait l'ancien contenu.
        try? await Task.sleep(for: .seconds(pause))
        var intact = b.changeCount == mine
        // Une réponse à une lecture d'avant est arrivée pendant le collage.
        if !intact, due > 0, awaited(b) { due -= 1; intact = true }
        if intact { old.give(back: b); finish(d, old) } else { end(d, look: true) }
        return .pasted
    }

    private static func begin(_ d: Desk) {
        if let w = watched {
            // Une réponse arrivée depuis le dernier regard : la copie de l'utilisateur doit être rendue avant d'être gardée de nouveau.
            if w.board.changeCount != seen { settle(w, his: false) }
            watcher?.cancel()
            (watcher, watched, kept) = (nil, nil, nil)
            w.release(false)
        } else {
            (due, known) = (0, [])
        }
        busy = true
        again = false
        d.hold()
    }
    private static func awaited(_ b: NSPasteboard) -> Bool { let t = b.string(forType: .string); return known.contains { same(t, $0) } }
    private static func ask(_ d: Desk) { due += 1; d.copy() }
    private static func answered(_ t: String) { due -= 1; if !t.isEmpty { known.insert(t) } }
    private static func end(_ d: Desk, look: Bool = false) { (due, known) = (0, []); d.release(look); busy = false }
    /// Chaque ⌘C envoyé peut encore recevoir sa réponse : tant qu'il en manque, `old` est surveillé.
    private static func finish(_ d: Desk, _ old: BoardCopy) { if due > 0 { busy = false; watch(d, old) } else { end(d) } }
    /// Attend les réponses en retard, historique arrêté. À chacune, `old` revient à sa place.
    private static func watch(_ d: Desk, _ old: BoardCopy) {
        (watched, kept, seen) = (d, old, d.board.changeCount)
        let end = now + d.late
        watcher = Task { @MainActor in
            var touch = Touch(held: true)
            while due > 0, now < end {
                touch.look(d)
                try? await Task.sleep(for: .milliseconds(30))
                // Un nouvel emprunt a pris la suite et a déjà rendu la main à l'historique.
                if Task.isCancelled { return }
                guard d.board.changeCount != seen else { continue }
                _ = await text(d.board)      // l'app finit d'écrire
                if Task.isCancelled { return }
                settle(d, his: touch.recent)
                touch = Touch(held: true)
            }
            (watcher, watched, kept) = (nil, nil, nil)
            d.release(false)
        }
    }
    /// Un nouveau contenu pendant la surveillance. La réponse attendue est effacée ; tout le reste devient ce qu'il faudra rendre.
    private static func settle(_ d: Desk, his: Bool) {
        let b = d.board, empty = (b.types ?? []).isEmpty
        // Encore vide : l'app a commencé sa réponse. Dans le doute (autre texte, image, fichiers), rien n'est effacé.
        if !his, !d.ours(), empty || awaited(b) {
            due -= 1
            kept?.give(back: b)
        } else {
            d.release(true)
            d.hold()
            kept = BoardCopy.keep(b)
        }
        seen = b.changeCount
    }
    /// L'app vide d'abord le presse-papiers, puis écrit : lire entre les deux ne donnerait rien.
    private static func text(_ b: NSPasteboard) async -> String? {
        for _ in 0..<12 {
            try? await Task.sleep(for: .milliseconds(25))
            if let t = b.string(forType: .string) { return t }
        }
        return nil
    }
    private static func same(_ a: String?, _ b: String) -> Bool {
        a?.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
            == b.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
    }
}
