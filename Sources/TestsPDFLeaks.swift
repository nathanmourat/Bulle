#if DEBUG
import AppKit
import PDFKit

// Ce qu'une copie propre ou signée ne doit pas laisser passer : chemins du Mac, champs masqués, restes de photo, copies provisoires.

extension TestsPDF {
    static func leaks() {
        // Le nom du dossier est le secret : il ne doit se retrouver dans aucune copie.
        let top = FileManager.default.temporaryDirectory.appending(path: "bulle-fuites-\(UUID().uuidString)"),
            dir = top.appending(path: "Dossier medical")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: top) }
        photos(dir)
        links(dir)
        buried(dir)
        stops(dir)
        leftovers(top)
        lock(top)
        travels()
        Tests.same(PDFSignTab.mention(when, city: " "), Lang.french ? "Le 28 décembre 2026" : PDFSignTab.mention(when, city: ""), "mention sans ville")
        Tests.same(PDFSignTab.mention(when, city: "").contains("…"), false, "mention sans ville : pas de trou à remplir")
        if Lang.french { Tests.same(PDFSignTab.mention(when, city: "Saint-Denis"), "Fait à Saint-Denis, le 28 décembre 2026", "mention avec ville") }
        // Excel en français lit 1,100 comme 1,1 : mille fois moins.
        for (a, b) in [
            ("1,100", "1_100"), ("2,345", "2_345"), ("-1,234,567", "-1_234_567"), ("1,100 €", "1_100 €"), ("$1,234.50", "$1_234,50"), ("(1,100)", "(1_100)"),
            ("12,5", "12,5"), ("0,123", "0,123"), ("1,23", "1,23"), ("1,2345", "1,2345"), ("1 100", "1 100"), ("a1,100", "a1,100")
        ] { Tests.same(PDFTable.comma(a), b.replacingOccurrences(of: "_", with: "\u{202f}"), "milliers « \(a) »") }
        // Le même nombre s'écrit pareil dans l'atelier et dans la barre de sélection, avec la même espace fine.
        for (a, b) in [
            ("1,234.56", "1\u{202f}234,56"), ("-12,345,678.9", "-12\u{202f}345\u{202f}678,9"), ("$1,234.50", "$1\u{202f}234,50"), ("1 234.56", "1 234,56"),
            ("1\u{202f}234\u{202f}567.8", "1\u{202f}234\u{202f}567,8"), ("1'234.5", "1'234,5"), ("12.5", "12,5"), ("1.234,56", "1.234,56"),
            ("1.2.3", "1.2.3"), ("12 34.5", "12 34.5")
        ] {
            Tests.same(PDFTable.comma(a), b, "milliers dans un PDF « \(a) »")
            if a != "12 34.5" { Tests.same(TextNumbers.toComma(a), b, "milliers dans une sélection « \(a) »") }
        }
    }
    private static let when = Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 28, hour: 12))!

    /// Page avec un dessin, ses annotations et ses objets en plus, numérotés à partir de 7.
    static func trap(_ annots: String = "", page: String = "", root: String = "", image: (String, Data)? = nil, _ more: [(String, Data?)] = []) -> Data {
        let photo = image ?? ("/ColorSpace /DeviceGray /BitsPerComponent 8 /Width 1 /Height 1", Data([0]))
        return pdf(
            [
                ("<< /Type /Catalog /Pages 2 0 R \(root) >>", nil), ("<< /Type /Pages /Kids [3 0 R] /Count 1 >>", nil),
                (
                    "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 300 300] \(page) /Contents 4 0 R /Annots [\(annots)] "
                        + "/Resources << /Font << /F1 5 0 R >> /XObject << /Im0 6 0 R >> >> >>",
                    nil
                ),
                ("<< /Length # >>", Data("BT /F1 18 Tf 20 250 Td (vu) Tj ET q 120 0 0 90 20 120 cm /Im0 Do Q".utf8)),
                ("<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>", nil),
                ("<< /Type /XObject /Subtype /Image \(photo.0) /Length # >>", photo.1)
            ] + more)
    }
    private static func names(_ u: URL) -> [String] { ((try? HiddenData.look(u)) ?? []).map(\.name) }

    // MARK: Photos

    /// Photo avec un commentaire, un bloc d'appareil et une suite après sa fin.
    static func loaded() -> [UInt8] {
        let j = [UInt8](photo("public.jpeg", orientation: 1) ?? Data())
        func block(_ m: UInt8, _ s: String) -> [UInt8] { [0xFF, m, 0, UInt8(s.utf8.count + 2)] + Array(s.utf8) }
        return Array(j.prefix(2)) + block(0xFE, "COMSECRET de Nathalie") + block(0xEC, "APPSECRET") + j.dropFirst(2) + Array("SUITESECRET".utf8)
    }
    /// Points de la photo sortie du PDF.
    private static func dots(_ d: PDFDocument?, _ dir: URL) -> Data {
        let to = dir.appending(path: "sortie-\(UUID().uuidString)")
        guard let d, let f = try? PDFFigures.extract(d, to: to).files.first, let s = CGImageSourceCreateWithURL(f as CFURL, nil),
            let i = CGImageSourceCreateImageAtIndex(s, 0, nil)
        else { return Data() }
        return i.dataProvider?.data as Data? ?? Data()
    }
    private static func photos(_ dir: URL) {
        let secret = ["COMSECRET", "APPSECRET", "SUITESECRET", "EXIFSECRET", "ARTSECRET", "XMLSECRET", "UUIDSECRET"], size = "/Width 40 /Height 30"
        var all = [("jpg", "\(size) /ColorSpace /DeviceRGB /BitsPerComponent 8 /Filter /DCTDecode", Data(loaded()))]
        if let w = photo("public.jpeg-2000", orientation: 1).map({ [UInt8]($0) }), let at = Data(w).range(of: Data("jp2c".utf8))?.lowerBound {
            func box(_ k: String, _ s: String) -> [UInt8] { [0, 0, 0, UInt8(s.utf8.count + 8)] + Array(k.utf8) + Array(s.utf8) }
            // Une boîte posée après les points n'est possible que si la leur donne sa vraie longueur.
            let extra = box("xml ", "<a>XMLSECRET</a>") + box("uuid", "0123456789abcdefUUIDSECRET")
            all.append(("jp2", "\(size) /Filter /JPXDecode", Data(w[..<(at - 4)] + extra + w[(at - 4)...])))
        } else {
            Tests.same(true, false, "photo JPEG 2000 fabriquée")
        }
        for (n, about, d) in all {
            let u = dir.appending(path: "photo-\(n).pdf")
            try? trap(image: (about, d)).write(to: u)
            Tests.same(names(u).contains("Dans les photos"), true, "\(n) dans un PDF : restes annoncés")
            guard let c = try? HiddenData.clean(u), let after = try? Data(contentsOf: c.url) else { Tests.same(true, false, "\(n) nettoyé"); continue }
            Tests.same(has(inflated(after), secret), [], "\(n) dans un PDF : plus un mot")
            Tests.same(c.left, [], "\(n) dans un PDF : relu sans rien")
            Tests.same(dots(PDFDocument(data: after), dir) == dots(PDFDocument(url: u), dir), true, "\(n) dans un PDF : mêmes points")
            Tests.same(dots(PDFDocument(data: after), dir).isEmpty, false, "\(n) dans un PDF : photo encore lisible")
        }
        // Un simple commentaire suffit à être annoncé, même quand macOS ne le montre pas.
        let plain = [UInt8](photo("public.jpeg", orientation: 1) ?? Data()), bare = HiddenBytes.jpeg(plain, orientation: 1) ?? []
        Tests.same(HiddenBytes.extras(bare[...]).map { HiddenBytes.tells(bare[...], $0) }, false, "photo propre : rien à dire")
        let noted = Array(bare.prefix(2)) + [0xFF, 0xFE, 0, 5, 0x41, 0x42, 0x43] + bare.dropFirst(2), u = dir.appending(path: "mot.jpg")
        try? Data(noted).write(to: u)
        Tests.same(names(u), ["Autres notes"], "photo seule : commentaire annoncé")
        Tests.same((try? HiddenData.clean(u))?.left, [], "photo seule : relue sans rien")
        Tests.same(HiddenBytes.extras(Array("pas une photo du tout".utf8)[...]) == nil, true, "format inconnu : pas dit propre")
        technical(bare, dir)
        cut(plain, bare, dir)
    }
    /// Blocs que macOS ajoute à chaque JPEG qu'il enregistre, relevés sur une image convertie par sips : ils ne parlent que de l'image.
    private static func technical(_ bare: [UInt8], _ dir: URL) {
        func bytes(_ hex: String) -> [UInt8] { hex.split(separator: " ").compactMap { UInt8($0, radix: 16) } }
        func wrap(_ m: UInt8, _ b: [UInt8]) -> [UInt8] { [0xFF, m, UInt8((b.count + 2) >> 8), UInt8((b.count + 2) & 255)] + b }
        let small = Array("Exif\0\0".utf8)
            + bytes("4D 4D 0 2A 0 0 0 8 0 1 87 69 0 4 0 0 0 1 0 0 0 1A 0 0 0 0 0 3 A0 1 0 3 0 0 0 1 0 1 0 0 A0 2 0 4 0 0 0 1 0 0 0 28")
            + bytes("A0 3 0 4 0 0 0 1 0 0 0 1E 0 0 0 0")
        let sharp = Array("Exif\0\0".utf8)
            + bytes("4D 4D 0 2A 0 0 0 8 0 4 1 1A 0 5 0 0 0 1 0 0 0 3E 1 1B 0 5 0 0 0 1 0 0 0 46 1 28 0 3 0 0 0 1 0 2 0 0 87 69 0 4 0 0 0 1")
            + bytes("0 0 0 4E 0 0 0 0 0 0 1 2C 0 0 0 1 0 0 1 2C 0 0 0 1 0 3 A0 1 0 3 0 0 0 1 0 1 0 0 A0 2 0 4 0 0 0 1 0 0 0 28")
            + bytes("A0 3 0 4 0 0 0 1 0 0 0 1E 0 0 0 0")
        let phone = Array("Exif\0\0".utf8)
            + bytes("4D 4D 0 2A 0 0 0 8 0 5 1 12 0 3 0 0 0 1 0 1 0 0 1 1A 0 5 0 0 0 1 0 0 0 4A 1 1B 0 5 0 0 0 1 0 0 0 52 1 28 0 3 0 0 0 1 0 2 0 0")
            + bytes("87 69 0 4 0 0 0 1 0 0 0 5A 0 0 0 0 0 0 0 48 0 0 0 1 0 0 0 48 0 0 0 1 0 7 90 0 0 7 0 0 0 4 30 32 32 31 91 1 0 7 0 0 0 4 1 2 3 0")
            + bytes("A0 0 0 7 0 0 0 4 30 31 30 30 A0 1 0 3 0 0 0 1 0 1 0 0 A0 2 0 4 0 0 0 1 0 0 0 28 A0 3 0 4 0 0 0 1 0 0 0 1E")
            + bytes("A4 6 0 3 0 0 0 1 0 0 0 0 0 0 0 0")
        let shop = Array("Photoshop 3.0\0".utf8)
            + bytes("38 42 49 4D 4 4 0 0 0 0 0 0 38 42 49 4D 4 25 0 0 0 0 0 10 D4 1D 8C D9 8F 0 B2 4 E9 80 9 98 EC F8 42 7E")
        func with(_ i: Int, _ v: UInt8, _ b: [UInt8]) -> [UInt8] { var b = b; b[i] = v; return b }
        // Une étiquette inconnue, un reste dans une case à moitié vide, un renvoi vers une vignette, des octets en trop, l'empreinte d'une légende.
        let cases: [(String, [UInt8], Bool)] = [
            ("bloc Exif", wrap(0xE1, small), false), ("bloc Exif et résolution", wrap(0xE1, sharp), false), ("bloc Photoshop vide", wrap(0xED, shop), false),
            ("bloc d'une photo HEIC convertie", wrap(0xE1, phone), false), ("scène de nuit", wrap(0xE1, with(179, 3, phone)), true),
            ("les deux blocs", wrap(0xE1, small) + wrap(0xED, shop), false), ("étiquette inconnue", wrap(0xE1, with(35, 0x20, small)), true),
            ("reste dans une case", wrap(0xE1, with(44, 0x41, small)), true), ("vignette", wrap(0xE1, with(31, 0x08, small)), true),
            ("suite", wrap(0xE1, small + Array("SUITE".utf8)), true), ("coupé", wrap(0xE1, small.dropLast(6)), true),
            ("renvoi en boucle", wrap(0xE1, with(27, 0x08, small)), true), ("légende", wrap(0xED, with(41, 0xD5, shop)), true)
        ]
        for (n, b, told) in cases {
            let d = Array(bare.prefix(2)) + b + bare.dropFirst(2), u = dir.appending(path: "technique.jpg"), f = dir.appending(path: "technique.pdf")
            try? Data(d).write(to: u)
            try? trap(image: ("/Width 40 /Height 30 /ColorSpace /DeviceRGB /BitsPerComponent 8 /Filter /DCTDecode", Data(d))).write(to: f)
            Tests.same(names(u), told ? ["Autres notes"] : [], "photo de macOS, \(n)")
            Tests.same(names(f).contains("Dans les photos"), told, "photo de macOS dans un PDF, \(n)")
        }
    }
    /// Un fichier coupé est réenregistré par macOS, qui y remet ses blocs : la copie doit quand même être nue.
    private static func cut(_ plain: [UInt8], _ bare: [UInt8], _ dir: URL) {
        let turned = [UInt8](photo("public.jpeg", orientation: 6) ?? Data()), u = dir.appending(path: "coupe.jpg")
        for (n, d) in [("riche", plain), ("déjà propre", bare), ("tournée", turned)] {
            try? Data(d.dropLast(2)).write(to: u)
            guard let c = try? HiddenData.clean(u), let after = try? Data(contentsOf: c.url) else {
                Tests.same(true, false, "photo coupée \(n)")
                continue
            }
            Tests.same([c.left.isEmpty, c.again], [true, true], "photo coupée \(n) : copie propre, \(c.left.map(\.name))")
            Tests.same(has(after, ["Photoshop", "EXIFSECRET", "ARTSECRET"]), [], "photo coupée \(n) : aucun bloc ajouté")
            Tests.same(corners(after), corners(Data(d)), "photo coupée \(n) : sens et couleurs gardés")
        }
    }

    // MARK: Liens

    private static func links(_ dir: URL) {
        for (s, want) in [
            ("annexe.pdf", true), ("../a.pdf#page=2", true), ("file:///Users/x/a.pdf", true), ("run:a.pdf", true), ("https://exemple.fr/a.pdf", false),
            ("mailto:a@b.fr", false), ("tel:0102", false), ("#haut", false), ("C:\\Users\\moi\\a.docx", true), ("c:/Users/moi/a.docx", true),
            ("C:%5CUsers%5Cmoi", true), ("\\\\serveur\\partage\\a.docx", true), ("smb://serveur/partage/a", true), ("AFP://serveur/a", true),
            ("nfs://serveur/a", true), ("ftp://exemple.fr/a", false), ("doi:10.1000/182", false)
        ] { Tests.same(PDFInside.local(s), want, "lien vers un fichier « \(s) »") }
        func link(_ i: Int, _ a: String) -> String { "<< /Type /Annot /Subtype /Link /Rect [\(10 + 40 * i) 10 \(40 + 40 * i) 40] /A << \(a) >> >>" }
        let l = [
            "/S /URI /URI (annexe1.pdf)", "/S /GoToR /F (annexe2.pdf) /D [0 /Fit]", "/S /Launch /F (annexe3.pdf)",
            "/S /URI /URI (file:///Users/moi/CHEMINSECRET/a.docx)", "/S /URI /URI (https://exemple.fr/)", "/S /GoToR",
            "/S /URI /URI (C:\\\\Users\\\\moi\\\\WINSECRET 1\\\\a.docx)", "/S /URI /URI (C:/Users/moi/WINSECRET/b.docx)",
            "/S /URI /URI (smb://srv/WINSECRET/c)"
        ]
        let u = dir.appending(path: "liens.pdf"),
            button = "<< /Type /Annot /Subtype /Widget /FT /Btn /Ff 65536 /T (b) /F 4 /Rect [200 200 280 230] /A << /S /Launch /F (annexe4.pdf) >> >>"
        try? trap(l.enumerated().map { link($0, $1) }.joined(separator: " ") + " " + button).write(to: u)
        Tests.same(names(u).contains("Liens vers des fichiers"), true, "liens vers des fichiers annoncés")
        if let c = try? HiddenData.clean(u), let after = try? Data(contentsOf: c.url) {
            Tests.same(has(inflated(after), ["medical", "CHEMINSECRET", "WINSECRET", "file:", "annexe"]), [], "copie propre : aucun chemin")
            Tests.same(has(after, ["https://exemple.fr/"]).count, 1, "copie propre : lien web gardé")
            Tests.same(c.left, [], "copie propre des liens : relue sans rien")
        } else {
            Tests.same(true, false, "liens nettoyés")
        }
        // Copie signée ou numérotée : les liens restent ceux d'origine, sans le dossier où l'atelier travaille.
        let out = dir.appending(path: "numerote.pdf")
        for w in [PDFWork(pages: [PDFItem(source: 0)], number: true), PDFWork(pages: [PDFItem(source: 0, turn: 90)])] {
            do { try PDFPages.save(PDFPages.build(u, "", w), to: out) } catch { Tests.same(PDFTrouble.text(error), "", "liens numérotés") }
            let after = (try? Data(contentsOf: out)) ?? Data("medical".utf8)
            Tests.same(has(inflated(after), ["medical"]), [], "copie de l'atelier : aucun chemin")
            Tests.same(
                has(after, ["(annexe1.pdf)", "(annexe2.pdf)", "(annexe3.pdf)", "(annexe4.pdf)", "CHEMINSECRET"]).count, 5,
                "copie de l'atelier : liens d'origine")
        }
        let here = URL(fileURLWithPath: "/tmp/a b"), far = URL(string: "file:///tmp/a%20b//Users/x.pdf")!
        Tests.same(PDFPages.near(URL(string: "file:///tmp/a%20b/c%20d.pdf")!, here), "c%20d.pdf", "lien ramené à son nom")
        Tests.same(PDFPages.near(far, here), "file:///Users/x.pdf", "chemin complet rendu")
        Tests.same(PDFPages.near(URL(string: "file:///autre/c.pdf")!, here), "file:///autre/c.pdf", "autre dossier laissé")
    }

    // MARK: Ce qui ne se voit pas sur la page

    private static func buried(_ dir: URL) {
        let w = "/Type /Annot /Subtype /Widget /FT /Tx"
        let l = [
            "<< \(w) /T (cache) /F 2 /V (CHAMPSECRET) /Rect [10 10 90 30] >>", "<< \(w) /T (impression) /F 36 /V (PAPIERSECRET) /Rect [10 40 90 60] >>",
            "<< \(w) /T (dehors) /F 4 /V (DEHORSSECRET) /Rect [900 900 990 930] >>", "<< \(w) /T (rien) /F 4 /V (VIDESECRET) /Rect [0 0 0 0] >>",
            "<< \(w) /T (vu) /F 4 /V (visible) /DV (ANCIENSECRET) /TU (bulle) /Rect [100 10 190 30] >>",
            "<< /Type /Annot /Subtype /Text /F 2 /Rect [10 200 30 220] /Contents (NOTESECRET) >>",
            "<< /Type /Annot /Subtype /Highlight /F 4 /Rect [20 250 90 270] /QuadPoints [20 270 90 270 20 250 90 250] /Contents (remarque) >>"
        ]
        let u = dir.appending(path: "formulaire.pdf")
        try? trap(l.joined(separator: " "), page: "/PieceInfo << /Appli << /Private (LOGICIELSECRET) >> >>").write(to: u)
        let seen = names(u)
        Tests.same(
            ["Champs masqués", "Notes masquées", "Valeurs d'origine des champs", "Données d'un logiciel"].filter { !seen.contains($0) }, [],
            "formulaire : ce qui est masqué est annoncé, \(seen)")
        if let c = try? HiddenData.clean(u), let after = try? Data(contentsOf: c.url) {
            Tests.same(
                has(
                    inflated(after),
                    ["CHAMPSECRET", "PAPIERSECRET", "DEHORSSECRET", "VIDESECRET", "ANCIENSECRET", "NOTESECRET", "LOGICIELSECRET"]), [],
                "formulaire : plus rien de masqué")
            Tests.same(PDFDocument(data: after)?.page(at: 0)?.annotations.map(\.kind), ["Widget", "Highlight"], "formulaire : ce qui se voit reste")
            Tests.same(PDFDocument(data: after)?.page(at: 0)?.annotations.first?.widgetStringValue, "visible", "formulaire : valeur gardée")
            Tests.same(c.left, [], "formulaire : relu sans rien")
            Tests.same(c.notes, 2, "formulaire : remarque et bulle d'aide comptées")
        } else {
            Tests.same(true, false, "formulaire nettoyé")
        }
        // Page rognée : le texte coupé est toujours là, Bulle ne sait pas l'enlever, donc elle le dit.
        for (box, want) in [("/CropBox [0 200 300 300]", ["Partie rognée"]), ("/CropBox [10 100 290 290]", []), ("", [])] {
            let u = dir.appending(path: "rogne.pdf")
            try? trap(page: box).write(to: u)
            Tests.same((try? HiddenData.clean(u))?.left.map(\.name), want, "page rognée « \(box) »")
        }
        let veil = dir.appending(path: "calque.pdf")
        try? trap(root: "/OCProperties << /OCGs [7 0 R] /D << /OFF [7 0 R] >> >>", [("<< /Type /OCG /Name (Brouillon) >>", nil)]).write(to: veil)
        Tests.same(names(veil), ["Calques masqués"], "calque masqué annoncé")
    }

    // MARK: Arrêter, quitter

    private static func stops(_ dir: URL) {
        let u = dir.appending(path: "long.pdf"), to = dir.appending(path: "arrete.pdf")
        try? sheet().write(to: u)
        for stop in [1, 2] {
            var asked = 0, halted = false
            do {
                try PDFPages.save(PDFPages.build(u, "", PDFWork(pages: [PDFItem(source: 0)], number: true)), to: to) { asked += 1; return asked < stop }
            } catch { halted = error is PDFStop }
            Tests.same([halted, FileManager.default.fileExists(atPath: to.path)], [true, false], "écriture arrêtée au contrôle \(stop) : aucun fichier")
        }
    }

    /// Seules les copies de Bulle partent, et jamais celles d'une Bulle en marche.
    private static func leftovers(_ top: URL) {
        let was = Scratch.folder, dir = top.appending(path: "provisoire"), fm = FileManager.default
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        Scratch.folder = dir
        defer { Scratch.folder = was }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/true")
        try? p.run()
        p.waitUntilExit()
        let dead = p.processIdentifier, id = UUID().uuidString, mine = Scratch.Kind.allCases.map { Scratch.url($0, $0 == .studio ? ".pdf" : "") }
        let old = ["bulle-atelier-\(dead)-\(id).pdf", "bulle-pont-\(dead)-\(id)", "bulle-recu-\(dead)-\(id)", "bulle-copie-1-\(id)"]
        let others = [
            "bulle-atelier-notes.pdf", "bulle-pont-\(dead)", "bulle-film-\(dead)-\(id)", "copie de bulle-recu-\(dead)-\(id)", "bulle-recu-\(dead)-\(id).txt",
            "contrat.pdf"
        ]
        for n in old + others + mine.map(\.lastPathComponent) {
            if n.contains("-pont-") {
                try? fm.createDirectory(at: dir.appending(path: n), withIntermediateDirectories: true)
                try? Data("x".utf8).write(to: dir.appending(path: n + "/dossier.zip"))
            } else {
                try? Data("x".utf8).write(to: dir.appending(path: n))
            }
        }
        func left() -> [String] { ((try? fm.contentsOfDirectory(atPath: dir.path)) ?? []).sorted() }
        Tests.same(mine.map { Scratch.owner($0.lastPathComponent) }, mine.map { _ in getpid() }, "copies provisoires à notre numéro")
        Tests.same([Scratch.alive(getpid()), Scratch.alive(dead), Scratch.alive(1)], [true, false, false], "Bulle en marche reconnue")
        Scratch.sweep(dir)
        Tests.same(left(), (others + mine.map(\.lastPathComponent)).sorted(), "au démarrage : seuls les restes d'une Bulle arrêtée partent")
        let hooks = Hooks.onQuit
        Hooks.onQuit = []
        Scratch.start()
        Hooks.onQuit.forEach { $0() }
        Hooks.onQuit = hooks
        Tests.same(left(), others.sorted(), "en quittant : nos copies partent, rien d'autre")
    }

    // MARK: Touch ID

    /// Le verrou tient tant que la réponse n'est pas oui. Les réglages de l'essai vivent en mémoire, jamais dans les préférences.
    private static func lock(_ dir: URL) {
        let was = (SignatureBook.file, SignatureBook.gate, SignatureBook.setLock), d = UserDefaults.standard,
            old = d.volatileDomain(forName: UserDefaults.argumentDomain)
        func put(_ on: Bool) {
            d.setVolatileDomain(old.merging(["o.pdf.signLock": on]) { $1 }, forName: UserDefaults.argumentDomain)
            Opts.shared.forget()
        }
        defer {
            (SignatureBook.file, SignatureBook.gate, SignatureBook.setLock) = was
            d.setVolatileDomain(old, forName: UserDefaults.argumentDomain)
            Opts.shared.forget()
        }
        SignatureBook.file = dir.appending(path: "verrou.bulle")
        guard let s = Signature(strokes: [[.zero, CGPoint(x: 90, y: 30)]], pen: 2), SignatureBook.write(s) else {
            return Tests.same(true, false, "signature d'essai")
        }
        var asked: [String] = [], answer: ((Bool) -> Void)?, given = 0
        SignatureBook.gate = { why, then in asked.append(why); answer = then }
        // Comme Opts.set : la valeur change, puis le réglage prévient.
        SignatureBook.setLock = { put($0); SignatureBook.lockChanged() }
        func off() { put(false); SignatureBook.lockChanged() }
        put(true)
        off()
        Tests.same(opt("pdf.signLock"), true, "interrupteur coupé : protection enregistrée jusqu'à la réponse")
        Tests.same(asked, [tr("ne plus protéger ta signature")], "une seule question")
        off()
        Tests.same(asked.count, 1, "deuxième appui : pas de deuxième question")
        let no = answer
        SignatureBook.use { given += $0 == nil ? 0 : 1 }
        Tests.same([given, asked.count], [0, 2], "signature jamais rendue pendant la question")
        no?(false)
        Tests.same(opt("pdf.signLock"), true, "réponse non : protection gardée")
        off()
        answer?(true)
        Tests.same(opt("pdf.signLock"), false, "réponse oui : protection coupée")
        SignatureBook.use { given += $0 == nil ? 0 : 1 }
        Tests.same([given, asked.count], [1, 3], "sans protection, plus de question")
    }
    /// La protection voyage comme les autres réglages, mais seulement pour s'allumer. Dans un domaine à part, sans toucher aux vrais réglages.
    private static func travels() {
        let dom = "bulle.essai.verrou", key = "o.pdf.signLock"
        guard let d = UserDefaults(suiteName: dom) else { return Tests.same(true, false, "réglages d'essai") }
        defer { d.removePersistentDomain(forName: dom) }
        func trip(_ file: Any?, _ here: Bool?) -> [Bool] {
            d.removePersistentDomain(forName: dom)
            if let file { d.set(file, forKey: key) }
            d.set(200, forKey: "o.pdf.dpi")
            let sent = try? Prefs.pack(d, dom)
            d.removePersistentDomain(forName: dom)
            if let here { d.set(here, forKey: key) }
            guard let new = sent.flatMap(Prefs.unpack) else { return [] }
            Prefs.restore(new, d, dom)
            return [d.object(forKey: key) as? Bool ?? false, d.integer(forKey: "o.pdf.dpi") == 200]
        }
        for here in [nil, false, true] {
            Tests.same(trip(true, here), [true, true], "protection allumée dans le fichier, ici \(here.map { "\($0)" } ?? "absente")")
        }
        for file in [nil, false, 0, "non"] as [Any?] {
            Tests.same(trip(file, true), [true, true], "import sans la protection (\(file ?? "absente")) : elle reste")
            Tests.same(trip(file, nil), [false, true], "import sans la protection (\(file ?? "absente")) : rien n'est allumé")
        }
    }
}
#endif
