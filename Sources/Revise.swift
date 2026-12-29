import AppKit
import SwiftUI

/// Une face de fiche : texte, et image si le paquet en avait une.
struct CardFace: View {
    let text: String, pic: String
    var body: some View {
        VStack(spacing: 10) {
            if !pic.isEmpty, let i = SmallImage.read(Anki.pictures.appending(path: pic), side: 400) { Image(nsImage: i).resizable().scaledToFit().frame(maxHeight: 170).accessibilityLabel("Image de la fiche") }
            if !text.isEmpty { Text(text).multilineTextAlignment(.center).minimumScaleFactor(0.6) }
        }
    }
}

/// Révision au clavier, juste au-dessus du dock : Espace pour la réponse, 1 à revoir, 2 su, Z pour revenir, Échap pour finir.
final class Reviser: ObservableObject {
    static let shared = Reviser()
    @Published private(set) var card: Card?
    @Published private(set) var shown = false
    @Published private(set) var done = 0
    @Published private(set) var good = 0
    private var before: [(card: Card, known: Bool)] = []
    private static var panel: Veil?, monitor: Any?, key: UInt32?, told = ""

    func start() { done = 0; good = 0; before = []; next() }
    private func next() { card = Cards.shared.due.first; shown = false }
    /// Vrai si la touche a servi.
    @discardableResult func press(_ k: String) -> Bool {
        switch k {
        case " ", "\r": if card == nil { Self.hide() } else if shown { answer(true) } else { shown = true }
        case "1", "&", "left": answer(false)
        case "2", "é", "right": answer(true)
        case "z": undo()
        case "\u{1b}": Self.hide()
        default: return false
        }
        return true
    }
    /// Une réponse demande d'avoir vu l'autre face.
    private func answer(_ known: Bool) {
        guard let c = card else { return }; guard shown else { shown = true; return }
        before.append((c, known)); Cards.shared.grade(c.id, known); done += 1; if known { good += 1 }; next()
    }
    private func undo() {
        guard let (c, known) = before.popLast(), let i = Cards.shared.list.firstIndex(where: { $0.id == c.id }) else { return }
        Cards.shared.list[i] = c; done -= 1; if known { good -= 1 }; card = c; shown = true
    }

    static func show() {
        guard panel == nil else { hide(); return }
        shared.start(); let s = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main, f = s?.visibleFrame ?? .zero, w = min(620, f.width - 40), h = min(400, f.height - 140)
        let v = Veil(CGRect(x: f.midX - w / 2, y: f.minY + 96, width: w, height: h), level: .floating, clicks: true, ReviserView()); v.keys = true; v.escape = hide; v.orderFrontRegardless(); v.makeKey(); panel = v
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { e in
            guard e.window === panel, e.modifierFlags.isDisjoint(with: [.command, .control, .option]) else { return e }
            let k = [123: "left", 124: "right"][Int(e.keyCode)] ?? (e.characters ?? "").lowercased(); return shared.press(k) ? nil : e
        }
    }
    static func hide() { if let m = monitor { NSEvent.removeMonitor(m) }; monitor = nil; panel?.close(); panel = nil }
    static func register() { if let k = key { HotKeys.unregister(k) }; key = nil; if let k = Leader.parse(optS("study.reviseKey")), k.key >= 0 { key = HotKeys.register(k.key, k.mods, show) } }
    static func minute() {
        let h = optI("study.reviseAt"), c = Calendar.current.dateComponents([.hour], from: Date()), day = Energy.stamp.string(from: Date()), n = Cards.shared.due.count
        guard h > 0, c.hour == h, told != day, n > 0 else { return }; told = day
        Toast.show("rectangle.on.rectangle.angled", "\(n) fiche\(n > 1 ? "s" : "") à revoir", seconds: 15, button: "Réviser") { show() }
    }
}

struct ReviserView: View {
    @ObservedObject private var r = Reviser.shared
    @ObservedObject private var cards = Cards.shared
    var body: some View {
        VStack(spacing: 14) {
            HStack {
                Text(r.card?.deck ?? "Révision").lineLimit(1); Spacer(); Text(cards.due.isEmpty ? "" : "Encore \(cards.due.count)").monospacedDigit()
                Button {
                    Reviser.hide()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                }.buttonStyle(PressStyle()).accessibilityLabel("Fermer la révision")
            }.font(.bulle(size: 12, weight: .medium)).opacity(0.75)
            if let c = r.card {
                ScrollView {
                    VStack(spacing: 14) {
                        CardFace(text: c.front, pic: c.pic).font(.bulle(size: 24, weight: .semibold)); if r.shown { Divider(); CardFace(text: c.back, pic: c.picBack).font(.bulle(size: 20)) }
                    }.frame(maxWidth: .infinity).padding(.vertical, 8)
                }.defaultScrollAnchor(.center)
                if r.shown { HStack(spacing: 10) { key("1", "À revoir") { r.press("1") }; key("2", "Su") { r.press("2") } } } else { key("Espace", "Voir la réponse") { r.press(" ") } }
            } else {
                Spacer(); Image(systemName: "checkmark.circle").font(.system(size: 40))
                Text(cards.list.isEmpty ? "Aucune fiche. Crées-en dans « Fiches de révision »." : r.done > 0 ? "Fini : \(r.good) sues sur \(r.done)." : "Rien à revoir aujourd'hui.").font(
                    .bulle(size: 18, weight: .semibold))
                Spacer()
            }
            Text("Z : revenir à la fiche d'avant. Échap : finir.").font(.bulle(size: 11)).opacity(0.6)
        }.foregroundStyle(.white).padding(20).background(.black.opacity(0.82), in: .rect(cornerRadius: 26)).overlay(RoundedRectangle(cornerRadius: 26).stroke(.white.opacity(0.16)))
    }
    private func key(_ k: String, _ t: String, _ a: @escaping () -> Void) -> some View {
        Button {
            a()
        } label: {
            HStack(spacing: 8) {
                Text(k).font(.bulle(size: 11, weight: .bold)).padding(.horizontal, 7).padding(.vertical, 3).background(.white.opacity(0.18), in: .rect(cornerRadius: 6))
                Text(t).font(.bulle(size: 14, weight: .semibold))
            }.frame(maxWidth: .infinity).frame(height: 42).background(.white.opacity(0.1), in: .rect(cornerRadius: 14))
        }.buttonStyle(PressStyle())
    }
}
