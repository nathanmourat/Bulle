#if DEBUG
import AppKit
import SwiftUI

/// Essais des garde-fous : ce que Bulle ne doit jamais détruire, lancer, arrêter ni envoyer. Tout se passe dans des dossiers jetables.
enum TestsGuards {
    static func logic() {
        branches()
        slowBranch()
        modules()
        cleaner()
        stale()
        privacy()
        wheel()
        marks()
    }

    // MARK: Git

    private static let me = ["-c", "user.name=Essai", "-c", "user.email=essai@exemple.fr", "-c", "commit.gpgsign=false"]
    private static func write(_ d: URL, _ name: String, _ s: String) throws {
        let u = d.appending(path: name)
        try FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(s.utf8).write(to: u)
    }
    private static func read(_ d: URL, _ name: String) -> String? { try? String(contentsOf: d.appending(path: name), encoding: .utf8) }
    /// Un dépôt avec « main », puis une branche « autre » où `change` a été enregistré. Revient sur « main ».
    private static func repo(_ d: URL, ignore: String = "", _ change: () throws -> Void) throws {
        let p = d.path
        try write(d, "a.txt", "a")
        try write(d, ".gitignore", ignore)
        _ = Repos.run(p, ["init", "-q", "-b", "main"])
        _ = Repos.run(p, ["add", "."])
        _ = Repos.run(p, me + ["commit", "-qm", "un"])
        _ = Repos.run(p, ["switch", "-q", "-c", "autre"])
        try change()
        _ = Repos.run(p, ["add", "-f", "-A", "."])
        _ = Repos.run(p, me + ["commit", "-qm", "deux"])
        _ = Repos.run(p, ["switch", "-q", "main"])
    }
    /// Aucun changement de branche ne doit pouvoir détruire un fichier que Git ne garde pas.
    private static func branches() {
        guard Repos.git != nil else { return }
        // Le fichier précieux, ce que l'autre branche met à sa place, et ce que « git status » en dit : rien.
        for (precious, ignore, put, name) in [
            (".env", ".env", ".env", "un .env ignoré"), ("conf/cle", "conf", "conf", "un dossier ignoré, remplacé par un fichier"),
            ("conf", "conf", "conf/reglages", "un fichier ignoré, remplacé par un dossier"), (".env", ".env", ".ENV", "un .env ignoré, écrit en majuscules ailleurs")
        ] {
            TestsCode.folder { d in
                try repo(d, ignore: ignore + "\n") { try write(d, put, "modèle") }
                try? FileManager.default.removeItem(at: d.appending(path: ignore))
                try write(d, precious, "seule copie")
                Tests.same(Repos.state(d.path).calm, true, "Git ne montre rien : \(name)")
                let no = Branches.change(d.path, to: "autre")
                Tests.same(no?.contains("fichiers que Git ne garde pas"), true, "refus expliqué, \(name) : \(no ?? "aucun refus")")
                Tests.same(read(d, precious), "seule copie", "intact : \(name)")
                Tests.same(Repos.state(d.path).branch, "main", "branche inchangée : \(name)")
            }
        }
        // Un fichier suivi dont les changements sont cachés à « git status ».
        for flag in ["--assume-unchanged", "--skip-worktree"] {
            TestsCode.folder { d in
                try repo(d) { try write(d, "a.txt", "autre") }
                _ = Repos.run(d.path, ["update-index", flag, "a.txt"])
                try write(d, "a.txt", "changé ici")
                let no = Branches.change(d.path, to: "autre")
                Tests.same(no?.contains("modifiés ici : a.txt"), true, "changement caché dit (\(flag)) : \(no ?? "aucun refus")")
                Tests.same(read(d, "a.txt"), "changé ici", "changement caché intact (\(flag))")
            }
        }
        // Une étiquette du même nom, et une branche ouverte ailleurs.
        TestsCode.folder { d in
            let r = d.appending(path: "r"), p = r.path
            try repo(r) { try write(r, "b.txt", "b") }
            _ = Repos.run(p, ["branch", "v2"])
            _ = Repos.run(p, ["tag", "v2"])
            Tests.same(Set(Branches.list(p)), ["main", "autre", "v2"], "le nom de la branche, sans « heads/ »")
            Tests.same(Branches.change(p, to: "v2"), nil, "branche du même nom qu'une étiquette")
            Tests.same(Repos.state(p).branch, "v2", "bonne branche")
            _ = Repos.run(p, ["worktree", "add", "-q", d.path + "/w", "autre"])
            Tests.same(Branches.change(p, to: "autre"), tr("Cette branche est déjà ouverte dans un autre dossier de travail."), "autre dossier de travail dit")
        }
        let said = Branches.refusal("error: external filter 'lent' failed\nfatal: f.bin: smudge filter lent failed\n", mixed: 3)
        Tests.same(said.contains("Fichiers déjà changés : 3") && said.contains("external filter 'lent' failed"), true, "arrêt en route dit : \(said)")
        Tests.same(Branches.refusal("fatal: Unable to create 'x/.git/index.lock': File exists.\n").contains("index.lock"), true, "vraie raison de Git montrée")
    }
    /// De gros fichiers prennent plus longtemps qu'une lecture : le changement ne doit pas être coupé au milieu.
    private static func slowBranch() {
        guard Repos.git != nil else { return }
        TestsCode.folder { d in
            try repo(d) {
                try write(d, ".gitattributes", "*.bin filter=lent\n")
                for i in 1...3 { try write(d, "f\(i).bin", "contenu \(i)") }
                try write(d, "a.txt", "autre")
            }
            _ = Repos.run(d.path, ["config", "filter.lent.smudge", "sh -c 'sleep 0.5; cat'"])
            _ = Repos.run(d.path, ["config", "filter.lent.clean", "cat"])
            let old = Repos.patience
            Repos.patience = 0.6
            let begin = Date(), no = Branches.change(d.path, to: "autre"), took = Date().timeIntervalSince(begin)
            Repos.patience = old
            Tests.same(took > 1.2, true, "changement plus long que le délai d'une lecture : \(took) s")
            Tests.same(no, nil, "changement lent mené au bout")
            let s = Repos.state(d.path)
            Tests.same([s.branch, "\(s.changed + s.fresh)", read(d, "f3.bin") ?? ""], ["autre", "0", "contenu 3"], "aucun mélange des deux branches")
        }
    }

    /// Un sous-module que les deux branches veulent à des versions différentes : Bulle ne le touche pas, mais le dit.
    private static func modules() {
        guard Repos.git != nil else { return }
        TestsCode.folder { d in
            let r = d.appending(path: "r"), p = r.path, lib = d.path + "/lib", sous = p + "/sous", file = ["-c", "protocol.file.allow=always"]
            func save(_ at: String, _ s: String) { _ = Repos.run(at, ["add", "-A"]); _ = Repos.run(at, me + ["commit", "-qm", s]) }
            try write(d, "lib/v", "1")
            _ = Repos.run(lib, ["init", "-q", "-b", "main"])
            save(lib, "1")
            try write(d, "lib/v", "2")
            save(lib, "2")
            try write(r, "a.txt", "a")
            _ = Repos.run(p, ["init", "-q", "-b", "main"])
            _ = Repos.run(p, file + ["submodule", "--quiet", "add", lib, "sous"])
            _ = Repos.run(sous, ["checkout", "-q", "HEAD~1"])
            save(p, "un")
            _ = Repos.run(p, ["switch", "-q", "-c", "autre"])
            _ = Repos.run(sous, ["checkout", "-q", "main"])
            save(p, "deux")
            Tests.same(Branches.after(p), nil, "sous-module à jour : rien à dire")
            _ = Repos.run(p, ["config", "submodule.recurse", "true"])
            Tests.same(Branches.change(p, to: "main"), nil, "changement malgré le sous-module")
            Tests.same(Branches.after(p)?.contains("git submodule update"), true, "sous-module en retard dit : \(Branches.after(p) ?? "rien")")
            var no = Branches.change(p, to: "autre") ?? ""
            Tests.same(no.contains("git submodule update") && no.contains("sous") && !no.contains("mise de côté"), true, "refus sans mauvais conseil : \(no)")
            // Le conseil donné débloque bien la suite.
            _ = Repos.run(p, ["submodule", "--quiet", "update"])
            Tests.same(read(r, "sous/v"), "1", "la version de la branche est revenue")
            try write(r, "sous/neuf.txt", "x")
            no = Branches.change(p, to: "autre") ?? ""
            Tests.same(no.contains("dans un sous-module : sous"), true, "fichier nouveau dans le sous-module : \(no)")
            // Un vrai fichier modifié à côté : le conseil habituel reste.
            try write(r, "a.txt", "b")
            Tests.same(Branches.change(p, to: "autre")?.contains("(2). Fais un commit"), true, "fichier ordinaire modifié")
            _ = Repos.run(p, ["checkout", "-q", "--", "a.txt"])
            try FileManager.default.removeItem(at: r.appending(path: "sous/neuf.txt"))
            // Une branche sans ce sous-module : Git laisse le dossier, que l'utilisateur ne doit pas enregistrer par erreur.
            _ = Repos.run(p, ["config", "submodule.recurse", "false"])
            _ = Repos.run(p, ["branch", "sans"])
            let w = d.path + "/w"
            _ = Repos.run(p, ["worktree", "add", "-q", w, "sans"])
            _ = Repos.run(w, ["rm", "-q", "--cached", "sous"])
            _ = Repos.run(w, me + ["commit", "-qm", "sans"])
            _ = Repos.run(p, ["worktree", "remove", "--force", w])
            Tests.same(Branches.change(p, to: "sans"), nil, "branche sans le sous-module")
            Tests.same(Branches.after(p)?.contains("resté d'un sous-module"), true, "dossier resté dit : \(Branches.after(p) ?? "rien")")
            no = Branches.change(p, to: "main") ?? ""
            Tests.same(no.contains("resté d'un sous-module") && !no.contains("commit"), true, "refus : \(no)")
            try write(r, "sous/.git", "gitdir: /ailleurs/.git/worktrees/w")
            Tests.same(Branches.after(p), nil, "un dossier de travail rangé là n'est pas un sous-module")
        }
    }

    // MARK: Nettoyage

    private static func age(_ dir: URL, _ days: Double) throws {
        let when = Int(Date().timeIntervalSince1970 - days * 86_400)
        for p in try FileManager.default.subpathsOfDirectory(atPath: dir.path).sorted(by: { $0.count > $1.count }) + [""] {
            var t = [timeval(tv_sec: when, tv_usec: 0), timeval(tv_sec: when, tv_usec: 0)]
            lutimes(dir.path + "/" + p, &t)
        }
    }
    private static func cleaner() {
        guard Repos.git != nil else { return }
        TestsCode.folder { d in
            func found() -> [String] { BuildCleaner.find([d.path]).map { $0.path.replacingOccurrences(of: d.path + "/", with: "") }.sorted() }
            func git(_ p: String, _ ignore: String) throws {
                try write(d, p + "/.gitignore", ignore)
                for a in [["init", "-q", "-b", "main"], ["add", "Makefile", ".gitignore"], me + ["commit", "-qm", "un"]] { _ = Repos.run(d.path + "/" + p, a) }
            }
            // Ce qu'il ne faut jamais proposer.
            for (n, s) in [
                ("electron/package.json", "{}"), ("electron/build/icon.icns", "icône"), ("electron/build/entitlements.mac.plist", "droits"),
                ("scripts/Makefile", "all:"), ("scripts/build/deploiement.sh", "à la main"), ("mixte/Makefile", "all:"), ("mixte/build/main.o", "o"),
                ("mixte/build/notes.md", "à la main"), ("etage/Makefile", "all:"), ("etage/build/main.o", "o"), ("etage/build/resultats/essai.csv", "1;2"),
                ("neuf/Makefile", "all:"), ("neuf/build/main.o", "o"), ("imbrique/Makefile", "all:"), ("imbrique/build/main.o", "o"),
                ("imbrique/build/lib/these.o", "o"), ("rouille/Cargo.toml", ""), ("rouille/target/plan.odg", "dessin"), ("paquets/package.json", "{}"),
                ("paquets/node_modules/a/index.js", "x"), ("paquets/Makefile", "")
            ] { try write(d, n, s) }
            try git("neuf", "autre\n")
            try git("imbrique", "build\n")
            _ = Repos.run(d.path + "/imbrique/build/lib", ["init", "-q"])
            try git("paquets", "autre\n")
            // Un nom de dossier ne prouve rien, et un fichier à garder peut être rangé profond.
            for (n, s) in [
                ("sortie/Makefile", ""), ("sortie/build/release/signer.sh", "à la main"), ("sortie/build/release/entitlements.plist", "droits"),
                ("classes/Makefile", ""), ("classes/build/classes/eleves.odb", "liste"), ("vide/Makefile", ""), ("vide/build/debug/lisez", "à la main"),
                ("fond/Makefile", ""), ("fond/build/main.o", "o"), ("fond/build/outils/mac/signer.sh", "à la main"), ("fer/Cargo.toml", ""),
                ("fer/target/.rustc_info.json", "{}"), ("fer/target/debug/x.o", "o"), ("fer/target/mesures/bench.csv", "1;2"), ("fer2/Cargo.toml", ""),
                ("fer2/target/CACHEDIR.TAG", ""), ("fer2/target/release/.fingerprint/a/b.json", "{}"), ("fer2/target/release/notes.md", "à la main"),
                ("cm/CMakeLists.txt", ""), ("cm/build/CMakeCache.txt", ""), ("cm/build/.env", "CLE=1"), ("mvn/pom.xml", ""),
                ("cm3/CMakeLists.txt", ""), ("cm3/build/debug/CMakeCache.txt", ""), ("cm3/build/debug/notes.md", "à la main"),
                ("mvn/target/classes/application.yml", "seul"), ("grad/build.gradle", ""), ("grad/build/intermediates/notes.md", "à la main"),
                ("sansext/Makefile", ""), ("sansext/build/main.o", "o"), ("sansext/build/signer", "#!/bin/sh")
            ] { try write(d, n, s) }
            let kept = ["prod.env", ".env", "config.yml", "signer.zsh", "schema.sql", "params.json", "pilote.h", "plan.drawio", "LISEZMOI", "x.toml"]
            for (i, n) in kept.enumerated() {
                for (a, b) in [("Makefile", ""), ("build/main.o", "o"), ("build/" + n, "à la main")] { try write(d, "reglages\(i)/" + a, b) }
            }
            Tests.same(found(), [], "écrit à la main, nouveau pour Git ou dépôt à part : rien n'est proposé")
            // Ce qui se refait vraiment.
            for (n, s) in [
                ("bon/Makefile", "all:"), ("bon/build/main.o", "o"), ("bon/build/src/a.o", "o"), ("cmake/CMakeLists.txt", ""),
                ("cmake/build/CMakeCache.txt", "c"), ("cmake/build/install_manifest.txt", "c"), ("swift/Package.swift", ""),
                ("swift/.build/checkouts/Outil/.git/HEAD", "ref"), ("tests/Makefile", ""), ("tests/__pycache__/a.pyc", "p"),
                ("tests/.pytest_cache/CACHEDIR.TAG", "t")
            ] { try write(d, n, s) }
            try git("bon", "build\n")
            try git("tests", "")
            Tests.same(found(), ["bon/build", "cmake/build", "swift/.build", "tests/.pytest_cache", "tests/__pycache__"], "une vraie compilation est proposée")
        }
        TestsCode.folder { d in
            // Ce que ces outils écrivent vraiment, y compris du code, des pages et des réglages recopiés.
            let made = [
                "cargo/Cargo.toml": [
                    "target/.rustc_info.json", "target/CACHEDIR.TAG", "target/debug/.fingerprint/a-1/lib-a.json", "target/debug/build/a-1/out/genere.rs",
                    "target/debug/deps/liba.rlib", "target/debug/app", "target/debug/app.d", "target/x86_64-apple-darwin/release/.fingerprint/a/b.json",
                    "target/x86_64-apple-darwin/release/build/a/out/liaisons.h", "target/doc/a/index.html", "target/package/a-1.0/README.md"
                ],
                "maven/pom.xml": [
                    "target/maven-status/maven-compiler-plugin/x.lst", "target/classes/A.class", "target/classes/application.yml", "target/classes/static/a.css",
                    "target/surefire-reports/A.txt", "target/a.jar"
                ],
                "gradle/build.gradle": [
                    "build/classes/java/main/A.class", "build/resources/main/application.yml", "build/tmp/compileJava/previous-compilation-data.bin",
                    "build/reports/tests/test/index.html", "build/test-results/test/A.xml", "build/libs/a.jar"
                ],
                "android/build.gradle.kts": ["build/intermediates/a/B.class", "build/generated/source/A.java", "build/outputs/logs/rapport.txt"],
                "cmake/CMakeLists.txt": [
                    "build/CMakeCache.txt", "build/CMakeFiles/a.dir/a.c", "build/config.h", "build/compile_commands.json", "build/_deps/x-src/lisez.md",
                    "build/src/CMakeFiles/a.dir/a.c.o", "build/Testing/Temporary/LastTest.log", "build/install_manifest.txt", "build/src/a_autogen/moc_a.cpp"
                ],
                "reglages/CMakeLists.txt": ["build/debug/CMakeCache.txt", "build/debug/a.o", "build/debug/config.h", "build/release/CMakeCache.txt"],
                "meson/meson.build": ["build/build.ninja", "build/meson-info/meson-info.json", "build/meson-logs/meson-log.txt", "build/meson-private/essai.c"],
                "python/setup.py": ["build/bdist.macosx-15-arm64/x", "build/lib/paquet/a.py", "build/lib.macosx-15-arm64/paquet/b.py"],
                "faire/Makefile": ["build/src/a.o", "build/src/a.d", "build/debug/b.o", "build/liba.a"]
            ]
            for (n, l) in made {
                try write(d, n, "")
                for f in l { try write(d, (n as NSString).deletingLastPathComponent + "/" + f, f.hasSuffix("/x") ? "" : "x") }
            }
            // Un vrai programme, sans extension, et un fichier vide que Make pose comme repère.
            try FileManager.default.copyItem(atPath: "/usr/bin/true", toPath: d.path + "/faire/build/outil")
            try write(d, "faire/build/.fait", "")
            let l = Set(BuildCleaner.find([d.path]).map { String($0.path.dropFirst(d.path.count + 1)) })
            for n in made.keys.sorted() {
                let p = (n as NSString).deletingLastPathComponent
                Tests.same(l.contains { $0.hasPrefix(p + "/") }, true, "vraie compilation proposée : \(p)")
            }
        }
        TestsCode.folder { d in try python(d) }
    }
    /// Un environnement Python : ni son usage ni sa recette ne se devinent, donc au moindre doute il reste.
    private static func python(_ d: URL) throws {
        let fm = FileManager.default, robot = d.appending(path: "robot"), planned = BuildCleaner.planned, bin = BuildCleaner.bin
        defer { BuildCleaner.planned = planned; BuildCleaner.bin = bin }
        func found() -> [String] { BuildCleaner.find([d.path]).map(\.name) }
        for n in ["releve.py", ".venv/pyvenv.cfg", ".venv/bin/activate", ".venv/lib/python3.12/site-packages/x.py"] { try write(robot, n, "x") }
        // Un programme qui passe par l'environnement, sans rien y écrire.
        try fm.createSymbolicLink(atPath: robot.path + "/.venv/bin/python", withDestinationPath: "/bin/sleep")
        try age(robot, 100)
        Tests.same(found(), [], "sans liste de paquets, personne ne sait le refaire")
        try write(robot, "requirements.txt", "numpy")
        try age(robot, 100)
        let l = BuildCleaner.find([d.path])
        Tests.same(l.map(\.name), [".venv"], "vieux et refaisable : proposé")
        Tests.same(BuildCleaner.question(l).contains("ne peut pas savoir s'il a servi"), true, "la question dit ce que Bulle ne sait pas")

        for path in [robot.path + "/.venv/bin/python", ".venv/bin/python"] {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/bin/sh")
            p.arguments = ["-c", "exec \(path) 20"]
            p.currentDirectoryURL = robot
            try p.run()
            _ = TestsCode.until(2) { Programs.arguments(p.processIdentifier).last == "20" }
            Tests.same(found(), [], "utilisé en ce moment : \(path == ".venv/bin/python" ? "chemin court" : "chemin complet")")
            p.terminate()
            p.waitUntilExit()
        }
        BuildCleaner.planned = { ["/bin/zsh", robot.path + "/releve.sh"] }
        Tests.same(found(), [], "cité par une tâche planifiée")
        BuildCleaner.planned = { [robot.path + "2/releve.sh"] }
        Tests.same(found(), [".venv"], "la tâche d'un dossier voisin ne compte pas")

        // La fenêtre reste ouverte, l'utilisateur reprend son projet, puis clique.
        let box = d.appending(path: "corbeille")
        try fm.createDirectory(at: box, withIntermediateDirectories: true)
        BuildCleaner.bin = { u in try fm.moveItem(at: u, to: box.appending(path: UUID().uuidString)) }
        try write(robot, ".venv/lib/python3.12/site-packages/neuf.py", "x")
        Tests.same(BuildCleaner.throwAway(l).count, 0, "un paquet installé après la recherche : l'environnement reste")
        try age(robot, 100)
        Tests.same(BuildCleaner.throwAway(l).count, 1, "toujours vieux : il part")
    }

    // MARK: Programmes

    /// « node » a fini, et son numéro est passé à un autre programme avant le clic.
    private static func stale() {
        let p = Process(), ask = CodeAsk.confirm
        p.executableURL = URL(fileURLWithPath: "/bin/sleep")
        p.arguments = ["30"]
        guard (try? p.run()) != nil else { return Tests.same("", "sleep", "programme d'essai") }
        defer { if p.isRunning { p.terminate() }; CodeAsk.confirm = ask }
        var asked = 0
        CodeAsk.confirm = { _, _, _ in
            asked += 1; return true
        }
        var old = Server(pid: p.processIdentifier, name: "node", user: NSUserName(), ports: [3000], folder: "/", path: "/bin/sleep")
        old.start = (Programs.info(p.processIdentifier)?.start ?? 0) - 100
        func click(_ s: Server) { CodePorts.answers(3000, [s]).first { $0.id.hasPrefix("portstop") }?.run?() }
        click(old)
        var read = false
        Programs.stop(p.processIdentifier, "node", "", start: old.start) { read = true }
        Tests.same(TestsCode.until(0.6) { !p.isRunning }, false, "le programme qui a reçu le numéro n'est pas arrêté")
        Tests.same([asked, read ? 1 : 0], [0, 1], "aucune question sur un programme fini, et la liste se relit")
        old.start += 100
        click(old)
        Tests.same(TestsCode.until(3) { !p.isRunning }, true, "le bon programme, lui, s'arrête")
        Tests.same(Follow().add(getpid(), start: 1), false, "suivi : numéro passé à un autre programme")
    }

    // MARK: Textes personnels

    /// Suggestions du web allumées, connexions coupées : chaque envoi tenté laisse une ligne « bloqué » dans le journal.
    private static func privacy() {
        func sent(_ s: String) -> Int { Journal.shared.lines.filter { $0.what.contains("suggestqueries.google.com") }.count }
        var off: [String: Any] = ["o.search.suggest": true, "o.safety.offline": true]
        // Rien des vraies données de ce Mac : les autres recherches sont éteintes.
        for k in ["windows", "tabs", "bookmarks", "events", "past", "contacts"] { off["o.search." + k] = false }
        off["o.see.on"] = false
        TestsDisk.with(off) {
            func tries(_ s: String) -> Int {
                let was = sent(s)
                SearchMore.later(s, LauncherModel.fold(s)) { _, _ in }
                RunLoop.main.run(until: Date().addingTimeInterval(0.12))
                return sent(s) - was
            }
            Tests.same(tries("panneau solaire"), 1, "une recherche ordinaire demande bien des suggestions")
            Tests.same(tries("audio rendez-vous chez le medecin"), 0, "chercher dans ses enregistrements avec « audio » ne part pas")
            for s in [
                "anonymiser jean.dupont@exemple.fr 06 92 12 34 56", "taper monMotDePasse", "Typo un \"texte\"", "base64 secret", "enregistrement rendez-vous",
                "json {\"cle\":1}"
            ] { Tests.same(tries(s), 0, "rien ne part : \(s.prefix(14))…") }
        }
        // L'historique des recherches lit la même liste de mots : rien n'est écrit ici, il appartient à l'utilisateur.
        Tests.same(["taper monMotDePasse", "Anonymiser jean@exemple.fr", " base64 clé"].map(SearchMore.secret), [true, true, true], "textes personnels reconnus")
        Tests.same([SearchMore.secret("taper"), SearchMore.secret("tapertout x"), SearchMore.secret("pdf taper")], [false, false, false], "les autres recherches, si")
    }

    // MARK: Son

    private static func wheel() {
        let old = AppWheel.engine, a = DockApp(id: "essai.lente", path: "/x.app", name: "Essai", icon: NSImage(), pinned: true, running: true)
        let me = [NSRunningApplication.current]
        var volume = 1.0, writes = 0
        AppWheel.engine = .init(
            find: { _ in [7] }, get: { _ in volume },
            set: { _, v in
                // Le moteur garde des nombres courts, comme le vrai.
                volume = Double(Float(v)); writes += 1
            })
        defer { AppWheel.engine = old }
        AppWheel.turn(a, me, -1, fresh: true)
        AppWheel.turn(a, me, -1, fresh: false)
        Tests.same(writes, 0, "un effleurement ne règle rien, donc macOS ne demande rien")
        for _ in 0..<99 { AppWheel.turn(a, me, -2, fresh: false) }
        Tests.near(volume, 0.5, 1e-6, "100 crans de -2 points : 50 %")
        volume = 1.2
        for i in 0..<100 { AppWheel.turn(a, me, -2, fresh: i == 0) }
        Tests.near(volume, 0.7, 1e-6, "un volume renforcé descend sans s'arrêter à 100 %")
        volume = 1
        for _ in 0..<20 { AppWheel.turn(a, me, -2, fresh: true) }
        Tests.near(volume, 0.9, 1e-6, "vingt petits gestes de 2 points s'ajoutent")
        for _ in 0..<30 { AppWheel.turn(a, me, 1.9, fresh: false) }
        Tests.near(volume, 1, 0, "et on revient exactement à 100 %")
        hidden()
    }
    /// Le vrai dock, avec des icônes cachées : ⌥ et la molette règlent le son de l'app, la molette seule fait défiler.
    private static func hidden() {
        guard let screen = NSScreen.main else { return }
        let profiles = Profiles.shared.list, popup = Popups.shared.open
        Profiles.shared.list = [Profile(name: "Essai", apps: ["Notes", "Mail", "Maps", "Music"].map { "/System/Applications/\($0).app" })]
        TestsDisk.with(["o.dock.visibleMax": 2, "o.sound.wheel": 1]) {
            let d = DockController(screen: screen, onLauncher: { _ in }, onStatus: { _, _ in }, onFolder: { _, _ in }, onMenu: { _, _, _ in })
            defer { d.close() }
            guard d.model.full.count > d.model.apps.count, let i = d.model.apps.firstIndex(where: { $0.kind == .app }) else {
                return Tests.same(d.model.apps.count, 2, "deux icônes montrées, les autres cachées")
            }
            d.hover.mouse = DockLayout(units: d.model.units, hover: d.hover).middle(i + 1)
            /// La jauge de volume s'est-elle ouverte, et de combien le dock a-t-il défilé ?
            func roll(_ f: CGEventFlags) -> [Int] {
                Popups.shared.open = false
                let first = d.model.first
                guard let c = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: 40, wheel2: 0, wheel3: 0) else { return [] }
                c.flags = f
                if let e = NSEvent(cgEvent: c) { d.scroll(e) }
                return [Popups.shared.open ? 1 : 0, abs(d.model.first - first)]
            }
            Tests.same(roll(.maskAlternate), [1, 0], "⌥ et molette sur une app, icônes cachées : son volume")
            Tests.same(roll([]), [0, 1], "molette seule : le dock défile")
        }
        Popups.shared.open = popup
        Profiles.shared.list = profiles
    }

    private static func marks() {
        // Un programme qui lit le volume se présente à macOS, sans aucun bruit : la liste des programmes audio change.
        func client() {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            p.arguments = ["-e", "get volume settings"]
            p.standardOutput = FileHandle.nullDevice
            try? p.run()
            _ = TestsCode.until(4) { !p.isRunning }
        }
        MicWatch.set(true)
        var was = MicWatch.calls
        client()
        Tests.same(TestsCode.until(3) { MicWatch.calls > was }, true, "macOS prévient quand un programme audio arrive")
        MicWatch.set(false)
        RunLoop.main.run(until: Date().addingTimeInterval(0.5))
        was = MicWatch.calls
        client()
        RunLoop.main.run(until: Date().addingTimeInterval(1))
        Tests.same(MicWatch.calls, was, "option éteinte : plus aucun avis de CoreAudio")

        let m = AppMarks(), gains = Sound.shared.gains
        var open: [UInt32: String] = [4_000_000_001: "essai.app"]
        m.owner = { open[$0] }
        TestsDisk.with(["o.sound.icons": true]) {
            m.update()
            Sound.shared.gains = [4_000_000_001: 0.5]
            Tests.same(TestsCode.until(2) { m.gains == ["essai.app": 0.5] }, true, "volume montré sur l'icône")
            open = [:]
            NSWorkspace.shared.notificationCenter.post(name: NSWorkspace.didTerminateApplicationNotification, object: NSWorkspace.shared)
            Tests.same(TestsCode.until(2) { m.gains.isEmpty }, true, "app quittée : la barre s'en va")
        }
        m.update()
        Sound.shared.gains = gains
    }
}
#endif
