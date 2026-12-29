import AppKit
import SwiftUI

struct AudioNotesView: View {
    @ObservedObject var notes: AudioNotes
    let player: Listen
    @ObservedObject var scribe: Scribe
    let find: Bool
    @StateObject private var side = Box(0)
    @FocusState private var searching: Bool

    var body: some View {
        HStack(spacing: 14) {
            list.frame(width: 210)
            VStack(alignment: .leading, spacing: 8) {
                top
                if notes.current == nil {
                    empty
                } else {
                    marks
                    StampEditor(text: $notes.text, notes: notes).padding(6).tile(12)
                    if notes.live {
                        Text("Le texte s'enregistre tout seul, à côté du son.").font(.caption).foregroundStyle(.secondary)
                    } else {
                        PlayerBar(player: player)
                    }
                }
            }.frame(maxWidth: .infinity)
            if notes.current != nil { heard.frame(width: 230) }
        }
        .onAppear {
            notes.check(); if find { searching = true }
        }
        .onReceive(Recorder.shared.$recording.removeDuplicates().receive(on: DispatchQueue.main)) { _ in notes.check() }
    }

    // MARK: Enregistrements

    private var list: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                notes.live ? notes.finish() : notes.record()
            } label: {
                Label(tr(notes.live ? "Arrêter" : "Lancer l'enregistrement"), systemImage: notes.live ? "stop.fill" : "record.circle").frame(
                    maxWidth: .infinity)
            }.buttonStyle(.borderedProminent).tint(notes.live ? .bad : .accentColor)
            Text("Demande l'accord des personnes présentes avant d'enregistrer.").font(.caption).foregroundStyle(.orange).fixedSize(
                horizontal: false, vertical: true)
            ScrollView {
                LazyVStack(spacing: 4) {
                    ForEach(notes.items) { i in
                        Button {
                            if !notes.live { notes.open(i.url) }
                        } label: {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(i.name).font(.bulle(size: 12, weight: .medium)).lineLimit(2).multilineTextAlignment(.leading)
                                HStack(spacing: 4) {
                                    Text(i.date.formatted(date: .abbreviated, time: .omitted) + (i.seconds > 0 ? " · " + OralRun.clock(i.seconds) : ""))
                                    if i.heard { Image(systemName: "text.bubble").accessibilityLabel(tr("Transcrit")) }
                                }.font(.bulle(size: 10)).foregroundStyle(.secondary)
                            }.frame(maxWidth: .infinity, alignment: .leading).padding(6).background(
                                Look.ink.opacity(i.url == notes.current ? 0.18 : 0), in: .rect(cornerRadius: 8)
                            ).contentShape(.rect)
                        }.buttonStyle(.plain)
                    }
                }
            }
            Button("Ouvrir un fichier audio…") { if let u = AskMore.files("Choisis un enregistrement", many: false).first { choose(u) } }.controlSize(
                .small
            ).disabled(notes.live)
        }
    }
    private func choose(_ u: URL) {
        guard AudioNotes.kinds.contains(u.pathExtension.lowercased()) else { Toast.show("waveform.slash", "Cet enregistrement ne se lit pas"); return }
        notes.open(u)
    }
    private var empty: some View {
        VStack(spacing: 8) {
            Image(systemName: "waveform.badge.plus").font(.system(size: 34)).foregroundStyle(.secondary).accessibilityHidden(true)
            Text("Aucun enregistrement choisi").font(.headline)
            Text("Lance un enregistrement, puis écris. Chaque repère de temps ramène le son à ce moment.").foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: Note

    private var top: some View {
        HStack(spacing: 8) {
            if notes.live {
                TimelineView(.periodic(from: .now, by: 1)) { _ in
                    Label(OralRun.clock(Recorder.shared.time), systemImage: "record.circle").foregroundStyle(Color.bad).font(
                        .bulle(size: 15, weight: .semibold)
                    ).monospacedDigit()
                }
            }
            Text(notes.current?.deletingPathExtension().lastPathComponent ?? "").font(.headline).lineLimit(1).truncationMode(.middle)
            Spacer()
            if let u = notes.current, !notes.live {
                Button("Renommer…") { notes.rename() }.controlSize(.small)
                Button {
                    NSWorkspace.shared.activateFileViewerSelecting([u])
                } label: {
                    Image(systemName: "folder")
                }.controlSize(.small).accessibilityLabel(tr("Montrer dans le Finder")).help("Montrer dans le Finder")
            }
        }
    }
    private var marks: some View {
        HStack(spacing: 8) {
            Button {
                notes.mark(star: false)
            } label: {
                Label("Repère", systemImage: "clock")
            }.keyboardShortcut("t", modifiers: [.command, .shift]).help("Écrit l'heure de l'enregistrement, ⇧⌘T")
            Button {
                notes.mark(star: true)
            } label: {
                Label("Moment important", systemImage: "star")
            }.keyboardShortcut("m", modifiers: [.command, .shift]).help("Écrit une étoile et l'heure, ⇧⌘M")
            Toggle(
                "À chaque paragraphe",
                isOn: Binding(
                    get: { opt("oral.auto") },
                    set: {
                        setOpt("oral.auto", $0); notes.objectWillChange.send()
                    })
            ).toggleStyle(.checkbox).help("Pendant l'enregistrement, la touche Retour écrit aussi l'heure")
            Spacer()
        }.controlSize(.small)
    }

    // MARK: Transcription

    private var heard: some View {
        VStack(alignment: .leading, spacing: 8) {
            TextField("Un mot prononcé", text: $notes.query).textFieldStyle(.roundedBorder).focused($searching)
            if notes.query.trimmingCharacters(in: .whitespaces).count > 1 {
                results
            } else {
                Picker("Côté droit", selection: $side.v) {
                    Text("Transcription").tag(0); Text("Étoiles").tag(1)
                }.pickerStyle(.segmented).labelsHidden()
                if side.v == 0 { transcript } else { stars }
            }
        }
    }
    @ViewBuilder private var results: some View {
        if notes.found.isEmpty {
            Text(notes.items.contains(where: \.heard) ? "Aucun passage trouvé." : "Transcris d'abord un enregistrement pour chercher dedans.").font(
                .caption
            ).foregroundStyle(.secondary)
            let left = notes.items.filter { !$0.heard }.count
            if scribe.progress != nil {
                work
            } else if left > 0, !notes.live {
                Text(trFormat("Enregistrements sans transcription : %ld", left)).font(.caption).foregroundStyle(.secondary)
                Button("Tout transcrire") { notes.transcribeAll() }.controlSize(.small)
            }
            Spacer()
        } else {
            ScrollView { LazyVStack(alignment: .leading, spacing: 6) { ForEach(notes.found) { passage($0) } } }
        }
    }
    private func passage(_ p: AudioNotes.Place) -> some View {
        let from = p.url == notes.current ? "" : " " + p.url.deletingPathExtension().lastPathComponent
        var said = AttributedString(p.at.before + " "), hit = AttributedString(p.at.hit)
        hit.inlinePresentationIntent = .stronglyEmphasized
        said += hit + AttributedString(" " + p.at.after)
        return Button {
            notes.go(p)
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(Stamp.text(p.at.time) + from).font(.bulle(size: 10)).foregroundStyle(.secondary).lineLimit(1)
                Text(said).font(.bulle(size: 12)).multilineTextAlignment(.leading)
            }.frame(maxWidth: .infinity, alignment: .leading).padding(6).tile(8).contentShape(.rect)
        }.buttonStyle(.plain).disabled(notes.live)
    }
    @ViewBuilder private var work: some View {
        ProgressView(value: scribe.progress ?? 0) { Text("Transcription sur ce Mac…").font(.caption) }
        if notes.queue.count > 1 { Text(trFormat("Encore %ld enregistrements", notes.queue.count)).font(.caption).foregroundStyle(.secondary) }
        Button("Arrêter la transcription") { notes.stopScribe() }.controlSize(.small)
    }
    @ViewBuilder private var transcript: some View {
        if scribe.progress != nil {
            work
        } else {
            Button(notes.words.isEmpty ? "Transcrire" : "Transcrire de nouveau") { notes.transcribe() }.controlSize(.small).disabled(notes.live)
        }
        if !scribe.state.isEmpty { Text(tr(scribe.state)).font(.caption).foregroundStyle(.orange) }
        if notes.words.isEmpty {
            Text(
                notes.live
                    ? "La transcription se fait après l'enregistrement."
                    : "La dictée d'Apple travaille sur ce Mac, sans rien envoyer. Compte plusieurs minutes pour une heure de son."
            ).font(.caption).foregroundStyle(.secondary)
            Spacer()
        } else {
            StampText(text: notes.prose) { notes.play($0) }
        }
    }
    private var stars: some View {
        let l = Stamp.stars(notes.text)
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 6) {
                if l.isEmpty { Text("Les lignes marquées d'une étoile se retrouvent ici.").font(.caption).foregroundStyle(.secondary) }
                ForEach(Array(l.enumerated()), id: \.offset) { _, s in
                    Button {
                        notes.play(s.time)
                    } label: {
                        Text(Stamp.text(s.time) + " " + s.line).font(.bulle(size: 12)).multilineTextAlignment(.leading).frame(
                            maxWidth: .infinity, alignment: .leading
                        ).padding(6).tile(8).contentShape(.rect)
                    }.buttonStyle(.plain)
                }
            }
        }
    }
}

// MARK: - Texte avec repères cliquables

/// Champ de texte dont les repères [12:40] sont des liens.
final class StampTextView: NSTextView {
    static let link = "bulle-temps:"
    var play: (Double) -> Void = { _ in }
    static var ink: NSColor { NSColor(Look.ink) }
    var plain: [NSAttributedString.Key: Any] {
        let p = NSMutableParagraphStyle()
        p.lineSpacing = 3
        return [.font: NSFont.systemFont(ofSize: 13), .foregroundColor: Self.ink, .paragraphStyle: p]
    }
    /// Le texte collé perd sa mise en forme : la note reste un simple fichier Markdown.
    override func paste(_ sender: Any?) { pasteAsPlainText(sender) }
    /// Refait les liens dans ces lignes seulement : une longue note reste fluide.
    func dress(_ r: NSRange? = nil) {
        guard let s = textStorage else { return }
        let n = s.string as NSString, all = NSRange(location: 0, length: n.length)
        // Un curseur en fin de texte est un intervalle vide : l'intersection avec le texte le ramènerait au début.
        let part =
            r.map { x in n.paragraphRange(for: NSRange(location: min(x.location, n.length), length: min(x.length, n.length - min(x.location, n.length)))) }
            ?? all
        s.beginEditing()
        s.setAttributes(plain, range: part)
        for f in Stamp.find(s.string, in: part) { s.addAttribute(.link, value: Self.link + "\(Int(f.time))", range: f.range) }
        s.endEditing()
        typingAttributes = plain
    }
    static func make(editable: Bool) -> (NSScrollView, StampTextView) {
        let scroll = NSScrollView(), v = StampTextView(frame: .zero)
        v.isEditable = editable
        v.isSelectable = true
        v.isRichText = true
        v.allowsUndo = editable
        v.drawsBackground = false
        v.importsGraphics = false
        v.isVerticallyResizable = true
        v.autoresizingMask = [.width]
        v.textContainer?.widthTracksTextView = true
        v.textContainerInset = NSSize(width: 2, height: 4)
        v.insertionPointColor = ink
        // Les remplacements automatiques changeraient « [12:40] » ou les guillemets d'une note de cours.
        v.isAutomaticQuoteSubstitutionEnabled = false
        v.isAutomaticDashSubstitutionEnabled = false
        v.isAutomaticLinkDetectionEnabled = false
        v.linkTextAttributes = [.foregroundColor: NSColor.systemTeal, .cursor: NSCursor.pointingHand]
        scroll.documentView = v
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        return (scroll, v)
    }
    static func time(_ link: Any) -> Double? {
        (link as? String ?? (link as? URL)?.absoluteString).flatMap { $0.hasPrefix(Self.link) ? Double($0.dropFirst(Self.link.count)) : nil }
    }
}

struct StampEditor: NSViewRepresentable {
    @Binding var text: String
    let notes: AudioNotes
    func makeCoordinator() -> Hand { Hand(self) }
    func makeNSView(context: Context) -> NSScrollView {
        let (scroll, v) = StampTextView.make(editable: true)
        v.delegate = context.coordinator
        v.setAccessibilityLabel(tr("Notes"))
        v.string = text
        v.dress()
        context.coordinator.view = v
        notes.insert = { [weak v] s in v?.put(s) }
        return scroll
    }
    func updateNSView(_ s: NSScrollView, context: Context) {
        context.coordinator.parent = self
        guard let v = s.documentView as? StampTextView, v.string != text else { return }
        v.string = text
        v.dress()
        v.undoManager?.removeAllActions()      // une autre note : annuler ne doit pas y ramener l'ancienne
    }
    final class Hand: NSObject, NSTextViewDelegate {
        var parent: StampEditor
        weak var view: StampTextView?
        init(_ p: StampEditor) { parent = p }
        func textDidChange(_ n: Notification) {
            guard let v = view else { return }
            v.dress(v.selectedRange())
            parent.text = v.string
        }
        func textView(_ v: NSTextView, clickedOnLink link: Any, at i: Int) -> Bool {
            guard let t = StampTextView.time(link) else { return false }
            parent.notes.play(t)
            return true
        }
        /// Retour pendant un enregistrement : le nouveau paragraphe commence par son heure.
        func textView(_ v: NSTextView, doCommandBy s: Selector) -> Bool {
            guard s == #selector(NSResponder.insertNewline(_:)), parent.notes.live, opt("oral.auto") else { return false }
            v.insertText("\n" + Stamp.text(parent.notes.now) + " ", replacementRange: v.selectedRange())
            return true
        }
    }
}
extension StampTextView {
    /// Pose un repère au curseur, avec les espaces qu'il faut autour.
    func put(_ s: String) {
        let r = selectedRange(), n = string as NSString
        let before = r.location > 0 ? n.substring(with: NSRange(location: r.location - 1, length: 1)) : "\n"
        insertText(
            (before == " " || before == "\n" ? "" : " ") + s, replacementRange: NSRange(location: r.location + (r.length > 0 ? r.length : 0), length: 0))
        window?.makeFirstResponder(self)
    }
}

/// Texte à lire, avec les mêmes repères cliquables.
struct StampText: NSViewRepresentable {
    let text: String, play: (Double) -> Void
    func makeCoordinator() -> Hand { Hand() }
    func makeNSView(context: Context) -> NSScrollView {
        let (scroll, v) = StampTextView.make(editable: false)
        v.delegate = context.coordinator
        v.setAccessibilityLabel(tr("Transcription"))
        return scroll
    }
    func updateNSView(_ s: NSScrollView, context: Context) {
        context.coordinator.play = play
        guard let v = s.documentView as? StampTextView, v.string != text else { return }
        v.string = text
        v.dress()
    }
    final class Hand: NSObject, NSTextViewDelegate {
        var play: (Double) -> Void = { _ in }
        func textView(_ v: NSTextView, clickedOnLink link: Any, at i: Int) -> Bool {
            guard let t = StampTextView.time(link) else { return false }
            play(t)
            return true
        }
    }
}
