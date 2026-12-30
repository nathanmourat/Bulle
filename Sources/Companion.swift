import AppKit
import SwiftUI

// MARK: - Place à côté du Dock d'Apple

/// Mode « Complément » : le Dock d'Apple reste, Bulle devient une pastille à côté qui ouvre ses outils.
/// Le Dock d'Apple est seulement lu. macOS ne laisse aucune app y ajouter un bouton : la pastille est posée juste après.
enum Companion {
    /// Ce que l'on sait du Dock d'Apple. `frame` : sa place à l'écran, connue avec l'autorisation Accessibilité et seulement s'il est affiché.
    struct Seen: Equatable {
        var look: AppleDock.Look
        var frame: NSRect?
        /// Longueur prudente du Dock, pour ne jamais le recouvrir quand sa place est inconnue.
        var guess: CGFloat = 900
        /// Ce que ses icônes gagnent au survol quand l'agrandissement est activé.
        var grow: CGFloat = 0
    }
    /// Ce que macOS laisse libre à côté du Dock. Remplacé pendant les essais.
    static var free: (NSScreen) -> NSRect = { $0.visibleFrame }
    static let gap: CGFloat = 14, margin: CGFloat = 10

    /// Cadre de la pastille : au bout du Dock d'Apple, sinon dans le coin de sa bande, sinon juste au-dessus. Jamais sur lui, jamais hors de l'écran.
    static func spot(_ f: NSRect, _ v: NSRect, _ s: Seen) -> NSRect {
        let e = s.look.edge, flat = e == .bottom
        /// Épaisseur de la bande que macOS réserve au Dock. Nulle s'il est masqué ou sur un autre écran.
        let band = max(0, e == .bottom ? v.minY - f.minY : e == .left ? v.minX - f.minX : f.maxX - v.maxX)
        let known = band > 0 ? s.frame.flatMap { $0.intersects(f) ? $0 : nil } : nil
        let size = min(64, max(40, known.map { flat ? $0.height : $0.width } ?? (band > 0 ? band - 16 : 52)))
        /// `far` : distance depuis le bord du Dock. `end` : distance depuis la fin de ce bord, à droite ou en bas.
        func put(_ far: CGFloat, _ end: CGFloat) -> NSRect {
            switch e {
            case .bottom: NSRect(x: f.maxX - end - size, y: f.minY + far, width: size, height: size)
            case .left: NSRect(x: f.minX + far, y: v.minY + end, width: size, height: size)
            case .right: NSRect(x: f.maxX - far - size, y: v.minY + end, width: size, height: size)
            }
        }
        if let d = known {
            let room = flat ? f.maxX - d.maxX : d.minY - v.minY, far = (e == .bottom ? d.midY - f.minY : e == .left ? d.midX - f.minX : f.maxX - d.midX) - size / 2
            for g in [gap + s.grow, gap] where room >= g + size + margin { return put(max(far, 4), room - g - size) }
            return put(band + margin, max(margin, room))
        }
        let long = flat ? f.width : v.height, free = (long - s.guess) / 2 >= size + margin + gap
        if band > 0 { return put(free ? max(4, (band - size) / 2) : band + margin, margin) }
        return put(margin, margin)
    }

    // MARK: Lecture

    /// Sans autorisation et presque sans attente : ce que macOS a enregistré.
    static func saved() -> Seen {
        let id = "com.apple.dock" as CFString
        func get(_ k: String) -> Any? { CFPreferencesCopyAppValue(k as CFString, id) }
        let look = AppleDock.read(), tile = get("tilesize") as? Double ?? 48, large = get("largesize") as? Double ?? tile
        let kept = ["persistent-apps", "persistent-others", "recent-apps"].reduce(0) { $0 + ((get($1) as? [Any])?.count ?? 0) }
        let open = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }.count
        // Finder, corbeille et séparateurs en plus. Une app ouverte et gardée compte deux fois : mieux vaut trop long que trop court.
        return Seen(look: look, frame: nil, guess: Double(kept + open + 4) * tile * 1.25, grow: get("magnification") as? Bool == true ? max(0, large - tile) : 0)
    }
    /// La vraie place du Dock d'Apple. Peut prendre 40 ms : jamais sur le fil principal.
    static var locate: () -> NSRect? = {
        guard AXIsProcessTrusted(), let d = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first else { return nil }
        let root = AXUIElementCreateApplication(d.processIdentifier)
        AXUIElementSetMessagingTimeout(root, 0.5)
        var kids: CFTypeRef?, at: CFTypeRef?, size: CFTypeRef?, p = CGPoint.zero, z = CGSize.zero
        guard AXUIElementCopyAttributeValue(root, kAXChildrenAttribute as CFString, &kids) == .success, let list = (kids as? [AXUIElement])?.first,
              AXUIElementCopyAttributeValue(list, kAXPositionAttribute as CFString, &at) == .success, AXUIElementCopyAttributeValue(list, kAXSizeAttribute as CFString, &size) == .success,
              let at, let size, CFGetTypeID(at) == AXValueGetTypeID(), CFGetTypeID(size) == AXValueGetTypeID(),
              AXValueGetValue(at as! AXValue, .cgPoint, &p), AXValueGetValue(size as! AXValue, .cgSize, &z), z.width > 1, z.height > 1 else { return nil }
        // L'accessibilité compte depuis le haut du premier écran.
        return NSRect(x: p.x, y: CGDisplayBounds(CGMainDisplayID()).height - p.y - z.height, width: z.width, height: z.height)
    }

    private(set) static var seen = saved()
    private static var busy = false
    /// Après chaque lecture : la pastille vérifie sa place. `side` : le Dock d'Apple a changé de bord.
    static var moved: (_ side: Bool) -> Void = { _ in }
    static func take(_ s: Seen) {
        let side = s.look.edge != seen.look.edge
        seen = s
        moved(side)
    }
    static func refresh() {
        guard Prefs.shared.companion, !busy else { return }
        busy = true
        let open = saved()
        DispatchQueue.global(qos: .utility).async {
            var s = open
            if !s.look.hidden { s.frame = locate() }
            DispatchQueue.main.async { busy = false; take(s) }
        }
    }

    /// Un clic pour passer d'un mode à l'autre. Les apps, le thème et les réglages du dock ne changent pas.
    static func toggle() {
        Prefs.shared.companion.toggle()
        Toast.show("dock.rectangle", Prefs.shared.companion ? "Bulle complète le Dock d'Apple" : "Dock complet de retour", seconds: 2.5)
    }
}

// MARK: - Pastille

struct PillView: View {
    @ObservedObject var hover: DockHover
    @ObservedObject private var prefs = Prefs.shared
    @ObservedObject private var wallpaper = Wallpaper.shared
    @ObservedObject private var tone = AppColor.shared
    var size: CGFloat
    var open: () -> Void
    var body: some View {
        Image(systemName: "bubbles.and.sparkles.fill")
            .font(.bulle(size: size * 0.44))
            .frame(width: size, height: size)
            .bulleGlass(RoundedRectangle(cornerRadius: size * 0.32, style: .continuous), tint: prefs.tint)
            .dockButton(tr("Outils de Bulle"), open)
            .onDrop(of: [.fileURL], isTargeted: nil) { p in loadURLs(p) { if !$0.isEmpty { FileActions.popUp($0) } }; return true }
            .scaleEffect(hover.visible ? 1 + 0.1 * hover.amp : 0.6)
            .opacity(hover.visible ? 1 : 0)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - Fenêtre d'outils

final class CompanionModel: ObservableObject {
    static let shared = CompanionModel()
    @Published var shown = false
    var close: () -> Void = {}
    /// Une action à raccourci, exécutée par l'app.
    var perform: (Action) -> Void = { _ in }

    enum Job { case action(Action), command(String) }
    struct Tool: Identifiable { let name, symbol: String, job: Job; var id: String { name } }
    /// Seulement ce que le Dock d'Apple ne fait pas.
    static let groups: [(name: String, tools: [Tool])] = [
        ("Tous les jours", [
            Tool(name: "Centre de contrôle", symbol: "switch.2", job: .action(.control)), Tool(name: "Presse-papiers", symbol: "doc.on.clipboard", job: .action(.clipboard)),
            Tool(name: "Note rapide", symbol: "note.text", job: .action(.note)), Tool(name: "Mini-terminal", symbol: "apple.terminal", job: .command("Tiroir : mini-terminal")),
            Tool(name: "Texte sélectionné", symbol: "text.cursor", job: .action(.selection)), Tool(name: "Texte à l'écran", symbol: "text.viewfinder", job: .action(.text)),
            Tool(name: "Capturer une zone", symbol: "camera.viewfinder", job: .command("Capturer une zone")), Tool(name: "Toutes les fenêtres", symbol: "rectangle.3.group", job: .command("Toutes les fenêtres"))
        ]),
        ("Documents, cours et énergie", [
            Tool(name: "Atelier PDF", symbol: "doc.richtext", job: .command("Atelier PDF")), Tool(name: "Mon téléphone", symbol: "iphone.gen3.radiowaves.left.and.right", job: .command("Pont avec mon téléphone")),
            Tool(name: "Tâches et projets", symbol: "checkmark.circle", job: .command("Tâches et projets")), Tool(name: "Fiches de révision", symbol: "rectangle.on.rectangle.angled", job: .command("Fiches de révision")),
            Tool(name: "Répéter un oral", symbol: "person.wave.2", job: .command("Répéter une soutenance")), Tool(name: "Fichier de mesures", symbol: "chart.xyaxis.line", job: .command("Analyser un fichier de mesures…")),
            Tool(name: "Simulateur solaire", symbol: "sun.max", job: .command("Simulateur solaire")), Tool(name: "Galerie de widgets", symbol: "square.grid.2x2", job: .command("Galerie de widgets"))
        ])
    ]

    /// La fenêtre se ferme d'abord : le texte sélectionné ou la zone à capturer sont dans l'app de devant.
    func run(_ j: Job) {
        close()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [self] in
            switch j {
            case .action(let a): perform(a)
            case .command(let n): Deed.find(n)?.run()
            }
        }
    }
}

struct CompanionView: View {
    static let size = CGSize(width: 400, height: 516)
    @ObservedObject var model = CompanionModel.shared
    @ObservedObject private var prefs = Prefs.shared
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button { model.run(.action(.search)) } label: {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                    Text(tr("Chercher, calculer, convertir"))
                    Spacer()
                    Text(Action.search.shortcut.label).font(.bulle(size: 11)).opacity(0.6)
                }
                .font(.bulle(size: 14)).padding(.horizontal, 14).frame(height: 42).tile(16)
            }
            .buttonStyle(PressStyle()).accessibilityLabel(tr("Applications et recherche"))
            ForEach(CompanionModel.groups, id: \.name) { g in
                Text(tr(g.name)).font(.bulle(size: 12, weight: .semibold)).opacity(0.7).padding(.leading, 4)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 8) { ForEach(g.tools) { cell($0) } }
            }
            HStack {
                foot("gearshape", "Réglages") { model.close(); Command.settings() }
                Spacer()
                foot("dock.rectangle", "Dock complet") { model.close(); Companion.toggle() }
            }
        }
        .padding(16)
        .frame(width: Self.size.width - 40, height: Self.size.height - 40, alignment: .top)
        .bulleGlass(RoundedRectangle(cornerRadius: 30, style: .continuous), tint: Look.panel)
        .unfold(model.shown, from: 0.88, anchor: .bottomTrailing)
        .opacity(model.shown ? 1 : 0)
        .padding(20)
    }
    private func cell(_ t: CompanionModel.Tool) -> some View {
        Button { model.run(t.job) } label: {
            VStack(spacing: 5) {
                Image(systemName: t.symbol).font(.bulle(size: 19)).frame(height: 24)
                Text(tr(t.name)).font(.bulle(size: 10.5)).lineLimit(2).minimumScaleFactor(0.85).multilineTextAlignment(.center).frame(height: 27, alignment: .top)
            }
            .padding(.top, 9).padding(.horizontal, 4).frame(maxWidth: .infinity).tile(16)
        }
        .buttonStyle(PressStyle()).accessibilityLabel(tr(t.name))
    }
    private func foot(_ symbol: String, _ name: String, _ run: @escaping () -> Void) -> some View {
        Button(action: run) { Label(tr(name), systemImage: symbol).font(.bulle(size: 12)).padding(.horizontal, 10).frame(height: 28) }.buttonStyle(PressStyle()).opacity(0.85)
    }
}
