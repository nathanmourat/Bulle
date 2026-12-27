import Network
#if DEBUG
import AppKit
import SwiftUI
import AVFoundation
import CryptoKit

/// Bulle --tests : vérifie la logique sans ouvrir l'interface ni toucher aux réglages.
enum Tests {
    /// GIF de 640 × 360, dégradé qui avance, dix images par seconde.
    static func tmpGif(frames: Int) -> URL {
        let u = FileManager.default.temporaryDirectory.appending(path: "bulle-long-\(frames).gif")
        guard let d = CGImageDestinationCreateWithURL(u as CFURL, "com.compuserve.gif" as CFString, frames, nil) else { return u }
        for k in 0..<frames {
            let c = CGContext(data: nil, width: 640, height: 360, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
                let v = Double(k) / Double(frames); c.setFillColor(CGColor(srgbRed: v, green: 0.3, blue: 1 - v, alpha: 1)); c.fill(CGRect(x: 0, y: 0, width: 640, height: 360)); c.setFillColor(.white)
                c.fillEllipse(in: CGRect(x: v * 540, y: 130, width: 100, height: 100))
            CGImageDestinationAddImage(d, c.makeImage()!, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: 0.1]] as CFDictionary)
        }
        CGImageDestinationFinalize(d); return u
    }
    static func run() -> Never {
        setbuf(stdout, nil)
        var failed = 0, total = 0
        func same<T: Equatable>(_ a: T, _ b: T, _ name: String) { total += 1; if a != b { failed += 1; print("ÉCHEC \(name) : \(a) au lieu de \(b)") } }
        // Les Mac de GitHub sont des machines virtuelles : carte graphique simulée, aucun compteur d'énergie.
        var vm: Int32 = 0, vmSize = 4; sysctlbyname("kern.hv_vmm_present", &vm, &vmSize, nil, 0); let virtual = vm == 1
        if virtual { print("Remarque : Mac virtuel, énergie non testée et couleurs comparées plus largement") }
        func calc(_ s: String, _ r: String?) { same(Calc.answer(s)?.text.replacingOccurrences(of: "\u{202f}", with: " "), r, s) }

        calc("2+3*4", "14"); calc("12*3,5", "42"); calc("(1+2)^3", "27"); calc("5 kWh en MJ", "18 MJ"); calc("100 °C en °F", "212 °F"); calc("sqrt(16)", "4")
        calc("2(3+4)", "14"); calc("20%*50", "10"); calc("1/0", nil); calc("log10(1000)", "3"); calc("cos(0)+0", "1"); calc("exp(0)", "1")
        calc("safari", nil); calc("5 g", nil); calc("g", nil); calc("h", nil); calc("e", nil); calc("notes", nil); calc("R*300", "2 494,338785")
        calc("5*g", "49,03325"); calc("hbar/h*2*pi", "1"); calc("Na*kB/R", "1"); calc("mu0*eps0*c^2", Calc.answer("mu0*eps0*c^2")?.text)
        same(abs((Double(Calc.answer("mu0*eps0*c^2")!.copy.replacingOccurrences(of: ",", with: ".")) ?? 0) - 1) < 1e-8, true, "mu0·eps0·c² = 1")
        Calc.last = 21; calc("ans*2", "42"); calc("rep+1", "22")

        same(Currency.code("€"), "EUR", "€"); same(Currency.code("usd"), "USD", "usd"); same(Currency.code("abc"), nil, "abc")
        same(Countdown.parse("12 min pâtes")?.label, "pâtes", "nom du minuteur"); same(Countdown.parse("12 min pâtes")?.minutes, 12, "durée")
        same(Countdown.parse("minuteur 5")?.minutes, 5, "minuteur 5"); same(Countdown.parse("1h30 révisions")?.minutes, 90, "1h30")
        same(Countdown.parse("90 min en h") == nil, true, "conversion, pas minuteur"); same(Countdown.parse("minecraft") == nil, true, "minecraft"); same(Countdown.format(3725), "1:02:05", "format")

        // Export puis import, dans un domaine à part : les vrais réglages ne sont pas touchés.
        let dom = "bulle.essai.export", ud = UserDefaults(suiteName: dom)!
        ud.removePersistentDomain(forName: dom)
        ud.set(64.0, forKey: "iconSize"); ud.set(3, forKey: "relances")
        let file = try? Prefs.pack(ud, dom)
        ud.set(40.0, forKey: "iconSize"); ud.set("Lyon", forKey: "city"); ud.set(9, forKey: "relances")
        if let d = file.flatMap(Prefs.unpack) { Prefs.restore(d, ud, dom) }
        same(ud.double(forKey: "iconSize"), 64, "import : valeur rendue"); same(ud.string(forKey: "city"), nil, "import : ajout effacé")
        same(ud.integer(forKey: "relances"), 9, "import : suivi interne gardé"); same(Prefs.unpack(Data("non".utf8)) == nil, true, "import : fichier étranger refusé")
        ud.removePersistentDomain(forName: dom)

        same(AppMenus.modifiers(0), .command, "menus : ⌘"); same(AppMenus.modifiers(3), [.command, .shift, .option], "menus : ⌥⇧⌘")
        same(AppMenus.modifiers(12), .control, "menus : ⌃ sans ⌘"); same(AppMenus.key(36), "\r", "menus : retour"); same(AppMenus.key(0), nil, "menus : touche à caractère")
        same(AppMenus.variant(1, of: 0), false, "menus : Rétablir visible"); same(AppMenus.variant(2, of: 0), true, "menus : Tout fermer avec ⌥"); same(AppMenus.variant(8, of: 8), false, "menus : sans raccourci")

        // GIF de 4 × 2 : fond rouge, puis un seul pixel bleu repeint, comme les GIF allégés du web.
        let gif = FileManager.default.temporaryDirectory.appending(path: "bulle-essai.gif")
        try? Data(base64Encoded: "R0lGODlhBAACAPEAAP8AAAAA/wD/AAAAACH5BAQAAAAALAAAAAAEAAIAAAIHBEEQBEEQBQAh+QQEGQAAACwDAAAAAQABAAACAkwBADs=")!.write(to: gif)
        let pic = Picture(gif)
        same(pic?.delays, [0.1, 0.25], "gif : durées, 0 devient 0,1 s"); same(pic?.ratio, 2, "gif : proportions"); same(pic?.weight(1000), 64, "gif : poids en mémoire"); same(pic?.fit(1000), 1000, "gif : court, gardé en mémoire")
        func pixel(_ i: CGImage?, _ x: Int) -> [UInt8] {
            var px = [UInt8](repeating: 0, count: 4 * 8)
                guard let i,
                    let c = CGContext(
                        data: &px, width: 4, height: 2, bitsPerComponent: 8, bytesPerRow: 16, space: i.colorSpace ?? CGColorSpace(name: CGColorSpace.sRGB)!,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
                else { return [] }
            c.interpolationQuality = .none
            c.draw(i, in: CGRect(x: 0, y: 0, width: 4, height: 2))
            return Array(px[(x * 4)..<(x * 4 + 3)])
        }
        same(pixel(pic?.frame(1, 4), 3), [0, 0, 255], "gif : pixel repeint"); same(pixel(pic?.frame(1, 4), 0), [255, 0, 0], "gif : le reste de l'image est gardé")
        try? Data("<svg xmlns='http://www.w3.org/2000/svg' width='30' height='10'><rect width='30' height='10' fill='red'/></svg>".utf8).write(to: gif.deletingPathExtension().appendingPathExtension("svg"))
        let svg = Picture(gif.deletingPathExtension().appendingPathExtension("svg"))
        same(svg?.ratio, 3, "svg : proportions"); same(svg?.frame(0, 300)?.width, 300, "svg : dessiné à la taille voulue")
        try? Data("non".utf8).write(to: gif); same(Picture(gif) == nil, true, "fichier qui n'est pas une image")
        for e in ["gif", "svg"] { try? FileManager.default.removeItem(at: gif.deletingPathExtension().appendingPathExtension(e)) }
        var wi = ImageWidget(name: "", file: "", ratio: 2)
        wi.resize(5000, limit: CGSize(width: 1000, height: 300)); same(wi.size, CGSize(width: 600, height: 300), "widget : pas plus grand que l'écran")
        wi.shape = .circle; wi.resize(10, limit: CGSize(width: 1000, height: 300)); same(wi.size, CGSize(width: 48, height: 48), "widget : taille minimale")

        let t = Countdown.shared
        Countdown.silent = true
        t.start(minutes: 0.03, label: "Court"); t.start(minutes: 5, label: "Long")
        RunLoop.main.run(until: Date().addingTimeInterval(1)); same(t.items.count, 2, "deux minuteurs en cours"); same(t.finished, nil, "pas fini trop tôt")
        RunLoop.main.run(until: Date().addingTimeInterval(1.6)); same(t.finished, "Court", "fin annoncée"); same(t.items.map(\.label), ["Long"], "l'autre continue")
        t.cancel(t.items[0].id); same(t.items.isEmpty, true, "annulation")

        func at(_ day: Int, _ h: Int, _ m: Int = 0) -> Date { Calendar.current.date(from: DateComponents(year: 2026, month: 9, day: day, hour: h, minute: m))! }      // le 7 est un lundi
        var r = ProfileRule()
        same(r.matches(at(7, 10), ssid: "x"), false, "règle vide"); r.hours = true; r.from = 480; r.to = 1080
        same(r.matches(at(7, 8), ssid: nil), true, "8 h"); same(r.matches(at(7, 18), ssid: nil), false, "18 h"); same(r.matches(at(6, 10), ssid: nil), false, "dimanche")
        r.from = 1320; r.to = 360; same(r.matches(at(7, 23), ssid: nil), true, "nuit"); same(r.matches(at(7, 12), ssid: nil), false, "midi, plage de nuit")
        r.ssid = "Fac"; same(r.matches(at(7, 23), ssid: "Maison"), false, "autre Wi-Fi"); same(r.matches(at(7, 23), ssid: "Fac"), true, "bon Wi-Fi")

        // Un profil de la version 2 (sans groupes ni règle) doit se relire.
        let old = Data(#"[{"id":"4B1F0B0E-0F0B-4D55-9F54-0E7C5C1A2B3C","name":"Perso","apps":["/a.app"],"folders":["/d"]}]"#.utf8)
        same((try? JSONDecoder().decode([Profile].self, from: old))?.first?.folders, ["/d"], "profil v2")

        let h = DockHover(); h.length = 1715; h.status = 200; h.mouse = 300; h.amp = 1
        for n in [3, 12, 30] {
            let middle: [CGFloat] = (0..<n).map { (i: Int) -> CGFloat in i % 5 == 4 ? 0.3 : 1 }
            let one: [CGFloat] = [1], units: [CGFloat] = one + middle + one, l = DockLayout(units: units, hover: h)
            same(l.length <= h.length, true, "largeur avec \(n) apps"); same(l.index(at: l.middle(2)), 2, "case sous le curseur"); same(l.index(at: 0), nil, "bord")
            for x in stride(from: DockLayout.padH, to: l.baseLength - l.status - DockLayout.padH, by: 7) {
                h.mouse = x
                let m = DockLayout(units: units, hover: h), i = m.index(at: x)!
                let left = m.offset + (m.baseLength - m.length) / 2 + m.center(i) - m.width(i) / 2
                if x < left - 0.01 || x > left + m.width(i) + 0.01 { same(x, left, "icône \(i) sous le curseur (\(n) apps)") }
            }
            h.mouse = 300
        }
        same(Shortcut(key: 49, mods: Shortcut.carbon([.control, .option])).label, "⌃⌥Espace", "raccourci")
        for l in ["V", "N", "T", "M", "H", "D", "P", "C", "U", "I", "J", "K", "W"] { same(Shortcut(key: Shortcut.key(l), mods: 0).label, l, "touche \(l)") }
        let all = Action.allCases.map(\.shortcut).filter { $0.key >= 0 }
        same(all.enumerated().contains { i, s in all.dropFirst(i + 1).contains(s) }, false, "raccourcis en double")

        // Sciences : chaque règle donne sa valeur, vérifiée à la main.
            func sci(_ q: String, _ has: String) {
                let r = Science.answers(q).map { ($0.name + " | " + $0.detail).replacingOccurrences(of: "\u{202f}", with: " ").replacingOccurrences(of: "\u{a0}", with: " ") }.joined(
                    separator: " || ")
                total += 1; if !r.contains(has) { failed += 1; print("ÉCHEC science « \(q) » : « \(r.prefix(220)) » ne contient pas « \(has) »") }
            }
        sci("20 % de 350", "70"); sci("80 + 25 %", "100"); sci("100 HT", "120,00 € TTC"); sci("stats 2 4 4 4 5 5 7 9", "5")
        sci("230 V × 16 A en kW", "3,68"); sci("masse molaire H2O", "18,01"); sci("carnot 300 600", "34,358"); sci("0xFF", "255")
        sci("x^2 = 9", "3"); sci("x + y = 5 ; x - y = 1", "3")
        same(When.day("12 mai 2027").map { Calendar.current.dateComponents([.year, .month, .day], from: $0) }, DateComponents(year: 2027, month: 5, day: 12), "date en français")
        same(When.holidays(2026).contains { $0.month == 7 && $0.day == 14 }, true, "14 juillet férié")
        same(When.workdays(at(7, 0), at(13, 0)), 5, "jours ouvrés d'une semaine, bornes comprises")

        // Widgets : aimants, horaires, formes, anciens fichiers.
        let near = Widgets.snap(CGRect(x: 104, y: 300, width: 50, height: 50), to: [CGRect(x: 100, y: 0, width: 80, height: 80)], grid: 0)
        same(near.origin, CGPoint(x: 100, y: 300), "guide : bord gauche aligné"); same(near.x, 100, "guide affiché"); same(near.y, nil, "pas de guide sans voisin")
        same(Widgets.snap(CGRect(x: 23, y: 38, width: 10, height: 10), to: [], grid: 20).origin, CGPoint(x: 20, y: 40), "grille")
        var tw = ImageWidget(name: "a", file: "", ratio: 1); tw.from = 22; tw.to = 6
        same(tw.active(at(7, 23), profile: ""), true, "visible à 23 h"); same(tw.active(at(7, 12), profile: ""), false, "caché à midi")
        tw.from = 0; tw.to = 0; tw.profile = "x"; same(tw.active(at(7, 12), profile: "y"), false, "autre profil")
        tw.width = 100; tw.angle = 90; same(tw.margin, 0, "rotation d'un carré à 90°"); tw.angle = 45; same(tw.margin, 21, "rotation à 45°")
            let past = Loose.list(
                Data(
                    #"[{"id":"4B1F0C62-6A1B-4C0E-9C1B-0C7B3E0B5A11","name":"chat","file":"c.gif","ratio":2,"x":5,"y":6,"width":200,"shape":0,"radius":18,"opacity":1,"rim":false,"front":true,"locked":false,"paused":false}]"#
                        .utf8), like: Widgets.blank)
        same(past.count, 1, "widget 3.2 relu"); same(past.first?.front, true, "réglage gardé"); same(past.first?.speed, 1, "nouveau réglage à sa valeur d'origine")
            for sh in ImageWidget.Shape.allCases {
                let b = sh.path(CGRect(x: 0, y: 0, width: 100, height: 100), 10).boundingBoxOfPath
                same(b.minX >= -1 && b.maxX <= 101 && b.minY >= -1 && b.maxY <= 101 && b.width > 60, true, "forme \(sh.name) dans son cadre")
            }
        same(Set(Tile.all.map(\.id)).count, Tile.all.count, "tuiles sans doublon")

        // Soleil à Paris le 21 juin 2026 : lever vers 5 h 47, coucher vers 21 h 58 (heure d'été).
        if let sun = Sky.sun(48.8566, 2.3522, Calendar.current.date(from: DateComponents(year: 2026, month: 6, day: 21, hour: 12))!) {
            var pc = Calendar(identifier: .gregorian); pc.timeZone = TimeZone(identifier: "Europe/Paris")!
            let a = pc.dateComponents([.hour, .minute], from: sun.rise), b = pc.dateComponents([.hour, .minute], from: sun.set)
            same(abs(a.hour! * 60 + a.minute! - 347) <= 3, true, "lever à Paris : \(a)"); same(abs(b.hour! * 60 + b.minute! - 1318) <= 3, true, "coucher à Paris : \(b)")
        } else { same(false, true, "soleil à Paris") }

            var card = Card(front: "q", back: "r"); card.grade(true, at(7, 9)); same(card.step, 1, "fiche : 1 jour"); card.grade(true, at(8, 9)); same(card.step, 3, "fiche : 3 jours")
            card.grade(true); same(card.step > 7, true, "fiche : espacée"); card.grade(false); same(card.step, 0, "fiche ratée")
        same(Cards.parse("a ; b\n# note\nseul\nc\td", deck: "x").map(\.back), ["b", "d"], "import de fiches")
        same(Deed.describe("https://exemple.fr"), "ouvrir https://exemple.fr", "action : site"); same(Deed.known("n'importe quoi zzz"), false, "action inconnue"); same(Deed.known("Réglages de Bulle"), true, "action : commande")
        same(MacPanes.find("son")?.id, "com.apple.Sound-Settings.extension", "réglage de macOS")
        let ids = Opts.groups.flatMap(\.list).map(\.id); same(Set(ids).count, ids.count, "réglages sans doublon")

        // Dock, fichiers, étagère
        same(DockSort.sorted(["c", "a", "sep:1", "z", "b"]) { $0 < $1 }, ["a", "c", "sep:1", "b", "z"], "tri entre séparateurs")
        same(DockDeed.parts(DockDeed.token("Météo", "https://a.fr/?x=1|2", "globe"))?.action, "https://a.fr/?x=1|2", "élément du dock relu"); same(DockDeed.parts("group:x") == nil, true, "jeton d'un autre genre")
            same(FileOps.series(["a.jpg", "b.png"], "TP #"), ["TP 1.jpg", "TP 2.png"], "renommer en série"); same(FileOps.series(["a.jpg"], "x"), ["x 1.jpg"], "numéro ajouté")
            same(FileOps.series(["a.txt"], "* v2"), ["a v2.txt"], "ancien nom gardé")
        same(FileOps.series((0..<12).map { "\($0).x" }, "#").first, "01.x", "numéros à deux chiffres")
        let td = FileManager.default.temporaryDirectory.appending(path: "bulle-tests-" + UUID().uuidString); try? FileManager.default.createDirectory(at: td.appending(path: "vers"), withIntermediateDirectories: true)
        for (n, c) in [("a.txt", "même"), ("b.txt", "même"), ("c.txt", "autr"), ("vers/a.txt", "déjà là")] { try? Data(c.utf8).write(to: td.appending(path: n)) }
        same(FileOps.duplicates(in: td).map { $0.map(\.lastPathComponent) }, [["a.txt", "b.txt"]], "doublons par contenu, pas par taille")
        same(FileOps.move([td.appending(path: "a.txt")], to: td.appending(path: "vers")).map(\.lastPathComponent), ["a 2.txt"], "déplacer sans écraser")
        same(try? String(contentsOf: td.appending(path: "vers/a.txt"), encoding: .utf8), "déjà là", "fichier présent intact")
        same(FileOps.rename(td.appending(path: "b.txt"), "c.txt") == nil, true, "renommer sans écraser"); same(FileOps.rename(td.appending(path: "b.txt"), "../b.txt") == nil, true, "nom avec / refusé")
        same(FileOps.move([td.appending(path: "vers")], to: td.appending(path: "vers")).count, 0, "dossier dans lui-même refusé")
        try? FileManager.default.removeItem(at: td)
        let sk = Shake(); var felt = false; for (i, x) in [0, 40, 0, 40, 0, 40].enumerated() { felt = sk.feel(CGPoint(x: x, y: 0), Date(timeIntervalSince1970: Double(i) * 0.1)) }; same(felt, true, "secousse")
        sk.reset(); felt = false; for i in 0..<8 { felt = sk.feel(CGPoint(x: i * 40, y: 0), Date(timeIntervalSince1970: Double(i) * 0.1)) }; same(felt, false, "glisser droit")
        same(SmartFolder.parts("smart:PDF|a == 'b|c'")?.query, "a == 'b|c'", "dossier intelligent")
        same(Set(StatusPieces.order).count, StatusPieces.standard.count, "éléments près de l'heure")

        // Placement, sélecteur, menus
        let area = CGRect(x: 0, y: 0, width: 1000, height: 800)
        same(Zones.mosaic(1, area).count, 1, "mosaïque : 1"); same(Zones.mosaic(5, area).count, 5, "mosaïque : 5"); same(Zones.cascade(3, area).count, 3, "cascade")
        same(Zones.size("1280x720"), CGSize(width: 1280, height: 720), "taille lue"); same(Zones.size("grand") == nil, true, "taille refusée"); same(Zones.atEdge(CGPoint(x: 500, y: 400), area) == nil, true, "milieu : pas de zone")
        same(Placer.moved(CGRect(x: 0, y: 0, width: 500, height: 800), from: area, to: CGRect(x: 1000, y: 0, width: 2000, height: 1600)).minX, 1000, "changer d'écran")
        same(Keystroke.parse("⇧⌘S")?.key, Shortcut.key("S"), "raccourci écrit"); same(Keystroke.parse("⌘zz") == nil, true, "raccourci refusé")
        same(Tabs.parse("1\t2\tTitre\thttps://a.fr\nabc").map(\.title), ["Titre"], "onglets lus")
        same(ButtonSets.parse("bold Gras touche:⌘G | plus Nouvel_onglet touche:⌘T").map(\.name), ["Gras", "Nouvel onglet"], "boutons d'app"); same(MenuTree.signs(3), "⌥⇧⌘", "signes de raccourci")

        // Recherche
        func d(_ a: String, _ b: String) -> Int { Match.distance(Array(a), Array(b), max: 2) }
        same([d("chat", "chat"), d("chat", "chta"), d("chat", "chats"), d("chat", "poisson")], [0, 1, 1, 3], "distance entre mots")
        same(Match.initials("Visual Studio Code"), "vsc", "initiales"); same(Match.initials("GarageBand"), "gb", "initiales collées")
            same(
                [
                    Match.rank("saf", "safari", "Safari", typos: true), Match.rank("vsc", "visual studio code", "Visual Studio Code", typos: true),
                    Match.rank("safrai", "safari", "Safari", typos: true), Match.rank("safrai", "safari", "Safari", typos: false)
                ], [0, 1, 3, nil], "classement des apps")
        same(FileFilter.query("a\"b c", [.pdf], content: false), "kMDItemFSName == \"*ab*\"cd && kMDItemFSName == \"*c*\"cd && kMDItemContentTypeTree == 'com.adobe.pdf'", "requête sans guillemet")
        same(FileFilter.excluded("/a/node/b", ["node"]), true, "dossier ignoré"); same(FileFilter.excluded("/a/nodes/b", ["node"]), false, "dossier voisin gardé")
            same(Colors.find("rgb(255, 0, 0)").map { Opts.hex($0.rgb) }, "FF0000", "couleur rgb"); same(Colors.find("rgb(300,0,0)") == nil, true, "couleur impossible")
            same(Emoji.matching("chat").isEmpty, false, "émojis en français"); same(Symbols.matching("omega").isEmpty, false, "caractères")
        func verb(_ v: String, _ t: Int) -> String { Verbs.table(v)?.tenses[t].1.joined(separator: " ") ?? "rien" }
            same(verb("manger", 0), "mange manges mange mangeons mangez mangent", "manger"); same(verb("manger", 1), "mangeais mangeais mangeait mangions mangiez mangeaient", "manger, imparfait")
            same(verb("commencer", 0), "commence commences commence commençons commencez commencent", "commencer")
            same(verb("appeler", 2), "appellerai appelleras appellera appellerons appellerez appelleront", "appeler, futur")
            same(verb("céder", 2), "céderai céderas cédera céderons céderez céderont", "céder, futur"); same(verb("acheter", 0), "achète achètes achète achetons achetez achètent", "acheter")
            same(verb("finir", 4), "finisse finisses finisse finissions finissiez finissent", "finir, subjonctif")
            same(verb("prendre", 4), "prenne prennes prenne prenions preniez prennent", "prendre, subjonctif")
            same(verb("venir", 5), "suis venu es venu est venu sommes venus êtes venus sont venus", "venir, passé composé")
            same(verb("prédire", 0), "prédis prédis prédit prédisons prédisez prédisent", "prédire"); same(verb("envoyer", 2), "enverrai enverras enverra enverrons enverrez enverront", "envoyer")
            same(Verbs.table("table") == nil, true, "pas un verbe")
        same(NSSpellChecker.shared.checkSpelling(of: "mangeeez", startingAt: 0, language: "fr", wrap: false, inSpellDocumentWithTag: 0, wordCount: nil).length > 0, true, "correcteur français actif")
            for v in [
                "aller", "faire", "voir", "pouvoir", "devoir", "savoir", "vouloir", "connaître", "naître", "écrire", "lire", "boire", "croire", "vivre", "suivre", "courir", "ouvrir", "offrir",
                "partir", "dormir", "conduire", "peindre", "craindre", "joindre", "attendre", "répondre", "perdre", "résoudre", "vaincre", "conclure", "rire", "plaire", "recevoir", "tenir", "mettre",
                "battre", "rompre", "placer", "nager", "jeter", "lever", "espérer", "employer", "essuyer", "choisir", "étudier", "mesurer", "mourir", "valoir", "cueillir", "construire", "traduire",
                "apparaître", "prévoir"
            ] {
                for (n, l) in Verbs.table(v)?.tenses.dropLast() ?? [] {
                    for f in l where NSSpellChecker.shared.checkSpelling(of: f, startingAt: 0, language: "fr", wrap: false, inSpellDocumentWithTag: 0, wordCount: nil).length > 0 {
                        same("\(v) \(n) : \(f)", "", "orthographe")
                    }
                }
        }

        // Calculs
            same(Latex.of("3*x^2/(1+x)"), "\\frac{3 \\times x^{2}}{1 + x}", "LaTeX : fraction"); same(Latex.of("sqrt(a+b)"), "\\sqrt{a + b}", "LaTeX : racine")
            same(Latex.of("1,5E3"), "1{,}5 \\times 10^{3}", "LaTeX : puissance de dix"); same(Latex.of("3*(") == nil, true, "LaTeX refusé")
            same(MathML.of("\\frac{a}{b}").contains("<mfrac><mrow><mi>a</mi></mrow><mrow><mi>b</mi></mrow></mfrac>"), true, "formule dessinée")
            same(MathML.of("x^").hasSuffix("</math>"), true, "formule incomplète"); same(MathML.of("a<b").contains("&lt;"), true, "signe protégé")
        same(Plot.parse("tracer sin(x) de 0 à 10")?.2, 10, "courbe"); same(Plot.points({ $0 * $0 }, -1, 1, 100).count, 101, "points"); same(Set(Plot.points({ 1 / $0 }, -1, 1, 101).map(\.run)).count > 1, true, "asymptote coupée")
        same(Solar.parse("solaire 3 kWc à Marseille")?.0, 3, "solaire"); same(Solar.parse("solaire 3 kWc à Marseille")?.1, "Marseille", "solaire : ville")

        // Presse-papiers
            same(
                [
                    ClipKind.of("https://a.fr/x"), ClipKind.of("#FF8800"), ClipKind.of("a\tb\nc\td"), ClipKind.of("\\frac{1}{2}"), ClipKind.of("Bonjour à tous"),
                    ClipKind.of("def f(x):\n    return x\n")
                ], [.link, .color, .table, .latex, .text, .code], "genre d'une copie")
        same(TextTools.csv([["a", "b;c"], ["1", "2\"3"]]), "a;\"b;c\"\n1;\"2\"\"3\"", "CSV"); same(TextTools.unwrap("Une phrase cou-\npée en deux\nlignes.\n\nAutre"), "Une phrase coupée en deux lignes.\n\nAutre", "texte de PDF")
            same(TextTools.untrack("https://a.fr/p?id=3&utm_source=x&fbclid=1"), "https://a.fr/p?id=3", "suivi retiré");
            same(TextTools.untrack("https://a.fr/p?si=3"), "https://a.fr/p?si=3", "paramètre utile gardé"); same(TextTools.title("le chat de la voisine"), "Le Chat de la Voisine", "casse de titre")
            same(TextTools.diff("a\nb\nc", "a\nx\nc").map { String($0.0) + $0.1 }, [" a", "-b", "+x", " c"], "comparer")
            same(Snippets.filled("Bonjour {nom}, {nom}", ask: { _ in "Léa" }), "Bonjour Léa, Léa", "modèle rempli"); same(Snippets.filled("{x}", ask: { _ in nil }) == nil, true, "modèle annulé")
            let vk = SymmetricKey(size: .bits256), sealed = ClipVault.seal(Data("secret".utf8), vk)!; same(ClipVault.open(sealed, vk), Data("secret".utf8), "coffre relu")
            same(ClipVault.open(sealed, SymmetricKey(size: .bits256)) == nil, true, "mauvaise clé"); same(sealed.range(of: Data("secret".utf8)) == nil, true, "coffre illisible")
        same(QR.image("https://a.fr").flatMap { $0.cgImage(forProposedRect: nil, context: nil, hints: nil) }.map(QR.read), ["https://a.fr"], "code QR écrit puis lu")

        // Centre de contrôle, batterie, réseau, accessoires, son
        same(TileFlow.rows([2, 2, 1, 1, 1, 1, 4, 1, 2, 2]), [[0, 1], [2, 3, 4, 5], [6], [7, 8], [9]], "tuiles rangées"); same(CtlDef.order.allSatisfy { CtlDef.of($0) != nil }, true, "tuiles connues")
        same(CtlTiles.standard.allSatisfy { CtlDef.blocks[$0.kind] != nil || CtlDef.of($0.kind) != nil }, true, "tuiles d'origine")
        same(Machine.parse("  123  12,5  2048 Google Chrome\n 1 0.0 100 launchd\n").map { "\($0.id) \($0.cpu) \(Int($0.memory)) \($0.name)" }, ["123 12.5 2097152 Google Chrome", "1 0.0 102400 launchd"], "programmes")
        same(Machine.memory().used > 1e8 && Machine.memory().used < Machine.memory().total, true, "mémoire plausible")
        let r5 = (0..<13).map { Energy.Rec(t: Double($0) * 300, p: 100 - $0, w: -10) }
        same(Energy.drain(r5, from: 0).map { Int($0.rounded()) }, 12, "baisse par heure"); same(Energy.thin(r5, now: 3 * 86400).count, 2, "historique allégé"); same(Energy.thin(r5, now: 40 * 86400).count, 0, "historique d'un mois")
        same(Energy.forecast((0..<100).map { Energy.Day(day: "\($0)", health: 100 - $0 / 20) }).map { $0 < 85 && $0 > 70 }, true, "prévision d'usure"); same(Energy.forecast([]), nil, "pas de prévision sans mesures")
        let at = { (h: Int, m: Int) in Calendar.current.date(from: DateComponents(year: 2026, month: 5, day: 4, hour: h, minute: m))! }
            same(
                [
                    Hours.now(["22:00-07:00"], at(23, 0)), Hours.now(["22:00-07:00"], at(6, 59)), Hours.now(["22:00-07:00"], at(7, 0)), Hours.now(["12h30-14h"], at(13, 0)),
                    Hours.now(["n'importe"], at(1, 0))
                ], [true, true, false, true, false], "plages horaires")
            same(NetTools.qr("Chez \"moi\";", "a:b\\c"), "WIFI:T:WPA;S:Chez \\\"moi\\\"\\;;P:a\\:b\\\\c;;", "code QR Wi-Fi"); same(NetTools.magic("AA:bb:0c:1:2:3")?.count, 102, "réveil à distance")
            same(NetTools.magic("AA:bb") == nil, true, "adresse MAC fausse")
            let pg = NetTools.parsePing("4 packets transmitted, 4 packets received, 0.0% packet loss\nround-trip min/avg/max/stddev = 1.1/2.5/4.0/0.3 ms")
            same([pg.ms ?? -1, pg.loss], [2.5, 0], "latence"); same(NetTools.parsePing("").loss, 100, "latence sans réponse")
        same([NetTools.valid("www.a.fr"), NetTools.valid("1.1.1.1; rm x"), NetTools.valid("-x"), NetTools.valid("$(id)")], [true, false, false, false], "adresse sans piège")
        same(NetTools.service("An asterisk\n(1) USB LAN\n(Hardware Port: USB, Device: en5)\n\n(2) Wi-Fi\n(Hardware Port: Wi-Fi, Device: en0)\n", "en0"), "Wi-Fi", "service réseau")
            same(
                NetTools.parseArp("? (192.168.1.1) at a:b:c:1:2:3 on en0 ifscope [ethernet]\nbox.local (192.168.1.9) at (incomplete) on en0\nmac (192.168.1.255) at ff:ff:ff:ff:ff:ff on en0").map(
                    \.mac), ["0a:0b:0c:01:02:03"], "appareils voisins")
            same(NetWatch.parse(",bytes_in,bytes_out,\nchrome.12,10,20,\nchrome.13,5,5,\nvide.1,0,0,\n").map { "\($0.name) \(Int($0.down)) \(Int($0.up))" }, ["chrome 15 25"], "données par app")
            same(WifiDetail.best([(1, -40), (6, -80), (3, -50)]), 11, "canal conseillé")
            same(AirPanel.parts("G 80 % · D 75 % · boîtier 40 %").map { $0.0 + "\($0.1)" }, ["Gauche80", "Droite75", "Boîtier40"], "niveaux AirPods")
            same(
                Keyboards.mapping([("Verr. maj", "Échap"), ("F13", "inconnu")]), "{\"UserKeyMapping\":[{\"HIDKeyboardModifierMappingSrc\":30064771129,\"HIDKeyboardModifierMappingDst\":30064771113}]}",
                "touches remplacées")
            same([Keyboards.code("F1"), Keyboards.code("F12"), Keyboards.code("F13")], [0x3A, 0x45, 0x68], "touches F")
            same(Printers.parseInk("        marker-names (1setOf nameWithoutLanguage) = Noir,Cyan\n        marker-levels (1setOf integer) = 60,-1\n").map { "\($0.0)\($0.1)" }, ["Noir60"], "encre")
        let wheel = CGEvent(scrollWheelEvent2Source: nil, units: .line, wheelCount: 1, wheel1: 3, wheel2: 0, wheel3: 0)!; Pointer.invert(wheel); same(wheel.getIntegerValueField(.scrollWheelEventDeltaAxis1), -3, "molette inversée")
        // Un filtre à +12 dB doit quadrupler son centre et laisser le reste tranquille.
        func level(_ m: Mix, _ f: Double) -> Double { var top = 0.0; for i in 0..<48000 { let y = Double(m.run(Float(0.05 * sin(2 * .pi * f * Double(i) / 48000)), 0)); if i > 24000 { top = max(top, abs(y)) } }; return top / 0.05 }
        let mx = Mix(1); mx.set([0, 0, 0, 0, 0, 12, 0, 0, 0, 0], rate: 48000)
            same(abs(level(mx, 1000) - 3.98) < 0.05, true, "égaliseur : +12 dB à 1 kHz"); same(abs(level(mx, 60) - 1) < 0.05, true, "égaliseur : 60 Hz intact")
            same(abs(level(Mix(0.5), 440) - 0.5) < 0.01, true, "volume d'une app"); same(level(Mix(100), 440) * 0.05 <= 1, true, "renfort sans saturation")
        let tone = Visual.levels((0..<1024).map { 0.5 * sinf(2 * .pi * 880 * Float($0) / 48000) }); same(tone.firstIndex(of: tone.max()!), 2, "visualiseur : bande du la 880")
        var nz = (0..<5).map { Ambience.Noise(kind: $0) }; same(nz.indices.allSatisfy { i in (0..<20000).allSatisfy { _ in abs(nz[i].next(1 / 44100)) < 1.5 } }, true, "ambiances sans saturation")

        // Écrans, études, agenda
            same(DDC.packet(0x10, 50), [0x84, 0x03, 0x10, 0, 50, 0x6E ^ 0x51 ^ 0x84 ^ 0x03 ^ 0x10 ^ 50], "trame vers un écran externe")
            same(Pipette.contrast(RGB(r: 0, g: 0, b: 0), RGB(r: 1, g: 1, b: 1)).rounded(), 21, "contraste noir et blanc")
        same([Corners.index("Haut gauche"), Corners.index("bas droite"), Corners.index("milieu")], [0, 3, nil], "coins"); same(Warm.factors(0).b, 1, "écran sans teinte"); same(Walls.daily([], Date()), nil, "aucun fond")
        same(Course.mean([(10, 1), (16, 2)]), 14, "moyenne pondérée"); same(Course.mean([]), nil, "moyenne sans note"); same(Course.needed([(8, 1)], next: 1, goal: 12), 16, "note à obtenir")
        let d0 = at(9, 0), plan = Studies.plan(["A", "B", "C", "D"], from: d0, to: d0.addingTimeInterval(6 * 86400))
            same(plan.flatMap(\.1).filter { !$0.hasPrefix("Relire") }, ["A", "B", "C", "D"], "plan : chaque chapitre une fois")
            same(plan.flatMap(\.1).filter { $0.hasPrefix("Relire") }.count, 4, "plan : relecture"); same(plan.allSatisfy { $0.0 < d0.addingTimeInterval(6 * 86400) }, true, "plan avant l'examen")
            same(Studies.plan(["A"], from: d0, to: d0).count, 0, "plan sans jour")
            same(CourseFiles.name("TD3_corrigé (1).pdf", course: "Thermique", d0), "2026-05-04 Thermique - TD3 corrigé.pdf", "nom de fichier de cours")
            same(CourseFiles.name("2026-05-04 Thermique - a.pdf", course: "Thermique", d0), "2026-05-04 Thermique - a.pdf", "nom déjà bon")
        same(Papers.find("voir https://doi.org/10.1016/j.solener.2020.01.001."), "10.1016/j.solener.2020.01.001", "DOI")
            same(Tables.elements.count, 118, "118 éléments"); same([Tables.elements[25].symbol, Tables.elements[78].symbol, Tables.elements[91].symbol], ["Fe", "Au", "U"], "ordre des éléments")
            same(Set(Tables.elements.map { "\($0.place.col) \($0.place.row)" }).count, 118, "une case par élément")
        same([Tables.elements[25], Tables.elements[78], Tables.elements[71], Tables.elements[117], Tables.elements[4]].map { "\($0.place.col),\($0.place.row)" }, ["8,4", "11,6", "4,6", "18,7", "13,2"], "place des éléments")
            let bo = Bode.points([1], [1, 1], from: 0.001, to: 1000, 601), mid = bo[300]; same(abs(mid.db + 3.0103) < 0.001 && abs(mid.phase + 45) < 0.001, true, "Bode : −3 dB et −45° à la coupure")
            same(Bode.points([1], [1, 3, 3, 1], from: 0.001, to: 10000).last!.phase < -260, true, "Bode : phase sans saut"); same(Bode.parse("10 / 1 0,5 1")?.den, [1, 0.5, 1], "fonction de transfert")
            same(Thermal.room(surface: 20, height: 2.5, wall: 25, uWall: 0.36, window: 4, uWindow: 1.4, uRoof: 0.2, air: 0.5, dt: 20).map(\.1).reduce(0, +).rounded(), 542, "bilan thermique")
            same(MeasureTable.stats([2, 4, 4, 4, 5, 5, 7, 9]).map { ($0.sd * 1000).rounded() }, 2138, "écart type")
            func ph(_ s: String) -> String {
                Phrase.parse(s, now: at(10, 0)).map {
                    "\($0.title)|\(Energy.stamp.string(from: $0.start)) \(String(format: "%02d:%02d", Calendar.current.component(.hour, from: $0.start), Calendar.current.component(.minute, from: $0.start)))|\($0.minutes)|\($0.allDay)"
                } ?? "rien"
            }
            same(ph("TD thermique jeudi 14h-16h"), "TD thermique|2026-05-07 14:00|120|false", "phrase : jeudi")
            same(ph("dentiste demain à 9h30"), "dentiste|2026-05-05 09:30|60|false", "phrase : demain")
            same(ph("rendu rapport le 12 mars"), "rendu rapport|2027-03-12 00:00|1440|true", "phrase : date passée, année suivante")
            same(ph("appel 9h"), "appel|2026-05-05 09:00|60|false", "phrase : heure passée"); same([ph("rien de spécial"), ph("demain")], ["rien", "rien"], "phrase sans date ou sans titre")
            same(ph("cours lundi de 8h à 10h"), "cours|2026-05-11 08:00|120|false", "phrase : de… à…")
        same(Phrase.free([(at(9, 0), at(10, 0)), (at(9, 30), at(11, 0)), (at(14, 0), at(15, 0))], from: at(8, 0), to: at(16, 0), minutes: 60).map { Int($0.1.timeIntervalSince($0.0) / 60) }, [60, 180, 60], "créneaux libres")
            same(TimerMore.chain("Montage 20 ; Mesures 60 ; x").map { "\($0.0)\(Int($0.1))" }, ["Montage20", "Mesures60"], "minuteurs enchaînés")
            same([Alarm.minutes("07:30"), Alarm.minutes("7h05"), Alarm.minutes("midi")], [450, 425, nil], "réveil")
        same([TimerMore.blocked("https://www.youtube.com/watch", ["youtube.com"]), TimerMore.blocked("https://notyoutube.com", ["youtube.com"])], [true, false], "sites bloqués"); same(Stopwatch.text(75.25), "01:15,25", "chronomètre")
            same(Notebook.compute("prix 12*3 =\nTotal : 2+2 =\nrien"), "prix 12*3 =\nTotal : 2+2 = 4\nrien", "calcul dans une note")
            same(Notebook.toggle("a\n- [ ] b", line: 1), "a\n- [x] b", "case cochée"); same(Notebook.clean("a/b: c?"), "a-b- c-", "nom de note")

        // Fiabilité
        same(Versions.newer("v4.10", than: "4.9"), true, "version plus récente"); same(Versions.newer("4.0", than: "4.0"), false, "même version")
            func release(_ tag: String, _ file: String, _ at: String = "https://github.com/a/b/") -> Upgrade.Release? {
                Upgrade.parse(
                    Data(
                        "{\"tag_name\":\"\(tag)\",\"body\":\"- a\\r\\n- b\",\"assets\":[{\"name\":\"Bulle-4.1.dmg\",\"size\":1},{\"name\":\"\(file)\",\"size\":7,\"browser_download_url\":\"\(at)\(file)\"}]}"
                            .utf8))
            }
        same(release("v4.1", "Bulle-4.1.zip"), Upgrade.Release(version: "4.1", notes: "- a\n- b", url: URL(string: "https://github.com/a/b/Bulle-4.1.zip")!, size: 7), "version publiée")
            same(
                [
                    release("v4.1", "Bulle-4.0.zip"), release("truc", "Bulle-truc.zip"), release("v4.1-beta", "Bulle-4.1.zip"), release("v4.1", "Bulle-4.1.zip", "https://github.com.exemple.fr/"),
                    release("v4.1", "Bulle-4.1.zip", "http://github.com/")
                ].map { $0 == nil }, [true, true, true, true, true], "version publiée refusée")
        same(Versions.refusal(URL(fileURLWithPath: "/System/Applications/Calculator.app"))?.hasPrefix("Refusé"), true, "app d'une autre signature refusée")

        same(SelfCheck.run().filter { !$0.1 }.map(\.0), [], "tout ce dont Bulle dépend existe")
        same(["bulle.1", "CADefaultDeviceAggregate-46939-0", "BuiltInSpeakerDevice"].map(Sound.hidden), [true, true, false], "les sorties internes sont cachées")
            let bt = Bluetooth.report([
                "SPBluetoothDataType": [
                    [
                        "device_connected": [
                            ["Mes écouteurs": ["device_address": "AA:BB:CC:DD:EE:01", "device_batteryLevelLeft": "100\u{a0}%", "device_batteryLevelRight": "9%", "device_batteryLevelCase": "84 %"]]
                        ], "device_not_connected": [["Souris": ["device_address": "aa-bb-cc-dd-ee-02"]]]
                    ]
                ]
            ])
        same(bt.levels, ["AA:BB:CC:DD:EE:01": "G 100 % · D 9 % · boîtier 84 %"], "batteries, avec toutes les espaces"); same(bt.names["AA:BB:CC:DD:EE:02"], "Souris", "nom choisi dans macOS")
        same(BTDevice(id: "", name: "", symbol: "", connected: true, battery: bt.levels.values.first).levels, [100, 9, 84], "niveaux relus")
        // Le certificat de signature ne quitte jamais le Mac de l'utilisateur : GitHub ne l'a pas.
            if ProcessInfo.processInfo.environment["GITHUB_ACTIONS"] == "true" {
                print("Sauté sur GitHub : date du certificat local")
            } else {
                same(Versions.expiry.map { $0 > Date() }, true, "date du certificat local")
                same(Versions.refusal(Bundle.main.bundleURL, wanted: "99.0")?.contains("99.0"), true, "version annoncée différente refusée")
            }
        same(Opts.groups.flatMap(\.list).filter { !$0.accepts($0.standard) }.map(\.id), [], "type des réglages d'origine"); same(tog("x", "x").accepts("oui"), false, "réglage abîmé repéré")
        same(Set(Opts.groups.flatMap(\.list).map(\.id)).count, Opts.groups.flatMap(\.list).count, "aucun réglage en double")
            let lab = FileManager.default.temporaryDirectory.appending(path: "bulle-essai-\(UUID().uuidString)")
            for p in ["Library/Caches/com.essai.app", "Library/Caches/com.essai.autre", "Library/Preferences"] {
                try? FileManager.default.createDirectory(at: lab.appending(path: p), withIntermediateDirectories: true)
            }
            try? Data().write(to: lab.appending(path: "Library/Preferences/com.essai.app.plist"))
            same(Uninstall.related("com.essai.app", "Essai", home: lab.path).map(\.lastPathComponent), ["com.essai.app", "com.essai.app.plist"], "désinstallation : seulement les fichiers de l'app")
            same(Uninstall.related("com", "Essai", home: lab.path).count, 0, "identifiant trop court refusé"); try? FileManager.default.removeItem(at: lab)
            do {
                let d = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString); try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
                for i in 1...4 { try? Data(count: 1000).write(to: d.appending(path: "\(i)")) }
            GifMovie.clean(in: d, 2500); same((try? FileManager.default.contentsOfDirectory(atPath: d.path))?.count, 2, "ménage des animations gardées"); try? FileManager.default.removeItem(at: d) }
        do { Boot.ready(); same(Boot.length > 0 && Boot.length < 600, true, "temps d'ouverture mesuré") }
        same(LauncherModel.fold("Cœur Élancé"), "coeur elance", "œ s'écrit aussi oe"); same(Emoji.matching("coeur").isEmpty, false, "émoji cœur tapé sans œ"); same(Science.answers("section 32 A 25 m 3 %").isEmpty, false, "section de câble")
        same(Manual.parts("<p>intro</p>\n### En images\n![a](b)\n## Sommaire\nx\n## Un\na\n## Deux\nb").map { $0.0 }, ["Présentation", "Un", "Deux"], "chapitres du mode d'emploi"); same(Guardian.boot > 1.6e9, true, "heure de démarrage")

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
        let safe = FileManager.default.temporaryDirectory.appending(path: "bulle-cle-essai"), copy = safe.appending(path: "copie.dmg"), fake = safe.appending(path: "signature")
        try? FileManager.default.removeItem(at: safe); try? FileManager.default.createDirectory(at: fake, withIntermediateDirectories: true)
        try? Data("contenu secret d'essai".utf8).write(to: fake.appending(path: "a")); try? Data([1, 2, 3]).write(to: fake.appending(path: "b"))
        same(KeyBackup.make(fake, to: copy, "motdepasse-essai"), nil, "copie de la clé")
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

                let ping = Quality.parse("8 packets transmitted, 7 packets received, 12.5% packet loss\nround-trip min/avg/max/stddev = 9.1/14.5/30.2/6.25 ms")
                same([ping.ms, ping.jitter, ping.loss], [14.5, 6.25, 12.5], "latence, gigue et pertes")
            same(Quality.parse("ping: cannot resolve").loss, 100, "réseau coupé"); same([Quality.score(LinkPoint(ms: 20)), Quality.score(LinkPoint(ms: 20, loss: 100))], [100, 0], "note de la connexion")
            var utc = Calendar(identifier: .gregorian); utc.timeZone = TimeZone(identifier: "UTC")!
            let links = (0..<24).flatMap { h in (0..<4).map { LinkPoint(t: Double(h * 3600 + $0 * 300), ms: [18, 19, 22].contains(h) ? 260 : 25, box: 4) } }, bad = Quality.hard(links, cal: utc)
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

        // Anki, tâches, règles à blocs, Git et serveurs
        do {
            let fm = FileManager.default, dir = fm.temporaryDirectory.appending(path: "etudes-\(UUID().uuidString)"); try fm.createDirectory(at: dir, withIntermediateDirectories: true); defer { try? fm.removeItem(at: dir) }
                func sh(_ p: String, _ a: [String]) {
                    let x = Process(); x.executableURL = URL(fileURLWithPath: p); x.arguments = a; x.standardOutput = FileHandle.nullDevice; x.standardError = FileHandle.nullDevice; try? x.run()
                    x.waitUntilExit()
                }
                let
                    small = Data(
                        base64Encoded:
                            "KLUv/WTzBmUIAOIPLBmg6//5/9domqZZ8T8wihxbERERaQMd/w0IJwCn2PqbZ2t+/kXX7XRkzFi3tX7zzGbkX9Rt6cierXrr/ubJzcu/qLqZjgyZauv2zfObnX+xdTkd2bJUbZ3fPLGZf7HpfjoyZ6jdmr95brPyL6YupiNw7CgnaRLESaQbjl2iHAtxgnVRzhIwJxnQOc8yOQl1BnMJctRSIY8EXcIcNSWXVNEiUUfCWNclh2NM01JBZxQBeKgRgPKyf2wG0FfGEkgQSBDAMQtwff//3xBMBtUYDiN5gVUFyNX3Am5mTceciXsVC+PYN+Fbwp+YTKCUFQBHOyXgsasn98cI1qrusIC4LKdq2ZJavw9AVgHBEqy1"
                    )!, big = try Zstd.open(small)
            same(big.count, 2035, "Zstandard : taille"); same(String(decoding: big.suffix(27), as: UTF8.self), "Fiche 59 : rendement 13 %. ", "Zstandard : contenu")
            same((0..<small.count).filter { i in var x = small; x[i] ^= 4; return (try? Zstd.open(x.prefix(small.count - i % 5))) == big }.count < small.count, true, "Zstandard : fichiers abîmés sans plantage")

            let f = ["Mot": "l'<b>énergie</b>&nbsp;", "Sens": "", "Trou": "La {{c1::Terre::planète}} tourne autour du {{c2::Soleil}}"]
            same(Anki.plain(Anki.fill("{{#Sens}}non{{/Sens}}{{^Sens}}oui {{/Sens}}{{type:Mot}}", f)), "oui l'énergie", "modèle Anki : champs et conditions")
            same([Anki.fill("{{cloze:Trou}}", f, card: 0), Anki.fill("{{cloze:Trou}}", f, card: 1, back: true)], ["La [planète] tourne autour du Soleil", "La Terre tourne autour du [Soleil]"], "texte à trous Anki")
                same(Anki.plain("<div>un</div><style>x{}</style><div>2 &lt; 3 &amp;lt;<br>[sound:a.mp3]fin&#233;</div>"), "un\n2 < 3 &lt;\nfiné", "texte tiré du HTML")
                same(Anki.picture("<IMG alt='x' src=\"mon%20image.png\">"), "mon image.png" as String?, "image d'une fiche")

            // Écrire un paquet, puis le relire : textes, matières, avance et images.
            let pics = dir.appending(path: "images"), back = dir.appending(path: "relues"); try fm.createDirectory(at: pics, withIntermediateDirectories: true)
                let
                    dot = Shots.draw(8, 8) { g in
                        g.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1)); g.fill(CGRect(x: 0, y: 0, width: 8, height: 8))
                    }!, png = NSBitmapImageRep(cgImage: dot).representation(using: .png, properties: [:])!
                ; try png.write(to: pics.appending(path: "rouge.png"))
            var learnt = Card(deck: "Thermique::Gaz", front: "PV = ?", back: "nRT & 2 < 3\nligne 2", step: 12, ease: 2.35, next: Calendar.current.startOfDay(for: Date()).addingTimeInterval(5 * 86400)); learnt.picBack = "rouge.png"
                let pack = dir.appending(path: "essai.apkg"); try Anki.write([learnt, Card(deck: "Élec", front: "U = ?", back: "R × I")], to: pack, pictures: pics)
                try Anki.write([learnt, Card(deck: "Élec", front: "U = ?", back: "R × I")], to: pack, pictures: pics)
            let read = try Anki.read(pack, pictures: back)
                same(read.map { [$0.deck, $0.front, $0.back] }, [["Thermique::Gaz", "PV = ?", "nRT & 2 < 3\nligne 2"], ["Élec", "U = ?", "R × I"]], "paquet Anki relu")
                same([read[0].step, read[0].ease, read[1].step], [12, 2.35, 0], "avance gardée")
            same(abs(read[0].next.timeIntervalSince(learnt.next)) < 3700, true, "prochaine date gardée"); same(read[0].pic.isEmpty && NSImage(contentsOf: back.appending(path: read[0].picBack)) != nil, true, "image relue")
            var known = Anki.merge([], read).list; known[1].step = 40; var newer = read; newer[1].back = "R·I"; let merged = Anki.merge(known, newer + [Card(front: "neuve", back: "x", origin: "z:0")])
                same([merged.added, merged.changed, merged.list.count, Int(merged.list[1].step)], [1, 1, 3, 40], "paquet repris deux fois : pas de doublon, avance gardée")
                same((try? Anki.read(pics.appending(path: "rouge.png"))) == nil, true, "faux paquet refusé")

            // Le format récent : base et images en Zstandard, réglages en Protocol Buffers.
                func raw(_ d: Data) -> Data {
                    var o = Data([0x28, 0xB5, 0x2F, 0xFD, 0xA0]); withUnsafeBytes(of: UInt32(d.count).littleEndian) { o.append(contentsOf: $0) }
                    let l = stride(from: 0, to: max(d.count, 1), by: 100_000).map { d.dropFirst($0).prefix(100_000) }
                    for (i, p) in l.enumerated() { let h = p.count << 3 | (i == l.count - 1 ? 1 : 0); o.append(contentsOf: [UInt8(h & 255), UInt8(h >> 8 & 255), UInt8(h >> 16)]); o.append(p) }
                    return o
                }
            func part(_ n: Int, _ d: Data) -> Data { var o = Data([UInt8(n << 3 | 2)]), k = d.count; while k > 127 { o.append(UInt8(k & 127 | 128)); k >>= 7 }; o.append(UInt8(k)); o.append(d); return o }
            let fresh = dir.appending(path: "neuf"); try fm.createDirectory(at: fresh, withIntermediateDirectories: true)
            func hex(_ d: Data) -> String { "X'" + d.map { String(format: "%02x", $0) }.joined() + "'" }
            do { let db = try Base(dir.appending(path: "neuf.db"), write: true)
                    try db.run(
                        "CREATE TABLE col(crt INT); INSERT INTO col VALUES(1700000000); CREATE TABLE notetypes(id INT, name TEXT, config BLOB); CREATE TABLE fields(ntid INT, ord INT, name TEXT); CREATE TABLE templates(ntid INT, ord INT, config BLOB); CREATE TABLE decks(id INT, name TEXT); CREATE TABLE notes(id INT, guid TEXT, mid INT, flds TEXT); CREATE TABLE cards(id INT, nid INT, did INT, ord INT, type INT, due INT, ivl INT, factor INT, odid INT, odue INT)"
                    )
                    try db.run(
                        "INSERT INTO notetypes VALUES(1,'Trous',X'0801'),(2,'Simple',X''); INSERT INTO fields VALUES(1,0,'Texte'),(2,0,'A'),(2,1,'B'); INSERT INTO decks VALUES(7,'Géo'||char(31)||'Monde'); INSERT INTO notes VALUES(1,'g1',1,'{{c1::Lima}}, {{c2::Pérou}}'),(2,'g2',2,'<img src=\"a.png\">'||char(31)||'rouge'); INSERT INTO cards VALUES(1,1,7,0,0,0,0,0,0,0),(2,1,7,1,0,0,0,0,0,0),(3,2,7,0,2,30,9,2100,0,0)"
                    )
                    try db.run(
                        "INSERT INTO templates VALUES(1,0,\(hex(part(1, Data("{{cloze:Texte}}".utf8)) + part(2, Data("{{cloze:Texte}}".utf8))))),(2,0,\(hex(part(1, Data("{{A}}".utf8)) + part(2, Data("{{FrontSide}}<hr id=answer>{{B}}".utf8)))))"
                    )
                }
            try raw(Data(contentsOf: dir.appending(path: "neuf.db"))).write(to: fresh.appending(path: "collection.anki21b")); try Data("vieux".utf8).write(to: fresh.appending(path: "collection.anki2"))
            try raw(part(1, part(1, Data("a.png".utf8)))).write(to: fresh.appending(path: "media")); try raw(png).write(to: fresh.appending(path: "0")); let recent = dir.appending(path: "neuf.apkg")
            sh("/usr/bin/zip", ["-q", "-j", recent.path] + ["collection.anki21b", "collection.anki2", "media", "0"].map { fresh.appending(path: $0).path })
                let n = try Anki.read(recent, pictures: back)
                same(
                    n.map { [$0.deck, $0.front, $0.back] }, [["Géo::Monde", "[…], Pérou", "[Lima], Pérou"], ["Géo::Monde", "Lima, […]", "Lima, [Pérou]"], ["Géo::Monde", "", "rouge"]],
                    "paquet Anki récent")
            same(n[2].pic, read[0].picBack, "même image, même fichier"); same([n[2].step, n[2].ease], [9, 2.1], "avance du paquet récent")

            // Un paquet piégé : des liens à la place des fichiers. Rien ne doit être écrit ni lu en dehors.
            let trap = dir.appending(path: "piege"), victim = dir.appending(path: "victime.txt"); try fm.createDirectory(at: trap, withIntermediateDirectories: true); try "intact".write(to: victim, atomically: true, encoding: .utf8)
            try fm.copyItem(at: fresh.appending(path: "collection.anki21b"), to: trap.appending(path: "collection.anki21b")); for n in ["base", "media", "0"] { try fm.createSymbolicLink(at: trap.appending(path: n), withDestinationURL: victim) }
            let bad = dir.appending(path: "piege.apkg"); sh("/usr/bin/zip", ["-q", "-j", "-y", bad.path] + ["collection.anki21b", "base", "media", "0"].map { trap.appending(path: $0).path })
            same((try? Anki.read(bad, pictures: back))?.count, 2, "paquet piégé : fiches lues, image piégée ignorée"); same(try String(contentsOf: victim, encoding: .utf8), "intact", "paquet piégé : aucun fichier touché")
            try Anki.clean(trap); same(try fm.contentsOfDirectory(atPath: trap.path), ["collection.anki21b"], "liens retirés d'un paquet"); same(fm.fileExists(atPath: victim.path), true, "la cible du lien reste")

            // Tâches
            let now = Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 28, hour: 9))!, h = 3600.0
            let t = Todo.parse("Rapport thermique vendredi 17h pendant 2h30 !! #Stage_été", now: now); same([t.title, t.project, "\(t.level)", "\(t.minutes)"], ["Rapport thermique", "Stage été", "2", "150"], "tâche écrite en une phrase")
                same(
                    Date(timeIntervalSince1970: t.due).formatted(.iso8601.year().month().day().time(includingFractionalSeconds: false).timeZone(separator: .omitted)).isEmpty, false, "échéance écrite")
                same(Calendar.current.dateComponents([.day, .hour], from: Date(timeIntervalSince1970: t.due)), DateComponents(day: 1, hour: 17), "échéance lue")
                same([Todo.parse("Lire 45 min", now: now).minutes, Todo.parse("Acheter 3 cahiers", now: now).minutes], [45, 0], "durée en minutes, ou aucune")
                same(Todo.parse("Acheter 3 cahiers", now: now).title, "Acheter 3 cahiers", "titre intact")
                func todo(_ n: String, _ m: Int, due: Double = 0, after: [UUID] = [], level: Int = 0) -> Todo {
                    var x = Todo(); x.title = n; x.minutes = m; x.due = due == 0 ? 0 : now.timeIntervalSince1970 + due; x.after = after; x.level = level; x.made = 0; return x
                }
            let a = todo("A", 60), b = todo("B", 120, due: 2 * 86400), c = todo("C", 30, due: 4 * h, after: [a.id]), gaps = [(now, now.addingTimeInterval(2 * h)), (now.addingTimeInterval(5 * h), now.addingTimeInterval(9 * h))]
                let plan = Todos.place([a, b, c], gaps, chunk: 90, rest: 10)
                same(
                    plan.pieces.allSatisfy { p in gaps.contains { $0.0 <= p.start && $0.1 >= p.end } && p.end.timeIntervalSince(p.start) <= 90 * 60 }, true,
                    "séances dans les trous et pas trop longues")
                same([a, b, c].map { x in Int(plan.pieces.filter { $0.task == x.id }.reduce(0) { $0 + $1.end.timeIntervalSince($1.start) } / 60) }, [60, 120, 30], "durées entières placées")
                same(plan.pieces.filter { $0.task == c.id }.map(\.start).min()! >= plan.pieces.filter { $0.task == a.id }.map(\.end).max()!, true, "une tâche attendue passe avant")
                same(zip(plan.pieces, plan.pieces.dropFirst()).allSatisfy { $0.end <= $1.start }, true, "aucune séance l'une sur l'autre"); same(plan.left, [], "rien d'oublié")
                same(Todos.place([todo("Z", 600)], gaps, chunk: 90, rest: 10).left.count, 1, "manque de place dit")
            same(Todos.place([todo("D", 60), todo("E", 60, level: 2)], gaps, chunk: 90, rest: 0).pieces.count, 2, "priorité"); same(Todos.loops([a, c], a.id, to: c.id), true, "boucle entre tâches refusée")
                let bars = Todos.bars([a, b, c], hours: 1, now: now); same(bars[2].start >= bars[0].end, true, "Gantt : la suite commence après")
                same(Calendar.current.dateComponents([.day], from: bars[1].start, to: bars[1].end).day, 2, "Gantt : deux heures à une heure par jour")
                same(Todos.bars([todo("F", 600, due: 86400)], hours: 1, now: now)[0].late, false, "Gantt : commencé assez tôt")
                var placed = a
                placed.slots = [
                    Slot(start: Date().timeIntervalSince1970, end: Date().timeIntervalSince1970 + h), Slot(start: 0, end: h),
                    Slot(start: Date().timeIntervalSince1970, end: Date().timeIntervalSince1970 + h, event: "x")
                ]; var over = b; over.due = 1000
            same(DayItem.sort(DayItem.own([over, placed], [Due(title: "TP", course: "Élec", date: Date())], Date())).map(\.title), ["A", "TP", "B"], "vue du jour : séance, rendu, retard")

            // Règles à blocs
            for w in ["wifi:Maison et non batterie<30", "app:Notes ou secteur", ""] { same(Piece3.only(w).map { Piece3.text($0.list, any: $0.any) }, w as String?, "condition en blocs : \(w)") }
                same(Piece3.only("wifi:A et (secteur ou reunion)") == nil, true, "condition trop riche gardée en texte")
                same(Piece3.text(Piece3.then("Notes ; attendre:3 ; message:Bonjour : toi")), "Notes ; attendre:3 ; message:Bonjour : toi", "actions en blocs")
                let events = Set(Rules.events.map(\.0)),
                    wrong = ReadyRule.all.filter { x in
                        !events.contains(x.rule.event) || Cond.eval(x.rule.when, { _ in true }) == nil || Piece3.only(x.rule.when) == nil
                            || !Piece3.then(x.rule.deed).allSatisfy { !$0.block.isEmpty || Deed.find($0.value) != nil || ["Musique", "Mail"].contains($0.value) }
                    }
                same(wrong.map(\.id), [], "règles prêtes : toutes valides"); same(Set(ReadyRule.all.map(\.id)).count, ReadyRule.all.count, "règles prêtes : noms différents")
                same(
                    ReadyRule.all.filter { x in x.rule.event == "heure" && !(1...7).contains { d in (0..<1440).contains { m in Rules.due(x.rule.value, d, m) } } }.map(\.id), [],
                    "règles prêtes : heures lisibles")

            // Un vrai dépôt et son double « distant », dans un dossier jetable
            if Repos.git != nil {
                    let far = dir.appending(path: "loin.git").path, one = dir.appending(path: "code/un").path; try fm.createDirectory(atPath: one, withIntermediateDirectories: true)
                    let me = ["-c", "user.name=Essai", "-c", "user.email=essai@example.com", "-c", "commit.gpgsign=false"]
                    _ = Repos.run(dir.path, ["init", "-q", "--bare", far]); _ = Repos.run(one, ["init", "-q", "-b", "main"]); try "a".write(toFile: one + "/a.txt", atomically: true, encoding: .utf8)
                    _ = Repos.run(one, ["add", "."]); _ = Repos.run(one, me + ["commit", "-qm", "un"])
                    same(Repos.state(one).words, "À jour, sans dépôt distant", "dépôt sans distant"); _ = Repos.run(one, ["remote", "add", "origin", far])
                    _ = Repos.run(one, ["push", "-q", "-u", "origin", "main"]); same(Repos.state(one).words, "À jour", "dépôt à jour")
                    try "b".write(toFile: one + "/a.txt", atomically: true, encoding: .utf8); _ = Repos.run(one, me + ["commit", "-qam", "deux"])
                    try "c".write(toFile: one + "/a.txt", atomically: true, encoding: .utf8); try "n".write(toFile: one + "/neuf.txt", atomically: true, encoding: .utf8)
                let r = Repos.state(one); same([r.branch, r.words], ["main", "1 fichier modifié, 1 nouveau fichier, 1 version à envoyer"], "dépôt modifié et en avance"); same(r.last > 1.7e9, true, "date du dernier changement")
                same(Repos.find([dir.path]).map { ($0 as NSString).lastPathComponent }, ["un"], "dépôts trouvés"); same(Repos.sort([Repo(path: "/b"), r]).first?.path, r.path, "ce qui demande une action d'abord")
            }
            // Un vrai serveur, ouvert et fermé par le test
                let ear = Process(); ear.executableURL = URL(fileURLWithPath: "/usr/bin/nc"); ear.arguments = ["-l", "127.0.0.1", "47613"]; ear.currentDirectoryURL = dir
                ear.standardOutput = FileHandle.nullDevice; try ear.run(); var heard: Server?
                for _ in 0..<20 where heard == nil {
                    Thread.sleep(forTimeInterval: 0.1); let l = Process(), o = Pipe(); l.executableURL = URL(fileURLWithPath: "/usr/sbin/lsof")
                    l.arguments = ["-nP", "-iTCP", "-sTCP:LISTEN", "-F", "pcLn"]; l.standardOutput = o; l.standardError = FileHandle.nullDevice; try l.run()
                    heard = Server.parse(String(decoding: o.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)).first { $0.pid == ear.processIdentifier }
                }
                same(heard.map { [$0.name, "\($0.ports)", "\($0.open)", $0.user] }, ["nc", "[47613]", "false", NSUserName()], "serveur local trouvé")
                same((Server.folder(ear.processIdentifier) as NSString).lastPathComponent, dir.lastPathComponent, "dossier du serveur")
                same(Server.path(ear.processIdentifier), "/usr/bin/nc", "programme du serveur"); ear.terminate(); ear.waitUntilExit()
            same(Server.parse("p9\ncnode\nLmoi\nn*:3000\nn[::1]:3000\np10\ncvide\nLmoi\n"), [Server(pid: 9, name: "node", user: "moi", ports: [3000], open: true)], "serveur ouvert sur le réseau")
        } catch { same("\(error)", "", "Anki, tâches, Git") }

        // Axes logarithmiques, soleil, favoris, bureaux, trackpad
        do {
            let a = [CGPoint(x: 0, y: 100), CGPoint(x: 100, y: 100), CGPoint(x: 0, y: 100), CGPoint(x: 0, y: 0)]
            let p = Trace.map(CGPoint(x: 50, y: 50), a, [1, 10_000, 0.01, 100], [true, true]); same(p.map { [Fmt.n($0.x, 6), Fmt.n($0.y, 6)] }, ["100", "1"], "point sur deux axes logarithmiques")
                same(Trace.map(CGPoint(x: 50, y: 50), a, [1, 100, 0, 10], [true, false]).map { [Fmt.n($0.x, 6), Fmt.n($0.y, 6)] }, ["10", "5"], "un seul axe logarithmique")
                same(Trace.map(.zero, a, [0, 100, 0, 10], [true, false]) == nil, true, "zéro refusé sur un axe logarithmique")
            let m = ["JAN": 1.7618, "FEB": 2.773, "MAR": 3.7097, "APR": 4.7568, "MAY": 4.831, "JUN": 5.0674, "JUL": 5.0028, "AUG": 4.6838, "SEP": 4.4628, "OCT": 3.1865, "NOV": 2.0347, "DEC": 1.6435]
            let sun: [String: Any] = ["properties": ["parameter": ["SI_TILTED_AVG_OPTIMAL": ["ANN": 3.7416], "SI_TILTED_AVG_OPTIMAL_ANG": ["ANN": 34.0], "SI_TILTED_AVG_LATITUDE": m]]], y = Solar.nasa(try JSONSerialization.jsonObject(with: JSONSerialization.data(withJSONObject: sun)) as? [String: Any] ?? [:], 3, lat: 48.85)
                same(y.map { Int($0.year.rounded()) }, 3198, "production solaire de secours : 3 × 3,7416 × 365,25 × 0,78")
                same(y.map { abs($0.months.reduce(0, +) - $0.year) < 0.01 && $0.months.count == 12 && $0.months[5] > $0.months[11] * 2 }, true, "mois et année d'accord")
                same(y?.note.contains("face au sud"), true, "orientation au nord de l'équateur")
                same(Solar.nasa(sun, 1, lat: -21)?.note.contains("face au nord"), true, "orientation au sud de l'équateur")
                same(Solar.nasa(["properties": ["parameter": ["SI_TILTED_AVG_OPTIMAL": ["ANN": -999.0]]]], 1, lat: 0) == nil, true, "mesure absente refusée")
            same(Solar.pvgis(["outputs": ["totals": ["fixed": ["E_y": 1100.5]], "monthly": ["fixed": [["E_m": 50.0]]]]], 1).map { [$0.year, $0.months[0]] }, [1100.5, 50], "réponse de PVGIS")
            let chrome = Data(#"{"roots":{"bookmark_bar":{"children":[{"name":"Un","url":"https://un.fr"},{"name":"D","children":[{"name":"","url":"https://deux.fr"},{"name":"js","url":"javascript:x"}]}]}}}"#.utf8)
            same(Bookmarks.read(chrome).map(\.name), ["Un", "https://deux.fr"], "favoris de Chrome")
                let safari = try PropertyListSerialization.data(
                    fromPropertyList: [
                        "Children": [["Title": "Barre", "Children": [["URLString": "https://trois.fr", "URIDictionary": ["title": "Trois"]]]], ["WebBookmarkType": "WebBookmarkTypeProxy"]]
                    ], format: .binary, options: 0)
            same(Bookmarks.read(safari), [.init(name: "Trois", url: "https://trois.fr")], "favoris de Safari"); same(Bookmarks.read(Data([1, 2])), [], "favoris illisibles")
            let desks: [[String: Any]] = [["Current Space": ["ManagedSpaceID": 7], "Spaces": [["ManagedSpaceID": 3, "type": 0], ["ManagedSpaceID": 9, "type": 4], ["ManagedSpaceID": 7, "type": 0]]]], rooms = Desk.rooms(desks)
            same(rooms.map(\.name), ["Bureau 1", "Plein écran 1", "Bureau 2"], "bureaux nommés"); func w(_ i: CGWindowID) -> WindowItem { WindowItem(id: i, pid: 1, app: "A", title: "\(i)", icon: nil) }
                same(
                    Overview.sort([w(1), w(2), w(3), w(4)], rooms, [1: [3], 2: [7], 3: [3, 7, 9]]).map { "\($0.0) \($0.1.map(\.title).joined())" },
                    ["Bureau 2 (affiché) 2", "Bureau 1 1", "Sur plusieurs bureaux 3", "Réduites ou masquées 4"], "fenêtres par bureau")
            var hand = [Float](repeating: 0, count: 24 * 4); hand[8] = 0.5; hand[9] = 0.5
            hand.withUnsafeMutableBytes { b in let d = b.baseAddress!
                _ = Trackpad.touch(d, 1, 0); _ = Trackpad.touch(d, 3, 0.05); same(Trackpad.touch(nil, 0, 0.12), 3, "tape à trois doigts"); _ = Trackpad.touch(d, 4, 1); same(Trackpad.touch(nil, 0, 1.6), nil, "appui long ignoré")
                _ = Trackpad.touch(d, 3, 2); d.storeBytes(of: Float(0.8), toByteOffset: 32, as: Float.self); _ = Trackpad.touch(d, 3, 2.05); same(Trackpad.touch(nil, 0, 2.1), nil, "glissement ignoré") }
            if !Trackpad.ready { print("Remarque : pas de trackpad lisible sur ce Mac") }
        } catch { same("\(error)", "", "axes, soleil, favoris") }

        // Textes absurdes : chacun faisait quitter l'app avant la 5.1
        for t in ["²min", "9²min", "²h30 paris en tokyo", "5 m^1e30 * 3 kg", "1 ± 0,1e308 * 2 ± 0,1e308", "", ":", "raccourci :"] { _ = Science.answers(t); _ = Calc.answer(t); _ = Deed.describe(t); _ = SearchMore.instant(t, LauncherModel.fold(t)) }
        same(Deed.known(":"), false, "action vide"); same(Deed.known(""), false, "action absente")
        same(Phrase.parse("cours dans -9223372036854775808 jour"), nil, "durée absurde"); same(Todo.parse("x pendant 9223372036854775807 h").minutes, 0, "heures absurdes"); same(Todo.parse("x pendant 2h30").minutes, 150, "heures normales")
        same(When.day("dans 9000000000000000000 semaines"), nil, "semaines absurdes"); same(TimerMore.chain("Montage 99999999999999999999").first?.1, 10_080, "minuteur d'une semaine au plus")
        same(Hours.now(["9223372036854775807h-1h"]), false, "plage absurde"); same(Hours.now(["0h-24h"]), true, "toute la journée"); same(Hours.now(["0h-24h30"]), true, "au-delà de minuit")
        same(Double(fr: "1e400"), nil, "nombre infini refusé"); same(Double(fr: "3,5"), 3.5, "nombre français"); same(Fmt.bytes(.infinity).isEmpty, false, "taille infinie"); same(Int(near: .nan), 0, "nombre absent"); same(Int(near: -1e300), -1_000_000_000_000_000, "nombre ramené")
        same(Loose.list(Data("[{\"title\":\"a\",\"due\":-1e400},{\"title\":\"b\"}]".utf8), like: Todo()).map(\.title), ["b"], "fichier avec un nombre infini")
        same(Calc.answer(String(repeating: "1+", count: 400) + "1")?.text, nil, "texte collé trop long")
        do { var p = Calc.Parser("2*(3+4)"); _ = p.parse(); same(p.trace.count, 0, "étapes seulement sur demande"); var q = Calc.Parser("2*(3+4)"); q.tracing = true; _ = q.parse(); same(q.trace.count, 2, "étapes demandées") }
        do { let a = Date(); same(Science.answers("x^3-2x+1 = 0").first?.name, "x = -1,618033989 ou 0,618033989 ou 1", "équation du troisième degré"); same(Date().timeIntervalSince(a) < 3, true, "équation sans blocage") }

        for (q, r) in [("integrale x^2 de 0 a 3", 9.0), ("integrale sin(x) de 0 a 1000", 0.437620923), ("integrale exp(x) de 0 a 20", 485165194.409790278)] {
            let g = Science.function(String(q.split(separator: " ")[1]))!, b = Double(q.split(separator: " ").last!)!; same(abs(Science.area(g, 0, b) - r) < 1e-6, true, q)
        }
        // Compté, pas chronométré : un Mac virtuel lent ne doit pas faire échouer l'essai.
        for b in [1e308, -9.3e18, 1e23] { var n = 0; let r = Science.area({ n += 1; return sin($0) }, b, .pi); same(r.isFinite, false, "borne géante \(b)"); same(n < 130_000, true, "borne géante \(b) : \(n) calculs") }
        same(Science.answers("integrale sin(x) de 1e308 a pi").isEmpty, true, "borne géante sans réponse")

        do {
            let m = Media.shared, old = (m.app, m.title, m.playing); m.app = "Spotify"; m.title = "Essai"; m.playing = true
            m.closed("com.apple.Safari"); same(m.playing, true, "une autre app fermée ne coupe pas la musique"); m.closed("com.spotify.client"); same(m.playing || !m.title.isEmpty, false, "app de musique fermée : plus rien en lecture")
            (m.app, m.title, m.playing) = old
        }

        do {
            // Barres de musique : quatre barres visibles, qui changent de hauteur toutes seules.
            let v = Bars.Strip(frame: NSRect(x: 0, y: 0, width: 23, height: 22)); v.paint(.white); let w = Bench.window(v, v.frame.size); w.orderFrontRegardless(); Bench.wait(0.1)
            func tall() -> [Int] { let p = Bench.pixels(v.layer!, 23, 22); return [1, 8, 14, 21].map { x in (0..<22).filter { p[($0 * 23 + x) * 4] > 128 }.count } }
            let one = tall(); Bench.wait(0.35); let two = tall()
            same(one.allSatisfy { (5...21).contains($0) }, true, "barres de musique visibles : \(one)"); same(one != two, true, "barres de musique en mouvement : \(one), \(two)")
            if CommandLine.arguments.contains("--barres") { print(one, two) }; w.orderOut(nil)
        }

        // Veilleur : il rouvre l'app après un plantage, et se tait après un arrêt voulu
        for (wanted, name) in [(false, "plantage"), (true, "arrêt voulu")] {
            let d = FileManager.default.temporaryDirectory.appending(path: "veilleur-\(UUID().uuidString)"), mark = d.appending(path: "temoin").path, said = d.appending(path: "ouvert").path, tool = d.appending(path: "ouvre").path, rope = Pipe(), p = Process()
            try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true); defer { try? FileManager.default.removeItem(at: d) }
            try? "#!/bin/sh\necho \"$@\" > '\(said)'\n".write(toFile: tool, atomically: true, encoding: .utf8); chmod(tool, 0o755)
            p.executableURL = URL(fileURLWithPath: "/bin/sh"); p.arguments = ["-c", Watchdog.script, "essai", "999999", mark, "/Bulle.app", tool]; p.standardInput = rope; try? p.run()
            usleep(300_000); same(p.isRunning, true, "veilleur en attente, \(name)"); if wanted { FileManager.default.createFile(atPath: mark, contents: nil) }
            try? rope.fileHandleForWriting.close(); p.waitUntilExit()
            same(((try? String(contentsOfFile: said, encoding: .utf8)) ?? "").trimmingCharacters(in: .newlines), wanted ? "" : "/Bulle.app --args --relance", "veilleur, \(name)"); same(FileManager.default.fileExists(atPath: mark), false, "témoin effacé, \(name)")
        }

        // Extensions d'exemple
        for (f, q, r) in [("mots", "un deux trois", "3 mots"), ("resistances", "4,7k", "jaune, violet, rouge, or"), ("resistances", "10", "marron, noir, noir, or"), ("resistances", "1M", "marron, noir, vert, or")] {
            guard let c = try? String(contentsOfFile: "Extensions/\(f).js", encoding: .utf8) else { continue }          // lancé hors du dossier du projet
            same(Extensions.call(c, id: "0", text: q).0.flatMap { try? JSONDecoder().decode([Extensions.Row].self, from: $0) }?.first?.titre, r, "exemple \(f) : \(q)")
        }

        // Affichage : comparé à une image de référence, à 3 % près. « --tests --references » les refait.
            for (name, size, v) in [
                ("visite", CGSize(width: 480, height: 330), AnyView(Tour().background(.white))), ("circulaire", CGSize(width: 300, height: 300), AnyView(Radial().background(.gray))),
                ("anneau", CGSize(width: 200, height: 40), AnyView(Ring.Edge().trim(from: 0, to: 0.6).stroke(.orange, lineWidth: 3).background(.white)))
            ] {
                let u = URL(fileURLWithPath: "Essais/\(name).png"),
                    r = NSBitmapImageRep(
                        bitmapDataPlanes: nil, pixelsWide: Int(size.width), pixelsHigh: Int(size.height), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!, h = NSHostingView(rootView: v.frame(width: size.width, height: size.height).environment(\.colorScheme, .light))
            h.frame = CGRect(origin: .zero, size: size); h.layoutSubtreeIfNeeded(); h.cacheDisplay(in: h.bounds, to: r); let shot = r.cgImage!
            if CommandLine.arguments.contains("--references") { try? r.representation(using: .png, properties: [:])?.write(to: u); continue }
            guard let ref = Picture(u)?.frame(0, Int(max(size.width, size.height))) else { continue }
                func raw(_ i: CGImage) -> [UInt8] {
                    var b = [UInt8](repeating: 0, count: 100 * 100 * 4)
                    b.withUnsafeMutableBytes {
                        CGContext(
                            data: $0.baseAddress, width: 100, height: 100, bitsPerComponent: 8, bytesPerRow: 400, space: CGColorSpaceCreateDeviceRGB(),
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!.draw(i, in: CGRect(x: 0, y: 0, width: 100, height: 100))
                    }; return b
                }
            let x = raw(shot), y = raw(ref), gap = zip(x, y).reduce(0.0) { $0 + abs(Double($1.0) - Double($1.1)) } / Double(x.count) / 255; same(gap < 0.03, true, "affichage \(name) : écart \(Int(gap * 1000)) pour mille")
        }

        print("\(total - failed)/\(total) tests réussis")
        exit(failed == 0 ? 0 : 1)
    }
}
#endif
