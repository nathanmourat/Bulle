#if DEBUG
import AppKit
import SwiftUI

/// Essais de la corbeille et du premier lancement, dans des dossiers jetables. Ni la vraie corbeille, ni le Finder, ni le dossier Applications.
enum TestsArrival {
    private static let fm = FileManager.default
    private static func place(_ name: String) -> URL {
        let d = fm.temporaryDirectory.appending(path: "\(name)-\(UUID().uuidString)").resolvingSymlinksInPath()
        try? fm.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }
    private static func put(_ d: URL, _ name: String, _ s: String = "x") {
        let u = d.appending(path: name)
        try? fm.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? Data(s.utf8).write(to: u)
    }
    private static func names(_ d: URL) -> [String] { ((try? fm.contentsOfDirectory(atPath: d.path)) ?? []).sorted() }
    /// Ce que répond le Finder : une liste de textes, ou un seul mot.
    private static func answer(_ l: [String]) -> NSAppleEventDescriptor {
        let d = NSAppleEventDescriptor.list()
        for (i, s) in l.enumerated() { d.insert(NSAppleEventDescriptor(string: s), at: i + 1) }
        return d
    }

    static func logic() { reading(); taking(); housing(); docks() }

    private static func reading() {
        let d = place("corbeille"), other = place("disque"); defer { try? fm.removeItem(at: d); try? fm.removeItem(at: other) }
        Tests.same(TrashShelf.files([d]), [], "corbeille vide")
        for n in ["vieux.txt", "été « 1 ».pdf"] { put(d, n); Thread.sleep(forTimeInterval: 0.02) }
        put(d, ".DS_Store"); put(other, "clé.txt")
        Tests.same(TrashShelf.files([d])?.map(\.lastPathComponent), ["été « 1 ».pdf", "vieux.txt"], "le plus récent d'abord, sans les fichiers cachés")
        Tests.same(TrashShelf.files([d, other, d.appending(path: "absent")])?.count, 3, "un disque absent n'empêche rien")
        Tests.same(TrashShelf.files([d.appending(path: "absent"), other]), nil, "corbeille principale fermée : on passe par le Finder")
        try? fm.setAttributes([.posixPermissions: 0], ofItemAtPath: d.path)
        Tests.same(TrashShelf.files([d]), nil, "dossier refusé par macOS")
        try? fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: d.path)
        Tests.same(TrashShelf.parse(nil), nil, "Finder refusé")
        Tests.same(TrashShelf.parse(answer([])), [], "Finder : corbeille vide")
        Tests.same(TrashShelf.parse(answer(["file:///a/b%20c.txt", "file:///a/dossier/"]))?.map(\.lastPathComponent), ["b c.txt", "dossier"], "Finder : adresses lues")
        Tests.same(TrashShelf.parse(NSAppleEventDescriptor(string: "autre")), nil, "Finder : réponse inattendue")
        Tests.same(TrashShelf.quoted(#"a"b\c"#), #""a\"b\\c""#, "guillemets protégés")
        // Les deux scripts sont compris par AppleScript. Rien n'est envoyé au Finder.
        for s in [TrashShelf.listing, TrashShelf.taking("file:///a%22b/", to: URL(fileURLWithPath: #"/tmp/mon "dossier" \ été"#))] {
            var e: NSDictionary?
            Tests.same(NSAppleScript(source: s)?.compileAndReturnError(&e), true, "script lisible : \(e?["NSAppleScriptErrorMessage"] ?? "")")
        }
    }

    /// Attend la réponse d'une reprise.
    private static func take(_ u: URL, _ dir: URL) -> TrashShelf.Outcome? {
        var o: TrashShelf.Outcome?
        TrashShelf.shared.take(u, to: dir) { o = $0 }
        let end = Date().addingTimeInterval(5)
        while o == nil, Date() < end { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }
        return o
    }
    private static func load() {
        TrashShelf.shared.forget(); TrashShelf.shared.load()
        let end = Date().addingTimeInterval(5)
        while TrashShelf.shared.state == .reading, Date() < end { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }
    }
    private static func taking() {
        let s = TrashShelf.shared, folders = TrashShelf.folders, ask = TrashShelf.ask, d = place("corbeille"), desk = place("bureau")
        defer { TrashShelf.folders = folders; TrashShelf.ask = ask; s.forget(); try? fm.removeItem(at: d); try? fm.removeItem(at: desk) }
        TrashShelf.folders = { [d] }
        TrashShelf.ask = { _, then in Tests.same(true, false, "le Finder ne doit pas être appelé"); then(nil) }
        put(d, "a.txt", "neuf"); put(d, "dossier/b.txt"); put(desk, "a.txt", "ancien")
        load()
        let l = s.state == .ready([]) ? [] : TrashShelf.files([d]) ?? []
        Tests.same(s.direct, true, "lecture directe")
        guard let a = l.first(where: { $0.lastPathComponent == "a.txt" }), let b = l.first(where: { $0.lastPathComponent == "dossier" }) else { return Tests.same(l.count, 2, "deux éléments lus") }
        Tests.same(take(a, desk), .done(desk.appending(path: "a 2.txt")), "nom déjà pris : le fichier reçoit un numéro")
        Tests.same((try? String(contentsOf: desk.appending(path: "a.txt"), encoding: .utf8)), "ancien", "celui du bureau n'est pas remplacé")
        Tests.same(take(a, desk), .gone, "déjà sorti")
        if case .done = take(b, desk) {} else { Tests.same(true, false, "dossier sorti") }
        Tests.same(names(desk), ["a 2.txt", "a.txt", "dossier"], "tout est sur le bureau")
        Tests.same(s.state, .ready([]), "la liste se vide")
        // Sans accès au disque : tout passe par le Finder.
        TrashShelf.folders = { [d.appending(path: "absent")] }
        var said: [String] = [], reply: NSAppleEventDescriptor? = answer(["file:///c%20d.txt"])
        TrashShelf.ask = { q, then in said.append(q); then(reply) }
        load()
        let c = URL(string: "file:///c%20d.txt")!
        Tests.same(s.state, .ready([c]), "liste donnée par le Finder"); Tests.same(s.direct, false, "lecture par le Finder")
        for (word, want) in [("pris", TrashShelf.Outcome.taken), ("autre", .refused), ("fait", .done(desk.appending(path: "c d.txt")))] {
            reply = NSAppleEventDescriptor(string: word); Tests.same(take(c, desk), want, "réponse « \(word) »")
        }
        Tests.same(said.last?.contains("\"file:///c%20d.txt\""), true, "l'adresse donnée par le Finder lui revient à l'identique")
        Tests.same(s.state, .ready([]), "retiré de la liste"); Tests.same(s.busy, [], "plus rien en cours")
        reply = nil; load()
        Tests.same(s.state, .refused, "refus montré, pas une corbeille vide")
        Tests.same(take(c, desk), .refused, "refus au moment de sortir un fichier")
    }

    private static func app(_ u: URL, _ version: String, id: String = "essai.bulle") {
        put(u, "Contents/Info.plist", "<?xml version=\"1.0\"?><plist version=\"1.0\"><dict><key>CFBundleIdentifier</key><string>\(id)</string><key>CFBundleShortVersionString</key><string>\(version)</string></dict></plist>")
        put(u, "Contents/MacOS/Bulle", version)
        for p in [u.path, u.path + "/Contents/MacOS/Bulle"] { setxattr(p, "com.apple.quarantine", "0081;0;Essai;", 13, 0, 0) }
    }
    private static func housing() {
        for (p, ok) in [
            ("/Applications/Bulle.app", true), ("/Users/a/Applications/Bulle.app", true), ("/Applications/Outils/Bulle.app", true), ("/Volumes/SSD/Applications/Bulle.app", true),
            ("/Users/a/Downloads/Bulle.app", false), ("/Users/a/Desktop/Bulle.app", false), ("/Volumes/Bulle 6.0/Bulle.app", false), ("/private/var/folders/x/AppTranslocation/1/d/Bulle.app", false),
            ("/private/var/folders/x/AppTranslocation/1/d/Applications/Bulle.app", false)
        ] { Tests.same(Settle.placed(p), ok, "à sa place : \(p)") }
        let d = place("rangement"); defer { try? fm.removeItem(at: d) }
        let from = d.appending(path: "Downloads/Bulle.app"), apps = d.appending(path: "Applications"), to = apps.appending(path: "Bulle.app"), bin = d.appending(path: "corbeille")
        try? fm.createDirectory(at: bin, withIntermediateDirectories: true)
        app(from, "6.1")
        let closed = d.appending(path: "ferme"); try? fm.createDirectory(at: closed, withIntermediateDirectories: true)
        try? fm.setAttributes([.posixPermissions: 0o500], ofItemAtPath: closed.path)
        Tests.same(Settle.folder([closed, apps]), apps, "dossier fermé : on prend le suivant, créé au besoin")
        Tests.same(Settle.folder([closed]), nil, "aucun dossier où écrire")
        var valid = true
        func go() -> Settle.Outcome { Settle.copy(from, to: apps, valid: { _ in valid }, bin: { try fm.moveItem(at: $0, to: bin.appending(path: UUID().uuidString)) }) }
        valid = false
        Tests.same(go(), .failed, "copie abîmée refusée"); Tests.same(names(apps), [], "rien ne reste après un refus")
        valid = true
        Tests.same(go(), .moved(to), "rangée"); Tests.same(names(apps), ["Bulle.app"], "une seule app, aucun reste")
        Tests.same(fm.fileExists(atPath: from.path), true, "l'original n'est pas touché")
        Tests.same([to.path, to.path + "/Contents/MacOS/Bulle"].map { (p: String) -> Int in getxattr(p, "com.apple.quarantine", nil, 0, 0, 0) }, [-1, -1], "marque retirée de la copie")
        Tests.same(getxattr(from.path, "com.apple.quarantine", nil, 0, 0, 0) > 0, true, "marque gardée sur l'original")
        Tests.same(go(), .already(to), "même version déjà rangée")
        try? fm.removeItem(at: to); app(to, "7.0")
        Tests.same(go(), .already(to), "une version plus récente n'est pas remplacée"); Tests.same(Versions.version(to), "7.0", "toujours la 7.0")
        try? fm.removeItem(at: to); app(to, "6.0")
        Tests.same(go(), .moved(to), "une version plus ancienne est remplacée"); Tests.same(Versions.version(to), "6.1", "la 6.1 est en place")
        Tests.same(names(bin).count, 1, "l'ancienne est dans la corbeille")
        try? fm.removeItem(at: to); app(to, "1.0", id: "autre.app")
        // La vraie app, avec sa vraie signature, copiée dans un dossier jetable.
        let me = Bundle.main.bundleURL, real = d.appending(path: "vraie"), signed: (URL) -> Bool = { Versions.info($0) != nil }
        try? fm.createDirectory(at: real, withIntermediateDirectories: true)
        if me.pathExtension == "app", signed(me) {
            Tests.same(Settle.copy(me, to: real, valid: signed, bin: { _ in }), .moved(real.appending(path: "Bulle.app")), "la vraie Bulle se range")
            Tests.same(signed(real.appending(path: "Bulle.app")), true, "sa signature reste valable")
        }
        Tests.same(go(), .other, "une autre app du même nom"); Tests.same(Versions.version(to), "1.0", "elle ne bouge pas")
    }

    private static func docks() {
        for (hidden, side, mine, covered) in [(false, Edge.bottom, Edge.bottom, true), (true, .bottom, .bottom, false), (false, .left, .bottom, false), (false, .left, .left, true), (false, .right, .left, false)] {
            let l = AppleDock.Look(hidden: hidden, edge: side)
            Tests.same(AppleDock.covered(l, by: mine), covered, "Dock d'Apple \(side), masqué \(hidden), Bulle \(mine)")
            Tests.same(AppleDock.covered(l, by: AppleDock.free(l)), false, "le côté proposé est libre")
        }
    }

    // MARK: Vraies fenêtres

    /// La fenêtre de la corbeille, remplie de faux fichiers : les images et les mesures ne lisent jamais la vraie.
    static var panels: [String] {
        let d = fm.temporaryDirectory.appending(path: "bulle-fausse-corbeille")
        for n in ["Rapport de stage.pdf", "Photo de vacances.jpg", "Mesures.csv", "Ancien dossier/notes.txt", "Musique.mp3"] { put(d, n) }
        TrashShelf.folders = { [d] }
        return ["Ouvrir la corbeille"]
    }

    static func clicks() {
        let folders = TrashShelf.folders, ask = TrashShelf.ask, run = Settle.run, read = AppleDock.read, edge = Prefs.shared.edge, companion = Prefs.shared.companion, d = place("clics-corbeille")
        defer { TrashShelf.folders = folders; TrashShelf.ask = ask; Settle.run = run; AppleDock.read = read; Prefs.shared.edge = edge; Prefs.shared.companion = companion; try? fm.removeItem(at: d) }
        TrashShelf.folders = { [d] }
        put(d, "rapport.pdf"); put(d, "photo.png")
        if let w = Clicks.open("Ouvrir la corbeille") {
            Clicks.check(Clicks.until { Clicks.find(w, "rapport.pdf") != nil && Clicks.find(w, "photo.png") != nil }, "fichiers de la corbeille montrés")
            Clicks.check(["Sur le bureau", "Ailleurs…", "Ouvrir dans le Finder", "Actualiser", "Vider la corbeille…"].allSatisfy { Clicks.find(w, $0, role: "AXButton") != nil }, "boutons de la corbeille")
            Clicks.field(w, 0, "rapp")
            Clicks.check(Clicks.until { Clicks.find(w, "photo.png") == nil } && Clicks.find(w, "rapport.pdf") != nil, "recherche dans la corbeille")
            for n in names(d) { try? fm.removeItem(at: d.appending(path: n)) }
            Clicks.click(w, "Actualiser")
            Clicks.check(Clicks.until { Clicks.find(w, "La corbeille est vide") != nil }, "corbeille vide")
            TrashShelf.folders = { [d.appending(path: "absent")] }; TrashShelf.ask = { _, then in then(nil) }
            Clicks.click(w, "Actualiser")
            Clicks.check(Clicks.until { Clicks.find(w, "macOS n'a pas laissé Bulle lire la corbeille") != nil } && Clicks.find(w, "Ouvrir les réglages", role: "AXButton") != nil, "refus expliqué, avec un bouton")
            w.close()
        }
        var asked = 0, look = AppleDock.Look(hidden: false, edge: .bottom)
        Settle.run = { asked += 1 }; AppleDock.read = { look }; Prefs.shared.edge = .bottom; Prefs.shared.companion = false
        if let w = Clicks.open("Accueil et autorisations") {
            Clicks.click(w, "Ranger…"); Clicks.check(asked == 1, "« Ranger… » lance le rangement")
            Clicks.click(w, "Mettre Bulle sur le côté"); Clicks.check(Prefs.shared.edge == .left, "Bulle passe à gauche")
            Clicks.check(Clicks.until { Clicks.find(w, "Mettre Bulle sur le côté") == nil }, "plus de recouvrement : le bouton part")
            Prefs.shared.edge = .bottom
            Clicks.check(Clicks.until { Clicks.find(w, "Mettre Bulle sur le côté") != nil }, "le recouvrement revient")
            Prefs.shared.companion = true
            Clicks.check(Clicks.until { Clicks.find(w, "Mettre Bulle sur le côté") == nil } && Clicks.find(w, "Bulle complète le Dock d'Apple") != nil, "en complément, rien n'est recouvert")
            Prefs.shared.companion = false
            look.hidden = true
            Clicks.check(Clicks.until { Clicks.find(w, "Le Dock d'Apple est masqué") != nil }, "⌥⌘D est vu sans rouvrir la fenêtre")
            w.close()
        }
    }
}
#endif
