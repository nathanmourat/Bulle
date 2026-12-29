import AppKit
import PDFKit
import Vision

// Texte d'un PDF : pages scannées lues sur le Mac, et tableaux remis en lignes et colonnes.

enum PDFScan {
    /// Un mot et sa place, en points, comptée depuis le bas gauche de la page telle qu'on la voit.
    struct Word: Equatable { let text: String; let rect: CGRect }
    struct Page: Equatable { var turn = 0; var words: [Word] = [] }

    /// Vrai si la page n'a aucun texte à sélectionner alors que quelque chose y est dessiné.
    static func needed(_ p: PDFPage) -> Bool {
        guard !(p.string ?? "").contains(where: { $0.isLetter || $0.isNumber }) else { return false }
        guard let i = PDFPages.picture(p, side: 90, gray: true), let d = i.dataProvider?.data as Data? else { return false }
        var low = UInt8.max, high = UInt8.min
        for y in 0..<i.height { for x in 0..<i.width { let v = d[y * i.bytesPerRow + x]; low = min(low, v); high = max(high, v) } }
        return high - low > 12
    }

    /// Lit une page. Long : une à deux secondes, hors du fil principal.
    static func read(_ p: PDFPage, turn: Int) -> Page {
        let crop = PDFPages.boxes(p).crop, size = PDFPages.size(crop, p.rotation + turn)
        let side = min(5000, max(size.width, size.height) * optN("pdf.dpi") / 72)
        guard let i = PDFPages.picture(p, turn: turn, side: side, gray: true) else { return Page(turn: turn) }
        return Page(turn: turn, words: words(i, size))
    }
    static func words(_ i: CGImage, _ size: CGSize) -> [Word] {
        func scaled(_ r: CGRect) -> CGRect {
            CGRect(x: r.minX * size.width, y: r.minY * size.height, width: r.width * size.width, height: r.height * size.height)
        }
        return Reader.boxes(i).flatMap { t, line -> [Word] in
            let s = t.string, count = CGFloat(max(1, s.count))
            return s.split(whereSeparator: \.isWhitespace).map { part in
                let near = try? t.boundingBox(for: part.startIndex..<part.endIndex)?.boundingBox
                // Sans place précise, le mot prend sa part de la ligne.
                let a = CGFloat(s.distance(from: s.startIndex, to: part.startIndex)) / count, n = CGFloat(part.count) / count
                let share = CGRect(x: line.minX + line.width * a, y: line.minY, width: line.width * n, height: line.height)
                let good = near.map { $0.width > 0 && $0.width < max(line.width * 0.999, share.width * 1.5) } ?? false
                return Word(text: String(part), rect: scaled(good ? near ?? share : share))
            }
        }
    }

    /// Pose les mots en encre invisible : l'image reste devant les yeux, le texte se sélectionne et se cherche.
    static func write(_ l: [Word], _ size: CGSize, _ c: CGContext) {
        c.setTextDrawingMode(.invisible)
        for w in l where w.rect.width > 0.1 && w.rect.height > 0.1 && !w.text.isEmpty {
            // L'espace après le mot reste hors de son cadre : il sépare les mots quand on copie.
            let em = max(1, w.rect.height * 0.8), line = PDFPages.line(w.text + " ", em),
                width = CTLineGetTypographicBounds(line, nil, nil, nil) - CTLineGetTrailingWhitespaceWidth(line)
            guard width > 0 else { continue }
            c.saveGState()
            c.translateBy(x: w.rect.minX, y: w.rect.minY + w.rect.height * 0.2)
            c.scaleBy(x: w.rect.width / width, y: 1)
            c.textMatrix = .identity
            c.textPosition = .zero
            CTLineDraw(line, c)
            c.restoreGState()
        }
    }
}

enum PDFTable {
    /// Mots déjà écrits dans la page, avec leur place.
    static func words(_ p: PDFPage, turn: Int = 0) -> [PDFScan.Word] {
        guard let s = p.string as NSString?, s.length > 0 else { return [] }
        let (media, crop) = PDFPages.boxes(p), seen = PDFPages.upright(media: media, crop: crop, rotation: p.rotation + turn).inverted()
        var out: [PDFScan.Word] = [], text: [UInt16] = [], box = CGRect.null
        func close() {
            if !text.isEmpty, !box.isNull { out.append(.init(text: String(decoding: text, as: UTF16.self), rect: box)) }
            text = []
            box = .null
        }
        for i in 0..<min(s.length, 200_000) {
            let u = s.character(at: i)
            if let x = Unicode.Scalar(u), CharacterSet.whitespacesAndNewlines.contains(x) { close(); continue }
            // characterBounds(at:) compte autrement que le texte de la page : la sélection d'une lettre, elle, tombe juste.
            let r = (p.selection(for: NSRange(location: i, length: 1))?.bounds(for: p) ?? .zero).offsetBy(dx: -media.minX, dy: -media.minY).applying(
                seen)
            // Un saut dans la page sans espace écrit : c'est un autre mot.
            if !box.isNull, r.width > 0,
                abs(r.midY - box.midY) > max(r.height, box.height) * 0.6 || r.minX - box.maxX > max(r.height, box.height) * 0.6
                    || r.maxX < box.minX - 1
            {
                close()
            }
            text.append(u)
            if r.width > 0, r.height > 0 { box = box.union(r) }
        }
        close()
        return out
    }

    private struct Piece { var text: String; var rect: CGRect }

    /// Remet les mots en lignes et colonnes d'après leur place. `whole` : garde tout, sinon seulement le plus grand tableau trouvé.
    static func grid(_ words: [PDFScan.Word], whole: Bool = false) -> [[String]] {
        let l = words.filter {
            !$0.text.isEmpty && $0.rect.width.isFinite && $0.rect.height > 0 && $0.rect.height.isFinite && $0.rect.minX.isFinite
                && $0.rect.midY.isFinite
        }.prefix(20_000)
        guard !l.isEmpty else { return [] }
        let high = l.map(\.rect.height).sorted()[l.count / 2]
        var lines = pieces(Array(l), high)
        if !whole { lines = block(lines, high) }
        guard !lines.isEmpty else { return [] }
        let cols = columns(lines, high)
        let rows = lines.prefix(5000).map { line -> [String] in
            var cells = [String](repeating: "", count: cols.count)
            for p in line { let k = column(p.rect, cols); cells[k] += (cells[k].isEmpty ? "" : " ") + p.text }
            return cells
        }
        let used = cols.indices.filter { k in rows.contains { !$0[k].isEmpty } }
        return rows.map { r in used.map { r[$0] } }
    }

    /// Lignes du haut vers le bas ; dans chacune, les mots proches sont réunis.
    private static func pieces(_ l: [PDFScan.Word], _ high: CGFloat) -> [[Piece]] {
        var lines: [(mid: CGFloat, words: [PDFScan.Word])] = []
        for w in l.sorted(by: { $0.rect.midY > $1.rect.midY }) {
            if let e = lines.last, abs(e.mid - w.rect.midY) < max(w.rect.height, high) * 0.5 {
                lines[lines.count - 1].words.append(w)
            } else {
                lines.append((w.rect.midY, [w]))
            }
        }
        return lines.map { line in
            var out: [Piece] = []
            for w in line.words.sorted(by: { $0.rect.minX < $1.rect.minX }) {
                if let e = out.last, w.rect.minX - e.rect.maxX < high * 0.65 {
                    out[out.count - 1] = Piece(text: e.text + " " + w.text, rect: e.rect.union(w.rect))
                } else {
                    out.append(Piece(text: w.text, rect: w.rect))
                }
            }
            return out
        }
    }

    /// Le plus grand groupe de lignes voisines qui ont au moins deux morceaux. Une ligne seule entre deux est gardée.
    private static func block(_ lines: [[Piece]], _ high: CGFloat) -> [[Piece]] {
        func mid(_ l: [Piece]) -> CGFloat { l.map(\.rect.midY).reduce(0, +) / CGFloat(max(1, l.count)) }
        let gaps = zip(lines, lines.dropFirst()).map { mid($0) - mid($1) }.sorted(),
            step = max(high * 1.2, gaps.isEmpty ? high : gaps[gaps.count / 2])
        var best: [[Piece]] = [], now: [[Piece]] = []
        func size(_ l: [[Piece]]) -> Int { l.reduce(0) { $0 + $1.count } }
        func close() {
            while let e = now.last, e.count < 2 { now.removeLast() }
            if size(now) > size(best) { best = now }
            now = []
        }
        for l in lines {
            if let e = now.last, mid(e) - mid(l) > step * 2.6 || e.count < 2 && l.count < 2 { close() }
            if l.count > 1 || !now.isEmpty { now.append(l) }
        }
        close()
        return best.count > 1 ? best : []
    }

    /// Bandes verticales occupées. Les lignes incomplètes (titre à cheval, cases vides) ne comptent pas.
    private static func columns(_ lines: [[Piece]], _ high: CGFloat) -> [ClosedRange<CGFloat>] {
        let most = lines.map(\.count).max() ?? 1, full = lines.filter { $0.count * 10 >= most * 6 }, spare = full.count / 8
        var ends: [(x: CGFloat, d: Int)] = full.flatMap { $0.flatMap { [($0.rect.minX, 1), ($0.rect.maxX, -1)] } }
        ends.sort { ($0.x, -$0.d) < ($1.x, -$1.d) }
        var depth = 0, from: CGFloat?, out: [ClosedRange<CGFloat>] = []
        for e in ends {
            depth += e.d
            if depth > spare, from == nil { from = e.x } else if depth <= spare, let a = from { out.append(a...max(a, e.x)); from = nil }
        }
        // Des colonnes qui se touchent d'une ligne à l'autre : on se cale sur les lignes les plus courantes.
        let counts = Dictionary(grouping: lines.map(\.count).filter { $0 > 1 }, by: { $0 }).mapValues(\.count)
        if let usual = counts.max(by: { ($0.value, $0.key) < ($1.value, $1.key) })?.key, out.count < usual {
            let model = lines.filter { $0.count == usual }
            out = (0..<usual).map { k in
                let mids = model.map { $0[k].rect.midX }.sorted(), m = mids[mids.count / 2],
                    half = model.map { $0[k].rect.width }.min().map { $0 / 2 } ?? 0
                return (m - half)...(m + half)
            }
        }
        return Array(out.prefix(200)).isEmpty ? [0...1] : Array(out.prefix(200))
    }
    private static func column(_ r: CGRect, _ cols: [ClosedRange<CGFloat>]) -> Int {
        if let k = cols.firstIndex(where: { r.minX <= $0.upperBound && r.maxX >= $0.lowerBound }),
            r.width > (cols[k].upperBound - cols[k].lowerBound) * 1.6
        {
            return k
        }
        func score(_ c: ClosedRange<CGFloat>) -> CGFloat {
            let shared = min(r.maxX, c.upperBound) - max(r.minX, c.lowerBound)
            return shared > 0 ? shared : -abs(r.midX - (c.lowerBound + c.upperBound) / 2) - 1
        }
        return cols.indices.max { score(cols[$0]) < score(cols[$1]) } ?? 0
    }

    // MARK: Sorties

    /// « 1,234.5 » devient « 1 234,5 » et « 1,100 » devient « 1 100 » : Excel en français lirait 1,1. Une date ou une version ne change pas.
    /// Un signe, une monnaie, des parenthèses comptables ou un pour cent peuvent entourer le nombre.
    static func comma(_ s: String) -> String {
        // Des milliers déjà écrits avec une espace ou une apostrophe restent tels quels : seul le point change.
        let number = #/
            [-+−(]?\s?[$€£]?\s?[-+−]?
            ([1-9]\d{0,2}(,\d{3})+(\.\d+)?|[1-9]\d{0,2}([\u{20}\u{A0}\u{202F}\u{2009}\u{2007}'’]\d{3})+\.\d+|\d+\.\d+)
            \s?[%$€£]?\)?
            /#
        guard s.wholeMatch(of: number) != nil else { return s }
        return TextNumbers.french(s)
    }
    /// Un tableur calcule ce qui commence par « = » ou « @ » : une apostrophe devant en fait du simple texte.
    static func plain(_ s: String) -> String {
        guard let f = s.first else { return s }
        let next = s.dropFirst().first
        return "=@".contains(f) || "+-".contains(f) && (next?.isLetter ?? false) ? "'" + s : s
    }
    /// Pour Excel en français : points-virgules, guillemets doublés, accents reconnus grâce à la marque du début.
    static func csv(_ g: [[String]]) -> String {
        "\u{feff}" + g.map { CodeCSV.write([$0.map(plain)], sep: ";") + "\r\n" }.joined()
    }
    /// Pour coller : une tabulation entre les cases. L'espace fine des milliers reste, comme dans le fichier `.csv`.
    static func tabs(_ g: [[String]]) -> String {
        g.map { $0.map { plain($0).split { $0.isWhitespace && $0 != "\u{202f}" }.joined(separator: " ") }.joined(separator: "\t") }.joined(separator: "\n")
    }
}
