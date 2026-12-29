import AppKit
import SwiftUI

private let restyle: () -> Void = { Style.reload() }
let lookOptions = OptGroup(name: "Apparence du dock", symbol: "paintbrush", list: [
    pick("look.bar", "Forme du dock", "Sans verre, le dock coûte aussi un peu moins de batterie.", ["Verre", "Pleine largeur", "Îlots séparés", "Étagère plate", "Sans fond", "Néon", "Rétro pixel", "Papier"], then: restyle),
    pick("look.glass", "Matière du verre", "macOS ne laisse choisir que ces deux matières. La teinte se règle dans Apparence.", ["Claire", "Dépolie"], then: restyle),
    pick("look.auto", "Clair ou sombre tout seul", "Remplace le thème choisi dans Apparence.", ["Non", "Clair le jour, sombre la nuit", "Comme macOS"], then: restyle),
    tog("look.appColor", "Couleur de l'app active", "Le verre prend la couleur dominante de l'icône.", then: { AppColor.shared.refresh(); Style.reload() }),
    tog("look.artColor", "Couleur de la pochette", "Pendant qu'un morceau joue.", then: restyle),
    tog("look.gradient", "Dégradé dans le verre", then: restyle),
    hue("look.gradientA", "Première couleur", "", RGB(r: 0.3, g: 0.4, b: 0.95), then: restyle),
    hue("look.gradientB", "Deuxième couleur", "", RGB(r: 0.9, g: 0.35, b: 0.7), then: restyle),
    tog("look.glare", "Reflet qui suit le curseur", then: restyle),
    tog("look.rim", "Arête lumineuse", "", true, then: restyle),
    tog("look.rimTint", "Arête colorée", then: restyle),
    hue("look.rimColor", "Couleur de l'arête", "", RGB(r: 0.4, g: 0.8, b: 1), then: restyle),
    pick("look.iconShape", "Forme des icônes", "", ["D'origine", "Rondes", "Carrées", "Arrondies"], then: restyle),
    tog("look.plate", "Fond uniforme derrière les icônes", then: restyle),
    hue("look.plateColor", "Couleur de ce fond", "", RGB(r: 0.95, g: 0.95, b: 0.97), then: restyle),
    tog("look.gray", "Icônes en noir et blanc, sauf au survol", then: restyle),
    num("look.closed", "Visibilité des apps fermées", "", 100, 25...100, 5, "%", then: restyle),
    pick("look.dots", "Marque des apps ouvertes", "", ["Points", "Trait", "Halo", "Aucune"], then: restyle),
    tog("look.dotTint", "Marque colorée", then: restyle),
    hue("look.dotColor", "Couleur de la marque", "", RGB(r: 0.3, g: 0.8, b: 0.5), then: restyle),
    tog("look.badgeTheme", "Pastilles à la couleur du thème", then: restyle),
    num("look.badgeSize", "Taille des pastilles", "", 100, 60...180, 10, "%", then: restyle),
    tog("look.names", "Nom toujours affiché sous les icônes", then: restyle),
    num("look.labelSize", "Taille du nom au survol", "", 13, 10...24, 1, "pt", then: restyle),
    pick("look.labelFont", "Police du nom au survol", "", ["Système", "Arrondie", "Avec empattements", "Machine à écrire"], then: restyle),
    pick("look.sep", "Séparateurs", "La largeur se règle par clic droit sur chacun.", ["Trait", "Espace vide", "Pointillés"], then: restyle),
    pick("look.curve", "Étendue de la loupe", "", ["Normale", "Étroite", "Large"], then: restyle),
    tog("look.lensKey", "Loupe seulement avec ⌥ enfoncée", then: restyle),
    pick("look.launch", "Animation de lancement", "", ["Rebond", "Zoom", "Fondu"], then: restyle),
    pick("look.appear", "Apparition du dock", "", ["Glisser", "Fondu", "Ressort"], then: restyle),
    tog("look.sparks", "Étincelles au lancement d'une app", then: restyle),
    pick("look.season", "Décor", "Posé sur le dock, immobile : il ne consomme rien.", ["Aucun", "Neige", "Automne", "Printemps", "Citrouilles", "Guirlande"], then: restyle),
    field("look.background", "Image de fond du dock", "Chemin d'une image. Vide : aucune.", "", "~/Images/fond.jpg", then: restyle),
    tog("look.dial", "Petite horloge à aiguilles", then: restyle),
    field("look.time", "Format de l'heure", "Vide : celui du Mac. HH heures, mm minutes, ss inutile : l'heure change chaque minute.", "", "HH:mm", then: restyle),
    field("look.date", "Format de la date", "EEEE jour, d numéro, MMMM mois, w semaine.", "", "EEE d MMM", then: restyle),
    tog("look.left", "Heure et état au début du dock", then: restyle),
])

/// Options d'apparence déjà lues : l'animation du dock n'interroge pas les réglages à chaque image.
struct Style {
    enum Bar: Int { case glass, wide, islands, shelf, bare, neon, pixel, paper }
    var bar = Bar.glass
    var regular = false, glare = false, rim = true, gray = false, names = false, left = false, lensKey = false, sparks = false, plate = false, badgeTheme = false, dial = false
    var rimColor: Color?, dotColor: Color?, plateColor = Color.white
    var gradient: [Color] = []
    var shape = 0, dots = 0, sep = 0, curve = 0, launch = 0, appear = 0, season = 0, labelFont = 0
    var closed = 1.0, badge = 1.0, label = 13.0
    var time = "", date = ""
    var background: NSImage?
    var version = 0

    static let shared = Box(Style.read())
    static var now: Style { shared.v }
    static func reload() { let v = shared.v.version + 1; var s = read(); s.version = v; shared.v = s; Prefs.shared.objectWillChange.send(); DockModel.refreshAll() }
    private static func read() -> Style {
        var s = Style()
        s.bar = Bar(rawValue: optI("look.bar")) ?? .glass
        s.regular = optI("look.glass") == 1; s.glare = opt("look.glare"); s.rim = opt("look.rim"); s.gray = opt("look.gray"); s.names = opt("look.names"); s.left = opt("look.left")
        s.lensKey = opt("look.lensKey"); s.sparks = opt("look.sparks"); s.plate = opt("look.plate"); s.badgeTheme = opt("look.badgeTheme"); s.dial = opt("look.dial")
        if opt("look.rimTint") { s.rimColor = optC("look.rimColor") }
        if opt("look.dotTint") { s.dotColor = optC("look.dotColor") }
        s.plateColor = optC("look.plateColor")
        if opt("look.gradient") { s.gradient = [optC("look.gradientA"), optC("look.gradientB")] }
        s.shape = optI("look.iconShape"); s.dots = optI("look.dots"); s.sep = optI("look.sep"); s.curve = optI("look.curve"); s.launch = optI("look.launch"); s.appear = optI("look.appear")
        s.season = optI("look.season"); s.labelFont = optI("look.labelFont")
        s.closed = optN("look.closed") / 100; s.badge = optN("look.badgeSize") / 100; s.label = optN("look.labelSize"); s.time = optS("look.time"); s.date = optS("look.date")
        let f = (optS("look.background") as NSString).expandingTildeInPath
        if !f.isEmpty { s.background = SmallImage.read(URL(fileURLWithPath: f), side: NSScreen.screens.map(\.frame.width).max() ?? 2000) }
        return s
    }
    /// Cases touchées de chaque côté du curseur.
    var reach: CGFloat { [2.6, 1.7, 3.6][curve] }
    var room: CGFloat { [3.2, 2.1, 4.5][curve] }
    var font: Font { .bulle(size: label, weight: .medium, design: [.default, .rounded, .serif, .monospaced][labelFont]) }
    var foot: CGFloat { names ? 13 : 0 }

    static func text(_ d: Date, _ pattern: String) -> String {
        let f = cached[pattern] ?? { let f = DateFormatter(); f.locale = .current; f.dateFormat = pattern; cached[pattern] = f; return f }()
        return f.string(from: d)
    }
    private static var cached: [String: DateFormatter] = [:]
}

/// Couleur dominante de l'app active, ou de la pochette.
final class AppColor: ObservableObject {
    static let shared = AppColor()
    @Published private(set) var color: Color?
    @Published var art: Color?
    private var cache: [String: Color] = [:]
    func refresh() {
        guard opt("look.appColor"), let a = NSWorkspace.shared.frontmostApplication, let id = a.bundleIdentifier, id != Bundle.main.bundleIdentifier else { if !opt("look.appColor"), color != nil { color = nil }; return }
        let c = cache[id] ?? Self.main(a.icon) ?? .black
        cache[id] = c
        if c != color { withAnimation(Motion.ease(0.4)) { color = c }; Prefs.shared.objectWillChange.send() }
    }
    /// Teinte la plus présente parmi les pixels colorés.
    static func main(_ image: NSImage?) -> Color? {
        guard let i = image?.fitted(16).cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        let n = 32
        var px = [UInt8](repeating: 0, count: n * n * 4)
        guard let c = CGContext(data: &px, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        c.draw(i, in: CGRect(x: 0, y: 0, width: n, height: n))
        var bins = [(w: Double, r: Double, g: Double, b: Double)](repeating: (0, 0, 0, 0), count: 12)
        for k in stride(from: 0, to: px.count, by: 4) where px[k + 3] > 200 {
            let r = Double(px[k]) / 255, g = Double(px[k + 1]) / 255, b = Double(px[k + 2]) / 255, hi = max(r, g, b), lo = min(r, g, b)
            guard hi - lo > 0.12 else { continue }
            let h = hi == r ? (g - b) / (hi - lo) : hi == g ? 2 + (b - r) / (hi - lo) : 4 + (r - g) / (hi - lo), j = Int((h + 6).truncatingRemainder(dividingBy: 6) * 2) % 12, w = hi - lo
            bins[j].w += w; bins[j].r += r * w; bins[j].g += g * w; bins[j].b += b * w
        }
        guard let m = bins.max(by: { $0.w < $1.w }), m.w > 0 else { return nil }
        return Color(red: m.r / m.w, green: m.g / m.w, blue: m.b / m.w)
    }
}

// MARK: - Fond du dock

struct DockBack: View {
    @ObservedObject var hover: DockHover
    var layout: DockLayout
    var hovered: Int?
    var edge: Edge
    var cuts: [CGFloat]              // milieux des séparateurs, pour les îlots
    private var style: Style { Style.now }
    private var tint: Double { Prefs.shared.tint }

    var body: some View {
        let h = layout.height, top = LiquidBar.headroom
        ZStack(alignment: .bottomLeading) {
            switch style.bar {
            case .glass, .neon:
                let s = LiquidBar(x: hovered.map(layout.center) ?? min(hover.mouse, layout.length), bump: hovered == nil ? 0 : min(36, layout.icon * 0.5 * hover.amp * min(1, layout.boost / 0.62)), corner: Prefs.shared.radius)
                Color.clear.frame(width: layout.length, height: h + top).background { fill(s) }.bulleGlass(s, tint: tint).overlay { glare(s) }
            case .wide:
                let s = Rectangle()
                Color.clear.frame(width: hover.length + 40, height: h + DockLayout.bottom).background { fill(s) }.bulleGlass(s, tint: tint).overlay { glare(s) }
                    .offset(x: -(hover.length + 40 - layout.length) / 2 - layout.offset, y: DockLayout.bottom)
            case .islands:
                ForEach(Array(pieces.enumerated()), id: \.offset) { _, r in
                    let s = RoundedRectangle(cornerRadius: min(Prefs.shared.radius, h / 2), style: .continuous)
                    Color.clear.frame(width: max(0, r.upperBound - r.lowerBound), height: h).background { fill(s) }.bulleGlass(s, tint: tint).offset(x: r.lowerBound)
                }
            case .shelf:
                RoundedRectangle(cornerRadius: 5).fill(LinearGradient(colors: [Look.ink.opacity(0.32), Look.ink.opacity(0.12)], startPoint: .top, endPoint: .bottom)).frame(
                    width: layout.length, height: h * 0.34
                ).overlay(alignment: .top) { Rectangle().fill(Look.ink.opacity(0.5)).frame(height: 1) }
            case .bare: Color.clear.frame(width: layout.length, height: h)
            case .pixel:
                Rectangle().fill(Look.light ? Color(white: 0.85) : Color(white: 0.12)).frame(width: layout.length, height: h).overlay { Rectangle().strokeBorder(Look.ink.opacity(0.9), lineWidth: 3) }
            case .paper:
                RoundedRectangle(cornerRadius: min(Prefs.shared.radius, 16)).fill(Color(red: 0.97, green: 0.95, blue: 0.9)).frame(width: layout.length, height: h).shadow(color: .black.opacity(0.28), radius: 9, y: 4)
            }
            if style.season > 0 { season.frame(width: layout.length, height: h, alignment: .top).allowsHitTesting(false) }
        }
        .frame(width: layout.length, height: h + top, alignment: .bottomLeading)
    }

    @ViewBuilder private func fill<S: Shape>(_ s: S) -> some View {
        if let i = style.background { Image(nsImage: i).resizable().scaledToFill().clipShape(s).opacity(0.75) }
        if !style.gradient.isEmpty { s.fill(LinearGradient(colors: style.gradient, startPoint: .leading, endPoint: .trailing).opacity(0.4)) }
    }
    @ViewBuilder private func glare<S: Shape>(_ s: S) -> some View {
        if style.glare, hover.amp > 0 {
            s.fill(RadialGradient(colors: [.white.opacity(0.35), .clear], center: UnitPoint(x: (hover.mouse + layout.offset) / max(layout.length, 1), y: 0.7), startRadius: 0, endRadius: 150))
                .blendMode(.plusLighter).allowsHitTesting(false)
        }
    }
    private var pieces: [ClosedRange<CGFloat>] {
        var x: CGFloat = 0, out: [ClosedRange<CGFloat>] = []
        let state = style.left ? layout.status + DockLayout.padH : layout.length - layout.status - DockLayout.padH
        for c in (cuts + [state]).sorted() where c > x + 20 && c < layout.length - 20 { out.append(x...max(x, c - 5)); x = c + 5 }
        out.append(x...max(x, layout.length))
        return out
    }
    private var season: some View {
        let set = [["❄️", "☃️", "❄️"], ["🍂", "🍁", "🍄"], ["🌸", "🌷", "🌼"], ["🎃", "🕸️", "🦇"], ["🔴", "🟡", "🟢", "🔵"]][min(style.season, 5) - 1]
        return HStack {
            ForEach(0..<max(3, Int(layout.length / 110)), id: \.self) { i in
                Text(set[i % set.count]).font(.bulle(size: style.season == 5 ? 8 : 15)).offset(y: i % 2 == 0 ? -9 : -5); if i < max(3, Int(layout.length / 110)) - 1 { Spacer(minLength: 0) }
            }
        }.padding(.horizontal, 18).accessibilityHidden(true)
    }
}

/// Étincelles : une seule salve, puis plus rien à dessiner.
struct Sparks: View {
    var on: Bool
    @StateObject private var go = Box(false)
    var body: some View {
        ZStack { if on { ForEach(0..<8, id: \.self) { i in
            let a = Double(i) / 8 * 2 * .pi
            Circle().fill([Color.yellow, .orange, .white][i % 3]).frame(width: 5, height: 5).offset(x: go.v ? cos(a) * 42 : 0, y: go.v ? sin(a) * 42 - 10 : 0).opacity(go.v ? 0 : 1)
        } } }
        .allowsHitTesting(false).accessibilityHidden(true)
        .onChange(of: on) { _, n in if n, !Motion.reduced { go.v = false; withAnimation(.easeOut(duration: 0.7)) { go.v = true } } else { go.v = false } }
    }
}

// MARK: - Thèmes enregistrés, partagés, paquets d'icônes

struct SavedTheme: Codable, Equatable, Identifiable { var id = UUID(); var name = ""; var data = Data() }

final class Themes: Stored<SavedTheme> {
    static let shared = Themes("themes", like: SavedTheme())
    private static let keys = ["iconSize", "magnify", "tint", "gap", "radius", "shadow", "speed", "theme", "themeColor", "tintIcons", "iconColor"]
    static func snapshot() -> Data {
        let d = UserDefaults.standard
        var out: [String: Any] = [:]
        for k in keys { out[k] = d.object(forKey: k) }
        // Un chemin de fichier n'a pas de sens sur un autre Mac.
        for o in lookOptions.list where o.id != "look.background" { out["o." + o.id] = d.object(forKey: "o." + o.id) }
        return (try? PropertyListSerialization.data(fromPropertyList: out, format: .binary, options: 0)) ?? Data()
    }
    func save(_ name: String) { list.removeAll { $0.name == name }; list.append(SavedTheme(name: name, data: Self.snapshot())) }
    func saveAsk() { if let n = Ask.text("Nom du thème", "L'apparence actuelle du dock.", "Thème \(list.count + 1)") { save(n); Toast.show("paintpalette", "Thème enregistré", seconds: 2) } }

    /// Les réglages d'apparence seulement, chacun avec son type : un fichier étranger ne peut rien changer d'autre.
    func apply(_ t: SavedTheme) {
        guard let v = try? PropertyListSerialization.propertyList(from: t.data, format: nil) as? [String: Any] else { return }
        let p = Prefs.shared
        func n(_ k: String, _ s: Double, _ r: ClosedRange<Double>) -> Double { min(max(v[k] as? Double ?? s, r.lowerBound), r.upperBound) }
        func rgb(_ k: String) -> RGB { (v[k] as? Data).flatMap { try? JSONDecoder().decode(RGB.self, from: $0) } ?? RGB() }
        p.iconSize = n("iconSize", 50, 30...72); p.magnify = n("magnify", 0.62, 0...1); p.tint = n("tint", 0.2, 0...1); p.gap = n("gap", 8, 0...24); p.radius = n("radius", 28, 0...40)
        p.shadow = n("shadow", 0, 0...1); p.speed = n("speed", 1, 0.2...3)
        p.theme = ((v["theme"] as? Int) ?? (v["theme"] as? Data).flatMap { Int(String(decoding: $0, as: UTF8.self)) }).flatMap(Theme.init) ?? .dark
        p.themeColor = rgb("themeColor"); p.iconColor = rgb("iconColor"); p.tintIcons = v["tintIcons"] as? Bool ?? false
        for o in lookOptions.list where o.id != "look.background" {
            if let x = v["o." + o.id], type(of: x as AnyObject) == type(of: o.standard as AnyObject) || (x is NSNumber && o.standard is NSNumber) || (x is String && o.standard is String) {
                UserDefaults.standard.set(x, forKey: "o." + o.id)
            } else {
                UserDefaults.standard.removeObject(forKey: "o." + o.id)
            }
        }
        Opts.shared.forget(); Style.reload()
    }
    func share(_ t: SavedTheme) { if let u = AskMore.save("\(t.name).bulletheme") { try? PropertyListSerialization.data(fromPropertyList: ["themeBulle": 1, "nom": t.name, "valeurs": t.data], format: .binary, options: 0).write(to: u) } }
    func open() {
        guard let u = AskMore.files("Choisis un thème de Bulle", many: false).first else { return }
        guard let d = try? Data(contentsOf: u), let p = try? PropertyListSerialization.propertyList(from: d, format: nil) as? [String: Any], p["themeBulle"] != nil, let v = p["valeurs"] as? Data
        else { Toast.show("xmark.octagon", "Ce fichier n'est pas un thème de Bulle"); return }
        list.append(SavedTheme(name: p["nom"] as? String ?? "Thème", data: v))
    }

    /// Dossier d'images nommées comme les apps (« Safari.png ») ou leur identifiant (« com.apple.Safari.png »).
    static func importIcons() {
        guard let u = AskMore.folder("Dossier d'icônes : un fichier par app, nommé comme elle (Safari.png)") else { return }
        let files = (try? FileManager.default.contentsOfDirectory(at: u, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)) ?? []
        let byName = Dictionary(files.map { (LauncherModel.fold($0.deletingPathExtension().lastPathComponent), $0) }, uniquingKeysWith: { a, _ in a })
        var n = 0
        for a in DockModel.shared.full.flatMap({ $0.kind == .group ? $0.members : [$0] }) where a.kind == .app {
            if let f = byName[LauncherModel.fold(a.name)] ?? byName[LauncherModel.fold(a.id)], let i = NSImage(contentsOf: f) { DockModel.setIcon(a, i); n += 1 }
        }
        Toast.show("paintpalette", n == 0 ? "Aucun fichier ne porte le nom d'une app du dock" : "\(n) icône\(n > 1 ? "s" : "") changée\(n > 1 ? "s" : "")")
    }
}

/// Thèmes enregistrés, dans l'onglet Apparence.
struct ThemesSection: View {
    @ObservedObject private var t = Themes.shared
    var body: some View {
        Section("Thèmes enregistrés") {
            ForEach(t.list) { x in
                HStack {
                    Text(x.name); Spacer(); Button("Utiliser") { t.apply(x) }; Button("Partager…") { t.share(x) }
                    Button {
                        t.list.removeAll { $0.id == x.id }
                    } label: {
                        Image(systemName: "minus.circle")
                    }.buttonStyle(.plain).accessibilityLabel("Retirer")
                }
            }
            HStack {
                Button("Enregistrer l'apparence actuelle…") { t.saveAsk() }; Button("Ouvrir un thème…") { t.open() }; Button("Éditeur…") { ThemeEditor.show() }
                Button("Bibliothèque…") { ThemeLibrary.show() }; Button("Paquet d'icônes…") { Themes.importIcons() }
            }
        }
    }
}

// MARK: - Éléments près de l'heure

enum StatusPieces {
    /// Ordre d'origine. Les autres thèmes ajoutent les leurs, masqués tant qu'on ne les active pas.
    static let standard: [(id: String, name: String)] = [
        ("menus", "Menus de l'app"), ("buttons", "Boutons de l'app"), ("title", "App et document"), ("music", "Lecture"), ("agenda", "Prochain événement"), ("exam", "Examen"), ("weather", "Météo"), ("follow", "Programme suivi"),
        ("rate", "Débit"), ("wifi", "Wi-Fi"), ("sound", "Son"), ("battery", "Batterie"), ("clock", "Heure")
    ]
    static var order: [String] {
        let saved = (UserDefaults.standard.stringArray(forKey: "ordreEtat") ?? []).filter { s in standard.contains { $0.id == s } }
        return saved + standard.map(\.id).filter { !saved.contains($0) }
    }
    static func set(_ l: [String]) { UserDefaults.standard.set(l, forKey: "ordreEtat"); Style.reload() }
}
struct StatusOrderSection: View {
    @ObservedObject private var s = Style.shared
    var body: some View {
        Section("Ordre près de l'heure (glisse les lignes)") {
            List {
                ForEach(StatusPieces.order, id: \.self) { id in Label(tr(StatusPieces.standard.first { $0.id == id }?.name ?? id), systemImage: "line.3.horizontal") }.onMove { from, to in
                    var l = StatusPieces.order; l.move(fromOffsets: from, toOffset: to); StatusPieces.set(l)
                }
            }.frame(height: 270)
            Button("Ordre d'origine") { StatusPieces.set([]) }
        }
    }
}

var lookCommands: [Command] { [
    cmd("Enregistrer l'apparence comme thème…", "paintpalette", "theme style couleur") { Themes.shared.saveAsk() },
    cmd("Importer un paquet d'icônes…", "app.gift", "icones pack") { Themes.importIcons() },
] + Themes.shared.list.map { t in cmd("Thème « \(t.name) »", "paintpalette", "theme style") { Themes.shared.apply(t) } } }
