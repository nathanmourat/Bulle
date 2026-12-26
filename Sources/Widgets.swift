import AppKit
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

/// Image posée sur le bureau. Le fichier est copié chez Bulle : l'original peut être déplacé ou supprimé.
struct ImageWidget: Codable, Identifiable, Equatable {
    enum Shape: Int, Codable, CaseIterable {
        case natural, square, circle
        var name: String { ["D'origine", "Carré", "Rond"][rawValue] }
    }
    var id = UUID()
    var name: String
    var file: String
    var ratio: Double                    // largeur / hauteur de l'image
    var x = 0.0, y = 0.0, width = 260.0
    var shape = Shape.natural
    var radius = 18.0, opacity = 1.0
    var rim = false, front = false, locked = false, paused = false

    var size: CGSize { CGSize(width: width, height: shape == .natural ? width / ratio : width) }
    var frame: NSRect { NSRect(origin: NSPoint(x: x, y: y), size: size) }
    var url: URL { Widgets.folder.appending(path: file) }

    /// Largeur ramenée à des bornes raisonnables : ni introuvable, ni plus grande que l'écran.
    mutating func resize(_ wanted: Double, limit: CGSize) {
        let r = shape == .natural ? ratio : 1
        width = max(min(wanted, limit.width, limit.height * r), 48, 48 * r)
    }
}

// MARK: - Lecture des images

/// Une image fixe ou animée : GIF, APNG, WebP et HEIC animés, PNG, JPEG, SVG, PDF…
struct Picture {
    let source: CGImageSource?
    let still: NSImage?                  // SVG et PDF : dessinés à la taille voulue
    let delays: [Double]                 // vide : image fixe
    let ratio: Double
    let index: Int
    var side = Int.max                   // grand côté du fichier, en pixels : une image n'est jamais agrandie en mémoire

    static let types: [UTType] = [.image, .pdf]
    /// Au-delà, les images d'une animation sont lues au fur et à mesure au lieu d'être gardées en mémoire.
    static let budget = 100_000_000

    init?(_ url: URL) {
        let type = UTType(filenameExtension: url.pathExtension)
        if type?.conforms(to: .pdf) == true || type?.conforms(to: .svg) == true {
            guard let i = NSImage(contentsOf: url), i.size.width > 0, i.size.height > 0 else { return nil }
            source = nil; still = i; delays = []; index = 0; ratio = i.size.width / i.size.height
            return
        }
        guard let s = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary) else { return nil }
        let count = CGImageSourceGetCount(s)
        func props(_ i: Int) -> [String: Any] { CGImageSourceCopyPropertiesAtIndex(s, i, nil) as? [String: Any] ?? [:] }
        func length(_ p: [String: Any], _ k: CFString) -> Double { p[k as String] as? Double ?? 0 }
        guard count > 0 else { return nil }
        var found = count > 1 ? (0..<count).map { Self.delay(props($0)) } : []
        if found.contains(where: { $0 == nil }) { found = [] }
        // Sans durée, plusieurs images sont les tailles d'une même icône ou les pages d'un TIFF : on prend la plus grande.
        let best = found.isEmpty ? (0..<count).max { length(props($0), kCGImagePropertyPixelWidth) < length(props($1), kCGImagePropertyPixelWidth) } ?? 0 : 0
        let p = props(best), w = length(p, kCGImagePropertyPixelWidth), h = length(p, kCGImagePropertyPixelHeight)
        guard w > 0, h > 0 else { return nil }
        let turned = (p[kCGImagePropertyOrientation as String] as? Int ?? 1) > 4
        source = s; still = nil; delays = found.compactMap { $0 }; index = best; ratio = turned ? h / w : w / h; side = Int(max(w, h))
    }

    /// Durée d'une image. Chaque format la range dans son propre dictionnaire, avec les mêmes noms.
    static func delay(_ props: [String: Any]) -> Double? {
        for case let d as [String: Any] in props.values {
            guard let t = d["UnclampedDelayTime"] as? Double ?? d["DelayTime"] as? Double else { continue }
            return t <= 0.011 ? 0.1 : t               // comme les navigateurs : 0 veut dire « vitesse normale »
        }
        return nil
    }

    func frame(_ i: Int, _ pixels: Int) -> CGImage? {
        if let still {
            let k = CGFloat(pixels) / max(still.size.width, still.size.height)
            let r = NSRect(x: 0, y: 0, width: max(1, (still.size.width * k).rounded()), height: max(1, (still.size.height * k).rounded()))
            guard let c = CGContext(data: nil, width: Int(r.width), height: Int(r.height), bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
            NSGraphicsContext.saveGraphicsState()
            defer { NSGraphicsContext.restoreGraphicsState() }
            NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: false)
            still.draw(in: r)
            return c.makeImage()
        }
        guard let source else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, i, [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true, kCGImageSourceThumbnailMaxPixelSize: pixels] as CFDictionary)
    }

    /// Poids de l'animation entière en mémoire, à cette taille.
    func weight(_ pixels: Int) -> Int { let s = min(pixels, side); return Int(Double(delays.count * 4 * s * s) * min(ratio, 1 / ratio)) }

    /// Taille à laquelle toute l'animation tient en mémoire, ou nil s'il faudrait trop perdre en netteté.
    func fit(_ pixels: Int) -> Int? {
        let k = sqrt(Double(Self.budget) / Double(max(weight(pixels), 1)))
        return k >= 1 ? pixels : k >= 0.6 ? Int(Double(min(pixels, side)) * k) : nil
    }
}

// MARK: - Vue

/// Affiche l'image et la fait bouger. Une animation courte est confiée à macOS, sans travail pour Bulle ; une longue est lue image par image.
final class PictureView: NSView {
    private let picture = CALayer()
    private var current: Picture?
    private var pixels = 0
    private var token = 0                // change à chaque nouvelle image : les lectures en cours s'arrêtent
    private var streaming = false
    private(set) var playing = true
    private static let queue = DispatchQueue(label: "bulle.widgets", qos: .utility, attributes: .concurrent)

    override init(frame: NSRect) {
        super.init(frame: frame)
        layer = CALayer()
        wantsLayer = true
        layer?.masksToBounds = true
        layer?.cornerCurve = .continuous
        picture.contentsGravity = .resizeAspectFill
        layer?.addSublayer(picture)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        picture.frame = bounds
        CATransaction.commit()
    }

    func load(_ p: Picture?, pixels px: Int) {
        current = p
        pixels = px
        token += 1
        streaming = false
        guard let p else { picture.removeAllAnimations(); picture.contents = nil; return }
        let mine = token, small = p.fit(px)
        Self.queue.async {
            let first = p.frame(p.index, px)
            DispatchQueue.main.async { if mine == self.token { self.show(first); self.picture.removeAllAnimations() } }
            guard p.delays.count > 1 else { return }
            if let small {
                let frames = p.delays.indices.compactMap { p.frame($0, small) }
                guard frames.count == p.delays.count else { return }
                DispatchQueue.main.async { if mine == self.token { self.animate(frames, p.delays) } }
            } else {
                DispatchQueue.main.async { if mine == self.token { self.streaming = true; self.stream(0, mine) } }
            }
        }
    }

    private func show(_ i: CGImage?) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        picture.contents = i
        CATransaction.commit()
    }

    private func animate(_ frames: [CGImage], _ delays: [Double]) {
        let a = CAKeyframeAnimation(keyPath: "contents"), total = delays.reduce(0, +)
        var t = 0.0
        a.values = frames
        a.keyTimes = delays.map { d in defer { t += d }; return NSNumber(value: t / total) } + [1]
        a.calculationMode = .discrete
        a.duration = total
        a.repeatCount = .infinity
        a.isRemovedOnCompletion = false
        picture.add(a, forKey: "gif")
        current = nil                    // toutes les images sont prêtes : le fichier peut quitter la mémoire
    }

    private func stream(_ i: Int, _ mine: Int) {
        guard mine == token, playing, let p = current else { return }
        next = i
        let start = CACurrentMediaTime(), px = pixels
        Self.queue.async {
            let image = p.frame(i, px)
            DispatchQueue.main.async {
                guard mine == self.token, self.playing else { return }
                self.show(image)
                let wait = max(0.01, p.delays[i] - (CACurrentMediaTime() - start))
                DispatchQueue.main.asyncAfter(deadline: .now() + wait) { self.stream((i + 1) % p.delays.count, mine) }
            }
        }
    }
    private var next = 0

    func play(_ on: Bool) {
        guard on != playing else { return }
        playing = on
        if on {
            let t = picture.timeOffset
            picture.speed = 1; picture.timeOffset = 0; picture.beginTime = 0
            picture.beginTime = picture.convertTime(CACurrentMediaTime(), from: nil) - t
            if streaming { token += 1; stream(next, token) }
        } else {
            picture.timeOffset = picture.convertTime(CACurrentMediaTime(), from: nil)
            picture.speed = 0
        }
    }
}

// MARK: - Fenêtre

private final class WidgetView: NSView {
    let picture = PictureView(frame: .zero)
    let handle = NSImageView(image: NSImage(systemSymbolName: "arrow.up.left.and.arrow.down.right", accessibilityDescription: "Redimensionner") ?? NSImage())
    var id = UUID()
    private var start: (mouse: NSPoint, frame: NSRect, sizing: Bool)?

    override init(frame: NSRect) {
        super.init(frame: frame)
        picture.frame = bounds
        picture.autoresizingMask = [.width, .height]
        addSubview(picture)
        handle.contentTintColor = .white
        handle.wantsLayer = true
        handle.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.55).cgColor
        handle.layer?.cornerRadius = 11
        handle.frame = NSRect(x: bounds.maxX - 28, y: 6, width: 22, height: 22)
        handle.autoresizingMask = [.minXMargin, .maxYMargin]
        handle.isHidden = true
        addSubview(handle)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
        registerForDraggedTypes([.fileURL])
        setAccessibilityElement(true)
        setAccessibilityRole(.image)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func hitTest(_ point: NSPoint) -> NSView? { super.hitTest(point) == nil ? nil : self }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseEntered(with event: NSEvent) { handle.isHidden = false }
    override func mouseExited(with event: NSEvent) { if start == nil { handle.isHidden = true } }

    override func mouseDown(with event: NSEvent) {
        guard let w = window else { return }
        start = (NSEvent.mouseLocation, w.frame, handle.frame.insetBy(dx: -6, dy: -6).contains(convert(event.locationInWindow, from: nil)))
    }

    override func mouseDragged(with event: NSEvent) {
        guard let start, let w = window, var item = Widgets.shared[id] else { return }
        let m = NSEvent.mouseLocation, dx = m.x - start.mouse.x, dy = m.y - start.mouse.y
        guard start.sizing else { w.setFrameOrigin(NSPoint(x: start.frame.minX + dx, y: start.frame.minY + dy)); return }
        let ratio = start.frame.width / start.frame.height
        item.resize(start.frame.width + (abs(dx) > abs(dy) ? dx : -dy * ratio), limit: Widgets.limit(w.screen))
        // Le coin haut gauche reste en place.
        w.setFrame(NSRect(x: start.frame.minX, y: start.frame.maxY - item.size.height, width: item.size.width, height: item.size.height), display: true)
    }

    override func mouseUp(with event: NSEvent) {
        guard let s = start, let w = window else { return }
        start = nil
        handle.isHidden = !bounds.contains(convert(event.locationInWindow, from: nil))
        guard w.frame != s.frame else { return }
        Widgets.shared.change(id) { $0.x = w.frame.minX; $0.y = w.frame.minY; $0.width = w.frame.width }
    }

    override func menu(for event: NSEvent) -> NSMenu? { Widgets.shared.menu(id) }

    // Déposer un fichier remplace l'image.
    private func dropped(_ s: NSDraggingInfo) -> URL? {
        (s.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true, .urlReadingContentsConformToTypes: Picture.types.map(\.identifier)]) as? [URL])?.first
    }
    override func draggingEntered(_ s: NSDraggingInfo) -> NSDragOperation { dropped(s) == nil ? [] : .copy }
    override func performDragOperation(_ s: NSDraggingInfo) -> Bool {
        guard let u = dropped(s) else { return false }
        Widgets.shared.replace(id, with: u)
        return true
    }
}

private final class WidgetPanel: NSPanel {
    let view = WidgetView(frame: NSRect(x: 0, y: 0, width: 100, height: 100))
    private var shown: (file: String, pixels: Int)?
    private var paused = false
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    init(_ w: ImageWidget) {
        super.init(contentRect: w.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenNone]
        contentView = view
        view.id = w.id
        // Recouvert par une fenêtre, ou écran éteint : l'animation s'arrête.
        NotificationCenter.default.addObserver(self, selector: #selector(refreshPlay), name: NSWindow.didChangeOcclusionStateNotification, object: self)
    }

    func apply(_ w: ImageWidget) {
        // Juste au-dessus des icônes du bureau, ou au-dessus des fenêtres.
        level = w.front ? .floating : NSWindow.Level(Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)
        ignoresMouseEvents = w.locked
        alphaValue = w.opacity
        let f = Widgets.visible(w.frame)
        if frame != f { setFrame(f, display: true) }
        let l = view.picture.layer
        l?.cornerRadius = w.shape == .circle ? f.width / 2 : min(w.radius, f.width / 2, f.height / 2)
        l?.cornerCurve = w.shape == .circle ? .circular : .continuous
        l?.borderWidth = w.rim ? 1.3 : 0
        l?.borderColor = NSColor.white.withAlphaComponent(0.6).cgColor
        view.setAccessibilityLabel(w.name)
        let scale = screen?.backingScaleFactor ?? 2
        // Carré ou rond : le petit côté de l'image doit remplir le cadre.
        let long = w.shape == .natural ? max(f.width, f.height) : f.width * max(w.ratio, 1 / w.ratio)
        let px = Int((long * scale / 64).rounded(.up)) * 64
        if shown?.file != w.file || shown?.pixels != px { shown = (w.file, px); view.picture.load(Picture(w.url), pixels: px) }
        paused = w.paused
        refreshPlay()
    }

    @objc func refreshPlay() { view.picture.play(!paused && !Motion.reduced && occlusionState.contains(.visible)) }
}

// MARK: - Liste

final class Widgets: NSObject, ObservableObject {
    static let shared = Widgets()
    static let folder: URL = {
        let u = Store.folder.appending(path: "widgets")
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }()
    private static let file = Store.folder.appending(path: "widgets.json")
    @Published private(set) var list: [ImageWidget] = (try? JSONDecoder().decode([ImageWidget].self, from: Data(contentsOf: file))) ?? [] {
        didSet { if list != oldValue { try? JSONEncoder().encode(list).write(to: Self.file, options: .atomic); sync() } }
    }
    private var panels: [UUID: WidgetPanel] = [:]

    subscript(id: UUID) -> ImageWidget? { list.first { $0.id == id } }
    func change(_ id: UUID, _ edit: (inout ImageWidget) -> Void) { if let i = list.firstIndex(where: { $0.id == id }) { edit(&list[i]) } }

    func start() {
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil, queue: .main) { [weak self] _ in self?.panels.values.forEach { $0.refreshPlay() } }
        sync()
    }

    func sync() {
        let wanted = Prefs.shared.showWidgets ? list : []
        for (id, p) in panels where !wanted.contains(where: { $0.id == id }) { p.orderOut(nil); panels[id] = nil }
        for w in wanted {
            let new = panels[w.id] == nil, p = panels[w.id] ?? WidgetPanel(w)
            panels[w.id] = p
            p.apply(w)
            if new { p.orderFrontRegardless() }
        }
    }

    static func limit(_ s: NSScreen?) -> CGSize { (s ?? NSScreen.main)?.frame.size ?? CGSize(width: 1440, height: 900) }

    /// Écran débranché : le widget est montré au centre de l'écran principal, sans perdre sa place d'origine.
    static func visible(_ f: NSRect) -> NSRect {
        if NSScreen.screens.contains(where: { $0.frame.insetBy(dx: 20, dy: 20).intersects(f) }) { return f }
        guard let s = NSScreen.main ?? NSScreen.screens.first else { return f }
        return NSRect(x: s.frame.midX - f.width / 2, y: s.frame.midY - f.height / 2, width: f.width, height: f.height)
    }

    // MARK: Ajouter, remplacer, retirer

    /// Copie le fichier chez Bulle, ou nil s'il n'est pas lisible comme une image.
    private func store(_ url: URL) -> (file: String, ratio: Double)? {
        guard let p = Picture(url), p.frame(p.index, 64) != nil else { return nil }
        let name = UUID().uuidString + (url.pathExtension.isEmpty ? "" : "." + url.pathExtension.lowercased())
        do { try FileManager.default.copyItem(at: url, to: Self.folder.appending(path: name)) } catch { return nil }
        return (name, p.ratio)
    }

    @discardableResult func add(_ urls: [URL], named: String? = nil) -> Int {
        guard let s = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) }) ?? NSScreen.main else { return 0 }
        var added = 0
        for u in urls {
            guard let new = store(u) else { continue }
            var w = ImageWidget(name: named ?? u.deletingPathExtension().lastPathComponent, file: new.file, ratio: new.ratio)
            w.resize(new.ratio < 1 ? 260 * new.ratio : 260, limit: Self.limit(s))
            let shift = Double((list.count % 8) * 34)          // en cascade : le nouveau ne cache pas le précédent
            w.x = s.visibleFrame.midX - w.size.width / 2 + shift
            w.y = s.visibleFrame.midY - w.size.height / 2 - shift
            list.append(w)
            added += 1
        }
        if added > 0, !Prefs.shared.showWidgets { Prefs.shared.showWidgets = true }
        let bad = urls.count - added
        if bad > 0 { Toast.show("photo.badge.exclamationmark", bad == 1 ? "Ce fichier n'est pas une image lisible" : "\(bad) fichiers ne sont pas des images lisibles") }
        return added
    }

    func replace(_ id: UUID, with url: URL) {
        guard let old = self[id] else { return }
        guard let new = store(url) else { Toast.show("photo.badge.exclamationmark", "Ce fichier n'est pas une image lisible"); return }
        change(id) {
            $0.file = new.file; $0.ratio = new.ratio; $0.name = url.deletingPathExtension().lastPathComponent
            $0.resize($0.width, limit: Self.limit(nil))
        }
        discard(old.file)
    }

    func remove(_ id: UUID) {
        guard let w = self[id] else { return }
        list.removeAll { $0.id == id }
        discard(w.file)
    }

    /// Seule la copie de Bulle est effacée, et seulement si aucun autre widget ne s'en sert.
    private func discard(_ file: String) {
        guard !file.isEmpty, !file.contains("/"), !list.contains(where: { $0.file == file }) else { return }
        try? FileManager.default.removeItem(at: Self.folder.appending(path: file))
    }

    func choose(replacing id: UUID? = nil) {
        let p = NSOpenPanel()
        p.allowedContentTypes = Picture.types
        p.allowsMultipleSelection = id == nil
        p.message = "Choisis une image ou un GIF. Bulle en garde une copie."
        p.prompt = id == nil ? "Ajouter" : "Remplacer"
        NSApp.activate()
        guard p.runModal() == .OK else { return }
        if let id { if let u = p.url { replace(id, with: u) } } else { add(p.urls) }
    }

    /// Image copiée dans une autre app. Un GIF copié comme fichier garde son animation.
    func paste() {
        let b = NSPasteboard.general
        if let u = b.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], !u.isEmpty { add(u); return }
        let kinds = [(UTType.gif.identifier, "gif"), (UTType.webP.identifier, "webp"), (UTType.png.identifier, "png"), (UTType.jpeg.identifier, "jpg"), (UTType.tiff.identifier, "tiff")]
        for (type, ext) in kinds {
            guard let d = b.data(forType: .init(type)) else { continue }
            let tmp = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString + "." + ext)
            defer { try? FileManager.default.removeItem(at: tmp) }
            guard (try? d.write(to: tmp)) != nil else { continue }
            add([tmp], named: "Image collée")
            return
        }
        Toast.show("photo", "Aucune image dans le presse-papiers")
    }

    // MARK: Menu du clic droit

    private var menuID = UUID()
    func menu(_ id: UUID) -> NSMenu? {
        guard let w = self[id] else { return nil }
        menuID = id
        let m = NSMenu()
        func add(_ title: String, _ action: Selector, _ on: Bool = false, _ tag: Int = 0, to menu: NSMenu? = nil) {
            let i = NSMenuItem(title: title, action: action, keyEquivalent: "")
            i.target = self; i.state = on ? .on : .off; i.tag = tag
            (menu ?? m).addItem(i)
        }
        add("Changer l'image…", #selector(doReplace))
        let shape = NSMenuItem(title: "Forme", action: nil, keyEquivalent: ""), sub = NSMenu()
        for s in ImageWidget.Shape.allCases { add(s.name, #selector(doShape), w.shape == s, s.rawValue, to: sub) }
        shape.submenu = sub
        m.addItem(shape)
        add("Au-dessus des fenêtres", #selector(doFront), w.front)
        if Picture(w.url)?.delays.isEmpty == false { add("Animation en pause", #selector(doPause), w.paused) }
        add("Verrouiller (les clics le traversent)", #selector(doLock))
        m.addItem(.separator())
        add("Ajouter une image ou un GIF…", #selector(doAdd))
        add("Dupliquer", #selector(doDuplicate))
        add("Réglages des widgets…", #selector(doSettings))
        m.addItem(.separator())
        add("Retirer", #selector(doRemove))
        return m
    }
    @objc private func doReplace() { choose(replacing: menuID) }
    @objc private func doShape(_ s: NSMenuItem) { setShape(menuID, .init(rawValue: s.tag) ?? .natural) }
    @objc private func doFront() { change(menuID) { $0.front.toggle() } }
    @objc private func doPause() { change(menuID) { $0.paused.toggle() } }
    @objc private func doLock() {
        change(menuID) { $0.locked = true }
        Toast.show("lock.fill", "Widget verrouillé. Pour le libérer : Réglages > Widgets")
    }
    @objc private func doAdd() { choose() }
    @objc private func doDuplicate() { duplicate(menuID) }
    @objc private func doSettings() { SettingsTab.shared.v = .widgets; Command.settings() }
    @objc private func doRemove() { remove(menuID) }

    func setShape(_ id: UUID, _ s: ImageWidget.Shape) { change(id) { $0.shape = s; $0.resize($0.width, limit: Self.limit(nil)) } }
    func duplicate(_ id: UUID) {
        guard var w = self[id] else { return }
        w.id = UUID(); w.x += 34; w.y -= 34; w.locked = false
        list.append(w)
    }
}

// MARK: - Réglages

struct WidgetsTab: View {
    @ObservedObject var store = Widgets.shared
    @ObservedObject var p = Prefs.shared
    var body: some View {
        Form {
            Section {
                Toggle("Afficher les widgets", isOn: $p.showWidgets)
                HStack {
                    Button("Ajouter une image ou un GIF…") { store.choose() }
                    Button("Coller l'image copiée") { store.paste() }
                }
                Text("GIF, PNG, JPEG, HEIC, WebP, SVG, PDF… Glisse un widget pour le déplacer, tire son coin bas droit pour l'agrandir, clic droit pour le reste.").font(.caption).foregroundStyle(.secondary)
            }
            ForEach(store.list) { w in WidgetRow(w: w) }
        }
        .formStyle(.grouped)
        .onDrop(of: [.fileURL], isTargeted: nil) { p in loadURLs(p) { store.add($0) }; return true }
    }
}

private struct WidgetRow: View {
    var w: ImageWidget
    private var store: Widgets { .shared }
    private func bind<T>(_ k: WritableKeyPath<ImageWidget, T>) -> Binding<T> {
        Binding(get: { w[keyPath: k] }, set: { v in store.change(w.id) { $0[keyPath: k] = v } })
    }
    var body: some View {
        Section {
            HStack {
                Thumb(w: w)
                TextField("Nom", text: bind(\.name)).labelsHidden()
                Button("Changer…") { store.choose(replacing: w.id) }
                Button { store.remove(w.id) } label: { Image(systemName: "minus.circle") }.buttonStyle(.plain).accessibilityLabel("Retirer \(w.name)")
            }
            Picker("Forme", selection: Binding(get: { w.shape }, set: { store.setShape(w.id, $0) })) { ForEach(ImageWidget.Shape.allCases, id: \.self) { Text($0.name) } }
                .pickerStyle(.segmented)
            slider("Largeur", Binding(get: { w.width }, set: { v in store.change(w.id) { $0.resize(v, limit: Widgets.limit(nil)) } }), 48...1200, "\(Int(w.width)) pt")
            if w.shape != .circle { slider("Arrondi", bind(\.radius), 0...80, "\(Int(w.radius)) pt") }
            slider("Opacité", bind(\.opacity), 0.15...1, "\(Int((w.opacity * 100).rounded())) %")
            Toggle("Contour lumineux", isOn: bind(\.rim))
            Toggle("Au-dessus des fenêtres", isOn: bind(\.front))
            Toggle("Verrouiller (les clics le traversent)", isOn: bind(\.locked))
            Toggle("Animation en pause", isOn: bind(\.paused))
        }
    }
}

private struct Thumb: View {
    var w: ImageWidget
    @StateObject private var image = Box<CGImage?>(nil)
    var body: some View {
        ZStack { if let i = image.v { Image(i, scale: 2, label: Text(w.name)).resizable().scaledToFit() } }
            .frame(width: 44, height: 44)
            .task(id: w.file) { let u = w.url; image.v = await Task.detached { Picture(u).flatMap { $0.frame($0.index, 88) } }.value }
    }
}
