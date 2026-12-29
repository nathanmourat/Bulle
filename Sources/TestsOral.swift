#if DEBUG
import AppKit
import AVFoundation
import SwiftUI

/// Essais de la soutenance et des notes reliées au son. Aucun micro, aucun bruit : les fichiers audio sont fabriqués.
enum TestsOral {
    static let panels = ["Répéter une soutenance", "Bilan de la dernière répétition", "Notes reliées à un enregistrement"]

    static var weird: [Weird.Target] {
        let plans = [OralPlan.example, "Intro : 2 min\nSuite : 1:30", "3 Un = 90 s", "Conclusion 1 min 30", "1-3 : 5"],
            notes = ["★ [12:40] loi d'Ohm\n[1:02:03] fin", "[99:99] [0:0:0] [[12:40]]"]
        let words = [
            "{\"langue\":\"fr\",\"mots\":[{\"t\":1.5,\"d\":0.2,\"m\":\"bonjour\"},{\"t\":2,\"d\":0.1,\"m\":\"l'énergie\"}]}",
            "{\"mots\":[{\"t\":1e300,\"d\":-1,\"m\":\"\"}]}"
        ]
        return [
            Weird.Target(name: "soutenance", seeds: plans, share: 0.5) {
                let p = OralPlan(minutes: Double(fr: $0) ?? 15, slides: Int(near: Double(fr: $0) ?? 0), text: $0), s = p.schedule
                _ = OralPlan.parse($0); _ = OralPlan.seconds($0); _ = s.gap(5, 100); _ = s.part(3); _ = s.planned(2); _ = p.last; _ = p.total
            },
            Weird.Target(name: "reperes", seeds: notes, share: 0.6) {
                _ = Stamp.stars($0); for f in Stamp.find($0) { _ = Stamp.text(f.time) }
            },
            Weird.Target(name: "transcription", seeds: words, share: 0.5) {
                if let l = HeardWords.decode(Data($0.utf8)) { _ = HeardWords.search("bonjour l", l); _ = HeardWords.prose(l); _ = HeardWords.join(l, l) };
                _ = HeardWords.search($0, [Heard(t: 1, d: 1, m: $0)])
            }
        ]
    }

    // MARK: Logique

    static func logic() { plan(); clock(); stamps(); words(); audio(); asking() }

    private static func plan() {
        for (s, r) in [("2 min", 120.0), ("1 min 30", 90), ("90 s", 90), ("1:30", 90), ("1h05", 3900), ("2", 120), ("2,5 min", 150), ("1 min 30 s", 90)] {
            Tests.near(OralPlan.seconds(s), r, 1e-9, "durée « \(s) »")
        }
        for s in ["", "abc", "1:75", "0 min", "-3 min", "99999 s"] { Tests.same(OralPlan.seconds(s), nil, "durée refusée « \(s) »") }
        let r = OralPlan.parse(OralPlan.example)
        Tests.same(r.parts.map(\.name), ["Intro", "Méthode", "Résultats", "Conclusion"], "parties");
        Tests.same(r.parts.map(\.seconds), [120, 360, 300, 90], "durées"); Tests.same(r.faults, [], "plan sans faute")
        Tests.same(r.parts.map { [$0.first, $0.last] }, [[1, 3], [4, 9], [10, 14], [15, 15]], "diapos")
        Tests.same(
            OralPlan.parse("1-3 A : 2 min\n3-4 B : 1 min\n5-4 C : 1 min\nD").faults.count, 3, "diapo prise deux fois, plage à l'envers, durée absente")
        Tests.same(OralPlan.parse("A : 1 min\n2 B : 1 min").faults.count, 1, "numéros à toutes les parties ou à aucune");
        Tests.same(OralPlan.parse("Intro 2 min 30").parts.first, .init(name: "Intro", first: nil, last: nil, seconds: 150), "sans deux-points")
        // Trois diapos en 120 s : 40 s chacune. Six diapos en 360 s : la 5 va de 180 à 240 s.
        let s = OralPlan(text: OralPlan.example).schedule
        Tests.same([s.slides.count, s.parts.count], [15, 4], "quinze diapos prévues"); Tests.near(s.planned(2), 40, 1e-9, "temps prévu d'une diapo")
        Tests.near(s.gap(5, 200), 0, 1e-9, "dans les temps"); Tests.near(s.gap(5, 280), 40, 1e-9, "retard"); Tests.near(s.gap(5, 100), -80, 1e-9, "avance");
        Tests.same(s.part(5), "Méthode", "partie en cours"); Tests.near(s.gap(99, 900), 30, 1e-9, "au-delà du plan")
        let m = OralPlan(text: "A : 1 min\nB : 2 min").schedule
        Tests.same(m.numbered, false, "plan par parties"); Tests.near(m.gap(1, 75), 15, 1e-9, "retard par partie");
        Tests.same(OralPlan().schedule.gap(1, 50), nil, "sans plan, ni avance ni retard")
        Tests.near(OralPlan(minutes: 10, slides: 5).schedule.planned(4), 120, 1e-9, "même temps pour chaque diapo");
        Tests.near(OralPlan(minutes: .infinity).total, 900, 0, "durée absurde")
        Tests.same(OralRun.say(40), "en retard de 0:40", "retard en mots"); Tests.same(OralRun.say(-70), "en avance de 1:10", "avance en mots");
        Tests.same(OralRun.clock(3725), "1:02:05", "heures")
    }

    private static func clock() {
        var c = OralClock(1000)
        c.turn(1, 1030); c.turn(-1, 1050); c.turn(-1, 1052)
        Tests.same(c.slide, 1, "pas de diapo avant la première")
        c.pause(true, 1060); c.turn(1, 1070); Tests.near(c.elapsed(1100), 60, 1e-9, "la pause arrête le temps");
        Tests.same(c.slide, 1, "rien ne bouge en pause")
        c.pause(false, 1100); c.turn(1, 1110); c.turn(1, 1115, last: 2); c.finish(1130)
        Tests.same(
            c.visits,
            [
                .init(slide: 1, at: 0, seconds: 30), .init(slide: 2, at: 30, seconds: 20), .init(slide: 1, at: 50, seconds: 20),
                .init(slide: 2, at: 70, seconds: 20)
            ], "temps de chaque passage")
        let r = OralRun(minutes: 2, text: "1 A : 30 s\n2 B : 1 min", seconds: 90, visits: c.visits)
        Tests.same(r.rows.map(\.seconds), [50, 40], "temps additionnés par diapo"); Tests.same(r.rows.map(\.long), [true, false], "diapo trop longue");
        Tests.same(r.rows.map(\.at), [0, 30], "premier passage")
        let free = OralRun(seconds: 100, visits: [(1, 20.0), (2, 22), (3, 58)].map { .init(slide: $0.0, seconds: $0.1) })
        Tests.same(free.rows.map(\.long), [false, false, true], "diapo trop longue, sans plan"); Tests.same(OralRun().rows.count, 0, "répétition vide")
        Tests.same([124, 49, 121, 123, 116, 0, 53].map { Oral.step($0) }, [1, 1, 1, -1, -1, 0, 0], "touches de diapo")
        Tests.same(
            [
                ("com.apple.iWork.Keynote", ""), ("com.apple.Keynote", ""), ("com.microsoft.Powerpoint", ""), ("com.apple.Preview", ""), ("x", "Skim"),
                ("com.apple.Safari", "Safari")
            ].map { Oral.presents($0.0, $0.1, ["skim"]) }, [true, true, true, true, true, false], "apps de présentation")
    }

    private static func stamps() {
        Tests.same([Stamp.text(760), Stamp.text(5), Stamp.text(3725), Stamp.text(-4)], ["[12:40]", "[00:05]", "[1:02:05]", "[00:00]"], "repères écrits")
        Tests.same(Stamp.find("a [12:40] é👩‍👩‍👧 [1:02:05] [12:75] [x] [1:75:00]").map(\.time), [760, 3725], "repères lus");
        Tests.near(Stamp.start(760, back: 3), 757, 0, "trois secondes avant : 12:37"); Tests.near(Stamp.start(1, back: 3), 0, 0, "jamais avant le début")
        for t in [0.0, 59, 60, 3599, 3600, 36_000] { Tests.same(Stamp.find(Stamp.text(t)).first?.time, t, "repère relu : \(t)") }
        let s = Stamp.stars("★ [12:40] Loi d'Ohm\n[13:00] rien\nÀ revoir ★ [14:00]")
        Tests.same(s.map(\.time), [760, 840], "moments importants"); Tests.same(s.map(\.line), ["Loi d'Ohm", "À revoir"], "texte des moments importants")
    }

    private static func words() {
        let l = [
            Heard(t: 1, d: 0.4, m: "Bonjour"), Heard(t: 1.5, d: 0.3, m: "à"), Heard(t: 1.8, d: 0.4, m: "tous."), Heard(t: 5, d: 0.5, m: "L'énergie"),
            Heard(t: 5.6, d: 0.5, m: "Solaire"), Heard(t: 60, d: 0.5, m: "énergie")
        ]
        Tests.same(HeardWords.search("énergie", l).map(\.time), [5, 60], "mot prononcé");
        Tests.same(HeardWords.search("ENERGIE sol", l).map(\.hit), ["L'énergie Solaire"], "mots qui se suivent, le dernier incomplet")
        Tests.same(HeardWords.search("energie solaire", l).first?.before, "Bonjour à tous.", "contexte");
        Tests.same(HeardWords.search("  ,", l).count, 0, "recherche vide"); Tests.same(HeardWords.search("tous", []).count, 0, "sans transcription")
        Tests.same(HeardWords.prose(l), "[00:01] Bonjour à tous.\n\n[00:05] L'énergie Solaire\n\n[01:00] énergie", "texte coupé aux silences")
        let a = Array(l[0..<3]), b = Array(l[3..<5])
        Tests.same(HeardWords.join(a, b), a + b, "suite ajoutée"); Tests.same(HeardWords.join(a, a + b), a + b, "texte repris depuis le début")
        for (x, y) in zip(HeardWords.join(b, a).map(\.t), [5, 5.6, 7.1, 7.6, 7.9]) { Tests.near(x, y, 1e-9, "heure repartie de zéro") };
        Tests.same(HeardWords.shifted(a, by: 55.123).first?.t, 56.12, "heure du morceau ajoutée")
        Tests.same(HeardWords.quiet([5, 0, 5, 4, 1, 3], from: 2), 4, "endroit le plus calme de la fin");
        Tests.same(HeardWords.quiet([], from: 3), 0, "aucun son")
    }

    /// Fichier audio fabriqué : un son continu, coupé d'un silence entre `from` et `to` secondes.
    static func tone(_ u: URL, seconds: Int, silence from: Double = 0, _ to: Double = 0, rate: Double = 8000) -> Bool {
        guard let f = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1),
            let b = AVAudioPCMBuffer(pcmFormat: f, frameCapacity: AVAudioFrameCount(rate)),
            let out = try? AVAudioFile(
                forWriting: u, settings: [AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: rate, AVNumberOfChannelsKey: 1, AVLinearPCMBitDepthKey: 16]
            ), let x = b.floatChannelData?[0]
        else { return false }
        b.frameLength = AVAudioFrameCount(rate)
        for s in 0..<seconds {
            for i in 0..<Int(rate) { let t = Double(s) + Double(i) / rate; x[i] = t >= from && t < to ? 0 : Float(0.3 * sin(2 * .pi * 220 * t)) }
            guard (try? out.write(from: b)) != nil else { return false }
        }
        return true
    }
    private static func audio() {
        let u = FileManager.default.temporaryDirectory.appending(path: "bulle-son-\(UUID().uuidString).wav")
        defer { try? FileManager.default.removeItem(at: u) }
        Tests.same(tone(u, seconds: 130, silence: 48, 50), true, "son fabriqué")
        guard let f = try? AVAudioFile(forReading: u) else { Tests.same(true, false, "son relu"); return }
        var cuts: [Double] = [], total = 0.0
        while f.framePosition < f.length, let b = Scribe.next(f) { total += Double(b.frameLength) / 8000; cuts.append(Double(f.framePosition) / 8000) }
        Tests.same((cuts.first ?? 0) > 48 && (cuts.first ?? 0) < 50, true, "coupé dans le silence : \(cuts)");
        Tests.near(total, 130, 0.001, "aucun son perdu entre les morceaux"); Tests.same(cuts.count, 3, "trois morceaux")
    }

    /// L'enregistrement est redemandé pendant que macOS pose sa question sur le micro. La question est simulée, aucun micro ne s'ouvre.
    private static func asking() {
        var answers: [(Bool) -> Void] = [], files: [URL?] = []
        Recorder.access = { answers.append($0) }
        defer { Recorder.access = nil; try? FileManager.default.removeItem(at: Recorder.folder) }
        let r = Recorder()
        for _ in 0..<2 { r.begin("Essai") { files.append($0) } }
        Tests.same(answers.count, 1, "une seule question"); Tests.same(files.count, 0, "rien avant la réponse")
        answers[0](true)
        Tests.same(files.count, 1, "un seul enregistreur"); Tests.same(files.first == r.file && r.recording, true, "le bilan suit le bon fichier")
        r.finish()
        r.begin("Essai") { files.append($0) }
        answers[1](false)
        Tests.same(files.last, .some(nil), "micro refusé"); Tests.same(r.recording, false, "rien n'est enregistré")
        // La fenêtre Micro se ferme avant la réponse, puis un vrai enregistrement est demandé.
        r.meter(); r.stop(); r.begin("Essai") { files.append($0) }
        answers[2](true)
        Tests.same(files.count, 2, "une réponse périmée n'ouvre rien"); answers[3](true)
        Tests.same([files.count, r.recording ? 1 : 0], [3, 1], "la bonne réponse, si")
        r.finish()
    }

    // MARK: Fenêtres

    static func clicks() { rehearse(); lesson(); elsewhere() }

    /// Un cours arrêté ailleurs, fenêtre des notes fermée : le suivant doit bien s'enregistrer.
    private static func elsewhere() {
        defer { try? FileManager.default.removeItem(at: Recorder.folder) }
        let notes = AudioNotes.shared
        Deed.find("Enregistrer un cours avec des notes")?.run()
        Clicks.pump(0.2)
        Clicks.check(notes.live && Recorder.shared.recording, "premier cours enregistré")
        ToolWindow.close(AudioNotes.title)
        Clicks.pump(1.1)      // un nom de fichier par seconde
        // Sans la fenêtre, et tout de suite : quand elle est encore en mémoire, elle relit l'état un instant après.
        Recorder.shared.finish()
        notes.record()
        Clicks.check(notes.live && Recorder.shared.recording && Recorder.shared.file == notes.current, "second cours enregistré aussi")
        notes.finish()
        ToolWindow.close(AudioNotes.title)
        // Une répétition ne doit pas arrêter l'enregistrement d'un autre.
        let wait = optI("oral.wait"), runs = Oral.runs.list
        defer { setOpt("oral.wait", wait); Oral.runs.list = runs }
        setOpt("oral.wait", 0)
        var plan = OralPlan(name: "Essai", minutes: 1, text: "Intro : 1")
        plan.record = true
        Oral.shared.start(plan)
        Recorder.shared.finish()
        Clicks.pump(1.1)
        Recorder.shared.begin("Cours") { _ in }
        Oral.shared.stop(keep: false)
        Clicks.check(Recorder.shared.recording, "le cours continue après la répétition")
        Recorder.shared.finish()
    }

    private static func rehearse() {
        let plans = Oral.plans.list, runs = Oral.runs.list, wait = optI("oral.wait")
        defer { Oral.plans.list = plans; Oral.runs.list = runs; setOpt("oral.wait", wait) }
        setOpt("oral.wait", 0)
        Oral.runs.list = []
        Oral.plans.list = [OralPlan(name: "Essai", minutes: 15, text: OralPlan.example)]
        guard let w = Clicks.open("Répéter une soutenance") else { return }
        Clicks.click(w, "Démarrer", role: "AXButton")
        guard Oral.shared.on, let bar = Oral.shared.bar else { return Clicks.check(false, "répétition démarrée") }
        Clicks.check(bar.isVisible && bar.sharingType == NSWindow.SharingType.none, "barre présente et cachée aux partages")
        Clicks.click(bar, "Diapo suivante", role: "AXButton"); Clicks.click(bar, "Diapo suivante", role: "AXButton");
        Clicks.click(bar, "Diapo précédente", role: "AXButton")
        Clicks.check(Oral.shared.slide == 2, "diapos comptées : \(Oral.shared.slide)"); Clicks.pump(1.3)
        Clicks.check(Oral.shared.elapsed > 1, "le temps avance : \(Oral.shared.elapsed)");
        Clicks.check(Clicks.tree(bar).contains { $0.label.contains("Intro · diapo 2") || $0.value.contains("Intro · diapo 2") }, "partie affichée")
        Clicks.click(bar, "Terminer", role: "AXButton")
        Clicks.check(!Oral.shared.on && Oral.shared.bar == nil && Oral.runs.list.count == 1, "répétition terminée et gardée")
        guard let r = NSApp.windows.first(where: { $0.title == OralReport.title && $0.isVisible }) else { return Clicks.check(false, "bilan ouvert") }
        Clicks.click(r, "Copier le bilan", role: "AXButton");
        Clicks.check(Clipboard.trial.contains("Diapo 2 (Intro)"), "bilan copié : \(Clipboard.trial.prefix(120))"); r.close()
    }

    private static func lesson() {
        let u = Recorder.folder.appending(path: "Cours d'essai.wav"), auto = opt("oral.auto"), notes = AudioNotes.shared
        try? FileManager.default.createDirectory(at: Recorder.folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: Recorder.folder); setOpt("oral.auto", auto) }
        setOpt("oral.auto", false)
        Clicks.check(tone(u, seconds: 800), "son fabriqué");
        Clicks.check(
            HeardWords.write([Heard(t: 30, d: 0.5, m: "La"), Heard(t: 30.6, d: 0.5, m: "photosynthèse")], u, language: "fr"), "transcription écrite")
        guard let w = Clicks.open("Notes reliées à un enregistrement") else { return }
        func editor(_ v: NSView?) -> StampTextView? {
            (v as? StampTextView).flatMap { $0.isEditable ? $0 : nil } ?? v?.subviews.lazy.compactMap(editor).first
        }
        Clicks.check(Clicks.until { notes.player.length > 799 }, "enregistrement ouvert : \(notes.player.length)")
        guard let v = editor(w.contentView) else { return Clicks.check(false, "champ de notes") }
        w.makeFirstResponder(v); v.setSelectedRange(NSRange(location: (v.string as NSString).length, length: 0));
        Clicks.type(w, "Loi d'Ohm [12:40] à revoir")
        let at = (v.string as NSString).range(of: "[12:40]"),
            link = at.location == NSNotFound ? nil : v.textStorage?.attribute(.link, at: at.location, effectiveRange: nil)
        Clicks.check(link != nil, "repère devenu un lien : \(v.string.suffix(60).debugDescription), \(String(describing: w.firstResponder))")
        if let link { v.clicked(onLink: link, at: at.location) }
        Clicks.check(abs(notes.player.time - 757) < 0.2, "un clic sur [12:40] lance à 12:37 : \(notes.player.time)")
        Clicks.click(w, "Moment important", role: "AXButton"); Clicks.check(v.string.contains("★ [12:37]"), "moment noté pendant l'écoute")
        Clicks.field(w, 0, "photosyn");
        Clicks.check(
            Clicks.until { notes.found.count == 1 },
            "mot retrouvé dans la transcription : \(notes.query), \(notes.found.count)"
        )
        if let p = notes.found.first { notes.go(p); Clicks.check(abs(notes.player.time - 30.1) < 0.2, "saut au mot prononcé : \(notes.player.time)") }
        notes.flush();
        Clicks.check((try? String(contentsOf: AudioNotes.note(u), encoding: .utf8))?.contains("Loi d'Ohm") == true, "note écrite à côté du son")
        notes.query = ""; Clicks.pump(0.3)
        Clicks.click(w, "Lancer l'enregistrement", role: "AXButton");
        Clicks.check(notes.live && Recorder.shared.recording && notes.current != u, "enregistrement en cours (simulé)"); Clicks.pump(1.2)
        setOpt("oral.auto", true)
        if let v = editor(w.contentView) {
            w.makeFirstResponder(v); v.setSelectedRange(NSRange(location: (v.string as NSString).length, length: 0));
            v.doCommand(by: #selector(NSResponder.insertNewline(_:))); Clicks.pump(0.1)
            Clicks.check(v.string.hasSuffix("\n[00:01] "), "repère au nouveau paragraphe : \(v.string.suffix(20))")
        } else {
            Clicks.check(false, "champ de notes pendant l'enregistrement")
        }
        Clicks.click(w, "Arrêter", role: "AXButton"); Clicks.check(!notes.live && !Recorder.shared.recording, "enregistrement arrêté"); w.close()
        Clicks.check(notes.current == nil && notes.text.isEmpty && !notes.player.playing, "tout est rendu à la fermeture")
    }
}
#endif
