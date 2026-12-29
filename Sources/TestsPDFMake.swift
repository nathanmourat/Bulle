#if DEBUG
import AppKit
import PDFKit

// Fichiers inventés pour les essais : PDF écrits à la main, scans, photos avec de fausses données cachées.

extension TestsPDF {
    /// PDF écrit à la main : objets numérotés à partir de 1, table des positions calculée.
    static func pdf(_ l: [(String, Data?)], info: Int? = nil) -> Data {
        var d = Data("%PDF-1.7\n".utf8), at: [Int] = []
        for (i, o) in l.enumerated() {
            at.append(d.count)
            d += Data("\(i + 1) 0 obj\n".utf8) + Data(o.0.replacingOccurrences(of: "#", with: "\(o.1?.count ?? 0)").utf8)
            if let s = o.1 { d += Data("\nstream\n".utf8) + s + Data("\nendstream".utf8) }
            d += Data("\nendobj\n".utf8)
        }
        let x = d.count
        d += Data("xref\n0 \(l.count + 1)\n0000000000 65535 f \n".utf8)
        for a in at { d += Data((String(format: "%010d", a) + " 00000 n \n").utf8) }
        return d + Data("trailer\n<< /Size \(l.count + 1) /Root 1 0 R\(info.map { " /Info \($0) 0 R" } ?? "") >>\nstartxref\n\(x)\n%%EOF\n".utf8)
    }
    private static func say(_ s: String) -> Data { Data("BT /F1 24 Tf \(s) Tj ET".utf8) }

    /// Trois pages de tailles, cadres et rotations différents, avec des liens, un sommaire et des données cachées partout.
    static func sheet() -> Data {
        let use = "/Parent 2 0 R /Resources << /Font << /F1 9 0 R >> /XObject << /Im1 10 0 R /Im2 11 0 R >> >>"
        let notes = [
            "<x:xmpmeta xmlns:x=\"adobe:ns:meta/\">", "<rdf:RDF xmlns:rdf=\"http://www.w3.org/1999/02/22-rdf-syntax-ns#\">",
            "<rdf:Description xmlns:dc=\"http://purl.org/dc/elements/1.1/\">",
            "<dc:creator>XMPSECRET</dc:creator></rdf:Description></rdf:RDF></x:xmpmeta>"
        ]
        let xmp = Data(notes.joined().utf8)
        let root = [
            "<< /Type /Catalog /Pages 2 0 R /Metadata 16 0 R /Outlines 20 0 R", "/Names << /EmbeddedFiles << /Names [(piece.txt) 17 0 R] >>",
            "/JavaScript << /Names [(x) 19 0 R] >> >> >>"
        ].joined(separator: " ")
        let palette = "<< /Type /XObject /Subtype /Image /Width 10 /Height 10 /ColorSpace [/Indexed /DeviceRGB 1 <FF000000FF00>]"
        return pdf(
            [
                (root, nil),
                ("<< /Type /Pages /Kids [3 0 R 4 0 R 5 0 R] /Count 3 >>", nil),
                ("<< /Type /Page /MediaBox [0 0 595 842] \(use) /Contents 6 0 R /Annots [13 0 R 14 0 R 15 0 R 23 0 R] >>", nil),
                ("<< /Type /Page /MediaBox [0 0 595 842] /Rotate 90 \(use) /Contents 7 0 R >>", nil),
                ("<< /Type /Page /MediaBox [100 50 712 842] /CropBox [110 60 702 832] \(use) /Contents 8 0 R >>", nil),
                (
                    "<< /Length # >>",
                    say("72 700 Td (Page un ALPHA)") + Data(" q 100 0 0 100 72 400 cm /Im1 Do Q q 60 0 0 60 300 400 cm /Im2 Do Q".utf8)
                ),
                ("<< /Length # >>", say("0 1 -1 0 300 100 Tm (Page deux BETA)")),
                ("<< /Length # >>", say("172 700 Td (Page trois GAMMA)") + Data(" q 100 0 0 100 172 400 cm /Im1 Do Q".utf8)),
                ("<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica /Encoding /WinAnsiEncoding >>", nil),
                (
                    "<< /Type /XObject /Subtype /Image /Width 40 /Height 30 /ColorSpace /DeviceRGB /BitsPerComponent 8 /Filter /DCTDecode /Length # >>",
                    photo("public.jpeg", orientation: 1)
                ),
                (
                    "\(palette) /BitsPerComponent 1 /SMask 12 0 R /Length # >>",
                    Data((0..<10).flatMap { $0 < 5 ? [UInt8(0), 0] : [255, 255] })
                ),
                (
                    "<< /Type /XObject /Subtype /Image /Width 10 /Height 10 /ColorSpace /DeviceGray /BitsPerComponent 8 /Length # >>",
                    Data((0..<100).map { $0 % 10 < 5 ? UInt8(255) : 0 })
                ),
                ("<< /Type /Annot /Subtype /Link /Rect [72 690 300 730] /Border [0 0 0] /Dest [5 0 R /XYZ 110 800 0] >>", nil),
                ("<< /Type /Annot /Subtype /Link /Rect [72 600 300 640] /Border [0 0 0] /A << /S /URI /URI (https://exemple.fr/) >> >>", nil),
                (
                    "<< /Type /Annot /Subtype /Text /Rect [400 700 420 720] /Contents (note visible) /T (AUTEURSECRET) /M (D:20200101000000) >>",
                    nil
                ),
                ("<< /Type /Metadata /Subtype /XML /Length # >>", xmp),
                ("<< /Type /Filespec /F (piece.txt) /UF (piece.txt) /EF << /F 18 0 R >> >>", nil),
                ("<< /Type /EmbeddedFile /Length # >>", Data("PIECESECRETE".utf8)),
                ("<< /S /JavaScript /JS (var JSSECRET = 1;) >>", nil),
                ("<< /Type /Outlines /First 21 0 R /Last 22 0 R /Count 2 >>", nil),
                ("<< /Title (Un) /Parent 20 0 R /Next 22 0 R /Dest [3 0 R /XYZ 0 842 0] >>", nil),
                ("<< /Title (Trois) /Parent 20 0 R /Prev 21 0 R /Dest [5 0 R /XYZ 110 800 0] >>", nil),
                ("<< /Type /Annot /Subtype /FileAttachment /Rect [450 700 470 720] /FS 17 0 R /T (AUTEURSECRET) >>", nil),
                (
                    "<< /Title (TITRESECRET) /Author (NOMSECRET) /Creator (LOGICIELSECRET) /Producer (PRODSECRET) /CreationDate (D:20200101000000) >>",
                    nil
                )
            ], info: 24)
    }
    /// Moitié haute rouge, moitié basse bleue, avec position GPS, auteur et logiciel inventés.
    static func photo(_ type: String, orientation: Int, w: Int = 40, h: Int = 30) -> Data? {
        guard
            let c = CGContext(
                data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.displayP3)!,
                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        else { return nil }
        c.setFillColor(CGColor(srgbRed: 0, green: 0, blue: 1, alpha: 1))
        c.fill(CGRect(x: 0, y: 0, width: w, height: h))
        c.setFillColor(CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 1))
        c.fill(CGRect(x: 0, y: h / 2, width: w, height: h - h / 2))
        let out = NSMutableData()
        guard let i = c.makeImage(), let d = CGImageDestinationCreateWithData(out, type as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(
            d, i,
            [
                kCGImagePropertyOrientation: orientation,
                kCGImagePropertyExifDictionary: [
                    kCGImagePropertyExifUserComment: "EXIFSECRET", kCGImagePropertyExifDateTimeOriginal: "2026:03:12 10:11:12"
                ],
                kCGImagePropertyGPSDictionary: [
                    kCGImagePropertyGPSLatitude: 20.9, kCGImagePropertyGPSLatitudeRef: "S", kCGImagePropertyGPSLongitude: 55.5,
                    kCGImagePropertyGPSLongitudeRef: "E"
                ],
                kCGImagePropertyTIFFDictionary: [
                    kCGImagePropertyTIFFArtist: "ARTSECRET", kCGImagePropertyTIFFSoftware: "SOFTSECRET", kCGImagePropertyTIFFModel: "MODELSECRET"
                ]
            ] as CFDictionary)
        return CGImageDestinationFinalize(d) ? out as Data : nil
    }
    /// Plus petite image WebP sans perte (un point), dans la forme étendue, suivie d'une note Exif et d'une note XMP.
    static func webp() -> [UInt8] {
        func chunk(_ n: String, _ b: [UInt8]) -> [UInt8] { Array(n.utf8) + [UInt8(b.count), 0, 0, 0] + b + (b.count % 2 == 1 ? [0] : []) }
        let body =
            Array("WEBP".utf8) + chunk("VP8X", [0x0C, 0, 0, 0, 0, 0, 0, 0, 0, 0])
            + chunk("VP8L", [0x2F, 0, 0, 0, 0, 0x07, 0x10, 0x11, 0x11, 0x88, 0x88, 0xFE, 0x07, 0])
            + chunk("EXIF", Array("SECRETEXIF".utf8)) + chunk("XMP ", Array("SECRETXMP".utf8))
        return Array("RIFF".utf8) + [UInt8(body.count), 0, 0, 0] + body
    }
    /// Page de texte dessinée en image, comme un scan. `turned` : la feuille est rangée couchée, avec /Rotate 90 pour la redresser.
    static func scanned(_ lines: [String], turned: Bool = false) -> Data {
        let size = CGSize(width: 595, height: 842), k = 200.0 / 72, w = Int(size.width * k), h = Int(size.height * k)
        guard
            let c = CGContext(
                data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceGray(),
                bitmapInfo: CGImageAlphaInfo.none.rawValue)
        else { return Data() }
        c.setFillColor(gray: 1, alpha: 1)
        c.fill(CGRect(x: 0, y: 0, width: w, height: h))
        c.scaleBy(x: k, y: k)
        for (i, s) in lines.enumerated() { c.textPosition = CGPoint(x: 72, y: 700 - i * 40); CTLineDraw(PDFPages.line(s, 18, .black), c) }
        guard let i = c.makeImage() else { return Data() }
        let out = NSMutableData()
        var box = turned ? CGRect(x: 0, y: 0, width: 842, height: 595) : CGRect(origin: .zero, size: size)
        guard let to = CGDataConsumer(data: out), let p = CGContext(consumer: to, mediaBox: &box, nil) else { return Data() }
        p.beginPDFPage(nil)
        // Rangée couchée : l'image tourne d'un quart vers la gauche, /Rotate la remettra droite.
        if turned { p.concatenate(PDFPages.upright(media: box, crop: box, rotation: 90)) }
        p.draw(i, in: CGRect(origin: .zero, size: size))
        p.endPDFPage()
        p.closePDF()
        guard turned, let d = PDFDocument(data: out as Data) else { return out as Data }
        d.page(at: 0)?.rotation = 90
        return d.dataRepresentation() ?? Data()
    }
}
#endif
