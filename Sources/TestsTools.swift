#if DEBUG
import Network
import AppKit
import SwiftUI
import AVFoundation
import CryptoKit

extension Tests {
    static func captures() {
        let at = { (h: Int, m: Int) in Calendar.current.date(from: DateComponents(year: 2026, month: 5, day: 4, hour: h, minute: m))! }
        let gif = FileManager.default.temporaryDirectory.appending(path: "bulle-essai.gif")
        // Captures
        let page = Shots.draw(120, 400) { g in for y in 0..<400 { let v = Double((y * 7919 + y * y) % 251) / 251; g.setFillColor(CGColor(gray: v, alpha: 1)); g.fill(CGRect(x: 0, y: y, width: 120, height: 1)) } }!
        do {
            // Une page de 1500 lignes vue par une fenêtre de 300, avec un bandeau fixe de 30 en haut et de 20 en bas.
            func ink(_ y: Int) -> CGFloat { CGFloat((y &* 2_654_435_761 >> 7 ^ y &* y &* 97) % 251) / 251 }
            func paint(_ g: CGContext, _ h: Int, _ f: (Int) -> CGFloat) { for y in 0..<h { g.setFillColor(CGColor(gray: f(y), alpha: 1)); g.fill(CGRect(x: 0, y: h - 1 - y, width: 120, height: 1)) } }
            func seen(_ at: Int, bars: Bool) -> CGImage { Shots.draw(120, 300) { g in paint(g, 300) { y in bars && y < 30 ? 0.2 + CGFloat(y % 5) / 10 : bars && y >= 280 ? 0.7 - CGFloat(y % 4) / 10 : ink(at + y) } }! }
            let a = LongShot(seen(0, bars: true)); var fine = true
            for y in [170, 340, 480] { fine = a.add(seen(y, bars: true), hint: 180) && fine }
            same(fine, true, "longue page : les vues se recouvrent"); same(a.height, 780, "longue page : hauteur")
            let want = Shots.rows(Shots.draw(120, 780) { g in paint(g, 780) { y in y < 30 ? 0.2 + CGFloat(y % 5) / 10 : y >= 760 ? 0.7 - CGFloat((y - 480) % 4) / 10 : ink(y) } }!, 64), got = Shots.rows(a.image()!, 64)
            same(zip(want, got).filter { abs(Int($0[5]) - Int($1[5])) > 3 }.count, 0, "longue page : bandeaux une seule fois, aucune ligne perdue ni doublée")
            _ = a.add(seen(480, bars: true), hint: 180); same([a.still ? 1 : 0, a.height], [1, 780], "longue page : fin reconnue")
            let b = LongShot(seen(0, bars: false)); same(b.add(seen(1100, bars: false), hint: 180), false, "longue page : vues sans rapport refusées")
        }
        same(Shots.size("1200x800"), CGSize(width: 1200, height: 800), "taille fixe"); same(Shots.size("grand"), nil, "taille illisible")
        let white = Shots.draw(200, 100) { g in g.setFillColor(CGColor(gray: 1, alpha: 1)); g.fill(CGRect(x: 0, y: 0, width: 200, height: 100)) }!
            func px(_ i: CGImage, _ x: Int, _ y: Int) -> [Int] {
                var b = [UInt8](repeating: 0, count: 4)
                b.withUnsafeMutableBytes { p in
                    let g = CGContext(
                        data: p.baseAddress, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
                    g.draw(i, in: CGRect(x: -x, y: y - i.height + 1, width: i.width, height: i.height))
                }; return b[0..<3].map(Int.init)
            }
            let boxed = Editor.render(white, [Mark(kind: .box, points: [CGPoint(x: 20, y: 10), CGPoint(x: 60, y: 40)], color: RGB(r: 0, g: 0, b: 1), width: 4)])!
            same([px(boxed, 20, 25), px(boxed, 40, 25), px(boxed, 20, 80)], [[0, 0, 255], [255, 255, 255], [255, 255, 255]], "cadre dessiné au bon endroit")
        let framed = Shots.frame(white, 10, RGB(r: 1, g: 0, b: 0))!; same([framed.width, framed.height], [220, 120], "marge autour d'une fenêtre"); same(px(framed, 110, 60), [255, 255, 255], "fenêtre au centre")
        same(["ecris à lea@exemple.fr", "06 12 34 56 78", "ip 192.168.1.20", "il fait 25 degrés"].map { Editor.secret($0).isEmpty }, [false, false, false, true], "zones à flouter")
        same(Reader.join(["Une phrase assez longue pour", "continuer ici.", "- un point", "fin de mo-", "t"]), "Une phrase assez longue pour continuer ici.\n- un point\nfin de mot", "paragraphes rejoints")
            same(
                Reader.table([
                    ("A", CGRect(x: 0.1, y: 0.8, width: 0.1, height: 0.05)), ("B", CGRect(x: 0.5, y: 0.81, width: 0.1, height: 0.05)), ("2", CGRect(x: 0.5, y: 0.6, width: 0.1, height: 0.05))
                ]), "A\tB\n\t2", "tableau lu")
            same(Reader.link("voir www.exemple.fr")?.host(), "www.exemple.fr", "lien lu")
        same(Swatches.colors(framed).count >= 2, true, "palette"); same(Compare.difference(white, white) != nil, true, "comparaison")
            let ax = [CGPoint(x: 10, y: 90), CGPoint(x: 110, y: 90), CGPoint(x: 10, y: 90), CGPoint(x: 10, y: 10)]
            same(Trace.map(CGPoint(x: 60, y: 50), ax, [0, 10, 0, 100]), CGPoint(x: 5, y: 50), "point d'un graphique"); same(Trace.map(.zero, [], [0, 1, 0, 1]), nil, "graphique sans repère")
            let curve = Shots.draw(120, 100) { g in
                g.setFillColor(CGColor(gray: 1, alpha: 1)); g.fill(CGRect(x: 0, y: 0, width: 120, height: 100)); g.setFillColor(CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 1))
                for x in 10..<110 { g.fill(CGRect(x: x, y: x / 2 + 10, width: 1, height: 2)) }
            }!
        let tr1 = Trace.follow(curve, CGPoint(x: 50, y: 64), ax); same(tr1.count > 20 && tr1.allSatisfy { abs((100 - $0.y) - ($0.x / 2 + 10)) < 2 }, true, "courbe suivie par sa couleur")
            same(Gif.next(720, bytes: 60e6, limit: 15e6).map { Int($0) }, 342, "GIF réduit"); same(Gif.next(720, bytes: 10e6, limit: 15e6), nil, "GIF assez petit")
            same(Film.pixels(CGRect(x: 0, y: 0, width: 101, height: 51), 1) == (100, 50), true, "vidéo de taille paire")

        // Automatisation
        let truth: (String) -> Bool? = { ["a": true, "b": false, "wifi:Chez moi": true][$0] }
        same(["a et b", "a ou b", "non b et a", "b ou (a et non b)", "wifi:Chez moi et a", "", "a et", "zut", "(a"].map { Cond.eval($0, truth) }, [false, true, true, true, true, true, nil, nil, nil], "conditions combinées")
        same([Cond.valid("wifi:Maison et (heure:8h-18h ou batterie<30) et non jour:dimanche"), Cond.valid("meteo:pluie")], [true, false], "conditions connues")
        same([Rules.due("07:30", 3, 450), Rules.due("vendredi 17:00", 6, 1020), Rules.due("vendredi 17:00", 5, 1020), Rules.due("lundi,mardi 8:00", 3, 480), Rules.due("bientôt", 1, 0)], [true, true, false, true, false], "heure d'une règle")
        same(Rules.file("/tmp/x/*.pdf") == ("/tmp/x", "*.pdf"), true, "dossier surveillé"); same(Set(Rules.events.map(\.0)).count, Rules.events.count, "déclencheurs")
        same(Leader.parse("⌃⌥A").map { $0.mods }, 0x1800, "raccourci écrit"); same([Leader.parse("A") == nil, Leader.parse("") == nil, Leader.parse("⌃⌥AB") == nil], [true, true, true], "raccourci refusé")
            same(
                [
                    Radial.sector(CGSize(width: 0, height: -90), 8), Radial.sector(CGSize(width: 90, height: 0), 8), Radial.sector(CGSize(width: -90, height: 0), 4),
                    Radial.sector(CGSize(width: -5, height: -90), 8), Radial.sector(.zero, 8)
                ], [0, 2, 3, 0, nil], "menu circulaire")
            same(Remote.parse(URL(string: "bulle://do?action=Note%20du%20jour&cle=x")!).map { "\($0.0) \($0.1)" }, "Note du jour x", "lien bulle");
            same(Remote.parse(URL(string: "bulle://do")!) == nil, true, "lien vide"); same(Remote.parse(URL(string: "https://do?action=x")!) == nil, true, "lien étranger")
            let habit = ["9|Notes": (1...6).map { "2026-05-0\($0)" }, "9|Safari": ["2026-05-01"], "8|Mail": (1...6).map { "2025-01-0\($0)" }]
            same(Routine.find(habit, today: at(9, 0).addingTimeInterval(3 * 86400)).map { "\($0.0) \($0.1)" }, ["9 Notes"], "habitudes")
            let shared = try! PropertyListSerialization.data(
                fromPropertyList: [
                    "profilBulle": 1, "profil": try! JSONEncoder().encode(Profile(name: "Reçu", apps: ["/Applications/Safari.app", "deed:script:rm", "/bin/sh"], folders: ["smart:x"])),
                    "plus": try! JSONEncoder().encode(ProfileExtra(when: "a", open: true))
                ], format: .xml, options: 0)
        same(ProfileExtras.unpack(shared).map { [$0.0.apps, $0.0.folders, [$0.1.when, "\($0.1.open)"]] }, [["/Applications/Safari.app"], [], ["", "false"]], "profil reçu sans action cachée")
        for r in [Rule(deed: "Ranger le bureau par type…"), Rule(deed: "Routine du matin"), Rule(deed: "Routine du soir")] { same(Deed.known(r.deed), true, "modèle de règle : \(r.deed)") }
        for d in optPairs("auto.leaderKeys").map(\.1) + Radial.items.map(\.1) + optL("auto.morning") + optL("auto.evening") { same(Deed.known(d), true, "action d'origine : \(d)") }

        // Messages
        same(["wifi", "battery.25", "xmark.octagon", "speaker.wave.2", "calendar", "hourglass"].map { Msg.kind($0).id }, ["net", "battery", "error", "sound", "agenda", "other"], "types de messages")
        same([Msg.wet([0, 0, 0.4, 1, 0]), Msg.wet([0.5, 1]), Msg.wet([0, 0, 0, 0, 0]), Msg.wet([])], [30, nil, nil, nil], "pluie dans l'heure")
            let alert =
                "<feed><entry><cap:areaDesc>Rhône</cap:areaDesc><cap:event>Severe thunderstorm warning</cap:event><cap:expires>2026-05-04T20:00:00+00:00</cap:expires><cap:severity>Severe</cap:severity></entry><entry><cap:areaDesc>Ain</cap:areaDesc><cap:severity>Severe</cap:severity></entry></feed>"
        same(Msg.warnings(alert, "rhone"), [Msg.Warning(area: "Rhône", level: "orange", what: "orages", until: "2026-05-04T20:00:00+00:00")], "vigilance")
        same(Msg.line(["strHomeTeam": "Lyon", "strAwayTeam": "Nancy", "intHomeScore": "2", "intAwayScore": 1]), "Lyon 2 - 1 Nancy", "score"); same(Msg.line(["strHomeTeam": "Lyon"]), nil, "match sans score")
        same(["1Z999AA10123456784", "6A12345678901", "LX123456789FR", "12345678", "1234567890", "ABC"].map { Msg.carrier($0).0 }, ["UPS", "La Poste", "La Poste", "Mondial Relay", "DHL", "17TRACK"], "transporteurs")
        same([Arrivals.airdrop("0083;5f;sharingd;A"), Arrivals.airdrop("0083;5f;Safari;A"), Arrivals.airdrop("")], [true, false, false], "airdrop")
        same([Updates.newer("1.10", than: "1.9"), Updates.newer("2.0", than: "2.0.0"), Updates.newer("1.2.3", than: "1.3"), Updates.newer("build", than: "1")], [true, false, false, false], "versions d'apps")
        same(Updates.feed("<enclosure sparkle:shortVersionString=\"2.1\"/><sparkle:shortVersionString>2.10</sparkle:shortVersionString>"), "2.10", "flux de mise à jour")
            same(
                Brew.parse(Data(#"{"formulae":[{"name":"jq","installed_versions":["1.6"],"current_version":"1.7"}],"casks":[{"name":"vlc","installed_versions":"3.0","current_version":"3.1"}]}"#.utf8))
                    .map { "\($0.0) \($0.1) \($0.2)" }, ["vlc 3.0 3.1", "jq 1.6 1.7"], "homebrew")
        let letter = Lan.seal("Salut", "motdepasse")!
            same(
                [
                    Lan.open(letter, "motdepasse")?.text, Lan.open(letter, "autrecode")?.text, Lan.open(letter, "motdepasse", Date().addingTimeInterval(600))?.text,
                    Lan.open(Data([1, 2]), "motdepasse")?.text
                ], ["Salut", nil, nil, nil], "message entre deux Mac : code faux, message ancien")
        same(Builds.step(["make": at(9, 0)], ["cargo"], at(9, 5)).1.map { "\($0.0) \($0.1)" }, ["make 300"], "fin de compilation")
        same(Transfers.text(done: 50_000_000, total: 100_000_000, speed: 1_000_000).hasSuffix("50 s"), true, "temps restant d'un téléchargement")

        // Accessibilité
            same(
                [
                    Flashing.risky([0, 1, 0, 1, 0, 1, 0, 1, 0, 1], Array(repeating: 0.05, count: 10)), Flashing.risky([0, 1, 0, 1], Array(repeating: 0.5, count: 4)),
                    Flashing.risky([0.5, 0.52, 0.5, 0.52], Array(repeating: 0.02, count: 4))
                ], [true, false, false], "clignotement")
            same(Voice.match("bulle semaine", ["Semaine", "Notes"])?.name, "Semaine", "voix : nom exact")
            same(Voice.match("ranger le bureau", ["Ranger le bureau par type…", "Notes"]).map { "\($0.exact)" }, "false", "voix : nom approchant, à confirmer")
            same(Voice.match("bonjour tout le monde", ["Semaine"]) == nil, true, "voix : rien")
        same([Access.macScale("DEFAULT"), Access.macScale("XXL"), Access.macScale(nil)], [1, 1.2, 1], "taille de texte de macOS")
        for s in Tour.steps where !s.3.isEmpty { same(Deed.known(s.3), true, "visite : \(s.3)") }
            for l in ["US", "German", "Spanish-ISO", "Dvorak", "French"] {
                let k = ["A", "C", "Q", "M"].map { Shortcut.key($0, layout: "com.apple.keylayout." + l) }; same(k.contains(-1), false, "clavier \(l)")
                same(Set(k).count, 4, "clavier \(l) : touches distinctes")
            }
            for l in ["en", "es", "rcf"] {
                let d = Bundle.main.path(forResource: "Localizable", ofType: "strings", inDirectory: nil, forLocalization: l).flatMap { NSDictionary(contentsOfFile: $0) as? [String: String] } ?? [:]
                same(d["Batterie"] != nil && d["Corbeille"] != "Corbeille", true, "langue \(l)")
                if l != "rcf" {
                    let miss = Opts.groups.flatMap(\.list).filter { d[$0.name] == nil && !$0.id.hasPrefix("msg.off") }.map(\.name)
                    same(Array(miss.prefix(5)), [], "langue \(l) : tous les réglages traduits")
                }
            }

        // Mesures, mémoire, extensions
            same(WinList.seen(CGRect(x: 0, y: 0, width: 100, height: 100), under: [CGRect(x: 0, y: 0, width: 50, height: 100)]), 0.5, "part visible d'un widget")
            same(WinList.seen(CGRect(x: 0, y: 0, width: 10, height: 10), under: []), 1, "widget dégagé")
        same(Shared.stamp(gif) == Shared.stamp(gif), true, "empreinte d'image"); let one = Shared.frames("essai") { [] }; same(Shared.frames("essai") { [] } === one, true, "images partagées")
        let long = tmpGif(frames: 30), film = FileManager.default.temporaryDirectory.appending(path: "bulle-essai.mov")
        if let p = Picture(long) {
            same(GifMovie.write(p, 320, to: film), true, "animation convertie"); let a = AVURLAsset(url: film), g = AVAssetImageGenerator(asset: a); g.requestedTimeToleranceBefore = .zero; g.requestedTimeToleranceAfter = .zero
            same((a.duration.seconds * 100).rounded() / 100, 3, "animation convertie : durée")
                for k in [0, 14, 29] {
                    let x = p.frame(k, 320).map(Flashing.light) ?? -1,
                        y = (try? g.copyCGImage(at: CMTime(seconds: Double(k) * 0.1 + 0.05, preferredTimescale: 600), actualTime: nil)).map(Flashing.light) ?? -2
                    ; same(abs(x - y) < 0.04, true, "animation convertie : image \(k), \(x) et \(y)")
                }
        } else { same(true, false, "gif long illisible") }
        let ext = "bulle.commande({nom:'Majuscules',mots:'texte'},function(t){return [{titre:t.toUpperCase(),copier:t}]})"
            same(Extensions.call(ext).0.flatMap { try? JSONDecoder().decode([Extensions.Offer].self, from: $0) }?.map(\.nom), ["Majuscules"], "extension lue")
            same(Extensions.call(ext, id: "0", text: "l'\"été\"").0.flatMap { try? JSONDecoder().decode([Extensions.Row].self, from: $0) }?.map(\.titre), ["L'\"ÉTÉ\""], "extension lancée")
        same(Extensions.call("zut(").0 == nil, true, "extension fausse"); same(Extensions.call("while(true){}", timeout: 1).0 == nil, true, "extension sans fin arrêtée")
        same(Extensions.escape(), "refusé refusé refusé", "bac à sable : fichiers, écriture, réseau")
            same(Deed.find("semaine")?.name, "Semaine", "commande par son nom"); let t0 = CACurrentMediaTime(); for _ in 0..<50 { _ = Command.matching("bat") }
            let per = (CACurrentMediaTime() - t0) * 20; if per > 8 { print("Lent : recherche de commandes \(per) ms") }

        MenuCache.put(-7, [], at(9, 0)); same([MenuCache.get(-7, at(9, 5)) != nil, MenuCache.get(-7, at(9, 20)) != nil, MenuCache.get(-8) != nil], [true, false, false], "menus gardés dix minutes")

        // Formats réels, écrits puis relus
        let still = Picture(tmpGif(frames: 3))!.frame(1, 64)!
        for (type, name) in [("public.png", "png"), ("public.jpeg", "jpg"), ("public.heic", "heic"), ("public.tiff", "tiff"), ("com.microsoft.bmp", "bmp")] {
            let u = FileManager.default.temporaryDirectory.appending(path: "bulle-format.\(name)")
            if let d = CGImageDestinationCreateWithURL(u as CFURL, type as CFString, 1, nil) { CGImageDestinationAddImage(d, still, nil); CGImageDestinationFinalize(d) }
            let p = Picture(u); same(p?.frame(0, 64).map { abs(Flashing.light($0) - Flashing.light(still)) < 0.03 }, true, "format \(name)"); same(p?.delays, [], "format \(name) : image fixe")
        }
            let webp = FileManager.default.temporaryDirectory.appending(path: "bulle-format.webp")
            try? Data(base64Encoded: "UklGRiIAAABXRUJQVlA4IBYAAAAwAQCdASoBAAEADsD+JaQAA3AAAAAA")!.write(to: webp); same(Picture(webp)?.frame(0, 8)?.width, 1, "format webp")

        // Écrans simulés : un seul, deux côte à côte, un au-dessus, un à gauche (coordonnées négatives), puis débranché
            let a = NSRect(x: 0, y: 0, width: 1710, height: 1112), right = NSRect(x: 1710, y: 0, width: 1920, height: 1080), above = NSRect(x: -100, y: 1112, width: 1920, height: 1080),
                left = NSRect(x: -2560, y: -200, width: 2560, height: 1440)
            for (s, n) in [(right, "à droite"), (above, "au-dessus"), (left, "à gauche")] {
                let w = NSRect(x: s.midX, y: s.midY, width: 200, height: 100); same(Widgets.visible(w, on: [a, s]), w, "écran \(n) : le widget reste")
                same(a.contains(Widgets.visible(w, on: [a])), true, "écran \(n) débranché : le widget revient")
            }
        same(Widgets.visible(a, on: []), a, "aucun écran")

        // Fichiers des anciennes versions
        let v31 = Data(#"[{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","file":"chat.gif","name":"Chat","x":10,"y":20,"width":200,"ratio":1.5}]"#.utf8)
            let oldWidget = ((try? JSONSerialization.jsonObject(with: v31)) as? [[String: Any]])?.first.flatMap { try? JSONSerialization.data(withJSONObject: $0) }.map {
                Loose.one($0, like: ImageWidget(name: "", file: "", ratio: 1, x: 0, y: 0, width: 100))
            }
        same(oldWidget.map { [$0.name, $0.file, "\($0.width)", "\($0.opacity)", $0.alt] }, ["Chat", "chat.gif", "200.0", "1.0", ""], "widget de la version 3.1")
        same((try? JSONDecoder().decode(Profile.self, from: Data(#"{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","name":"Cours","apps":["/Applications/Safari.app"],"folders":[]}"#.utf8)))?.name, "Cours", "profil de la version 2")
        same(Loose.one(Data(#"{"deed":"Semaine","key":3,"mods":4096}"#.utf8), like: CustomKey()).profile, "", "raccourci de la version 3.2"); same(Loose.one(Data("abîmé".utf8), like: Rule()).event, "heure", "fichier abîmé")

        // Clé de signature : une clé annoncée est acceptée, une inconnue jamais.
        let k1 = Data("ancienne".utf8), k2 = Data("nouvelle".utf8), k3 = Data("autre".utf8)
        same(KeyChange.accepts(k1, current: k1, announced: []), true, "même clé"); same(KeyChange.accepts(k2, current: k1, announced: []), false, "clé inconnue")
        same(KeyChange.accepts(k2, current: k1, announced: [KeyChange.print(k2).uppercased()]), true, "clé annoncée"); same(KeyChange.accepts(k3, current: k1, announced: [KeyChange.print(k2)]), false, "clé non annoncée")
        // Copie chiffrée de la clé, avec de faux fichiers.
        let safe = FileManager.default.temporaryDirectory.appending(path: "bulle-cle-essai-\(getpid())"), copy = safe.appending(path: "copie.dmg"), fake = safe.appending(path: "signature")
        try? FileManager.default.removeItem(at: safe); try? FileManager.default.createDirectory(at: fake, withIntermediateDirectories: true)
        try? Data("contenu secret d'essai".utf8).write(to: fake.appending(path: "a")); try? Data([1, 2, 3]).write(to: fake.appending(path: "b"))
        var made = KeyBackup.make(fake, to: copy, "motdepasse-essai")
        // Un Mac virtuel refuse parfois d'ouvrir une image disque tout juste écrite.
        for _ in 0..<3 where virtual && made != nil {
            try? FileManager.default.removeItem(at: copy)
            Thread.sleep(forTimeInterval: 2)
            made = KeyBackup.make(fake, to: copy, "motdepasse-essai")
        }
        same(made, nil, "copie de la clé")
        same((try? Data(contentsOf: copy))?.range(of: Data("contenu secret".utf8)) == nil, true, "copie illisible sans mot de passe"); try? FileManager.default.removeItem(at: safe)
        // Mémoire suivie sur plusieurs heures.
        func day(_ slope: Double, _ hours: Int) -> [HealthPoint] { (0..<hours * 6).map { HealthPoint(t: Double($0) * 600, memory: 100 + slope * Double($0) / 144 + Double($0 % 3), cpu: 1) } }
            same(Health.growth(day(0, 3)) == nil, true, "mémoire : trop court pour conclure"); same(abs(Health.growth(day(0, 24)) ?? 99) < 3, true, "mémoire stable")
            same(abs((Health.growth(day(240, 24)) ?? 0) - 240) < 5, true, "mémoire qui monte")

        // Images rangées pour la puce graphique : mêmes couleurs, même sens, transparence gardée.
        func patch(_ clear: Bool) -> CGImage {
            let info = (clear ? CGImageAlphaInfo.premultipliedLast : .noneSkipLast).rawValue
            let c = CGContext(data: nil, width: 128, height: 96, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: info)!
            if !clear { c.setFillColor(CGColor(srgbRed: 0.2, green: 0.6, blue: 0.9, alpha: 1)); c.fill(CGRect(x: 0, y: 0, width: 128, height: 96)) }
            c.setFillColor(CGColor(srgbRed: 0.9, green: 0.1, blue: 0.2, alpha: 1)); c.fill(CGRect(x: 0, y: 0, width: 40, height: 30))
            return c.makeImage()!
        }
        same(Compact.opaque(patch(false)), true, "image pleine"); same(Compact.opaque(patch(true)), false, "image transparente")
        for (n, i, w) in [("compacte", patch(false), 40_000_000), ("transparente", patch(true), 40_000_000), ("petite", patch(false), 1000)] {
            let g = Bench.compactGap(i, weight: w)
            same(g < (virtual ? 0.04 : 0.012), true, "image \(n) dessinée pareil : écart \(Int(g * 1000)) pour mille")
        }

    }
}
#endif
