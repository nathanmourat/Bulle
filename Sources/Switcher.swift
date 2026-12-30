import AppKit
import Carbon.HIToolbox
import SwiftUI

struct WindowItem: Identifiable {
    let id: CGWindowID
    let pid: pid_t
    let app: String
    let title: String
    let icon: NSImage?
    var frame: CGRect?
    var minimized = false
}

final class SwitcherModel: ObservableObject {
    static let shared = SwitcherModel()
    @Published var items: [WindowItem] = []
    @Published var thumbs: [CGWindowID: CGImage] = [:]
    @Published var index = 0
    @Published var shown = false
    var setPanel: (Bool) -> Void = { _ in }
    private var poll: Timer?
    private var all: [WindowItem] = []
    @Published private(set) var query = ""
    private var only: pid_t?, sticky = false
    var held: Bool { !(sticky || opt("switch.sticky")) }
    private var asked = false

    /// ⌥Tab : ouvre puis avance ; relâcher ⌥ valide.
    func step(_ delta: Int, only: pid_t? = nil, sticky: Bool = false) {
        if !shown {
            self.only = only; self.sticky = sticky; query = ""
            read()
            items = all
            guard !items.isEmpty else { return }
            thumbs = thumbs.filter { id, _ in items.contains { $0.id == id } }
            index = items.count > 1 ? (delta > 0 ? 1 : items.count - 1) : 0
            setPanel(true)
            withAnimation(Motion.spring(0.25)) { shown = true }
            loadThumbs()
            if !held { return }
            poll = Timer(timeInterval: 1 / 60, repeats: true) { [weak self] _ in
                // Relâcher la touche du raccourci valide (⌥ par défaut).
                if !NSEvent.modifierFlags.contains(Action.switcher.shortcut.flags.subtracting(.shift)) { self?.finish() }
            }
            RunLoop.main.add(poll!, forMode: .common)
        } else {
            withAnimation(Motion.spring(0.25)) { index = (index + delta + items.count) % items.count }
        }
    }

    private func read() {
        var l = Self.windows()
        if opt("switch.hidden") { l += WindowOrder.away(known: Set(l.map(\.id))) }
        if let only { l = l.filter { $0.pid == only } }
        if opt("switch.here"), let s = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) }) { l = l.filter { $0.frame.map { Placer.screen(of: $0) == s } ?? true } }
        if opt("switch.apps"), only == nil { l = WindowOrder.onePerApp(l) }
        all = WindowOrder.sorted(l, optI("switch.sort"))
    }
    /// Lettres : filtrer. Chiffres : choisir. ⌫ : effacer, puis fermer la fenêtre. « - » : réduire.
    func key(_ e: NSEvent) -> Bool {
        guard shown else { return false }
        switch Int(e.keyCode) {
        case 53: cancel()
        case 36, 76: finish()
        case 123, 126: step(-1)
        case 124, 125: step(1)
        case 48: step(e.modifierFlags.contains(.shift) ? -1 : 1)
        case 51: if query.isEmpty { act { AppWindows.close($0) } } else { query.removeLast(); filter() }
        default:
            guard let c = e.charactersIgnoringModifiers, let f = c.first else { return false }
            // Les chiffres de la rangée du haut demandent ⇧ sur un clavier français : on lit la touche elle-même.
            if query.isEmpty, let n = [18: 1, 19: 2, 20: 3, 21: 4, 23: 5, 22: 6, 26: 7, 28: 8, 25: 9][Int(e.keyCode)], items.count >= n { index = n - 1; finish(); return true }
            if f == "-", query.isEmpty { act { AppWindows.minimize($0) }; return true }
            guard f.isLetter || f.isNumber || f == " " else { return false }
            query += c; filter()
        }
        return true
    }
    private func filter() { items = WindowOrder.matching(all, query); index = 0 }
    private func act(_ f: @escaping (AppWindow) -> Void) {
        guard items.indices.contains(index), let w = WindowOrder.element(items[index]) else { return }
        f(w)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [self] in guard shown else { return }; read(); filter(); if all.isEmpty { cancel() } }
    }
    func cancel() { poll?.invalidate(); poll = nil; guard shown else { return }; withAnimation(Motion.ease(0.12)) { shown = false }; setPanel(false) }

    func finish() {
        poll?.invalidate()
        poll = nil
        guard shown else { return }
        withAnimation(Motion.ease(0.12)) { shown = false }
        setPanel(false)
        if items.indices.contains(index) { Self.focus(items[index]) }
        askPermissions()
    }

    static func windows() -> [WindowItem] {
        let list = WinList.get()
        return list.compactMap { w in
            guard w[kCGWindowLayer as String] as? Int == 0,
                  let id = w[kCGWindowNumber as String] as? CGWindowID,
                  let pid = w[kCGWindowOwnerPID as String] as? pid_t,
                  (w[kCGWindowAlpha as String] as? Double ?? 1) > 0,
                  let b = w[kCGWindowBounds as String] as? [String: CGFloat], b["Width"] ?? 0 > 120, b["Height"] ?? 0 > 90,
                  let app = NSRunningApplication(processIdentifier: pid), app.activationPolicy == .regular else { return nil }
            let name = app.localizedName ?? ""
            let title = w[kCGWindowName as String] as? String ?? ""
            return WindowItem(id: id, pid: pid, app: name, title: title.isEmpty ? name : title, icon: app.icon, frame: CGRect(x: b["X"] ?? 0, y: b["Y"] ?? 0, width: b["Width"] ?? 0, height: b["Height"] ?? 0))
        }
    }

    private func loadThumbs() {
        Thumbs.capture(items.filter { !Private2.hidden($0.app) }.map(\.id), onScreenOnly: true) { self.thumbs[$0] = $1 }
    }

    static func focus(_ item: WindowItem) {
        if item.minimized, let w = WindowOrder.element(item) { AppWindows.show(w); return }
        if AXIsProcessTrusted(), let windowID = Private.windowID {
            var value: CFTypeRef?
            AXUIElementCopyAttributeValue(AXUIElementCreateApplication(item.pid), kAXWindowsAttribute as CFString, &value)
            for w in value as? [AXUIElement] ?? [] {
                var id: CGWindowID = 0
                if windowID(w, &id) == .success, id == item.id { AXUIElementPerformAction(w, kAXRaiseAction as CFString) }
            }
        }
        AppWindows.activate(item.pid)
    }

    /// Une seule demande par lancement, après la première utilisation.
    private func askPermissions() {
        guard !asked else { return }
        asked = true
        if !CGPreflightScreenCaptureAccess() { CGRequestScreenCaptureAccess() }
        else if !AXIsProcessTrusted() {
            AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary)
        }
    }
}

struct SwitcherView: View {
    @ObservedObject var model = SwitcherModel.shared
    var maxWidth: CGFloat

    private var k: CGFloat { optN("prev.size") / 100 }
    var body: some View {
        VStack(spacing: 0) {
            if !model.query.isEmpty || model.items.isEmpty { Text(model.items.isEmpty ? tr("Aucune fenêtre") + " « \(model.query) »" : model.query).font(.bulle(size: 17, weight: .semibold)).padding(.top, 16) }
            switch optI("switch.view") {
            case 1:
                let cols = max(1, min(model.items.count, Int((maxWidth - 40) / (254 * k))))
                ScrollView { LazyVGrid(columns: Array(repeating: GridItem(.fixed(240 * k), spacing: 14), count: cols), spacing: 14) { cards }.padding(20) }.frame(
                    width: CGFloat(cols) * (240 * k + 14) + 26, height: min(640, CGFloat((model.items.count + cols - 1) / cols) * (190 * k + 26) + 30))
            case 2:
                ScrollView { VStack(spacing: 2) { ForEach(Array(model.items.enumerated()), id: \.element.id) { i, w in line(w, i) } }.padding(16) }.frame(width: 460, height: min(560, CGFloat(model.items.count) * 36 + 34))
            default: row
            }
        }
        .bulleGlass(RoundedRectangle(cornerRadius: 34, style: .continuous), tint: Look.panel)
        .unfold(model.shown, from: 0.94, open: (0.25, 0), close: 0.12)
        .opacity(model.shown ? 1 : 0)
        .offset(shift)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    var shift = CGSize.zero
    private var cards: some View {
        ForEach(Array(model.items.enumerated()), id: \.element.id) { i, item in card(item, selected: i == model.index).onTapGesture { model.index = i; model.finish() } }
    }
    private func line(_ w: WindowItem, _ i: Int) -> some View {
        HStack(spacing: 9) { if let n = w.icon { Image(nsImage: n).resizable().frame(width: 22, height: 22) }; Text(w.title).lineLimit(1); Spacer(); if i < 9 { Text("\(i + 1)").foregroundStyle(.secondary) } }
        .font(.bulle(size: 13, weight: .medium)).padding(.horizontal, 10).frame(height: 34).background(Look.ink.opacity(i == model.index ? 0.22 : 0), in: .rect(cornerRadius: 10)).contentShape(.rect)
        .onTapGesture {
            model.index = i; model.finish()
        }
    }
    private var row: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) { HStack(spacing: 14) { cards }.padding(20) }
            .frame(width: min(maxWidth, max(1, CGFloat(model.items.count)) * (240 * k + 14) + 26))
            .onChange(of: model.index) { _, i in
                guard model.items.indices.contains(i) else { return }
                withAnimation(Motion.spring(0.3)) { proxy.scrollTo(model.items[i].id, anchor: .center) }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func card(_ item: WindowItem, selected: Bool) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            ZStack {
                if let t = model.thumbs[item.id] {
                    Image(decorative: t, scale: 1).resizable().scaledToFit().clipShape(.rect(cornerRadius: 9))
                } else if let icon = item.icon {
                    Image(nsImage: icon).resizable().frame(width: 84, height: 84)
                }
            }
            .blur(radius: Private2.hidden(item.app) ? 9 : 0)
            .frame(width: 216 * k, height: 140 * k)
            HStack(spacing: 7) {
                if let icon = item.icon { Image(nsImage: icon).resizable().frame(width: 18, height: 18) }
                if item.minimized { Image(systemName: "arrow.down.right.and.arrow.up.left").font(.bulle(size: 9, weight: .bold)) }
                Text(item.title).font(.bulle(size: 12, weight: .semibold)).lineLimit(1)
            }.help(item.title)
            .frame(width: 216 * k, alignment: .leading)
        }
        .padding(12)
        .background(Look.ink.opacity(selected ? 0.2 : 0.05), in: .rect(cornerRadius: 22, style: .continuous))
        .overlay { if selected { Rim(shape: RoundedRectangle(cornerRadius: 22, style: .continuous), width: 2) } }
        .scaleEffect(selected ? 1.03 : 1)
    }
}

// MARK: - Raccourcis globaux (sans autorisation)

enum HotKeys {
    private static var actions: [UInt32: () -> Void] = [:]
    private static var refs: [UInt32: EventHotKeyRef] = [:]
    private static var last: UInt32 = 0
    private static var installed = false

    /// Combinaisons que macOS a refusé d'enregistrer : la page Raccourcis les signale.
    private(set) static var refused: [UInt32: Shortcut] = [:]

    static func unregister(_ id: UInt32) {
        refused[id] = nil
        if let r = refs.removeValue(forKey: id) { UnregisterEventHotKey(r) }
        actions[id] = nil
    }

    @discardableResult
    static func register(_ key: Int, _ modifiers: Int, _ action: @escaping () -> Void) -> UInt32 {
        if !installed {
            installed = true
            var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
                var id = EventHotKeyID()
                GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
                                  MemoryLayout<EventHotKeyID>.size, nil, &id)
                HotKeys.actions[id.id]?()
                return noErr
            }, 1, &spec, nil, nil)
        }
        last += 1
        let id = last
        actions[id] = action
        #if DEBUG       // mesure du démarrage : ni question de macOS, ni effet hors de Bulle
        if Unseen.on { return id }
        #endif
        var ref: EventHotKeyRef?
        let err = RegisterEventHotKey(UInt32(key), UInt32(modifiers), EventHotKeyID(signature: 0x42554C45, id: id), GetApplicationEventTarget(), 0, &ref)
        if err != noErr { NSLog("Bulle : raccourci %d indisponible (%d)", key, err); refused[id] = Shortcut(key: key, mods: modifiers) }
        refs[id] = ref
        return id
    }
}
