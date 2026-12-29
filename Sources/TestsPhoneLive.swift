#if DEBUG
import AppKit
import PDFKit

// Le pont en marche : un vrai serveur sur 127.0.0.1, puis la fenêtre.

extension TestsPhone {
    /// Un vrai serveur sur 127.0.0.1, du refus sans secret à l'arrêt.
    static func live() {
        let dir = FileManager.default.temporaryDirectory.appending(path: "bulle-tel-\(UUID().uuidString)"), into = dir.appending(path: "recus")
        try? FileManager.default.createDirectory(at: into, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let big = Data((0..<3_000_000).map { UInt8(truncatingIfNeeded: $0 &* 31 &+ $0 >> 8) }), give = dir.appending(path: "Thèse \"finale\".pdf")
        try? big.write(to: give)
        var port: UInt16 = 0, asked: [PhoneDevice] = [], came: [URL] = [], texts: [String] = [], keys: [PhoneKey] = [], stopped: [String] = []
        guard
            let s = PhoneServer(
                ip: "127.0.0.1", folder: into, page: PhonePage.html,
                tell: { e in
                    switch e {
                    case .ready(let p): port = p
                    case .asks(let d): asked.append(d)
                    case .came(let u): came.append(u)
                    case .text(let t): texts.append(t)
                    case .key(let k): keys.append(k)
                    case .stopped(let n): stopped.append(n)
                    default: break
                    }
                })
        else { return Tests.same(true, false, "serveur créé") }
        s.start()
        s.change {
            $0.shares = [
                PhoneShare(id: 7, name: give.lastPathComponent, size: big.count, url: give),
                PhoneShare(id: 8, name: "Texte", size: 3, text: "a<b")
            ]
        }
        Tests.same(wait { port > 1023 }, true, "serveur prêt, port \(port)")
        let k = s.secret, root = "/\(k)"
        // Sans le secret : la même réponse, octet pour octet, quoi qu'on demande.
        let none = raw(port, Data("GET / HTTP/1.1\r\nHost: 127.0.0.1:\(port)\r\n\r\n".utf8))
        Tests.same(split(none).code, 404, "sans secret : 404")
        Tests.same(split(none).body.count, 0, "sans secret : rien d'écrit")
        for (r, n) in [
            ("GET /\(String(k.dropLast()))x HTTP/1.1\r\nHost: 127.0.0.1:\(port)\r\n\r\n", "secret presque juste"),
            ("GET /etat HTTP/1.1\r\nHost: 127.0.0.1:\(port)\r\n\r\n", "route sans secret"),
            ("POST /a/envoi HTTP/1.1\r\nHost: 127.0.0.1:\(port)\r\nContent-Length: 0\r\n\r\n", "envoi sans secret"),
            ("bonjour\r\n\r\n", "pas du HTTP"), ("GET \(root) HTTP/1.1\r\nHost: mechant.fr\r\n\r\n", "autre nom de site"),
            ("GET \(root) HTTP/1.1\r\nHost: 127.0.0.1:\(port)\r\nOrigin: http://mechant.fr\r\n\r\n", "autre origine"),
            ("GET /a HTTP/1.1\r\nHost: a\r\nX: \(String(repeating: "b", count: 12_000))\r\n\r\n", "en-tête trop long"),
            ("DELETE \(root) HTTP/1.1\r\nHost: 127.0.0.1:\(port)\r\n\r\n", "autre méthode"),
            ("GET \(root)/../etat HTTP/1.1\r\nHost: 127.0.0.1:\(port)\r\n\r\n", "remontée de dossier")
        ] {
            Tests.same(raw(port, Data(r.utf8)), none, "même refus : \(n)")
        }
        Tests.same(asked.count, 0, "aucun appareil signalé sans secret")
        // Première visite : la page arrive, mais rien d'autre avant l'accord du Mac.
        let first = call(port, "GET", root), c = cookie(first)
        Tests.same(first.code, 200, "page servie")
        Tests.same(c.count, 22, "témoin donné")
        Tests.same(wait { asked.count == 1 }, true, "accord demandé")
        Tests.same(asked.first?.name, "iPhone", "appareil reconnu")
        Tests.same(asked.first?.ip, "127.0.0.1", "adresse de l'appareil")
        for h in [
            "Cache-Control: no-store", "X-Content-Type-Options: nosniff", "Referrer-Policy: no-referrer",
            "Content-Security-Policy: default-src 'none'; style-src 'nonce-", "HttpOnly; SameSite=Strict"
        ] { Tests.same(first.head.contains(h), true, "en-tête « \(h) »") }
        Tests.same(call(port, "GET", root + "/etat", cookie: c).json["ok"] as? Bool, false, "en attente")
        Tests.same(call(port, "GET", root + "/f/7", cookie: c).code, 403, "fichier refusé avant l'accord")
        Tests.same(call(port, "POST", root + "/texte", cookie: c, body: Data("x".utf8)).code, 403, "texte refusé avant l'accord")
        Tests.same(call(port, "GET", root + "/f/7").code, 403, "fichier refusé sans témoin")
        Tests.same(cookie(call(port, "GET", root, cookie: c)), "", "même appareil reconnu à la deuxième visite")
        s.change { $0.devices[0].state = .welcome }
        let st = call(port, "GET", root + "/etat", cookie: c).json, files = st["files"] as? [[String: Any]] ?? []
        Tests.same(st["ok"] as? Bool, true, "accepté")
        Tests.same(files.map { $0["n"] as? String ?? $0["t"] as? String ?? "" }, [give.lastPathComponent, "a<b"], "liste envoyée")
        Tests.same(
            String(decoding: call(port, "GET", root + "/etat", cookie: c).body, as: UTF8.self).contains(dir.path), false,
            "aucun chemin du Mac dans la liste")
        let f = call(port, "GET", root + "/f/7", cookie: c)
        Tests.same(f.body, big, "fichier reçu en entier")
        Tests.same(
            f.head.contains("Content-Length: 3000000")
                && f.head.contains("attachment; filename=\"Th_se _finale_.pdf\"; filename*=UTF-8''Th%C3%A8se%20%22finale%22.pdf"), true,
            "en-tête du fichier : \(f.head)")
        Tests.same(
            [
                call(port, "GET", root + "/f/99", cookie: c).code, call(port, "GET", root + "/f/8", cookie: c).code,
                call(port, "GET", root + "/v/7", cookie: c).code, call(port, "GET", root + "/f/-1", cookie: c).code
            ], [404, 404, 404, 404], "numéro inconnu")
        // Du téléphone vers le Mac.
        let up = call(
            port, "POST", root + "/envoi", cookie: c, body: big, more: ["X-Nom: ..%2F..%2Fsch%C3%A9ma.jpg", "Origin: http://127.0.0.1:\(port)"])
        Tests.same(up.code, 204, "envoi accepté")
        Tests.same(wait { came.count == 1 }, true, "envoi signalé")
        Tests.same(came.first?.lastPathComponent, "schéma.jpg", "nom nettoyé")
        Tests.same(came.first?.deletingLastPathComponent().standardizedFileURL, into.standardizedFileURL, "rangé dans le bon dossier")
        Tests.same(came.first.flatMap { try? Data(contentsOf: $0) }, big, "envoi complet")
        Tests.same(
            (try? came.first?.resourceValues(forKeys: [.quarantinePropertiesKey]))?.quarantineProperties != nil, true,
            "envoi marqué « vient d'ailleurs »")
        Tests.same(
            call(port, "POST", root + "/envoi", cookie: c, body: Data("neuf".utf8), more: ["X-Nom: sch%C3%A9ma.jpg"]).code, 204, "deuxième envoi")
        Tests.same(wait { came.count == 2 }, true, "deuxième signalé")
        Tests.same(came.last?.lastPathComponent, "schéma 2.jpg", "jamais d'écrasement")
        Tests.same(call(port, "POST", root + "/texte", cookie: c, body: Data("Énergie : 5 kWh".utf8)).code, 204, "texte accepté")
        Tests.same(wait { !texts.isEmpty }, true, "texte signalé")
        Tests.same(texts, ["Énergie : 5 kWh"], "texte reçu")
        Tests.same(
            [
                call(port, "POST", root + "/texte", cookie: c, body: Data([0xFF, 0xFE, 0x41])).code,
                call(port, "POST", root + "/texte", cookie: c, body: Data(repeating: 65, count: 200_001)).code
            ], [403, 413], "texte illisible ou trop long")
        s.change { $0.biggest = 1000 }
        Tests.same(
            call(port, "POST", root + "/envoi", cookie: c, body: Data(repeating: 1, count: 1001), more: ["X-Nom: a"]).code, 413,
            "fichier trop gros refusé")
        s.change { $0.biggest = 1 << 30 }
        // Télécommande : fermée tant que la case n'est pas cochée.
        Tests.same(call(port, "POST", root + "/touche", cookie: c, body: Data("suivante".utf8)).code, 403, "télécommande éteinte")
        s.change {
            $0.remote = true; $0.chrono.marks = [600]; $0.chrono.before = 42.5
        }
        Tests.same(
            [
                call(port, "POST", root + "/touche", cookie: c, body: Data("suivante".utf8)).code,
                call(port, "POST", root + "/touche", cookie: c, body: Data("⌘Q".utf8)).code
            ], [204, 403], "touche connue seulement")
        Tests.same(wait { !keys.isEmpty }, true, "touche signalée")
        Tests.same(keys, [.next], "diapo suivante")
        let ch = call(port, "GET", root + "/etat", cookie: c).json["chrono"] as? [String: Any]
        Tests.near(ch?["t"] as? Double, 42.5, 0.001, "temps envoyé")
        Tests.same(ch?["marks"] as? [Int], [600], "paliers envoyés")
        // Un autre appareil attend toujours, un appareil refusé ne passe plus.
        s.change { $0.ask = false }
        let c2 = cookie(call(port, "GET", root))
        Tests.same(wait { asked.count == 2 }, true, "deuxième appareil signalé")
        Tests.same(asked.last?.state, .waiting, "deuxième appareil en attente")
        Tests.same(call(port, "GET", root + "/f/7", cookie: c2).code, 403, "deuxième appareil sans accès")
        s.change { $0.devices[0].state = .refused }
        Tests.same(call(port, "GET", root + "/f/7", cookie: c).code, 403, "appareil déconnecté")
        Tests.same(call(port, "GET", root + "/etat", cookie: c).json["non"] as? Bool, true, "refus dit au téléphone")
        s.change { $0.devices[0].state = .welcome }
        // Un envoi coupé au milieu ne laisse rien ; l'arrêt coupe les transferts et ferme le port.
        let cut =
            Data(
                "POST \(root)/envoi HTTP/1.1\r\nHost: 127.0.0.1:\(port)\r\nCookie: bulle=\(c)\r\nX-Nom: moitie.bin\r\nContent-Length: 500000\r\n\r\n"
                    .utf8) + Data(repeating: 9, count: 100_000)
        func parts() -> Int {
            ((try? FileManager.default.contentsOfDirectory(atPath: FileManager.default.temporaryDirectory.path)) ?? []).filter {
                $0.hasPrefix("bulle-recu-")
            }.count
        }
        let before = parts(), p1 = plug(port)
        _ = cut.withUnsafeBytes { Darwin.send(p1 ?? -1, $0.baseAddress, cut.count, 0) }
        Tests.same(wait { parts() == before + 1 }, true, "envoi en cours")
        close(p1 ?? -1)
        Tests.same(wait { parts() == before && stopped == ["moitie.bin"] }, true, "envoi coupé : rien ne reste, et c'est dit")
        let p2 = plug(port)
        _ = cut.withUnsafeBytes { Darwin.send(p2 ?? -1, $0.baseAddress, cut.count, 0) }
        Tests.same(wait { parts() == before + 1 }, true, "autre envoi en cours")
        s.stop()
        Tests.same(wait { s.pulse.over && s.pulse.links == 0 && parts() == before }, true, "arrêt : connexions et morceaux partis")
        Tests.same(
            wait {
                plug(port).map {
                    close($0); return false
                } ?? true
            }, true, "arrêt : le port ne répond plus")
        close(p2 ?? -1)
        Tests.same(
            ((try? FileManager.default.contentsOfDirectory(atPath: into.path)) ?? []).sorted(), ["schéma 2.jpg", "schéma.jpg"],
            "seuls les envois complets restent")
    }
    /// Délais et nombre de connexions, avec des délais raccourcis pour l'essai.
    static func limits() {
        let was = PhoneLink.patience
        PhoneLink.patience = (0.4, 0.5)
        defer { PhoneLink.patience = was }
        var port: UInt16 = 0, asked: [PhoneDevice] = []
        guard
            let s = PhoneServer(
                ip: "127.0.0.1", folder: FileManager.default.temporaryDirectory, page: { _ in "ok" },
                tell: { e in if case .ready(let p) = e { port = p } else if case .asks(let d) = e { asked.append(d) } })
        else { return }
        s.change { $0.ask = false }
        s.start()
        Tests.same(wait { port > 0 }, true, "deuxième serveur")
        let t = Date(), slow = raw(port, Data("GET / HTTP/1.1\r\n".utf8), hold: true, seconds: 4)
        Tests.same(slow, Data(), "en-tête jamais fini : raccroché")
        Tests.same(Date().timeIntervalSince(t) < 3, true, "raccroché à temps")
        let c = cookie(call(port, "GET", "/\(s.secret)"))
        Tests.same(wait { asked.first?.state == .welcome }, true, "accord non demandé : premier appareil accepté")
        Tests.same(call(port, "GET", "/\(s.secret)/etat", cookie: c).json["ok"] as? Bool, true, "premier appareil admis")
        let half = raw(
            port, Data("POST /\(s.secret)/texte HTTP/1.1\r\nHost: 127.0.0.1:\(port)\r\nCookie: bulle=\(c)\r\nContent-Length: 50\r\n\r\nabc".utf8),
            hold: true, seconds: 4)
        Tests.same(half, Data(), "corps jamais fini : raccroché")
        _ = wait { s.pulse.links == 0 }
        PhoneLink.patience = (6, 6)
        let l = (0..<PhoneServer.most).compactMap { _ in plug(port) }
        Tests.same(wait { s.pulse.links == PhoneServer.most }, true, "connexions pleines")
        Tests.same(raw(port, Data("GET / HTTP/1.1\r\nHost: a\r\n\r\n".utf8), seconds: 3)?.count ?? 0, 0, "une de trop : coupée")
        l.forEach { close($0) }
        Tests.same(wait { s.pulse.links == 0 }, true, "connexions rendues")
        var full = 0
        for _ in 0..<14 where call(port, "GET", "/\(s.secret)").code == 200 { full += 1 }
        Tests.same(full, 11, "douze appareils au plus")
        s.stop()
        Tests.same(wait { s.pulse.over }, true, "deuxième serveur arrêté")
    }

    // MARK: Fenêtre

    /// Sans échange, le pont se coupe seul ; un chronomètre en marche le garde ouvert.
    private static func idle() {
        let was = PhoneBridge.patience
        PhoneBridge.patience = { 1.2 }
        defer { PhoneBridge.patience = was }
        guard let w = Clicks.open("Pont avec mon téléphone"), let b = PhoneBridge.current else { return }
        Clicks.check(Clicks.until { b.server != nil && b.state != .starting }, "pont ouvert pour l'attente")
        b.toggle()
        Clicks.pump(2)
        Clicks.check(b.server != nil, "chronomètre en marche : pont gardé")
        b.toggle()
        let s = b.server
        Clicks.check(Clicks.until { b.state == .idle }, "pont coupé sans échange : \(b.state)")
        Clicks.check(s?.pulse.over == true && b.server == nil, "plus rien n'écoute")
        Clicks.check(Clicks.find(w, "Pont coupé après un temps sans échange.") != nil, "coupure dite")
        Clicks.click(w, "Rouvrir le pont", role: "AXButton")
        Clicks.check(Clicks.until { if case .on = b.state { true } else { false } }, "pont rouvert")
        Clicks.check(b.server?.secret != s?.secret, "nouveau secret")
        w.close()
    }
    static func clicks() {
        idle()
        twice()
        leaving()
        let dir = FileManager.default.temporaryDirectory.appending(path: "clics-tel-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let was = (PhoneBridge.folder, PhoneBridge.paste, PhoneBridge.copy, PhoneBridge.act, PhoneBridge.note, IslandModel.shared.files)
        var pasted: [String] = [], keys: [PhoneKey] = [], notes: [String] = []
        PhoneBridge.folder = { dir }
        PhoneBridge.paste = { pasted.append($0) }
        PhoneBridge.copy = { .text("copie d'essai") }
        PhoneBridge.act = { keys.append($0) }
        PhoneBridge.note = { notes.append($0) }
        defer {
            (PhoneBridge.folder, PhoneBridge.paste, PhoneBridge.copy, PhoneBridge.act, PhoneBridge.note, IslandModel.shared.files) = was
            try? FileManager.default.removeItem(at: dir)
        }
        guard let w = Clicks.open("Pont avec mon téléphone"), let b = PhoneBridge.current else { return }
        func address() -> (UInt16, String)? {
            if case .on(let u) = b.state, let x = URL(string: u), let p = x.port { (UInt16(p), x.path) } else { nil }
        }
        Clicks.check(Clicks.until { address() != nil }, "pont ouvert : \(b.state)")
        guard let (port, root) = address() else { return }
        Clicks.check(Clicks.find(w, "Code QR à scanner avec le téléphone") != nil, "code QR montré")
        if case .on(let u) = b.state, let i = QR.image(u)?.cgImage(forProposedRect: nil, context: nil, hints: nil) {
            Clicks.check(QR.read(i) == [u], "code QR relu : \(QR.read(i))")
        }
        TestsPDF.shoot(w, "pont")
        let c = cookie(call(port, "GET", root))
        Clicks.check(Clicks.until { Clicks.find(w, "Accepter", role: "AXButton") != nil }, "accord demandé")
        TestsPDF.shoot(w, "pont-accord")
        Clicks.check(call(port, "GET", root + "/etat", cookie: c).json["ok"] as? Bool == false, "pas encore admis")
        Clicks.click(w, "Accepter", role: "AXButton")
        Clicks.check(call(port, "GET", root + "/etat", cookie: c).json["ok"] as? Bool == true, "admis d'un clic")
        Clicks.click(w, "La dernière copie")
        let files = call(port, "GET", root + "/etat", cookie: c).json["files"] as? [[String: Any]]
        Clicks.check(files?.first?["t"] as? String == "copie d'essai", "copie proposée : \(files ?? [])")
        let page = TestsPDF.scanned(["Réaction exothermique", "Mesure de température"]), png = PDFPagesImage.png(page)
        _ = call(port, "POST", root + "/envoi", cookie: c, body: png, more: ["X-Nom: tableau.png"])
        Clicks.check(Clicks.until { Clicks.find(w, "tableau.png") != nil }, "photo reçue montrée")
        Clicks.check(IslandModel.shared.files.contains { $0.lastPathComponent == "tableau.png" } || optI("phone.to") == 1, "photo sur l'étagère")
        Clicks.click(w, "Lire le texte", role: "AXButton")
        Clicks.check(Clicks.until { !notes.isEmpty }, "texte lu")
        Clicks.check(
            notes.first?.contains("exothermique") == true && notes.first?.contains("tableau.png") == true,
            "texte de la photo dans la note : \(notes)")
        _ = call(port, "POST", root + "/texte", cookie: c, body: Data("du téléphone".utf8))
        Clicks.check(Clicks.until { pasted == ["du téléphone"] }, "texte dans le presse-papiers")
        Clicks.check(call(port, "POST", root + "/touche", cookie: c, body: Data("suivante".utf8)).code == 403, "télécommande éteinte au départ")
        Clicks.click(w, "Télécommande de présentation")
        Clicks.check(b.remote, "télécommande allumée")
        _ = call(port, "POST", root + "/touche", cookie: c, body: Data("suivante".utf8))
        Clicks.check(Clicks.until { keys == [.next] }, "diapo suivante demandée")
        _ = call(port, "POST", root + "/touche", cookie: c, body: Data("depart".utf8))
        Clicks.check(Clicks.until { b.chrono.running }, "chronomètre lancé du téléphone")
        TestsPDF.shoot(w, "pont-tele")
        b.smaller()
        Clicks.pump(0.3)
        TestsPDF.shoot(w, "pont-petit")
        Clicks.check(Clicks.find(w, "Agrandir", role: "AXButton") != nil && w.frame.width < 400, "fenêtre réduite")
        Clicks.click(w, "Pause", role: "AXButton")
        Clicks.check(!b.chrono.running, "chronomètre en pause")
        Clicks.click(w, "Agrandir", role: "AXButton")
        Clicks.check(!b.small, "fenêtre rendue")
        let s = b.server
        w.close()
        Clicks.pump(0.3)
        Clicks.check(b.state == .off && s?.pulse.over == true && plug(port) == nil, "fermer la fenêtre coupe tout")
    }
}
/// Image PNG de la première page d'un PDF, pour jouer le rôle d'une photo.
enum PDFPagesImage {
    static func png(_ d: Data) -> Data {
        guard let p = PDFDocument(data: d)?.page(at: 0), let i = PDFPages.picture(p, side: 1600) else { return Data() }
        return NSBitmapImageRep(cgImage: i).representation(using: .png, properties: [:]) ?? Data()
    }
}
#endif
