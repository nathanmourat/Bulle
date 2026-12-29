import AppKit
import AVFoundation
import CoreImage
import ImageIO
import SwiftUI
import UniformTypeIdentifiers
import Vision

final class CardView: NSView {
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

final class WidgetView: NSView {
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

final class WidgetPanel: NSPanel {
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
