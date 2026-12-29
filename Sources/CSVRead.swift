import Foundation

/// Ce que l'utilisateur impose quand un fichier peut se lire de deux façons. Nil : Bulle choisit d'après tout le fichier, et le dit.
struct CSVWish: Equatable {
    var decimal: UInt8?      // CSVSigns.comma ou CSVSigns.dot
    var monthFirst: Bool?      // 03/04/2026 : 4 mars
    var tick: Double?      // secondes par unité d'un temps écoulé
}

/// Un tableau de mesures lu dans un fichier. Les temps sont en secondes : depuis 1970 à l'heure du fichier, ou depuis le début de l'essai.
struct CSVTable {
    enum Clock { case none, date, elapsed }
    struct Column {
        var name = "", unit = ""
        var values: [Double] = []
        var missing = 0, unreadable = 0, text = false
        var examples: [String] = []
        var unsure = false      // des cases comme « 1,532 » se lisent de deux façons, et rien dans le fichier ne tranche
    }
    var columns: [Column] = [], time: [Double] = [], clock = Clock.none, timeName = ""
    var dayless = false      // des heures sans date : le jour 1 est inconnu
    var separator = "", decimal = "", encoding = "", rows = 0, skipped = 0, short = 0, badTimes = 0
    /// Décalage entre les heures montrées et l'heure universelle, en secondes, quand le fichier le dit. Nil : l'heure du lieu, sans précision.
    var offset: Int?
    /// Signe décimal retenu pour des cases comme « 1,532 ». Nil : aucune case ne se lit de deux façons.
    var twoWays: UInt8?
    /// Ordre retenu pour des dates comme 03/04/2026. Nil : le fichier ne laisse pas le choix.
    var monthFirst: Bool?
    /// Secondes par unité d'un temps écoulé. Nil : unité écrite, mais inconnue.
    var tick: Double?
    var timeless: Bool { clock == .elapsed && tick == nil }
    /// Une des lectures repose sur une supposition.
    var unsure = false
    /// Ce qu'il faut savoir avant de croire les chiffres.
    var notes: [String] = []
    /// Les premières lignes telles qu'elles sont écrites, pour voir le contenu sans ouvrir le fichier.
    var preview: [[String]] = []
    /// Où est passée une colonne après une autre lecture du même fichier. Deux colonnes peuvent porter le même nom : la place compte d'abord.
    func find(_ c: Column, at i: Int) -> Int? {
        let same = plotted.filter { columns[$0].name == c.name && columns[$0].unit == c.unit }
        return same.contains(i) ? i : same.first
    }
    /// Colonnes qui se tracent.
    var plotted: [Int] { columns.indices.filter { !columns[$0].text && columns[$0].missing + columns[$0].unreadable < columns[$0].values.count } }
}

/// Lecture d'un fichier .csv, .tsv ou .txt : séparateur, virgule, encodage, en-tête, unités et dates trouvés tout seuls.
/// Tout se fait sur les octets, sans créer un texte par case : 200 000 lignes tiennent en moins d'une seconde.
enum CSVRead {
    static let maxBytes = 400_000_000, maxRows = 2_000_000, maxColumns = 256, maxCells = 30_000_000
    private static let comma = CSVSigns.comma

    /// Pourquoi un fichier ne sera pas lu, ou nil.
    static func refusal(_ u: URL) -> String? {
        guard let size = (try? u.resourceValues(forKeys: [.fileSizeKey]))?.fileSize else { return trWith("Fichier introuvable : {1}", u.lastPathComponent) }
        return size <= maxBytes ? nil : trWith("Ce fichier fait {1} : Bulle s'arrête à {2}.", Fmt.bytes(Double(size)), Fmt.bytes(Double(maxBytes)))
    }
    static func open(_ u: URL, _ wish: CSVWish = CSVWish(), stop: () -> Bool = { false }) -> CSVTable? {
        // Une copie, jamais une image du disque en mémoire : un fichier vidé pendant sa lecture ferait quitter Bulle.
        guard refusal(u) == nil, let d = try? Data(contentsOf: u) else { return nil }
        return read(d, wish, stop: stop)
    }

    static func read(_ d: Data, _ wish: CSVWish = CSVWish(), stop: () -> Bool = { false }) -> CSVTable? {
        guard !d.isEmpty, d.count <= maxBytes else { return nil }
        let (bytes, encoding) = CSVBytes.decode(d)
        return bytes.withUnsafeBufferPointer { b in
            guard let p = b.baseAddress, b.count > 0 else { return nil }
            let all = CSVLines(p, b.count), sample = all.sample(400)
            guard let sep = separator(all, sample) else { return nil }
            guard var shape = CSVShape.find(all, sample, sep, wish) else { return nil }
            guard var got = fill(all, shape, stop) else { return nil }
            // L'échantillon ne voit que le début. Le signe décimal, puis l'ordre des dates, se jugent sur le fichier entier.
            let signs = decide(got, shape, wish)
            if signs.indices.contains(where: { signs[$0].decimal != shape.decimals[$0] && got.signs[$0].maybe > 0 }) {
                shape.decimals = signs.map(\.decimal)
                guard let again = fill(all, shape, stop) else { return nil }
                got = again
            }
            var tied: Int?      // ligne dont la date change d'un ordre à l'autre, sans que rien ne tranche
            if wish.monthFirst == nil, got.other > got.proved || got.dayMonth && got.other + got.proved == 0 {
                shape.monthFirst.toggle()
                guard let flipped = fill(all, shape, stop) else { return nil }
                // Rien ne prouve l'ordre : le bon est celui qui donne la suite la plus continue.
                // À égalité, l'ordre français, sauf si les heures sont en AM et PM, ou si un fichier à virgules, sans décimale française,
                // donnerait un relevé par mois au lieu d'un par jour.
                let a = CSVStamp.breaks(got.table.time), b = CSVStamp.breaks(flipped.table.time)
                func abroad() -> Bool {
                    got.half || sep.byte == comma && !got.signs.contains { $0.sureComma > 0 } && CSVStamp.monthly(got.table.time)
                }
                if got.other == 0, !CSVStamp.settled(got.table.time, a, b) {
                    tied = zip(got.table.time, flipped.table.time).enumerated().first { $0.element.0 != $0.element.1 }?.offset
                }
                if got.other > 0 || b < a || a == b && abroad() {
                    got = flipped
                } else {
                    shape.monthFirst.toggle()
                }
            }
            var t = got.table
            t.encoding = encoding
            t.preview = sample.prefix(200).map { r in all.strings(min(40, all.cells(r.0, r.1, sep))) }
            mark(&t, got, shape, signs, all)
            if got.dayMonth, got.proved == 0 { t.monthFirst = shape.monthFirst }
            if let day = tied.flatMap({ t.time[safe: $0] }) {
                let c = FigureClock.civil(Int(near: (day / 86_400).rounded(.down))), pair = shape.monthFirst ? [c.month, c.day] : [c.day, c.month]
                t.unsure = true
                t.notes.append(
                    trWith(
                        shape.monthFirst ? "Dates lues mois/jour, sans preuve : « {1} » est le {2}."
                            : "Dates lues jour/mois, sans preuve : « {1} » est le {2}.",
                        pair.map(FigureClock.two).joined(separator: "/"), FigureClock.day(day)))
            }
            finish(&t, shape)
            return t.rows > 0 && !t.columns.isEmpty ? t : nil
        }
    }

    // MARK: Séparateur

    /// Celui qui donne le même nombre de colonnes sur le plus de lignes. La virgule passe en dernier : elle sert aussi de décimale.
    private static func separator(_ l: CSVLines, _ s: [(Int, Int)]) -> CSVSplit? {
        guard !s.isEmpty else { return nil }
        let body = Array(s.suffix(max(1, s.count * 2 / 3)))
        var best: (split: CSVSplit, score: Double)?
        for (k, c) in [";", "\t", "|", ",", " "].enumerated() {
            let split = CSVSplit(byte: UInt8(ascii: Unicode.Scalar(c)!), collapse: c == " ")
            var seen: [Int: Int] = [:]
            for r in body { seen[l.cells(r.0, r.1, split), default: 0] += 1 }
            guard let m = seen.filter({ $0.key > 1 }).max(by: { ($0.value, $0.key) < ($1.value, $1.key) }) else { continue }
            if c == ",", onlyDecimals(l, s, split) { continue }
            let score = Double(m.value) / Double(body.count) - Double(k) * 0.04
            if score > (best?.score ?? 0.25) { best = (split, score) }
        }
        return best?.split ?? CSVSplit(byte: 0, collapse: false)      // une seule colonne
    }
    /// « 1,5 » sur chaque ligne, sans virgule dans l'en-tête : une colonne de nombres français.
    private static func onlyDecimals(_ l: CSVLines, _ s: [(Int, Int)], _ split: CSVSplit) -> Bool {
        guard s.count > 1, l.cells(s[0].0, s[0].1, split) == 1, l.text(s[0].0, s[0].1).contains(where: \.isLetter) else { return false }
        return s.dropFirst().allSatisfy { l.cells($0.0, $0.1, split) <= 2 && CSVBytes.number(l.p, $0.0, $0.1, comma).isFinite }
    }

    // MARK: Lecture complète

    /// Une lecture du fichier entier, et les preuves qu'elle a rencontrées.
    private struct Pass {
        var table = CSVTable()
        var signs: [CSVSigns] = []      // une par colonne du fichier
        /// Dates qui n'existent que dans l'ordre choisi, et que dans l'autre. `dayMonth` : il y a des dates comme 03/04/2026. `half` : AM ou PM.
        var proved = 0, other = 0, dayMonth = false, half = false
    }
    private static func fill(_ l: CSVLines, _ s: CSVShape, _ stop: () -> Bool) -> Pass? {
        var o = Pass(signs: Array(repeating: CSVSigns(), count: s.count)), t = CSVTable()
        let kept = s.kinds.indices.filter { $0 != s.timeColumn && $0 != s.hourColumn }
        var values = kept.map { _ in [Double]() }, time: [Double] = [], at = s.start
        let limit = min(maxRows, maxCells / max(1, kept.count)), guess = min(limit, (l.count - s.start) / max(8, s.lineLength) + 16)
        for i in values.indices { values[i].reserveCapacity(guess) }
        time.reserveCapacity(guess)
        var missing = kept.map { _ in 0 }, bad = missing, midnight = 0.0, before = Double.nan
        while let line = l.next(&at) {
            if line.0 == line.1 { continue }
            let n = l.cells(line.0, line.1, s.split)
            if n != s.count {
                // Une ligne trop courte reste utile si elle commence par son heure ; un pied de page, non.
                let dated = s.timeColumn == 0 && n > 1 && CSVStamp.read(l.p, l.from[0], l.to[0], monthFirst: s.monthFirst) != nil
                if n < s.count, !dated {
                    t.skipped += 1
                    continue
                }
                t.short += 1
            }
            if s.timeColumn >= 0 {
                var v = Double.nan
                if s.timeColumn < n { v = instant(l, s, n, &o) }
                if v.isFinite, s.wraps {      // heures seules : après 23:59 vient le jour suivant, ou la veille si le fichier remonte le temps
                    if s.falls ? v > before : v < before { midnight += s.falls ? -86_400 : 86_400 }
                    before = v
                    v += midnight
                }
                guard v.isFinite else {
                    t.badTimes += 1
                    continue
                }
                time.append(v)
            }
            var k = 0
            while k < kept.count {
                let c = kept[k]
                if s.kinds[c] == .text {
                    k += 1
                    continue
                }
                let v = c < n ? CSVBytes.number(l.p, l.from[c], l.to[c], s.decimals[c], &o.signs[c]) : .nan
                if v.isFinite {
                    values[k].append(v)
                } else {
                    values[k].append(.nan)
                    if v.isNaN { missing[k] += 1 } else { bad[k] += 1 }
                }
                k += 1
            }
            t.rows += 1
            if t.rows & 4095 == 0, stop() { return nil }
            if t.rows >= limit {
                t.notes.append(trWith("Lecture arrêtée à {1} lignes.", Fmt.n(Double(limit), 9)))
                break
            }
        }
        t.time = time
        for (k, c) in kept.enumerated() {
            var x = CSVTable.Column(
                name: s.names[c], unit: s.units[c], values: values[k], missing: missing[k], unreadable: bad[k], text: s.kinds[c] == .text,
                examples: s.examples[c])
            // Presque rien de lisible : c'était du texte.
            if !x.text, bad[k] > t.rows / 2 {
                x.text = true
                x.values = []
            }
            t.columns.append(x)
        }
        o.table = t
        return o
    }
    private static func instant(_ l: CSVLines, _ s: CSVShape, _ n: Int, _ o: inout Pass) -> Double {
        let c = s.timeColumn
        if s.clock == .elapsed || s.epoch > 0 || s.serial {
            let v = CSVBytes.number(l.p, l.from[c], l.to[c], s.decimals[c], &o.signs[c])
            // Excel compte les jours depuis le 30 décembre 1899. Arrondi à la milliseconde : dix minutes ne s'écrivent pas juste en jours.
            if s.serial { return ((v - 25_569) * 86_400_000).rounded() / 1000 }
            return s.epoch > 0 ? v / s.epoch : v * (s.tick ?? 1)
        }
        guard var x = CSVStamp.read(l.p, l.from[c], l.to[c], monthFirst: s.monthFirst) else {
            if CSVStamp.read(l.p, l.from[c], l.to[c], monthFirst: !s.monthFirst) != nil { o.other += 1 }
            return .nan
        }
        if x.first > 0 {
            o.dayMonth = true
            if (s.monthFirst ? x.second : x.first) > 12 { o.proved += 1 }
        }
        if s.hourColumn >= 0 {
            guard s.hourColumn < n, let h = CSVStamp.read(l.p, l.from[s.hourColumn], l.to[s.hourColumn], monthFirst: s.monthFirst), !h.dated else {
                return .nan
            }
            x.seconds = h.seconds
            x.half = h.half
        }
        if x.half { o.half = true }
        // Avec un fuseau écrit, tout est ramené au plus petit décalage vu : l'heure d'hiver du lieu.
        let shift = x.offset.map { Double((s.offset ?? 0) - $0) } ?? 0
        return Double(x.day) * 86_400 + x.seconds + shift
    }

    /// Signe décimal de chaque colonne, d'après toutes ses cases.
    private static func decide(_ o: Pass, _ s: CSVShape, _ wish: CSVWish) -> [(decimal: UInt8, unsure: Bool)] {
        if let d = wish.decimal { return o.signs.map { _ in (d, false) } }
        var file = CSVSigns()
        for x in o.signs { file.add(x) }
        return o.signs.map { $0.decide(file: file, split: s.split.byte) }
    }

    // MARK: Contrôles après lecture

    /// Ce qui a été retenu pour les décimales, colonne par colonne. Une supposition est écrite avec un exemple du fichier.
    private static func mark(_ t: inout CSVTable, _ o: Pass, _ s: CSVShape, _ signs: [(decimal: UInt8, unsure: Bool)], _ l: CSVLines) {
        let kept = s.kinds.indices.filter { $0 != s.timeColumn && $0 != s.hourColumn }
        var used: Set<UInt8> = [], told = 0, more: [String] = []
        for c in s.kinds.indices {
            let x = o.signs[c], k = kept.firstIndex(of: c)
            if k == nil && (s.clock == .date && s.epoch == 0 && !s.serial) || k.map({ t.columns[$0].text }) == true { continue }
            if x.sureComma + x.sureDot + x.maybe > 0 { used.insert(signs[c].decimal) }
            if x.maybe > 0, t.twoWays == nil { t.twoWays = signs[c].decimal }
            if let k { t.columns[k].unsure = signs[c].unsure }
            guard signs[c].unsure, x.maybe > 0 else { continue }
            t.unsure = true
            told += 1
            guard told < 4 else {
                more.append("« \(s.names[c]) »")
                continue
            }
            let example = l.text(x.from, x.to).trimmingCharacters(in: .whitespaces), v = CSVBytes.value(example, signs[c].decimal)
            t.notes.append(
                abs(v) < 1000
                    ? trWith("Colonne « {1} » : « {2} » est lu avec trois décimales, sans preuve dans le fichier.", s.names[c], example)
                    : trWith("Colonne « {1} » : « {2} » est lu {3}, avec un séparateur de milliers, sans preuve dans le fichier.", s.names[c],
                        example, Fmt.n(v, 9)))
        }
        if !more.isEmpty { t.notes.append(trWith("Même doute, sans preuve dans le fichier, pour : {1}.", more.joined(separator: ", "))) }
        t.decimal = used.count > 1 ? tr("virgule ou point selon la colonne") : used.first.map { String(UnicodeScalar($0)) } ?? ""
    }
    private static func finish(_ t: inout CSVTable, _ s: CSVShape) {
        t.separator = s.split.name
        t.clock = s.timeColumn >= 0 ? s.clock : .none
        t.dayless = s.wraps
        t.timeName = s.timeColumn >= 0 ? s.names[s.timeColumn] : ""
        t.offset = t.clock == .date && !s.wraps ? s.offset : nil
        if s.fewer > 0, let last = t.columns.last, last.missing < t.rows {
            t.unsure = true
            t.notes.append(
                trWith(
                    "L'en-tête a {1} colonnes et les lignes {2} : la virgule sert peut-être aussi de décimale. Enregistre le fichier avec « ; ».", "\(s.fewer)",
                    "\(s.count)"))
        }
        if t.clock == .elapsed {
            t.tick = s.tick
            if s.tick == nil {
                t.notes.append(trWith("Unité du temps non reconnue dans « {1} » : choisis-la, rien n'est calculé en attendant.", said(s)))
            } else if s.tickGuessed {
                t.unsure = true
                t.notes.append(trWith("Colonne « {1} » prise pour un temps en secondes : aucune unité n'est écrite.", t.timeName))
            }
        }
        if let d = s.rival, t.clock == .elapsed {
            t.unsure = true
            t.notes.append(
                trWith("Colonne « {1} » lue comme un temps écoulé, d'après son unité. En dates Unix, elle commencerait le {2}.", t.timeName, FigureClock.day(d)))
        }
        if let d = s.early, t.clock == .date {
            t.unsure = true
            t.notes.append(
                trWith(
                    "Colonne « {1} » lue comme des dates Unix, à partir du {2}. Si c'est un compteur, écris son unité dans son nom, par exemple « time_ms ».",
                    t.timeName, FigureClock.day(d)))
        }
        guard t.clock != .none, t.time.count > 1 else { return }
        reverse(&t)
        if t.clock == .date, !s.zoned, s.epoch == 0, !s.wraps, s.offset == nil, CSVStamp.winter(&t.time) {
            t.notes.append(tr("Changement d'heure repéré : les heures d'été sont ramenées à l'heure d'hiver, pour garder les vraies durées."))
        }
        if s.epoch > 0 {
            t.notes.append(tr("Dates Unix : heures montrées en UTC."))
        } else if s.zoned {
            t.notes.append(trWith("Fuseau écrit dans le fichier : heures montrées en UTC{1}.", CSVStamp.zone(s.offset ?? 0)))
        } else if let z = t.offset {
            t.notes.append(trWith("Heures du fichier en UTC{1}, montrées telles quelles.", CSVStamp.zone(z)))
        }
        if s.serial { t.notes.append(tr("Dates écrites en numéros de jour d'Excel.")) }
        guard steps(t.time).down > 0 else { return }
        let time = t.time, order = time.indices.sorted { (time[$0], $0) < (time[$1], $1) }
        t.time = order.map { time[$0] }
        for k in t.columns.indices where !t.columns[k].text {
            let v = t.columns[k].values
            t.columns[k].values = order.map { v[$0] }
        }
        t.notes.append(tr("Les lignes n'étaient pas dans l'ordre du temps : elles ont été triées."))
    }
    /// Combien de fois le temps avance et recule d'une ligne à l'autre.
    private static func steps(_ t: [Double]) -> (up: Int, down: Int) {
        var up = 0, down = 0, i = 1
        t.withUnsafeBufferPointer { b in
            while i < b.count {
                if b[i] < b[i - 1] { down += 1 } else if b[i] > b[i - 1] { up += 1 }
                i += 1
            }
        }
        return (up, down)
    }
    /// L'unité telle qu'elle est écrite, ou le nom de la colonne.
    private static func said(_ s: CSVShape) -> String {
        guard s.timeColumn >= 0 else { return "" }
        return s.units[s.timeColumn].isEmpty ? s.names[s.timeColumn] : s.names[s.timeColumn] + " (" + s.units[s.timeColumn] + ")"
    }
    /// Un fichier du plus récent au plus ancien est retourné d'abord : l'heure répétée d'octobre ne se comprend que dans le sens du temps.
    private static func reverse(_ t: inout CSVTable) {
        let n = steps(t.time)
        guard n.down > n.up else { return }
        t.time.reverse()
        for k in t.columns.indices where !t.columns[k].text { t.columns[k].values.reverse() }
        // Des heures seules comptées en remontant : le premier jour redevient le jour 1.
        if t.dayless, let a = t.time.first, a < 0 {
            let days = (a / 86_400).rounded(.down) * 86_400
            t.time = t.time.map { $0 - days }
        }
        t.notes.append(tr("Fichier du plus récent au plus ancien : les lignes ont été retournées."))
    }
}
