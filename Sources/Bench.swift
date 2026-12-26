#if DEBUG
import AppKit
import Metal
import QuartzCore
import SwiftUI

/// Mesures sans le dock, pour comparer deux versions de Bulle : `Bulle --mesures …`.
enum Bench {
    static func wait(_ s: Double) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }
    static var megabytes: Double { Cost.usage.memory / 1_048_576 }
    static func window(_ v: NSView, _ size: CGSize) -> NSWindow {
        let w = NSWindow(contentRect: NSRect(origin: CGPoint(x: -30_000, y: -30_000), size: size), styleMask: .borderless, backing: .buffered, defer: false)
        w.isReleasedWhenClosed = false
        w.contentView = v
        return w
    }

    static func run(_ a: [String]) -> Never {
        NSApplication.shared.setActivationPolicy(.prohibited)
        Countdown.silent = true
        switch a.first {
        case "gif": if let f = a[safe: 1] { gif(URL(fileURLWithPath: f), Int(a[safe: 2] ?? "") ?? 996) }
        case "panneaux": panels(references: a.contains("--references"))
        case "usure": wear(Int(a[safe: 1] ?? "") ?? 24)
        case "clics": Clicks.run()
        default: print("Mesure inconnue")
        }
        exit(0)
    }

    /// Les points d'un calque dessinés par la puce graphique, comme à l'écran, sans autorisation de capture. Première ligne en bas.
    static func pixels(_ layer: CALayer, _ w: Int, _ h: Int) -> [UInt8] {
        var bytes = [UInt8](repeating: 0, count: w * h * 4)
        guard let gpu = MTLCreateSystemDefaultDevice(), let queue = gpu.makeCommandQueue() else { return bytes }
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: w, height: h, mipmapped: false)
        d.usage = [.renderTarget, .shaderRead]
        d.storageMode = .shared
        guard let t = gpu.makeTexture(descriptor: d) else { return bytes }
        let r = CARenderer(mtlTexture: t, options: [kCARendererMetalCommandQueue: queue, kCARendererColorSpace: CGColorSpace(name: CGColorSpace.sRGB)!])
        r.layer = layer
        r.bounds = CGRect(x: 0, y: 0, width: w, height: h)
        CATransaction.flush()
        r.beginFrame(atTime: CACurrentMediaTime(), timeStamp: nil)
        r.addUpdate(r.bounds)
        r.render()
        r.endFrame()
        if let b = queue.makeCommandBuffer() { b.commit(); b.waitUntilCompleted() }
        t.getBytes(&bytes, bytesPerRow: w * 4, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0)
        return bytes
    }
    /// Écart moyen, de 0 à 1, entre une image et la même rangée pour la puce graphique.
    static func compactGap(_ i: CGImage, weight: Int) -> Double {
        func draw(_ c: Any) -> [UInt8] {
            let l = CALayer()
            l.frame = CGRect(x: 0, y: 0, width: 128, height: 96)
            l.contents = c
            return pixels(l, 128, 96)
        }
        let a = draw(i), b = draw(Compact(weight: weight).pack(i))
        guard a.contains(where: { $0 > 0 }) else { return 1 }
        return zip(a, b).reduce(0.0) { $0 + abs(Double($1.0) - Double($1.1)) } / Double(a.count) / 255
    }

    /// Mémoire et processeur d'une image animée, selon la façon de la lire.
    static func gif(_ file: URL, _ pixels: Int) {
        let size = CGSize(width: CGFloat(pixels) / 2, height: CGFloat(pixels) / 2)
        wait(1)
        let before = Cost.usage
        let v = PictureView(frame: CGRect(origin: .zero, size: size)), w = window(v, size)
        w.setFrameOrigin(.zero); w.level = .init(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) + 1); w.orderBack(nil)
        v.load(Picture(file), pixels: pixels, file: file)
        wait(4)
        let a = Cost.usage
        wait(10)
        let b = Cost.usage
        print("vidéo \(opt("lab.movie")) : \(v.kind), \(Int((b.memory - before.memory) / 1_048_576)) Mo, \(Fmt.n((b.cpu - a.cpu) * 10, 3)) % d'un cœur")
    }

    // MARK: Temps d'ouverture et mémoire

    /// Milliseconde pour construire et dessiner une vue, la plus rapide de trois.
    private static func open(_ size: CGSize, _ v: AnyView, times: Int = 3) -> Double {
        var best = Double.infinity
        for _ in 0..<times {
            autoreleasepool {
                let t = CACurrentMediaTime(), h = NSHostingView(rootView: v.frame(width: size.width, height: size.height))
                h.sizingOptions = []
                let w = window(h, size)
                h.layoutSubtreeIfNeeded()
                if let r = h.bitmapImageRepForCachingDisplay(in: h.bounds) { h.cacheDisplay(in: h.bounds, to: r) }
                best = min(best, (CACurrentMediaTime() - t) * 1000)
                w.contentView = nil
            }
        }
        wait(0.01)
        return best
    }
    private static func all(settings: (Int) -> Bool = { _ in true }, _ see: (String, CGSize, AnyView) -> Void) {
        withoutActuallyEscaping(see) { see in
            Album.probe = see
            for p in [ControlModel.Page.main, .sound, .battery, .timers, .note, .system] {
                ControlModel.shared.page = p
                Album.add("Centre : \(p)", ControlView.size, ControlView())
            }
            LauncherModel.shared.shown = true
            for q in ["", "230 V * 16 A en kW", "reglages", "conjuguer aller"] {
                LauncherModel.shared.query = q
                Album.add("Recherche : \(q.isEmpty ? "vide" : q)", LauncherFrame.size, LauncherView())
            }
            for d in Album.tools { Deed.find(d)?.run() }
            for (i, g) in Opts.groups.enumerated() where !g.list.isEmpty && settings(i) {
                SettingsTab.shared.v = .group(g.name)
                Album.add("Réglages : \(g.name)", CGSize(width: 900, height: 660), SettingsView())
            }
            Album.probe = nil
        }
    }
    private static let reference = URL(fileURLWithPath: "Essais/mesures.json")
    /// Compare chaque panneau à la référence du projet ; sort en erreur s'il est devenu bien plus lent ou si la mémoire monte.
    private static func panels(references: Bool) {
        Album.folder = Store.folder
        var ms: [String: Double] = [:]
        all() { n, s, v in ms[n] = open(s, v) }
        wait(1)
        ms["mémoire (Mo)"] = megabytes
        if references {
            let e = JSONEncoder(); e.outputFormatting = [.prettyPrinted, .sortedKeys]
            try? e.encode(ms.mapValues { ($0 * 10).rounded() / 10 }).write(to: reference)
        }
        let old = (try? JSONDecoder().decode([String: Double].self, from: Data(contentsOf: reference))) ?? [:]
        var bad = 0
        for (n, v) in ms.sorted(by: { $0.value > $1.value }) {
            guard let o = old[n] else { print("nouveau : \(n), \(Int(v))"); continue }
            let limit = n.hasPrefix("mémoire") ? o * 1.2 + 10 : max(o * 2.5, o + 30)
            if v > limit { bad += 1; print("TROP : \(n), \(Int(v)) au lieu de \(Int(o))") }
        }
        let slow = ms.filter { !$0.key.hasPrefix("mémoire") }.max { $0.value < $1.value }
        print("\(ms.count - 1) panneaux, le plus lent : \(slow?.key ?? "?") (\(Int(slow?.value ?? 0)) ms), mémoire \(Int(megabytes)) Mo, \(bad) au-dessus de la limite")
        exit(bad == 0 ? 0 : 1)
    }

    /// Ouvre et ferme tout, encore et encore : la mémoire doit se stabiliser.
    private static func wear(_ rounds: Int) {
        Album.folder = Store.folder
        var seen: [Double] = []
        for k in 0..<rounds {
            autoreleasepool { all(settings: { $0 % 8 == k % 8 }) { _, s, v in _ = open(s, v, times: 1) } }
            seen.append(megabytes)
        }
        let half = seen.count / 2, a = seen[half], z = seen[seen.count - 1], per = (z - a) / Double(max(1, seen.count - 1 - half))
        print("mémoire : \(seen.enumerated().filter { $0.offset % max(1, rounds / 8) == 0 }.map { "\(Int($0.element))" }.joined(separator: " → ")) → \(Int(z)) Mo, \(Fmt.n(per, 2)) Mo par tour à la fin")
        exit(per < 1 ? 0 : 1)
    }
}

/// Essais qui cliquent et tapent dans les vraies fenêtres, gardées hors de l'écran.
enum Clicks {
    struct Node { let role, label, value: String; let frame: CGRect; let element: AXUIElement }
    private static var good = 0, bad = 0
    static func check(_ ok: Bool, _ s: String) { if ok { good += 1 } else { bad += 1; print("ÉCHEC \(s)") } }

    /// Ce qu'un lecteur d'écran voit dans une fenêtre. Tout se passe sur le fil principal, comme l'exige SwiftUI.
    static func tree(_ w: NSWindow) -> [Node] {
        let title = w.title
        var origin = CGPoint.zero            // cadres comptés depuis le bas gauche de la fenêtre
        var out: [Node] = []
        func get(_ e: AXUIElement, _ k: String) -> CFTypeRef? { var v: CFTypeRef?; return AXUIElementCopyAttributeValue(e, k as CFString, &v) == .success ? v : nil }
        func walk(_ e: AXUIElement, _ depth: Int) {
            guard depth < 40, out.count < 1500 else { return }
            var at = CGPoint.zero, size = CGSize.zero
            if let v = get(e, kAXPositionAttribute) { AXValueGetValue(v as! AXValue, .cgPoint, &at) }
            if let v = get(e, kAXSizeAttribute) { AXValueGetValue(v as! AXValue, .cgSize, &size) }
            let role = get(e, kAXRoleAttribute) as? String ?? "", v = get(e, kAXValueAttribute)
            let names = [get(e, kAXDescriptionAttribute) as? String, get(e, kAXTitleAttribute) as? String, role == "AXStaticText" ? v as? String : nil, get(e, kAXPlaceholderValueAttribute) as? String]
            let value = (v as? String) ?? (v as? NSNumber).map { "\($0)" } ?? ""
            if depth == 0 { origin = CGPoint(x: at.x, y: at.y + size.height) }
            out.append(Node(role: role, label: names.compactMap { $0 }.first { !$0.isEmpty } ?? "", value: value, frame: CGRect(x: at.x - origin.x, y: origin.y - at.y - size.height, width: size.width, height: size.height), element: e))
            if role == "AXScrollBar" { return }
            for c in get(e, kAXChildrenAttribute) as? [AXUIElement] ?? [] { walk(c, depth + 1) }
        }
        let app = AXUIElementCreateApplication(getpid())
        for x in get(app, kAXWindowsAttribute) as? [AXUIElement] ?? [] where get(x, kAXTitleAttribute) as? String == title { walk(x, 0) }
        return out
    }
    static func find(_ w: NSWindow, _ label: String, role: String? = nil) -> Node? {
        let l = tree(w).filter { role == nil || $0.role == role }
        return l.first { $0.label == label && $0.frame.width > 0 } ?? l.first { $0.label.hasPrefix(label) && $0.frame.width > 0 }
    }
    /// Appuie comme VoiceOver, après avoir vérifié que l'endroit est bien dans la fenêtre et touchable.
    /// Un vrai clic simulé n'atteint pas les boutons de SwiftUI quand l'app est en arrière-plan.
    static func press(_ w: NSWindow, _ n: Node) {
        let p = CGPoint(x: n.frame.midX, y: n.frame.midY)
        guard let root = w.contentView, let v = root.hitTest(root.superview?.convert(p, from: nil) ?? p) else { return check(false, "« \(n.label) » n'est pas touchable dans « \(w.title) »") }
        if let f = v as? NSTextField, f.acceptsFirstResponder { w.makeFirstResponder(f); return pump(0.05) }
        if n.role == "AXTextArea" { w.makeFirstResponder(v); return pump(0.05) }
        let ok = AXUIElementPerformAction(n.element, kAXPressAction as CFString) == .success
        check(ok, "appui sur « \(n.label) » dans « \(w.title) »")
        pump(0.15)
    }
    /// Fait vivre l'app un instant, comme sa boucle normale.
    static func pump(_ s: Double) {
        let end = Date().addingTimeInterval(s)
        while Date() < end { if let e = NSApp.nextEvent(matching: .any, until: Date().addingTimeInterval(0.02), inMode: .default, dequeue: true) { NSApp.sendEvent(e) } }
    }
    @discardableResult static func click(_ w: NSWindow, _ label: String, role: String? = nil) -> Bool {
        guard let n = find(w, label, role: role) else { check(false, "« \(label) » introuvable dans « \(w.title) » : \(tree(w).filter { !$0.label.isEmpty }.map { "\($0.role)=\($0.label.prefix(24))" }.prefix(30))"); return false }
        press(w, n)
        return true
    }
    static func type(_ w: NSWindow, _ s: String) {
        if let t = w.firstResponder as? NSTextView { t.insertText(s, replacementRange: t.selectedRange()) } else { check(false, "aucun champ actif dans « \(w.title) »") }
        pump(0.1)
    }
    static func field(_ w: NSWindow, _ i: Int = 0, _ s: String) {
        let l = tree(w).filter { ["AXTextField", "AXTextArea"].contains($0.role) && $0.frame.width > 0 }
        guard let n = l[safe: i] else { return check(false, "champ \(i) introuvable dans « \(w.title) »") }
        press(w, n)
        type(w, s)
    }
    static func open(_ name: String) -> NSWindow? {
        let before = Set(NSApp.windows.filter(\.isVisible).map(ObjectIdentifier.init))
        if CommandLine.arguments.contains("--detail") { print(name, Deed.find(name)?.name ?? "commande introuvable") }
        Deed.find(name)?.run()
        pump(0.4)
        let w = NSApp.windows.first { $0 is ToolWindow && $0.isVisible && !before.contains(ObjectIdentifier($0)) }
        check(w != nil, "fenêtre « \(name) » : \(NSApp.windows.filter { $0 is ToolWindow }.map { "\($0.title) \($0.isVisible)" })")
        return w
    }

    static func run() {
        guard CommandLine.arguments.contains("--donnees") else { print("Il faut --donnees <dossier> : ces essais écrivent"); exit(1) }
        NSApp.finishLaunching()
        ToolWindow.testing = true
        pump(1)
        cards()
        sweep()
        print("\(good)/\(good + bad) essais de clics réussis")
        exit(bad == 0 ? 0 : 1)
    }

    /// Chaque fenêtre s'ouvre, contient quelque chose, et tous ses boutons ont un nom pour VoiceOver.
    private static func sweep() {
        for name in Album.tools where name != "Vérifier un contraste" {          // celle-là demande une couleur à l'écran
            guard let w = open(name) else { continue }
            let l = tree(w).dropFirst()
            check(l.contains { !$0.label.isEmpty && $0.label != w.title }, "« \(name) » est vide")
            // Les trois premiers boutons sans nom sont ceux de la fenêtre : fermer, réduire, agrandir.
            let mute = l.filter { ["AXButton", "AXPopUpButton", "AXCheckBox", "AXSlider"].contains($0.role) && $0.label.isEmpty && $0.value.isEmpty && $0.frame.minY < w.frame.height - 30 }
            check(mute.isEmpty, "« \(name) » : \(mute.count) boutons sans nom, \(mute.prefix(3).map { "\($0.role) \(Int($0.frame.minX)),\(Int($0.frame.minY))" })")
            w.close()
        }
    }
    /// Écrire une fiche, la retourner, dire « Su » : elle ne doit plus être à revoir.
    private static func cards() {
        guard let w = open("Fiches de révision") else { return }
        field(w, 0, "Énergie"); field(w, 1, "Unité de la puissance ?"); field(w, 2, "le watt")
        click(w, "Ajouter", role: "AXButton")
        check(Cards.shared.list.last?.back == "le watt", "fiche ajoutée : \(Cards.shared.list.map(\.back))")
        click(w, "Unité de la puissance ?", role: "AXButton")
        check(find(w, "le watt") != nil, "réponse montrée")
        click(w, "Su", role: "AXButton")
        check(Cards.shared.due.isEmpty, "fiche sue")
        w.close()
    }
}
#endif
