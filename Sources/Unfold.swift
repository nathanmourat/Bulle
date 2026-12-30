import AppKit
import SwiftUI

/// Agrandissement d'un panneau qui s'ouvre, confié à macOS.
/// Avec `scaleEffect`, le texte est redessiné à une taille nouvelle à chaque image, et macOS garde pour toujours le dessin de chaque lettre à chaque taille :
/// chaque ouverture de la recherche laissait environ 0,5 Mo. Ici, le panneau est dessiné une fois, à sa taille finale, et c'est son image qui grandit.
struct Unfold: ViewModifier {
    var on: Bool
    var from: CGFloat
    var anchor: UnitPoint
    /// Mêmes durées que le fondu qui l'accompagne.
    var open: (Double, Double) = (0.35, 0.22), close = 0.18
    func body(content: Content) -> some View { content.background(UnfoldLayer(pop: self).allowsHitTesting(false).accessibilityHidden(true)) }
}
extension View {
    func unfold(_ on: Bool, from: CGFloat, anchor: UnitPoint = .center, open: (Double, Double) = (0.35, 0.22), close: Double = 0.18) -> some View { modifier(Unfold(on: on, from: from, anchor: anchor, open: open, close: close)) }
}

private struct UnfoldLayer: NSViewRepresentable {
    var pop: Unfold
    func makeNSView(context: Context) -> UnfoldView { UnfoldView() }
    func updateNSView(_ v: UnfoldView, context: Context) { v.set(pop) }
}

final class UnfoldView: NSView {
    static let key = "bulle.ouverture"
    private var pop: Unfold?, on = false, due = false
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    fileprivate func set(_ p: Unfold) { pop = p; look() }
    override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); look() }
    /// À la toute première ouverture, la place du panneau n'est connue qu'après sa mise en page.
    override func layout() { super.layout(); if due, bounds.width > 1 { due = false; go() } }
    private func look() {
        guard let pop, window != nil, pop.on != on else { return }
        on = pop.on
        if bounds.width > 1 { go() } else { due = true; needsLayout = true }
    }

    private func go() {
        guard let pop, let root = window?.contentView, let layer = root.layer else { return }
        layer.removeAnimation(forKey: Self.key)
        guard !Motion.reduced else { return }
        // Le point fixe, compté depuis l'ancrage de la couche.
        let r = convert(bounds, to: nil), y = pop.anchor.y            // SwiftUI compte depuis le haut, la fenêtre depuis le bas
        let x = r.minX + r.width * pop.anchor.x - (root.frame.minX + root.frame.width * layer.anchorPoint.x), z = r.maxY - r.height * y - (root.frame.minY + root.frame.height * layer.anchorPoint.y)
        let small = Self.scale(pop.from, about: CGPoint(x: x, y: z)), speed = Prefs.shared.speed
        let a = on ? CASpringAnimation(perceptualDuration: pop.open.0 / speed, bounce: pop.open.1) : CABasicAnimation()
        a.keyPath = "transform"
        a.fromValue = on ? small : CATransform3DIdentity
        a.toValue = on ? CATransform3DIdentity : small
        a.duration = on ? (a as! CASpringAnimation).settlingDuration : pop.close / speed
        if !on { a.timingFunction = CAMediaTimingFunction(name: .easeOut); a.fillMode = .forwards; a.isRemovedOnCompletion = false }        // fermé : la fenêtre part juste après
        layer.add(a, forKey: Self.key)
    }
    static func scale(_ s: CGFloat, about p: CGPoint) -> CATransform3D {
        CATransform3DTranslate(CATransform3DScale(CATransform3DMakeTranslation(p.x, p.y, 0), s, s, 1), -p.x, -p.y, 0)
    }
}
