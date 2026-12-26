import AppKit

/// Pastilles de notification, lues dans le Dock macOS (lecture seule, autorisation Accessibilité).
/// Limite : une app ni ouverte ni présente dans ce Dock n'a pas de pastille à lire.
final class Badges: ObservableObject {
    static let shared = Badges()
    @Published var labels: [String: String] = [:]       // DockApp.id → texte
    private let queue = DispatchQueue(label: "bulle.pastilles")
    private var busy = false
    private var calm = 0, skip = false

    func refresh() {
        guard Prefs.shared.badges, AXIsProcessTrusted() else { if !labels.isEmpty { labels = [:] }; return }
        guard !busy else { return }
        // Rien n'a changé depuis une minute : une lecture sur deux suffit.
        skip.toggle()
        if calm > 10, skip { return }
        busy = true
        queue.async {
            let found = Self.read()
            DispatchQueue.main.async {
                self.busy = false
                self.calm = found == self.labels ? self.calm + 1 : 0
                if found != self.labels {
                    let more = found.filter { k, v in (Int(v) ?? 1) > (Int(self.labels[k] ?? "0") ?? 0) }.map(\.key)
                    if opt("dock.attention"), !self.labels.isEmpty, !more.isEmpty { DockModel.rebounce(more) }
                    Msg.badges(self.labels, found)
                    self.labels = found
                }
            }
        }
    }

    private static func read() -> [String: String] {
        guard let dock = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first else { return [:] }
        let root = AXUIElementCreateApplication(dock.processIdentifier)
        AXUIElementSetMessagingTimeout(root, 0.5)
        var out: [String: String] = [:]
        for list in children(root) {
            for item in children(list) {
                var values: CFArray?
                AXUIElementCopyMultipleAttributeValues(item, ["AXStatusLabel", "AXURL"] as CFArray, [], &values)
                // Un attribut absent est remplacé par une valeur d'erreur : les conversions échouent et on passe.
                guard let v = values as? [Any], v.count == 2, let text = v[0] as? String, !text.isEmpty, let url = v[1] as? URL else { continue }
                out[Bundle(url: url)?.bundleIdentifier ?? url.path] = text
            }
        }
        return out
    }

    private static func children(_ e: AXUIElement) -> [AXUIElement] {
        var v: CFTypeRef?
        return AXUIElementCopyAttributeValue(e, kAXChildrenAttribute as CFString, &v) == .success ? v as? [AXUIElement] ?? [] : []
    }
}
