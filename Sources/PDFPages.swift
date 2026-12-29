import AppKit
import PDFKit

// Opérations sur les pages d'un PDF, sans interface. L'original n'est jamais modifié : tout s'écrit dans un autre fichier.

/// Un problème à dire à l'utilisateur, déjà traduit.
struct PDFTrouble: Error, Equatable {
    var say: String
    var locked = false
    init(_ s: String, locked: Bool = false) { say = s; self.locked = locked }
    static func text(_ e: Error) -> String { (e as? PDFTrouble)?.say ?? e.localizedDescription }
}

extension PDFAnnotation {
    /// Lit une valeur en vérifiant que c'est du texte : dans un PDF abîmé, `type` et `userName` de PDFKit font quitter l'app.
    func word(_ k: String) -> String? { value(forAnnotationKey: PDFAnnotationKey(rawValue: k)) as? String }
    var kind: String { word("/Subtype")?.replacingOccurrences(of: "/", with: "") ?? "" }
}

/// Page qui accepte un dessin par-dessus, écrit avec elle à l'enregistrement. Son texte et ses liens restent d'origine.
final class InkPage: PDFPage {
    /// Facultatif exprès : PDFKit crée ces pages sans passer par l'initialisation de Swift, une liste vide n'y existerait pas encore.
    private var over: [(CGContext) -> Void]?
    func add(_ f: @escaping (CGContext) -> Void) { over = (over ?? []) + [f] }
    override func draw(with box: PDFDisplayBox, to c: CGContext) {
        super.draw(with: box, to: c)
        for f in over ?? [] {
            c.saveGState()
            f(c)
            c.restoreGState()
        }
    }
}
private final class InkMaker: NSObject, PDFDocumentDelegate {
    static let shared = InkMaker()
    func classForPage() -> AnyClass { InkPage.self }
}

/// Une page dans l'atelier : son numéro dans l'original, les quarts de tour ajoutés et les signatures posées.
struct PDFItem: Identifiable, Equatable {
    let id = UUID()
    let source: Int
    var turn = 0
    var marks: [PDFMark] = []
}
/// Signature posée. Le cadre est compté depuis le bas gauche de la page telle qu'on la voyait, avec sa rotation du moment.
struct PDFMark: Identifiable, Equatable {
    let id = UUID()
    var rect: CGRect
    var rotation: Int
    var ink: Signature
    var blue = false
    var note = ""
}
/// Tout ce qu'il faut pour écrire la copie.
struct PDFWork {
    var pages: [PDFItem]
    var number = false
    /// Mots lus par l'OCR, par page d'origine.
    var words: [Int: PDFScan.Page] = [:]
    /// Champs et annotations des pages signées dessinés dans la page.
    var flat = true
}

/// L'utilisateur a arrêté le travail : rien n'a été écrit.
struct PDFStop: Error {}

enum PDFPages {
    // MARK: Ouvrir

    /// `ink` : on va dessiner par-dessus les pages. Sans cela, PDFKit recopie les pages telles quelles.
    static func open(_ u: URL, _ password: String = "", ink: Bool = false) throws -> PDFDocument {
        guard FileManager.default.isReadableFile(atPath: u.path) else { throw PDFTrouble(tr("Ce fichier est introuvable ou illisible.")) }
        guard let d = PDFDocument(url: u) else {
            throw PDFTrouble(
                tr(FileOps.size(u) == 0 ? "Ce fichier est vide." : "Ce PDF est abîmé, ou ce n'est pas un PDF : macOS n'arrive pas à le lire."))
        }
        if ink { d.delegate = InkMaker.shared }
        if d.isLocked, password.isEmpty || !d.unlock(withPassword: password) {
            throw PDFTrouble(tr(password.isEmpty ? "Ce PDF est protégé par un mot de passe." : "Ce mot de passe n'ouvre pas ce PDF."), locked: true)
        }
        guard d.pageCount > 0 else { throw PDFTrouble(tr("Ce PDF ne contient aucune page.")) }
        return d
    }

    // MARK: Plages de pages

    /// « 1-3, 7, 10- » devient [0, 1, 2, 6, 9…]. Chaque page une seule fois, dans l'ordre écrit.
    static func ranges(_ s: String, count: Int) throws -> [Int] {
        var out: [Int] = [], seen = Set<Int>()
        let clean = s.map { "–—‑−".contains($0) ? "-" : $0 }.filter { !$0.isWhitespace || $0 == " " }
        for part in String(clean).split(whereSeparator: { ",;".contains($0) }) {
            let p = part.trimmingCharacters(in: .whitespaces)
            guard !p.isEmpty else { continue }
            let ends = p.split(separator: "-", maxSplits: 1, omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) }
            guard p != "-", let a = ends[0].isEmpty ? 1 : number(ends[0]), let b = ends.count == 1 ? a : ends[1].isEmpty ? count : number(ends[1])
            else {
                throw PDFTrouble(trWith("« {1} » n'est pas une page. Exemple : 1-3, 7, 10-12", String(p.prefix(20))))
            }
            for n in [a, b] where n < 1 || n > count { throw PDFTrouble(trWith("Il n'y a pas de page {1} : ce PDF en a {2}.", n, count)) }
            for n in a <= b ? Array(a...b) : Array((b...a).reversed()) where seen.insert(n).inserted { out.append(n - 1) }
        }
        guard !out.isEmpty else { throw PDFTrouble(tr("Écris les pages à garder. Exemple : 1-3, 7, 10-12")) }
        return out
    }
    /// Chiffres ordinaires seulement, neuf au plus.
    private static func number(_ s: String) -> Int? { s.count <= 9 && s.allSatisfy { ("0"..."9").contains($0) } ? Int(s) : nil }

    /// L'inverse : [0, 1, 2, 6] s'écrit « 1-3, 7 ».
    static func say(_ l: [Int]) -> String {
        var out: [(Int, Int)] = []
        for n in l { if let e = out.last, e.1 + 1 == n { out[out.count - 1].1 = n } else { out.append((n, n)) } }
        return out.map { $0 == $1 ? "\($0 + 1)" : "\($0 + 1)-\($1 + 1)" }.joined(separator: ", ")
    }

    // MARK: Repères

    static func turned(_ r: Int) -> Int { ((r / 90 * 90) % 360 + 360) % 360 }
    static func size(_ crop: CGRect, _ rotation: Int) -> CGSize {
        turned(rotation) % 180 == 0 ? crop.size : CGSize(width: crop.height, height: crop.width)
    }
    /// Passe de la page telle qu'on la voit (origine en bas à gauche) à la page telle qu'elle est écrite, dont le coin est ramené à zéro.
    static func upright(media: CGRect, crop: CGRect, rotation: Int) -> CGAffineTransform {
        let c = crop.offsetBy(dx: -media.minX, dy: -media.minY)
        switch turned(rotation) {
        case 90: return CGAffineTransform(a: 0, b: 1, c: -1, d: 0, tx: c.maxX, ty: c.minY)
        case 180: return CGAffineTransform(a: -1, b: 0, c: 0, d: -1, tx: c.maxX, ty: c.maxY)
        case 270: return CGAffineTransform(a: 0, b: -1, c: 1, d: 0, tx: c.minX, ty: c.maxY)
        default: return CGAffineTransform(translationX: c.minX, y: c.minY)
        }
    }
    /// Cadre utile d'une page. Un cadre absurde retombe sur la page entière, puis sur une feuille A4.
    static func boxes(_ p: PDFPage) -> (media: CGRect, crop: CGRect) {
        let m = p.bounds(for: .mediaBox).standardized, a4 = CGRect(x: 0, y: 0, width: 595, height: 842)
        let media = m.width >= 1 && m.height >= 1 && m.width < 1e6 && m.height < 1e6 ? m : a4
        let c = p.bounds(for: .cropBox).standardized.intersection(media)
        return (media, c.isNull || c.width < 1 || c.height < 1 ? media : c)
    }

    // MARK: Dessiner une page

    /// Image de la page comme à l'écran, avec les quarts de tour ajoutés. `side` : le plus grand côté, en points de l'image.
    static func picture(_ p: PDFPage, turn: Int = 0, side: CGFloat, gray: Bool = false) -> CGImage? {
        let crop = boxes(p).crop, was = size(crop, p.rotation), size = size(crop, p.rotation + turn),
            k = min(side, 8000) / max(size.width, size.height)
        let w = max(1, Int(near: (size.width * k).rounded())), h = max(1, Int(near: (size.height * k).rounded()))
        let space = CGColorSpace(name: gray ? CGColorSpace.genericGrayGamma2_2 : CGColorSpace.sRGB)!
        let kind = gray ? CGImageAlphaInfo.none : CGImageAlphaInfo.noneSkipLast
        guard let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: kind.rawValue) else {
            return nil
        }
        c.setFillColor(CGColor(gray: 1, alpha: 1))
        c.fill(CGRect(x: 0, y: 0, width: w, height: h))
        c.interpolationQuality = .high
        c.scaleBy(x: CGFloat(w) / size.width, y: CGFloat(h) / size.height)
        // PDFKit redresse déjà la page selon sa rotation d'origine : il ne reste que les quarts de tour ajoutés.
        let sheet = CGRect(origin: .zero, size: was)
        c.concatenate(upright(media: sheet, crop: sheet, rotation: turn).inverted())
        p.draw(with: .cropBox, to: c)
        return c.makeImage()
    }

    // MARK: Construire la copie

    static func build(_ u: URL, _ password: String = "", _ w: PDFWork) throws -> PDFDocument {
        let drawn = w.number || w.pages.contains { !$0.marks.isEmpty } || !w.words.isEmpty
        let d = try open(u, password, ink: drawn), all = (0..<d.pageCount).compactMap { d.page(at: $0) }, order = w.pages.map(\.source)
        guard all.count == d.pageCount else { throw PDFTrouble(tr("Ce PDF est abîmé : une de ses pages ne se lit pas.")) }
        guard !order.isEmpty else { throw PDFTrouble(tr("Il faut garder au moins une page.")) }
        guard Set(order).count == order.count, order.allSatisfy(all.indices.contains) else {
            throw PDFTrouble(tr("La liste des pages ne correspond plus au PDF."))
        }
        let moved = order != Array(all.indices) || w.pages.contains { $0.turn % 360 != 0 }
        if drawn || moved {
            for i in order { keepLinks(all[i], u) }
            if let o = d.outlineRoot { keepLinks(o, u, 0) }
        }
        if moved {
            guard d.allowsDocumentAssembly else { throw PDFTrouble(tr("L'auteur de ce PDF interdit de changer ses pages.")) }
            arrange(d, all, order)
        }
        if drawn, !d.allowsDocumentChanges { throw PDFTrouble(tr("L'auteur de ce PDF interdit de le modifier.")) }
        for (i, item) in w.pages.enumerated() {
            let page = all[item.source], (media, crop) = boxes(page), old = turned(page.rotation)
            if item.turn % 360 != 0 { page.rotation = turned(old + item.turn) }
            guard let ink = page as? InkPage else { continue }
            if !item.marks.isEmpty, w.flat { flatten(ink) }
            if let l = w.words[item.source] {
                ink.add { c in
                    c.concatenate(upright(media: media, crop: crop, rotation: old + l.turn)); PDFScan.write(l.words, size(crop, old + l.turn), c)
                }
            }
            for m in item.marks {
                ink.add { c in
                    c.concatenate(upright(media: media, crop: crop, rotation: m.rotation)); m.draw(c)
                }
            }
            let r = old + item.turn
            if w.number, i > 0 || !opt("pdf.skipFirst") {
                let place = optI("pdf.numberPlace"), n = i + 1, total = w.pages.count
                ink.add { c in
                    c.concatenate(upright(media: media, crop: crop, rotation: r)); number(n, total, size(crop, r), place, c)
                }
            }
        }
        return d
    }

    /// Retire et range les pages. Un lien vers une page retirée part avec elle ; un titre du sommaire vise la page gardée qui suit.
    private static func arrange(_ d: PDFDocument, _ all: [PDFPage], _ order: [Int]) {
        let kept = Set(order), index = Dictionary(uniqueKeysWithValues: all.enumerated().map { (ObjectIdentifier($0.element), $0.offset) })
        func lost(_ p: PDFPage?) -> Int? { p.flatMap { index[ObjectIdentifier($0)] }.flatMap { kept.contains($0) ? nil : $0 } }
        if kept.count < all.count {
            for i in order {
                for a in all[i].annotations
                where a.kind == "Link" && lost(a.destination?.page ?? (a.action as? PDFActionGoTo)?.destination.page) != nil {
                    all[i].removeAnnotation(a)
                }
            }
            func walk(_ o: PDFOutline, _ depth: Int) {
                guard depth < 60 else { return }
                if let n = lost(o.destination?.page ?? (o.action as? PDFActionGoTo)?.destination.page),
                    let to = (n..<all.count).first(where: kept.contains) ?? order.max()
                {
                    o.destination = PDFDestination(page: all[to], at: CGPoint(x: kPDFDestinationUnspecifiedValue, y: kPDFDestinationUnspecifiedValue))
                }
                for k in 0..<o.numberOfChildren { if let c = o.child(at: k) { walk(c, depth + 1) } }
            }
            if let o = d.outlineRoot { walk(o, 0) }
            for i in all.indices.reversed() where !kept.contains(i) { d.removePage(at: i) }
        }
        var now = all.indices.filter(kept.contains), place = Dictionary(uniqueKeysWithValues: now.enumerated().map { ($0.element, $0.offset) })
        for (k, want) in order.enumerated() where now[k] != want {
            guard let at = place[want] else { continue }
            d.exchangePage(at: k, withPageAt: at)
            place[now[k]] = at
            place[want] = k
            now.swapAt(k, at)
        }
    }

    // MARK: Liens vers des fichiers

    /// Fichier visé par un lien, comme macOS l'a compris. Rien pour un lien web ou une page du même PDF.
    static func file(_ a: PDFAction?) -> URL? {
        // PDFKit promet toujours une adresse ici, mais n'en a pas quand le PDF est abîmé : la lire directement ferait quitter l'app.
        if let r = a as? PDFActionRemoteGoTo { return r.value(forKey: "URL") as? URL }
        return (a as? PDFActionURL)?.url.flatMap { PDFInside.local($0.absoluteString) ? $0 : nil }
    }
    /// macOS remplace « annexe.pdf » par son chemin complet, compté depuis le fichier ouvert, et oublie le nom du PDF d'un lien vers un autre PDF.
    /// Ici le fichier ouvert est une copie provisoire : le lien serait mort et montrerait ton dossier. On remet l'adresse d'origine.
    /// La page visée dans l'autre PDF se perd : PDFKit ne la lit pas.
    private static func keepLinks(_ p: PDFPage, _ from: URL) { for a in p.annotations { if let x = back(a.action, from) { a.action = x } } }
    private static func keepLinks(_ o: PDFOutline, _ from: URL, _ depth: Int) {
        if let x = back(o.action, from) { o.action = x }
        guard depth < 60 else { return }
        for k in 0..<o.numberOfChildren { if let c = o.child(at: k) { keepLinks(c, from, depth + 1) } }
    }
    private static func back(_ a: PDFAction?, _ from: URL) -> PDFAction? {
        file(a).flatMap { URL(string: near($0, from.deletingLastPathComponent())) }.map { PDFActionURL(url: $0) }
    }
    /// L'adresse telle qu'elle était écrite, comptée depuis le dossier du PDF ouvert.
    static func near(_ u: URL, _ dir: URL) -> String {
        guard u.isFileURL else { return u.absoluteString }
        let path = u.path(percentEncoded: true)
        for base in [dir, dir.resolvingSymlinksInPath(), URL(fileURLWithPath: "/private" + dir.path)] {
            let b = base.path(percentEncoded: true), full = b.hasSuffix("/") ? b : b + "/"
            guard path.hasPrefix(full) else { continue }
            let rest = String(path.dropFirst(full.count))
            // Un chemin complet, que macOS avait collé derrière notre dossier.
            return rest.hasPrefix("/") ? "file://" + rest : rest
        }
        return u.absoluteString
    }

    /// Champs, surlignages et notes deviennent du dessin. Les liens restent des liens.
    private static func flatten(_ p: InkPage) {
        let l = p.annotations.filter { !["Link", "Popup", ""].contains($0.kind) && $0.shouldDisplay }
        for a in p.annotations where a.kind != "Link" { p.removeAnnotation(a) }
        guard !l.isEmpty else { return }
        p.add { [unowned p] c in
            for a in l {
                c.saveGState()
                a.page = p
                a.draw(with: .mediaBox, in: c)
                a.page = nil
                c.restoreGState()
            }
        }
    }

    /// « 3 / 12 » en bas, avec un voile clair pour rester lisible sur une page sombre.
    private static func number(_ n: Int, _ total: Int, _ size: CGSize, _ place: Int, _ c: CGContext) {
        let em = min(40, max(6, min(size.width, size.height) * 0.015)), l = line("\(n) / \(total)", em),
            w = CTLineGetTypographicBounds(l, nil, nil, nil)
        let edge = em * 3, x = [(size.width - w) / 2, size.width - w - edge, edge][safe: place] ?? edge, y = em * 1.8
        c.setFillColor(CGColor(gray: 1, alpha: 0.7))
        c.addPath(
            CGPath(
                roundedRect: CGRect(x: x - em * 0.6, y: y - em * 0.5, width: w + em * 1.2, height: em * 1.7), cornerWidth: em * 0.5,
                cornerHeight: em * 0.5, transform: nil))
        c.fillPath()
        c.textMatrix = .identity
        c.textPosition = CGPoint(x: x, y: y)
        CTLineDraw(l, c)
    }
    static func line(_ s: String, _ size: CGFloat, _ color: CGColor = CGColor(gray: 0.25, alpha: 1)) -> CTLine {
        let font = CTFontCreateWithName("Helvetica" as CFString, size, nil)
        return CTLineCreateWithAttributedString(
            NSAttributedString(string: s, attributes: [.font: font, NSAttributedString.Key(kCTForegroundColorAttributeName as String): color]))
    }

    // MARK: Écrire

    /// Écrit à côté, relit, puis met à sa place : jamais de fichier à moitié écrit. `go` rend faux si on a demandé d'arrêter.
    static func save(_ d: PDFDocument, to: URL, go: () -> Bool = { true }) throws {
        let fm = FileManager.default
        let dir =
            (try? fm.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: to, create: true))
            ?? Scratch.url(.copy)
        Scratch.lend(dir)
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { Scratch.giveBack(dir) }
        guard go() else { throw PDFStop() }
        let part = dir.appending(path: "copie.pdf")
        guard d.write(to: part), let back = PDFDocument(url: part), back.isLocked || back.pageCount == d.pageCount else {
            throw PDFTrouble(tr("La copie n'a pas pu être écrite. Vérifie la place libre sur le disque."))
        }
        // Dernier moment pour renoncer : après, le fichier existe et on le dit.
        guard go() else { throw PDFStop() }
        try place(part, to)
    }
    static func place(_ part: URL, _ to: URL) throws {
        do {
            if FileManager.default.fileExists(atPath: to.path) {
                _ = try FileManager.default.replaceItemAt(to, withItemAt: part)
            } else {
                try FileManager.default.moveItem(at: part, to: to)
            }
        } catch {
            throw PDFTrouble(trWith("Impossible d'écrire dans « {1} ». Choisis un autre dossier.", to.deletingLastPathComponent().lastPathComponent))
        }
    }
}
