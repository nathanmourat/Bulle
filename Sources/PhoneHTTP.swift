import Foundation
import Security

// Petit morceau de HTTP/1.1, volontairement strict : tout ce qui sort de l'ordinaire est refusé sans explication.

enum PhoneHTTP {
    struct Head: Equatable {
        var method = "GET", path: [String] = [], headers: [String: String] = [:], length = 0
        var keepBody: Bool { method == "POST" }
    }
    static let maxHead = 8192
    private static let token = Set("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_")

    /// `d` : tout ce qui précède la ligne vide, sans elle. Rien si la demande n'est pas exactement dans la forme attendue.
    static func parse(_ d: Data) -> Head? {
        guard d.count <= maxHead, d.allSatisfy({ (0x20...0x7E).contains($0) || $0 == 13 || $0 == 10 }) else { return nil }
        let lines = String(decoding: d, as: UTF8.self).components(separatedBy: "\r\n")
        guard lines.count <= 61, !lines.contains(where: { l in l.unicodeScalars.contains { $0 == "\r" || $0 == "\n" } }) else { return nil }
        let first = lines[0].split(separator: " ", omittingEmptySubsequences: false).map(String.init)
        guard first.count == 3, ["GET", "POST"].contains(first[0]), first[2] == "HTTP/1.1", first[1].hasPrefix("/"), first[1].count <= 200 else {
            return nil
        }
        var h = Head(method: first[0])
        h.path = first[1].dropFirst().split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        guard h.path.count <= 3, h.path.allSatisfy({ !$0.isEmpty && $0.allSatisfy(token.contains) }) else { return nil }
        for l in lines.dropFirst() {
            guard let c = l.firstIndex(of: ":"), c > l.startIndex, l[..<c].allSatisfy(token.contains) else { return nil }
            let k = l[..<c].lowercased(), v = l[l.index(after: c)...].trimmingCharacters(in: .whitespaces)
            guard h.headers[k] == nil else { return nil }
            h.headers[k] = v
        }
        guard h.headers["host"] != nil, h.headers["transfer-encoding"] == nil, h.headers["upgrade"] == nil else { return nil }
        if let n = h.headers["content-length"] {
            guard !n.isEmpty, n.count <= 14, n.allSatisfy({ ("0"..."9").contains($0) }), let v = Int(n) else { return nil }
            h.length = v
        } else if h.method == "POST" {
            return nil
        }
        return h.method == "GET" && h.length > 0 ? nil : h
    }
    static func cookie(_ h: Head) -> String? {
        h.headers["cookie"]?.split(separator: ";").map { $0.trimmingCharacters(in: .whitespaces) }.first { $0.hasPrefix("bulle=") }.map {
            String($0.dropFirst(6))
        }.flatMap { $0.count == 22 && $0.allSatisfy(token.contains) ? $0 : nil }
    }

    // MARK: Secret

    /// 128 bits tirés par macOS, écrits en 22 signes.
    static func secret() -> String? {
        var b = [UInt8](repeating: 0, count: 16)
        guard SecRandomCopyBytes(kSecRandomDefault, b.count, &b) == errSecSuccess else { return nil }
        return Data(b).base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(
            of: "=", with: "")
    }
    /// Compare tout, même après une différence : la durée ne dit pas où elle se trouve.
    static func same(_ a: String, _ b: String) -> Bool {
        let x = Array(a.utf8), y = Array(b.utf8)
        var gap = UInt8(x.count == y.count ? 0 : 1)
        for i in y.indices { gap |= y[i] ^ (i < x.count ? x[i] : 0xFF) }
        return gap == 0
    }

    // MARK: Réponses

    static func head(
        _ code: Int, _ type: String = "", _ length: Int = 0, _ more: [(String, String)] = [],
        csp: String = "default-src 'none'; frame-ancestors 'none'"
    ) -> Data {
        let word =
            [200: "OK", 204: "No Content", 403: "Forbidden", 404: "Not Found", 413: "Content Too Large", 507: "Insufficient Storage"][code] ?? "Error"
        var l = [
            "HTTP/1.1 \(code) \(word)", "Connection: close", "Cache-Control: no-store", "X-Content-Type-Options: nosniff",
            "Referrer-Policy: no-referrer", "X-Frame-Options: DENY",
            "Cross-Origin-Resource-Policy: same-origin", "Content-Security-Policy: \(csp)"
        ]
        if code != 204 { l.append("Content-Length: \(length)") }
        if !type.isEmpty { l.append("Content-Type: \(type)") }
        l += more.map { "\($0): \($1)" }
        return Data((l.joined(separator: "\r\n") + "\r\n\r\n").utf8)
    }
    /// La même réponse, au signe près, pour tout ce qui n'a pas le bon secret.
    static let nothing = head(404)

    /// Nom d'un fichier à télécharger, sans rien qui puisse sortir de l'en-tête.
    static func attached(_ name: String, inline: Bool = false) -> (String, String) {
        // macOS range « è » en deux signes ; Android l'afficherait mal.
        let name = name.precomposedStringWithCanonicalMapping
        let plain = String(
            name.unicodeScalars.map {
                $0.isASCII && $0.value >= 0x20 && $0.value < 0x7F && !"\"\\%;".unicodeScalars.contains($0) ? Character($0) : "_"
            })
        let full =
            name.addingPercentEncoding(
                withAllowedCharacters: CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~")) ?? "fichier"
        return ("Content-Disposition", "\(inline ? "inline" : "attachment"); filename=\"\(plain)\"; filename*=UTF-8''\(full)")
    }
    static func escape(_ s: String) -> String {
        [("&", "&amp;"), ("<", "&lt;"), (">", "&gt;"), ("\"", "&quot;"), ("'", "&#39;")].reduce(s) { $0.replacingOccurrences(of: $1.0, with: $1.1) }
    }

    // MARK: Noms reçus

    /// Nom sûr pour un fichier venu du téléphone : jamais un chemin, jamais caché, jamais trop long.
    static func name(_ raw: String) -> String {
        let s = raw.removingPercentEncoding ?? raw
        let last = s.split(whereSeparator: { "/\\".contains($0) }).last.map(String.init) ?? ""
        let hidden: Set<UInt32> = [0x200E, 0x200F, 0xFEFF, 0x2028, 0x2029]
        let kept = last.precomposedStringWithCanonicalMapping.unicodeScalars.filter { u in
            u.value >= 0x20 && u.value != 0x7F && !(0x80...0x9F).contains(u.value) && !(0x202A...0x202E).contains(u.value)
                && !(0x2066...0x2069).contains(u.value) && !hidden.contains(u.value)
        }
        var n = String(String.UnicodeScalarView(kept)).replacingOccurrences(of: ":", with: "-").trimmingCharacters(in: .whitespaces)
        while let f = n.first, f == "." || f.isWhitespace { n.removeFirst() }
        while let f = n.last, f == "." || f.isWhitespace { n.removeLast() }
        guard !n.isEmpty else { return "Fichier" }
        let ext = (n as NSString).pathExtension, keep = ext.utf8.count <= 16 && !ext.isEmpty ? "." + ext : ""
        var base = keep.isEmpty ? n : String(n.dropLast(keep.count))
        while base.utf8.count > 180 { base.removeLast() }
        return base.isEmpty ? "Fichier" + keep : base + keep
    }
    /// L'appareil photo d'un téléphone nomme toujours pareil : la date est plus utile.
    static func dated(_ n: String, _ d: Date = Date()) -> String {
        guard ["image.jpg", "image.jpeg", "image.png", "image.heic"].contains(n.lowercased()) else { return n }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd HH.mm.ss"
        return "Photo \(f.string(from: d)).\((n as NSString).pathExtension.lowercased())"
    }
    /// Un mot pour reconnaître l'appareil qui demande à entrer.
    static func device(_ agent: String) -> String {
        let l = [("iPhone", "iPhone"), ("iPad", "iPad"), ("Android", "Android"), ("Macintosh", "Mac"), ("Windows", "Windows")]
        return l.first { agent.contains($0.0) }?.1 ?? tr("Appareil inconnu")
    }

    // MARK: Paliers du chronomètre

    /// « 10, 13, 14,5 » en secondes. La virgule suivie d'une espace sépare ; collée, elle est décimale.
    static func marks(_ s: String) -> [Int] {
        let l = s.replacingOccurrences(of: ";", with: ", ").replacingOccurrences(of: "min", with: " ").components(
            separatedBy: CharacterSet.whitespacesAndNewlines
        ).compactMap { w -> Int? in
            guard let v = Double(fr: w.trimmingCharacters(in: CharacterSet(charactersIn: ","))), v > 0, v <= 600 else { return nil }
            return Int(near: (v * 60).rounded())
        }
        return Array(Set(l).sorted().prefix(20))
    }
}

/// Une adresse de ce Mac sur un réseau.
struct PhoneAddress: Equatable, Identifiable {
    let ip: String, card: String
    var id: String { ip }
    var label: String {
        card == NetTools.device
            ? "Wi-Fi" : card.hasPrefix("bridge") ? tr("Partage de connexion") : card == "lo0" ? tr("Ce Mac seulement") : trWith("Câble ({1})", card)
    }

    /// Adresses IPv4 joignables depuis le même réseau, le Wi-Fi d'abord. Pas de VPN.
    static func all() -> [PhoneAddress] {
        #if DEBUG
        if Unseen.on { return [PhoneAddress(ip: "127.0.0.1", card: "lo0")] }
        #endif
        var head: UnsafeMutablePointer<ifaddrs>?, out: [PhoneAddress] = []
        guard getifaddrs(&head) == 0 else { return [] }
        defer { freeifaddrs(head) }
        var p = head
        while let c = p {
            defer { p = c.pointee.ifa_next }
            let flags = Int32(bitPattern: c.pointee.ifa_flags), card = String(cString: c.pointee.ifa_name)
            guard flags & IFF_UP != 0, flags & IFF_RUNNING != 0, flags & IFF_LOOPBACK == 0, flags & IFF_POINTOPOINT == 0,
                card.hasPrefix("en") || card.hasPrefix("bridge"),
                let a = c.pointee.ifa_addr, a.pointee.sa_family == UInt8(AF_INET)
            else { continue }
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            guard getnameinfo(a, socklen_t(a.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 else { continue }
            out.append(PhoneAddress(ip: String(cString: host), card: card))
        }
        return order(out, NetTools.device)
    }
    static func order(_ l: [PhoneAddress], _ wifi: String) -> [PhoneAddress] {
        // 169.254… : adresse de secours, quand aucun réseau n'en a donné.
        func rank(_ a: PhoneAddress) -> Int { a.ip.hasPrefix("169.254.") ? 9 : a.card == wifi ? 0 : a.card.hasPrefix("bridge") ? 1 : 2 }
        return l.enumerated().sorted { (rank($0.element), $0.offset) < (rank($1.element), $1.offset) }.map(\.element)
    }
}
