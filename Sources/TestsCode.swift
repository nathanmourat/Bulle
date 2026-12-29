#if DEBUG
import AppKit
import SwiftUI

/// Essais des outils de code : conversions, ports, expressions régulières. Le disque, Git et le suivi sont dans TestsDisk.
enum TestsCode {
    static let panels = [
        "JSON et CSV", "Testeur d'expressions régulières", "Empreinte d'un fichier", "Qui utilise ce fichier ou ce disque…", "Carte de l'espace disque",
        "Nettoyer les dossiers de compilation", "Suivre un programme"
    ]
    static func logic() {
        Tests.same(try? CodeCSV.read(CodeCSV.write([["a\"\u{301}b", "c"]], sep: ";"), sep: ";"), [["a\"\u{301}b", "c"]], "CSV : guillemet suivi d'un accent isolé")
        json()
        tables()
        texts()
        search()
        regex()
        programs()
        TestsDisk.logic()
        TestsGuards.logic()
        TestsFinding.logic()
    }
    static func clicks() {
        convert()
        tester()
        hash()
        TestsDisk.clicks()
    }

    /// Fait vivre la boucle principale jusqu'à ce que ce soit vrai, `s` secondes au plus.
    static func until(_ s: Double = 6, _ ok: () -> Bool) -> Bool {
        let end = Date().addingTimeInterval(s)
        while Date() < end { if ok() { return true }; RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
        return ok()
    }
    /// Dossier jetable, effacé à la fin.
    static func folder(_ f: (URL) throws -> Void) {
        let raw = FileManager.default.temporaryDirectory.appending(path: "bulle-code-\(UUID().uuidString)")
        do {
            try FileManager.default.createDirectory(at: raw, withIntermediateDirectories: true)
            // Le vrai chemin : /var est un lien vers /private/var.
            let real =
                realpath(raw.path, nil).map { p in
                    defer { free(p) }; return String(cString: p)
                } ?? raw.path
            try f(URL(fileURLWithPath: real))
        } catch { Tests.same("\(error)", "", "dossier d'essai") }
        try? FileManager.default.removeItem(at: raw)
    }

    // MARK: Calculs

    /// Textes attendus écrits par json.dumps(indent=2, ensure_ascii=False) de Python.
    private static func json() {
        let same = Tests.same as (String?, String?, String) -> Void
        let src =
            #"{"id": 9007199254740993, "nom": "Énergie \u00e9 \ud83d\ude00", "prix": 1.50, "ok": true, "rien": null, "liste": [1, [], {}], "sous": {"a": "x\ty"}}"#
        let want = """
            {
              "id": 9007199254740993,
              "nom": "Énergie é 😀",
              "prix": 1.50,
              "ok": true,
              "rien": null,
              "liste": [
                1,
                [],
                {}
              ],
              "sous": {
                "a": "x\\ty"
              }
            }
            """
        same(try? JSONValue.read(src).written(), want, "JSON mis en forme, grand entier et 1.50 intacts")
        same(
            try? JSONValue.read(want).written(compact: true),
            #"{"id":9007199254740993,"nom":"Énergie é 😀","prix":1.50,"ok":true,"rien":null,"liste":[1,[],{}],"sous":{"a":"x\ty"}}"#, "JSON compact")
        same(try? JSONValue.read("\u{feff} [ ] ").written(), "[]", "marque de début et espaces")
        same(try? JSONValue.read(#""\ud83d""#).written(), "\"\u{fffd}\"", "moitié d'émoji")
        same(try? JSONValue.read(#""\u0001\b\/""#).written(), #""\u0001\u0008/""#, "caractères invisibles toujours écrits en code")
        func wrong(_ s: String) -> String { do { _ = try JSONValue.read(s); return "accepté" } catch { return (error as? JSONError)?.said ?? "?" } }
        same(
            wrong("{\"a\": 1,\n \"é\": 2 \"b\": 3}"), "Ligne 2, colonne 9 : il manque une virgule ou une accolade fermante",
            "place de l'erreur, accents comptés une fois")
        same(wrong("[1, 2,]"), "Ligne 1, colonne 7 : une virgule de trop avant le crochet", "virgule de trop")
        same(wrong("{'a': 1}"), "Ligne 1, colonne 2 : une clé s'écrit entre guillemets doubles", "guillemets simples")
        for (s, n) in [
            ("[01]", "zéro devant"), ("[1.]", "point sans suite"), ("[+1]", "signe plus"), ("[NaN]", "NaN"), ("\"a", "guillemet ouvert"),
            ("[1] 2", "texte en trop"), ("", "vide"), ("\"a\nb\"", "retour à la ligne"), ("[1", "crochet ouvert"), (#""\u12G4""#, "échappement faux")
        ] {
            Tests.same(wrong(s) == "accepté", false, "JSON refusé : " + n)
        }
        Tests.same(wrong(String(repeating: "[", count: 100_000)).contains("200 niveaux"), true, "trop de niveaux")
        Tests.same(wrong(String(repeating: "[", count: 199) + String(repeating: "]", count: 199)), "accepté", "199 niveaux acceptés")
        // Cent mille nombres au fond de 199 niveaux : sans limite, l'écriture en ferait 40 Mo d'espaces, et bien plus avec un texte plus long.
        let deep = String(repeating: "[", count: 199) + String(repeating: "1,", count: 110_000) + "1" + String(repeating: "]", count: 199)
        let made = JSONLab.make(deep, .pretty, ";", false)
        Tests.same([made.wrong, made.text.isEmpty], [true, true], "résultat démesuré refusé")
        Tests.same(JSONLab.make(deep, .compact, ";", false).text, deep, "le même, compact, passe")
    }

    /// Le CSV attendu vient de csv.writer(delimiter=';') de Python.
    private static func tables() {
        let rows = [["a;b", "dit \"oui\"", "deux\nlignes"], ["1", "", "é"]], text = "a;b\";\"dit \"\"oui\"\"\";\"deux\nlignes\"\n1;;é"
        Tests.same(CodeCSV.write(rows, sep: ";"), "\"" + text, "CSV écrit")
        Tests.same(try? CodeCSV.read("\"" + text), rows, "CSV relu, retour à la ligne dans une case")
        Tests.same(
            try? CodeCSV.read("\u{feff}a,b\r\n1,2\r\n\r\n3,4\r\n"), [["a", "b"], ["1", "2"], ["3", "4"]],
            "marque d'Excel, fins de ligne de Windows, ligne vide")
        Tests.same(CodeCSV.separator("prix;masse\n1,5;2,5\n3,5;4,5"), ";", "point-virgule malgré les virgules décimales")
        Tests.same(CodeCSV.separator("a,b\n\"x;y\",2\n"), ",", "séparateur entre guillemets ignoré")
        Tests.same(CodeCSV.separator("a\tb\n1,5\t2,5\n"), "\t", "tabulation")
        Tests.same((try? CodeCSV.read("a;\"b")) == nil, true, "guillemet jamais fermé refusé")
        Tests.same(try? CodeCSV.read(CodeCSV.write([["x"], [""], ["y"]], sep: ";")), [["x"], [""], ["y"]], "case seule et vide gardée")

        let j = #"[{"nom":"A","adresse":{"ville":"Saint-Denis","cp":"97400"},"notes":[1,2]},{"nom":"B","n":12345678901234567890,"x":1.5}]"#
        let t = try? JSONTable.rows(JSONValue.read(j))
        Tests.same(
            t,
            [
                ["nom", "adresse.ville", "adresse.cp", "notes", "n", "x"], ["A", "Saint-Denis", "97400", "[1,2]", "", ""],
                ["B", "", "", "", "12345678901234567890", "1.5"]
            ], "JSON en tableau")
        Tests.same((try? JSONTable.rows(JSONValue.read("[{\"x\":1.5}]"), comma: true))?.last, ["1,5"], "nombre à virgule")
        Tests.same(try? JSONTable.rows(JSONValue.read("[[1,2],[3,4]]")), [["1", "2"], ["3", "4"]], "liste de listes")
        for bad in ["3", "[]", "[1,{\"a\":2}]", "[{}]"] {
            Tests.same((try? JSONTable.rows(JSONValue.read(bad))) == nil, true, "tableau impossible : \(bad)")
        }
        Tests.same(
            try? JSONTable.value(CodeCSV.read("n;tel;n;\n1,5;0692123456;;vrai\n12;x;true")).written(compact: true),
            #"[{"n":"1,5","tel":"0692123456","n (2)":null,"colonne 4":"vrai"},{"n":12,"tel":"x","n (2)":true,"colonne 4":null}]"#, "CSV en JSON")
        Tests.same(try? JSONTable.value([["n"], ["1,5"]], comma: true).written(compact: true), #"[{"n":1.5}]"#, "virgule lue comme un nombre")
        // Aller et retour : rien ne se perd pour un tableau plat.
        let flat = #"[{"a":"x;y","b":2},{"a":"l1\nl2","b":-3.25e7}]"#
        Tests.same(
            try? JSONTable.value(CodeCSV.read(CodeCSV.write(JSONTable.rows(JSONValue.read(flat)), sep: ";"))).written(compact: true), flat,
            "aller et retour")
        Tests.same(JSONLab.make("[1", .pretty, ";", false).wrong, true, "erreur dite dans la fenêtre")
    }

    private static func texts() {
        // Vecteurs du RFC 4648, puis Python pour les accents.
        for (a, b) in [("f", "Zg=="), ("fo", "Zm8="), ("foobar", "Zm9vYmFy"), ("Été à 28 °C", "w4l0w6kgw6AgMjggwrBD")] {
            Tests.same(Coded.base64(a), b, "base 64 de \(a)")
            Tests.same(Coded.text(b), a, "retour de \(b)")
        }
        Tests.same(Coded.text("Zm9vYg"), "foob", "signes = oubliés"); Tests.same(Coded.text("//4="), nil, "octets qui ne sont pas du texte")
        Tests.same(Coded.bytes("__4=").map(Array.init), [255, 254], "alphabet des adresses web");
        Tests.same(Coded.text("bonjour !"), nil, "pas du base 64")
        Tests.same(Coded.web("a b&c=é/ç?"), "a%20b%26c%3D%C3%A9%2F%C3%A7%3F", "adresse web");
        Tests.same(Coded.unweb("a%20b%26c%3D%C3%A9"), "a b&c=é", "adresse décodée")
        Tests.same(Coded.unweb("100 %"), nil, "pourcentage seul"); Tests.same(Coded.unweb("%E9"), nil, "codage abîmé")

        // Dates calculées avec le module datetime de Python.
        for (s, unit) in [("1798400000", UnixStamp.Unit.seconds), ("1798400000000", .milli), ("1798400000000000", .micro), ("1798400000000000000", .nano)] {
            let r = UnixStamp.read(s)
            Tests.same(r.map { UnixStamp.utc($0.date) }, "2026-12-27T19:33:20Z", "ts \(s)"); Tests.same(r?.unit, unit, "unité de \(s)")
        }
        Tests.same(UnixStamp.read("0").map { UnixStamp.utc($0.date) }, "1970-01-01T00:00:00Z", "ts 0");
        Tests.same(UnixStamp.read("-1").map { UnixStamp.utc($0.date) }, "1969-12-31T23:59:59Z", "ts -1")
        Tests.same(UnixStamp.read("1798400000,5").map { UnixStamp.utc($0.date) }, "2026-12-27T19:33:20.500Z", "demi-seconde")
        // La limite entre secondes et millisecondes : 11 chiffres, puis 12.
        Tests.same(UnixStamp.read("99999999999").map { UnixStamp.utc($0.date) }, "5138-11-16T09:46:39Z", "onze chiffres : des secondes")
        Tests.same(UnixStamp.read("100000000000").map { UnixStamp.utc($0.date) }, "1973-03-03T09:46:40Z", "douze chiffres : des millisecondes")
        for bad in ["", "abc", "1e9", "99999999999999999999999", "--1", "1.2.3"] { Tests.same(UnixStamp.read(bad) == nil, true, "ts refusé : \(bad)") }
        let reunion = TimeZone(identifier: "Indian/Reunion")!, fr = Locale(identifier: "fr_FR")
        let said = UnixStamp.local(Date(timeIntervalSince1970: 1_798_400_000), zone: reunion, locale: fr)
        Tests.same(said.contains("dimanche 27 décembre 2026") && said.contains("23:33:20"), true, "heure locale : \(said)")
        Tests.same(UnixStamp.parse("2026-12-27 10:00", zone: reunion)?.timeIntervalSince1970, 1_798_351_200, "date en temps local")
        Tests.same(UnixStamp.parse("27/12/2026 10:00", zone: reunion)?.timeIntervalSince1970, 1_798_351_200, "date française")
        Tests.same(UnixStamp.parse("2026-07-14T12:30:00Z", zone: reunion)?.timeIntervalSince1970, 1_784_032_200, "date universelle")
        Tests.same(UnixStamp.parse("2026-02-30"), nil, "30 février refusé")
        // Valeurs du module datetime de Python, à +4 h.
        for (s, v) in [("27/12/26", 1_798_315_200.0), ("27/12/26 10:00", 1_798_351_200), ("27/12/98", 914_702_400), ("27/12/2026", 1_798_315_200)] {
            Tests.same(UnixStamp.parse(s, zone: reunion)?.timeIntervalSince1970, v, "année à deux chiffres : \(s)")
        }
        for bad in ["26-12-27", "27/12/0", "27/12/026", "31/02/26"] { Tests.same(UnixStamp.parse(bad, zone: reunion), nil, "date douteuse refusée : \(bad)") }

        // FIPS 180-2 : « abc », et un million de « a », qui traverse la limite d'un morceau de lecture… et le fichier vide.
        folder { d in
            for (n, s, h) in [
                ("abc", "abc", "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"),
                ("vide", "", "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"),
                ("long", String(repeating: "a", count: 1_000_000), "cdc76e5c9914fb9281a1c7e284d73e67f1809a48a497200e046d39ccc7112cd0")
            ] {
                let u = d.appending(path: n)
                try Data(s.utf8).write(to: u)
                Tests.same(FileOps.hash(u), h, "SHA-256 : \(n)")
            }
            Tests.same(FileOps.hash(d.appending(path: "absent")), nil, "fichier absent");
            Tests.same(FileOps.hash(d.appending(path: "long")) { false }, nil, "calcul arrêté")
        }
    }

    private static func search() {
        for (s, n) in [(":8000", 8000), ("port 3000", 3000), ("Port :22", 22), (":65535", 65535)] { Tests.same(CodePorts.wanted(s), n, "port lu : \(s)") }
        for s in [":", ":0", ":65536", ":80a", "port", "port abc", "portable", "8000", ":8 0", ":١٢"] {
            Tests.same(CodePorts.wanted(s), nil, "pas un port : \(s)")
        }
        func ids(_ s: String) -> [String] { CodeSearch.entries(s, LauncherModel.fold(s)).map(\.id) }
        func names(_ s: String) -> [String] { CodeSearch.entries(s, LauncherModel.fold(s)).map(\.name) }
        Tests.same(ids("safari") + ids("bonjour") + ids("t") + ids("base") + ids("tsar") + ids("jsonp x"), [], "rien pour une recherche ordinaire")
        Tests.same(names("base64 foobar"), ["Zm9vYmFy"], "base64 dans la recherche");
        Tests.same(names("b64 Zm9vYmFy").first, "foobar", "décodage proposé d'abord")
        Tests.same(names("ts 1798400000").last, "2026-12-27T19:33:20Z", "ts dans la recherche");
        Tests.same(names("url a%20b").first, "a b", "url décodée")
        CodeBoard.board.clearContents()
        CodeBoard.board.setString("[1, 2, 3]", forType: .string)
        Tests.same(ids("json"), ["json", "json:csv"], "copie en JSON"); Tests.same(names("json").first, "JSON valide", "JSON valide")
        CodeBoard.board.setString("{\"a\": }", forType: .string)
        Tests.same(
            CodeSearch.entries("json", "json").first?.detail, "Ligne 1, colonne 7 : valeur inconnue : un texte se met entre guillemets", "erreur montrée")
        Tests.same(
            [CodeSearch.later("base64 secret") { _ in }, CodeSearch.later("json") { _ in }, CodeSearch.later("safari") { _ in }], [true, false, false],
            "un texte à coder ne part pas vers le web")
        // Un texte en cours de frappe n'est pas une erreur ; une copie abîmée, si.
        for s in ["json {\"a\":", "json csv", "json ["] { Tests.same(names(s), ["JSON et CSV"], "pas d'erreur pendant la frappe : \(s)") }
        Tests.same(names("json"), ["Ce JSON a une erreur"], "copie abîmée dite")
        Tests.same(CodeSearch.entries("ts 27/12/26", "ts 27/12/26").first?.detail?.contains("2026"), true, "la date comprise est écrite à côté")
        CodeBoard.board.clearContents()
        let l = CodePorts.answers(3000, [])
        Tests.same(l.map(\.id), ["port"], "personne n'écoute")
        // Une recherche ordinaire ne doit rien coûter : moins de 0,1 ms demandée, même avec un long texte.
        let long = String(repeating: "mot ", count: 5000), t = CACurrentMediaTime()
        for _ in 0..<200 { _ = CodeSearch.entries("panneau photovoltaïque", "panneau photovoltaique"); _ = CodeSearch.entries(long, long) }
        Tests.same((CACurrentMediaTime() - t) / 400 < 0.0001, true, "temps par lettre : \((CACurrentMediaTime() - t) / 400 * 1e6) µs")
    }

    private static func regex() {
        let r = RegexWork.run(#"(\w+)@(?<site>\w+)\.(fr|com)(!)?"#, "", "a@b.fr, léa@exemple.com!", "$2/$1")
        Tests.same(r.found.map(\.text), ["a@b.fr", "léa@exemple.com!"], "résultats"); Tests.same(r.names, ["1", "site", "3", "4"], "nom des groupes")
        Tests.same(r.found.first?.groups, ["a", "b", "fr", nil], "groupe facultatif vide"); Tests.same(r.replaced, "b/a, exemple/léa", "remplacement")
        Tests.same(RegexWork.run("^b", "", "a\nb").found.count, 0, "^ au début du texte");
        Tests.same(RegexWork.run("^B", "mi", "a\nb").found.count, 1, "options m et i")
        Tests.same(RegexWork.run("(", "", "a").error.isEmpty, false, "parenthèse ouverte dite");
        Tests.same(RegexWork.names(#"\(([(]a)(?:b)(?<x>c)(?<=d)"#, 2), ["1", "x"], "groupes comptés")
        Tests.same(RegexWork.run("a*", "", "bab").found.count, 4, "résultats vides, comme en Python")  // re.findall('a*', 'bab') : ['', 'a', '', '']
        let t = CACurrentMediaTime(), slow = RegexWork.run("(a+)+$", "", String(repeating: "a", count: 40) + "b", limit: 0.4)
        Tests.same(CACurrentMediaTime() - t < 1.5 && slow.note == RegexWork.late, true, "retour en arrière sans fin arrêté")
        let halt = StopFlag(), before = CACurrentMediaTime()
        DispatchQueue.global().asyncAfter(deadline: .now() + 0.1) { halt.raise() }
        _ = RegexWork.run("(a+)+$", "", String(repeating: "a", count: 40) + "b", limit: 5, halt: halt)
        Tests.same(CACurrentMediaTime() - before < 1.5, true, "arrêtée par la fenêtre qui se ferme")
        let all = RegexWork.run("(?s)(?=(.*))", "", String(repeating: "é", count: 200_000))
        Tests.same(
            [all.found.count, all.found.first?.groups.first.flatMap { $0 }?.count], [RegexWork.most, 1000],
            "un groupe qui reprend tout le texte ne remplit pas la mémoire")
        let p = RegexWork.painted("xaby", RegexWork.run("(a)b", "", "xaby").found, base: .black)
        Tests.same(p.runs.map { String(p[$0.range].characters) }, ["x", "a", "b", "y"], "couleurs posées au bon endroit")
        Tests.same(String(RegexWork.painted("a👩‍👩‍👧b", RegexWork.run("b", "", "a👩‍👩‍👧b").found, base: .black).characters), "a👩‍👩‍👧b", "émoji intact")
    }

    private static func programs() {
        // Trois arguments rangés comme le noyau le fait.
        let raw: [UInt8] = [3, 0, 0, 0] + Array("/usr/bin/python3".utf8) + [0, 0, 0] + Array("python3\0calcul é.py\0-v\0PATH=/bin\0".utf8)
        Tests.same(Programs.split(raw), ["python3", "calcul é.py", "-v"], "arguments d'un programme");
        Tests.same(Programs.split([9, 0, 0, 0, 65]), [], "arguments tronqués")
        Tests.same(Follow.title(["/usr/bin/python3", "-u", "/tmp/calcul.py"], or: ""), "python3 calcul.py", "nom d'un script");
        Tests.same(Follow.title([], or: "/bin/zsh"), "zsh", "nom sans arguments")
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sleep")
        p.arguments = ["20"]
        guard (try? p.run()) != nil else { return Tests.same("", "sleep", "programme d'essai") }
        let pid = p.processIdentifier
        Tests.same(Programs.command(pid), "sleep 20", "commande complète");
        Tests.near(Programs.info(pid)?.start, Date().timeIntervalSince1970, 3, "heure de départ")
        Tests.same(Programs.untouchable(pid), nil, "mon programme peut être arrêté")
        Tests.same(Programs.untouchable(1) == nil, false, "launchd intouchable");
        Tests.same(Programs.untouchable(getpid()) == nil, false, "Bulle intouchable")
        // Refus, puis accord : le programme ne s'arrête que dans le second cas.
        let ask = CodeAsk.confirm
        let born = Programs.info(pid)?.start ?? 0
        CodeAsk.confirm = { _, _, _ in false }
        Programs.stop(pid, "sleep", "", start: born)
        Tests.same(p.isRunning, true, "refus respecté")
        CodeAsk.confirm = { _, _, _ in true }
        Programs.stop(pid, "sleep", "", start: born)
        Tests.same(until { !p.isRunning }, true, "arrêté proprement");
        Tests.same(p.terminationReason == .uncaughtSignal && p.terminationStatus == SIGTERM, true, "par SIGTERM")
        CodeAsk.confirm = ask

        let s =
            "p12\nczsh\nLmoi\nfcwd\nn/Volumes/Clé USB\nf3\nn/Volumes/Clé USB/a.txt\nf4\nn/Volumes/Clé USB2/b\np13\ncpython3\\x2e12\nLmoi\nftxt\nn/usr/bin/python3\nf5\nn/System/Volumes/Data/Volumes/Clé USB/b\\xc3\\xa9\n"
        let l = Holder.parse(s, under: "/Volumes/Clé USB/")
        Tests.same(l.map(\.name), ["python3.12", "zsh"], "programmes qui tiennent un disque");
        Tests.same(l.map(\.inside), [false, true], "dossier de travail reconnu")
        Tests.same(
            l.map(\.files), [["/Volumes/Clé USB/bé"], ["/Volumes/Clé USB", "/Volumes/Clé USB/a.txt"]], "fichiers tenus, disque au nom voisin écarté")
    }

    // MARK: Textes abîmés

    static var weird: [Weird.Target] {
        let js = [#"{"a":[1,2.5e3,{"b":null}],"é":"\u00e9\ud83d\ude00\n"}"#, "[]", "[{\"a\":1},{\"b\":{\"c\":2}}]", "\"x\"", "-0.5", "[[1,2],[3]]"]
        return [
            Weird.Target(name: "codejson", seeds: js, share: 0.5) { s in
                guard let v = try? JSONValue.read(s) else { return }
                // Écrit puis relu, un JSON accepté doit être le même.
                guard (try? JSONValue.read(v.written())) == v, (try? JSONValue.read(v.written(compact: true))) == v else {
                    fatalError("JSON changé par son écriture")
                }
                if let rows = try? JSONTable.rows(v) { _ = CodeCSV.write(rows, sep: ";") }
            },
            Weird.Target(name: "codecsv", seeds: ["a;b;c\n1;\"2;3\";\n", "a,b\r\n\"x\"\"y\",2\r\n", "n\t1,5\n", "\"a\nb\";c"], share: 0.4) { s in
                guard let r = try? CodeCSV.read(s, sep: ";") else { return }
                guard (try? CodeCSV.read(CodeCSV.write(r, sep: ";"), sep: ";")) == r else { fatalError("CSV changé par son écriture") }
                _ = try? JSONTable.value(CodeCSV.read(s)).written()
            },
            Weird.Target(
                name: "codedates", seeds: ["1798400000", "1798400000123", "-1", "2026-12-27 10:00", "27/12/2026", "2026-12-27T10:00:00Z"], share: 0.3
            ) { s in
                if let r = UnixStamp.read(s) { _ = UnixStamp.utc(r.date); _ = UnixStamp.local(r.date) }
                // Une année à deux ou trois chiffres ne doit jamais devenir l'an 26.
                if let d = UnixStamp.parse(s), d.timeIntervalSince1970 < -30_700_000_000 { fatalError("date de l'Antiquité") }
            },
            Weird.Target(name: "codebase64", seeds: ["Zm9vYmFy", "a%20b%C3%A9", "https://a.fr/?q=é", "__4="]) { s in
                guard Coded.text(Coded.base64(s)) == s || Coded.text(Coded.base64(s)) == nil else { fatalError("base 64 infidèle") }
                _ = Coded.text(s); _ = Coded.unweb(Coded.web(s)); _ = Coded.unweb(s)
            },
            Weird.Target(name: "coderegex", seeds: ["(a+)+$", #"(\w+)@(?<nom>\w+)"#, "[a-z]{2,5}", "^(a|b)*?c$", #"\bmot\b"#, "(?i)x|y"], share: 0.1) {
                s in
                let r = RegexWork.run(s, "im", "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaab mot@nom\nabc 👩‍👩‍👧 é", "$1$2$9\\", limit: 0.15)
                _ = RegexWork.painted("aaaaaaaaaaaaaaaaaaaaaaaaaaaaaab mot@nom\nabc 👩‍👩‍👧 é", r.found, base: .black)
            },
            Weird.Target(
                name: "coderecherche",
                seeds: [
                    ":8000", "port 3000", "ts 1798400000", "ts 2026-12-27", "base64 abc", "url a b", "json {\"a\":1}", "sha256 /etc/hosts", "regex a+",
                    "csv", "espace disque", "l'écran d'été"
                ], share: 0.3
            ) { s in
                _ = CodeSearch.entries(s, LauncherModel.fold(s))
                _ = Command.matching(LauncherModel.fold(s))
                _ = SearchMore.secret(s)
            },
            Weird.Target(
                name: "codeprogrammes",
                seeds: [
                    "p12\ncnode\nLmoi\nfcwd\nn/tmp/a\nf3\nn/tmp/b\\xc3\\xa9\n", "\u{3}\u{0}\u{0}\u{0}/bin/sh\u{0}\u{0}sh\u{0}-c\u{0}", "main\nessai/x\n",
                    "error: The following untracked working tree files would be overwritten by checkout:\n\t.env\nAborting\n"
                ], share: 0.5
            ) { s in
                _ = Holder.parse(s, under: "/tmp"); _ = Programs.split(Array(s.utf8)); _ = Branches.parse(s)
                _ = Branches.refusal(s, mixed: s.utf8.count % 2)
                _ = BuildCleaner.cited("/tmp/a", BuildCleaner.packed(s.components(separatedBy: "\n")))
            }
        ]
    }

    // MARK: Clics

    private static func convert() {
        CodeBoard.board.clearContents()
        guard let w = Clicks.open("JSON et CSV") else { return }
        Clicks.field(w, 0, #"[{"a":1,"b":"x"},{"a":2,"b":"y"}]"#)
        Clicks.check(
            Clicks.until { Clicks.tree(w).contains { $0.value.contains("JSON valide") } },
            "JSON reconnu valide : \(Clicks.tree(w).map(\.value).filter { !$0.isEmpty }.prefix(8))")
        Clicks.click(w, "JSON vers CSV")
        Clicks.check(Clicks.until { Clicks.tree(w).contains { $0.value.contains("a;b\n1;x\n2;y") } }, "tableau CSV montré")
        Clicks.click(w, "Vider", role: "AXButton")
        Clicks.check(Clicks.until { Clicks.tree(w).contains { $0.value.contains("Colle un texte") } }, "texte vidé")
        w.close()
    }
    private static func tester() {
        guard let w = Clicks.open("Testeur d'expressions régulières") else { return }
        Clicks.field(w, 0, "\"(\\d+) W\"")
        Clicks.field(w, 1, "\"450 W\" puis \"60 w\"")
        Clicks.check(
            Clicks.until { Clicks.tree(w).contains { $0.value == "Résultats : 1" } },
            "un résultat : \(Clicks.tree(w).map(\.value).filter { !$0.isEmpty }.prefix(8))")
        Clicks.click(w, "Ignorer les majuscules")
        Clicks.check(Clicks.until { Clicks.tree(w).contains { $0.value == "Résultats : 2" } }, "deux résultats sans majuscules")
        w.close()
    }
    private static func hash() {
        folder { d in
            let u = d.appending(path: "abc.txt")
            try Data("abc".utf8).write(to: u)
            HashLab.show(u)
            Clicks.pump(0.4)
            guard let w = NSApp.windows.first(where: { $0.title == "Empreinte d'un fichier" && $0.isVisible }) else {
                return Clicks.check(false, "fenêtre de l'empreinte")
            }
            Clicks.check(Clicks.until { Clicks.find(w, "ba7816bf") != nil }, "empreinte montrée")
            Clicks.field(w, 0, " BA7816BF8F01CFEA414140DE5DAE2223B00361A396177A9CB410FF61F20015AD ")
            Clicks.check(Clicks.until { Clicks.find(w, "Les empreintes sont identiques.") != nil }, "empreintes comparées")
            w.close()
        }
    }
}
#endif
