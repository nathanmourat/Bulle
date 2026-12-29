#if DEBUG
import AppKit
import CryptoKit
import PDFKit

// Suite des essais de l'atelier PDF : images, données cachées et signature.

extension TestsPDF {
    /// Couleurs aux quatre coins, telles qu'on voit l'image une fois redressée.
    static func corners(_ d: Data) -> String {
        // Sans lire d'abord les propriétés, macOS oublie le sens d'un PNG.
        guard let s = CGImageSourceCreateWithData(d as CFData, nil), CGImageSourceCopyPropertiesAtIndex(s, 0, nil) != nil,
            let i = CGImageSourceCreateThumbnailAtIndex(
                s, 0,
                [
                    kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                    kCGImageSourceThumbnailMaxPixelSize: 40
                ] as CFDictionary)
        else { return "illisible" }
        let r = NSBitmapImageRep(cgImage: i), w = r.pixelsWide, h = r.pixelsHigh
        return "\(w)x\(h) "
            + [(2, 2), (w - 3, 2), (2, h - 3), (w - 3, h - 3)].map { x, y in (r.colorAt(x: x, y: y)?.redComponent ?? 0) > 0.5 ? "R" : "B" }
            .joined()
    }
    static func has(_ d: Data, _ l: [String]) -> [String] { l.filter { d.range(of: Data($0.utf8)) != nil } }

    static func images(_ dir: URL) {
        guard let d = PDFDocument(data: sheet()) else { return Tests.same(true, false, "PDF d'essai") }
        let to = dir.appending(path: "images")
        guard let r = try? PDFFigures.extract(d, to: to) else { return Tests.same(true, false, "images extraites") }
        Tests.same(
            r.files.map(\.lastPathComponent).sorted(), ["Page 001 image 1.jpg", "Page 001 image 2.png"], "images sorties une seule fois : \(r)")
        Tests.same(
            r.files.first { $0.pathExtension == "jpg" }.flatMap { try? Data(contentsOf: $0) }, photo("public.jpeg", orientation: 1),
            "photo rendue octet pour octet")
        let p = r.files.first { $0.pathExtension == "png" }.flatMap { NSBitmapImageRep(data: (try? Data(contentsOf: $0)) ?? Data()) }
        Tests.same([p?.pixelsWide, p?.pixelsHigh], [10, 10], "image à palette")
        Tests.near(p?.colorAt(x: 1, y: 1).map { Double($0.redComponent) }, 1, 0.05, "palette : haut rouge")
        Tests.near(p?.colorAt(x: 1, y: 8).map { Double($0.greenComponent) }, 1, 0.3, "palette : bas vert")
        Tests.near(p?.colorAt(x: 8, y: 1).map { Double($0.alphaComponent) }, 0, 0.05, "transparence gardée")
    }

    static func hidden(_ dir: URL) {
        let secret = ["EXIFSECRET", "ARTSECRET", "SOFTSECRET", "MODELSECRET", "2026:03:12"]
        for (t, ext) in [("public.jpeg", "jpg"), ("public.png", "png"), ("public.tiff", "tiff"), ("public.heic", "heic")] {
            for o in [1, 6] {
                guard let d = photo(t, orientation: o) else { Tests.same(true, false, "\(ext) fabriqué"); continue }
                let u = dir.appending(path: "photo\(o).\(ext)")
                try? d.write(to: u)
                let seen = ((try? HiddenData.look(u)) ?? []).map(\.name)
                Tests.same(
                    ["Position", "Auteur", "Logiciel", "Date de prise de vue"].filter { !seen.contains($0) }, [], "\(ext) \(o) : données vues")
                do {
                    let c = try HiddenData.clean(u), after = try Data(contentsOf: c.url), a = CGImageSourceCreateWithData(d as CFData, nil)!,
                        b = CGImageSourceCreateWithData(after as CFData, nil)!
                    Tests.same(c.left, [], "\(ext) \(o) : relu sans rien")
                    Tests.same(has(after, secret), [], "\(ext) \(o) : plus un mot dans les octets")
                    Tests.same(c.again, false, "\(ext) \(o) : pas réenregistré")
                    Tests.same(corners(after), corners(d), "\(ext) \(o) : sens et couleurs gardés")
                    let x = CGImageSourceCreateImageAtIndex(a, 0, nil)!, y = CGImageSourceCreateImageAtIndex(b, 0, nil)!
                    Tests.same(y.dataProvider?.data as Data?, x.dataProvider?.data as Data?, "\(ext) \(o) : mêmes points")
                    Tests.same(y.colorSpace?.name, x.colorSpace?.name, "\(ext) \(o) : profil de couleur gardé")
                    Tests.same(try Data(contentsOf: u), d, "\(ext) \(o) : original intact")
                    Tests.same(c.url.lastPathComponent, "photo\(o) " + tr("propre") + ".\(ext)", "\(ext) \(o) : nom de la copie")
                } catch { Tests.same(PDFTrouble.text(error), "", "\(ext) \(o) nettoyé") }
            }
        }
        let w = HiddenBytes.webp(webp(), orientation: 1) ?? []
        Tests.same(has(Data(w), ["SECRETEXIF", "SECRETXMP", "EXIF", "XMP "]), [], "webp : notes parties")
        Tests.same([w.count, Int(w.count > 20 ? w[20] : 9)], [webp().count - 18 - 18, 0], "webp : longueur et drapeaux")
        Tests.same(Int(w.count > 8 ? w[4] : 0) + 8, w.count, "webp : taille écrite")
        // Une vidéo cachée après la fin de la photo part aussi ; un faux JPEG n'est pas touché.
        let tail = [UInt8](photo("public.jpeg", orientation: 1)!) + Array("VIDEOSECRET".utf8)
        Tests.same(HiddenBytes.jpeg(tail, orientation: 1).map { has(Data($0), ["VIDEOSECRET"]) }, [], "jpg : suite coupée")
        Tests.same(HiddenBytes.jpeg(Array(tail.prefix(200)), orientation: 1), nil, "jpg coupé refusé")
        Tests.same(HiddenBytes.crc(Array("IEND".utf8)), 0xAE42_6082, "somme de contrôle PNG")      // valeur de la norme PNG
        pdfNotes(dir)
    }
    private static func pdfNotes(_ dir: URL) {
        let u = dir.appending(path: "notes.pdf"),
            all = [
                "TITRESECRET", "NOMSECRET", "LOGICIELSECRET", "PRODSECRET", "XMPSECRET", "AUTEURSECRET", "PIECESECRETE", "piece.txt", "JSSECRET",
                "EXIFSECRET", "ARTSECRET", "MODELSECRET", "macOS Version"
            ]
        try? sheet().write(to: u)
        let seen = ((try? HiddenData.look(u)) ?? []).map(\.name)
        Tests.same(
            ["Titre", "Auteur", "Logiciel", "Notes XMP", "Auteur des annotations", "Fichiers joints", "Programmes", "Dans les photos"].filter {
                !seen.contains($0)
            }, [], "PDF : données vues")
        guard let c = try? HiddenData.clean(u), let after = try? Data(contentsOf: c.url), let d = PDFDocument(data: after) else {
            return Tests.same(true, false, "PDF nettoyé")
        }
        Tests.same(c.left, [], "PDF : relu sans rien")
        Tests.same(has(inflated(after), all), [], "PDF : plus un mot, même dans les flux")
        Tests.same(
            (0..<d.pageCount).map { clean(d.page(at: $0)) }, ["Page un ALPHA", "Page deux BETA", "Page trois GAMMA"], "PDF nettoyé : texte gardé")
        Tests.same(d.page(at: 0)?.annotations.map { $0.type ?? "" }, ["Link", "Link", "Text"], "PDF nettoyé : liens et note gardés")
        Tests.same(d.page(at: 0)?.annotations.last?.contents, "note visible", "PDF nettoyé : note lisible")
        Tests.same(
            (0..<2).map { d.outlineRoot?.child(at: $0)?.destination?.page.map { d.index(for: $0) } }, [0, 2], "PDF nettoyé : sommaire refait")
        Tests.same(
            PDFFigures.photos(d).count + (try! PDFFigures.extract(d, to: dir.appending(path: "x"))).files.count >= 2, true,
            "PDF nettoyé : photo encore lisible")
        Tests.same(HiddenData.handles(URL(fileURLWithPath: "/a.docx")), false, "autre format refusé")
        let shut = dir.appending(path: "clos.pdf")
        PDFDocument(url: u)?.write(to: shut, withOptions: [.userPasswordOption: "essai", .ownerPasswordOption: "maitre"])
        Tests.same((try? HiddenData.clean(shut)) == nil, true, "PDF protégé : refusé sans mot de passe")
        let under = ((try? HiddenData.look(shut, "maitre")) ?? []).map(\.name)
        // Le fichier d'essai est réécrit par macOS, qui peut en perdre une partie : on attend ce qui reste dans la même copie sans mot de passe.
        let open = dir.appending(path: "ouvert.pdf")
        PDFDocument(url: u)?.write(to: open)
        let left = ((try? HiddenData.look(open)) ?? []).map(\.name)
        Tests.same(left.contains("Fichiers joints"), true, "PDF réécrit : données encore là")
        Tests.same(["Notes XMP", "Fichiers joints", "Programmes"].filter { left.contains($0) && !under.contains($0) }, [], "PDF protégé : données vues avec le mot de passe")
        let bare = try? HiddenData.clean(shut, "maitre")
        Tests.same(bare.flatMap { PDFDocument(url: $0.url)?.isLocked }, false, "PDF protégé nettoyé : plus de mot de passe")
        Tests.same(bare?.left, [], "PDF protégé nettoyé : relu sans rien")
    }

    static func signature(_ dir: URL) {
        // Traits : cadrés, proportions gardées.
        let s = Signature(
            strokes: [[CGPoint(x: 100, y: 50), CGPoint(x: 300, y: 50)], [CGPoint(x: 100, y: 90), CGPoint(x: 300, y: 90)], []], pen: 2)
        Tests.near(s?.ratio, 44.0 / 204, 1e-9, "signature : proportions")
        Tests.near(s?.strokes.first?.first.map { Double($0.x) }, 2.0 / 204, 1e-9, "signature : marge d'un trait")
        Tests.same(Signature(strokes: [[CGPoint(x: 5, y: 5)]], pen: 2) == nil, true, "un point n'est pas une signature")
        Tests.same(Signature(strokes: [], pen: 2) == nil, true, "rien n'est pas une signature")
        // Photo : papier éclairé de côté, table sombre sur un bord, trait bleu en vague de hauteur connue.
        func paper(_ ink: Bool) -> CGImage {
            let w = 900, h = 500,
                c = CGContext(
                    data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                    bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
            for x in 0..<w { c.setFillColor(gray: 0.55 + 0.4 * Double(x) / Double(w), alpha: 1); c.fill(CGRect(x: x, y: 0, width: 1, height: h)) }
            c.setFillColor(CGColor(srgbRed: 0.2, green: 0.14, blue: 0.1, alpha: 1))
            c.fill(CGRect(x: 0, y: 0, width: w, height: 40))
            guard ink else { return c.makeImage()! }
            c.setStrokeColor(CGColor(srgbRed: 0.1, green: 0.15, blue: 0.5, alpha: 1))
            c.setLineWidth(7)
            c.setLineJoin(.round)
            c.move(to: CGPoint(x: 200, y: 250))
            for x in 201...700 { c.addLine(to: CGPoint(x: Double(x), y: 250 + 100 * sin(Double(x - 200) / 500 * 4 * .pi))) }
            c.strokePath()
            return c.makeImage()!
        }
        let p = Signature(photo: paper(true)), m = p?.mask.flatMap { NSBitmapImageRep(data: $0) }
        Tests.near(p?.ratio, 207.0 / 507, 0.03, "photo : signature cadrée")
        Tests.near(m.map { Double($0.pixelsWide) }, 513, 12, "photo : largeur du trait")
        if let m {
            var ink = 0
            for y in stride(from: 0, to: m.pixelsHigh, by: 2) {
                for x in stride(from: 0, to: m.pixelsWide, by: 2) where (m.colorAt(x: x, y: y)?.whiteComponent ?? 0) > 0.5 { ink += 4 }
            }
            // Longueur de la vague : intégrale de racine(1 + y'²) sur 500 points, calculée à part : 975,9 ; épaisseur 7.
            Tests.near(Double(ink), 975.9 * 7, 975.9 * 7 * 0.15, "photo : encre gardée, papier retiré")
            Tests.near(m.colorAt(x: m.pixelsWide / 2, y: 2).map { Double($0.whiteComponent) }, 0, 0.01, "photo : coin vide")
        }
        Tests.same(Signature(photo: paper(false)) == nil, true, "feuille vide refusée")
        // Coffre : chiffré, relu, illisible avec une autre clé. La clé vient de l'essai, jamais du trousseau.
        let was = SignatureBook.file, key = SignatureBook.key
        SignatureBook.file = dir.appending(path: "s.bulle")
        defer { SignatureBook.file = was; SignatureBook.key = key }
        SignatureBook.key = { SymmetricKey(data: Data(repeating: 1, count: 32)) }
        Tests.same(SignatureBook.write(s!), true, "signature écrite")
        Tests.same(SignatureBook.read(), s, "signature relue")
        Tests.same(
            has((try? Data(contentsOf: SignatureBook.file)) ?? Data("strokes".utf8), ["strokes", "ratio"]), [],
            "signature illisible sur le disque")
        SignatureBook.key = { SymmetricKey(data: Data(repeating: 2, count: 32)) }
        Tests.same(SignatureBook.read() == nil, true, "autre clé refusée")
        SignatureBook.key = { nil }
        Tests.same(SignatureBook.write(s!), false, "sans clé, rien d'écrit")
        // Posée sur une page couchée : dessinée où on l'a vue, mention lisible, champ figé, lien gardé.
        let u = dir.appending(path: "signe.pdf"), out = dir.appending(path: "signe2.pdf")
        try? sheet().write(to: u)
        let r = CGRect(x: 500, y: 60, width: 142, height: 142 * s!.ratio)
        for (page, turn, rect) in [
            (1, 90, r), (0, 0, CGRect(x: 380, y: 60, width: 142, height: r.height)), (2, 0, CGRect(x: 380, y: 60, width: 142, height: r.height))
        ] {
            let mark = PDFMark(rect: rect, rotation: turn, ink: s!, blue: true, note: "Fait à Saint-Denis, le 28 décembre 2026")
            guard let d = try? PDFPages.build(u, "", PDFWork(pages: [PDFItem(source: page, marks: [mark])])),
                (try? PDFPages.save(d, to: out)) != nil, let q = PDFDocument(url: out)?.page(at: 0)
            else { Tests.same(true, false, "page \(page + 1) signée"); continue }
            let l = PDFTable.words(q), f = l.first { $0.text == "Fait" }
            Tests.same(clean(q).contains("Fait à Saint-Denis, le 28 décembre 2026"), true, "page \(page + 1) : mention écrite : \(clean(q))")
            Tests.near(f.map { Double($0.rect.minX) }, Double(rect.minX), 3, "page \(page + 1) : mention à sa place")
            Tests.same((f?.rect.minY ?? 0) > rect.maxY, true, "page \(page + 1) : mention au-dessus")
            if let i = PDFPages.picture(q, side: 842) {
                // Encre bleue cherchée dans l'image de la page : elle doit remplir le cadre et rien d'autre.
                let b = NSBitmapImageRep(cgImage: i), k = CGFloat(i.width) / PDFPages.size(PDFPages.boxes(q).crop, q.rotation).width
                var box = CGRect.null
                for y in 0..<b.pixelsHigh {
                    for x in 0..<b.pixelsWide {
                        if let c = b.colorAt(x: x, y: y), c.blueComponent - c.redComponent > 0.25, c.blueComponent < 0.85,
                            CGFloat(b.pixelsHigh - y) / k < 200
                        {
                            box = box.union(CGRect(x: CGFloat(x) / k, y: CGFloat(b.pixelsHigh - 1 - y) / k, width: 1 / k, height: 1 / k))
                        }
                    }
                }
                Tests.near(Double(box.midX), Double(rect.midX), 3, "page \(page + 1) : signature centrée")
                Tests.near(Double(box.width), 142, 6, "page \(page + 1) : largeur de la signature")
                Tests.near(Double(box.midY), Double(rect.midY), 4, "page \(page + 1) : hauteur de la signature")
            }
            if page == 0 { Tests.same(q.annotations.map { $0.type ?? "" }, ["Link"], "notes figées, lien web gardé") }
        }
        // Notes figées sur les trois formes de page : l'image ne doit pas bouger d'un point, signature mise à part.
        if let d = PDFDocument(url: u) {
            for i in 0..<3 {
                let p = d.page(at: i)!, b = PDFPages.boxes(p).crop,
                    a = PDFAnnotation(
                        bounds: CGRect(x: b.minX + 200, y: b.minY + 300, width: 90, height: 40), forType: .square, withProperties: nil)
                a.color = .red
                a.interiorColor = .orange
                p.addAnnotation(a)
            }
            let noted = dir.appending(path: "note.pdf")
            d.write(to: noted)
            for i in 0..<3 {
                let mark = PDFMark(
                    rect: CGRect(x: 20, y: 20, width: 60, height: 60 * s!.ratio),
                    rotation: PDFPages.turned(PDFDocument(url: noted)!.page(at: i)!.rotation), ink: s!)
                try? PDFPages.save(
                    (try? PDFPages.build(noted, "", PDFWork(pages: (0..<3).map { PDFItem(source: $0, marks: $0 == i ? [mark] : []) })))
                        ?? PDFDocument(), to: out)
                let q = PDFDocument(url: out)?.page(at: i), x = PDFDocument(url: noted)!.page(at: i).flatMap { PDFPages.picture($0, side: 400) },
                    y = q.flatMap { PDFPages.picture($0, side: 400) }
                Tests.same(q?.annotations.filter { $0.type != "Link" }.count, 0, "page \(i + 1) : plus d'annotation à part")
                var gap = 0
                if let x, let y, x.width == y.width, x.height == y.height, let m = x.dataProvider?.data as Data?,
                    let n = y.dataProvider?.data as Data?
                {
                    for r in 0..<Int(Double(x.height) * 0.88) {
                        for c in 0..<x.width * 4 where abs(Int(m[r * x.bytesPerRow + c]) - Int(n[r * y.bytesPerRow + c])) > 60 { gap += 1 }
                    }
                } else {
                    gap = -1
                }
                Tests.same(gap >= 0 && gap < 60, true, "page \(i + 1) : note figée à sa place (\(gap) points changés)")
            }
        }
        let far = PDFMark(rect: CGRect(x: 580, y: -20, width: 100, height: 40), rotation: 0, ink: s!).inside(CGSize(width: 595, height: 842))
        Tests.same([far.rect.maxX <= 595, far.rect.minY >= 0], [true, true], "signature ramenée dans la page")
    }
}
#endif
