import Foundation

/// Une expression régulière écrite dans une fonction se recompile à chaque appel. Ici, elle l'est une seule fois par endroit du code :
/// `texte.firstMatch(of: once(/…/))`. À réserver aux expressions fixes : ce qui dépend d'une variable garderait sa première valeur.
func once<Output>(_ make: @autoclosure () -> Regex<Output>, _ file: StaticString = #fileID, _ line: Int = #line, _ column: Int = #column) -> Regex<Output> {
    let key = OnceKey(file: Int(bitPattern: file.utf8Start), line: line, column: column)
    if let r = OnceKey.lock.withLock({ OnceKey.kept[key] }) as? Regex<Output> { return r }
    let r = make()
    OnceKey.lock.withLock { OnceKey.kept[key] = r }
    return r
}
private struct OnceKey: Hashable {
    let file: Int, line: Int, column: Int
    static let lock = NSLock()
    static var kept: [OnceKey: Any] = [:]
}
