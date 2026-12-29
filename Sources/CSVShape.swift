import Foundation

struct CSVSplit {
    var byte: UInt8, collapse: Bool      // collapse : plusieurs espaces de suite n'en font qu'un
    var name: String { byte == 0 ? tr("aucun") : byte == 9 ? tr("tabulation") : byte == 32 ? tr("espace") : String(UnicodeScalar(byte)) }
}

/// Ce que l'échantillon des 400 premières lignes apprend du fichier. Les choix douteux sont revus sur le fichier entier par CSVRead.
struct CSVShape {
    enum Kind { case number, date, hour, text }
    var split: CSVSplit, count = 0, start = 0, lineLength = 20
    var names: [String] = [], units: [String] = [], kinds: [Kind] = [], examples: [[String]] = []
    var decimals: [UInt8] = []      // un signe décimal par colonne
    var monthFirst = false
    var timeColumn = -1, hourColumn = -1, clock = CSVTable.Clock.none
    var tick: Double? = 1.0      // secondes par unité d'un temps écoulé ; nil : unité écrite mais inconnue
    var tickGuessed = false      // aucune unité écrite : secondes supposées
    var epoch = 0.0      // 1 : secondes depuis 1970 ; 1000 : millisecondes ; jusqu'aux nanosecondes
    /// Première date d'une colonne qui se lit comme un compteur ou comme des dates Unix : `early` si ce sont des dates d'avant 2000,
    /// `rival` si l'unité écrite en fait un compteur alors qu'elle donnerait des dates d'aujourd'hui.
    var early: Double?, rival: Double?
    var serial = false      // numéros de jour d'Excel
    var wraps = false, falls = false      // heures sans date ; `falls` : de la plus récente à la plus ancienne
    var zoned = false, offset: Int?      // décalage avec l'heure universelle, quand le fichier le dit
    var pvgis = false
    /// Colonnes de l'en-tête, s'il en a moins que les lignes : la virgule sert peut-être deux fois.
    var fewer = 0

    static func find(_ l: CSVLines, _ sample: [(Int, Int)], _ split: CSVSplit, _ wish: CSVWish) -> CSVShape? {
        var s = CSVShape(split: split), rows: [[String]] = [], counts: [Int: Int] = [:]
        for r in sample {
            let n = l.cells(r.0, r.1, split)
            rows.append(l.strings(n))
            counts[n, default: 0] += 1
        }
        // Un long préambule d'une seule colonne ne doit pas l'emporter sur le tableau qui suit.
        let several = counts.filter { $0.key > 1 && $0.value > 1 }
        guard let n = (several.isEmpty ? counts : several).max(by: { ($0.value, $0.key) < ($1.value, $1.key) })?.key, n > 0, n <= CSVRead.maxColumns else {
            return nil
        }
        s.count = n
        func like(_ x: String) -> Bool { x.contains(where: \.isNumber) && (CSVBytes.value(x).isFinite || CSVStamp.of(x) != nil) }
        // Les données commencent à la première ligne faite surtout de nombres ou de dates, suivie d'une autre du même genre.
        func data(_ i: Int) -> Bool {
            guard let r = rows[safe: i], r.count == n else { return false }
            let full = r.filter { !$0.isEmpty }, good = full.filter(like).count
            return good > 0 && good * 2 >= full.count || n > 1 && r.first.map { CSVStamp.of($0) != nil } == true
        }
        guard let first = rows.indices.first(where: { data($0) && (data($0 + 1) || $0 == rows.count - 1 || $0 > 0 && data($0 + 2)) }) else { return nil }
        s.start = sample[first].0
        s.lineLength = max(4, (sample.last!.1 - s.start) / max(1, sample.count - first))
        s.pvgis = rows[..<first].contains { r in r.contains { $0.hasPrefix("G(") || $0.contains("PVGIS") || $0.hasPrefix("Radiation database") } }
        let body = rows[first...].filter { $0.count == n }
        s.title(rows, first)
        s.examples = (0..<n).map { c in Array(body.lazy.map { $0[c] }.filter { !$0.isEmpty }.prefix(3)) }
        s.decide(body, wish)
        return s
    }

    /// Noms et unités : la ligne juste avant les données, ou les deux si la seconde ne contient que des unités.
    private mutating func title(_ rows: [[String]], _ first: Int) {
        names = (0..<count).map { trWith("Colonne {1}", "\($0 + 1)") }
        units = Array(repeating: "", count: count)
        guard first > 0, let up = rows[safe: first - 1], up.contains(where: { $0.contains(where: \.isLetter) }) else { return }
        if split.byte == CSVSigns.comma, up.count > 1, up.count < count { fewer = up.count }
        guard up.count > count / 2 else { return }
        var heads = up
        let unit = up.allSatisfy { $0.count <= 12 && ($0.isEmpty || $0.first == "[" || $0.first == "(" || CSVUnits.row($0)) }
        if unit, first > 1, let above = rows[safe: first - 2], above.count > count / 2 {
            heads = above
            for i in 0..<min(count, up.count) { units[i] = CSVUnits.bare(up[i]) }
        }
        for i in 0..<min(count, heads.count) where !heads[i].isEmpty {
            names[i] = String(heads[i].prefix(80))
            // « Puissance (kW) », « P [W] », « P_kW ». « G(i) » et « Pompe (cave) » restent des noms.
            if units[i].isEmpty, let m = heads[i].firstMatch(of: /[\(\[]\s*([^\)\]]{1,14}?)\s*[\)\]]\s*$/), CSVUnits.valid(String(m.1)) {
                units[i] = String(m.1)
                names[i] = String(heads[i][..<m.range.lowerBound]).trimmingCharacters(in: .whitespaces)
                if names[i].isEmpty { names[i] = heads[i] }
            } else if units[i].isEmpty, let w = heads[i].split(whereSeparator: { "_ ".contains($0) }).last, heads[i].count > w.count,
                CSVUnits.ends.contains(String(w))
            {
                units[i] = String(w)
            } else if units[i].isEmpty, pvgis {
                units[i] = CSVUnits.pvgis(heads[i])
            }
        }
    }

    private mutating func decide(_ body: [[String]], _ wish: CSVWish) {
        var signs = Array(repeating: CSVSigns(), count: count), file = CSVSigns()
        for r in body.prefix(400) {
            for c in 0..<count where CSVStamp.of(r[c])?.dated != true { _ = CSVBytes.value(r[c], CSVSigns.dot, &signs[c]) }
        }
        for s in signs { file.add(s) }
        decimals = signs.map { wish.decimal ?? $0.decide(file: file, split: split.byte).decimal }
        for c in 0..<count {
            let v = Array(body.lazy.map { $0[c] }.filter { !$0.isEmpty }.prefix(200)), n = v.count
            let stamps = v.compactMap(CSVStamp.of), dated = stamps.filter(\.dated).count
            let read = v.map { [d = decimals[c]] in CSVBytes.value($0, d) }, numbers = read.filter(\.isFinite).count,
                words = read.filter { $0 == .infinity }.count
            // « 20260301 » seul est un nombre, sauf si la colonne s'appelle « date ».
            let compact = numbers == n && !CSVUnits.fold(names[c]).contains(/date|jour|day|time|heure/)
            if n > 0, dated * 5 >= n * 4, !compact {
                kinds.append(.date)
            } else if n > 0, stamps.count * 5 >= n * 4, dated == 0, numbers * 2 < n {
                kinds.append(.hour)
            } else if words * 2 > n {
                kinds.append(.text)
            } else {
                kinds.append(.number)
            }
        }
        time(body)
        if let t = wish.tick, clock == .elapsed { (tick, tickGuessed) = (t, false) }
        if let m = wish.monthFirst { monthFirst = m }
    }

    /// Quelle colonne donne le temps : une date, une date et une heure à part, des heures seules, ou un temps écoulé.
    private mutating func time(_ body: [[String]]) {
        if let d = kinds.firstIndex(of: .date) {
            timeColumn = d
            clock = .date
            let all = body.prefix(400).compactMap { CSVStamp.of($0[d]) }
            if !all.contains(where: \.timed), let h = kinds.firstIndex(of: .hour) { hourColumn = h }
            monthFirst = all.contains { $0.second > 12 } && !all.contains { $0.first > 12 && $0.first < 32 }
            zoned = all.contains { $0.offset != nil }
            // Avec un fuseau écrit, tout est ramené au plus petit décalage vu. PVGIS donne toujours l'heure universelle.
            let said = CSVUnits.offset(names[d]) ?? (hourColumn < 0 ? nil : CSVUnits.offset(names[hourColumn]))
            offset = zoned ? all.compactMap(\.offset).min() ?? 0 : pvgis ? 0 : said
        } else if let h = kinds.firstIndex(of: .hour) {
            timeColumn = h
            clock = .date
            wraps = true
            let v = body.compactMap { CSVStamp.of($0[h])?.seconds }, down = zip(v, v.dropFirst()).filter { $1 < $0 }.count
            falls = down * 2 > v.count - 1
        } else {
            elapsed(body)
        }
        for c in kinds.indices where c != timeColumn && c != hourColumn && kinds[c] != .number { kinds[c] = .text }
    }
    private static let epochs: [(range: ClosedRange<Double>, factor: Double)] = [
        (1e8...4.2e9, 1), (1e11...4.2e12, 1e3), (1e14...4.2e15, 1e6),
        (1e17...4.2e18, 1e9)
    ]
    private static let clocks = try? Regex(
        "^(?:t\\b|t_(?:ns|us|ms|s|sec|min|mn|h)\\b|(?:temps|times?|timestamp|datetime|horodat[a-z]*|epoch|duree|duration|elapsed|sec|secondes?|seconds?"
            + "|minutes?|heures?|hours?|jours?|days?|date|ts|unix)(?:\\b|_))")
    private mutating func elapsed(_ body: [[String]]) {
        for c in 0..<count where kinds[c] == .number && count > 1 {
            let v = body.map { CSVBytes.value($0[c], decimals[c]) }.filter(\.isFinite), name = CSVUnits.fold(names[c])
            guard v.count > 2, let a = v.first, let z = v.last else { continue }
            let called = Self.clocks.map { name.contains($0) } ?? false
            let u = CSVUnits.time(name: names[c], unit: units[c])
            rival = nil
            // « time_ms » à partir de 345678901 : quatre jours de marche en millisecondes, et non une date en secondes. L'unité écrite l'emporte.
            func fits(_ seconds: Double) -> Bool { u.seconds.map { abs($0 / seconds - 1) < 1e-6 } ?? true }
            // Une date peut se répéter ou descendre : les lignes seront remises dans l'ordre.
            if called, zip(v, v.dropFirst()).allSatisfy({ $0 <= $1 }) || zip(v, v.dropFirst()).allSatisfy({ $0 >= $1 }) {
                if let e = Self.epochs.first(where: { $0.range.contains(a) && $0.range.contains(z) }) {
                    let first = min(a, z) / e.factor
                    if fits(1 / e.factor) {
                        epoch = e.factor
                        if first < 946_684_800 { early = first }
                    } else if first >= 1e9 {
                        rival = first
                    }
                }
                // Une colonne « Date » pleine de nombres comme 45 292,5 : les jours comptés par Excel, de 1970 à 2100.
                if epoch == 0, fits(86_400), name.contains(/date|horodat|timestamp/), a >= 25_569, z >= 25_569, a < 73_051, z < 73_051 { serial = true }
                if epoch > 0 || serial {
                    timeColumn = c
                    clock = .date
                    offset = epoch > 0 ? 0 : CSVUnits.offset(names[c])
                    return
                }
            }
            guard zip(v, v.dropFirst()).allSatisfy({ $0 < $1 }), called || c == 0 && names[0] == trWith("Colonne {1}", "1") else { continue }
            timeColumn = c
            clock = .elapsed
            tick = u.written ? u.seconds : 1
            tickGuessed = !u.written
            return
        }
    }
}
