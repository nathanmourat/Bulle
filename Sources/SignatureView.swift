import SwiftUI

/// Fenêtre « Ma signature » : tracer à la souris, ou partir d'une photo.
struct SignatureView: View {
    @StateObject private var strokes = Box<[[CGPoint]]>([])
    @StateObject private var photo = Box<Signature?>(nil)
    @StateObject private var over = Box(false)
    @StateObject private var saved = Box<Signature?>(nil)
    @StateObject private var trouble = Box("")
    static let pen = 2.6
    static func show() { ToolWindow.show("Ma signature", CGSize(width: 560, height: 500)) { SignatureView() } }

    private var ink: Signature? { photo.v ?? Signature(strokes: strokes.v, pen: Self.pen) }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Signe dans le cadre, bouton de la souris ou du trackpad enfoncé.").font(.bulle(size: 13, weight: .semibold))
            SignaturePad(strokes: $strokes.v, photo: $photo.v).frame(height: 200)
                .background(.white, in: .rect(cornerRadius: 14)).overlay(
                    RoundedRectangle(cornerRadius: 14).strokeBorder(Look.ink.opacity(over.v ? 0.9 : 0.25), lineWidth: over.v ? 3 : 1)
                )
                .accessibilityElement().accessibilityLabel("Cadre où tracer la signature")
                .onDrop(of: [.fileURL], isTargeted: $over.v) { p in
                    loadURLs(p) { if let u = $0.first { read(u) } }; return true
                }
            HStack {
                Button("Effacer le tracé") {
                    strokes.v = []; photo.v = nil; trouble.v = ""
                }.disabled(strokes.v.isEmpty && photo.v == nil)
                Button("Partir d'une photo…") {
                    if let u = AskMore.files("Photo de ta signature sur une feuille blanche", many: false).first { read(u) }
                }
                Spacer()
                Button("Enregistrer ma signature") { save() }.buttonStyle(.borderedProminent).disabled(ink == nil)
            }
            if !trouble.v.isEmpty {
                Label(trouble.v, systemImage: "exclamationmark.triangle").foregroundStyle(Color.bad).fixedSize(horizontal: false, vertical: true)
            }
            Text(
                "Pour une photo : feuille blanche, stylo foncé, sans rien d'autre dans l'image. Le papier est retiré et le trait devient noir ou bleu. Tu peux aussi glisser la photo dans le cadre."
            ).font(.bulle(size: 12)).opacity(0.75)
            Divider()
            if let s = saved.v {
                HStack {
                    SignaturePreview(ink: s, blue: false).frame(width: 170, height: 64)
                    Text("Signature enregistrée")
                    Spacer()
                    Button("Supprimer") {
                        if AskMore.confirm("Supprimer ta signature ?", "Les PDF déjà signés ne changent pas.", ok: "Supprimer", danger: true) {
                            SignatureBook.erase(); saved.v = nil
                        }
                    }
                }
            } else if SignatureBook.exists {
                Button("Voir ma signature enregistrée") { SignatureBook.use { saved.v = $0 } }
            } else {
                Text("Aucune signature enregistrée pour l'instant.").opacity(0.7)
            }
            Text(
                "Elle est chiffrée sur ce Mac, avec une clé rangée dans ton trousseau. C'est une image : elle n'a pas la valeur d'une signature électronique certifiée."
            ).font(.bulle(size: 11)).opacity(0.7)
        }
        .font(.bulle(size: 13)).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
    private func read(_ u: URL) {
        trouble.v = ""
        DispatchQueue.global(qos: .userInitiated).async {
            let opts =
                [
                    kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                    kCGImageSourceThumbnailMaxPixelSize: 1600
                ] as CFDictionary
            let
                i = CGImageSourceCreateWithURL(u as CFURL, nil).flatMap { s in
                    CGImageSourceCopyPropertiesAtIndex(s, 0, nil) == nil ? nil : CGImageSourceCreateThumbnailAtIndex(s, 0, opts)
                }, s = i.flatMap(Signature.init(photo:))
            DispatchQueue.main.async {
                photo.v = s
                if s == nil {
                    trouble.v = tr(
                        i == nil
                            ? "Bulle n'arrive pas à lire cette image."
                            : "Aucun trait net trouvé. Reprends la photo de près, sur une feuille blanche, sans ombre forte.")
                } else {
                    strokes.v = []
                }
            }
        }
    }
    private func save() {
        guard let i = ink else { return }
        guard SignatureBook.write(i) else {
            trouble.v = tr("La signature n'a pas pu être enregistrée : le trousseau a refusé la clé, ou le disque est plein."); return
        }
        saved.v = i
        strokes.v = []
        photo.v = nil
        Toast.show("signature", "Signature enregistrée", seconds: 3)
    }
}

/// La signature, dessinée sur fond clair.
struct SignaturePreview: View {
    var ink: Signature
    var blue: Bool
    var body: some View {
        Canvas { c, size in
            c.withCGContext { g in
                let w = min(size.width - 16, (size.height - 12) / max(0.01, ink.ratio)), h = w * ink.ratio
                guard w > 0 else { return }
                g.translateBy(x: 0, y: size.height)
                g.scaleBy(x: 1, y: -1)
                ink.draw(
                    g, in: CGRect(x: (size.width - w) / 2, y: (size.height - h) / 2, width: w, height: h), blue ? Signature.blue : Signature.black)
            }
        }
        .background(.white, in: .rect(cornerRadius: 10)).accessibilityElement().accessibilityLabel("Aperçu de la signature")
    }
}

struct SignaturePad: NSViewRepresentable {
    @Binding var strokes: [[CGPoint]]
    @Binding var photo: Signature?
    final class V: NSView {
        var strokes: [[CGPoint]] = [], photo: Signature?, change: ([[CGPoint]]) -> Void = { _ in }
        override var mouseDownCanMoveWindow: Bool { false }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        private func point(_ e: NSEvent) -> CGPoint {
            let p = convert(e.locationInWindow, from: nil)
            return CGPoint(x: min(bounds.maxX, max(0, p.x)), y: min(bounds.maxY, max(0, p.y)))
        }
        override func mouseDown(with e: NSEvent) { photo = nil; strokes.append([point(e)]); needsDisplay = true }
        override func mouseDragged(with e: NSEvent) {
            guard let l = strokes.last?.last else { return }
            let p = point(e)
            guard hypot(p.x - l.x, p.y - l.y) >= 1, strokes[strokes.count - 1].count < 5000 else { return }
            strokes[strokes.count - 1].append(p)
            needsDisplay = true
        }
        override func mouseUp(with e: NSEvent) { change(strokes) }
        override func draw(_ dirty: NSRect) {
            guard let g = NSGraphicsContext.current?.cgContext else { return }
            if let p = photo {
                let w = min(bounds.width - 40, (bounds.height - 30) / max(0.01, p.ratio)), h = w * p.ratio
                p.draw(g, in: CGRect(x: (bounds.width - w) / 2, y: (bounds.height - h) / 2, width: w, height: h), Signature.black)
                return
            }
            g.setFillColor(CGColor(gray: 0, alpha: 0.18))
            g.fill(CGRect(x: 30, y: bounds.height * 0.25, width: bounds.width - 60, height: 1))
            g.setStrokeColor(Signature.black)
            g.setLineWidth(SignatureView.pen)
            g.setLineCap(.round)
            g.setLineJoin(.round)
            for s in strokes { g.addPath(Signature.path(s)); g.strokePath() }
        }
    }
    func makeNSView(context: Context) -> V { let v = V(); updateNSView(v, context: context); return v }
    func updateNSView(_ v: V, context: Context) {
        v.strokes = strokes
        v.photo = photo
        v.change = { l in
            photo = nil; strokes = l
        }      // tracer remplace la photo
        v.needsDisplay = true
    }
}
