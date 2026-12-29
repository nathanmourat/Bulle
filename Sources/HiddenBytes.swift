import Foundation

// Retire les données cachées d'une image en recopiant ses octets : les points ne sont ni relus ni recompressés.
// Chaque fonction rend nil si le fichier ne suit pas son format : on préfère ne rien faire que d'abîmer.

enum HiddenBytes {
    /// Petit bloc Exif qui ne contient que le sens de l'image.
    static func note(_ orientation: Int) -> [UInt8] {
        [0x4D, 0x4D, 0, 0x2A, 0, 0, 0, 8, 0, 1, 0x01, 0x12, 0, 3, 0, 0, 0, 1, 0, UInt8(min(8, max(1, orientation))), 0, 0, 0, 0, 0, 0]
    }
    private static let empty: [UInt8] = [0x4D, 0x4D, 0, 0x2A, 0, 0, 0, 8, 0, 0, 0, 0, 0, 0]
    private static func big(_ d: [UInt8], _ i: Int, _ n: Int) -> Int? {
        guard i >= 0, n >= 0, n < 8, i <= d.count - n else { return nil }
        return d[i..<i + n].reduce(0) { $0 << 8 | Int($1) }
    }
    private static func four(_ n: Int) -> [UInt8] { [UInt8(n >> 24 & 255), UInt8(n >> 16 & 255), UInt8(n >> 8 & 255), UInt8(n & 255)] }
    private static func name(_ d: [UInt8], _ i: Int) -> String? { i >= 0 && i <= d.count - 4 ? String(decoding: d[i..<i + 4], as: UTF8.self) : nil }

    // MARK: JPEG

    /// Garde les points, le profil de couleur et le sens. Coupe tout ce qui suit l'image (vignettes, vidéo cachée).
    static func jpeg(_ d: [UInt8], orientation: Int) -> [UInt8]? {
        guard d.count > 4, d[0] == 0xFF, d[1] == 0xD8 else { return nil }
        var out: [UInt8] = [0xFF, 0xD8], i = 2, scans = 0
        out.reserveCapacity(d.count)
        if orientation > 1 { out += [0xFF, 0xE1, 0, 34, 0x45, 0x78, 0x69, 0x66, 0, 0] + note(orientation) }
        while i < d.count {
            guard d[i] == 0xFF else { return nil }
            while i < d.count, d[i] == 0xFF { i += 1 }
            guard i < d.count else { return nil }
            let m = d[i]
            i += 1
            if m == 0xD9 { return scans > 0 ? out + [0xFF, 0xD9] : nil }
            guard let n = big(d, i, 2), n >= 2, i + n <= d.count, m >= 0xC0, !(0xD0...0xD8).contains(m) else { return nil }
            let body = d[(i + 2)..<(i + n)]
            switch m {
            case 0xE0 where body.starts(with: Array("JFIF\0".utf8)) && body.count >= 14: out += [0xFF, 0xE0, 0, 16] + body.prefix(12) + [0, 0]
            case 0xEE where body.starts(with: Array("Adobe".utf8)) && body.count >= 12: out += [0xFF, 0xEE, 0, 14] + body.prefix(12)
            case 0xE2 where body.starts(with: Array("ICC_PROFILE\0".utf8)): out += [0xFF, m] + d[i..<i + n]
            case 0xE0...0xEF, 0xFE: break
            default: out += [0xFF, m] + d[i..<i + n]
            }
            i += n
            if m == 0xDA {
                scans += 1
                let from = i
                while i + 1 < d.count, !(d[i] == 0xFF && d[i + 1] != 0 && !(0xD0...0xD7).contains(d[i + 1]) && d[i + 1] != 0xFF) { i += 1 }
                guard i + 1 < d.count else { return nil }
                out += d[from..<i]
            }
        }
        return nil
    }

    // MARK: PNG

    private static let pngKept: Set<String> = [
        "IHDR", "PLTE", "IDAT", "IEND", "tRNS", "cHRM", "gAMA", "iCCP", "sBIT", "sRGB", "cICP", "mDCV", "cLLI", "mDCv", "cLLi", "bKGD", "hIST",
        "pHYs", "sPLT", "acTL", "fcTL", "fdAT"
    ]
    static func crc(_ l: [UInt8]) -> Int {
        var c = UInt32.max
        for b in l { c ^= UInt32(b); for _ in 0..<8 { c = c & 1 == 1 ? c >> 1 ^ 0xEDB8_8320 : c >> 1 } }
        return Int(~c)
    }
    static func png(_ d: [UInt8], orientation: Int) -> [UInt8]? {
        guard d.count > 20, d.starts(with: [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]) else { return nil }
        var out = Array(d.prefix(8)), i = 8
        while let n = big(d, i, 4), let t = name(d, i + 4), i + 12 + n <= d.count {
            if pngKept.contains(t) { out += d[i..<i + 12 + n] }
            if t == "IHDR", orientation > 1 {
                let x = Array("eXIf".utf8) + note(orientation)
                out += four(x.count - 4) + x + four(crc(x))
            }
            i += 12 + n
            if t == "IEND" { return out }
        }
        return nil
    }

    // MARK: WebP

    static func webp(_ d: [UInt8], orientation: Int) -> [UInt8]? {
        guard name(d, 0) == "RIFF", name(d, 8) == "WEBP" else { return nil }
        var out = Array(d.prefix(12)), i = 12, seen = false
        while i + 8 <= d.count, let t = name(d, i) {
            let n = Int(d[i + 4]) | Int(d[i + 5]) << 8 | Int(d[i + 6]) << 16 | Int(d[i + 7]) << 24, end = i + 8 + n + n % 2
            guard end <= d.count || i + 8 + n == d.count else { return nil }
            if ["VP8 ", "VP8L", "VP8X", "ANIM", "ANMF", "ALPH", "ICCP"].contains(t) {
                let at = out.count
                out += d[i..<min(end, d.count)]
                if t == "VP8X", n >= 10 { out[at + 8] = out[at + 8] & 0b1111_0011 | (orientation > 1 ? 0b1000 : 0) }
                seen = seen || t.hasPrefix("VP8 ") || t == "VP8L" || t == "ANMF"
            }
            i = end
        }
        // Le sens ne peut s'écrire que dans la forme étendue du format.
        if orientation > 1 {
            guard name(out, 12) == "VP8X" else { return nil }
            let x = note(orientation)
            out += Array("EXIF".utf8) + [UInt8(x.count), 0, 0, 0] + x
        }
        let size = out.count - 8
        out.replaceSubrange(4..<8, with: four(size).reversed())
        return seen ? out : nil
    }

    // MARK: HEIC, AVIF

    private struct Part { let kind: String; let body: Range<Int> }
    private static func parts(_ d: [UInt8], _ r: Range<Int>) -> [Part]? {
        var out: [Part] = [], i = r.lowerBound
        while i < r.upperBound {
            guard var n = big(d, i, 4), let t = name(d, i + 4), i + 8 <= r.upperBound, out.count < 10_000 else { return nil }
            var head = 8
            if n == 1 {
                guard i + 16 <= r.upperBound, big(d, i + 8, 2) == 0, let long = big(d, i + 10, 6) else { return nil }
                n = long
                head = 16
            } else if n == 0 {
                n = r.upperBound - i
            }
            guard n >= head, n <= r.upperBound - i else { return nil }
            out.append(Part(kind: t, body: i + head..<i + n))
            i += n
        }
        return out
    }
    /// Efface sur place les blocs Exif et XMP : même longueur, donc rien d'autre ne bouge. Le sens de l'image est rangé ailleurs dans ce format.
    static func heic(_ d: [UInt8]) -> [UInt8]? {
        guard name(d, 4) == "ftyp", let top = parts(d, 0..<d.count), let meta = top.first(where: { $0.kind == "meta" })?.body, meta.count > 4,
            let l = parts(d, meta.lowerBound + 4..<meta.upperBound), let info = l.first(where: { $0.kind == "iinf" })?.body,
            let places = l.first(where: { $0.kind == "iloc" })?.body
        else { return nil }
        var kinds: [Int: String] = [:], out = d
        guard info.count > 8, let entries = parts(d, info.lowerBound + (d[info.lowerBound] == 0 ? 6 : 8)..<info.upperBound) else { return nil }
        for e in entries where e.kind == "infe" && e.body.count >= 12 {
            let v = d[e.body.lowerBound], wide = v >= 3 ? 4 : 2, at = e.body.lowerBound + 4
            guard v >= 2, let id = big(d, at, wide), let t = name(d, at + wide + 2) else { continue }
            kinds[id] = t
        }
        guard let blank = extents(d, places) else { return nil }
        let store = l.first { $0.kind == "idat" }?.body.lowerBound
        for (id, spots) in blank {
            guard let k = kinds[id], ["Exif", "mime", "uri "].contains(k) else { continue }
            var first = true
            for s in spots {
                guard let base = s.inside ? store : 0, base <= d.count, s.at <= d.count - base, s.count <= d.count - base - s.at else { return nil }
                let r = base + s.at..<base + s.at + s.count
                for i in r { out[i] = k == "mime" ? 0x20 : 0 }
                if k == "Exif", first, s.count >= 4 + empty.count {
                    out.replaceSubrange(r.lowerBound + 4..<r.lowerBound + 4 + empty.count, with: empty)
                }
                first = false
            }
        }
        for b in top where ["uuid", "free", "skip", "udta"].contains(b.kind) { for i in b.body { out[i] = 0 } }
        return out
    }
    private struct Spot { let at: Int; let count: Int; let inside: Bool }
    /// Table « iloc » : où sont rangés les octets de chaque élément.
    private static func extents(_ d: [UInt8], _ r: Range<Int>) -> [Int: [Spot]]? {
        guard r.count > 8 else { return nil }
        let v = Int(d[r.lowerBound]), sizes = Int(d[r.lowerBound + 4]) << 8 | Int(d[r.lowerBound + 5])
        let so = sizes >> 12, sl = sizes >> 8 & 15, sb = sizes >> 4 & 15, si = v > 0 ? sizes & 15 : 0
        guard v <= 2, [so, sl, sb, si].allSatisfy({ [0, 4, 8].contains($0) }) else { return nil }
        var i = r.lowerBound + 6, out: [Int: [Spot]] = [:]
        func take(_ n: Int) -> Int? {
            guard i + n <= r.upperBound else { return nil }
            defer { i += n }
            if n == 8 { return big(d, i, 2) == 0 ? big(d, i + 2, 6) : nil }
            return big(d, i, n)
        }
        guard let count = take(v < 2 ? 2 : 4), count < 100_000 else { return nil }
        for _ in 0..<count {
            guard let id = take(v < 2 ? 2 : 4), let way = v > 0 ? take(2) : 0, take(2) != nil, let base = take(sb), let n = take(2) else {
                return nil
            }
            var l: [Spot] = []
            for _ in 0..<n {
                guard take(si) != nil, let at = take(so), let c = take(sl) else { return nil }
                l.append(Spot(at: base + at, count: c, inside: way & 15 == 1))
            }
            if way & 15 < 2 { out[id] = l }
        }
        return out
    }

    // MARK: PDF

    private static func find(_ d: [UInt8], _ s: [UInt8], from: Int = 0) -> Int? {
        let from = max(0, from)
        guard !s.isEmpty, d.count - from >= s.count else { return nil }
        return d.withUnsafeBytes { p -> Int? in
            guard let top = p.baseAddress, let hit = memmem(top + from, p.count - from, s, s.count) else { return nil }
            return UnsafeRawPointer(hit) - top
        }
    }
    /// Efface la fiche du document écrite par macOS (logiciel, version du système, dates), sans changer la longueur du fichier.
    static func blankInfo(_ d: inout [UInt8]) -> Bool {
        let tail = max(0, d.count - 2048), end = String(decoding: d[tail...], as: Unicode.ASCII.self)
        guard let m = end.matches(of: /\/Info (\d{1,9}) (\d{1,5}) R/).last, let at = find(d, Array("\n\(m.1) \(m.2) obj".utf8)),
            let close = find(d, Array("endobj".utf8), from: at),
            let a = find(d, Array("<<".utf8), from: at), a < close, let b = (a..<close - 1).last(where: { d[$0] == 0x3E && d[$0 + 1] == 0x3E }), b > a
        else { return false }
        for i in a + 2..<b { d[i] = 0x20 }
        return true
    }
    /// Efface tout ce que les photos d'un PDF disent en plus de leurs points, sans changer la longueur du fichier.
    static func blankPhotos(_ d: inout [UInt8]) -> Int {
        var n = 0, from = 0
        while let s = stream(d, from) {
            from = max(s.body.upperBound, from + 1)
            guard s.about.contains("/Image"), s.about.contains("/DCTDecode") || s.about.contains("/JPXDecode") else { continue }
            let extras = extras(d[s.body]) ?? []
            for r in extras { for i in r { d[i] = 0 } }
            n += extras.isEmpty ? 0 : 1
        }
        return n
    }
    /// Prochain flux d'un PDF écrit par macOS : sa description et la place de ses octets.
    private static func stream(_ d: [UInt8], _ start: Int) -> (about: String, body: Range<Int>)? {
        var from = start
        while let at = find(d, Array("stream\n".utf8), from: from) {
            from = at + 7
            // Le mot peut aussi se trouver dans un texte : la description d'un flux finit toujours par « >> ».
            let low = max(start, at - 20_000), before = String(decoding: d[low..<at], as: Unicode.ASCII.self)
            guard before.hasSuffix(">>\n") || before.hasSuffix(">> "), let o = before.range(of: " obj", options: .backwards) else { continue }
            let about = String(before[o.upperBound...])
            if let m = about.firstMatch(of: /\/Length\s+(\d{1,12})(\s+\d+\s+R)?/), m.2 == nil, let n = Int(m.1), n <= d.count - from {
                return (about, from..<from + n)
            }
            return (about, from..<(find(d, Array("endstream".utf8), from: from) ?? d.count))
        }
        return nil
    }
}
