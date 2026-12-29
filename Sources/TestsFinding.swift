#if DEBUG
import AppKit

/// Essais de la recherche de commandes : ce qu'on tape couramment doit montrer la bonne commande parmi les six affichées.
enum TestsFinding {
    static func logic() {
        found()
        order()
        signs()
        launcher()
        twins()
        speed()
    }
    private static func six(_ s: String) -> [String] { Command.matching(LauncherModel.fold(s)).prefix(6).map(\.name) }

    /// Mots courants, et commandes attendues parmi les six premières. Les noms sont ceux de la demande et du README.
    private static func found() {
        for (typed, wanted) in [
            ("pdf", ["Atelier PDF", "Signer un PDF", "Rendre un PDF scanné cherchable"]),
            ("ocr", ["Copier le texte d'une zone de l'écran", "Rendre un PDF scanné cherchable"]),
            ("terminal", ["Terminal dans le dossier du Finder", "Tiroir : mini-terminal"]), ("coller", ["Coller en tapant", "Coller sans mise en forme"]),
            ("nettoyer", ["Nettoyer les dossiers de compilation"]),
            ("enregistrer", ["Enregistrer un cours avec des notes", "Enregistrer la disposition des fenêtres…"]),
            ("soutenance", ["Répéter une soutenance", "Bilan de la dernière répétition"]), ("oral", ["Répéter une soutenance", "Bilan de la dernière répétition"]),
            ("espace disque", ["Carte de l'espace disque"]), ("carte d'espace disque", ["Carte de l'espace disque"]),
            ("carte d\u{2019}espace", ["Carte de l'espace disque"]), ("expressions régulières", ["Testeur d'expressions régulières"]),
            ("expression reguliere", ["Testeur d'expressions régulières"]), ("humidité", ["Air humide"]),
            ("facteur de charge", ["Analyser un fichier de mesures…"]), ("monotone", ["Analyser un fichier de mesures…"]), ("ports", ["Serveurs locaux"]),
            ("pdf signer", ["Signer un PDF"]), ("signer pdf", ["Signer un PDF"]), ("images pdf", ["Extraire les images ou un tableau d'un PDF"]),
            ("convertir json", ["JSON et CSV"]), ("git branche", ["Dépôts Git"]), ("branches", ["Dépôts Git"]),
            ("écran externe", ["Replacer les fenêtres de cet écran"]),
            // Les anciennes commandes gardent leur place dans la liste.
            ("wifi", ["Activer ou couper le Wi-Fi", "Choisir un réseau Wi-Fi"]), ("corbeille", ["Vider la corbeille…"]), ("veille", ["Mettre en veille"]),
            ("bat", ["Page Batterie"]), ("texte", ["Copier le texte d'une zone de l'écran"]), ("son", ["Choisir la sortie du son"]),
            ("note", ["Note rapide", "Notes"]), ("mot de passe", ["Coffre de notes"])
        ] {
            let l = six(typed)
            Tests.same(wanted.filter { !l.contains($0) }, [], "« \(typed) » : \(l)")
        }
        Tests.same(six("téléphone").first, "Pont avec mon téléphone", "téléphone : le pont d'abord")
        Tests.same(six("soutenance").first, "Répéter une soutenance", "soutenance : la répétition d'abord")
        for s in ["pd", "zzzz", "pdf zzzz", "« » !", "5 kWh en MJ", String(repeating: "pdf ", count: 40)] {
            Tests.same(six(s), [], "rien pour « \(s.prefix(20)) »")
        }
    }
    /// Le nom qui commence par le mot, puis un mot du nom, puis un simple mot clé.
    private static func order() {
        let l = Command.matching("terminal").map { c -> Int in
            let n = LauncherModel.fold(c.name)
            return n.hasPrefix("terminal") ? 0 : n.contains("terminal") ? 1 : 2
        }
        Tests.same(l, l.sorted(), "terminal : début du nom, nom, mots clés : \(l)")
        Tests.same(Set(l), [0, 1, 2], "les trois sortes sont là")
        Tests.same(Command.matching("pdf signer").map(\.name), Command.matching("signer pdf").map(\.name), "l'ordre des mots ne compte pas")
        Tests.same(String(decoding: Command.spaced("l'espace : « d'un » e-mail…"), as: UTF8.self), " l espace d un e mail", "ponctuation retirée")
    }
    /// Un prix, un signe ou le début d'un calcul ne propose aucune commande : Entrée changerait la fenêtre de devant.
    private static func signs() {
        for s in [
            "10 €", "19 €", "9 €", "1080 €", "1 080 €", "1920€", "€ 1080", "$1080", "1080 $ us", "6 €/place", "2 ×", "10 ×", "10 +", "10 -", "10 /", "10 %",
            "7 %", "6 / 9", "(10", "1920 +", "108", "c++", "c#", "a + b", "9 f", "10 m", "10 min", "9 fe", "10 fenetres", "× 2", "→ 10", "6 : 9"
        ] { Tests.same(six(s), [], "aucune commande pour « \(s) »") }
        // Le nombre écrit en entier, ou à la suite d'un mot, trouve toujours.
        for (s, n) in [
            ("1920", "Fenêtre 1920 × 1080"), ("1080", "Fenêtre 1920 × 1080"), ("1920 × 1080", "Fenêtre 1920 × 1080"), ("fenêtre 19", "Fenêtre 1920 × 1080"),
            ("fenetre 1920", "Fenêtre 1920 × 1080"), ("2/6", "Placer : 2/6"), ("placer 2/6", "Placer : 2/6"), ("placer 2", "Placer : 2/6"),
            ("80 %", "Limiter la charge à 80 %"), ("charge 80", "Limiter la charge à 80 %"), ("co2", "CO2 de l'électricité en ce moment"),
            ("wi-", "Activer ou couper le Wi-Fi"), ("wi-fi", "Activer ou couper le Wi-Fi")
        ] { Tests.same(six(s).first, n, "« \(s) »") }
    }
    /// Une commande tapée par son nom exact est là, et passe devant l'émoji ou le signe du même nom.
    private static func twins() {
        let m = LauncherModel.shared
        defer { m.query = "" }
        var lost: [String] = [], behind: [String] = []
        for c in Command.all {
            m.query = c.name
            let l = m.results, name = tr(c.name)
            guard let at = l.firstIndex(where: { $0.name == name && !["emoji:", "signe:"].contains(String($0.id.prefix(6))) }) else {
                lost.append(c.name)
                continue
            }
            if l.prefix(at).contains(where: { $0.id.hasPrefix("emoji:") || $0.id.hasPrefix("signe:") }) { behind.append(c.name) }
        }
        Tests.same(lost, [], "chaque commande se trouve par son nom exact")
        Tests.same(behind, [], "aucun émoji devant")
        m.query = "chrono"
        let ids = m.results.map(\.id)
        Tests.same(ids.contains("cmd:Chronomètre"), true, "chrono : la commande est là : \(ids)")
        for s in ["10 €", "2 ×", "19 €"] {
            m.query = s
            Tests.same(m.results.filter { $0.id.hasPrefix("cmd:") }.map(\.name), [], "aucune commande dans la recherche pour « \(s) »")
        }
    }
    /// Dans la vraie recherche : au plus six commandes, et une seule ligne quand la réponse immédiate ouvre la même fenêtre.
    private static func launcher() {
        let m = LauncherModel.shared
        CodeBoard.board.clearContents()
        defer { m.query = "" }
        for s in ["pdf", "enregistrer", "fenêtre", "écran"] {
            m.query = s
            Tests.same(m.results.filter { $0.id.hasPrefix("cmd:") }.count, 6, "six commandes au plus : \(s)")
        }
        for (s, n) in [
            ("json", "JSON et CSV"), ("csv", "JSON et CSV"), ("regex", "Testeur d'expressions régulières"), ("sha256", "Empreinte d'un fichier")
        ] {
            m.query = s
            Tests.same(m.results.filter { $0.name == n }.count, 1, "une seule ligne « \(n) » pour \(s)")
        }
        m.query = "2+3*4"
        Tests.same(m.results.first?.name, "14", "un calcul reste en tête")
    }
    /// Appelé à chaque lettre tapée.
    private static func speed() {
        _ = Command.index
        let t = CACurrentMediaTime()
        for _ in 0..<20 { for q in ["pdf", "bat", "espace disque", "enregistrer"] { _ = Command.matching(q) } }
        let ms = (CACurrentMediaTime() - t) / 80 * 1000
        Tests.same(ms < 2, true, "classement en moins de 2 ms, sans optimisation : \(ms) ms")
    }
}
#endif
