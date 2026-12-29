import AppKit
import SwiftUI

// MARK: - Raccourcis personnels : une combinaison, une action écrite en texte

struct CustomKey: Codable, Equatable, Identifiable { var id = UUID(); var name = ""; var key = -1; var mods = 0; var deed = "", profile = ""; var shortcut: Shortcut { Shortcut(key: key, mods: mods) } }

final class CustomKeys: Stored<CustomKey> {
    static let shared = CustomKeys("raccourcis", like: CustomKey())
    private var ids: [UInt32] = []
    func register() {
        ids.forEach(HotKeys.unregister)
        ids = list.filter { $0.key >= 0 && !$0.deed.isEmpty && ($0.profile.isEmpty || $0.profile == Profiles.shared.current.uuidString) }.map { k in HotKeys.register(k.key, k.mods) { Deed.run(k.deed) } }
    }
    func add(_ name: String, _ deed: String) { list.append(CustomKey(name: name, deed: deed)); SettingsTab.shared.v = .keys; Command.settings() }
}

/// Bouton qui écoute la prochaine combinaison. Échap annule, ⌫ efface.
struct KeyRecorder: View {
    var value: Shortcut
    var set: (Shortcut) -> Void
    @StateObject private var monitor = Box<Any?>(nil)
    var body: some View {
        Button(monitor.v == nil ? value.label : tr("Tape la combinaison…")) { monitor.v == nil ? listen() : stop() }.monospaced().frame(minWidth: 90).onDisappear(perform: stop)
    }
    private func stop() { if let m = monitor.v { NSEvent.removeMonitor(m) }; monitor.v = nil }
    private func listen() {
        monitor.v = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { e in
            let mods = Shortcut.carbon(e.modifierFlags), key = Int(e.keyCode)
            if key == 53, mods == 0 { stop(); return nil }
            if key == 51, mods == 0 { set(.none); stop(); return nil }
            let f = [122, 120, 99, 118, 96, 97, 98, 100, 101, 109, 103, 111].contains(key)
            guard f || !e.modifierFlags.intersection([.control, .option, .command]).isEmpty else { NSSound.beep(); return nil }
            set(Shortcut(key: key, mods: mods)); stop()
            return nil
        }
    }
}

struct CustomKeysSection: View {
    @ObservedObject private var k = CustomKeys.shared
    var body: some View {
        Section("Raccourcis personnels") {
            ForEach($k.list) { $x in
                HStack {
                    TextField("", text: $x.deed, prompt: Text("Action : une app, un site, une commande…")).labelsHidden().foregroundStyle(x.deed.isEmpty || Deed.known(x.deed) ? Color.primary : .bad)
                        .help(x.deed.isEmpty ? Deed.help : Deed.describe(x.deed))
                    KeyAlert(id: "perso:\(x.id)")
                    KeyRecorder(value: x.shortcut) { s in x.key = s.key; x.mods = s.mods; clash(s, x.id); k.register() }
                    if Profiles.shared.list.count > 1 {
                        Picker("", selection: $x.profile) {
                            Text("Tous les profils").tag(""); ForEach(Profiles.shared.list) { Text($0.name).tag($0.id.uuidString) }
                        }.labelsHidden().frame(width: 130).onChange(of: x.profile) { k.register() }
                    }
                    Button { k.list.removeAll { $0.id == x.id }; k.register() } label: { Image(systemName: "minus.circle") }.buttonStyle(.plain).accessibilityLabel("Retirer")
                }.onChange(of: x.deed) { k.register() }
            }
            HStack {
                Button("Ajouter un raccourci") { k.list.append(CustomKey()) }
                Button("Choisir une commande…") {
                    let m = Pop(); Command.all.forEach { c in m.add(c.name, symbol: c.symbol) { k.list.append(CustomKey(name: c.name, deed: c.name)) } }; m.popUp()
                }
            }
            Text(Deed.help).font(.caption).foregroundStyle(.secondary)
        }
    }
    private func clash(_ s: Shortcut, _ id: UUID) {
        if let a = Action.allCases.first(where: { $0.shortcut == s && s.key >= 0 }) { Toast.show("keyboard", "\(s.label) sert déjà à « \(a.name) »") }
        else if let o = k.list.first(where: { $0.id != id && $0.shortcut == s && s.key >= 0 }) { Toast.show("keyboard", "\(s.label) sert déjà à « \(o.deed) »") }
    }
}

/// Envoie une combinaison à l'app de devant : « ⌘S », « ⇧⌘Z ».
enum Keystroke {
    static func parse(_ s: String) -> Shortcut? {
        var f: NSEvent.ModifierFlags = [], rest = s.trimmingCharacters(in: .whitespaces)
        let signs: [Character: NSEvent.ModifierFlags] = ["⌘": .command, "⇧": .shift, "⌥": .option, "⌃": .control]
        while let c = rest.first, let m = signs[c] { f.insert(m); rest.removeFirst() }
        let named = [
            "←": 123, "→": 124, "↓": 125, "↑": 126, "↩": 36, "⇥": 48, "⌫": 51, "⎋": 53, "ESPACE": 49, "F1": 122, "F2": 120, "F3": 99, "F4": 118, "F5": 96, "F6": 97, "F7": 98, "F8": 100, "F9": 101,
            "F10": 109, "F11": 103, "F12": 111
        ]
        let u = rest.uppercased(), k = named[u] ?? (u.count == 1 ? Shortcut.key(u) : -1)
        return k < 0 ? nil : Shortcut(key: k, mods: Shortcut.carbon(f))
    }
    static func send(_ s: String, to pid: pid_t? = nil) {
        guard let k = parse(s), AXIsProcessTrusted(), let pid = pid ?? AppMenus.app?.processIdentifier else { return }
        let src = CGEventSource(stateID: .privateState)
        var f: CGEventFlags = []
        for (n, c) in [(NSEvent.ModifierFlags.command, CGEventFlags.maskCommand), (.shift, .maskShift), (.option, .maskAlternate), (.control, .maskControl)] where k.flags.contains(n) { f.insert(c) }
        for down in [true, false] { let e = CGEvent(keyboardEventSource: src, virtualKey: CGKeyCode(k.key), keyDown: down); e?.flags = f; e?.postToPid(pid) }
    }
}
