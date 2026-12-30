import AppKit
import os
import ScreenCaptureKit
import SwiftUI

/// Images de fenêtres. Sans l'autorisation d'enregistrer l'écran, rien n'est capturé.
enum Thumbs {
    private static let log = Logger(subsystem: "local.bulle.dock", category: "miniatures")
    @MainActor private static var cache: [CGWindowID: (image: CGImage, at: Date)] = [:]

    /// Miniature prise il y a moins de 5 s : affichée tout de suite, le temps d'en refaire une.
    @MainActor static func recent(_ ids: [CGWindowID]) -> [CGWindowID: CGImage] {
        let now = Date()
        return cache.filter { ids.contains($0.key) && now.timeIntervalSince($0.value.at) < 5 }.mapValues(\.image)
    }

    static func forget() { Task { @MainActor in cache = [:] } }

    @discardableResult
    static func capture(_ ids: [CGWindowID], onScreenOnly: Bool, width: CGFloat = 640, live: Bool = false, each: @escaping @MainActor (CGWindowID, CGImage) -> Void) -> Task<Void, Never>? {
        guard !ids.isEmpty else { return nil }
        guard CGPreflightScreenCaptureAccess() else { log.notice("autorisation absente"); return nil }
        return Task {
            do {
                let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: onScreenOnly)
                let found = content.windows.filter { ids.contains($0.windowID) }
                var failed = Set<CGWindowID>()
                repeat {
                    for w in found where !failed.contains(w.windowID) && !Task.isCancelled {
                        let config = SCStreamConfiguration(), k = min(1, width / max(w.frame.width, 1)) * (width > 700 ? 2 : 1)
                        config.width = max(1, Int(w.frame.width * k))
                        config.height = max(1, Int(w.frame.height * k))
                        config.showsCursor = false
                        do {
                            let image = try await SCScreenshotManager.captureImage(contentFilter: SCContentFilter(desktopIndependentWindow: w), configuration: config)
                            guard !Task.isCancelled else { return }
                            await MainActor.run { if width <= 700 { keep(w.windowID, image) }; each(w.windowID, image) }
                        } catch { failed.insert(w.windowID); log.error("capture impossible : \(error as NSError, privacy: .public)") }
                    }
                    if live { try? await Task.sleep(for: .milliseconds(180)) }
                } while live && !Task.isCancelled && failed.count < found.count
            } catch { log.error("liste des fenêtres impossible : \(error as NSError, privacy: .public)") }
        }
    }

    /// Rien ne reste en mémoire au-delà de 5 s.
    @MainActor private static func keep(_ id: CGWindowID, _ image: CGImage) {
        let at = Date()
        cache[id] = (image, at)
        DispatchQueue.main.asyncAfter(deadline: .now() + 5.2) { if cache[id]?.at == at { cache[id] = nil } }
    }
}

struct PreviewItem: Identifiable {
    let id: Int
    let title: String
    let pid: pid_t
    let window: AppWindow?          // nil : fenêtre d'un autre bureau, hors de portée de l'accessibilité
    let windowID: CGWindowID

    func open() {
        if let window { AppWindows.show(window) } else if !Private.bringForward(pid, windowID) { AppWindows.activate(pid) }
    }
}

final class PreviewModel: ObservableObject {
    static let shared = PreviewModel()
    @Published var app: DockApp?
    @Published var items: [PreviewItem] = []
    @Published var thumbs: [CGWindowID: CGImage] = [:]
    @Published var shown = false
    @Published var pinned = false                // reste ouvert jusqu'à ce qu'on le ferme
    @Published var cursor = -1                   // choix au clavier
    @Published var recents: [URL] = []
    var close: () -> Void = {}
    var resize: (DockApp, Int) -> Void = { _, _ in }
    var peek: (PreviewItem?) -> Void = { _ in }
    private let queue = DispatchQueue(label: "bulle.apercu")
    private var live: Task<Void, Never>?
    private var hover: DispatchWorkItem?

    /// Lit les fenêtres hors du fil principal : une app lente ne doit pas ralentir la loupe.
    func windows(of app: DockApp, then: @escaping ([PreviewItem]) -> Void) {
        let instances = DockModel.shared.instances(app), sort = optI("prev.sort"), last = opt("prev.minimized")
        queue.async {
            var items = instances.flatMap(AppWindows.list).enumerated().map { i, w in PreviewItem(id: i, title: w.title, pid: w.pid, window: w, windowID: AppWindows.id(w.element)) }
            let known = Set(items.map(\.windowID)), pids = Set(instances.map(\.processIdentifier))
            for w in CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? [] {
                guard let pid = w[kCGWindowOwnerPID as String] as? pid_t, pids.contains(pid), w[kCGWindowLayer as String] as? Int == 0,
                      let id = w[kCGWindowNumber as String] as? CGWindowID, !known.contains(id), let title = w[kCGWindowName as String] as? String, !title.isEmpty,
                      w[kCGWindowIsOnscreen as String] as? Bool != true, (w[kCGWindowAlpha as String] as? Double ?? 1) > 0,
                      let b = w[kCGWindowBounds as String] as? [String: CGFloat], b["Width"] ?? 0 > 160, b["Height"] ?? 0 > 120, Private.onSomeSpace(id) else { continue }
                items.append(PreviewItem(id: items.count, title: title, pid: pid, window: nil, windowID: id))
            }
            if sort == 1 { items.sort { $0.title.localizedStandardCompare($1.title) == .orderedAscending } } else if sort == 2 { items.sort { $0.windowID < $1.windowID } }
            if last { items = items.filter { $0.window?.minimized != true } + items.filter { $0.window?.minimized == true } }
            DispatchQueue.main.async { then(items) }
        }
    }

    @MainActor func show(_ app: DockApp, _ items: [PreviewItem]) {
        self.app = app
        self.items = items
        cursor = -1; pinned = false
        let secret = Private2.hidden(app.name)
        let ids = opt("prev.titles") || secret && opt("prev.freeze") ? [] : items.map(\.windowID).filter { $0 != 0 }
        thumbs = Thumbs.recent(ids)
        live?.cancel()
        live = Thumbs.capture(ids, onScreenOnly: false, live: Prefs.shared.livePreviews && !secret && !Pulse.shared.eco && !Pressure.hot) { id, image in if self.app == app { self.thumbs[id] = image } }
        withAnimation(Motion.spring(0.25)) { shown = true }
    }

    func hide() {
        live?.cancel()
        hovered(nil)
        withAnimation(Motion.ease(0.12)) { shown = false }
        app = nil
        thumbs = [:]; recents = []; pinned = false; cursor = -1
    }
    func pick(_ d: Int) { guard !items.isEmpty else { return }; cursor = min(max(cursor + d, 0), items.count - 1) }

    /// Reste sur une miniature : la fenêtre s'affiche en grand.
    func hovered(_ item: PreviewItem?) {
        hover?.cancel()
        guard Prefs.shared.peek, let item, !IslandModel.shared.dragging else { peek(nil); return }
        let work = DispatchWorkItem { [weak self] in self?.peek(item) }
        hover = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: work)
    }

    func reload() {
        guard let app else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            self.windows(of: app) { items in
                guard self.app == app else { return }
                if items.isEmpty { self.close() } else { withAnimation(Motion.spring(0.3)) { self.items = items }; self.resize(app, items.count) }
            }
        }
    }
}

struct PreviewView: View {
    static var card: CGSize { let k = optN("prev.size") / 100; return opt("prev.titles") ? CGSize(width: 220, height: 40) : CGSize(width: 180 * k + 16, height: 116 * k + 48) }
    static let pad: CGFloat = 10, gap: CGFloat = 8
    static func width(_ count: Int) -> CGFloat { CGFloat(count) * (card.width + gap) - gap + 2 * pad }
    static var height: CGFloat { card.height + 2 * pad }
    static let extra: CGFloat = 32
    @ObservedObject var model = PreviewModel.shared

    var body: some View {
        VStack(spacing: 0) {
            if model.items.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(model.recents, id: \.self) { u in
                        Button {
                            if let a = model.app { DockModel.shared.openFiles([u], with: a) }; model.close()
                        } label: {
                            HStack {
                                FileThumb(url: u, size: 22); Text(u.lastPathComponent).font(.bulle(size: 12, weight: .medium)).lineLimit(1).truncationMode(.middle); Spacer(minLength: 0)
                            }
                        }.buttonStyle(PressStyle())
                    }
                }.padding(12)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: Self.gap) { ForEach(model.items) { i in PreviewCard(item: i, image: model.thumbs[i.windowID], icon: model.app?.icon, chosen: model.items.firstIndex { $0.id == i.id } == model.cursor) } }.padding(Self.pad)
                }
            }
            if let a = model.app, !model.items.isEmpty, PreviewExtras.wanted(a) { PreviewExtras(app: a).padding(.bottom, 6) }
        }
        .overlay(alignment: .topTrailing) {
            if model.pinned {
                Button {
                    model.pinned = false; model.close()
                } label: {
                    Image(systemName: "pin.fill").font(.bulle(size: 11)).padding(7)
                }.buttonStyle(PressStyle()).accessibilityLabel("Ne plus garder ouvert")
            }
        }
        .bulleGlass(RoundedRectangle(cornerRadius: 24, style: .continuous), tint: Look.panel)
        .unfold(model.shown, from: 0.94, anchor: .bottom, open: (0.25, 0), close: 0.12)
        .opacity(model.shown ? 1 : 0)
    }
}

private struct PreviewCard: View {
    var item: PreviewItem
    var image: CGImage?
    var icon: NSImage?
    var chosen = false
    @StateObject private var lens = Box<UnitPoint?>(nil)
    @StateObject private var over = Box(false)
    @StateObject private var drop = Box(false)
    private var model: PreviewModel { .shared }

    var body: some View {
        VStack(spacing: 7) {
            ZStack {
                if let image { Image(decorative: image, scale: 1).resizable().scaledToFit().clipShape(.rect(cornerRadius: 7)) }
                else if let icon { Image(nsImage: icon).resizable().frame(width: 62, height: 62) }
            }
            .blur(radius: opt("safety.blur") || Private2.hidden(model.app?.name ?? "") ? 9 : 0)
            .scaleEffect(lens.v == nil ? 1 : 2.6, anchor: lens.v ?? .center)
            .frame(width: PreviewView.card.width - 16, height: opt("prev.titles") ? 0 : PreviewView.card.height - 48).clipped()
            // ⌥ tenue : grossit l'endroit survolé.
            .onContinuousHover { p in
                if case .active(let q) = p, NSEvent.modifierFlags.contains(.option) { lens.v = UnitPoint(x: q.x / (PreviewView.card.width - 16), y: q.y / max(1, PreviewView.card.height - 48)) } else if lens.v != nil { lens.v = nil }
            }
            HStack(spacing: 5) {
                if item.window == nil { Image(systemName: "rectangle.on.rectangle").font(.bulle(size: 9, weight: .bold)).accessibilityLabel("Autre bureau") }
                if item.window?.minimized == true { Image(systemName: "arrow.down.right.and.arrow.up.left").font(.bulle(size: 9, weight: .bold)).accessibilityLabel("Réduite") }
                Text(item.title).font(.bulle(size: 12, weight: .medium)).lineLimit(1).truncationMode(.middle)
            }
        }
        .padding(8)
        .frame(width: PreviewView.card.width, height: PreviewView.card.height)
        .background(Look.ink.opacity(drop.v || chosen ? 0.35 : item.window?.main == true ? 0.2 : 0.07), in: .rect(cornerRadius: 16, style: .continuous))
        .contentShape(.rect)
        .onTapGesture { item.open(); if !model.pinned { model.close() } }
        .help(item.title)
        // Miniature tirée vers un bord ou un autre écran : la fenêtre s'y place.
        .gesture(DragGesture(minimumDistance: 12, coordinateSpace: .global).onEnded { _ in
            guard let w = item.window else { return }
            let m = NSEvent.mouseLocation
            guard let s = NSScreen.screens.first(where: { $0.frame.insetBy(dx: -2, dy: -2).contains(m) }) else { return }
            model.close()
            AppWindows.show(w)
                if let z = Zones.atEdge(CGPoint(x: m.x, y: Placer.top - m.y), Placer.flip(s.frame)) {
                    Placer.put(z, w.element, on: s)
                } else if let f = AppWindows.frame(w.element), Placer.screen(of: f) != s {
                    Placer.nextScreen(w.element, to: s)
                }
        })
        .overlay { MiddleClick { if let w = item.window { AppWindows.close(w); model.reload() } } menu: { menu() } }
        .overlay(alignment: .topLeading) {
            if over.v, let w = item.window {
                HStack(spacing: 6) {
                    round("xmark", .bad, "Fermer") { AppWindows.close(w); model.reload() }
                    round("minus", .orange, w.minimized ? "Rouvrir" : "Réduire") { AppWindows.minimize(w); model.reload() }
                    round("arrow.up.left.and.arrow.down.right", .good, "Plein écran") { AppWindows.fullScreen(w); model.close() }
                }
                .padding(13)
            }
        }
        .onHover { over.v = $0; model.hovered($0 ? item : nil) }
        // Un fichier tenu au-dessus d'une carte fait venir la fenêtre : on le dépose ensuite dedans.
        .onDrop(of: [.fileURL], isTargeted: Binding(get: { drop.v }, set: { on in
            drop.v = on
            if on { DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { if drop.v { item.open(); model.close() } } }
        })) { _ in false }
        .accessibilityElement(children: .combine).accessibilityAddTraits(.isButton).accessibilityAction { item.open(); model.close() }
    }

    private func menu() -> NSMenu {
        let m = Pop(), w = item.window
        m.add(model.pinned ? "Ne plus garder l'aperçu ouvert" : "Garder l'aperçu ouvert") { model.pinned.toggle() }
        if let w { m.add("Fermer") { AppWindows.close(w); model.reload() } }
        if model.items.count > 1 {
            m.add("Fermer toutes les autres") {
                let l = model.items.compactMap(\.window).filter { AppWindows.id($0.element) != item.windowID }
                if AskMore.confirm("Fermer \(l.count) fenêtre\(l.count > 1 ? "s" : "") ?", "« \(item.title) » reste ouverte.", ok: "Fermer") { l.forEach(AppWindows.close); model.reload() }
            }
        }
        m.add("Surveiller cette fenêtre") { Watch.start(WindowItem(id: item.windowID, pid: item.pid, app: model.app?.name ?? "", title: item.title, icon: nil)) }
        if NSScreen.screens.count > 1, let w { m.sub("Envoyer vers") { s in NSScreen.screens.forEach { x in s.add(x.localizedName) { Placer.nextScreen(w.element, to: x) } } } }
        return m
    }

    private func round(_ symbol: String, _ color: Color, _ name: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.bulle(size: 9, weight: .black)).foregroundStyle(.black.opacity(0.65)).frame(width: 20, height: 20).background(color, in: .circle)
        }
        .buttonStyle(PressStyle()).help(name).accessibilityLabel(name)
    }
}

/// Clic du milieu et clic droit, sans gêner le clic simple.
struct MiddleClick: NSViewRepresentable {
    var run: () -> Void
    var menu: () -> NSMenu?
    final class V: NSView {
        var t: MiddleClick!
        override func hitTest(_ p: NSPoint) -> NSView? { guard let e = NSApp.currentEvent, [.otherMouseDown, .otherMouseUp, .rightMouseDown, .rightMouseUp].contains(e.type) else { return nil }; return super.hitTest(p) }
        override func otherMouseUp(with e: NSEvent) { t.run() }
        override func otherMouseDown(with e: NSEvent) {}
        override func menu(for event: NSEvent) -> NSMenu? { t.menu() }
    }
    func makeNSView(context: Context) -> V { let v = V(); v.t = self; return v }
    func updateNSView(_ v: V, context: Context) { v.t = self }
}

/// Fenêtre survolée, affichée en grand au centre de l'écran.
final class PeekModel: ObservableObject {
    static let shared = PeekModel()
    @Published var image: CGImage?
    @Published var shown = false
}

struct PeekView: View {
    @ObservedObject var model = PeekModel.shared
    var body: some View {
        ZStack {
            if let i = model.image {
                Image(decorative: i, scale: 2).resizable().scaledToFit().clipShape(.rect(cornerRadius: 14, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(.white.opacity(0.35), lineWidth: 1)).shadow(radius: 24)
            }
        }
        .padding(40).frame(maxWidth: .infinity, maxHeight: .infinity)
        .opacity(model.shown ? 1 : 0).scaleEffect(model.shown ? 1 : 0.97)
    }
}
