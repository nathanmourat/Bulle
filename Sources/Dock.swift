import AppKit
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Géométrie de la loupe

/// Tout se calcule le long du dock ; sur un côté de l'écran, la vue entière est tournée.
final class DockHover: ObservableObject {
    @Published var mouse: CGFloat = 0        // position le long du dock au repos
    @Published var amp: CGFloat = 0          // 0 = repos, 1 = loupe active
    @Published var visible = true
    @Published var length: CGFloat = 1200    // place disponible le long du bord
    @Published var status: CGFloat = 176     // longueur mesurée de la zone de l'heure
    @Published var lift: CGFloat = 0         // > 0 quand un autre dock (DockFix) occupe le bas de l'écran
}

struct DockLayout {
    static let padH: CGFloat = 14, padV: CGFloat = 9, bottom: CGFloat = 8
    let icon: CGFloat, gap: CGFloat, mouse: CGFloat, amp: CGFloat
    let boost: CGFloat                        // agrandissement maximal de la loupe
    let status: CGFloat
    private let units: [CGFloat]              // largeur relative de chaque case
    private let starts: [CGFloat]             // bord gauche de chaque case au repos, puis fin de la dernière

    init(units: [CGFloat], hover: DockHover) {
        let p = Prefs.shared
        self.units = units
        status = hover.status
        gap = min(max(p.gap, 0), 24)
        boost = min(max(p.magnify, 0), 1)
        mouse = hover.mouse
        amp = hover.amp
        // La loupe élargit la barre d'environ 1,6 icône de chaque côté : on garde cette place jusqu'aux bords.
        let room = hover.length - 2 * Self.padH - hover.status - 24 - CGFloat(units.count) * gap
        icon = min(min(max(p.iconSize, 30), 72), max(22, room / (units.reduce(0, +) + 3.2 * boost)))
        var x = Self.padH, all = [x]
        for u in units { x += u * icon + gap; all.append(x) }
        starts = all
    }

    var count: Int { units.count }
    var height: CGFloat { icon + 2 * Self.padV }
    var baseLength: CGFloat { starts[count] + status + Self.padH }

    func scale(_ i: Int) -> CGFloat {
        guard units[i] >= 1, amp > 0 else { return 1 }
        let d = abs(mouse - middle(i)) / (icon + gap)
        guard d < 2.6 else { return 1 }
        let c = cos(d / 2.6 * .pi / 2)
        return 1 + boost * amp * c * c
    }

    /// Centre de la case i au repos.
    func middle(_ i: Int) -> CGFloat { (starts[i] + starts[i + 1]) / 2 }
    func size(_ i: Int) -> CGFloat { units[i] * icon * scale(i) }
    func width(_ i: Int) -> CGFloat { size(i) + gap }
    var length: CGFloat { (0..<count).reduce(2 * Self.padH + status) { $0 + width($1) } }

    /// Décalage pour que l'icône survolée reste exactement sous le curseur.
    var offset: CGFloat {
        var x = Self.padH, base = Self.padH
        for i in 0..<count {
            let cell = starts[i + 1] - starts[i]
            if mouse < base + cell { x += max(0, mouse - base) / cell * width(i); base = max(mouse, base); break }
            x += width(i)
            base += cell
        }
        let shift = mouse < Self.padH ? 0 : base - x
        return shift + (length - baseLength) / 2
    }

    /// Hauteur dont l'icône survolée dépasse de la barre.
    var overflow: CGFloat { max(0, icon * boost - Self.padV) }

    func index(at x: CGFloat) -> Int? {
        guard x >= starts[0], x < starts[count] else { return nil }
        return starts.lastIndex { $0 <= x }
    }

    /// Centre de l'icône i, loupe comprise, par rapport au début de la barre.
    func center(_ i: Int) -> CGFloat { Self.padH + (0..<i).reduce(0) { $0 + width($1) } + width(i) / 2 }
}

/// Barre arrondie dont l'arête supérieure se soulève autour de l'icône survolée.
struct LiquidBar: Shape {
    static let headroom: CGFloat = 40
    var x: CGFloat
    var bump: CGFloat
    var corner: CGFloat = 28
    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { .init(x, bump) }
        set { x = newValue.first; bump = newValue.second }
    }

    func path(in rect: CGRect) -> Path {
        let r = CGRect(x: rect.minX, y: rect.minY + Self.headroom, width: rect.width, height: rect.height - Self.headroom)
        let radius = min(r.height / 2, corner)
        let half: CGFloat = 140
        let lo = r.minX + radius, hi = r.maxX - radius
        let cx = min(max(r.minX + x, lo), hi)
        // Près d'un bout, il n'y a plus la place de redescendre : c'est le coin lui-même qui monte avec la bosse.
        func rise(_ d: CGFloat) -> CGFloat { bump > 0.5 && d < half ? bump * (1 + cos(d / half * .pi)) / 2 : 0 }
        let yl = r.minY - rise(cx - lo), yr = r.minY - rise(hi - cx)
        let left = max(lo, cx - half), right = min(hi, cx + half)
        var p = Path()
        p.move(to: CGPoint(x: lo, y: yl))
        if bump > 0.5 {
            let top = r.minY - bump
            p.addLine(to: CGPoint(x: left, y: yl))
            p.addCurve(to: CGPoint(x: cx, y: top), control1: CGPoint(x: left + (cx - left) * 0.45, y: yl),
                       control2: CGPoint(x: cx - (cx - left) * 0.5, y: top))
            p.addCurve(to: CGPoint(x: right, y: yr), control1: CGPoint(x: cx + (right - cx) * 0.5, y: top),
                       control2: CGPoint(x: right - (right - cx) * 0.45, y: yr))
        }
        p.addLine(to: CGPoint(x: hi, y: yr))
        p.addArc(center: CGPoint(x: hi, y: yr + radius), radius: radius, startAngle: .degrees(-90), endAngle: .degrees(0), clockwise: false)
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY - radius))
        p.addArc(center: CGPoint(x: hi, y: r.maxY - radius), radius: radius, startAngle: .degrees(0), endAngle: .degrees(90), clockwise: false)
        p.addLine(to: CGPoint(x: lo, y: r.maxY))
        p.addArc(center: CGPoint(x: lo, y: r.maxY - radius), radius: radius, startAngle: .degrees(90), endAngle: .degrees(180), clockwise: false)
        p.addLine(to: CGPoint(x: r.minX, y: yl + radius))
        p.addArc(center: CGPoint(x: lo, y: yl + radius), radius: radius, startAngle: .degrees(180), endAngle: .degrees(270), clockwise: false)
        p.closeSubpath()
        return p
    }
}

// MARK: - Vue

/// Remet droit un contenu posé dans un dock tourné sur le côté.
struct Upright: ViewModifier {
    var edge: Edge
    func body(content: Content) -> some View {
        switch edge {
        case .bottom: content
        case .left: content.rotationEffect(.degrees(-90))
        case .right: content.scaleEffect(x: -1).rotationEffect(.degrees(-90))
        }
    }
}

struct DockFrame: View {
    var edge: Edge
    var size: CGSize            // longueur du bord × profondeur de la fenêtre
    var dock: DockView
    var body: some View {
        switch edge {
        case .bottom: dock
        case .left: dock.frame(width: size.width, height: size.height).rotationEffect(.degrees(90)).frame(width: size.height, height: size.width)
        case .right: dock.frame(width: size.width, height: size.height).rotationEffect(.degrees(90)).scaleEffect(x: -1).frame(width: size.height, height: size.width)
        }
    }
}

struct DockView: View {
    @ObservedObject var model: DockModel
    @ObservedObject var hover: DockHover
    @ObservedObject private var prefs = Prefs.shared
    @ObservedObject private var popups = Popups.shared
    @ObservedObject private var wallpaper = Wallpaper.shared
    @StateObject private var drag = Box<IconDrag?>(nil)
    var edge: Edge
    var onLauncher: () -> Void
    var onStatus: (ControlModel.Page) -> Void
    var onFolder: (Int) -> Void

    struct IconDrag: Equatable { var id: String; var out: CGFloat }
    private static let tearOff: CGFloat = 90

    var body: some View {
        let layout = DockLayout(units: model.units, hover: hover)
        let hovered = hover.amp > 0 ? layout.index(at: hover.mouse) : nil
        VStack(spacing: 0) {
            Spacer(minLength: 0)
            ZStack(alignment: .bottomLeading) {
                Color.clear
                    .frame(width: layout.length, height: layout.height + LiquidBar.headroom)
                    .bulleGlass(LiquidBar(x: hovered.map(layout.center) ?? min(hover.mouse, layout.length),
                                          bump: hovered == nil ? 0 : min(36, layout.icon * 0.5 * hover.amp * min(1, layout.boost / 0.62)), corner: prefs.radius), tint: prefs.tint)
                HStack(alignment: .bottom, spacing: 0) {
                    launcher(layout)
                    ForEach(Array(model.apps.enumerated()), id: \.element.id) { i, app in item(app, i + 1, layout) }
                    ForEach(Array(model.folders.enumerated()), id: \.element.id) { i, f in
                        picture(f.icon, f.name, model.apps.count + 1 + i, layout) { onFolder(model.apps.count + 1 + i) }
                    }
                    TrashIcon(size: layout.size(model.cells - 1), gap: layout.gap, edge: edge)
                    StatusCluster(edge: edge, open: onStatus)
                        .fixedSize()
                        .onGeometryChange(for: CGSize.self) { $0.size } action: { s in
                            let l = edge == .bottom ? s.width : s.height
                            if abs(hover.status - l) > 0.5 { hover.status = l }
                        }
                        .modifier(Upright(edge: edge))
                        .frame(width: layout.status, height: layout.icon)
                }
                .padding(.horizontal, DockLayout.padH)
                .padding(.bottom, DockLayout.padV)
                if let hovered, let text = title(hovered) {
                    label(text)
                        .frame(width: edge == .bottom ? nil : 0, height: edge == .bottom ? nil : 0, alignment: edge == .right ? .trailing : .leading)
                        .modifier(Upright(edge: edge))
                        .position(x: layout.center(hovered), y: LiquidBar.headroom - (edge == .bottom ? max(layout.icon * 0.5 + 22, layout.overflow + 25) : layout.overflow + 14))
                }
            }
            .frame(width: layout.length, height: layout.height + LiquidBar.headroom)
            .offset(x: layout.offset, y: hover.visible ? 0 : layout.height + 40 + hover.lift)
            .opacity(hover.visible ? 1 : 0)
        }
        .padding(.bottom, DockLayout.bottom + hover.lift)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .foregroundStyle(Look.ink)
        .environment(\.colorScheme, Look.light ? .light : .dark)
        .onDrop(of: [.fileURL], isTargeted: nil) { providers in
            loadURLs(providers) { urls in
                for u in urls {
                    if u.pathExtension == "app" { model.setPinned(u.path, true) }
                    else if u.hasDirectoryPath { model.setFolder(u.path(percentEncoded: false).trimmingSuffix("/"), true) }
                }
            }
            return true
        }
    }

    private func title(_ i: Int) -> String? {
        if let d = drag.v { return d.out > Self.tearOff ? "Relâche pour retirer" : nil }
        guard !popups.open else { return nil }
        let f = i - 1 - model.apps.count
        if i == 0 { return "Applications" }
        if f < 0 { return model.apps[i - 1].kind == .separator ? nil : model.apps[i - 1].name }
        return f < model.folders.count ? model.folders[f].name : "Corbeille"
    }

    private func label(_ text: String) -> some View {
        Text(text).font(.system(size: 13, weight: .medium)).lineLimit(1).fixedSize()
            .padding(.horizontal, 12).padding(.vertical, 6)
            .bulleGlass(Capsule(), tint: 0.45)
            .allowsHitTesting(false)
    }

    private func launcher(_ layout: DockLayout) -> some View {
        let s = layout.size(0)
        return Image(systemName: "circle.grid.3x3.fill")
            .font(.system(size: s * 0.5))
            .frame(width: s, height: s)
            .background(Look.ink.opacity(0.16), in: .rect(cornerRadius: s * 0.27, style: .continuous))
            .modifier(Upright(edge: edge))
            .padding(.horizontal, layout.gap / 2)
            .dockButton("Applications", onLauncher)
    }

    private func picture(_ image: NSImage, _ name: String, _ i: Int, _ layout: DockLayout, _ action: @escaping () -> Void) -> some View {
        IconImage(image: image, size: layout.size(i)).modifier(Upright(edge: edge))
            .padding(.horizontal, layout.gap / 2)
            .dockButton(name, action)
            .transition(.scale.combined(with: .opacity))
    }

    @ViewBuilder private func item(_ app: DockApp, _ i: Int, _ layout: DockLayout) -> some View {
        let dragged = drag.v?.id == app.id ? drag.v : nil
        Group {
            if app.kind == .separator {
                Capsule().fill(Look.ink.opacity(0.35)).frame(width: 1.5, height: layout.icon * 0.7).frame(width: layout.size(i), height: layout.icon)
            } else {
                AppIcon(app: app, size: layout.size(i), launching: model.launching.contains(app.id), windows: prefs.windowDots ? model.windows[app.id] ?? 0 : 0, edge: edge).equatable()
            }
        }
        .padding(.horizontal, layout.gap / 2)
        .contentShape(.rect)
        // Soulevée pendant un glisser : elle suit le curseur et les autres s'écartent.
        .scaleEffect(dragged == nil ? 1 : 1.12)
        .offset(x: dragged == nil ? 0 : hover.mouse - layout.middle(i), y: -max(0, dragged?.out ?? 0))
        .opacity((dragged?.out ?? 0) > Self.tearOff ? 0.55 : 1)
        .zIndex(dragged == nil ? 0 : 1)
        .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .global)
            .onChanged { g in
                let t = along(g.translation)
                guard app.pinned, abs(t.along) > 14 || t.out > 14 || drag.v != nil else { return }
                drag.v = IconDrag(id: app.id, out: t.out)
                if t.out < Self.tearOff, let target = layout.index(at: hover.mouse) { model.move(app, to: target - 1) }
            }
            .onEnded { g in
                let t = along(g.translation), was = drag.v
                withAnimation(Motion.spring(0.35, 0.3)) { drag.v = nil }
                if was != nil { if t.out > Self.tearOff { model.remove(app) } }
                else if abs(t.along) < 14, abs(t.out) < 30 { press(app, i) }
            })
        .onDrop(of: [.fileURL], isTargeted: nil) { providers in
            loadURLs(providers) { urls in
                let apps = urls.filter { $0.pathExtension == "app" }, files = urls.filter { $0.pathExtension != "app" }
                apps.forEach { model.setPinned($0.path, true) }
                if app.kind == .app, !files.isEmpty { model.openFiles(files, with: app) }
            }
            return true
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(app.name)
        .accessibilityAddTraits(.isButton)
        .accessibilityHidden(app.kind == .separator)
        .accessibilityAction { press(app, i) }
        .transition(.scale.combined(with: .opacity))
    }

    private func press(_ app: DockApp, _ i: Int) {
        switch app.kind {
        case .app: model.click(app)
        case .group: onFolder(i)
        case .separator: break
        }
    }

    /// Déplacement le long du dock, et vers l'intérieur de l'écran.
    private func along(_ t: CGSize) -> (along: CGFloat, out: CGFloat) {
        switch edge {
        case .bottom: (t.width, -t.height)
        case .left: (t.height, t.width)
        case .right: (t.height, -t.width)
        }
    }
}

extension View {
    func dockButton(_ name: String, _ action: @escaping () -> Void) -> some View {
        contentShape(.rect).onTapGesture(perform: action)
            .accessibilityElement().accessibilityLabel(name).accessibilityAddTraits(.isButton).accessibilityAction(.default, action)
    }
}

struct IconImage: View {
    @ObservedObject private var prefs = Prefs.shared
    var image: NSImage
    var size: CGFloat
    var body: some View {
        let i = Image(nsImage: image).resizable().interpolation(.high).frame(width: size, height: size)
        if prefs.tintIcons { i.saturation(0).colorMultiply(prefs.iconColor.color.mix(with: .white, by: 0.35)) } else { i }
    }
}

/// Comparable : une icône loin du curseur ne change pas de taille, elle n'est donc pas redessinée.
struct AppIcon: View, Equatable {
    var app: DockApp
    var size: CGFloat
    var launching: Bool
    var windows: Int
    var edge: Edge

    var body: some View {
        IconImage(image: app.icon, size: size)
            .overlay(alignment: .topTrailing) { BadgeView(id: app.id, members: app.members.map(\.id), size: size) }
            .modifier(Upright(edge: edge))
            .modifier(Bounce(on: launching))
            .overlay(alignment: .bottom) {
                HStack(spacing: 2.5) {
                    ForEach(0..<max(1, min(windows, 3)), id: \.self) { _ in Circle().fill(Look.ink).frame(width: 4, height: 4) }
                }
                .offset(y: 6).opacity(app.running ? 0.95 : 0)
            }
    }
}

/// Rebond de lancement : ralentit en montant, accélère en retombant.
struct Bounce: ViewModifier {
    var on: Bool
    func body(content: Content) -> some View {
        if on, !Motion.reduced {
            content.keyframeAnimator(initialValue: 0.0, repeating: true) { v, y in v.offset(y: y) } keyframes: { _ in
                CubicKeyframe(-20, duration: 0.3, startVelocity: -130, endVelocity: 0)
                CubicKeyframe(0, duration: 0.3, startVelocity: 0, endVelocity: 130)
                LinearKeyframe(0, duration: 0.06)
            }
        } else { content }
    }
}

struct BadgeView: View {
    @ObservedObject private var badges = Badges.shared
    var id: String
    var members: [String]
    var size: CGFloat
    var body: some View {
        if let text = badges.labels[id] ?? members.lazy.compactMap({ badges.labels[$0] }).first {
            Text(text).font(.system(size: max(10, size * 0.22), weight: .semibold)).lineLimit(1).foregroundStyle(.white)
                .padding(.horizontal, size * 0.09).frame(minWidth: size * 0.36, minHeight: size * 0.36)
                .background(.red, in: .capsule)
                .fixedSize()
                .offset(x: size * 0.08, y: -size * 0.06)
                .allowsHitTesting(false)
                .accessibilityLabel("pastille \(text)")
        }
    }
}

struct TrashIcon: View {
    @ObservedObject private var trash = Trash.shared
    var size: CGFloat
    var gap: CGFloat
    var edge: Edge
    var body: some View {
        Image(nsImage: NSImage(named: trash.full ? NSImage.trashFullName : NSImage.trashEmptyName) ?? NSImage())
            .resizable().interpolation(.high).scaledToFit()
            .frame(width: size, height: size)
            .modifier(Upright(edge: edge))
            .padding(.horizontal, gap / 2)
            .dockButton("Corbeille") { trash.open() }
            .onDrop(of: [.fileURL], isTargeted: nil) { providers in
                loadURLs(providers) { if !$0.isEmpty { trash.add($0) } }
                return true
            }
    }
}

extension String {
    func trimmingSuffix(_ s: String) -> String { count > 1 && hasSuffix(s) ? String(dropLast(s.count)) : self }
}

func loadURLs(_ providers: [NSItemProvider], then: @escaping ([URL]) -> Void) {
    let group = DispatchGroup()
    var urls: [URL] = []
    for p in providers {
        group.enter()
        _ = p.loadObject(ofClass: URL.self) { url, _ in
            DispatchQueue.main.async {
                if let url, url.isFileURL { urls.append(url) }
                group.leave()
            }
        }
    }
    group.notify(queue: .main) { then(urls) }
}

// MARK: - Zone de l'heure

/// Vue séparée : l'heure, la batterie et le réseau se mettent à jour sans redessiner les icônes.
struct StatusCluster: View {
    @ObservedObject private var status = Status.shared
    @ObservedObject private var power = Power.shared
    @ObservedObject private var net = Net.shared
    @ObservedObject private var agenda = Agenda.shared
    @ObservedObject private var weather = Weather.shared
    @ObservedObject private var prefs = Prefs.shared
    var edge: Edge
    var open: (ControlModel.Page) -> Void

    var body: some View {
        let side = edge != .bottom
        let stack = side ? AnyLayout(VStackLayout(spacing: 9)) : AnyLayout(HStackLayout(spacing: 9))
        stack {
            Capsule().fill(Look.ink.opacity(0.3)).frame(width: side ? 30 : 1, height: side ? 1 : 30)
            if prefs.showMenus {
                // Hors de la file principale : l'heure et le dock continuent de vivre pendant que le menu est ouvert.
                Image(systemName: "filemenu.and.selection").font(.system(size: 16, weight: .medium)).frame(width: 32, height: 32)
                    .background(Look.ink.opacity(0.16), in: .rect(cornerRadius: 9, style: .continuous))
                    .help("Menus de l'app : Fichier, Édition…")
                    .button("Menus de l'app") { RunLoop.main.perform { AppMenus.fromDock() } }
            }
            if let next = agenda.next, !side {
                two(next.title, Agenda.when(next.start, now: status.now)).frame(maxWidth: 125, alignment: .leading).button("Agenda") { open(.agenda) }
                if let link = next.link { Image(systemName: "video.fill").foregroundStyle(.green).button("Rejoindre la visio") { NSWorkspace.shared.open(link) } }
            }
            if let exam = Exam.label(status.now) { Text(exam).font(.system(size: side ? 9 : 12, weight: .semibold)).lineLimit(1).frame(maxWidth: side ? 48 : 130) }
            if let w = weather.now {
                stackPair(side) { Image(systemName: w.symbol); Text("\(w.temperature)°").font(.system(size: 12, weight: .semibold)).monospacedDigit() }.help(w.text)
            }
            if prefs.showRate, !side {
                VStack(alignment: .trailing, spacing: 1) { Text("↑ " + Net.rate(net.up)); Text("↓ " + Net.rate(net.down)) }
                    .font(.system(size: 9.5, weight: .medium)).monospacedDigit().frame(width: 64, alignment: .trailing).button("Réseau") { open(.wifi) }
            }
            if prefs.showWifi { Image(systemName: status.wifiSymbol).frame(width: 20, height: 26).button("Wi-Fi") { open(.wifi) } }
            if prefs.showVolume { Image(systemName: status.volumeSymbol).frame(width: 20, height: 26).button("Son") { open(.sound) } }
            if prefs.showBattery, let p = power.percent {
                stackPair(side) {
                    Image(systemName: power.symbol).symbolRenderingMode(power.color == .white ? .monochrome : .hierarchical)
                    if prefs.showPercent || prefs.showTimeLeft {
                        VStack(alignment: side ? .center : .leading, spacing: 0) {
                            if prefs.showPercent { Text(side ? "\(p)%" : "\(p) %").font(.system(size: 12, weight: .semibold)) }
                            if prefs.showTimeLeft, let r = power.remaining { Text(r).font(.system(size: prefs.showPercent ? 9.5 : 12, weight: .medium)).opacity(0.85) }
                        }
                        .monospacedDigit().contentTransition(.numericText())
                    }
                }
                .foregroundStyle(power.color == .white ? Look.ink : power.color)
                .button("Batterie, \(p) %") { open(.battery) }
            }
            VStack(alignment: side ? .center : .trailing, spacing: 1) {
                Text(status.now, format: .dateTime.hour().minute()).font(.system(size: 13, weight: .semibold)).monospacedDigit()
                if prefs.showDate { Text(status.now, format: side ? .dateTime.day().month(.abbreviated) : .dateTime.weekday(.abbreviated).day().month(.abbreviated)).font(.system(size: 10)).opacity(0.85) }
            }
            .lineLimit(1).fixedSize()
            .button("Centre de contrôle") { open(.main) }
        }
        .font(.system(size: 14, weight: .medium))
        .padding(edge == .bottom ? .leading : .top, 9)
        .contentShape(.rect)
        .onTapGesture { open(.main) }
    }

    private func two(_ a: String, _ b: String) -> some View {
        VStack(alignment: .leading, spacing: 1) { Text(a).font(.system(size: 12, weight: .semibold)); Text(b).font(.system(size: 10)).opacity(0.85) }.lineLimit(1)
    }

    private func stackPair<C: View>(_ side: Bool, @ViewBuilder _ c: () -> C) -> some View {
        (side ? AnyLayout(VStackLayout(spacing: 1)) : AnyLayout(HStackLayout(spacing: 4)))(c)
    }
}

private extension View {
    func button(_ name: String, _ action: @escaping () -> Void) -> some View {
        contentShape(.rect).onTapGesture(perform: action).accessibilityElement(children: .combine).accessibilityLabel(name).accessibilityAddTraits(.isButton).accessibilityAction(.default, action)
    }
}

// MARK: - Contrôleur d'un écran

/// Une fenêtre de Bulle est-elle ouverte au-dessus du dock ? Le nom de l'app survolée se cache alors.
final class Popups: ObservableObject {
    static let shared = Popups()
    @Published var open = false
}

final class DockController: NSObject {
    let screen: NSScreen
    let edge: Edge
    let model: DockModel
    let hover = DockHover()
    private(set) var panel: GlassPanel!
    private var link: CADisplayLink?
    private var hovering = false
    private var revealUntil = Date().addingTimeInterval(6)   // visible au lancement
    private var hoveredIndex: Int?
    private var wheel: CGFloat = 0
    var keepVisible: () -> Bool = { false }
    /// App ouverte sous le curseur, ou nil ; appelé seulement quand elle change.
    var onHover: (DockApp?) -> Void = { _ in }
    private(set) var hoveredApp: String?
    private static let depth: CGFloat = 310

    init(screen: NSScreen, onLauncher: @escaping (DockController) -> Void, onStatus: @escaping (DockController, ControlModel.Page) -> Void,
         onFolder: @escaping (DockController, Int) -> Void, onMenu: @escaping (DockController, DockTarget, NSEvent) -> Void) {
        self.screen = screen
        edge = Prefs.shared.edge
        let own = Prefs.shared.screenProfiles[screen.localizedName].flatMap { id in Profiles.shared.list.contains { $0.id == id } ? id : nil }
        model = own.map { DockModel(fixed: $0) } ?? .shared
        super.init()
        model.refresh()
        let f = screen.frame, tall = screen.visibleFrame.maxY - f.minY
        let frame = switch edge {
        case .bottom: NSRect(x: f.minX, y: f.minY, width: f.width, height: Self.depth)
        case .left: NSRect(x: f.minX, y: f.minY, width: Self.depth, height: tall)
        case .right: NSRect(x: f.maxX - Self.depth, y: f.minY, width: Self.depth, height: tall)
        }
        hover.length = edge == .bottom ? f.width : tall
        let level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.dockWindow)) + 1)
        let view = DockView(model: model, hover: hover, edge: edge, onLauncher: { [unowned self] in onLauncher(self) }, onStatus: { [unowned self] in onStatus(self, $0) },
                            onFolder: { [unowned self] in onFolder(self, $0) })
        panel = GlassPanel(frame, level: level, root: DockFrame(edge: edge, size: CGSize(width: hover.length, height: Self.depth), dock: view))
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenNone]
        panel.ignoresMouseEvents = true
        panel.onRightClick = { [unowned self] in onMenu(self, self.target, $0) }
        panel.onMiddleClick = { [unowned self] in if case .app(let a) = self.target, a.kind == .app { NewWindow.open(a, self.model) } }
        panel.onScroll = { [unowned self] in self.scroll($0) }
        panel.orderFrontRegardless()
    }

    private var target: DockTarget {
        guard let i = layout.index(at: hover.mouse), i > 0 else { return .bar }
        let f = i - 1 - model.apps.count
        return f < 0 ? .app(model.apps[i - 1]) : f < model.folders.count ? .folder(model.folders[f]) : .trash
    }

    /// Molette : fenêtre suivante de l'app survolée, ou volume au-dessus de la zone de l'heure.
    private func scroll(_ e: NSEvent) {
        guard e.momentumPhase == [] else { return }
        let d = (abs(e.scrollingDeltaY) > abs(e.scrollingDeltaX) ? e.scrollingDeltaY : e.scrollingDeltaX) * (e.hasPreciseScrollingDeltas ? 1 : 12) * (e.isDirectionInvertedFromDevice ? -1 : 1)
        if layout.index(at: hover.mouse) == nil {
            guard Audio.canSetVolume else { return }
            Status.shared.setVolume(min(max(Status.shared.volume + Float(d) / 400, 0), 1))
            MediaKeys.shared.showVolume()
            return
        }
        if e.phase == .began { wheel = 0 }
        wheel += d
        guard abs(wheel) > 36 else { return }
        let step = wheel > 0 ? 1 : -1
        wheel = 0
        if case .app(let a) = target, a.running, a.kind == .app { AppWindows.cycle(a, step) }
    }

    private var layout: DockLayout { DockLayout(units: model.units, hover: hover) }

    /// Rectangle du dock au repos, en coordonnées écran.
    var restRect: NSRect {
        let l = layout, f = panel.frame, depth = l.height + DockLayout.bottom
        return switch edge {
        case .bottom: NSRect(x: f.midX - l.baseLength / 2, y: f.minY + hover.lift, width: l.baseLength, height: depth)
        case .left: NSRect(x: f.minX + hover.lift, y: f.midY - l.baseLength / 2, width: depth, height: l.baseLength)
        case .right: NSRect(x: f.maxX - hover.lift - depth, y: f.midY - l.baseLength / 2, width: depth, height: l.baseLength)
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
        let p = NSEvent.mouseLocation, f = screen.frame, rest = restRect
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
        let atEdge = touching && f.insetBy(dx: -2, dy: -2).contains(p)
        if atEdge && !hover.visible { setVisible(true); revealUntil = Date().addingTimeInterval(0.8) }
        // Pendant un glisser d'icône, le curseur peut sortir du dock pour la retirer.
        let inside = hover.visible && (zone.contains(p) || atEdge || hovering && NSEvent.pressedMouseButtons == 1 && !IslandModel.shared.dragging)
        if inside {
            let x = edge == .bottom ? p.x - rest.minX : rest.maxY - p.y
            if !hovering {
                hovering = true
                panel.ignoresMouseEvents = false
                hover.mouse = x
                withAnimation(Motion.spring(0.28)) { hover.amp = Motion.reduced ? 0.001 : 1 }
                link = screen.displayLink(target: self, selector: #selector(frameTick))
                link?.add(to: .main, forMode: .common)
            } else if abs(hover.mouse - x) > 0.2 {
                withAnimation(.interactiveSpring(response: 0.12, dampingFraction: 0.9)) { hover.mouse = x }
            }
            let i = layout.index(at: x)
            if i != hoveredIndex {
                hoveredIndex = i
                if i != nil, Prefs.shared.haptics, NSEvent.pressedMouseButtons == 0 { NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now) }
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
            revealUntil = Date().addingTimeInterval(0.5)
            withAnimation(Motion.spring(0.35)) { hover.amp = 0 }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in self?.recheck() }
        }
    }

    var recheck: () -> Void = {}

    func updateVisibility(mode: HideMode, windows: [CGRect]) {
        if hovering || keepVisible() || Date() < revealUntil || mode == .never { setVisible(true); return }
        if mode == .always { setVisible(false); return }
        let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
        let r = restRect
        let flipped = CGRect(x: r.minX, y: primaryHeight - r.maxY, width: r.width, height: r.height)
        setVisible(!windows.contains { $0.intersects(flipped) })
    }

    private func setVisible(_ v: Bool) {
        guard hover.visible != v else { return }
        withAnimation(Motion.spring(0.4, 0.15)) { hover.visible = v }
    }

    func close() { link?.invalidate(); panel.orderOut(nil) }
}
