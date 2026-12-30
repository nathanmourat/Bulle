import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct IconImage: View {
    @ObservedObject private var prefs = Prefs.shared
    var image: NSImage
    var size: CGFloat
    var body: some View {
        let style = Style.now
        if style.bar == .pixel { Image(nsImage: Self.small(image)).resizable().interpolation(.none).frame(width: size, height: size) } else { shaped(style) }
    }
    /// Icônes réduites pour le style pixelisé.
    private static let tiny: NSCache<NSImage, NSImage> = {
        let c = NSCache<NSImage, NSImage>()
        c.countLimit = 200
        return c
    }()
    private static func small(_ i: NSImage) -> NSImage { if let t = tiny.object(forKey: i) { return t }; let t = i.fitted(11); tiny.setObject(t, forKey: i); return t }

    @ViewBuilder private func shaped(_ style: Style) -> some View {
        if style.plate { plain.scaleEffect(0.74).background(style.plateColor, in: .rect(cornerRadius: size * (style.shape == 1 ? 0.5 : style.shape == 2 ? 0.06 : 0.25), style: .continuous).inset(by: size * 0.05)) }
        else if style.shape > 0 { plain.scaleEffect(1.24).frame(width: size * 0.9, height: size * 0.9).clipShape(.rect(cornerRadius: size * [0, 0.45, 0.05, 0.24][style.shape], style: .continuous)).frame(width: size, height: size) }
        else { plain }
    }
    @ViewBuilder private var plain: some View {
        let i = Image(nsImage: image).resizable().interpolation(.high).frame(width: size, height: size)
        if prefs.tintIcons { i.saturation(0).colorMultiply(prefs.iconColor.color.mix(with: .white, by: 0.35)) } else { i }
    }
}

/// Taille de texte par quarts de point : sous la loupe, macOS garde en mémoire chaque taille de police demandée.
func stepped(_ v: CGFloat) -> CGFloat { (v * 4).rounded() / 4 }

/// Comparable : une icône loin du curseur ne change pas de taille, elle n'est donc pas redessinée.
struct AppIcon: View, Equatable {
    var app: DockApp
    var size: CGFloat
    var launching: Bool
    var windows: Int
    var edge: Edge
    var lit = false, picked = false, number: Int?, version = 0

    var body: some View {
        let style = Style.now, mark = style.dotColor ?? Look.ink
        IconImage(image: app.icon, size: size)
            .saturation(style.gray && !lit ? 0 : 1)
            .opacity(app.running || lit || app.kind != .app ? 1 : style.closed)
            .shadow(color: style.bar == .neon ? mark.opacity(0.9) : .clear, radius: style.bar == .neon ? 7 : 0)
            .background { if style.dots == 2, app.running { Circle().fill(mark.opacity(0.55)).blur(radius: 9).frame(width: size, height: size) } }
            .overlay(alignment: .topTrailing) { BadgeView(id: app.id, members: app.members.map(\.id), size: size) }
            .overlay { if app.running { SoundMark(ids: [app.id] + app.members.map(\.id), size: size) } }
            .overlay { if picked { RoundedRectangle(cornerRadius: size * 0.26, style: .continuous).strokeBorder(Color.accentColor, lineWidth: 2.5) } }
            .overlay {
                if let number {
                    Text("\(number)").font(.bulle(size: stepped(size * 0.36), weight: .bold, design: .rounded)).foregroundStyle(.white).frame(width: size * 0.52, height: size * 0.52).background(
                        .black.opacity(0.72), in: .circle
                    ).transition(.opacity)
                }
            }
            .overlay { Slow(on: launching) }
            .overlay { if style.sparks { Sparks(on: launching) } }
            .modifier(Upright(edge: edge))
            .modifier(Bounce(on: launching))
            .overlay(alignment: .bottom) {
                Group {
                    if style.dots == 1 { Capsule().fill(mark).frame(width: size * 0.4, height: 3) }
                    else if style.dots == 0 { HStack(spacing: 2.5) { ForEach(0..<max(1, min(windows, 3)), id: \.self) { _ in Circle().fill(mark).frame(width: 4, height: 4) } } }
                }
                .offset(y: 6).opacity(app.running ? 0.95 : 0)
            }
            .overlay(alignment: .bottom) { if style.names, edge == .bottom { Text(app.name).font(.bulle(size: 9.5, weight: .medium)).lineLimit(1).frame(width: size + 10).offset(y: 19) } }
    }
}

/// Lancement qui dure : un petit cercle tourne après trois secondes.
private struct Slow: View {
    var on: Bool
    @StateObject private var late = Box(false)
    var body: some View {
        ZStack { if on, late.v { ProgressView().controlSize(.small).padding(5).background(.black.opacity(0.6), in: .circle) } }
            .task(id: on) { late.v = false; guard on, opt("dock.slow") else { return }; try? await Task.sleep(for: .seconds(3)); if !Task.isCancelled { late.v = true } }
    }
}

/// Rebond de lancement : ralentit en montant, accélère en retombant.
struct Bounce: ViewModifier {
    var on: Bool
    func body(content: Content) -> some View {
        if on, !Motion.reduced, Style.now.launch > 0 {
            content.phaseAnimator([false, true]) { v, up in Style.now.launch == 1 ? AnyView(v.scaleEffect(up ? 1.16 : 0.96)) : AnyView(v.opacity(up ? 1 : 0.35)) } animation: { _ in .easeInOut(duration: 0.45) }
        } else if on, !Motion.reduced {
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
        let k = Style.now.badge
        if !Msg.hiddenBadge(id), let text = badges.labels[id] ?? members.lazy.compactMap({ badges.labels[$0] }).first {
            Text(opt("msg.dot") ? "" : text).font(.bulle(size: stepped(max(10, size * 0.22) * k), weight: .semibold)).lineLimit(1).foregroundStyle(.white)
                .padding(.horizontal, size * 0.09 * k).frame(minWidth: size * (opt("msg.dot") ? 0.2 : 0.36) * k, minHeight: size * (opt("msg.dot") ? 0.2 : 0.36) * k)
                .background(Style.now.badgeTheme ? Prefs.shared.themeColor.color : .bad, in: .capsule)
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
            .dockButton("Corbeille") { TrashView.show() }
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
            ForEach(StatusPieces.order, id: \.self) { piece($0, side) }
        }
        .font(.bulle(size: 14, weight: .medium))
        .padding(edge == .bottom ? .leading : .top, 9)
        .contentShape(.rect)
        .onTapGesture { open(.main) }
    }

    @ViewBuilder private func piece(_ id: String, _ side: Bool) -> some View {
        switch id {
        case "title": AppTitlePiece()
        case "buttons": if !side { AppButtonsPiece() }
        case "menus":
            if prefs.showMenus, opt("menu.inline"), !side { InlineMenus() } else if prefs.showMenus {
                // Hors de la file principale : l'heure et le dock continuent de vivre pendant que le menu est ouvert.
                Image(systemName: "filemenu.and.selection").font(.bulle(size: 16, weight: .medium)).frame(width: 32, height: 32)
                    .background(Look.ink.opacity(0.16), in: .rect(cornerRadius: 9, style: .continuous))
                    .help("Menus de l'app : Fichier, Édition…")
                    .button("Menus de l'app") { RunLoop.main.perform { AppMenus.fromDock() } }
                    .onHover { if $0, opt("menu.hover"), NSEvent.pressedMouseButtons == 0 { RunLoop.main.perform { AppMenus.fromDock() } } }
            }
        case "agenda":
            if let next = agenda.next, !side {
                if opt("plan.dot"), let c = next.color { Circle().fill(c).frame(width: 7, height: 7).accessibilityHidden(true) }
                two(next.title, Agenda.when(next.start, now: status.now) + (opt("study.place") && next.link == nil ? next.place.map { " · " + $0 } ?? "" : "")).frame(maxWidth: 125, alignment: .leading).button("Agenda") { open(.agenda) }
                if let link = next.link { Image(systemName: "video.fill").foregroundStyle(.good).button("Rejoindre la visio") { NSWorkspace.shared.open(link) } }
            }
        case "exam": if let exam = Exam.label(status.now) { Text(exam).font(.bulle(size: side ? 9 : 12, weight: .semibold)).lineLimit(1).frame(maxWidth: side ? 48 : 130) }
        case "weather":
            if let w = weather.now { stackPair(side) { Image(systemName: w.symbol); Text("\(w.temperature)°").font(.bulle(size: 12, weight: .semibold)).monospacedDigit() }.help(w.text) }
        case "follow": FollowPiece()
        case "rate":
            if prefs.showRate, !side {
                VStack(alignment: .trailing, spacing: 1) { Text("↑ " + Net.rate(net.up)); Text("↓ " + Net.rate(net.down)) }
                    .font(.bulle(size: 9.5, weight: .medium)).monospacedDigit().frame(width: 64, alignment: .trailing).button("Réseau") { open(.wifi) }
            }
        case "wifi": if prefs.showWifi { Image(systemName: status.wifiSymbol).frame(width: 20, height: 26).button("Wi-Fi") { open(.wifi) } }
        case "sound": if prefs.showVolume { Image(systemName: status.volumeSymbol).frame(width: 20, height: 26).button("Son") { open(.sound) } }
        case "battery": battery(side)
        case "music": MusicPiece(side: side)
        case "clock": clock(side)
        default: EmptyView()
        }
    }

    @ViewBuilder private func battery(_ side: Bool) -> some View {
        if prefs.showBattery, let p = power.percent {
            stackPair(side) {
                BatteryMark(tint: power.color == .white ? Look.ink : power.color).symbolRenderingMode(power.color == .white ? .monochrome : .hierarchical)
                let words = prefs.showPercent && optI("power.style") == 0
                if words || prefs.showTimeLeft {
                    VStack(alignment: side ? .center : .leading, spacing: 0) {
                        if words { Text(side ? "\(p)%" : "\(p) %").font(.bulle(size: 12, weight: .semibold)) }
                        if prefs.showTimeLeft, let r = power.remaining { Text(r).font(.bulle(size: words ? 9.5 : 12, weight: .medium)).opacity(0.85) }
                    }
                    .monospacedDigit().contentTransition(.numericText())
                }
            }
            .foregroundStyle(power.color == .white ? Look.ink : power.color)
            .button("Batterie, \(p) %") { open(.battery) }
        }
    }

    private func clock(_ side: Bool) -> some View {
        let s = Style.now
        return HStack(spacing: 6) {
            if s.dial { Dial(date: status.now).frame(width: 26, height: 26) }
            VStack(alignment: side ? .center : .trailing, spacing: 1) {
                (s.time.isEmpty ? Text(status.now, format: .dateTime.hour().minute()) : Text(Style.text(status.now, s.time))).font(.bulle(size: 13, weight: .semibold)).monospacedDigit()
                if prefs.showDate {
                    (s.date.isEmpty
                        ? Text(status.now, format: side ? .dateTime.day().month(.abbreviated) : .dateTime.weekday(.abbreviated).day().month(.abbreviated)) : Text(Style.text(status.now, s.date))).font(
                            .bulle(size: 10)
                        ).opacity(0.85)
                }
            }
        }
        .lineLimit(1).fixedSize()
        .button("Centre de contrôle") { open(.main) }
    }

    private func two(_ a: String, _ b: String) -> some View {
        VStack(alignment: .leading, spacing: 1) { Text(a).font(.bulle(size: 12, weight: .semibold)); Text(b).font(.bulle(size: 10)).opacity(0.85) }.lineLimit(1)
    }

    private func stackPair<C: View>(_ side: Bool, @ViewBuilder _ c: () -> C) -> some View {
        (side ? AnyLayout(VStackLayout(spacing: 1)) : AnyLayout(HStackLayout(spacing: 4)))(c)
    }
}

extension View {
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
