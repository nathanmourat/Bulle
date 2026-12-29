import AppKit
import SwiftUI

// Actions sur le texte sélectionné dans une autre app : réglages, commandes, accroches.
// La lecture est dans Selected.swift, les transformations dans Text….swift, la fenêtre dans SelectionView.swift.

let selectionOptions = OptGroup(
    name: "Texte sélectionné", symbol: "text.cursor",
    list: [
        pick(
            "sel.click", "Un clic sur une action", "Le résultat est toujours montré avant de masquer des données ou d'expliquer.",
            ["Montre le résultat", "Copie le résultat", "Remplace la sélection"]),
        pick("sel.place", "Place de la fenêtre", "", ["Près du curseur", "Au milieu de l'écran"]),
        tog(
            "sel.tip", "Mini-bulle après une sélection à la souris",
            "Seulement dans les apps de la liste, et si l'app donne sa sélection à l'accessibilité.", then: { SelectionTip.sync() }),
        rows("sel.tipApps", "Apps où la mini-bulle apparaît", "Un nom d'app par ligne. Liste vide : jamais.", "", then: { SelectionTip.sync() }),
        tog(
            "sel.warn", "Prévenir quand une copie contient des données personnelles",
            "E-mails, téléphones, adresses réseau, chemins, clés. La recherche se fait sur ce Mac."),
        tog("sel.names", "Repérer aussi les noms de personnes", "macOS les devine d'après la phrase : il en oublie et se trompe parfois.", true),
        num("type.speed", "Vitesse de « Coller en tapant »", "Baisse-la si des lettres se perdent.", 40, 5...200, 5, "car./s"),
        num("type.delay", "Délai avant de taper", "Le temps de cliquer dans le champ.", 2, 0...10, 1, "s"),
        pick(
            "type.lines", "Retours à la ligne en tapant", "Dans une messagerie, la touche Retour peut envoyer le message.",
            ["Touche Retour", "Majuscule et Retour", "Une espace"])
    ])

/// Une transformation d'un clic. `run` rend nil quand le texte ne s'y prête pas.
enum TextAct: String, CaseIterable, Identifiable {
    case markdown, latex, tabs, transpose, comma, point, typo, clean, sort, unique
    var id: String { rawValue }
    var name: String {
        switch self {
        case .markdown: "Tableau Markdown"
        case .latex: "Tableau LaTeX"
        case .tabs: "Colonnes pour Excel"
        case .transpose: "Transposer"
        case .comma: "Virgules décimales"
        case .point: "Points décimaux"
        case .typo: "Typographie française"
        case .clean: "Nettoyer les espaces"
        case .sort: "Trier les lignes"
        case .unique: "Retirer les doublons"
        }
    }
    /// Nom de la commande dans la recherche, les raccourcis et les règles.
    var command: String {
        switch self {
        case .markdown: "Sélection en tableau Markdown"
        case .latex: "Sélection en tableau LaTeX"
        case .tabs: "Sélection en colonnes pour Excel"
        case .transpose: "Transposer le tableau sélectionné"
        case .comma: "Mettre des virgules décimales dans la sélection"
        case .point: "Mettre des points décimaux dans la sélection"
        case .typo: "Typographie française sur la sélection"
        case .clean: "Nettoyer les espaces de la sélection"
        case .sort: "Trier les lignes sélectionnées"
        case .unique: "Retirer les lignes en double de la sélection"
        }
    }
    var symbol: String {
        switch self {
        case .markdown: "tablecells"
        case .latex: "function"
        case .tabs: "tablecells.badge.ellipsis"
        case .transpose: "arrow.triangle.swap"
        case .comma: "textformat.123"
        case .point: "textformat.123"
        case .typo: "quote.opening"
        case .clean: "eraser"
        case .sort: "arrow.up.arrow.down"
        case .unique: "line.3.horizontal.decrease"
        }
    }
    var sign: String { self == .comma ? "1,5" : self == .point ? "1.5" : symbol }
    var forTable: Bool { [.markdown, .latex, .tabs, .transpose].contains(self) }
    /// Pourquoi l'action ne change rien.
    var refusal: String { forTable ? "Aucun tableau reconnu dans ce texte" : "Rien à changer dans ce texte" }

    func run(_ s: String) -> String? {
        let out: String? =
            switch self {
            case .markdown: TextGrid.parse(s)?.markdown
            case .latex: TextGrid.parse(s)?.latex
            case .tabs: TextGrid.parse(s)?.tabs
            case .transpose: TextGrid.parse(s)?.transposed.text
            // Une série de décimaux « 1.5,2.5 » n'a de sens qu'en colonnes : le tableau passe avant le texte.
            case .comma: TextGrid.parse(s).flatMap { $0.sep == "," ? $0.commas : nil } ?? TextNumbers.toComma(s)
            case .point: TextGrid.points(s)
            case .typo: TextTypo.french(s)
            case .clean: TextSpaces.clean(s)
            case .sort: TextSpaces.sorted(s)
            case .unique: TextSpaces.unique(s)
            }
        return out == s ? nil : out
    }
}

enum SelectionHooks {
    static func start() {
        SelectionTip.sync()
        Hooks.onActivate.append { _ in SelectionTip.sync() }
        Hooks.onQuit.append { Typist.shared.stop() }
    }

    /// Un texte vient d'être copié : prévenir s'il contient des données personnelles, sans les montrer.
    static func copied(_ t: String) {
        guard opt("sel.warn"), t.utf16.count < 50_000 else { return }
        DispatchQueue.global(qos: .utility).async {
            let l = TextMask.find(t, names: false)
            guard !l.isEmpty else { return }
            let what = TextMask.summary(l)
            DispatchQueue.main.async {
                Toast.show("person.badge.shield.checkmark", trFormat("Copie avec des données personnelles : %@", what), seconds: 7, button: "Masquer…") {
                    SelectionBar.show(copied: t, first: .mask)
                }
            }
        }
    }
}

/// Dans la recherche : « typo », « anonymiser », « taper » ou « enregistrement », suivis d'un texte.
enum SelectionSearch {
    /// Mots qui cherchent dans les enregistrements. Le texte qui les suit ne part pas non plus vers les suggestions du web.
    static let recordings: Set<String> = ["enregistrement", "enregistrements", "audio"]
    static func entries(_ raw: String, _ q: String) -> [Entry] {
        guard let f = q.first, "tae".contains(f), let i = raw.firstIndex(of: " ") else { return [] }
        let head = LauncherModel.fold(String(raw[..<i])), rest = raw[i...].trimmingCharacters(in: .whitespaces)
        guard !rest.isEmpty else { return [] }
        switch head {
        case "typo":
            guard rest.count > 2 else { return [] }
            let t = TextTypo.french(rest)
            return [SearchMore.copy("typo", t, "quote.opening", "Typographie française · Entrée pour copier", t)]
        case "anonymiser":
            let t = TextMask.apply(rest, TextMask.find(rest, names: false))
            return [SearchMore.copy("anonymiser", t, "person.badge.shield.checkmark", "À relire avant d'envoyer · Entrée pour copier", t)]
        case "taper":
            return [SearchMore.entry("taper", "Taper « \(rest) »", "keyboard", "Lettre par lettre, dans l'app de devant") { Typist.shared.begin(rest) }]
        case _ where recordings.contains(head):
            return [
                SearchMore.entry(
                    "enregistrements", "Chercher « \(rest) » dans mes enregistrements", "waveform.badge.magnifyingglass",
                    "Dans les transcriptions déjà faites"
                ) { AudioNotes.show(search: rest) }
            ]
        default: return []
        }
    }
}

var selectionCommands: [Command] {
    [
        cmd("Agir sur le texte sélectionné", "text.cursor", "selection barre actions calculer convertir remplacer") { SelectionBar.start() },
        cmd("Calculer le texte sélectionné", "equal", "selection calcul conversion unite resultat") { SelectionBar.start(.calc) },
        cmd("Statistiques des nombres sélectionnés", "chart.bar", "selection somme moyenne ecart type mediane minimum maximum additionner") {
            SelectionBar.start(.stats)
        },
        cmd(
            "Anonymiser le texte sélectionné", "person.badge.shield.checkmark", "selection masquer email numero adresse donnees personnelles cle partage"
        ) { SelectionBar.start(.mask) },
        cmd("Expliquer le texte sélectionné", "questionmark.bubble", "selection erreur commande shell formule excel code assistant ia") {
            SelectionBar.start(.explain)
        },
        cmd("Expliquer le texte copié", "questionmark.bubble.fill", "erreur commande shell formule excel code assistant ia presse-papiers") {
            Explain.copied()
        },
        cmd("Expliquer un message affiché à l'écran", "text.viewfinder", "erreur zone capture assistant ia") { Explain.onScreen() },
        cmd("Actions sur le texte copié", "doc.on.clipboard", "presse-papiers convertir tableau typographie anonymiser") { SelectionBar.copied() },
        cmd("Coller en tapant", "keyboard", "taper lettre par lettre portail machine virtuelle bloque refuse") { Typist.shared.paste() },
        cmd("Arrêter de taper", "keyboard.badge.ellipsis", "coller en tapant stop") { Typist.shared.stop(say: true) },
        cmd("Coller le tableau transposé", "arrow.triangle.swap", "lignes colonnes presse-papiers") { SelectionBar.pasteTable(.transpose) },
        cmd("Coller le tableau en Markdown", "tablecells", "convertir presse-papiers") { SelectionBar.pasteTable(.markdown) },
        cmd("Coller le tableau en LaTeX", "function", "tabular rapport presse-papiers convertir") { SelectionBar.pasteTable(.latex) }
    ]
        + TextAct.allCases.map { a in
            cmd(a.command, a.symbol, "selection texte " + a.rawValue + " " + LauncherModel.fold(a.name)) { SelectionBar.start(.act(a)) }
        }
}
