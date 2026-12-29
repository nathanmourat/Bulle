import AppKit
import SwiftUI

// MARK: - Options : décrites une seule fois, la fenêtre de réglages et sa recherche s'en servent

struct Opt: Identifiable {
    enum Kind { case toggle, number(ClosedRange<Double>, Double, String), choice([String]), text(String), lines(String), color }
    let id: String, name: String, help: String
    let kind: Kind
    let standard: Any
    var then: () -> Void = {}
    /// Vrai si la valeur enregistrée a bien le type attendu.
    func accepts(_ v: Any) -> Bool {
        switch kind { case .toggle, .number, .choice: v is NSNumber; case .text, .lines, .color: v is String }
    }
}
struct OptGroup: Identifiable { let name: String; let symbol: String; let list: [Opt]; var id: String { name } }

func tog(_ id: String, _ name: String, _ help: String = "", _ on: Bool = false, then: @escaping () -> Void = {}) -> Opt { Opt(id: id, name: name, help: help, kind: .toggle, standard: on, then: then) }
func num(_ id: String, _ name: String, _ help: String = "", _ v: Double, _ r: ClosedRange<Double>, _ step: Double = 1, _ unit: String = "", then: @escaping () -> Void = {}) -> Opt {
    Opt(id: id, name: name, help: help, kind: .number(r, step, unit), standard: v, then: then)
}
func pick(_ id: String, _ name: String, _ help: String = "", _ list: [String], _ i: Int = 0, then: @escaping () -> Void = {}) -> Opt { Opt(id: id, name: name, help: help, kind: .choice(list), standard: i, then: then) }
func field(_ id: String, _ name: String, _ help: String = "", _ v: String = "", _ prompt: String = "", then: @escaping () -> Void = {}) -> Opt { Opt(id: id, name: name, help: help, kind: .text(prompt), standard: v, then: then) }
func rows(_ id: String, _ name: String, _ help: String, _ v: String = "", then: @escaping () -> Void = {}) -> Opt { Opt(id: id, name: name, help: help, kind: .lines(""), standard: v, then: then) }
func hue(_ id: String, _ name: String, _ help: String = "", _ c: RGB = RGB(), then: @escaping () -> Void = {}) -> Opt { Opt(id: id, name: name, help: help, kind: .color, standard: Opts.hex(c), then: then) }

final class Opts: ObservableObject {
    static let shared = Opts()
    static let groups: [OptGroup] = [dockOptions, lookOptions, folderOptions, placeOptions, previewOptions, menuOptions, searchOptions, scienceOptions, clipOptions, controlOptions, powerOptions, netOptions,
        bluetoothOptions, soundOptions, screenOptions, studyOptions, planOptions, taskOptions, safetyOptions, captureOptions, autoOptions, messageOptions, accessOptions, widgetOptions,
        workspaceOptions, assistantOptions, selectionOptions, pdfOptions, phoneOptions, energyOptions, oralOptions, devOptions, labOptions
    ]
    static let byID: [String: Opt] = Dictionary(groups.flatMap(\.list).map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
    private var values: [String: Any] = [:]
    /// Les réglages se lisent aussi hors du fil principal (réseau, fichiers) : sans verrou, deux lectures au même instant faisaient quitter l'app.
    private let lock = NSLock()

    func raw(_ id: String) -> Any {
        lock.lock(); defer { lock.unlock() }
        if let v = values[id] { return v }
        guard let o = Self.byID[id] else { assertionFailure("option inconnue : \(id)"); return false }
        let v = UserDefaults.standard.object(forKey: "o." + id) ?? o.standard
        values[id] = v
        return v
    }
    func set(_ id: String, _ v: Any) {
        objectWillChange.send()
        lock.withLock { values[id] = v }
        UserDefaults.standard.set(v, forKey: "o." + id)
        Self.byID[id]?.then()
    }
    func reset(_ id: String) {
        objectWillChange.send()
        lock.withLock { values[id] = nil }
        UserDefaults.standard.removeObject(forKey: "o." + id)
        Self.byID[id]?.then()
    }
    func isStandard(_ id: String) -> Bool { UserDefaults.standard.object(forKey: "o." + id) == nil }
    func forget() { lock.withLock { values = [:] }; objectWillChange.send() }

    static func hex(_ c: RGB) -> String { String(format: "%02X%02X%02X", Int((c.r * 255).rounded()), Int((c.g * 255).rounded()), Int((c.b * 255).rounded())) }
    static func rgb(_ s: String) -> RGB? {
        let h = s.trimmingCharacters(in: CharacterSet(charactersIn: "# "))
        guard h.count == 6, let n = Int(h, radix: 16) else { return nil }
        return RGB(r: Double(n >> 16) / 255, g: Double(n >> 8 & 255) / 255, b: Double(n & 255) / 255)
    }
}

func opt(_ id: String) -> Bool { let v = Opts.shared.raw(id); return v as? Bool ?? false }
func optN(_ id: String) -> Double { let v = Opts.shared.raw(id); return v as? Double ?? Double(v as? Int ?? 0) }
func optI(_ id: String) -> Int { let v = Opts.shared.raw(id); return v as? Int ?? Int(near: v as? Double ?? 0) }
func optS(_ id: String) -> String { Opts.shared.raw(id) as? String ?? "" }
/// Une valeur par ligne ; les lignes vides et celles qui commencent par # ne comptent pas.
func optL(_ id: String) -> [String] { optS(id).split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty && !$0.hasPrefix("#") } }
func optC(_ id: String) -> Color { (Opts.rgb(optS(id)) ?? RGB()).color }
func setOpt(_ id: String, _ v: Any) { Opts.shared.set(id, v) }
/// « a = b » par ligne.
func optPairs(_ id: String) -> [(String, String)] {
    optL(id).compactMap { l in
        guard let i = l.firstIndex(of: "=") else { return nil }
        return (l[..<i].trimmingCharacters(in: .whitespaces), l[l.index(after: i)...].trimmingCharacters(in: .whitespaces))
    }
}

// MARK: - Fichiers de données : un champ absent prend sa valeur d'origine, un élément abîmé est seul perdu

enum Loose {
    /// « 1e400 » se lit comme l'infini, et l'infini fait quitter l'app à l'écriture : on vérifie avant.
    static func pack(_ o: Any) -> Data? { JSONSerialization.isValidJSONObject(o) ? try? JSONSerialization.data(withJSONObject: o) : nil }
    private static func merge(_ base: Any, _ over: Any) -> Any {
        guard var b = base as? [String: Any], let o = over as? [String: Any] else { return over }
        for (k, v) in o { b[k] = b[k].map { merge($0, v) } ?? v }
        return b
    }
    static func list<T: Codable>(_ data: Data?, like t: T) -> [T] {
        guard let data, let raw = try? JSONSerialization.jsonObject(with: data) as? [Any], let base = try? JSONSerialization.jsonObject(with: JSONEncoder().encode(t)) else { return [] }
        return raw.compactMap { e in
            guard e is [String: Any], let d = pack(merge(base, e)), let v = try? JSONDecoder().decode(T.self, from: d) else { Journal.note("Données", "élément illisible ignoré"); return nil }
            return v
        }
    }
    static func one<T: Codable>(_ data: Data?, like t: T) -> T {
        guard let data, let e = try? JSONSerialization.jsonObject(with: data), let base = try? JSONSerialization.jsonObject(with: JSONEncoder().encode(t)),
              let d = pack(merge(base, e)) else { return t }
        return (try? JSONDecoder().decode(T.self, from: d)) ?? t
    }
}

/// Liste gardée dans un fichier JSON du dossier de Bulle.
class Stored<T: Codable & Equatable>: ObservableObject {
    private let file: URL
    private var pending: DispatchWorkItem?
    @Published var list: [T] { didSet { if list != oldValue { save() } } }
    init(_ name: String, like t: T, _ first: [T] = []) {
        file = Store.folder.appending(path: name + ".json")
        let d = try? Data(contentsOf: file)
        list = d == nil ? first : Loose.list(d, like: t)
    }
    /// Regroupe les écritures : une frappe rapide n'écrit pas le disque à chaque lettre.
    private func save() {
        pending?.cancel()
        let l = list, f = file, w = DispatchWorkItem { try? JSONEncoder().encode(l).write(to: f, options: .atomic) }
        pending = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: w)
        Flush.add(w)
    }
}
/// Ce qui reste à écrire quand Bulle se ferme.
enum Flush {
    private static var list: [DispatchWorkItem] = []
    static func add(_ w: DispatchWorkItem) { list.append(w); if list.count > 60 { list.removeFirst(30) } }
    static func now() { list.filter { !$0.isCancelled }.forEach { $0.perform() }; list = [] }
}

// MARK: - Journal lisible dans les réglages

final class Journal: ObservableObject {
    static let shared = Journal()
    struct Line: Identifiable { let id = UUID(); let at = Date(); let who: String; let what: String }
    @Published private(set) var lines: [Line] = []
    static func note(_ who: String, _ what: String) {
        DispatchQueue.main.async {
            shared.lines.insert(Line(who: who, what: what), at: 0)
            if shared.lines.count > 400 { shared.lines.removeLast(100) }
        }
    }
    static var text: String { shared.lines.map { "\($0.at.formatted(date: .numeric, time: .standard))  \($0.who) : \($0.what)" }.joined(separator: "\n") }
    func clear() { lines = [] }
}

// MARK: - Connexions : une seule porte de sortie, notée et coupable d'un clic

enum Web {
    static var blocked: Bool { opt("safety.offline") || opt("net.lean") && NetWatch.shared.expensive }
    static func data(_ url: URL, _ why: String, headers: [String: String] = [:], limit: Int = 40_000_000) async -> Data? {
        guard !blocked else { Journal.note("Réseau", "bloqué : \(url.host() ?? "?") (\(why))"); return nil }
        Journal.note("Réseau", "\(url.host() ?? "?") : \(why)")
        var r = URLRequest(url: url, timeoutInterval: 20)
        r.setValue("Bulle", forHTTPHeaderField: "User-Agent")
        headers.forEach { r.setValue($1, forHTTPHeaderField: $0) }
        guard let (d, resp) = try? await URLSession.shared.data(for: r), d.count <= limit, (resp as? HTTPURLResponse).map({ (200..<400).contains($0.statusCode) }) ?? true else { return nil }
        return d
    }
    static func json(_ url: URL, _ why: String, headers: [String: String] = [:]) async -> Any? { await data(url, why, headers: headers).flatMap { try? JSONSerialization.jsonObject(with: $0) } }
    static func text(_ url: URL, _ why: String, headers: [String: String] = [:]) async -> String? { await data(url, why, headers: headers).map { String(decoding: $0, as: UTF8.self) } }
    static func url(_ base: String, _ q: [String: String]) -> URL? {
        var u = URLComponents(string: base)
        u?.queryItems = q.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
        return u?.url
    }
}

// MARK: - Fenêtre flottante d'outil

/// Une seule fenêtre par titre. Verre de Bulle, déplaçable, fermée par Échap.
final class ToolWindow: NSPanel, NSWindowDelegate {
    private static var open: [String: ToolWindow] = [:]
    override var canBecomeKey: Bool { true }
    override func cancelOperation(_ sender: Any?) { close() }
    #if DEBUG
    /// Pendant les essais de clics, les fenêtres restent hors de l'écran et ne prennent pas le clavier.
    static var testing = false
    override var isKeyWindow: Bool { Self.testing || super.isKeyWindow }
    override func constrainFrameRect(_ r: NSRect, to screen: NSScreen?) -> NSRect { Self.testing ? r : super.constrainFrameRect(r, to: screen) }
    #endif
    private var ended: (() -> Void)?

    @discardableResult static func show<V: View>(_ title: String, _ size: CGSize = CGSize(width: 460, height: 520), onClose: (() -> Void)? = nil, @ViewBuilder _ content: () -> V) -> ToolWindow {
        #if DEBUG
        if Album.folder != nil { Album.add(title, size, content().padding(16).padding(.top, 14).foregroundStyle(.white).environment(\.colorScheme, .dark)); return ToolWindow() }
        #endif
        open[title]?.close()
        let w = ToolWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled, .closable, .resizable, .nonactivatingPanel, .fullSizeContentView, .utilityWindow], backing: .buffered, defer: false)
        w.title = tr(title)
        w.titlebarAppearsTransparent = true
        w.isReleasedWhenClosed = false
        w.isMovableByWindowBackground = true
        w.hidesOnDeactivate = false
        w.level = .floating
        w.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        w.isOpaque = false
        w.backgroundColor = .clear
        w.ended = onClose
        w.delegate = w
        if opt("safety.hideCapture") { w.sharingType = .none }
        let host = FirstMouseHostingView(rootView: ZStack { ToolBack(); content().padding(16).padding(.top, 14) }.foregroundStyle(Look.ink).environment(\.colorScheme, Look.light ? .light : .dark).ignoresSafeArea())
        host.sizingOptions = []
        w.contentView = host
        w.setContentSize(size)
        w.center()
        open[title] = w
        #if DEBUG
        // macOS ramène parfois la fenêtre à l'écran : invisible, elle ne doit ni voir passer ni prendre la souris de l'utilisateur.
        if testing {
            w.alphaValue = 0
            w.ignoresMouseEvents = true
            w.setFrameOrigin(CGPoint(x: -30_000, y: -30_000))
            w.orderBack(nil)
            return w
        }
        #endif
        w.makeKeyAndOrderFront(nil)
        return w
    }
    static func close(_ title: String) { open[title]?.close() }
    static func closeAll() { open.values.forEach { $0.close() } }
    func windowWillClose(_ notification: Notification) {
        ended?(); ended = nil
        Self.open = Self.open.filter { $0.value !== self }
        DispatchQueue.main.async { self.contentView = nil }
    }
}
private struct ToolBack: View {
    var body: some View { Color.clear.glassEffect(.regular.tint(Look.tint(Look.panel)), in: .rect(cornerRadius: 18, style: .continuous)) }
}

/// Texte simple dans une fenêtre, avec bouton Copier.
enum ToolText {
    static func show(_ title: String, _ text: String, mono: Bool = false, size: CGSize = CGSize(width: 460, height: 520)) {
        ToolWindow.show(title, size) {
            VStack(alignment: .leading, spacing: 10) {
                ScrollView { Text(text).font(.bulle(size: 13, design: mono ? .monospaced : .default)).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading) }
                Button(tr("Copier")) { Clipboard.shared.copy(text); Toast.show("doc.on.doc", "Copié", seconds: 1.5) }
            }
        }
    }
}

// MARK: - Petits outils partagés

enum Fmt {
    static func n(_ v: Double, _ digits: Int = 4) -> String { Calc.format(v, grouping: true, digits: digits) }
    static func bytes(_ b: Double) -> String { ByteCountFormatter.string(fromByteCount: Int64(Int(near: b)), countStyle: .file) }
    static func hm(_ minutes: Int) -> String { minutes >= 60 ? "\(minutes / 60) h \(String(format: "%02d", minutes % 60))" : "\(minutes) min" }
}
extension Double {
    /// Nombre français : « 3,5 » ou « 3.5 ».
    init?(fr s: String) {
        guard let v = Double(s.replacingOccurrences(of: ",", with: ".").replacingOccurrences(of: " ", with: "").replacingOccurrences(of: "\u{202f}", with: "").replacingOccurrences(of: "\u{a0}", with: "")), v.isFinite else { return nil }
        self = v
    }
}
extension Int {
    /// Un nombre infini, absent ou démesuré ferait quitter l'app avec Int(…) : ici il est ramené à ± 10¹⁵.
    init(near v: Double) { self = v.isNaN ? 0 : Int(Swift.max(-1e15, Swift.min(1e15, v))) }
}
/// Arrêt demandé par une fenêtre, lu par un travail en cours sur un autre fil.
final class StopFlag {
    private let lock = NSLock()
    private var on = false
    var up: Bool { lock.withLock { on } }
    func raise() { lock.withLock { on = true } }
}
extension Array { subscript(safe i: Int) -> Element? { indices.contains(i) ? self[i] : nil } }

enum AskMore {
    static func confirm(_ title: String, _ info: String = "", ok: String = "Continuer", danger: Bool = false) -> Bool {
        let a = NSAlert()
        a.messageText = tr(title)
        a.informativeText = tr(info)
        let b = a.addButton(withTitle: tr(ok))
        if danger { b.hasDestructiveAction = true; b.keyEquivalent = "" }
        a.addButton(withTitle: tr("Annuler")).keyEquivalent = "\u{1b}"
        NSApp.activate()
        return a.runModal() == .alertFirstButtonReturn
    }
    static func folder(_ message: String) -> URL? {
        let p = NSOpenPanel()
        p.canChooseDirectories = true; p.canChooseFiles = false; p.canCreateDirectories = true
        p.message = tr(message)
        NSApp.activate()
        return p.runModal() == .OK ? p.url : nil
    }
    static func files(_ message: String, many: Bool = true) -> [URL] {
        let p = NSOpenPanel()
        p.allowsMultipleSelection = many
        p.message = tr(message)
        NSApp.activate()
        return p.runModal() == .OK ? p.urls : []
    }
    static func save(_ name: String) -> URL? {
        let p = NSSavePanel()
        p.nameFieldStringValue = name
        NSApp.activate()
        return p.runModal() == .OK ? p.url : nil
    }
}
