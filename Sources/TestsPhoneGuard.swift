#if DEBUG
import AppKit

// Pont téléphone : qui entre, qui sort, et ce qui s'arrête avec lui.

extension TestsPhone {
    /// Serveur d'essai sur 127.0.0.1. Rend le serveur, son port, et ce qu'il a dit.
    private final class Heard { var port: UInt16 = 0, asked: [PhoneDevice] = [], came: [URL] = [], stopped: [String] = [] }
    private static func serve(_ into: URL, ask: Bool = true) -> (PhoneServer, Heard)? {
        let h = Heard()
        guard
            let s = PhoneServer(
                ip: "127.0.0.1", folder: into, page: { _ in "ok" },
                tell: { e in
                    switch e {
                    case .ready(let p): h.port = p
                    case .asks(let d): h.asked.append(d)
                    case .came(let u): h.came.append(u)
                    case .stopped(let n): h.stopped.append(n)
                    default: break
                    }
                })
        else { return nil }
        s.change { $0.ask = ask }
        s.start()
        return wait { h.port > 0 } ? (s, h) : nil
    }
    private static func push(_ p: Int32, _ d: Data) {
        d.withUnsafeBytes { b in
            var i = 0
            while i < d.count {
                let n = Darwin.send(p, b.baseAddress! + i, d.count - i, 0)
                if n <= 0 { return }
                i += n
            }
        }
    }
    private static func ask(_ port: UInt16, _ way: String, _ path: String, _ cookie: String, _ more: String = "") -> Data {
        Data("\(way) \(path) HTTP/1.1\r\nHost: 127.0.0.1:\(port)\r\nCookie: bulle=\(cookie)\r\n\(more)\r\n".utf8)
    }
    /// Tout ce qui arrive jusqu'à ce que le Mac raccroche.
    private static func drain(_ p: Int32) -> Int {
        var t = timeval(tv_sec: 4, tv_usec: 0), b = [UInt8](repeating: 0, count: 1 << 18), got = 0
        setsockopt(p, SOL_SOCKET, SO_RCVTIMEO, &t, socklen_t(MemoryLayout<timeval>.size))
        while true { let n = recv(p, &b, b.count, 0); if n <= 0 { return got }; got += n }
    }
    /// Gros fichier vide : il ne prend pas de place sur le disque.
    private static func hollow(_ u: URL, _ size: Int) {
        FileManager.default.createFile(atPath: u.path, contents: nil)
        let f = try? FileHandle(forWritingTo: u)
        try? f?.truncate(atOffset: UInt64(size))
        try? f?.close()
    }

    static func guards() {
        let dir = FileManager.default.temporaryDirectory.appending(path: "bulle-garde-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        room(dir)
        doors(dir)
        cuts(dir)
        long(dir)
        let h = PhonePage.html("UNIQUE")
        Tests.same(h.contains("ok ? M.copie : M.pascopie"), true, "page : une copie ratée ne dit pas « Pas envoyé »")
        Tests.same(h.contains("M.accepte, etat.code"), true, "page : code montré pendant l'attente")
    }

    private static func room(_ dir: URL) {
        let me = "192.168.1.20", bad = "192.168.1.66", known: Set = [me]
        func many(_ ip: String, _ n: Int) -> [String] { Array(repeating: ip, count: n) }
        let full = many(bad, 6) + many("192.168.1.67", 4)
        Tests.same(
            [
                PhoneServer.room(bad, many(bad, 5), known), PhoneServer.room(bad, many(bad, 6), known), PhoneServer.room(me, many(bad, 6), known),
                PhoneServer.room(me, full, known), PhoneServer.room("192.168.1.68", full, known), PhoneServer.room(me, many(me, 15), known),
                PhoneServer.room(me, many(me, 16), known)
            ], [true, false, true, true, false, true, false], "places gardées pour le téléphone accepté")
        guard let (s, h) = serve(dir) else { return Tests.same(true, false, "serveur pour les places") }
        let l = (0..<12).compactMap { _ in plug(h.port) }
        _ = wait(0.5) { false }
        Tests.same(s.pulse.links, PhoneServer.each, "douze connexions muettes d'un inconnu : six gardées")
        l.forEach { close($0) }
        Tests.same(PhoneLink.patience.head <= 3, true, "une connexion muette est vite raccrochée")
        s.stop()
    }

    private static func doors(_ dir: URL) {
        // Code à trois chiffres, le même des deux côtés, différent pour chaque appareil.
        guard let (s, h) = serve(dir) else { return Tests.same(true, false, "serveur pour les entrées") }
        let root = "/\(s.secret)", l = (0..<3).map { _ in cookie(call(h.port, "GET", root)) }
        Tests.same(wait { h.asked.count == 3 }, true, "trois appareils demandent")
        let told = l.map { call(h.port, "GET", root + "/etat", cookie: $0).json["code"] as? String ?? "" }
        Tests.same(told, h.asked.map(\.code), "même code sur le téléphone et sur le Mac")
        Tests.same(told.allSatisfy { $0.wholeMatch(of: /[0-9]{3}/) != nil } && Set(told).count == 3, true, "trois chiffres, tous différents : \(told)")
        // Un témoin lu sur le réseau puis rejoué depuis une autre adresse ne vaut rien.
        s.change { $0.devices[0].state = .welcome; $0.remote = true }
        Tests.same(call(h.port, "GET", root + "/etat", cookie: l[0]).json["ok"] as? Bool, true, "bon appareil, bonne adresse")
        func reply(_ from: String, _ route: String, _ post: Bool) -> String {
            let raw =
                "\(post ? "POST" : "GET") \(root)\(route) HTTP/1.1\r\nHost: 127.0.0.1:\(h.port)\r\nCookie: bulle=\(l[0])"
                + (post ? "\r\nContent-Length: 8" : "")
            guard let head = PhoneHTTP.parse(Data(raw.utf8)) else { return "illisible" }
            _ = s.pulse
            guard case .send(let d) = s.answer(head, from) else { return "accepté" }
            return String(decoding: d.prefix(12), as: UTF8.self)
        }
        for (route, post) in [("/etat", false), ("/touche", true), ("/envoi", true), ("/texte", true), ("/f/1", false)] {
            Tests.same(reply("192.168.1.66", route, post), "HTTP/1.1 403", "témoin rejoué d'ailleurs : \(route)")
        }
        Tests.same(reply("127.0.0.1", "/touche", true), "accepté", "même demande depuis le téléphone")
        Tests.same(reply("192.168.1.66", "", false), "HTTP/1.1 200", "page redonnée à l'autre adresse")
        Tests.same(wait { h.asked.count == 4 }, true, "et l'accord est redemandé")
        Tests.same([h.asked.last?.ip, h.asked.last.map { "\($0.state)" }], ["192.168.1.66", "waiting"], "nouvelle demande en attente")
        s.stop()
        // Sans accord demandé, seul le tout premier appareil entre : le déconnecter ne rouvre pas la porte.
        guard let (t, k) = serve(dir, ask: false) else { return Tests.same(true, false, "serveur sans accord") }
        let one = cookie(call(k.port, "GET", "/\(t.secret)"))
        Tests.same(call(k.port, "GET", "/\(t.secret)/etat", cookie: one).json["ok"] as? Bool, true, "premier appareil entré seul")
        t.change { $0.devices[0].state = .refused }
        let two = cookie(call(k.port, "GET", "/\(t.secret)"))
        Tests.same(call(k.port, "GET", "/\(t.secret)/etat", cookie: two).json["ok"] as? Bool, false, "déconnecté puis revenu : attend l'accord")
        t.stop()
    }

    private static func cuts(_ dir: URL) {
        let into = dir.appending(path: "recus"), give = dir.appending(path: "prive.bin"), size = 60_000_000
        try? FileManager.default.createDirectory(at: into, withIntermediateDirectories: true)
        hollow(give, size)
        guard let (s, h) = serve(into) else { return Tests.same(true, false, "serveur pour les coupures") }
        let root = "/\(s.secret)", c = cookie(call(h.port, "GET", root))
        func offer() { s.change { $0.devices[0].state = .welcome; $0.shares = [PhoneShare(id: 1, name: "prive.bin", size: size, url: give)] } }
        for (n, stop) in [("appareil déconnecté", { (k: inout PhoneServer.Desk) in k.devices[0].state = .refused }), ("fichier retiré", { $0.shares = [] })] {
            offer()
            guard let down = plug(h.port), let up = plug(h.port) else { return Tests.same(true, false, "connexions pour \(n)") }
            push(down, ask(h.port, "GET", root + "/f/1", c))
            push(up, ask(h.port, "POST", root + "/envoi", c, "X-Nom: apres.bin\r\nContent-Length: 1000000\r\n") + Data(repeating: 1, count: 100_000))
            var b = [UInt8](repeating: 0, count: 65_536)
            let first = recv(down, &b, b.count, 0)
            _ = wait(0.2) { false }
            s.change(stop)
            _ = s.pulse
            let refused = n == "appareil déconnecté", got = first + drain(down)
            Tests.same(first > 0 && got < size, true, "\(n) : téléchargement coupé, \(got) octets sur \(size)")
            push(up, Data(repeating: 2, count: 900_000))
            _ = wait(1.5) { refused ? !h.stopped.isEmpty : !h.came.isEmpty }
            Tests.same(h.came.map(\.lastPathComponent), refused ? [] : ["apres.bin"], "\(n) : envoi en cours \(refused ? "jeté" : "gardé")")
            close(down)
            close(up)
        }
        Tests.same(h.stopped, ["apres.bin"], "envoi coupé annoncé")
        s.stop()
    }

    /// Un téléchargement plus long que le délai d'inactivité va au bout, puis le pont se coupe quand même.
    private static func long(_ dir: URL) {
        let was = (PhoneBridge.patience, PhoneBridge.folder), give = dir.appending(path: "video.bin"), size = 40_000_000
        hollow(give, size)
        PhoneBridge.patience = { 1.6 }
        PhoneBridge.folder = { dir }
        let b = PhoneBridge()
        defer { b.stop(); (PhoneBridge.patience, PhoneBridge.folder) = was }
        b.start()
        var at: URL?
        _ = wait { if case .on(let u) = b.state { at = URL(string: u) }; return at != nil }
        guard let at, let port = at.port.map({ UInt16($0) }) else { return Tests.same(true, false, "pont ouvert") }
        let c = cookie(call(port, "GET", at.path))
        _ = wait { !b.devices.isEmpty }
        guard let d = b.devices.first, let down = plug(port) else { return Tests.same(true, false, "appareil pour un long téléchargement") }
        b.answer(d, true)
        b.add([give])
        _ = wait(0.2) { false }
        push(down, ask(port, "GET", at.path + "/f/1", c))
        var got = 0, buf = [UInt8](repeating: 0, count: 200_000)
        let t = Date()
        // Environ 10 Mo par seconde, sans pause : quatre secondes pour tout lire, plus de deux fois le délai.
        while Date().timeIntervalSince(t) < (Tests.virtual ? 40 : 12) {
            let n = recv(down, &buf, buf.count, MSG_DONTWAIT)
            if n > 0 { got += n } else if n == 0 || errno != EAGAIN { break }
            _ = wait(0.02) { false }
        }
        Tests.same(got > size, true, "long téléchargement : \(got) octets sur \(size), \(b.state)")
        Tests.same(Date().timeIntervalSince(t) > 2.5, true, "téléchargement plus long que le délai")
        close(down)
        Tests.same(wait(6) { b.state == .idle }, true, "puis pont coupé sans échange")
    }

    // MARK: Fenêtre

    /// Deux appareils du même nom : codes différents, et le deuxième n'entre pas sur un clic de trop.
    static func twice() {
        guard let w = Clicks.open("Pont avec mon téléphone"), let b = PhoneBridge.current else { return }
        var at: URL?
        _ = Clicks.until { if case .on(let u) = b.state { at = URL(string: u) }; return at != nil }
        guard let at, let port = at.port.map({ UInt16($0) }) else { return Clicks.check(false, "pont ouvert pour deux appareils") }
        let mine = cookie(call(port, "GET", at.path)), other = cookie(call(port, "GET", at.path))
        func inside(_ c: String) -> Bool { call(port, "GET", at.path + "/etat", cookie: c).json["ok"] as? Bool == true }
        func code(_ c: String) -> String { call(port, "GET", at.path + "/etat", cookie: c).json["code"] as? String ?? "rien" }
        func shown(_ s: String) -> Bool { Clicks.find(w, trWith("Code {1}", s.map(String.init).joined(separator: " "))) != nil }
        Clicks.check(Clicks.until { b.devices.count == 2 && Clicks.find(w, "Accepter", role: "AXButton") != nil }, "deux demandes")
        let (a, z) = (code(mine), code(other))
        Clicks.check(a != z && shown(a) && !shown(z), "code du premier sur le Mac : \(a), pas \(z)")
        TestsPDF.shoot(w, "pont-premier")
        let spot = Clicks.find(w, "Accepter", role: "AXButton")?.frame ?? .zero
        Clicks.click(w, "Accepter", role: "AXButton")
        Clicks.check(inside(mine) && !inside(other), "premier admis, deuxième en attente")
        Clicks.check(shown(z) && !shown(a), "code du deuxième à son tour")
        // Le clic de trop : la nouvelle question n'écoute pas encore.
        if let n = Clicks.find(w, "Accepter", role: "AXButton") { AXUIElementPerformAction(n.element, kAXPressAction as CFString) }
        Clicks.pump(0.2)
        Clicks.check(!inside(other), "clic de trop ignoré")
        let yes = Clicks.find(w, "Accepter", role: "AXButton")?.frame ?? spot
        Clicks.check(!yes.intersects(spot), "« Accepter » a changé de place : \(yes) et \(spot)")
        Clicks.pump(1.2)
        TestsPDF.shoot(w, "pont-deuxieme")
        Clicks.click(w, "Refuser", role: "AXButton")
        Clicks.check(call(port, "GET", at.path + "/etat", cookie: other).json["non"] as? Bool == true && inside(mine), "deuxième refusé d'un clic")
        // Un vrai deuxième appareil peut entrer, une fois la question restée affichée.
        let third = cookie(call(port, "GET", at.path))
        Clicks.pump(1.4)
        Clicks.click(w, "Accepter", role: "AXButton")
        Clicks.check(inside(third), "autre appareil accepté exprès")
        w.close()
    }
    /// Quitter avec le pont et l'atelier ouverts ne laisse aucune copie dans le dossier temporaire.
    static func leaving() {
        let was = Scratch.folder, hooks = Hooks.onQuit, top = was.appending(path: "clics-quitter-\(UUID().uuidString)")
        let dir = top.appending(path: "provisoire"), folder = top.appending(path: "rapport"), pdf = top.appending(path: "contrat.pdf")
        for u in [dir, folder] { try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true) }
        try? Data("a".utf8).write(to: folder.appending(path: "a.txt"))
        try? TestsPDF.sheet().write(to: pdf)
        Scratch.folder = dir
        Hooks.onQuit = []
        Scratch.start()
        defer {
            (Scratch.folder, Hooks.onQuit) = (was, hooks)
            try? FileManager.default.removeItem(at: top)
        }
        func left() -> [String] { ((try? FileManager.default.subpathsOfDirectory(atPath: dir.path)) ?? []).sorted() }
        guard let w = Clicks.open("Pont avec mon téléphone"), let b = PhoneBridge.current else { return }
        _ = Clicks.until { b.server != nil }
        b.add([folder])
        PDFStudio.show(pdf)
        Clicks.check(
            Clicks.until { left().contains { $0.hasSuffix("rapport.zip") } && left().contains { $0.hasSuffix(".pdf") } },
            "copies provisoires faites : \(left())")
        let s = b.server
        Hooks.onQuit.forEach { $0() }
        Clicks.check(left().isEmpty, "en quittant, plus aucune copie : \(left())")
        Clicks.check(Clicks.until { s?.pulse.over == true }, "en quittant, plus rien n'écoute")
        w.close()
        ToolWindow.close("Atelier PDF")
    }
}
#endif
