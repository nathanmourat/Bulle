#if DEBUG
import AppKit
import Carbon.HIToolbox
import SwiftUI

/// Essais du son par app, du tiroir, des écrans et des raccourcis. Aucun son, aucune fenêtre déplacée, aucun raccourci enregistré.
enum TestsAudio {
    static let panels = ["Tiroir : brouillon", "Tiroir : mini-terminal", "Raccourcis en conflit"]
    static func logic() {
        wheel()
        screens()
        keys()
        letters()
        shell()
        trap()
        flood()
        Tests.same(
            Drawer.place(.top, NSRect(x: 0, y: 50, width: 1440, height: 800), 0.4), NSRect(x: 273.6, y: 530, width: 892.8, height: 320), "tiroir en haut")
        Tests.same(
            Drawer.place(.right, NSRect(x: 100, y: 0, width: 1000, height: 800), 0.5), NSRect(x: 600, y: 56, width: 500, height: 688), "tiroir à droite")
        Tests.same(Drawer.place(.left, NSRect(x: 0, y: 0, width: 300, height: 200), 9).width, 300, "jamais plus large que l'écran")
    }

    // MARK: Molette

    private static func wheel() {
        Tests.near(AppWheel.next(0.5, 40), 0.6, 1e-9, "40 points de molette font 10 %"); Tests.near(AppWheel.next(0.02, -40), 0, 0, "jamais sous zéro")
        Tests.near(AppWheel.next(0.95, 200), 1, 0, "jamais au-dessus de 100 %"); Tests.near(AppWheel.near(0.995), 1, 0, "près de 100 %, c'est 100 %")
        Tests.near(AppWheel.next(1.5, 40), 1.5, 0, "un volume renforcé ne monte plus"); Tests.near(AppWheel.next(1.5, -40), 1.4, 1e-9, "mais il descend")
        Tests.same(
            AudioApps.match("com.google.Chrome.helper", ["com.google", "com.google.Chrome", "com.google.Chrome.canary"]), "com.google.Chrome",
            "programme interne d'une app")
        Tests.same(AudioApps.match("com.appleseed.x", ["com.apple"]), nil, "début semblable, app différente");
        Tests.same(AudioApps.match("a", ["", "b"]), nil, "aucune app")

        // Faux moteur : deux programmes pour la même app, comme un navigateur.
        let old = AppWheel.engine, a = DockApp(id: "essai.app", path: "/x.app", name: "Essai", icon: NSImage(), pinned: true, running: true)
        let b = DockApp(id: "essai.muette", path: "/y.app", name: "Muette", icon: NSImage(), pinned: true, running: true)
        var volumes: [UInt32: Double] = [7: 0.8, 8: 0.6], reads = 0, writes = 0
        AppWheel.engine = .init(
            find: { _ in
                reads += 1; return volumes.keys.sorted()
            }, get: { volumes[$0] ?? 1 },
            set: {
                volumes[$0] = $1; writes += 1
            })
        let me = [NSRunningApplication.current]
        Tests.near(AppWheel.turn(a, me, -40, fresh: true), 0.7, 1e-9, "part du plus fort");
        Tests.near(AppWheel.turn(a, me, -40, fresh: false), 0.6, 1e-9, "suite du geste")
        Tests.same(volumes.values.map { ($0 * 100).rounded() }, [60, 60], "tous les programmes de l'app suivent");
        Tests.same([reads, writes], [1, 4], "une seule lecture par geste")
        volumes = [7: 1]
        writes = 0
        Tests.near(AppWheel.turn(a, me, 40, fresh: true), 1, 0, "déjà à fond"); Tests.same(writes, 0, "rien à régler : macOS n'a rien à demander")
        volumes = [:]
        Tests.same(AppWheel.turn(b, me, 40, fresh: true), nil, "app muette"); Tests.same(AppWheel.turn(b, [], 40, fresh: true), nil, "app fermée")
        AppWheel.engine = old
        Tests.same(AppWheel.wanted([.option]), false, "molette éteinte au départ");
        Tests.same(
            [opt("sound.icons"), opt("sound.micDot"), opt("place.back"), optS("drawer.key") != ""], [false, false, false, false],
            "tout est éteint au départ")
    }

    // MARK: Écrans

    /// Un portable et un écran à sa droite, débranché puis rebranché de l'autre côté.
    private static func screens() {
        let mac = CGRect(x: 0, y: 0, width: 1440, height: 900), far = CGRect(x: 1440, y: 0, width: 2560, height: 1440)
        let two = ["mac": mac, "ext": far], one = ["mac": mac]
        func spot(_ w: UInt32, _ s: String, _ x: CGFloat, _ y: CGFloat) -> WindowSpot {
            WindowSpot(window: w, pid: 1, screen: s, frame: CGRect(x: x, y: y, width: 800, height: 600))
        }
        var m = ScreenMemory()
        // Avant l'écran : la fenêtre 1 est sur le portable. Avec lui : 1 et 2 dessus, 3 sur le portable.
        m.note(one, [spot(1, "mac", 10, 10), spot(3, "mac", 50, 50)])
        m.note(one, [spot(1, "mac", 10, 10), spot(3, "mac", 50, 50)])
        m.drop()
        for _ in 0..<2 { m.note(two, [spot(1, "ext", 100, 100), spot(2, "ext", 900, 200), spot(3, "mac", 70, 70)]) }
        // Débranchement : macOS a tout ramené sur le portable avant de prévenir. Cette photo ne doit pas remplacer la bonne.
        m.note(two, [spot(1, "mac", 0, 0), spot(2, "mac", 0, 0), spot(3, "mac", 70, 70)])
        m.drop()
        Tests.same(m.plan(before: two, now: one).map(\.window), [1], "la fenêtre chassée retrouve sa place d'avant, les autres ne bougent pas")
        for _ in 0..<3 { m.note(one, [spot(1, "mac", 10, 10), spot(2, "mac", 0, 0), spot(3, "mac", 300, 300)]) }
        m.drop()
        let back = m.plan(before: one, now: two)
        Tests.same(back.map(\.window), [1, 2], "les fenêtres de l'écran revenu"); Tests.same(back.map(\.frame.minX), [100, 900], "à leur place d'avant")
        // Rebranché à gauche : la place suit l'écran.
        let left = ["mac": mac, "ext": CGRect(x: -2560, y: 0, width: 2560, height: 1440)]
        Tests.same(back.first.flatMap { ScreenMemory.rect($0, left) }, CGRect(x: -2460, y: 100, width: 800, height: 600), "place comptée depuis l'écran")
        Tests.same(
            ScreenMemory.rect(spot(2, "ext", 900, 200), ["ext": CGRect(x: 0, y: 0, width: 1000, height: 700)]),
            CGRect(x: 200, y: 100, width: 800, height: 600), "écran devenu plus petit")
        Tests.same(
            ScreenMemory.rect(spot(2, "ext", 0, 0), ["ext": CGRect(x: 0, y: 0, width: 640, height: 480)]), CGRect(x: 0, y: 0, width: 640, height: 480),
            "fenêtre plus grande que l'écran")
        Tests.same(ScreenMemory.rect(spot(2, "autre", 0, 0), two), nil, "écran inconnu");
        Tests.same(m.plan(before: two, now: two).count, 0, "rien si les écrans sont les mêmes")
        Tests.same(ScreenMemory().plan(before: one, now: two).count, 0, "rien sans photo")
        Tests.same(ScreenMemory.screen(of: CGRect(x: 1400, y: 0, width: 400, height: 300), two), "ext", "écran le plus couvert");
        Tests.same(ScreenMemory.screen(of: CGRect(x: 9999, y: 0, width: 9, height: 9), two), nil, "hors de tout écran")
        for i in 0..<20 { for _ in 0..<2 { m.note(["e\(i)": mac], []) } }
        Tests.same(m.kept.count, 6, "six ensembles d'écrans retenus au plus")
        let raw: [[String: Any]] = [
            [
                kCGWindowLayer as String: 0, kCGWindowNumber as String: UInt32(5), kCGWindowOwnerPID as String: pid_t(99),
                kCGWindowBounds as String: ["X": 1540, "Y": 20, "Width": 300, "Height": 200] as NSDictionary
            ],
            [
                kCGWindowLayer as String: 25, kCGWindowNumber as String: UInt32(6), kCGWindowOwnerPID as String: pid_t(99),
                kCGWindowBounds as String: ["X": 0, "Y": 0, "Width": 300, "Height": 200] as NSDictionary
            ]
        ]
        Tests.same(
            ScreenReturn.spots(raw, two), [WindowSpot(window: 5, pid: 99, screen: "ext", frame: CGRect(x: 100, y: 20, width: 300, height: 200))],
            "fenêtres lues, barres écartées")
    }

    // MARK: Raccourcis

    private static func keys() {
        let k = Shortcut(key: 9, mods: controlKey | optionKey), space = Shortcut(key: kVK_Space, mods: cmdKey), none = Shortcut.none
        let a = KeyUse(id: "a", name: "Presse-papiers", shortcut: k), b = KeyUse(id: "b", name: "Notes", shortcut: k),
            off = KeyUse(id: "z", name: "Éteinte", shortcut: none)
        let l = KeyClash.find([a, b, off, off], system: [], refused: [k])
        Tests.same(l.count, 1, "un seul conflit, sans le refus qui en découle"); Tests.same(l.first?.kind, .twice, "deux actions");
        Tests.same(l.first?.uses.map(\.id), ["a", "b"], "les deux nommées")
        Tests.same(l.first?.said.contains("« Presse-papiers », « Notes »"), true, "phrase du conflit")
        var c = a, d = b
        c.profile = "cours"
        d.profile = "perso"
        Tests.same(KeyClash.find([c, d], system: [], refused: []).count, 0, "deux profils différents, pas de conflit");
        Tests.same(KeyClash.find([c, b], system: [], refused: []).count, 1, "un profil et tous les profils")
        Tests.same(KeyClash.find([a], system: [], refused: [k]).map(\.kind), [.refused], "refus de macOS")
        let s = KeyClash.find([KeyUse(id: "s", name: "Recherche", shortcut: space)], system: [(space, "Spotlight")], refused: [])
        Tests.same(s.map(\.kind), [.system], "pris par macOS"); Tests.same(s.first?.said.contains("(Spotlight)"), true, "raccourci de macOS nommé")
        // Forme rendue par CopySymbolicHotKeys : touche, modificateurs, allumé ou non.
        let on = kHISymbolicHotKeyEnabled as String, code = kHISymbolicHotKeyCode as String, mods = kHISymbolicHotKeyModifiers as String
        let r = KeyClash.read([
            [on: true, code: 49, mods: 256], [on: false, code: 49, mods: 256], [on: true, code: 65535, mods: 0], [on: true],
            [on: true, code: 126, mods: 135_168], [on: true, code: 3, mods: 135_168]
        ])
        // 135168 : ⌃ et la marque fn, valeurs relevées sur un Mac. Pour la flèche c'est ⌃↑ ; pour la lettre F, c'est fn ⌃ F, qui ne gêne pas ⌃F.
        Tests.same(r.map(\.name), ["Spotlight", "Mission Control"], "raccourcis de macOS lus, les éteints écartés");
        Tests.same(r.first?.shortcut, space, "⌘ Espace")
        let uses = KeyClash.uses()
        Tests.same(Set(uses.map(\.id)).count, uses.count, "aucun raccourci relevé deux fois");
        Tests.same(uses.contains { $0.id == "action:search" } && uses.contains { $0.id == "action:switcher:retour" }, true, "actions relevées")
        // Un réglage de raccourci est reconnu à son exemple : ceux des autres pages comptent aussi.
        let fields = Opts.groups.flatMap(\.list).filter { if case .text(let p) = $0.kind { Leader.parse(p) != nil } else { false } }.map(\.id)
        Tests.same(Set(["auto.leader", "auto.radial", "drawer.key"]).subtracting(fields), [], "réglages de raccourci reconnus")
    }

    // MARK: Terminal

    private static func letters() {
        func shown(_ s: String) -> String { var t = TermScreen(); t.feed(Array(s.utf8)); return t.text }
        Tests.same(shown("ab\r\ncd"), "ab\ncd", "deux lignes"); Tests.same(shown("50 %\r100 %"), "100 %", "progression réécrite");
        Tests.same(shown("abc\u{8}\u{8}X"), "aXc", "retour arrière")
        Tests.same(shown("a\tb"), "a       b", "tabulation à la colonne 8"); Tests.same(shown("\u{1b}[1;31mrouge\u{1b}[0m"), "rouge", "couleurs retirées")
        Tests.same(shown("abcdef\u{1b}[3D\u{1b}[K"), "abc", "fin de ligne effacée");
        Tests.same(shown("un\r\ndeux\u{1b}[A\u{1b}[GX"), "Xn\ndeux", "une ligne plus haut")
        Tests.same(shown("vieux\r\n\u{1b}[2Jneuf"), "neuf", "écran effacé");
        Tests.same(shown("\u{1b}]0;titre\u{7}a\u{1b}]0;t\u{1b}\\b\u{1b}(Bc"), "abc", "titres de fenêtre ignorés")
        Tests.same(shown("\u{7}a\u{0}"), "a", "sonnerie muette")
        var small = TermScreen(width: 5); small.feed(Array("abcdefg\r\nx".utf8))
        Tests.same([small.text, "\(small.lines.count)"], ["abcdefg\nx", "3"], "ligne coupée au bord, recollée dans le texte");
        Tests.same(shown("a  \r\nb "), "a\nb ", "espaces de fin retirés, sauf avant le curseur")
        // Un « é » coupé en deux lectures.
        var t = TermScreen(); t.feed([0x61, 0xC3]); t.feed([0xA9, 0x62])
        Tests.same(t.text, "aéb", "lettre coupée en deux")
        var long = TermScreen(); for i in 0..<5000 { long.feed(Array("\(i)\r\n".utf8)) }
        Tests.same(long.lines.count <= TermScreen.maxLines && long.text.hasSuffix("4999\n"), true, "défilement borné, la fin est gardée")
        Tests.same(MiniTerm.quoted("l'été"), "'l'\\''été'", "apostrophe dans un dossier")
    }
    /// Un vrai zsh, sans la configuration de l'utilisateur, dans un dossier jetable.
    private static func shell() {
        TestsCode.folder { d in
            let sub = d.appending(path: "l'été")
            try FileManager.default.createDirectory(at: sub, withIntermediateDirectories: true)
            let t = MiniTerm()
            t.start(in: d.path)
            Tests.same(t.alive, true, "shell lancé");
            Tests.same(TestsCode.until { t.text.contains("% ") && t.idle }, true, "invite affichée : \(t.text.debugDescription)")
            t.send("echo é$((6*7)); pwd")
            Tests.same(
                TestsCode.until { t.text.contains("é42") && t.text.contains(d.path) }, true,
                "commande lancée dans le bon dossier : \(t.text.debugDescription)")
            _ = TestsCode.until { t.idle }
            t.go(to: sub.path)
            t.send("printf 'ici='; basename $PWD; test -t 0 && echo vrai terminal")
            Tests.same(
                TestsCode.until { t.text.contains("ici=l'été\n") && t.text.contains("\nvrai terminal") }, true,
                "changement de dossier : \(t.text.suffix(200).debugDescription)")
            t.send("printf sans-retour")
            Tests.same(
                TestsCode.until { t.text.contains("\nsans-retour%\n") }, true,
                "sortie sans retour à la ligne gardée : \(t.text.suffix(120).debugDescription)")
            t.send("sleep 30; echo fini-$?")
            Tests.same(TestsCode.until { !t.idle }, true, "commande en cours")
            t.control("c")
            Tests.same(TestsCode.until { t.idle }, true, "⌃C rend la main"); Tests.same(t.text.contains("fini-0"), false, "commande interrompue")
            t.send("read -s 'x?secret : '; echo recu ${#x}")
            Tests.same(TestsCode.until { t.secret }, true, "mot de passe demandé")
            t.send("abcd")
            Tests.same(TestsCode.until { t.text.contains("recu 4") }, true, "mot de passe reçu");
            Tests.same(t.text.contains("abcd") || t.history.contains("abcd"), false, "mot de passe jamais montré ni gardé")
            Tests.same(TestsCode.until { !t.secret }, true, "saisie de nouveau visible")
            let pid = t.pid
            t.send("sleep 40")
            _ = TestsCode.until { !t.idle }
            t.stop()
            Tests.same(TestsCode.until { !t.alive && Programs.info(pid) == nil }, true, "session fermée, rien ne reste")
        }
    }

    /// Un dossier dont le nom contient des touches : ⌃U efface la ligne, ⌃C l'annule, et la suite du nom deviendrait une commande.
    private static func trap() {
        TestsCode.folder { d in
            let t = MiniTerm()
            t.start(in: d.path)
            Tests.same(TestsCode.until { t.text.contains("% ") && t.idle }, true, "terminal prêt pour les noms piégés")
            for (sign, name) in [("\u{15}", "⌃U"), ("\u{3}", "⌃C"), ("\u{4}", "⌃D"), ("\n", "retour à la ligne")] {
                let bad = d.appending(path: "photos\(sign)touch PIRATE; : '")
                try FileManager.default.createDirectory(at: bad, withIntermediateDirectories: false)
                t.go(to: bad.path)
                _ = TestsCode.until(0.4) { FileManager.default.fileExists(atPath: d.path + "/PIRATE") }
                Tests.same(FileManager.default.fileExists(atPath: d.path + "/PIRATE"), false, "\(name) dans un nom de dossier : aucune commande lancée")
                Tests.same(t.alive && t.idle, true, "la session continue : \(name)")
            }
            t.send("echo a\u{15}touch PIRATE")
            Tests.same(TestsCode.until(0.4) { FileManager.default.fileExists(atPath: d.path + "/PIRATE") }, false, "texte collé avec une touche cachée : refusé")
            let long = d.appending(path: String(repeating: "'", count: 250))
            try FileManager.default.createDirectory(at: long, withIntermediateDirectories: false)
            t.go(to: long.path)
            t.send("echo ici-$((40+2))")
            Tests.same(TestsCode.until { t.text.contains("\nici-42") }, true, "un chemin trop long ne laisse pas de guillemet ouvert")
            t.stop()
            _ = TestsCode.until { !t.alive }
        }
    }
    /// Une commande sans fin : peu de processeur, presque rien tiroir replié, et la fin du texte toujours là.
    private static func flood() {
        TestsCode.folder { d in
            let t = MiniTerm()
            t.start(in: d.path)
            _ = TestsCode.until { t.text.contains("% ") && t.idle }
            /// Part d'un cœur prise par Bulle pendant `s` secondes.
            func load(_ s: Double) -> Double {
                let a = Cost.usage.cpu, begin = Date()
                RunLoop.main.run(until: begin.addingTimeInterval(s))
                return (Cost.usage.cpu - a) / Date().timeIntervalSince(begin) * 100
            }
            t.send("yes")
            _ = TestsCode.until { t.text.contains("\ny\ny") }
            RunLoop.main.run(until: Date().addingTimeInterval(1.2))
            let open = load(1.5)
            t.watched = false
            RunLoop.main.run(until: Date().addingTimeInterval(0.4))
            let shown = t.text, folded = load(1.5)
            Tests.same(open < 45, true, "commande sans fin, tiroir ouvert : \(Int(open)) % d'un cœur")
            Tests.same(folded < 15, true, "commande sans fin, tiroir replié : \(Int(folded)) % d'un cœur")
            Tests.same(t.text == shown, true, "rien n'est préparé pour l'écran tiroir replié")
            t.control("c")
            Tests.same(TestsCode.until { t.idle }, true, "⌃C arrête la commande")
            t.send("seq 1 200000; echo fin-$((40+2))")
            Tests.same(TestsCode.until(20) { t.idle }, true, "200 000 lignes écrites tiroir replié")
            Tests.same(t.text.contains("fin-42"), false, "toujours rien à l'écran")
            t.watched = true
            Tests.same(TestsCode.until(Tests.virtual ? 30 : 6) { t.text.contains("\n199999\n200000\nfin-42\n") }, true, "la fin du texte est là dès l'ouverture")
            Tests.same(t.text.split(separator: "\n").count <= TermScreen.maxLines, true, "mémoire bornée")
            // Au plus un affichage toutes les 50 ms.
            var count = 0
            let link = t.$text.dropFirst().sink { _ in count += 1 }
            let begin = Date()
            t.send("seq 1 30000; echo vite-$((40+2))")
            Tests.same(TestsCode.until(20) { t.text.contains("vite-42") }, true, "30 000 lignes tiroir ouvert")
            let most = Int(Date().timeIntervalSince(begin) / 0.05) + 2
            Tests.same(count <= most, true, "\(count) affichages, \(most) au plus")
            link.cancel()
            t.stop()
            _ = TestsCode.until { !t.alive }
        }
    }

    // MARK: Textes abîmés

    static var weird: [Weird.Target] {
        [
            Weird.Target(
                name: "codeterminal",
                seeds: [
                    "\u{1b}[1;31mrouge\u{1b}[0m\r\n", "a\u{1b}[99999999999999999999C b", "\u{1b}]0;titre\u{7}", "50 %\r100 %\u{1b}[K",
                    "\u{1b}[9A\u{1b}[3P\t\u{8}"
                ]
            ) { s in
                var t = TermScreen()
                let b = Array(s.utf8)
                // Coupé n'importe où, le texte doit donner la même chose.
                for i in stride(from: 0, to: b.count, by: 3) { t.feed(Array(b[i..<min(i + 3, b.count)])) }
                var u = TermScreen()
                u.feed(b)
                guard t.text == u.text else { fatalError("terminal : la coupure change le texte") }
            }
        ]
    }

    // MARK: Clics

    static func clicks() {
        let note = Note.shared.text
        Note.shared.text = ""
        if let w = Clicks.open("Tiroir : brouillon") {
            Clicks.field(w, 0, "Penser au rapport")
            Clicks.check(Clicks.until { Note.shared.text == "Penser au rapport" }, "brouillon gardé dans la note rapide")
            w.close()
        }
        Note.shared.text = note
        let d = Drawer.shared
        if let w = Clicks.open("Tiroir : mini-terminal") {
            Clicks.check(Clicks.until { d.term.idle && d.term.text.contains("% ") }, "terminal prêt")
            // Le curseur est déjà dans le champ. Des guillemets droits : macOS ne doit pas les changer.
            Clicks.check((w.firstResponder as? NSTextView)?.isEditable == true, "curseur placé dans la commande")
            Clicks.type(w, "echo \"$((20+3)) -- ok\"")
            if let e = NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: w.windowNumber, context: nil, characters: "\r",
                charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36)
            {
                w.sendEvent(e)
            }
            Clicks.check(
                Clicks.until { d.term.text.contains("\n23 -- ok") }, "commande tapée dans le tiroir : \(d.term.text.suffix(120).debugDescription)")
            // Chaque affichage change tout le texte : c'est le cas le plus lourd pour la fenêtre.
            _ = Clicks.until { d.term.idle }
            d.term.send("seq 1 100000000")
            Clicks.pump(1.6)
            let a = Cost.usage.cpu, begin = Date()
            Clicks.pump(1.5)
            let part = Int((Cost.usage.cpu - a) / Date().timeIntervalSince(begin) * 100)
            Clicks.check(part < 75, "commande sans fin dans le tiroir : \(part) % d'un cœur")
            Clicks.click(w, "Arrêter la commande en cours")
            Clicks.check(Clicks.until { d.term.idle }, "commande arrêtée par le bouton")
            Clicks.click(w, "Fermer la session")
            Clicks.check(Clicks.until { !d.term.alive && Clicks.find(w, "Nouvelle session") != nil }, "session fermée")
            w.close()
        }
        alerts()
    }
    /// Un raccourci personnel identique à celui de la recherche : la page le signale, puis se calme quand on le retire.
    private static func alerts() {
        let old = CustomKeys.shared.list, k = Action.search.shortcut
        CustomKeys.shared.list = [CustomKey(name: "Essai", key: k.key, mods: k.mods, deed: "Notes")]
        if let w = Clicks.open("Raccourcis en conflit") {
            Clicks.check(
                Clicks.until {
                    Clicks.tree(w).contains { ($0.label + $0.value).contains("sert à plusieurs actions") && ($0.label + $0.value).contains("Essai") }
                }, "conflit expliqué")
            CustomKeys.shared.list = []
            Clicks.check(Clicks.until { !Clicks.tree(w).contains { ($0.label + $0.value).contains("Essai") } }, "conflit disparu")
            w.close()
        }
        CustomKeys.shared.list = [CustomKey(name: "Essai", key: k.key, mods: k.mods, deed: "Notes")]
        SettingsTab.shared.v = .keys
        let w = ToolWindow.show("Réglages d'essai", CGSize(width: 900, height: 660)) { SettingsView() }
        Clicks.check(Clicks.until { Clicks.find(w, "Conflit : ", role: "AXButton") != nil }, "triangle à côté du raccourci")
        w.close()
        CustomKeys.shared.list = old
        // Un raccourci donné au tiroir, déjà pris par le presse-papiers : le triangle est à côté de son champ, sur une autre page.
        TestsDisk.with(["o.drawer.key": "⌃⌥V"]) {
            let v = ToolWindow.show("Réglage d'essai", CGSize(width: 640, height: 260)) {
                Form { ForEach(["dock.second", "drawer.key"], id: \.self) { id in Opts.byID[id].map { OptRow(o: $0) } } }.formStyle(.grouped)
            }
            Clicks.check(Clicks.until { Clicks.find(v, "Conflit : ", role: "AXButton") != nil }, "triangle à côté du raccourci du tiroir")
            v.close()
        }
        let calm = ToolWindow.show("Réglage d'essai", CGSize(width: 640, height: 260)) {
            Form { ForEach(["dock.second", "drawer.key"], id: \.self) { id in Opts.byID[id].map { OptRow(o: $0) } } }.formStyle(.grouped)
        }
        Clicks.pump(0.6)
        Clicks.check(Clicks.find(calm, "Conflit : ", role: "AXButton") == nil, "aucun triangle sans conflit")
        calm.close()
    }
}
#endif
