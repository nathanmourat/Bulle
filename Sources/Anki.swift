import AppKit
import CryptoKit
import SQLite3

// Vrais paquets Anki (.apkg) : lecture des trois formats, écriture dans celui que toutes les versions d'Anki ouvrent.

/// Petite enveloppe autour de SQLite.
final class Base {
    struct Bad: Error { let why: String }
    private var db: OpaquePointer?
    init(_ u: URL, write: Bool = false) throws { guard sqlite3_open_v2(u.path, &db, write ? SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE : SQLITE_OPEN_READONLY, nil) == SQLITE_OK else { throw Bad(why: "base illisible") } }
    deinit { sqlite3_close(db) }
    private var why: String { String(cString: sqlite3_errmsg(db)) }
    func run(_ s: String) throws { guard sqlite3_exec(db, s, nil, nil, nil) == SQLITE_OK else { throw Bad(why: why) } }
    /// Valeurs : Int, Double ou String en entrée ; en sortie, chaque ligne se lit par numéro de colonne.
    @discardableResult func ask(_ s: String, _ v: [Any] = [], _ row: ((OpaquePointer) -> Void)? = nil) throws -> Int {
        var st: OpaquePointer?; guard sqlite3_prepare_v2(db, s, -1, &st, nil) == SQLITE_OK, let st else { throw Bad(why: why) }
        defer { sqlite3_finalize(st) }
        let keep = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
        for (i, x) in v.enumerated() { let k = Int32(i + 1); switch x { case let n as Int: sqlite3_bind_int64(st, k, Int64(n)); case let n as Double: sqlite3_bind_double(st, k, n); default: sqlite3_bind_text(st, k, "\(x)", -1, keep) } }
        var n = 0
        while true { switch sqlite3_step(st) { case SQLITE_ROW: n += 1; row?(st); case SQLITE_DONE: return n; default: throw Bad(why: why) } }
    }
    static func text(_ s: OpaquePointer, _ i: Int32) -> String { sqlite3_column_text(s, i).map { String(cString: $0) } ?? "" }
    static func int(_ s: OpaquePointer, _ i: Int32) -> Int { Int(sqlite3_column_int64(s, i)) }
    static func blob(_ s: OpaquePointer, _ i: Int32) -> Data { sqlite3_column_blob(s, i).map { Data(bytes: $0, count: Int(sqlite3_column_bytes(s, i))) } ?? Data() }
}

/// Champs d'un message Protocol Buffers : le strict nécessaire pour lire les paquets récents.
enum Proto {
    static func read(_ d: Data) -> [(field: Int, number: Int, data: Data)] {
        let b = [UInt8](d); var i = 0, out: [(field: Int, number: Int, data: Data)] = []
        func num() -> Int? { var v = 0, s = 0; while i < b.count, s < 63 { let x = b[i]; i += 1; v |= Int(x & 127) << s; if x < 128 { return v }; s += 7 }; return nil }
        while i < b.count, let k = num() {
            switch k & 7 {
            case 0: guard let v = num() else { return out }; out.append((k >> 3, v, Data()))
            case 2: guard let n = num(), n >= 0, n <= b.count - i else { return out }; out.append((k >> 3, 0, Data(b[i..<i + n]))); i += n
            case 1: i += 8
            case 5: i += 4
            default: return out
            }
        }
        return out
    }
    static func text(_ d: Data, _ f: Int) -> String { read(d).last { $0.field == f }.map { String(decoding: $0.data, as: UTF8.self) } ?? "" }
}

enum Anki {
    struct Bad: Error { let why: String }
    private struct Kind { var fields: [String] = [], cloze = false, faces: [Int: (String, String)] = [:] }
    static let pictures = Store.folder.appending(path: "Fiches")

    // MARK: Modèles et texte

    /// Remplit un modèle de carte : {{Champ}}, {{#Champ}}…{{/Champ}}, {{^Champ}}…{{/Champ}}, {{cloze:Champ}}.
    static func fill(_ t: String, _ f: [String: String], card: Int = 0, back: Bool = false, front: String = "") -> String {
        func bare(_ s: String) -> Bool { s.contains("<img") ? false : plain(s).isEmpty }
        var s = t
        while let m = s.firstMatch(of: /(?s)\{\{([#^])([^}]+)\}\}(.*?)\{\{\/\2\}\}/) {
            let k = m.2.trimmingCharacters(in: .whitespaces), full: Bool = k.wholeMatch(of: /c\d+/) != nil ? k == "c\(card + 1)" : !bare(f[k] ?? "")
            s.replaceSubrange(m.range, with: (m.1 == "#") == full ? String(m.3) : "")
        }
        return s.replacing(/\{\{([^}]+)\}\}/) { m in
            let p = m.1.split(separator: ":").map { $0.trimmingCharacters(in: .whitespaces) }, k = p.last ?? ""
            if k == "FrontSide" { return front }
            let v = f[k] ?? ""; return p.contains("cloze") ? cloze(v, card + 1, back) : v
        }
    }
    /// « La {{c1::Terre::planète}} tourne » : le trou de la carte devient […] ou [planète].
    static func cloze(_ s: String, _ n: Int, _ back: Bool) -> String {
        var out = s
        while let m = out.firstMatch(of: /(?s)\{\{c(\d+)::((?:(?!\{\{c\d+::).)*?)\}\}/) {
            let p = String(m.2).components(separatedBy: "::"); out.replaceSubrange(m.range, with: Int(m.1) == n ? (back ? "[\(p[0])]" : "[\(p.count > 1 ? p[1] : "…")]") : p[0])
        }
        return out
    }
    static func plain(_ h: String) -> String {
        var s = h.replacing(/(?is)<(style|script)[^>]*>.*?<\/\1>/, with: "").replacing(/\[sound:[^\]]*\]/, with: "").replacing(/\[anki:[^\]]*\]/, with: "")
        s = s.replacing(/[\r\n]+/, with: " ").replacing(/(?i)<br\s*\/?>|<\/?(div|p|li|tr|h\d|hr|ul|ol)\b[^>]*>/, with: "\n").replacing(/<[^>]+>/, with: "")
        for (a, b) in [("&nbsp;", " "), ("&lt;", "<"), ("&gt;", ">"), ("&quot;", "\""), ("&#39;", "'"), ("&#x27;", "'")] { s = s.replacingOccurrences(of: a, with: b) }
        s = s.replacing(/&#(\d+);/) { m in UInt32(m.1).flatMap(Unicode.Scalar.init).map { String(Character($0)) } ?? "" }.replacingOccurrences(of: "&amp;", with: "&")
        return s.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.joined(separator: "\n")
    }
    static func picture(_ h: String) -> String? { h.firstMatch(of: /(?i)<img[^>]*?src\s*=\s*["']?([^"'>\s][^"'>]*)/).map { String($0.1).removingPercentEncoding ?? String($0.1) } }

    // MARK: Lire

    /// Un paquet piégé peut contenir un lien vers un fichier du Mac : seuls les vrais fichiers restent dans le dossier provisoire.
    static func clean(_ dir: URL) throws {
        for n in try FileManager.default.contentsOfDirectory(atPath: dir.path) {
            let f = dir.appending(path: n); if try FileManager.default.attributesOfItem(atPath: f.path)[.type] as? FileAttributeType != .typeRegular { try FileManager.default.removeItem(at: f) }
        }
    }
    /// Le paquet est déplié dans un dossier provisoire, lu, puis le dossier est effacé.
    static func read(_ u: URL, pictures to: URL = pictures) throws -> [Card] {
        let dir = FileManager.default.temporaryDirectory.appending(path: "anki-\(UUID().uuidString)"); try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let size = tool("/usr/bin/zipinfo", ["-t", u.path]).firstMatch(of: /(\d+) bytes uncompressed/).flatMap { Int($0.1) } ?? 0
        guard size > 0 else { throw Bad(why: "Ce fichier n'est pas un paquet Anki.") }; guard size < 2 << 30 else { throw Bad(why: "Ce paquet dépasse 2 Go.") }
        _ = tool("/usr/bin/unzip", ["-qq", "-o", u.path, "-d", dir.path])
        try clean(dir)
        func file(_ n: String) -> URL { dir.appending(path: n) }
        func has(_ n: String) -> Bool { FileManager.default.fileExists(atPath: file(n).path) }
        let new = has("collection.anki21b"); var base = file(has("collection.anki21") ? "collection.anki21" : "collection.anki2")
        if new { base = file(UUID().uuidString); try Zstd.open(Data(contentsOf: file("collection.anki21b"))).write(to: base) }
        guard FileManager.default.fileExists(atPath: base.path) else { throw Bad(why: "Ce paquet ne contient pas de fiches.") }
        var names: [String: String] = [:]        // nom de l'image : fichier dans le paquet
        if let m = try? Data(contentsOf: file("media")) {
            if new { for (i, e) in Proto.read((try? Zstd.open(m)) ?? m).filter({ $0.field == 1 }).enumerated() { names[Proto.text(e.data, 1)] = "\(i)" } }
            else if let j = try? JSONSerialization.jsonObject(with: m) as? [String: String] { for (k, v) in j where Int(k) != nil { names[v] = k } }
        }
        let db = try Base(base); var kinds: [Int: Kind] = [:], decks: [Int: String] = [:], made = 0
        try db.ask("SELECT crt FROM col") { made = Base.int($0, 0) }
        if new {
            try db.ask("SELECT id, config FROM notetypes") { r in kinds[Base.int(r, 0)] = Kind(cloze: Proto.read(Base.blob(r, 1)).contains { $0.field == 1 && $0.number == 1 }) }
            try db.ask("SELECT ntid, ord, name FROM fields ORDER BY ntid, ord") { r in kinds[Base.int(r, 0)]?.fields.append(Base.text(r, 2)) }
            try db.ask("SELECT ntid, ord, config FROM templates") { r in let c = Base.blob(r, 2); kinds[Base.int(r, 0)]?.faces[Base.int(r, 1)] = (Proto.text(c, 1), Proto.text(c, 2)) }
            try db.ask("SELECT id, name FROM decks") { r in decks[Base.int(r, 0)] = Base.text(r, 1).replacingOccurrences(of: "\u{1f}", with: "::") }
        } else {
            func json(_ c: String) throws -> [String: [String: Any]] {
                var s = ""; try db.ask("SELECT \(c) FROM col") { s = Base.text($0, 0) }; return (try? JSONSerialization.jsonObject(with: Data(s.utf8))) as? [String: [String: Any]] ?? [:]
            }
            for (k, m) in try json("models") { guard let id = Int(k) else { continue }
                var x = Kind(cloze: m["type"] as? Int == 1); x.fields = (m["flds"] as? [[String: Any]] ?? []).sorted { ($0["ord"] as? Int ?? 0) < ($1["ord"] as? Int ?? 0) }.map { $0["name"] as? String ?? "" }
                for t in m["tmpls"] as? [[String: Any]] ?? [] { x.faces[t["ord"] as? Int ?? 0] = (t["qfmt"] as? String ?? "", t["afmt"] as? String ?? "") }; kinds[id] = x }
            for (k, d) in try json("decks") { if let id = Int(k) { decks[id] = d["name"] as? String ?? "" } }
        }
        var out: [Card] = [], used: [String: String] = [:]
        func image(_ h: String) -> String { guard let n = picture(h), let f = names[n] else { return "" }; if let u = used[n] { return u }
            guard var d = try? Data(contentsOf: file(f)) else { return "" }; if Zstd.packed(d) { d = (try? Zstd.open(d)) ?? d }
            guard NSImage(data: d) != nil else { return "" }
            // Nom tiré du contenu : deux paquets peuvent avoir chacun leur « image1.png ».
            let name = SHA256.hash(data: d).prefix(10).map { String(format: "%02x", $0) }.joined() + "." + ((n as NSString).pathExtension.nilIfEmpty ?? "png").lowercased().filter(\.isLetter)
            try? FileManager.default.createDirectory(at: to, withIntermediateDirectories: true); try? d.write(to: to.appending(path: name)); used[n] = name; return name }
        try db.ask("SELECT n.guid, n.mid, n.flds, c.ord, c.did, c.type, c.due, c.ivl, c.factor, c.odid, c.odue FROM cards c JOIN notes n ON n.id = c.nid ORDER BY c.id") { r in
            guard let k = kinds[Base.int(r, 1)] else { return }
            let v = Base.text(r, 2).components(separatedBy: "\u{1f}"), ord = Base.int(r, 3); guard let face = k.faces[k.cloze ? 0 : ord] else { return }
            let f = Dictionary(zip(k.fields, v)) { a, _ in a }, q = fill(face.0, f, card: ord), a = fill(face.1.replacing(/(?is)\{\{FrontSide\}\}\s*(<hr[^>]*>)?/, with: ""), f, card: ord, back: true)
            var c = Card(deck: decks[Base.int(r, 9) != 0 ? Base.int(r, 9) : Base.int(r, 4)] ?? "Anki", front: plain(q), back: plain(a)); c.pic = image(q); c.picBack = image(a); c.origin = "\(Base.text(r, 0)):\(ord)"
            if c.front.isEmpty, c.pic.isEmpty { return }
            // Une carte déjà apprise garde son avance : intervalle, facilité et prochaine date.
            if Base.int(r, 5) == 2, Base.int(r, 7) > 0 {
                c.step = Double(Base.int(r, 7)); c.ease = min(max(Double(Base.int(r, 8)) / 1000, 1.3), 3); let due = Base.int(r, 9) != 0 ? Base.int(r, 10) : Base.int(r, 6)
                c.next = Date(timeIntervalSince1970: Double(made + due * 86_400))
            }
            out.append(c)
        }
        if out.count == 1, out[0].front.contains("Anki 2.1") || out[0].front.contains("latest Anki") { throw Bad(why: "Ce paquet demande une version plus récente de Bulle.") }
        return out
    }
    /// Ajoute les nouvelles fiches. Celles déjà connues changent de texte et gardent leur avance.
    static func merge(_ old: [Card], _ new: [Card]) -> (list: [Card], added: Int, changed: Int) {
        var l = old, at = Dictionary(l.enumerated().filter { !$0.element.origin.isEmpty }.map { ($0.element.origin, $0.offset) }) { a, _ in a }, n = 0, m = 0
        for c in new {
            if let i = at[c.origin] { if (l[i].front, l[i].back, l[i].pic, l[i].picBack) != (c.front, c.back, c.pic, c.picBack) { m += 1; l[i].front = c.front; l[i].back = c.back; l[i].pic = c.pic; l[i].picBack = c.picBack } }
            else { at[c.origin] = l.count; l.append(c); n += 1 }
        }
        return (l, n, m)
    }

    // MARK: Écrire

    static func write(_ l: [Card], to: URL, pictures from: URL = pictures, now: Date = Date()) throws {
        let dir = FileManager.default.temporaryDirectory.appending(path: "anki-\(UUID().uuidString)"); try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let s = Int(now.timeIntervalSince1970), day = Int(Calendar.current.startOfDay(for: now).timeIntervalSince1970), model = 1_735_200_000_001
        func number(_ t: String) -> Int { SHA256.hash(data: Data(t.utf8)).prefix(5).reduce(0) { $0 << 8 | Int($1) } + 1_600_000_000_000 }      // le même paquet garde le même numéro
        func json(_ o: Any) throws -> String { String(decoding: try JSONSerialization.data(withJSONObject: o), as: UTF8.self) }
        func html(_ t: String, _ p: String) -> String {
            t.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\n", with: "<br>")
                + (p.isEmpty ? "" : "<br><img src=\"\(p)\">")
        }
        let names = Set(l.map { $0.deck.nilIfEmpty ?? "Bulle" }).sorted(), zero = [0, 0]
        func deck(_ id: Int, _ n: String) -> [String: Any] {
            [
                "id": id, "name": n, "desc": "", "conf": 1, "dyn": 0, "collapsed": false, "extendNew": 10, "extendRev": 50, "mod": s, "usn": -1, "lrnToday": zero, "newToday": zero, "revToday": zero,
                "timeToday": zero
            ]
        }
        var decks: [String: Any] = ["1": deck(1, "Default")]; for n in names { decks["\(number(n))"] = deck(number(n), n) }
        func field(_ n: String, _ o: Int) -> [String: Any] { ["name": n, "ord": o, "font": "Arial", "size": 20, "media": [String](), "rtl": false, "sticky": false] }
        let models: [String: Any] = [
            "\(model)": [
                "id": model, "name": "Bulle", "type": 0, "mod": s, "usn": -1, "sortf": 0, "did": number(names.first ?? "Bulle"), "tags": [String](), "vers": [String](),
                "latexPre": "\\documentclass[12pt]{article}\n\\begin{document}\n", "latexPost": "\\end{document}", "req": [[0, "any", [0]] as [Any]],
                "css": ".card { font-family: -apple-system, Arial; font-size: 20px; text-align: center; }", "flds": [field("Recto", 0), field("Verso", 1)],
                "tmpls": [["name": "Carte 1", "ord": 0, "qfmt": "{{Recto}}", "afmt": "{{FrontSide}}\n\n<hr id=answer>\n\n{{Verso}}", "bqfmt": "", "bafmt": "", "did": NSNull()] as [String: Any]]
            ] as [String: Any]
        ]
        let conf: [String: Any] = [
            "activeDecks": [1], "addToCur": true, "collapseTime": 1200, "curDeck": 1, "curModel": "\(model)", "dueCounts": true, "estTimes": true, "newBury": true, "newSpread": 0,
            "nextPos": l.count + 1, "sortBackwards": false, "sortType": "noteFld", "timeLim": 0
        ]
        let dconf: [String: Any] = [
            "1": [
                "id": 1, "name": "Default", "autoplay": true, "maxTaken": 60, "mod": 0, "replayq": true, "timer": 0, "usn": 0,
                "lapse": ["delays": [10], "leechAction": 0, "leechFails": 8, "minInt": 1, "mult": 0] as [String: Any],
                "new": ["bury": true, "delays": [1, 10], "initialFactor": 2500, "ints": [1, 4, 7], "order": 1, "perDay": 20, "separate": true] as [String: Any],
            "rev": ["bury": true, "ease4": 1.3, "fuzz": 0.05, "ivlFct": 1, "maxIvl": 36500, "minSpace": 1, "perDay": 100] as [String: Any]] as [String: Any]]
        do {
            let db = try Base(dir.appending(path: "collection.anki2"), write: true)
            try db.run(schema); try db.run("BEGIN")
            try db.ask("INSERT INTO col VALUES(1,?,?,?,11,0,0,0,?,?,?,?,'{}')", [day, s * 1000, s * 1000, try json(conf), try json(models), try json(decks), try json(dconf)])
            for (i, c) in l.enumerated() {
                let id = s * 1000 + i, a = html(c.front, c.pic), b = html(c.back, c.picBack), first = plain(a), sum = Insecure.SHA1.hash(data: Data(first.utf8)).prefix(4).reduce(0) { $0 << 8 | Int($1) }
                let guid = c.origin.isEmpty ? c.id.uuidString : c.origin, learnt = c.step >= 1, due = learnt ? max(0, Int((c.next.timeIntervalSince1970 - Double(day)) / 86_400)) : i + 1
                try db.ask("INSERT INTO notes VALUES(?,?,?,?,-1,'',?,?,?,0,'')", [id, guid, model, s, a + "\u{1f}" + b, first, sum])
                try db.ask(
                    "INSERT INTO cards VALUES(?,?,?,0,?,-1,?,?,?,?,?,?,0,0,0,0,0,'')",
                    [id, id, number(c.deck.nilIfEmpty ?? "Bulle"), s, learnt ? 2 : 0, learnt ? 2 : 0, due, learnt ? Int(c.step.rounded()) : 0, learnt ? Int(c.ease * 1000) : 0, learnt ? 1 : 0])
            }
            try db.run("COMMIT")
        }
        var media: [String: String] = [:]
        for p in Set(l.flatMap { [$0.pic, $0.picBack] }).filter({ !$0.isEmpty }).sorted() { let k = "\(media.count)"; if (try? FileManager.default.copyItem(at: from.appending(path: p), to: dir.appending(path: k))) != nil { media[k] = p } }
        try json(media).write(to: dir.appending(path: "media"), atomically: true, encoding: .utf8)
        let zip = dir.appending(path: "paquet.apkg")
        _ = tool(
            "/usr/bin/zip", ["-q", "-X", "-j", zip.path, dir.appending(path: "collection.anki2").path, dir.appending(path: "media").path] + media.keys.sorted().map { dir.appending(path: $0).path })
        guard FileManager.default.fileExists(atPath: zip.path) else { throw Bad(why: "Le paquet n'a pas pu être créé.") }
        if FileManager.default.fileExists(atPath: to.path) { _ = try FileManager.default.replaceItemAt(to, withItemAt: zip) } else { try FileManager.default.moveItem(at: zip, to: to) }
    }
    /// Attend la fin de l'outil : à n'appeler que hors du fil principal.
    private static func tool(_ p: String, _ a: [String]) -> String {
        let t = Process(), o = Pipe(); t.executableURL = URL(fileURLWithPath: p); t.arguments = a; t.standardOutput = o; t.standardError = FileHandle.nullDevice; t.standardInput = FileHandle.nullDevice
        guard (try? t.run()) != nil else { return "" }; let d = o.fileHandleForReading.readDataToEndOfFile(); t.waitUntilExit(); return String(decoding: d, as: UTF8.self)
    }

    // MARK: Boutons

    static func bring() {
        guard let u = AskMore.files("Choisis un paquet Anki (.apkg)", many: false).first else { return }
        Toast.show("rectangle.on.rectangle.angled", "Lecture du paquet…", seconds: 30)
        DispatchQueue.global(qos: .userInitiated).async {
            let r = Result { try read(u) }
            DispatchQueue.main.async {
                switch r {
                case .success(let l): let m = merge(Cards.shared.list, l); Cards.shared.list = m.list; Toast.show("checkmark", "\(m.added) fiches ajoutées" + (m.changed > 0 ? ", \(m.changed) mises à jour" : ""), seconds: 5)
                case .failure(let e): Toast.show("xmark.octagon", (e as? Bad)?.why ?? "Ce paquet est abîmé ou d'un format inconnu.", seconds: 7)
                }
            }
        }
    }
    static func share(_ deck: String? = nil) {
        let l = Cards.shared.list.filter { deck == nil || $0.deck == deck }; guard !l.isEmpty else { Toast.show("rectangle.on.rectangle", "Aucune fiche à exporter"); return }
        guard let u = AskMore.save((deck ?? "Fiches de Bulle").replacingOccurrences(of: "/", with: "-") + ".apkg") else { return }
        DispatchQueue.global(qos: .userInitiated).async {
            let r = Result { try write(l, to: u) }
            DispatchQueue.main.async {
                if case .success = r {
                    Toast.show("checkmark", "\(l.count) fiches dans le paquet", seconds: 6, button: "Montrer") { NSWorkspace.shared.activateFileViewerSelecting([u]) }
                } else {
                    Toast.show("xmark.octagon", "Le paquet n'a pas pu être créé.")
                }
            }
        }
    }

    private static let schema = """
    CREATE TABLE col (id integer primary key, crt integer not null, mod integer not null, scm integer not null, ver integer not null, dty integer not null, usn integer not null, ls integer not null, conf text not null, models text not null, decks text not null, dconf text not null, tags text not null);
    CREATE TABLE notes (id integer primary key, guid text not null, mid integer not null, mod integer not null, usn integer not null, tags text not null, flds text not null, sfld integer not null, csum integer not null, flags integer not null, data text not null);
    CREATE TABLE cards (id integer primary key, nid integer not null, did integer not null, ord integer not null, mod integer not null, usn integer not null, type integer not null, queue integer not null, due integer not null, ivl integer not null, factor integer not null, reps integer not null, lapses integer not null, left integer not null, odue integer not null, odid integer not null, flags integer not null, data text not null);
    CREATE TABLE revlog (id integer primary key, cid integer not null, usn integer not null, ease integer not null, ivl integer not null, lastIvl integer not null, factor integer not null, time integer not null, type integer not null);
    CREATE TABLE graves (usn integer not null, oid integer not null, type integer not null);
    CREATE INDEX ix_notes_usn on notes (usn); CREATE INDEX ix_cards_usn on cards (usn); CREATE INDEX ix_revlog_usn on revlog (usn); CREATE INDEX ix_cards_nid on cards (nid); CREATE INDEX ix_cards_sched on cards (did, queue, due); CREATE INDEX ix_revlog_cid on revlog (cid); CREATE INDEX ix_notes_csum on notes (csum);
    """
}
