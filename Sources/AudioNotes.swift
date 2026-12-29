import AppKit
import AVFoundation
import SwiftUI

/// Notes écrites à côté d'un enregistrement : même nom, avec .md pour la note et .mots.json pour la transcription.
final class AudioNotes: ObservableObject {
    static let shared = AudioNotes()
    static let title = "Notes et enregistrement", kinds = ["m4a", "mp3", "wav", "aif", "aiff", "caf", "aac", "mp4", "mov"]
    struct Item: Identifiable, Equatable {
        let url: URL, date: Date, seconds: Double, heard: Bool; var id: String { url.path };
        var name: String { url.deletingPathExtension().lastPathComponent }
    }

    @Published private(set) var items: [Item] = []
    @Published private(set) var current: URL?
    @Published var text = "" { didSet { if !loading, text != oldValue { changed() } } }
    @Published private(set) var words: [Heard] = [] { didSet { prose = HeardWords.prose(words) } }
    private(set) var prose = ""
    @Published var query = "" { didSet { if query != oldValue { search() } } }
    @Published private(set) var found: [Place] = []
    @Published private(set) var live = false
    /// Enregistrements qui attendent leur transcription, celui en cours compris.
    @Published private(set) var queue: [URL] = []
    /// Passage trouvé dans un enregistrement.
    struct Place: Identifiable, Equatable { let url: URL, at: HeardWords.Found; var id: String { url.path + "\(at.time)" } }
    let player = Listen(), scribe = Scribe()
    /// Insère du texte à l'endroit du curseur ; donné par l'éditeur tant qu'il est à l'écran.
    var insert: ((String) -> Void)?
    private var loading = false, pending: DispatchWorkItem?, hunt: Task<Void, Never>?, heard: [URL: [Heard]] = [:]
    private var opened = false

    // MARK: Fenêtre

    static func show(search q: String = "", find: Bool = false) {
        let m = shared
        m.check()
        m.opened = true
        if m.live { Toast.dismiss() }
        m.reload()
        if m.current == nil, let u = Recorder.shared.file ?? m.items.first?.url { m.open(u) }
        ToolWindow.show(title, CGSize(width: 900, height: 640), onClose: m.closed) {
            AudioNotesView(notes: m, player: m.player, scribe: m.scribe, find: find)
        }
        if !q.isEmpty { m.query = q }
    }
    /// La fenêtre se ferme : lecture et transcription s'arrêtent, l'enregistrement continue.
    private func closed() {
        flush()
        player.stop()
        stopScribe()
        hunt?.cancel()
        opened = false
        heard = [:]
        found = []
        query = ""
        insert = nil
        words = []
        if live {
            Toast.show("record.circle", "Enregistrement en cours", seconds: 86_400, button: "Arrêter") { [weak self] in self?.finish() }
        } else {
            forget()
        }
    }
    private func forget() { current = nil; loading = true; text = ""; loading = false }

    func reload() {
        let l =
            (try? FileManager.default.contentsOfDirectory(
                at: Recorder.folder, includingPropertiesForKeys: [.contentModificationDateKey], options: .skipsHiddenFiles)) ?? []
        let audio = l.filter { Self.kinds.contains($0.pathExtension.lowercased()) }.prefix(2000)
        let now = Recorder.shared.file, known = Dictionary(items.map { ($0.url, $0.seconds) }, uniquingKeysWith: { a, _ in a })
        func item(_ u: URL, _ s: Double) -> Item {
            Item(
                url: u, date: (try? u.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast, seconds: s,
                heard: FileManager.default.fileExists(atPath: HeardWords.side(u).path))
        }
        items = audio.map { item($0, known[$0] ?? 0) }.sorted { $0.date > $1.date }
        // La durée demande d'ouvrir chaque fichier : hors du fil principal, une seule fois.
        let missing = items.filter { $0.seconds == 0 && $0.url != now }.map(\.url)
        guard !missing.isEmpty else { return }
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let d = Dictionary(
                missing.map { u in (u, (try? AVAudioFile(forReading: u)).map { Double($0.length) / $0.processingFormat.sampleRate } ?? 0) },
                uniquingKeysWith: { a, _ in a })
            DispatchQueue.main.async { if let self { self.items = self.items.map { x in d[x.url].map { item(x.url, $0) } ?? x } } }
        }
    }
    static func note(_ audio: URL) -> URL { audio.deletingPathExtension().appendingPathExtension("md") }

    func open(_ u: URL) {
        flush()
        let n = Self.note(u), kept = (try? String(contentsOf: n, encoding: .utf8)) ?? (try? String(contentsOf: n, encoding: .isoLatin1))
        // Une note présente mais illisible serait écrasée à la première lettre tapée.
        if kept == nil, FileManager.default.fileExists(atPath: n.path) {
            Toast.show("xmark.octagon", "Cette note est illisible : rien n'est changé"); return
        }
        player.stop()
        current = u
        loading = true
        text = kept ?? "# \(u.deletingPathExtension().lastPathComponent)\n\n"
        loading = false
        words = HeardWords.read(u) ?? []
        if u != Recorder.shared.file { player.load(u) }
    }

    // MARK: Note

    private func changed() {
        pending?.cancel()
        let w = DispatchWorkItem { [weak self] in self?.write() }
        pending = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8, execute: w)
    }
    func flush() { if let p = pending { p.cancel(); write() } }
    private func write() {
        pending = nil
        guard let u = current else { return }
        if (try? Data(text.utf8).write(to: Self.note(u), options: .atomic)) == nil { Toast.show("xmark.octagon", "La note n'a pas pu être enregistrée") }
    }

    /// L'instant à noter : celui de l'enregistrement en cours, sinon celui de l'écoute.
    var now: Double { live ? Recorder.shared.time : player.time }
    /// Pose un repère. Sans fenêtre ouverte, il s'ajoute à la fin de la note de l'enregistrement en cours.
    func mark(star: Bool) {
        check()
        if !opened, !live, let u = Recorder.shared.file { follow(u) }
        guard current != nil, opened || live else { Toast.show("record.circle", "Aucun enregistrement en cours"); return }
        let s = (star ? Stamp.star + " " : "") + Stamp.text(now) + " "
        if let insert {
            insert(s)
        } else {
            text += (text.isEmpty || text.hasSuffix("\n") ? "" : "\n") + s + "\n"
            flush()
            Toast.show(star ? "star.fill" : "clock", trFormat(star ? "Moment important noté à %@" : "Repère noté à %@", Stamp.text(now)), seconds: 2)
        }
    }

    // MARK: Enregistrer

    /// Un enregistrement lancé ailleurs (commande, mode cours) reçoit aussi ses notes.
    private func follow(_ u: URL) { open(u); live = true }
    func record() {
        // Le cours d'avant a pu être arrêté ailleurs : sans cette relecture, celui-ci ne s'enregistrerait pas.
        check()
        guard !live else { return }
        if let u = Recorder.shared.file { follow(u); return }
        #if DEBUG
        let ask = opt("oral.ask") && !Unseen.on
        #else
        let ask = opt("oral.ask")
        #endif
        if ask,
            !AskMore.confirm(
                "As-tu l'accord des personnes présentes ?",
                "Un cours ou une réunion ne s'enregistre pas sans l'accord de l'enseignant ou des participants. Demande-le avant de commencer.",
                ok: "Oui, enregistrer")
        {
            return
        }
        Recorder.shared.begin(tr("Cours")) { [weak self] u in
            guard let self, let u else { return }
            self.follow(u)
            self.reload()
        }
    }
    func finish() {
        check()
        guard live else { return }
        flush()
        live = false
        let u = Recorder.shared.finish()
        guard opened else { forget(); Toast.show("waveform", "Enregistrement gardé avec ses notes", seconds: 5, button: "Ouvrir") { Self.show() }; return }
        reload()
        if let u, u == current { player.load(u) }
    }
    /// L'enregistrement a pu être arrêté depuis un autre endroit de Bulle.
    func check() {
        if live, Recorder.shared.file != current {
            flush()
            live = false
            if opened { reload(); if let u = current { player.load(u) } } else { forget() }
        }
        if !live, let u = Recorder.shared.file, u == current { live = true }
    }

    // MARK: Écouter, transcrire, chercher

    func play(_ t: Double) {
        guard !live else { Toast.show("record.circle", "Arrête d'abord l'enregistrement pour l'écouter"); return }
        player.seek(Stamp.start(t, back: optN("oral.back")))
    }
    func transcribe() { if let u = current, !live { queue = [u]; next() } }
    /// Tous les enregistrements encore sans transcription, l'un après l'autre.
    func transcribeAll() { if !live { queue = items.filter { !$0.heard }.map(\.url); next() } }
    func stopScribe() { queue = []; scribe.stop() }
    private func next() {
        guard let u = queue.first else { return }
        scribe.run(u) { [weak self] l in
            guard let self else { return }
            if let l {
                guard HeardWords.write(l, u, language: Scribe.locale.identifier) else {
                    self.stopScribe(); Toast.show("xmark.octagon", "La transcription n'a pas pu être enregistrée"); return
                }
                self.heard[u] = l
                if self.current == u { self.words = l }
            }
            self.queue.removeAll { $0 == u }
            self.reload()
            self.search()
            self.next()
        }
    }
    /// Cherche dans toutes les transcriptions, l'enregistrement ouvert d'abord.
    private func search() {
        hunt?.cancel()
        let q = query.trimmingCharacters(in: .whitespaces)
        guard q.count > 1 else { found = []; return }
        let first = current, files = items.filter(\.heard).map(\.url).sorted { a, _ in a == first }, known = heard
        hunt = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(180))      // fin de la frappe
            guard !Task.isCancelled else { return }
            let r = await Task.detached(priority: .userInitiated) { () -> ([Place], [URL: [Heard]]) in
                var out: [Place] = [], all = known
                for u in files where out.count < 300 && !Task.isCancelled {
                    let l = all[u] ?? HeardWords.read(u) ?? []
                    all[u] = l
                    out += HeardWords.search(q, l, max: 60).map { Place(url: u, at: $0) }
                }
                return (out, all)
            }.value
            guard let self, !Task.isCancelled, self.opened else { return }
            self.heard = r.1
            self.found = r.0
        }
    }
    /// Saute au moment où les mots ont été prononcés.
    func go(_ p: Place) {
        if p.url != current { open(p.url) }
        player.seek(max(0, p.at.time - 0.5))
    }

    func rename() {
        guard let u = current, !live,
            let n = Ask.text(
                tr("Nouveau nom"), tr("L'enregistrement, sa note et sa transcription changent de nom ensemble."),
                u.deletingPathExtension().lastPathComponent)
        else { return }
        rename(u, Notebook.clean(n))
    }
    func rename(_ u: URL, _ name: String) {
        let to = u.deletingLastPathComponent().appending(path: name).appendingPathExtension(u.pathExtension)
        guard !name.isEmpty, to != u else { return }
        flush()
        stopScribe()
        let fm = FileManager.default,
            pairs = [(u, to), (Self.note(u), Self.note(to)), (HeardWords.side(u), HeardWords.side(to))].filter { fm.fileExists(atPath: $0.0.path) }
        guard !pairs.contains(where: { fm.fileExists(atPath: $0.1.path) }) else { Toast.show("doc.badge.ellipsis", "Ce nom existe déjà"); return }
        for (i, p) in pairs.enumerated() where (try? fm.moveItem(at: p.0, to: p.1)) == nil {
            // Tout ou rien : un nom à moitié changé séparerait la note de son enregistrement.
            pairs[..<i].forEach { try? fm.moveItem(at: $0.1, to: $0.0) }
            Toast.show("xmark.octagon", "Le nom n'a pas pu être changé")
            return
        }
        for (i, r) in Oral.runs.list.enumerated() where r.audio == u.path { Oral.runs.list[i].audio = to.path }      // le bilan retrouve sa voix
        heard = [:]
        reload()
        open(to)
    }
}
