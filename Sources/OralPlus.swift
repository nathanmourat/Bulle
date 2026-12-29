import AppKit
import SwiftUI

// Oral et enregistrements : réglages, commandes, accroches.
// Le plan et le chronomètre sont dans OralPlan.swift, la barre dans OralLive.swift, les notes dans AudioNotes….swift.

let oralOptions = OptGroup(
    name: "Oral et enregistrements", symbol: "person.wave.2",
    list: [
        num("oral.wait", "Départ du chronomètre", "Le temps de lancer le diaporama.", 5, 0...30, 1, "s"),
        tog(
            "oral.hide", "Cacher la barre aux partages d'écran",
            "macOS le demande aux apps qui filment l'écran. Certaines la montrent quand même, et un projecteur en recopie affiche tout.", true),
        pick("oral.side", "Place de la barre", "", ["En haut de l'écran", "En bas de l'écran"]),
        pick("oral.screen", "Écran de la barre", "", ["Celui du Mac", "Celui du curseur"]),
        rows("oral.apps", "Autres apps de présentation", "Keynote, PowerPoint et Aperçu comptent déjà. Un nom d'app par ligne."),
        tog("oral.ask", "Rappeler de demander l'accord avant d'enregistrer", "", true),
        tog("oral.auto", "Un repère de temps à chaque nouveau paragraphe", "Dans les notes, pendant un enregistrement."),
        num("oral.back", "Reprendre l'écoute avant le repère", "Un clic sur [12:40] démarre un peu plus tôt.", 3, 0...15, 1, "s"),
        pick("oral.lang", "Langue des transcriptions", "Reconnue sur ce Mac. Rien n'est envoyé.", ["Français", "Anglais", "Espagnol"])
    ])

enum OralHooks {
    static func start() {
        Hooks.onQuit.append {
            Oral.shared.stop(keep: false)
            AudioNotes.shared.flush()
            // Un fichier audio qui n'est pas refermé est illisible.
            Recorder.shared.finish()
        }
    }
}

var oralCommands: [Command] {
    [
        cmd("Répéter une soutenance", "person.wave.2", "oral presentation chronometre diapo plan minuteur") { OralSetup.show() },
        cmd("Démarrer la répétition", "play.circle", "oral soutenance chronometre") {
            if let p = Oral.plans.list.first { Oral.shared.start(p) } else { OralSetup.show() }
        },
        cmd("Terminer la répétition", "stop.circle", "oral soutenance bilan arreter") {
            if Oral.shared.on { Oral.shared.stop() } else { Toast.show("timer", "Aucune répétition en cours") }
        },
        cmd("Répétition : diapo suivante", "chevron.right", "avancer") { Oral.shared.turn(1) },
        cmd("Répétition : diapo précédente", "chevron.left", "reculer") { Oral.shared.turn(-1) },
        cmd("Répétition : partie suivante", "forward.end", "jalon") { Oral.shared.nextPart() },
        cmd("Répétition : pause", "pause.circle", "reprendre arreter") { Oral.shared.pause() },
        cmd("Bilan de la dernière répétition", "chart.bar.horizontal.page", "oral soutenance temps par diapo") { OralReport.last() },
        cmd("Notes reliées à un enregistrement", "waveform.badge.plus", "cours reunion audio repere temps transcription ecouter") { AudioNotes.show() },
        cmd("Enregistrer un cours avec des notes", "record.circle.fill", "enregistrer reunion audio micro dictaphone") {
            AudioNotes.show(); AudioNotes.shared.record()
        },
        cmd("Marquer un moment important", "star", "enregistrement repere etoile cours") { AudioNotes.shared.mark(star: true) },
        cmd("Ajouter un repère de temps", "clock.badge", "enregistrement note cours") { AudioNotes.shared.mark(star: false) },
        cmd("Chercher dans mes enregistrements", "waveform.badge.magnifyingglass", "transcription audio cours mot prononce") { AudioNotes.show(find: true) }
    ]
}
