import AppKit
import EventKit
import Combine
import SwiftUI

/// SF Symbols n'a pas de logo Bluetooth.
struct BluetoothGlyph: Shape {
    func path(in r: CGRect) -> Path {
        Path { p in
            p.move(to: CGPoint(x: r.minX, y: r.minY + r.height * 0.27))
            p.addLine(to: CGPoint(x: r.maxX, y: r.minY + r.height * 0.73))
            p.addLine(to: CGPoint(x: r.midX, y: r.maxY))
            p.addLine(to: CGPoint(x: r.midX, y: r.minY))
            p.addLine(to: CGPoint(x: r.maxX, y: r.minY + r.height * 0.27))
            p.addLine(to: CGPoint(x: r.minX, y: r.minY + r.height * 0.73))
        }
    }
}

struct LevelSlider: View {
    var value: Float
    var symbol: String
    var set: (Float) -> Void
    var body: some View {
        GeometryReader { g in
            let v = CGFloat(min(max(value, 0), 1))
            ZStack(alignment: .bottom) {
                Rectangle().fill(Look.ink.opacity(0.14))
                Rectangle().fill(Look.ink.opacity(0.95)).frame(height: g.size.height * v)
                VStack {
                    Text("\(Int((v * 100).rounded())) %").font(.bulle(size: 11, weight: .semibold)).monospacedDigit()
                        .foregroundStyle(v > 0.86 ? (Look.light ? .white : .black) : Look.ink)
                    Spacer()
                    Image(systemName: symbol).font(.bulle(size: 18, weight: .medium)).foregroundStyle(v > 0.2 ? (Look.light ? Color.white : .black.opacity(0.75)) : Look.ink)
                }
                .padding(.vertical, 12)
            }
            .clipShape(.rect(cornerRadius: 24, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(Look.ink.opacity(0.25), lineWidth: 0.8))
            .contentShape(.rect)
            .gesture(DragGesture(minimumDistance: 0).onChanged { set(Float(min(max(1 - $0.location.y / g.size.height, 0), 1))) })
        }
    }
}

// MARK: - Éléments de lecture partagés

struct Artwork: View {
    @ObservedObject var media = Media.shared
    var size: CGFloat
    var body: some View {
        Group {
            if let a = media.artwork { Image(nsImage: a).resizable().scaledToFill() }
            else { Image(systemName: "music.note").font(.bulle(size: size * 0.45)).frame(width: size, height: size).background(Look.ink.opacity(0.18)) }
        }
        .frame(width: size, height: size).clipShape(.rect(cornerRadius: size * 0.24, style: .continuous))
    }
}

struct Transport: View {
    @ObservedObject var media = Media.shared
    var body: some View {
        HStack(spacing: 22) {
            button("backward.end.fill", "previous track")
            button(media.playing ? "pause.fill" : "play.fill", "playpause")
            button("forward.end.fill", "next track")
        }
        .opacity(media.app.isEmpty ? 0.4 : 1)
    }
    private func button(_ symbol: String, _ command: String) -> some View {
        Button { media.command(command) } label: { Image(systemName: symbol).font(.bulle(size: 15)).frame(width: 24, height: 22) }
            .buttonStyle(PressStyle())
    }
}

/// Barres qui bougent pendant la lecture. L'animation est confiée à macOS (Core Animation) : redessiner la vue vingt fois par seconde
/// faisait recalculer tout le centre de contrôle, même fermé.
struct Bars: View {
    var playing: Bool
    var body: some View {
        Group {
            if playing, !Motion.reduced { Moving(color: NSColor(Look.ink)) }
            else { HStack(spacing: 3) { ForEach(0..<4, id: \.self) { i in Capsule().frame(width: 3.5, height: playing ? [12, 18, 9, 15][i] : 5) } } }
        }
        .frame(width: 23, height: 22).accessibilityHidden(true)
    }

    struct Moving: NSViewRepresentable {
        var color: NSColor
        func makeNSView(context: Context) -> Strip { Strip() }
        func updateNSView(_ v: Strip, context: Context) { v.paint(color) }
    }
    final class Strip: NSView {
        let bars = (0..<4).map { _ in CALayer() }
        override init(frame: NSRect) {
            super.init(frame: frame); wantsLayer = true
            for (i, b) in bars.enumerated() {
                b.frame = CGRect(x: CGFloat(i) * 6.5, y: 7.5, width: 3.5, height: 7); b.cornerRadius = 1.75; layer?.addSublayer(b)
                let a = CAKeyframeAnimation(keyPath: "bounds.size.height"), lap = Double.pi / (2.1 + Double(i) * 0.55)
                a.values = (0...20).map { 7 + 13 * abs(sin(Double.pi * Double($0) / 20 + Double(i))) }
                a.duration = lap; a.repeatCount = .infinity; a.isRemovedOnCompletion = false
                a.preferredFrameRateRange = CAFrameRateRange(minimum: 15, maximum: 30, preferred: 24)
                b.add(a, forKey: "danse")
            }
        }
        required init?(coder: NSCoder) { nil }
        override var intrinsicContentSize: NSSize { NSSize(width: 23, height: 22) }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
        func paint(_ c: NSColor) { CATransaction.begin(); CATransaction.setDisableActions(true); bars.forEach { $0.backgroundColor = c.cgColor }; CATransaction.commit() }
    }
}
