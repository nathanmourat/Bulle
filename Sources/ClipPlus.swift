import AppKit
import CoreImage.CIFilterBuiltins
import CryptoKit
import SwiftUI
import Vision

private let redo: () -> Void = { Clipboard.shared.trim() }
let clipOptions = OptGroup(name: "Presse-papiers", symbol: "doc.on.clipboard", list: [
    num("clip.count", "Copies gardées", "", 50, 10...300, 10, then: redo),
    num("clip.days", "Durée de conservation", "0 : tant que Bulle est ouverte.", 0, 0...60, 1, "jours", then: redo),
    tog("clip.keep", "Garder l'historique après un redémarrage", "Écrit chiffré sur ce Mac. La clé est dans ton trousseau.", then: { Clipboard.shared.persist() }),
    rows("clip.never", "Ne jamais retenir ces apps", "Un nom d'app par ligne. Les gestionnaires de mots de passe sont déjà ignorés.", ""),
    tog("clip.clean", "Retirer le suivi des adresses copiées", "utm_source, fbclid, gclid… sont ôtés de l'historique de Bulle."),
    tog("clip.share", "Partager les copies de texte avec un autre Mac", "Même réseau, chiffré avec un code. Règle-le dans « Relier les copies de deux Mac ».", then: { Twin.shared.update() }),
    tog("clip.shareLive", "Une copie de l'autre Mac est prête à coller", "Sinon elle va seulement dans l'historique."),
    tog("clip.toast", "Confirmer chaque copie, discrètement"),
    tog("clip.titles", "Titre des pages pour les liens copiés", "Bulle ouvre alors chaque adresse copiée pour lire son titre."),
    tog("clip.abbr", "Remplacer les abréviations pendant la frappe", "Bulle lit alors les touches pour reconnaître tes abréviations. Rien n'est enregistré. Les champs de mot de passe restent invisibles pour elle.", then: { Abbrev.sync() }),
])

// MARK: - Reconnaître ce qui est copié

enum ClipKind: String, CaseIterable, Identifiable {
    case text = "Textes", link = "Liens", image = "Images", file = "Fichiers", code = "Code", color = "Couleurs", table = "Tableaux", latex = "Formules", phone = "Numéros", place = "Adresses", date = "Dates"
    var id: String { rawValue }
    static let chips: [ClipKind] = [.text, .link, .image, .file, .code, .table]
    private static let seek = try? NSDataDetector(types: NSTextCheckingResult.CheckingType([.link, .phoneNumber, .address, .date]).rawValue)

    static func of(_ c: Clip) -> ClipKind { switch c.content { case .image: .image; case .files: .file; case .text(let t): of(t) } }
    static func of(_ raw: String) -> ClipKind {
        let t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.count < 40, Colors.find(t) != nil, t.contains("#") || t.lowercased().hasPrefix("rgb") { return .color }
        if MathML.looksLike(t) { return .latex }
        if table(t) != nil { return .table }
        if t.count < 400, let m = seek?.firstMatch(in: t, range: NSRange(t.startIndex..., in: t)), Double(m.range.length) >= Double((t as NSString).length) * 0.6 {
            switch m.resultType { case .link: if m.url?.scheme != "mailto" { return .link }; case .phoneNumber: return .phone; case .address: return .place; case .date: return .date; default: break }
        }
        return code(t) ? .code : .text
    }
    static func code(_ t: String) -> Bool {
        let l = t.split(separator: "\n"); guard l.count > 1 else { return false }
        let hits = l.filter { x in
            let s = x.trimmingCharacters(in: .whitespaces)
            return s.hasSuffix("{") || s.hasSuffix(";") || s.hasSuffix("}") || s.hasSuffix(":") && x.contains("(") || s.hasPrefix("import ") || s.hasPrefix("#include") || s.hasPrefix("//")
                || s.hasPrefix("def ") || s.hasPrefix("return ") || s.contains(/^[A-Za-z_][\w.]*\s*=\s*\S/)
        }
        return Double(hits.count) / Double(l.count) > 0.3
    }
    /// Lignes de même largeur séparées par des tabulations : un tableau copié depuis un tableur.
    static func table(_ t: String) -> [[String]]? {
        let l = t.split(separator: "\n", omittingEmptySubsequences: true).map { $0.split(separator: "\t", omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) } }
        guard l.count > 1, let n = l.first?.count, n > 1, l.allSatisfy({ $0.count == n }) else { return nil }
        return l
    }
    static func date(_ t: String) -> (Date, Int)? { seek?.firstMatch(in: t, range: NSRange(t.startIndex..., in: t)).flatMap { m in m.date.map { ($0, m.duration > 0 ? Int(m.duration / 60) : 60) } } }
}

enum TextTools {
    static func csv(_ t: [[String]], _ sep: String = ";") -> String {
        t.map { $0.map { c in c.contains(sep) || c.contains("\"") || c.contains("\n") ? "\"" + c.replacingOccurrences(of: "\"", with: "\"\"") + "\"" : c }.joined(separator: sep) }.joined(
            separator: "\n")
    }
    /// Recolle les lignes coupées d'un PDF, sans toucher aux vrais paragraphes ni aux listes.
    static func unwrap(_ t: String) -> String {
        t.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n\n").map { p in
            var out = ""
            for l in p.split(separator: "\n").map({ $0.trimmingCharacters(in: .whitespaces) }) where !l.isEmpty {
                if out.isEmpty { out = l } else if l.contains(/^([-•–*]|\d+[.)])\s/) { out += "\n" + l }
                else if out.hasSuffix("-"), l.first?.isLowercase == true { out = out.dropLast() + l } else { out += " " + l }
            }
            return out
        }.joined(separator: "\n\n")
    }
    static func untrack(_ s: String) -> String {
        guard var u = URLComponents(string: s.trimmingCharacters(in: .whitespacesAndNewlines)), u.scheme?.hasPrefix("http") == true, let q = u.queryItems else { return s }
        let bad: Set<String> = ["fbclid", "gclid", "dclid", "msclkid", "igshid", "igsh", "mc_cid", "mc_eid", "yclid", "_hsenc", "_hsmi", "ref_src", "vero_id", "ttclid", "twclid", "wbraid", "gbraid", "si"]
        let l = q.filter { !$0.name.lowercased().hasPrefix("utm_") && !(bad.contains($0.name.lowercased()) && ($0.name != "si" || u.host?.contains("youtu") == true || u.host?.contains("spotify") == true)) }
        guard l.count != q.count else { return s }
        u.queryItems = l.isEmpty ? nil : l
        return u.string ?? s
    }
    static func title(_ s: String) -> String {
        let small: Set<String> = ["de", "du", "des", "le", "la", "les", "un", "une", "et", "ou", "à", "au", "aux", "en", "dans", "sur", "par", "pour"]
        return s.lowercased().split(separator: " ", omittingEmptySubsequences: false).enumerated().map { i, w in i > 0 && small.contains(String(w)) ? String(w) : w.prefix(1).uppercased() + w.dropFirst() }.joined(separator: " ")
    }
    static func count(_ t: String) -> String {
        let w = t.split { $0.isWhitespace || $0.isNewline }.count
        return "\(w) mots, \(t.count) caractères, \(t.filter { !$0.isWhitespace }.count) sans les espaces, \(t.split(separator: "\n").count) lignes, environ \(max(1, Int((Double(w) / 230).rounded()))) min de lecture"
    }
    /// Lignes communes, ajoutées et retirées.
    static func diff(_ a: String, _ b: String) -> [(Character, String)] {
        let x = a.components(separatedBy: "\n"), y = b.components(separatedBy: "\n"), d = y.difference(from: x)
        var gone = Set<Int>(), new = Set<Int>()
        for c in d { switch c { case .remove(let o, _, _): gone.insert(o); case .insert(let o, _, _): new.insert(o) } }
        var out: [(Character, String)] = [], i = 0, j = 0
        while i < x.count || j < y.count {
            if i < x.count, gone.contains(i) { out.append(("-", x[i])); i += 1 } else if j < y.count, new.contains(j) { out.append(("+", y[j])); j += 1 } else { if j < y.count { out.append((" ", y[j])) }; i += 1; j += 1 }
        }
        return out
    }
}

enum QR {
    static func image(_ t: String) -> NSImage? {
        let f = CIFilter.qrCodeGenerator(); f.message = Data(t.utf8); f.correctionLevel = "M"
        guard t.utf8.count < 2300, let o = f.outputImage?.transformed(by: CGAffineTransform(scaleX: 12, y: 12)), let c = CIContext().createCGImage(o, from: o.extent) else { return nil }
        return NSImage(cgImage: c, size: o.extent.size)
    }
    static func show(_ t: String) {
        guard let i = image(t) else { Toast.show("qrcode", "Texte trop long pour un code QR"); return }
        ToolWindow.show("Code QR", CGSize(width: 340, height: 400)) {
            VStack {
                Image(nsImage: i).interpolation(.none).resizable().scaledToFit().padding(10).background(.white, in: .rect(cornerRadius: 12)); Text(t).font(.caption).lineLimit(2)
                Button("Copier l'image") { Clipboard.shared.copyImage(i) }
            }
        }
    }
    static func read(_ image: CGImage) -> [String] { let r = VNDetectBarcodesRequest(); try? VNImageRequestHandler(cgImage: image).perform([r]); return (r.results ?? []).compactMap(\.payloadStringValue) }
    static func scan() {
        ScreenText.grab { image in
            DispatchQueue.global(qos: .userInitiated).async {
                let l = read(image)
                DispatchQueue.main.async {
                    guard let t = l.first else { Toast.show("qrcode.viewfinder", "Aucun code trouvé dans la zone"); return }
                    Clipboard.shared.copy(l.joined(separator: "\n"))
                    // Jamais ouvert tout seul : un code QR peut mener n'importe où.
                    if let u = URL(string: t), ["http", "https"].contains(u.scheme) {
                        Toast.show("qrcode", t, seconds: 8, button: "Ouvrir") { NSWorkspace.shared.open(u) }
                    } else {
                        Toast.show("qrcode", "Copié : \(t.prefix(120))", seconds: 5)
                    }
                }
            }
        }
    }
}

// MARK: - Actions sur une copie

enum ClipActions {
    private static func put(_ t: String, _ say: String = "Copié") { Clipboard.shared.copy(t); Toast.show("doc.on.doc", say, seconds: 2) }
    static func fill(_ m: Pop, _ c: Clip) {
        let marked = LauncherModel.shared.visible.filter { LauncherModel.shared.marked.contains($0.id) }.compactMap(\.clip)
        if marked.count > 1 {
            let t = marked.compactMap(\.text)
            m.sub("Fusionner les \(t.count) copies") { s in
                for (n, j) in [("Une par ligne", "\n"), ("Avec un espace", " "), ("Avec une virgule", ", "), ("Paragraphes", "\n\n")] {
                    s.add(n) {
                        put(t.joined(separator: j)); LauncherModel.shared.marked = []
                    }
                }
            }
            if t.count == 2 { m.add("Comparer les deux", symbol: "rectangle.split.2x1") { compare(t[1], t[0]) } }
            m.line()
        }
        switch c.content {
        case .text(let t):
            m.add("Modifier avant de coller…", symbol: "pencil") { edit(t) }
            m.sub("Transformer") { s in
                for (n, f) in [
                    ("MAJUSCULES", { $0.uppercased() }), ("minuscules", { $0.lowercased() }), ("Casse De Titre", TextTools.title), ("Retirer les retours à la ligne", TextTools.unwrap),
                    ("Une seule ligne", { $0.split(whereSeparator: \.isWhitespace).joined(separator: " ") })
                ] as [(String, (String) -> String)] { s.add(n) { put(f(t)) } }
            }
            switch ClipKind.of(t) {
            case .link:
                let u = TextTools.untrack(t)
                m.add("Ouvrir le lien", symbol: "safari") { if let x = URL(string: u), ["http", "https"].contains(x.scheme) { NSWorkspace.shared.open(x) } }
                if u != t { m.add("Copier sans le suivi", symbol: "eye.slash") { put(u) } }
            case .phone: m.add("Appeler", symbol: "phone") { if let x = URL(string: "tel:" + t.filter { $0.isNumber || $0 == "+" }) { NSWorkspace.shared.open(x) } }
            case .place: m.add("Voir dans Plans", symbol: "map") { SearchMore.site("https://maps.apple.com/?q=", t) }
            case .table: if let x = ClipKind.table(t) { m.add("Copier en CSV", symbol: "tablecells") { put(TextTools.csv(x)) } }
            case .latex: m.add("Afficher la formule", symbol: "function") { MathML.show(t) }
            case .color: if let x = Colors.find(t) { m.add("Copier en rgb()", symbol: "paintpalette") { put("rgb(\(Int(x.rgb.r * 255)), \(Int(x.rgb.g * 255)), \(Int(x.rgb.b * 255)))") } }
            default: break
            }
            if let d = ClipKind.date(t) {
                m.add("Créer un événement le \(d.0.formatted(date: .abbreviated, time: .shortened))…", symbol: "calendar.badge.plus") {
                    if let n = Ask.text("Titre de l'événement", d.0.formatted(date: .complete, time: .shortened), c.title) { Agenda.shared.create(n, d.0, minutes: d.1) }
                }
            }
            m.add("Traduire", symbol: "character.bubble") {
                Task { @MainActor in
                    if let r = await Translate.run(t) {
                        put(r); ToolText.show("Traduction", r)
                    } else {
                        Toast.show("character.bubble", "Télécharge d'abord les langues dans Réglages > Général > Langue et région", seconds: 6)
                    }
                }
            }
            Assistant.menu(m, text: t)
            m.add("Code QR", symbol: "qrcode") { QR.show(t) }
            m.add("Compter les mots", symbol: "number") { Toast.show("number", TextTools.count(t), seconds: 7) }
            m.add("Ranger dans mes textes…", symbol: "tray") { Snippets.add(t) }
        case .image(let d):
            guard let i = NSImage(data: d) else { return }
            m.add("Lire le texte", symbol: "text.viewfinder") { if let g = i.cgImage(forProposedRect: nil, context: nil, hints: nil) { ScreenText.read(g) } }
            m.add("Enregistrer dans…", symbol: "square.and.arrow.down") {
                if let f = AskMore.folder("Où enregistrer l'image ?") {
                    let u = FileOps.free(f, "Image copiée.png"); Toast.show((try? d.write(to: u)) == nil ? "xmark.octagon" : "checkmark", u.lastPathComponent, seconds: 3)
                }
            }
            m.sub("Redimensionner") { s in for k in [75, 50, 25] { s.add("\(k) %") { if let r = resize(d, Double(k) / 100) { Clipboard.shared.copy(.image(r)); Toast.show("checkmark", "Image réduite, prête à coller", seconds: 2) } } } }
        case .files(let u): FileActions.fill(m, u)
        }
        m.add("Envoyer par AirDrop", symbol: "dot.radiowaves.left.and.right") {
            NSSharingService(named: .sendViaAirDrop)?.perform(
                withItems: {
                    switch c.content {
                    case .text(let t): [URL(string: t).flatMap { $0.scheme?.hasPrefix("http") == true ? $0 : nil } as Any? ?? t]
                    case .image(let d): [NSImage(data: d) as Any]
                    case .files(let u): u
                    }
                }())
        }
        m.add("Retirer de l'historique", symbol: "minus.circle") { Clipboard.shared.remove(c); LauncherModel.shared.search() }
    }
    static func resize(_ d: Data, _ k: Double) -> Data? {
        guard let s = NSBitmapImageRep(data: d)?.cgImage else { return nil }
        let w = max(1, Int(Double(s.width) * k)), h = max(1, Int(Double(s.height) * k))
        guard let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        c.interpolationQuality = .high; c.draw(s, in: CGRect(x: 0, y: 0, width: w, height: h))
        return c.makeImage().flatMap { NSBitmapImageRep(cgImage: $0).representation(using: .png, properties: [:]) }
    }
    static func edit(_ t: String) { ToolWindow.show("Modifier la copie", CGSize(width: 520, height: 380)) { ClipEditor(text: Box(t)) } }
    static func compare(_ a: String, _ b: String) {
        let d = TextTools.diff(a, b)
        ToolWindow.show("Comparer deux copies", CGSize(width: 680, height: 480)) {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 1) {
                    ForEach(Array(d.enumerated()), id: \.offset) { _, l in
                        Text(String(l.0) + " " + l.1).font(.bulle(size: 12, design: .monospaced)).frame(maxWidth: .infinity, alignment: .leading).background(
                            l.0 == "+" ? Color.good.opacity(0.22) : l.0 == "-" ? Color.bad.opacity(0.22) : .clear)
                    }
                }.textSelection(.enabled)
            }
        }
    }
    static func provider(_ e: Entry) -> NSItemProvider {
        switch e.clip?.content {
        case .text(let t)?: NSItemProvider(object: t as NSString)
        case .image(let d)?: NSImage(data: d).map { NSItemProvider(object: $0) } ?? NSItemProvider()
        case .files(let u)?: u.first.map { NSItemProvider(object: $0 as NSURL) } ?? NSItemProvider()
        case nil: e.kind == .file || e.kind == .app ? NSItemProvider(object: URL(fileURLWithPath: e.id) as NSURL) : NSItemProvider(object: (e.value.nilIfEmpty ?? e.name) as NSString) }
    }
}
private struct ClipEditor: View {
    @StateObject var text: Box<String>
    init(text: Box<String>) { _text = StateObject(wrappedValue: text) }
    var body: some View {
        VStack(alignment: .leading) {
            TextEditor(text: $text.v).font(.bulle(size: 13))
            HStack {
                Text(TextTools.count(text.v)).font(.caption).foregroundStyle(.secondary); Spacer()
                Button("Copier") {
                    Clipboard.shared.copy(text.v); ToolWindow.close("Modifier la copie")
                }
                Button("Coller") {
                    let t = text.v; ToolWindow.close("Modifier la copie"); Clipboard.shared.paste(.text(t))
                }.keyboardShortcut(.return, modifiers: .command)
            }
        }
    }
}

// MARK: - Pile de copies

final class ClipPile: ObservableObject {
    static let shared = ClipPile()
    @Published private(set) var on = false
    private(set) var list: [Clip.Content] = []
    func toggle() { on.toggle(); if on { list = [] }; Toast.show("square.stack", on ? "Pile ouverte : chaque copie s'ajoute. « Coller la suivante » les rend dans l'ordre." : "\(list.count) copies dans la pile", seconds: 4) }
    func add(_ c: Clip.Content) { if on { list.append(c); Toast.show("square.stack", "\(list.count) dans la pile", seconds: 1.5) } }
    func next() { on = false; guard !list.isEmpty else { Toast.show("square.stack", "La pile est vide"); return }; Clipboard.shared.paste(list.removeFirst()) }
}

// MARK: - Textes rangés, modèles, abréviations

struct Snippet: Codable, Equatable, Identifiable { var id = UUID(); var group = "Général", name = "", text = "", abbr = "" }
final class Snippets: Stored<Snippet> {
    static let shared = Snippets("textes", like: Snippet())
    static func add(_ t: String) { if let n = Ask.text("Nom de ce texte", "Tu peux y mettre des champs : {nom}, {date}, {heure}, {copie}.", String(t.prefix(30))) { shared.list.append(Snippet(name: n, text: t)); show() } }
    static func show() { ToolWindow.show("Mes textes", CGSize(width: 640, height: 520)) { SnippetsView() } }
    /// Remplit {date}, {heure}, {copie} et demande les autres champs. nil : annulé.
    static func filled(_ t: String, ask: (String) -> String?, now: Date = Date()) -> String? {
        var out = t, seen: [String: String] = ["date": now.formatted(date: .numeric, time: .omitted), "heure": now.formatted(date: .omitted, time: .shortened)]
        for m in t.matches(of: /\{([^{}\n]{1,40})\}/) {
            let k = String(m.1)
            if seen[k] == nil { if k == "copie" { seen[k] = NSPasteboard.general.string(forType: .string) ?? "" } else { guard let v = ask(k) else { return nil }; seen[k] = v } }
            out = out.replacingOccurrences(of: "{\(k)}", with: seen[k]!)
        }
        return out
    }
    static func paste(_ s: Snippet) { if let t = filled(s.text, ask: { Ask.text($0.prefix(1).uppercased() + $0.dropFirst(), "Champ de « \(s.name) »", "") }) { Clipboard.shared.paste(.text(t)) } }
}
private struct SnippetsView: View {
    @ObservedObject private var s = Snippets.shared
    @StateObject private var pick = Box<UUID?>(nil)
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading) {
                List(selection: $pick.v) {
                    ForEach(Array(Set(s.list.map(\.group))).sorted(), id: \.self) { g in
                        Section(g) { ForEach(s.list.filter { $0.group == g }) { x in Text(x.name.isEmpty ? "Sans nom" : x.name).tag(x.id as UUID?) } }
                    }
                }.scrollContentBackground(.hidden)
                HStack { Button("Ajouter") { let n = Snippet(name: "Nouveau texte"); s.list.append(n); pick.v = n.id }; Button("Retirer") { s.list.removeAll { $0.id == pick.v } }.disabled(pick.v == nil) }
            }.frame(width: 210)
            if let i = s.list.firstIndex(where: { $0.id == pick.v }) {
                VStack(alignment: .leading) {
                    TextField("Nom", text: $s.list[i].name); TextField("Thème", text: $s.list[i].group); TextField("Abréviation tapée au clavier, par exemple ;adr", text: $s.list[i].abbr)
                    TextEditor(text: $s.list[i].text).font(.bulle(size: 13))
                    HStack {
                        Text("{nom} demande une valeur. {date}, {heure} et {copie} se remplissent seuls.").font(.caption).foregroundStyle(.secondary); Spacer()
                        Button("Copier") { if let t = Snippets.filled(s.list[i].text, ask: { Ask.text($0, "", "") }) { Clipboard.shared.copy(t) } }
                    }
                }
            } else { Text("Choisis un texte, ou ajoutes-en un.").foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity) }
        }
        .onReceive(s.$list) { _ in DispatchQueue.main.async { Abbrev.sync() } }
    }
}

/// Écoute les touches pour trouver les abréviations. Ne garde en mémoire que les derniers caractères.
enum Abbrev {
    private static var tap: CFMachPort?, source: CFRunLoopSource?
    private static var typed = "", list: [(String, Snippet)] = []
    private static let mark: Int64 = 0x42756C6C65
    static func sync() {
        list = opt("clip.abbr") ? Snippets.shared.list.filter { $0.abbr.count > 1 }.map { ($0.abbr, $0) } : []
        if list.isEmpty { stop(); return }
        guard tap == nil else { return }
        guard AXIsProcessTrusted(),
            let t = CGEvent.tapCreate(
                tap: .cgSessionEventTap, place: .tailAppendEventTap, options: .listenOnly, eventsOfInterest: CGEventMask(1 << CGEventType.keyDown.rawValue | 1 << CGEventType.leftMouseDown.rawValue),
                callback: { _, type, e, _ in
                    Abbrev.heard(type, e); return Unmanaged.passUnretained(e)
                }, userInfo: nil)
        else { Toast.show("keyboard", "Autorise Bulle dans Confidentialité > Surveillance de l'entrée", seconds: 6); return }
        tap = t; source = CFMachPortCreateRunLoopSource(nil, t, 0); CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
    }
    private static func stop() { if let t = tap { CGEvent.tapEnable(tap: t, enable: false); CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes); CFMachPortInvalidate(t); tap = nil; source = nil }; typed = "" }
    private static func heard(_ type: CGEventType, _ e: CGEvent) {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput { if let t = tap { CGEvent.tapEnable(tap: t, enable: true) }; return }
        guard type == .keyDown, e.getIntegerValueField(.eventSourceUserData) != mark, e.flags.intersection([.maskCommand, .maskControl]).isEmpty else { typed = ""; return }
        var n = 0, u = [UniChar](repeating: 0, count: 4)
        e.keyboardGetUnicodeString(maxStringLength: 4, actualStringLength: &n, unicodeString: &u)
        let s = String(utf16CodeUnits: u, count: n)
        if s == "\u{7f}" { typed = String(typed.dropLast()); return }
        guard let c = s.unicodeScalars.first, c.value >= 32, c.value < 0xF700 else { typed = ""; return }
        typed = String((typed + s).suffix(30))
        guard let hit = list.first(where: { typed.hasSuffix($0.0) }) else { return }
        typed = ""
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.03) {
            guard let t = Snippets.filled(hit.1.text, ask: { Ask.text($0, "Champ de « \(hit.1.name) »", "") }) else { return }
            for _ in hit.0 { key(51, nil) }
            type2(t)
        }
    }
    private static func key(_ code: CGKeyCode, _ s: [UniChar]?) {
        for down in [true, false] {
            let e = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: down); if let s { e?.keyboardSetUnicodeString(stringLength: s.count, unicodeString: s) }; e?.flags = []
            e?.setIntegerValueField(.eventSourceUserData, value: mark); e?.post(tap: .cghidEventTap)
        }
    }
    private static func type2(_ t: String) { let u = Array(t.utf16); for i in stride(from: 0, to: u.count, by: 18) { key(0, Array(u[i..<min(i + 18, u.count)])) } }
}

// MARK: - Historique chiffré

enum ClipVault {
    private struct Line: Codable { var text: String? = nil, image: Data? = nil, files: [String]? = nil, app: String, date: Date }
    private static let file = Store.folder.appending(path: "copies.bulle")
    private static let name = "Bulle : clé du presse-papiers"
    private static func key(_ make: Bool) -> SymmetricKey? {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: name, kSecAttrAccount as String: "bulle"]
        var r: CFTypeRef?
        if SecItemCopyMatching(q.merging([kSecReturnData as String: true]) { $1 } as CFDictionary, &r) == errSecSuccess, let d = r as? Data { return SymmetricKey(data: d) }
        guard make else { return nil }
        let k = SymmetricKey(size: .bits256), d = k.withUnsafeBytes { Data($0) }
        return SecItemAdd(q.merging([kSecValueData as String: d, kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly]) { $1 } as CFDictionary, nil) == errSecSuccess ? k : nil
    }
    static func secret() -> SymmetricKey? { key(true) }
    static func seal(_ d: Data, _ k: SymmetricKey) -> Data? { try? AES.GCM.seal(d, using: k).combined }
    static func open(_ d: Data, _ k: SymmetricKey) -> Data? { (try? AES.GCM.SealedBox(combined: d)).flatMap { try? AES.GCM.open($0, using: k) } }
    static func write(_ l: [Clip]) {
        guard let k = key(true) else { Toast.show("key", "Le trousseau a refusé la clé : l'historique reste en mémoire"); return }
        let x = l.map { c -> Line in
            switch c.content {
            case .text(let t): Line(text: t, app: c.app, date: c.date)
            case .image(let d): Line(image: d.count < 3_000_000 ? d : nil, app: c.app, date: c.date)
            case .files(let u): Line(files: u.map(\.path), app: c.app, date: c.date)
            }
        }
        if let j = try? JSONEncoder().encode(x), let s = seal(j, k) { try? s.write(to: file, options: .atomic) }
    }
    static func read() -> [Clip] {
        guard let d = try? Data(contentsOf: file), let k = key(false), let j = open(d, k), let l = try? JSONDecoder().decode([Line].self, from: j) else { return [] }
        return l.compactMap { x in (x.text.map { .text($0) } ?? x.image.map { .image($0) } ?? x.files.map { .files($0.map { URL(fileURLWithPath: $0) }) }).map { Clip(content: $0, app: x.app, date: x.date) } }
    }
    static func erase() { try? FileManager.default.removeItem(at: file) }
}

var clipCommands: [Command] {
    let c = Clipboard.shared
    return [cmd("Coller sans mise en forme", "textformat", "texte brut") { c.pastePlain() },
     cmd("Coller la copie précédente", "arrow.uturn.backward", "avant derniere") { if let p = c.items[safe: 1] { c.paste(p.content) } },
     cmd(ClipPile.shared.on ? "Fermer la pile de copies" : "Empiler plusieurs copies", "square.stack", "pile suite") { ClipPile.shared.toggle() },
     cmd("Coller la suivante de la pile", "square.stack.fill", "pile ordre") { ClipPile.shared.next() },
     cmd("Effacer la dernière copie", "delete.left", "presse-papiers oublier") { c.forgetLast() },
        cmd("Mettre l'historique en pause une heure", "pause.circle", "presse-papiers copies") {
            c.pausedUntil = Date().addingTimeInterval(3600); Toast.show("pause.circle", "Copies ignorées jusqu'à \(c.pausedUntil!.formatted(date: .omitted, time: .shortened))", seconds: 3)
        },
     cmd("Mes textes et modèles", "tray.full", "snippets abreviations collection") { Snippets.show() },
     cmd("Lire un code QR à l'écran", "qrcode.viewfinder", "scanner") { QR.scan() },
     cmd("Code QR de la dernière copie", "qrcode", "generer") { if let t = c.items.first?.text { QR.show(t) } },
     cmd("Comparer les deux dernières copies", "rectangle.split.2x1", "difference") { let l = c.items.compactMap(\.text); if l.count > 1 { ClipActions.compare(l[1], l[0]) } }]
    + Snippets.shared.list.filter { !$0.name.isEmpty }.map { s in cmd("Texte : " + s.name, "text.quote", s.group + " modele coller " + s.abbr) { Snippets.paste(s) } }
}
/// Clic droit seulement : le clic gauche passe à travers.
struct AltClick: NSViewRepresentable {
    let act: () -> Void
    final class V: NSView { var act: () -> Void = {}
        override func hitTest(_ p: NSPoint) -> NSView? {
            guard let e = NSApp.currentEvent, e.type == .rightMouseDown || e.type == .rightMouseUp || e.type == .leftMouseDown && e.modifierFlags.contains(.control) else { return nil }
            return super.hitTest(p)
        }
        override func rightMouseDown(with event: NSEvent) { act() }
        override func mouseDown(with event: NSEvent) { act() } }
    func makeNSView(context: Context) -> V { V() }
    func updateNSView(_ v: V, context: Context) { v.act = act }
}
