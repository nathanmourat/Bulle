import AppKit
import SwiftUI

let energyOptions = OptGroup(
    name: "Énergie et mesures", symbol: "sun.max",
    list: [
        num(
            "energy.base", "Talon : part du temps passée en dessous",
            "Le talon d'une courbe de charge est la puissance sous laquelle elle passe cette part du temps.", 5, 1...25, 1, "%"),
        pick(
            "energy.sum", "Calcul de l'énergie",
            "Rectangles : chaque valeur vaut pour tout son pas. Trapèzes : on relie les valeurs. Automatique : rectangles si le pas est régulier.",
            ["Automatique", "Rectangles", "Trapèzes"]),
        tog("energy.light", "Figures enregistrées sur fond blanc", "Pour un rapport. Éteint : fond sombre.", true)
    ])
enum EnergySearch {
    /// Appelé à chaque lettre : les deux lectures sortent dès la première lettre qui ne convient pas.
    static func answers(_ s: String) -> [Found] {
        let air = AirText.answers(s)
        return air.isEmpty ? Exchanger.answers(s) : air
    }
}
var energyCommands: [Command] {
    [
        cmd("Simulateur solaire", "sun.max", "photovoltaique pv autoconsommation autoproduction batterie rentabilite lcoe van pvgis productible kwc") {
            SolarBoard.show()
        },
        cmd("Air humide", "humidity", "humidite psychrometrie rosee enthalpie climatisation deshumidification diagramme psychrometrique hvac") { AirBoard.show() },
        cmd("Diagramme de Sankey", "arrow.triangle.branch", "flux energie bilan pertes svg") { SankeyBoard.show() },
        cmd("Analyser un fichier de mesures…", "chart.xyaxis.line", "csv tsv courbe charge talon pointe monotone facteur puissance fourier fft histogramme boite moustaches donnees") {
            DataBoard.show()
        }
    ]
}
/// Ce que ce chantier ajoute au menu des fichiers.
func dataMenu(_ m: Pop, _ l: [URL]) {
    guard l.count == 1, let u = l.first, ["csv", "tsv", "txt", "dat"].contains(u.pathExtension.lowercased()) else { return }
    m.add("Analyser les mesures", symbol: "chart.xyaxis.line") { DataBoard.show(u) }
    if u.pathExtension.lowercased() == "txt" { return }
    m.add("Simuler le solaire avec cette consommation", symbol: "sun.max") { SolarBoard.show(file: u) }
}
