#if DEBUG
import AppKit
import CryptoKit
import PDFKit
import SwiftUI

/// Essais du chantier. panels : commandes dont la fenêtre s'ouvre sans matériel ; weird : textes abîmés ; logic : calculs ; clicks : fenêtres.
enum TestsPDF {
    static let panels = ["Atelier PDF", "Ma signature", "Retirer les données cachées"]
    static var weird: [Weird.Target] {
        [
            Weird.Target(name: "pages", seeds: ["1-3, 7, 10-12", "5-", "-3", "12-1", "1;2;3"]) {
                if let l = try? PDFPages.ranges($0, count: 40) {
                    precondition(l.allSatisfy((0..<40).contains) && Set(l).count == l.count); _ = PDFPages.say(l)
                }
            },
            Weird.Target(name: "tableaux", seeds: ["Nom;Prix\nPomme;1,20", "a\tb\n1.5\t2", "=1+1;@x;\"q\""], share: 0.3) { s in
                let g = s.components(separatedBy: "\n").map { $0.components(separatedBy: ";").map(PDFTable.comma) }
                _ = PDFTable.csv(g)
                _ = PDFTable.tabs(g)
                let n = s.unicodeScalars.map { Double($0.value) }
                _ = PDFTable.grid(
                    s.split(separator: " ").enumerated().map { i, w in
                        PDFScan.Word(
                            text: String(w),
                            rect: CGRect(
                                x: n.isEmpty ? 0 : n[i % n.count] * 3, y: Double(i / 4) * 12, width: Double(w.count) * 5,
                                height: i % 9 == 8 ? .nan : 10))
                    }, whole: s.count % 2 == 0)
            },
            Weird.Target(name: "octetspdf", seeds: ["abc", "\u{1}\u{2}", "Exif", "mdatmeta", "RIFF"], share: 0.2) { s in
                for (k, f) in samples.enumerated() {
                    var d = f, h = UInt64(5381 + k)
                    for u in s.utf8 { h = h &* 33 &+ UInt64(u) }
                    var g = Weird.Dice(s: h)
                    for _ in 0..<Int.random(in: 1...6, using: &g) {
                        d[Int.random(in: 0..<min(d.count, 900), using: &g)] = UInt8.random(in: 0...255, using: &g)
                    }
                    if h % 3 == 0 { d = Array(d.prefix(Int.random(in: 0...d.count, using: &g))) }
                    _ = HiddenBytes.jpeg(d, orientation: 6)
                    _ = HiddenBytes.png(d, orientation: 1)
                    _ = HiddenBytes.webp(d, orientation: 3)
                    _ = HiddenBytes.heic(d)
                    var x = d
                    _ = HiddenBytes.blankInfo(&x)
                    _ = HiddenBytes.blankPhotos(&x)
                    // Une photo abîmée dont les restes sont effacés ne dit plus rien.
                    if let l = HiddenBytes.extras(d[...]) {
                        _ = HiddenBytes.tells(d[...], l)
                        for r in l { for i in r { d[i] = 0 } }
                        precondition(HiddenBytes.extras(d[...]).map { !HiddenBytes.tells(d[...], $0) } ?? true)
                    }
                }
            },
            Weird.Target(
                name: "lienspdf",
                seeds: ["annexe.pdf", "../a b.pdf#page=2", "file:///Users/x/a.pdf", "run:a.pdf", "https://a.fr/b", "#haut", "C:\\Users\\x", "smb://a/b"],
                share: 0.1
            ) { s in
                let t = s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "(", with: "\\(").replacingOccurrences(of: ")", with: "\\)")
                let dir = FileManager.default.temporaryDirectory.appending(path: "bulle-liens-\(getpid())"), u = dir.appending(path: "a.pdf")
                let l = ["/S /URI /URI (\(t))", "/S /Launch /F (\(t))", "/S /GoToR /F (\(t)) /D [0 /Fit]", "/S /GoToR /F \(s)", "/S \(s)"]
                try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                try? trap(l.map { "<< /Type /Annot /Subtype /Link /Rect [10 10 50 40] /A << \($0) >> >>" }.joined(separator: " ")).write(to: u)
                if let c = try? HiddenData.clean(u) { precondition(!c.left.contains { $0.name == "Liens vers des fichiers" }, "\(c.left)") }
                try? PDFPages.save(PDFPages.build(u, "", PDFWork(pages: [PDFItem(source: 0)], number: true)), to: dir.appending(path: "b.pdf"))
                if let x = URL(string: s) { _ = PDFPages.near(x, dir) }
                try? FileManager.default.removeItem(at: dir)
            },
            Weird.Target(
                name: "pdfabimes", seeds: ["/Width 40", "/Rotate 90", "[0 0 595 842]", "/Count 3", "/BitsPerComponent 8", "3 0 R"], share: 0.1
            ) { s in
                // Un nombre ou un morceau du PDF d'essai change ; les positions du fichier deviennent fausses et macOS le répare comme il peut.
                var h = UInt64(1469)
                for u in s.utf8 { h = h &* 33 &+ UInt64(u) }
                var g = Weird.Dice(s: h), d = [UInt8](whole)
                let
                    keys = [
                        "/Width ", "/Height ", "/Rotate ", "/MediaBox [", "/CropBox [", "/BitsPerComponent ", "/Indexed /DeviceRGB ", "/Count ",
                        "/Length "
                    ], k = Array(keys[Int.random(in: 0..<keys.count, using: &g)].utf8)
                if let r = Data(d).range(of: Data(k)) {
                    d.replaceSubrange(
                        r.upperBound..<min(d.count, r.upperBound + 2),
                        with: Array(["-9", "0", "99999999999", "1e9", "16", "7", "(a)", "null", s].randomElement(using: &g)!.utf8.prefix(40)))
                }
                for _ in 0..<Int.random(in: 0...3, using: &g) { d[Int.random(in: 0..<d.count, using: &g)] = UInt8.random(in: 0...255, using: &g) }
                guard let p = PDFDocument(data: Data(d)) else { return }
                for i in 0..<min(p.pageCount, 5) {
                    if let q = p.page(at: i) {
                        _ = PDFTable.grid(PDFTable.words(q), whole: true); _ = PDFPages.picture(q, side: 60); _ = PDFScan.needed(q)
                    }
                }
                _ = HiddenData.look(p)
                let dir = FileManager.default.temporaryDirectory.appending(path: "bulle-abime-\(getpid())")
                _ = try? PDFFigures.extract(p, to: dir)
                if h % 4 == 0, let ink = Signature(strokes: [[.zero, CGPoint(x: 90, y: 9)]], pen: 2) {
                    let u = dir.appending(path: "a.pdf")
                    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                    try? Data(d).write(to: u)
                    let l = (0..<p.pageCount).reversed().dropFirst(h % 8 == 0 ? 1 : 0).map {
                        PDFItem(
                            source: $0, turn: 90,
                            marks: [PDFMark(rect: CGRect(x: 9, y: 9, width: 90, height: 20), rotation: 0, ink: ink, note: "Fait")])
                    }
                    try? PDFPages.save(PDFPages.build(u, "", PDFWork(pages: l, number: true)), to: dir.appending(path: "b.pdf"))
                    _ = try? HiddenData.clean(u)
                }
                try? FileManager.default.removeItem(at: dir)
            }
        ]
    }
    private static let whole = sheet()
    /// Un vrai fichier de chaque format, abîmé ensuite octet par octet.
    private static let samples: [[UInt8]] =
        ["public.jpeg", "public.png", "public.heic"].compactMap { photo($0, orientation: 6).map { [UInt8]($0) } } + [webp(), [UInt8](sheet())]

    // MARK: Calculs

    static func logic() {
        let dir = FileManager.default.temporaryDirectory.appending(path: "bulle-pdf-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        ranges()
        pages(dir)
        tables(dir)
        scans(dir)
        images(dir)
        hidden(dir)
        signature(dir)
        leaks()
    }
    static func words(_ f: () throws -> [Int]) -> String {
        do { return try f().map { "\($0 + 1)" }.joined(separator: " ") } catch { return "refusé" }
    }
    static func clean(_ p: PDFPage?) -> String { (p?.string ?? "").split(whereSeparator: \.isWhitespace).joined(separator: " ") }

    private static func ranges() {
        for (s, want) in [
            ("1-3, 7, 10-12", "1 2 3 7 10 11 12"), ("5", "5"), ("10-", "10 11 12"), ("-2", "1 2"), ("3-1", "3 2 1"), ("2;2, 1-3", "2 1 3"),
            ("1–2", "1 2"), (" 4 - 5 ", "4 5"), ("", "refusé"), ("-", "refusé"),
            ("0", "refusé"), ("13", "refusé"), ("1-13", "refusé"), ("a", "refusé"), ("1-2-3", "refusé"), ("99999999999999999999", "refusé"),
            ("١", "refusé"), (",,", "refusé")
        ] {
            Tests.same(words { try PDFPages.ranges(s, count: 12) }, want, "plage « \(s) »")
        }
        Tests.same(PDFPages.say([0, 1, 2, 6, 9, 10]), "1-3, 7, 10-11", "plage écrite")
        // Coin bas gauche vu, pour une feuille 100 × 200 dont le cadre utile commence à (10, 20) : calculé à la main.
        let m = CGRect(x: 5, y: 5, width: 100, height: 200), c = CGRect(x: 15, y: 25, width: 60, height: 100)
        for (r, x, y) in [(0, 10.0, 20.0), (90, 70, 20), (180, 70, 120), (270, 10, 120), (-90, 10, 120), (450, 70, 20)] {
            let p = CGPoint.zero.applying(PDFPages.upright(media: m, crop: c, rotation: r))
            Tests.same([p.x, p.y], [x, y], "coin de page tournée de \(r)")
        }
        Tests.same(PDFPages.size(c, 90), CGSize(width: 100, height: 60), "taille d'une page couchée")
    }

    private static func pages(_ dir: URL) {
        let u = dir.appending(path: "essai.pdf"), out = dir.appending(path: "sortie.pdf"), raw = sheet()
        try? raw.write(to: u)
        func make(_ w: PDFWork) -> PDFDocument? {
            do { try PDFPages.save(PDFPages.build(u, "", w), to: out); return PDFDocument(url: out) } catch {
                print("  \(PDFTrouble.text(error))"); return nil
            }
        }
        // Ordre 3, 1, 2 et un quart de tour sur la première.
        var d = make(PDFWork(pages: [PDFItem(source: 2), PDFItem(source: 0, turn: 90), PDFItem(source: 1)]))
        Tests.same(
            (0..<(d?.pageCount ?? 0)).map { clean(d?.page(at: $0)) }, ["Page trois GAMMA", "Page un ALPHA", "Page deux BETA"],
            "pages réordonnées, texte gardé")
        Tests.same((0..<3).map { d?.page(at: $0)?.rotation }, [0, 90, 90], "rotation d'origine gardée, quart de tour ajouté")
        Tests.same(d?.page(at: 0)?.bounds(for: .cropBox).size, CGSize(width: 592, height: 772), "cadre de page gardé")
        let links = d?.page(at: 1)?.annotations.filter { $0.type == "Link" } ?? []
        Tests.same(links.compactMap { ($0.action as? PDFActionURL)?.url?.absoluteString }, ["https://exemple.fr/"], "lien web gardé")
        Tests.same(links.compactMap { $0.destination?.page }.compactMap { d?.index(for: $0) }, [0], "lien interne suit sa page")
        Tests.same(
            (0..<2).map { d?.outlineRoot?.child(at: $0)?.destination?.page.flatMap { d?.index(for: $0) } }, [1, 0], "sommaire suit ses pages")
        Tests.same(try? Data(contentsOf: u), raw, "original intact")
        // Page 3 retirée : son texte quitte le fichier, le lien vers elle aussi, le titre du sommaire vise une page gardée.
        d = make(PDFWork(pages: [PDFItem(source: 0), PDFItem(source: 1)]))
        Tests.same(d?.pageCount, 2, "page retirée")
        Tests.same(d?.page(at: 0)?.annotations.filter { $0.type == "Link" }.count, 1, "lien vers la page retirée parti")
        Tests.same(d?.outlineRoot?.child(at: 1)?.destination?.page.flatMap { d?.index(for: $0) }, 1, "titre vers la page gardée la plus proche")
        // Numéros : bas de la page telle qu'on la voit, sur les trois formes de page.
        d = make(PDFWork(pages: (0..<3).map { PDFItem(source: $0) }, number: true))
        for i in 0..<3 {
            guard let p = d?.page(at: i) else { Tests.same(true, false, "page numérotée \(i + 1)"); continue }
            let size = PDFPages.size(PDFPages.boxes(p).crop, p.rotation),
                w = PDFTable.words(p).filter { "\(i + 1)/3".contains($0.text) && $0.rect.midY < 40 },
                r = w.map(\.rect).reduce(CGRect.null) { $0.union($1) }
            Tests.same(clean(p).hasSuffix("\(i + 1) / 3") || clean(p).contains("\(i + 1) / 3"), true, "numéro \(i + 1) écrit : \(clean(p))")
            Tests.near(Double(r.midX), Double(size.width / 2), 3, "numéro \(i + 1) au centre")
            Tests.near(Double(r.midY), 18, 8, "numéro \(i + 1) en bas")
        }
        Tests.same(d?.page(at: 0)?.annotations.filter { $0.type == "Link" }.count, 2, "liens gardés sous les numéros")
        // Extraction dans l'ordre demandé.
        d = make(PDFWork(pages: [PDFItem(source: 1)]))
        Tests.same([clean(d?.page(at: 0)), "\(d?.pageCount ?? 0)"], ["Page deux BETA", "1"], "page extraite")
        Tests.same(
            (try? Data(contentsOf: out)).map { inflated($0).range(of: Data("GAMMA".utf8)) == nil } ?? false, true,
            "texte des autres pages absent du fichier extrait")
        for (w, n) in [
            (PDFWork(pages: []), "aucune page"), (PDFWork(pages: [PDFItem(source: 9)]), "page absente"),
            (PDFWork(pages: [PDFItem(source: 0), PDFItem(source: 0)]), "page en double")
        ] {
            Tests.same((try? PDFPages.build(u, "", w)) == nil, true, "refusé : \(n)")
        }
        // Fichiers impossibles : un message, jamais un plantage.
        func trouble(_ d: Data, _ key: String = "") -> PDFTrouble? {
            let x = dir.appending(path: "faux.pdf"); try? d.write(to: x)
            do { _ = try PDFPages.open(x, key); return nil } catch { return error as? PDFTrouble }
        }
        Tests.same(trouble(Data())?.say, tr("Ce fichier est vide."), "PDF vide")
        Tests.same(trouble(Data("bonjour".utf8)) != nil, true, "pas un PDF")
        Tests.same(trouble(raw.prefix(300)) != nil, true, "PDF coupé")
        Tests.same((try? PDFPages.open(dir.appending(path: "absent.pdf"))) == nil, true, "PDF absent")
        let shut = dir.appending(path: "clos.pdf")
        PDFDocument(url: u)?.write(to: shut, withOptions: [.userPasswordOption: "essai", .ownerPasswordOption: "maitre"])
        let locked = (try? Data(contentsOf: shut)) ?? Data()
        Tests.same(
            [trouble(locked)?.locked, trouble(locked, "faux")?.locked, trouble(locked, "maitre")?.locked], [true, true, nil],
            "mot de passe demandé")
        try? PDFPages.save(
            (try? PDFPages.build(shut, "maitre", PDFWork(pages: [PDFItem(source: 1), PDFItem(source: 0)]))) ?? PDFDocument(), to: out)
        Tests.same(PDFDocument(url: out)?.isLocked, true, "la copie d'un PDF protégé reste protégée")
        let bare = dir.appending(path: "limite.pdf")
        PDFDocument(url: u)?.write(
            to: bare, withOptions: [.userPasswordOption: "essai", .ownerPasswordOption: "maitre", .accessPermissionsOption: 0])
        Tests.same((try? PDFPages.build(bare, "essai", PDFWork(pages: [PDFItem(source: 1)]))) == nil, true, "droits de l'auteur respectés")
    }
    /// Contenu d'un PDF avec ses flux compressés ouverts, pour y chercher un mot.
    static func inflated(_ d: Data) -> Data {
        var out = d, at = d.startIndex
        while let s = d.range(of: Data("stream\n".utf8), in: at..<d.endIndex),
            let e = d.range(of: Data("endstream".utf8), in: s.upperBound..<d.endIndex)
        {
            // Sans l'en-tête zlib de deux octets, comme l'attend Apple.
            if let x = try? (d[min(s.upperBound + 2, e.lowerBound)..<e.lowerBound] as NSData).decompressed(using: .zlib) { out += x as Data }
            at = e.upperBound
        }
        return out
    }

    /// Colonne de texte à gauche, deux colonnes de nombres alignées à droite, une phrase au-dessus, une case vide, un titre à cheval.
    static let rows = [
        ["Produit", "Prix HT", "Quantité"], ["Panneau 400 W", "129,90", "12"], ["Onduleur ; hybride", "1 249,00", "1"],
        ["Câble \"rouge\"", "", "50"], ["Rail", "18,5", "24"]
    ]
    static func quote() -> Data {
        let out = NSMutableData()
        var box = CGRect(x: 0, y: 0, width: 595, height: 842)
        guard let to = CGDataConsumer(data: out), let c = CGContext(consumer: to, mediaBox: &box, nil) else { return Data() }
        func put(_ s: String, _ x: CGFloat, _ y: CGFloat, right: Bool = false) {
            let l = PDFPages.line(s, 11)
            c.textPosition = CGPoint(x: right ? x - CTLineGetTypographicBounds(l, nil, nil, nil) : x, y: y)
            CTLineDraw(l, c)
        }
        c.beginPDFPage(nil)
        put("Devis numéro 12 pour une petite maison, valable trois mois", 60, 780)
        put("Montants en euros", 300, 716)
        for (i, r) in rows.enumerated() {
            let y = 700 - CGFloat(i) * 18
            put(r[0], 60, y)
            put(r[1], 330, y, right: true)
            put(r[2], 460, y, right: true)
        }
        put("Merci de votre confiance.", 60, 500)
        c.endPDFPage()
        c.closePDF()
        return out as Data
    }

    private static func tables(_ dir: URL) {
        guard let d = PDFDocument(data: quote()), let p = d.page(at: 0) else { return Tests.same(true, false, "PDF de tableau") }
        let w = PDFTable.words(p),
            g = PDFTable.grid(w).filter { $0.first != "" || $0.dropFirst().contains { !$0.contains("Montants") && !$0.isEmpty } }
        Tests.same(g, rows, "tableau lu dans le PDF")
        let zone = CGRect(x: 40, y: 640, width: 450, height: 75), inside = w.filter { zone.contains(CGPoint(x: $0.rect.midX, y: $0.rect.midY)) }
        Tests.same(PDFTable.grid(inside, whole: true).first, rows[0], "zone entourée")
        p.rotation = 90
        if let t = d.dataRepresentation().flatMap(PDFDocument.init(data:)), let q = t.page(at: 0) {
            Tests.same(PDFTable.grid(PDFTable.words(q, turn: -90)).suffix(1).first, rows[4], "tableau d'une page tournée puis redressée")
        }
        Tests.same(PDFTable.grid([]), [], "aucun mot")
        Tests.same(PDFTable.grid([.init(text: "seul", rect: CGRect(x: 0, y: 0, width: 9, height: 9))]), [], "pas de tableau")
        Tests.same(
            PDFTable.csv([["a;b", "c\"d", "é"], ["=1+1", "-5", "-x"]]), "\u{feff}\"a;b\";\"c\"\"d\";é\r\n'=1+1;-5;'-x\r\n", "CSV pour Excel")
        Tests.same(PDFTable.tabs([["a\tb", "c\nd"], ["1", ""]]), "a b\tc d\n1\t", "tableau à coller")
        Tests.same(PDFTable.tabs([["1,234.5", "1,100"].map(PDFTable.comma)]), "1\u{202f}234,5\t1\u{202f}100", "milliers gardés au collage")
        for (a, b) in [
            ("1.5", "1,5"), ("1,234.50", "1\u{202f}234,50"), ("-0.25", "-0,25"), ("12.5 %", "12,5 %"), ("12.03.2026", "12.03.2026"), ("v1.2", "v1.2"),
            ("1,5", "1,5"), ("3", "3"), ("", "")
        ] { Tests.same(PDFTable.comma(a), b, "virgule « \(a) »") }
    }

    private static func scans(_ dir: URL) {
        let lines = ["Le rendement du panneau solaire", "Mesure faite en décembre"]
        for turned in [false, true] {
            let u = dir.appending(path: "scan\(turned).pdf"), out = dir.appending(path: "lu\(turned).pdf"), n = turned ? "couché" : "droit"
            try? scanned(lines, turned: turned).write(to: u)
            guard let d = try? PDFPages.open(u), let p = d.page(at: 0) else { Tests.same(true, false, "scan \(n) ouvert"); continue }
            Tests.same(PDFScan.needed(p), true, "scan \(n) sans texte")
            let t = Date()
            let read = PDFScan.read(p, turn: 0)
            if CommandLine.arguments.contains("--detail") { print("lecture d'une page : \(Fmt.n(Date().timeIntervalSince(t), 2)) s") }
            try? PDFPages.save((try? PDFPages.build(u, "", PDFWork(pages: [PDFItem(source: 0)], words: [0: read]))) ?? PDFDocument(), to: out)
            guard let e = PDFDocument(url: out), let q = e.page(at: 0) else { Tests.same(true, false, "scan \(n) écrit"); continue }
            if let to = ProcessInfo.processInfo.environment["BULLE_IMAGES"] {
                try? FileManager.default.copyItem(at: out, to: URL(fileURLWithPath: to).appending(path: "lu-\(n).pdf"))
            }
            Tests.same(clean(q), lines.joined(separator: " "), "scan \(n) : texte relu")
            Tests.same(PDFScan.needed(q), false, "scan \(n) : plus rien à lire")
            Tests.same(q.rotation, turned ? 90 : 0, "scan \(n) : rotation gardée")
            // Le mot est là où on le voit : même place que dans l'image de départ, écrite à 72 et 700 points.
            let first = PDFTable.words(q).first
            Tests.same(first?.text, "Le", "scan \(n) : premier mot")
            Tests.near(first.map { Double($0.rect.minX) }, 72, 4, "scan \(n) : place à gauche")
            Tests.near(first.map { Double($0.rect.midY) }, 706, 8, "scan \(n) : hauteur")
            Tests.same(e.findString("rendement", withOptions: []).count, 1, "scan \(n) : recherche")
            // Rien ne change à l'œil.
            let a = PDFPages.picture(p, side: 200, gray: true)?.dataProvider?.data as Data?,
                b = PDFPages.picture(q, side: 200, gray: true)?.dataProvider?.data as Data?
            let gap = zip(a ?? Data([255]), b ?? Data([0])).map { abs(Int($0) - Int($1)) }.max() ?? 255
            Tests.same(gap < 40, true, "scan \(n) : couche invisible (\(gap))")
        }
        let blank = NSMutableData()
        var box = CGRect(x: 0, y: 0, width: 300, height: 300)
        let c = CGContext(consumer: CGDataConsumer(data: blank)!, mediaBox: &box, nil)!
        c.beginPDFPage(nil)
        c.endPDFPage()
        c.closePDF()
        Tests.same(PDFDocument(data: blank as Data)?.page(at: 0).map(PDFScan.needed), false, "page blanche laissée")
    }
}
#endif
