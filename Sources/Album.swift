#if DEBUG
import AppKit
import SwiftUI

/// Dessine les fenêtres de Bulle dans des images, sans rien montrer à l'écran : `Bulle --album dossier`.
/// Sert à relire l'affichage après un changement. Le verre de macOS n'est pas dessiné : un dégradé le remplace.
enum Album {
    static var folder: URL?
    private static var shots: [(name: String, image: NSImage)] = []

    /// Commandes dont la fenêtre peut s'ouvrir sans matériel ni autorisation.
        static var tools: [String] = [
            "Fiches de révision", "Formulaire", "Mes études", "Tableau périodique", "Constantes physiques", "Transformées de Laplace", "Diagramme de Bode", "Bilan thermique d'une pièce",
            "Circuit de chauffage", "Tableau de mesures", "Historique des calculs", "Mes textes et modèles", "Bibliothèque de captures", "Qualité de ma connexion", "Apps qui vident la batterie",
            "Coffre de notes", "Tâches et projets", "Diagramme de Gantt", "Ma journée", "Placer mes tâches…", "Éditeur de règles à blocs", "Règles prêtes à l'emploi", "Dépôts Git", "Serveurs locaux",
            "Bilan de la batterie", "Notes", "Chronomètre", "Écrans", "Couleurs prises", "Égaliseur", "Mode d'emploi de Bulle", "Accueil et autorisations", "Vérifier Bulle",
            "Historique des messages de Bulle", "Coût de chaque fonction", "Journal en direct", "Galerie de widgets", "Visite guidée de Bulle", "Vérifier un contraste", "Règles déclenchées",
            "Bilan du réseau", "Espaces de travail", "Éditeur de thème", "Bibliothèque de thèmes", "Créer un widget…", "Widgets partagés", "Images par contenu", "Enchaîner des actions",
            "Actions automatiques sur les copies", "Relier les copies de deux Mac…", "Fichiers à deux volets", "Règles de rangement", "Groupes d'onglets"
        ] + TestsSelection.panels + TestsPDF.panels + TestsPhone.panels + TestsEnergy.panels + TestsOral.panels + TestsCode.panels + TestsAudio.panels + TestsArrival.panels

    static func wait(_ s: Double) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }
    /// Reçoit les fenêtres à la place du dessin, pour les mesurer.
    static var probe: ((String, CGSize, AnyView) -> Void)?
    static func add(_ name: String, _ size: CGSize, _ v: some View, seconds: Double = 0.25) {
        if let probe { probe(name, size, AnyView(v)); return }
            let h = NSHostingView(
                rootView: ZStack {
                    LinearGradient(colors: [Color(red: 0.16, green: 0.2, blue: 0.27), Color(red: 0.1, green: 0.12, blue: 0.17)], startPoint: .top, endPoint: .bottom); v
                }.frame(width: size.width, height: size.height))
        let w = NSWindow(contentRect: NSRect(x: -30000, y: -30000, width: size.width, height: size.height), styleMask: .borderless, backing: .buffered, defer: false)
        w.isReleasedWhenClosed = false; h.sizingOptions = []; w.contentView = h
        h.layoutSubtreeIfNeeded(); wait(seconds); h.layoutSubtreeIfNeeded()
        guard let r = h.bitmapImageRepForCachingDisplay(in: h.bounds) else { return }
        h.cacheDisplay(in: h.bounds, to: r)
        let i = NSImage(size: size); i.addRepresentation(r); shots.append((name, i)); w.contentView = nil
    }
    /// Range les images par planches.
    static func sheet(_ file: String, columns: Int, cell: CGSize) {
        let rows = (shots.count + columns - 1) / columns, size = CGSize(width: CGFloat(columns) * cell.width, height: CGFloat(rows) * (cell.height + 16))
            guard rows > 0, let folder,
                let r = NSBitmapImageRep(
                    bitmapDataPlanes: nil, pixelsWide: Int(size.width), pixelsHigh: Int(size.height), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                    bytesPerRow: 0, bitsPerPixel: 0)
            else { return }
        NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: r); NSGraphicsContext.current?.imageInterpolation = .high
        NSColor.white.setFill(); NSRect(origin: .zero, size: size).fill()
        for (k, s) in shots.enumerated() {
            let x = CGFloat(k % columns) * cell.width, y = size.height - CGFloat(k / columns + 1) * (cell.height + 16), z = min((cell.width - 8) / s.image.size.width, cell.height / s.image.size.height, 1)
            s.image.draw(in: NSRect(x: x + 4, y: y + cell.height - s.image.size.height * z, width: s.image.size.width * z, height: s.image.size.height * z))
            (s.name as NSString).draw(at: NSPoint(x: x + 4, y: y + cell.height), withAttributes: [.font: NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor.black])
        }
        NSGraphicsContext.restoreGraphicsState()
        try? r.representation(using: .png, properties: [:])?.write(to: folder.appending(path: file)); shots = []
    }
    private static func sheetOne(_ file: String) {
        guard let folder, let i = shots.popLast()?.image, let r = i.representations.first as? NSBitmapImageRep else { return }
        try? r.representation(using: .png, properties: [:])?.write(to: folder.appending(path: file))
    }
    /// Le dock avec des apps de macOS : une image, et l'animation de la loupe.
    private static func dock() {
        let m = DockModel(), h = DockHover(), size = CGSize(width: 900, height: 170)
            m.apps = [
                "/System/Applications/Calendar.app", "/System/Applications/Mail.app", "/System/Applications/Notes.app", "/System/Applications/Photos.app", "/System/Applications/Music.app",
                "/System/Applications/Maps.app", "/System/Applications/Calculator.app", "/System/Applications/System Settings.app"
            ].enumerated().map { i, p in
            DockApp(id: p, path: p, name: FileManager.default.displayName(atPath: p).replacingOccurrences(of: ".app", with: ""), icon: NSWorkspace.shared.icon(forFile: p), pinned: true, running: i % 3 == 0) }
        h.length = size.width
            let v = NSHostingView(
                rootView: ZStack {
                    LinearGradient(colors: [Color(red: 0.25, green: 0.42, blue: 0.62), Color(red: 0.55, green: 0.38, blue: 0.55)], startPoint: .topLeading, endPoint: .bottomTrailing)
                    DockView(model: m, hover: h, edge: .bottom, onLauncher: {}, onStatus: { _ in }, onFolder: { _ in })
                }.frame(width: size.width, height: size.height))
        let w = NSWindow(contentRect: NSRect(origin: CGPoint(x: -30000, y: -30000), size: size), styleMask: .borderless, backing: .buffered, defer: false)
        w.isReleasedWhenClosed = false; v.sizingOptions = []; w.contentView = v; wait(0.8)
        func shot() -> NSBitmapImageRep? { v.layoutSubtreeIfNeeded(); guard let r = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { return nil }; v.cacheDisplay(in: v.bounds, to: r); return r }
        guard let folder, let d = CGImageDestinationCreateWithURL(folder.appending(path: "dock.gif") as CFURL, "com.compuserve.gif" as CFString, 60, nil) else { return }
        CGImageDestinationSetProperties(d, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary)
        let l = DockLayout(units: m.units, hover: h), full = l.baseLength
        for i in 0..<60 {
            let t = Double(i) / 60; h.mouse = full * (0.33 - 0.25 * cos(2 * .pi * t)); h.amp = min(1, sin(.pi * t) * 3); wait(0.03)
            guard let r = shot() else { continue }
            if i == 14 { try? r.representation(using: .png, properties: [:])?.write(to: folder.appending(path: "dock.png")) }
            let c = CGContext(data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
            c?.interpolationQuality = .high; if let g = r.cgImage { c?.draw(g, in: CGRect(origin: .zero, size: size)) }
            if let g = c?.makeImage() { CGImageDestinationAddImage(d, g, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: 0.05]] as CFDictionary) }
        }
        CGImageDestinationFinalize(d)
    }
    static func run(_ to: String) -> Never {
        let u = URL(fileURLWithPath: to); folder = u; NSApplication.shared.setActivationPolicy(.prohibited); Countdown.silent = true
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        let only = CommandLine.arguments.last ?? "", all = only == to
        if all || only == "bureau" {
            for t in Tile.all where !["commande", "dossier", "page"].contains(t.id) { add(t.id, t.size, TileView(kind: t.id, text: t.standard).foregroundStyle(.white).environment(\.colorScheme, .dark), seconds: 0.12) }
            sheet("bureau.png", columns: 6, cell: CGSize(width: 250, height: 190))
        }
        if all || only == "reglages" {
                for t in SettingsTab.main.map(\.0) + Opts.groups.filter({ !$0.list.isEmpty && $0.name != widgetOptions.name }).map({ SettingsTab.group($0.name) }) {
                    SettingsTab.shared.v = t; add("\(t)", CGSize(width: 900, height: 660), SettingsView().background(Color(nsColor: .windowBackgroundColor)), seconds: 0.3)
                }
            sheet("reglages.png", columns: 5, cell: CGSize(width: 400, height: 294))
        }
        if all || only == "outils" {
            for d in tools {
                guard let c = Deed.find(d) else { print("Commande inconnue : \(d)"); continue }
                let n = shots.count; c.run(); if shots.count == n { print("Sans fenêtre : \(d)") }
            }
            sheet("outils.png", columns: 5, cell: CGSize(width: 330, height: 290))
        }
        if only.hasPrefix("outils:") {          // « outils:Nom 1|Nom 2 » : seulement celles-là, en grand
            _ = tools
            for d in only.dropFirst(7).split(separator: "|") { Deed.find(String(d))?.run() }
            sheet("choix.png", columns: 2, cell: CGSize(width: 860, height: 640))
        }
        if all || only == "complement" { TestsCompanion.pictures() }
        if only == "maj" {
            Upgrade.shared.sample(nil); UpgradeView.show(); Upgrade.shared.sample("- La mise à jour s'installe depuis Bulle, en un clic\n- Les réglages restent en place\n- **Son** : sorties inutilisables masquées"); UpgradeView.show()
            sheet("maj.png", columns: 2, cell: CGSize(width: 440, height: 380))
        }
        if only == "vitrine" {                  // images du README, sans donnée personnelle
            dock()
            for (n, k) in [("widgets", ["horloge", "villes", "lune", "formule", "progression", "habitudes", "eau", "minuteur", "citation"])] {
                    add(
                        n, CGSize(width: 900, height: 470),
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 14), count: 3), spacing: 14) {
                            ForEach(k, id: \.self) { TileView(kind: $0, text: Tile.byID[$0]!.standard).padding(14).frame(height: 132).background(.white.opacity(0.1), in: .rect(cornerRadius: 22)) }
                        }.padding(20).foregroundStyle(.white).environment(\.colorScheme, .dark))
                    sheetOne("\(n).png")
            }
                for (d, f) in [
                    ("Diagramme de Bode", "bode"), ("Tableau périodique", "elements"), ("Circuit de chauffage", "chauffage"), ("Diagramme de Gantt", "projets"), ("Éditeur de règles à blocs", "regles")
                ] { Deed.find(d)?.run(); sheetOne(f + ".png") }
                LauncherModel.shared.shown = true; LauncherModel.shared.query = "230 V * 16 A en kW"
                add(
                    "calcul", CGSize(width: LauncherFrame.size.width + 40, height: LauncherFrame.size.height + 40), LauncherView().foregroundStyle(.white).environment(\.colorScheme, .dark),
                    seconds: 0.6)
                sheetOne("recherche.png")
            SettingsTab.shared.v = .group(lookOptions.name); add("reglages", CGSize(width: 900, height: 660), SettingsView().background(Color(nsColor: .windowBackgroundColor)), seconds: 0.4); sheetOne("reglages.png")
        }
        if all || only == "centre" {
            LauncherModel.shared.shown = true
                for p in [ControlModel.Page.main, .sound, .battery, .timers] {
                    ControlModel.shared.shown = false; ControlModel.shared.page = p; ControlModel.shared.shown = true
                    add("\(p)", ControlView.size, ControlView().foregroundStyle(.white).environment(\.colorScheme, .dark), seconds: 0.4)
                }
                for q in ["230 V * 16 A en kW", "conjuguer aller", "section 32 A 25 m 3 %", "emoji coeur"] {
                    LauncherModel.shared.query = q
                    add(q, CGSize(width: LauncherFrame.size.width + 40, height: LauncherFrame.size.height + 40), LauncherView().foregroundStyle(.white).environment(\.colorScheme, .dark), seconds: 0.5)
                }
            sheet("centre.png", columns: 4, cell: CGSize(width: 400, height: 520))
        }
        exit(0)
    }
}
#endif
