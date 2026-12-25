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
    var close: () -> Void = {}
    var resize: (DockApp, Int) -> Void = { _, _ in }
    var peek: (PreviewItem?) -> Void = { _ in }
    private let queue = DispatchQueue(label: "bulle.apercu")
    private var live: Task<Void, Never>?
    private var hover: DispatchWorkItem?

    /// Lit les fenêtres hors du fil principal : une app lente ne doit pas ralentir la loupe.
    func windows(of app: DockApp, then: @escaping ([PreviewItem]) -> Void) {
        let instances = DockModel.shared.instances(app)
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
            DispatchQueue.main.async { then(items) }
        }
    }

    @MainActor func show(_ app: DockApp, _ items: [PreviewItem]) {
        self.app = app
        self.items = items
        let ids = items.map(\.windowID).filter { $0 != 0 }
        thumbs = Thumbs.recent(ids)
        live?.cancel()
        live = Thumbs.capture(ids, onScreenOnly: false, live: Prefs.shared.livePreviews && !Pulse.shared.eco) { id, image in if self.app == app { self.thumbs[id] = image } }
        withAnimation(Motion.spring(0.25)) { shown = true }
    }

    func hide() {
        live?.cancel()
        hovered(nil)
        withAnimation(Motion.ease(0.12)) { shown = false }
        app = nil
        thumbs = [:]
    }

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
    static let card = CGSize(width: 196, height: 164), pad: CGFloat = 10, gap: CGFloat = 8
    static func width(_ count: Int) -> CGFloat { CGFloat(count) * (card.width + gap) - gap + 2 * pad }
    static let height = card.height + 2 * pad
    @ObservedObject var model = PreviewModel.shared

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: Self.gap) { ForEach(model.items) { PreviewCard(item: $0, image: model.thumbs[$0.windowID], icon: model.app?.icon) } }.padding(Self.pad)
        }
        .bulleGlass(RoundedRectangle(cornerRadius: 24, style: .continuous), tint: Look.panel)
        .scaleEffect(model.shown ? 1 : 0.94, anchor: .bottom)
        .opacity(model.shown ? 1 : 0)
    }
}

private struct PreviewCard: View {
    var item: PreviewItem
    var image: CGImage?
    var icon: NSImage?
    @StateObject private var over = Box(false)
    @StateObject private var drop = Box(false)
    private var model: PreviewModel { .shared }

    var body: some View {
        VStack(spacing: 7) {
            ZStack {
                if let image { Image(decorative: image, scale: 1).resizable().scaledToFit().clipShape(.rect(cornerRadius: 7)) }
                else if let icon { Image(nsImage: icon).resizable().frame(width: 62, height: 62) }
            }
            .frame(width: PreviewView.card.width - 16, height: 116)
            HStack(spacing: 5) {
                if item.window == nil { Image(systemName: "rectangle.on.rectangle").font(.system(size: 9, weight: .bold)).accessibilityLabel("Autre bureau") }
                if item.window?.minimized == true { Image(systemName: "arrow.down.right.and.arrow.up.left").font(.system(size: 9, weight: .bold)).accessibilityLabel("Réduite") }
                Text(item.title).font(.system(size: 12, weight: .medium)).lineLimit(1).truncationMode(.middle)
            }
        }
        .padding(8)
        .frame(width: PreviewView.card.width, height: PreviewView.card.height)
        .background(Look.ink.opacity(drop.v ? 0.35 : item.window?.main == true ? 0.2 : 0.07), in: .rect(cornerRadius: 16, style: .continuous))
        .contentShape(.rect)
        .onTapGesture { item.open(); model.close() }
        .overlay(alignment: .topLeading) {
            if over.v, let w = item.window {
                HStack(spacing: 6) {
                    round("xmark", .red, "Fermer") { AppWindows.close(w); model.reload() }
                    round("minus", .orange, w.minimized ? "Rouvrir" : "Réduire") { AppWindows.minimize(w); model.reload() }
                    round("arrow.up.left.and.arrow.down.right", .green, "Plein écran") { AppWindows.fullScreen(w); model.close() }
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

    private func round(_ symbol: String, _ color: Color, _ name: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 9, weight: .black)).foregroundStyle(.black.opacity(0.65)).frame(width: 20, height: 20).background(color, in: .circle)
        }
        .buttonStyle(PressStyle()).help(name).accessibilityLabel(name)
    }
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
