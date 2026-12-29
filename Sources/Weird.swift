#if DEBUG
import AppKit
import CryptoKit

/// Bulle --bizarre <cible> <graine> <nombre> <journal> : envoie des textes abîmés à une fonction qui lit du texte.
/// Un plantage laisse le texte fautif dans le journal ; plus de 5 s sur un seul texte arrête l'essai (SIGALRM).
enum Weird {
    struct Target { let name: String; let seeds: [String]; var share = 1.0; let run: (String) -> Void }

    private static let numbers = ["0", "-1", "00", "1e308", "1e-308", "1e400", "-1e400", "9223372036854775807", "9223372036854775808", "99999999999999999999999", "-9223372036854775808", "0,0", "1.2.3", "inf", "nan", "١٢", "½", "²", "0x", "1e", "e9"]
    private static let bits = ["", " ", "\n", "\t", "(", ")", "((((((((", "[", "]", "{", "}", "\"", "\\", "/", "%", "^", "=", "±", ";", ":", ",", ".", "-", "+", "*", "√", "é", "œ", "👩‍👩‍👧", "🇫🇷", "\u{202e}", "\u{0}", "\u{301}", "ß", "İ", "<", ">", "&", "|", "#", "'", "’", "«", "\r\n", " en ", " ; ", "=x", "^-1"]

    struct Dice: RandomNumberGenerator {
        var s: UInt64
        mutating func next() -> UInt64 { s &+= 0x9E37_79B9_7F4A_7C15; var z = s; z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9; z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB; return z ^ (z >> 31) }
    }
    static func damage(_ s: String, _ all: [String], _ g: inout Dice) -> String {
        var c = Array(s)
        for _ in 0..<Int.random(in: 0...4, using: &g) {
            let i = c.isEmpty ? 0 : Int.random(in: 0...c.count, using: &g)
            switch Int.random(in: 0..<9, using: &g) {
            case 0, 1:      // un nombre extrême à la place d'un nombre
                if let a = c.indices.filter({ c[$0].isNumber }).randomElement(using: &g) { var b = a; while b < c.count, c[b].isNumber { b += 1 }; c.replaceSubrange(a..<b, with: Array(numbers.randomElement(using: &g)!)) }
            case 2: c.insert(contentsOf: Array(bits.randomElement(using: &g)!), at: i)
            case 3: c.insert(contentsOf: Array(numbers.randomElement(using: &g)!), at: i)
            case 4: if !c.isEmpty { c.remove(at: min(i, c.count - 1)) }
            case 5: c = Array(c.prefix(i))
            case 6: c = Array(c.suffix(i))
            case 7: let o = Array(all.randomElement(using: &g)!); c = Array(c.prefix(i)) + o.suffix(Int.random(in: 0...o.count, using: &g))
            default: let part = Array(c.prefix(i).suffix(6)); if !part.isEmpty, c.count < 4000 { c.insert(contentsOf: Array(repeating: part, count: Int.random(in: 1...60, using: &g)).joined(), at: i) }
            }
        }
        return String(c)
    }

    static func run(_ a: [String]) -> Never {
        let list = targets
        guard a.count >= 4, let t = list.first(where: { $0.name == a[0] }), let seed = UInt64(a[1]), let count = Int(a[2]) else { print(list.map(\.name).joined(separator: "\n")); exit(0) }
        setbuf(stdout, nil)
        let f = open(a[3], O_CREAT | O_RDWR | O_TRUNC, 0o600)
        var g = Dice(s: seed), slow = (0.0, "")
        for k in 0..<max(1, Int(Double(count) * t.share)) {
            let s = k < t.seeds.count ? t.seeds[k] : damage(t.seeds.randomElement(using: &g)!, t.seeds, &g), d = Array(s.utf8)
            ftruncate(f, 0); _ = d.withUnsafeBytes { pwrite(f, $0.baseAddress, d.count, 0) }
            alarm(5); let at = Date()
            autoreleasepool { t.run(s) }
            let dt = Date().timeIntervalSince(at); if dt > slow.0 { slow = (dt, s) }
        }
        alarm(0)
        if slow.0 > 0.25 { print("LENT \(t.name) : \(Int(slow.0 * 1000)) ms pour \(slow.1.debugDescription.prefix(200)) (\(slow.1.count) signes)") }
        exit(0)
    }

    /// Bulle --vitesse : temps médian de ce qui se recalcule à chaque lettre tapée.
    static func speed() -> Never {
        for q in ["2+3*4", "5 kWh en MJ", "x^3-2x+1 = 0", "x^2-3x+2 = 0", "integrale sin(x) de 0 a pi", "x+y=3 ; x-y=1", "safari"] {
            let t = (0..<15).map { _ in let a = DispatchTime.now(); autoreleasepool { _ = Calc.answer(q); _ = Science.answers(q) }; return Double(DispatchTime.now().uptimeNanoseconds - a.uptimeNanoseconds) / 1e6 }.sorted()
            print(q.padding(toLength: 30, withPad: " ", startingAt: 0) + String(format: "%9.3f ms", t[7]))
        }
        let a = DispatchTime.now(); if let f = Science.function("sin(x)/x") { _ = Plot.points(f, -10, 10) }; print("courbe sin(x)/x".padding(toLength: 30, withPad: " ", startingAt: 0) + String(format: "%9.3f ms", Double(DispatchTime.now().uptimeNanoseconds - a.uptimeNanoseconds) / 1e6))
        let b = DispatchTime.now(); for i in 0..<1000 { _ = Fmt.n(Double(i) * 1.37) }; print("un nombre affiché".padding(toLength: 30, withPad: " ", startingAt: 0) + String(format: "%9.3f ms", Double(DispatchTime.now().uptimeNanoseconds - b.uptimeNanoseconds) / 1e9))
        exit(0)
    }

    private static let text = "Rapport n° 12 du 3 mars : voir https://exemple.fr/a?utm_source=x&b=1, 0692 12 34 56, 10.1000/xyz123.\n- un point\n- deux\n1) trois\nNom\tPrix\nPomme\t1,20"
    private static let calcs = ["2+3*4", "5 kWh en MJ", "sqrt(16)", "1e3/2", "a = 5", "100 $ en €", "√√16", "2^3^2", "12 % de 80", "100 + 20 %", "de 50 à 75", "100 HT", "pret 200000 sur 20 ans a 3,5 %", "moyenne 1 2 3", "marron noir rouge or",
        "parallele 10k 4k7", "fc R=10k C=100nF", "ohm U=12 R=4", "cable 32 A 25 m 3 %", "tri U=400 I=10 cos=0,8", "chauffage 10 kW dt 20", "rendement 90 % 95 % 1 kW", "carnot 500 20", "eau 20 °C", "reynolds v=1 D=0,05", "co2 100 kWh gaz", "masse molaire Ca(OH)2·2H2O",
        "3 dB", "0xFF en bin", "5 << 3", "8h30 + 1h45", "heure tokyo", "14h30 paris en tokyo", "du 1/1/2026 au 31/12/2026", "dans 3 semaines", "12,5 ± 0,3 * 2", "derivee x^2 en 3", "integrale sin(x) de 0 a pi", "x^2-3x+2 = 0", "x+y=3 ; x-y=1", "det [1 2; 3 4]",
        "inv [1 2; 3 4]", "[1 2; 3 4] * [1; 2]", "(1+2i)*(3-i)", "ecart 10 C en F", "5 m^2 * 3 kg / 2 s^3", "3 kWh / 2 h en W", "tracer sin(x)/x de -10 a 10", "solaire 3 kWc Marseille", "latex (a+b)/2", "étapes 2*(3+4)", "12 min pâtes", "1h30 révisions", "minuteur 5"]
    private static let days = ["demain", "vendredi 17h dentiste", "Rapport vendredi 17h pendant 2h30 !! #Stage", "le 12 mars 2027 de 14h à 16h30 réunion", "dans 3 jours", "dans 2 semaines", "3/4/2026 cours 8h-10h", "1er janvier", "30 min pause #Projet_X", "tâche pendant 90 min"]
    private static let xml = "<rss><cap:event>Vent violent</cap:event><cap:areaDesc>La Réunion</cap:areaDesc><cap:severity>Severe</cap:severity><cap:expires>2026-12-27T10:00:00+00:00</cap:expires><sparkle:shortVersionString>2.4.1</sparkle:shortVersionString><enclosure sparkle:shortVersionString=\"3.1\"/></rss>"
    private static let json = ["{\"tag_name\":\"v5.0\",\"body\":\"a\",\"assets\":[{\"name\":\"Bulle.zip\",\"browser_download_url\":\"https://x/y.zip\",\"size\":12}]}", "{\"formulae\":[{\"name\":\"a\",\"installed_versions\":[\"1\"],\"current_version\":\"2\"}],\"casks\":[]}",
        "{\"roots\":{\"bar\":{\"children\":[{\"type\":\"url\",\"name\":\"a\",\"url\":\"https://a.fr\"},{\"type\":\"folder\",\"children\":[]}]}}}", "[1,2,{\"a\":null}]", "{\"nom\":\"Essai\",\"blocs\":[{\"type\":\"texte\",\"valeur\":\"{cpu}\",\"taille\":12}]}"]

    static var targets: [Target] {
        first + TestsSelection.weird + TestsPDF.weird + TestsPhone.weird + TestsEnergy.weird + TestsOral.weird + TestsCode.weird + TestsAudio.weird
    }
    private static var first: [Target] {
        [
            Target(name: "calcul", seeds: calcs) { _ = Calc.answer($0) },
            Target(name: "sciences", seeds: calcs, share: 0.4) { _ = Science.answers($0) },
            Target(name: "grandeurs", seeds: calcs + ["5 m^2 * 3 kg", "sqrt(4 m^2)", "1 kWh en J", "3 N·m / 2 s"]) { _ = Quantity.evaluate($0) },
            Target(name: "matrices", seeds: ["[1 2; 3 4]", "[1]", "[1,5 2; 3 4; 5 6]", "[1 2 3; 4 5 6; 7 8 9]"]) { if let m = Science.parseMatrix($0) { _ = Science.determinant(m); _ = Science.inverse(m); _ = Science.product(m, m) } },
            Target(name: "chimie", seeds: ["Ca(OH)2·2H2O", "C6H12O6", "[Fe(CN)6]", "Al2(SO4)3.18H2O"]) { _ = Science.molarMass($0) },
            Target(name: "incertitudes", seeds: ["12,5 ± 0,3", "1 ± 0,1 * 2 ± 0,2", "sqrt(4 ± 0,1)"]) { _ = Science.answers($0); _ = Science.propagate($0) },
            Target(name: "nombres", seeds: ["12", "0xFF", "4k7", "8h30", "90min", "R = 10k", "-3,5"]) { _ = Science.integer($0); _ = Science.prefixed($0); _ = Science.minutes($0); _ = Science.numbers($0); _ = Science.named($0, "R"); if let v = Double(fr: $0) { _ = Fmt.n(v); _ = Fmt.bytes(v); _ = Quantity.pretty(v, "W"); _ = Stopwatch.text(v) } },
            Target(name: "latex", seeds: ["(a+b)/2", "sqrt(x^2+1)", "\\frac{a}{b}", "\\int_0^1 x dx", "\\sum_{i=1}^n i^2", "\\begin{matrix}a&b\\\\c&d\\end{matrix}"]) { _ = Latex.of($0); _ = MathML.of($0); _ = MathML.looksLike($0) },
            Target(name: "courbe", seeds: ["tracer sin(x)/x de -10 à 10", "tracer 1/x", "courbe x^2 entre 0 et 5"], share: 0.1) { if let p = Plot.parse($0), let f = Science.function(p.0) { _ = Plot.points(f, p.1, p.2) } },
            Target(name: "bode", seeds: ["(s+1)/(s^2+2s+1)", "1 ; 1 2 1", "10/(1+0,1p)"]) { _ = Bode.parse($0) },
            Target(name: "minuteur", seeds: ["12 min pâtes", "1h30 révisions", "minuteur 5"]) { if let t = Countdown.parse($0) { _ = Countdown.format(Int(t.minutes * 60)) } },
            Target(name: "etapes", seeds: ["Montage 20 ; Mesures 60", "10", "a 1,5;b 2"]) { for x in TimerMore.chain($0) { _ = Countdown.format(Int((x.1 * 60).rounded(.up))) } },
            Target(name: "taches", seeds: days, share: 0.3) { _ = Todos.bars([Todo.parse($0), Todo.parse($0 + " x")], hours: 6) },
            Target(name: "phrases", seeds: days, share: 0.3) { _ = Phrase.parse($0); _ = When.day($0); _ = Assistant.when($0, $0) },
            Target(name: "heures", seeds: ["8h-12h", "22:00-6:00", "7h30", "07:30", "lun mar 8h"]) { _ = Alarm.minutes($0); _ = Hours.now([$0]) },
            Target(name: "conditions", seeds: ["batterie < 20 et wifi maison", "non (app Safari ou écran)", "heure > 8h et jour lundi", "a et (b ou non c)"]) { _ = Cond.eval($0) { _ in true }; _ = Piece3.only($0); _ = Piece3.then($0); _ = Rules.due($0, 2, 480); _ = Rules.file($0); _ = Desk.number($0) },
            Target(name: "touches", seeds: ["⌘⇧K", "cmd+shift+k", "ctrl alt F5", "⌘⌥←"]) { _ = Leader.parse($0); _ = Keystroke.parse($0) },
            Target(name: "enchainements", seeds: ["bonjour > majuscules > copier", "copie > lignes > trier", "a,b > remplacer , par ;", "texte > répéter 3"], share: 0.3) { if let p = Chain.parse($0) { _ = Chain.preview(p.from, p.steps) }; _ = Chain.entries($0) },
            Target(name: "copies", seeds: [text, "a@b.fr", "#FF8800", "{\"a\":1}", "https://exemple.fr/?utm_source=x", "let a = 1;\nfunc b() {}"], share: 0.1) {
                _ = ClipKind.of($0); _ = ClipKind.code($0); _ = ClipKind.table($0); _ = ClipKind.date($0); _ = TextTools.unwrap($0); _ = TextTools.untrack($0); _ = TextTools.title($0); _ = TextTools.count($0); _ = TextTools.diff($0, text)
            },
            Target(name: "champs", seeds: ["Bonjour {nom}, le {date}", "{date:+3j} {heure} {copie}", "{{a}} {b"]) { _ = Snippets.filled($0, ask: { $0 }) },
            Target(name: "secrets", seeds: [text, "FR76 3000 6000 0112 3456 7890 189", "4111 1111 1111 1111", "192.168.1.20"], share: 0.1) { _ = Editor.secret($0); _ = Reader.join($0.components(separatedBy: "\n")); _ = Reader.link($0); _ = Reader.number($0) },
            Target(name: "reseau", seeds: ["round-trip min/avg/max/stddev = 9.1/10.2/12.0/0.5 ms\n5 packets transmitted, 5 packets received, 0.0% packet loss", "? (192.168.1.1) at a4:3e:51:0:1:2 on en0 ifscope [ethernet]", "AA:BB:CC:DD:EE:FF", "exemple.fr"], share: 0.5) {
                _ = NetTools.valid($0); _ = NetTools.magic($0); _ = NetTools.parseArp($0); _ = NetWatch.parse($0); _ = NetTools.qr($0, $0); _ = NetTools.service($0, "en0")
            },
            Target(name: "encre", seeds: ["marker-names=black,cyan\nmarker-levels=50,20", "G 80 % · D 75 % · boîtier 40 %", "0x1234"]) { _ = Printers.parseInk($0); _ = AirPanel.parts($0) },
            Target(name: "alertes", seeds: [xml, "2.4.1", "3.0-beta2", "v10.0"], share: 0.3) { _ = Msg.warnings($0, "La Réunion"); _ = Updates.feed($0); _ = Updates.newer($0, than: "2.4"); _ = Versions.newer($0, than: "5.0"); _ = Msg.carrier($0); _ = Arrivals.airdrop($0) },
            Target(name: "donnees", seeds: json, share: 0.5) { let d = Data($0.utf8); _ = Brew.parse(d); _ = Upgrade.parse(d); _ = Made.read($0); _ = Bookmarks.read(d); _ = Prefs.unpack(d); _ = ProfileExtras.unpack(d); _ = Loose.list(d, like: Todo()); _ = Loose.one(d, like: Todo()) },
            Target(name: "octets", seeds: ["(µ/ý", "\u{8}\u{1}\u{12}\u{4}abcd", "\u{1f}\u{8b}\u{8}"], share: 0.5) { let d = Data([0x28, 0xB5, 0x2F, 0xFD]) + Data($0.utf8); _ = try? Zstd.open(d); _ = Proto.read(Data($0.utf8)); _ = Proto.text(Data($0.utf8), 1); _ = Twin.framed(d) },
            Target(name: "couleurs", seeds: ["#FF8800", "rgb(1,2,3)", "rouge", "hsl(120, 50%, 50%)", "FFF"]) { _ = Opts.rgb($0); if let c = Colors.find($0) { _ = Opts.hex(c.rgb); _ = [c.rgb.r, c.rgb.g, c.rgb.b].map { Int($0 * 255) } } },
            Target(name: "tailles", seeds: ["1920x1080", "1280 × 720", "moitié gauche", "50%"]) { _ = Shots.size($0); _ = Zones.size($0); _ = Zones.find($0) },
            Target(name: "cours", seeds: ["# Chapitre\nQuestion ? :: Réponse\nCeci est {{c1::caché}}", "a;b\nc;d", "<div>x</div><img src=\"a.png\">&#233;&amp;", "10.1000/xyz123"], share: 0.4) {
                _ = Cards.parse($0, deck: "x"); _ = Anki.cloze($0, 1, true); _ = Anki.plain($0); _ = Anki.picture($0); _ = Anki.fill($0, ["Recto": "a", "Verso": "b"]); _ = Papers.find($0); _ = Papers.words($0)
            },
            Target(name: "notes", seeds: ["- [ ] a\n- [x] b\n= 2+3\n**gras**", "Total = 12*3\nx = 4\nx*2 =", "a/b:c"]) { _ = Notebook.compute($0); _ = Notebook.toggle($0, line: 1); _ = Notebook.clean($0) },
            Target(name: "decoupe", seeds: [text, "Un. Deux ! Trois ?\n\nQuatre"], share: 0.1) { _ = Paper.cut($0); _ = Paper.best("prix pomme", Paper.cut($0)); _ = WordDiff.run($0, text); _ = Wish.parts($0); _ = Manual.parts($0); _ = Assistant.backed($0, text) },
            Target(name: "systeme", seeds: ["  123   1  12.5  3.2 /Applications/Safari.app/Contents/MacOS/Safari", "p123\ncnode\nn*:3000", "a\tb\tc\n1\t2\t3"], share: 0.5) { _ = Machine.parse($0); _ = Server.parse($0); _ = Tabs.parse($0); _ = ButtonSets.parse($0); _ = MenuWords.tip($0) },
            Target(name: "actions", seeds: ["app:Safari", "message:a ; url:https://a.fr", "attendre:3", "texte:x", "inconnu"], share: 0.1) { _ = Deed.describe($0); _ = Deed.find($0); _ = DockDeed.parts($0); _ = Made.steps($0) },
            Target(name: "fichiers", seeds: ["photo {n}.jpg", "{nom}-{n:3}", "Facture 2026"], share: 0.5) { _ = FileOps.series(["a.png", "b.txt", "c"], $0); _ = FileFilter.query($0, [], content: false); _ = SmartFolder.parts("smart:" + $0); _ = CourseFiles.name($0, course: $0, Date()) },
            Target(name: "rapprochement", seeds: ["safari", "vs code", "Réglages Système", "coeur"], share: 0.5) { let q = LauncherModel.fold($0); _ = Match.best(q, ["visual studio code", "vs code", "system settings"], "Visual Studio Code", typos: true); _ = Match.pieces(q, q); _ = Match.rank(q, LauncherModel.fold("Visual Studio Code"), "Visual Studio Code", typos: true); _ = Match.initials($0); _ = Currency.code($0); _ = Emoji.matching(q); _ = Symbols.matching(q); _ = MacPanes.matching(q) },
            Target(name: "verbes", seeds: ["manger", "finir", "être", "appeler", "s'asseoir"], share: 0.3) { if let t = Verbs.table($0) { _ = Verbs.text(t); _ = Verbs.short(t) } },
            Target(name: "recherche", seeds: calcs + days + ["conj manger", "rdv dentiste jeudi 14h30", "tache rapport demain", "raccourci a : b", "brew install a", "note x", "emoji coeur", "> ls"], share: 0.02) { _ = SearchMore.instant($0, LauncherModel.fold($0)) },
        ]
    }
}
#endif
