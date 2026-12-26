import AppKit
import AVFoundation
import Carbon.HIToolbox
import Speech
import SwiftUI

let accessOptions = OptGroup(name: "Accessibilité et langue", symbol: "accessibility", list: [
    num("access.text", "Taille du texte", "Dock, panneaux, recherche et messages.", 100, 80...160, 5, "%", then: { Access.apply() }), tog("access.follow", "Suivre la taille de texte de macOS", then: { Access.apply() }),
    pick("access.font", "Police", "OpenDyslexic marche si tu l'as installée.", Access.fonts.map(\.0), then: { Access.apply() }), num("access.spacing", "Espace entre les lettres", "", 0, 0...3, 0.25, "pt", then: { Access.apply() }),
        tog("access.contrast", "Contraste élevé", "S'active aussi quand macOS augmente le contraste.", then: { Access.apply() }),
        pick("access.opaque", "Réduire la transparence", "", ["Comme macOS", "Toujours", "Jamais"], then: { Access.apply() }),
        tog("access.colors", "Couleurs adaptées au daltonisme", "Bleu et orange à la place du vert et du rouge.", then: { Access.apply() }),
        tog("access.shapes", "Signaler les états par une forme en plus de la couleur", then: { Access.apply() }),
        tog("access.outline", "Contour épais autour de l'élément choisi", then: { Access.apply() }),
    tog("access.big", "Zones cliquables plus grandes", then: { Access.apply() }), num("access.hover", "Allonger les délais de survol", "", 0, 0...3, 0.25, "s"), tog("access.single", "Un seul clic au lieu du double-clic"),
    tog("access.speak", "Lire à voix haute l'icône survolée"), tog("access.visual", "Signal visuel à la place de la vibration du trackpad"),
    tog("access.flashing", "Arrêter les images animées qui clignotent trop", "Plus de trois éclairs par seconde.", true), tog("access.still", "Figer toutes les animations", then: { Access.still() }),
        pick("access.lang", "Langue de Bulle", "Bulle se relance pour changer de langue. Tu peux corriger chaque traduction.", Access.languages.map(\.0), then: { Access.language() }),
        pick("access.locale", "Format des dates et des nombres", "", Access.locales.map(\.0), then: { Access.language() }),
    pick("access.week", "Premier jour de la semaine", "", ["Lundi", "Dimanche"]), pick("access.units", "Unités de la météo", "", ["Métriques", "Impériales"], then: { Weather.shared.reload() }),
    tog("access.simple", "Mode simplifié", "Cache les pages d'options et ne garde que l'essentiel."), tog("access.sheet", "Aide-mémoire en gardant ⌃⌥ enfoncées", then: { Sheet.update() }), tog("access.tip", "Conseil du jour"),
])

enum Access {
    static let fonts: [(String, String?)] = [("Celle de macOS", nil), ("Verdana", "Verdana"), ("Trebuchet MS", "Trebuchet MS"), ("Comic Sans MS", "Comic Sans MS"), ("OpenDyslexic", "OpenDyslexic")]
    static let languages: [(String, String?)] = [("Celle du Mac", nil), ("Français", "fr"), ("English", "en"), ("Español", "es"), ("Kréol rényoné", "rcf")]
    static let locales: [(String, String?)] = [
        ("Comme le Mac", nil), ("France : 31/12/2026, 1 234,5", "fr_FR"), ("Royaume-Uni : 31/12/2026, 1,234.5", "en_GB"), ("États-Unis : 12/31/2026, 1,234.5", "en_US"),
        ("Espagne : 31/12/2026, 1.234,5", "es_ES"), ("Suisse : 31.12.2026, 1’234.5", "de_CH")
    ]
    /// Lues à chaque texte dessiné : gardées en mémoire et refaites seulement quand un réglage change.
    private(set) static var scale: CGFloat = 1, font: String?, spacing: CGFloat = 0, contrast = false, opaque = false, blind = false, shapes = false, outline = false, big = false
    static func macScale(_ s: String?) -> Double { ["XXS": 0.85, "XS": 0.9, "S": 0.95, "XL": 1.1, "XXL": 1.2, "XXXL": 1.3, "AX1": 1.4, "AX2": 1.5, "AX3": 1.6, "AX4": 1.6, "AX5": 1.6][s ?? ""] ?? 1 }
    static func load() {
        let w = NSWorkspace.shared, mac = opt("access.follow") ? macScale((UserDefaults(suiteName: "com.apple.universalaccess")?.dictionary(forKey: "FontSizeCategory")?["global"] as? String)) : 1
        scale = min(1.8, optN("access.text") / 100 * mac); let f = fonts[safe: optI("access.font")]?.1; font = f.flatMap { NSFontManager.shared.availableFontFamilies.contains($0) ? $0 : nil }; spacing = optN("access.spacing")
        contrast = opt("access.contrast") || w.accessibilityDisplayShouldIncreaseContrast; opaque = [w.accessibilityDisplayShouldReduceTransparency, true, false][safe: optI("access.opaque")] ?? false
        blind = opt("access.colors") || w.accessibilityDisplayShouldDifferentiateWithoutColor; shapes = opt("access.shapes") || w.accessibilityDisplayShouldDifferentiateWithoutColor
        outline = opt("access.outline"); big = opt("access.big")
    }
    static func apply() {
        load(); if fonts[safe: optI("access.font")]?.1 != nil, font == nil { Toast.show("textformat", "Cette police n'est pas installée sur ce Mac") }; Style.reload()
        Prefs.shared.objectWillChange.send(); IslandModel.shared.objectWillChange.send()
    }
    static func start() {
        load(); Sheet.update()
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil, queue: .main) { _ in apply() }
        Hooks.everyMinute.append {
            let c = Calendar.current.dateComponents([.hour, .minute], from: Date())
            if opt("access.tip"), c.hour ?? 0 >= 9, Saver.idle < 60, UserDefaults.standard.string(forKey: "conseilVu") != Energy.stamp.string(from: Date()) {
                UserDefaults.standard.set(Energy.stamp.string(from: Date()), forKey: "conseilVu"); Tips.today()
            }
        }
    }
    static func still() { NotificationCenter.default.post(name: .init("bulle.batterie"), object: nil) }
    static func language() {
        let d = UserDefaults.standard; if let l = languages[safe: optI("access.lang")]?.1 { d.set([l, "fr"], forKey: "AppleLanguages") } else { d.removeObject(forKey: "AppleLanguages") }
        if let l = locales[safe: optI("access.locale")]?.1 { d.set(l, forKey: "AppleLocale") } else { d.removeObject(forKey: "AppleLocale") }
        Toast.show("globe", "Relance Bulle pour appliquer", seconds: 15, button: "Relancer") { Relaunch.quietly() }
    }
    private static let voice = AVSpeechSynthesizer()
    static func say(_ s: String) {
        guard !Countdown.silent else { return }; voice.stopSpeaking(at: .immediate); let u = AVSpeechUtterance(string: s)
        u.voice = AVSpeechSynthesisVoice(language: Bundle.main.preferredLocalizations.first.map { ["en": "en-US", "es": "es-ES"][$0] ?? "fr-FR" }); voice.speak(u)
    }
    /// Vibration, ou petit anneau autour du curseur pour qui ne la sent pas.
    static func tap() {
        if Prefs.shared.haptics { NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now) }
        guard opt("access.visual") else { return }
        let p = NSEvent.mouseLocation, v = Veil(CGRect(x: p.x - 24, y: p.y - 24, width: 48, height: 48), Circle().strokeBorder(Color.accentColor, lineWidth: 4)); v.orderFrontRegardless()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) { v.close() }
    }
    static func left(_ on: Bool) { setOpt("look.left", on); Style.reload(); Toast.show("hand.raised", on ? "Batterie, heure et réglages passent à gauche du dock" : "Disposition d'origine", seconds: 3) }
    /// Lettres d'un seul côté du clavier, après le raccourci en deux temps.
    static func oneHand(_ left: Bool) {
        let k = (left ? ["Q", "S", "D", "F", "W", "X", "C", "V"] : ["J", "K", "L", "M", "U", "I", "O", "P"]),
            d = ["Ouvrir la recherche", "Centre de contrôle", "Notes", "Capturer une zone", "zone:gauche", "zone:droite", "zone:plein", "Semaine"].filter { Deed.known($0) }
        setOpt("auto.leaderKeys", zip(k, d).map { "\($0) = \($1)" }.joined(separator: "\n")); setOpt("auto.leader", left ? "⌃⌥A" : "⌃⌥L"); Leader.register()
        Toast.show("keyboard", "Raccourci \(optS("auto.leader")), puis une lettre \(left ? "de gauche" : "de droite")", seconds: 5)
    }
}
extension Font {
    /// Toutes les tailles de texte de Bulle passent ici : taille, police et accessibilité suivent les réglages.
    static func bulle(size: CGFloat, weight: Font.Weight = .regular, design: Font.Design = .default) -> Font {
        let s = size * Access.scale; if let f = Access.font, design == .default { return .custom(f, fixedSize: s).weight(weight) }; return .system(size: s, weight: weight, design: design)
    }
}
extension ShapeStyle where Self == Color {
    static var good: Color { Access.blind ? Color(red: 0, green: 0.45, blue: 0.85) : .green }
    static var bad: Color { Access.blind ? Color(red: 0.9, green: 0.45, blue: 0) : .red }
}

/// Images animées dangereuses pour les personnes épileptiques : au plus trois éclairs par seconde (règle WCAG 2.3.1).
enum Flashing {
    static func light(_ i: CGImage) -> Double {
        var p: [UInt8] = [0, 0, 0, 0]
        guard let c = CGContext(data: &p, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return 0 }; c.interpolationQuality = .medium; c.draw(i, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        return (0.2126 * Double(p[0]) + 0.7152 * Double(p[1]) + 0.0722 * Double(p[2])) / 255
    }
    static func risky(_ l: [Double], _ delays: [Double]) -> Bool {
        guard l.count > 2, l.count == delays.count else { return false }; var turns: [Double] = [], t = 0.0, dir = 0, ref = l[0]
        for i in 1..<l.count { t += delays[i - 1]; let d = l[i] - ref; if abs(d) >= 0.1 { let s = d > 0 ? 1 : -1; if s != dir { turns.append(t); dir = s }; ref = l[i] } else if (d > 0) == (dir > 0) { ref = l[i] } }
        return turns.indices.contains { i in turns[i...].prefix { $0 < turns[i] + 1 }.count > 6 }          // un éclair : deux changements opposés
    }
}

// MARK: - Commande vocale

/// Écoute quelques secondes, sur ce Mac seulement. Un nom approchant est toujours confirmé.
final class Voice {
    static let shared = Voice()
    private var engine: AVAudioEngine?, task: SFSpeechRecognitionTask?, request: SFSpeechAudioBufferRecognitionRequest?, heard = ""
    static func match(_ s: String, _ names: [String]) -> (name: String, exact: Bool)? {
        let q = LauncherModel.fold(s).replacingOccurrences(of: "bulle ", with: "").trimmingCharacters(in: .whitespacesAndNewlines); guard q.count > 2 else { return nil }
        func clean(_ n: String) -> String { LauncherModel.fold(n).replacingOccurrences(of: "…", with: "").trimmingCharacters(in: .whitespaces) }
        if let n = names.first(where: { clean($0) == q }) { return (n, true) }; let w = Set(q.split(separator: " "))
        let best = names.map { n in let v = Set(clean(n).split(separator: " ")); return (n, Double(v.intersection(w).count) / Double(max(1, v.union(w).count))) }.max { $0.1 < $1.1 }; return best.flatMap { $0.1 >= 0.5 ? ($0.0, false) : nil }
    }
    func listen() {
        guard engine == nil else { stop(); return }
        SFSpeechRecognizer.requestAuthorization { a in
            AVCaptureDevice.requestAccess(for: .audio) { ok in
                DispatchQueue.main.async {
                    guard a == .authorized, ok else { Toast.show("mic.slash", "Autorise le micro et la reconnaissance vocale pour Bulle"); return }; self.begin()
                }
            }
        }
    }
    private func begin() {
        guard let r = SFSpeechRecognizer(locale: Locale(identifier: "fr_FR")), r.supportsOnDeviceRecognition else { Toast.show("mic.slash", "La reconnaissance vocale sur le Mac n'est pas disponible : active la dictée en français"); return }
        let e = AVAudioEngine(), q = SFSpeechAudioBufferRecognitionRequest(); q.requiresOnDeviceRecognition = true; q.shouldReportPartialResults = true
        q.contextualStrings = Command.all.prefix(300).map(\.name); let n = e.inputNode; heard = ""
        n.installTap(onBus: 0, bufferSize: 1024, format: n.outputFormat(forBus: 0)) { b, _ in q.append(b) }; e.prepare(); guard (try? e.start()) != nil else { n.removeTap(onBus: 0); Toast.show("mic.slash", "Micro indisponible"); return }
        engine = e; request = q; Toast.show("mic.fill", "Je t'écoute…", seconds: 8, button: "Arrêter") { self.stop() }
        task = r.recognitionTask(with: q) { x, _ in
            if let s = x?.bestTranscription.formattedString {
                DispatchQueue.main.async {
                    guard self.engine != nil else { return }; self.heard = s; Toast.show("mic.fill", s, seconds: 5); self.quiet?.cancel(); let w = DispatchWorkItem { self.stop() }; self.quiet = w
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.4, execute: w)
                }
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 8) { if self.engine === e { self.stop() } }
    }
    private var quiet: DispatchWorkItem?
    private func stop() {
        guard let e = engine else { return }; e.inputNode.removeTap(onBus: 0); e.stop(); request?.endAudio(); task?.cancel(); engine = nil; task = nil; request = nil; quiet?.cancel()
        guard let m = Self.match(heard, Command.all.map(\.name)) else { Toast.show("mic", heard.isEmpty ? "Je n'ai rien entendu" : "Aucune commande ne ressemble à « \(heard) »"); return }
        if m.exact { Deed.run(m.name) } else { Toast.show("mic", "« \(m.name) » ?", seconds: 10, button: "Oui") { Deed.run(m.name) } }
    }
}

// MARK: - Aide

enum Sheet {
    private static var monitors: [Any] = [], wait: DispatchWorkItem?, panel: Veil?
    static func update() {
        monitors.forEach(NSEvent.removeMonitor); monitors = []; hide(); guard opt("access.sheet") else { return }
        let f: (NSEvent) -> Void = { e in
            let on = e.type == .flagsChanged && e.modifierFlags.intersection([.control, .option, .command, .shift]) == [.control, .option]; wait?.cancel()
            if on { let w = DispatchWorkItem { show() }; wait = w; DispatchQueue.main.asyncAfter(deadline: .now() + 1, execute: w) } else { hide() }
        }
        monitors = [NSEvent.addGlobalMonitorForEvents(matching: [.flagsChanged, .keyDown], handler: f), NSEvent.addLocalMonitorForEvents(matching: [.flagsChanged, .keyDown]) { f($0); return $0 }].compactMap { $0 }
    }
    static var lines: [(String, String)] {
        Action.allCases.filter { $0.shortcut.key >= 0 }.map { ($0.shortcut.label, tr($0.name)) } + CustomKeys.shared.list.filter { $0.key >= 0 }.map { ($0.shortcut.label, Deed.describe($0.deed)) }
            + [optS("auto.leader"), optS("auto.radial")].enumerated().filter { !$0.1.isEmpty }.map { ($0.1, tr($0.0 == 0 ? "Raccourci en deux temps" : "Menu circulaire")) }
    }
    static func hide() { panel?.close(); panel = nil }
    static func show() {
        hide(); guard let s = NSScreen.main?.frame else { return }; let l = lines, n = (l.count + 1) / 2, h = min(s.height - 160, Double(n) * 25 + 80)
        let v = Veil(
            CGRect(x: s.midX - 380, y: s.midY - h / 2, width: 760, height: h),
            VStack(alignment: .leading, spacing: 12) {
                Text(tr("Raccourcis de Bulle")).font(.title3.bold())
                HStack(alignment: .top, spacing: 20) {
                    ForEach([Array(l.prefix(n)), Array(l.dropFirst(n))], id: \.first?.0) { c in
                        VStack(alignment: .leading, spacing: 5) {
                            ForEach(c, id: \.0) { k, t in
                                HStack {
                                    Text(k).font(.body.monospaced().bold()).frame(width: 90, alignment: .trailing); Text(t).lineLimit(1)
                                }
                            }
                        }.frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }.padding(20).background(.black.opacity(0.85), in: .rect(cornerRadius: 20)).foregroundStyle(.white))
        v.orderFrontRegardless(); panel = v
    }
}
enum Tips {
    static let all = [
        "Clic droit sur une icône du dock : toutes ses actions, dont « Forcer à quitter ».", "Dans la recherche, tape un calcul ou une conversion : « 12 kWh en MJ ».",
        "Tape « > » dans la recherche pour lancer une commande du terminal.", "Garde une icône du dock enfoncée pour la déplacer.", "Clic droit sur un widget : forme, filtre, rotation, horaire.",
        "Un minuteur s'écrit en toutes lettres dans la recherche : « 12 min pâtes ».", "Le presse-papiers garde tes copies : cherche dedans avec son raccourci.",
        "Clic droit sur un message de Bulle : le copier, le reporter ou cacher ce type.", "Un profil peut changer tout seul selon le Wi-Fi, l'heure ou l'écran branché.",
        "« Copier le texte d'une zone de l'écran » lit même les images et les vidéos en pause.", "Les réglages ont leur propre recherche, en haut à gauche.",
        "« bulle --fini commande » dans le terminal te prévient quand elle se termine.", "Une page des études calcule la note qu'il te faut pour ta moyenne.",
        "Tu peux corriger n'importe quel texte de Bulle avec « Modifier les textes »."
    ]
    static func today() { Toast.show("lightbulb", all[(Calendar.current.dayOfYear(Date())) % all.count], seconds: 12) }
}
private extension Calendar { func dayOfYear(_ d: Date) -> Int { ordinality(of: .day, in: .year, for: d) ?? 0 } }
struct Tour: View {
    static let steps: [(String, String, String, String)] = [
        ("dock.rectangle", "Le dock", "Tes apps, tes dossiers, l'heure et la batterie. Clic droit sur une icône pour tout ce qu'elle sait faire.", ""),
        ("magnifyingglass", "La recherche", "Apps, fichiers, calculs, conversions, commandes : tout part de là.", "Ouvrir la recherche"),
        ("switch.2", "Le centre de contrôle", "Wi-Fi, Bluetooth, son, batterie, écrans, agenda et notes.", "Centre de contrôle"),
        ("filemenu.and.selection", "Les menus de l'app", "Fichier, Édition et les autres menus s'ouvrent depuis le dock.", ""),
        ("photo.stack", "Les widgets", "Images, GIF, météo, calculs solaires, à poser sur le bureau.", ""),
        ("rectangle.stack", "Les profils", "Un dock pour les cours, un autre pour la maison. Ils changent seuls si tu veux.", ""),
        ("gearshape", "Les réglages", "Tout ce qui change le comportement du Mac est éteint au départ. Allume seulement ce qui te sert.", "")
    ]
    @StateObject private var i = Box(0)
    var body: some View { let s = Self.steps[i.v]; VStack(spacing: 16) {
            Image(systemName: s.0).font(.system(size: 46)).foregroundStyle(.tint).frame(height: 60); Text(tr(s.1)).font(.title2.bold())
            Text(tr(s.2)).multilineTextAlignment(.center).frame(maxWidth: 380); if !s.3.isEmpty { Button(tr("Essayer")) { Deed.run(s.3) } }; Spacer()
            HStack {
                Button(tr("Précédent")) { i.v -= 1 }.disabled(i.v == 0); Spacer(); Text("\(i.v + 1) / \(Self.steps.count)").foregroundStyle(.secondary); Spacer()
                Button(tr(i.v == Self.steps.count - 1 ? "Terminer" : "Suivant")) { if i.v < Self.steps.count - 1 { i.v += 1 } else { ToolWindow.close("Visite guidée") } }.keyboardShortcut(
                    .defaultAction)
            }
    }.padding(24) }
    static func show() { ToolWindow.show("Visite guidée", CGSize(width: 480, height: 330)) { Tour() } }
}
var accessCommands: [Command] {
    [cmd("Ouvrir la recherche", "magnifyingglass", "lanceur spotlight") { delegate.perform(Action.search) }, cmd("Centre de contrôle", "switch.2", "reglages rapides") { delegate.perform(Action.control) },
        cmd("Visite guidée de Bulle", "map", "aide decouvrir tour") { Tour.show() }, cmd("Conseil de Bulle", "lightbulb", "astuce") { Tips.today() },
        cmd("Aide-mémoire des raccourcis", "keyboard", "clavier liste") {
            Sheet.show(); DispatchQueue.main.asyncAfter(deadline: .now() + 8) { Sheet.hide() }
        },
        cmd("Modifier les textes de Bulle", "character.book.closed", "traduction langue") { Lang.edit() }, cmd("Commande vocale", "mic", "parler dire ecouter") { Voice.shared.listen() },
        cmd("Figer ou reprendre les animations", "pause.circle", "mouvement gif arreter") {
            setOpt("access.still", !opt("access.still")); Toast.show("pause.circle", opt("access.still") ? "Animations figées" : "Animations reprises", seconds: 2)
        },
        cmd("Disposition pour gaucher", "hand.raised", "gauche main") { Access.left(true) }, cmd("Disposition pour droitier", "hand.raised", "droite main") { Access.left(false) },
        cmd("Raccourcis de la main gauche seulement", "keyboard", "une main") { Access.oneHand(true) }, cmd("Raccourcis de la main droite seulement", "keyboard", "une main") { Access.oneHand(false) }
    ]
}
