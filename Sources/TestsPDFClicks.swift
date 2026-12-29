#if DEBUG
import AppKit
import PDFKit
import SwiftUI

// Parcours de l'atelier PDF dans les vraies fenêtres, avec des fichiers fabriqués dans un dossier jetable.

extension TestsPDF {
    // MARK: Fenêtres

    static func clicks() {
        let dir = FileManager.default.temporaryDirectory.appending(path: "clics-pdf-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let u = dir.appending(path: "cours.pdf")
        try? sheet().write(to: u)
        let files = { ((try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []).sorted() }
        studio(u, files)
        table(dir, files)
        heavy(dir)
        if let w = Clicks.open("Ma signature") {
            Clicks.check(Clicks.find(w, "Aucune signature enregistrée pour l'instant.") != nil, "aucune signature au départ")
            if let p: SignaturePad.V = below(w.contentView) {
                drag(p, [CGPoint(x: 60, y: 80), CGPoint(x: 160, y: 140), CGPoint(x: 260, y: 60), CGPoint(x: 360, y: 120)])
            } else {
                Clicks.check(false, "cadre de signature")
            }
            shoot(w, "signature")
            Clicks.click(w, "Enregistrer ma signature")
            Clicks.check(SignatureBook.exists && SignatureBook.read()?.strokes.first?.count ?? 0 >= 4, "signature tracée et enregistrée")
            Clicks.check(Clicks.find(w, "Signature enregistrée") != nil, "signature montrée")
            w.close()
        }
        PDFStudio.show(u, tab: .sign)
        Clicks.pump(0.4)
        if let w = NSApp.windows.first(where: { $0.title == tr("Atelier PDF") && $0.isVisible }), let s = PDFStudio.current {
            Clicks.check(Clicks.until { Clicks.find(w, "Poser en bas à droite", role: "AXButton") != nil }, "signature prête à poser")
            Clicks.pump(0.5)
            Clicks.click(w, "Ajouter une mention")
            Clicks.click(w, "Poser en bas à droite")
            Clicks.check(
                s.pages[0].marks.count == 1 && s.pages[0].marks[0].note.contains("202"),
                "signature posée avec sa mention : \(s.pages[0].marks.map(\.note))")
            if let v: PDFCanvas.V = below(w.contentView) {
                let (r, k) = v.frame2
                tap(v, CGPoint(x: r.minX + 200 * k, y: r.minY + 500 * k))
                Clicks.check(
                    s.pages[0].marks.count == 2 && abs((s.pages[0].marks.last?.rect.midX ?? 0) - 200) < 3,
                    "signature posée d'un clic : \(s.pages[0].marks.map(\.rect))")
                drag(
                    v,
                    [
                        CGPoint(x: r.minX + 200 * k, y: r.minY + 500 * k), CGPoint(x: r.minX + 230 * k, y: r.minY + 520 * k),
                        CGPoint(x: r.minX + 260 * k, y: r.minY + 540 * k)
                    ])
                Clicks.check(
                    abs((s.pages[0].marks.last?.rect.midX ?? 0) - 260) < 3 && abs((s.pages[0].marks.last?.rect.midY ?? 0) - 540) < 3,
                    "signature glissée : \(s.pages[0].marks.map(\.rect))")
            } else {
                Clicks.check(false, "page à signer")
            }
            shoot(w, "signer")
            Clicks.click(w, "Retirer la signature")
            Clicks.check(s.pages[0].marks.count == 1, "signature retirée")
            Clicks.click(w, "Enregistrer une copie")
            Clicks.check(Clicks.until { files().contains("cours " + tr("signé") + ".pdf") && s.busy == nil }, "PDF signé écrit : \(files())")
            w.close()
        } else {
            Clicks.check(false, "atelier ouvert pour signer")
        }
        SignatureBook.erase()
        let shot = dir.appending(path: "photo.jpg")
        try? photo("public.jpeg", orientation: 6)?.write(to: shot)
        HiddenDataView.show([shot])
        Clicks.pump(0.4)
        if let w = NSApp.windows.first(where: { $0.title == tr("Retirer les données cachées") && $0.isVisible }) {
            Clicks.check(Clicks.until { Clicks.find(w, "Position") != nil }, "position GPS montrée")
            shoot(w, "cachees")
            Clicks.click(w, "Copie propre", role: "AXButton")
            Clicks.check(Clicks.until { files().contains("photo " + tr("propre") + ".jpg") }, "copie propre écrite : \(files())")
            w.close()
        } else {
            Clicks.check(false, "fenêtre des données cachées")
        }
    }
    /// Tourner, retirer, annuler, numéroter, extraire, enregistrer, puis lire un tableau.
    private static func studio(_ u: URL, _ files: @escaping () -> [String]) {
        guard let empty = Clicks.open("Atelier PDF"), let s = PDFStudio.current else { return }
        Clicks.check(Clicks.find(empty, "Glisse un PDF ici") != nil, "atelier vide")
        s.open(u)
        Clicks.check(Clicks.until { Clicks.find(empty, trWith("Page {1}", 3), role: "AXButton") != nil }, "trois pages montrées")
        let w = empty
        Clicks.click(w, trWith("Page {1}", 2), role: "AXButton")
        Clicks.click(w, "Tourner à droite")
        Clicks.check(s.pages.map(\.turn) == [0, 90, 0], "page 2 tournée : \(s.pages.map(\.turn))")
        Clicks.click(w, "Déplacer vers le début")
        Clicks.check(s.pages.map(\.source) == [1, 0, 2], "page 2 en tête : \(s.pages.map(\.source))")
        Clicks.click(w, "Retirer les pages choisies")
        Clicks.check(s.pages.map(\.source) == [0, 2], "page retirée")
        Clicks.click(w, "Annuler le dernier changement")
        Clicks.check(s.pages.map(\.source) == [1, 0, 2], "retrait annulé")
        shoot(w, "pages")
        s.drop(s.pages[2].id, before: s.pages[0].id)
        Clicks.check(s.pages.map(\.source) == [2, 1, 0], "page glissée en tête : \(s.pages.map(\.source))")
        Clicks.click(w, "Numéroter les pages")
        Clicks.click(w, "Enregistrer une copie")
        Clicks.check(Clicks.until { files().contains("cours " + tr("modifié") + ".pdf") && s.busy == nil }, "copie écrite : \(files())")
        Clicks.check(s.saved, "plus rien à enregistrer")
        let d = PDFDocument(url: u.deletingLastPathComponent().appending(path: "cours " + tr("modifié") + ".pdf"))
        Clicks.check((0..<(d?.pageCount ?? 0)).map { clean(d?.page(at: $0)).contains("\($0 + 1) / 3") } == [true, true, true], "copie numérotée")
        Clicks.field(w, 0, "1, 3")
        Clicks.click(w, "Extraire", role: "AXButton")
        Clicks.check(Clicks.until { files().contains("cours " + tr("extrait") + ".pdf") && s.busy == nil }, "extrait écrit : \(files())")
        s.tab = .take
        Clicks.pump(0.4)
        shoot(w, "extraire")
        Clicks.click(w, "Extraire les images")
        Clicks.check(Clicks.until { s.busy == nil && files().contains(trWith("Images de {1}", "cours")) }, "dossier d'images : \(files())")
        s.tab = .text
        Clicks.pump(0.3)
        shoot(w, "texte")
        Clicks.check(Clicks.find(w, "Lire les pages et enregistrer une copie", role: "AXButton") != nil, "onglet Texte")
        w.close()
        Clicks.check(PDFStudio.current?.work == nil, "copie de travail effacée")
    }
    /// Lire le tableau d'une page, le relire dans la fenêtre, l'enregistrer en CSV.
    private static func table(_ dir: URL, _ files: @escaping () -> [String]) {
        let u = dir.appending(path: "devis.pdf")
        try? quote().write(to: u)
        PDFStudio.show(u, tab: .take)
        Clicks.pump(0.3)
        guard let w = NSApp.windows.first(where: { $0.title == tr("Atelier PDF") && $0.isVisible }) else {
            return Clicks.check(false, "atelier pour un tableau")
        }
        Clicks.check(Clicks.until { Clicks.find(w, "Lire le tableau de cette page", role: "AXButton") != nil }, "onglet Extraire")
        Clicks.click(w, "Lire le tableau de cette page", role: "AXButton")
        _ = Clicks.until { NSApp.windows.contains { $0.title == tr("Tableau du PDF") && $0.isVisible } }
        guard let t = NSApp.windows.first(where: { $0.title == tr("Tableau du PDF") && $0.isVisible }) else {
            return Clicks.check(false, "tableau montré")
        }
        Clicks.pump(0.3)
        if ProcessInfo.processInfo.environment["BULLE_IMAGES"] != nil {
            // Le verre derrière un défilement se copie en blanc : la vue est redessinée sur un fond uni.
            let size = CGSize(width: 720, height: 480),
                view = PDFTableView(grid: rows, url: nil, page: 1).padding(16).foregroundStyle(.white).environment(\.colorScheme, .dark)
            let h = NSHostingView(
                rootView: ZStack {
                    Color(red: 0.14, green: 0.17, blue: 0.23); view
                }.frame(width: size.width, height: size.height))
            let x = Bench.window(h, size)
            shoot(x, "tableau")
            x.contentView = nil
        }
        Clicks.check(Clicks.find(t, "Panneau 400 W") != nil && Clicks.find(t, "129,90") != nil, "cases montrées")
        Clicks.click(t, "Enregistrer en CSV", role: "AXButton")
        let name = "devis " + trWith("tableau page {1}", 1) + ".csv"
        Clicks.check(Clicks.until { files().contains(name) }, "CSV écrit : \(files())")
        let s = (try? String(contentsOf: dir.appending(path: name), encoding: .utf8)) ?? ""
        Clicks.check(s.contains("\r\n\"Onduleur ; hybride\";1 249,00;1\r\n"), "CSV pour Excel : \(s.debugDescription)")
        // Presse-papiers privé : celui de l'utilisateur n'est jamais touché.
        let p = NSPasteboard(name: .init("bulle.essai.tableau.\(getpid())"))
        PDFTableView.copy(rows, p)
        Clicks.check(p.string(forType: .string)?.hasPrefix("Produit\tPrix HT\tQuantité\nPanneau 400 W\t129,90\t12") == true, "tableau à coller")
        p.releaseGlobally()
        t.close()
        w.close()
    }
    /// Cinq cents pages scannées passées une à une dans la grille : la mémoire doit rester bornée, puis être rendue.
    private static func heavy(_ dir: URL) {
        let u = dir.appending(path: "gros.pdf"), n = PDFDocument(), kinds = CommandLine.arguments.contains("--detail") ? 500 : 25
        // Des pages vraiment différentes : la même image répétée ne coûterait rien.
        let scans = (0..<kinds).compactMap { k in
            autoreleasepool { PDFDocument(data: scanned((0..<14).map { "Ligne \($0) de la feuille \(k) d'un long rapport" }))?.page(at: 0) }
        }
        for i in 0..<500 { n.insert(scans[i % scans.count].copy() as! PDFPage, at: i) }
        n.write(to: u)
        PDFStudio.show(u)
        Clicks.pump(0.3)
        guard let s = PDFStudio.current else { return Clicks.check(false, "atelier pour 500 pages") }
        Clicks.check(Clicks.until { s.pages.count == 500 }, "500 pages ouvertes")
        let before = Bench.megabytes
        var done = 0, most = 0.0, t = Date()
        for i in 0..<500 { s.thumbs?.get(i, side: 320) { _ in done += 1 } }
        Clicks.check(
            Clicks.until {
                most = max(most, Bench.megabytes); return done == 500
            }, "500 miniatures : \(done)")
        let slow = Date().timeIntervalSince(t)
        s.number = true
        halt(s, dir)
        t = Date()
        s.save(to: dir.appending(path: "gros2.pdf"))
        Clicks.check(
            Clicks.until { s.busy == nil } && PDFDocument(url: dir.appending(path: "gros2.pdf"))?.pageCount == 500, "500 pages numérotées")
        Clicks.check(most - before < 220, "mémoire de 500 pages : \(Int(most - before)) Mo de plus")
        if CommandLine.arguments.contains("--detail") {
            print("500 pages : miniatures \(Fmt.n(slow, 2)) s, écriture \(Fmt.n(Date().timeIntervalSince(t), 2)) s, \(Int(most - before)) Mo de plus")
            print("fichiers : \(Fmt.bytes(FileOps.size(u))), puis \(Fmt.bytes(FileOps.size(dir.appending(path: "gros2.pdf"))))")
        }
        ToolWindow.close("Atelier PDF")
        Clicks.pump(1)
        malloc_zone_pressure_relief(nil, 0)
        if CommandLine.arguments.contains("--detail") { print("après fermeture : \(Int(Bench.megabytes - before)) Mo de plus") }
    }
    /// « Arrêter » pendant l'écriture ou l'extraction : aucun fichier, et l'atelier le dit.
    private static func halt(_ s: PDFStudio, _ dir: URL) {
        let to = dir.appending(path: "arrete.pdf"), pictures = dir.appending(path: trWith("Images de {1}", "gros"))
        for (n, u, work) in [("écriture", to, { s.save(to: to) }), ("extraction", pictures, { s.images() })] {
            work()
            Clicks.pump(0.15)
            Clicks.check(s.busy != nil, "\(n) en cours")
            s.cancel()
            Clicks.check(s.busy?.name == tr("Arrêt en cours…"), "\(n) : arrêt montré")
            Clicks.check(Clicks.until { s.busy == nil }, "\(n) arrêtée")
            Clicks.check(!FileManager.default.fileExists(atPath: u.path), "\(n) arrêtée : aucun fichier")
            Clicks.check(!s.saved, "\(n) arrêtée : changements toujours à enregistrer")
            let say = Toast.shared.item?.text ?? "aucun message"
            Clicks.check(say.hasPrefix(tr("Arrêté, aucun fichier écrit")), "\(n) arrêtée : \(say)")
            Toast.dismiss()
        }
    }
    /// Image d'une fenêtre d'essai sur fond sombre, dans le dossier donné par BULLE_IMAGES, pour relire la mise en page.
    static func shoot(_ w: NSWindow, _ name: String) {
        guard let to = ProcessInfo.processInfo.environment["BULLE_IMAGES"], let v = w.contentView else { return }
        Clicks.pump(0.6)
        v.layoutSubtreeIfNeeded()
        guard let r = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { return }
        // L'image n'est pas vide au départ : sans ce fond, le texte clair pourrait tomber sur du blanc.
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: r)
        NSColor(srgbRed: 0.14, green: 0.17, blue: 0.23, alpha: 1).setFill()
        v.bounds.fill()
        NSGraphicsContext.restoreGraphicsState()
        v.cacheDisplay(in: v.bounds, to: r)
        guard let p = r.representation(using: .png, properties: [:]) else { return }
        try? p.write(to: URL(fileURLWithPath: to).appending(path: name + ".png"))
    }
    private static func below<T: NSView>(_ v: NSView?) -> T? {
        if let t = v as? T { return t }; for s in v?.subviews ?? [] { if let t: T = below(s) { return t } }; return nil
    }
    private static func event(_ t: NSEvent.EventType, _ v: NSView, _ p: CGPoint) -> NSEvent {
        NSEvent.mouseEvent(
            with: t, location: v.convert(p, to: nil), modifierFlags: [], timestamp: 0, windowNumber: v.window?.windowNumber ?? 0, context: nil,
            eventNumber: 0, clickCount: 1, pressure: 1)!
    }
    /// Gestes envoyés à la vue elle-même : rien ne passe par la vraie souris.
    private static func tap(_ v: NSView, _ p: CGPoint) {
        v.mouseDown(with: event(.leftMouseDown, v, p)); v.mouseUp(with: event(.leftMouseUp, v, p)); Clicks.pump(0.2)
    }
    private static func drag(_ v: NSView, _ l: [CGPoint]) {
        v.mouseDown(with: event(.leftMouseDown, v, l[0]))
        for p in l.dropFirst() { v.mouseDragged(with: event(.leftMouseDragged, v, p)); Clicks.pump(0.05) }
        v.mouseUp(with: event(.leftMouseUp, v, l[l.count - 1])); Clicks.pump(0.2)
    }
}
#endif
