import Foundation

/// Le plan d'une soutenance, écrit une partie par ligne : « 1-3 Intro : 2 min ».
struct OralPlan: Codable, Equatable, Identifiable {
    var id = UUID()
    var name = "Ma soutenance", minutes = 15.0, slides = 0, text = "", record = false

    struct Part: Equatable {
        var name: String, first: Int?, last: Int?, seconds: Double
        var count: Int { (last ?? 0) - (first ?? 0) + 1 }
    }
    static let example = "1-3 Intro : 2 min\n4-9 Méthode : 6 min\n10-14 Résultats : 5 min\n15 Conclusion : 1 min 30"

    var total: Double { max(10, min(minutes.isFinite ? minutes : 15, 600) * 60) }

    // MARK: Lire

    /// « 2 min », « 1 min 30 », « 90 s », « 1:30 », « 1h05 » ou « 2 » (des minutes). En secondes.
    static func seconds(_ raw: String) -> Double? {
        let s = raw.lowercased().filter { !$0.isWhitespace && $0 != "\u{202f}" }
        guard s.count < 20 else { return nil }
        var out: Double?
        if let m = s.wholeMatch(of: /(\d{1,3}):(\d{2})/), let a = Double(m.1), let b = Double(m.2), b < 60 {
            out = a * 60 + b
        } else if let m = s.wholeMatch(of: /(\d{1,2})h(\d{1,2})?(?:min|mn)?/), let a = Double(m.1) {
            out = a * 3600 + (m.2.flatMap { Double($0) } ?? 0) * 60
        } else if let m = s.wholeMatch(of: /(\d{1,3}(?:[.,]\d{1,2})?)(?:minutes?|min|mn|m|')(?:(\d{1,2})(?:secondes?|sec|s|'')?)?/),
            let a = Double(fr: String(m.1))
        {
            out = a * 60 + (m.2.flatMap { Double($0) } ?? 0)
        } else if let m = s.wholeMatch(of: /(\d{1,4})(?:secondes?|sec|s)/), let a = Double(m.1) {
            out = a
        } else if let m = s.wholeMatch(of: /\d{1,3}(?:[.,]\d{1,2})?/), let a = Double(fr: String(m.0)) {
            out = a * 60
        }
        return out.flatMap { $0 > 0 && $0 <= 36_000 ? $0 : nil }
    }

    /// Les parties lues, et ce qui ne va pas, ligne par ligne.
    static func parse(_ text: String) -> (parts: [Part], faults: [String]) {
        var parts: [Part] = [], faults: [String] = [], taken = 0
        for (i, raw) in text.components(separatedBy: "\n").prefix(200).enumerated() {
            let l = raw.trimmingCharacters(in: .whitespaces)
            guard !l.isEmpty, !l.hasPrefix("#") else { continue }
            guard let (head, time) = cut(l) else { faults.append(trFormat("Ligne %ld : durée absente ou illisible", i + 1)); continue }
            var p = Part(name: head, first: nil, last: nil, seconds: time)
            if let m = head.wholeMatch(of: /(?:[Dd]iapos?\s+)?(\d{1,3})(?:\s*(?:-|–|à)\s*(\d{1,3}))?(?:\s*[.:)]\s*|\s+|$)(.*)/), let a = Int(m.1) {
                let b = m.2.flatMap { Int($0) } ?? a
                guard a > 0, b >= a else { faults.append(trFormat("Ligne %ld : numéros de diapos à l'envers", i + 1)); continue }
                guard a > taken else { faults.append(trFormat("Ligne %ld : la diapo %ld est déjà dans une autre partie", i + 1, a)); continue }
                p.first = a
                p.last = b
                p.name = String(m.3).trimmingCharacters(in: .whitespaces)
                taken = b
            }
            if p.name.isEmpty { p.name = trFormat("Partie %ld", parts.count + 1) }
            parts.append(p)
        }
        // Des parties numérotées et d'autres non : l'avance ne pourrait pas se calculer.
        if parts.contains(where: { $0.first == nil }), parts.contains(where: { $0.first != nil }) {
            faults.append(tr("Mets des numéros de diapos à toutes les parties, ou à aucune"))
        }
        return (parts, faults)
    }
    /// Sépare le nom et la durée, avec ou sans deux-points.
    private static func cut(_ l: String) -> (String, Double)? {
        let c = Array(l)
        for i in c.indices where c[i] == ":" || c[i] == "=" {
            if let t = seconds(String(c[(i + 1)...])) { return (String(c[..<i]).trimmingCharacters(in: .whitespaces), t) }
        }
        // « Intro 2 min » : la durée la plus longue lisible à la fin, avec son unité.
        for i in c.indices.dropFirst() where c[i].plainDigit && c[i - 1] == " " {
            let tail = String(c[i...])
            if tail.contains(where: \.isLetter), let t = seconds(tail) { return (String(c[..<i]).trimmingCharacters(in: .whitespaces), t) }
        }
        return nil
    }

    // MARK: Le temps prévu

    /// Une étape du plan : une diapo, ou une partie quand le plan n'a pas de numéros.
    struct Step: Equatable { let part: String, start: Double, end: Double }
    struct Schedule: Equatable {
        /// Par numéro de diapo, à partir de 1. Vide sans plan.
        var slides: [Step] = []
        var parts: [Step] = []
        /// Vrai si la position dans le plan se lit au numéro de diapo.
        var numbered = false
        var steps: [Step] { numbered ? slides : parts }

        /// Secondes de retard (positif) ou d'avance (négatif). 0 : dans le temps prévu pour cette étape. nil : rien de prévu.
        func gap(_ step: Int, _ elapsed: Double) -> Double? {
            guard !steps.isEmpty, step > 0 else { return nil }
            let s = steps[min(step, steps.count) - 1]
            return elapsed < s.start ? elapsed - s.start : elapsed > s.end ? elapsed - s.end : 0
        }
        func part(_ step: Int) -> String { steps.isEmpty || step < 1 ? "" : steps[min(step, steps.count) - 1].part }
        func planned(_ slide: Int) -> Double? { numbered ? slides[safe: slide - 1].map { $0.end - $0.start } : nil }
    }

    var schedule: Schedule {
        let l = Self.parse(text).parts
        var s = Schedule(), at = 0.0
        for p in l { s.parts.append(Step(part: p.name, start: at, end: at + p.seconds)); at += p.seconds }
        if !l.isEmpty, l.allSatisfy({ $0.first != nil }) {
            s.numbered = true
            for (p, step) in zip(l, s.parts) {
                // Une diapo oubliée entre deux parties n'a pas de temps à elle.
                while s.slides.count < (p.first ?? 1) - 1 { s.slides.append(Step(part: step.part, start: step.start, end: step.start)) }
                let each = p.seconds / Double(max(1, p.count))
                for k in 0..<p.count { s.slides.append(Step(part: p.name, start: step.start + Double(k) * each, end: step.start + Double(k + 1) * each)) }
            }
        } else if l.isEmpty, slides > 0 {
            // Seul le nombre de diapos est connu : même temps pour chacune.
            s.numbered = true
            let n = min(slides, 500), each = total / Double(n)
            s.slides = (0..<n).map { Step(part: "", start: Double($0) * each, end: Double($0 + 1) * each) }
        }
        return s
    }
    /// Dernière diapo connue, 0 si rien ne la donne.
    var last: Int { max(min(slides, 999), Self.parse(text).parts.compactMap(\.last).max() ?? 0) }
}

/// Le chronomètre d'une répétition. Les heures viennent de l'extérieur : il se vérifie sans attendre.
struct OralClock: Equatable {
    struct Visit: Codable, Equatable { var slide = 1, at = 0.0, seconds = 0.0 }
    private(set) var visits: [Visit] = [Visit()]
    private(set) var paused = false
    private var since: Double, done = 0.0
    init(_ now: Double) { since = now }

    var slide: Int { visits.last?.slide ?? 1 }
    func elapsed(_ now: Double) -> Double { paused ? done : done + max(0, now - since) }
    mutating func pause(_ on: Bool, _ now: Double) {
        guard on != paused else { return }
        if on { done = elapsed(now) } else { since = now }
        paused = on
    }
    /// Passe à une autre diapo. `last` : numéro à ne pas dépasser, 0 si on ne le connaît pas.
    mutating func turn(_ by: Int, _ now: Double, last: Int = 0) {
        let to = min(max(1, slide + by), last > 0 ? last : 999)
        guard !paused, to != slide else { return }
        close(now)
        visits.append(Visit(slide: to, at: elapsed(now)))
    }
    private mutating func close(_ now: Double) { if let i = visits.indices.last { visits[i].seconds = max(0, elapsed(now) - visits[i].at) } }
    mutating func finish(_ now: Double) { close(now); pause(true, now) }
}

/// Une répétition terminée.
struct OralRun: Codable, Equatable, Identifiable {
    var id = UUID()
    var date = Date(), name = "", minutes = 15.0, slides = 0, text = "", seconds = 0.0
    var visits: [OralClock.Visit] = []
    var audio = "", offset = 0.0      // fichier de la voix, et ce qu'il contient avant le départ du chronomètre

    var plan: OralPlan { OralPlan(name: name, minutes: minutes, slides: slides, text: text) }
    struct Row: Identifiable, Equatable { let slide: Int, part: String, seconds: Double, planned: Double?, at: Double, long: Bool; var id: Int { slide } }

    /// Une ligne par diapo vue. « Trop longue » : 20 % et 10 s de plus que prévu ; sans plan, une fois et demie la diapo médiane et 10 s de plus.
    var rows: [Row] {
        let s = plan.schedule, times = Dictionary(visits.map { ($0.slide, $0.seconds) }, uniquingKeysWith: +)
        let sorted = times.values.sorted(), middle = sorted.isEmpty ? 0 : sorted[sorted.count / 2]
        return times.keys.sorted().map { n in
            let t = times[n] ?? 0, p = s.planned(n)
            let long = p.map { t > $0 * 1.2 && t - $0 > 10 } ?? (times.count > 2 && t > middle * 1.5 && t - middle > 10)
            return Row(slide: n, part: s.numbered ? s.part(n) : "", seconds: t, planned: p, at: visits.first { $0.slide == n }?.at ?? 0, long: long)
        }
    }
    static func clock(_ t: Double) -> String {
        let s = Int(near: abs(t).rounded())
        return s >= 3600 ? String(format: "%ld:%02ld:%02ld", s / 3600, s / 60 % 60, s % 60) : String(format: "%ld:%02ld", s / 60, s % 60)
    }
    /// « en retard de 0:40 », « en avance de 1:10 », « dans les temps ».
    static func say(_ gap: Double) -> String {
        abs(gap) < 1 ? tr("dans les temps") : trFormat(gap > 0 ? "en retard de %@" : "en avance de %@", clock(gap))
    }
    var report: String {
        let head = [name, trFormat("Durée : %@ pour %@", Self.clock(seconds), Self.clock(plan.total)), ""]
        return
            (head
            + rows.map { r in
                trFormat("Diapo %ld", r.slide) + (r.part.isEmpty ? "" : " (\(r.part))") + " : " + Self.clock(r.seconds)
                    + (r.planned.map { " / " + Self.clock($0) } ?? "") + (r.long ? " · " + tr("trop longue") : "")
            }).joined(separator: "\n")
    }
}
