import AppKit
import PDFKit
import SwiftUI
import UniformTypeIdentifiers

/// Ce qu'un fichier dit de toi sans le montrer : position, appareil, auteur, logiciel. Lu et retiré sur ce Mac, dans une copie.
enum HiddenData {
    struct Note: Equatable, Identifiable { let name: String; let value: String; var id: String { name + value } }
    /// `left` : ce qui reste caché dans la copie, relue. `notes` : commentaires et bulles d'aide, qui se lisent encore.
    struct Copy { let url: URL; let left: [Note]; var again = false; var notes = 0 }

    static func handles(_ u: URL) -> Bool {
        guard let t = UTType(filenameExtension: u.pathExtension) else { return false }
        return t.conforms(to: .pdf) || t.conforms(to: .image) && !t.conforms(to: .rawImage)
    }
    private static func isPDF(_ u: URL) -> Bool { UTType(filenameExtension: u.pathExtension)?.conforms(to: .pdf) == true }

    // MARK: Regarder

    static func look(_ u: URL, _ password: String = "") throws -> [Note] {
        if isPDF(u) { return look(try PDFPages.open(u, password)) }
        guard let s = CGImageSourceCreateWithURL(u as CFURL, nil), CGImageSourceGetCount(s) > 0 else {
            throw PDFTrouble(tr("Bulle n'arrive pas à lire cette image."))
        }
        var out = look(s)
        // macOS ne montre pas tout d'une photo JPEG : ni ses commentaires, ni ce qui suit sa fin.
        if CGImageSourceGetType(s) as String? == "public.jpeg", let d = try? [UInt8](Data(contentsOf: u)), let l = HiddenBytes.extras(d[...]),
            HiddenBytes.tells(d[...], l), out.isEmpty
        {
            out.append(Note(name: "Autres notes", value: tr("commentaire, vignette ou octets ajoutés")))
        }
        return out
    }

    static func look(_ s: CGImageSource) -> [Note] {
        var out: [Note] = []
        func add(_ n: String, _ v: Any?) {
            guard let v else { return }
            let t = (v as? [Any])?.map { "\($0)" }.joined(separator: ", ") ?? "\(v)", clean = t.trimmingCharacters(in: .whitespacesAndNewlines)
            if !clean.isEmpty, !out.contains(where: { $0.name == n }) { out.append(Note(name: n, value: String(clean.prefix(120)))) }
        }
        for i in 0..<min(CGImageSourceGetCount(s), 200) {
            let p = CGImageSourceCopyPropertiesAtIndex(s, i, nil) as? [CFString: Any] ?? [:]
            func part(_ k: CFString) -> [CFString: Any] { p[k] as? [CFString: Any] ?? [:] }
            let gps = part(kCGImagePropertyGPSDictionary), tiff = part(kCGImagePropertyTIFFDictionary), exif = part(kCGImagePropertyExifDictionary)
            let iptc = part(kCGImagePropertyIPTCDictionary), png = part(kCGImagePropertyPNGDictionary), aux = part(kCGImagePropertyExifAuxDictionary)
            if let a = gps[kCGImagePropertyGPSLatitude] as? Double, let o = gps[kCGImagePropertyGPSLongitude] as? Double {
                let ns = gps[kCGImagePropertyGPSLatitudeRef] as? String ?? "", ew = gps[kCGImagePropertyGPSLongitudeRef] as? String ?? ""
                add("Position", "\(Fmt.n(a, 6))° \(ns), \(Fmt.n(o, 6))° \(ew)")
            } else if !gps.isEmpty {
                add("Position", tr("partielle"))
            }
            add(
                "Date de prise de vue",
                exif[kCGImagePropertyExifDateTimeOriginal] ?? tiff[kCGImagePropertyTIFFDateTime] ?? iptc[kCGImagePropertyIPTCDateCreated]
                    ?? png[kCGImagePropertyPNGCreationTime])
            add("Appareil", [tiff[kCGImagePropertyTIFFMake], tiff[kCGImagePropertyTIFFModel]].compactMap { $0 as? String }.joined(separator: " "))
            add("Objectif photo", exif[kCGImagePropertyExifLensModel] ?? aux[kCGImagePropertyExifAuxLensModel])
            add(
                "Numéro de série",
                exif[kCGImagePropertyExifBodySerialNumber] ?? exif[kCGImagePropertyExifLensSerialNumber] ?? aux[kCGImagePropertyExifAuxSerialNumber])
            add("Logiciel", tiff[kCGImagePropertyTIFFSoftware] ?? png[kCGImagePropertyPNGSoftware] ?? iptc[kCGImagePropertyIPTCOriginatingProgram])
            add(
                "Auteur",
                tiff[kCGImagePropertyTIFFArtist] ?? png[kCGImagePropertyPNGAuthor] ?? iptc[kCGImagePropertyIPTCByline]
                    ?? exif[kCGImagePropertyExifCameraOwnerName])
            add("Droits", tiff[kCGImagePropertyTIFFCopyright] ?? png[kCGImagePropertyPNGCopyright] ?? iptc[kCGImagePropertyIPTCCopyrightNotice])
            add(
                "Commentaire",
                exif[kCGImagePropertyExifUserComment] ?? tiff[kCGImagePropertyTIFFImageDescription] ?? png[kCGImagePropertyPNGDescription] ?? png[
                    kCGImagePropertyPNGComment] ?? png[kCGImagePropertyPNGTitle])
            add("Commentaire", iptc[kCGImagePropertyIPTCCaptionAbstract] ?? iptc[kCGImagePropertyIPTCKeywords])
            if !part(kCGImagePropertyMakerAppleDictionary).isEmpty { add("Notes du fabricant", "Apple") }
            // Le reste des notes XMP : historique des retouches, identifiants du document.
            var others = Set<String>()
            if let m = CGImageSourceCopyMetadataAtIndex(s, i, nil) {
                CGImageMetadataEnumerateTagsUsingBlock(m, nil, nil) { path, _ in
                    let k = path as String
                    if !["exif:", "tiff:", "exifEX:", "aux:", "iio:", "HDRGainMap:", "apple-fi:"].contains(where: k.hasPrefix) { others.insert(k) }
                    return true
                }
            }
            add("Notes XMP", others.sorted().prefix(6).joined(separator: ", "))
        }
        return out
    }

    // MARK: Nettoyer

    /// Écrit une copie propre et la relit. L'original ne change pas.
    static func clean(_ u: URL, _ password: String = "") throws -> Copy {
        guard FileOps.size(u) < 1e9 else { throw PDFTrouble(tr("Ce fichier dépasse 1 Go : Bulle ne le nettoie pas.")) }
        let to = FileOps.free(u.deletingLastPathComponent(), u.deletingPathExtension().lastPathComponent + " " + tr("propre") + "." + u.pathExtension)
        let (bytes, again) = isPDF(u) ? (try pdf(u, password), false) : try picture(u)
        let dir = Scratch.url(.copy)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let part = dir.appending(path: "copie." + u.pathExtension)
        do { try Data(bytes).write(to: part) } catch {
            throw PDFTrouble(tr("La copie n'a pas pu être écrite. Vérifie la place libre sur le disque."))
        }
        let left = try look(part), notes = isPDF(u) ? HiddenData.remarks(try PDFPages.open(part)) : 0
        try PDFPages.place(part, to)
        return Copy(url: to, left: left, again: again, notes: notes)
    }

    /// Octets nettoyés, et vrai si l'image a dû être réenregistrée.
    private static func picture(_ u: URL) throws -> ([UInt8], Bool) {
        guard let data = try? Data(contentsOf: u), let s = CGImageSourceCreateWithData(data as CFData, nil), CGImageSourceGetCount(s) > 0,
            let t = CGImageSourceGetType(s)
        else {
            throw PDFTrouble(tr("Bulle n'arrive pas à lire cette image."))
        }
        let d = [UInt8](data), p = CGImageSourceCopyPropertiesAtIndex(s, CGImageSourceGetPrimaryImageIndex(s), nil) as? [CFString: Any],
            o = p?[kCGImagePropertyOrientation] as? Int ?? 1
        let ok: [UInt8]? =
            switch t as String {
            case "public.jpeg": HiddenBytes.jpeg(d, orientation: o)
            case "public.png": HiddenBytes.png(d, orientation: o)
            case "org.webmproject.webp": HiddenBytes.webp(d, orientation: o)
            case "public.heic", "public.heif", "public.avif", "public.heics": HiddenBytes.heic(d)
            case "public.tiff": tiff(s)
            default: throw PDFTrouble(tr("Bulle ne sait pas nettoyer ce format. Convertis d'abord l'image en PNG ou en JPEG."))
            }
        if let ok, let back = CGImageSourceCreateWithData(Data(ok) as CFData, nil),
            CGImageSourceCreateImageAtIndex(back, CGImageSourceGetPrimaryImageIndex(back), nil) != nil
        {
            return (ok, false)
        }
        // Fichier hors norme : seuls les points sont repris, ce qui recompresse un peu.
        guard let again = redraw(s, t, o) else { throw PDFTrouble(tr("Cette image est abîmée : rien n'a été écrit.")) }
        // macOS ajoute ses propres blocs à un JPEG : ils repartent aussitôt.
        return (t as String == "public.jpeg" ? HiddenBytes.jpeg(again, orientation: o) ?? again : again, true)
    }
    private static func write(_ t: CFString, _ n: Int, _ fill: (CGImageDestination) -> Void) -> [UInt8]? {
        let out = NSMutableData()
        guard let d = CGImageDestinationCreateWithData(out, t, n, nil) else { return nil }
        fill(d)
        return CGImageDestinationFinalize(d) ? [UInt8](out as Data) : nil
    }
    private static func redraw(_ s: CGImageSource, _ t: CFString, _ orientation: Int) -> [UInt8]? {
        guard let i = CGImageSourceCreateImageAtIndex(s, CGImageSourceGetPrimaryImageIndex(s), nil) else { return nil }
        return write(t, 1) {
            CGImageDestinationAddImage(
                $0, i, [kCGImageDestinationLossyCompressionQuality: 0.95, kCGImagePropertyOrientation: orientation] as CFDictionary)
        }
    }
    /// Le TIFF garde chaque point : le réécrire ne perd rien.
    private static func tiff(_ s: CGImageSource) -> [UInt8]? {
        let n = CGImageSourceGetCount(s)
        guard n <= 500 else { return nil }
        return write("public.tiff" as CFString, n) { d in
            for k in 0..<n {
                guard let i = CGImageSourceCreateImageAtIndex(s, k, nil) else { continue }
                let p = CGImageSourceCopyPropertiesAtIndex(s, k, nil) as? [CFString: Any] ?? [:]
                let keep = [kCGImagePropertyOrientation, kCGImagePropertyDPIWidth, kCGImagePropertyDPIHeight].reduce(into: [CFString: Any]()) {
                    $0[$1] = p[$1]
                }
                CGImageDestinationAddImage(
                    d, i, keep.merging([kCGImagePropertyTIFFDictionary: [kCGImagePropertyTIFFCompression: 5]]) { $1 } as CFDictionary)
            }
        }
    }

    // MARK: Depuis un menu

    /// Une copie propre de chaque fichier, à côté de l'original.
    static func run(_ l: [URL], _ done: @escaping () -> Void = {}) {
        Toast.show("eraser", "Nettoyage…", seconds: 60)
        DispatchQueue.global(qos: .userInitiated).async {
            var made: [Copy] = [], wrong: String?
            for u in l {
                autoreleasepool {
                    do { made.append(try clean(u)) } catch {
                        wrong = PDFTrouble.text(error); Journal.note("Données cachées", "\(u.lastPathComponent) : \(PDFTrouble.text(error))")
                    }
                }
            }
            DispatchQueue.main.async {
                done()
                guard let last = made.last else { Toast.show("xmark.octagon", wrong ?? tr("Cela n'a pas marché"), seconds: 7); return }
                let left = made.flatMap(\.left).count
                let say =
                    wrong
                    ?? (left > 0
                        ? tr("Copie faite, mais tout n'est pas parti : regarde avec « Retirer les données cachées ».")
                        : l.count == 1 ? trWith("Copie propre : {1}", last.url.lastPathComponent) : trWith("{1} copies propres", made.count))
                Toast.show(wrong == nil && left == 0 ? "checkmark" : "exclamationmark.triangle", say, seconds: 7, button: "Montrer") {
                    NSWorkspace.shared.activateFileViewerSelecting(made.map(\.url))
                }
            }
        }
    }
}

struct HiddenDataView: View {
    struct Row: Identifiable {
        let url: URL; var notes: [HiddenData.Note] = []; var trouble: String?; var copy: HiddenData.Copy?; var ready = false
        var id: String { url.path }
    }
    @StateObject private var rows = Box<[Row]>([])
    @StateObject private var over = Box(false)
    var start: [URL] = []
    /// Mot de passe déjà donné dans l'atelier, gardé le temps de la fenêtre.
    var password = ""

    static func show(_ l: [URL] = [], _ password: String = "") {
        ToolWindow.show("Retirer les données cachées", CGSize(width: 580, height: 560)) { HiddenDataView(start: l, password: password) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(
                "Une photo garde souvent l'endroit, la date et l'appareil. Un PDF garde le nom de son auteur. Bulle écrit une copie sans ces données, sur ce Mac. L'original ne change pas."
            )
            .font(.bulle(size: 12)).opacity(0.8).fixedSize(horizontal: false, vertical: true)
            if rows.v.isEmpty {
                drop
            } else {
                ScrollView { VStack(spacing: 10) { ForEach(rows.v) { card($0) } } }
                HStack {
                    Button("Ajouter des fichiers…") { choose() }
                    Spacer()
                    Button("Tout nettoyer") { rows.v.filter { $0.copy == nil && $0.trouble == nil }.forEach { clean($0.url) } }
                        .buttonStyle(.borderedProminent).disabled(!rows.v.contains { $0.ready && $0.copy == nil && $0.trouble == nil })
                }
            }
            Text(
                "Ce qui se voit reste : un visage, une plaque, un nom écrit dans la page, un texte caché sous un rectangle noir ou écrit en blanc. Le nom du fichier reste aussi, et la carte de profondeur d'un portrait HEIC."
            )
            .font(.bulle(size: 11)).opacity(0.65).fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .onDrop(of: [.fileURL], isTargeted: $over.v) { p in
            loadURLs(p, then: add); return true
        }
        .onAppear { if rows.v.isEmpty { add(start) } }
    }
    private var drop: some View {
        VStack(spacing: 10) {
            Image(systemName: "eraser.line.dashed").font(.bulle(size: 34)).accessibilityHidden(true)
            Text("Glisse ici des images ou des PDF").font(.bulle(size: 15, weight: .semibold))
            Button("Choisir des fichiers…") { choose() }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity).tile(18, active: over.v)
    }
    private func card(_ r: Row) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(r.url.lastPathComponent).font(.bulle(size: 13, weight: .semibold)).lineLimit(1).truncationMode(.middle)
                Spacer()
                if r.copy == nil, r.trouble == nil, r.ready { Button("Copie propre") { clean(r.url) } }
            }
            if let t = r.trouble {
                Label(t, systemImage: "exclamationmark.triangle").foregroundStyle(Color.bad).fixedSize(horizontal: false, vertical: true)
            }
            if !r.ready, r.trouble == nil { Text("Lecture…").opacity(0.7) }
            if r.ready, r.notes.isEmpty { Text("Rien de caché que Bulle sache lire.").opacity(0.75) }
            ForEach(r.notes) { n in
                HStack(alignment: .top) {
                    Text(tr(n.name)).opacity(0.7).frame(width: 150, alignment: .leading)
                    Text(n.value).lineLimit(2).textSelection(.enabled)
                }
            }
            if let c = r.copy { done(c) }
        }
        .font(.bulle(size: 12)).padding(12).frame(maxWidth: .infinity, alignment: .leading).tile(14)
    }
    @ViewBuilder private func done(_ c: HiddenData.Copy) -> some View {
        HStack {
            Label(
                c.left.isEmpty
                    ? trWith("Relu, plus rien de caché : {1}", c.url.lastPathComponent)
                    : trWith("Il reste : {1}", c.left.map { tr($0.name) }.joined(separator: ", ")),
                systemImage: c.left.isEmpty ? "checkmark.circle.fill" : "exclamationmark.triangle.fill"
            )
            .foregroundStyle(c.left.isEmpty ? Color.good : .bad).lineLimit(2)
            Spacer()
            Button("Montrer") { NSWorkspace.shared.activateFileViewerSelecting([c.url]) }
        }
        if c.left.contains(where: { $0.name == "Partie rognée" }) {
            Text("Rogner une page cache ce qui dépasse sans l'effacer, et Bulle ne sait pas le couper.").opacity(0.75).fixedSize(
                horizontal: false, vertical: true)
        }
        if c.notes > 0 {
            Text(trWith("Notes et bulles d'aide laissées, car on peut les lire : {1}", c.notes)).opacity(0.75).fixedSize(
                horizontal: false, vertical: true)
        }
        if !password.isEmpty { Text("Cette copie n'a plus de mot de passe.").opacity(0.75) }
        if c.again { Text("Fichier hors norme : l'image a été réenregistrée, avec une très légère perte.").opacity(0.75) }
    }
    private func choose() { add(AskMore.files("Quelles images ou quels PDF ?")) }
    private func add(_ l: [URL]) {
        for u in l where !rows.v.contains(where: { $0.url == u }) {
            guard HiddenData.handles(u) else { rows.v.append(Row(url: u, trouble: tr("Bulle nettoie les images et les PDF."))); continue }
            rows.v.append(Row(url: u))
            DispatchQueue.global(qos: .userInitiated).async {
                let r = Result { try HiddenData.look(u, password) }
                DispatchQueue.main.async {
                    guard let i = rows.v.firstIndex(where: { $0.url == u }) else { return }
                    switch r {
                    case .success(let n): rows.v[i].notes = n; rows.v[i].ready = true
                    case .failure(let e): rows.v[i].trouble = PDFTrouble.text(e)
                    }
                }
            }
        }
    }
    private func clean(_ u: URL) {
        DispatchQueue.global(qos: .userInitiated).async {
            let r = Result { try HiddenData.clean(u, password) }
            DispatchQueue.main.async {
                guard let i = rows.v.firstIndex(where: { $0.url == u }) else { return }
                switch r {
                case .success(let c): rows.v[i].copy = c
                case .failure(let e): rows.v[i].trouble = PDFTrouble.text(e)
                }
            }
        }
    }
}
