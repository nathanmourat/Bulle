import CoreServices
import Darwin
import Foundation
import SystemConfiguration

// Ce que Bulle demandait à des programmes externes (mdfind, route, ping, ps), lu directement dans macOS : rien à lancer, rien à relire.

/// Recherche dans l'index Spotlight, à appeler hors du fil principal.
final class Spotlight {
    private let query: MDQuery?
    private let lock = NSLock()
    private var ended = false

    /// La même écriture que mdfind : « kMDItemFSSize > 500000000 ».
    init(_ text: String, in root: String, max: Int = 5000) {
        query = MDQueryCreate(kCFAllocatorDefault, text as CFString, nil, nil)
        guard let query else { return }
        MDQuerySetSearchScope(query, [root] as CFArray, 0)
        MDQuerySetMaxCount(query, max)
    }
    /// Chemins trouvés. Vide si la recherche est mal écrite ou arrêtée.
    func paths() -> [String] {
        guard let query, !lock.withLock({ ended }), MDQueryExecute(query, CFOptionFlags(kMDQuerySynchronous.rawValue)) else { return [] }
        MDQueryDisableUpdates(query)
        defer { MDQueryStop(query) }
        var out: [String] = []
        for i in 0..<MDQueryGetResultCount(query) {
            if lock.withLock({ ended }) { return [] }
            guard let p = MDQueryGetResultAtIndex(query, i) else { continue }
            let item = Unmanaged<MDItem>.fromOpaque(p).takeUnretainedValue()
            if let s = MDItemCopyAttribute(item, kMDItemPath) as? String { out.append(s) }
        }
        return out
    }
    /// Une nouvelle lettre est tapée : cette recherche ne sert plus.
    func stop() {
        lock.withLock { ended = true }
        if let query { MDQueryStop(query) }
    }
    /// Pour une recherche qu'on n'arrête pas : le résultat arrive hors du fil principal.
    static func find(_ text: String, in root: String = NSHomeDirectory(), max: Int = 5000, _ then: @escaping ([String]) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async { then(Spotlight(text, in: root, max: max).paths()) }
    }
}

/// Par où passe Internet en ce moment : l'adresse de la box et le nom de la carte réseau (en0…).
enum Route {
    static var now: (gateway: String, device: String)? {
        guard let d = SCDynamicStoreCopyValue(nil, "State:/Network/Global/IPv4" as CFString) as? [String: Any], let g = d["Router"] as? String,
            let i = d["PrimaryInterface"] as? String
        else { return nil }
        return (g, i)
    }
}

/// Noms courts de tous les programmes en cours.
enum Running {
    static var names: Set<String> {
        var ids = [pid_t](repeating: 0, count: 8192), name = [CChar](repeating: 0, count: 256), out = Set<String>()
        let n = proc_listallpids(&ids, Int32(ids.count * MemoryLayout<pid_t>.stride))
        for i in ids.prefix(Int(max(0, n))) where i > 0 && proc_name(i, &name, 256) > 0 { out.insert(String(cString: name)) }
        return out
    }
}

/// Petits paquets de mesure (ICMP), sans droit particulier ni programme à lancer.
enum Echo {
    struct Result: Equatable { var ms = 0.0, jitter = 0.0, loss = 100.0 }

    /// `count` paquets, un toutes les `every` secondes ; la dernière réponse est attendue `late` secondes.
    static func measure(_ host: String, count: Int, every: Double, late: Double = 2) async -> Result {
        await withCheckedContinuation { c in
            DispatchQueue.global(qos: .utility).async { c.resume(returning: run(host, count, every, late)) }
        }
    }
    /// Moyenne, écart type et part de paquets perdus.
    static func sum(_ times: [Double], of count: Int) -> Result {
        guard !times.isEmpty, count > 0 else { return Result() }
        let m = times.reduce(0, +) / Double(times.count), v = times.map { ($0 - m) * ($0 - m) }.reduce(0, +) / Double(times.count)
        return Result(ms: m, jitter: v.squareRoot(), loss: 100 * Double(count - min(count, times.count)) / Double(count))
    }
    static func checksum(_ b: [UInt8]) -> UInt16 {
        var s: UInt32 = 0
        for i in stride(from: 0, to: b.count, by: 2) { s += UInt32(b[i]) << 8 | (i + 1 < b.count ? UInt32(b[i + 1]) : 0) }
        while s >> 16 != 0 { s = s & 0xFFFF + s >> 16 }
        return ~UInt16(truncatingIfNeeded: s)
    }
    private static func run(_ host: String, _ count: Int, _ every: Double, _ late: Double) -> Result {
        var hints = addrinfo(), list: UnsafeMutablePointer<addrinfo>?
        hints.ai_family = AF_INET
        hints.ai_socktype = SOCK_DGRAM
        guard getaddrinfo(host, nil, &hints, &list) == 0, let a = list?.pointee, let to = a.ai_addr else { return Result() }
        defer { freeaddrinfo(list) }
        let s = socket(AF_INET, SOCK_DGRAM, IPPROTO_ICMP)
        guard s >= 0 else { return Result() }
        defer { close(s) }
        let mark = [UInt8](withUnsafeBytes(of: UInt64.random(in: .min ... .max)) { Array($0) })
        var sent: [Int: Double] = [:], times: [Double] = [], n = 0, end = Double.infinity
        let begin = now()
        while times.count < count, now() < end {
            if n < count, now() - begin >= Double(n) * every {
                var p: [UInt8] = [8, 0, 0, 0, 0x42, 0x55, UInt8(n >> 8 & 255), UInt8(n & 255)] + mark + [UInt8](repeating: 0x20, count: 40)
                let k = checksum(p)
                (p[2], p[3]) = (UInt8(k >> 8), UInt8(k & 255))
                sent[n] = now()
                _ = sendto(s, p, p.count, 0, to, a.ai_addrlen)
                n += 1
                if n == count { end = now() + late }
            }
            let next = n < count ? begin + Double(n) * every - now() : end - now()
            var f = pollfd(fd: s, events: Int16(POLLIN), revents: 0)
            guard poll(&f, 1, Int32(max(1, min(1000, next * 1000)))) > 0 else { continue }
            var b = [UInt8](repeating: 0, count: 1500)
            let got = recv(s, &b, b.count, 0)
            guard got > 28, b[0] >> 4 == 4 else { continue }
            // La réponse arrive avec son en-tête IP. Seuls nos propres paquets comptent.
            let h = Int(b[0] & 15) * 4
            guard got >= h + 16, b[h] == 0, Array(b[h + 8..<h + 16]) == mark else { continue }
            if let t = sent.removeValue(forKey: Int(b[h + 6]) << 8 | Int(b[h + 7])) { times.append((now() - t) * 1000) }
        }
        return sum(times, of: count)
    }
    private static func now() -> Double { Double(DispatchTime.now().uptimeNanoseconds) / 1e9 }
}
