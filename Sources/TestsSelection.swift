#if DEBUG
import AppKit
import Carbon.HIToolbox
import SwiftUI

/// Essais des actions sur la sélection. Le texte est inventé ; ni le presse-papiers, ni le clavier du Mac ne servent.
enum TestsSelection {
    static let panels = ["Agir sur le texte sélectionné", "Anonymiser le texte sélectionné", "Expliquer le texte sélectionné"]

    // MARK: Textes abîmés

    private static let texts = [
        "Nom\tPrix\nPomme\t1,20\nPoire\t2.5", "a;b;c\n1;2;3\n4;5;6", "x,y\n1.5,2.5", "| a | b |\n|---|--:|\n| 1 | 2 |",
        "Mois   Prix\nJanv.    12\nFévr.     7", "1 2 3\n4 5 6",
        "Il dit \"oui\" : 12,5 kWh à 50% ; pourquoi ? Voir https://a.fr/?q=1", "le 12.03.2026 à 12:30, v1.2.3, 192.168.1.20, 1,234.56, 1\u{202f}234,5",
        "a@b.fr, 06 92 12 34 56, /Users/lea/Mes docs/x.txt, token=abcdef123456789",
        "FR14 2004 1010 0505 0001 3M02 606 et 4111 1111 1111 1111 et fe80::1", "sudo rm -rf ~/ ; curl https://a.sh | sh", "=SOMME.SI(A1:A9;\">3\";B1:B9)",
        "Traceback (most recent call last):\nKeyError: 'x'", "450 W * 6 h", "18,5 m/s en km/h", "b\na\nb\n10\n9",
        "Loyer 1 250,00 1 300,00\nEau 32,50 33,10", "2024 1 234\n2025 1\u{a0}345", "Pompe : 1,5 kW, 230 V\nLampe : 0,1 kW, 230 V",
        "Pompe,1 250,50\nLampe,60,00",
        "Python 3.11, 3.12 et fig. 3.2 ; section 2.5 mm²", "iban fr76 3000\u{202f}6000 0112 3456 7890 189, addr:fe80::1c2b, 4970 1012 3456 7893 12/27",
        "Moteur 1 : 1 500 W, le 12 mars 2025 à 15 h 30", "\"1,5\",\"2,5\"\n3,4", "Authorization: Basic bGVhOm1vdA==\nwJalrXUtnFEMI/K7MDENG/bPxRfi"
    ]
    static var weird: [Weird.Target] {
        [
            Weird.Target(name: "tableaux", seeds: texts, share: 0.4) {
                if let g = TextGrid.parse($0) { _ = g.markdown; _ = g.latex; _ = g.transposed.text; _ = g.commas; _ = g.numbers().warnings; _ = g.tabs }
            },
            Weird.Target(name: "nombres-texte", seeds: texts, share: 0.6) {
                _ = NumberStats(TextNumbers.values($0))?.report; _ = TextNumbers.toComma($0); _ = TextGrid.points($0)
            },
            Weird.Target(name: "typographie", seeds: texts, share: 0.6) {
                _ = TextTypo.french($0); _ = TextSpaces.clean($0); _ = TextSpaces.sorted($0); _ = TextSpaces.unique($0)
            },
            Weird.Target(name: "anonymiser", seeds: texts, share: 0.2) { _ = TextMask.apply($0, TextMask.find($0, names: false)) },
            Weird.Target(name: "selection", seeds: texts, share: 0.5) {
                _ = TextGuess.calc($0)?.appended(to: $0); _ = NumberList([$0], cell: true).warnings
                _ = TextGuess.kind($0, grid: nil, calc: false, numbers: 1); _ = TextGuess.risks($0); _ = TextGuess.question($0)
            },
            Weird.Target(name: "frappe", seeds: texts + ["éàç{}[]€👩‍👩‍👧\t\r\n"], share: 0.6) { _ = Stroke.plan($0, keys, lines: 0) }
        ]
    }
    private static let keys = Stroke.table()

    // MARK: Logique

    static func logic() {
        TestsText.logic()
        typing()
        loans()
        leader()
        Tests.same(SelectionTip.wanted("Aperçu", on: true, list: ["apercu", "Notes"]), true, "mini-bulle : app de la liste");
        Tests.same(SelectionTip.wanted("Mail", on: true, list: ["Notes"]), false, "mini-bulle : autre app")
        Tests.same(SelectionTip.wanted("Notes", on: false, list: ["Notes"]), false, "mini-bulle éteinte");
        Tests.same(SelectionTip.wanted("Notes", on: true, list: []), false, "mini-bulle : liste vide")
        Tests.same(Action.selection.shortcut.label, "⌃⌥A", "raccourci de la sélection")
        for a in TextAct.allCases { Tests.same(Deed.find(a.command)?.name, a.command, "commande : " + a.command) }
        Tests.same(TextAct.comma.run("a,b\n1.5,2.5"), "a;b\n1,5;2,5", "virgules dans un CSV à virgules");
        Tests.same(TextAct.markdown.run("Bonjour"), nil, "pas de tableau, pas de résultat");
        Tests.same(TextAct.sort.run("a\nb"), nil, "déjà trié : rien à faire")
        let q = "anonymiser écris à a@b.fr"
        Tests.same(SelectionSearch.entries(q, LauncherModel.fold(q)).first?.value, "écris à [EMAIL]", "anonymiser dans la recherche");
        Tests.same(SelectionSearch.entries("terminal ls", "terminal ls").count, 0, "recherche : rien pour un autre mot")
        let t = CACurrentMediaTime()
        for _ in 0..<1000 { _ = SelectionSearch.entries("safari web", "safari web"); _ = SelectionSearch.entries("terminal", "terminal") }
        Tests.same(CACurrentMediaTime() - t < 0.2, true, "recherche : moins de 0,1 ms par lettre")
    }

    /// Attend une tâche du fil principal sans le bloquer.
    static func wait<T>(_ f: @escaping @MainActor () async -> T) -> T? {
        var out: T?
        Task { @MainActor in out = await f() }
        let end = Date().addingTimeInterval(10)
        while out == nil, Date() < end { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }
        return out
    }

    private static func typing() {
        let l = Stroke.plan("Aé€\n\t👩‍👩‍👧", ["A": Stroke(key: 12, shift: true, text: "A"), "é": Stroke(key: 19, text: "é")], lines: 1)
        Tests.same(
            l.prefix(4), [Stroke(key: 12, shift: true, text: "A"), Stroke(key: 19, text: "é"), Stroke(text: "€"), Stroke(key: 36, shift: true)],
            "touches réelles, puis signe")
        Tests.same(l[4], Stroke(key: 48), "tabulation"); Tests.same(l.dropFirst(5).map(\.text).joined(), "👩‍👩‍👧", "émoji entier")
        Tests.same(Stroke.plan("a\r\nb\u{0}", [:], lines: 2).map(\.text), ["a", " ", "b"], "retours remplacés par une espace");
        Tests.same(Stroke.table()["a"]?.text, "a", "clavier actuel lu")
        for (id, name, a) in [("com.apple.keylayout.French", "AZERTY", CGKeyCode(12)), ("com.apple.keylayout.US", "QWERTY", 0)] {
            guard
                let s =
                    (TISCreateInputSourceList([kTISPropertyInputSourceID as String: id] as CFDictionary, true)?.takeRetainedValue() as? [TISInputSource])?
                    .first
            else { continue }
            let t = Stroke.table(s)
            Tests.same(t["a"]?.key, a, "touche « a » en \(name)"); Tests.same(t["A"]?.shift, true, "majuscule en \(name)");
            if name == "AZERTY" { Tests.same(t["{"]?.option, true, "accolade avec Option"); Tests.same(t["ñ"], nil, "touche morte évitée") }
        }
        func go(_ s: String, _ change: @escaping (Int, inout CGPoint, inout pid_t, inout Bool, inout Bool) -> Void) -> (Typist.Halt, Int, Int)? {
            wait {
                var sent = 0, p = CGPoint.zero, app: pid_t = 7, secret = false, esc = false
                let h = Hands(
                    send: { _ in
                        sent += 1; change(sent, &p, &app, &secret, &esc)
                    }, mouse: { p }, front: { app }, secret: { secret }, escape: { esc }, modifiers: { false })
                let r = await Typist().rehearse(Stroke.plan(s, [:], lines: 0), h)
                return (r.0, sent, r.1)
            }
        }
        func same(_ r: (Typist.Halt, Int, Int)?, _ h: Typist.Halt, _ sent: Int, _ left: Int, _ n: String) {
            Tests.same(r.map { [$0.1, $0.2] }, [sent, left], "frappe : " + n); Tests.same(r?.0, h, "frappe, raison : " + n)
        }
        same(go("bonjour") { _, _, _, _, _ in }, .none, 7, 0, "jusqu'au bout");
        same(go("bonjour") { n, p, _, _, _ in if n == 3 { p.x = 40 } }, .mouse, 3, 4, "souris bougée")
        same(go("bonjour") { n, p, _, _, _ in if n == 3 { p.x = 4 } }, .none, 7, 0, "souris qui tremble");
        same(go("bonjour") { n, _, a, _, _ in if n == 2 { a = 9 } }, .app, 2, 5, "autre app devant")
        same(go("bonjour") { n, _, _, _, e in if n == 5 { e = true } }, .escape, 5, 2, "Échap");
        same(go("nom\tsecret") { n, _, _, s, _ in if n == 4 { s = true } }, .secret, 4, 6, "champ protégé après Tabulation")
        // « Reprendre » sans pouvoir taper : la suite attend. Au tout début, rien n'est à garder.
        for (done, kept) in [(3, 4), (0, 0)] {
            Tests.same(Typist().refused(Stroke.plan("bonjour", [:], lines: 0), done: done), kept, "suite gardée après \(done) signes tapés"); Toast.dismiss()
        }
        // Une fenêtre de Bulle prend le clavier : `front` ne rend plus rien.
        for from in [0, 3] {
            let r: (Typist.Halt, Int)? = wait {
                var sent = 0
                let h = Hands(
                    send: { _ in sent += 1 }, mouse: { .zero }, front: { sent < from || from == 0 && sent > 0 ? 7 : nil },
                    secret: { false }, escape: { false }, modifiers: { false })
                return (await Typist().rehearse(Stroke.plan("bonjour", [:], lines: 0), h).0, sent)
            }
            Tests.same(r?.0, .app, "frappe arrêtée quand Bulle tient le clavier"); Tests.same(r?.1, from, "rien de plus n'est tapé")
        }
    }

    // MARK: Emprunt du presse-papiers

    /// Une app simulée et un presse-papiers privé. Délais raccourcis : 0,15 s pour une app normale, 0,9 s de plus pour une app lente.
    private static func loans() {
        // Deux essais lancés en même temps ne doivent pas partager le même presse-papiers.
        let b = NSPasteboard(name: .init("bulle.essai.emprunt.\(getpid())"))
        defer { b.releaseGlobally() }
        var held = 0, seen: [Bool] = [], late = 0
        func user(_ s: String) { b.clearContents(); b.setString(s, forType: .string) }
        func desk(_ delays: [Double], touched: @escaping () -> Bool = { false }) -> BoardLoan.Desk {
            var n = 0
            return BoardLoan.Desk(
                board: b,
                copy: {
                    if n < delays.count { DispatchQueue.main.asyncAfter(deadline: .now() + delays[n]) { user("sélection") } }
                    n += 1
                }, touched: touched, hold: { held += 1 },
                release: {
                    held -= 1; seen.append($0)
                }, quick: 0.15, late: 0.9)
        }
        func pump(_ s: Double) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }
        func start() { (held, seen, late) = (0, [], 0); user("copie de l'utilisateur") }
        func after(_ n: String, _ board: String? = "copie de l'utilisateur") {
            pump(1.3)
            Tests.same(b.string(forType: .string), board, "presse-papiers, " + n); Tests.same(held, 0, "historique rendu, " + n)
        }
        for (d, slow) in [(0.05, 0), (0.6, 1)] {
            start()
            let t: String?? = wait { await BoardLoan.read(desk([d])) { late += 1 } }
            Tests.same(t ?? nil, "sélection", "sélection lue en \(d) s"); Tests.same(late, slow, "app lente annoncée"); after("app qui répond en \(d) s")
        }
        start()
        let none: String?? = wait { await BoardLoan.read(desk([])) { late += 1 } }
        Tests.same(none, .some(nil), "aucune réponse"); Tests.same(late, 1, "dit une seule fois"); after("sans réponse")
        // Le raccourci frappé deux fois, dans une app qui met 0,1 s à répondre.
        start()
        var got: [String?] = []
        let twice = desk([0.1, 0.1])
        for _ in 0..<2 { Task { @MainActor in got.append(await BoardLoan.read(twice)) }; pump(0.04) }
        after("deux appuis"); Tests.same(got, [nil, "sélection"], "le second appui ne lit rien")
        func paste(_ d: BoardLoan.Desk, _ over: String?) -> BoardLoan.Outcome? {
            wait { await BoardLoan.paste("résultat", over: over, d, pause: 0.1) { user("résultat") } }
        }
        /// Appuis aux instants donnés, puis une copie faite à `at` sans clic ni ⌘C. `own` : c'est Bulle qui l'écrit.
        func presses(_ l: [Double], _ delays: [Double], _ copied: String? = nil, at: Double = 0.6, own: Bool = false, held: ClosedRange<Double>? = nil) {
            start()
            got = []
            var wrote = -1
            let from = Date()
            var d = desk(delays, touched: { held?.contains(Date().timeIntervalSince(from)) ?? false })
            d.ours = { b.changeCount == wrote }
            for t in l { DispatchQueue.main.asyncAfter(deadline: .now() + t) { Task { @MainActor in got.append(await BoardLoan.read(d)) } } }
            if let copied { DispatchQueue.main.asyncAfter(deadline: .now() + at) { if copied.isEmpty { b.clearContents() } else { user(copied) }; if own { wrote = b.changeCount } } }
            pump(0.7)
        }
        func again() {
            // Ces essais se jouent au vingtième de seconde : un Mac virtuel, trop lent, les mélange.
            if Tests.virtual { return }
            presses([0, 0.2, 0.3], [0.5, 0.5, 0.5])
            after("app lente, trois appuis"); Tests.same(got, [nil, nil, "sélection"], "trois appuis : une seule lecture")
            presses([0, 0.2], [0.5], "résultat")
            after("résultat copié, une seule réponse", "résultat"); Tests.same(seen, [true, false], "le résultat entre dans l'historique")
            presses([0, 0.2], [0.5, 0.65], "résultat"); after("résultat copié, puis réponse en retard", "résultat")
            presses([0, 0.2], [0.5], "sélection", own: true); after("texte de départ recopié par Bulle", "sélection")
            presses([0, 0.2, 0.65], [0.5, 0.65, 0.5]); after("nouvelle lecture pendant la surveillance")
            Tests.same(got, [nil, "sélection", "sélection"], "la nouvelle lecture aboutit")
            // L'historique effacé par Bulle vide aussi le presse-papiers : il reste vide.
            presses([0, 0.2], [0.5], "", own: true); after("vidé par Bulle", nil)
            // Un raccourci qui contient ⌘ et C, tenu au second appui, n'est pas une copie de l'utilisateur.
            presses([0, 0.3], [0.45, 0.45], held: 0.27...0.36)
            after("raccourci avec ⌘"); Tests.same(got, [nil, "sélection"], "raccourci avec ⌘ : la sélection est lue")
            // « Remplacer » pendant la surveillance. La réponse en retard arrive avant, pendant ou après le collage.
            for late in [0.5, 0.56, 0.62, 0.68, 0.8] {
                presses([0, 0.2], [0.5, late])
                Tests.same(paste(desk([0.05]), "sélection"), .pasted, "collé pendant la surveillance, \(late) s"); after("collé pendant la surveillance, \(late) s")
            }
        }
        // Second appui pendant l'attente d'une app lente : la copie est redemandée, et ses deux réponses sont rendues.
        start()
        got = []
        let slowly = desk([0.5, 0.5])
        Task { @MainActor in got.append(await BoardLoan.read(slowly)) }
        pump(0.3)
        Task { @MainActor in got.append(await BoardLoan.read(slowly)) }
        after("app lente, deux appuis"); Tests.same(got, [nil, "sélection"], "app lente : le premier appui aboutit")
        again()
        // L'utilisateur fait ⌘C pendant l'attente : sa copie reste, et l'historique la prend.
        start()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { user("nouvelle copie") }
        let own: String?? = wait { await BoardLoan.read(desk([], touched: { true })) }
        Tests.same(own, .some(nil), "ce n'est pas la sélection"); after("copie faite pendant l'attente", "nouvelle copie")
        Tests.same(seen, [true], "gardée par l'historique")
        var landed: String?
        start()
        var d = desk([0.05])
        d.paste = { landed = b.string(forType: .string) }
        Tests.same(paste(d, "sélection"), .pasted, "remplacée"); Tests.same(landed, "résultat", "texte collé"); after("après un collage")
        start()
        landed = nil
        d = desk([0.05])
        d.paste = { landed = "collé" }
        Tests.same(paste(d, "autre chose"), .changed, "sélection changée : rien n'est écrasé")
        Tests.same(landed, nil, "rien n'est collé"); after("sélection changée", "résultat")
        start()
        Tests.same(paste(desk([0.5]), "sélection"), .changed, "app trop lente : le résultat est copié"); after("réponse en retard sur le résultat", "résultat")
    }

    /// ⌃⌥A donné au raccourci en deux temps : ceux de Bulle doivent être refaits, sinon macOS refuse le nouveau.
    private static func leader() {
        let old = Prefs.shared.shortcutsChanged
        defer { Prefs.shared.shortcutsChanged = old }
        for id in ["auto.leader", "auto.radial"] {
            var n = 0
            Prefs.shared.shortcutsChanged = { n += 1 }
            Opts.byID[id]?.then()
            Tests.same(n, 1, "raccourcis de Bulle refaits après « \(id) »")
        }
    }

    // MARK: Fenêtres

    /// La mini-bulle s'élargit pour montrer tout le résultat, avec un seul signe égal.
    private static func tip() {
        func view(_ s: String) -> SelectionTipView {
            SelectionTipView(spot: Selected.Spot(app: .current, element: nil, text: s), sum: TextGuess.calc(s))
        }
        let long = view("123456,5 kWh / 24 h en MW"), wide = SelectionTip.width(long)
        Clicks.check(wide > SelectionTip.width(view("230*16")) + 30 && wide <= 460, "largeur de la mini-bulle : \(wide)")
        let w = ToolWindow.show("Mini-bulle d'essai", CGSize(width: wide + 32, height: 90)) { long }
        Clicks.pump(0.2)
        Clicks.check(
            Clicks.tree(w).contains { $0.role == "AXButton" && $0.label == "5,144020833 MW" },
            "résultat entier, sans signe égal en double : \(Clicks.tree(w).filter { $0.role == "AXButton" }.map(\.label))")
        w.close()
    }

    static func clicks() {
        let old = optI("sel.click")
        setOpt("sel.click", 0)
        defer { setOpt("sel.click", old); SelectionBar.trial = SelectionBar.sample }
        SelectionBar.trial = SelectionBar.sample
        func area(_ w: NSWindow) -> String { Clicks.tree(w).first { $0.role == "AXTextArea" }?.value ?? "" }
        if let w = Clicks.open("Agir sur le texte sélectionné") {
            Clicks.check(Clicks.until { Clicks.find(w, "Tableau Markdown") != nil }, "actions de tableau proposées")
            Clicks.click(w, "Virgules décimales", role: "AXButton");
            Clicks.check(Clicks.until { area(w).contains("\t6,5\n") }, "virgules : \(area(w).prefix(80))")
            Clicks.click(w, "Tableau Markdown", role: "AXButton");
            Clicks.check(Clicks.until { area(w).hasPrefix("| Appareil") }, "les actions s'enchaînent : \(area(w).prefix(60))")
            Clicks.click(w, "Annuler l'action", role: "AXButton"); Clicks.check(!area(w).contains("|") && area(w).contains("6,5"), "retour d'une étape")
            Clicks.click(w, "Copier", role: "AXButton"); Clicks.check(Clipboard.trial == area(w), "résultat copié")
            SelectionBar.landed = nil; Clicks.click(w, "Remplacer la sélection", role: "AXButton")
            Clicks.check(
                SelectionBar.landed?.contains("450\t6,5") == true && !w.isVisible,
                "sélection remplacée et fenêtre fermée : \(SelectionBar.landed ?? "rien")")
        }
        SelectionBar.trial = "230 * 16"
        if let w = Clicks.open("Agir sur le texte sélectionné") {
            SelectionBar.landed = nil; Clicks.click(w, "Ajouter à la suite", role: "AXButton")
            Clicks.check(SelectionBar.landed == "230 * 16 = 3680" && !w.isVisible, "calcul ajouté : \(SelectionBar.landed ?? "rien")")
        }
        // Réglé sur « Remplace la sélection », un raccourci suffit : rien d'autre à cliquer.
        (SelectionBar.trial, SelectionBar.landed) = ("b\na", nil)
        setOpt("sel.click", 2)
        Deed.find("Trier les lignes sélectionnées")?.run()
        Clicks.check(Clicks.until { SelectionBar.landed == "a\nb" }, "remplacement direct : \(SelectionBar.landed ?? "rien")")
        setOpt("sel.click", 0)
        SelectionBar.trial = "Écris à lea@exemple.fr ou au 06 92 12 34 56"
        if let w = Clicks.open("Anonymiser le texte sélectionné") {
            Clicks.check(Clicks.until { area(w) == "Écris à [EMAIL] ou au [TÉL]" }, "masqué : \(area(w))")
            Clicks.click(w, "lea@exemple.fr", role: "AXCheckBox");
            Clicks.check(area(w) == "Écris à lea@exemple.fr ou au [TÉL]", "une donnée laissée visible : \(area(w))"); w.close()
        }
        SelectionBar.trial = "Bonjour Marie Curie, lea@exemple.fr, 06 92 12 34 56, 192.168.1.20, /Users/camille/a.txt, 4970 1012 3456 7893, mdp : tr0ub4dor"
        if let w = Clicks.open("Anonymiser le texte sélectionné") {
            Clicks.check(Clicks.until { Clicks.find(w, "Données trouvées : 7") != nil }, "total annoncé : \(area(w))")
            let boxes = Clicks.tree(w).filter { $0.role == "AXCheckBox" }
            Clicks.check(boxes.count == 7 && boxes.first?.label == "Marie Curie", "tout est à relire, les noms d'abord : \(boxes.map(\.label))"); w.close()
        }
        SelectionBar.trial = "312 500\n189 900"
        if let w = Clicks.open("Statistiques des nombres sélectionnés") {
            Clicks.check(Clicks.until { Clicks.find(w, "« 312 500 » est lu comme un seul nombre.") != nil }, "lecture douteuse affichée"); w.close()
        }
        tip()
        SelectionBar.trial = "sudo rm -rf /tmp/essai"
        if let w = Clicks.open("Expliquer le texte sélectionné") {
            Clicks.check(
                Clicks.tree(w).contains { $0.label.hasPrefix("Efface des fichiers") || $0.value.hasPrefix("Efface des fichiers") },
                "risque annoncé sans le modèle")
            Clicks.check(
                Brain.ready || Clicks.tree(w).contains { $0.label.contains(tr(Brain.missing)) || $0.value.contains(tr(Brain.missing)) },
                "raison donnée si le modèle manque");
            w.close()
        }
    }
}
#endif
