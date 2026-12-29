import AppKit
import SwiftUI

// Figures de l'énergie et des mesures : mêmes axes, mêmes traits, même lecture au curseur, même export.

/// Huit teintes qui restent distinctes pour un daltonien, choisies à part pour un fond sombre et un fond clair. Au-delà : gris.
enum FigureInk {
    private static let dark = ["338CED", "E76624", "00A888", "D28E05", "E24D8B", "0AAC23", "9887EF", "EB6263"]
    private static let light = ["257DE0", "F47230", "00B894", "F2A600", "EE7FAC", "008A17", "6A4CE2", "EC4647"]
    static let gray = 8
    static func hex(_ i: Int, dark d: Bool) -> String { (d ? dark : light)[safe: i] ?? (d ? "8C93A0" : "8A909C") }
    static func color(_ i: Int, dark d: Bool) -> Color { (Opts.rgb(hex(i, dark: d)) ?? RGB()).color }
}

// MARK: - Axes

struct FigureAxis {
    enum Kind { case number, date, log, names([String]) }
    var low = 0.0, high = 1.0, title = "", kind = Kind.number
    /// Écart imposé entre deux graduations : des heures ou des années entières.
    var every: Double?

    /// Bornes un peu plus larges que les valeurs. `zero` : l'axe part de zéro quand toutes les valeurs sont positives.
    static func around(_ low: Double, _ high: Double, zero: Bool = false, title: String = "") -> FigureAxis {
        guard low.isFinite, high.isFinite, high >= low else { return FigureAxis(title: title) }
        let gap = high > low ? (high - low) * 0.05 : max(abs(high) * 0.1, 0.5)
        var a = low - gap, b = high + gap
        if zero, low >= 0 { a = 0 }
        if zero, high <= 0 { b = 0 }
        return FigureAxis(low: a, high: b, title: title)
    }

    func ticks(_ count: Int) -> [(at: Double, text: String)] {
        guard low.isFinite, high.isFinite, high > low else { return [] }
        switch kind {
        case .names(let l): return l.enumerated().map { (Double($0.offset) + 0.5, $0.element) }
        case .date: return FigureClock.ticks(low, high, count)
        case .log: return logTicks()
        case .number:
            let step = every ?? Self.nice((high - low) / Double(max(2, count)))
            guard step > 0, step.isFinite else { return [] }
            let first = (low / step).rounded(.up)
            return (0...40).map { (first + Double($0)) * step }.prefix { $0 <= high + step * 1e-9 }.map { ($0, Self.label($0, step)) }
        }
    }
    /// Positions écrites en log10, textes en vraie valeur : 1, 2, 5, 10…
    private func logTicks() -> [(at: Double, text: String)] {
        let a = Int(near: low.rounded(.down)), b = Int(near: high.rounded(.up))
        guard b - a < 40 else { return [] }
        let digits = b - a > 4 ? [1.0] : [1, 2, 5]
        return (a...b).flatMap { e in digits.map { $0 * pow(10, Double(e)) } }.map { (log10($0), Fmt.n($0, 3)) }.filter { $0.0 >= low && $0.0 <= high }
    }
    /// Pas rond le plus proche au-dessus : 1, 2, 2,5 ou 5 fois une puissance de dix.
    static func nice(_ v: Double) -> Double {
        guard v > 0, v.isFinite else { return 0 }
        let e = pow(10, log10(v).rounded(.down)), m = v / e
        return ([1, 2, 2.5, 5, 10].first { $0 >= m - 1e-9 } ?? 10) * e
    }
    static func label(_ v: Double, _ step: Double) -> String {
        if abs(v) < step * 1e-6 { return "0" }
        let a = abs(v)
        if a >= 10_000 || a < 0.001 { return Fmt.n(v, 5) }
        var d = max(0, min(6, Int(near: -log10(step).rounded(.down))))
        if abs((step * pow(10, Double(d))).rounded() - step * pow(10, Double(d))) > 1e-6 { d += 1 }      // un pas de 2,5
        return String(format: "%.\(d)f", v).replacingOccurrences(of: ".", with: ",")
    }
}

/// Dates en secondes depuis 1970, déjà à l'heure à montrer : aucun fuseau n'est ajouté ici.
enum FigureClock {
    static let months = ["janv.", "févr.", "mars", "avr.", "mai", "juin", "juil.", "août", "sept.", "oct.", "nov.", "déc."]
    private static let steps: [Double] = [1, 2, 5, 10, 15, 30, 60, 120, 300, 600, 900, 1800, 3600, 7200, 10_800, 21_600, 43_200, 86_400, 172_800, 604_800]

    /// Jours depuis 1970 vers année, mois, jour (calendrier grégorien).
    static func civil(_ days: Int) -> (year: Int, month: Int, day: Int) {
        let z = days + 719_468, era = (z >= 0 ? z : z - 146_096) / 146_097, doe = z - era * 146_097
        let yoe = (doe - doe / 1460 + doe / 36_524 - doe / 146_096) / 365, doy = doe - (365 * yoe + yoe / 4 - yoe / 100), mp = (5 * doy + 2) / 153
        let m = mp < 10 ? mp + 3 : mp - 9
        return (yoe + era * 400 + (m <= 2 ? 1 : 0), m, doy - (153 * mp + 2) / 5 + 1)
    }
    static func days(_ y: Int, _ m: Int, _ d: Int) -> Int {
        let y = m <= 2 ? y - 1 : y, era = (y >= 0 ? y : y - 399) / 400, yoe = y - era * 400
        let doy = (153 * (m > 2 ? m - 3 : m + 9) + 2) / 5 + d - 1, doe = yoe * 365 + yoe / 4 - yoe / 100 + doy
        return era * 146_097 + doe - 719_468
    }
    private static func split(_ t: Double) -> (day: Int, second: Int) {
        let s = Int(near: max(-6e10, min(2.5e11, t)).rounded()), d = Int((Double(s) / 86_400).rounded(.down))
        return (d, s - d * 86_400)
    }
    static func two(_ n: Int) -> String { n < 10 ? "0\(n)" : "\(n)" }
    static func hour(_ s: Int, seconds: Bool = false) -> String { "\(two(s / 3600)):\(two(s / 60 % 60))" + (seconds ? ":\(two(s % 60))" : "") }
    /// « 3 mars 2026 14:30 »
    static func full(_ t: Double) -> String {
        let (d, s) = split(t), c = civil(d)
        return "\(c.day) \(tr(months[c.month - 1])) \(c.year) \(hour(s, seconds: s % 60 != 0))"
    }
    /// « 3 mars 2026 »
    static func day(_ t: Double) -> String {
        let c = civil(split(t).day)
        return "\(c.day) \(tr(months[c.month - 1])) \(c.year)"
    }
    static func ticks(_ low: Double, _ high: Double, _ count: Int) -> [(at: Double, text: String)] {
        // Hors du calendrier utile (de l'an 68 à l'an 9892), il n'y a rien de sensé à écrire.
        guard low > -6e10, high < 2.5e11, high > low else { return [] }
        let want = (high - low) / Double(max(2, count))
        if let step = steps.first(where: { $0 >= want }) {
            // Les semaines partent d'un lundi : le 5 janvier 1970 en était un.
            let shift = step == 604_800 ? 345_600.0 : 0, first = ((low - shift) / step).rounded(.up)
            return (0...40).map { (first + Double($0)) * step + shift }.prefix { $0 <= high }.map { t in
                let (d, s) = split(t), c = civil(d)
                return (t, s == 0 && step >= 60 ? "\(c.day) \(tr(months[c.month - 1]))" : hour(s, seconds: step < 60))
            }
        }
        let every = [1, 2, 3, 6, 12, 24, 60, 120, 600].first { Double($0) * 2_629_800 >= want } ?? 1200
        var out: [(at: Double, text: String)] = [], c = civil(split(low).day), n = (c.year * 12 + c.month - 1 + every - 1) / every * every
        while out.count < 40 {
            let t = Double(days(n / 12, n % 12 + 1, 1)) * 86_400
            if t > high { break }
            c = (n / 12, n % 12 + 1, 1)
            if t >= low { out.append((t, c.month == 1 ? "\(c.year)" : tr(months[c.month - 1]))) }
            n += every
        }
        return out
    }
    /// « 1 h 30 », « 12 min », « 0,5 s », « 3 j »
    static func span(_ s: Double) -> String {
        guard s.isFinite, s >= 0 else { return "?" }
        if s < 1e-3 { return Fmt.n(s * 1e6, 3) + " µs" }
        if s < 1 { return Fmt.n(s * 1000, 3) + " ms" }
        if s < 60 { return Fmt.n(s, 3) + " s" }
        if s < 3600 { return Fmt.n(s / 60, 3) + " min" }
        if s < 172_800 { return Fmt.n(s / 3600, 3) + " h" }
        return Fmt.n(s / 86_400, 4) + " " + tr("jours")
    }
}

// MARK: - Contenu d'une figure

struct Figure {
    struct Line {
        var name = "", hue = 0
        var points: [CGPoint] = []
        var fill = false, width = 2.0
    }
    struct Bar { var from = 0.0, to = 0.0, value = 0.0, hue = 0 }
    /// Repère horizontal nommé : moyenne, talon…
    struct Level { var name = "", value = 0.0 }
    struct Whisker {
        var low = 0.0, q1 = 0.0, median = 0.0, q3 = 0.0, high = 0.0
        var far: [Double] = []
    }
    var x = FigureAxis(), y = FigureAxis()
    var lines: [Line] = [], bars: [Bar] = [], levels: [Level] = []
    var whisker: Whisker?
    /// Légende : nom et teinte. Vide pour une seule série.
    var legend: [(name: String, hue: Int)] = []
}

/// Ce que le curseur lit : une abscisse, la hauteur du point s'il y en a un, et le texte.
struct FigureReading {
    var x: Double
    var y: Double?
    var text: String
}

enum FigureDraw {
    static let margin = (left: 58.0, right: 18.0, top: 20.0, bottom: 38.0)
    static func frame(_ s: CGSize) -> CGRect {
        CGRect(x: margin.left, y: margin.top, width: max(20, s.width - margin.left - margin.right), height: max(20, s.height - margin.top - margin.bottom))
    }
    static func place(_ v: Double, _ a: FigureAxis, _ from: Double, _ size: Double) -> Double {
        a.high > a.low ? from + max(-4, min(5, (v - a.low) / (a.high - a.low))) * size : from
    }

    static func draw(_ f: Figure, _ c: inout GraphicsContext, _ s: CGSize, dark: Bool) {
        var r = frame(s)
        let ink: Color = dark ? .white : .black
        if f.whisker != nil { r.size.height -= 46 }
        func px(_ v: Double) -> Double { place(v, f.x, r.minX, r.width) }
        func py(_ v: Double) -> Double { 2 * r.maxY - place(v, f.y, r.maxY, r.height) }
        func text(_ t: String, _ size: Double = 10.5, _ dim: Double = 0.7) -> GraphicsContext.ResolvedText {
            c.resolve(Text(t).font(.bulle(size: size)).foregroundStyle(ink.opacity(dim)))
        }
        for t in f.y.ticks(max(2, Int(r.height / 42))) {
            var p = Path()
            p.move(to: CGPoint(x: r.minX, y: py(t.at)))
            p.addLine(to: CGPoint(x: r.maxX, y: py(t.at)))
            c.stroke(p, with: .color(ink.opacity(abs(t.at) < 1e-12 ? 0.35 : 0.12)), lineWidth: 1)
            c.draw(text(t.text), at: CGPoint(x: r.minX - 6, y: py(t.at)), anchor: .trailing)
        }
        let under = f.whisker == nil ? r.maxY : r.maxY + 46
        var used = -1e9
        for t in f.x.ticks(max(2, Int(r.width / 84))) {
            let l = text(t.text), w = l.measure(in: s).width, at = min(max(px(t.at), w / 2 + 2), s.width - w / 2 - 2)
            if at - w / 2 < used + 6 { continue }
            used = at + w / 2
            c.draw(l, at: CGPoint(x: at, y: under + 11))
        }
        c.draw(text(f.y.title, 10.5, 0.85), at: CGPoint(x: 4, y: 8), anchor: .leading)
        c.draw(text(f.x.title, 10.5, 0.85), at: CGPoint(x: r.maxX, y: s.height - 7), anchor: .trailing)

        var inside = c
        inside.clip(to: Path(r.insetBy(dx: -1, dy: -2)))
        for b in f.bars {
            let a = px(b.from), z = px(b.to), gap = z - a > 6 ? 1.0 : 0, y0 = py(max(f.y.low, min(f.y.high, 0))), y1 = py(b.value)
            guard z > a else { continue }
            let box = CGRect(x: a + gap, y: min(y0, y1), width: max(0.5, z - a - 2 * gap), height: abs(y1 - y0))
            inside.fill(Path(roundedRect: box, cornerRadius: min(3, box.width / 3)), with: .color(FigureInk.color(b.hue, dark: dark)))
        }
        for l in f.lines { trace(l, &inside, floor: py(max(f.y.low, min(f.y.high, 0))), dark: dark, px, py) }
        for l in f.levels where l.value >= f.y.low && l.value <= f.y.high {
            var p = Path()
            p.move(to: CGPoint(x: r.minX, y: py(l.value)))
            p.addLine(to: CGPoint(x: r.maxX, y: py(l.value)))
            c.stroke(p, with: .color(ink.opacity(0.65)), style: StrokeStyle(lineWidth: 1.5, dash: [6, 4]))
            let t = text(l.name, 10.5, 0.95), w = t.measure(in: s)
            let box = CGRect(x: r.maxX - w.width - 8, y: py(l.value) - 9 - w.height / 2, width: w.width + 8, height: w.height + 1)
            c.fill(Path(roundedRect: box, cornerRadius: 4), with: .color((dark ? Color.black : .white).opacity(0.55)))
            c.draw(t, at: CGPoint(x: r.maxX - 4, y: py(l.value) - 9), anchor: .trailing)
        }
        if let w = f.whisker { box(w, &c, r.maxY + 24, ink, dark, px) }
    }

    private static func trace(_ l: Figure.Line, _ c: inout GraphicsContext, floor: Double, dark: Bool, _ px: (Double) -> Double, _ py: (Double) -> Double) {
        var p = Path(), area = Path(), start: Double?, last = CGPoint.zero
        func close() {
            guard l.fill, let a = start else { return }
            area.addLine(to: CGPoint(x: last.x, y: floor))
            area.addLine(to: CGPoint(x: a, y: floor))
            area.closeSubpath()
        }
        for q in l.points {
            // Une valeur absente coupe le trait : le trou reste visible.
            guard q.y.isFinite, q.x.isFinite else {
                close()
                start = nil
                continue
            }
            let at = CGPoint(x: px(q.x), y: py(q.y))
            if start == nil {
                p.move(to: at)
                if l.fill {
                    area.move(to: CGPoint(x: at.x, y: floor))
                    area.addLine(to: at)
                }
                start = at.x
            } else {
                p.addLine(to: at)
                if l.fill { area.addLine(to: at) }
            }
            last = at
        }
        close()
        let hue = FigureInk.color(l.hue, dark: dark)
        if l.fill { c.fill(area, with: .color(hue.opacity(0.16))) }
        c.stroke(p, with: .color(hue), style: StrokeStyle(lineWidth: l.width, lineCap: .round, lineJoin: .round))
        if l.points.count == 1, start != nil { c.fill(Path(ellipseIn: CGRect(x: last.x - 4, y: last.y - 4, width: 8, height: 8)), with: .color(hue)) }
    }

    /// Boîte à moustaches couchée sous l'histogramme, sur le même axe.
    private static func box(_ w: Figure.Whisker, _ c: inout GraphicsContext, _ y: Double, _ ink: Color, _ dark: Bool, _ px: (Double) -> Double) {
        var p = Path()
        for (a, b) in [(w.low, w.q1), (w.q3, w.high)] {
            p.move(to: CGPoint(x: px(a), y: y))
            p.addLine(to: CGPoint(x: px(b), y: y))
        }
        for v in [w.low, w.high] {
            p.move(to: CGPoint(x: px(v), y: y - 6))
            p.addLine(to: CGPoint(x: px(v), y: y + 6))
        }
        c.stroke(p, with: .color(ink.opacity(0.75)), lineWidth: 1.5)
        let r = CGRect(x: px(w.q1), y: y - 10, width: max(1, px(w.q3) - px(w.q1)), height: 20)
        c.fill(Path(roundedRect: r, cornerRadius: 3), with: .color(FigureInk.color(0, dark: dark).opacity(0.55)))
        var m = Path()
        m.move(to: CGPoint(x: px(w.median), y: y - 10))
        m.addLine(to: CGPoint(x: px(w.median), y: y + 10))
        c.stroke(m, with: .color(ink), lineWidth: 2.5)
        for v in w.far.prefix(400) {
            c.fill(Path(ellipseIn: CGRect(x: px(v) - 2, y: y - 2, width: 4, height: 4)), with: .color(FigureInk.color(1, dark: dark)))
        }
    }
}

// MARK: - Vue

struct FigureView: View {
    var figure: Figure
    var name: String      // lu par VoiceOver
    var read: ((Double) -> FigureReading?)?
    var zoom: ((ClosedRange<Double>?) -> Void)?
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if figure.legend.count > 1 { FigureLegend(list: figure.legend) }
            Canvas { c, s in FigureDraw.draw(figure, &c, s, dark: scheme == .dark) }
                .overlay { if read != nil || zoom != nil { FigureCursor(figure: figure, read: read, zoom: zoom) } }
                .accessibilityElement().accessibilityLabel(name)
        }
    }
}

struct FigureLegend: View {
    var list: [(name: String, hue: Int)]
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        HStack(spacing: 14) {
            ForEach(list, id: \.name) { l in
                HStack(spacing: 5) {
                    RoundedRectangle(cornerRadius: 2.5).fill(FigureInk.color(l.hue, dark: scheme == .dark)).frame(width: 11, height: 11)
                    Text(l.name).font(.bulle(size: 11)).lineLimit(1)
                }
            }
        }.padding(.leading, 4)
    }
}

/// Curseur et zoom, à part : bouger la souris ne redessine pas la courbe.
private struct FigureCursor: View {
    var figure: Figure
    var read: ((Double) -> FigureReading?)?
    var zoom: ((ClosedRange<Double>?) -> Void)?
    @StateObject private var at = Box<Double?>(nil)
    @StateObject private var span = Box<(Double, Double)?>(nil)
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        GeometryReader { g in
            let r = FigureDraw.frame(g.size)
            ZStack(alignment: .topLeading) {
                Color.clear.contentShape(.rect)
                if let s = span.v {
                    Rectangle().fill(FigureInk.color(0, dark: scheme == .dark).opacity(0.25)).frame(width: abs(s.1 - s.0), height: r.height).offset(
                        x: min(s.0, s.1), y: r.minY)
                } else if let x = at.v, let v = read?(value(x, r)) {
                    mark(v, r)
                }
            }
            .onContinuousHover { h in
                if case .active(let p) = h, p.x >= r.minX, p.x <= r.maxX { at.v = p.x } else if at.v != nil { at.v = nil }
            }
            .gesture(
                DragGesture(minimumDistance: 5).onChanged { d in
                    if zoom != nil { span.v = (min(max(d.startLocation.x, r.minX), r.maxX), min(max(d.location.x, r.minX), r.maxX)) }
                }.onEnded { _ in
                    if let s = span.v, abs(s.1 - s.0) > 8 { zoom?(value(min(s.0, s.1), r)...value(max(s.0, s.1), r)) }
                    span.v = nil
                }
            )
            .onTapGesture(count: 2) { zoom?(nil) }
        }
    }
    private func value(_ x: Double, _ r: CGRect) -> Double { figure.x.low + (x - r.minX) / r.width * (figure.x.high - figure.x.low) }
    @ViewBuilder private func mark(_ v: FigureReading, _ r: CGRect) -> some View {
        let x = FigureDraw.place(v.x, figure.x, r.minX, r.width), dark = scheme == .dark
        Rectangle().fill((dark ? Color.white : .black).opacity(0.5)).frame(width: 1, height: r.height).offset(x: x, y: r.minY)
        if let y = v.y {
            let h = 2 * r.maxY - FigureDraw.place(y, figure.y, r.maxY, r.height)
            Circle().fill(FigureInk.color(0, dark: dark)).stroke(dark ? .black : .white, lineWidth: 2).frame(width: 10, height: 10).offset(x: x - 5, y: h - 5)
        }
        Text(v.text).font(.bulle(size: 11, weight: .medium)).monospacedDigit().fixedSize().padding(.horizontal, 8).padding(.vertical, 5)
            .foregroundStyle(dark ? .white : .black).background(dark ? Color(white: 0.12) : .white, in: .rect(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder((dark ? Color.white : .black).opacity(0.25)))
            .frame(width: r.width, alignment: x > r.midX ? .leading : .trailing).padding(6).offset(x: r.minX - 6, y: r.minY - 4).allowsHitTesting(false)
    }
}

// MARK: - Export

enum FigureExport {
    /// Fond blanc et encre noire par défaut, pour un rapport.
    @MainActor static func png<V: View>(_ size: CGSize, _ title: String, _ note: String, @ViewBuilder _ content: () -> V) -> Data? {
        let light = opt("energy.light")
        let v = VStack(alignment: .leading, spacing: 10) {
            if !title.isEmpty { Text(title).font(.system(size: 17, weight: .semibold)) }
            content().frame(maxWidth: .infinity, maxHeight: .infinity)
            if !note.isEmpty { Text(note).font(.system(size: 11)).opacity(0.7).fixedSize(horizontal: false, vertical: true) }
        }
        .padding(22).frame(width: size.width, height: size.height).foregroundStyle(light ? .black : .white).background(light ? .white : Color(white: 0.1))
        .environment(\.colorScheme, light ? .light : .dark)
        let r = ImageRenderer(content: v)
        r.scale = 3
        return r.cgImage.flatMap { NSBitmapImageRep(cgImage: $0).representation(using: .png, properties: [:]) }
    }
    static func save(_ name: String, _ d: Data?) {
        guard let d else {
            Toast.show("xmark.octagon", "La figure n'a pas pu être dessinée")
            return
        }
        guard let u = AskMore.save(name) else { return }
        do {
            try d.write(to: u, options: .atomic)
            Toast.show("checkmark", u.lastPathComponent, seconds: 6, button: "Montrer") { NSWorkspace.shared.activateFileViewerSelecting([u]) }
        } catch { Toast.show("xmark.octagon", trWith("Enregistrement impossible : {1}", error.localizedDescription)) }
    }
    static func copy(_ s: String) {
        Clipboard.shared.copy(s)
        Toast.show("doc.on.doc", "Copié", seconds: 1.5)
    }
}
