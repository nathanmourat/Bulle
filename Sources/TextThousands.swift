import Foundation

/// Milliers écrits avec une espace ordinaire : « 1 250,50 ». La même espace sépare aussi des nombres : « 10 200 300 ».
/// Tout le texte est regardé avant de choisir, car une erreur ici fausse les sommes. Une espace insécable, elle, est sans ambiguïté.
enum TextThousands {
    /// Ce qui suit un nombre : rien, un mot, une unité, une monnaie, ou une lettre collée qui en fait un nom (« 101b »).
    private enum After { case nothing, word, unit, money, stuck }
    /// Une suite de chiffres et ses décimales.
    private struct Block {
        let start: Int, whole: Int      // la partie entière : c[start..<whole]
        let digits: Int, decimals: Int
        /// « 0 » en tête : « 1 050 » ne peut pas être deux nombres.
        let zero: Bool
        /// Multiple de dix : « 10 200 300 » ressemble à une série écrite à la main.
        let round: Bool
        let opens: Bool, simple: Bool, year: Bool, plus: Bool, after: After
        /// Une seule espace ordinaire le sépare du nombre d'avant.
        var near = false
    }
    private typealias Item = ArraySlice<Block>
    private struct Row { var runs: [[Item]] = [], words = false }

    /// Début de chaque nombre écrit en groupes de trois chiffres, et fin de sa partie entière.
    /// `cell` : le texte est une case de tableau, qui ne contient d'habitude qu'une valeur.
    static func joins(_ c: [Character], cell: Bool = false) -> [Int: Int] {
        guard possible(c) else { return [:] }
        let rows = read(c), runs = rows.flatMap(\.runs), chains = runs.flatMap { $0 }.filter { $0.count > 1 }
        guard !chains.isEmpty else { return [:] }
        func all() -> [Int: Int] { table(chains) }
        if cell, runs.count == 1, runs[0].count == 1 { return all() }
        // « 2 000 » ou « 1 050 » quelque part : ce texte écrit bien ses milliers ainsi.
        if chains.contains(where: { $0.dropFirst().contains(where: \.zero) }) { return all() }
        var strict = false
        if rows.count > 1, rows.allSatisfy({ $0.runs.count == 1 }) {
            // Autant de nombres sur chaque ligne : c'est l'écriture qui donne des colonnes régulières qui est la bonne.
            let apart = Set(runs.map { $0.reduce(0) { $0 + $1.count } }), joined = Set(runs.map(\.count))
            if joined.count == 1, apart.count > 1 { return all() }
            if apart.count == 1 {
                if joined == [1], column(chains, blocks: apart.first ?? 0) { return all() }
                strict = true
            }
        }
        return table(rows.flatMap { r in r.runs.flatMap { choose($0, words: r.words, strict: strict) } })
    }
    private static func table(_ l: [Item]) -> [Int: Int] {
        Dictionary(l.compactMap { i in i.first.flatMap { a in i.last.map { (a.start, $0.whole) } } }, uniquingKeysWith: { a, _ in a })
    }
    /// Une colonne de nombres seuls sur leur ligne. Trois groupes de trois chiffres peuvent aussi être trois colonnes : dans le doute, rien n'est groupé.
    private static func column(_ l: [Item], blocks: Int) -> Bool {
        blocks == 2 || l.contains { ($0.first?.digits ?? 3) < 3 } && !l.allSatisfy { $0.allSatisfy(\.round) }
    }
    /// Une suite de nombres séparés par une seule espace : ceux qu'il faut grouper.
    private static func choose(_ run: [Item], words: Bool, strict: Bool) -> [Item] {
        let chains = run.filter { $0.count > 1 }
        guard let first = chains.first, let a = first.first, let end = first.last else { return [] }
        if run.count > 1 {
            // Des montants à deux décimales, un prix après une quantité, une valeur après une année.
            let sums = chains.allSatisfy { $0.last?.decimals == 2 }, prices = chains.allSatisfy { $0.last?.after == .money }
            let sure =
                sums && run.allSatisfy { $0.last?.decimals == 2 } || words && (sums || prices)
                || run.allSatisfy { $0.count > 1 || $0.first?.year == true } && chains.count < run.count
            return sure ? chains : []
        }
        if strict { return end.after == .money || words && end.decimals == 2 ? chains : [] }
        if first.count == 2 || end.decimals > 0 || end.after == .unit || end.after == .money { return chains }
        return !a.plus && (end.after == .word || a.digits < 3 && !first.allSatisfy(\.round)) ? chains : []
    }

    // MARK: Lecture

    /// Presque tous les textes et toutes les cases n'ont pas « chiffre, espace, trois chiffres » : ils ressortent d'ici.
    private static func possible(_ c: [Character]) -> Bool {
        guard c.count > 4 else { return false }
        for i in 1..<(c.count - 3) where c[i] == " " && c[i - 1].plainDigit && c[(i + 1)...(i + 3)].allSatisfy(\.plainDigit) { return true }
        return false
    }
    private static func read(_ c: [Character]) -> [Row] {
        var rows: [Row] = [], line: [Block] = [], from = 0, last = -1
        func close(_ end: Int) {
            defer { line = []; last = -1; from = end + 1 }
            guard !line.isEmpty else { return }
            var r = Row(), run: [Block] = []
            for b in line {
                if !b.near, !run.isEmpty { r.runs.append(items(run)); run = [] }
                run.append(b)
            }
            r.runs.append(items(run))
            r.words = c[from..<end].split(whereSeparator: \.isWhitespace).contains { w in
                w.contains(where: \.isLetter) && !w.contains(where: \.plainDigit) && !TextNumbers.unit(String(w))
            }
            rows.append(r)
        }
        var next = 0
        func ends(before i: Int) { while next < i { if c[next].isNewline { close(next) }; next += 1 } }
        TextNumbers.walk(c) { i in
            ends(before: i)
            var (b, end) = block(c, i)
            b.near = last >= 0 && last == i - 1 && c[last] == " "
            line.append(b)
            last = end
            return end
        }
        ends(before: c.count)
        close(c.count)
        return rows
    }
    private static func block(_ c: [Character], _ i: Int) -> (Block, Int) {
        func at(_ k: Int) -> Character? { c.indices.contains(k) ? c[k] : nil }
        func digits(_ k: Int) -> Int { var j = k; while at(j)?.plainDigit ?? false { j += 1 }; return j }
        let whole = digits(i)
        var end = whole, signs = 0, solid = false, decimals = 0
        let n = whole - i
        while n < 4, let s = at(end), s.thousandsSign, digits(end + 1) == end + 4 { solid = true; end += 4 }
        while let s = at(end), s == "." || s == ",", at(end + 1)?.plainDigit ?? false {
            signs += 1
            decimals = digits(end + 1) - end - 1
            end = digits(end + 1)
        }
        let before = at(i - 1), more = at(i - 2)
        // Une lettre, un numéro ou une date juste avant : ce n'est pas le début d'une quantité.
        let free =
            before.map { b in
                !(b.isLetter || "_#\\.,°§".contains(b)) && !(":/-".contains(b) && (more.map { $0.plainDigit || b != ":" && $0.isLetter } ?? false))
            } ?? true
        let simple = !solid && signs < 2, value = Int(String(c[i..<min(whole, i + 9)])) ?? 0
        return (
            Block(
                start: i, whole: whole, digits: n, decimals: decimals, zero: c[i] == "0", round: decimals == 0 && c[whole - 1] == "0",
                opens: simple && signs == 0 && n < 4 && c[i] != "0" && free, simple: simple, year: n == 4 && signs == 0 && (1900...2100).contains(value),
                plus: before == "+", after: after(c, end)), end
        )
    }
    /// « 10 200 300 et 400 » : une liste, le mot ne compte pas ce qui précède.
    private static let links: Set<String> = ["et", "ou", "puis", "à", "and", "or", "to", "y", "o"]
    private static func after(_ c: [Character], _ end: Int) -> After {
        let (w, from) = TextNumbers.word(c, after: end)
        guard !w.isEmpty else { return .nothing }
        if TextNumbers.money.contains(w) { return .money }
        // « 12 x 3 » : ce « x » multiplie, il ne mesure rien.
        if w != "x", TextNumbers.unit(w) { return .unit }
        if from == end { return .stuck }
        return w.first?.isLetter ?? false && !links.contains(w) ? .word : .nothing
    }
    /// Un premier groupe d'un à trois chiffres, puis des groupes de trois, le dernier avec ou sans décimales.
    private static func items(_ run: [Block]) -> [Item] {
        var out: [Item] = [], i = 0
        while i < run.count {
            var j = i
            if run[i].opens {
                while j + 1 < run.count, run[j].decimals == 0, run[j + 1].digits == 3, run[j + 1].simple, run[j + 1].after != .stuck { j += 1 }
            }
            out.append(run[i...j])
            i = j + 1
        }
        return out
    }
}
