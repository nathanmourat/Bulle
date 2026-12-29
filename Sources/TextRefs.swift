import Foundation

/// Un nombre à point peut nommer une version ou une figure : « Python 3.11 », « tableau 2.1 ». Avec une virgule, il ne voudrait plus rien dire.
enum TextRefs {
    private static let months: Set<String> = [
        "janvier", "février", "mars", "avril", "mai", "juin", "juillet", "août", "septembre", "octobre", "novembre", "décembre", "janv", "févr", "fév", "avr",
        "juil", "sept", "oct", "nov", "déc", "january", "february", "march", "april", "may", "june", "july", "august", "september", "october", "november",
        "december", "enero", "febrero", "marzo", "abril", "mayo", "junio", "julio", "agosto", "septiembre", "octubre", "noviembre", "diciembre"
    ]
    /// « 12 mars », « janvier 2025 », « en 2024 » et « Moteur 2 : » : une date ou un nom, pas une quantité à additionner.
    static func label(_ c: [Character], _ h: TextNumbers.Hit) -> Bool {
        guard h.style == .whole, h.range.count < 5, h.value > 0 else { return false }
        let end = h.range.upperBound, spaced = end < c.count && (c[end] == " " || c[end].tightSpace), from = spaced ? end + 1 : end
        let next = from < c.count ? c[from] : "\n"
        if spaced, h.value < 32, next.isLetter, months.contains(TextNumbers.word(c, after: end).0.lowercased()) { return true }
        if (1900...2100).contains(h.value), spaced || !next.isLetter, !TextNumbers.unit(TextNumbers.word(c, after: end).0) {
            let (near, sign) = word(c, h.range.lowerBound)
            if sign.isEmpty, months.contains(near) || ["en", "année", "in"].contains(near) { return true }
        }
        // Le nom d'une ligne : la valeur vient après les deux-points.
        guard next == ":", from + 1 < c.count, c[from + 1] == " " || c[from + 1].tightSpace else { return false }
        let (near, sign) = word(c, h.range.lowerBound)
        guard sign.isEmpty, near.contains(where: \.isLetter) else { return false }
        return c[(from + 1)..<min(c.count, from + 200)].first { $0.isNewline || $0.plainDigit }?.plainDigit ?? false
    }

    private static let versions: Set<String> = ["version", "versions", "versión", "release", "build"]
    private static let software: Set<String> = [
        "python", "macos", "ios", "ipados", "watchos", "tvos", "visionos", "swift", "swiftui", "xcode", "windows", "linux", "ubuntu", "debian",
        "fedora", "android", "kernel", "node", "node.js", "npm", "java", "kotlin", "ruby", "rust", "php", "perl", "julia", "matlab", "scilab",
        "labview", "numpy", "scipy", "pandas", "matplotlib", "pvlib", "pytorch", "tensorflow", "django", "flask", "cuda", "opengl", "html", "css",
        "http", "tls", "ssl", "openssl", "usb", "usb-c", "hdmi", "displayport", "bluetooth", "pcie", "thunderbolt", "modbus", "excel", "office",
        "word", "powerpoint", "libreoffice", "latex", "safari", "chrome", "firefox", "git", "docker", "homebrew", "postgresql", "mysql", "sqlite",
        "bulle"
    ]
    private static let parts: Set<String> = [
        "fig", "figs", "figure", "figures", "tableau", "tableaux", "tab", "table", "tables", "chapitre", "chapitres", "chap", "section", "sections", "§", "§§",
        "partie", "parties", "paragraphe", "annexe", "annexes", "équation", "équations", "equation", "equations", "éq", "eq", "eqs", "exercice",
        "exercices", "exo", "question", "questions", "article", "articles", "étape", "théorème", "définition", "schéma", "chapter", "exercise", "v", "n°",
        "nº", "numéro", "figura", "tabla", "capítulo", "sección", "ecuación"
    ]
    private static let equations: Set<String> = ["équation", "équations", "equation", "equations", "éq", "éqs", "eq", "eqs", "ecuación", "ecuaciones"]
    private static let links: Set<String> = ["et", "ou", "à", "and", "or", "to", "y", "-", "–", "/", ",", ", et", ", ou", "et à"]

    /// `last` : le dernier nombre reconnu comme un nom. « fig. 3.2, 3.3 et 3.4 » en compte trois.
    static func names(_ c: [Character], _ r: Range<Int>, after last: Range<Int>?) -> Bool {
        if let last, last.upperBound <= r.lowerBound, r.lowerBound - last.upperBound < 8 {
            var between = String(c[last.upperBound..<r.lowerBound]).trimmingCharacters(in: .whitespaces).lowercased()
            // « (3.1)-(3.2) » : chaque numéro a ses parenthèses.
            if between.hasPrefix(")"), between.hasSuffix("("), numbered(c, r.lowerBound) {
                between = between.dropFirst().dropLast().trimmingCharacters(in: .whitespaces)
            }
            // « Python 3.11, 2.5 fois plus rapide » : après une simple virgule, seul un numéro voisin continue la liste.
            if links.contains(between), between != "," || (0...1).contains(major(c, r) - major(c, last)) { return !measured(c, r.upperBound) }
        }
        // « équation (2.4) » : la parenthèse entoure le numéro.
        if c[..<r.lowerBound].last == "(", equations.contains(word(c, r.lowerBound - 1).0), numbered(c, r.lowerBound) { return true }
        let (near, sign) = word(c, r.lowerBound)
        // « Version : 3.11 » nomme une version ; « Python : 14.5 » est peut-être une note.
        let known =
            versions.contains(near) || sign.isEmpty && (parts.contains(near) || software.contains(near))
            || !sign.isEmpty && ![":", "="].contains(sign) && software.contains(near)
        return known && !measured(c, r.upperBound)
    }
    /// La parenthèse ouverte juste avant `i` ne contient que des numéros : « (2.4) », « (2.4, 2.5) », « (2.4 à 2.6) ». Pas « (1.5*x = 3) » ni « (2.5 mm) ».
    private static func numbered(_ c: [Character], _ i: Int) -> Bool {
        guard let end = c[i..<min(c.count, i + 40)].firstIndex(of: ")") else { return false }
        return c[i..<end].split { $0.isWhitespace || ",;-–".contains($0) }.allSatisfy { $0.allSatisfy { $0.plainDigit || $0 == "." } || links.contains(String($0)) }
    }
    private static func major(_ c: [Character], _ r: Range<Int>) -> Double { Double(String(c[r].prefix(while: \.plainDigit))) ?? 0 }
    /// « section 2.5 mm² » et « v 2.5 m/s » sont des mesures.
    private static func measured(_ c: [Character], _ end: Int) -> Bool { TextNumbers.unit(TextNumbers.word(c, after: end).0) }
    /// Le mot d'avant, et le signe entre les deux : « python >= 3.11 ».
    private static func word(_ c: [Character], _ start: Int) -> (String, String) {
        var j = start
        while j > 0, start - j < 8, " \u{a0}\u{202f}:=<>≥≤~^".contains(c[j - 1]) { j -= 1 }
        var i = j
        while i > 0, j - i < 16, !c[i - 1].isWhitespace, !"([{«\"'’,;:=/".contains(c[i - 1]) { i -= 1 }
        // « Fig. » et « éq. » : le point abrège.
        let w = String(c[i..<j]).lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))
        return (w, String(c[j..<start].filter { !$0.isWhitespace }))
    }
}
