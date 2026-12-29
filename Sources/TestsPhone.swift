#if DEBUG
import AppKit
import SwiftUI

/// Essais du chantier. panels : commandes dont la fenêtre s'ouvre sans matériel ; weird : textes abîmés ; logic : calculs ; clicks : fenêtres.
/// Le serveur n'écoute que sur 127.0.0.1, et le « téléphone » est une prise réseau ouverte par l'essai.
enum TestsPhone {
    static let panels = ["Pont avec mon téléphone"]
    static var weird: [Weird.Target] {
        [
            Weird.Target(
                name: "http",
                seeds: [
                    "GET /abc/etat HTTP/1.1\r\nHost: 1.2.3.4:5\r\nCookie: bulle=AAAAAAAAAAAAAAAAAAAAAA",
                    "POST /abc/envoi HTTP/1.1\r\nHost: a\r\nContent-Length: 12\r\nX-Nom: a%20b.jpg", "GET / HTTP/1.1\r\nHost: a"
                ]
            ) {
                if let h = PhoneHTTP.parse(Data($0.utf8)) {
                    precondition(h.length >= 0 && h.path.count <= 3 && !h.path.contains(where: { $0.contains("/") || $0.contains(".") }))
                    _ = PhoneHTTP.cookie(h)
                }
                _ = PhoneHTTP.device($0)
                _ = PhoneHTTP.same($0, "abc")
            },
            Weird.Target(
                name: "nomsrecus",
                seeds: ["../../etc/passwd", "photo.jpg", "%2e%2e%2fa.txt", ".cache", "a\u{202e}gpj.exe", "très long.pdf", "image.jpg"]
            ) {
                let n = PhoneHTTP.name($0)
                precondition(!n.isEmpty && !n.contains("/") && !n.contains("\0") && !n.hasPrefix(".") && n != ".." && n.utf8.count <= 200, n)
                let (k, v) = PhoneHTTP.attached(n)
                precondition(!(k + v).contains("\r") && !v.contains("\n") && v.unicodeScalars.allSatisfy(\.isASCII))
                _ = PhoneHTTP.dated(n)
                _ = PhoneHTTP.escape($0)
            },
            Weird.Target(name: "paliers", seeds: ["10, 13, 15", "2,5 ; 7", "10 min", "1e9"]) {
                precondition(PhoneHTTP.marks($0).allSatisfy { $0 >= 0 && $0 <= 36_000 })
            }
        ]
    }

    // MARK: Un téléphone d'essai

    /// Envoie des octets, rend tout ce qui revient jusqu'à ce que le serveur raccroche. nil si la prise est refusée.
    static func raw(_ port: UInt16, _ d: Data, hold: Bool = false, seconds: Double = 8) -> Data? {
        var out: Data?, done = false
        DispatchQueue.global().async {
            let r = talk(port, d, hold: hold, seconds: seconds)
            DispatchQueue.main.async {
                out = r; done = true
            }
        }
        let end = Date().addingTimeInterval(seconds + 4)
        while !done, Date() < end { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }
        return out
    }
    private static func talk(_ port: UInt16, _ d: Data, hold: Bool, seconds: Double) -> Data? {
        guard let s = plug(port) else { return nil }
        defer { close(s) }
        var t = timeval(tv_sec: Int(seconds), tv_usec: 0)
        setsockopt(s, SOL_SOCKET, SO_RCVTIMEO, &t, socklen_t(MemoryLayout<timeval>.size))
        d.withUnsafeBytes { p in
            var i = 0; while i < d.count { let n = Darwin.send(s, p.baseAddress! + i, min(65_536, d.count - i), 0); if n <= 0 { break }; i += n }
        }
        var out = Data(), b = [UInt8](repeating: 0, count: 65_536)
        while true {
            let n = recv(s, &b, b.count, 0); if n <= 0 { if n < 0, errno == EAGAIN { return hold ? out : Data("SILENCE".utf8) }; return out }
            out += b[0..<n]
        }
    }
    static func plug(_ port: UInt16) -> Int32? {
        let s = socket(AF_INET, SOCK_STREAM, 0)
        var on: Int32 = 1
        setsockopt(s, SOL_SOCKET, SO_NOSIGPIPE, &on, 4)
        var a = sockaddr_in()
        a.sin_family = sa_family_t(AF_INET)
        a.sin_port = port.bigEndian
        a.sin_addr.s_addr = inet_addr("127.0.0.1")
        a.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        let ok = withUnsafePointer(to: &a) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(s, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) }
        }
        if ok != 0 { close(s); return nil }
        return s
    }
    struct Answer {
        var code = 0, head = "", body = Data()
        var json: [String: Any] { (try? JSONSerialization.jsonObject(with: body)) as? [String: Any] ?? [:] }
    }
    static func split(_ d: Data?) -> Answer {
        guard let d, let r = d.range(of: Data("\r\n\r\n".utf8)) else { return Answer(code: d == nil ? -1 : 0) }
        let h = String(decoding: d[..<r.lowerBound], as: UTF8.self)
        return Answer(code: Int(h.split(separator: " ").dropFirst().first ?? "") ?? 0, head: h, body: Data(d[r.upperBound...]))
    }
    static func call(
        _ port: UInt16, _ method: String, _ path: String, cookie: String = "", body: Data? = nil, more: [String] = [], host: String? = nil
    ) -> Answer {
        var l =
            ["\(method) \(path) HTTP/1.1", "Host: \(host ?? "127.0.0.1:\(port)")", "User-Agent: Mozilla/5.0 (iPhone; CPU iPhone OS 19_0)"] + more
        if !cookie.isEmpty { l.append("Cookie: bulle=\(cookie)") }
        if let body { l.append("Content-Length: \(body.count)") }
        return split(raw(port, Data((l.joined(separator: "\r\n") + "\r\n\r\n").utf8) + (body ?? Data())))
    }
    static func cookie(_ a: Answer) -> String { a.head.firstMatch(of: /Set-Cookie: bulle=([A-Za-z0-9_-]+);/).map { String($0.1) } ?? "" }
    static func wait(_ s: Double = 5, _ ok: () -> Bool) -> Bool {
        let end = Date().addingTimeInterval(s)
        while Date() < end { if ok() { return true }; RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }; return ok()
    }

    // MARK: Calculs

    static func logic() { words(); page(); live(); limits(); guards() }

    private static func words() {
        func head(_ s: String) -> PhoneHTTP.Head? { PhoneHTTP.parse(Data(s.utf8)) }
        let good = head("POST /abc/envoi HTTP/1.1\r\nHost: 1.2.3.4:50\r\nContent-Length: 12\r\nCookie: x=1; bulle=ABCDEFGHIJKLMNOPQRSTUV")
        Tests.same(good?.path, ["abc", "envoi"], "demande lue")
        Tests.same(good?.length, 12, "longueur lue")
        Tests.same(good.flatMap(PhoneHTTP.cookie), "ABCDEFGHIJKLMNOPQRSTUV", "témoin lu")
        for (s, n) in [
            ("GET /a HTTP/1.0\r\nHost: a", "HTTP/1.0"), ("DELETE /a HTTP/1.1\r\nHost: a", "autre méthode"),
            ("GET /a/../b HTTP/1.1\r\nHost: a", "deux points"), ("GET /a%2e HTTP/1.1\r\nHost: a", "pourcent"),
            ("GET //a HTTP/1.1\r\nHost: a", "double barre"),
            ("GET http://a/ HTTP/1.1\r\nHost: a", "adresse complète"), ("GET /a HTTP/1.1", "sans hôte"),
            ("GET /a HTTP/1.1\r\nHost: a\r\nHost: b", "deux hôtes"), ("POST /a HTTP/1.1\r\nHost: a", "sans longueur"),
            ("POST /a HTTP/1.1\r\nHost: a\r\nContent-Length: 1\r\nContent-Length: 2", "deux longueurs"),
            ("POST /a HTTP/1.1\r\nHost: a\r\nContent-Length: -1", "longueur négative"),
            ("POST /a HTTP/1.1\r\nHost: a\r\nContent-Length: 99999999999999999999", "longueur immense"),
            ("POST /a HTTP/1.1\r\nHost: a\r\nTransfer-Encoding: chunked\r\nContent-Length: 3", "par morceaux"),
            ("GET /a HTTP/1.1\r\nHost: a\r\n X: b", "ligne repliée"), ("GET /a HTTP/1.1\nHost: a", "fin de ligne seule"),
            ("GET /a  HTTP/1.1\r\nHost: a", "deux espaces"),
            ("GET /é HTTP/1.1\r\nHost: a", "accent"), ("GET /a?b=1 HTTP/1.1\r\nHost: a", "paramètres"),
            ("GET /a/b/c/d HTTP/1.1\r\nHost: a", "trop profond"),
            ("GET /a HTTP/1.1\r\nHost: a\r\nX: " + String(repeating: "a", count: 9000), "trop long"), ("", "vide")
        ] {
            Tests.same(head(s), nil, "demande refusée : \(n)")
        }
        let a = PhoneHTTP.secret() ?? "", b = PhoneHTTP.secret() ?? ""
        Tests.same([a.count, b.count], [22, 22], "secret de 22 signes")
        Tests.same(a == b, false, "deux secrets différents")
        Tests.same(
            Data(base64Encoded: a.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/") + "==")?.count, 16,
            "secret de 128 bits")
        Tests.same(
            [
                PhoneHTTP.same(a, a), PhoneHTTP.same(a, b), PhoneHTTP.same(String(a.dropLast()), a), PhoneHTTP.same(a + "x", a),
                PhoneHTTP.same("", a)
            ], [true, false, false, false, false], "comparaison du secret")
        for (raw, want) in [
            ("photo.jpg", "photo.jpg"), ("../../etc/passwd", "passwd"), ("%2E%2E%2F%2E%2E%2Fsecret.txt", "secret.txt"), ("..", "Fichier"),
            ("", "Fichier"), (".bashrc", "bashrc"), ("a\\b\\c.txt", "c.txt"), ("a:b.txt", "a-b.txt"), ("a%00b.txt", "ab.txt"),
            ("facture\u{202e}fdp.exe", "facturefdp.exe"), ("%C3%A9t%C3%A9.pdf", "été.pdf"), ("   x   ", "x"), ("a%0D%0Ab.txt", "ab.txt")
        ] { Tests.same(PhoneHTTP.name(raw), want, "nom reçu « \(raw.debugDescription) »") }
        let long = PhoneHTTP.name(String(repeating: "é", count: 400) + ".jpeg")
        Tests.same([long.hasSuffix(".jpeg"), long.utf8.count <= 200], [true, true], "nom trop long raccourci, terminaison gardée")
        let day = Calendar.current.date(from: DateComponents(year: 2026, month: 3, day: 9, hour: 8, minute: 5, second: 7))!
        Tests.same(PhoneHTTP.dated("image.jpg", day), "Photo 2026-03-09 08.05.07.jpg", "photo datée")
        Tests.same(PhoneHTTP.dated("schéma.jpg", day), "schéma.jpg", "autre nom gardé")
        Tests.same(PhoneHTTP.marks("10, 13, 14,5"), [600, 780, 870], "paliers")
        Tests.same(PhoneHTTP.marks("5;2 ; 5 min -3 abc 1e9"), [120, 300], "paliers triés, faux ignorés")
        Tests.same(
            PhoneHTTP.attached("a\"b\r\nX: é.pdf").1, "attachment; filename=\"a_b__X: _.pdf\"; filename*=UTF-8''a%22b%0D%0AX%3A%20%C3%A9.pdf",
            "nom dans l'en-tête")
        Tests.same(PhoneHTTP.escape("<a href='x'>&"), "&lt;a href=&#39;x&#39;&gt;&amp;", "texte échappé")
        let l = [
            PhoneAddress(ip: "169.254.1.2", card: "en5"), PhoneAddress(ip: "10.0.0.2", card: "en7"),
            PhoneAddress(ip: "192.168.2.1", card: "bridge100"), PhoneAddress(ip: "192.168.1.4", card: "en0")
        ]
        Tests.same(PhoneAddress.order(l, "en0").map(\.card), ["en0", "bridge100", "en7", "en5"], "Wi-Fi d'abord")
        Tests.same(PhoneAddress.all().map(\.ip), ["127.0.0.1"], "en essai, ce Mac seulement")
        var c = PhoneChrono()
        let t = Date(timeIntervalSince1970: 1000)
        c.toggle(t)
        Tests.near(c.elapsed(t.addingTimeInterval(90)), 90, 1e-9, "chronomètre en marche")
        c.toggle(t.addingTimeInterval(90))
        Tests.near(c.elapsed(t.addingTimeInterval(500)), 90, 1e-9, "chronomètre en pause")
        c.toggle(t.addingTimeInterval(500))
        Tests.near(c.elapsed(t.addingTimeInterval(510)), 100, 1e-9, "chronomètre repris")
    }
    private static func page() {
        let h = PhonePage.html("UNIQUE")
        if let to = ProcessInfo.processInfo.environment["BULLE_IMAGES"] {
            try? h.write(toFile: to + "/page.html", atomically: true, encoding: .utf8)
        }
        Tests.same(h.contains("{{"), false, "page : aucun trou")
        Tests.same(h.matches(of: /nonce="UNIQUE"/).count, 3, "page : style, mots et programme marqués")
        Tests.same(h.matches(of: /https?:|\/\/[a-z]|@import|url\(/).map { String(h[$0.range]) }, [], "page : rien d'extérieur")
        Tests.same(h.contains("style=\"") || h.contains("onclick=\""), false, "page : rien que la politique de sécurité bloquerait")
        Tests.same(h.contains("capture=\"environment\"") && h.contains("accept=\"image/*\""), true, "page : photo en direct")
        Tests.same(h.contains("innerHTML"), false, "page : aucun texte pris pour du HTML")
        if let r = h.firstMatch(of: /id="mots" nonce="UNIQUE">(.*?)<\/script>/),
            let o = try? JSONSerialization.jsonObject(with: Data(String(r.1).utf8)) as? [String: String]
        {
            let used = Set(h.matches(of: /\bM\.([a-z]+)/).map { String($0.1) })
            Tests.same(used.filter { o[$0] == nil }.sorted(), [], "page : tous les mots du programme existent")
        } else {
            Tests.same(true, false, "page : mots lisibles")
        }
    }
}
#endif
