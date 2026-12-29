import AppKit
import CryptoKit
import ImageIO

/// Signature manuscrite : des traits faits à la souris, ou un masque gris tiré d'une photo. La couleur se choisit en la posant.
/// C'est une image. Elle n'a pas la valeur d'une signature électronique certifiée.
struct Signature: Codable, Equatable {
    /// Traits, en parts de la largeur : x de 0 à 1, y vers le haut.
    var strokes: [[CGPoint]] = []
    var pen = 0.01
    /// Hauteur divisée par la largeur.
    var ratio = 0.4
    /// PNG gris : blanc où il y a de l'encre.
    var mask: Data?

    static let black = CGColor(srgbRed: 0.07, green: 0.07, blue: 0.09, alpha: 1), blue = CGColor(srgbRed: 0.06, green: 0.18, blue: 0.56, alpha: 1)

    // MARK: Traits

    /// Cadre les traits au plus juste. Rien si on n'a fait qu'un point.
    init?(strokes l: [[CGPoint]], pen width: Double) {
        let l = l.filter { !$0.isEmpty }, all = l.flatMap { $0 }.filter { $0.x.isFinite && $0.y.isFinite }
        guard let a = all.map(\.x).min(), let b = all.map(\.x).max(), let c = all.map(\.y).min(), let d = all.map(\.y).max(),
            max(b - a, d - c) > width * 3
        else { return nil }
        let box = CGRect(x: a, y: c, width: b - a, height: d - c).insetBy(dx: -width, dy: -width)
        strokes = l.map { $0.map { CGPoint(x: ($0.x - box.minX) / box.width, y: ($0.y - box.minY) / box.width) } }
        pen = width / box.width
        ratio = box.height / box.width
    }
    /// Une courbe douce qui passe par le milieu de chaque paire de points.
    static func path(_ s: [CGPoint]) -> CGPath {
        let p = CGMutablePath()
        guard let first = s.first, let last = s.last else { return p }
        p.move(to: first)
        if s.count < 3 { p.addLine(to: last == first ? CGPoint(x: first.x + 0.0001, y: first.y) : last); return p }
        for i in 1..<s.count - 1 { p.addQuadCurve(to: CGPoint(x: (s[i].x + s[i + 1].x) / 2, y: (s[i].y + s[i + 1].y) / 2), control: s[i]) }
        p.addLine(to: last)
        return p
    }

    // MARK: Dessin

    private static let pictures: NSCache<NSData, CGImage> = {
        let c = NSCache<NSData, CGImage>()
        c.totalCostLimit = 16 << 20
        return c
    }()
    private var picture: CGImage? {
        guard let mask else { return nil }
        if let i = Self.pictures.object(forKey: mask as NSData) { return i }
        guard let s = CGImageSourceCreateWithData(mask as CFData, nil), let i = CGImageSourceCreateImageAtIndex(s, 0, nil), i.width <= 4000,
            i.height <= 4000,
            let c = CGContext(
                data: nil, width: i.width, height: i.height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceGray(),
                bitmapInfo: CGImageAlphaInfo.none.rawValue)
        else { return nil }
        c.draw(i, in: CGRect(x: 0, y: 0, width: i.width, height: i.height))
        guard let gray = c.makeImage() else { return nil }
        Self.pictures.setObject(gray, forKey: mask as NSData, cost: gray.bytesPerRow * gray.height)
        return gray
    }
    func draw(_ c: CGContext, in r: CGRect, _ color: CGColor) {
        c.saveGState()
        defer { c.restoreGState() }
        if let i = picture {
            c.interpolationQuality = .high
            c.clip(to: r, mask: i)
            c.setFillColor(color)
            c.fill(r)
            return
        }
        c.translateBy(x: r.minX, y: r.minY)
        c.scaleBy(x: r.width, y: r.width)
        c.setStrokeColor(color)
        c.setLineWidth(pen)
        c.setLineCap(.round)
        c.setLineJoin(.round)
        for s in strokes { c.addPath(Self.path(s)); c.strokePath() }
    }

    // MARK: Photo d'une signature sur papier

    /// Retire le papier, même mal éclairé, et garde le trait. Rien si la photo ne contient pas de trait net.
    init?(photo i: CGImage) {
        let k = min(1, 1400 / CGFloat(max(i.width, i.height))), w = Int(CGFloat(i.width) * k), h = Int(CGFloat(i.height) * k)
        guard w >= 24, h >= 16,
            let c = CGContext(
                data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w, space: CGColorSpaceCreateDeviceGray(),
                bitmapInfo: CGImageAlphaInfo.none.rawValue)
        else { return nil }
        c.setFillColor(gray: 1, alpha: 1)
        c.fill(CGRect(x: 0, y: 0, width: w, height: h))
        c.interpolationQuality = .high
        c.draw(i, in: CGRect(x: 0, y: 0, width: w, height: h))
        guard let p = c.data?.assumingMemoryBound(to: UInt8.self) else { return nil }
        let gray = Array(UnsafeBufferPointer(start: p, count: w * h))
        guard let (ink, box) = Self.ink(gray, w, h) else { return nil }
        var cut = [UInt8](repeating: 0, count: box.w * box.h)
        for y in 0..<box.h { for x in 0..<box.w { cut[y * box.w + x] = ink[(y + box.y) * w + x + box.x] } }
        guard let d = CGDataProvider(data: Data(cut) as CFData),
            let g = CGImage(
                width: box.w, height: box.h, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: box.w, space: CGColorSpaceCreateDeviceGray(),
                bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue),
                provider: d, decode: nil, shouldInterpolate: true, intent: .defaultIntent),
            let png = NSBitmapImageRep(cgImage: g).representation(using: .png, properties: [:])
        else { return nil }
        mask = png
        ratio = Double(box.h) / Double(box.w)
    }

    /// Encre de 0 à 255 pour chaque point, et le cadre du trait.
    static func ink(_ gray: [UInt8], _ w: Int, _ h: Int) -> (ink: [UInt8], box: (x: Int, y: Int, w: Int, h: Int))? {
        guard w > 0, h > 0, gray.count == w * h else { return nil }
        let paper = paper(gray, w, h)
        var dark = [Float](repeating: 0, count: w * h)
        for i in 0..<w * h { dark[i] = max(0, 1 - Float(gray[i]) / max(1, paper[i])) }
        // Le trait le plus sombre donne l'échelle : un stylo pâle se lit aussi bien qu'un feutre.
        let step = max(1, w * h / 200_000), sample = stride(from: 0, to: w * h, by: step).map { dark[$0] }.sorted(),
            top = sample[min(sample.count - 1, sample.count * 998 / 1000)]
        guard top > 0.16 else { return nil }
        let low = max(0.1, top * 0.35), high = max(low + 0.05, top * 0.65)
        var ink = dark.map { v -> UInt8 in
            let t = min(1, max(0, (v - low) / (high - low))); return UInt8(t * t * (3 - 2 * t) * 255)
        }
        clean(&ink, w, h)
        var a = w, b = -1, c = h, d = -1, n = 0
        for y in 0..<h { for x in 0..<w where ink[y * w + x] > 127 { a = min(a, x); b = max(b, x); c = min(c, y); d = max(d, y); n += 1 } }
        guard b - a >= 10, d >= c, n * 2 < (b - a + 1) * (d - c + 1) || d - c < 12 else { return nil }
        let m = 3
        a = max(0, a - m); c = max(0, c - m); b = min(w - 1, b + m); d = min(h - 1, d + m)
        return (ink, (a, c, b - a + 1, d - c + 1))
    }

    /// Clarté du papier autour de chaque point : le plus clair du voisinage, puis lissé. Suit une ombre ou un éclairage de côté.
    private static func paper(_ g: [UInt8], _ w: Int, _ h: Int) -> [Float] {
        let cell = max(4, max(w, h) / 120), sw = (w + cell - 1) / cell, sh = (h + cell - 1) / cell
        var small = [Float](repeating: 0, count: sw * sh)
        for y in 0..<h { for x in 0..<w { let k = y / cell * sw + x / cell; small[k] = max(small[k], Float(g[y * w + x])) } }
        func pass(_ l: [Float], _ r: Int, _ f: (ArraySlice<Float>) -> Float) -> [Float] {
            var a = l, b = l
            for y in 0..<sh { for x in 0..<sw { a[y * sw + x] = f(l[(y * sw + max(0, x - r))...(y * sw + min(sw - 1, x + r))]) } }
            for x in 0..<sw {
                let col = (0..<sh).map { a[$0 * sw + x] }
                for y in 0..<sh { b[y * sw + x] = f(col[max(0, y - r)...min(sh - 1, y + r)]) }
            }
            return b
        }
        small = pass(small, 3) { $0.max() ?? 255 }
        small = pass(small, 3) { $0.reduce(0, +) / Float(max(1, $0.count)) }
        var out = [Float](repeating: 255, count: w * h)
        for y in 0..<h {
            let fy = min(Float(sh - 1), max(0, (Float(y) + 0.5) / Float(cell) - 0.5)), y0 = Int(fy), y1 = min(sh - 1, y0 + 1), ty = fy - Float(y0)
            for x in 0..<w {
                let fx = min(Float(sw - 1), max(0, (Float(x) + 0.5) / Float(cell) - 0.5)), x0 = Int(fx), x1 = min(sw - 1, x0 + 1), tx = fx - Float(x0)
                let a = small[y0 * sw + x0] * (1 - tx) + small[y0 * sw + x1] * tx, b = small[y1 * sw + x0] * (1 - tx) + small[y1 * sw + x1] * tx
                out[y * w + x] = a * (1 - ty) + b * ty
            }
        }
        return out
    }

    /// Retire les poussières, et ce qui touche le bord de la photo (bord de feuille, table) quand il reste autre chose.
    private static func clean(_ ink: inout [UInt8], _ w: Int, _ h: Int) {
        var label = [Int32](repeating: 0, count: w * h), sizes: [Int] = [0], edge: [Bool] = [false], todo: [Int] = []
        for start in 0..<w * h where ink[start] > 100 && label[start] == 0 {
            let id = Int32(sizes.count)
            sizes.append(0)
            edge.append(false)
            label[start] = id
            todo = [start]
            while let i = todo.popLast() {
                let x = i % w, y = i / w
                sizes[Int(id)] += 1
                if x == 0 || y == 0 || x == w - 1 || y == h - 1 { edge[Int(id)] = true }
                for dy in -1...1 {
                    for dx in -1...1 {
                        let nx = x + dx, ny = y + dy
                        guard nx >= 0, ny >= 0, nx < w, ny < h, ink[ny * w + nx] > 100, label[ny * w + nx] == 0 else { continue }
                        label[ny * w + nx] = id
                        todo.append(ny * w + nx)
                    }
                }
            }
        }
        let dust = max(12, w * h / 60_000), inside = zip(sizes, edge).filter { !$1 && $0 >= dust }.map(\.0).reduce(0, +)
        let keep = sizes.indices.map { sizes[$0] >= dust && !(edge[$0] && inside >= 150) }
        let old = ink
        for y in 0..<h {
            for x in 0..<w where old[y * w + x] > 0 {
                // Le bord doux d'un trait gardé reste ; tout le reste part.
                var near = false
                for dy in -1...1 where !near {
                    for dx in -1...1 {
                        let nx = x + dx, ny = y + dy
                        if nx >= 0, ny >= 0, nx < w, ny < h, keep[Int(label[ny * w + nx])] { near = true; break }
                    }
                }
                if !near { ink[y * w + x] = 0 }
            }
        }
    }
}

extension PDFMark {
    /// « Fait à …, le … » au-dessus, la signature en dessous, dans le cadre posé.
    func draw(_ c: CGContext) {
        let color = blue ? Signature.blue : Signature.black
        ink.draw(c, in: rect, color)
        guard !note.isEmpty else { return }
        let em = Self.em(rect), l = PDFPages.line(note, em, Signature.black)
        c.textMatrix = .identity
        c.textPosition = CGPoint(x: rect.minX, y: rect.maxY + em * 0.6)
        CTLineDraw(l, c)
    }
    static func em(_ r: CGRect) -> CGFloat { min(14, max(7, r.width * 0.075)) }
    /// Place prise avec la mention.
    var whole: CGRect {
        guard !note.isEmpty else { return rect }
        let em = Self.em(rect), w = CTLineGetTypographicBounds(PDFPages.line(note, em), nil, nil, nil)
        return CGRect(x: rect.minX, y: rect.minY, width: max(rect.width, w), height: rect.height + em * 1.7)
    }
    /// Déplace la marque pour qu'elle reste dans la page.
    func inside(_ page: CGSize) -> PDFMark {
        var m = self
        let r = whole
        m.rect.origin.x += max(0, 4 - r.minX) - max(0, r.maxX - (page.width - 4))
        m.rect.origin.y += max(0, 4 - r.minY) - max(0, r.maxY - (page.height - 4))
        m.rect.origin.x = max(0, m.rect.minX)
        m.rect.origin.y = max(0, m.rect.minY)
        return m
    }
}

/// Signature gardée sur ce Mac, chiffrée avec une clé rangée dans le trousseau. Lue seulement quand on s'en sert.
enum SignatureBook {
    static var file = Store.folder.appending(path: "ma-signature.bulle")
    /// Remplaçables : pendant un essai, ni le trousseau ni Touch ID ne sont appelés.
    static var key: () -> SymmetricKey? = {
        #if DEBUG
        if Unseen.on { return SymmetricKey(data: Data(repeating: 7, count: 32)) }
        #endif
        return ClipVault.secret()
    }
    static var gate: (String, @escaping (Bool) -> Void) -> Void = { why, then in
        #if DEBUG
        if Unseen.on { then(true); return }
        #endif
        Safe.unlock(why, then)
    }
    /// Compte les changements, pour que les fenêtres ouvertes relisent la signature.
    static let bell = Box(0)
    static var exists: Bool { FileManager.default.fileExists(atPath: file.path) }

    static func write(_ s: Signature) -> Bool {
        guard let k = key(), let j = try? JSONEncoder().encode(s), let d = ClipVault.seal(j, k) else { return false }
        guard (try? d.write(to: file, options: .atomic)) != nil else { return false }
        bell.v += 1
        return true
    }
    static func read() -> Signature? {
        guard let d = try? Data(contentsOf: file), let k = key(), let j = ClipVault.open(d, k),
            var s = try? JSONDecoder().decode(Signature.self, from: j)
        else { return nil }
        guard s.ratio.isFinite, s.ratio > 0, s.ratio < 50, s.pen.isFinite else { return nil }
        s.strokes = Array(s.strokes.prefix(2000))
        return s
    }
    /// Demande Touch ID si c'est réglé, puis rend la signature. Rien et un message si elle n'est plus lisible.
    static func use(_ then: @escaping (Signature?) -> Void) {
        guard exists else { then(nil); return }
        func give() {
            let s = read()
            if s == nil {
                Toast.show("signature", "Ta signature ne se lit plus sur ce Mac : sa clé a changé. Refais-la dans « Ma signature ».", seconds: 7)
            }
            then(s)
        }
        guard opt("pdf.signLock") else { give(); return }
        gate(tr("utiliser ta signature")) { if $0 { give() } else { then(nil) } }
    }
    static func erase() { try? FileManager.default.removeItem(at: file); bell.v += 1 }
    /// Écrit le réglage. Remplaçable : un essai ne touche pas aux vrais réglages.
    static var setLock: (Bool) -> Void = { setOpt("pdf.signLock", $0) }
    /// Vrai pendant que Bulle change elle-même le réglage, et tant que la question est posée.
    private static var settling = false, asking = false
    private static func settle(_ on: Bool) {
        settling = true
        setLock(on)
        settling = false
    }
    /// Couper la protection demande Touch ID. Elle reste active, et enregistrée comme telle, tant que la réponse n'est pas oui :
    /// ignorer la question ou forcer Bulle à quitter ne la contourne pas.
    static func lockChanged() {
        guard !settling, !opt("pdf.signLock"), exists else { return }
        settle(true)
        guard !asking else { return }
        asking = true
        gate(tr("ne plus protéger ta signature")) { yes in
            asking = false
            if yes { settle(false) }
        }
    }
}
