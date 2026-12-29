#if DEBUG
import Network
import AppKit
import SwiftUI
import AVFoundation
import CryptoKit

extension Tests {
    static func placement() {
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
        do {
            let set = ["reglages systeme", "system settings", "settings", "system preferences", "~parametres"], n = "Réglages Système"
            func r(_ q: String, _ k: [String] = set, _ name: String = n) -> Double? { Match.best(q, k, name, typos: true) }
            same(["reglages systeme", "reg", "sys", "se", "settings", "setings", "sys pref", "syspref", "parametres"].map { q in r(q).map { Int(($0 * 10).rounded()) } }, [-10, 0, 5, 5, -5, 35, 21, 21, 2], "Réglages Système sous tous ses noms")
            same(r("pa"), nil, "deux lettres : seulement les vrais noms"); same(r("tt"), nil, "deux lettres au milieu d'un autre nom"); same(r("photoshop"), nil, "aucun rapport")
            same([Match.pieces("vscode", "visual studio code"), Match.pieces("code vis", "visual studio code"), Match.pieces("vscoda", "visual studio code"), Match.pieces("code code", "visual studio code"), Match.pieces("vs code", "visual studio code"), Match.pieces("vs coda", "visual studio code"), Match.pieces("   ", "visual studio code")], [true, true, false, false, true, false, false], "débuts de mots")
            same(AppNames.tidy("Réglages", ["Settings.app", "settings", "Réglages.app"]), ["reglages", "settings"], "noms sans doublon")
            let l = LauncherModel.shared, old = l.apps + l.extras
            l.keep([("Photo Booth", ["photo booth"]), ("Photos", ["photos", "~images"]), (n, set), ("Server", ["server"])].map { Entry(id: "/essai/\($0.0)", name: $0.0, kind: .app, keys: $0.1) } + [Entry(id: "/System/Library/CoreServices/Finder.app", name: "Finder", kind: .app, keys: ["finder"])])
            same(l.apps.count, 4, "Finder absent de la grille"); same([l.named("settings")?.name, l.named("Finder")?.name, l.named("paramètres")?.name, l.named("rien")?.name], [n, "Finder", n, nil], "app nommée dans une autre langue")
            func first(_ q: String) -> [String] { l.query = q; let r = l.results.prefix(2).map(\.name); l.query = ""; return r }
            same(first("se"), ["Server", n], "« se » trouve Settings"); same(first("settings").first, n, "« settings » trouve Réglages Système"); same(first("photo"), ["Photos", "Photo Booth"], "les apps avant les émojis"); same(first("find").first, "Finder", "Finder se trouve")
            same(AppNames.keys("Météo", "/System/Applications/Weather.app").contains { $0.hasPrefix("alternate_name") }, false, "noms jamais traduits par macOS"); same(LauncherModel.fold("Réglages\u{a0}Système, Moniteur d\u{2019}activité"), "reglages systeme, moniteur d'activite", "espace insécable et apostrophe courbe")
            l.keep([Entry(id: "/essai/m", name: "Moniteur d\u{2019}activité", kind: .app, keys: AppNames.tidy("Moniteur d\u{2019}activité", []))]); same(l.named("moniteur d'activité") != nil, true, "app nommée au clavier")
            same(["sou", "wifi", "ecran"].map { MacPanes.matching($0).prefix(2).map(\.name) }, [["Bluetooth", "Souris"], ["Wi-Fi"], ["Partage", "Moniteurs"]], "pages de macOS proposées")
            // De fausses apps dans un dossier jetable : arrivée et départ pendant que Bulle tourne.
            let d = FileManager.default.temporaryDirectory.appending(path: "apps-\(UUID().uuidString)")
            func put(_ n: String) { try? FileManager.default.createDirectory(at: d.appending(path: "\(n).app/Contents"), withIntermediateDirectories: true) }
            func scan() -> [String] { l.loadApps(in: [d.path], save: false); let end = Date().addingTimeInterval(8); while l.scanning, Date() < end { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }; return l.apps.map(\.name) }
            l.keep([]); put("Alpha"); same(scan(), ["Alpha"], "première lecture des apps"); let icon = l.apps.first?.icon
            put("Beta"); same(scan(), ["Alpha", "Beta"], "app installée pendant que Bulle tourne"); same(icon != nil && l.apps.first?.icon === icon, true, "les autres icônes ne sont pas refaites"); same(l.extras.map(\.name), ["Finder"], "Finder toujours trouvé")
            try? FileManager.default.removeItem(at: d.appending(path: "Alpha.app")); same(scan(), ["Beta"], "app supprimée"); try? FileManager.default.removeItem(at: d)
            l.keep(old)
        }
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

    }
}
#endif
