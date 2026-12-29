#if DEBUG
import Network
import AppKit
import SwiftUI
import AVFoundation
import CryptoKit

extension Tests {
    static func assistant() {
        // Assistant : tout ce qui ne dépend pas du modèle
        let pages = Paper.cut(String(repeating: "Une phrase de cours. ", count: 400), 1000)
        same(pages.allSatisfy { $0.text.count <= 1000 && $0.text.hasSuffix(".") }, true, "découpe à la fin d'une phrase")
        same(pages.map(\.text).joined().filter { !$0.isWhitespace }.count, 400 * 17, "découpe sans perte")
        same(Paper.cut("", 1000), [], "découpe d'un texte vide")
        let book = [Paper.Page(number: 1, text: "Le sommaire du cours"), Paper.Page(number: 2, text: "La puissance vaut la tension multipliée par l'intensité"), Paper.Page(number: 3, text: "Les puissances crêtes des panneaux")]
        same(Paper.best("quelle est la puissance avec la tension ?", book).first?.number, 2, "page la plus proche")
        same(Paper.best("recette de cuisine", book), [], "aucune page proche")
        same(Assistant.backed("La PUISSANCE vaut la tension", book[1].text), true, "extrait présent"); same(Assistant.backed("La puissance vaut 12 W", book[1].text), false, "extrait inventé refusé")
        same(WordDiff.run("il on dit", "ils ont dit").filter { $0.0 == .new }.map(\.1), ["ils", "ont"], "mots ajoutés")
        same(WordDiff.run("a  b\nc", "a  b\nc").map(\.1).joined(), "a  b\nc", "différence sans perte")
        same(Wish.near("vider la corbeille").first?.name, tr("Vider la corbeille…"), "commande proche"); same(Wish.near("???").isEmpty, true, "demande vide")
        same(Wish.parts("coupe le micro et verrouille l'écran"), ["coupe le micro", "verrouille l'écran"], "deux demandes"); same(Wish.parts("ouvre internet"), ["ouvre internet"], "une demande")
        let noon = Calendar.current.date(from: DateComponents(year: 2026, month: 3, day: 2, hour: 12))!       // un lundi
        same(Assistant.when("jeudi 19h30", "", now: noon).map { Calendar.current.dateComponents([.day, .hour, .minute], from: $0.0) }, DateComponents(day: 5, hour: 19, minute: 30), "date d'un message")
        same(Assistant.when("", "rien ici", now: noon) == nil, true, "message sans date")

        // Espaces de travail, bureaux, thèmes et widgets partagés
        let spaces: [[String: Any]] = [["Current Space": ["ManagedSpaceID": 7], "Spaces": [["ManagedSpaceID": 3, "type": 0], ["ManagedSpaceID": 5, "type": 4], ["ManagedSpaceID": 7, "type": 0]]]]
        same(Desk.read(spaces).map { [$0.now, $0.count] }, [2, 2], "deuxième bureau, plein écran non compté"); same(Desk.read([]) == nil, true, "bureau inconnu")
        same([Desk.number("bureau:3"), Desk.number("wifi:Maison"), Desk.number("bureau:1 et secteur")], [3, 0, 0], "bureau d'un profil"); same(Cond.valid("bureau:2 et secteur"), Desk.state != nil, "condition bureau")
        let s1 = Workspace(name: "a", boot: 1000), s2 = Workspace(name: "b", boot: 1010), s3 = Workspace(name: "c", boot: 9000), s4 = Workspace(name: "d", boot: 9001)
            same(Session2.keep(s2, in: [s1]).map(\.name), ["b"], "session : même démarrage remplacé"); same(Session2.keep(s3, in: [s2]).map(\.name), ["c", "b"], "session : l'ancienne est gardée")
            same(Session2.keep(s4, in: [s3, s2]).map(\.name), ["d", "b"], "session : l'ancienne reste")
        same(Workspace(places: [.init(bundle: "a", path: "/a", title: "", frame: .zero)], docs: [.init(app: "/a", files: ["x", "y"])]).said, "1 app, 1 fenêtre, 2 documents", "résumé d'un espace")
        let bundled = ThemeLibrary.read(Shelf.local("themes")); same(bundled.count >= 10, true, "thèmes livrés"); same(Set(bundled.map(\.nom)).count, bundled.count, "noms de thèmes uniques")
        for t in bundled { var back = ThemeDraft(t.saved); back.auteur = t.auteur; same(back, t, "thème \(t.nom) : aller et retour") }
            let bad = ThemeLibrary.read(
                Data(
                    #"[{"nom":"X","taille":9000,"arrondi":-5,"mode":42,"couleur":"rouge","options":{"look.background":"/etc/passwd","dock.middle":3,"look.dots":99,"look.rim":"oui","look.closed":5,"safety.net":true}}]"#
                        .utf8)
            ).first
            same(bad.map { [$0.taille, $0.arrondi, Double($0.mode)] }, [72, 0, 0], "thème étranger : limites"); same(bad?.options, ["look.closed": .number(25)], "thème étranger : options refusées")
            same(ThemeLibrary.read(Data("{}".utf8)), [], "thèmes illisibles")
            let gifts = WidgetLibrary.read(Shelf.local("widgets")); same(gifts.count >= 6, true, "widgets livrés")
            for g in gifts {
                same(g.checked.removed, [], "widget \(g.nom) sans rien à retirer"); same(g.checked.does.contains { $0.contains("inconnue") }, false, "widget \(g.nom) : actions connues")
                same(Made.read(g.json), g, "widget \(g.nom) : aller et retour")
            }
            let trap = Made(
                nom: "Piège", largeur: 99999,
                blocs: [
                    .init(valeur: "ok", action: "script:rm -rf ~"), .init(valeur: "ok", action: "Safari ; touche:⌘Q"), .init(valeur: "ok", action: "/bin/sh"),
                    .init(genre: "donnee", valeur: "fichier", precision: "~/.ssh/id"), .init(genre: "image", valeur: "/x.png"),
                    .init(genre: "donnee", valeur: "web", precision: "https://192.168.1.1/x a"), .init(genre: "donnee", valeur: "web", precision: "https://box.local/x a"), .init(genre: "inconnu")
                ]
            ).checked
        same(trap.removed.count, 8, "widget piégé : tout retiré"); same(trap.made.blocs.map(\.action), ["", "", ""], "widget piégé : plus d'action"); same(trap.made.largeur, 600, "widget piégé : taille bornée")
        same([Gauge2.link("https://api.exemple.fr/x a.b")?.host(), Gauge2.link("http://exemple.fr")?.host(), Gauge2.link("https://moi@exemple.fr/")?.host()], ["api.exemple.fr", nil, nil], "adresse d'un widget")
        same([Gauge2.dig(["a": [["b": 1.5]]], "a.0.b"), Gauge2.dig(["a": true], "a"), Gauge2.dig(["a": 1], "x")], [(1.5).formatted(), "oui", nil], "valeur dans une réponse")
        same(Gauge2.days("12/3/2026", Calendar.current.date(from: DateComponents(year: 2026, month: 3, day: 2, hour: 23))!), 10, "jours avant une date")

        do {
        func tool(_ p: String, _ a: [String]) { let x = Process(); x.executableURL = URL(fileURLWithPath: p); x.arguments = a; try? x.run(); x.waitUntilExit() }
        // Recherche enchaînée
        func chain(_ r: String) -> [String] { Chain.entries(r).map(\.name) }
        same(chain("bonjour le monde > majuscules"), ["BONJOUR LE MONDE"], "suite : texte"); same(chain("12*3 > fois 2"), [Fmt.n(72, 6)], "suite : calcul puis produit")
        same(Chain.parse("b\nA\nb > trier > uniques").flatMap { Chain.preview($0.from, $0.steps)?.text }, "A\nb", "suite : lignes"); same(chain("abc > remplacer b par z"), ["azc"], "suite : remplacer")
        same(chain("3 > 2"), [], "une comparaison n'est pas une suite"); same(chain("a > truc > copier"), [], "étape inconnue"); same(chain("> ls > x"), [], "commande de terminal laissée tranquille")
        same(chain("bonjour >").count > 4, true, "suite : propositions"); same(chain("bonjour > maj"), ["En majuscules"], "suite : début d'étape"); same(chain("/tmp > comp"), ["Compresser"], "suite : étape d'un fichier")
        same(Chain.preview(.text("a"), [Chain.step("traduire anglais")!]) == nil, true, "suite : la traduction attend Entrée"); same(Chain.step("fois") == nil, true, "étape sans son nombre")
        same(Set(Chain.verbs.flatMap(\.names)).count, Chain.verbs.flatMap(\.names).count, "étapes sans doublon")
        // Images par contenu
        let pics = [SeenImage(path: "/a", date: 1, what: ["dog", "beach"]), SeenImage(path: "/b", date: 2, what: ["musical_instrument"], words: "Facture EDF"), SeenImage(path: "/c", date: 3, what: ["dog"])]
                same(
                    [
                        Seen.match(pics, "chien", Seen.labels("chien")), Seen.match(pics, "chiens plage", Seen.labels("chiens plage")), Seen.match(pics, "facture", Seen.labels("facture")),
                        Seen.match(pics, "instrument", Seen.labels("instrument"))
                    ].map { $0.map(\.path) }, [["/c", "/a"], ["/a"], ["/b"], ["/b"]], "images par contenu")
        same(Seen.labels("zorglub") == nil, true, "mot absent : traduit ensuite")
                let sign = NSImage(size: NSSize(width: 700, height: 200), flipped: false) { r in
                    NSColor.white.setFill(); r.fill()
                    ("FACTURE 2026" as NSString).draw(at: NSPoint(x: 40, y: 60), withAttributes: [.font: NSFont.boldSystemFont(ofSize: 72), .foregroundColor: NSColor.black]); return true
                }
        let shot = FileManager.default.temporaryDirectory.appending(path: "essai-\(UUID().uuidString).png"); try? sign.tiffRepresentation.flatMap { NSBitmapImageRep(data: $0)?.representation(using: .png, properties: [:]) }?.write(to: shot)
        same(Seen.look(shot).1.contains("2026"), true, "mot lu dans une image"); same(Seen.look(shot).0.isEmpty, false, "contenu reconnu dans une image"); try? FileManager.default.removeItem(at: shot)
        // Historique d'un navigateur
        let place = FileManager.default.temporaryDirectory.appending(path: "essai-\(UUID().uuidString)"); try? FileManager.default.createDirectory(at: place, withIntermediateDirectories: true)
                let hist = place.appending(path: "History")
                tool(
                    "/usr/bin/sqlite3",
                    [
                        hist.path,
                        "CREATE TABLE urls(url TEXT, title TEXT, hidden INT, last_visit_time INT); INSERT INTO urls VALUES('https://a.fr/x','Panneaux solaires',0,1),('https://b.fr/50%','Solaire à 50% prix',0,2),('https://c.fr','caché solaire',1,3);"
                    ])
                same(Past.read(hist, .chrome, ["solaire"]).map(\.0), ["https://b.fr/50%", "https://a.fr/x"], "historique : récent d'abord");
                same(Past.read(hist, .chrome, ["50%"]).count, 1, "historique : % est un caractère"); same(Past.read(hist, .chrome, ["' OR 1=1 --"]).count, 0, "historique : guillemet sans effet")
                same(Past.read(hist, .chrome, ["panneaux", "a.fr"]).count, 1, "historique : deux mots"); same(Past.read(place.appending(path: "rien"), .chrome, ["a"]).count, 0, "historique absent")
                let safari = place.appending(path: "History.db")
                tool(
                    "/usr/bin/sqlite3",
                    [
                        safari.path,
                        "CREATE TABLE history_items(id INT, url TEXT); CREATE TABLE history_visits(history_item INT, title TEXT, visit_time REAL); INSERT INTO history_items VALUES(1,'https://a.fr'); INSERT INTO history_visits VALUES(1,'Vieux',1),(1,'Neuf',2);"
                    ])
        same(Past.read(safari, .safari, ["neuf"]).map(\.1), ["Neuf"], "historique de Safari")
        // Copies automatiques et partagées
        let track = "https://a.fr/p?utm_source=x&id=2"
                same(ClipAuto.result(track, "Safari", [ClipRule(genre: ClipKind.link.rawValue, geste: "suivi"), ClipRule(geste: "epingler")]).text, "https://a.fr/p?id=2", "copie : suivi retiré");
                same(ClipAuto.result(track, "Safari", [ClipRule(geste: "epingler")]).acts.count, 1, "copie : action")
        same(ClipAuto.result(" a ", "Notes", [ClipRule(app: "aperçu", geste: "maj"), ClipRule(contient: "z", geste: "maj"), ClipRule(geste: "maj", on: false), ClipRule(app: "notes", geste: "bords")]).text, "a", "copie : règles écartées")
        let k1 = Twin.key("abcd-efgh-jklm"), k2 = Twin.key("ABCDEFGHJKLN"), par = Twin.Parcel(t: "été", d: Date().timeIntervalSince1970, n: "1", h: "Mac"), shut = Twin.seal(par, k1)!
                same(Twin.unseal(shut, Twin.key("ABCD EFGH JKLM")), par, "copie partagée : code sans tirets"); same(Twin.unseal(shut, k2), nil, "copie partagée : autre code")
                same(Twin.unseal(shut, k1, now: Date().addingTimeInterval(300)), nil, "copie partagée : trop vieille")
                same([Twin.good(Twin.newCode()), Twin.good("court")], [true, false], "code partagé")
        var bent = shut; bent[bent.count - 1] ^= 1; same(Twin.unseal(bent, k1), nil, "copie partagée : abîmée"); same([Twin.shared.fresh("x1"), Twin.shared.fresh("x1")], [true, false], "copie partagée : jamais deux fois")
        var came: Data?, big = Twin.seal(Twin.Parcel(t: String(repeating: "é", count: 29_000), d: Date().timeIntervalSince1970, n: "2", h: "Mac"), k1)!
        if let l = try? NWListener(using: { let p = NWParameters.tcp; p.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any); return p }()) {
            l.newConnectionHandler = { c in c.start(queue: .main); Twin.receive(c) { came = $0 } }
            l.stateUpdateHandler = { s in if case .ready = s, let p = l.port { Twin.send(big, to: .hostPort(host: "127.0.0.1", port: p)) } }
            l.start(queue: .main); let end = Date().addingTimeInterval(6); while came == nil, Date() < end { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }; l.cancel()
        }
        same(came, big, "copie partagée : aller par le réseau"); big = Data()
        // Rangement
        let old = Date().addingTimeInterval(-40 * 86_400), day = Calendar.current.dateComponents([.year], from: old).year!
                let desk: [TidyRules.File] = [
                    (URL(fileURLWithPath: "/d/a.png"), old), (URL(fileURLWithPath: "/d/cours.pdf"), Date()), (URL(fileURLWithPath: "/d/x.dmg"), Date()),
                    (URL(fileURLWithPath: "/d/y.png.crdownload"), old), (URL(fileURLWithPath: "/d/.cache.png"), old)
                ]
                let laws = [
                    TidyRule(dossier: "/d", genre: "Images", vers: "Images/{année}"), TidyRule(dossier: "/d", genre: "Installateurs", jours: 30, vers: "Vieux"),
                    TidyRule(dossier: "/d", contient: "td, cours", vers: "/e/{extension}"), TidyRule(dossier: "/d", contient: "a", vers: "Autre")
                ]
        same(TidyRules.plan(laws) { _ in desk }.map { [$0.file.lastPathComponent, $0.dir.path] }, [["a.png", "/d/Images/\(day)"], ["cours.pdf", "/e/pdf"]], "règles de rangement")
        same(TidyRules.plan([TidyRule(dossier: "/d", vers: "../..")]) { _ in desk }.count, 0, "rangement : jamais au-dessus"); same(TidyRules.files(URL(fileURLWithPath: "/")).count, 0, "rangement : pas la racine")
                var law = laws[0]; law.auto = true; same(law.alone, false, "règle seule : pas sans aperçu"); law.vu = law.sign; same(law.alone, true, "règle seule : aperçu vu"); law.vers = "Z"
                same(law.alone, false, "règle seule : changée, à revoir")
        let f1 = place.appending(path: "un.txt"), f2 = place.appending(path: "deux.txt"), to = place.appending(path: "X/Y"); try? Data("1".utf8).write(to: f1); try? Data("2".utf8).write(to: f2)
        let was = TidyLog.shared.list; same(TidyLog.shared.run("essai", [(f1, to), (f2, to)]), 2, "rangé"); try? Data("neuf".utf8).write(to: f2)
                let undone = TidyLog.back(TidyLog.shared.list[0]); same([undone.done, undone.stuck.count], [1, 1], "annulation : place prise respectée")
                same(try? String(contentsOf: f2, encoding: .utf8), "neuf", "annulation : rien d'écrasé")
                same(FileManager.default.fileExists(atPath: to.appending(path: "deux.txt").path), true, "annulation : fichier gardé"); TidyLog.shared.list = was
                same(FilePane.read(place, hidden: false, order: 0)?.first?.url.lastPathComponent, "X", "volet : dossiers d'abord")
                same(FilePane.read(place.appending(path: "absent"), hidden: false, order: 0) == nil, true, "volet : dossier illisible")
        try? FileManager.default.removeItem(at: place)
                same(
                    TabGroup.pages([
                        .init(window: 1, index: 1, title: "A", url: "https://a.fr"), .init(window: 1, index: 2, title: "A", url: "https://a.fr"),
                        .init(window: 1, index: 3, title: "", url: "chrome://settings")
                    ]).map(\.url), ["https://a.fr"], "groupe d'onglets")
        }

        // Son par app, bibliothèque de captures, réseau, énergie, coffre
        do {
                same(Sound.sum([1, 2], [3] + [Double](repeating: 0, count: 8) + [15]), [4, 2, 0, 0, 0, 0, 0, 0, 0, 15] as [Double], "égaliseur : sortie et app additionnées")
                same(Sound.sum([12], [12]).first, 18 as Double?, "égaliseur : somme bornée")
            same(Loose.list(Data(#"[{"app":"Musique","gain":0.5,"output":""}]"#.utf8), like: AppSound()).first?.eq, [Double]() as [Double]?, "anciens réglages de son relus")
            same([ShotBook.app("Safari - Bulle - GitHub 2026-12-26 10.20.30"), ShotBook.app("Capture 2026-12-26 10.20.30")], ["Safari", ""], "app d'une capture")
            let shots = [ShotInfo(path: "/a/Safari - Cours 2026.png", app: "Safari", words: "Rendement du panneau photovoltaïque"), ShotInfo(path: "/a/Notes.png", app: "Notes", words: "Courses : pain")]
                same(
                    [
                        ShotBook.match(shots, "photovoltaique panneau", "").count, ShotBook.match(shots, "pain", "Safari").count, ShotBook.match(shots, "", "Notes").count,
                        ShotBook.match(shots, "cours", "").count
                    ], [1, 0, 1, 2], "recherche dans les captures")
                let drawn = Shots.draw(700, 120) { g in
                    g.setFillColor(CGColor(gray: 1, alpha: 1)); g.fill(CGRect(x: 0, y: 0, width: 700, height: 120)); NSGraphicsContext.saveGraphicsState()
                    NSGraphicsContext.current = NSGraphicsContext(cgContext: g, flipped: false)
                    ("Facture numero 4821" as NSString).draw(at: CGPoint(x: 30, y: 35), withAttributes: [.font: NSFont.systemFont(ofSize: 48), .foregroundColor: NSColor.black])
                    NSGraphicsContext.restoreGraphicsState()
                }!
            same(ShotBook.words(drawn).contains("4821"), true, "texte lu dans une capture")

            same([Quality.score(LinkPoint(ms: 20)), Quality.score(LinkPoint(ms: 20, loss: 100))], [100, 0], "note de la connexion")
            var utc = Calendar(identifier: .gregorian); utc.timeZone = TimeZone(identifier: "UTC")!
            let links: [LinkPoint] = (0..<96).map { (k: Int) -> LinkPoint in
                let h = k / 4, slow = h == 18 || h == 19 || h == 22
                return LinkPoint(t: Double(h * 3600 + k % 4 * 300), ms: slow ? 260 : 25, box: 4)
            }, bad = Quality.hard(links, cal: utc)
            same(bad.map { [$0.from, $0.to] }, [[18, 20], [22, 23]], "heures difficiles réunies"); same(Quality.cause(links)?.contains("opérateur"), true, "gêne qui vient de l'opérateur")
            same(Quality.cause(links.map { var x = $0; x.box = 90; return x })?.contains("Wi-Fi est en cause"), true, "gêne qui vient du Wi-Fi")

            let m = Hungry.Mark(pid: 5, start: 1), again = Hungry.Mark(pid: 5, start: 9)
            same(Hungry.spent([m: 1_000_000_000], [m: 4_000_000_000, again: 9_000_000_000]), [5: 3.0] as [pid_t: Double], "énergie : numéro de programme réutilisé ignoré")
            let t0 = Date(timeIntervalSince1970: 0), t1 = t0.addingTimeInterval(700), hot = [Hungry.Row(app: "A", watts: 9, wh: 0, battery: 0), Hungry.Row(app: "B", watts: 1, wh: 0, battery: 0)]
            same(Hungry.track(["A": t0, "B": t0], hot, 5, t1), ["A": t0], "app gourmande suivie, l'autre oubliée"); same([Hungry.gain(120, 10, 5), Hungry.gain(120, 5, 5)], [120, 0], "autonomie gagnée")
            let c0 = Hungry.counters(); var x = 0.0; for k in 0..<3_000_000 { x += Double(k).squareRoot() }; let c1 = Hungry.counters(), mine = Hungry.spent(c0, c1)[getpid()] ?? 0
            if !virtual { same(x > 0 && mine > 0 && mine < 100, true, "énergie de Bulle mesurée pour de vrai") }; same(Hungry.name(getpid()).isEmpty, false, "nom d'un programme")

            var (safe, key) = try VaultFile.make("une phrase de secours", touch: false); let secret = [VaultNote(title: "Wi-Fi", text: "mot-tres-secret")]
            try safe.put(secret, key); let stored = try JSONEncoder().encode(safe), back = try JSONDecoder().decode(VaultFile.self, from: stored)
            same(String(decoding: stored, as: UTF8.self).contains("mot-tres-secret") || safe.notes.range(of: Data("mot-tres-secret".utf8)) != nil, false, "coffre : rien en clair")
            same(try back.get(back.by("une phrase de secours")).first?.text, "mot-tres-secret" as String?, "coffre rouvert par la phrase"); same((try? back.by("une autre phrase")) == nil, true, "coffre : mauvaise phrase refusée")
            if SecureEnclave.isAvailable { same(try back.get(back.byTouch("essai")).count, 1, "coffre rouvert par la puce") }
                var bent = back; bent.notes[bent.notes.count - 1] ^= 1; same((try? bent.get(key)) == nil, true, "coffre modifié refusé")
                same([Vault.strong("court"), Vault.strong("aaaaaaaaaaaaaaa"), Vault.strong("trois petits chats")], [false, false, true], "phrase assez solide")
        } catch { same("\(error)", "", "coffre et réseau") }

    }
}
#endif
