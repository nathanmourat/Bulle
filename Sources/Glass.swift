import AppKit
import SwiftUI

/// Reflet clair sur l'arête, comme dans la vidéo.
struct Rim<S: Shape>: View {
    var shape: S
    var width: CGFloat = 1.3
    var body: some View {
        ZStack {
            if let c = Style.now.rimColor { shape.stroke(c, lineWidth: width) } else if Style.now.rim { light }
        }
        .allowsHitTesting(false)
    }
    private var light: some View {
        ZStack {
            shape.stroke(LinearGradient(colors: [.white.opacity(0.95), .white.opacity(0.35), .white.opacity(0.2), .white.opacity(0.75)],
                                        startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: width)
            shape.stroke(.white.opacity(0.22), lineWidth: 5).blur(radius: 3).clipShape(shape)
        }
    }
}

/// Couleur moyenne du fond d'écran, pour le thème accordé.
final class Wallpaper: ObservableObject {
    static let shared = Wallpaper()
    @Published var color = Color.black

    func refresh() {
        guard Prefs.shared.theme == .wallpaper, let screen = NSScreen.main, let url = NSWorkspace.shared.desktopImageURL(for: screen) else { return }
        DispatchQueue.global(qos: .utility).async {
            guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
                  let small = CGImageSourceCreateThumbnailAtIndex(source, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: 64] as CFDictionary) else { return }
            var px = [UInt8](repeating: 0, count: 4)
            let c = CGContext(data: &px, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            c?.interpolationQuality = .medium
            c?.draw(small, in: CGRect(x: 0, y: 0, width: 1, height: 1))
            let color = Color(red: Double(px[0]) / 255, green: Double(px[1]) / 255, blue: Double(px[2]) / 255)
            DispatchQueue.main.async { self.color = color }
        }
    }
}

enum Look {
    static let panel = 0.6                       // panneaux pleins de texte : plus opaques que le dock, pour rester lisibles
    /// Thème réel : celui choisi, ou clair et sombre selon l'heure ou macOS.
    static var theme: Theme {
        if Safe.mode { return .dark }
        return         switch optI("look.auto") {
        case 1: (7..<19).contains(Calendar.current.component(.hour, from: Status.shared.now)) ? .light : .dark
        case 2: UserDefaults.standard.string(forKey: "AppleInterfaceStyle") == "Dark" ? .dark : .light
        default: Prefs.shared.theme
        }
    }
    static var light: Bool { theme == .light }
    static var ink: Color { light ? Color(white: Access.contrast ? 0 : 0.08) : .white }
    static func tint(_ amount: Double) -> Color {
        let amount = Access.opaque ? 0.94 : Access.contrast ? max(0.72, amount) : amount
        if opt("look.artColor"), let c = AppColor.shared.art { return c.opacity(min(0.9, amount + 0.2)) }
        if opt("look.appColor"), let c = AppColor.shared.color { return c.opacity(min(0.9, amount + 0.2)) }
        return switch theme {
        case .dark: .black.opacity(amount)
        case .light: .white.opacity(min(0.9, amount + 0.3))
        case .color: Prefs.shared.themeColor.color.opacity(min(0.9, amount + 0.2))
        case .wallpaper: Wallpaper.shared.color.opacity(min(0.9, amount + 0.3))
        }
    }
}

/// Le verre de macOS. L'album d'essai, dessiné hors écran, le remplace par un fond uni.
private struct Pane<S: Shape>: ViewModifier {
    var shape: S, tint: Double
    func body(content: Content) -> some View {
        #if DEBUG
        if Album.folder != nil { content.background(.white.opacity(0.1), in: shape) } else { glass(content) }
        #else
        glass(content)
        #endif
    }
    private func glass(_ c: Content) -> some View { c.glassEffect((Style.now.regular ? Glass.regular : .clear).tint(Look.tint(tint)), in: shape) }
}
private struct BulleGlass<S: Shape>: ViewModifier {
    @ObservedObject private var prefs = Prefs.shared
    var shape: S
    var tint: Double
    func body(content: Content) -> some View {
        content.tracking(Access.spacing).foregroundStyle(Look.ink)
            .modifier(Pane(shape: shape, tint: tint))
            .overlay(Rim(shape: shape))
            .shadow(color: .black.opacity(prefs.shadow), radius: prefs.shadow > 0 ? 12 : 0, y: prefs.shadow > 0 ? 5 : 0)
            .environment(\.colorScheme, Look.light ? .light : .dark)
    }
}

extension View {
    /// Vrai Liquid Glass de macOS + arête lumineuse, dans le thème choisi.
    func bulleGlass<S: Shape>(_ shape: S, tint: Double = 0.22) -> some View { modifier(BulleGlass(shape: shape, tint: tint)) }

    func tile(_ radius: CGFloat = 18, active: Bool = false) -> some View {
        background(active ? AnyShapeStyle(Color.blue.opacity(0.85)) : AnyShapeStyle(Look.ink.opacity(Access.contrast ? 0.24 : 0.13)),
                   in: .rect(cornerRadius: radius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(
                Look.ink.opacity(active && Access.outline ? 1 : Access.contrast ? 0.7 : 0.18), lineWidth: active && Access.outline ? 3 : Access.contrast ? 1.4 : 0.8)
        )
        .overlay(alignment: .topTrailing) {
            if active, Access.shapes {
                Image(systemName: "checkmark.circle.fill").font(.system(size: 10, weight: .bold)).foregroundStyle(.white).padding(3).allowsHitTesting(false).accessibilityHidden(true)
            }
        }
    }
}

/// Bouton qui s'enfonce légèrement.
struct PressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .contentShape(Rectangle().inset(by: Access.big ? -7 : 0))
            .scaleEffect(configuration.isPressed ? 0.93 : 1)
            .animation(Motion.spring(0.2), value: configuration.isPressed)
    }
}

final class FirstMouseHostingView<V: View>: NSHostingView<V> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Fenêtre flottante transparente qui ne vole jamais le focus à l'app active.
final class GlassPanel: NSPanel {
    var allowsKey = false
    var onEscape: (() -> Void)?
    override var canBecomeKey: Bool { allowsKey }
    override var canBecomeMain: Bool { false }
    override func cancelOperation(_ sender: Any?) { onEscape?() }

    /// Clic droit ou ctrl + clic. Intercepté ici, sinon SwiftUI prend le ctrl + clic pour un clic simple.
    var onRightClick: ((NSEvent) -> Void)?
    var onMiddleClick: (() -> Void)?
    var onScroll: ((NSEvent) -> Void)?
    override func sendEvent(_ event: NSEvent) {
        if event.type == .scrollWheel, let onScroll { onScroll(event); return }
        if event.type == .otherMouseDown, event.buttonNumber == 2, let onMiddleClick { onMiddleClick(); return }
        let secondary = event.type == .rightMouseDown || (event.type == .leftMouseDown && event.modifierFlags.contains(.control))
        if secondary, let onRightClick { onRightClick(event) } else { super.sendEvent(event) }
    }

    init<V: View>(_ frame: NSRect, level: NSWindow.Level, key: Bool = false, root: V) {
        super.init(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        allowsKey = key
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        self.level = level
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        appearance = NSAppearance(named: .darkAqua)
        let host = FirstMouseHostingView(rootView: root)
        host.sizingOptions = []
        contentView = host
        if opt("safety.hideCapture") { sharingType = .none }
        setFrame(frame, display: false)
    }
}

/// Panneau construit à sa première ouverture, puis gardé.
final class LatePanel {
    private let make: () -> GlassPanel
    /// Nil tant que personne ne l'a ouvert.
    private(set) var made: GlassPanel?
    init(_ make: @escaping () -> GlassPanel) { self.make = make }
    var panel: GlassPanel {
        if let made { return made }
        let p = make()
        p.acceptsMouseMovedEvents = true
        made = p
        return p
    }
}
