import AppKit
import Carbon.HIToolbox
import SwiftUI

struct WindowItem: Identifiable {
    let id: CGWindowID
    let pid: pid_t
    let app: String
    let title: String
    let icon: NSImage?
}

final class SwitcherModel: ObservableObject {
    static let shared = SwitcherModel()
    @Published var items: [WindowItem] = []
    @Published var thumbs: [CGWindowID: CGImage] = [:]
    @Published var index = 0
    @Published var shown = false
    var setPanel: (Bool) -> Void = { _ in }
    private var poll: Timer?
    private var asked = false

    /// ⌥Tab : ouvre puis avance ; relâcher ⌥ valide.
    func step(_ delta: Int) {
        if !shown {
            items = Self.windows()
            guard !items.isEmpty else { return }
            thumbs = thumbs.filter { id, _ in items.contains { $0.id == id } }
            index = items.count > 1 ? (delta > 0 ? 1 : items.count - 1) : 0
            setPanel(true)
            withAnimation(Motion.spring(0.25)) { shown = true }
            loadThumbs()
            poll = Timer(timeInterval: 1 / 60, repeats: true) { [weak self] _ in
                // Relâcher la touche du raccourci valide (⌥ par défaut).
                if !NSEvent.modifierFlags.contains(Action.switcher.shortcut.flags.subtracting(.shift)) { self?.finish() }
            }
            RunLoop.main.add(poll!, forMode: .common)
        } else {
            withAnimation(Motion.spring(0.25)) { index = (index + delta + items.count) % items.count }
        }
    }

    func finish() {
        poll?.invalidate()
        poll = nil
        guard shown else { return }
        withAnimation(Motion.ease(0.12)) { shown = false }
        setPanel(false)
        if items.indices.contains(index) { focus(items[index]) }
        askPermissions()
    }

    static func windows() -> [WindowItem] {
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        return list.compactMap { w in
            guard w[kCGWindowLayer as String] as? Int == 0,
                  let id = w[kCGWindowNumber as String] as? CGWindowID,
                  let pid = w[kCGWindowOwnerPID as String] as? pid_t,
                  (w[kCGWindowAlpha as String] as? Double ?? 1) > 0,
                  let b = w[kCGWindowBounds as String] as? [String: CGFloat], b["Width"] ?? 0 > 120, b["Height"] ?? 0 > 90,
                  let app = NSRunningApplication(processIdentifier: pid), app.activationPolicy == .regular else { return nil }
            let name = app.localizedName ?? ""
            let title = w[kCGWindowName as String] as? String ?? ""
            return WindowItem(id: id, pid: pid, app: name, title: title.isEmpty ? name : title, icon: app.icon)
        }
    }

    private func loadThumbs() {
        Thumbs.capture(items.map(\.id), onScreenOnly: true) { self.thumbs[$0] = $1 }
    }

    private func focus(_ item: WindowItem) {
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

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 14) {
                    ForEach(Array(model.items.enumerated()), id: \.element.id) { i, item in
                        card(item, selected: i == model.index)
                            .onTapGesture { model.index = i; model.finish() }
                    }
                }
                .padding(20)
            }
            .frame(width: min(maxWidth, CGFloat(model.items.count) * 254 + 26))
            .onChange(of: model.index) { _, i in
                guard model.items.indices.contains(i) else { return }
                withAnimation(Motion.spring(0.3)) { proxy.scrollTo(model.items[i].id, anchor: .center) }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .bulleGlass(RoundedRectangle(cornerRadius: 34, style: .continuous), tint: Look.panel)
        .scaleEffect(model.shown ? 1 : 0.94)
        .opacity(model.shown ? 1 : 0)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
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
            .frame(width: 216, height: 140)
            HStack(spacing: 7) {
                if let icon = item.icon { Image(nsImage: icon).resizable().frame(width: 18, height: 18) }
                Text(item.title).font(.system(size: 12, weight: .semibold)).lineLimit(1)
            }
            .frame(width: 216, alignment: .leading)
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

    static func unregister(_ id: UInt32) {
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
        var ref: EventHotKeyRef?
        let err = RegisterEventHotKey(UInt32(key), UInt32(modifiers), EventHotKeyID(signature: 0x42554C45, id: id), GetApplicationEventTarget(), 0, &ref)
        if err != noErr { NSLog("Bulle : raccourci %d indisponible (%d)", key, err) }
        refs[id] = ref
        return id
    }
}
