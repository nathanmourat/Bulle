import AppKit
import SwiftUI

// Thèmes et widgets fabriqués à la main, enregistrés dans des fichiers, ou pris dans la bibliothèque du dépôt.
// Rien de ce qui vient d'ailleurs ne peut lancer un script ni lire un fichier du Mac.

var shareCommands: [Command] {[
    cmd("Éditeur de thème", "paintpalette", "couleur apparence dock creer apercu") { ThemeEditor.show() },
    cmd("Bibliothèque de thèmes", "swatchpalette", "installer github apparence partager") { ThemeLibrary.show() },
    cmd("Créer un widget…", "plus.square.dashed", "fabriquer composer sans coder texte donnee") { MakerView.show(nil) },
    cmd("Widgets partagés", "square.and.arrow.down.on.square", "installer github bibliotheque") { WidgetLibrary.show() },
    cmd("Ouvrir un widget partagé…", "square.and.arrow.down", "fichier bullewidget installer") { Made.openFile() },
]}

/// La bibliothèque publiée avec Bulle ; la copie en ligne la remplace quand elle répond.
enum Shelf {
    static let base = "https://raw.githubusercontent.com/nathanmourat/Bulle/main/Partage/"
    static func local(_ name: String) -> Data? { Bundle.main.url(forResource: name, withExtension: "json", subdirectory: "Partage").flatMap { try? Data(contentsOf: $0) } }
    static func online(_ name: String) async -> Data? { guard let u = URL(string: base + name + ".json") else { return nil }; return await Web.data(u, "bibliothèque partagée") }
}

// MARK: - Thèmes

/// Un thème écrit en clair. Une valeur inconnue ou hors limites est ramenée à ce que Bulle accepte.
struct ThemeDraft: Codable, Equatable, Identifiable {
    enum Value: Codable, Equatable {
        case on(Bool), number(Double), text(String)
        init(from d: Decoder) throws {
            let c = try d.singleValueContainer()
            if let b = try? c.decode(Bool.self) { self = .on(b) } else if let n = try? c.decode(Double.self) { self = .number(n) } else { self = .text(String(try c.decode(String.self).prefix(200))) }
        }
        func encode(to e: Encoder) throws { var c = e.singleValueContainer(); switch self { case .on(let b): try c.encode(b); case .number(let n): try c.encode(n); case .text(let s): try c.encode(s) } }
    }
    var id: String { nom }
    var nom = "Mon thème", auteur = ""
    var taille = 50.0, loupe = 0.62, verre = 0.2, ecart = 8.0, arrondi = 28.0, ombre = 0.0, vitesse = 1.0
    var mode = 0, couleur = "5973F2", teinter = false, couleurIcones = "5973F2"
    var options: [String: Value] = [:]

    static let allowed = lookOptions.list.filter { $0.id != "look.background" }
    private static func plist(_ d: Data) -> [String: Any] { (try? PropertyListSerialization.propertyList(from: d, format: nil)) as? [String: Any] ?? [:] }

    init() {}
    init(_ t: SavedTheme) {
        let v = Self.plist(t.data), z = ThemeDraft()
        func n(_ k: String, _ s: Double) -> Double { v[k] as? Double ?? s }
        func c(_ k: String) -> String { (v[k] as? Data).flatMap { try? JSONDecoder().decode(RGB.self, from: $0) }.map(Opts.hex) ?? z.couleur }
        nom = t.name; taille = n("iconSize", z.taille); loupe = n("magnify", z.loupe); verre = n("tint", z.verre); ecart = n("gap", z.ecart); arrondi = n("radius", z.arrondi); ombre = n("shadow", z.ombre); vitesse = n("speed", z.vitesse)
        mode = (v["theme"] as? Int) ?? (v["theme"] as? Data).flatMap { Int(String(decoding: $0, as: UTF8.self)) } ?? 0
        couleur = c("themeColor"); couleurIcones = c("iconColor"); teinter = v["tintIcons"] as? Bool ?? false
        for o in Self.allowed { switch v["o." + o.id] {
            case let s as String: options[o.id] = .text(s)
            case let x as NSNumber: options[o.id] = CFGetTypeID(x) == CFBooleanGetTypeID() ? .on(x.boolValue) : .number(x.doubleValue)
            default: break
        } }
    }
    static var current: ThemeDraft { var t = ThemeDraft(SavedTheme(name: "Mon thème", data: Themes.snapshot())); t.nom = "Mon thème"; return t }

    /// Seulement des réglages d'apparence connus, du bon type et dans leurs limites.
    var clean: ThemeDraft {
        var t = self
        func k(_ v: Double, _ r: ClosedRange<Double>) -> Double { v.isFinite ? min(max(v, r.lowerBound), r.upperBound) : r.lowerBound }
        t.nom = String(nom.filter { !$0.isNewline }.prefix(40)).nilIfEmpty ?? "Thème"; t.auteur = String(auteur.filter { !$0.isNewline }.prefix(40))
        t.taille = k(taille, 30...72); t.loupe = k(loupe, 0...1); t.verre = k(verre, 0...1); t.ecart = k(ecart, 0...24); t.arrondi = k(arrondi, 0...40); t.ombre = k(ombre, 0...1); t.vitesse = k(vitesse, 0.2...3)
        t.mode = Theme(rawValue: mode) == nil ? 0 : mode
        if Opts.rgb(couleur) == nil { t.couleur = "5973F2" }; if Opts.rgb(couleurIcones) == nil { t.couleurIcones = "5973F2" }
        t.options = [:]
        for o in Self.allowed {
            guard let v = options[o.id] else { continue }
            switch (o.kind, v) {
            case (.toggle, .on): t.options[o.id] = v
            case (.number(let r, _, _), .number(let n)): t.options[o.id] = .number(k(n, r))
            case (.choice(let l), .number(let n)): if n >= 0, Int(n) < l.count { t.options[o.id] = .number(Double(Int(n))) }
            case (.color, .text(let s)): if Opts.rgb(s) != nil { t.options[o.id] = v }
            case (.text, .text): t.options[o.id] = v
            default: break
            }
        }
        return t
    }
    var saved: SavedTheme {
        let t = clean
        func rgb(_ s: String) -> Data { (try? JSONEncoder().encode(Opts.rgb(s) ?? RGB())) ?? Data() }
        var v: [String: Any] = [
            "iconSize": t.taille, "magnify": t.loupe, "tint": t.verre, "gap": t.ecart, "radius": t.arrondi, "shadow": t.ombre, "speed": t.vitesse, "theme": Data("\(t.mode)".utf8),
            "themeColor": rgb(t.couleur), "iconColor": rgb(t.couleurIcones), "tintIcons": t.teinter
        ]
        for o in Self.allowed { switch t.options[o.id] {
            case .on(let b)?: v["o." + o.id] = b
            case .number(let n)?: if case .choice = o.kind { v["o." + o.id] = Int(n) } else { v["o." + o.id] = n }
            case .text(let s)?: v["o." + o.id] = s
            case nil: break
        } }
        return SavedTheme(name: t.nom, data: (try? PropertyListSerialization.data(fromPropertyList: v, format: .binary, options: 0)) ?? Data())
    }
    func number(_ id: String) -> Double { if case .number(let n)? = options[id] { n } else { Opts.byID[id].flatMap { $0.standard as? Double ?? ($0.standard as? Int).map(Double.init) } ?? 0 } }
    func on(_ id: String) -> Bool { if case .on(let b)? = options[id] { b } else { Opts.byID[id]?.standard as? Bool ?? false } }
    func tint(_ id: String) -> Color { let s: String = if case .text(let s)? = options[id] { s } else { Opts.byID[id]?.standard as? String ?? "" }; return (Opts.rgb(s) ?? RGB()).color }
}

/// Un petit dock dessiné avec les valeurs du thème, sans toucher au vrai.
struct ThemePreview: View {
    let theme: ThemeDraft
    var dark = true
    var icons = 5
    private static let spare = [
        "/System/Library/CoreServices/Finder.app", "/Applications/Safari.app", "/System/Applications/Mail.app", "/System/Applications/Notes.app", "/System/Applications/Calendar.app",
        "/System/Applications/Music.app"
    ].map { NSWorkspace.shared.icon(forFile: $0) }
    private static var pictures: [NSImage] { let l = DockModel.shared.full.filter { $0.kind == .app }.prefix(8).map(\.icon); return l.count < 4 ? spare : l }
    var body: some View {
        let t = theme.clean, k = 0.62, size = t.taille * k, bar = Int(t.number("look.bar")), light = t.mode == 1 || t.mode == 3 && !dark
        let base: Color = t.mode == 2 ? (Opts.rgb(t.couleur) ?? RGB()).color : light ? .white : .black
        let round = [1, 3, 6].contains(bar) ? 4 : min(t.arrondi * k, (size + 20) / 2), shape = RoundedRectangle(cornerRadius: round, style: .continuous)
        let sky = dark ? [Color(red: 0.13, green: 0.16, blue: 0.32), Color(red: 0.42, green: 0.25, blue: 0.45)] : [Color(red: 0.62, green: 0.8, blue: 0.95), Color(red: 0.98, green: 0.86, blue: 0.76)]
        ZStack(alignment: .bottom) {
            LinearGradient(colors: sky, startPoint: .topLeading, endPoint: .bottomTrailing)
            HStack(alignment: .bottom, spacing: (4 + t.ecart / 2) * k) {
                ForEach(Array(Self.pictures.prefix(icons).enumerated()), id: \.offset) { i, p in
                    let big = i == 1 ? 1 + t.loupe * 0.45 : 1
                    VStack(spacing: 2) {
                        icon(p, t, size * big, i)
                        dot(t, light).opacity(i < 3 ? 1 : 0)
                    }
                }
            }
            .padding(.horizontal, 12).padding(.top, 7).padding(.bottom, 4)
            .background(alignment: .bottom) { if bar != 4 {
                ZStack {
                    shape.fill(bar == 7 ? AnyShapeStyle(Color(red: 0.97, green: 0.95, blue: 0.9)) : bar == 6 ? AnyShapeStyle(light ? Color(white: 0.85) : Color(white: 0.12)) : AnyShapeStyle(.ultraThinMaterial))
                    if bar < 6 { shape.fill(base.opacity(0.12 + t.verre * 0.75)) }
                    if t.on("look.gradient") { shape.fill(LinearGradient(colors: [t.tint("look.gradientA"), t.tint("look.gradientB")], startPoint: .leading, endPoint: .trailing).opacity(0.4)) }
                    if t.on("look.rim") || bar == 5 { shape.strokeBorder(t.on("look.rimTint") || bar == 5 ? t.tint("look.rimColor") : .white.opacity(0.4), lineWidth: bar == 5 ? 2 : 1) }
                }.frame(height: size + 20).shadow(color: .black.opacity(t.ombre * 0.6), radius: t.ombre * 12, y: 3)
            } }
            .padding(.bottom, bar == 1 ? 0 : 10)
        }.clipped().accessibilityElement().accessibilityLabel("Aperçu du thème \(t.nom)")
    }
    @ViewBuilder private func icon(_ p: NSImage, _ t: ThemeDraft, _ s: Double, _ i: Int) -> some View {
        let r = [s * 0.22, s / 2, 0, s * 0.3][min(Int(t.number("look.iconShape")), 3)], cut = t.number("look.iconShape") > 0
        Image(nsImage: p).resizable().interpolation(.high).frame(width: s, height: s)
            .background { if t.on("look.plate") { RoundedRectangle(cornerRadius: r).fill(t.tint("look.plateColor")).padding(s * 0.08) } }
            .clipShape(.rect(cornerRadius: cut ? r : 0)).saturation(t.on("look.gray") && i != 1 ? 0 : 1)
            .overlay { if t.teinter { (Opts.rgb(t.couleurIcones) ?? RGB()).color.opacity(0.45).blendMode(.color).clipShape(.rect(cornerRadius: s * 0.22)).padding(s * 0.08) } }
            .opacity(i < 3 ? 1 : t.number("look.closed") / 100)
    }
    @ViewBuilder private func dot(_ t: ThemeDraft, _ light: Bool) -> some View {
        let c = t.on("look.dotTint") ? t.tint("look.dotColor") : light ? Color.black.opacity(0.7) : .white.opacity(0.9)
        switch Int(t.number("look.dots")) {
        case 1: Capsule().fill(c).frame(width: 12, height: 2.5)
        case 2: Circle().fill(c).blur(radius: 2).frame(width: 6, height: 4)
        case 3: Color.clear.frame(width: 4, height: 4)
        default: Circle().fill(c).frame(width: 4, height: 4)
        }
    }
}

struct ThemeEditor: View {
    @StateObject private var t = Box(ThemeDraft.current)
    @StateObject private var before = Box(Themes.snapshot())
    @StateObject private var dark = Box(true)
    static func show() { ToolWindow.show("Éditeur de thème", CGSize(width: 860, height: 620)) { ThemeEditor() } }
    private func v(_ o: Opt) -> Binding<ThemeDraft.Value?> { Binding(get: { t.v.options[o.id] }, set: { t.v.options[o.id] = $0 }) }
    private func slider(_ n: String, _ b: Binding<Double>, _ r: ClosedRange<Double>, _ said: String) -> some View {
        LabeledContent(n) {
            HStack {
                Slider(value: b, in: r).accessibilityLabel(n); Text(said).monospacedDigit().frame(width: 52, alignment: .trailing)
            }
        }
    }
    private func color(_ n: String, _ get: @escaping () -> String, _ set: @escaping (String) -> Void) -> some View {
        ColorPicker(n, selection: Binding(get: { (Opts.rgb(get()) ?? RGB()).color }, set: { set(Opts.hex(RGB($0))) }), supportsOpacity: false)
    }
    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            Form {
                Section("Essentiel") {
                    TextField("Nom", text: $t.v.nom)
                    Picker("Verre", selection: $t.v.mode) { ForEach(Theme.allCases, id: \.rawValue) { Text($0.name).tag($0.rawValue) } }
                    if t.v.mode == 2 { color("Couleur du verre", { t.v.couleur }, { t.v.couleur = $0 }) }
                    slider("Teinte", $t.v.verre, 0...1, "\(Int(t.v.verre * 100)) %")
                    slider("Taille des icônes", $t.v.taille, 30...72, "\(Int(t.v.taille)) pt")
                    slider("Loupe", $t.v.loupe, 0...1, "\(Int(t.v.loupe * 100)) %")
                    slider("Écart", $t.v.ecart, 0...24, "\(Int(t.v.ecart)) pt")
                    slider("Arrondi", $t.v.arrondi, 0...40, "\(Int(t.v.arrondi)) pt")
                    slider("Ombre", $t.v.ombre, 0...1, "\(Int(t.v.ombre * 100)) %")
                    slider("Vitesse des animations", $t.v.vitesse, 0.2...3, "× \(Fmt.n(t.v.vitesse, 1))")
                    Toggle("Teinter les icônes", isOn: $t.v.teinter)
                    if t.v.teinter { color("Couleur des icônes", { t.v.couleurIcones }, { t.v.couleurIcones = $0 }) }
                }
                Section("Détails") { ForEach(ThemeDraft.allowed, id: \.id) { row($0) } }
            }.formStyle(.grouped).scrollContentBackground(.hidden)
            VStack(spacing: 12) {
                ThemePreview(theme: t.v, dark: true).frame(height: 170).clipShape(.rect(cornerRadius: 14))
                ThemePreview(theme: t.v, dark: false).frame(height: 170).clipShape(.rect(cornerRadius: 14))
                Text("Aperçu simplifié. « Essayer » montre le vrai dock.").font(.caption).foregroundStyle(.secondary)
                HStack { Button("Essayer") { Themes.shared.apply(t.v.saved) }; Button("Revenir à avant") { Themes.shared.apply(SavedTheme(name: "", data: before.v)); t.v = .current } }
                HStack {
                    Button("Enregistrer") {
                        let s = t.v.saved; Themes.shared.list.removeAll { $0.name == s.name }; Themes.shared.list.append(s)
                        Toast.show("paintpalette", "« \(s.name) » enregistré dans tes thèmes", seconds: 3)
                    }.buttonStyle(.borderedProminent)
                    Button("Copier pour partager") { Clipboard.shared.copy(ThemeLibrary.text(t.v)); Toast.show("doc.on.doc", "Thème copié en texte", seconds: 2) }
                }
                Spacer()
            }.frame(width: 360)
        }
    }
    @ViewBuilder private func row(_ o: Opt) -> some View {
        switch o.kind {
        case .toggle: Toggle(tr(o.name), isOn: Binding(get: { t.v.on(o.id) }, set: { v(o).wrappedValue = .on($0) }))
        case .choice(let l): Picker(tr(o.name), selection: Binding(get: { Int(t.v.number(o.id)) }, set: { v(o).wrappedValue = .number(Double($0)) })) { ForEach(l.indices, id: \.self) { Text(tr(l[$0])).tag($0) } }
        case .number(let r, let s, let u):
            LabeledContent(tr(o.name)) {
                HStack {
                    Slider(value: Binding(get: { t.v.number(o.id) }, set: { v(o).wrappedValue = .number(($0 / s).rounded() * s) }), in: r).accessibilityLabel(tr(o.name))
                    Text("\(Int(t.v.number(o.id))) \(u)").monospacedDigit().frame(width: 52, alignment: .trailing)
                }
            }
        case .color: color(tr(o.name), { if case .text(let s)? = t.v.options[o.id] { s } else { o.standard as? String ?? "" } }, { v(o).wrappedValue = .text($0) })
        case .text, .lines: TextField(tr(o.name), text: Binding(get: { if case .text(let s)? = t.v.options[o.id] { s } else { "" } }, set: { v(o).wrappedValue = .text($0) }))
        }
    }
}

struct ThemeLibrary: View {
    @StateObject private var list = Box(ThemeLibrary.read(Shelf.local("themes")))
    @StateObject private var state = Box("")
    @ObservedObject private var mine = Themes.shared
    static func show() { ToolWindow.show("Bibliothèque de thèmes", CGSize(width: 680, height: 600)) { ThemeLibrary() } }
    static func read(_ d: Data?) -> [ThemeDraft] { Loose.list(d, like: ThemeDraft()).prefix(200).map(\.clean) }
    static func text(_ t: ThemeDraft) -> String { let e = JSONEncoder(); e.outputFormatting = [.prettyPrinted, .sortedKeys]; return (try? e.encode(t.clean)).map { String(decoding: $0, as: UTF8.self) } ?? "" }
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack { Text(state.v).font(.caption).foregroundStyle(.secondary); Spacer(); Button("Coller un thème") { paste() }; Button("Éditeur de thème") { ThemeEditor.show() } }
            ScrollView { LazyVGrid(columns: [GridItem(.adaptive(minimum: 280), spacing: 14)], spacing: 14) { ForEach(list.v) { t in
                VStack(alignment: .leading, spacing: 8) {
                    ThemePreview(theme: t, icons: 4).frame(height: 110).clipShape(.rect(cornerRadius: 12))
                    HStack {
                        VStack(alignment: .leading) { Text(t.nom).fontWeight(.semibold); if !t.auteur.isEmpty { Text("par \(t.auteur)").font(.caption).foregroundStyle(.secondary) } }
                        Spacer()
                        Button("Essayer") { Themes.shared.apply(t.saved) }.accessibilityLabel("Essayer \(t.nom)")
                        if mine.list.contains(where: { $0.name == t.nom }) { Image(systemName: "checkmark").accessibilityLabel("Installé") } else { Button("Installer") { mine.list.append(t.saved) }.accessibilityLabel("Installer \(t.nom)") }
                    }
                }.padding(10).tile(16)
            } } }
            Text("Pour proposer le tien : « Copier pour partager » dans l'éditeur, puis une demande sur la page GitHub de Bulle.").font(.caption).foregroundStyle(.secondary)
        }.task {
            guard !Web.blocked else { state.v = "Réseau de Bulle coupé : thèmes livrés avec Bulle"; return }
            let l = Self.read(await Shelf.online("themes"))
            if l.isEmpty { state.v = "Thèmes livrés avec Bulle" } else { list.v = l; state.v = "\(l.count) thèmes, à jour" }
        }
    }
    private func paste() {
        guard Clipboard.allowed, let s = NSPasteboard.general.string(forType: .string), s.count < 50_000, (try? JSONSerialization.jsonObject(with: Data(s.utf8))) is [String: Any] else {
            Toast.show("xmark.octagon", "Aucun thème de Bulle dans la copie"); return
        }
        let t = Loose.one(Data(s.utf8), like: ThemeDraft()).clean
        list.v.removeAll { $0.nom == t.nom }; list.v.insert(t, at: 0)
    }
}

// MARK: - Widgets composés

struct Made: Codable, Equatable {
    struct Block: Codable, Equatable, Identifiable {
        enum CodingKeys: String, CodingKey { case genre, valeur, precision, taille, couleur, action }
        var id = UUID()
        var genre = "texte"                  // texte, symbole, image, donnee, barre, courbe, bouton, ligne
        var valeur = "", precision = ""
        var taille = 16.0, couleur = "", action = ""
        init(genre: String = "texte", valeur: String = "", precision: String = "", taille: Double = 16, couleur: String = "", action: String = "") {
            self.genre = genre; self.valeur = valeur; self.precision = precision; self.taille = taille; self.couleur = couleur; self.action = action
        }
        static func == (a: Block, b: Block) -> Bool { a.genre == b.genre && a.valeur == b.valeur && a.precision == b.precision && a.taille == b.taille && a.couleur == b.couleur && a.action == b.action }
    }
    var nom = "Mon widget", auteur = "", largeur = 220.0, hauteur = 140.0, centre = false
    var blocs: [Block] = []

    static let kinds: [(id: String, name: String, symbol: String)] = [
        ("texte", "Texte", "textformat"), ("donnee", "Donnée", "number"), ("barre", "Barre", "chart.bar.fill"), ("courbe", "Courbe", "chart.xyaxis.line"), ("symbole", "Symbole", "star"),
        ("image", "Image", "photo"), ("bouton", "Bouton", "hand.tap"), ("ligne", "Trait", "minus")
    ]
    static func read(_ d: Data?) -> Made? {
        guard let d, d.count < 200_000, let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any], let raw = o["blocs"] as? [Any] else { return nil }
        var o2 = o; o2["blocs"] = []
        var m = Loose.one(try? JSONSerialization.data(withJSONObject: o2), like: Made())
        m.blocs = Array(Loose.list(try? JSONSerialization.data(withJSONObject: raw), like: Block()).prefix(20))
        return m
    }
    static func read(_ s: String) -> Made? { read(Data(s.utf8)) }
    var json: String { let e = JSONEncoder(); e.outputFormatting = [.prettyPrinted, .sortedKeys]; return (try? e.encode(self)).map { String(decoding: $0, as: UTF8.self) } ?? "" }

    /// Étapes d'une action écrite.
    static func steps(_ s: String) -> [String] { s.components(separatedBy: " ; ").flatMap { $0.split(whereSeparator: \.isNewline).map(String.init) }.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty } }
    private static func safe(_ s: String) -> Bool {
        guard !s.hasPrefix("/"), !s.hasPrefix("~"), !s.hasPrefix(".") else { return false }
        guard let i = s.firstIndex(of: ":") else { return true }
        let k = s[..<i].trimmingCharacters(in: .whitespaces).lowercased()
        return ["https", "profil", "reglage", "disposition", "message", "attendre"].contains(k)
    }
    /// Ce qu'un widget venu d'ailleurs garde, ce qu'il fera et ce que Bulle lui retire.
    var checked: (made: Made, does: [String], removed: [String]) {
        var m = self, does: [String] = [], removed: [String] = []
        m.nom = String(nom.filter { !$0.isNewline }.prefix(40)).nilIfEmpty ?? "Widget"; m.auteur = String(auteur.prefix(40))
        m.largeur = largeur.isFinite ? min(max(largeur, 80), 600) : 220; m.hauteur = hauteur.isFinite ? min(max(hauteur, 50), 600) : 140
        m.blocs = blocs.prefix(20).compactMap { b -> Block? in
            var b = b
            guard Self.kinds.contains(where: { $0.id == b.genre }) else { removed.append("élément inconnu « \(b.genre.prefix(20)) »"); return nil }
            b.taille = b.taille.isFinite ? min(max(b.taille, 8), 90) : 16; b.valeur = String(b.valeur.prefix(500))
            if b.genre == "image" { removed.append("image lue sur le disque"); return nil }
            if ["donnee", "barre", "courbe"].contains(b.genre) {
                if b.valeur == "fichier" { removed.append("lecture d'un fichier"); return nil }
                if b.valeur == "web" {
                    guard let u = Gauge2.link(b.precision), let h = u.host() else { removed.append("adresse web refusée"); return nil }
                    does.append("demander une valeur à \(h) toutes les 15 minutes")
                }
            }
            if !b.action.isEmpty {
                let s = Self.steps(b.action)
                if s.count <= 5, s.allSatisfy(Self.safe) {
                    does.append(contentsOf: s.map { "au clic : " + (Deed.known($0) ? Deed.describe($0) : "« \($0) », inconnue sur ce Mac") })
                } else {
                    removed.append("action « \(b.action.prefix(40)) »"); b.action = ""
                }
            }
            return b
        }
        return (m, does, removed)
    }
    static func openFile() {
        guard let u = AskMore.files("Choisis un widget de Bulle (.bullewidget)", many: false).first else { return }
        guard let m = read(try? Data(contentsOf: u)) else { Toast.show("xmark.octagon", "Ce fichier n'est pas un widget de Bulle"); return }
        InstallView.show(m)
    }
    func share() { if let u = AskMore.save("\(nom).bullewidget") { try? Data(json.utf8).write(to: u) } }
    func install() { Widgets.shared.addMade(self) }
}

/// Valeurs qu'un widget composé peut montrer.
enum Gauge2 {
    static let all: [(id: String, name: String, help: String)] = [
        ("heure", "Heure", "Format facultatif : HH:mm"), ("date", "Date", "Format facultatif : EEEE d MMMM"), ("semaine", "Numéro de semaine", ""), ("batterie", "Batterie", ""), ("cpu", "Processeur", ""), ("memoire", "Mémoire", ""),
        ("disque", "Disque occupé", ""), ("descente", "Débit reçu", ""), ("montee", "Débit envoyé", ""), ("volume", "Volume", ""), ("rebours", "Jours avant une date", "Date : 12/05/2027"), ("evenement", "Prochain événement", ""),
        ("fiches", "Fiches à revoir", ""), ("web", "Valeur d'un site (JSON)", "https://adresse puis un espace et le chemin : rates.USD"), ("fichier", "Première ligne d'un fichier", "Chemin du fichier")]
    static let live: Set<String> = ["cpu", "memoire", "descente", "montee"]
    /// Seulement https et un vrai nom de site : jamais une adresse de ton réseau.
    static func link(_ s: String) -> URL? {
        guard let first = s.split(separator: " ").first, let u = URL(string: String(first)), u.scheme == "https", let h = u.host()?.lowercased(), h.contains("."), !h.hasSuffix(".local"),
            !h.hasSuffix(".lan"), !h.hasSuffix(".home"), h.contains(where: \.isLetter), !h.contains(":"), u.user() == nil
        else { return nil }
        return u
    }
    static func dig(_ j: Any?, _ path: String) -> String? {
        var v = j
        for k in path.split(separator: ".").map(String.init) { if let d = v as? [String: Any] { v = d[k] } else if let a = v as? [Any], let i = Int(k) { v = a[safe: i] } else { return nil } }
        return switch v {
        case let s as String: String(s.prefix(200))
        case let n as NSNumber: CFGetTypeID(n) == CFBooleanGetTypeID() ? (n.boolValue ? "oui" : "non") : n.doubleValue.formatted(.number.precision(.fractionLength(0...4)))
        default: nil
        }
    }
    static func days(_ s: String, _ now: Date) -> Int? {
        let p = s.split { "/-. ".contains($0) }.compactMap { Int($0) }; guard p.count == 3 else { return nil }
        let c = Calendar.current, d = p[0] > 31 ? DateComponents(year: p[0], month: p[1], day: p[2]) : DateComponents(year: p[2], month: p[1], day: p[0])
        return c.date(from: d).flatMap { c.dateComponents([.day], from: c.startOfDay(for: now), to: $0).day }
    }
    /// Texte et part de 0 à 1 quand elle a un sens.
    static func value(_ id: String, _ more: String, web: Bool = true) -> (String, Double?) {
        let now = Status.shared.now, m = Meter.shared
        func share(_ v: Double?) -> (String, Double?) { v.map { ("\(Int(($0 * 100).rounded())) %", $0) } ?? ("–", nil) }
        switch id {
        case "heure": return (Style.text(now, more.nilIfEmpty ?? "HH:mm"), nil)
        case "date": return (Style.text(now, more.nilIfEmpty ?? "EEEE d MMMM"), nil)
        case "semaine": return ("\(Calendar(identifier: .iso8601).component(.weekOfYear, from: now))", nil)
        case "batterie": return share(Power.shared.percent.map { Double($0) / 100 })
        case "cpu": return share(m.cpu.last)
        case "memoire": return share(m.memory.last)
        case "disque": let d = Disk.space(); return share(d.total > 0 ? 1 - d.free / d.total : nil)
        case "descente": return (Fmt.bytes(m.down.last ?? 0) + "/s", nil)
        case "montee": return (Fmt.bytes(m.up.last ?? 0) + "/s", nil)
        case "volume": return share(Double(Status.shared.volume))
        case "rebours": return (days(more, now).map { $0 < 0 ? "passé" : $0 == 0 ? "aujourd'hui" : "\($0) jour\($0 > 1 ? "s" : "")" } ?? "date ?", nil)
        case "evenement": return (Agenda.shared.next.map { "\($0.title), \($0.start.formatted(date: .omitted, time: .shortened))" } ?? "Rien de prévu", nil)
        case "fiches": return ("\(Cards.shared.due.count)", nil)
        case "web":
            guard web, let u = link(more) else { return ("–", nil) }
            let path = more.split(separator: " ", maxSplits: 1).dropFirst().first.map(String.init) ?? ""
            return (Feeds.shared.get("compose" + more, every: 900) { await dig(Bulle.Web.json(u, "widget composé"), path) } ?? "…", nil)
        case "fichier": return ((try? String(contentsOfFile: (more as NSString).expandingTildeInPath, encoding: .utf8))?.split(whereSeparator: \.isNewline).first.map { String($0.prefix(200)) } ?? "–", nil)
        default: return ("–", nil)
        }
    }
    static func series(_ id: String) -> [Double] { let m = Meter.shared; return switch id { case "cpu": m.cpu; case "memoire": m.memory; case "descente": m.down; case "montee": m.up; default: [] } }
}

struct MadeTile: View {
    let made: Made
    var trial = false                        // aperçu avant installation : ni réseau, ni action
    @ObservedObject private var status = Status.shared
    @ObservedObject private var feeds = Feeds.shared
    @ObservedObject private var meter = Meter.shared
    var body: some View {
        VStack(alignment: made.centre ? .center : .leading, spacing: 6) { ForEach(made.blocs) { b in
            if b.action.isEmpty || trial { block(b) } else { Button { Deed.run(b.action) } label: { block(b).contentShape(.rect) }.buttonStyle(PressStyle()) }
        } }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: made.centre ? .center : .leading)
    }
    @ViewBuilder private func block(_ b: Made.Block) -> some View {
        let c = Opts.rgb(b.couleur).map { AnyShapeStyle($0.color) } ?? AnyShapeStyle(Look.ink), f = Font.bulle(size: b.taille, weight: b.taille >= 24 ? .semibold : .regular, design: .rounded)
        switch b.genre {
        case "texte": Text(b.valeur).font(f).foregroundStyle(c)
        case "symbole": Image(systemName: b.valeur).font(f).foregroundStyle(c)
        case "image":
            if let i = NSImage(contentsOfFile: (b.valeur as NSString).expandingTildeInPath) {
                Image(nsImage: i).resizable().scaledToFit().frame(maxHeight: b.taille * 4).clipShape(.rect(cornerRadius: 8))
            } else {
                Text("Image introuvable").font(.caption)
            }
        case "donnee": Text(Gauge2.value(b.valeur, b.precision, web: !trial).0).font(f).monospacedDigit().lineLimit(2).minimumScaleFactor(0.5).foregroundStyle(c)
        case "barre": ProgressView(value: min(max(Gauge2.value(b.valeur, b.precision, web: !trial).1 ?? 0, 0), 1)).tint(Opts.rgb(b.couleur)?.color).accessibilityLabel(Gauge2.all.first { $0.id == b.valeur }?.name ?? "")
        case "courbe": Curve(values: Gauge2.series(b.valeur)).frame(height: b.taille * 2.5)
        case "bouton": Text(b.valeur).font(f).foregroundStyle(c).padding(.horizontal, 14).padding(.vertical, 6).tile(12)
        default: Divider()
        }
    }
}

struct MakerView: View {
    let widget: UUID?
    @StateObject var m: Box<Made>
    static let start = Made(nom: "Mon widget", blocs: [.init(genre: "donnee", valeur: "heure", taille: 34), .init(genre: "donnee", valeur: "date", taille: 13), .init(genre: "barre", valeur: "batterie")])
    static func show(_ w: ImageWidget?) {
        ToolWindow.show("Créer un widget", CGSize(width: 820, height: 600), onClose: { Meter.shared.watching = false }) { MakerView(widget: w?.id, m: Box(w.flatMap { Made.read($0.text) } ?? start)) }
        Meter.shared.watching = true
    }
    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            VStack(alignment: .leading, spacing: 8) {
                HStack { TextField("Nom", text: $m.v.nom); Menu("Ajouter") { ForEach(Made.kinds, id: \.id) { k in Button { add(k.id) } label: { Label(k.name, systemImage: k.symbol) } } }.fixedSize() }
                List {
                    ForEach($m.v.blocs) { $b in row($b) }.onMove { m.v.blocs.move(fromOffsets: $0, toOffset: $1) }
                }.scrollContentBackground(.hidden)
                Text("Glisse un élément pour changer l'ordre.").font(.caption).foregroundStyle(.secondary)
            }
            VStack(spacing: 14) {
                ZStack {
                    LinearGradient(colors: [.indigo.opacity(0.7), .teal.opacity(0.6)], startPoint: .topLeading, endPoint: .bottomTrailing)
                    MadeTile(made: m.v).padding(14).frame(width: m.v.largeur * fit, height: m.v.hauteur * fit).background(.black.opacity(0.35), in: .rect(cornerRadius: 24)).foregroundStyle(Look.ink)
                }.frame(height: 300).clipShape(.rect(cornerRadius: 16))
                LabeledContent("Largeur") { Slider(value: $m.v.largeur, in: 80...600).accessibilityLabel("Largeur") }
                LabeledContent("Hauteur") { Slider(value: $m.v.hauteur, in: 50...600).accessibilityLabel("Hauteur") }
                Toggle("Centrer", isOn: $m.v.centre)
                Spacer()
                HStack { Button("Partager…") { m.v.share() }; Spacer()
                    Button(widget == nil ? "Poser sur le bureau" : "Enregistrer") {
                        if let widget { Widgets.shared.changeMade(widget, m.v) } else { m.v.install() }; ToolWindow.close("Créer un widget")
                    }.buttonStyle(.borderedProminent).disabled(m.v.blocs.isEmpty)
                }
            }.frame(width: 340)
        }
    }
    private var fit: Double { min(1, 320 / m.v.largeur, 280 / m.v.hauteur) }
    private func add(_ k: String) {
        m.v.blocs.append(.init(genre: k, valeur: ["texte": "Bonjour", "donnee": "date", "barre": "batterie", "courbe": "cpu", "symbole": "star.fill", "bouton": "Ouvrir"][k] ?? "", taille: k == "symbole" ? 28 : 16))
    }
    @ViewBuilder private func row(_ b: Binding<Made.Block>) -> some View {
        let k = Made.kinds.first { $0.id == b.wrappedValue.genre }, id = b.wrappedValue.id, needs = Gauge2.all.first { $0.id == b.wrappedValue.valeur }
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Label(k?.name ?? "", systemImage: k?.symbol ?? "questionmark").frame(width: 95, alignment: .leading)
                switch b.wrappedValue.genre {
                case "donnee": Picker("Donnée", selection: b.valeur) { ForEach(Gauge2.all, id: \.id) { Text($0.name).tag($0.id) } }.labelsHidden()
                case "barre": Picker("Donnée", selection: b.valeur) { ForEach(["batterie", "cpu", "memoire", "disque", "volume"], id: \.self) { x in Text(Gauge2.all.first { $0.id == x }!.name).tag(x) } }.labelsHidden()
                case "courbe": Picker("Donnée", selection: b.valeur) { ForEach(["cpu", "memoire", "descente", "montee"], id: \.self) { x in Text(Gauge2.all.first { $0.id == x }!.name).tag(x) } }.labelsHidden()
                case "image": Text((b.wrappedValue.valeur as NSString).lastPathComponent).lineLimit(1); Button("Choisir…") { if let u = AskMore.files("Choisis une image", many: false).first { b.wrappedValue.valeur = u.path } }
                case "symbole": TextField("Nom du symbole, par exemple star.fill", text: b.valeur)
                case "ligne": Spacer()
                default: TextField("Texte", text: b.valeur)
                }
                Button { m.v.blocs.removeAll { $0.id == id } } label: { Image(systemName: "minus.circle") }.buttonStyle(.plain).accessibilityLabel("Retirer")
            }
            if b.wrappedValue.genre == "donnee", let h = needs?.help, !h.isEmpty { TextField(h, text: b.precision) }
            if !["ligne", "barre"].contains(b.wrappedValue.genre) { HStack {
                Stepper("Taille \(Int(b.wrappedValue.taille))", value: b.taille, in: 8...90, step: 2)
                ColorPicker("Couleur", selection: Binding(get: { Opts.rgb(b.wrappedValue.couleur)?.color ?? .white }, set: { b.wrappedValue.couleur = Opts.hex(RGB($0)) }), supportsOpacity: false)
            } }
            if b.wrappedValue.genre != "ligne" {
                TextField("Action au clic, facultative", text: b.action, prompt: Text("Safari, https://…, ou une commande de Bulle")).help(Deed.help)
                ForEach(Made.steps(b.wrappedValue.action).filter { !Deed.known($0) }, id: \.self) { Text("Bulle ne connaît pas « \($0) »").font(.caption).foregroundStyle(.orange) }
            }
        }.padding(.vertical, 4)
    }
}

/// Avant d'installer un widget venu d'ailleurs : ce qu'il montre, ce qu'il fait, ce que Bulle a retiré.
struct InstallView: View {
    let made: Made, does: [String], removed: [String]
    static func show(_ m: Made) { let c = m.checked; ToolWindow.show("Installer un widget", CGSize(width: 460, height: 500)) { InstallView(made: c.made, does: c.does, removed: c.removed) } }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(made.nom).font(.title2.bold()); if !made.auteur.isEmpty { Text("par \(made.auteur)").foregroundStyle(.secondary) }
            MadeTile(made: made, trial: true).padding(12).frame(maxWidth: .infinity).frame(height: min(200, made.hauteur)).background(.black.opacity(0.3), in: .rect(cornerRadius: 20))
            ScrollView { VStack(alignment: .leading, spacing: 6) {
                Text("Ce qu'il peut faire").font(.headline)
                if does.isEmpty { Label("Afficher, rien d'autre", systemImage: "checkmark.shield") }
                ForEach(Array(does.enumerated()), id: \.offset) { Label($0.element.prefix(1).uppercased() + $0.element.dropFirst(), systemImage: "hand.point.right") }
                if !removed.isEmpty { Text("Retiré par Bulle").font(.headline).padding(.top, 6); ForEach(Array(removed.enumerated()), id: \.offset) { Label($0.element, systemImage: "xmark.shield").foregroundStyle(.orange) } }
            }.frame(maxWidth: .infinity, alignment: .leading) }
            HStack { Spacer(); Button("Annuler") { ToolWindow.close("Installer un widget") }; Button("Installer") { made.install(); ToolWindow.close("Installer un widget") }.buttonStyle(.borderedProminent).disabled(made.blocs.isEmpty) }
        }
    }
}

struct WidgetLibrary: View {
    @StateObject private var list = Box(WidgetLibrary.read(Shelf.local("widgets")))
    @StateObject private var state = Box("")
    static func show() { ToolWindow.show("Widgets partagés", CGSize(width: 640, height: 600)) { WidgetLibrary() } }
    static func read(_ d: Data?) -> [Made] { guard let d, let l = try? JSONSerialization.jsonObject(with: d) as? [Any] else { return [] }; return l.prefix(200).compactMap { Made.read(try? JSONSerialization.data(withJSONObject: $0)) } }
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack { Text(state.v).font(.caption).foregroundStyle(.secondary); Spacer(); Button("Ouvrir un fichier…") { Made.openFile() }; Button("Créer un widget") { MakerView.show(nil) } }
            ScrollView { LazyVGrid(columns: [GridItem(.adaptive(minimum: 270), spacing: 14)], spacing: 14) { ForEach(Array(list.v.enumerated()), id: \.offset) { _, m in
                VStack(alignment: .leading, spacing: 8) {
                    let k = m.checked.made, z = min(1, 240 / k.largeur, 122 / k.hauteur)
                            MadeTile(made: k, trial: true).padding(12).frame(width: k.largeur, height: k.hauteur).background(.black.opacity(0.35), in: .rect(cornerRadius: 24)).scaleEffect(z).frame(
                                width: k.largeur * z, height: k.hauteur * z
                            ).frame(maxWidth: .infinity).frame(height: 126)
                            HStack {
                                VStack(alignment: .leading) {
                                    Text(m.nom).fontWeight(.semibold); if !m.auteur.isEmpty { Text("par \(m.auteur)").font(.caption).foregroundStyle(.secondary) }
                                }; Spacer(); Button("Voir et installer…") { InstallView.show(m) }.accessibilityLabel("Voir et installer \(m.nom)")
                            }
                }.padding(10).tile(16)
            } } }
        }.task {
            guard !Web.blocked else { state.v = "Réseau de Bulle coupé : widgets livrés avec Bulle"; return }
            let l = Self.read(await Shelf.online("widgets"))
            if l.isEmpty { state.v = "Widgets livrés avec Bulle" } else { list.v = l; state.v = "\(l.count) widgets, à jour" }
        }
    }
}
