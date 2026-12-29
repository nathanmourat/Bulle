#if DEBUG
import AppKit
import SwiftUI

/// Essais du disque, du nettoyage, de Git et du suivi de programmes. Tout se passe dans des dossiers jetables.
enum TestsDisk {
    static func logic() {
        mosaic()
        scan()
        cleaner()
        branches()
        port()
        follow()
        script()
    }
    static func clicks() {
        map()
        clean()
        holders()
        watch()
    }
    private static func write(_ u: URL, _ bytes: Int) throws {
        try FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
        // Des octets sans régularité : le système de fichiers ne peut ni les compresser ni les laisser vides.
        try Data((0..<bytes).map { UInt8(truncatingIfNeeded: $0 &* 131 &+ $0 >> 7) }).write(to: u)
    }
    private static func run(_ path: String, _ args: [String]) -> String {
        let p = Process(), o = Pipe()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = args
        p.standardOutput = o
        p.standardError = o
        guard (try? p.run()) != nil else { return "" }
        let d = o.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return String(decoding: d, as: UTF8.self)
    }
    /// Remplace un réglage pour l'essai seulement : rien n'est écrit dans les préférences.
    static func with(_ o: [String: Any], _ f: () -> Void) {
        let d = UserDefaults.standard, old = d.volatileDomain(forName: UserDefaults.argumentDomain)
        d.setVolatileDomain(old.merging(o) { $1 }, forName: UserDefaults.argumentDomain)
        Opts.shared.forget()
        f()
        d.setVolatileDomain(old, forName: UserDefaults.argumentDomain)
        Opts.shared.forget()
    }

    // MARK: Carte

    private static func mosaic() {
        // Exemple de l'article de Bruls, Huizing et van Wijk : 6, 6, 4, 3, 2, 2, 1 dans un rectangle de 6 sur 4.
        let r = Treemap.layout([6, 6, 4, 3, 2, 2, 1], CGRect(x: 0, y: 0, width: 6, height: 4))
        func near(_ a: CGRect, _ b: CGRect) -> Bool {
            abs(a.minX - b.minX) + abs(a.minY - b.minY) + abs(a.width - b.width) + abs(a.height - b.height) < 1e-9
        }
        Tests.same(
            near(r[0], CGRect(x: 0, y: 0, width: 3, height: 2)) && near(r[1], CGRect(x: 0, y: 2, width: 3, height: 2)), true,
            "première rangée de l'article : \(r[0]) \(r[1])")
        Tests.same(near(r[2], CGRect(x: 3, y: 0, width: 12.0 / 7, height: 7.0 / 3)), true, "deuxième rangée de l'article : \(r[2])")
        // Aires proportionnelles, dans le cadre, sans chevauchement.
        let sizes = (1...40).map { 1000 / Double($0) }, box = CGRect(x: 0, y: 0, width: 800, height: 500), l = Treemap.layout(sizes, box),
            k = 400_000 / sizes.reduce(0, +)
        Tests.same(
            zip(l, sizes).allSatisfy { abs($0.width * $0.height - $1 * k) < 0.01 && box.insetBy(dx: -0.001, dy: -0.001).contains($0) }, true,
            "aires et cadre")
        var cross = 0
        for i in l.indices { for j in l.indices where j > i { let c = l[i].intersection(l[j]); if !c.isNull, c.width * c.height > 0.01 { cross += 1 } } }
        Tests.same(cross, 0, "aucun chevauchement");
        Tests.same(Treemap.layout([], box).count + Treemap.layout([0, 0], box).filter { $0 != .zero }.count, 0, "rien à dessiner")
        let four = [
            CGRect(x: 0, y: 0, width: 5, height: 5), CGRect(x: 5, y: 0, width: 5, height: 5), CGRect(x: 0, y: 5, width: 5, height: 5),
            CGRect(x: 5, y: 5, width: 5, height: 5)
        ]
        Tests.same(
            [
                Treemap.next(0, four, dx: 1, dy: 0), Treemap.next(0, four, dx: 0, dy: 1), Treemap.next(3, four, dx: -1, dy: 0),
                Treemap.next(0, four, dx: -1, dy: 0)
            ], [1, 2, 2, 0], "flèches du clavier")
    }

    private static func scan() {
        TestsCode.folder { d in
            try write(d.appending(path: "gros/film.mov"), 900_000)
            try write(d.appending(path: "gros/sous/image é.png"), 300_000)
            try write(d.appending(path: "petit.txt"), 10)
            for i in 0..<500 { try write(d.appending(path: "beaucoup/f\(i)"), 5000 + i) }
            try write(d.appending(path: "ferme/secret"), 50_000)
            // Un second nom pour le film, et un lien vers un dossier hors du parcours : ni l'un ni l'autre ne compte.
            try FileManager.default.linkItem(at: d.appending(path: "gros/film.mov"), to: d.appending(path: "copie.mov"))
            try FileManager.default.createSymbolicLink(at: d.appending(path: "ailleurs"), withDestinationURL: URL(fileURLWithPath: "/usr/share"))
            chmod(d.appending(path: "ferme").path, 0)
            defer { chmod(d.appending(path: "ferme").path, 0o755) }
            guard let r = DiskScan.run(d.path) else { return Tests.same("", "lu", "carte du disque") }
            // « du » compte pareil : blocs occupés, un lien en dur une seule fois, liens symboliques non suivis.
            let du = Int64(run("/usr/bin/du", ["-sk", d.path]).split(separator: "\n").last?.split(separator: "\t").first ?? "") ?? -1
            Tests.same(r.root.size / 1024, du, "même total que du"); Tests.same([r.denied, r.links], [1, 1], "dossier fermé et second nom comptés à part")
            Tests.same(r.root.children.first { $0.name == "ferme" }?.closed, true, "dossier fermé marqué");
            Tests.same(r.root.files, 504, "nombre de fichiers : 503 et le lien")
            let many = r.root.children.first { $0.name == "beaucoup" }
            Tests.same([many?.children.count, many.map { $0.children.count + $0.restCount }], [DiskNode.kept, 500], "les petits fichiers sont réunis")
            Tests.same(many.map { $0.size == $0.rest + $0.children.reduce(0) { $0 + $1.size } }, true, "rien de perdu en les réunissant")
            let c = DiskMap.cells(r.root, CGSize(width: 600, height: 400))
            Tests.same(c.reduce(0) { $0 + $1.size }, r.root.size, "toute la place est dessinée");
            Tests.near(c.reduce(0.0) { $0 + $1.rect.width * $1.rect.height }, 240_000, 1, "toute la surface est couverte")
            // Mémoire bornée : même total avec presque aucun dossier gardé.
            Tests.same(DiskScan.run(d.path, most: 5)?.root.size, r.root.size, "total juste même resserré")
            let halt = StopFlag()
            halt.raise()
            Tests.same(DiskScan.run(d.path, halt: halt)?.stopped, true, "parcours arrêté")
            Tests.same(DiskScan.run(d.path + "/absent") == nil, true, "dossier absent");
            Tests.same(DiskScan.run(d.appending(path: "petit.txt").path)?.root.files, 1, "un seul fichier")
        }
    }

    // MARK: Nettoyage

    /// Quatre projets, dont un suivi par Git, et des pièges.
    private static func projects(_ d: URL) throws {
        let fm = FileManager.default
        for (p, n) in [
            ("web/package.json", 5), ("web/index.js", 5), ("web/node_modules/a/index.js", 40_000), ("rust/Cargo.toml", 5),
            ("rust/target/.rustc_info.json", 5), ("rust/target/debug/app", 90_000), ("photos/build/vacances.jpg", 9000), ("photos/target/x", 9),
            ("py/calcul.py", 5), ("py/__pycache__/calcul.pyc", 2000), ("faux/__pycache__/notes.txt", 50), ("c/Makefile", 5), ("c/build/main.o", 7000),
            ("suivi/Makefile", 5), ("suivi/build/livrable.txt", 50)
        ] {
            try write(d.appending(path: p), n)
        }
        // Un lien nommé « build » vers un dossier à garder.
        try fm.createDirectory(at: d.appending(path: "lien"), withIntermediateDirectories: true)
        try write(d.appending(path: "lien/Makefile"), 5)
        try fm.createSymbolicLink(at: d.appending(path: "lien/build"), withDestinationURL: d.appending(path: "photos"))
        for (v, days) in [("vieux", 90.0), ("recent", 5.0)] {
            for f in ["main.py", "requirements.txt", ".venv/pyvenv.cfg", ".venv/bin/activate", ".venv/lib/python3.12/site-packages/x.py"] {
                try write(d.appending(path: "\(v)/\(f)"), 500)
            }
            let when = Date().addingTimeInterval(-days * 86_400).timeIntervalSince1970
            for p in try fm.subpathsOfDirectory(atPath: d.path + "/" + v).sorted(by: { $0.count > $1.count }) {
                var t = [timeval(tv_sec: Int(when), tv_usec: 0), timeval(tv_sec: Int(when), tv_usec: 0)]
                utimes(d.path + "/\(v)/" + p, &t)
            }
        }
        let g = d.path + "/suivi", me = ["-c", "user.name=Essai", "-c", "user.email=essai@exemple.fr", "-c", "commit.gpgsign=false"]
        _ = Repos.run(g, ["init", "-q", "-b", "main"])
        _ = Repos.run(g, ["add", "-f", "."])
        _ = Repos.run(g, me + ["commit", "-qm", "un"])
    }
    private static func cleaner() {
        TestsCode.folder { d in
            try projects(d)
            let l = BuildCleaner.find([d.path, d.path]), names = l.map { $0.path.replacingOccurrences(of: d.path + "/", with: "") }.sorted()
            Tests.same(names, ["c/build", "py/__pycache__", "rust/target", "vieux/.venv", "web/node_modules"], "seulement ce qu'un projet sait refaire")
            Tests.same(l.first.map { ($0.path as NSString).lastPathComponent }, "target", "le plus lourd d'abord");
            Tests.same(l.allSatisfy { $0.size > 0 }, true, "poids lus")
            Tests.near(l.first { $0.kind == ".venv" }?.active, Date().timeIntervalSince1970 - 90 * 86_400, 86_400, "dernière activité du vieux projet")
            Tests.same(BuildCleaner.watched(d.path + "/suivi/build"), true, "suivi par Git");
            Tests.same(BuildCleaner.watched(d.path + "/c/build"), false, "hors de Git")

            // Corbeille d'essai : un dossier voisin. Un dossier qui a changé entre-temps reste en place.
            let old = BuildCleaner.bin, box = d.appending(path: "corbeille")
            try FileManager.default.createDirectory(at: box, withIntermediateDirectories: true)
            BuildCleaner.bin = { u in try FileManager.default.moveItem(at: u, to: box.appending(path: UUID().uuidString)) }
            try FileManager.default.removeItem(at: d.appending(path: "c/Makefile"))
            let gone = BuildCleaner.throwAway(l.filter { ["target", "build"].contains($0.kind) })
            BuildCleaner.bin = old
            Tests.same(gone.map(\.kind), ["target"], "revérifié avant de jeter");
            Tests.same(try FileManager.default.contentsOfDirectory(atPath: box.path).count, 1, "un dossier à la corbeille")
            Tests.same(BuildCleaner.realFolder(d.path + "/rust/target"), false, "dossier parti");
            Tests.same(BuildCleaner.realFolder(d.path + "/c/build"), true, "dossier gardé")
        }
    }

    // MARK: Git, suivi, terminal

    private static func branches() {
        guard Repos.git != nil else { return }
        TestsCode.folder { d in
            let p = d.path, me = ["-c", "user.name=Essai", "-c", "user.email=essai@exemple.fr", "-c", "commit.gpgsign=false"],
                f = d.appending(path: "a.txt")
            _ = Repos.run(p, ["init", "-q", "-b", "main"])
            try Data("un".utf8).write(to: f)
            _ = Repos.run(p, ["add", "."])
            _ = Repos.run(p, me + ["commit", "-qm", "un"])
            _ = Repos.run(p, ["branch", "essai/deux"])
            Tests.same(Set(Branches.list(p)), ["main", "essai/deux"], "branches de ce Mac")
            Tests.same(Branches.change(p, to: "essai/deux"), nil, "changement de branche");
            Tests.same(Repos.state(p).branch, "essai/deux", "branche en cours")
            Tests.same(Branches.change(p, to: "absente") == nil, false, "branche absente refusée");
            Tests.same(Branches.change(p, to: "--detach") == nil, false, "option refusée")
            try Data("neuf".utf8).write(to: d.appending(path: "neuf.txt"))
            Tests.same(Branches.change(p, to: "main") == nil, false, "nouveau fichier : refus");
            try FileManager.default.removeItem(at: d.appending(path: "neuf.txt"))
            try Data("deux".utf8).write(to: f)
            Tests.same(Branches.change(p, to: "main") == nil, false, "fichier modifié : refus");
            Tests.same(Repos.state(p).branch, "essai/deux", "rien n'a bougé")
            Tests.same(try String(contentsOf: f, encoding: .utf8), "deux", "modification intacte")
        }
    }
    /// Un vrai petit serveur, trouvé par la recherche : la réponse prend la place de la ligne d'attente, en tête.
    private static func port() {
        let p = Process(), m = LauncherModel.shared
        p.executableURL = URL(fileURLWithPath: "/usr/bin/nc")
        p.arguments = ["-l", "127.0.0.1", "47619"]
        p.standardOutput = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return Tests.same("", "nc", "serveur d'essai") }
        Thread.sleep(forTimeInterval: 0.3)
        m.query = ":47619"
        Tests.same(m.results.first?.name, "Port 47619", "ligne d'attente")
        Tests.same(
            TestsCode.until { m.results.first?.name == "nc écoute sur le port 47619" }, true, "programme trouvé : \(m.results.first?.name ?? "rien")")
        Tests.same(m.results.first?.detail?.hasPrefix("PID \(p.processIdentifier) · nc -l 127.0.0.1 47619"), true, "numéro et commande")
        Tests.same(
            m.results.prefix(3).map(\.id), ["port", "portpid:\(p.processIdentifier)", "portstop:\(p.processIdentifier)"], "ouvrir, copier, arrêter")
        p.terminate()
        p.waitUntilExit()
        m.query = "port 47619"
        Tests.same(TestsCode.until { m.results.first?.name == "Personne n'écoute sur le port 47619" }, true, "port libre")
        m.query = ""
    }
    private static func follow() {
        for (s, t) in [(3.217, "3,2 s"), (42.6, "42 s"), (244, "4 min 4 s"), (3780, "1 h 03"), (90_061, "1 j 1 h"), (-5, "0,0 s"), (0.007, "0,0 s")] {
            Tests.same(Follow.lasted(s), t, "durée \(s)")
        }
        let f = Follow(), p = Process()
        var said: [String] = []
        f.tell = { said.append($0) }
        p.executableURL = URL(fileURLWithPath: "/bin/sleep")
        p.arguments = ["0.6"]
        try? p.run()
        Tests.same(f.add(p.processIdentifier), true, "suivi commencé"); Tests.same(f.list.map(\.name), ["sleep 0.6"], "programme suivi")
        Tests.same(said.isEmpty, true, "pas de message trop tôt"); Tests.same(TestsCode.until { !said.isEmpty }, true, "fin annoncée")
        Tests.same(
            said.first?.hasPrefix("« sleep 0.6 » a fini en 0,") == true || said.first?.hasPrefix("« sleep 0.6 » a fini en 1") == true, true,
            "message : \(said)")
        Tests.same(f.list.isEmpty && said.count == 1, true, "un seul message, puis plus rien");
        Tests.same(f.add(p.processIdentifier), false, "programme déjà fini")
        Tests.same(FollowList.known("python3.12 a.py") && FollowList.known("simpleFoam") && !FollowList.known("zsh"), true, "outils qui durent")
    }
    /// Le script du terminal, avec un faux « open » : aucun lien n'est vraiment ouvert.
    private static func script() {
        TestsCode.folder { d in
            let data = d.appending(path: "Library/Application Support/Bulle"), u = d.appending(path: "bulle")
            try FileManager.default.createDirectory(at: data, withIntermediateDirectories: true)
            try Data("CLE".utf8).write(to: data.appending(path: "cle-terminal"))
            try Data(Remote.script.replacingOccurrences(of: "/usr/bin/open -g", with: "/bin/echo").utf8).write(to: u)
            Tests.same(Remote.script.contains("/usr/bin/open -g"), true, "script du terminal reconnu")
            func bulle(_ a: String) -> String {
                run("/usr/bin/env", ["HOME=" + d.path, "/bin/zsh", u.path] + a.split(separator: " ").map(String.init)).trimmingCharacters(
                    in: .whitespacesAndNewlines)
            }
            let link = bulle("suivre \(getpid())")
            Tests.same(URL(string: link).flatMap(Remote.parse).map { "\($0.0) \($0.1)" }, "suivre:\(getpid()) CLE", "bulle suivre : \(link)")
            Tests.same(bulle("suivre abc").hasPrefix("Usage"), true, "numéro absurde refusé");
            Tests.same(bulle("suivre").hasPrefix("Usage"), true, "numéro oublié")
            Tests.same(bulle("suivre 99999999").contains("Aucun de tes programmes"), true, "programme absent dit")
            Tests.same(URL(string: bulle("Notes")).flatMap(Remote.parse)?.0, "Notes", "les autres actions passent toujours")
        }
    }

    // MARK: Clics

    private static func shown(_ title: String) -> NSWindow? {
        Clicks.pump(0.4)
        let w = NSApp.windows.first { $0.title == title && $0.isVisible }
        Clicks.check(w != nil, "fenêtre « \(title) »")
        return w
    }
    private static func map() {
        TestsCode.folder { d in
            try write(d.appending(path: "Cours/Énergie/tp.pdf"), 400_000)
            try write(d.appending(path: "Cours/notes.txt"), 100_000)
            try write(d.appending(path: "archive.zip"), 200_000)
            let m = DiskMap.show(d.path)
            guard let w = shown("Carte de l'espace disque") else { return }
            Clicks.check(Clicks.until { Clicks.find(w, "Dossier Cours") != nil && Clicks.find(w, "archive.zip") != nil }, "carte dessinée")
            // Une couleur ne suffit pas : le genre est dit, et la légende nomme chaque couleur.
            Clicks.check(Clicks.tree(w).contains { $0.label.contains("archive.zip") && $0.label.contains("Archives") }, "genre du fichier dit")
            Clicks.check(
                Clicks.tree(w).contains { ($0.label + $0.value).contains("Images, vidéos et sons") && ($0.label + $0.value).contains("Documents") },
                "légende des couleurs : \(Clicks.tree(w).map { $0.label + $0.value }.filter { $0.contains("Documents") })")
            // La souris est restée sur un autre rectangle : le fichier choisi autrement passe devant.
            m.over = 0
            Clicks.pump(0.2)
            Clicks.click(w, "archive.zip")
            Clicks.check(Clicks.until { Clicks.tree(w).contains { ($0.label + $0.value).contains("Genre : Archives") } }, "genre sous la carte")
            m.over = 0
            Clicks.check(
                Clicks.until { Clicks.tree(w).contains { ($0.label + $0.value).contains("72 % de ce dossier. Fichiers : 2") } }, "la souris reprend la main")
            m.over = 40
            Clicks.check(Clicks.until { Clicks.tree(w).contains { ($0.label + $0.value).contains("Genre : Archives") } }, "rectangle disparu sous la souris")
            Clicks.click(w, "Dossier Cours")
            Clicks.check(Clicks.until { Clicks.find(w, "Dossier Énergie") != nil && Clicks.find(w, "archive.zip,") == nil }, "entré dans un dossier")
            Clicks.click(w, "Remonter d'un dossier")
            Clicks.check(Clicks.until { Clicks.find(w, "archive.zip,") != nil }, "remonté")
            w.close()
        }
    }
    private static func clean() {
        TestsCode.folder { d in
            try projects(d)
            let old = BuildCleaner.bin, ask = CodeAsk.confirm, box = d.appending(path: "corbeille")
            try FileManager.default.createDirectory(at: box, withIntermediateDirectories: true)
            var asked = ""
            BuildCleaner.bin = { u in try FileManager.default.moveItem(at: u, to: box.appending(path: UUID().uuidString)) }
            CodeAsk.confirm = { t, i, _ in
                asked = t + "\n" + i; return true
            }
            with(["o.dev.roots": d.path]) {
                guard let w = Clicks.open("Nettoyer les dossiers de compilation") else { return }
                Clicks.click(w, "Chercher", role: "AXButton")
                Clicks.check(Clicks.until { Clicks.find(w, "Cocher target de rust") != nil }, "dossiers trouvés")
                Clicks.check(Clicks.tree(w).filter { $0.role == "AXCheckBox" && $0.value == "1" }.isEmpty, "rien de coché d'office")
                Clicks.click(w, "Cocher target de rust")
                Clicks.click(w, "Mettre à la corbeille…")
                Clicks.check(Clicks.until { !BuildCleaner.realFolder(d.path + "/rust/target") }, "dossier coché parti")
                Clicks.check(BuildCleaner.realFolder(d.path + "/web/node_modules"), "dossier non coché gardé")
                Clicks.check(
                    asked.contains("à la corbeille ?") && asked.contains("Dossiers : 1") && asked.contains("rust/target")
                        && !asked.contains("node_modules"), "question précise : \(asked)")
                Clicks.check(
                    Clicks.until { Clicks.find(w, "Cocher target de rust") == nil && Clicks.find(w, "Cocher node_modules de web") != nil }, "liste à jour"
                )
                w.close()
            }
            BuildCleaner.bin = old
            CodeAsk.confirm = ask
        }
    }
    private static func holders() {
        TestsCode.folder { d in
            let f = d.appending(path: "tenu é.txt"), p = Process(), ask = CodeAsk.confirm
            try Data("x".utf8).write(to: f)
            p.executableURL = URL(fileURLWithPath: "/usr/bin/tail")
            p.arguments = ["-f", f.path]
            p.standardOutput = FileHandle.nullDevice
            try p.run()
            Holders.show(d)
            guard let w = shown("Qui utilise ce fichier ou ce disque") else { p.terminate(); return }
            Clicks.check(Clicks.until { Clicks.find(w, "Arrêter tail") != nil }, "programme trouvé")
            CodeAsk.confirm = { _, _, _ in true }
            Clicks.click(w, "Arrêter tail")
            Clicks.check(Clicks.until { !p.isRunning }, "programme arrêté")
            CodeAsk.confirm = ask
            if p.isRunning { p.terminate() }
            w.close()
        }
    }
    private static func watch() {
        let p = Process(), tell = Follow.shared.tell
        var said: [String] = []
        Follow.shared.tell = { said.append($0) }
        p.executableURL = URL(fileURLWithPath: "/bin/sleep")
        p.arguments = ["6"]
        try? p.run()
        if let w = Clicks.open("Suivre un programme") {
            let name = "Suivre sleep 6, numéro \(p.processIdentifier)"
            Clicks.field(w, 0, "\(p.processIdentifier)")
            Clicks.check(Clicks.until { Clicks.find(w, name) != nil }, "programme dans la liste")
            Clicks.click(w, name)
            Clicks.check(Clicks.until { Clicks.find(w, "Ne plus suivre sleep 6") != nil }, "suivi montré")
            Clicks.check(Clicks.until { !said.isEmpty } && said.first?.contains("sleep 6") == true, "fin annoncée : \(said)")
            Clicks.check(Clicks.until { Clicks.find(w, "Ne plus suivre sleep 6") == nil }, "suivi terminé")
            w.close()
        }
        Follow.shared.tell = tell
        if p.isRunning { p.terminate() }
    }
}
#endif
