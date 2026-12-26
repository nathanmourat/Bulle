import AppKit
import AVFoundation
import CoreImage
import ImageIO
import ScreenCaptureKit
import SwiftUI
import UniformTypeIdentifiers
import Vision

let captureOptions = OptGroup(name: "Captures", symbol: "camera.viewfinder", list: [
    pick("cap.after", "Après une capture", "", ["Ouvrir l'éditeur", "Copier", "Copier et enregistrer", "Enregistrer"]),
    field("cap.folder", "Dossier", "Un sous-dossier par profil si l'option est active.", "~/Pictures/Captures Bulle"),
    tog("cap.profile", "Un sous-dossier par profil"),
    tog("cap.named", "Nommer selon l'app et la fenêtre", "", true),
    pick("cap.format", "Format", "", ["PNG", "JPEG", "HEIC", "TIFF"]), num("cap.quality", "Qualité", "Pour JPEG et HEIC.", 85, 10...100, 5, "%"),
    num("cap.delay", "Délai de la capture retardée", "", 5, 1...30, 1, "s"),
    field("cap.size", "Taille fixe", "Largeur x hauteur, en points.", "1200x800"),
    num("cap.margin", "Marge autour d'une fenêtre", "", 48, 0...200, 8, "pt"), hue("cap.back", "Fond autour d'une fenêtre", "", RGB(r: 0.45, g: 0.55, b: 0.95)),
    num("cap.keep", "Captures gardées dans l'historique", "", 40, 0...200, 10),
    tog("cap.read", "Lire le texte des captures pour les retrouver", "Sur ce Mac, quand tu ouvres la bibliothèque.", true),
        num("cap.gifWidth", "GIF : largeur maximale", "", 720, 200...1600, 40, "px"), num("cap.gifRate", "GIF : images par seconde", "", 12, 4...30, 1),
        num("cap.gifMax", "GIF : taille maximale", "Bulle réduit l'image jusqu'à passer dessous.", 15, 1...100, 1, "Mo"),
    tog("cap.sound", "Vidéo : enregistrer le son du Mac", "", true), tog("cap.face", "Vidéo : ma caméra en médaillon"), tog("cap.pointer", "Montrer le pointeur dans les vidéos", "", true),
    tog("ocr.lines", "Texte lu : garder tous les retours à la ligne", "Sinon, les lignes d'un même paragraphe se rejoignent."),
    field("ocr.languages", "Langues du texte lu", "Codes séparés par des virgules.", "fr-FR, en-US"), num("ocr.keep", "Textes lus gardés", "En mémoire seulement.", 30, 0...100, 5),
])

struct Mark: Identifiable, Equatable {
    enum Kind: String, CaseIterable {
        case arrow, box, pen, high, blur, text, step, line
        var icon: String {
            ["arrow": "arrow.up.right", "box": "rectangle", "pen": "pencil", "high": "highlighter", "blur": "drop", "text": "textformat", "step": "1.circle", "line": "ruler"][rawValue]!
        }; var name: String { ["arrow": "Flèche", "box": "Cadre", "pen": "Dessin", "high": "Surligneur", "blur": "Flou", "text": "Texte", "step": "Étape", "line": "Mesure"][rawValue]! }
    }
    var id = UUID(); var kind: Kind; var points: [CGPoint]; var text = ""; var color = RGB(r: 1, g: 0.23, b: 0.19); var width = 4.0
    var rect: CGRect { guard let a = points.first, let b = points.last else { return .zero }; return CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y)) }
}

// MARK: - Prendre une capture

enum Shots {
    static let ci = CIContext()
    static var last: CGRect?          // en points, origine en haut à gauche
    static var root: URL { URL(fileURLWithPath: NSString(string: optS("cap.folder").nilIfEmpty ?? "~/Pictures/Captures Bulle").expandingTildeInPath) }
    static var folder: URL { var u = root; if opt("cap.profile") { u.append(path: Notebook.clean(Profiles.shared.list[Profiles.shared.index(nil)].name)) }; return u }
    static let history = Store.folder.appending(path: "Captures")
    static var allowed: Bool { if CGPreflightScreenCaptureAccess() { return true }; CGRequestScreenCaptureAccess(); Toast.show("hand.raised", "Autorise l'enregistrement de l'écran pour capturer"); return false }
    static var front: String {
        let a = NSWorkspace.shared.frontmostApplication
        let t = a.flatMap { a in
            WinList.get().first { $0[kCGWindowOwnerPID as String] as? pid_t == a.processIdentifier && $0[kCGWindowLayer as String] as? Int == 0 }?[kCGWindowName as String] as? String
        }?.nilIfEmpty; return [a?.localizedName, t].compactMap { $0 }.joined(separator: " - ")
    }
    static func name(_ what: String, _ d: Date = Date()) -> String {
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd HH.mm.ss"; let w = opt("cap.named") ? Notebook.clean(what) : ""; return (w.isEmpty ? "Capture" : w) + " " + f.string(from: d)
    }

    static func grab(_ r: CGRect, _ then: @escaping (CGImage) -> Void) {
        guard allowed else { return }
        SCScreenshotManager.captureImage(in: r) { i, _ in DispatchQueue.main.async { if let i { then(i) } else { Toast.show("xmark.octagon", "Capture impossible") } } }
    }
    static func zone() { guard allowed else { return }; let n = front; Pick.ask { r in last = r; grab(r) { done($0, n) } } }
    static func again() { guard let r = last else { zone(); return }; let n = front; grab(r) { done($0, n) } }
    static func later() {
        guard allowed else { return }
        Pick.ask { r in
            last = r; let s = optI("cap.delay"); for k in 0..<s { DispatchQueue.main.asyncAfter(deadline: .now() + Double(k)) { Toast.show("timer", "Capture dans \(s - k) s", seconds: 1.2) } }
            DispatchQueue.main.asyncAfter(deadline: .now() + Double(s)) {
                Toast.dismiss()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                    let n = front; grab(r) { done($0, n) }
                }
            }
        }
    }
    static func size(_ s: String) -> CGSize? { s.wholeMatch(of: /\s*(\d{2,5})\s*[x×*]\s*(\d{2,5})\s*/).flatMap { m in Double(m.1).flatMap { w in Double(m.2).map { CGSize(width: w, height: $0) } } } }
    static func fixed() { guard allowed, let z = size(optS("cap.size")) else { Toast.show("ruler", "Taille à écrire comme 1200x800, dans les réglages"); return }; let n = front; Pick.ask(z) { r in last = r; grab(r) { done($0, n) } } }
    static func screen() { guard let s = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) }) else { return }; let n = front; grab(Pick.flip(s.frame)) { done($0, n) } }
    /// La fenêtre de devant, avec un fond et des marges.
    static func window() {
        guard allowed, let p = NSWorkspace.shared.frontmostApplication?.processIdentifier, let id = Shade.window(p) else { Toast.show("macwindow", "Aucune fenêtre devant"); return }
        let n = front
        Task { @MainActor in
            guard let c = try? await SCShareableContent.current, let w = c.windows.first(where: { $0.windowID == id }) else { Toast.show("xmark.octagon", "Fenêtre introuvable"); return }
            let f = SCContentFilter(desktopIndependentWindow: w), k = SCStreamConfiguration(), z = Double(f.pointPixelScale); k.width = Int(f.contentRect.width * z)
            k.height = Int(f.contentRect.height * z); k.showsCursor = false; k.backgroundColor = .clear
            guard let i = try? await SCScreenshotManager.captureImage(contentFilter: f, configuration: k) else { return }
            done(frame(i, optN("cap.margin") * z, Opts.rgb(optS("cap.back")) ?? RGB()) ?? i, n)
        }
    }
    static func frame(_ i: CGImage, _ m: Double, _ c: RGB) -> CGImage? {
        guard m > 0 else { return i }; let w = i.width + Int(2 * m), h = i.height + Int(2 * m)
        return draw(w, h) { g in
            let a = CGColor(srgbRed: c.r, green: c.g, blue: c.b, alpha: 1), b = CGColor(srgbRed: c.r * 0.55, green: c.g * 0.5, blue: min(1, c.b * 0.9), alpha: 1)
            if let s = CGGradient(colorsSpace: nil, colors: [a, b] as CFArray, locations: nil) { g.drawLinearGradient(s, start: CGPoint(x: 0, y: h), end: CGPoint(x: w, y: 0), options: []) }
            g.setShadow(offset: CGSize(width: 0, height: -m / 6), blur: m / 2, color: CGColor(gray: 0, alpha: 0.45)); g.draw(i, in: CGRect(x: m, y: m, width: Double(i.width), height: Double(i.height)))
        }
    }
    static func draw(_ w: Int, _ h: Int, _ body: (CGContext) -> Void) -> CGImage? {
        guard w > 0, h > 0,
            let g = CGContext(
                data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }; body(g); return g.makeImage()
    }

    static func done(_ i: CGImage, _ n: String) {
        remember(i, n)
        switch optI("cap.after") { case 0: Editor.open(i, n); case 1: copy(i); Toast.show("doc.on.doc", "Capture copiée", seconds: 2); case 2: copy(i); save(i, n); default: save(i, n) }
    }
    static func copy(_ i: CGImage) { let r = NSBitmapImageRep(cgImage: i); guard let d = r.representation(using: .png, properties: [:]) else { return }; NSPasteboard.general.clearContents(); NSPasteboard.general.setData(d, forType: .png) }
    static func data(_ i: CGImage, _ kind: Int, _ q: Double) -> (Data, String)? {
        let t: (UTType, String) = [(.png, "png"), (.jpeg, "jpg"), (.heic, "heic"), (.tiff, "tiff")][kind]; let d = NSMutableData()
        guard let o = CGImageDestinationCreateWithData(d, t.0.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(o, i, [kCGImageDestinationLossyCompressionQuality: q] as CFDictionary); return CGImageDestinationFinalize(o) ? (d as Data, t.1) : nil
    }
    @discardableResult static func save(_ i: CGImage, _ n: String) -> URL? {
        guard let (d, e) = data(i, optI("cap.format"), optN("cap.quality") / 100) else { return nil }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true); let u = FileOps.free(folder, name(n) + "." + e)
        guard (try? d.write(to: u)) != nil else { Toast.show("xmark.octagon", "Impossible d'écrire dans \(folder.lastPathComponent)"); return nil }
        Toast.show("photo", "Capture enregistrée", seconds: 5, button: "Montrer") { NSWorkspace.shared.activateFileViewerSelecting([u]) }; return u
    }
    private static func remember(_ i: CGImage, _ n: String) {
        let k = optI("cap.keep"); guard k > 0 else { return }; let u = history.appending(path: name(n) + ".png")
        DispatchQueue.global(qos: .utility).async {
            try? FileManager.default.createDirectory(at: history, withIntermediateDirectories: true); if let d = data(i, 0, 1)?.0 { try? d.write(to: u) }
            for x in recent().dropFirst(k) { try? FileManager.default.removeItem(at: x) }
        }
    }
    static func recent() -> [URL] {
        ((try? FileManager.default.contentsOfDirectory(at: history, includingPropertiesForKeys: [.creationDateKey], options: .skipsHiddenFiles)) ?? []).map {
            ($0, (try? $0.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantPast)
        }.sorted { $0.1 > $1.1 }.map(\.0)
    }
    static func load(_ u: URL) -> CGImage? { CGImageSourceCreateWithURL(u as CFURL, nil).flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) } }

    // Longue page : on défile et on recolle les images
    static func rows(_ i: CGImage, _ cols: Int = 48) -> [[UInt8]] {
        var px = [UInt8](repeating: 0, count: cols * i.height)
        px.withUnsafeMutableBytes { p in
            if let g = CGContext(data: p.baseAddress, width: cols, height: i.height, bitsPerComponent: 8, bytesPerRow: cols, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0) {
                g.interpolationQuality = .medium; g.draw(i, in: CGRect(x: 0, y: 0, width: cols, height: i.height))
            }
        }
        return (0..<i.height).map { Array(px[$0 * cols..<($0 + 1) * cols]) }
    }
    private static var rolling = false
    static func long() {
        guard allowed, AXIsProcessTrusted() else { Toast.show("hand.raised", "Il faut aussi l'autorisation Accessibilité pour faire défiler"); return }
        let n = front
        Pick.ask { r in
            rolling = true; Toast.show("arrow.down.doc", "Capture de la page…", seconds: 90, button: "Terminer") { rolling = false }
            Task { @MainActor in
                let i = await LongShot.run(r) { rolling }
                rolling = false; Toast.dismiss(); if let i { done(i, n) } else { Toast.show("xmark.octagon", "Capture impossible") }
            }
        }
    }
    static func pin(_ i: CGImage) {
        let s = NSScreen.main?.backingScaleFactor ?? 2, z = CGSize(width: Double(i.width) / s, height: Double(i.height) / s), k = min(1, 900 / max(z.width, z.height))
        let w = PinPanel(contentRect: CGRect(origin: NSEvent.mouseLocation, size: CGSize(width: z.width * k, height: z.height * k)), styleMask: [.borderless, .resizable, .nonactivatingPanel], backing: .buffered, defer: false)
        w.level = .floating; w.isReleasedWhenClosed = false; w.isMovableByWindowBackground = true; w.hidesOnDeactivate = false; w.aspectRatio = w.frame.size; w.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        w.contentView = NSHostingView(
            rootView: Image(decorative: i, scale: 1).resizable().overlay(alignment: .topTrailing) {
                Button {
                    w.close(); PinPanel.all.removeAll { $0 === w }
                } label: {
                    Image(systemName: "xmark.circle.fill").font(.title2).symbolRenderingMode(.palette).foregroundStyle(.white, .black.opacity(0.6))
                }.buttonStyle(.plain).padding(6).accessibilityLabel("Fermer")
            })
        PinPanel.all.append(w); w.orderFrontRegardless()
    }
    static func widget(_ i: CGImage) {
        guard let d = data(i, 0, 1)?.0 else { return }; let u = FileManager.default.temporaryDirectory.appending(path: name("Capture") + ".png"); try? d.write(to: u); Widgets.shared.add([u])
        try? FileManager.default.removeItem(at: u)
    }
    static func note(_ i: CGImage) {
        guard let d = data(i, 0, 1)?.0 else { return }; let f = Notebook.folder.appending(path: "Images"); try? FileManager.default.createDirectory(at: f, withIntermediateDirectories: true)
        let u = FileOps.free(f, name("Capture") + ".png"); guard (try? d.write(to: u)) != nil else { return }
        Notebook.shared.append("![](Images/\(u.lastPathComponent.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? ""))", to: "Captures")
    }
}
final class PinPanel: NSPanel { static var all: [PinPanel] = []; override var canBecomeKey: Bool { true }; override func cancelOperation(_ s: Any?) { close(); Self.all.removeAll { $0 === self } } }

/// Choix d'une zone à la souris, avec une taille imposée si on en donne une.
enum Pick {
    private static var veils: [Veil] = []
    static func flip(_ r: CGRect) -> CGRect { CGRect(x: r.minX, y: (NSScreen.screens.first?.frame.maxY ?? 0) - r.maxY, width: r.width, height: r.height) }
    static func ask(_ size: CGSize? = nil, _ then: @escaping (CGRect) -> Void) {
        close(); veils = NSScreen.screens.map { s in
            let v = Veil(s.frame, clicks: true, PickView(size: size) { r in close(); if let r { let t = flip(s.frame); DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { then(r.offsetBy(dx: t.minX, dy: t.minY)) } } })
            v.keys = true; v.escape = close; v.orderFrontRegardless(); return v }
        veils.first?.makeKey(); NSCursor.crosshair.push()
    }
    static func close() { if !veils.isEmpty { NSCursor.pop() }; veils.forEach { $0.close() }; veils = [] }
    private struct PickView: View {
        let size: CGSize?, end: (CGRect?) -> Void
        @StateObject private var r = Box<CGRect?>(nil)
        var body: some View { GeometryReader { g in ZStack(alignment: .topLeading) {
            Path { p in p.addRect(CGRect(origin: .zero, size: g.size)); if let x = r.v { p.addRect(x) } }.fill(.black.opacity(0.32), style: FillStyle(eoFill: true))
                    if let x = r.v {
                        Rectangle().stroke(.white, lineWidth: 1).frame(width: x.width, height: x.height).offset(x: x.minX, y: x.minY)
                        Text("\(Int(x.width)) × \(Int(x.height))").font(.caption.monospacedDigit()).padding(4).background(.black.opacity(0.7), in: .rect(cornerRadius: 5)).foregroundStyle(.white)
                            .offset(x: x.minX, y: max(0, x.minY - 24))
                    }
                }.contentShape(.rect).onContinuousHover { h in
                    if let size, case .active(let p) = h {
                        r.v = CGRect(
                            x: min(max(0, p.x - size.width / 2), g.size.width - size.width), y: min(max(0, p.y - size.height / 2), g.size.height - size.height), width: size.width, height: size.height)
                    }
                }
                .gesture(
                    DragGesture(minimumDistance: 0).onChanged { d in
                        if size == nil {
                            r.v = CGRect(x: min(d.startLocation.x, d.location.x), y: min(d.startLocation.y, d.location.y), width: abs(d.translation.width), height: abs(d.translation.height))
                        }
                    }.onEnded { _ in end(r.v.flatMap { $0.width > 4 && $0.height > 4 ? $0 : nil }) })
            }
        }
    }
}

// MARK: - Éditeur

final class Editor: ObservableObject {
    @Published var image: CGImage
    @Published var marks: [Mark] = []
    @Published var tool = Mark.Kind.arrow
    @Published var color = RGB(r: 1, g: 0.23, b: 0.19)
    @Published var width = 4.0
    @Published var crop = false
    let name: String
    private var past: [(CGImage, [Mark])] = []
    init(_ i: CGImage, _ n: String) { image = i; name = n }
    static func open(_ i: CGImage, _ n: String) { ToolWindow.show("Capture : \(n.nilIfEmpty ?? "écran")", CGSize(width: 940, height: 680)) { EditorView(e: Editor(i, n)) } }
    func keep() { past.append((image, marks)); if past.count > 20 { past.removeFirst() } }
    func undo() { if let p = past.popLast() { (image, marks) = p } }
    /// Repère de l'image : pixels, origine en haut à gauche.
    static func render(_ i: CGImage, _ marks: [Mark]) -> CGImage? {
        let h = Double(i.height),
            soft =
                marks.contains { $0.kind == .blur }
                ? { () -> CGImage? in
                    let c = CIImage(cgImage: i)
                    return Shots.ci.createCGImage(c.clampedToExtent().applyingFilter("CIPixellate", parameters: ["inputScale": max(12, Double(i.width) / 60)]).cropped(to: c.extent), from: c.extent)
                }() : nil
        return Shots.draw(i.width, i.height) { g in
            g.draw(i, in: CGRect(x: 0, y: 0, width: i.width, height: i.height)); g.translateBy(x: 0, y: h); g.scaleBy(x: 1, y: -1); g.setLineCap(.round); g.setLineJoin(.round); var step = 0
            NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(cgContext: g, flipped: true); defer { NSGraphicsContext.restoreGraphicsState() }
            func write(_ s: String, _ p: CGPoint, _ size: Double, _ c: NSColor, center: Bool = false) {
                let a = NSAttributedString(string: s, attributes: [.font: NSFont.systemFont(ofSize: size, weight: .bold), .foregroundColor: c]), z = a.size()
                a.draw(at: center ? CGPoint(x: p.x - z.width / 2, y: p.y - z.height / 2) : p)
            }
            for m in marks {
                guard let a = m.points.first, let b = m.points.last else { continue }; let c = CGColor(srgbRed: m.color.r, green: m.color.g, blue: m.color.b, alpha: 1), w = m.width
                g.setStrokeColor(c); g.setFillColor(c); g.setLineWidth(w)
                switch m.kind {
                case .arrow:
                    let t = atan2(b.y - a.y, b.x - a.x), l = w * 4.5; g.move(to: a); g.addLine(to: CGPoint(x: b.x - cos(t) * l * 0.7, y: b.y - sin(t) * l * 0.7)); g.strokePath(); g.move(to: b)
                    for s in [0.45, -0.45] { g.addLine(to: CGPoint(x: b.x - cos(t + s) * l, y: b.y - sin(t + s) * l)) }; g.closePath(); g.fillPath()
                case .box: g.stroke(m.rect)
                case .pen: g.addLines(between: m.points); g.strokePath()
                case .high: g.saveGState(); g.setBlendMode(.multiply); g.setFillColor(CGColor(srgbRed: 1, green: 0.92, blue: 0.2, alpha: 1)); g.fill(m.rect); g.restoreGState()
                case .blur: if let soft { g.saveGState(); g.clip(to: m.rect); g.translateBy(x: 0, y: h); g.scaleBy(x: 1, y: -1); g.draw(soft, in: CGRect(x: 0, y: 0, width: i.width, height: i.height)); g.restoreGState() }
                case .text: write(m.text, a, w * 7, NSColor(cgColor: c) ?? .red)
                case .step: step += 1; let r = w * 5; g.fillEllipse(in: CGRect(x: a.x - r, y: a.y - r, width: 2 * r, height: 2 * r)); write("\(step)", a, w * 5.5, .white, center: true)
                case .line: g.move(to: a); g.addLine(to: b); g.strokePath(); write("\(Int(hypot(b.x - a.x, b.y - a.y))) px", CGPoint(x: (a.x + b.x) / 2 + w * 2, y: (a.y + b.y) / 2), w * 5, NSColor(cgColor: c) ?? .red)
                } }
        }
    }
    var result: CGImage { marks.isEmpty ? image : Self.render(image, marks) ?? image }
    func cut(_ r: CGRect) { let x = r.integral.intersection(CGRect(x: 0, y: 0, width: image.width, height: image.height)); guard x.width > 8, x.height > 8, let i = result.cropping(to: x) else { return }; keep(); image = i; marks = [] }
    func resize(_ w: Int) {
        let i = result
        guard w > 0, w != i.width,
            let n = Shots.draw(
                w, max(1, i.height * w / i.width),
                { g in
                    g.interpolationQuality = .high; g.draw(i, in: CGRect(x: 0, y: 0, width: w, height: max(1, i.height * w / i.width)))
                })
        else { return }; keep(); image = n; marks = []
    }
    /// Rectangles à flouter, de Vision (origine en bas) vers l'image.
    static func place(_ b: CGRect, _ i: CGImage, _ m: Double = 0) -> CGRect {
        CGRect(x: b.minX * Double(i.width), y: (1 - b.maxY) * Double(i.height), width: b.width * Double(i.width), height: b.height * Double(i.height)).insetBy(dx: -m, dy: -m)
    }
    private func hide(_ l: [CGRect], _ what: String) {
        guard !l.isEmpty else { Toast.show("eye", "\(what) : rien trouvé", seconds: 3); return }; keep(); marks += l.map { Mark(kind: .blur, points: [$0.origin, CGPoint(x: $0.maxX, y: $0.maxY)]) }
        Toast.show("drop", "\(l.count) zones floutées. Vérifie qu'il n'en manque pas.", seconds: 5)
    }
    func faces() {
        let i = image
        Task { @MainActor in
            let l = await Task.detached { () -> [CGRect] in
                let r = VNDetectFaceRectanglesRequest(); try? VNImageRequestHandler(cgImage: i).perform([r]); return (r.results ?? []).map { Self.place($0.boundingBox, i, Double(i.width) / 100) }
            }.value; hide(l, "Visages")
        }
    }
    static func secret(_ s: String) -> [Range<String.Index>] {
        var out = [#/[\w.+-]+@[\w-]+\.[\w.]+/#, #/(?:\+\d{1,3}|0)[ .-]?\d(?:[ .-]?\d){7,9}/#, #/\b(?:\d[ -]?){13,19}\b/#, #/\b\d{1,3}(?:\.\d{1,3}){3}\b/#, #/\b[A-Z]{2}\d{2}(?: ?[A-Z0-9]{4}){3,7}\b/#].flatMap { s.ranges(of: $0) }
        if let d = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.address.rawValue | NSTextCheckingResult.CheckingType.phoneNumber.rawValue) {
            out += d.matches(in: s, range: NSRange(s.startIndex..., in: s)).compactMap { Range($0.range, in: s) }
        }
        return out
    }
    func secrets() {
        let i = image
        Task { @MainActor in
            let l = await Task.detached { () -> [CGRect] in
                Reader.lines(i).flatMap { t in Self.secret(t.string).compactMap { r in (try? t.boundingBox(for: r))?.map { Self.place($0.boundingBox, i, 3) } ?? nil } }
            }.value; hide(l, "Adresses et numéros")
        }
    }
}
struct EditorView: View {
    @ObservedObject var e: Editor
    @StateObject private var draft = Box<Mark?>(nil)
    var body: some View { VStack(spacing: 8) {
        HStack(spacing: 6) {
                ForEach(Mark.Kind.allCases, id: \.self) { k in
                    Button {
                        e.tool = k; e.crop = false
                    } label: {
                        Image(systemName: k.icon).frame(width: 24, height: 22).background(e.tool == k && !e.crop ? Color.accentColor.opacity(0.4) : .clear, in: .rect(cornerRadius: 5))
                    }.buttonStyle(.plain).help(k.name).accessibilityLabel(k.name)
                }
                Button {
                    e.crop.toggle()
                } label: {
                    Image(systemName: "crop").frame(width: 24, height: 22).background(e.crop ? Color.accentColor.opacity(0.4) : .clear, in: .rect(cornerRadius: 5))
                }.buttonStyle(.plain).help("Recadrer").accessibilityLabel("Recadrer")
            ColorPicker("", selection: Binding(get: { e.color.color }, set: { e.color = RGB($0) })).labelsHidden(); Slider(value: $e.width, in: 2...20).frame(width: 80).help("Épaisseur")
                Button {
                    e.undo()
                } label: {
                    Image(systemName: "arrow.uturn.backward")
                }.keyboardShortcut("z").accessibilityLabel("Annuler"); Spacer(); Text("\(e.image.width) × \(e.image.height)").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                Button {
                    more()
                } label: {
                    Image(systemName: "ellipsis.circle")
                }.accessibilityLabel("Autres outils")
            Button("Copier") { Shots.copy(e.result); Toast.show("doc.on.doc", "Capture copiée", seconds: 2) }.keyboardShortcut("c"); Button("Enregistrer") { Shots.save(e.result, e.name) }.keyboardShortcut("s")
        }
        GeometryReader { g in
            let k = min(g.size.width / Double(e.image.width), g.size.height / Double(e.image.height), 1), shown = draft.v.map { e.marks + [$0] } ?? e.marks
            Image(decorative: e.crop || shown.isEmpty ? e.result : Editor.render(e.image, shown) ?? e.image, scale: 1).resizable().frame(width: Double(e.image.width) * k, height: Double(e.image.height) * k)
                .overlay {
                    if e.crop, let r = draft.v?.rect {
                        Rectangle().stroke(.white, style: StrokeStyle(lineWidth: 1.5, dash: [5])).background(.white.opacity(0.12)).frame(width: r.width * k, height: r.height * k).position(
                            x: r.midX * k, y: r.midY * k)
                    }
                }
                .gesture(DragGesture(minimumDistance: 0).onChanged { d in
                    let p = CGPoint(x: d.location.x / k, y: d.location.y / k), a = CGPoint(x: d.startLocation.x / k, y: d.startLocation.y / k)
                    if draft.v == nil { draft.v = Mark(kind: e.crop ? .box : e.tool, points: [a], color: e.color, width: e.width / k) }
                    if !e.crop, e.tool == .pen { draft.v?.points.append(p) } else { draft.v?.points = [a, p] }
                }.onEnded { _ in guard var m = draft.v else { return }; draft.v = nil
                    if e.crop { e.cut(m.rect); e.crop = false; return }
                    if m.kind == .text { guard let t = Ask.text("Texte", "", "") else { return }; m.text = t } else if m.kind != .step, m.points.count < 2 || m.kind != .pen && hypot(m.rect.width, m.rect.height) < 4 { return }
                    e.keep(); e.marks.append(m) })
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    } }
    private func more() { let m = Pop(), e = e
        m.add("Flouter les visages", symbol: "face.dashed") { e.faces() }; m.add("Flouter adresses et numéros", symbol: "number") { e.secrets() }; m.line()
        m.sub("Redimensionner") { s in
            for (n, w) in [("Largeur 800, rapport Word", 800), ("Largeur 1200, site web", 1200), ("Largeur 1920", 1920), ("Moitié", e.image.width / 2)] { s.add(n) { e.resize(w) } }
            s.add("Autre…") { if let t = Ask.text("Largeur en pixels", "", "\(e.image.width)"), let w = Int(t), w < 20_000 { e.resize(w) } }
        }
        m.add("Lire le texte", symbol: "text.viewfinder") { Reader.read(e.image) }; m.add("Palette de couleurs", symbol: "paintpalette") { Swatches.show(e.image) }
        m.add("Points d'un graphique…", symbol: "chart.xyaxis.line") { Trace.show(e.image) }; m.line()
        m.add("Épingler au-dessus des fenêtres", symbol: "pin") { Shots.pin(e.result) }; m.add("En faire un widget", symbol: "photo.stack") { Shots.widget(e.result) }
        m.add("Ajouter à la note « Captures »", symbol: "note.text") { Shots.note(e.result) }; m.popUp()
    }
}
struct Compare: View { let a, b, diff: CGImage
    @StateObject private var x = Box(0.5)
    @StateObject private var mode = Box(false)
    static func difference(_ a: CGImage, _ b: CGImage) -> CGImage? {
        let p = CIImage(cgImage: a), q = CIImage(cgImage: b)
        return Shots.ci.createCGImage(
            p.applyingFilter("CIDifferenceBlendMode", parameters: [kCIInputBackgroundImageKey: q]).applyingFilter("CIColorControls", parameters: [kCIInputBrightnessKey: 0.05, kCIInputContrastKey: 2]),
            from: p.extent)
    }
    static func show(_ a: CGImage, _ b: CGImage) { ToolWindow.show("Comparer deux captures", CGSize(width: 860, height: 620)) { Compare(a: a, b: b, diff: difference(a, b) ?? a) } }
    var body: some View { VStack { Picker("", selection: $mode.v) { Text("Glisser").tag(false); Text("Différences").tag(true) }.pickerStyle(.segmented).labelsHidden().frame(width: 220)
            if mode.v {
                Image(decorative: diff, scale: 1).resizable().scaledToFit()
            } else {
                Image(decorative: a, scale: 1).resizable().scaledToFit().overlay {
                    GeometryReader { g in
                        Image(decorative: b, scale: 1).resizable().frame(width: g.size.width, height: g.size.height).mask(alignment: .leading) { Rectangle().frame(width: g.size.width * x.v) }
                        Rectangle().fill(.white).frame(width: 2).offset(x: g.size.width * x.v)
                    }
                }; Slider(value: $x.v)
            }
        }
    }
}

// MARK: - Texte lu à l'écran

enum Reader {
    static var past: [String] = []
    static func lines(_ i: CGImage) -> [VNRecognizedText] { boxes(i).map(\.0) }
    static func boxes(_ i: CGImage) -> [(VNRecognizedText, CGRect)] {
        let r = VNRecognizeTextRequest(); r.recognitionLevel = .accurate; r.usesLanguageCorrection = true
        let l = optS("ocr.languages").split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }, ok = Set((try? r.supportedRecognitionLanguages()) ?? []), use = l.filter(ok.contains)
        r.recognitionLanguages = use.isEmpty ? ["fr-FR", "en-US"] : use
        try? VNImageRequestHandler(cgImage: i).perform([r]); return (r.results ?? []).compactMap { o in o.topCandidates(1).first.map { ($0, o.boundingBox) } }
    }
    /// Rejoint les lignes d'un paragraphe ; garde listes, titres courts et coupures de mots.
    static func join(_ l: [String]) -> String {
        var out = ""; let wide = Double(l.map(\.count).max() ?? 0)
        for (i, s) in l.enumerated() { out += s; guard i + 1 < l.count else { break }; let n = l[i + 1]
            if s.hasSuffix("-"), n.first?.isLowercase == true { out.removeLast(); continue }
            out += Double(s.count) > wide * 0.7 && !".:!?".contains(s.last ?? ".") && n.firstMatch(of: /^\s*([-•–*]|\d+[.)])\s/) == nil ? " " : "\n" }
        return out
    }
    /// Range les morceaux en lignes et colonnes, séparés par des tabulations.
    static func table(_ l: [(String, CGRect)]) -> String {
        var rows: [[(String, CGRect)]] = []
        for x in l.sorted(by: { $0.1.midY > $1.1.midY }) { if let y = rows.last?.first?.1, abs(y.midY - x.1.midY) < max(y.height, x.1.height) * 0.6 { rows[rows.count - 1].append(x) } else { rows.append([x]) } }
        var cols: [Double] = []; for x in l.map(\.1.minX).sorted() where cols.last.map({ x - $0 > 0.04 }) ?? true { cols.append(x) }
        return rows.map { r in
            var c = [String](repeating: "", count: cols.count); for x in r { let i = cols.lastIndex { $0 <= x.1.minX + 0.001 } ?? 0; c[i] += (c[i].isEmpty ? "" : " ") + x.0 }
            return c.joined(separator: "\t")
        }.joined(separator: "\n")
    }
    static func keep(_ t: String) { guard optI("ocr.keep") > 0 else { return }; past.insert(t, at: 0); past = Array(past.prefix(optI("ocr.keep"))) }
    static func ask(_ then: @escaping ([(VNRecognizedText, CGRect)]) -> Void) { ScreenText.grab { i in scan(i, then) } }
    static func scan(_ i: CGImage, _ then: @escaping ([(VNRecognizedText, CGRect)]) -> Void) {
        let wait = DispatchWorkItem { Toast.show("text.viewfinder", "Lecture du texte…", seconds: 60) }; DispatchQueue.main.asyncAfter(deadline: .now() + 0.6, execute: wait)
        DispatchQueue.global(qos: .userInitiated).async { let l = boxes(i); DispatchQueue.main.async { wait.cancel(); if l.isEmpty { Toast.show("text.viewfinder", "Aucun texte trouvé") } else { then(l) } } }
    }
    static func text(_ l: [(VNRecognizedText, CGRect)]) -> String { let s = l.map(\.0.string); return opt("ocr.lines") ? s.joined(separator: "\n") : join(s) }
    static func read(_ i: CGImage) { scan(i, copy) }
    static func copy(_ l: [(VNRecognizedText, CGRect)]) {
        let t = text(l); keep(t); Clipboard.shared.copy(t)
        if let u = link(t) { Toast.show("link", "Texte copié, avec un lien : \(u.absoluteString)", seconds: 9, button: "Ouvrir") { if AskMore.confirm("Ouvrir ce lien ?", u.absoluteString, ok: "Ouvrir") { NSWorkspace.shared.open(u) } } }
        else if let n = number(t) { Toast.show("phone", "Texte copié, avec un numéro : \(n)", seconds: 9, button: "Copier le numéro") { Clipboard.shared.copy(n) } }
        else { Toast.show("text.viewfinder", "Texte copié (\(t.count) caractères)", seconds: 3) }
    }
    private static func found(_ s: String, _ t: NSTextCheckingResult.CheckingType) -> NSTextCheckingResult? { (try? NSDataDetector(types: t.rawValue))?.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) }
    static func link(_ s: String) -> URL? { found(s, .link)?.url.flatMap { ["http", "https"].contains($0.scheme) ? $0 : nil } }
    static func number(_ s: String) -> String? { found(s, .phoneNumber)?.phoneNumber }
    static func history() {
        ToolWindow.show("Textes lus à l'écran", CGSize(width: 480, height: 480)) {
            VStack(alignment: .leading) {
                if past.isEmpty { Text("Rien pour l'instant.") }
                List(Array(past.enumerated()), id: \.offset) { x in
                    Button {
                        Clipboard.shared.copy(x.element); Toast.show("doc.on.doc", "Copié", seconds: 2)
                    } label: {
                        Text(x.element).lineLimit(3).frame(maxWidth: .infinity, alignment: .leading)
                    }.buttonStyle(.plain)
                }.scrollContentBackground(.hidden)
            }
        }
    }
    private static let voice = AVSpeechSynthesizer()
    static func speak(_ t: String) { if voice.isSpeaking { voice.stopSpeaking(at: .immediate); return }; let u = AVSpeechUtterance(string: t); u.voice = AVSpeechSynthesisVoice(language: NLRecognize.language(t)); voice.speak(u) }
}
import NaturalLanguage
enum NLRecognize { static func language(_ s: String) -> String { NLLanguageRecognizer.dominantLanguage(for: s)?.rawValue ?? "fr" } }

enum Swatches {
    /// Les couleurs les plus présentes, assez différentes entre elles.
    static func colors(_ i: CGImage, _ n: Int = 6) -> [RGB] {
        let w = 80, h = max(1, min(160, i.height * w / max(1, i.width))); var px = [UInt8](repeating: 0, count: w * h * 4)
        px.withUnsafeMutableBytes { p in
            if let g = CGContext(
                data: p.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            {
                g.draw(i, in: CGRect(x: 0, y: 0, width: w, height: h))
            }
        }
        var c: [Int: (Int, Int, Int, Int)] = [:]
        for k in stride(from: 0, to: px.count, by: 4) where px[k + 3] > 200 {
            let r = Int(px[k]), g = Int(px[k + 1]), b = Int(px[k + 2]), id = (r >> 4) << 8 | (g >> 4) << 4 | b >> 4, o = c[id] ?? (0, 0, 0, 0); c[id] = (o.0 + 1, o.1 + r, o.2 + g, o.3 + b)
        }
        var out: [RGB] = []
        for (_, v) in c.sorted(by: { ($0.value.0, $0.key) > ($1.value.0, $1.key) }) {
            let q = Double(v.0) * 255, x = RGB(r: Double(v.1) / q, g: Double(v.2) / q, b: Double(v.3) / q)
            if out.allSatisfy({ abs($0.r - x.r) + abs($0.g - x.g) + abs($0.b - x.b) > 0.3 }) { out.append(x) }; if out.count == n { break }
        }
        return out
    }
    static func show(_ i: CGImage) {
        let l = colors(i)
        ToolWindow.show("Palette", CGSize(width: 420, height: 220)) {
            VStack {
                HStack {
                    ForEach(l.map(Opts.hex), id: \.self) { h in
                        Button {
                            Clipboard.shared.copy(h); Toast.show("eyedropper", "\(h) copié", seconds: 2)
                        } label: {
                            VStack {
                                RoundedRectangle(cornerRadius: 9).fill((Opts.rgb(h) ?? RGB()).color).frame(height: 90); Text(h).font(.caption.monospaced())
                            }
                        }.buttonStyle(.plain)
                    }
                }; Button("Tout copier") { Clipboard.shared.copy(l.map(Opts.hex).joined(separator: "\n")) }
            }
        }
    }
}
/// Récupère les points d'une courbe : deux repères par axe, puis un clic par point ou la couleur de la courbe.
struct Trace: View {
    let image: CGImage
    @StateObject private var axis = Box<[CGPoint]>([])
    @StateObject private var points = Box<[CGPoint]>([])
    @StateObject private var v = Box([0.0, 1, 0, 1])
    @StateObject private var log = Box([false, false])
    static func show(_ i: CGImage) { ToolWindow.show("Points d'un graphique", CGSize(width: 860, height: 660)) { Trace(image: i) } }
    /// x1, x2 sur l'axe horizontal, y1, y2 sur l'axe vertical.
    static func map(_ p: CGPoint, _ a: [CGPoint], _ v: [Double], _ log: [Bool] = [false, false]) -> CGPoint? {
        guard a.count == 4, a[1].x != a[0].x, a[3].y != a[2].y, let x = value((p.x - a[0].x) / (a[1].x - a[0].x), v[0], v[1], log[0]), let y = value((p.y - a[2].y) / (a[3].y - a[2].y), v[2], v[3], log[1]) else { return nil }
        return CGPoint(x: x, y: y)
    }
    /// Sur un axe logarithmique, une même distance multiplie au lieu d'ajouter ; zéro et les valeurs négatives n'y existent pas.
    private static func value(_ t: Double, _ a: Double, _ b: Double, _ log: Bool) -> Double? {
        guard log else { return a + t * (b - a) }
        return a > 0 && b > 0 ? a * pow(b / a, t) : nil
    }
    private var bad: Bool { log.v[0] && min(v.v[0], v.v[1]) <= 0 || log.v[1] && min(v.v[2], v.v[3]) <= 0 }
    /// Une colonne sur quatre : hauteur moyenne des pixels de cette couleur, entre les deux repères horizontaux.
    static func follow(_ i: CGImage, _ at: CGPoint, _ a: [CGPoint]) -> [CGPoint] {
        let w = i.width, h = i.height; var px = [UInt8](repeating: 0, count: w * h * 4)
        px.withUnsafeMutableBytes { p in
            if let g = CGContext(
                data: p.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            {
                g.draw(i, in: CGRect(x: 0, y: 0, width: w, height: h))
            }
        }
        func c(_ x: Int, _ y: Int) -> [Int] { let k = (y * w + x) * 4; return [Int(px[k]), Int(px[k + 1]), Int(px[k + 2])] }
        guard a.count == 4, (0..<w).contains(Int(at.x)), (0..<h).contains(Int(at.y)) else { return [] }
        let t = c(Int(at.x), Int(at.y)), lo = max(0, Int(min(a[0].x, a[1].x))), hi = min(w - 1, Int(max(a[0].x, a[1].x))), top = max(0, Int(min(a[2].y, a[3].y))),
            low = min(h - 1, Int(max(a[2].y, a[3].y)))
        ; guard lo < hi, top < low else { return [] }
        return stride(from: lo, through: hi, by: 4).compactMap { x in
            let l = (top...low).filter { y in zip(c(x, y), t).allSatisfy { abs($0 - $1) < 45 } }; return l.isEmpty ? nil : CGPoint(x: Double(x), y: Double(l.reduce(0, +)) / Double(l.count))
        }
    }
    private var ask: String {
        ["Clique le premier repère de l'axe horizontal (x1)", "Clique le second repère horizontal (x2)", "Clique le premier repère de l'axe vertical (y1)", "Clique le second repère vertical (y2)"][
            safe: axis.v.count] ?? "Clique des points, ou ⌥ + clic sur la courbe pour la suivre par sa couleur"
    }
    var body: some View { VStack(alignment: .leading) {
            Text(ask).font(.headline)
            HStack {
                ForEach(0..<4, id: \.self) { k in
                    Text(["x1", "x2", "y1", "y2"][k]); TextField("", value: $v.v[k], format: .number).frame(width: 64)
                }; Spacer()
                Button("Recommencer") {
                    axis.v = []; points.v = []
                }
                Button("Copier \(points.v.count) points") {
                    Clipboard.shared.copy(
                        "x\ty\n" + points.v.sorted { $0.x < $1.x }.compactMap { Self.map($0, axis.v, v.v, log.v) }.map { "\(Fmt.n($0.x, 5))\t\(Fmt.n($0.y, 5))" }.joined(separator: "\n"))
                    Toast.show("doc.on.doc", "Points copiés, à coller dans Excel", seconds: 3)
                }.disabled(points.v.isEmpty)
            }
        GeometryReader { g in let k = min(g.size.width / Double(image.width), g.size.height / Double(image.height))
                Image(decorative: image, scale: 1).resizable().frame(width: Double(image.width) * k, height: Double(image.height) * k).overlay {
                    Canvas { c, _ in
                        for p in axis.v { c.fill(Path(ellipseIn: CGRect(x: p.x * k - 4, y: p.y * k - 4, width: 8, height: 8)), with: .color(.orange)) }
                        for p in points.v { c.fill(Path(ellipseIn: CGRect(x: p.x * k - 2.5, y: p.y * k - 2.5, width: 5, height: 5)), with: .color(.bad)) }
                    }
                }
                .onTapGesture { p in
                    let q = CGPoint(x: p.x / k, y: p.y / k)
                    if axis.v.count < 4 { axis.v.append(q) } else if NSEvent.modifierFlags.contains(.option) { points.v = Self.follow(image, q, axis.v) } else { points.v.append(q) }
                }
            }
        HStack { Toggle("Axe horizontal logarithmique", isOn: $log.v[0]); Toggle("Axe vertical logarithmique", isOn: $log.v[1]); Spacer()
            Text(bad ? "Un axe logarithmique demande des repères plus grands que zéro." : "Les axes doivent être droits.").font(.caption).foregroundStyle(bad ? Color.orange : .secondary)
        }
    } }
}

// MARK: - Vidéo et GIF

final class Film: NSObject, ObservableObject, SCStreamDelegate, SCRecordingOutputDelegate {
    static let shared = Film()
    @Published var on = false
    private var stream: SCStream?, gif = false, file: URL?, face: Veil?, cam: AVCaptureSession?, border: Veil?
    static func pixels(_ r: CGRect, _ s: Double) -> (Int, Int) { (Int(r.width * s) / 2 * 2, Int(r.height * s) / 2 * 2) }
    func toggle(gif g: Bool) { if on { stop(); return }; guard Shots.allowed else { return }; Pick.ask { r in self.start(r, g) } }
    private func start(_ r: CGRect, _ g: Bool) {
        gif = g; on = true; let u = FileManager.default.temporaryDirectory.appending(path: "bulle-film-\(UUID().uuidString).mp4"); file = u
        Task { @MainActor in
            if opt("cap.face"), !g { await showFace(r) }
            guard let c = try? await SCShareableContent.current, let d = c.displays.first(where: { $0.frame.contains(CGPoint(x: r.midX, y: r.midY)) }) else { on = false; Toast.show("xmark.octagon", "Écran introuvable"); return }
            let k = SCStreamConfiguration(), scale = g ? min(2, optN("cap.gifWidth") / r.width) : 2; (k.width, k.height) = Self.pixels(r, scale)
            k.sourceRect = r.offsetBy(dx: -d.frame.minX, dy: -d.frame.minY); k.minimumFrameInterval = CMTime(value: 1, timescale: g ? CMTimeScale(optI("cap.gifRate")) : 60)
            k.showsCursor = opt("cap.pointer"); k.capturesAudio = !g && opt("cap.sound"); k.excludesCurrentProcessAudio = false
            let s = SCStream(filter: SCContentFilter(display: d, excludingWindows: []), configuration: k, delegate: self), o = SCRecordingOutputConfiguration(); o.outputURL = u; o.outputFileType = .mp4
            do {
                try s.addRecordingOutput(SCRecordingOutput(configuration: o, delegate: self)); try await s.startCapture(); stream = s; frame(r)
                Toast.show("record.circle", g ? "GIF en cours" : "Film en cours", seconds: 86_400, button: "Arrêter") { self.stop() }
            } catch { on = false; clean(); Toast.show("xmark.octagon", "Enregistrement impossible") }
        }
    }
    private func frame(_ r: CGRect) { let v = Veil(Pick.flip(r).insetBy(dx: -4, dy: -4), Rectangle().stroke(.bad, lineWidth: 2)); v.sharingType = .none; v.orderFrontRegardless(); border = v }
    @MainActor private func showFace(_ r: CGRect) async {
        guard await AVCaptureDevice.requestAccess(for: .video), let d = AVCaptureDevice.default(for: .video), let i = try? AVCaptureDeviceInput(device: d) else {
            Toast.show("video.slash", "Caméra indisponible : film sans médaillon"); return
        }
        let s = AVCaptureSession(); s.addInput(i); cam = s; let f = Pick.flip(r), z = min(180, f.width / 3)
        let v = Veil(CGRect(x: f.maxX - z - 16, y: f.minY + 16, width: z, height: z), CameraLayer(session: s).clipShape(.circle).overlay(Circle().stroke(.white, lineWidth: 3))); v.orderFrontRegardless(); face = v
        DispatchQueue.global().async { s.startRunning() }
    }
    func stop() { guard on else { return }; Toast.dismiss(); let s = stream; stream = nil; Task { @MainActor in try? await s?.stopCapture() } }
    private func clean() { face?.close(); face = nil; border?.close(); border = nil; let c = cam; cam = nil; DispatchQueue.global().async { c?.stopRunning() } }
    func stream(_ s: SCStream, didStopWithError e: Error) { DispatchQueue.main.async { self.on = false; self.stream = nil; self.clean(); Toast.show("xmark.octagon", "L'enregistrement s'est arrêté") } }
    func recordingOutput(_ o: SCRecordingOutput, didFailWithError e: Error) { DispatchQueue.main.async { self.on = false; self.clean(); Toast.show("xmark.octagon", "Enregistrement impossible") } }
    func recordingOutputDidFinishRecording(_ o: SCRecordingOutput) { DispatchQueue.main.async {
        self.on = false; self.clean(); guard let u = self.file else { return }
            if self.gif {
                Gif.make(u, delete: true)
            } else {
                try? FileManager.default.createDirectory(at: Shots.folder, withIntermediateDirectories: true); let to = FileOps.free(Shots.folder, Shots.name("Film") + ".mp4")
                if (try? FileManager.default.moveItem(at: u, to: to)) != nil { Trim.show(to) }
            }
    } }
}
struct CameraLayer: NSViewRepresentable {
    let session: AVCaptureSession
    func makeNSView(context: Context) -> NSView { let v = NSView(), l = AVCaptureVideoPreviewLayer(session: session); l.videoGravity = .resizeAspectFill; v.layer = l; v.wantsLayer = true; return v }
    func updateNSView(_ v: NSView, context: Context) {}
}
enum Gif {
    /// Réduit la largeur jusqu'à passer sous la taille demandée.
    static func next(_ w: Double, bytes: Double, limit: Double) -> Double? { guard bytes > limit, w > 160 else { return nil }; return max(160, w * min(0.85, (limit / bytes).squareRoot() * 0.95)) }
    static func make(_ u: URL, delete: Bool = false) {
        Toast.show("photo.stack", "Création du GIF…", seconds: 120); let limit = optN("cap.gifMax") * 1e6, rate = optN("cap.gifRate"), first = optN("cap.gifWidth")
        try? FileManager.default.createDirectory(at: Shots.folder, withIntermediateDirectories: true); let to = FileOps.free(Shots.folder, Shots.name("GIF") + ".gif")
        Task { @MainActor in
            let ok = await Task.detached(priority: .userInitiated) { () -> Bool in
                var w: Double? = first, good = false
                while let x = w { good = await write(u, to, x, rate); guard good else { break }; w = next(x, bytes: FileOps.size(to), limit: limit) }
                return good }.value
            if delete { try? FileManager.default.removeItem(at: u) }; Toast.dismiss()
            guard ok else { Toast.show("xmark.octagon", "Le GIF n'a pas pu être créé"); return }
            Toast.show("photo.stack", "GIF prêt : \(Fmt.bytes(FileOps.size(to)))", seconds: 9, button: "Montrer") { NSWorkspace.shared.activateFileViewerSelecting([to]) }
        }
    }
    private static func write(_ u: URL, _ to: URL, _ w: Double, _ rate: Double) async -> Bool {
        let a = AVURLAsset(url: u); guard let t = try? await a.load(.duration), t.seconds > 0 else { return false }
        let n = max(1, Int(min(t.seconds, 120) * rate)), g = AVAssetImageGenerator(asset: a); g.appliesPreferredTrackTransform = true; g.maximumSize = CGSize(width: w, height: 0)
        g.requestedTimeToleranceBefore = .zero; g.requestedTimeToleranceAfter = CMTime(seconds: 0.5 / rate, preferredTimescale: 600)
        guard let d = CGImageDestinationCreateWithURL(to as CFURL, UTType.gif.identifier as CFString, n, nil) else { return false }
        CGImageDestinationSetProperties(d, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary); var count = 0
        for await r in g.images(for: (0..<n).map { CMTime(seconds: Double($0) / rate, preferredTimescale: 600) }) {
            if case .success(_, let i, _) = r {
                CGImageDestinationAddImage(d, i, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFUnclampedDelayTime: 1 / rate, kCGImagePropertyGIFDelayTime: 1 / rate]] as CFDictionary); count += 1
            }
        }
        return count > 0 && CGImageDestinationFinalize(d)
    }
    static func choose() { if let u = AskMore.files("Quelle vidéo convertir ?", many: false).first { make(u) } }
}
struct Trim: View {
    let url: URL
    @StateObject private var a = Box(0.0)
    @StateObject private var b = Box(1.0)
    @StateObject private var length = Box(1.0)
    @StateObject private var image = Box<CGImage?>(nil)
    static func show(_ u: URL) { ToolWindow.show("Couper un film", CGSize(width: 680, height: 540)) { Trim(url: u) } }
    var body: some View { VStack(alignment: .leading) {
        if let i = image.v { Image(decorative: i, scale: 1).resizable().scaledToFit().frame(maxWidth: .infinity, maxHeight: .infinity) } else { Spacer() }
            HStack {
                Text("Début \(Fmt.n(a.v, 3)) s").frame(width: 100, alignment: .leading); Slider(value: $a.v, in: 0...max(length.v, 0.1))
            }
            HStack {
                Text("Fin \(Fmt.n(b.v, 3)) s").frame(width: 100, alignment: .leading); Slider(value: $b.v, in: 0...max(length.v, 0.1))
            }
            HStack {
                Button("Lire le film") { NSWorkspace.shared.open(url) }; Button("Montrer") { NSWorkspace.shared.activateFileViewerSelecting([url]) }; Button("En GIF") { Gif.make(url) }
                Button("Texte de cette image") { if let i = image.v { Reader.read(i) } }; Spacer(); Button("Enregistrer la partie choisie") { cut() }.disabled(b.v - a.v < 0.1)
            }
        }.task { if let t = try? await AVURLAsset(url: url).load(.duration) { length.v = t.seconds; b.v = t.seconds; await still(0) } }.onChange(of: a.v) { _, t in Task { await still(t) } }.onChange(
            of: b.v
        ) { _, t in Task { await still(t) } }
    }
    private func still(_ t: Double) async {
        let g = AVAssetImageGenerator(asset: AVURLAsset(url: url)); g.appliesPreferredTrackTransform = true
        if let i = try? await g.image(at: CMTime(seconds: min(t, length.v - 0.05), preferredTimescale: 600)).image { image.v = i }
    }
    private func cut() {
        let to = FileOps.free(url.deletingLastPathComponent(), url.deletingPathExtension().lastPathComponent + " (coupé).mp4"),
            r = CMTimeRange(start: CMTime(seconds: a.v, preferredTimescale: 600), end: CMTime(seconds: b.v, preferredTimescale: 600))
        Task { @MainActor in
            guard let x = AVAssetExportSession(asset: AVURLAsset(url: url), presetName: AVAssetExportPresetPassthrough) else { return }; x.timeRange = r
            do {
                try await x.export(to: to, as: .mp4)
                Toast.show("scissors", "Partie enregistrée, l'original reste", seconds: 6, button: "Montrer") { NSWorkspace.shared.activateFileViewerSelecting([to]) }
            } catch { Toast.show("xmark.octagon", "Découpe impossible") }
        }
    }
}
var captureCommands: [Command] {
    [
        cmd("Capturer une zone", "camera.viewfinder", "capture ecran annoter") { Shots.zone() }, cmd("Capturer la fenêtre avec un fond", "macwindow", "capture marge") { Shots.window() },
        cmd("Capturer tout l'écran", "display", "capture") { Shots.screen() }, cmd("Capturer une longue page", "arrow.down.doc", "capture defilement") { Shots.long() },
        cmd("Capturer après un délai", "timer", "capture retard") { Shots.later() },
        cmd("Refaire la dernière capture", "arrow.clockwise", "capture meme zone") { Shots.again() }, cmd("Capturer à taille fixe", "ruler", "capture dimension") { Shots.fixed() },
        cmd("Bibliothèque de captures", "photo.on.rectangle", "captures recentes historique comparer chercher texte app") { ShotLibrary.show() },
        cmd("Annoter une image…", "pencil.tip.crop.circle", "editeur fleche flou") {
            if let u = AskMore.files("Quelle image ?", many: false).first, let i = Shots.load(u) { Editor.open(i, u.deletingPathExtension().lastPathComponent) }
        },
        cmd("Annoter l'image copiée", "doc.on.clipboard", "editeur presse-papiers") {
            if let i = NSImage(pasteboard: .general)?.cgImage(forProposedRect: nil, context: nil, hints: nil) { Editor.open(i, "Image copiée") } else { Toast.show("photo", "Aucune image copiée") }
        },
        cmd("Filmer une zone", "record.circle", "video enregistrer ecran") { Film.shared.toggle(gif: false) },
        cmd("Zone de l'écran en GIF", "photo.stack", "enregistrer anime") { Film.shared.toggle(gif: true) }, cmd("Vidéo en GIF…", "film", "convertir") { Gif.choose() },
        cmd("Couper une vidéo…", "scissors", "debut fin") { if let u = AskMore.files("Quelle vidéo ?", many: false).first { Trim.show(u) } },
        cmd("Tableau à l'écran vers Excel", "tablecells", "ocr texte colonnes") {
            Reader.ask { l in
                let t = Reader.table(l.map { ($0.0.string, $0.1) }); Clipboard.shared.copy(t); Reader.keep(t); Toast.show("tablecells", "Tableau copié, à coller dans Excel", seconds: 3)
            }
        },
        cmd("Traduire un texte à l'écran", "character.bubble", "ocr traduction") {
            Reader.ask { l in
                let s = Reader.text(l); Reader.keep(s)
                Task { @MainActor in if let t = await Translate.run(s) { ToolText.show("Traduction", t) } else { Toast.show("character.bubble", "Installe d'abord ces langues dans l'app Traduire") } }
            }
        },
        cmd("Lire un texte de l'écran à voix haute", "speaker.wave.2", "ocr voix") {
            Reader.ask { l in
                let s = Reader.text(l); Reader.keep(s); Reader.speak(s)
            }
        }, cmd("Textes lus récemment", "text.badge.checkmark", "ocr historique") { Reader.history() },
     cmd("Palette d'une zone de l'écran", "paintpalette", "couleurs image") { ScreenText.grab { Swatches.show($0) } }, cmd("Points d'un graphique à l'écran", "chart.xyaxis.line", "numeriser courbe") { ScreenText.grab { Trace.show($0) } }]
}
