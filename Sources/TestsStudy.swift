#if DEBUG
import Network
import AppKit
import SwiftUI
import AVFoundation
import CryptoKit

extension Tests {
    static func study() {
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

    }
}
#endif
