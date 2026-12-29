import AppKit
import Carbon.HIToolbox
import SwiftUI

// Tiroir : un panneau de verre qui sort du bord de l'écran, avec un brouillon ou un mini-terminal. Échap le replie.

final class Drawer: ObservableObject {
    enum Kind: Int { case note, terminal }
    static let shared = Drawer()
    @Published var kind = Kind.note {
        didSet {
            look()
            if kind != oldValue, shown, kind == .terminal { wake() }
        }
    }
    @Published private(set) var shown = false { didSet { look() } }
    @Published private(set) var side = Side.top
    let term = MiniTerm()
    private var panel: GlassPanel?, key: UInt32?, watch: Any?, columns = 100

    /// Bord d'où sort le tiroir.
    enum Side: Int { case top, left, right }

    func start() {
        register()
        Hooks.onQuit.append { [weak self] in self?.term.stop() }
    }
    /// Aucun raccourci au départ : l'utilisateur choisit le sien.
    func register() {
        #if DEBUG
        if Unseen.on { return }
        #endif
        if let k = key { HotKeys.unregister(k) }
        key = nil
        if let k = Leader.parse(optS("drawer.key")), k.key >= 0 { key = HotKeys.register(k.key, k.mods) { [weak self] in self?.toggle() } }
    }

    /// Sans précision : le contenu choisi dans les réglages, ou celui de la dernière fois.
    func toggle(_ k: Kind? = nil) {
        let wanted = k ?? [Kind.note, .terminal][safe: optI("drawer.what")] ?? kind
        if shown, k == nil || kind == wanted { close() } else { open(wanted) }
    }

    /// `folder` : dossier demandé pour le terminal. Sinon, celui du Finder.
    func open(_ k: Kind, at folder: String? = nil) {
        #if DEBUG
        if Unseen.on {
            // Pendant un essai, le contenu s'ouvre dans une fenêtre ordinaire, hors de l'écran.
            kind = k
            if k == .terminal { wake(folder) }
            ToolWindow.show("Tiroir", CGSize(width: 760, height: 380), onClose: { [weak self] in self?.term.stop() }) { DrawerView(d: self) }
            return
        }
        #endif
        let fresh = !shown
        kind = k
        if k == .terminal { wake(folder) }
        guard fresh else { return }
        side = Side(rawValue: optI("drawer.edge")) ?? .top
        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
        guard let area = screen?.visibleFrame else { return }
        let r = Self.place(side, area, optN("drawer.size") / 100)
        columns = Int((r.width - 90) / 7.3)
        term.resize(columns)
        let p = panel ?? GlassPanel(r, level: .statusBar, key: true, root: DrawerFrame(d: self))
        panel = p
        p.title = tr("Tiroir")
        p.onEscape = { [weak self] in self?.close() }
        p.setFrame(r, display: true)
        p.makeKeyAndOrderFront(nil)
        // Le champ de texte garde Échap pour lui : on l'écoute ici, seulement tant que le tiroir est sorti.
        watch = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in self?.pressed(e) == true ? nil : e }
        withAnimation(Motion.spring(0.38, 0.12)) { shown = true }
    }
    func close() {
        #if DEBUG
        if Unseen.on { ToolWindow.close("Tiroir"); return }
        #endif
        guard shown else { return }
        if let w = watch { NSEvent.removeMonitor(w) }
        watch = nil
        Note.shared.flush()
        withAnimation(Motion.spring(0.28)) { shown = false }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [self] in
            guard !shown else { return }
            panel?.orderOut(nil)
            panel?.contentView = nil
            panel = nil
        }
    }

    /// Replié ou sur le brouillon, le terminal ne prépare plus rien pour l'écran.
    private func look() {
        var out = shown
        #if DEBUG
        if Unseen.on { out = true }
        #endif
        term.watched = out && kind == .terminal
    }

    /// Vrai si la touche est prise ici.
    private func pressed(_ e: NSEvent) -> Bool {
        guard e.window === panel else { return false }
        if Int(e.keyCode) == kVK_Escape { close(); return true }
        guard kind == .terminal, term.alive, e.modifierFlags.intersection([.command, .control, .option]) == .control,
            let c = e.charactersIgnoringModifiers?.lowercased().first
        else { return false }
        guard "cdz".contains(c) else { return false }
        term.control(c)
        return true
    }

    /// Lance le shell s'il ne tourne pas ; sinon, va dans le dossier demandé.
    private func wake(_ folder: String? = nil) {
        if term.alive { if let folder { term.go(to: folder) }; return }
        if let folder { term.start(in: folder, columns: columns); return }
        FinderPlace.folder { [weak self] p in if let self, !self.term.alive { self.term.start(in: p, columns: self.columns) } }
    }
    func finder() { FinderPlace.folder { [weak self] p in self?.term.go(to: p) } }
    func restart() { wake() }

    #if DEBUG
    /// Sorti, pour une image d'exemple.
    func sample(_ s: Side) { side = s; shown = true }
    #endif

    /// En haut : large et centré. Sur un côté : étroit et haut. Jamais plus grand que l'écran.
    static func place(_ s: Side, _ a: NSRect, _ part: Double) -> NSRect {
        let k = min(max(part, 0.2), 0.9)
        switch s {
        case .top:
            let w = min(max(a.width * 0.62, 520), a.width), h = min(max(a.height * k, 220), a.height)
            return NSRect(x: a.midX - w / 2, y: a.maxY - h, width: w, height: h)
        case .left, .right:
            let w = min(max(a.width * k, 420), a.width), h = a.height * 0.86
            return NSRect(x: s == .left ? a.minX : a.maxX - w, y: a.midY - h / 2, width: w, height: h)
        }
    }
}

/// Le contenu glisse à l'intérieur de sa fenêtre : ce qui dépasse du bord de l'écran est coupé.
struct DrawerFrame: View {
    @ObservedObject var d: Drawer
    var body: some View {
        GeometryReader { g in
            let away =
                switch d.side {
                case .top: CGSize(width: 0, height: -g.size.height - 20)
                case .left: CGSize(width: -g.size.width - 20, height: 0)
                case .right: CGSize(width: g.size.width + 20, height: 0)
                }
            DrawerView(d: d)
                .padding(16)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .bulleGlass(shape, tint: Look.panel)
                .padding(8)
                .offset(d.shown ? .zero : away)
        }
    }
    private var shape: UnevenRoundedRectangle {
        let r: CGFloat = 24, s: CGFloat = 8
        return switch d.side {
        case .top: UnevenRoundedRectangle(topLeadingRadius: s, bottomLeadingRadius: r, bottomTrailingRadius: r, topTrailingRadius: s, style: .continuous)
        case .left: UnevenRoundedRectangle(topLeadingRadius: s, bottomLeadingRadius: s, bottomTrailingRadius: r, topTrailingRadius: r, style: .continuous)
        case .right: UnevenRoundedRectangle(topLeadingRadius: r, bottomLeadingRadius: r, bottomTrailingRadius: s, topTrailingRadius: s, style: .continuous)
        }
    }
}

struct DrawerView: View {
    @ObservedObject var d: Drawer
    @ObservedObject private var note = Note.shared
    @FocusState private var writing: Bool
    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                Picker(tr("Contenu du tiroir"), selection: $d.kind) {
                    Text(tr("Brouillon")).tag(Drawer.Kind.note)
                    Text(tr("Mini-terminal")).tag(Drawer.Kind.terminal)
                }.pickerStyle(.segmented).labelsHidden().fixedSize()
                Spacer()
                Button {
                    d.close()
                } label: {
                    Image(systemName: "xmark").font(.bulle(size: 11, weight: .bold)).frame(width: 26, height: 26).tile(13)
                }
                .buttonStyle(PressStyle()).help(tr("Replier le tiroir")).accessibilityLabel(tr("Replier le tiroir"))
            }
            if d.kind == .note { draft } else { TermView(d: d, t: d.term) }
        }
    }
    private var draft: some View {
        VStack(alignment: .leading, spacing: 8) {
            TextEditor(text: $note.text).font(.bulle(size: 14)).scrollContentBackground(.hidden).focused($writing).padding(8).tile(14).accessibilityLabel(
                tr("Brouillon")
            )
            .onAppear { writing = true }
            HStack {
                Text(tr("C'est la note rapide de Bulle : elle s'enregistre toute seule.")).font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button(tr("Copier")) { CodeBoard.copy(note.text) }.disabled(note.text.isEmpty)
            }
        }
    }
}

private struct TermView: View {
    @ObservedObject var d: Drawer
    @ObservedObject var t: MiniTerm
    @StateObject private var line = Box("")
    @StateObject private var back = Box(0)
    @FocusState private var focused: Bool
    var body: some View {
        VStack(spacing: 8) {
            TermText(text: t.text).frame(maxWidth: .infinity, maxHeight: .infinity).padding(4).tile(14)
            HStack(spacing: 8) {
                Image(systemName: t.secret ? "lock.fill" : "chevron.right").font(.bulle(size: 12, weight: .bold)).foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                Group {
                    if t.secret {
                        SecureField(tr("Mot de passe demandé"), text: $line.v)
                    } else {
                        TextField(tr("Commande"), text: $line.v, prompt: Text(tr("Commande, puis Entrée")))
                            .onKeyPress(.upArrow) { recall(1) }
                            .onKeyPress(.downArrow) { recall(-1) }
                    }
                }
                .textFieldStyle(.plain).font(.bulle(size: 13, design: .monospaced)).autocorrectionDisabled().focused($focused).disabled(!t.alive)
                .onSubmit(send).accessibilityLabel(tr("Commande"))
                if t.alive {
                    sign("stop.fill", "Arrêter la commande en cours, comme ⌃C") { t.control("c") }
                    sign("folder", "Aller dans le dossier de la fenêtre du Finder") { d.finder() }
                    sign("power", "Fermer la session") { t.stop() }
                } else {
                    Button(tr("Nouvelle session")) { d.restart() }
                }
            }.padding(8).tile(14)
            Text(
                tr(
                    "Un vrai zsh, affiché en texte simple. Les programmes plein écran comme vim ou top demandent Terminal. La session continue tiroir replié et s'arrête avec Bulle."
                )
            )
            .font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
        }
        .onAppear { focused = true }
        .onChange(of: t.alive) { _, on in if on { focused = true } }
        .onChange(of: t.secret) { focused = true }
    }
    /// Des signes plutôt que des mots : sur un côté de l'écran, le tiroir est étroit.
    private func sign(_ symbol: String, _ name: String, _ act: @escaping () -> Void) -> some View {
        Button(action: act) { Image(systemName: symbol).font(.bulle(size: 12, weight: .semibold)).frame(width: 30, height: 24).tile(8) }
            .buttonStyle(PressStyle()).help(tr(name)).accessibilityLabel(tr(name))
    }
    private func send() {
        t.send(line.v)
        line.v = ""
        back.v = 0
        focused = true
    }
    private func recall(_ by: Int) -> KeyPress.Result {
        let n = min(max(back.v + by, 0), t.history.count)
        back.v = n
        line.v = n == 0 ? "" : t.history[t.history.count - n]
        return .handled
    }
}
