#if DEBUG
import AppKit
import SwiftUI

/// Vrais parcours sur des fichiers ambigus : ce qui a été supposé se voit dans la fenêtre, et s'y change.
/// Un menu déroulant ouvert bloquerait l'essai : son choix est fait par la fonction que le menu appelle, puis relu dans la fenêtre.
enum TestsEnergyClicks {
    private static func shows(_ w: NSWindow, _ s: String) -> Bool { Clicks.tree(w).contains { $0.label.contains(s) || $0.value.contains(s) } }
    private static func window(_ title: String) -> NSWindow? {
        let w = NSApp.windows.first { $0.title == title && $0.isVisible }
        Clicks.check(w != nil, "fenêtre « \(title) »")
        if let w { _ = Clicks.tree(w) }
        return w
    }
    /// Vrai si un menu déroulant de la fenêtre montre ce choix.
    private static func chosen(_ w: NSWindow, _ item: String) -> Bool { Clicks.tree(w).contains { $0.role == "AXPopUpButton" && $0.value == item } }
    private static func write(_ s: String, _ to: URL) { try? Data(s.utf8).write(to: to) }
    private static func rows(_ n: Int, _ f: (Int) -> String) -> String {
        (0..<n).map { TestsEnergyReading.stamp(TestsEnergyReading.at(2026, 4, 3, Double($0))) + ";" + f($0) }.joined(separator: "\n")
    }

    static func run() {
        let dir = FileManager.default.temporaryDirectory.appending(path: "clics-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        reading(dir)
        time(dir)
        solar(dir)
        sankey()
        air()
    }

    /// Un jour de relevés à trois décimales : ni la virgule ni l'ordre des dates ne sont prouvés.
    private static func reading(_ dir: URL) {
        let u = dir.appending(path: "douteux.csv"), big = dir.appending(path: "énorme.csv")
        write("Date;Puissance (kW);Air (°C)\n" + rows(24) { _ in "1,250;25,5" }, u)
        let b = DataBoard()
        ToolWindow.show(DataBoard.title, CGSize(width: 980, height: 740), onClose: { b.stop() }) { DataView(b: b) }
        b.open(u)
        guard let w = window(DataBoard.title) else { return }
        // La température prouve la virgule du fichier : 1,250 est donc 1,25, sans remarque.
        Clicks.check(Clicks.until { shows(w, "1,25 kW") }, "1,250 lu 1,25 kW")
        Clicks.check(shows(w, "dates jour/mois") && shows(w, "3 avr. 2026"), "ordre des dates écrit, et dit sans preuve")
        Clicks.check(chosen(w, "virgule") && chosen(w, "jour/mois"), "les deux choix sont dans la fenêtre")
        b.reread(CSVWish(monthFirst: true))
        Clicks.check(Clicks.until { shows(w, "dates mois/jour") && !shows(w, "sans preuve") && chosen(w, "mois/jour") }, "ordre des dates changé")
        b.reread(CSVWish(decimal: CSVSigns.dot, monthFirst: true))
        Clicks.check(Clicks.until { shows(w, "1\u{202f}250 kW") && chosen(w, "point") }, "point décimal choisi : 1 250 kW")
        Clicks.click(w, "Courbe de charge", role: "AXRadioButton")
        Clicks.check(Clicks.until { shows(w, "30\u{202f}000 kWh") && chosen(w, "Puissance en kW") }, "24 h à 1 250 kW")
        b.choose(.w)
        Clicks.check(Clicks.until { shows(w, "30 kWh") && chosen(w, "Puissance en W") }, "unité choisie : 24 h à 1 250 W")
        b.column = 1
        Clicks.check(Clicks.until { shows(w, "ni puissance ni énergie") && chosen(w, "À choisir") }, "une température ne donne aucun kWh")
        Clicks.check(!shows(w, "Facteur de charge"), "une température : aucun résultat affiché")
        // I5 : un fichier trop gros se dit, même quand une courbe est affichée. Fichier creux : il ne prend aucune place.
        FileManager.default.createFile(atPath: big.path, contents: nil)
        if let f = try? FileHandle(forWritingTo: big) {
            try? f.truncate(atOffset: 401_000_000)
            try? f.close()
        }
        b.column = 0
        Clicks.click(w, "Répartition", role: "AXRadioButton")
        b.open(big)
        Clicks.check(Clicks.until { shows(w, "401") && shows(w, "400") }, "fichier trop gros : message visible")
        Clicks.check(shows(w, "1\u{202f}250 kW"), "fichier trop gros : la courbe d'avant reste")
        w.close()
    }

    private static func time(_ dir: URL) {
        let u = dir.appending(path: "essai.csv")
        write("Temps (cycles);Puissance (kW)\n" + (0..<25).map { "\($0);2" }.joined(separator: "\n"), u)
        let b = DataBoard()
        ToolWindow.show(DataBoard.title, CGSize(width: 980, height: 740), onClose: { b.stop() }) { DataView(b: b) }
        b.open(u)
        guard let w = window(DataBoard.title) else { return }
        Clicks.check(Clicks.until { shows(w, "non reconnue") }, "unité de temps inconnue : signalée")
        Clicks.click(w, "Courbe de charge", role: "AXRadioButton")
        Clicks.check(Clicks.until { shows(w, "Choisis l'unité du temps") } && !shows(w, " kWh"), "unité de temps inconnue : aucune énergie")
        b.reread(CSVWish(tick: 3600))
        Clicks.check(Clicks.until { shows(w, "50 kWh") && chosen(w, "heures") }, "temps en heures : 50 kWh")
        w.close()
    }

    /// Le simulateur dit ce qu'il a lu, refuse une température, et laisse changer la colonne, l'unité et l'heure.
    private static func solar(_ dir: URL) {
        let u = dir.appending(path: "conso.csv")
        write("Date;Air (°C);Relevé A;Relevé B\n" + rows(72) { "25;" + ($0 % 24 == 19 ? "5" : "1") + ";2" }, u)
        let b = SolarBoard(SolarCase())
        b.compute()
        ToolWindow.show(SolarBoard.title, CGSize(width: 1060, height: 760), onClose: { b.stop() }) { SolarView(b: b) }
        b.open(u)
        guard let w = window(SolarBoard.title) else { return }
        func change(_ f: (inout LoadSource) -> Void) {
            guard var s = b.source else { return Clicks.check(false, "aucun fichier dans le simulateur") }
            f(&s)
            b.use(s)
        }
        Clicks.check(Clicks.until { shows(w, "Relevé A : Puissance en kW") }, "première colonne possible, pas la température")
        Clicks.check(shows(w, "est une supposition") && shows(w, "prises à l'heure du lieu"), "unité supposée et heure du fichier dites")
        Clicks.check(chosen(w, "Relevé A") && chosen(w, "Puissance en kW") && chosen(w, "Heure du lieu"), "colonne, unité et heure se changent dans la fenêtre")
        change { $0.universal = true }
        Clicks.check(Clicks.until { shows(w, "en UTC, ramenées") && chosen(w, "UTC") }, "heures du fichier en UTC, au choix")
        change { $0.pick(2) }
        Clicks.check(Clicks.until { shows(w, "Relevé B : Puissance en kW") }, "autre colonne")
        change { $0.pick(0) }
        Clicks.check(Clicks.until { shows(w, "ne donne ni puissance ni énergie") }, "température refusée")
        change { $0.unit = .w }
        Clicks.check(Clicks.until { shows(w, "Air : Puissance en W") }, "l'utilisateur a le dernier mot")
        // V3-7 : le fichier trop gros de l'essai précédent. Les menus de l'ancien fichier partent avec lui.
        b.open(dir.appending(path: "énorme.csv"))
        Clicks.check(Clicks.until { shows(w, "401") && !chosen(w, "Air") && !chosen(w, "Puissance en W") }, "fichier trop gros : plus aucun menu de l'ancien")
        w.close()
    }

    /// I4 : le diagramme remplacé par l'exemple revient d'un clic, même après avoir fermé la fenêtre.
    private static func sankey() {
        guard let w = Clicks.open(SankeyBoard.title), let area = Clicks.tree(w).first(where: { $0.role == "AXTextArea" }) else {
            return Clicks.check(false, "texte des flux")
        }
        Clicks.press(w, area)
        (w.firstResponder as? NSTextView)?.selectAll(nil)
        Clicks.type(w, "Mon travail [12345 kWh] Atelier\n")
        Clicks.click(w, "Remettre l'exemple", role: "AXButton")
        Clicks.check(Clicks.until { shows(w, "Panneaux PV") && !shows(w, "Mon travail") }, "exemple remis")
        w.close()
        guard let x = Clicks.open(SankeyBoard.title) else { return }
        Clicks.click(x, "Reprendre mon texte", role: "AXButton")
        Clicks.check(Clicks.until { shows(x, "Atelier") }, "mon texte repris après fermeture")
        x.close()
    }

    /// J17 : 2 bar ne sont à aucune altitude, la fenêtre garde la pression.
    private static func air() {
        AirBoard.show(AirText.parse("air 28 75 pression 2 bar"))
        Clicks.pump(0.4)
        guard let w = window(AirBoard.title) else { return }
        func pressure() -> String? { Clicks.find(w, "Pression", role: "AXTextField")?.value }
        Clicks.check(Clicks.until { pressure() == "2000" && shows(w, "8,948") }, "2 bar gardés : 8,948 g/kg, pression \(pressure() ?? "absente")")
        Clicks.check(shows(w, "n'est qu'un repère"), "2 bar : l'altitude ne compte pas")
        guard let n = Clicks.find(w, "Altitude", role: "AXTextField") else { return Clicks.check(false, "champ Altitude") }
        Clicks.press(w, n)
        (w.firstResponder as? NSTextView)?.selectAll(nil)
        Clicks.type(w, "1200")
        w.makeFirstResponder(nil)
        // 877,155 hPa et 20,79 g/kg à 1 200 m, refaits en Python.
        Clicks.check(Clicks.until { (pressure() ?? "").hasPrefix("877,15") && shows(w, "20,79") }, "altitude tapée : la pression suit, \(pressure() ?? "")")
        w.close()
    }
}
#endif
