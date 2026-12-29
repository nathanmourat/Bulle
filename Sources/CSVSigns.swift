import Foundation

/// Ce que les cases d'une colonne disent du signe décimal, compté sur tout le fichier.
/// « 1,5 », « 0,532 » et « 1.234,5 » le prouvent. « 1,532 » se lit de deux façons : 1,532 ou 1 532.
struct CSVSigns {
    static let comma = UInt8(ascii: ","), dot = UInt8(ascii: ".")
    var sureComma = 0, sureDot = 0
    var maybeComma = 0, maybeDot = 0
    /// Plus grande partie entière des cases douteuses.
    var lead = 0
    /// Plus grand nombre entier sous 1 000. Un zéro ne dit rien : il s'écrit pareil partout.
    var whole = 0
    /// Un nombre de quatre chiffres ou plus écrit d'un bloc : ce fichier ne sépare pas ses milliers par un point ou une virgule.
    var block = false
    /// Première case douteuse, dans les octets du fichier.
    var from = 0, to = 0

    var maybe: Int { maybeComma + maybeDot }

    mutating func add(sure sign: UInt8) { if sign == Self.comma { sureComma += 1 } else { sureDot += 1 } }
    mutating func add(maybe sign: UInt8, lead l: Int) {
        if sign == Self.comma { maybeComma += 1 } else { maybeDot += 1 }
        lead = max(lead, l)
    }
    mutating func add(whole v: UInt64) {
        if v >= 1000 { block = true } else { whole = max(whole, Int(v)) }
    }
    mutating func add(_ o: CSVSigns) {
        sureComma += o.sureComma
        sureDot += o.sureDot
    }

    /// Signe décimal de la colonne. `unsure` : rien ne le prouve, le choix est à montrer.
    /// `file` : les preuves de toutes les colonnes. `split` : le séparateur du fichier.
    func decide(file: CSVSigns, split: UInt8) -> (decimal: UInt8, unsure: Bool) {
        let asked = maybeComma >= maybeDot ? Self.comma : Self.dot, other = asked == Self.comma ? Self.dot : Self.comma
        // Les preuves des autres colonnes : un fichier garde le même signe partout.
        let proof = (file.sureComma > 0) == (file.sureDot > 0) ? nil : file.sureComma > 0 ? Self.comma : Self.dot
        if sureComma + sureDot > 0 { return (sureComma > sureDot ? Self.comma : Self.dot, maybe > 0 && sureComma > 0 && sureDot > 0) }
        guard maybe > 0 else { return (file.sureComma > file.sureDot ? Self.comma : Self.dot, false) }
        // 987 à côté de « 1,234 » : la suite logique est 1 234.
        let near = whole >= 100 && whole > lead + 1
        // Entre guillemets dans un fichier à virgules, « 1,234 » reste un millier, même à côté de 1500.
        if block, split != Self.comma || asked != Self.comma { return (asked, near || proof == other) }
        if let proof { return (proof, proof != asked) }
        // Dans un fichier séparé par des virgules, un point ne sépare jamais les milliers.
        // Ailleurs, un petit entier à côté de « 2,876 » est un nombre à virgule sans ses zéros, même répété mille fois.
        // Trente cases à trois décimales sans un seul zéro final, retiré comme celui de « 300 » : une chance sur vingt, ce sont des milliers.
        if whole > 0, split != Self.comma { return (near || whole >= 100 && maybe >= 30 ? other : asked, true) }
        // Rien nulle part. Un fichier séparé par des virgules ne s'en sert pas aussi pour les décimales.
        return (split == Self.comma && asked == Self.comma ? Self.dot : asked, true)
    }
}
