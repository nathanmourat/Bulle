import AppKit
import Carbon.HIToolbox

/// Contenu d'un presse-papiers, avec tous ses types, pour le rendre comme il était.
struct BoardCopy {
    let items: [[(NSPasteboard.PasteboardType, Data)]]
    static let passing = NSPasteboard.PasteboardType("org.nspasteboard.TransientType")

    static func keep(_ b: NSPasteboard) -> BoardCopy {
        BoardCopy(
            items: (b.pasteboardItems ?? []).map { i in
                // Une marque « mot de passe » est souvent déclarée sans contenu : la perdre ferait passer le mot de passe pour un texte ordinaire.
                i.types.compactMap { t in (i.data(forType: t) ?? (Clipboard.marked(t.rawValue) ? Data() : nil)).map { (t, $0) } }
            })
    }
    func give(back b: NSPasteboard) {
        b.clearContents()
        let l = items.filter { !$0.isEmpty }.map { l in
            let i = NSPasteboardItem()
            l.forEach { i.setData($0.1, forType: $0.0) }
            return i
        }
        if !l.isEmpty { b.writeObjects(l) }
    }
    /// Texte de passage : la marque dit aux gestionnaires de copies de ne pas le retenir.
    static func pass(_ t: String, _ b: NSPasteboard) {
        b.clearContents()
        let i = NSPasteboardItem()
        i.setString(t, forType: .string)
        i.setData(Data(), forType: passing)
        b.writeObjects([i])
    }
}

/// Le texte sélectionné dans une autre app : le lire, le remplacer, sans perdre ce qui était copié.
enum Selected {
    struct Spot { let app: NSRunningApplication; let element: AXUIElement?; let text: String }
    static let limit = 200_000

    private static func get(_ e: AXUIElement, _ k: String) -> CFTypeRef? {
        var v: CFTypeRef?; return AXUIElementCopyAttributeValue(e, k as CFString, &v) == .success ? v : nil
    }
    static func focused(_ pid: pid_t) -> AXUIElement? {
        let a = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(a, 0.6)
        guard let v = get(a, kAXFocusedUIElementAttribute), CFGetTypeID(v) == AXUIElementGetTypeID() else { return nil }
        let e = v as! AXUIElement      // type vérifié au-dessus
        AXUIElementSetMessagingTimeout(e, 0.6)
        return e
    }
    static func secret(_ e: AXUIElement) -> Bool { get(e, kAXSubroleAttribute) as? String == kAXSecureTextFieldSubrole }
    static func text(_ e: AXUIElement) -> String? { get(e, kAXSelectedTextAttribute) as? String }

    /// Lit la sélection par l'accessibilité, sinon par une copie, puis remet le presse-papiers comme avant. Dit pourquoi si rien n'est lu.
    @MainActor static func read() async -> Spot? {
        #if DEBUG
        if Unseen.on { return nil }
        #endif
        guard AXIsProcessTrusted() else { Toast.show("hand.raised", "Autorise d'abord Bulle dans Accessibilité"); return nil }
        guard let app = AppMenus.app else { Toast.show("text.cursor", "Sélectionne d'abord un texte"); return nil }
        let e = focused(app.processIdentifier)
        if let e {
            if secret(e) { Toast.show("lock", "Bulle ne lit pas les mots de passe"); return nil }
            if let t = text(e), !blank(t) { return checked(Spot(app: app, element: e, text: t)) }
        }
        // Un champ protégé que l'app ne déclare pas : macOS le signale autrement.
        guard !IsSecureEventInputEnabled() else { Toast.show("lock", "Un champ protégé est actif : Bulle ne lit pas la sélection"); return nil }
        guard Clipboard.allowed else {
            Toast.show("doc.on.clipboard", "Cette app ne donne pas sa sélection. Autorise le presse-papiers dans les réglages de Bulle.", seconds: 7);
            return nil
        }
        let t = await BoardLoan.read(.general(app)) {
            Toast.show("text.cursor", "L'app ne répond pas encore. Si rien n'est sélectionné, sélectionne d'abord un texte.")
        }
        // Sans réponse, le message est déjà affiché. Un second appui pendant la lecture n'en demande pas un autre.
        guard let t else { return nil }
        guard !blank(t) else { Toast.show("text.cursor", "Sélectionne d'abord un texte"); return nil }
        return checked(Spot(app: app, element: nil, text: t))
    }
    private static func blank(_ s: String) -> Bool { s.allSatisfy { $0.isWhitespace || $0 == "\u{fffc}" } }
    private static func checked(_ s: Spot) -> Spot? {
        guard s.text.utf16.count <= limit else { Toast.show("text.badge.xmark", "Sélection trop longue : 200 000 caractères au plus"); return nil }
        return s
    }

    /// Remplace la sélection si elle n'a pas changé entre-temps. Sinon, le texte est seulement copié.
    static func replace(_ s: Spot, _ new: String) {
        #if DEBUG
        if Unseen.on { return }
        #endif
        Task { @MainActor in
            if await direct(s, new) { Toast.show("checkmark", "Texte remplacé", seconds: 2); return }
            await paste(new, into: s.app, over: s.text)
        }
    }
    /// Par l'accessibilité. Certaines apps répondent « fait » sans rien changer : on relit pour en être sûr.
    @MainActor private static func direct(_ s: Spot, _ new: String) async -> Bool {
        guard let e = s.element, text(e) == s.text, AXUIElementSetAttributeValue(e, kAXSelectedTextAttribute as CFString, new as CFString) == .success
        else { return false }
        try? await Task.sleep(for: .milliseconds(80))
        if new != s.text, text(e) == s.text { return false }
        return (get(e, kAXValueAttribute) as? String).map { $0.contains(new) } ?? true
    }

    /// Colle un texte dans l'app, puis rend le presse-papiers. `over` : sélection attendue, relue avant de l'écraser.
    @MainActor static func paste(_ t: String, into app: NSRunningApplication?, over: String? = nil) async {
        #if DEBUG
        if Unseen.on { return }
        #endif
        func onlyCopy(_ why: String) { Clipboard.shared.copy(t); app?.activate(); Toast.show("doc.on.doc", why, seconds: 5) }
        guard let app, AXIsProcessTrusted(), Clipboard.allowed else { onlyCopy("Texte copié : colle-le avec ⌘V"); return }
        if !(await front(app)) { onlyCopy("L'app de départ n'est plus devant. Texte copié : colle-le avec ⌘V"); return }
        let done = await BoardLoan.paste(t, over: over, .general(app), pause: t.utf8.count > 50_000 ? 1.5 : 0.7) {
            onlyCopy("La sélection a changé. Résultat copié : colle-le avec ⌘V")
        }
        if done == .pasted { Toast.show("checkmark", "Résultat collé", seconds: 2) }
    }
    @MainActor private static func front(_ app: NSRunningApplication) async -> Bool {
        func ok() -> Bool { NSWorkspace.shared.frontmostApplication?.processIdentifier == app.processIdentifier }
        if ok() { try? await Task.sleep(for: .milliseconds(150)); return ok() }      // la fenêtre de Bulle finit de se fermer
        app.activate()
        for _ in 0..<20 { if ok() { try? await Task.sleep(for: .milliseconds(150)); return true }; try? await Task.sleep(for: .milliseconds(50)) }
        return false
    }
}
