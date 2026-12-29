import AppKit

// Place des fenêtres sur un écran externe : retenue avant le débranchement, rendue quand l'écran revient.
// Éteint au départ. Tout reste en mémoire vive et disparaît avec Bulle.

/// Une fenêtre et sa place, comptée depuis le coin haut gauche de son écran : la disposition des écrans peut changer entre-temps.
struct WindowSpot: Equatable { let window: UInt32, pid: pid_t, screen: String, frame: CGRect }

/// Ce qu'il faut savoir d'un branchement, sans écran ni autorisation : c'est ce que les essais vérifient.
struct ScreenMemory {
    /// Une photo par ensemble d'écrans.
    private(set) var kept: [String: [WindowSpot]] = [:]
    private var order: [String] = []
    private var fresh: (key: String, spots: [WindowSpot])?

    static func key(_ screens: [String: CGRect]) -> String { screens.keys.sorted().joined(separator: "+") }

    /// Une photo n'est gardée qu'à la suivante, si les écrans n'ont pas bougé entre les deux.
    /// Celle prise pendant un débranchement, quand macOS a déjà tout déplacé, est ainsi jetée.
    mutating func note(_ screens: [String: CGRect], _ spots: [WindowSpot]) {
        let k = Self.key(screens)
        if let f = fresh, f.key == k {
            // Une fenêtre d'un autre bureau n'est pas sur la photo : sa dernière place connue reste valable.
            let seen = Set(f.spots.map(\.window)), old = (kept[k] ?? []).filter { !seen.contains($0.window) }
            kept[k] = f.spots + old.prefix(200)
            order.removeAll { $0 == k }
            order.append(k)
            while order.count > 6 { kept[order.removeFirst()] = nil }
        }
        fresh = (k, spots)
    }
    /// Un changement commence : la photo en attente n'est plus sûre.
    mutating func drop() { fresh = nil }

    /// Fenêtres à remettre après le passage de `before` à `now` : celles d'un écran revenu, et celles qu'un écran parti a chassées.
    func plan(before: [String: CGRect], now: [String: CGRect]) -> [WindowSpot] {
        let a = Set(before.keys), b = Set(now.keys)
        guard a != b, let memory = kept[Self.key(now)] else { return [] }
        let back = b.subtracting(a), gone = a.subtracting(b)
        let chased = Set((kept[Self.key(before)] ?? []).filter { gone.contains($0.screen) }.map(\.window))
        return memory.filter { back.contains($0.screen) || chased.contains($0.window) }
    }

    /// Écran qui contient la plus grande part de ce rectangle.
    static func screen(of r: CGRect, _ screens: [String: CGRect]) -> String? {
        let l = screens.map { (id, f) -> (String, CGFloat) in
            let i = f.intersection(r); return (id, i.isNull ? 0 : i.width * i.height)
        }
        return l.filter { $0.1 > 0 }.max { ($0.1, $1.0) < ($1.1, $0.0) }?.0
    }
    /// Place réelle sur l'écran d'aujourd'hui, ramenée dedans s'il est devenu plus petit.
    static func rect(_ s: WindowSpot, _ screens: [String: CGRect]) -> CGRect? {
        guard let f = screens[s.screen] else { return nil }
        let w = min(s.frame.width, f.width), h = min(s.frame.height, f.height)
        let x = min(max(s.frame.minX, 0), f.width - w), y = min(max(s.frame.minY, 0), f.height - h)
        // Une fenêtre à cheval sur deux écrans garde sa place tant que la moitié en reste visible ici.
        let own = CGRect(x: f.minX + s.frame.minX, y: f.minY + s.frame.minY, width: s.frame.width, height: s.frame.height), seen = own.intersection(f)
        if w == own.width, h == own.height, !seen.isNull, seen.width * seen.height >= own.width * own.height * 0.49 { return own }
        return CGRect(x: f.minX + x, y: f.minY + y, width: w, height: h)
    }
}

final class ScreenReturn {
    static let shared = ScreenReturn()
    private var memory = ScreenMemory(), last: [String: CGRect] = [:], on = false, frozen = false, work: DispatchWorkItem?, observer: Any?

    /// Écrans reconnus par leur identifiant matériel, en coordonnées des fenêtres (origine en haut à gauche).
    static func screens() -> [String: CGRect] {
        var ids = [CGDirectDisplayID](repeating: 0, count: 16), n: UInt32 = 0
        guard CGGetActiveDisplayList(16, &ids, &n) == .success else { return [:] }
        return Dictionary(ids.prefix(Int(n)).map { (uuid($0), CGDisplayBounds($0)) }, uniquingKeysWith: { a, _ in a })
    }
    private static func uuid(_ d: CGDirectDisplayID) -> String {
        guard let u = CGDisplayCreateUUIDFromDisplayID(d)?.takeRetainedValue() else { return "\(d)" }
        return CFUUIDCreateString(nil, u) as String
    }

    func update() {
        let wanted = opt("place.back")
        guard wanted != on else { return }
        on = wanted
        if wanted {
            last = Self.screens()
            CGDisplayRegisterReconfigurationCallback(screenWillChange, nil)
            observer = NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) {
                [weak self] _ in self?.changed()
            }
            photo()
        } else {
            CGDisplayRemoveReconfigurationCallback(screenWillChange, nil)
            observer.map(NotificationCenter.default.removeObserver)
            observer = nil
            work?.cancel()
            memory = ScreenMemory()
            frozen = false
        }
    }

    /// Au rythme de Bulle, avec la liste de fenêtres qu'elle vient de lire pour le dock : aucun coût en plus, aucune autorisation.
    func photo(_ list: [[String: Any]] = WinList.get()) {
        guard on, !frozen else { return }
        let s = Self.screens()
        guard ScreenMemory.key(s) == ScreenMemory.key(last) else { return }
        memory.note(s, Self.spots(list, s))
    }
    static func spots(_ l: [[String: Any]], _ screens: [String: CGRect]) -> [WindowSpot] {
        l.prefix(400).compactMap { w in
            guard w[kCGWindowLayer as String] as? Int == 0, let id = w[kCGWindowNumber as String] as? UInt32,
                let pid = w[kCGWindowOwnerPID as String] as? pid_t, pid != getpid(),
                let b = w[kCGWindowBounds as String] as? NSDictionary, let r = CGRect(dictionaryRepresentation: b), r.width > 80, r.height > 60,
                let s = ScreenMemory.screen(of: r, screens), let f = screens[s]
            else { return nil }
            return WindowSpot(window: id, pid: pid, screen: s, frame: r.offsetBy(dx: -f.minX, dy: -f.minY))
        }
    }

    /// macOS prévient juste avant de réorganiser les écrans : plus aucune photo tant que tout n'est pas posé.
    fileprivate func freeze() {
        frozen = true
        memory.drop()
        settle()
    }
    private func changed() { frozen = true; memory.drop(); settle() }
    /// macOS envoie plusieurs avis et finit de ranger les fenêtres ensuite : on agit trois secondes après le dernier.
    private func settle() {
        work?.cancel()
        let w = DispatchWorkItem { [weak self] in self?.restore() }
        work = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 3, execute: w)
    }
    private func restore() {
        let before = last, now = Self.screens()
        last = now
        frozen = false
        guard on else { return }
        // Une disposition choisie pour cet écran dans les réglages passe avant.
        let back = Set(now.keys).subtracting(before.keys),
            names = NSScreen.screens.filter { back.contains(Self.uuid(Display.id($0))) }.map { LauncherModel.fold($0.localizedName) }
        guard !optPairs("place.screens").contains(where: { names.contains(LauncherModel.fold($0.0)) }) else { return }
        put(memory.plan(before: before, now: now), now, quiet: true)
    }
    /// À la demande : toutes les fenêtres connues pour les écrans branchés en ce moment.
    func again() {
        guard on else {
            Toast.show("macwindow.on.rectangle", "Bulle ne retient pas encore la place des fenêtres", seconds: 8, button: "Activer") {
                setOpt("place.back", true)
            }
            return
        }
        let now = Self.screens()
        put(memory.kept[ScreenMemory.key(now)] ?? [], now, quiet: false)
    }

    private func put(_ l: [WindowSpot], _ screens: [String: CGRect], quiet: Bool) {
        guard !l.isEmpty else { if !quiet { Toast.show("macwindow", "Aucune place retenue pour ces écrans", seconds: 3) }; return }
        guard AXIsProcessTrusted() else { Toast.show("hand.raised", "Autorise l'accessibilité pour placer les fenêtres"); return }
        DispatchQueue.global(qos: .userInitiated).async {
            var moves: [(AXUIElement, CGRect, CGRect)] = []
            for (pid, spots) in Dictionary(grouping: l, by: \.pid) {
                guard let app = NSRunningApplication(processIdentifier: pid) else { continue }
                let windows = Dictionary(
                    AppWindows.list(app).filter { !$0.minimized }.map { (AppWindows.id($0.element), $0.element) }, uniquingKeysWith: { a, _ in a })
                for s in spots {
                    guard let w = windows[s.window], let r = ScreenMemory.rect(s, screens), let was = AppWindows.frame(w) else { continue }
                    if abs(was.minX - r.minX) + abs(was.minY - r.minY) + abs(was.width - r.width) + abs(was.height - r.height) > 6 {
                        moves.append((w, r, was))
                    }
                }
            }
            moves.forEach { AppWindows.setFrame($0.0, $0.1) }
            DispatchQueue.main.async {
                guard !moves.isEmpty else { if !quiet { Toast.show("checkmark", "Les fenêtres sont déjà à leur place", seconds: 2) }; return }
                Toast.show("macwindow.on.rectangle", trFormat("Fenêtres remises à leur place : %d", moves.count), seconds: 6, button: "Annuler") {
                    moves.forEach { AppWindows.setFrame($0.0, $0.2) }
                }
            }
        }
    }
}
/// Appelée par macOS. Une fonction simple : la même doit pouvoir être retirée.
private func screenWillChange(_ d: CGDirectDisplayID, _ f: CGDisplayChangeSummaryFlags, _ info: UnsafeMutableRawPointer?) {
    if Thread.isMainThread { ScreenReturn.shared.freeze() } else { DispatchQueue.main.async { ScreenReturn.shared.freeze() } }
}
