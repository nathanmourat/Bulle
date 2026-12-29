import AppKit
import SwiftUI

/// Fenêtre « Air humide » : un ou deux états, leur bilan, et le diagramme.
final class AirBoard: ObservableObject {
    static let title = "Air humide"
    @Published var t1 = 30.0
    @Published var rh1 = 75.0
    @Published var t2 = 24.0
    @Published var rh2 = 50.0
    @Published var two = true
    @Published var flow = 500.0
    /// Changer l'altitude revient à la pression de l'atmosphère standard.
    @Published var altitude = 0.0 { didSet { if altitude != oldValue { asked = nil } } }
    /// Pression demandée telle quelle, en Pa : une cuve à 2 bar n'est à aucune altitude.
    @Published private(set) var asked: Double?

    init(_ q: AirText.Ask? = nil) {
        guard let q else { return }
        (t1, rh1, two) = (q.first.t, q.first.rh, q.second != nil)
        if let b = q.second { (t2, rh2) = (b.t, b.rh) }
        if q.m3h > 0 { flow = q.m3h }
        if let z = q.altitude { altitude = z } else { press(q.first.p) }
    }
    /// L'altitude suit la pression, au plus près de ce que l'atmosphère standard connaît.
    func press(_ p: Double) {
        altitude = max(-500, min(9000, Self.height(p)))
        asked = abs(p - HumidAir.pressure(altitude: altitude)) < 0.5 ? nil : p
    }
    /// Altitude dont la pression standard vaut p.
    static func height(_ p: Double) -> Double { abs(p - 101_325) < 1 ? 0 : ((1 - pow(p / 101_325, 1 / 5.2559)) / 2.25577e-5).rounded() }

    var pressure: Double { asked ?? HumidAir.pressure(altitude: altitude) }
    /// L'altitude à écrire dans un rapport. Nil si la pression a été donnée directement.
    private var place: Double? { asked == nil ? altitude : nil }
    var first: HumidAir? { HumidAir(t1, rh1, pressure: pressure) }
    var second: HumidAir? { two ? HumidAir(t2, rh2, pressure: pressure) : nil }
    var change: AirChange? { if let a = first, let b = second { AirChange(a, b, m3h: flow) } else { nil } }
    var report: String {
        guard let a = first else { return "" }
        guard let b = second, let c = change else { return AirReport.one(a, place) }
        return AirReport.two(c, AirText.Ask(first: a, second: b, m3h: flow, altitude: place))
    }
    static func show(_ q: AirText.Ask? = nil) {
        let b = AirBoard(q)
        ToolWindow.show(title, CGSize(width: 960, height: 730)) { AirView(b: b) }
    }
}

struct AirView: View {
    @ObservedObject var b: AirBoard
    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            ScrollView { side.padding(.trailing, 4) }.frame(width: 320)
            VStack(alignment: .leading, spacing: 8) {
                AirChart(first: b.first, second: b.second, pressure: b.pressure)
                Text("Courbes : humidité relative de 10 à 100 %. Lignes obliques : enthalpie, en kJ/kg d'air sec. À droite : eau, en g/kg d'air sec.")
                    .font(.bulle(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                HStack {
                    Button("Copier le détail") { FigureExport.copy(b.report) }.disabled(b.first == nil)
                    Button("Diagramme en PNG…") { FigureExport.save(tr("Air humide") + ".png", png()) }
                }
            }
        }
    }
    @MainActor func png() -> Data? {
        FigureExport.png(
            CGSize(width: 1000, height: 700), tr("Diagramme de l'air humide"), trWith("Pression : {1} hPa. Formules ASHRAE.", Fmt.n(b.pressure / 100, 5))
        ) {
            AirChart(first: b.first, second: b.second, pressure: b.pressure)
        }
    }
    private var side: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(b.two ? "État 1, à l'entrée" : "État de l'air").font(.bulle(size: 13, weight: .semibold))
            NumberLine(name: "Température", value: $b.t1, unit: "°C", range: HumidAir.range)
            NumberLine(name: "Humidité relative", value: $b.rh1, unit: "%", range: 0...100)
            facts(b.first)
            Toggle("Comparer à un second état", isOn: $b.two).font(.bulle(size: 12))
            if b.two {
                Text("État 2, à la sortie").font(.bulle(size: 13, weight: .semibold))
                NumberLine(name: "Température", value: $b.t2, unit: "°C", range: HumidAir.range)
                NumberLine(name: "Humidité relative", value: $b.rh2, unit: "%", range: 0...100)
                facts(b.second)
                NumberLine(name: "Débit d'air, à l'entrée", value: $b.flow, unit: "m³/h", range: 0...10_000_000)
                if let c = b.change { result(c) }
            }
            NumberLine(
                name: "Altitude", value: $b.altitude, unit: "m", range: -500...9000, help: "Donne la pression par l'atmosphère standard. 0 m : 1 013,25 hPa.")
            NumberLine(
                name: "Pression", value: Binding(get: { b.pressure / 100 }, set: { b.press($0 * 100) }), unit: "hPa", range: 200...2000,
                help: "Suit l'altitude. Tape-la directement pour une cuve, une gaine ou une mesure de baromètre.")
            if b.asked != nil {
                Text("Pression donnée directement : l'altitude n'est qu'un repère.").font(.bulle(size: 11)).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
    @ViewBuilder private func facts(_ a: HumidAir?) -> some View {
        if let a {
            VStack(spacing: 3) {
                ForEach(a.facts, id: \.name) { f in
                    HStack {
                        Text(tr(f.name)).foregroundStyle(.secondary)
                        Spacer()
                        Text(f.value + " " + tr(f.unit)).monospacedDigit()
                    }.font(.bulle(size: 11.5))
                }
            }.padding(9).tile(12)
        } else {
            Text("À cette température et cette pression, l'air ne peut pas porter autant d'eau.").font(.bulle(size: 11.5)).foregroundStyle(Color.bad)
        }
    }
    private func result(_ c: AirChange) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(AirReport.headline(c), systemImage: c.total < 0 ? "snowflake" : "flame").font(.bulle(size: 14, weight: .semibold))
            Text(AirReport.detail(c)).font(.bulle(size: 11.5))
            if c.drained > 0 {
                Text(trWith("Dont {1} emportés par les condensats", AirReport.kw(c.drained))).font(.bulle(size: 11)).foregroundStyle(.secondary)
            }
            if c.needsReheat {
                Text("Une batterie froide seule n'y arrive pas : il faut refroidir plus bas, puis réchauffer. La puissance réelle sera donc plus forte.")
                    .font(.bulle(size: 11)).foregroundStyle(.secondary)
            } else if let s = c.surface {
                Text(trWith("Batterie froide : surface vers {1} °C.", HumidAir.one(s))).font(.bulle(size: 11)).foregroundStyle(.secondary)
            }
        }.fixedSize(horizontal: false, vertical: true).padding(9).frame(maxWidth: .infinity, alignment: .leading).tile(12)
    }
}

/// Diagramme psychrométrique : température en bas, eau à droite.
struct AirChart: View {
    var first: HumidAir?
    var second: HumidAir?
    var pressure: Double
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        Canvas { c, s in draw(&c, s, dark: scheme == .dark) }.accessibilityElement().accessibilityLabel("Diagramme de l'air humide")
            .accessibilityValue([first, second].compactMap { $0?.short }.joined(separator: ", "))
    }
    static func bounds(_ l: [HumidAir]) -> (t: ClosedRange<Double>, w: Double) {
        let t = l.map(\.t), low = min(0, ((t.min() ?? 0) - 5) / 5).rounded(.down) * 5, high = max(45, (((t.max() ?? 0) + 5) / 5).rounded(.up) * 5)
        let w = max(20, ((l.map(\.w).max() ?? 0) * 1250 / 5).rounded(.up) * 5)
        return (low...high, w)
    }
    private func draw(_ c: inout GraphicsContext, _ s: CGSize, dark: Bool) {
        let states = [first, second].compactMap { $0 }, (range, top) = Self.bounds(states), ink: Color = dark ? .white : .black
        let r = CGRect(x: 14, y: 26, width: max(20, s.width - 62), height: max(20, s.height - 62))
        func at(_ t: Double, _ g: Double) -> CGPoint {
            CGPoint(x: r.minX + (t - range.lowerBound) / (range.upperBound - range.lowerBound) * r.width, y: r.maxY - g / top * r.height)
        }
        func text(_ t: String, _ size: Double = 10.5, _ dim: Double = 0.7) -> GraphicsContext.ResolvedText {
            c.resolve(Text(t).font(.bulle(size: size)).foregroundStyle(ink.opacity(dim)))
        }
        func grams(_ t: Double, _ share: Double) -> Double {
            let v = share * HumidAir.saturation(t)
            return v < pressure * 0.9 ? HumidAir.ratio(v, pressure) * 1000 : 1e6
        }
        func line(_ a: CGPoint, _ b: CGPoint, _ dim: Double, dash: [CGFloat] = []) {
            var p = Path()
            p.move(to: a)
            p.addLine(to: b)
            c.stroke(p, with: .color(ink.opacity(dim)), style: StrokeStyle(lineWidth: 1, dash: dash))
        }
        for t in FigureAxis(low: range.lowerBound, high: range.upperBound).ticks(max(3, Int(r.width / 70))) {
            line(at(t.at, 0), at(t.at, min(top, grams(t.at, 1))), 0.13)
            c.draw(text(t.text), at: CGPoint(x: at(t.at, 0).x, y: r.maxY + 11))
        }
        for w in FigureAxis(low: 0, high: top).ticks(max(3, Int(r.height / 44))) {
            // La ligne part de la courbe de saturation : au-dessus, il n'y a plus d'air humide, mais du brouillard.
            let v = w.at / 1000, dew = w.at > 0 ? HumidAir.solve(-60, 150) { HumidAir.saturation($0) - v * pressure / (0.621945 + v) } : range.lowerBound
            line(at(max(range.lowerBound, min(dew, range.upperBound)), w.at), at(range.upperBound, w.at), 0.13)
            c.draw(text(w.text), at: CGPoint(x: r.maxX + 6, y: at(0, w.at).y), anchor: .leading)
        }
        c.draw(text(tr("Température sèche, °C"), 10.5, 0.85), at: CGPoint(x: r.maxX, y: s.height - 7), anchor: .trailing)
        c.draw(text("g/kg", 10.5, 0.85), at: CGPoint(x: r.maxX + 6, y: r.minY - 17), anchor: .leading)
        enthalpies(&c, r, range, top, ink, at, grams)
        for k in 1...10 {
            var p = Path(), end = CGPoint.zero, t = range.lowerBound, open = false
            while t <= range.upperBound {
                let g = grams(t, Double(k) / 10)
                if g > top { break }
                if open {
                    p.addLine(to: at(t, g))
                } else {
                    p.move(to: at(t, g))
                    open = true
                }
                end = at(t, g)
                t += 0.25
            }
            c.stroke(p, with: .color(FigureInk.color(0, dark: dark).opacity(k == 10 ? 1 : 0.55)), lineWidth: k == 10 ? 2.5 : 1)
            if k % 2 == 0 {
                c.draw(text("\(k * 10) %", 9.5, 0.85), at: CGPoint(x: min(end.x - 4, r.maxX - 24), y: max(end.y + 7, r.minY + 7)), anchor: .trailing)
            }
        }
        if let a = first, let b = second { arrow(&c, at(a.t, a.w * 1000), at(b.t, b.w * 1000), dark) }
        if let a = first, let d = a.dew, d > range.lowerBound { line(at(a.t, a.w * 1000), at(d, a.w * 1000), 0.6, dash: [5, 4]) }
        for (i, a) in states.enumerated() {
            let p = at(a.t, a.w * 1000), dot = Path(ellipseIn: CGRect(x: p.x - 6, y: p.y - 6, width: 12, height: 12))
            c.fill(dot, with: .color(FigureInk.color(1 + i, dark: dark)))
            c.stroke(dot, with: .color(dark ? .black : .white), lineWidth: 2)
            let l = text("\(i + 1) : \(a.short)", 11.5, 1), w = l.measure(in: s), x = p.x + 12 + w.width > r.maxX ? p.x - 12 - w.width : p.x + 12
            let y = p.y + (i == 0 ? -13 : 13)
            c.fill(
                Path(roundedRect: CGRect(x: x - 5, y: y - w.height / 2 - 2, width: w.width + 10, height: w.height + 4), cornerRadius: 5),
                with: .color((dark ? Color.black : .white).opacity(0.72)))
            c.draw(l, at: CGPoint(x: x, y: y), anchor: .leading)
        }
    }
    private func enthalpies(
        _ c: inout GraphicsContext, _ r: CGRect, _ range: ClosedRange<Double>, _ top: Double, _ ink: Color, _ at: (Double, Double) -> CGPoint,
        _ grams: (Double, Double) -> Double
    ) {
        var inside = c
        inside.clip(to: Path(r))
        for h in stride(from: -10.0, through: 200, by: 10) {
            func w(_ t: Double) -> Double { (h - 1.006 * t) / (2501 + 1.86 * t) * 1000 }
            // Départ sur la saturation, arrivée à l'axe : entre les deux, la droite est presque rectiligne.
            let t0 = HumidAir.solve(-60, 100) { grams($0, 1) - w($0) }, t1 = min(h / 1.006, range.upperBound)
            guard t1 > t0, t0 < range.upperBound, t1 > range.lowerBound else { continue }
            var p = Path()
            p.move(to: at(t0, w(t0)))
            p.addLine(to: at(t1, w(t1)))
            inside.stroke(p, with: .color(ink.opacity(0.2)), lineWidth: 1)
            let q = at(t0, w(t0))
            if h.truncatingRemainder(dividingBy: 20) == 0, q.x > r.minX + 26, q.y > r.minY + 10 {
                c.draw(
                    c.resolve(Text(Fmt.n(h, 3)).font(.bulle(size: 9.5)).foregroundStyle(ink.opacity(0.65))), at: CGPoint(x: q.x - 5, y: q.y - 6),
                    anchor: .trailing)
            }
        }
    }
    private func arrow(_ c: inout GraphicsContext, _ a: CGPoint, _ b: CGPoint, _ dark: Bool) {
        let d = hypot(b.x - a.x, b.y - a.y)
        guard d > 18 else { return }
        let ux = (b.x - a.x) / d, uy = (b.y - a.y) / d, tip = CGPoint(x: b.x - ux * 9, y: b.y - uy * 9)
        var p = Path()
        p.move(to: a)
        p.addLine(to: tip)
        for s in [-1.0, 1] {
            p.move(to: tip)
            p.addLine(to: CGPoint(x: tip.x - ux * 9 + s * uy * 5, y: tip.y - uy * 9 - s * ux * 5))
        }
        c.stroke(p, with: .color((dark ? Color.white : .black).opacity(0.85)), style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
    }
}
