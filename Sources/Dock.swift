import AppKit
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Géométrie de la loupe

/// Tout se calcule le long du dock ; sur un côté de l'écran, la vue entière est tournée.
final class DockHover: ObservableObject {
    var size: Double?                          // taille propre à cet écran
    @Published var mouse: CGFloat = 0        // position le long du dock au repos
    @Published var amp: CGFloat = 0          // 0 = repos, 1 = loupe active
    @Published var visible = true
    @Published var length: CGFloat = 1200    // place disponible le long du bord
    @Published var status: CGFloat = 176     // longueur mesurée de la zone de l'heure
    @Published var lift: CGFloat = 0         // > 0 quand un autre dock (DockFix) occupe le bas de l'écran
    @Published var picked = false            // navigation au clavier en cours
    var shift: CGFloat = 0                   // dock flottant : décalage le long du bord
    var bare = false                         // deuxième rangée : ni heure ni état
}

struct DockLayout {
    static let padH: CGFloat = 14, padV: CGFloat = 9, bottom: CGFloat = 8
    let icon: CGFloat, gap: CGFloat, mouse: CGFloat, amp: CGFloat
    let boost: CGFloat                        // agrandissement maximal de la loupe
    let status: CGFloat
    let reach: CGFloat, foot: CGFloat, lead: CGFloat      // étendue de la loupe, place des noms, heure au début
    private let units: [CGFloat]              // largeur relative de chaque case
    private let starts: [CGFloat]             // bord gauche de chaque case au repos, puis fin de la dernière

    init(units: [CGFloat], hover: DockHover) {
        let p = Prefs.shared
        self.units = units
        let style = Style.now
        status = hover.bare ? 0 : hover.status
        reach = style.reach
        foot = style.foot
        lead = style.left && !hover.bare ? hover.status + 9 : 0
        gap = min(max(p.gap, 0), 24)
        boost = min(max(p.magnify, 0), 1)
        mouse = hover.mouse
        amp = hover.amp
        // La loupe élargit la barre d'environ 1,6 icône de chaque côté : on garde cette place jusqu'aux bords.
        let room = hover.length - 2 * Self.padH - status - 24 - CGFloat(units.count) * gap
        icon = min(min(max(hover.size ?? p.iconSize, 30), 72), max(22, room / (units.reduce(0, +) + style.room * boost)))
        var x = Self.padH + lead, all = [x]
        for u in units { x += u * icon + gap; all.append(x) }
        starts = all
    }

    var count: Int { units.count }
    var height: CGFloat { icon + 2 * Self.padV + foot }
    var baseLength: CGFloat { starts[count] + (lead > 0 ? 0 : status) + Self.padH }

    func scale(_ i: Int) -> CGFloat {
        guard units[i] >= 1, amp > 0 else { return 1 }
        let d = abs(mouse - middle(i)) / (icon + gap)
        guard d < reach else { return 1 }
        let c = cos(d / reach * .pi / 2)
        return 1 + boost * amp * c * c
    }

    /// Centre de la case i au repos.
    func middle(_ i: Int) -> CGFloat { (starts[i] + starts[i + 1]) / 2 }
    func size(_ i: Int) -> CGFloat { units[i] * icon * scale(i) }
    func width(_ i: Int) -> CGFloat { size(i) + gap }
    var length: CGFloat { (0..<count).reduce(2 * Self.padH + (lead > 0 ? lead : status)) { $0 + width($1) } }

    /// Décalage pour que l'icône survolée reste exactement sous le curseur.
    var offset: CGFloat {
        var x = Self.padH + lead, base = Self.padH + lead
        for i in 0..<count {
            let cell = starts[i + 1] - starts[i]
            if mouse < base + cell { x += max(0, mouse - base) / cell * width(i); base = max(mouse, base); break }
            x += width(i)
            base += cell
        }
        let shift = mouse < Self.padH + lead ? 0 : base - x
        return shift + (length - baseLength) / 2
    }

    /// Hauteur dont l'icône survolée dépasse de la barre.
    var overflow: CGFloat { max(0, icon * boost - Self.padV) }

    func index(at x: CGFloat) -> Int? {
        guard x >= starts[0], x < starts[count] else { return nil }
        return starts.lastIndex { $0 <= x }
    }

    /// Centre de l'icône i, loupe comprise, par rapport au début de la barre.
    func center(_ i: Int) -> CGFloat { Self.padH + lead + (0..<i).reduce(0) { $0 + width($1) } + width(i) / 2 }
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
    @ObservedObject private var keys = DockKeys.shared
    @ObservedObject private var tone = AppColor.shared
    @StateObject private var tap = Box<(id: String, at: Date, wait: DispatchWorkItem?)>(("", .distantPast, nil))
    @StateObject private var hold = Box<DispatchWorkItem?>(nil)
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
                DockBack(hover: hover, layout: layout, hovered: hovered, edge: edge, cuts: Style.now.bar == .islands ? model.apps.indices.filter { model.apps[$0].kind == .separator }.map { layout.center($0 + 1) } : [])
                HStack(alignment: .bottom, spacing: 0) {
                    if layout.lead > 0 { cluster(layout).frame(width: layout.lead, alignment: .leading) }
                    launcher(layout)
                    ForEach(Array(model.apps.enumerated()), id: \.element.id) { i, app in item(app, i + 1, layout) }
                    ForEach(Array(model.folders.enumerated()), id: \.element.id) { i, f in
                        picture(f, model.apps.count + 1 + i, layout) { onFolder(model.apps.count + 1 + i) }
                    }
                    TrashIcon(size: layout.size(model.cells - 1), gap: layout.gap, edge: edge)
                    if layout.lead == 0, !hover.bare { cluster(layout) }
                }
                .padding(.horizontal, DockLayout.padH)
                .padding(.bottom, DockLayout.padV + layout.foot)
                if let hovered, let text = title(hovered) {
                    label(text)
                        .frame(width: edge == .bottom ? nil : 0, height: edge == .bottom ? nil : 0, alignment: edge == .right ? .trailing : .leading)
                        .modifier(Upright(edge: edge))
                        .position(x: layout.center(hovered), y: LiquidBar.headroom - (edge == .bottom ? max(layout.icon * 0.5 + 22, layout.overflow + 25) : layout.overflow + 14))
                }
            }
            .frame(width: layout.length, height: layout.height + LiquidBar.headroom)
            .offset(x: layout.offset + hover.shift, y: hover.visible || Style.now.appear == 1 ? 0 : layout.height + 40 + hover.lift)
            .opacity(hover.visible ? 1 : 0)
        }
        .padding(.bottom, DockLayout.bottom + hover.lift)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .foregroundStyle(Look.ink)
        .environment(\.colorScheme, Look.light ? .light : .dark)
        .onDrop(of: [.fileURL, .url], isTargeted: nil) { providers in
            guard !opt("dock.locked") else { return false }
            DockDrop.load(providers) { urls in
                for u in urls {
                    if u.pathExtension == "app" { model.setPinned(u.path, true) }
                    else if u.hasDirectoryPath { model.setFolder(u.path(percentEncoded: false).trimmingSuffix("/"), true) }
                    else { model.addToken(u.path) }
                }
            } link: { DockDeed.site($0) } text: { _ in }
            return true
        }
    }

    private func cluster(_ layout: DockLayout) -> some View {
        StatusCluster(edge: edge, open: onStatus)
            .fixedSize()
            .onGeometryChange(for: CGSize.self) { $0.size } action: { s in
                let l = edge == .bottom ? s.width : s.height
                if abs(hover.status - l) > 0.5 { hover.status = l }
            }
            .modifier(Upright(edge: edge))
            .frame(width: layout.status, height: layout.icon)
    }

    private func title(_ i: Int) -> String? {
        if let d = drag.v { return d.out > Self.tearOff ? "Relâche pour retirer" : nil }
        guard !popups.open else { return nil }
        let f = i - 1 - model.apps.count
        if i == 0 { return "Applications" }
        if f < 0 { return [.separator, .clock].contains(model.apps[i - 1].kind) || Style.now.names ? nil : model.apps[i - 1].name }
        return f < model.folders.count ? model.folders[f].name + (USB.free(model.folders[f].path).map { " · " + $0 } ?? "") : "Corbeille" + (Trash.shared.size.map { " · " + $0 } ?? "")
    }

    private func label(_ text: String) -> some View {
        Text(text).font(Style.now.font).lineLimit(1).fixedSize()
            .padding(.horizontal, 12).padding(.vertical, 6)
            .bulleGlass(Capsule(), tint: 0.45)
            .allowsHitTesting(false)
    }

    private func launcher(_ layout: DockLayout) -> some View {
        // SwiftUI garde pour toujours un dessin de chaque symbole par taille demandée, et la loupe en demandait une nouvelle à chaque image :
        // 43 000 copies de celui-ci après un jour et demi. Il est dessiné une fois, à sa plus grande taille, puis réduit.
        let s = layout.size(0), most = (layout.icon * (1 + layout.boost) * 0.5).rounded(.up)
        return Image(systemName: "circle.grid.3x3.fill")
            .font(.bulle(size: most))
            .scaleEffect(s * 0.5 / most)
            .frame(width: s, height: s)
            .background(Look.ink.opacity(0.16), in: .rect(cornerRadius: s * 0.27, style: .continuous))
            .modifier(Upright(edge: edge))
            .padding(.horizontal, layout.gap / 2)
            .dockButton("Applications", onLauncher)
            .onDrop(of: [.fileURL], isTargeted: nil) { p in loadURLs(p) { if !$0.isEmpty { FileActions.popUp($0) } }; return true }
    }

    private func picture(_ f: DockFolder, _ i: Int, _ layout: DockLayout, _ action: @escaping () -> Void) -> some View {
        FolderIcon(folder: f, size: layout.size(i)).modifier(Upright(edge: edge))
            .padding(.horizontal, layout.gap / 2)
            .dockButton(f.name, action)
            // Un fichier lâché sur un dossier y va ; avec ⌥, il y est copié.
            .onDrop(of: [.fileURL], isTargeted: nil) { p in
                guard f.path.hasPrefix("/") else { return false }
                let copy = NSEvent.modifierFlags.contains(.option)
                loadURLs(p) { l in
                    let n = FileOps.move(l, to: URL(fileURLWithPath: f.path), copy: copy)
                    if !n.isEmpty { Toast.show("folder", "\(n.count) \(copy ? "copié" : "déplacé")\(n.count > 1 ? "s" : "") vers \(f.name)", seconds: 2.5) }
                }
                return true
            }
            .transition(.scale.combined(with: .opacity))
    }

    @ViewBuilder private func item(_ app: DockApp, _ i: Int, _ layout: DockLayout) -> some View {
        let dragged = drag.v?.id == app.id ? drag.v : nil
        Group {
            if app.kind == .separator {
                Group {
                    switch Style.now.sep {
                    case 0: Capsule().fill(Look.ink.opacity(0.35)).frame(width: 1.5, height: layout.icon * 0.7)
                    case 2: VStack(spacing: 5) { ForEach(0..<5, id: \.self) { _ in Circle().fill(Look.ink.opacity(0.45)).frame(width: 2.5, height: 2.5) } }
                    default: Color.clear
                    }
                }.frame(width: layout.size(i), height: layout.icon)
            } else if app.kind == .clock {
                DockClock(height: layout.icon).modifier(Upright(edge: edge)).frame(width: layout.icon * 2.4, height: layout.icon)
            } else {
                AppIcon(app: app, size: layout.size(i), launching: model.launching.contains(app.id), windows: prefs.windowDots ? model.windows[app.id] ?? 0 : 0, edge: edge,
                        lit: hover.amp > 0 && abs(hover.mouse - layout.middle(i)) < (layout.icon + layout.gap) / 2, picked: model.selected.contains(app.id), number: keys.numbers ? number(app) : nil, version: Style.now.version).equatable()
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
                if hold.v == nil, drag.v == nil, optI("dock.long") > 0 {
                    let w = DispatchWorkItem { tap.v.id = "tenu"; hold.v = nil; DockAct.run(optI("dock.long"), app, model) }
                    hold.v = w
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.55, execute: w)
                }
                if abs(t.along) > 8 || abs(t.out) > 8 { hold.v?.cancel() }
                guard app.pinned, !opt("dock.locked"), abs(t.along) > 14 || t.out > 14 || drag.v != nil else { return }
                drag.v = IconDrag(id: app.id, out: t.out)
                if t.out < Self.tearOff, let target = layout.index(at: hover.mouse) { model.move(app, to: target - 1) }
            }
            .onEnded { g in
                let t = along(g.translation), was = drag.v
                hold.v?.cancel(); hold.v = nil
                if tap.v.id == "tenu" { tap.v.id = ""; drag.v = nil; return }
                withAnimation(Motion.spring(0.35, 0.3)) { drag.v = nil }
                if was != nil { if t.out > Self.tearOff { if model.selected.contains(app.id), model.selected.count > 1 { model.removeSelection() } else { model.remove(app) } } else { model.gather(around: app.id) } }
                else if abs(t.along) < 14, abs(t.out) < 30 { press(app, i) }
            })
        .onDrop(of: [.fileURL, .url, .plainText], isTargeted: nil) { providers in
            DockDrop.load(providers) { urls in
                let apps = urls.filter { $0.pathExtension == "app" }, files = urls.filter { $0.pathExtension != "app" }
                if !opt("dock.locked") { apps.forEach { model.setPinned($0.path, true, at: i - 1) } }
                if app.kind == .app, !files.isEmpty { model.openFiles(files, with: app) }
            } link: { u in if app.kind == .app { model.openFiles([u], with: app) } } text: { t in if app.kind == .app { DockDrop.text(t, on: app, model) } }
            return true
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(app.name)
        .accessibilityAddTraits(.isButton)
        .accessibilityHidden(app.kind == .separator)
        .accessibilityAction { press(app, i) }
        .transition(.scale.combined(with: .opacity))
    }

    /// Chiffre du raccourci ⌃⌥1 à ⌃⌥9.
    private func number(_ app: DockApp) -> Int? {
        guard app.kind == .app, let n = model.apps.filter({ $0.kind == .app }).firstIndex(where: { $0.id == app.id }), n < 9 else { return nil }
        return n + 1
    }

    private func press(_ app: DockApp, _ i: Int) {
        let k = NSEvent.modifierFlags
        if k.contains(.shift), app.kind != .separator { if model.selected.contains(app.id) { model.selected.remove(app.id) } else { model.selected.insert(app.id) }; return }
        if !model.selected.isEmpty { model.selected = [] }
        if k.contains(.command) { DockAct.run(4, app, model); return }
        if k.contains(.option), app.kind == .app { DockAct.run(6, app, model); return }
        if k.contains(.option), app.kind == .group { app.members.forEach { model.open($0.path, id: $0.running ? nil : $0.id) }; return }
        let double = optI("dock.double")
        guard double > 0, app.kind == .app else { single(app, i); return }
        if tap.v.id == app.id, Date().timeIntervalSince(tap.v.at) < 0.3 { tap.v.wait?.cancel(); tap.v = ("", .distantPast, nil); DockAct.run(double, app, model); return }
        let w = DispatchWorkItem { single(app, i) }
        tap.v = (app.id, Date(), w)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.28, execute: w)
    }
    private func single(_ app: DockApp, _ i: Int) {
        switch app.kind {
        case .group: onFolder(i)
        case .separator: break
        default: model.click(app)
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
