import Foundation

/// Calculs et conversions tapés dans la recherche : « 12*3,5 », « 5 kWh en MJ ».
enum Calc {
    struct Answer { let text: String; let copy: String; var variable: String? }
    /// « ans » ou « rep » : dernier résultat copié.
    static var last = 0.0
    static var pending = 0.0
    static var ratesLoaded: () -> Void = {}

    /// Valeurs CODATA. La casse compte : g (pesanteur) et G (gravitation).
    static let constants: [String: Double] = ["c": 299_792_458, "h": 6.62607015e-34, "hbar": 6.62607015e-34 / (2 * .pi), "ℏ": 6.62607015e-34 / (2 * .pi), "kB": 1.380649e-23, "Na": 6.02214076e23, "NA": 6.02214076e23,
        "R": 8.314462618, "g": 9.80665, "G": 6.6743e-11, "sigma": 5.670374419e-8, "σ": 5.670374419e-8, "eps0": 8.8541878188e-12, "ε0": 8.8541878188e-12, "mu0": 1.25663706127e-6, "μ0": 1.25663706127e-6,
        "qe": 1.602176634e-19, "me": 9.1093837139e-31, "mp": 1.67262192595e-27, "F": 96485.33212]

    static func answer(_ raw: String) -> Answer? {
        let s = raw.trimmingCharacters(in: .whitespaces)
        guard s.count < 300 else { return nil }          // un texte collé n'est pas un calcul
        if let c = convert(s) { return c }
        if let m = s.wholeMatch(of: once(/([A-Za-zα-ωΑ-Ω][A-Za-z0-9_]{0,11})\s*=\s*(.+)/)), constants[String(m.1)] == nil, !["x", "y", "z", "pi", "e", "ans", "rep"].contains(String(m.1)) {
            var q = Parser(String(m.2))
            if let v = q.parse(), v.isFinite { pending = v; return Answer(text: "\(m.1) = \(format(v, grouping: true))", copy: format(v, grouping: false), variable: String(m.1)) }
        }
        var p = Parser(s)
        guard let v = p.parse(), p.operations > 0, v.isFinite else { return nil }
        pending = v
        return Answer(text: format(v, grouping: true), copy: format(v, grouping: false))
    }

    /// Variables posées par l'utilisateur : « a = 5 ».
    static var vars: [String: Double] = (UserDefaults.standard.dictionary(forKey: "variables") as? [String: Double]) ?? [:] { didSet { UserDefaults.standard.set(vars, forKey: "variables") } }

    /// Créer ce formateur coûte bien plus que s'en servir. Il n'est gardé que pour le fil principal.
    private static let kept = fresh()
    private static func fresh() -> NumberFormatter { let f = NumberFormatter(); f.locale = Locale(identifier: "fr_FR"); f.usesSignificantDigits = true; return f }
    private static func formatter() -> NumberFormatter { Thread.isMainThread ? kept : fresh() }

    static func format(_ v: Double, grouping: Bool, digits: Int? = nil) -> String {
        let f = formatter(), mode = optI("calc.notation")
        f.maximumSignificantDigits = digits ?? optI("calc.digits")
        f.usesGroupingSeparator = grouping
        let a = abs(v)
        if mode > 0, a != 0, a.isFinite, a >= 1000 || a < 0.01 {
            let e = mode == 2 ? Int((log10(a) / 3).rounded(.down)) * 3 : Int(log10(a).rounded(.down))
            return "\(f.string(from: NSNumber(value: v / pow(10, Double(e)))) ?? "\(v)")E\(e)"
        }
        f.numberStyle = a != 0 && (a >= 1e15 || a < 1e-6) ? .scientific : .decimal
        return f.string(from: NSNumber(value: v == 0 ? 0 : v)) ?? "\(v)"
    }

    // MARK: Conversions

    private struct Unit { let dim: String; let factor: Double; var offset = 0.0 }

    private static let units: [String: Unit] = {
        var u: [String: Unit] = [:]
        func add(_ dim: String, _ list: [(String, Double)]) { for (names, f) in list { for n in names.split(separator: "|") { u[String(n)] = Unit(dim: dim, factor: f) } } }
        add("énergie", [("J", 1), ("kJ", 1e3), ("MJ", 1e6), ("GJ", 1e9), ("TJ", 1e12), ("Wh", 3600), ("kWh", 3.6e6), ("MWh", 3.6e9), ("GWh", 3.6e12), ("TWh", 3.6e15),
                        ("cal", 4.184), ("kcal", 4184), ("BTU", 1055.05585262), ("tep", 4.1868e10), ("thermie|th", 4.1868e6), ("ktep", 4.1868e13), ("Mtep", 4.1868e16), ("eV", 1.602176634e-19)])
        add("puissance", [("mW", 1e-3), ("W", 1), ("kW", 1e3), ("MW", 1e6), ("GW", 1e9), ("ch|cv", 735.49875), ("hp", 745.69987158227), ("BTU/h", 1055.05585262 / 3600)])
        add("pression", [("Pa", 1), ("hPa", 100), ("kPa", 1e3), ("MPa", 1e6), ("bar", 1e5), ("mbar", 100), ("atm", 101325), ("psi", 6894.757293168), ("mmHg", 133.322387415), ("mCE", 9806.65)])
        add("longueur", [("nm", 1e-9), ("µm|um", 1e-6), ("mm", 1e-3), ("cm", 1e-2), ("dm", 0.1), ("m", 1), ("km", 1e3), ("in|po|pouce|pouces", 0.0254), ("ft|pied|pieds", 0.3048), ("yd", 0.9144), ("mi|mile|miles", 1609.344), ("NM", 1852)])
        add("masse", [("mg", 1e-6), ("g", 1e-3), ("kg", 1), ("t", 1e3), ("lb|lbs", 0.45359237), ("oz", 0.028349523125)])
        add("durée", [("ms", 1e-3), ("s", 1), ("min", 60), ("h", 3600), ("j|jour|jours", 86400), ("semaine|semaines", 604800), ("an|ans", 31557600)])
        add("surface", [("mm2|mm²", 1e-6), ("cm2|cm²", 1e-4), ("m2|m²", 1), ("ha", 1e4), ("km2|km²", 1e6)])
        add("volume", [("mL|ml", 1e-6), ("cL|cl", 1e-5), ("dL|dl", 1e-4), ("L|l", 1e-3), ("hL|hl", 0.1), ("cm3|cm³", 1e-6), ("dm3|dm³", 1e-3), ("m3|m³", 1), ("gal", 0.003785411784)])
        add("vitesse", [("m/s", 1), ("km/h", 1 / 3.6), ("mph", 0.44704), ("kn|nœud|nœuds", 1852.0 / 3600)])
        add("débit", [("m3/s|m³/s", 1), ("m3/h|m³/h", 1.0 / 3600), ("L/s|l/s", 1e-3), ("L/min|l/min", 1e-3 / 60), ("L/h|l/h", 1e-3 / 3600)])
        add("débit massique", [("kg/s", 1), ("kg/h", 1.0 / 3600), ("t/h", 1000.0 / 3600), ("g/s", 1e-3)])
        add("énergie surfacique", [("kWh/m2|kWh/m²|kWh/m².an|kWh/m2.an", 3.6e6), ("MJ/m2|MJ/m²", 1e6), ("tep/m2|tep/m²", 4.1868e10), ("J/m2|J/m²", 1)])
        add("données", [("bit", 0.125), ("o|octet|octets", 1), ("ko", 1e3), ("Mo", 1e6), ("Go", 1e9), ("To", 1e12), ("Kio", 1024), ("Mio", 1048576), ("Gio", 1073741824), ("Mbit", 125000), ("Gbit", 1.25e8)])
        add("angle", [("rad", 1), ("deg|°", .pi / 180), ("tr", 2 * .pi)])
        for n in ["K"] { u[n] = Unit(dim: "température", factor: 1) }
        for n in ["°C", "C", "degC"] { u[n] = Unit(dim: "température", factor: 1, offset: 273.15) }
        for n in ["°F", "F", "degF"] { u[n] = Unit(dim: "température", factor: 5.0 / 9, offset: 459.67 * 5 / 9) }
        return u
    }()

    /// La casse compte (mW et MW) ; sinon on accepte une correspondance unique sans la casse.
    private static func unit(_ s: String) -> (String, Unit)? {
        if let u = units[s] { return (s, u) }
        let near = units.filter { $0.key.lowercased() == s.lowercased() }
        guard let first = near.first, near.values.allSatisfy({ $0.dim == first.value.dim && $0.factor == first.value.factor && $0.offset == first.value.offset }) else { return nil }
        return (near.keys.min()!, first.value)
    }

    private static func convert(_ s: String) -> Answer? {
        for word in [" en ", " to ", " vers ", " -> ", " → ", "="] {
            guard let r = s.range(of: word, options: .backwards) else { continue }
            let left = s[..<r.lowerBound].trimmingCharacters(in: .whitespaces), right = s[r.upperBound...].trimmingCharacters(in: .whitespaces)
            if let a = money(left, right) { return a }
            guard let to = unit(right) else { continue }
            // L'unité de départ est la fin la plus longue qui soit une unité connue, précédée d'une expression valide.
            for i in left.indices.dropFirst() {
                guard let from = unit(String(left[i...]).trimmingCharacters(in: .whitespaces)), from.1.dim == to.1.dim else { continue }
                var p = Parser(String(left[..<i]))
                guard let v = p.parse() else { continue }
                var out = ((v * from.1.factor + from.1.offset) - to.1.offset) / to.1.factor
                if from.1.offset != to.1.offset, abs(out) < 1e-9 { out = 0 }       // bruit de soustraction (32 °F = 0 °C)
                guard out.isFinite else { return nil }
                return Answer(text: "\(format(out, grouping: true)) \(to.0)", copy: format(out, grouping: false))
            }
        }
        return nil
    }

    /// « 100 $ en € », « 20 usd en gbp »
    private static func money(_ left: String, _ right: String) -> Answer? {
        guard let to = Currency.code(right) else { return nil }
        for i in left.indices.dropFirst() {
            guard let from = Currency.code(String(left[i...]).trimmingCharacters(in: .whitespaces)) else { continue }
            var p = Parser(String(left[..<i]))
            guard let v = p.parse() else { continue }
            guard let out = Currency.shared.convert(v, from, to, reload: ratesLoaded) else { return Answer(text: "Lecture des taux du jour…", copy: "") }
            pending = out
            let n = String(format: "%.2f", out).replacingOccurrences(of: ".", with: ",")
            return Answer(text: "\(n) \(to)", copy: n)
        }
        return nil
    }

    // MARK: Expressions

    /// Analyse descendante : + - × ÷ ^ %, parenthèses, fonctions usuelles (angles en radians).
    struct Parser {
        private static let functions: [String: (Double) -> Double] = ["sqrt": { $0.squareRoot() }, "racine": { $0.squareRoot() }, "sin": sin, "cos": cos, "tan": tan,
            "asin": asin, "acos": acos, "atan": atan, "ln": { Foundation.log($0) }, "log": log10, "log10": log10, "exp": exp, "abs": { abs($0) }]
        private static let short: Set<String> = ["R", "F", "G", "c", "h", "g"], numbered: Set<String> = ["log", "eps", "ε", "mu", "μ", "log1"]
        private static let spaces: Set<Character> = [" ", "\u{a0}", "\u{202f}"]
        private let c: [Character]
        private var i = 0
        private var depth = 0
        var operations = 0
        var extra: [String: Double] = [:]        // inconnues d'une équation ou d'une fonction
        var trace: [String] = []                 // chaque étape, pour le détail du calcul
        var tracing = false                      // écrire les étapes coûte cent fois le calcul

        private mutating func note(_ a: Double, _ op: String, _ b: Double, _ r: Double) {
            if tracing, trace.count < 40 { trace.append("\(Calc.format(a, grouping: true)) \(op) \(Calc.format(b, grouping: true)) = \(Calc.format(r, grouping: true))") }
        }

        init(_ s: String) {
            c = Array(s).filter { !Self.spaces.contains($0) }
        }

        mutating func parse() -> Double? {
            guard !c.isEmpty, c.count < 2000, let v = sum(), i == c.count else { return nil }
            return v
        }

        private var peek: Character? { i < c.count ? c[i] : nil }
        private mutating func take(_ set: String) -> Character? {
            guard let p = peek, set.contains(p) else { return nil }
            i += 1
            return p
        }

        private mutating func sum() -> Double? {
            guard var v = product() else { return nil }
            while let op = take("+-−") {
                guard let r = product() else { return nil }
                operations += 1
                let a = v
                v = op == "+" ? v + r : v - r
                note(a, op == "+" ? "+" : "−", r, v)
            }
            return v
        }

        private mutating func product() -> Double? {
            guard var v = signed() else { return nil }
            while true {
                if let op = take("*×·/÷:") {
                    guard let r = signed() else { return nil }
                    operations += 1
                    let a = v, times = "*×·".contains(op)
                    v = times ? v * r : v / r
                    note(a, times ? "×" : "÷", r, v)
                } else if let p = peek, p == "(" || p.isLetter || p == "√" {      // 2(3+4), 2pi
                    let start = i
                    guard let r = power() else { return nil }
                    if i - start > 1 || c[start] == "π" { operations += 1 }         // « 5 g » reste une recherche, « 5*g » un calcul
                    v *= r
                } else { return v }
            }
        }

        private mutating func signed() -> Double? {
            depth += 1
            defer { depth -= 1 }
            guard depth < 200 else { return nil }
            if take("-−") != nil { return signed().map { -$0 } }
            if take("+") != nil { return signed() }
            return power()
        }

        private mutating func power() -> Double? {
            guard var v = atom() else { return nil }
            while true {
                if take("%") != nil { v /= 100; operations += 1 }
                else if take("²") != nil { v *= v; operations += 1 }
                else if take("³") != nil { v = v * v * v; operations += 1 }
                else { break }
            }
            guard take("^") != nil else { return v }
            guard let e = signed() else { return nil }
            operations += 1
            note(v, "^", e, pow(v, e))
            return pow(v, e)
        }

        private mutating func atom() -> Double? {
            if take("(") != nil {
                guard let v = sum(), take(")") != nil else { return nil }
                return v
            }
            if take("√") != nil { operations += 1; return power().map { $0.squareRoot() } }
            if let p = peek, p.isLetter { return word() }
            return number()
        }

        private mutating func number() -> Double? {
            var s = "", dot = false
            while let p = peek {
                if p.isASCII, p.isNumber { s.append(p) }
                else if p == "," || p == ".", !dot { dot = true; s.append(".") }
                else { break }
                i += 1
            }
            guard s.contains(where: \.isNumber) else { return nil }
            // 1e3, 2E-6
            if let p = peek, p == "e" || p == "E" {
                var j = i + 1, e = "e"
                if j < c.count, "+-".contains(c[j]) { e.append(c[j]); j += 1 }
                let start = j
                while j < c.count, c[j].isASCII, c[j].isNumber { e.append(c[j]); j += 1 }
                if j > start { s += e; i = j }
            }
            return Double(s)
        }

        private mutating func word() -> Double? {
            var w = ""
            while let p = peek, p.isLetter || (p.isNumber && Self.numbered.contains(w)) { w.append(p); i += 1 }
            if let v = extra[w] { return v }
            if peek != "(", let v = Calc.vars[w] { operations += 1; return v }
            // « 2xy » : inconnues collées.
            if !extra.isEmpty, w.count > 1, w.allSatisfy({ extra[String($0)] != nil }) { return w.reduce(1) { $0 * extra[String($1)]! } }
            // Une constante d'une lettre ne suffit pas à faire un calcul : « g » cherche d'abord une app.
            if peek != "(" || Self.short.contains(w), let k = Calc.constants[w] { if w.count > 1 { operations += 1 }; return k }
            if ["ans", "rep"].contains(w.lowercased()) { operations += 1; return Calc.last }
            switch w.lowercased() {
            case "pi", "π": operations += 1; return .pi
            case "e": return M_E
            default: break
            }
            guard let f = Self.functions[w.lowercased()], take("(") != nil, let v = sum(), take(")") != nil else { return nil }
            operations += 1
            return f(v)
        }
    }
}
