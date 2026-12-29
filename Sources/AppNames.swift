import CoreServices
import Foundation

/// Les autres noms d'une app : celui de son fichier, ceux que macOS lui connaît (« Settings », « iCal »), et quelques mots de tous les jours.
enum AppNames {
    /// Déjà sans accents ni majuscules. Le premier est le nom affiché ; « ~ » marque un mot de tous les jours, moins fort qu'un vrai nom.
    static func keys(_ name: String, _ path: String) -> [String] {
        let file = ((path as NSString).lastPathComponent as NSString).deletingPathExtension
        let known = MDItemCreate(nil, path as CFString).flatMap { MDItemCopyAttribute($0, "kMDItemAlternateNames" as CFString) } as? [String] ?? []
        // macOS laisse des noms jamais traduits (« ALTERNATE_NAME_1 » pour Météo, Plans…) : « alternateur » ouvrait Météo.
        let real = tidy(name, [file] + known.filter { !$0.lowercased().hasPrefix("alternate_name") }); return real + (words[file] ?? []).map { "~" + LauncherModel.fold($0) }.filter { !real.contains(String($0.dropFirst())) }
    }
    static func tidy(_ name: String, _ others: [String]) -> [String] {
        var seen = Set<String>()
        return ([name] + others).map { LauncherModel.fold($0.hasSuffix(".app") ? String($0.dropLast(4)) : $0).trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty && seen.insert($0).inserted }
    }
    /// Par nom de fichier, le même dans toutes les langues.
    static let words: [String: [String]] = [
        "System Settings": ["Paramètres", "Préférences Système", "Configuration", "Options"], "Activity Monitor": ["Gestionnaire des tâches", "Task Manager", "Processus"],
        "Calendar": ["Agenda"], "Mail": ["Courrier", "Email", "E-mail"], "Messages": ["SMS", "iMessage"], "Phone": ["Appels"], "FaceTime": ["Appel vidéo", "Visio"], "Photos": ["Images", "Galerie"],
        "Safari": ["Navigateur", "Internet", "Web"], "Google Chrome": ["Navigateur", "Internet", "Web"], "Brave Browser": ["Navigateur", "Internet", "Web"], "Firefox": ["Navigateur", "Internet", "Web"], "Arc": ["Navigateur", "Internet", "Web"],
        "Maps": ["Cartes", "GPS", "Itinéraire"], "Music": ["iTunes"], "TV": ["Films", "Séries"], "Notes": ["Bloc-notes"], "Stickies": ["Post-it"], "TextEdit": ["Bloc-notes", "Éditeur de texte"], "Preview": ["PDF", "Visionneuse"],
        "Calculator": ["Calculette"], "Clock": ["Alarme", "Réveil", "Minuteur", "Chronomètre"], "Weather": ["Temps", "Température"], "Passwords": ["Mots de passe", "Codes"], "Keychain Access": ["Mots de passe"],
        "App Store": ["Magasin", "Télécharger"], "Terminal": ["Console", "Shell", "Invite de commandes"], "Disk Utility": ["Formater", "Partition"], "Screenshot": ["Copie d'écran", "Capture vidéo"],
        "Finder": ["Fichiers", "Explorateur", "Files"], "Contacts": ["Carnet d'adresses"], "Reminders": ["Tâches", "To-do"], "Shortcuts": ["Automatisation"], "VoiceMemos": ["Enregistreur", "Micro"],
        "System Information": ["À propos", "Numéro de série"], "Archive Utility": ["Zip"], "Font Book": ["Polices"], "Books": ["Lecture", "Ebook"], "FindMy": ["Localiser", "Perdu"], "Print Center": ["Imprimante"]
    ]
}

extension Match {
    /// Place d'une app pour ce qui est tapé : plus petit, plus haut ; nil, aucun rapport. Le nom affiché passe devant les autres noms.
    static func best(_ q: String, _ keys: [String], _ name: String, typos: Bool) -> Double? {
        var out: Double?
        for (i, key) in keys.enumerated() {
            let loose = key.hasPrefix("~"), k = loose ? String(key.dropFirst()) : key, r: Double?
            if loose, q.count < 3 { continue }
            if k == q { r = -1 }
            else if let v = rank(q, k, i == 0 ? name : k, typos: typos) { r = v == 2 && q.count < 3 && i > 0 ? nil : Double(v) }          // deux lettres au milieu d'un mot : trop vague
            else { r = pieces(q, k) ? 1.6 : nil }
            if let r { out = min(out ?? .infinity, r + (i == 0 ? 0 : loose ? 1.2 : 0.5)) }
        }
        return out
    }
    /// Débuts de mots, dans le désordre s'ils sont séparés (« sys reg »), dans l'ordre s'ils sont collés (« vscode », « syspref », et « vs code »).
    static func pieces(_ q: String, _ n: String) -> Bool {
        guard q.count >= 3 else { return false }
        let words = n.split { !$0.isLetter && !$0.isNumber }, asked = q.split(separator: " ")
        guard words.count > 1, words.count < 12 else { return false }
        if asked.count > 1 {
            var left = words
            if asked.allSatisfy({ a in guard let i = left.firstIndex(where: { $0.hasPrefix(a) }) else { return false }; left.remove(at: i); return true }) { return true }
        }
        func eat(_ rest: Substring, _ i: Int) -> Bool {
            if rest.isEmpty { return true }
            guard i < words.count else { return false }
            var n = zip(rest, words[i]).prefix { $0 == $1 }.count
            while n > 0 { if eat(rest.dropFirst(n), i + 1) { return true }; n -= 1 }
            return false
        }
        let glued = Substring(asked.joined()); return !glued.isEmpty && q.count < 40 && words.indices.contains { eat(glued, $0) }
    }
}
