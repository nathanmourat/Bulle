import AppKit
import SwiftUI
import UniformTypeIdentifiers

final class DockController: NSObject {
    let screen: NSScreen
    let edge: Edge
    let model: DockModel
    let hover = DockHover()
    /// Mode « Complément » : une pastille à la place du dock.
    let compact: Bool
    private(set) var panel: GlassPanel!
    private var link: CADisplayLink?
    private var hovering = false
    private var revealUntil = Date().addingTimeInterval(6)   // visible au lancement
    private var hoveredIndex: Int?
    private var wheel: CGFloat = 0
    /// Volume du Mac pendant un défilement près de l'heure, sans arrondi.
    private var heard = (value: 0.0, at: 0.0)
    private var swiped = false
    var keepVisible: () -> Bool = { false }
    /// App ouverte sous le curseur, ou nil ; appelé seulement quand elle change.
    var onHover: (DockApp?) -> Void = { _ in }
    private(set) var hoveredApp: String?
    private static let depth: CGFloat = 310

    /// Écran autorisé par le réglage « Écrans », et rien en plein écran dessus.
    var allowed = true, covered = false
    private var edgeSince: Date?

    init(screen: NSScreen, second: UUID? = nil, onTools: ((DockController) -> Void)? = nil, onLauncher: @escaping (DockController) -> Void, onStatus: @escaping (DockController, ControlModel.Page) -> Void,
         onFolder: @escaping (DockController, Int) -> Void, onMenu: @escaping (DockController, DockTarget, NSEvent) -> Void) {
        self.screen = screen
        compact = onTools != nil
        edge = compact ? Companion.seen.look.edge :
            optPairs("scr.edges").first { LauncherModel.fold($0.0) == LauncherModel.fold(screen.localizedName) }.map { p in
                let v = LauncherModel.fold(p.1); return v.contains("gauche") ? .left : v.contains("droit") ? .right : .bottom
            } ?? Prefs.shared.edge
        hover.size = optPairs("scr.sizes").first { LauncherModel.fold($0.0) == LauncherModel.fold(screen.localizedName) }.flatMap { Double(fr: $0.1) }
        let own = Prefs.shared.screenProfiles[screen.localizedName].flatMap { id in Profiles.shared.list.contains { $0.id == id } ? id : nil }
        model = (second ?? own).map { DockModel(fixed: $0) } ?? .shared
        super.init()
        hover.bare = second != nil
        hover.shift = optN("dock.dx")
        model.refresh()
        let f = screen.frame, tall = screen.visibleFrame.maxY - f.minY
        let frame = switch edge {
        case .bottom: NSRect(x: f.minX, y: f.minY, width: f.width, height: Self.depth)
        case .left: NSRect(x: f.minX, y: f.minY, width: Self.depth, height: tall)
        case .right: NSRect(x: f.maxX - Self.depth, y: f.minY, width: Self.depth, height: tall)
        }
        hover.length = edge == .bottom ? f.width : tall
        // Un geste peut finir après un changement d'écran, qui remplace le dock.
        launch = { [weak self] in if let self { onLauncher(self) } }
        folder = { [weak self] i in if let self { onFolder(self, i) } }
        let level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.dockWindow)) + 1)
        if let onTools {
            pill = Companion.spot(f, Companion.free(screen), Companion.seen)
            panel = GlassPanel(pill.insetBy(dx: -Self.halo, dy: -Self.halo), level: level, root: PillView(hover: hover, size: pill.width) { [weak self] in if let self { onTools(self) } })
            panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenNone]
            panel.ignoresMouseEvents = true
            panel.onRightClick = { [weak self] e in if let self { onMenu(self, .bar, e) } }
            panel.orderFrontRegardless()
            return
        }
        let view = DockView(model: model, hover: hover, edge: edge, onLauncher: { [weak self] in if let self { onLauncher(self) } }, onStatus: { [weak self] p in if let self { onStatus(self, p) } },
                            onFolder: { [weak self] i in if let self { onFolder(self, i) } })
        panel = GlassPanel(frame, level: level, root: DockFrame(edge: edge, size: CGSize(width: hover.length, height: Self.depth), dock: view))
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenNone]
        panel.ignoresMouseEvents = true
        panel.onRightClick = { [weak self] e in if let self { onMenu(self, self.target, e) } }
        panel.onMiddleClick = { [weak self] in if let self, case .app(let a) = self.target, a.kind == .app { DockAct.run(optI("dock.middle"), a, self.model) } }
        panel.onScroll = { [weak self] in self?.scroll($0) }
        panel.orderFrontRegardless()
    }

    // MARK: Pastille

    private static let halo: CGFloat = 14           // place de l'ombre et du léger agrandissement
    private var pill = NSRect.zero
    /// Suit le Dock d'Apple. Faux si la taille change : la pastille est alors à refaire.
    func settle() -> Bool {
        let r = Companion.spot(screen.frame, Companion.free(screen), Companion.seen)
        guard abs(r.width - pill.width) < 0.5 else { return false }
        if r != pill { pill = r; panel.setFrame(r.insetBy(dx: -Self.halo, dy: -Self.halo), display: true) }
        return true
    }
    /// Autour de la pastille, tout reste au Dock d'Apple : seuls les clics posés sur elle sont pris.
    private func pillMoved(_ p: NSPoint) {
        let f = screen.frame
        let shore = switch edge {
        case .bottom: NSRect(x: pill.minX, y: f.minY, width: pill.width, height: pill.minY - f.minY)
        case .left: NSRect(x: f.minX, y: pill.minY, width: pill.minX - f.minX, height: pill.height)
        case .right: NSRect(x: pill.maxX, y: pill.minY, width: f.maxX - pill.maxX, height: pill.height)
        }
        let atEdge = switch edge {
        case .bottom: abs(p.y - f.minY) <= 3 && pill.minX...pill.maxX ~= p.x
        case .left: abs(p.x - f.minX) <= 3 && pill.minY...pill.maxY ~= p.y
        case .right: abs(p.x - f.maxX) <= 3 && pill.minY...pill.maxY ~= p.y
        }
        if atEdge, !hover.visible, !(covered && opt("dock.noFull")) { setVisible(true) }
        let on = hover.visible && pill.contains(p), near = on || hover.visible && (atEdge || shore.contains(p))
        if near { revealUntil = Date().addingTimeInterval(max(0.8, optN("dock.linger"))) }
        if panel.ignoresMouseEvents == on { panel.ignoresMouseEvents = !on }
        guard hovering != on else { return }
        hovering = on
        withAnimation(Motion.spring(0.25)) { hover.amp = on ? 1 : 0 }
        if !on { DispatchQueue.main.asyncAfter(deadline: .now() + max(0.8, optN("dock.linger")) + 0.1) { [weak self] in self?.recheck() } }
    }

    /// Dessine et montre tout de suite, sans attendre la fin du tour de boucle.
    func draw() {
        panel.contentView?.layoutSubtreeIfNeeded()
        panel.displayIfNeeded()
        CATransaction.flush()
    }

    private var target: DockTarget {
        guard let i = layout.index(at: hover.mouse), i > 0 else { return .bar }
        let f = i - 1 - model.apps.count
        return f < 0 ? .app(model.apps[i - 1]) : f < model.folders.count ? .folder(model.folders[f]) : .trash
    }

    /// Molette : fenêtre suivante de l'app survolée, ou volume au-dessus de la zone de l'heure.
    func scroll(_ e: NSEvent) {
        guard e.momentumPhase == [] else { return }
        let d = (abs(e.scrollingDeltaY) > abs(e.scrollingDeltaX) ? e.scrollingDeltaY : e.scrollingDeltaX) * (e.hasPreciseScrollingDeltas ? 1 : 12) * (e.isDirectionInvertedFromDevice ? -1 : 1)
        let l = layout, onBar = l.index(at: hover.mouse).map { i in i > 0 && i <= model.apps.count && model.apps[i - 1].kind == .separator } ?? false
        if e.phase == .began { wheel = 0 }
        if case .app(let a) = target, AppWheel.first(a, e.modifierFlags, hidden: model.full.count > model.apps.count), let i = l.index(at: hover.mouse) {
            AppWheel.turn(a, model.instances(a), Double(d), fresh: e.phase == .began, at: place(AppWheel.size, at: i), edge)
            return
        }
        if onBar || l.index(at: hover.mouse) == 0 || model.full.count > model.apps.count && NSEvent.modifierFlags.contains(.shift) || optI("dock.visibleMax") > 0 {
            if model.full.count > model.apps.count || opt("dock.wheelProfile") && Profiles.shared.list.count > 1 {
                wheel += d
                guard abs(wheel) > 30 else { return }
                let step = wheel > 0 ? 1 : -1
                wheel = 0
                if model.full.count > model.apps.count { model.first = max(0, model.first + step); withAnimation(Motion.spring(0.3)) { model.refresh() } }
                else { let p = Profiles.shared, n = p.list.count; p.select(p.list[(p.index(nil) + step + n) % n].id); Toast.show("rectangle.stack", p.list[p.index(nil)].name, seconds: 1.5) }
                return
            }
        }
        if l.index(at: hover.mouse) == nil {
            guard Audio.canSetVolume else { return }
            // Certaines sorties arrondissent le volume : repartir de leur valeur à chaque cran bloquerait un défilement lent.
            let t = CACurrentMediaTime(), real = Double(Status.shared.volume), from = t - heard.at < 1.5 && abs(heard.value - real) < 0.07 ? heard.value : real
            heard = (min(max(from + Double(d) / 400, 0), 1), t)
            Status.shared.setVolume(Float(heard.value))
            MediaKeys.shared.showVolume()
            return
        }
        wheel += d
        guard abs(wheel) > 36 else { return }
        let step = wheel > 0 ? 1 : -1
        wheel = 0
        guard case .app(let a) = target, a.running, a.kind == .app else { return }
        // Un seul geste par balayage : quitter ne doit pas se répéter.
        if optI("dock.swipe") == 1 {
            if e.hasPreciseScrollingDeltas, !swiped {
                swiped = true; DockAct.run(e.scrollingDeltaY * (e.isDirectionInvertedFromDevice ? -1 : 1) > 0 ? 3 : 2, a, model)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in self?.swiped = false }
            }
        }
        else { AppWindows.cycle(a, step) }
    }

    private var layout: DockLayout { DockLayout(units: model.units, hover: hover) }

    /// Rectangle du dock au repos, en coordonnées écran.
    var restRect: NSRect {
        if compact { return pill }
        let l = layout, f = panel.frame, depth = l.height + DockLayout.bottom
        return switch edge {
        case .bottom: NSRect(x: f.midX - l.baseLength / 2 + hover.shift, y: f.minY + hover.lift, width: l.baseLength, height: depth)
        case .left: NSRect(x: f.minX + hover.lift, y: f.midY - l.baseLength / 2 - hover.shift, width: depth, height: l.baseLength)
        case .right: NSRect(x: f.maxX - hover.lift - depth, y: f.midY - l.baseLength / 2 - hover.shift, width: depth, height: l.baseLength)
        }
    }

    /// Place d'une fenêtre posée au-dessus de la case i, loupe comprise. `margin` : bord transparent de la fenêtre.
    func place(_ size: CGSize, at i: Int, margin: CGFloat = 0) -> NSRect {
        let l = layout, r = restRect, area = screen.visibleFrame, out = l.overflow + 8 - margin, c = l.middle(min(i, l.count - 1))
        var o = switch edge {
        case .bottom: NSPoint(x: r.minX + c - size.width / 2, y: r.maxY + out)
        case .left: NSPoint(x: r.maxX + out, y: r.maxY - c - size.height / 2)
        case .right: NSPoint(x: r.minX - out - size.width, y: r.maxY - c - size.height / 2)
        }
        o.x = min(max(o.x, screen.frame.minX + 20 - margin), screen.frame.maxX - 20 + margin - size.width)
        o.y = min(max(o.y, screen.frame.minY), area.maxY - size.height)
        return NSRect(origin: o, size: size)
    }

    /// Fenêtre alignée sur le début (recherche) ou la fin (centre de contrôle) du dock.
    func corner(_ size: CGSize, end: Bool) -> NSPoint {
        let r = restRect, f = screen.frame, top = screen.visibleFrame.maxY
        var o = switch edge {
        case .bottom: NSPoint(x: end ? r.maxX - size.width + 20 : r.minX - 20, y: r.maxY - 8)
        case .left: NSPoint(x: r.maxX - 8, y: end ? r.minY - 20 : r.maxY - size.height + 20)
        case .right: NSPoint(x: r.minX + 8 - size.width, y: end ? r.minY - 20 : r.maxY - size.height + 20)
        }
        o.x = min(max(o.x, f.minX), f.maxX - size.width)
        o.y = min(max(o.y, f.minY), top - size.height)
        return o
    }

    private func report(_ app: DockApp?) {
        guard app?.id != hoveredApp else { return }
        hoveredApp = app?.id
        onHover(app)
    }

    func setLift(_ lift: CGFloat, animated: Bool) {
        guard hover.lift != lift else { return }
        withAnimation(animated ? Motion.spring(0.4) : nil) { hover.lift = lift }
    }

    @objc private func frameTick() { mouseMoved() }

    /// Appelé à chaque mouvement de souris, puis à chaque image de l'écran tant que le curseur est sur le dock.
    func mouseMoved() {
        guard !DockKeyboard.active, allowed else { return }
        let p = NSEvent.mouseLocation
        if compact { pillMoved(p); return }
        // Loin du bord et rien d'ouvert : il n'y a rien à calculer. C'est le cas de presque tous les mouvements.
        if !hovering, !panel.frame.insetBy(dx: -4, dy: -4).contains(p) { edgeSince = nil; return }
        let f = screen.frame, rest = restRect
        var zone = rest
        if hovering {
            let out = max(34, layout.overflow + 12)
            switch edge {
            case .bottom: zone = zone.insetBy(dx: -30, dy: 0); zone.size.height += out
            case .left: zone = zone.insetBy(dx: 0, dy: -30); zone.size.width += out
            case .right: zone = zone.insetBy(dx: 0, dy: -30); zone.origin.x -= out; zone.size.width += out
            }
        }
        let touching = switch edge {
        case .bottom: p.y <= f.minY + 3 && zone.minX...zone.maxX ~= p.x
        case .left: p.x <= f.minX + 3 && zone.minY...zone.maxY ~= p.y
        case .right: p.x >= f.maxX - 3 && zone.minY...zone.maxY ~= p.y
        }
        let middle = edge == .bottom ? abs(p.x - zone.midX) < zone.width / 6 : abs(p.y - zone.midY) < zone.height / 6
        let atEdge = touching && f.insetBy(dx: -2, dy: -2).contains(p) && (hover.visible || (!opt("dock.center") || middle) && !(covered && opt("dock.noFull")))
        if atEdge && !hover.visible {
            // Le curseur immobile n'envoie plus rien : on revérifie soi-même à la fin du délai.
            let wait = optN("dock.reveal")
            if edgeSince == nil { edgeSince = Date(); if wait > 0 { DispatchQueue.main.asyncAfter(deadline: .now() + wait + 0.02) { [weak self] in self?.mouseMoved() } } }
            guard Date().timeIntervalSince(edgeSince!) >= wait else { return }
            setVisible(true); revealUntil = Date().addingTimeInterval(0.8)
        }
        if !atEdge { edgeSince = nil }
        // Pendant un glisser d'icône, le curseur peut sortir du dock pour la retirer.
        let inside = hover.visible && (zone.contains(p) || atEdge || hovering && NSEvent.pressedMouseButtons == 1 && !IslandModel.shared.dragging)
        if inside {
            let x = edge == .bottom ? p.x - rest.minX : rest.maxY - p.y
            if !hovering {
                hovering = true
                panel.ignoresMouseEvents = false
                hover.mouse = x
                withAnimation(Motion.spring(0.28)) { hover.amp = lens }
                link = screen.displayLink(target: self, selector: #selector(frameTick))
                link?.add(to: .main, forMode: .common)
            } else if abs(hover.mouse - x) > 0.2 {
                withAnimation(.interactiveSpring(response: 0.12, dampingFraction: 0.9)) { hover.mouse = x }
            }
            if Style.now.lensKey, hover.amp != lens { withAnimation(Motion.spring(0.2)) { hover.amp = lens } }
            let i = layout.index(at: x)
            if i != hoveredIndex {
                hoveredIndex = i
                if i != nil, NSEvent.pressedMouseButtons == 0 { Access.tap() }
                if opt("access.speak"), let i, model.apps.indices.contains(i - 1) { Access.say(model.apps[i - 1].name) }
            }
            let app = i.flatMap { model.apps.indices.contains($0 - 1) ? model.apps[$0 - 1] : nil }
            report(app?.running == true && app?.kind == .app ? app : nil)
        } else if hovering {
            hovering = false
            hoveredIndex = nil
            report(nil)
            link?.invalidate()
            link = nil
            panel.ignoresMouseEvents = true
            let linger = optN("dock.linger")
            revealUntil = Date().addingTimeInterval(linger)
            withAnimation(Motion.spring(0.35)) { hover.amp = 0 }
            DispatchQueue.main.asyncAfter(deadline: .now() + linger + 0.1) { [weak self] in self?.recheck() }
        }
    }

    var recheck: () -> Void = {}

    private var lens: CGFloat { Motion.reduced || Style.now.lensKey && !DockKeys.shared.lens ? 0.001 : 1 }

    // MARK: Clavier

    var count: Int { layout.count }
    func name(_ i: Int) -> String {
        let f = i - 1 - model.apps.count
        return i == 0 ? "Applications" : f < 0 ? model.apps[i - 1].name : f < model.folders.count ? model.folders[f].name : "Corbeille"
    }
    /// Icône choisie au clavier, ou nil à la fin.
    func keyboard(_ i: Int?) {
        if let i { setVisible(true); withAnimation(Motion.spring(0.2)) { hover.picked = true; hover.mouse = layout.middle(i); hover.amp = 1 } }
        else { withAnimation(Motion.spring(0.3)) { hover.picked = false; hover.amp = 0 }; revealUntil = Date().addingTimeInterval(1); DispatchQueue.main.asyncAfter(deadline: .now() + 1.1) { [weak self] in self?.recheck() } }
    }
    /// Aperçu demandé au clavier.
    func previewNow(_ i: Int) { if let a = model.apps[safe: i - 1], a.kind == .app { hoveredApp = a.id; onHover(a) } }
    func activate(_ i: Int) {
        let f = i - 1 - model.apps.count
        if i == 0 { launch() } else if f < 0 { let a = model.apps[i - 1]; if a.kind == .group { folder(i) } else if a.kind != .separator { model.click(a) } } else if f < model.folders.count { folder(i) } else { TrashView.show() }
    }
    private var launch: () -> Void = {}, folder: (Int) -> Void = { _ in }

    func updateVisibility(mode: HideMode, windows: [CGRect]) {
        guard allowed else { setVisible(false); return }
        if DockKeyboard.active { return }
        if hovering || keepVisible() || Date() < revealUntil || mode == .never { setVisible(true); return }
        if mode == .always { setVisible(false); return }
        let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
        let r = restRect
        let flipped = CGRect(x: r.minX, y: primaryHeight - r.maxY, width: r.width, height: r.height)
        setVisible(!windows.contains { $0.intersects(flipped) })
    }

    private func setVisible(_ v: Bool) {
        guard hover.visible != v else { return }
        withAnimation(Style.now.appear == 1 ? Motion.ease(0.25) : Motion.spring(0.4, Style.now.appear == 2 ? 0.42 : 0.15)) { hover.visible = v }
    }

    /// Vide aussi la fenêtre : l'enregistreur d'écran de macOS, réveillé par le premier aperçu, en garde une pour toujours, avec tout ce qu'elle contient.
    /// Au tour suivant : la fermeture peut venir d'un clic encore en cours dans ce dock.
    func close() {
        link?.invalidate(); link = nil
        panel.orderOut(nil)
        DispatchQueue.main.async { [panel] in panel?.contentView = nil }
    }
}
