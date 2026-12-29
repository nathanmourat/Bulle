import AppKit
import CryptoKit

// Base 64, adresses web, dates techniques et empreintes : tout se calcule sur le Mac.

enum Coded {
    static func base64(_ s: String) -> String { Data(s.utf8).base64EncodedString() }

    /// Accepte aussi la forme des adresses web (- et _) et les « = » oubliés. Nil si ce n'est pas du base 64.
    static func bytes(_ s: String) -> Data? {
        var t = s.filter { !$0.isWhitespace }.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while t.hasSuffix("=") { t.removeLast() }
        guard !t.isEmpty, t.count % 4 != 1 else { return nil }
        t += String(repeating: "=", count: (4 - t.count % 4) % 4)
        return Data(base64Encoded: t)
    }
    /// Le texte caché dans du base 64, seulement si c'en est un.
    static func text(_ s: String) -> String? {
        guard let d = bytes(s), !d.isEmpty, let t = String(data: d, encoding: .utf8) else { return nil }
        return t.unicodeScalars.allSatisfy { $0.value >= 32 && $0.value != 127 || "\n\r\t".unicodeScalars.contains($0) } ? t : nil
    }

    private static let plain = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
    static func web(_ s: String) -> String { s.addingPercentEncoding(withAllowedCharacters: plain) ?? s }
    /// Nil si rien n'est à décoder, ou si le texte est mal codé.
    static func unweb(_ s: String) -> String? {
        guard s.contains("%"), let t = s.removingPercentEncoding, t != s else { return nil }
        return t
    }
}

/// Date technique : le nombre de secondes depuis le 1er janvier 1970 à minuit, heure universelle.
enum UnixStamp {
    enum Unit: String { case seconds = "secondes", milli = "millisecondes", micro = "microsecondes", nano = "nanosecondes" }

    /// L'unité se devine à la taille du nombre : 11 chiffres au plus pour des secondes, 14 pour des millisecondes, 17 pour des microsecondes.
    static func read(_ s: String) -> (date: Date, unit: Unit)? {
        let t = s.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")
        guard t.utf8.count <= 24, t.wholeMatch(of: once(/-?[0-9]+(\.[0-9]+)?/)) != nil, let v = Double(t), v.isFinite else { return nil }
        let (unit, by): (Unit, Double) =
            switch abs(v) {
            case ..<1e11: (.seconds, 1)
            case ..<1e14: (.milli, 1e3)
            case ..<1e17: (.micro, 1e6)
            default: (.nano, 1e9)
            }
        let seconds = v / by
        // De l'an 1 à l'an 9999 : au-delà, les calendriers n'ont plus de sens.
        guard (-62_135_596_800...253_402_300_799).contains(seconds) else { return nil }
        return (Date(timeIntervalSince1970: seconds), unit)
    }

    /// « 2026-12-27 10:00 », « 27/12/2026 », « 2026-12-27T10:00:00Z » ou « maintenant ».
    static func parse(_ s: String, zone: TimeZone = .current, now: Date = Date()) -> Date? {
        let t = s.trimmingCharacters(in: .whitespaces)
        if ["maintenant", "now"].contains(t.lowercased()) { return now }
        guard (6...40).contains(t.count) else { return nil }
        // « 27/12/26 » : sans cette ligne, macOS lit l'an 26. De 70 à 99, c'est le siècle dernier.
        if let m = t.wholeMatch(of: once(/(\d{1,2}\/\d{1,2}\/)(\d\d)( .*)?/)), let y = Int(m.2) {
            return parse("\(m.1)\(y < 70 ? 2000 + y : 1900 + y)\(m.3 ?? "")", zone: zone, now: now)
        }
        // Une année s'écrit avec quatre chiffres : « 26-12-27 » pourrait vouloir dire deux dates différentes.
        guard t.contains(/^\d{4}-|\/\d{4}\b/) else { return nil }
        if let d = try? Date(t, strategy: .iso8601) { return d }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = zone
        f.isLenient = false
        for p in ["yyyy-MM-dd'T'HH:mm:ss", "yyyy-MM-dd HH:mm:ss", "yyyy-MM-dd HH:mm", "yyyy-MM-dd", "dd/MM/yyyy HH:mm:ss", "dd/MM/yyyy HH:mm", "dd/MM/yyyy"] {
            f.dateFormat = p
            if let d = f.date(from: t) { return d }
        }
        return nil
    }

    static func local(_ d: Date, zone: TimeZone = .current, locale: Locale = .current) -> String {
        var s = Date.FormatStyle(date: .complete, time: .standard, locale: locale, timeZone: zone)
        s.calendar = Calendar(identifier: .gregorian)
        return d.formatted(s)
    }
    static func utc(_ d: Date) -> String {
        let part = d.timeIntervalSince1970.truncatingRemainder(dividingBy: 1) != 0
        return d.formatted(Date.ISO8601FormatStyle(includingFractionalSeconds: part))
    }
}

/// Presse-papiers des outils de code. Pendant les essais, un presse-papiers privé prend sa place.
enum CodeBoard {
    static var board: NSPasteboard {
        #if DEBUG
        if Unseen.on { return NSPasteboard(name: .init("bulle.essai.code.\(getpid())")) }
        #endif
        return .general
    }
    /// La dernière copie, seulement si macOS a déjà donné son accord : sinon chaque lecture afficherait une question.
    static var text: String? {
        #if DEBUG
        if Unseen.on { return board.string(forType: .string) }
        #endif
        guard Clipboard.allowed, !Safe.sharing else { return nil }
        return board.string(forType: .string)
    }
    static func copy(_ s: String, _ said: String = "Copié") {
        board.clearContents()
        board.setString(s, forType: .string)
        Toast.show("doc.on.doc", said, seconds: 2)
    }
}
