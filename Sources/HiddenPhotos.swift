import Foundation

// Ce qu'une photo rangée dans un PDF garde en plus de ses points : notes, commentaires, vignettes, octets après la fin.

extension HiddenBytes {
    /// Morceaux à effacer d'une photo JPEG ou JPEG 2000. Rien si le format n'est pas reconnu : on ne peut alors pas dire qu'elle est propre.
    static func extras(_ d: ArraySlice<UInt8>) -> [Range<Int>]? {
        guard d.count > 12 else { return nil }
        let i = d.startIndex
        if d[i] == 0xFF, d[i + 1] == 0xD8 { return jpegExtras(d) }
        if d[i] == 0xFF, d[i + 1] == 0x4F { return waveExtras(d) }
        return big(d, i + 4, 4) == 0x6A50_2020 ? boxExtras(d) : nil
    }
    /// Vrai si ces morceaux disent quelque chose : des zéros, des blancs, du remplissage ou des notes techniques ne comptent pas.
    static func tells(_ d: ArraySlice<UInt8>, _ l: [Range<Int>]) -> Bool {
        l.contains { r in d[r].contains { ![0, 0x0A, 0x0D, 0x20, 0xFF].contains($0) } && !technical(d[r]) && !d[r].elementsEqual(noCaption) }
    }
    /// Bloc Photoshop que macOS ajoute à ses JPEG : aucune légende, et l'empreinte MD5 d'un texte vide.
    private static let noCaption: [UInt8] =
        Array("Photoshop 3.0\08BIM".utf8) + [4, 4, 0, 0, 0, 0, 0, 0] + Array("8BIM".utf8) + [4, 0x25, 0, 0, 0, 0, 0, 16]
        + [0xD4, 0x1D, 0x8C, 0xD9, 0x8F, 0, 0xB2, 4, 0xE9, 0x80, 9, 0x98, 0xEC, 0xF8, 0x42, 0x7E]
    /// Étiquettes Exif qui ne parlent que de l'image : codage des couleurs, sens, résolution, version du format, taille.
    /// Pour chacune, le type attendu : 3 et 4 pour un entier, 5 pour une fraction, 7 pour quatre octets.
    private static let plainTags: [Int: Set<Int>] = [
        0x0106: [3], 0x0112: [3], 0x011A: [5], 0x011B: [5], 0x0128: [3], 0x0213: [3], 0x8769: [4],
        0x9000: [7], 0x9101: [7], 0xA000: [7], 0xA001: [3], 0xA002: [3, 4], 0xA003: [3, 4], 0xA406: [3]
    ]
    /// Vrai pour un bloc Exif fait de ces seules étiquettes. Une vignette, un renvoi inattendu ou un octet inexpliqué, et le bloc compte.
    private static func technical(_ d: ArraySlice<UInt8>) -> Bool {
        guard d.starts(with: Array("Exif\0\0".utf8)) else { return false }
        let t = Array(d.dropFirst(6)), small = t.starts(with: [0x49, 0x49, 0x2A, 0])
        guard small || t.starts(with: [0x4D, 0x4D, 0, 0x2A]) else { return false }
        var rest = t
        /// Lit un nombre et le raye de ce qui reste à expliquer.
        func take(_ i: Int, _ n: Int) -> Int? {
            guard i >= 0, i <= t.count - n else { return nil }
            for k in i..<i + n { rest[k] = 0 }
            let b = t[i..<i + n]
            return (small ? Array(b.reversed()) : Array(b)).reduce(0) { $0 << 8 | Int($1) }
        }
        func list(_ i: Int, inner: Bool) -> Bool {
            guard let n = take(i, 2), n <= plainTags.count else { return false }
            for k in 0..<n {
                let at = i + 2 + 12 * k
                guard let tag = take(at, 2), let kind = take(at + 2, 2), let count = take(at + 4, 4), plainTags[tag]?.contains(kind) == true,
                    count == (kind == 7 ? 4 : 1), let v = take(at + 8, kind == 3 ? 2 : 4)
                else { return false }
                // Type de scène : zéro veut dire « ordinaire », le reste vient de l'appareil.
                if kind == 5 && take(v, 8) == nil || tag == 0xA406 && v != 0 { return false }
                if tag == 0x8769, inner || !list(v, inner: true) { return false }
            }
            return take(i + 2 + 12 * n, 4) == 0
        }
        guard take(0, 4) != nil, let first = take(4, 4), list(first, inner: false) else { return false }
        return rest.allSatisfy { $0 == 0 }
    }
    private static func big(_ d: ArraySlice<UInt8>, _ i: Int, _ n: Int) -> Int? {
        guard i >= d.startIndex, i <= d.endIndex - n else { return nil }
        return d[i..<i + n].reduce(0) { $0 << 8 | Int($1) }
    }

    /// Suit la photo bloc par bloc. Un bloc coupé ou des octets perdus entre deux blocs comptent aussi.
    private static func jpegExtras(_ d: ArraySlice<UInt8>) -> [Range<Int>]? {
        var out: [Range<Int>] = [], i = d.startIndex + 2, scan = false
        let end = d.endIndex
        while i < end {
            let from = i
            // Les points eux-mêmes : « FF 00 » et les repères D0 à D7 en font partie.
            while i + 1 < end, !(d[i] == 0xFF && d[i + 1] != 0 && d[i + 1] != 0xFF && !(scan && (0xD0...0xD7).contains(d[i + 1]))) { i += 1 }
            if !scan, d[from..<i].contains(where: { $0 != 0xFF }) { out.append(from..<i) }
            guard i + 1 < end else { return out }
            let m = d[i + 1]
            i += 2
            if m == 0xD9 { return i < end ? out + [i..<end] : out }
            if m == 1 || (0xD0...0xD8).contains(m) { continue }
            guard let n = big(d, i, 2), n >= 2 else { return nil }
            let body = i + 2..<max(i + 2, min(i + n, end))
            func starts(_ s: String) -> Bool { d[body].starts(with: Array(s.utf8)) }
            switch m {
            // Une vignette peut suivre les douze premiers octets.
            case 0xE0 where starts("JFIF\0"): if body.count > 12 { out.append(body.lowerBound + 12..<body.upperBound) }
            case 0xE2 where starts("ICC_PROFILE\0"): break
            case 0xEE where starts("Adobe"): if body.count > 12 { out.append(body.lowerBound + 12..<body.upperBound) }
            case 0xE0...0xEF, 0xFE: if !body.isEmpty { out.append(body) }
            default: break
            }
            i = body.upperBound
            scan = m == 0xDA
        }
        return out
    }

    /// JPEG 2000 rangé en boîtes : seules celles qui servent à dessiner restent.
    private static func boxExtras(_ d: ArraySlice<UInt8>) -> [Range<Int>]? {
        var out: [Range<Int>] = [], drawn = false
        func walk(_ r: Range<Int>, _ kept: Set<String>, _ deep: Bool) -> Bool {
            var i = r.lowerBound
            while i < r.upperBound {
                guard i + 8 <= r.upperBound, var n = big(d, i, 4) else { return false }
                let kind = String(decoding: d[i + 4..<i + 8], as: Unicode.ASCII.self)
                var head = 8
                if n == 1 {
                    guard i + 16 <= r.upperBound, big(d, i + 8, 2) == 0, let long = big(d, i + 10, 6) else { return false }
                    n = long
                    head = 16
                } else if n == 0 {
                    n = r.upperBound - i
                }
                guard n >= head, n <= r.upperBound - i else { return false }
                let body = i + head..<i + n
                if !kept.contains(kind) {
                    if !body.isEmpty { out.append(body) }
                } else if deep, kind == "jp2h" {
                    guard walk(body, ["ihdr", "bpcc", "colr", "pclr", "cmap", "cdef"], false) else { return false }
                } else if deep, kind == "jp2c" {
                    guard let l = waveExtras(d[body]) else { return false }
                    out += l
                    drawn = true
                }
                i += n
            }
            return true
        }
        return walk(d.startIndex..<d.endIndex, ["jP  ", "ftyp", "jp2h", "jp2c"], true) && drawn ? out : nil
    }
    /// Commentaires glissés dans les points d'un JPEG 2000, et ce qui suit sa fin.
    private static func waveExtras(_ d: ArraySlice<UInt8>) -> [Range<Int>]? {
        guard big(d, d.startIndex, 2) == 0xFF4F else { return nil }
        var out: [Range<Int>] = [], i = d.startIndex + 2, tile: Int?
        while let m = big(d, i, 2) {
            if m == 0xFFD9 { return i + 2 < d.endIndex ? out + [i + 2..<d.endIndex] : out }
            if m == 0xFF93 {
                // Les points d'un carreau. Longueur nulle : le dernier, qui va jusqu'à la fin.
                guard let t = tile, let n = big(d, t + 6, 4) else { return nil }
                guard n > 0 else { return out }
                guard n >= i + 2 - t, n <= d.endIndex - t else { return nil }
                i = t + n
                tile = nil
                continue
            }
            if m == 0xFF90 { tile = i }
            guard m >= 0xFF50, let n = big(d, i + 2, 2), n >= 2, i + 2 + n <= d.endIndex else { return nil }
            if m == 0xFF64, n > 4 { out.append(i + 6..<i + 2 + n) }
            i += 2 + n
        }
        return i == d.endIndex ? out : nil
    }
}
