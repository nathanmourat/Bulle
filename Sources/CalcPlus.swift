import AppKit
import Charts
import SwiftUI
import WebKit

// MARK: - Historique

struct CalcLine: Codable, Equatable, Identifiable { var id = UUID(); var text = "", result = ""; var steps: [String] = [] }
final class CalcHistory: Stored<CalcLine> {
    static let shared = CalcHistory("calculs", like: CalcLine())
    func note(_ text: String, _ result: String) {
        guard list.first?.text != text else { return }
        var p = Calc.Parser(text.replacing(/^\s*\w+\s*=\s*/, with: "")); p.tracing = true; _ = p.parse()
        list.insert(CalcLine(text: text, result: result, steps: p.trace), at: 0)
        if list.count > 200 { list.removeLast(list.count - 200) }
    }
    static func show() { ToolWindow.show("Historique des calculs", CGSize(width: 520, height: 520)) { CalcHistoryView() } }
}
private struct CalcHistoryView: View {
    @ObservedObject private var h = CalcHistory.shared
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if h.list.isEmpty { Text("Les calculs copiés depuis la recherche apparaissent ici.").foregroundStyle(.secondary) }
            ScrollView { LazyVStack(alignment: .leading, spacing: 6) { ForEach(h.list) { l in
                HStack { VStack(alignment: .leading) { Text(l.text).font(.bulle(size: 12)).foregroundStyle(.secondary); Text(l.result).font(.bulle(size: 15, weight: .semibold)) }; Spacer()
                            Menu {
                                Button("Copier le résultat") { Clipboard.shared.copy(l.result) }
                                Button("Copier les étapes") { Clipboard.shared.copy(([l.text] + l.steps + ["Résultat : " + l.result]).joined(separator: "\n")) }
                                if let t = Latex.of(l.text) { Button("Copier en LaTeX") { Clipboard.shared.copy(t) } }
                            } label: {
                                Image(systemName: "ellipsis.circle")
                            }.menuStyle(.borderlessButton).fixedSize()
                }.padding(8).background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 9)).help(l.steps.joined(separator: "\n"))
            } } }
            Button("Tout effacer") { h.list = [] }.disabled(h.list.isEmpty)
        }
    }
}

// MARK: - LaTeX

/// Traduit un calcul tapé (« 3*x^2/(1+x) ») en LaTeX.
struct Latex {
    private struct Bit { var tex: String; var inner: String? = nil; var bare: String { inner ?? tex } }
    private let c: [Character]; private var i = 0
    private init(_ s: String) { c = Array(s).filter { !$0.isWhitespace } }
    static func of(_ s: String) -> String? { var p = Latex(s); guard !p.c.isEmpty, let r = p.sum(), p.i == p.c.count else { return nil }; return r }
    private var peek: Character? { i < c.count ? c[i] : nil }
    private mutating func take(_ s: String) -> Character? { guard let p = peek, s.contains(p) else { return nil }; i += 1; return p }
    private mutating func sum() -> String? {
        var out = take("-−") != nil ? "-" : ""
        guard let a = product() else { return nil }
        out += a
        while let o = take("+-−=") { guard let b = product() else { return nil }; out += " \(o == "−" ? "-" : o) " + b }
        return out
    }
    private mutating func product() -> String? {
        guard var v = power() else { return nil }
        while let p = peek {
            if take("*×·") != nil { guard let r = power() else { return nil }; v = Bit(tex: v.tex + " \\times " + r.tex) }
            else if take("/÷:") != nil { guard let r = power() else { return nil }; v = Bit(tex: "\\frac{\(v.bare)}{\(r.bare)}") }
            else if p == "(" || p.isLetter || p == "√" { guard let r = power() else { return nil }; v = Bit(tex: v.tex + " " + r.tex) }
            else { break }
        }
        return v.tex
    }
    private mutating func power() -> Bit? {
        guard let a = atom() else { return nil }
        if take("^") != nil { let sign = take("-−") != nil ? "-" : ""; guard let e = power() else { return nil }; return Bit(tex: a.tex + "^{" + sign + e.bare + "}") }
        if take("²") != nil { return Bit(tex: a.tex + "^{2}") }
        if take("³") != nil { return Bit(tex: a.tex + "^{3}") }
        return a
    }
    private static let greek = ["alpha", "beta", "gamma", "delta", "epsilon", "eta", "theta", "lambda", "mu", "nu", "pi", "rho", "sigma", "tau", "phi", "psi", "omega"]
    private mutating func atom() -> Bit? {
        guard let p = peek else { return nil }
        if p == "(" { i += 1; guard let s = sum(), take(")") != nil else { return nil }; return Bit(tex: "\\left(\(s)\\right)", inner: s) }
        if p == "√" { i += 1; guard let a = atom() else { return nil }; return Bit(tex: "\\sqrt{\(a.bare)}") }
        if p.isNumber {
            var n = ""
            while let d = peek, d.isASCII && d.isNumber || ",.".contains(d) { n += ",.".contains(d) ? "{,}" : String(d); i += 1 }
            if let e = peek, "eE".contains(e), i + 1 < c.count, c[i + 1].isNumber || "+-".contains(c[i + 1]) && i + 2 < c.count && c[i + 2].isNumber {
                i += 1; var x = take("+-").map { $0 == "-" ? "-" : "" } ?? ""; while let d = peek, d.isNumber { x.append(d); i += 1 }; n += " \\times 10^{\(x)}"
            }
            return n.isEmpty ? nil : Bit(tex: n)
        }
        guard p.isLetter else { return nil }
        var w = ""
        while let d = peek, d.isLetter || d.isNumber || d == "_" { w.append(d); i += 1 }
        if peek == "(" , w.count > 1 {
            guard let a = atom() else { return nil }
            switch w {
            case "sqrt", "racine": return Bit(tex: "\\sqrt{\(a.bare)}")
            case "abs": return Bit(tex: "\\left|\(a.bare)\\right|")
            case "exp": return Bit(tex: "e^{\(a.bare)}")
            case "sin", "cos", "tan", "ln", "log": return Bit(tex: "\\\(w)\(a.tex)")
            default: return Bit(tex: "\\operatorname{\(w)}\(a.tex)")
            }
        }
        if w == "π" { return Bit(tex: "\\pi") }
        if Self.greek.contains(w.lowercased()) { return Bit(tex: "\\" + w) }
        if let k = w.firstIndex(where: { $0.isNumber || $0 == "_" }) { return Bit(tex: w[..<k] + "_{" + w[k...].replacingOccurrences(of: "_", with: "") + "}") }
        return Bit(tex: w.count > 1 ? "\\mathrm{\(w)}" : w)
    }
}

/// Affiche une formule LaTeX courante, sans réseau : WebKit sait dessiner le MathML.
struct MathML {
    private static let signs: [String: String] = [
        "times": "×", "cdot": "·", "div": "÷", "pm": "±", "mp": "∓", "leq": "≤", "le": "≤", "geq": "≥", "ge": "≥", "neq": "≠", "ne": "≠", "approx": "≈", "sim": "∼", "equiv": "≡", "propto": "∝",
        "infty": "∞", "to": "→", "rightarrow": "→", "Rightarrow": "⇒", "Leftrightarrow": "⇔", "partial": "∂", "nabla": "∇", "in": "∈", "notin": "∉", "forall": "∀", "exists": "∃", "cup": "∪",
        "cap": "∩", "subset": "⊂", "emptyset": "∅", "ldots": "…", "cdots": "⋯", "perp": "⊥", "parallel": "∥", "circ": "∘", "langle": "⟨", "rangle": "⟩", "{": "{", "}": "}", "%": "%", "|": "‖"
    ]
    private static let big: [String: String] = ["int": "∫", "iint": "∬", "oint": "∮", "sum": "∑", "prod": "∏", "lim": "lim"]
    private static let greek: [String: String] = [
        "alpha": "α", "beta": "β", "gamma": "γ", "delta": "δ", "epsilon": "ε", "varepsilon": "ε", "zeta": "ζ", "eta": "η", "theta": "θ", "iota": "ι", "kappa": "κ", "lambda": "λ", "mu": "μ", "nu": "ν",
        "xi": "ξ", "pi": "π", "rho": "ρ", "sigma": "σ", "tau": "τ", "phi": "φ", "varphi": "φ", "chi": "χ", "psi": "ψ", "omega": "ω", "Gamma": "Γ", "Delta": "Δ", "Theta": "Θ", "Lambda": "Λ", "Pi": "Π",
        "Sigma": "Σ", "Phi": "Φ", "Psi": "Ψ", "Omega": "Ω", "hbar": "ℏ", "ell": "ℓ"
    ]
    private var t: [String], i = 0
    private init(_ s: String) {
        t = []; let c = Array(s); var k = 0
        while k < c.count {
            if c[k] == "\\", k + 1 < c.count { var w = String(c[k + 1]); k += 2; if w.first!.isLetter { while k < c.count, c[k].isLetter { w.append(c[k]); k += 1 } }; t.append("\\" + w) }
            else if c[k].isNumber { var w = ""; while k < c.count, c[k].isNumber || ".,".contains(c[k]) && k + 1 < c.count && c[k + 1].isNumber { w.append(c[k]); k += 1 }; t.append(w) }
            else { t.append(String(c[k])); k += 1 }
        }
    }
    static func looksLike(_ s: String) -> Bool { s.count < 2000 && s.contains(/\\(frac|sqrt|int|sum|left|cdot|times|alpha|beta|Delta|partial|lambda|omega|pi|infty|mathrm|vec|prod|lim)/) }
    static func of(_ s: String) -> String {
        var x = s.trimmingCharacters(in: .whitespacesAndNewlines)
        for d in ["$$", "\\[", "\\]", "$", "\\(", "\\)"] { x = x.replacingOccurrences(of: d, with: "") }
        var p = MathML(x); return "<math display=\"block\">" + p.row(until: []) + "</math>"
    }
    private static func esc(_ s: String) -> String { s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;") }
    private mutating func row(until stop: Set<String>) -> String {
        var out = ""
        while i < t.count, !stop.contains(t[i]) {
            guard let a = atom() else { continue }
            var base = a.0, sub: String?, sup: String?
            while i < t.count, t[i] == "_" || t[i] == "^" { let s = t[i]; i += 1; while i < t.count, t[i] == " " { i += 1 }; let x = i < t.count ? atom()?.0 ?? "" : ""; if s == "_" { sub = x } else { sup = x } }
            let n = a.1 ? ["munderover", "munder", "mover"] : ["msubsup", "msub", "msup"]
            if let sub, let sup { base = "<\(n[0])>\(base)\(sub)\(sup)</\(n[0])>" } else if let sub { base = "<\(n[1])>\(base)\(sub)</\(n[1])>" } else if let sup { base = "<\(n[2])>\(base)\(sup)</\(n[2])>" }
            out += base
        }
        return "<mrow>" + out + "</mrow>"
    }
    /// Le booléen : bornes placées au-dessus et en dessous.
    private mutating func atom() -> (String, Bool)? {
        let k = t[i]; i += 1
        if k == " " || k == "}" || k == "&" { return nil }
        if k == "{" { let r = row(until: ["}"]); i += 1; return (r, false) }
        if k.first!.isNumber { return ("<mn>\(k)</mn>", false) }
        guard k.hasPrefix("\\"), k.count > 1 else { return (k.first!.isLetter ? "<mi>\(k)</mi>" : "<mo>\(Self.esc(k))</mo>", false) }
        let w = String(k.dropFirst())
        switch w {
        case "frac", "dfrac", "tfrac": let a = arg(), b = arg(); return ("<mfrac>\(a)\(b)</mfrac>", false)
        case "sqrt": if i < t.count, t[i] == "[" { i += 1; let n = row(until: ["]"]); i += 1; let a = arg(); return ("<mroot>\(a)\(n)</mroot>", false) }; return ("<msqrt>\(arg())</msqrt>", false)
        case "left", "right": if i < t.count { let d = t[i]; i += 1; let x = d.hasPrefix("\\") ? String(d.dropFirst()) : d; return (x == "." ? "" : "<mo stretchy=\"true\">\(Self.esc(Self.signs[x] ?? x))</mo>", false) }; return nil
        case "text", "mathrm", "operatorname", "mathbf", "mathit": return ("<mtext>\(words())</mtext>", false)
        case "vec": return ("<mover>\(arg())<mo>→</mo></mover>", false)
        case "bar", "overline": return ("<mover>\(arg())<mo>¯</mo></mover>", false)
        case "hat": return ("<mover>\(arg())<mo>^</mo></mover>", false)
        case "dot": return ("<mover>\(arg())<mo>˙</mo></mover>", false)
        case ",", ";", ":", "!", "quad", "qquad", " ": return ("<mspace width=\"0.3em\"/>", false)
        default:
            if let s = Self.big[w] { return ("<mo>\(s)</mo>", !["int", "iint", "oint"].contains(w)) }
            if let g = Self.greek[w] { return ("<mi>\(g)</mi>", false) }
            if let s = Self.signs[w] { return ("<mo>\(s)</mo>", false) }
            return ("<mi>\(w)</mi>", false)
        }
    }
    private mutating func arg() -> String { while i < t.count, t[i] == " " { i += 1 }; return i < t.count ? atom()?.0 ?? "<mrow></mrow>" : "<mrow></mrow>" }
    private mutating func words() -> String { guard i < t.count, t[i] == "{" else { return "" }; i += 1; var s = ""; while i < t.count, t[i] != "}" { s += t[i]; i += 1 }; i += 1; return Self.esc(s) }
    static func show(_ s: String) {
        ToolWindow.show("Formule", CGSize(width: 560, height: 260)) {
            VStack {
                MathView(html: of(s))
                HStack {
                    Button("Copier le LaTeX") { Clipboard.shared.copy(s) }; Text("Les commandes rares peuvent manquer.").font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }
}
struct MathView: NSViewRepresentable {
    let html: String
    func makeNSView(context: Context) -> WKWebView {
        let c = WKWebViewConfiguration(); c.defaultWebpagePreferences.allowsContentJavaScript = false; let v = WKWebView(frame: .zero, configuration: c); v.underPageBackgroundColor = .clear
        v.setValue(false, forKey: "drawsBackground"); return v
    }
    func updateNSView(_ v: WKWebView, context: Context) {
        v.loadHTMLString(
            "<meta charset=utf-8><style>html{color-scheme:light dark}body{display:grid;place-items:center;height:92vh;margin:0;font-size:26px;color:\(!Look.light ? "white" : "black")}</style>" + html,
            baseURL: nil)
    }
}

// MARK: - Courbe

enum Plot {
    struct P: Identifiable { let id: Int; let x, y: Double; let run: Int }
    /// « tracer sin(x)/x de -10 à 10 »
    static func parse(_ s: String) -> (String, Double, Double)? {
        guard let m = s.wholeMatch(of: once(/(?i)(?:tracer?|courbe|plot)\s+(.+?)(?:\s+(?:de|entre)\s+(\S+)\s+(?:à|a|et)\s+(\S+))?/)) else { return nil }
        let a = m.2.flatMap { Double(fr: String($0)) } ?? -10, b = m.3.flatMap { Double(fr: String($0)) } ?? 10
        let f = String(m.1).replacing(/^\s*(y|f\(x\))\s*=\s*/, with: "")
        return a < b && Science.function(f) != nil ? (f, a, b) : nil
    }
    static func points(_ f: (Double) -> Double, _ a: Double, _ b: Double, _ n: Int = 500) -> [P] {
        let y = (0...n).map { f(a + (b - a) * Double($0) / Double(n)) }, ok = y.filter(\.isFinite).sorted()
        guard ok.count > 3 else { return [] }
        // Près d'une asymptote, on coupe la courbe au lieu d'écraser tout le reste.
        let low = ok[ok.count / 50], high = ok[ok.count - 1 - ok.count / 50], pad = max(high - low, 1e-9) * 2
        var run = 0, out: [P] = []
        for (i, v) in y.enumerated() {
            if !v.isFinite || v > high + pad || v < low - pad { run += 1; continue }; if let l = out.last, l.run == run, abs(v - l.y) > (high - low + 1e-9) * 1.5 { run += 1 }
            out.append(P(id: i, x: a + (b - a) * Double(i) / Double(n), y: v, run: run))
        }
        return out
    }
    static func show(_ f: String, _ a: Double, _ b: Double) {
        guard let g = Science.function(f) else { return }
        let l = points(g, a, b)
        ToolWindow.show("Courbe de \(f)", CGSize(width: 620, height: 440)) { VStack(alignment: .leading) {
            if l.isEmpty { Text("Cette fonction n'a pas de valeur sur l'intervalle.") }
            Chart(l) { LineMark(x: .value("x", $0.x), y: .value("y", $0.y), series: .value("s", $0.run)) }.chartXScale(domain: a...b)
            Text("De \(Fmt.n(a)) à \(Fmt.n(b)). Minimum tracé \(Fmt.n(l.map(\.y).min() ?? 0)), maximum \(Fmt.n(l.map(\.y).max() ?? 0)).").font(.caption).foregroundStyle(.secondary)
        } }
    }
}

// MARK: - Production solaire (PVGIS, Commission européenne ; NASA POWER en secours)

enum Solar {
    /// « solaire 3 kWc Marseille »
    static func parse(_ s: String) -> (Double, String)? {
        guard let m = s.wholeMatch(of: once(/(?i)(?:solaire|pv|productible)\s+(?:(\d+(?:[.,]\d+)?)\s*kwc?\s*(?:à|a)?\s*)?(.*)/)) else { return nil }
        let city = String(m.2).trimmingCharacters(in: .whitespaces)
        return city.count > 1 || m.1 != nil ? (m.1.flatMap { Double(fr: String($0)) } ?? 1, city) : nil
    }
    struct Yield: Equatable { var year = 0.0, months: [Double] = [], note = "", source = "" }
    static func pvgis(_ r: [String: Any], _ kwc: Double) -> Yield? {
        guard let o = r["outputs"] as? [String: Any], let t = (o["totals"] as? [String: Any])?["fixed"] as? [String: Any], let y = t["E_y"] as? Double else { return nil }
        let months = ((o["monthly"] as? [String: Any])?["fixed"] as? [[String: Any]] ?? []).compactMap { $0["E_m"] as? Double }
        let m = ((r["inputs"] as? [String: Any])?["mounting_system"] as? [String: Any])?["fixed"] as? [String: Any]
        func v(_ k: String) -> String { ((m?[k] as? [String: Any])?["value"] as? Double).map { Fmt.n($0) } ?? "?" }
        return Yield(year: y, months: months, note: "Inclinaison \(v("slope"))°, orientation \(v("azimuth"))° (0 = sud, 90 = ouest, 180 = nord), 14 % de pertes.", source: "Source : PVGIS 5.3, Commission européenne.")
    }
    /// Énergie = puissance × soleil reçu sur le plan des panneaux × rendement global. La NASA donne le soleil, pas les pertes : 0,78 en tient compte (chaleur, onduleur, câbles).
    static let ratio = 0.78
    static func nasa(_ r: [String: Any], _ kwc: Double, lat: Double) -> Yield? {
        guard let p = (r["properties"] as? [String: Any])?["parameter"] as? [String: [String: Double]], let best = p["SI_TILTED_AVG_OPTIMAL"]?["ANN"], best > 0,
            let angle = p["SI_TILTED_AVG_OPTIMAL_ANG"]?["ANN"], let l = p["SI_TILTED_AVG_LATITUDE"]
        else { return nil }
        // Les mois viennent d'une inclinaison fixe, remise à l'échelle du total annuel de la meilleure inclinaison.
        let raw = zip(["JAN", "FEB", "MAR", "APR", "MAY", "JUN", "JUL", "AUG", "SEP", "OCT", "NOV", "DEC"], [31.0, 28.25, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31]).map { (l[$0] ?? -1) * $1 }
        guard raw.allSatisfy({ $0 >= 0 }), raw.reduce(0, +) > 0 else { return nil }
        let year = kwc * best * 365.25 * ratio, k = year / raw.reduce(0, +)
        return Yield(
            year: year, months: raw.map { $0 * k },
            note: "Inclinaison \(Fmt.n(angle, 2))°, face au \(lat < 0 ? "nord" : "sud"), rendement global de 78 %. Ordre de grandeur : le relief et les ombres ne comptent pas.",
            source: "Source : NASA POWER, moyenne sur 25 ans. PVGIS ne répondait pas.")
    }
    static func show(_ kwc: Double, _ city: String) {
        Toast.show("sun.max", "Calcul de la production solaire…", seconds: 40)
        Task { @MainActor in
            guard let p = await Forecast.place(city) else { Toast.show("sun.max", "Ville introuvable"); return }
            var got: Yield?
            if let u = Web.url(
                "https://re.jrc.ec.europa.eu/api/v5_3/PVcalc", ["lat": "\(p.lat)", "lon": "\(p.lon)", "peakpower": "\(kwc)", "loss": "14", "optimalangles": "1", "outputformat": "json"]),
                let r = await Web.json(u, "production solaire") as? [String: Any]
            {
                got = pvgis(r, kwc)
            }
            if got == nil,
                let u = Web.url(
                    "https://power.larc.nasa.gov/api/temporal/climatology/point",
                    ["parameters": "SI_TILTED_AVG_OPTIMAL,SI_TILTED_AVG_OPTIMAL_ANG,SI_TILTED_AVG_LATITUDE", "community": "RE", "latitude": "\(p.lat)", "longitude": "\(p.lon)", "format": "JSON"]),
                let r = await Web.json(u, "ensoleillement") as? [String: Any]
            {
                got = nasa(r, kwc, lat: p.lat)
            }
            guard let y = got else { Toast.show("sun.max", "Aucune source n'a répondu pour \(p.name)"); return }
            Toast.dismiss()
            let names = ["jan", "fév", "mar", "avr", "mai", "juin", "juil", "août", "sep", "oct", "nov", "déc"]
            ToolWindow.show("Production solaire à \(p.name)", CGSize(width: 560, height: 450)) { VStack(alignment: .leading, spacing: 8) {
                Text("\(Fmt.n(y.year, 4)) kWh par an").font(.title2.bold())
                Text("\(Fmt.n(kwc)) kWc, soit \(Fmt.n(y.year / kwc, 4)) kWh/kWc. \(y.note)").font(.caption)
                Chart(Array(y.months.enumerated()), id: \.offset) { BarMark(x: .value("Mois", names[safe: $0.offset] ?? ""), y: .value("kWh", $0.element)).foregroundStyle(.orange) }
                Text(y.source).font(.caption).foregroundStyle(.secondary)
                Button("Simuler l'autoconsommation et la rentabilité") { SolarBoard.show(kwc: kwc, city: p.name) }
            } }
        }
    }
}

extension Science {
    static func tools(_ s: String) -> [Found] {
        var out: [Found] = []
        if let p = Plot.parse(s) { out.append(Found(name: "Tracer \(p.0)", copy: "", detail: "De \(Fmt.n(p.1)) à \(Fmt.n(p.2))", symbol: "chart.xyaxis.line") { Plot.show(p.0, p.1, p.2) }) }
        if let p = Solar.parse(s) { out.append(Found(name: "Production solaire de \(Fmt.n(p.0)) kWc", copy: "", detail: p.1.isEmpty ? "Dans ta ville, sur un an" : "À \(p.1), sur un an", symbol: "sun.max") { Solar.show(p.0, p.1) })
            out.append(Found(name: tr("Simuler l'autoconsommation et la rentabilité"), copy: "", detail: tr("Heure par heure, avec ta consommation, une batterie et tes prix"), symbol: "sun.max") { SolarBoard.show(kwc: p.0, city: p.1) }) }
        if let m = s.wholeMatch(of: once(/(?i)latex\s+(.+)/)) {
            let x = String(m.1)
            if MathML.looksLike(x) {
                out.append(Found(name: "Afficher la formule", copy: "", detail: x, symbol: "function") { MathML.show(x) })
            } else if let t = Latex.of(x) {
                out.append(Found(name: t, copy: t, detail: "LaTeX · Entrée pour copier", symbol: "function"))
            }
        }
        if let m = s.wholeMatch(of: once(/(?i)(?:étapes|etapes|détail|detail)\s+(.+)/)) {
            var p = Calc.Parser(String(m.1)); p.tracing = true
            if let v = p.parse(), !p.trace.isEmpty {
                let t = p.trace
                out.append(
                    Found(
                        name: t.joined(separator: "  →  "), copy: (["\(m.1)"] + t + ["Résultat : " + Calc.format(v, grouping: true)]).joined(separator: "\n"),
                        detail: "Étapes du calcul · Entrée pour copier", symbol: "list.number"))
            }
        }
        return out
    }
}
var calcCommands: [Command] { [cmd("Historique des calculs", "clock.arrow.circlepath", "resultats calculatrice") { CalcHistory.show() }] }
