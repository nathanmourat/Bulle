import AppKit
import AVFoundation
import ScreenCaptureKit
import SwiftUI

let screenOptions = OptGroup(name: "Écrans", symbol: "display", list: [
    tog("scr.memory", "Rappeler les réglages de chaque écran", "Résolution et luminosité, quand l'écran est rebranché."),
    rows("scr.edges", "Position du dock par écran", "Nom de l'écran = bas, gauche ou droite.", then: { Prefs.shared.rebuild() }),
    rows("scr.sizes", "Taille des icônes par écran", "Nom de l'écran = 30 à 72.", then: { Prefs.shared.rebuild() }),
    pick("scr.warm", "Teinte chaude le soir", "Réglée par Bulle, en plus de Night Shift.", ["Désactivée", "Selon l'horaire", "Toujours"], then: { Warm.update() }),
    field("scr.warmHours", "Horaire de la teinte chaude", "", "20:00-07:00", then: { Warm.update() }),
    num("scr.warmth", "Force de la teinte", "", 50, 5...100, 5, "%", then: { Warm.update() }),
    pick("scr.dim", "Assombrir", "", ["Rien", "Les écrans sans curseur", "Tout sauf la fenêtre active"], then: { Shade.shared.update() }),
    num("scr.dimBy", "Force de l'assombrissement", "", 45, 5...90, 5, "%", then: { Shade.shared.update() }),
    pick("scr.cornerKey", "Coins actifs seulement avec", "", ["Rien à tenir", "⌘", "⌥", "⌃", "⇧"]),
    rows("scr.corners", "Coins actifs", "Haut gauche, haut droite, bas gauche ou bas droite = action.", then: { Corners.load() }),
    tog("scr.shake", "Entourer le curseur quand je secoue la souris"),
    field("scr.wallFolder", "Fond d'écran : dossier d'images", "Une image différente chaque jour. Vide : Bulle ne touche pas au fond d'écran.", "", then: { Walls.apply() }),
    rows("scr.wallHours", "Fond d'écran selon l'heure", "07:00-19:00 = /chemin/image.jpg", then: { Walls.apply() }),
    rows("scr.wallProfiles", "Fond d'écran par profil", "Profil = /chemin/image.jpg", then: { Walls.apply() }),
    field("scr.wallVideo", "Fond animé", "Chemin d'une vidéo, jouée sans son derrière les icônes. En pause sur batterie.", "", then: { LiveWall.shared.update() }),
    tog("scr.notch", "Masquer l'encoche par une bande noire", "", then: { Notch.shared.update() }),
    tog("scr.notchMusic", "Commandes de musique sous l'encoche", "Au survol de l'encoche.", then: { Corners.load() }),
    tog("scr.notchDrop", "Étagère toujours ouverte sous l'encoche"),
    num("scr.saver", "Écran de veille avec l'heure et l'agenda", "Après … minutes sans rien toucher. 0 : jamais.", 0, 0...60, 1, "min"),
])

// MARK: - Écrans, résolutions, luminosité

struct Display: Identifiable, Equatable {
    let id: CGDirectDisplayID; let name: String; let frame: CGRect
    var main: Bool { CGDisplayIsMain(id) != 0 }
    var builtin: Bool { CGDisplayIsBuiltin(id) != 0 }
    var uuid: String { (CGDisplayCreateUUIDFromDisplayID(id)?.takeRetainedValue()).map { CFUUIDCreateString(nil, $0) as String } ?? "\(id)" }
    static func id(_ s: NSScreen) -> CGDirectDisplayID { s.deviceDescription[.init("NSScreenNumber")] as? CGDirectDisplayID ?? 0 }
    static var all: [Display] { NSScreen.screens.map { Display(id: id($0), name: $0.localizedName, frame: CGDisplayBounds(id($0))) } }
    var modes: [CGDisplayMode] {
        let l = CGDisplayCopyAllDisplayModes(id, [kCGDisplayShowDuplicateLowResolutionModes: true] as CFDictionary) as? [CGDisplayMode] ?? []
        var seen: Set<String> = []
        return l.filter { $0.isUsableForDesktopGUI() }.sorted { ($0.width, $0.pixelWidth, $0.refreshRate) > ($1.width, $1.pixelWidth, $1.refreshRate) }.filter { seen.insert(Self.label($0)).inserted }
    }
    static func label(_ m: CGDisplayMode) -> String { "\(m.width) × \(m.height)" + (m.refreshRate > 0 ? ", \(Int(m.refreshRate.rounded())) Hz" : "") + (m.pixelWidth > m.width ? ", net" : "") }
    static func key(_ m: CGDisplayMode) -> String { "\(m.width)x\(m.height)x\(m.pixelWidth)x\(Int(m.refreshRate.rounded()))" }
}
struct ScreenMemo: Codable, Equatable { var uuid = "", mode = "", light = -1.0 }
enum Displays {
    static let book = Stored<ScreenMemo>("ecrans", like: ScreenMemo())
    static func memo(_ d: Display) -> ScreenMemo { book.list.first { $0.uuid == d.uuid } ?? ScreenMemo(uuid: d.uuid) }
    static func save(_ m: ScreenMemo) { book.list.removeAll { $0.uuid == m.uuid }; book.list.append(m) }

    static func set(_ d: Display, _ m: CGDisplayMode) -> Bool {
        var c: CGDisplayConfigRef?
        guard CGBeginDisplayConfiguration(&c) == .success else { return false }
        CGConfigureDisplayWithDisplayMode(c, d.id, m, nil)
        return CGCompleteDisplayConfiguration(c, .permanently) == .success
    }
    /// Revient en arrière au bout de 12 secondes si l'utilisateur ne confirme pas.
    static func tryMode(_ d: Display, _ m: CGDisplayMode) {
        guard let old = CGDisplayCopyDisplayMode(d.id), Display.key(old) != Display.key(m), set(d, m) else { return }
        var kept = false
        Toast.show("display", "Garder \(Display.label(m)) ?", seconds: 12, button: "Garder") { kept = true; var x = memo(d); x.mode = Display.key(m); save(x) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 12.5) { if !kept { _ = set(d, old) } }
    }
    static func makeMain(_ d: Display) {
        var c: CGDisplayConfigRef?
        guard !d.main, CGBeginDisplayConfiguration(&c) == .success else { return }
        for x in Display.all { CGConfigureDisplayOrigin(c, x.id, Int32(x.frame.minX - d.frame.minX), Int32(x.frame.minY - d.frame.minY)) }
        let ok = CGCompleteDisplayConfiguration(c, .permanently) == .success
        Toast.show("display", ok ? "\(d.name) est l'écran principal" : "macOS a refusé", seconds: 3)
    }
    private static var known: Set<String> = []
    static func changed() {
        let l = Display.all, new = l.filter { !known.contains($0.uuid) }, first = known.isEmpty
        known = Set(l.map(\.uuid)); Shade.shared.update(); Notch.shared.update(); LiveWall.shared.update(); Warm.update()
        guard !first, opt("scr.memory") else { return }
        for d in new { let m = memo(d); if let x = d.modes.first(where: { Display.key($0) == m.mode }) { _ = set(d, x) }; if m.light >= 0 { setLight(d, Float(m.light)) } }
    }
    static func light(_ d: Display) -> Float { d.builtin ? Private.brightness ?? 1 : Float(memo(d).light < 0 ? 1 : memo(d).light) }
    static func setLight(_ d: Display, _ v: Float) {
        if d.builtin { Status.shared.setBrightness(v) } else { DDC.set(d, v); }
        var m = memo(d); m.light = Double(v); save(m)
    }
    static func modeMenu(_ d: Display) { let m = Pop(), now = CGDisplayCopyDisplayMode(d.id).map(Display.key); for x in d.modes.prefix(30) { m.add(Display.label(x), Display.key(x) == now) { tryMode(d, x) } }; m.popUp() }
    static func show() { ToolWindow.show("Écrans", CGSize(width: 520, height: 480)) { DisplaysView() } }
}
/// Commande de luminosité envoyée au moniteur par le câble (norme DDC/CI, puces Apple).
enum DDC {
    private static func f<T>(_ n: String, _ t: T.Type) -> T? { dlsym(UnsafeMutableRawPointer(bitPattern: -2), n).map { unsafeBitCast($0, to: t) } }
    static func packet(_ code: UInt8, _ v: UInt16) -> [UInt8] { var p: [UInt8] = [0x84, 0x03, code, UInt8(v >> 8), UInt8(v & 255)]; p.append(p.reduce(0x6E ^ 0x51, ^)); return p }
    static func set(_ d: Display, _ v: Float) {
        guard let make = f("IOAVServiceCreateWithService", (@convention(c) (CFAllocator?, io_service_t) -> Unmanaged<AnyObject>?).self),
            let write = f("IOAVServiceWriteI2C", (@convention(c) (AnyObject, UInt32, UInt32, UnsafeMutableRawPointer, UInt32) -> Int32).self)
        else { return }
        let index = Display.all.filter { !$0.builtin }.firstIndex { $0.id == d.id } ?? 0
        var it: io_iterator_t = 0, n = 0; guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("DCPAVServiceProxy"), &it) == KERN_SUCCESS else { return }
        defer { IOObjectRelease(it) }
        while case let s = IOIteratorNext(it), s != 0 {
            defer { IOObjectRelease(s) }
            guard IORegistryEntryCreateCFProperty(s, "Location" as CFString, nil, 0)?.takeRetainedValue() as? String == "External" else { continue }
            if n == index, let a = make(nil, s)?.takeRetainedValue() { var p = packet(0x10, UInt16(max(0, min(1, v)) * 100)); _ = write(a, 0x37, 0x51, &p, UInt32(p.count)); return }
            n += 1
        }
    }
}
private struct DisplaysView: View {
    @ObservedObject private var book = Displays.book
    @StateObject private var tick = Box(0)
    var body: some View {
        let l = Display.all, box = l.reduce(CGRect.null) { $0.union($1.frame) }, k = min(460 / max(box.width, 1), 150 / max(box.height, 1))
        ScrollView { VStack(alignment: .leading, spacing: 14) {
                ZStack(alignment: .topLeading) {
                    ForEach(l) { d in
                        RoundedRectangle(cornerRadius: 6).fill(d.main ? Color.accentColor.opacity(0.5) : .gray.opacity(0.35)).overlay { Text(d.name).font(.caption).multilineTextAlignment(.center) }
                            .frame(width: d.frame.width * k - 3, height: d.frame.height * k - 3).offset(x: (d.frame.minX - box.minX) * k, y: (d.frame.minY - box.minY) * k)
                    }
                }.frame(width: box.width * k, height: box.height * k, alignment: .topLeading).accessibilityLabel("Disposition des écrans")
            ForEach(l) { d in
                VStack(alignment: .leading) {
                        HStack {
                            Text(d.name).font(.headline); if d.main { Text("principal").font(.caption).foregroundStyle(.secondary) }; Spacer(); Button("Résolution…") { Displays.modeMenu(d) }
                            if !d.main { Button("Rendre principal") { Displays.makeMain(d) } }
                        }
                    HStack { Image(systemName: "sun.min"); Slider(value: Binding(get: { Displays.light(d) }, set: { Displays.setLight(d, $0); tick.v += 1 }), in: 0...1); Image(systemName: "sun.max") }
                        HStack {
                            Toggle(
                                "Écran noir",
                                isOn: Binding(
                                    get: { Shade.shared.black.contains(d.id) },
                                    set: {
                                        if $0 { Shade.shared.black.insert(d.id) } else { Shade.shared.black.remove(d.id) }; Shade.shared.update(); tick.v += 1
                                    })
                            ).disabled(l.count < 2); Spacer(); Button("Amener le curseur ici") { CursorTools.center(d) }
                        }
                }.padding(10).background(.quaternary.opacity(0.4), in: .rect(cornerRadius: 12))
            }
            HStack { Button("Disposition dans macOS…") { Run.settings("com.apple.Displays-Settings.extension") }; Button("iPad en second écran…") { Sidecar.menu() } }
            Text("La luminosité d'un écran externe passe par le câble. Certains moniteurs et adaptateurs l'ignorent.").font(.caption).foregroundStyle(.secondary)
        }.frame(maxWidth: .infinity, alignment: .leading) }
    }
}
/// iPad en second écran, par une voie non documentée. À défaut, ouvre les réglages.
enum Sidecar {
    static func menu() {
        _ = dlopen("/System/Library/PrivateFrameworks/SidecarCore.framework/SidecarCore", RTLD_LAZY)
        func call(_ o: AnyObject, _ s: String) -> AnyObject? { let k = NSSelectorFromString(s); return o.responds(to: k) ? o.perform(k)?.takeUnretainedValue() : nil }
        guard let c = NSClassFromString("SidecarDisplayManager") as? NSObject.Type, let m = call(c, "sharedManager"), let l = call(m, "devices") as? [NSObject], !l.isEmpty else {
            Toast.show("ipad.landscape", "Aucun iPad à proximité", seconds: 5, button: "Réglages") { Run.settings("com.apple.Displays-Settings.extension") }; return
        }
        let p = Pop(), on = call(m, "connectedDevices") as? [NSObject] ?? []
        for d in l {
            let used = on.contains(d), s = NSSelectorFromString(used ? "disconnectFromDevice:completion:" : "connectToDevice:completion:")
            p.add((used ? "Déconnecter " : "Connecter ") + ((call(d, "name") as? String) ?? "iPad"), used) {
                let done: @convention(block) (NSError?) -> Void = { e in DispatchQueue.main.async { if e != nil { Toast.show("ipad.landscape", "L'iPad a refusé la connexion") } } }
                if m.responds(to: s) { _ = m.perform(s, with: d, with: done) }
            }
        }
        p.popUp()
    }
}

/// Teinte chaude posée sur la table de couleurs. macOS la retire de lui-même quand Bulle s'arrête.
enum Warm {
    private static var on = false
    /// Part de rouge, de vert et de bleu gardée.
    static func factors(_ s: Double) -> (r: Float, g: Float, b: Float) { (1, Float(1 - 0.32 * s), Float(1 - 0.68 * s)) }
    static func update() {
        let m = optI("scr.warm"), want = m == 2 || m == 1 && Hours.now([optS("scr.warmHours")])
        guard want || on else { return }
        CGDisplayRestoreColorSyncSettings(); on = want
        guard want else { return }
        let f = factors(optN("scr.warmth") / 100)
        for d in Display.all {
            var r = [Float](repeating: 0, count: 256), g = r, b = r, n: UInt32 = 0
            guard CGGetDisplayTransferByTable(d.id, 256, &r, &g, &b, &n) == .success, n > 0 else { continue }
            CGSetDisplayTransferByTable(d.id, n, r.map { $0 * f.r }, g.map { $0 * f.g }, b.map { $0 * f.b })
        }
    }
    static func stop() { if on { CGDisplayRestoreColorSyncSettings(); on = false } }
}

// MARK: - Voiles posés sur l'écran

/// Fenêtre transparente qui couvre un écran.
final class Veil: NSPanel {
    var keys = false, escape: () -> Void = {}
    override var canBecomeKey: Bool { keys }
    override func cancelOperation(_ sender: Any?) { escape() }
    init<V: View>(_ frame: CGRect, level: NSWindow.Level = .screenSaver, clicks: Bool = false, _ v: V) {
        super.init(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false; backgroundColor = .clear; hasShadow = false; ignoresMouseEvents = !clicks; self.level = level; isReleasedWhenClosed = false
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        contentView = NSHostingView(rootView: v.frame(maxWidth: .infinity, maxHeight: .infinity).ignoresSafeArea()); setFrame(frame, display: false)
    }
}
final class Shade {
    static let shared = Shade()
    var black: Set<CGDirectDisplayID> = [], cinema = false, reading = false
    private var veils: [Veil] = [], focus: [Veil] = [], timer: Timer?, last: CGWindowID = 0, lastScreen: CGDirectDisplayID = 0
    func update() {
        (veils + focus).forEach { $0.close() }; veils = []; focus = []; timer?.invalidate(); timer = nil; last = 0
        let l = NSScreen.screens, by = optN("scr.dimBy") / 100, mode = optI("scr.dim")
        for s in l where black.contains(Display.id(s)) && l.count > 1 { veils.append(Veil(s.frame, Color.black)) }
        if reading { for s in l { veils.append(Veil(s.frame, Color(red: 1, green: 0.86, blue: 0.62).opacity(0.16))) } }
        if cinema || mode == 2 { for s in l { focus.append(Veil(s.frame, level: .normal, Color.black.opacity(cinema ? 1 : by))) } }
        else if mode == 1, l.count > 1 {
            let p = NSEvent.mouseLocation; lastScreen = l.first { $0.frame.contains(p) }.map(Display.id) ?? 0
            for s in l where Display.id(s) != lastScreen { veils.append(Veil(s.frame, Color.black.opacity(by))) }
        }
        veils.forEach { $0.orderFrontRegardless() }
        guard !focus.isEmpty || mode == 1 && l.count > 1 else { return }
        place()
        timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in self?.place() }; timer?.tolerance = 0.2
    }
    /// Glisse le voile juste sous la fenêtre active.
    func place() {
        if focus.isEmpty { let p = NSEvent.mouseLocation; if let s = NSScreen.screens.first(where: { $0.frame.contains(p) }), Display.id(s) != lastScreen { update() }; return }
        guard let a = NSWorkspace.shared.frontmostApplication, let w = Self.window(a.processIdentifier), w != last else { return }
        last = w; focus.forEach { $0.order(.below, relativeTo: Int(w)) }
    }
    /// Première fenêtre ordinaire de l'app, de l'avant vers l'arrière.
    static func window(_ p: pid_t) -> CGWindowID? {
        WinList.get()
            .first { $0[kCGWindowOwnerPID as String] as? pid_t == p && $0[kCGWindowLayer as String] as? Int == 0 }?[kCGWindowNumber as String] as? CGWindowID
    }
    func toggleCinema() { cinema.toggle(); update(); Toast.show("film", cinema ? "Mode cinéma" : "Mode cinéma terminé", seconds: 2) }
    func toggleReading() { reading.toggle(); update(); Toast.show("book", reading ? "Mode lecture" : "Mode lecture terminé", seconds: 2) }
}
/// Mode présentation : ni dock, ni widgets, ni messages.
enum Stage {
    static private(set) var on = false
    static func toggle() {
        on.toggle()
        if on { Toast.show("rectangle.inset.filled.and.person.filled", "Mode présentation. Refais la même commande pour en sortir.", seconds: 3) }
        if on { Awake.shared.start() } else { Awake.shared.stop() }
        DispatchQueue.main.asyncAfter(deadline: .now() + (on ? 3 : 0)) { Widgets.shared.sync(); NotificationCenter.default.post(name: .init("bulle.visibilite"), object: nil) }
        Focus.toggle()
    }
}

// MARK: - Curseur

enum CursorTools {
    static func center(_ d: Display) { CGWarpMouseCursorPosition(CGPoint(x: d.frame.midX, y: d.frame.midY)); CGAssociateMouseAndMouseCursorPosition(1); ring() }
    static func next() {
        let l = Display.all; guard l.count > 1 else { Toast.show("display", "Un seul écran est branché"); return }
        let p = CGEvent(source: nil)?.location ?? .zero, i = l.firstIndex { $0.frame.contains(p) } ?? 0; center(l[(i + 1) % l.count])
    }
    static func ring() {
        let p = NSEvent.mouseLocation, v = Veil(CGRect(x: p.x - 110, y: p.y - 110, width: 220, height: 220), RingView())
        v.orderFrontRegardless(); DispatchQueue.main.asyncAfter(deadline: .now() + 1.1) { v.close() }
    }
    private struct RingView: View {
        @StateObject private var s = Box(1.0)
        var body: some View { Circle().strokeBorder(Color.accentColor, lineWidth: 6).scaleEffect(s.v).opacity(0.9).onAppear { withAnimation(.easeIn(duration: 0.9)) { s.v = 0.15 } } }
    }
    // Secousse : quatre changements de sens en moins d'une demi-seconde.
    private static var turns: [Double] = [], lastX = 0.0, way = 0.0, shown = 0.0
    static func shake(_ x: Double, _ t: Double) -> Bool {
        let d = x - lastX; lastX = x; guard abs(d) > 6 else { return false }
        if d.sign != way.sign || way == 0 { turns.append(t) }; way = d
        turns.removeAll { t - $0 > 0.6 }
        guard turns.count >= 5, t - shown > 1.5 else { return false }
        shown = t; turns = []; return true
    }
    // Curseur gardé sur l'écran où il se trouve.
    static var cage: CGRect?
    static func toggleCage() {
        if cage != nil { cage = nil; Corners.load(); Toast.show("cursorarrow", "Curseur libre", seconds: 2); return }; let p = CGEvent(source: nil)?.location ?? .zero
        cage = Display.all.first { $0.frame.contains(p) }?.frame; Corners.load(); Toast.show("lock", "Curseur gardé sur cet écran", seconds: 3)
    }
}
enum Corners {
    private static var map: [Int: String] = [:], inside = -1, shakes = false, music = false
    static var wanted = false
    static func load() {
        map = Dictionary(optPairs("scr.corners").compactMap { k, v in index(k).map { ($0, v) } }, uniquingKeysWith: { $1 })
        shakes = opt("scr.shake"); music = opt("scr.notchMusic")
        wanted = !map.isEmpty || shakes || music || CursorTools.cage != nil
    }
    /// 0 haut gauche, 1 haut droite, 2 bas gauche, 3 bas droite.
    static func index(_ s: String) -> Int? {
        let q = LauncherModel.fold(s); guard q.contains("haut") || q.contains("bas"), q.contains("gauche") || q.contains("droit") else { return nil }
        return (q.contains("bas") ? 2 : 0) + (q.contains("droit") ? 1 : 0)
    }
    static func corner(_ p: CGPoint, _ f: CGRect) -> Int { let l = p.x < f.minX + 3, r = p.x > f.maxX - 4, t = p.y > f.maxY - 3, b = p.y < f.minY + 4; return t && l ? 0 : t && r ? 1 : b && l ? 2 : b && r ? 3 : -1 }
    static func moved(_ e: NSEvent) {
        let p = NSEvent.mouseLocation
        if shakes, CursorTools.shake(p.x, e.timestamp) { CursorTools.ring() }
        if let c = CursorTools.cage, let q = e.cgEvent?.location ?? CGEvent(source: nil)?.location, !c.contains(q) { CGWarpMouseCursorPosition(CGPoint(x: min(max(q.x, c.minX + 1), c.maxX - 2), y: min(max(q.y, c.minY + 1), c.maxY - 2))) }
        guard !map.isEmpty || music, let s = NSScreen.screens.first(where: { NSMouseInRect(p, $0.frame, false) }) else { return }
        if music, let n = Notch.rect(s), n.insetBy(dx: -4, dy: -2).contains(p), !Media.shared.flash, !Media.shared.title.isEmpty { Media.shared.showFlash() }
        let i = corner(p, s.frame); guard i != inside else { return }; inside = i
        guard let d = map[i] else { return }
        let k = optI("scr.cornerKey"); if k > 0, !e.modifierFlags.contains([.command, .option, .control, .shift][k - 1]) { return }
        Deed.run(d)
    }
}

// MARK: - Outils posés sur l'écran

final class ScreenTools: ObservableObject {
    static let shared = ScreenTools()
    @Published var mouse = CGPoint.zero
    @Published var typed = ""
    @Published var shot: CGImage?
    private var windows: [String: [Veil]] = [:], monitors: [String: [Any]] = [:], timers: [String: Timer] = [:]
    func isOn(_ k: String) -> Bool { windows[k] != nil }
    func off(_ k: String) { windows[k]?.forEach { $0.close() }; windows[k] = nil; monitors[k]?.forEach { NSEvent.removeMonitor($0) }; monitors[k] = nil; timers[k]?.invalidate(); timers[k] = nil }
    private func on<V: View>(_ k: String, clicks: Bool = false, _ v: @escaping (NSScreen) -> V) {
        windows[k] = NSScreen.screens.map { s in
            let w = Veil(s.frame, clicks: clicks, v(s)); if clicks { w.keys = true; w.escape = { [weak self] in self?.off(k) } }; w.orderFrontRegardless()
            if clicks, s == NSScreen.main { w.makeKey() }; return w
        }
    }
    private func follow(_ k: String) {
        mouse = NSEvent.mouseLocation
        monitors[k, default: []].append(
            contentsOf: [
                NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged]) { [weak self] _ in self?.mouse = NSEvent.mouseLocation },
                NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged]) { [weak self] e in
                    self?.mouse = NSEvent.mouseLocation; return e
                }
            ].compactMap { $0 })
    }
    static func local(_ p: CGPoint, _ s: NSScreen) -> CGPoint { CGPoint(x: p.x - s.frame.minX, y: s.frame.maxY - p.y) }

    func grid() { if isOn("grille") { off("grille") } else { on("grille") { _ in GridLines() } } }
    func ruler() { if isOn("regle") { off("regle") } else { on("regle") { RulerLine(screen: $0) }; follow("regle") } }
    func spot() { if isOn("projecteur") { off("projecteur") } else { on("projecteur") { SpotView(screen: $0) }; follow("projecteur") } }
    func measure() { if isOn("mesure") { off("mesure") } else { on("mesure", clicks: true) { MeasureView(scale: $0.backingScaleFactor) } } }
    func draw() { if isOn("dessin") { off("dessin") } else { on("dessin", clicks: true) { _ in DrawView() } } }
    func clicks() {
        if isOn("clics") { off("clics"); return }
        windows["clics"] = []
        monitors["clics"] = [NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { e in
                let p = NSEvent.mouseLocation, v = Veil(CGRect(x: p.x - 30, y: p.y - 30, width: 60, height: 60), ClickDot(right: e.type == .rightMouseDown)); v.orderFrontRegardless()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { v.close() }
        }].compactMap { $0 }
        Toast.show("cursorarrow.click", "Clics visibles à l'écran", seconds: 2)
    }
    /// Affiche les touches. Rien n'est gardé, et macOS cache lui-même les mots de passe aux autres apps.
    func keys() {
        if isOn("touches") { off("touches"); typed = ""; return }
        guard AXIsProcessTrusted() else { Toast.show("hand.raised", "Autorise l'accessibilité pour afficher les touches"); return }
        typed = "Touches affichées"
        on("touches") { _ in KeysView() }
        var work: DispatchWorkItem?
        if let m = NSEvent.addGlobalMonitorForEvents(
            matching: .keyDown,
            handler: { [weak self] e in
                guard let self else { return }; let s = Self.name(e)
                typed = String((s.count > 1 ? s : typed.count > 24 || typed.contains(" ") || typed.count > 1 && typed.first!.isSymbol ? s : typed + s).suffix(24)); work?.cancel()
                let w = DispatchWorkItem { self.typed = "" }; work = w; DispatchQueue.main.asyncAfter(deadline: .now() + 1.6, execute: w)
            })
        {
            monitors["touches"] = [m]
        }
    }
    static func name(_ e: NSEvent) -> String {
        let f = e.modifierFlags, special: [UInt16: String] = [36: "↩", 48: "⇥", 49: "␣", 51: "⌫", 53: "⎋", 123: "←", 124: "→", 125: "↓", 126: "↑"]
        let k = special[e.keyCode] ?? (e.charactersIgnoringModifiers ?? "")
        let m = (f.contains(.control) ? "⌃" : "") + (f.contains(.option) ? "⌥" : "") + (f.contains(.shift) && !f.intersection([.command, .control, .option]).isEmpty ? "⇧" : "") + (f.contains(.command) ? "⌘" : "")
        return m.isEmpty ? special[e.keyCode] ?? (e.characters ?? "") : m + k.uppercased()
    }
    /// Loupe : relit la zone sous le curseur douze fois par seconde, sans rien garder.
    func loupe() {
        if isOn("loupe") { off("loupe"); shot = nil; return }
        guard CGPreflightScreenCaptureAccess() else { CGRequestScreenCaptureAccess(); return }
        let w = Veil(CGRect(x: 0, y: 0, width: 260, height: 180), LoupeView()); windows["loupe"] = [w]; w.sharingType = .none; w.orderFrontRegardless(); var busy = false
        timers["loupe"] = Timer.scheduledTimer(withTimeInterval: 1 / 12, repeats: true) { [weak self] _ in
            let p = NSEvent.mouseLocation, s = NSScreen.screens.first { NSMouseInRect(p, $0.frame, false) } ?? NSScreen.main!, q = CGEvent(source: nil)?.location ?? .zero
            w.setFrameOrigin(CGPoint(x: min(p.x + 26, s.frame.maxX - 262), y: p.y - 206 < s.frame.minY ? p.y + 26 : p.y - 206))
            guard !busy else { return }; busy = true
            SCScreenshotManager.captureImage(in: CGRect(x: q.x - 43, y: q.y - 30, width: 86, height: 60)) { i, _ in DispatchQueue.main.async { busy = false; if self?.isOn("loupe") == true { self?.shot = i } } }
        }
    }
}
private struct GridLines: View {
    var body: some View {
        Canvas { c, s in
            for (n, w) in [(12, 0.35), (2, 0.9)] {
                var p = Path()
                for i in 1..<n {
                    let x = s.width * CGFloat(i) / CGFloat(n), y = s.height * CGFloat(i) / CGFloat(n); p.move(to: .init(x: x, y: 0)); p.addLine(to: .init(x: x, y: s.height))
                    p.move(to: .init(x: 0, y: y)); p.addLine(to: .init(x: s.width, y: y))
                }; c.stroke(p, with: .color(.cyan.opacity(w)), lineWidth: 1)
            }
        }
    }
}
private struct RulerLine: View {
    @ObservedObject private var t = ScreenTools.shared; let screen: NSScreen
    var body: some View {
        let y = ScreenTools.local(t.mouse, screen).y
        Color.clear.overlay(alignment: .top) {
            Rectangle().fill(.yellow.opacity(0.22)).overlay(alignment: .bottom) { Rectangle().fill(.orange).frame(height: 1.5) }.frame(height: 30).offset(y: y - 15)
        }
    }
}
private struct SpotView: View {
    @ObservedObject private var t = ScreenTools.shared; let screen: NSScreen
    var body: some View {
        let p = ScreenTools.local(t.mouse, screen)
        Canvas { c, s in
            var q = Path(CGRect(origin: .zero, size: s)); q.addEllipse(in: CGRect(x: p.x - 110, y: p.y - 110, width: 220, height: 220))
            c.fill(q, with: .color(.black.opacity(0.62)), style: FillStyle(eoFill: true))
        }
    }
}
private struct ClickDot: View {
    let right: Bool; @StateObject private var s = Box(0.3)
    var body: some View { Circle().strokeBorder(right ? Color.orange : .accentColor, lineWidth: 4).scaleEffect(s.v).opacity(1.3 - s.v).onAppear { withAnimation(.easeOut(duration: 0.4)) { s.v = 1 } } }
}
private struct KeysView: View {
    @ObservedObject private var t = ScreenTools.shared
    var body: some View {
        VStack {
            Spacer()
            if !t.typed.isEmpty {
                Text(t.typed).font(.bulle(size: 34, weight: .semibold, design: .rounded)).foregroundStyle(.white).padding(.horizontal, 22).padding(.vertical, 10).background(
                    .black.opacity(0.72), in: .rect(cornerRadius: 18)
                ).padding(.bottom, 170)
            }
        }
    }
}
private struct LoupeView: View {
    @ObservedObject private var t = ScreenTools.shared
    var body: some View {
        Group { if let i = t.shot { Image(decorative: i, scale: 1).resizable().interpolation(.none) } else { Color.black.opacity(0.3) } }.clipShape(.rect(cornerRadius: 16)).overlay {
            RoundedRectangle(cornerRadius: 16).strokeBorder(.white.opacity(0.7), lineWidth: 2)
        }
    }
}
private struct MeasureView: View {
    let scale: CGFloat
    @StateObject private var a = Box<CGPoint?>(nil)
    @StateObject private var b = Box(CGPoint.zero)
    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.black.opacity(0.08).contentShape(.rect).gesture(DragGesture(minimumDistance: 0).onChanged { a.v = $0.startLocation; b.v = $0.location })
            if let a = a.v {
                Path { $0.addRect(CGRect(x: min(a.x, b.v.x), y: min(a.y, b.v.y), width: abs(a.x - b.v.x), height: abs(a.y - b.v.y))); $0.move(to: a); $0.addLine(to: b.v) }.stroke(.bad, lineWidth: 1.5)
                let w = abs(a.x - b.v.x), h = abs(a.y - b.v.y)
                Text("\(Int(w)) × \(Int(h)) pt · \(Int(w * scale)) × \(Int(h * scale)) px · diagonale \(Int(hypot(w, h) * scale)) px").font(.bulle(size: 13, weight: .semibold)).foregroundStyle(.white)
                    .padding(7).background(.black.opacity(0.75), in: .rect(cornerRadius: 8)).fixedSize().offset(x: b.v.x + 12, y: b.v.y + 12)
            } else { Text("Tire un trait pour mesurer. Échap pour finir.").font(.headline).foregroundStyle(.white).padding(12).background(.black.opacity(0.7), in: .rect(cornerRadius: 10)).frame(maxWidth: .infinity, maxHeight: .infinity) }
        }
    }
}
private struct DrawView: View {
    struct Line { var points: [CGPoint]; let color: Color; let width: CGFloat }
    @StateObject private var lines = Box<[Line]>([])
    @StateObject private var color = Box(Color.bad)
    @StateObject private var width = Box(CGFloat(4))
    var body: some View {
        ZStack(alignment: .top) {
            Canvas { c, _ in for l in lines.v { var p = Path(); p.addLines(l.points); c.stroke(p, with: .color(l.color), style: StrokeStyle(lineWidth: l.width, lineCap: .round, lineJoin: .round)) } }
                .background(Color.black.opacity(0.01)).contentShape(.rect)
                .gesture(
                    DragGesture(minimumDistance: 0).onChanged { g in
                        if g.translation == .zero || lines.v.isEmpty { lines.v.append(Line(points: [g.startLocation], color: color.v, width: width.v)) }
                        lines.v[lines.v.count - 1].points.append(g.location)
                    })
            HStack(spacing: 10) {
                ForEach([Color.bad, .yellow, .good, .blue, .white, .black], id: \.self) { c in
                    Button {
                        color.v = c
                    } label: {
                        Circle().fill(c).frame(width: 22, height: 22).overlay { Circle().strokeBorder(.white, lineWidth: color.v == c ? 3 : 1) }
                    }.buttonStyle(.plain)
                }
                Button { width.v = width.v == 4 ? 18 : 4 } label: { Image(systemName: width.v == 4 ? "scribble" : "highlighter").foregroundStyle(.white) }.buttonStyle(.plain)
                Button { _ = lines.v.popLast() } label: { Image(systemName: "arrow.uturn.backward").foregroundStyle(.white) }.buttonStyle(.plain).keyboardShortcut("z")
                Button { lines.v = [] } label: { Image(systemName: "trash").foregroundStyle(.white) }.buttonStyle(.plain)
                Button { ScreenTools.shared.off("dessin") } label: { Text("Finir").foregroundStyle(.white) }.buttonStyle(.plain).keyboardShortcut(.cancelAction)
            }.padding(10).background(.black.opacity(0.7), in: .capsule).padding(.top, 50)
        }
    }
}

struct Picked: Codable, Equatable { var hex = "" }
enum Pipette {
    static let history = Stored<Picked>("couleurs", like: Picked())
    static func pick(_ then: ((RGB) -> Void)? = nil) {
        #if DEBUG
        if Unseen.on { return }                  // la pipette de macOS s'afficherait à l'écran pendant les essais
        #endif
        NSColorSampler().show { c in
            guard let s = c?.usingColorSpace(.sRGB) else { return }; let r = RGB(r: s.redComponent, g: s.greenComponent, b: s.blueComponent), h = Opts.hex(r)
            history.list = Array(([Picked(hex: h)] + history.list.filter { $0.hex != h }).prefix(40))
            if let then { then(r) } else { Clipboard.shared.copy("#" + h); Toast.show("eyedropper", "#\(h) copié", seconds: 4, button: "Historique") { show() } }
        }
    }
    static func show() { ToolWindow.show("Couleurs", CGSize(width: 400, height: 400)) { PickedView() } }
    /// Rapport de contraste défini par le W3C (WCAG 2).
    static func contrast(_ a: RGB, _ b: RGB) -> Double {
        func l(_ c: RGB) -> Double { func f(_ v: Double) -> Double { v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }; return 0.2126 * f(c.r) + 0.7152 * f(c.g) + 0.0722 * f(c.b) }
        let x = l(a), y = l(b); return (max(x, y) + 0.05) / (min(x, y) + 0.05)
    }
    static func check() {
        Toast.show("eyedropper", "Choisis la couleur du texte", seconds: 5)
        pick { a in
            Toast.show("eyedropper", "Puis celle du fond", seconds: 5)
            pick { b in
                let r = contrast(a, b)
                ToolText.show(
                    "Contraste",
                    "\(Fmt.n(r, 3)) pour 1\n\nTexte normal : \(r >= 7 ? "très bon (AAA)" : r >= 4.5 ? "suffisant (AA)" : "insuffisant")\nGrand texte : \(r >= 4.5 ? "très bon (AAA)" : r >= 3 ? "suffisant (AA)" : "insuffisant")\n\nTexte #\(Opts.hex(a)), fond #\(Opts.hex(b))",
                    size: CGSize(width: 380, height: 230))
            }
        }
    }
    private struct PickedView: View {
        @ObservedObject private var h = Pipette.history
        var body: some View {
            VStack(alignment: .leading) {
                Button("Prendre une couleur") { Pipette.pick() }
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 82))]) {
                        ForEach(h.list, id: \.hex) { c in
                            Button {
                                Clipboard.shared.copy("#" + c.hex); Toast.show("doc.on.doc", "#\(c.hex) copié", seconds: 2)
                            } label: {
                                VStack {
                                    RoundedRectangle(cornerRadius: 8).fill((Opts.rgb(c.hex) ?? RGB()).color).frame(height: 44); Text("#" + c.hex).font(.caption.monospaced())
                                }
                            }.buttonStyle(.plain)
                        }
                    }
                }
            }
        }
    }
}

// MARK: - Fond d'écran, encoche, veille

enum Walls {
    private static var last = ""
    static func daily(_ files: [String], _ d: Date) -> String? { files.isEmpty ? nil : files[(Calendar.current.dateComponents([.day], from: Date(timeIntervalSince1970: 0), to: d).day ?? 0) % files.count] }
    /// L'horaire passe avant le profil, et le profil avant le dossier.
    static func apply() {
        var path = optPairs("scr.wallHours").first { Hours.now([$0.0]) }?.1
        let p = Profiles.shared; let name = p.list.first { $0.id == p.current }?.name ?? ""
        path = path ?? optPairs("scr.wallProfiles").first { LauncherModel.fold($0.0) == LauncherModel.fold(name) }?.1
        let dir = NSString(string: optS("scr.wallFolder")).expandingTildeInPath
        if path == nil, !dir.isEmpty {
            path = daily(
                ((try? FileManager.default.contentsOfDirectory(atPath: dir)) ?? []).filter { ["jpg", "jpeg", "png", "heic", "tiff", "webp"].contains(($0 as NSString).pathExtension.lowercased()) }
                    .sorted(), Date()
            ).map { dir + "/" + $0 }
        }
        guard let path = path.map({ NSString(string: $0).expandingTildeInPath }), path != last, FileManager.default.fileExists(atPath: path) else { return }
        last = path
        for s in NSScreen.screens { try? NSWorkspace.shared.setDesktopImageURL(URL(fileURLWithPath: path), for: s) }
    }
}
/// Vidéo derrière les icônes du bureau. Le fond d'écran de macOS reste inchangé dessous.
final class LiveWall {
    static let shared = LiveWall()
    private var windows: [NSPanel] = [], player: AVQueuePlayer?, loop: AVPlayerLooper?
    func update() {
        windows.forEach { $0.close() }; windows = []; player?.pause(); player = nil; loop = nil
        let p = NSString(string: optS("scr.wallVideo")).expandingTildeInPath
        guard !p.isEmpty, FileManager.default.fileExists(atPath: p) else { return }
        let q = AVQueuePlayer(); q.isMuted = true; q.preventsDisplaySleepDuringVideoPlayback = false; loop = AVPlayerLooper(player: q, templateItem: AVPlayerItem(url: URL(fileURLWithPath: p))); player = q
        windows = NSScreen.screens.map { s in
            let w = Veil(s.frame, level: NSWindow.Level(Int(CGWindowLevelForKey(.desktopWindow)) + 1), Color.clear), v = NSView(frame: CGRect(origin: .zero, size: s.frame.size)),
                l = AVPlayerLayer(player: q)
            ; l.videoGravity = .resizeAspectFill; v.layer = l; v.wantsLayer = true; w.contentView = v; w.orderFrontRegardless(); return w
        }
        play()
    }
    /// Un fond que personne ne voit ne doit rien coûter.
    func play() {
        guard let player else { return }; let on = !Pulse.shared.paused && !Pulse.shared.eco && Power.shared.plugged && windows.contains { $0.occlusionState.contains(.visible) }
        if on, player.rate == 0 { player.play() } else if !on, player.rate != 0 { player.pause() }
    }
}
final class Notch {
    static let shared = Notch()
    private var bands: [Veil] = []
    static func rect(_ s: NSScreen) -> CGRect? {
        guard s.safeAreaInsets.top > 0, let l = s.auxiliaryTopLeftArea, let r = s.auxiliaryTopRightArea else { return nil }
        return CGRect(x: l.maxX, y: s.frame.maxY - s.safeAreaInsets.top, width: r.minX - l.maxX, height: s.safeAreaInsets.top)
    }
    func update() {
        bands.forEach { $0.close() }; bands = []
        guard opt("scr.notch") else { return }
        for s in NSScreen.screens where s.safeAreaInsets.top > 0 {
            let v = Veil(
                CGRect(x: s.frame.minX, y: s.frame.maxY - s.safeAreaInsets.top, width: s.frame.width, height: s.safeAreaInsets.top),
                level: NSWindow.Level(Int(CGWindowLevelForKey(.mainMenuWindow)) - 1), Color.black)
            v.orderFrontRegardless(); bands.append(v)
        }
    }
}
/// Heure et rendez-vous sur fond noir. Le moindre geste le ferme.
final class Saver {
    static let shared = Saver()
    private var windows: [Veil] = [], monitors: [Any] = [], began = Date.distantPast
    static var idle: Double { CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!) }
    func minute() { let m = optN("scr.saver"); if m > 0, windows.isEmpty, Self.idle > m * 60, !Pulse.shared.paused, !Awake.shared.on { show() } }
    func show() {
        guard windows.isEmpty else { return }
        Agenda.shared.loadDay(); began = Date()
        windows = NSScreen.screens.map { let w = Veil($0.frame, clicks: true, SaverView()); w.orderFrontRegardless(); return w }
        NSCursor.hide()
        let stop: (NSEvent) -> Void = { [weak self] _ in if let s = self, Date().timeIntervalSince(s.began) > 1 { s.hide() } }, mask: NSEvent.EventTypeMask = [.mouseMoved, .keyDown, .leftMouseDown, .scrollWheel]
        monitors = [NSEvent.addGlobalMonitorForEvents(matching: mask, handler: stop), NSEvent.addLocalMonitorForEvents(matching: mask) { stop($0); return nil }].compactMap { $0 }
    }
    func hide() { windows.forEach { $0.close() }; windows = []; monitors.forEach { NSEvent.removeMonitor($0) }; monitors = []; NSCursor.unhide() }
    private struct SaverView: View {
        @ObservedObject private var a = Agenda.shared
        var body: some View { TimelineView(.everyMinute) { t in
            let m = Calendar.current.component(.minute, from: t.date)
            ZStack { Color.black; VStack(spacing: 16) {
                Text(t.date.formatted(date: .omitted, time: .shortened)).font(.bulle(size: 130, weight: .thin)).monospacedDigit()
                Text(t.date.formatted(.dateTime.weekday(.wide).day().month(.wide))).font(.title2)
                ForEach(a.today.filter { !$0.past }.prefix(5)) { i in HStack { Circle().fill(i.color).frame(width: 8); Text(i.time); Text(i.title) }.font(.title3) }
            }.foregroundStyle(.white.opacity(0.75)).offset(x: CGFloat(m % 5 - 2) * 40, y: CGFloat(m % 7 - 3) * 24) }     // bouge un peu, pour ne pas marquer l'écran
        } }
    }
}
enum ScreenHooks {
    static func start() {
        Displays.changed(); Corners.load(); Walls.apply()
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { _ in Displays.changed() }
        for n in [NSWorkspace.activeSpaceDidChangeNotification, NSWorkspace.didActivateApplicationNotification] {
            NSWorkspace.shared.notificationCenter.addObserver(forName: n, object: nil, queue: .main) { _ in
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                    LiveWall.shared.play(); Shade.shared.place()
                }
            }
        }
        Hooks.everyMinute.add([{ Walls.apply(); Warm.update(); LiveWall.shared.play() }, Saver.shared.minute])
        Hooks.onProfile.append { _ in Walls.apply() }
        Hooks.onQuit.append(Warm.stop)
    }
}
var screenCommands: [Command] {
    let t = ScreenTools.shared
    return [cmd("Écrans", "display.2", "luminosite resolution principal moniteur externe") { Displays.show() },
        cmd("Mode présentation", "rectangle.inset.filled.and.person.filled", "diaporama masquer") { Stage.toggle() }, cmd("Mode lecture", "book", "voile doux") { Shade.shared.toggleReading() },
        cmd("Mode cinéma", "film", "noir video") { Shade.shared.toggleCinema() },
     cmd("Loupe", "plus.magnifyingglass", "agrandir curseur") { t.loupe() }, cmd("Règle de lecture", "ruler", "ligne suivre") { t.ruler() }, cmd("Mesurer à l'écran", "ruler.fill", "pixels distance") { t.measure() },
        cmd("Prendre une couleur", "eyedropper", "pipette") { Pipette.pick() }, cmd("Couleurs prises", "paintpalette", "pipette historique") { Pipette.show() },
        cmd("Vérifier un contraste", "circle.righthalf.filled", "accessibilite couleurs") { Pipette.check() },
     cmd("Grille de repères", "grid", "aligner") { t.grid() }, cmd("Dessiner sur l'écran", "pencil.tip", "annoter presentation") { t.draw() }, cmd("Projecteur autour du curseur", "light.max", "presentation") { t.spot() },
     cmd("Afficher les touches tapées", "keyboard", "demonstration") { t.keys() }, cmd("Afficher les clics", "cursorarrow.click", "demonstration") { t.clicks() },
        cmd("Où est mon curseur ?", "cursorarrow.rays", "retrouver souris") { CursorTools.ring() }, cmd("Curseur sur l'autre écran", "arrow.right.to.line", "souris") { CursorTools.next() },
        cmd("Garder le curseur sur cet écran", "lock", "jeu bloquer") { CursorTools.toggleCage() },
     cmd("iPad en second écran", "ipad.landscape", "sidecar") { Sidecar.menu() }, cmd("Écran de veille avec l'agenda", "moon.stars", "heure") { Saver.shared.show() }]
}
