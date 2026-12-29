import AppKit
import PDFKit

// Données cachées d'un PDF. Le même regard sert avant le nettoyage et pour relire la copie : il suit tous les objets, flux ouverts.

/// Parcourt un PDF objet par objet, tel qu'il est écrit, et note ce qui ne se voit pas sur les pages.
final class PDFInside {
    /// Noms trouvés, avec quelques valeurs à montrer.
    private(set) var found: [String: [String]] = [:]
    private enum Thing: Hashable { case dictionary(CGPDFDictionaryRef), array(CGPDFArrayRef), stream(CGPDFStreamRef) }
    private var seen = Set<Thing>(), todo: [(key: String, it: Thing)] = []
    private static let most = 3_000_000

    init(_ d: CGPDFDocument) {
        guard let c = d.catalog else { return }
        add("Catalog", .dictionary(c))
        while let x = todo.popLast() {
            guard seen.count < Self.most else { note("Relecture incomplète", tr("ce PDF est trop grand")); return }
            autoreleasepool {
                switch x.it {
                case .dictionary(let d): look(d, x.key)
                case .stream(let s): open(s, x.key)
                case .array(let a):
                    for i in 0..<CGPDFArrayGetCount(a) {
                        var o: CGPDFObjectRef?
                        if CGPDFArrayGetObject(a, i, &o), let o { follow(x.key, o) }
                    }
                }
            }
        }
    }
    private func note(_ n: String, _ v: String = "") {
        let v = String(v.filter { !$0.isNewline }.prefix(120))
        if found[n] == nil { found[n] = [] }
        if !v.isEmpty, let l = found[n], l.count < 5, !l.contains(v) { found[n] = l + [v] }
    }
    /// Une pile plutôt qu'une fonction qui s'appelle elle-même : un sommaire de dix mille titres se suit de proche en proche.
    private func add(_ key: String, _ x: Thing) { if seen.insert(x).inserted { todo.append((key, x)) } }
    private func follow(_ key: String, _ o: CGPDFObjectRef) {
        var d: CGPDFDictionaryRef?, a: CGPDFArrayRef?, s: CGPDFStreamRef?
        switch CGPDFObjectGetType(o) {
        case .dictionary: if CGPDFObjectGetValue(o, .dictionary, &d), let d { add(key, .dictionary(d)) }
        case .array: if CGPDFObjectGetValue(o, .array, &a), let a { add(key, .array(a)) }
        case .stream: if CGPDFObjectGetValue(o, .stream, &s), let s { add(key, .stream(s)) }
        default: break
        }
    }

    static func text(_ d: CGPDFDictionaryRef, _ k: String) -> String? {
        var s: CGPDFStringRef?
        return CGPDFDictionaryGetString(d, k, &s) ? s.flatMap { CGPDFStringCopyTextString($0) as String? } : nil
    }
    private static func name(_ d: CGPDFDictionaryRef, _ k: String) -> String? {
        var n: UnsafePointer<CChar>?
        return CGPDFDictionaryGetName(d, k, &n) ? n.map { String(cString: $0) } : nil
    }
    private static func inner(_ d: CGPDFDictionaryRef, _ k: String) -> CGPDFDictionaryRef? {
        var x: CGPDFDictionaryRef?
        return CGPDFDictionaryGetDictionary(d, k, &x) ? x : nil
    }

    private func look(_ d: CGPDFDictionaryRef, _ key: String) {
        // Un champ peut être rattaché au sommaire sans que ce soit une action : seul « S » dit ce que fait une action.
        switch Self.name(d, "S") {
        case "URI": if let u = Self.text(d, "URI"), Self.local(u) { note("Liens vers des fichiers", u.removingPercentEncoding ?? u) }
        case "Launch", "GoToR", "GoToE", "ImportData":
            note("Liens vers des fichiers", Self.text(d, "F") ?? Self.inner(d, "F").flatMap { Self.text($0, "UF") ?? Self.text($0, "F") } ?? "")
        case "JavaScript": note("Programmes", "JavaScript")
        default: break
        }
        if Self.name(d, "Type") == "Sig" || key == "V" && Self.inner(d, "Reference") != nil {
            note("Signature électronique", ["Name", "Location", "Reason"].compactMap { Self.text(d, $0) }.joined(separator: ", "))
        }
        if key == "OCProperties", let s = Self.inner(d, "D") {
            var a: CGPDFArrayRef?
            if Self.name(s, "BaseState") == "OFF" || CGPDFDictionaryGetArray(s, "OFF", &a) && (a.map(CGPDFArrayGetCount) ?? 0) > 0 { note("Calques masqués") }
        }
        var l: [(String, CGPDFObjectRef)] = []
        CGPDFDictionaryApplyBlock(d, { k, o, _ in l.append((String(cString: k), o)); return true }, nil)
        for (k, o) in l where !["Parent", "P"].contains(k) {
            switch k {
            case "Metadata": note("Notes XMP", tr(key == "Catalog" ? "fiche du document" : "sur une page ou une image"))
            case "PieceInfo": note("Données d'un logiciel")
            case "JS", "JavaScript": note("Programmes", "JavaScript")
            case "EF", "EmbeddedFiles": note("Fichiers joints", tr("dans le PDF"))
            case "Thumb": note("Vignettes des pages")
            default: break
            }
            follow(k, o)
        }
    }
    /// Une adresse sans protocole, « file: » ou « run: » vise un fichier rangé à côté ou sur ce Mac.
    /// Une seule lettre est un disque de Windows (« C:\Users\nom »), et « smb: » un dossier partagé.
    static func local(_ u: String) -> Bool {
        guard let m = u.firstMatch(of: /^\s*([A-Za-z][A-Za-z0-9+.\-]*):/) else { return !u.trimmingCharacters(in: .whitespaces).hasPrefix("#") }
        return m.1.count == 1 || ["file", "run", "smb", "cifs", "afp", "nfs"].contains(m.1.lowercased())
    }

    private func open(_ s: CGPDFStreamRef, _ key: String) {
        guard let d = CGPDFStreamGetDictionary(s) else { return }
        look(d, key)
        var kind = CGPDFDataFormat.raw
        if Self.name(d, "Subtype") == "Image" {
            // Les points sans compression JPEG n'ont pas de place pour des notes : inutile de les ouvrir.
            guard packed(d), let data = CGPDFStreamCopyData(s, &kind) as Data?, kind != .raw else { return }
            photo([UInt8](data))
        } else if key != "Metadata", let data = CGPDFStreamCopyData(s, &kind) as Data? {
            // Une photo ou une fiche glissée ailleurs que dans une image : dans le dessin d'une page, par exemple.
            for mark in ["Exif\0\0", "<x:xmpmeta", "<?xpacket begin", "Photoshop 3.0\0"] where data.range(of: Data(mark.utf8)) != nil {
                note("Dans les photos", tr("Notes XMP"))
            }
        }
    }
    private func packed(_ d: CGPDFDictionaryRef) -> Bool {
        var a: CGPDFArrayRef?, n: UnsafePointer<CChar>?
        var l = Self.name(d, "Filter").map { [$0] } ?? []
        if CGPDFDictionaryGetArray(d, "Filter", &a), let a {
            for i in 0..<min(20, CGPDFArrayGetCount(a)) where CGPDFArrayGetName(a, i, &n) { if let n { l.append(String(cString: n)) } }
        }
        return l.contains { ["DCTDecode", "DCT", "JPXDecode"].contains($0) }
    }
    private func photo(_ d: [UInt8]) {
        guard let l = HiddenBytes.extras(d[...]) else { note("Dans les photos", tr("format non reconnu")); return }
        guard HiddenBytes.tells(d[...], l) else { return }
        let names = CGImageSourceCreateWithData(Data(d) as CFData, nil).map { HiddenData.look($0).map { tr($0.name) } } ?? []
        for n in names { note("Dans les photos", n) }
        if names.isEmpty { note("Dans les photos", tr("Autres notes")) }
    }
}

extension HiddenData {
    // MARK: Regarder un PDF

    /// Vrai si on ne voit pas l'annotation sur la page : masquée, gardée pour l'impression, sans surface ou hors du cadre.
    static func buried(_ a: PDFAnnotation, _ crop: CGRect) -> Bool {
        // Le volet d'une note n'a rien à lui : il montre le texte de la note, et les lecteurs le rangent souvent hors de la page.
        guard a.kind != "Popup" else { return false }
        let flags = (a.value(forAnnotationKey: PDFAnnotationKey(rawValue: "/F")) as? NSNumber)?.intValue ?? 0, r = a.bounds.standardized
        if flags & (2 | 32) != 0 { return true }
        if ["Widget", "Link"].contains(a.kind), r.width < 0.5 || r.height < 0.5 { return true }
        return !r.insetBy(dx: -1, dy: -1).intersects(crop)
    }
    /// Valeur d'origine d'un champ, quand elle n'est plus celle qu'on voit.
    private static func former(_ a: PDFAnnotation) -> String? {
        guard a.kind == "Widget", let old = a.word("/DV"), !old.isEmpty, old != a.word("/V") ?? "" else { return nil }
        return old
    }
    /// Commentaires et bulles d'aide : ils ne sont pas cachés, mais il faut ouvrir la note ou passer dessus pour les lire.
    static func remarks(_ d: PDFDocument) -> Int {
        (0..<d.pageCount).reduce(0) { n, i in
            n
                + (d.page(at: i)?.annotations ?? []).filter {
                    !["FreeText", "Popup"].contains($0.kind) && !($0.word("/Contents") ?? $0.word("/TU") ?? "").isEmpty
                }.count
        }
    }
    /// Première page rognée dont la partie coupée contient encore quelque chose. Rogner ne fait que cacher.
    static func trimmed(_ d: PDFDocument) -> Int? { (0..<d.pageCount).first { i in autoreleasepool { d.page(at: i).map(spills) ?? false } } }
    private static func spills(_ p: PDFPage) -> Bool {
        let (media, crop) = PDFPages.boxes(p)
        guard media.width - crop.width > 2 || media.height - crop.height > 2, let ref = p.pageRef else { return false }
        let k = 500 / max(media.width, media.height), w = max(1, Int(near: media.width * k)), h = max(1, Int(near: media.height * k))
        guard
            let c = CGContext(
                data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w, space: CGColorSpaceCreateDeviceGray(),
                bitmapInfo: CGImageAlphaInfo.none.rawValue)
        else { return false }
        c.setFillColor(gray: 1, alpha: 1)
        c.fill(CGRect(x: 0, y: 0, width: w, height: h))
        c.scaleBy(x: k, y: k)
        c.translateBy(x: -media.minX, y: -media.minY)
        c.drawPDFPage(ref)
        // Un point de marge : un trait au bord de la partie visible déborde un peu.
        c.setFillColor(gray: 1, alpha: 1)
        c.fill(crop.insetBy(dx: -1.5 / k, dy: -1.5 / k))
        guard let m = c.data?.assumingMemoryBound(to: UInt8.self) else { return false }
        return UnsafeBufferPointer(start: m, count: w * h).contains { $0 < 235 }
    }

    static func look(_ d: PDFDocument) -> [Note] {
        var out: [Note] = []
        let a = d.documentAttributes ?? [:]
        for (k, n) in [
            (PDFDocumentAttribute.titleAttribute, "Titre"), (.authorAttribute, "Auteur"), (.subjectAttribute, "Sujet"),
            (.keywordsAttribute, "Mots clés"), (.creatorAttribute, "Logiciel"),
            (.producerAttribute, "Fabriqué par"), (.creationDateAttribute, "Date de création"), (.modificationDateAttribute, "Date de modification")
        ] {
            guard let v = a[k] else { continue }
            let t = (v as? [Any])?.map { "\($0)" }.joined(separator: ", ") ?? (v as? Date)?.formatted(date: .numeric, time: .shortened) ?? "\(v)"
            if !t.trimmingCharacters(in: .whitespaces).isEmpty { out.append(Note(name: n, value: String(t.prefix(120)))) }
        }
        var people = Set<String>(), dates = 0, inside = d.documentRef.map { PDFInside($0).found } ?? [:]
        func more(_ n: String, _ v: String) { if (inside[n] ?? []).count < 5 { inside[n] = (inside[n] ?? []) + (v.isEmpty ? [] : [String(v.prefix(120))]) } }
        for i in 0..<d.pageCount {
            guard let p = d.page(at: i) else { continue }
            let crop = PDFPages.boxes(p).crop
            for n in p.annotations {
                if n.kind == "FileAttachment" { if inside["Fichiers joints"] == nil { more("Fichiers joints", tr("dans le PDF")) }; continue }
                if let old = former(n) { more("Valeurs d'origine des champs", old) }
                if buried(n, crop) { more(n.kind == "Widget" ? "Champs masqués" : "Notes masquées", n.word(n.kind == "Widget" ? "/V" : "/Contents") ?? "") }
                guard n.kind != "Widget" else { continue }
                if let u = n.word("/T"), !u.isEmpty { people.insert(u) }
                if n.value(forAnnotationKey: PDFAnnotationKey(rawValue: "/M")) != nil { dates += 1 }
            }
        }
        if !people.isEmpty { inside["Auteur des annotations"] = people.sorted().prefix(5).map { $0 } }
        if dates > 0 { inside["Dates des annotations"] = ["\(dates)"] }
        if let i = trimmed(d) { inside["Partie rognée"] = [trWith("page {1}", i + 1)] }
        for n in [
            "Notes XMP", "Auteur des annotations", "Dates des annotations", "Champs masqués", "Notes masquées", "Valeurs d'origine des champs",
            "Liens vers des fichiers", "Fichiers joints", "Dans les photos", "Calques masqués", "Programmes", "Signature électronique", "Données d'un logiciel",
            "Vignettes des pages", "Partie rognée", "Relecture incomplète"
        ] {
            if let v = inside[n] { out.append(Note(name: n, value: v.isEmpty ? tr("oui") : v.joined(separator: ", "))) }
        }
        return out
    }

    // MARK: Nettoyer un PDF

    /// Pages recopiées dans un document neuf : la fiche, les pièces jointes et les programmes restent derrière.
    static func pdf(_ u: URL, _ password: String) throws -> [UInt8] {
        let d = try PDFPages.open(u, password), n = PDFDocument()
        guard d.allowsDocumentChanges, d.allowsCopying else { throw PDFTrouble(tr("L'auteur de ce PDF interdit de le modifier.")) }
        for i in 0..<d.pageCount {
            guard let p = d.page(at: i)?.copy() as? PDFPage else { throw PDFTrouble(tr("Ce PDF est abîmé : une de ses pages ne se lit pas.")) }
            let crop = PDFPages.boxes(p).crop
            for a in p.annotations { strip(a, p, crop) }
            n.insert(p, at: i)
        }
        if let o = d.outlineRoot { n.outlineRoot = outline(o, d, n, 0) }
        guard let data = n.dataRepresentation() else {
            throw PDFTrouble(tr("La copie n'a pas pu être écrite. Vérifie la place libre sur le disque."))
        }
        var b = [UInt8](data)
        _ = HiddenBytes.blankInfo(&b)
        _ = HiddenBytes.blankPhotos(&b)
        return b
    }
    /// Retire l'annotation si on ne la voit pas ou si elle mène à un fichier, sinon ce qu'elle dit de son auteur.
    private static func strip(_ a: PDFAnnotation, _ p: PDFPage, _ crop: CGRect) {
        let file = PDFPages.file(a.action) != nil || a.action is PDFActionRemoteGoTo
        if a.kind == "FileAttachment" || buried(a, crop) || file && a.kind == "Link" {
            if let more = a.popup { p.removeAnnotation(more) }
            p.removeAnnotation(a)
            return
        }
        if file { a.action = nil }
        if former(a) != nil { a.widgetDefaultStringValue = a.widgetStringValue ?? "" }
        var keys = ["/M", "/CreationDate", "/NM", "/Subj"]
        // Dans un champ de formulaire, /T est le nom du champ, pas celui d'une personne.
        if a.kind != "Widget" { keys.append("/T") }
        for k in keys { a.removeValue(forAnnotationKey: PDFAnnotationKey(rawValue: k)) }
    }
    private static func outline(_ o: PDFOutline, _ from: PDFDocument, _ to: PDFDocument, _ depth: Int) -> PDFOutline {
        let n = PDFOutline()
        n.label = o.label
        if let p = o.destination?.page, let q = to.page(at: from.index(for: p)) {
            n.destination = PDFDestination(page: q, at: o.destination?.point ?? .zero)
        }
        n.isOpen = o.isOpen
        guard depth < 60 else { return n }
        for k in 0..<o.numberOfChildren { if let c = o.child(at: k) { n.insertChild(outline(c, from, to, depth + 1), at: n.numberOfChildren) } }
        return n
    }
}
