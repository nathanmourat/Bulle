import Foundation

/// Décompression Zstandard (RFC 8878), pour les paquets Anki récents : macOS ne la propose pas.
/// Un fichier abîmé lève une erreur, il ne fait jamais tomber Bulle.
struct Zstd {
    struct Bad: Error {}
    private struct Table { var log = 0, sym: [UInt8] = [], bits: [UInt8] = [], base: [Int] = [] }
    private struct Tree { var log = 0, sym: [UInt8] = [], bits: [UInt8] = [] }
    static let most = 1 << 30

    private let d: [UInt8]
    private var at = 0, out: [UInt8] = [], tree: Tree?, ll: Table?, of: Table?, ml: Table?, past = [1, 4, 8]

    static func open(_ d: Data) throws -> Data { var z = Zstd(d: [UInt8](d)); return try z.all() }
    static func packed(_ d: Data) -> Bool { d.starts(with: [0x28, 0xB5, 0x2F, 0xFD]) }
    private init(d: [UInt8]) { self.d = d }

    // MARK: Trames et blocs

    private mutating func little(_ n: Int) throws -> Int {
        guard n >= 0, at + n <= d.count else { throw Bad() }
        var v = 0; for i in 0..<n { v |= Int(d[at + i]) << (8 * i) }; at += n; return v
    }
    private mutating func all() throws -> Data {
        while at < d.count {
            let magic = try little(4)
            if magic & 0xFFFF_FFF0 == 0x184D_2A50 { let n = try little(4); guard at + n <= d.count else { throw Bad() }; at += n; continue }
            guard magic == 0xFD2F_B528 else { throw Bad() }
            try frame()
        }
        return Data(out)
    }
    private mutating func frame() throws {
        let h = try little(1), single = h >> 5 & 1 == 1
        if !single { _ = try little(1) }
        guard try little([0, 1, 2, 4][h & 3]) == 0 else { throw Bad() }       // dictionnaire inconnu
        at += [single ? 1 : 0, 2, 4, 8][h >> 6]                               // taille annoncée, pas utilisée
        tree = nil; ll = nil; of = nil; ml = nil; past = [1, 4, 8]
        let start = out.count; var last = false
        while !last {
            let b = try little(3), n = b >> 3; last = b & 1 == 1
            switch b >> 1 & 3 {
            case 0: guard at + n <= d.count else { throw Bad() }; out += d[at..<at + n]; at += n
            case 1: let x = UInt8(try little(1)); guard out.count + n <= Self.most else { throw Bad() }; out += [UInt8](repeating: x, count: n)
            case 2: guard at + n <= d.count else { throw Bad() }; let end = at + n; try block(end, start); at = end
            default: throw Bad()
            }
            guard out.count <= Self.most else { throw Bad() }
        }
        if h >> 2 & 1 == 1 { _ = try little(4) }
    }

    // MARK: Lecture bit à bit

    /// Les bits se lisent depuis la fin. Avant le début, on lit des zéros.
    private struct Back {
        let d: [UInt8], from: Int; var pos: Int
        init(_ d: [UInt8], _ a: Int, _ b: Int) throws { guard a < b, b <= d.count, d[b - 1] != 0 else { throw Bad() }; self.d = d; from = a; pos = (b - a) * 8 - d[b - 1].leadingZeroBitCount - 1 }
        mutating func read(_ n: Int) -> Int {
            pos -= n; if n == 0 { return 0 }
            let lost = max(0, -pos); guard lost < n else { return 0 }
            let want = n - lost, p = max(0, pos), skip = p & 7; var v = 0, got = 0, i = from + (p >> 3)
            if i + 8 <= d.count { v = Int(truncatingIfNeeded: d.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: i, as: UInt64.self) } >> UInt64(skip)); return (v & (1 << want - 1)) << lost }
            while got < want + skip { v |= Int(d[i]) << got; got += 8; i += 1; if i >= d.count { break } }
            return (v >> skip & (1 << want - 1)) << lost
        }
    }
    private static func high(_ x: Int) -> Int { Int.bitWidth - 1 - x.leadingZeroBitCount }

    // MARK: Tables

    private static func table(_ counts: [Int], _ log: Int) throws -> Table {
        let size = 1 << log; var t = Table(log: log, sym: .init(repeating: 0, count: size), bits: .init(repeating: 0, count: size), base: .init(repeating: 0, count: size)), next = counts, top = size - 1
        guard counts.reduce(0, { $0 + abs($1) }) == size, counts.count <= 256 else { throw Bad() }
        for (s, c) in counts.enumerated() where c == -1 { t.sym[top] = UInt8(s); top -= 1; next[s] = 1 }
        var p = 0; let step = (size >> 1) + (size >> 3) + 3
        for (s, c) in counts.enumerated() where c > 0 { for _ in 0..<c { t.sym[p] = UInt8(s); repeat { p = (p + step) & (size - 1) } while p > top } }
        guard p == 0 else { throw Bad() }
        for i in 0..<size { let s = Int(t.sym[i]), x = next[s]; next[s] += 1; let b = log - high(x); t.bits[i] = UInt8(b); t.base[i] = x << b - size }
        return t
    }
    /// Probabilités écrites à l'endroit ; avance jusqu'à l'octet suivant.
    private mutating func counts(_ most: Int, _ end: Int) throws -> Table {
        var bit = at * 8
        func read(_ n: Int) throws -> Int { guard (bit + n + 7) / 8 <= end else { throw Bad() }; var v = 0; for i in 0..<n { v |= Int(d[(bit + i) >> 3] >> UInt8((bit + i) & 7) & 1) << i }; bit += n; return v }
        let log = try read(4) + 5; guard log <= most else { throw Bad() }
        var left = 1 << log, c: [Int] = []
        while left > 0, c.count < 256 {
            let n = Self.high(left + 1) + 1, low = 1 << (n - 1) - 1, limit = 1 << n - 1 - (left + 1)
            // Le dernier bit peut manquer en fin de zone quand la valeur est courte.
            var v = try read(n - 1); if v >= limit { v |= try read(1) << (n - 1); if v > low { v -= limit } }
            let p = v - 1; left -= abs(p); c.append(p)
            if p == 0 { while true { let r = try read(2); c += [Int](repeating: 0, count: r); if r < 3 { break } } }
        }
        guard left == 0 else { throw Bad() }
        at = (bit + 7) / 8; return try Self.table(c, log)
    }

    // MARK: Littéraux

    private mutating func readTree(_ end: Int) throws {
        let h = try little(1); var w: [Int] = []
        if h >= 128 {
            let n = h - 127; guard at + (n + 1) / 2 <= end else { throw Bad() }
            for i in 0..<n { let b = Int(d[at + i / 2]); w.append(i % 2 == 0 ? b >> 4 : b & 15) }; at += (n + 1) / 2
        } else {
            let stop = at + h; guard stop <= end else { throw Bad() }
            let t = try counts(6, stop); var b = try Back(d, at, stop), x = b.read(t.log), y = b.read(t.log)
            guard b.pos >= 0 else { throw Bad() }
            while w.count < 255 {
                w.append(Int(t.sym[x])); x = t.base[x] + b.read(Int(t.bits[x])); if b.pos < 0 { w.append(Int(t.sym[y])); break }
                w.append(Int(t.sym[y])); y = t.base[y] + b.read(Int(t.bits[y])); if b.pos < 0 { w.append(Int(t.sym[x])); break }
            }
            at = stop
        }
        guard w.allSatisfy({ $0 <= 12 }) else { throw Bad() }
        let sum = w.reduce(0) { $0 + ($1 > 0 ? 1 << ($1 - 1) : 0) }; guard sum > 0 else { throw Bad() }
        let log = Self.high(sum) + 1, rest = 1 << log - sum; guard log <= 12, rest > 0, rest & (rest - 1) == 0 else { throw Bad() }
        w.append(Self.high(rest) + 1); guard w.count <= 256 else { throw Bad() }
        var t = Tree(log: log, sym: .init(repeating: 0, count: 1 << log), bits: .init(repeating: 0, count: 1 << log)), p = 0
        for k in 1...log { for (s, x) in w.enumerated() where x == k { let n = 1 << (k - 1); guard p + n <= t.sym.count else { throw Bad() }; for i in p..<p + n { t.sym[i] = UInt8(s); t.bits[i] = UInt8(log + 1 - k) }; p += n } }
        guard p == 1 << log else { throw Bad() }
        tree = t
    }
    private func stream(_ a: Int, _ b: Int, _ into: inout [UInt8], _ most: Int) throws {
        guard let t = tree else { throw Bad() }
        var r = try Back(d, a, b), s = r.read(t.log); let mask = 1 << t.log - 1
        while r.pos > -t.log { guard into.count < most else { throw Bad() }; into.append(t.sym[s]); let n = Int(t.bits[s]); s = (s << n | r.read(n)) & mask }
        guard r.pos == -t.log else { throw Bad() }
    }
    private mutating func literals(_ end: Int) throws -> [UInt8] {
        guard at < end else { throw Bad() }
        let b = Int(d[at]), kind = b & 3, f = b >> 2 & 3
        if kind < 2 {
            let n = f & 1 == 0 ? try little(1) >> 3 : try little(f == 1 ? 2 : 3) >> 4
            if kind == 1 { return [UInt8](repeating: UInt8(try little(1)), count: n) }
            guard at + n <= end else { throw Bad() }; defer { at += n }; return Array(d[at..<at + n])
        }
        let w = [10, 10, 14, 18][f], v = try little([3, 3, 4, 5][f]) >> 4; let size = v & (1 << w - 1), last = at + (v >> w); guard last <= end else { throw Bad() }
        if kind == 2 { try readTree(last) }
        var o: [UInt8] = []; o.reserveCapacity(size)
        if f == 0 { try stream(at, last, &o, size) } else {
            let a = try little(2), b = try little(2), c = try little(2); var p = at
            for n in [a, b, c] { guard p + n <= last else { throw Bad() }; try stream(p, p + n, &o, size); p += n }
            try stream(p, last, &o, size)
        }
        guard o.count == size else { throw Bad() }
        at = last; return o
    }

    // MARK: Séquences

    private static let llBase = Array(0...15) + [16, 18, 20, 22, 24, 28, 32, 40, 48, 64, 128, 256, 512, 1024, 2048, 4096, 8192, 16384, 32768, 65536]
    private static let llMore = [Int](repeating: 0, count: 16) + [1, 1, 1, 1, 2, 2, 3, 3, 4, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16]
    private static let mlBase = Array(3...34) + [35, 37, 39, 41, 43, 47, 51, 59, 67, 83, 99, 131, 259, 515, 1027, 2051, 4099, 8195, 16387, 32771, 65539]
    private static let mlMore = [Int](repeating: 0, count: 32) + [1, 1, 1, 1, 2, 2, 3, 3, 4, 4, 5, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16]
    private static let llFirst = try! table([4, 3, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 1, 1, 1, 2, 2, 2, 2, 2, 2, 2, 2, 2, 3, 2, 1, 1, 1, 1, 1, -1, -1, -1, -1], 6)
    private static let mlFirst = try! table([1, 4, 3, 2, 2, 2, 2, 2, 2] + [Int](repeating: 1, count: 37) + [Int](repeating: -1, count: 7), 6)
    private static let ofFirst = try! table([1, 1, 1, 1, 1, 1, 2, 2, 2] + [Int](repeating: 1, count: 15) + [Int](repeating: -1, count: 5), 5)

    private mutating func pick(_ mode: Int, _ first: Table, _ old: Table?, _ most: Int, _ end: Int) throws -> Table {
        switch mode {
        case 0: return first
        case 1: return Table(log: 0, sym: [UInt8(try little(1))], bits: [0], base: [0])
        case 2: return try counts(most, end)
        default: if let old { return old }; throw Bad()
        }
    }
    private mutating func block(_ end: Int, _ start: Int) throws {
        let lit = try literals(end); guard at < end else { throw Bad() }
        var n = try little(1); if n >= 128 { n = n < 255 ? (n - 128) << 8 + (try little(1)) : try little(2) + 0x7F00 }
        if n == 0 { out += lit; return }
        let m = try little(1), l = try pick(m >> 6 & 3, Self.llFirst, ll, 9, end), o = try pick(m >> 4 & 3, Self.ofFirst, of, 8, end), k = try pick(m >> 2 & 3, Self.mlFirst, ml, 9, end)
        ll = l; of = o; ml = k
        var b = try Back(d, at, end), x = b.read(l.log), y = b.read(o.log), z = b.read(k.log), used = 0
        for i in 0..<n {
            let a = Int(l.sym[x]), c = Int(o.sym[y]), e = Int(k.sym[z]); guard a < 36, e < 53, c < 32 else { throw Bad() }
            let v = 1 << c + b.read(c), len = Self.mlBase[e] + b.read(Self.mlMore[e]), run = Self.llBase[a] + b.read(Self.llMore[a])
            guard b.pos >= 0, used + run <= lit.count, out.count + run + len <= Self.most else { throw Bad() }
            if i < n - 1 { x = l.base[x] + b.read(Int(l.bits[x])); z = k.base[z] + b.read(Int(k.bits[z])); y = o.base[y] + b.read(Int(o.bits[y])) }
            var off = v - 3
            if v <= 3 {
                let q = v - 1 + (run == 0 ? 1 : 0); off = q < 3 ? past[q] : past[0] - 1
                if q > 1 { past[2] = past[1] }; if q > 0 { past[1] = past[0]; past[0] = off }
            } else { past = [off, past[0], past[1]] }
            out += lit[used..<used + run]; used += run
            guard off > 0, off <= out.count - start else { throw Bad() }
            var p = out.count - off
            if off >= len { out += out[p..<p + len] } else { for _ in 0..<len { out.append(out[p]); p += 1 } }
        }
        out += lit[used...]
    }
}
