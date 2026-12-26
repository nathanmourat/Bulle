import AppKit
import AVFoundation
import CoreImage
import ImageIO
import SwiftUI
import UniformTypeIdentifiers
import Vision

// Compagnon du dock et menus construits avec des fonctions.

// MARK: - Compagnon du dock

final class Pet {
    static let shared = Pet()
    private var panel: GlassPanel?
    private var timer: Timer?
    private var x = 0.0, way = 1.0, rest = 0
    /// Rectangle du dock principal, donné par l'app.
    static var ground: () -> NSRect? = { nil }

    func update() {
        timer?.invalidate(); timer = nil
        panel?.orderOut(nil); panel = nil
        let k = optI("widget.pet")
        guard k > 0, !Motion.reduced else { return }
        let p = GlassPanel(NSRect(x: 0, y: 0, width: 34, height: 34), level: .init(Int(CGWindowLevelForKey(.dockWindow)) + 2), root: PetView(kind: k))
        p.ignoresMouseEvents = true
        panel = p
        timer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in self?.step() }
        timer?.tolerance = 0.03
    }
    private func step() {
        guard let panel, !Pulse.shared.paused, !Pulse.shared.eco, let g = Pet.ground() else { panel?.orderOut(nil); return }
        if !panel.isVisible { panel.orderFrontRegardless() }
        if rest > 0 { rest -= 1; return }
        if Int.random(in: 0..<160) == 0 { rest = Int.random(in: 20..<90); return }
        x += way * 1.4
        if x > g.width - 40 || x < 0 { way = -way; x = min(max(x, 0), g.width - 40); PetFacing.shared.v = way > 0 }
        panel.setFrameOrigin(NSPoint(x: g.minX + x, y: g.maxY - 4))
    }
}
private enum PetFacing { static let shared = Box(true) }
private struct PetView: View {
    var kind: Int
    @ObservedObject var facing = PetFacing.shared
    var body: some View {
        Group {
            if kind == 5 { GifView(url: URL(fileURLWithPath: (optS("widget.petFile") as NSString).expandingTildeInPath)) }
            else { Text(["", "🐈", "🐢", "🦆", "🐌"][min(kind, 4)]).font(.bulle(size: 26)) }
        }
        .scaleEffect(x: facing.v != (kind == 5) ? -1 : 1).frame(width: 34, height: 34)
    }
}

/// Image animée dans une vue SwiftUI.
struct GifView: NSViewRepresentable {
    var url: URL
    var pixels = 160
    func makeNSView(context: Context) -> PictureView { let v = PictureView(frame: .zero); v.load(Picture(url), pixels: pixels, file: url); v.play(!Motion.reduced); return v }
    func updateNSView(_ v: PictureView, context: Context) {}
}

// MARK: - Menu construit avec des fonctions

final class Pop: NSMenu {
    private final class Item: NSMenuItem {
        var run: () -> Void = {}
        @objc func fire() { run() }
    }
    @discardableResult func add(_ title: String, _ on: Bool = false, enabled: Bool = true, symbol: String? = nil, _ run: @escaping () -> Void) -> NSMenuItem {
        let i = Item(title: tr(title), action: enabled ? #selector(Item.fire) : nil, keyEquivalent: "")
        i.target = i; i.run = run; i.state = on ? .on : .off
        if let symbol { i.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil) }
        addItem(i)
        return i
    }
    func line() { if let l = items.last, !l.isSeparatorItem { addItem(.separator()) } }
    func sub(_ title: String, _ fill: (Pop) -> Void) {
        let i = NSMenuItem(title: tr(title), action: nil, keyEquivalent: ""), m = Pop()
        fill(m)
        guard m.numberOfItems > 0 else { return }
        i.submenu = m
        addItem(i)
    }
    func popUp() { popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil) }
}
