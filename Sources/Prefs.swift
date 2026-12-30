import AppKit
import Carbon.HIToolbox
import SwiftUI

/// Réglage enregistré à chaque changement, avec une action facultative.
@propertyWrapper struct Saved<T: Codable> {
    private let key: String
    private var value: T
    private let changed: () -> Void

    init(wrappedValue: T, _ key: String, _ changed: @escaping () -> Void = {}) {
        self.key = key
        self.changed = changed
        let raw = UserDefaults.standard.object(forKey: key)
        if let v = raw as? T { value = v }
        else if let d = raw as? Data, let v = try? JSONDecoder().decode(T.self, from: d) { value = v }
        else if let i = raw as? Int, let v = try? JSONDecoder().decode(T.self, from: Data("\(i)".utf8)) { value = v }
        else { value = wrappedValue }
    }

    @available(*, unavailable) var wrappedValue: T { get { fatalError() } set { fatalError() } }

    static subscript(_enclosingInstance o: Prefs, wrapped _: ReferenceWritableKeyPath<Prefs, T>, storage s: ReferenceWritableKeyPath<Prefs, Saved<T>>) -> T {
        get { o[keyPath: s].value }
        set {
            o.objectWillChange.send()
            o[keyPath: s].value = newValue
            let key = o[keyPath: s].key
            if newValue is Bool || newValue is Int || newValue is Double || newValue is String { UserDefaults.standard.set(newValue, forKey: key) }
            else { UserDefaults.standard.set(try? JSONEncoder().encode(newValue), forKey: key) }
            o[keyPath: s].changed()
        }
    }
}

enum NumberKeys: Int, Codable { case off = 0, controlOption = 1, option = 2 }
enum HideMode: Int, Codable { case never = 0, smart = 1, always = 2 }
enum Edge: Int, Codable, CaseIterable {
    case bottom, left, right
    var name: String { ["En bas", "À gauche", "À droite"][rawValue] }
}
enum Theme: Int, Codable, CaseIterable {
    case dark, light, color, wallpaper
    var name: String { ["Sombre", "Clair", "Coloré", "Accordé au fond d'écran"][rawValue] }
}

struct RGB: Codable, Equatable {
    var r = 0.35, g = 0.45, b = 0.95
    var color: Color { Color(red: r, green: g, blue: b) }
    init(r: Double = 0.35, g: Double = 0.45, b: Double = 0.95) { self.r = r; self.g = g; self.b = b }
    init(_ c: Color) {
        let n = NSColor(c).usingColorSpace(.sRGB) ?? .systemBlue
        self.init(r: n.redComponent, g: n.greenComponent, b: n.blueComponent)
    }
}

final class Prefs: ObservableObject {
    static let shared = Prefs()

    // Apparence
    @Saved("iconSize") var iconSize = 50.0
    @Saved("magnify") var magnify = 0.62
    @Saved("tint") var tint = 0.2
    @Saved("gap") var gap = 8.0
    @Saved("radius") var radius = 28.0
    @Saved("shadow") var shadow = 0.0
    @Saved("speed") var speed = 1.0
    @Saved("theme", { Wallpaper.shared.refresh() }) var theme = Theme.dark
    @Saved("themeColor") var themeColor = RGB()
    @Saved("tintIcons") var tintIcons = false
    @Saved("iconColor") var iconColor = RGB()
    @Saved("edge", { Prefs.shared.rebuild() }) var edge = Edge.bottom
    /// Faux : dock complet. Vrai : une pastille à côté du Dock d'Apple.
    @Saved("companion", { Prefs.shared.rebuild() }) var companion = false

    // Près de l'heure
    @Saved("showMenus") var showMenus = true
    @Saved("showWifi") var showWifi = true
    @Saved("showRate") var showRate = false
    @Saved("showVolume") var showVolume = true
    @Saved("showBattery") var showBattery = true
    @Saved("showPercent") var showPercent = true
    @Saved("showTimeLeft") var showTimeLeft = false
    @Saved("showDate") var showDate = true
    @Saved("agenda", { Agenda.shared.refresh() }) var agenda = true
    @Saved("examName") var examName = ""
    @Saved("examDate") var examDate = Date()
    @Saved("city", { Weather.shared.refresh(force: true) }) var city = ""

    // Comportement
    @Saved("hideMode") var hideMode = HideMode.smart
    @Saved("previews") var previews = true
    @Saved("livePreviews") var livePreviews = true
    @Saved("peek") var peek = true
    @Saved("badges", { Badges.shared.refresh() }) var badges = true
    @Saved("windowDots") var windowDots = true
    @Saved("recents", { DockModel.refreshAll() }) var recents = false
    @Saved("haptics") var haptics = true
    @Saved("clipboard", { if !Prefs.shared.clipboard { Clipboard.shared.clear() } }) var clipboard: Bool = true
    @Saved("pasteDirect") var pasteDirect = true
    @Saved("eco") var eco = true
    @Saved("relaunch") var relaunch = true
    @Saved("batteryAlerts") var batteryAlerts = true
    @Saved("netAlerts") var netAlerts = true
    @Saved("autoHeadphones") var autoHeadphones = true
    @Saved("mediaKeys", { MediaKeys.shared.update() }) var mediaKeys = false
    @Saved("favoriteDevice") var favoriteDevice = ""
    @Saved("focusShortcut") var focusShortcut = ""
    @Saved("showWidgets", { Widgets.shared.sync() }) var showWidgets = true

    // Raccourcis, écrans, icônes
    @Saved("numberKeys", { Prefs.shared.shortcutsChanged() }) var numberKeys = NumberKeys.controlOption      // ⌥ + chiffre tape { « ¶ sur un clavier français
    @Saved("shortcuts", { Prefs.shared.shortcutsChanged() }) var shortcuts: [String: Shortcut] = [:]
    @Saved("screenProfiles", { Prefs.shared.rebuild() }) var screenProfiles: [String: UUID] = [:]

    var shortcutsChanged: () -> Void = {}
    var rebuild: () -> Void = {}

    func resetLook() {
        iconSize = 50; magnify = 0.62; tint = 0.2; gap = 8; radius = 28; shadow = 0; speed = 1; theme = .dark; tintIcons = false
    }

    // MARK: Export et import

    /// Ce qui ne se transporte pas : suivi interne et historique de batterie.
    private static let local: Set<String> = [
        "relances", "historiqueBatterie", "autorisationsVues", "appsRecentes", "demarrages", "demarrage", "macosVu", "minuteursEnCours", "accueilVu", "sansEchec", "habitudes", "habitudesDites",
        "notifs", "matchVu", "conseilVu", "accueilReprendre", "ouvertureARemettre", "rangementDit"
    ]
    /// Protection qu'un fichier peut allumer mais jamais couper : la couper demande Touch ID, dans les réglages.
    private static let guarded = "o.pdf.signLock"

    private static func portable(_ d: [String: Any]) -> [String: Any] { d.filter { !local.contains($0.key) && !$0.key.hasPrefix("NS") && !$0.key.hasPrefix("Apple") } }
    static func pack(_ d: UserDefaults, _ domain: String) throws -> Data {
        try PropertyListSerialization.data(fromPropertyList: portable(d.persistentDomain(forName: domain) ?? [:]).merging(["exportBulle": 3]) { $1 }, format: .xml, options: 0)
    }
    /// Contenu d'un export, ou nil si le fichier vient d'ailleurs.
    static func unpack(_ data: Data) -> [String: Any]? {
        guard let d = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any], d["exportBulle"] != nil || d["profiles"] is Data else { return nil }
        return portable(d).filter { $0.key != "exportBulle" && ($0.key != guarded || $0.value as? Bool == true) }
    }
    /// Remplace vraiment : un réglage absent du fichier revient à sa valeur d'origine, sauf la protection de la signature.
    static func restore(_ new: [String: Any], _ d: UserDefaults, _ domain: String) {
        for k in portable(d.persistentDomain(forName: domain) ?? [:]).keys where new[k] == nil && k != guarded { d.removeObject(forKey: k) }
        for (k, v) in new { d.set(v, forKey: k) }
    }
    private static var domain: String { Bundle.main.bundleIdentifier ?? "" }

    func export() {
        let p = NSSavePanel()
        p.nameFieldStringValue = "Réglages de Bulle.plist"
        NSApp.activate()
        guard p.runModal() == .OK, let url = p.url else { return }
        do { try Self.pack(.standard, Self.domain).write(to: url) } catch { NSAlert(error: error).runModal() }
    }

    func importFile() {
        let p = NSOpenPanel()
        p.allowedContentTypes = [.propertyList]
        NSApp.activate()
        guard p.runModal() == .OK, let url = p.url else { return }
        guard let data = try? Data(contentsOf: url), let d = Self.unpack(data) else {
            let a = NSAlert()
            a.messageText = "Ce fichier n'est pas un export de Bulle"
            a.runModal()
            return
        }
        let a = NSAlert()
        a.messageText = "Remplacer tes réglages et tes profils par ceux du fichier ?"
        a.informativeText = "Bulle se relancera. Exporte d'abord tes réglages actuels si tu veux les garder."
        a.addButton(withTitle: "Remplacer")
        a.addButton(withTitle: "Annuler")
        guard a.runModal() == .alertFirstButtonReturn else { return }
        Self.restore(d, .standard, Self.domain)
        Self.restart()
    }

    static func restart() {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", "while kill -0 \"$1\" 2>/dev/null; do sleep 0.2; done; /usr/bin/open \"$2\"", "bulle", "\(ProcessInfo.processInfo.processIdentifier)", Bundle.main.bundlePath]
        try? p.run()
        NSApp.terminate(nil)
    }
}

// MARK: - Raccourcis

struct Shortcut: Codable, Equatable {
    var key: Int                // < 0 : désactivé
    var mods: Int               // modificateurs Carbon
    static let none = Shortcut(key: -1, mods: 0)

    var flags: NSEvent.ModifierFlags {
        var f: NSEvent.ModifierFlags = []
        if mods & controlKey != 0 { f.insert(.control) }
        if mods & optionKey != 0 { f.insert(.option) }
        if mods & shiftKey != 0 { f.insert(.shift) }
        if mods & cmdKey != 0 { f.insert(.command) }
        return f
    }

    static func carbon(_ f: NSEvent.ModifierFlags) -> Int {
        (f.contains(.control) ? controlKey : 0) | (f.contains(.option) ? optionKey : 0) | (f.contains(.shift) ? shiftKey : 0) | (f.contains(.command) ? cmdKey : 0)
    }

    var label: String {
        guard key >= 0 else { return "Aucun" }
        let m = (mods & controlKey != 0 ? "⌃" : "") + (mods & optionKey != 0 ? "⌥" : "") + (mods & shiftKey != 0 ? "⇧" : "") + (mods & cmdKey != 0 ? "⌘" : "")
        let named = [kVK_Tab: "⇥", kVK_Space: "Espace", kVK_Return: "↩", kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓",
                     kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5", kVK_F6: "F6", kVK_F7: "F7", kVK_F8: "F8", kVK_F9: "F9",
                     kVK_F10: "F10", kVK_F11: "F11", kVK_F12: "F12"]
        return m + (named[key] ?? Self.character(key))
    }

    /// Touche où cette lettre est gravée : « M » n'est pas au même endroit en AZERTY et en QWERTY.
    static func key(_ letter: String, layout: String? = nil) -> Int { (0..<50).first { character($0, layout) == letter } ?? -1 }

    /// Lettre gravée sur la touche dans la disposition actuelle du clavier.
    private static func character(_ key: Int, _ layout: String? = nil) -> String {
        let named = layout.flatMap { (TISCreateInputSourceList([kTISPropertyInputSourceID as String: $0] as CFDictionary, true)?.takeRetainedValue() as? [TISInputSource])?.first }
        guard let source = layout == nil ? TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue() : named,
              let raw = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else { return "touche \(key)" }
        let data = Unmanaged<CFData>.fromOpaque(raw).takeUnretainedValue() as Data
        var dead: UInt32 = 0, length = 0, chars = [UniChar](repeating: 0, count: 4)
        data.withUnsafeBytes { p in
            _ = UCKeyTranslate(p.bindMemory(to: UCKeyboardLayout.self).baseAddress, UInt16(key), UInt16(kUCKeyActionDisplay), 0, UInt32(LMGetKbdType()),
                               OptionBits(kUCKeyTranslateNoDeadKeysBit), &dead, 4, &length, &chars)
        }
        return length > 0 ? String(utf16CodeUnits: chars, count: length).uppercased() : "touche \(key)"
    }
}

enum Action: String, CaseIterable, Identifiable {
    case search, menus, switcher, control, clipboard, selection, note, text, mic, headphones, desktop, widgets, pomodoro
    case left, right, top, bottom, full, center, topLeft, topRight, bottomLeft, bottomRight
    var id: String { rawValue }
    static let general: [Action] = [.search, .menus, .switcher, .control, .clipboard, .selection, .note, .text, .mic, .headphones, .desktop, .widgets, .pomodoro]
    static let windows: [Action] = [.left, .right, .top, .bottom, .full, .center, .topLeft, .topRight, .bottomLeft, .bottomRight]

    var name: String {
        switch self {
        case .search: "Applications et recherche"
        case .menus: "Menus de l'app, sous le curseur"
        case .switcher: "Passer d'une fenêtre à l'autre"
        case .control: "Centre de contrôle"
        case .clipboard: "Presse-papiers"
        case .selection: "Agir sur le texte sélectionné"
        case .note: "Note rapide"
        case .text: "Copier le texte d'une zone de l'écran"
        case .mic: "Couper le micro"
        case .headphones: "Connecter le casque favori"
        case .desktop: "Afficher le bureau"
        case .widgets: "Afficher ou masquer les widgets"
        case .pomodoro: "Pomodoro"
        case .left: "Moitié gauche"
        case .right: "Moitié droite"
        case .top: "Moitié haute"
        case .bottom: "Moitié basse"
        case .full: "Tout l'écran"
        case .center: "Centrer"
        case .topLeft: "Quart haut gauche"
        case .topRight: "Quart haut droit"
        case .bottomLeft: "Quart bas gauche"
        case .bottomRight: "Quart bas droit"
        }
    }

    private var standard: Shortcut {
        let co = controlKey | optionKey, so = shiftKey | optionKey
        switch self {
        case .search: return .init(key: kVK_Space, mods: so)
        case .menus: return .init(key: Shortcut.key("F"), mods: co)
        case .switcher: return .init(key: kVK_Tab, mods: optionKey)
        case .control: return .init(key: kVK_Space, mods: co)
        case .clipboard: return .init(key: Shortcut.key("V"), mods: co)
        // Le raccourci en deux temps a pu recevoir ⌃⌥A avant que cette action existe : il le garde.
        case .selection: let a = Shortcut(key: Shortcut.key("A"), mods: co); return [optS("auto.leader"), optS("auto.radial")].contains { Leader.parse($0) == a } ? .none : a
        case .note: return .init(key: Shortcut.key("N"), mods: co)
        case .text: return .init(key: Shortcut.key("T"), mods: co)
        case .mic: return .init(key: Shortcut.key("M"), mods: co)
        case .headphones: return .init(key: Shortcut.key("H"), mods: co)
        case .desktop: return .init(key: Shortcut.key("D"), mods: co)
        case .widgets: return .init(key: Shortcut.key("W"), mods: co)
        case .pomodoro: return .init(key: Shortcut.key("P"), mods: co)
        case .left: return .init(key: kVK_LeftArrow, mods: co)
        case .right: return .init(key: kVK_RightArrow, mods: co)
        case .top: return .init(key: kVK_UpArrow, mods: co)
        case .bottom: return .init(key: kVK_DownArrow, mods: co)
        case .full: return .init(key: kVK_Return, mods: co)
        case .center: return .init(key: Shortcut.key("C"), mods: co)
        case .topLeft: return .init(key: Shortcut.key("U"), mods: co)
        case .topRight: return .init(key: Shortcut.key("I"), mods: co)
        case .bottomLeft: return .init(key: Shortcut.key("J"), mods: co)
        case .bottomRight: return .init(key: Shortcut.key("K"), mods: co)
        }
    }

    var shortcut: Shortcut { Prefs.shared.shortcuts[rawValue] ?? standard }
}
