import AppKit
import AVFoundation
import CoreImage
import ImageIO
import SwiftUI
import UniformTypeIdentifiers
import Vision

let widgetOptions = OptGroup(name: "Widgets", symbol: "photo.stack", list: [
    pick("widget.drop", "Déposer une image sur le bureau", "Pendant que tu glisses une image, le bureau l'accepte et en fait un widget. Sans touche, le Finder ne la reçoit plus.", ["Jamais", "Avec ⌃ enfoncé", "Toujours"], 1),
    tog("widget.snap", "Guides magnétiques", "Un widget déplacé s'aligne sur les autres et sur les bords. ⌘ enfoncé : libre.", true),
    num("widget.grid", "Grille invisible", "0 : aucune. Sinon, les widgets se posent tous les n points.", 0, 0...100, 5, "pt"),
    tog("widget.compress", "Alléger les très grosses images à l'ajout", "Au-delà de 4000 pixels, la copie gardée par Bulle est réduite. L'original n'est pas touché.", true),
    tog("widget.warn", "Avertir quand un GIF est très lourd", "Avec un bouton pour garder une version allégée.", true),
    tog("widget.private", "Cacher les widgets des captures", "Ils restent visibles pour toi. Certaines apps de partage d'écran récentes passent outre.", then: { Widgets.shared.restyle() }),
    tog("widget.hideCall", "Masquer les widgets pendant un partage Zoom", "Bulle repère le partage de Zoom. Pour Teams, Meet et les autres, utilise le raccourci des widgets.", then: { Widgets.shared.sync() }),
    pick("widget.pet", "Compagnon sur le dock", "Un petit animal se promène sur le dessus du dock.", ["Aucun", "Chat", "Tortue", "Canard", "Escargot", "Mon GIF"], then: { Pet.shared.update() }),
    field("widget.petFile", "Fichier du compagnon", "Chemin d'un GIF, pour « Mon GIF ».", "", "~/Images/chat.gif", then: { Pet.shared.update() }),
    field("widget.repo", "Dépôt GitHub par défaut", "Sous la forme propriétaire/nom.", "", "apple/swift"),
])

/// Élément posé sur le bureau : une image, ou une tuile (horloge, note, agenda…). Les fichiers sont copiés chez Bulle.
struct ImageWidget: Codable, Identifiable, Equatable {
    enum Shape: Int, Codable, CaseIterable {
        case natural, square, circle, hexagon, star, drop, heart, custom
        var name: String { ["D'origine", "Carré", "Rond", "Hexagone", "Étoile", "Goutte", "Cœur", "Fichier SVG"][rawValue] }
        /// Contour dans un rectangle, y vers le haut.
        func path(_ r: CGRect, _ radius: CGFloat) -> CGPath {
            func poly(_ n: Int, _ radii: [CGFloat]) -> CGPath {
                let p = CGMutablePath(), c = CGPoint(x: r.midX, y: r.midY), m = min(r.width, r.height) / 2
                p.addLines(between: (0..<n).map { i in let a = CGFloat(i) / CGFloat(n) * 2 * .pi + .pi / 2, k = m * radii[i % radii.count]; return CGPoint(x: c.x + cos(a) * k, y: c.y + sin(a) * k) })
                p.closeSubpath()
                return p
            }
            func at(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: r.minX + x * r.width, y: r.minY + y * r.height) }
            let p = CGMutablePath()
            switch self {
            case .natural, .square, .custom: let k = max(0, min(radius, r.width / 2, r.height / 2)); return CGPath(roundedRect: r, cornerWidth: k, cornerHeight: k, transform: nil)
            case .circle: return CGPath(ellipseIn: r, transform: nil)
            case .hexagon: return poly(6, [1])
            case .star: return poly(10, [1, 0.45])
            case .drop:
                p.move(to: at(0.5, 1))
                p.addCurve(to: at(0.5, 0), control1: at(0.62, 0.72), control2: at(1.28, 0)); p.addCurve(to: at(0.5, 1), control1: at(-0.28, 0), control2: at(0.38, 0.72))
            case .heart:
                p.move(to: at(0.5, 0.05))
                p.addCurve(to: at(0.5, 0.8), control1: at(-0.45, 0.62), control2: at(0.2, 1.2)); p.addCurve(to: at(0.5, 0.05), control1: at(0.8, 1.2), control2: at(1.45, 0.62))
            }
            p.closeSubpath()
            return p
        }
    }
    static let filters = ["Aucun", "Noir et blanc", "Sépia", "Flou", "Couleur du thème", "Contrasté", "Inversé"]

    var id = UUID()
    var name: String
    var file: String
    var ratio: Double                    // largeur / hauteur
    var x = 0.0, y = 0.0, width = 260.0
    var shape = Shape.natural
    var radius = 18.0, opacity = 1.0
    var rim = false, front = false, locked = false, paused = false
    var kind = "image", text = ""        // tuile et son contenu
    var speed = 1.0, way = 0, hoverPlay = false
    var link = "", angle = 0.0, mirror = false, zoom = 1.0, cx = 0.0, cy = 0.0
    var shadow = 0.0, rimColor = "FFFFFF", rimWidth = 1.3, polaroid = false, caption = ""
    var filter = 0, tintWall = false, nightFile = "", maskFile = ""
    var from = 0, to = 0, profile = "", group = "", parallax = false, desk = 0
    var slides = "", every = 20.0, shuffle = false
    var stick = "", oneSpace = false
    var alt = ""                         // description lue par VoiceOver

    var isImage: Bool { kind == "image" }
    var natural: Bool { shape == .natural || !isImage }
    var size: CGSize { CGSize(width: width, height: natural ? width / ratio : width) }
    var frame: NSRect { NSRect(origin: NSPoint(x: x, y: y), size: size) }
    var night: Bool { !nightFile.isEmpty && !(7..<19).contains(Calendar.current.component(.hour, from: Date())) }
    var url: URL { Widgets.folder.appending(path: night ? nightFile : file) }
    var files: [String] { [file, nightFile, maskFile].filter { !$0.isEmpty } }

    /// Place autour de la carte pour la rotation, l'ombre et le mouvement.
    var margin: CGFloat {
        let s = size, a = abs(angle) * .pi / 180, w = abs(cos(a)) * s.width + abs(sin(a)) * s.height, h = abs(sin(a)) * s.width + abs(cos(a)) * s.height
        return (max(0, w - s.width, h - s.height) / 2 + (shadow > 0 ? 26 : 0) + (parallax ? 10 : 0)).rounded(.up)
    }

    /// Bornes raisonnables : ni introuvable, ni plus grande que l'écran.
    mutating func resize(_ wanted: Double, limit: CGSize) {
        let r = natural ? ratio : 1
        width = max(min(wanted, limit.width, limit.height * r), 48, 48 * r)
    }

    func active(_ now: Date = Date(), profile current: String) -> Bool {
        if !profile.isEmpty, profile != current { return false }
        if desk > 0, let d = Desk.state, d.now != desk { return false }
        guard from != to else { return true }
        let h = Calendar.current.component(.hour, from: now)
        return from < to ? (from..<to).contains(h) : h >= from || h < to
    }
}

// MARK: - Fenêtre

private final class CardView: NSView {
    let picture = PictureView(frame: .zero)
    let rim = CAShapeLayer(), caption = NSTextField(labelWithString: "")
    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        addSubview(picture)
        rim.fillColor = nil
        layer?.addSublayer(rim)
        caption.alignment = .center
        caption.textColor = .black
        caption.lineBreakMode = .byTruncatingTail
        addSubview(caption)
    }
    required init?(coder: NSCoder) { fatalError() }

    func style(_ w: ImageWidget) {
        let b = NSRect(origin: .zero, size: w.size), edge = w.polaroid ? max(6, b.width * 0.06) : 0, foot = w.polaroid ? max(18, b.width * 0.18) : 0
        let inner = NSRect(x: edge, y: foot, width: b.width - 2 * edge, height: b.height - edge - foot)
        picture.frame = inner
        let path = w.shape.path(NSRect(origin: .zero, size: inner.size), w.polaroid ? 2 : w.radius), l = picture.layer
        CATransaction.begin(); CATransaction.setDisableActions(true)
        if w.shape == .natural || w.shape == .square || w.shape == .circle {
            l?.mask = nil
            l?.cornerRadius = w.shape == .circle ? inner.width / 2 : w.polaroid ? 2 : min(w.radius, inner.width / 2, inner.height / 2)
            l?.cornerCurve = w.shape == .circle ? .circular : .continuous
        } else {
            l?.cornerRadius = 0
            let m: CALayer
            if w.shape == .custom, !w.maskFile.isEmpty, let i = Picture(Widgets.folder.appending(path: w.maskFile))?.frame(0, Int(inner.width * 2)) { m = CALayer(); m.contents = i; m.contentsGravity = .resizeAspect }
            else { let s = CAShapeLayer(); s.path = path; m = s }
            m.frame = NSRect(origin: .zero, size: inner.size)
            l?.mask = m
        }
        layer?.backgroundColor = w.polaroid ? NSColor(white: 0.97, alpha: 1).cgColor : nil
        layer?.cornerRadius = w.polaroid ? 4 : 0
        caption.isHidden = !w.polaroid
        caption.stringValue = w.caption
        caption.font = .init(name: "Noteworthy", size: max(9, foot * 0.42)) ?? .systemFont(ofSize: foot * 0.42)
        caption.frame = NSRect(x: 4, y: foot * 0.15, width: b.width - 8, height: foot * 0.7)
        rim.frame = inner
        rim.path = path
        rim.lineWidth = w.rim && w.shape != .custom ? w.rimWidth : 0
        rim.strokeColor = NSColor((Opts.rgb(w.rimColor) ?? RGB(r: 1, g: 1, b: 1)).color).withAlphaComponent(w.rimColor == "FFFFFF" ? 0.6 : 1).cgColor
        layer?.shadowOpacity = Float(w.shadow)
        layer?.shadowRadius = 10
        layer?.shadowOffset = CGSize(width: 0, height: -5)
        layer?.shadowPath = w.polaroid ? CGPath(rect: b, transform: nil) : w.shape == .custom ? nil : path
        CATransaction.commit()
    }
}

private final class WidgetView: NSView {
    let card = CardView(frame: .zero)
    let handle = NSImageView(image: NSImage(systemSymbolName: "arrow.up.left.and.arrow.down.right", accessibilityDescription: "Redimensionner") ?? NSImage())
    var tile: NSView?
    var id = UUID()
    var margin: CGFloat = 0
    var hovered = false
    private var start: (mouse: NSPoint, frame: NSRect, sizing: Bool)?
    private var others: [(NSWindow, NSPoint)] = []

    override init(frame: NSRect) {
        super.init(frame: frame)
        addSubview(card)
        handle.contentTintColor = .white
        handle.wantsLayer = true
        handle.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.55).cgColor
        handle.layer?.cornerRadius = 11
        handle.isHidden = true
        addSubview(handle)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
        registerForDraggedTypes([.fileURL])
        setAccessibilityElement(true)
        setAccessibilityRole(.image)
    }
    required init?(coder: NSCoder) { fatalError() }

    func style(_ w: ImageWidget) {
        margin = w.margin
        let area = NSRect(x: margin, y: margin, width: w.size.width, height: w.size.height)
        card.isHidden = !w.isImage
        if w.isImage { card.frameCenterRotation = 0; card.frame = area; card.style(w); card.frameCenterRotation = -w.angle }
        tile?.frame = area
        handle.frame = NSRect(x: area.maxX - 28, y: area.minY + 6, width: 22, height: 22)
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard bounds.insetBy(dx: margin / 2, dy: margin / 2).contains(convert(point, from: superview)) else { return nil }
        if let tile, !grips(convert(point, from: superview)), let v = tile.hitTest(convert(point, from: superview)) { return v }
        return self
    }
    private func grips(_ p: NSPoint) -> Bool { !handle.isHidden && handle.frame.insetBy(dx: -6, dy: -6).contains(p) }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseEntered(with event: NSEvent) { hovered = true; handle.isHidden = false; (window as? WidgetPanel)?.refreshPlay() }
    override func mouseExited(with event: NSEvent) { hovered = false; if start == nil { handle.isHidden = true }; (window as? WidgetPanel)?.refreshPlay() }

    override func mouseDown(with event: NSEvent) { begin(event) }
    func begin(_ event: NSEvent) {
        guard let w = window, let me = Widgets.shared[id] else { return }
        start = (NSEvent.mouseLocation, w.frame, grips(convert(event.locationInWindow, from: nil)))
        others = me.group.isEmpty ? [] : Widgets.shared.mates(id).map { ($0, $0.frame.origin) }
        // ⌥ + clic : le widget se choisit, les flèches le déplacent point par point.
        if event.modifierFlags.contains(.option) { w.makeKey(); layer?.borderWidth = 2; layer?.borderColor = NSColor.controlAccentColor.cgColor }
    }

    override func mouseDragged(with event: NSEvent) { drag(event) }
    func drag(_ event: NSEvent) {
        guard let start, let w = window, var item = Widgets.shared[id] else { return }
        let m = NSEvent.mouseLocation, dx = m.x - start.mouse.x, dy = m.y - start.mouse.y
        guard start.sizing else {
            // Avec ⇧, l'image zoomée glisse sous le cadre au lieu de bouger.
            if event.modifierFlags.contains(.shift), item.isImage, item.zoom > 1 {
                Widgets.shared.change(id, undo: false) { $0.cx = min(1, max(-1, $0.cx - event.deltaX / 80)); $0.cy = min(1, max(-1, $0.cy + event.deltaY / 80)) }
                return
            }
            var f = start.frame.insetBy(dx: margin, dy: margin).offsetBy(dx: dx, dy: dy)
            if !event.modifierFlags.contains(.command) { f.origin = Widgets.shared.snapped(f, except: id, item.group) }
            w.setFrameOrigin(NSPoint(x: f.minX - margin, y: f.minY - margin))
            let moved = (w.frame.minX - start.frame.minX, w.frame.minY - start.frame.minY)
            others.forEach { $0.0.setFrameOrigin(NSPoint(x: $0.1.x + moved.0, y: $0.1.y + moved.1)) }
            return
        }
        let was = start.frame.insetBy(dx: margin, dy: margin), limit = Widgets.limit(w.screen)
        if !item.isImage {                // une tuile change librement de proportions
            let nw = max(90, min(limit.width, was.width + dx)), nh = max(60, min(limit.height, was.height - dy))
            item.ratio = nw / nh; item.width = nw
        } else {
            let ratio = was.width / was.height
            item.resize(was.width + (abs(dx) > abs(dy) ? dx : -dy * ratio), limit: limit)
        }
        // Le coin haut gauche reste en place.
        w.setFrame(NSRect(x: was.minX, y: was.maxY - item.size.height, width: item.size.width, height: item.size.height).insetBy(dx: -margin, dy: -margin), display: true)
        style(item)
    }

    override func mouseUp(with event: NSEvent) {
        guard let s = start, let w = window else { return }
        start = nil
        Widgets.shared.hideGuides()
        handle.isHidden = !bounds.contains(convert(event.locationInWindow, from: nil))
        guard w.frame != s.frame else { if !event.modifierFlags.contains(.option) { Widgets.shared.clicked(id, event.clickCount) }; return }
        let f = w.frame.insetBy(dx: margin, dy: margin), moved = (w.frame.minX - s.frame.minX, w.frame.minY - s.frame.minY)
        Widgets.shared.place(id, f, s.sizing ? nil : moved)
    }

    override var acceptsFirstResponder: Bool { true }
    override func keyDown(with e: NSEvent) {
        let k = e.modifierFlags.contains(.shift) ? 10.0 : 1
        let d: (Double, Double)? = [123: (-k, 0), 124: (k, 0), 125: (0, -k), 126: (0, k)][Int(e.keyCode)]
        if let d { Widgets.shared.change(id) { $0.x += d.0; $0.y += d.1 } } else if e.keyCode == 51 { Widgets.shared.remove(id) } else { window?.resignKey(); NSApp.deactivate(); layer?.borderWidth = 0 }
    }

    override func menu(for event: NSEvent) -> NSMenu? { Widgets.shared.menu(id) }

    // Déposer un fichier remplace l'image.
    private func dropped(_ s: NSDraggingInfo) -> URL? {
        guard tile == nil else { return nil }
        return (s.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true, .urlReadingContentsConformToTypes: Picture.types.map(\.identifier)]) as? [URL])?.first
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
    private var shown = ""
    private var item: ImageWidget
    private var slides: [URL] = [], slide = 0, slideTimer: Timer?
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    init(_ w: ImageWidget) {
        item = w
        super.init(contentRect: w.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        becomesKeyOnlyIfNeeded = true
        contentView = view
        view.id = w.id
        if !w.isImage {
            let t = FirstMouseHostingView(rootView: TileHost(id: w.id))
            t.sizingOptions = []
            view.tile = t
            view.addSubview(t, positioned: .below, relativeTo: view.handle)
            appearance = NSAppearance(named: .darkAqua)
        }
        // Recouvert par une fenêtre, ou écran éteint : l'animation s'arrête.
        NotificationCenter.default.addObserver(self, selector: #selector(refreshPlay), name: NSWindow.didChangeOcclusionStateNotification, object: self)
        NotificationCenter.default.addObserver(self, selector: #selector(refreshPlay), name: .init("bulle.batterie"), object: nil)
    }
    deinit { slideTimer?.invalidate() }

    // Tuile : un glisser la déplace, un clic simple va à ses boutons.
    private var pressed: NSEvent?, moving = false
    override func sendEvent(_ e: NSEvent) {
        guard view.tile != nil else { super.sendEvent(e); return }
        switch e.type {
        case .leftMouseDown: pressed = e; moving = false
        case .leftMouseDragged:
            if moving { view.drag(e); return }
            if let p = pressed, !(firstResponder is NSText), hypot(e.locationInWindow.x - p.locationInWindow.x, e.locationInWindow.y - p.locationInWindow.y) > 5 { moving = true; view.begin(p); view.drag(e); return }
        case .leftMouseUp: if moving { moving = false; pressed = nil; view.mouseUp(with: e); return }
        case .rightMouseDown: if let m = Widgets.shared.menu(item.id) { NSMenu.popUpContextMenu(m, with: e, for: view) }; return
        default: break
        }
        super.sendEvent(e)
    }

    func apply(_ w: ImageWidget) {
        item = w
        collectionBehavior = w.oneSpace ? [.stationary, .ignoresCycle, .fullScreenNone] : [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenNone]
        // Juste au-dessus des icônes du bureau, ou au-dessus des fenêtres.
        level = w.front || !w.stick.isEmpty ? .floating : NSWindow.Level(Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)
        ignoresMouseEvents = w.locked
        alphaValue = w.opacity
        sharingType = opt("widget.private") ? .none : .readOnly
        var f = Widgets.visible(w.frame).insetBy(dx: -w.margin, dy: -w.margin)
        if !w.stick.isEmpty { f.origin = frame.origin }
        if frame != f { setFrame(f, display: true) }
        view.style(w)
        view.setAccessibilityLabel(w.alt.isEmpty ? w.name : w.alt)
        guard w.isImage else { return }
        view.card.picture.crop(w.zoom, w.cx, w.cy, mirror: w.mirror)
        if !w.slides.isEmpty { startSlides() } else { slideTimer?.invalidate(); slideTimer = nil; slides = [] }
        show(slides[safe: slide] ?? w.url)
        refreshPlay()
    }

    private func show(_ url: URL) {
        let w = item, s = w.size, scale = screen?.backingScaleFactor ?? 2
        // Carré ou rond : le petit côté de l'image doit remplir le cadre.
        let long = (w.shape == .natural ? max(s.width, s.height) : s.width * max(w.ratio, 1 / w.ratio)) * w.zoom
        let px = Int((long * scale / 64).rounded(.up)) * 64, key = "\(url.path)|\(px)|\(w.speed)|\(w.way)|\(w.filter)|\(w.tintWall ? Wallpaper.shared.color.description : "")"
        guard shown != key else { return }
        shown = key
        if Widgets.isMovie(url) { view.card.picture.loadMovie(url, speed: w.speed); return }
        view.card.picture.load(Picture(url), pixels: px, speed: w.speed, way: w.way, file: url, effect: Effects.make(w.filter, tint: w.tintWall ? NSColor(Wallpaper.shared.color) : nil))
    }

    func again() { shown = ""; if item.isImage { show(slides[safe: slide] ?? item.url) } }
    private func startSlides() {
        let types = Picture.types, dir = URL(fileURLWithPath: (item.slides as NSString).expandingTildeInPath)
        slides = ((try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)) ?? []).filter { u in
            UTType(filenameExtension: u.pathExtension).map { t in types.contains { t.conforms(to: $0) } } ?? false
        }.sorted { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
        if item.shuffle { slides.shuffle() }
        slideTimer?.invalidate()
        slideTimer = Timer.scheduledTimer(withTimeInterval: max(3, item.every), repeats: true) { [weak self] _ in
            guard let self, !self.slides.isEmpty, self.occlusionState.contains(.visible), !Pulse.shared.paused else { return }
            self.slide = (self.slide + 1) % self.slides.count
            let t = CATransition(); t.type = .fade; t.duration = Motion.reduced ? 0 : 0.6
            self.view.card.picture.layer?.add(t, forKey: "fondu")
            self.show(self.slides[self.slide])
        }
        slideTimer?.tolerance = 1
    }

    var veiled = false { didSet { if veiled != oldValue { refreshPlay() } } }
    @objc func refreshPlay() { view.card.picture.play(!item.paused && !Motion.reduced && occlusionState.contains(.visible) && !veiled && (!item.hoverPlay || view.hovered) && !(opt("power.pauseWidgets") && Pulse.shared.weak)) }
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
    static let blank = ImageWidget(name: "", file: "", ratio: 1)
    @Published private(set) var list: [ImageWidget] = Loose.list(try? Data(contentsOf: file), like: blank) {
        didSet { if list != oldValue { try? JSONEncoder().encode(list).write(to: Self.file, options: .atomic); sync() } }
    }
    let scenes = Stored("compositions", like: WidgetScene(name: "", list: [blank]))
    private var panels: [UUID: WidgetPanel] = [:]
    private var past: [[ImageWidget]] = []

    subscript(id: UUID) -> ImageWidget? { list.first { $0.id == id } }
    func change(_ id: UUID, undo: Bool = true, _ edit: (inout ImageWidget) -> Void) {
        guard let i = list.firstIndex(where: { $0.id == id }) else { return }
        var w = list[i]
        edit(&w)
        guard w != list[i] else { return }
        if undo { remember() }
        list[i] = w
    }

    // MARK: Annuler

    private func remember() { past.append(list); if past.count > 30 { past.removeFirst() } }
    func undo() { if let p = past.popLast() { list = p } else { Toast.show("arrow.uturn.backward", "Rien à annuler", seconds: 2) } }

    func start() {
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil, queue: .main) { [weak self] _ in self?.panels.values.forEach { $0.refreshPlay() } }
        clean()
        sync()
        Pet.shared.update()
    }

    /// Fichier lu en entier : autant d'éléments sur le disque que dans la liste.
    private static func whole(_ u: URL, _ n: Int) -> Bool { guard let d = try? Data(contentsOf: u) else { return n == 0 && u != file }; return ((try? JSONSerialization.jsonObject(with: d)) as? [Any])?.count == n }
    /// Widgets dont une image manque ou ne se lit plus.
    var damaged: [ImageWidget] { list.filter { w in w.files.contains { f in guard !f.isEmpty else { return false }; let u = Self.folder.appending(path: f); return ((try? u.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) == 0 } } }
    /// Copies que plus rien n'utilise. Seul le dossier de Bulle est concerné.
    private func clean() {
        // Après une réparation, la liste peut être incomplète : on garde toutes les images.
        let all = (try? FileManager.default.contentsOfDirectory(atPath: Store.folder.path)) ?? []
        guard !Safe.mode, !all.contains(where: { $0.contains(".abime") }), Self.whole(Self.file, list.count), Self.whole(Store.folder.appending(path: "compositions.json"), scenes.list.count) else { return }
        let backups = Backups.list.compactMap { try? String(contentsOf: $0.appending(path: "widgets.json"), encoding: .utf8) }.joined()
        let used = Set((list + scenes.list.flatMap(\.list)).flatMap(\.files))
        for f in (try? FileManager.default.contentsOfDirectory(at: Self.folder, includingPropertiesForKeys: nil)) ?? []
        where !used.contains(f.lastPathComponent) && !backups.contains(f.lastPathComponent) { try? FileManager.default.removeItem(at: f) }
    }

    private(set) var sharing = false
    func sync() {
        sharing = opt("widget.hideCall") && NSWorkspace.shared.runningApplications.contains { $0.bundleIdentifier == "us.zoom.CptHost" || $0.localizedName == "CptHost" }
        let current = Profiles.shared.list.isEmpty ? "" : Profiles.shared.current.uuidString
        let wanted = Prefs.shared.showWidgets && !sharing && !Stage.on ? list.filter { $0.active(profile: current) } : []
        for (id, p) in panels where !wanted.contains(where: { $0.id == id }) { p.orderOut(nil); panels[id] = nil }
        for w in wanted {
            let new = panels[w.id] == nil, p = panels[w.id] ?? WidgetPanel(w)
            panels[w.id] = p
            p.apply(w)
            if new { p.orderFrontRegardless() }
        }
        if order != wanted.map(\.id) { order = wanted.map(\.id); wanted.forEach { panels[$0.id]?.orderFrontRegardless() } }
        Meter.shared.wanted = wanted.contains { ["cpu", "debit", "tableau"].contains($0.kind) || $0.kind == "compose" && Made.read($0.text)?.blocs.contains { Gauge2.live.contains($0.valeur) } == true }
        stickers()
    }
    private var order: [UUID] = []
    func restyle() { sync() }
    func deskChanged() { if list.contains(where: { $0.desk > 0 }) { sync() } }
    func addMade(_ m: Made) {
        var w = ImageWidget(name: m.nom, file: "", ratio: m.largeur / m.hauteur)
        w.kind = "compose"; w.width = m.largeur; w.text = m.json; w.radius = 24
        insert(w); Toast.show("plus.circle.fill", "\(m.nom) ajouté au bureau", seconds: 2)
    }
    func changeMade(_ id: UUID, _ m: Made) { change(id) { $0.name = m.nom; $0.text = m.json; $0.ratio = m.largeur / m.hauteur; $0.width = m.largeur } }
    func windows(_ kind: String) -> Bool { list.contains { $0.kind == kind } }

    static func isMovie(_ u: URL) -> Bool { UTType(filenameExtension: u.pathExtension)?.conforms(to: .movie) == true }
    static func limit(_ s: NSScreen?) -> CGSize { (s ?? NSScreen.main)?.frame.size ?? CGSize(width: 1440, height: 900) }

    /// Écran débranché : le widget est montré au centre de l'écran principal, sans perdre sa place d'origine.
    static func visible(_ f: NSRect) -> NSRect { visible(f, on: ([NSScreen.main].compactMap { $0 } + NSScreen.screens).map(\.frame)) }
    /// Sur un écran débranché, un widget revient au centre du premier écran.
    static func visible(_ f: NSRect, on screens: [NSRect]) -> NSRect {
        guard let s = screens.first, !screens.contains(where: { $0.insetBy(dx: 20, dy: 20).intersects(f) }) else { return f }
        return NSRect(x: s.midX - f.width / 2, y: s.midY - f.height / 2, width: f.width, height: f.height)
    }

    // MARK: Placement

    func mates(_ id: UUID) -> [NSWindow] { guard let g = self[id]?.group, !g.isEmpty else { return [] }; return list.filter { $0.group == g && $0.id != id }.compactMap { panels[$0.id] } }

    func place(_ id: UUID, _ f: NSRect, _ moved: (CGFloat, CGFloat)?) {
        remember()
        let g = self[id]?.group ?? ""
        list = list.map { w in
            var w = w
            if w.id == id { w.x = f.minX; w.y = f.minY; w.width = f.width; if !w.isImage { w.ratio = f.width / f.height } }
            else if let moved, !g.isEmpty, w.group == g { w.x += moved.0; w.y += moved.1 }
            return w
        }
    }

    /// Position alignée sur la grille, sur les autres widgets ou sur les bords de l'écran.
    static func snap(_ f: CGRect, to others: [CGRect], grid: Double, reach: CGFloat = 7) -> (origin: CGPoint, x: CGFloat?, y: CGFloat?) {
        var o = f.origin
        if grid > 0 { o = CGPoint(x: (f.minX / grid).rounded() * grid, y: (f.minY / grid).rounded() * grid) }
        func best(_ mine: [CGFloat], _ lines: [CGFloat]) -> (CGFloat, CGFloat)? {
            var r: (CGFloat, CGFloat)?
            for m in mine { for l in lines where abs(l - m) < abs(r?.0 ?? reach) { r = (l - m, l) } }
            return r
        }
        let x = best([f.minX, f.midX, f.maxX], others.flatMap { [$0.minX, $0.midX, $0.maxX] }), y = best([f.minY, f.midY, f.maxY], others.flatMap { [$0.minY, $0.midY, $0.maxY] })
        if let x { o.x = f.minX + x.0 }
        if let y { o.y = f.minY + y.0 }
        return (o, x?.1, y?.1)
    }
    func snapped(_ f: NSRect, except id: UUID, _ group: String) -> NSPoint {
        guard let s = NSScreen.screens.first(where: { $0.frame.contains(NSPoint(x: f.midX, y: f.midY)) }) else { return f.origin }
        let others = opt("widget.snap") ? list.filter { $0.id != id && (group.isEmpty || $0.group != group) && panels[$0.id] != nil }.map(\.frame) + [s.visibleFrame.insetBy(dx: 12, dy: 12)] : []
        let r = Self.snap(f, to: others, grid: optN("widget.grid"))
        guides(r.x, r.y, s)
        return r.origin
    }

    private lazy var lines = [GlassPanel(.zero, level: .floating, root: Color.accentColor), GlassPanel(.zero, level: .floating, root: Color.accentColor)]
    private func guides(_ x: CGFloat?, _ y: CGFloat?, _ s: NSScreen) {
        lines.forEach { $0.ignoresMouseEvents = true }
        if let x { lines[0].setFrame(NSRect(x: x - 0.5, y: s.frame.minY, width: 1, height: s.frame.height), display: true); lines[0].orderFrontRegardless() } else { lines[0].orderOut(nil) }
        if let y { lines[1].setFrame(NSRect(x: s.frame.minX, y: y - 0.5, width: s.frame.width, height: 1), display: true); lines[1].orderFrontRegardless() } else { lines[1].orderOut(nil) }
    }
    func hideGuides() { lines.forEach { $0.orderOut(nil) } }

    func raise(_ id: UUID, _ up: Bool) {
        guard let i = list.firstIndex(where: { $0.id == id }) else { return }
        remember()
        var l = list
        let w = l.remove(at: i)
        l.insert(w, at: up ? l.count : 0)
        list = l
    }

    func clicked(_ id: UUID, _ count: Int) {
        guard let w = self[id], w.isImage else { return }
        if !w.link.isEmpty { if count == 1 { Deed.run(w.link) } } else if count == 2 { QuickLook.shared.show(w.url) }
    }

    /// Images qui suivent légèrement le curseur.
    func lean(_ p: NSPoint) {
        guard !Motion.reduced else { return }
        for w in list where w.parallax {
            guard let v = panels[w.id], let s = v.screen else { continue }
            v.view.card.picture.lean(CGPoint(x: (0.5 - (p.x - s.frame.minX) / s.frame.width) * 14, y: (0.5 - (p.y - s.frame.minY) / s.frame.height) * 14))
        }
    }
    var leaning: Bool { list.contains(where: \.parallax) }

    // Autocollants : posés sur le bord de la fenêtre de devant d'une app.
    private var follow: Timer?
    private func stickers() {
        let some = list.contains { !$0.stick.isEmpty && panels[$0.id] != nil }
        if !some { follow?.invalidate(); follow = nil } else if follow == nil {
            follow = Timer.scheduledTimer(withTimeInterval: 0.15, repeats: true) { [weak self] _ in self?.stickNow() }
            follow?.tolerance = 0.05
        }
    }
    /// Un widget caché à plus de 80 % n'a pas besoin de bouger. `rects` : fenêtres, origine en haut de l'écran principal.
    func veil(_ rects: [CGRect], _ top: CGFloat) {
        let on = opt("lab.hidden")
        for w in list where w.isImage {
            guard let p = panels[w.id] else { continue }; let f = p.frame
            p.veiled = on && !w.front && w.stick.isEmpty && WinList.seen(CGRect(x: f.minX, y: top - f.maxY, width: f.width, height: f.height), under: rects) < 0.2
        }
    }
    func reload() { for p in panels.values { p.again() } }
    private func stickNow() {
        guard !Pulse.shared.paused else { return }
        let all = WinList.get(), top = NSScreen.screens.first?.frame.height ?? 0
        for w in list where !w.stick.isEmpty {
            guard let p = panels[w.id] else { continue }
            let pids = Set(NSRunningApplication.runningApplications(withBundleIdentifier: w.stick).map(\.processIdentifier))
            let r = all.first { ($0[kCGWindowLayer as String] as? Int) == 0 && pids.contains($0[kCGWindowOwnerPID as String] as? pid_t ?? 0) }.flatMap { CGRect(dictionaryRepresentation: $0[kCGWindowBounds as String] as! CFDictionary) }
            guard let r else { p.orderOut(nil); continue }
            let o = NSPoint(x: r.maxX - w.size.width * 0.8 - w.margin, y: top - r.minY - w.size.height * 0.35 - w.margin)
            if p.frame.origin != o { p.setFrameOrigin(o) }
            if !p.isVisible { p.orderFrontRegardless() }
        }
    }

    // MARK: Ajouter, remplacer, retirer

    /// Copie le fichier chez Bulle, ou nil s'il n'est pas lisible comme une image ou une vidéo.
    private func store(_ url: URL) -> (file: String, ratio: Double)? {
        let name = UUID().uuidString + (url.pathExtension.isEmpty ? "" : "." + url.pathExtension.lowercased()), to = Self.folder.appending(path: name)
        if Self.isMovie(url) {
            guard (try? FileManager.default.copyItem(at: url, to: to)) != nil else { return nil }
            let g = AVAssetImageGenerator(asset: AVURLAsset(url: to))
            g.appliesPreferredTrackTransform = true
            guard let i = Self.wait({ try? await g.image(at: .zero).image }) else { try? FileManager.default.removeItem(at: to); return nil }
            return (name, Double(i.width) / Double(i.height))
        }
        guard let p = Picture(url), p.frame(p.index, 64) != nil else { return nil }
        if opt("widget.compress"), p.delays.isEmpty, p.side != .max, p.side > 4000, Effects.shrink(url, to: to, side: 2800) { return (name, p.ratio) }
        do { try? FileManager.default.removeItem(at: to); try FileManager.default.copyItem(at: url, to: to) } catch { return nil }
        return (name, p.ratio)
    }
    private static func wait<T>(_ job: @escaping @Sendable () async -> T?) -> T? {
        let s = DispatchSemaphore(value: 0), box = Box<T?>(nil)
        Task.detached { let r = await job(); box.raw(r); s.signal() }
        _ = s.wait(timeout: .now() + 8)
        return box.v
    }

    private func insert(_ w: ImageWidget, at point: NSPoint? = nil) {
        guard let s = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) }) ?? NSScreen.main else { return }
        var w = w
        let shift = Double((list.count % 8) * 34)          // en cascade : le nouveau ne cache pas le précédent
        w.x = point.map { $0.x - w.size.width / 2 } ?? s.visibleFrame.midX - w.size.width / 2 + shift
        w.y = point.map { $0.y - w.size.height / 2 } ?? s.visibleFrame.midY - w.size.height / 2 - shift
        remember()
        list.append(w)
        if !Prefs.shared.showWidgets { Prefs.shared.showWidgets = true }
    }

    @discardableResult func add(_ urls: [URL], named: String? = nil, at point: NSPoint? = nil) -> Int {
        var added = 0
        for u in urls {
            guard let new = store(u) else { continue }
            var w = ImageWidget(name: named ?? u.deletingPathExtension().lastPathComponent, file: new.file, ratio: new.ratio)
            w.resize(new.ratio < 1 ? 260 * new.ratio : 260, limit: Self.limit(nil))
            insert(w, at: point.map { NSPoint(x: $0.x + Double(added) * 34, y: $0.y - Double(added) * 34) })
            added += 1
            heavy(w)
        }
        let bad = urls.count - added
        if bad > 0 { Toast.show("photo.badge.exclamationmark", bad == 1 ? "Ce fichier n'est pas une image lisible" : "\(bad) fichiers ne sont pas des images lisibles") }
        return added
    }

    /// GIF qui ne tient pas en mémoire : proposer une copie plus petite.
    private func heavy(_ w: ImageWidget) {
        guard opt("widget.warn"), !Self.isMovie(w.url), let p = Picture(w.url), p.delays.count > 1, case let mb = p.weight(520) / 1_000_000, mb > 100 else { return }
        DispatchQueue.main.async {
            guard AskMore.confirm("Ce GIF est lourd", "Il occuperait environ \(mb) Mo de mémoire. Bulle peut en garder une version plus petite ; ton fichier d'origine ne change pas.", ok: "Alléger") else { return }
            self.lighten(w.id)
        }
    }
    func lighten(_ id: UUID) {
        guard let w = self[id], w.isImage, let p = Picture(w.url), p.side > 200 else { return }
        let name = UUID().uuidString + "." + w.url.pathExtension, to = Self.folder.appending(path: name), side = max(160, Int(Double(min(p.side, 520)) * 0.6))
        Toast.show("arrow.down.right.and.arrow.up.left", "Allègement…", seconds: 30)
        DispatchQueue.global(qos: .userInitiated).async {
            let ok = Effects.shrink(w.url, to: to, side: side)
            DispatchQueue.main.async {
                if ok { self.change(id) { $0.file = name } }
                Toast.show(ok ? "checkmark" : "xmark.octagon", ok ? "Widget allégé" : "Impossible d'alléger ce fichier", seconds: 3)
            }
        }
    }

    func addTile(_ kind: String, text: String? = nil) {
        guard let k = Tile.byID[kind] else { return }
        var w = ImageWidget(name: k.name, file: "", ratio: k.size.width / k.size.height)
        w.kind = kind; w.width = k.size.width; w.text = text ?? k.standard; w.radius = 24
        insert(w)
    }

    func replace(_ id: UUID, with url: URL) {
        guard self[id] != nil else { return }
        guard let new = store(url) else { Toast.show("photo.badge.exclamationmark", "Ce fichier n'est pas une image lisible"); return }
        change(id) {
            $0.file = new.file; $0.ratio = new.ratio; $0.name = url.deletingPathExtension().lastPathComponent
            $0.resize($0.width, limit: Self.limit(nil))
        }
    }

    /// Le fichier copié reste jusqu'au prochain lancement : le retrait s'annule.
    func remove(_ id: UUID) {
        guard self[id] != nil else { return }
        remember()
        list.removeAll { $0.id == id }
        Toast.show("arrow.uturn.backward", "Widget retiré. « Annuler » est dans le menu des widgets", seconds: 3)
    }

    func choose(replacing id: UUID? = nil) {
        let p = NSOpenPanel()
        p.allowedContentTypes = Picture.types
        p.allowsMultipleSelection = id == nil
        p.message = "Choisis une image, un GIF ou une vidéo. Bulle en garde une copie."
        p.prompt = id == nil ? "Ajouter" : "Remplacer"
        NSApp.activate()
        guard p.runModal() == .OK else { return }
        if let id { if let u = p.url { replace(id, with: u) } } else { add(p.urls) }
    }
    /// Deuxième image pour la nuit, ou masque SVG.
    func chooseExtra(_ id: UUID, _ key: WritableKeyPath<ImageWidget, String>) {
        guard let u = AskMore.files("Choisis le fichier", many: false).first, let new = store(u) else { return }
        change(id) { $0[keyPath: key] = new.file; if key == \.maskFile { $0.shape = .custom } }
    }
    func cutOut(_ id: UUID) {
        guard let w = self[id], w.isImage, !Self.isMovie(w.url) else { return }
        Toast.show("person.crop.rectangle", "Détourage…", seconds: 60)
        Effects.subject(w.url) { u in
            guard let u else { Toast.show("person.crop.rectangle", "Aucun sujet trouvé dans cette image"); return }
            self.replace(id, with: u); self.change(id, undo: false) { $0.name = w.name; $0.rim = false }
            try? FileManager.default.removeItem(at: u)
            Toast.show("checkmark", "Sujet détouré", seconds: 2)
        }
    }

    /// Image prise sur le web. Rien n'est envoyé d'autre que la demande du fichier.
    func addLink(_ s: String, at point: NSPoint? = nil) {
        guard let u = URL(string: s.trimmingCharacters(in: .whitespacesAndNewlines)), ["http", "https"].contains(u.scheme) else { Toast.show("link", "Ce n'est pas un lien d'image"); return }
        Toast.show("arrow.down.circle", "Téléchargement…", seconds: 20)
        Task { @MainActor in
            guard let d = await Web.data(u, "image d'un widget") else { Toast.show("xmark.octagon", "Image inaccessible"); return }
            addData(d, name: u.deletingPathExtension().lastPathComponent, at: point)
        }
    }
    private func addData(_ d: Data, name: String, at point: NSPoint? = nil) {
        let type = CGImageSourceCreateWithData(d as CFData, nil).flatMap { CGImageSourceGetType($0) }.flatMap { UTType($0 as String) }
        let tmp = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString + "." + (type?.preferredFilenameExtension ?? "svg"))
        defer { try? FileManager.default.removeItem(at: tmp) }
        try? d.write(to: tmp)
        if add([tmp], named: name, at: point) > 0 { Toast.show("checkmark", "Ajoutée au bureau", seconds: 2) }
    }

    /// Image copiée dans une autre app, ou glissée depuis un navigateur. Un GIF gardé comme fichier garde son animation.
    @discardableResult func paste(from b: NSPasteboard = .general, at point: NSPoint? = nil) -> Bool {
        if let u = b.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], !u.isEmpty { return add(u, at: point) > 0 }
        if let s = b.string(forType: .URL) ?? b.string(forType: .string), s.hasPrefix("http"), s.wholeMatch(of: /(?i)\S+\.(gif|png|jpe?g|webp|heic|svg|mp4|mov)(\?\S*)?/) != nil { addLink(s, at: point); return true }
        let kinds = [UTType.gif, .webP, .png, .jpeg, .tiff]
        for t in kinds { if let d = b.data(forType: .init(t.identifier)) { addData(d, name: "Image collée", at: point); return true } }
        Toast.show("photo", "Aucune image dans le presse-papiers")
        return false
    }

    // MARK: Compositions, export

    func saveScene() {
        guard let n = Ask.text("Nom de la composition", "Les widgets affichés maintenant, avec leur place.", "Composition \(scenes.list.count + 1)") else { return }
        scenes.list.removeAll { $0.name == n }
        scenes.list.append(WidgetScene(name: n, list: list))
        Toast.show("square.stack.3d.up", "Composition enregistrée", seconds: 2)
    }
    func apply(_ s: WidgetScene) { remember(); list = s.list }

    func export() {
        guard let u = AskMore.save("Widgets de Bulle.bullewidgets") else { return }
        let files = Dictionary(list.flatMap(\.files).compactMap { f in (try? Data(contentsOf: Self.folder.appending(path: f))).map { (f, $0) } }, uniquingKeysWith: { a, _ in a })
        do { try PropertyListSerialization.data(fromPropertyList: ["liste": JSONEncoder().encode(list), "fichiers": files], format: .binary, options: 0).write(to: u) } catch { NSAlert(error: error).runModal() }
    }
    func importFile() {
        guard let u = AskMore.files("Choisis un export de widgets", many: false).first, let d = try? Data(contentsOf: u), let p = try? PropertyListSerialization.propertyList(from: d, format: nil) as? [String: Any],
              let l = p["liste"] as? Data, let f = p["fichiers"] as? [String: Data] else { Toast.show("xmark.octagon", "Ce fichier n'est pas un export de widgets"); return }
        for (n, d) in f where !n.contains("/") && !n.hasPrefix(".") { try? d.write(to: Self.folder.appending(path: n)) }
        remember()
        // Un fichier venu d'ailleurs ne doit lancer ni commande ni raccourci tout seul.
        list += Loose.list(l, like: Self.blank).map { var w = $0; w.id = UUID(); w.link = ""; if w.kind == "commande" { w.text = "" }; return w }
    }

    // MARK: Menu du clic droit

    func menu(_ id: UUID) -> NSMenu? {
        guard let w = self[id] else { return nil }
        let m = Pop()
        if w.isImage {
            m.add("Changer l'image…") { self.choose(replacing: id) }
            m.sub("Forme") { s in for f in ImageWidget.Shape.allCases { s.add(f.name, w.shape == f) { if f == .custom, w.maskFile.isEmpty { self.chooseExtra(id, \.maskFile) } else { self.setShape(id, f) } } } }
            m.sub("Filtre") { s in for (i, f) in ImageWidget.filters.enumerated() { s.add(f, w.filter == i) { self.change(id) { $0.filter = i } } } }
            m.add("Détourer le sujet") { self.cutOut(id) }
            m.add("Retourner en miroir", w.mirror) { self.change(id) { $0.mirror.toggle() } }
            if Widgets.isMovie(w.url) || Picture(w.url)?.delays.isEmpty == false { m.add("Animation en pause", w.paused) { self.change(id) { $0.paused.toggle() } } }
        } else if w.kind == "compose" { m.add("Modifier ce widget…") { MakerView.show(w) }
        } else if let k = Tile.byID[w.kind], !k.hint.isEmpty {
            m.add("\(k.hint)…") { if let t = Ask.text(k.hint, k.help, w.text) { self.change(id) { $0.text = t } } }
        }
        m.line()
        m.add("Au-dessus des fenêtres", w.front) { self.change(id) { $0.front.toggle() } }
        m.add("Mettre devant les autres") { self.raise(id, true) }
        m.add("Mettre derrière les autres") { self.raise(id, false) }
        m.sub("Groupe") { s in
            s.add("Aucun", w.group.isEmpty) { self.change(id) { $0.group = "" } }
            for g in Set(self.list.map(\.group)).subtracting([""]).sorted() { s.add(g, w.group == g) { self.change(id) { $0.group = g } } }
            s.add("Nouveau groupe…") { if let g = Ask.text("Nom du groupe", "Les widgets d'un groupe se déplacent ensemble.", "Groupe") { self.change(id) { $0.group = g } } }
        }
        m.sub("Coller à une fenêtre") { s in
            s.add("Aucune", w.stick.isEmpty) { self.change(id) { $0.stick = "" } }
            for a in NSWorkspace.shared.runningApplications where a.activationPolicy == .regular { if let b = a.bundleIdentifier { s.add(a.localizedName ?? b, w.stick == b) { self.change(id) { $0.stick = b } } } }
        }
        m.add("Verrouiller (les clics le traversent)") { self.change(id) { $0.locked = true }; Toast.show("lock.fill", "Widget verrouillé. Pour le libérer : Réglages > Widgets") }
        m.line()
        m.add("Ajouter une image ou un GIF…") { self.choose() }
        m.add("Galerie de widgets…") { Gallery.show() }
        m.add("Dupliquer") { self.duplicate(id) }
        m.add("Annuler la dernière action") { self.undo() }
        m.add("Réglages des widgets…") { SettingsTab.shared.v = .widgets; Command.settings() }
        m.line()
        m.add("Retirer") { self.remove(id) }
        return m
    }

    func setShape(_ id: UUID, _ s: ImageWidget.Shape) { change(id) { $0.shape = s; $0.resize($0.width, limit: Self.limit(nil)) } }
    func duplicate(_ id: UUID) {
        guard var w = self[id] else { return }
        w.id = UUID(); w.x += 34; w.y -= 34; w.locked = false
        remember()
        list.append(w)
    }
}

struct WidgetScene: Codable, Equatable, Identifiable { var id = UUID(); var name: String; var list: [ImageWidget] }

// MARK: - Déposer sur le bureau

/// Pendant qu'on glisse une image, une fenêtre invisible couvre le bureau, sous les fenêtres ouvertes.
final class DeskDrop: NSObject {
    static let shared = DeskDrop()
    private var panels: [NSPanel] = []
    static let types: [NSPasteboard.PasteboardType] = [.fileURL, .URL, .tiff, .png, .init("com.compuserve.gif"), .init("public.jpeg")]

    func set(_ on: Bool) {
        let mode = optI("widget.drop")
        let wanted = on && (mode == 2 || mode == 1 && NSEvent.modifierFlags.contains(.control))
        guard wanted != !panels.isEmpty else { return }
        panels.forEach { $0.orderOut(nil) }
        panels = !wanted ? [] : NSScreen.screens.map { s in
            let p = NSPanel(contentRect: s.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            p.level = NSWindow.Level(Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)
            p.backgroundColor = NSColor.black.withAlphaComponent(0.05)
            p.isOpaque = false; p.isReleasedWhenClosed = false; p.hidesOnDeactivate = false
            p.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
            p.contentView = Target(frame: NSRect(origin: .zero, size: s.frame.size))
            p.orderFrontRegardless()
            return p
        }
    }
    static func holdsImage(_ b: NSPasteboard) -> Bool {
        if let u = b.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true, .urlReadingContentsConformToTypes: Picture.types.map(\.identifier)]) as? [URL], !u.isEmpty { return true }
        return b.availableType(from: [.tiff, .png, .init("com.compuserve.gif"), .init("public.jpeg")]) != nil
    }
    private final class Target: NSView {
        override init(frame: NSRect) { super.init(frame: frame); registerForDraggedTypes(DeskDrop.types) }
        required init?(coder: NSCoder) { fatalError() }
        override func draggingEntered(_ s: NSDraggingInfo) -> NSDragOperation { DeskDrop.holdsImage(s.draggingPasteboard) ? .copy : [] }
        override func performDragOperation(_ s: NSDraggingInfo) -> Bool { Widgets.shared.paste(from: s.draggingPasteboard, at: NSEvent.mouseLocation) }
    }
}
