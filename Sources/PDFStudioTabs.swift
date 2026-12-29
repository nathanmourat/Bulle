import PDFKit
import SwiftUI

// Onglets « Signer » et « Extraire » : une page en grand, où l'on clique ou entoure.

/// Page montrée en grand. Dessine les signatures avec le même code que la copie enregistrée.
struct PDFCanvas: NSViewRepresentable {
    var shot: PDFThumbs.Shot?
    var marks: [PDFMark] = []
    var picked: UUID?
    var zone: CGRect?
    /// Clic à un endroit libre de la page, en points depuis son bas gauche.
    var onClick: ((CGPoint) -> Void)?
    /// Signature attrapée puis glissée ; `first` au début du geste.
    var onMove: ((UUID, CGVector, _ first: Bool) -> Void)?
    var onZone: ((CGRect?) -> Void)?

    final class V: NSView {
        var c = PDFCanvas()
        private var from: CGPoint?, last = CGPoint.zero, held: UUID?, moved = false
        override var mouseDownCanMoveWindow: Bool { false }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

        /// Place de la page dans la vue, et points de la vue par point de la page.
        var frame2: (rect: CGRect, k: CGFloat) {
            guard let s = c.shot?.size, s.width > 0, s.height > 0 else { return (.zero, 1) }
            let k = min((bounds.width - 12) / s.width, (bounds.height - 12) / s.height), w = s.width * k, h = s.height * k
            return (CGRect(x: (bounds.width - w) / 2, y: (bounds.height - h) / 2, width: w, height: h), k)
        }
        /// D'une signature posée sous une autre rotation vers la page telle qu'on la voit.
        private func shift(_ m: PDFMark) -> CGAffineTransform {
            guard let s = c.shot else { return .identity }
            return PDFPages.upright(media: s.media, crop: s.crop, rotation: m.rotation).concatenating(
                PDFPages.upright(media: s.media, crop: s.crop, rotation: s.rotation).inverted())
        }
        override func draw(_ dirty: NSRect) {
            guard let g = NSGraphicsContext.current?.cgContext, let s = c.shot else { return }
            let (r, k) = frame2
            guard r.width > 0, k > 0 else { return }
            g.saveGState()
            g.setShadow(offset: .zero, blur: 6, color: CGColor(gray: 0, alpha: 0.4))
            g.setFillColor(CGColor(gray: 1, alpha: 1))
            g.fill(r)
            g.restoreGState()
            g.interpolationQuality = .high
            g.draw(s.image, in: r)
            g.translateBy(x: r.minX, y: r.minY)
            g.scaleBy(x: k, y: k)
            for m in c.marks {
                g.saveGState()
                g.concatenate(shift(m))
                m.draw(g)
                if m.id == c.picked {
                    g.setStrokeColor(NSColor.controlAccentColor.cgColor); g.setLineWidth(1 / k); g.setLineDash(phase: 0, lengths: [4 / k, 3 / k])
                    g.stroke(m.whole.insetBy(dx: -3, dy: -3))
                }
                g.restoreGState()
            }
            if let z = c.zone {
                g.setFillColor(NSColor.controlAccentColor.withAlphaComponent(0.15).cgColor)
                g.fill(z)
                g.setStrokeColor(NSColor.controlAccentColor.cgColor)
                g.setLineWidth(1.5 / k)
                g.stroke(z)
            }
        }
        /// Point de la page sous la souris, ramené dans la page.
        func spot(_ e: NSEvent) -> CGPoint {
            let p = convert(e.locationInWindow, from: nil), (r, k) = frame2, s = c.shot?.size ?? .zero
            return CGPoint(x: min(s.width, max(0, (p.x - r.minX) / k)), y: min(s.height, max(0, (p.y - r.minY) / k)))
        }
        override func mouseDown(with e: NSEvent) {
            guard c.shot != nil, frame2.rect.contains(convert(e.locationInWindow, from: nil)) else { return }
            let p = spot(e)
            from = p
            last = p
            moved = false
            held = c.onMove == nil ? nil : c.marks.last { $0.whole.insetBy(dx: -4, dy: -4).applying(shift($0)).contains(p) }?.id
        }
        override func mouseDragged(with e: NSEvent) {
            guard let from else { return }
            let p = spot(e)
            guard moved || hypot(p.x - from.x, p.y - from.y) > 3 else { return }
            if let held {
                c.onMove?(held, CGVector(dx: p.x - last.x, dy: p.y - last.y), !moved)
            } else {
                c.onZone?(CGRect(x: min(from.x, p.x), y: min(from.y, p.y), width: abs(p.x - from.x), height: abs(p.y - from.y)))
            }
            moved = true
            last = p
        }
        override func mouseUp(with e: NSEvent) {
            defer { from = nil; held = nil }
            guard let from, !moved else { return }
            if let held { c.onMove?(held, .zero, false) } else if let f = c.onClick { f(from) } else { c.onZone?(nil) }
        }
    }
    func makeNSView(context: Context) -> V { let v = V(); updateNSView(v, context: context); return v }
    func updateNSView(_ v: V, context: Context) { v.c = self; v.needsDisplay = true }
}

/// Page en grand avec ses boutons pour passer à la suivante.
struct PDFBigPage: View {
    @ObservedObject var s: PDFStudio
    @StateObject private var shot = Box<PDFThumbs.Shot?>(nil)
    var picked: UUID?
    var zone: CGRect?
    var onSize: (PDFThumbs.Shot?) -> Void = { _ in }
    var onClick: ((CGPoint) -> Void)?
    var onMove: ((UUID, CGVector, Bool) -> Void)?
    var onZone: ((CGRect?) -> Void)?
    var body: some View {
        let x = s.pages[safe: s.at]
        VStack(spacing: 8) {
            PDFCanvas(shot: shot.v, marks: x?.marks ?? [], picked: picked, zone: zone, onClick: onClick, onMove: onMove, onZone: onZone)
                .background(Look.ink.opacity(0.06), in: .rect(cornerRadius: 14))
                .accessibilityElement().accessibilityLabel(trWith("Page {1}", s.at + 1))
            HStack(spacing: 14) {
                step("chevron.left", "Page précédente", -1)
                Text(trWith("Page {1} sur {2}", s.at + 1, s.pages.count)).monospacedDigit().frame(minWidth: 120)
                step("chevron.right", "Page suivante", 1)
            }
        }
        .onAppear { load() }
        .onChange(of: "\(x?.source ?? -1) \(x?.turn ?? 0)") { load() }
    }
    private func step(_ symbol: String, _ name: String, _ d: Int) -> some View {
        let on = s.pages.indices.contains(s.at + d)
        return Button {
            s.at += d
        } label: {
            Image(systemName: symbol).font(.bulle(size: 13, weight: .semibold)).frame(width: 32, height: 26).tile(9)
        }
        .buttonStyle(PressStyle()).disabled(!on).opacity(on ? 1 : 0.4).help(tr(name)).accessibilityLabel(tr(name))
    }
    private func load() {
        guard let x = s.pages[safe: s.at] else { return }
        s.thumbs?.get(x.source, turn: x.turn, side: 1500) { i in
            guard s.pages[safe: s.at]?.source == x.source, s.pages[safe: s.at]?.turn == x.turn else { return }
            shot.v = i
            onSize(i)
        }
    }
}

// MARK: - Signer

struct PDFSignTab: View {
    @ObservedObject var s: PDFStudio
    @ObservedObject private var bell = SignatureBook.bell
    @StateObject private var ink = Box<Signature?>(nil)
    @StateObject private var shut = Box(false)
    @StateObject private var blue = Box(false)
    @StateObject private var told = Box(false)
    @StateObject private var note = Box("")
    @StateObject private var wide = Box(optN("pdf.signWidth"))
    @StateObject private var picked = Box<UUID?>(nil)
    @StateObject private var page = Box<PDFThumbs.Shot?>(nil)

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            PDFBigPage(s: s, picked: picked.v, onSize: { page.v = $0 }, onClick: { place($0) }, onMove: move)
            VStack(alignment: .leading, spacing: 12) {
                if let i = ink.v {
                    ready(i)
                } else if shut.v {
                    Text("Ta signature est protégée.").font(.bulle(size: 14, weight: .semibold))
                    Button("Déverrouiller") { load(ask: true) }.buttonStyle(.borderedProminent)
                } else {
                    Text("Aucune signature enregistrée.").font(.bulle(size: 14, weight: .semibold))
                    Text("Trace-la à la souris, ou prends en photo ta signature sur une feuille blanche. Elle reste chiffrée sur ce Mac.")
                        .opacity(0.75)
                    Button("Créer ma signature…") { SignatureView.show() }.buttonStyle(.borderedProminent)
                }
                Spacer(minLength: 0)
                Text(
                    "C'est une image posée sur la page. Elle n'a pas la valeur d'une signature électronique certifiée : certains organismes l'acceptent, d'autres non."
                )
                .font(.bulle(size: 11)).opacity(0.7)
            }
            .fixedSize(horizontal: false, vertical: false).frame(width: 270, alignment: .leading)
        }
        .onAppear { load(ask: false) }
        .onChange(of: bell.v) { load(ask: true) }
        .onChange(of: s.at) { picked.v = nil }
    }

    @ViewBuilder private func ready(_ i: Signature) -> some View {
        SignaturePreview(ink: i, blue: blue.v).frame(height: 84).frame(maxWidth: .infinity)
        Text("Clique dans la page à l'endroit où signer. Glisse la signature pour la déplacer.")
        Picker(
            "Encre",
            selection: Binding(
                get: { blue.v },
                set: { v in
                    blue.v = v; edit { $0.blue = v }
                })
        ) {
            Text("Noire").tag(false); Text("Bleue").tag(true)
        }.pickerStyle(.segmented)
        HStack {
            Text("Largeur")
            Slider(
                value: Binding(
                    get: { wide.v },
                    set: { v in
                        wide.v = v; edit { size(&$0, v) }
                    }), in: 15...120
            ).accessibilityLabel("Largeur de la signature")
            Text("\(Int(wide.v)) mm").monospacedDigit().frame(width: 50, alignment: .trailing)
        }
        Toggle(
            "Ajouter une mention",
            isOn: Binding(
                get: { told.v },
                set: { v in
                    told.v = v; if v, note.v.isEmpty { note.v = Self.mention() }; edit { $0.note = v ? note.v : "" }
                }))
        if told.v {
            TextField(
                "Fait à …, le …",
                text: Binding(
                    get: { note.v },
                    set: { v in
                        note.v = v; edit { $0.note = v }
                    })
            ).textFieldStyle(.roundedBorder)
        }
        Button("Poser en bas à droite") {
            guard let p = page.v?.size else { return }
            place(CGPoint(x: p.width - wide.v * 72 / 25.4 / 2 - 48, y: 70 + wide.v * 72 / 25.4 * i.ratio / 2))
        }.disabled(page.v == nil)
        let l = s.pages[safe: s.at]?.marks ?? []
        if !l.isEmpty {
            Button("Retirer la signature") {
                let id = picked.v ?? l.last?.id
                s.mark { $0.removeAll { $0.id == id } }
                picked.v = nil
            }
        }
        Button("Changer ma signature…") { SignatureView.show() }
    }

    /// « Fait à Saint-Denis, le 28 décembre 2026 », ou la date seule si aucune ville n'est connue : la phrase va telle quelle sur le document.
    static func mention(_ d: Date = Date(), city: String = optS("pdf.city").nilIfEmpty ?? Prefs.shared.city) -> String {
        let day = d.formatted(.dateTime.day().month(.wide).year().locale(Lang.french ? Locale(identifier: "fr_FR") : .current)),
            city = city.trimmingCharacters(in: .whitespacesAndNewlines)
        return city.isEmpty ? trWith("Le {1}", day) : trWith("Fait à {1}, le {2}", city, day)
    }
    private func load(ask: Bool) {
        shut.v = SignatureBook.exists && opt("pdf.signLock") && !ask
        guard !shut.v else { ink.v = nil; return }
        SignatureBook.use {
            ink.v = $0; shut.v = $0 == nil && SignatureBook.exists && opt("pdf.signLock")
        }
    }
    private func size(_ m: inout PDFMark, _ mm: Double) {
        let w = mm * 72 / 25.4, h = w * m.ink.ratio
        m.rect = CGRect(x: m.rect.midX - w / 2, y: m.rect.midY - h / 2, width: w, height: h)
    }
    private func place(_ p: CGPoint) {
        guard let i = ink.v, let shot = page.v else { return }
        var m = PDFMark(rect: CGRect(origin: p, size: .zero), rotation: shot.rotation, ink: i, blue: blue.v, note: told.v ? note.v : "")
        size(&m, wide.v)
        let put = m.inside(shot.size)
        s.mark { $0.append(put) }
        picked.v = put.id
    }
    /// Change la signature choisie, et la garde dans la page si elle a grandi.
    private func edit(_ f: (inout PDFMark) -> Void) {
        s.mark(quiet: true) { l in
            guard let i = l.firstIndex(where: { $0.id == picked.v }) else { return }
            f(&l[i])
            if let p = page.v, p.rotation == l[i].rotation { l[i] = l[i].inside(p.size) }
        }
    }
    /// Le déplacement vu à l'écran, ramené dans le sens où la signature a été posée.
    private func move(_ id: UUID, _ d: CGVector, _ first: Bool) {
        picked.v = id
        if let m = s.pages[safe: s.at]?.marks.first(where: { $0.id == id }) { wide.v = min(120, max(15, m.rect.width * 25.4 / 72)); blue.v = m.blue }
        guard d.dx != 0 || d.dy != 0 else { return }
        s.mark(quiet: !first) { l in
            guard let i = l.firstIndex(where: { $0.id == id }), let now = page.v?.rotation else { return }
            let t = CGAffineTransform(rotationAngle: CGFloat(l[i].rotation - now) * .pi / 180), v = CGPoint(x: d.dx, y: d.dy).applying(t.inverted())
            l[i].rect.origin.x += v.x
            l[i].rect.origin.y += v.y
        }
    }
}

// MARK: - Extraire

struct PDFTakeTab: View {
    @ObservedObject var s: PDFStudio
    @StateObject private var zone = Box<CGRect?>(nil)
    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            PDFBigPage(s: s, zone: zone.v, onZone: { zone.v = $0.flatMap { $0.width > 6 && $0.height > 6 ? $0 : nil } })
            VStack(alignment: .leading, spacing: 10) {
                Text("Tableau").font(.bulle(size: 15, weight: .bold))
                Text(
                    "Entoure le tableau à la souris, ou laisse Bulle chercher le plus grand de la page. Si la page est un scan, son texte est lu d'abord."
                ).opacity(0.8)
                Button(zone.v == nil ? "Lire le tableau de cette page" : "Lire la zone entourée") {
                    let u = s.url, n = s.at + 1
                    s.table(zone.v) { g in if !g.isEmpty { PDFTableView.show(g, u, n) } }
                }.buttonStyle(.borderedProminent)
                if zone.v != nil { Button("Oublier la zone") { zone.v = nil } }
                Divider().padding(.vertical, 6)
                Text("Images").font(.bulle(size: 15, weight: .bold))
                Text("Toutes les images du PDF dans un dossier, à côté de lui. Les photos sortent sans être recompressées.").opacity(0.8)
                Button("Extraire les images") { s.images() }
                Divider().padding(.vertical, 6)
                Text("Données cachées").font(.bulle(size: 15, weight: .bold))
                Text("Auteur, logiciel, dates, fichiers joints.").opacity(0.8)
                Button("Voir et retirer…") { if let u = s.url { HiddenDataView.show([u], s.password) } }
                Spacer(minLength: 0)
            }.frame(width: 270, alignment: .leading)
        }
        .onChange(of: s.at) { zone.v = nil }
    }
}

/// Le tableau lu, à vérifier avant de le copier.
struct PDFTableView: View {
    @StateObject private var comma = Box(opt("pdf.comma"))
    var grid: [[String]]
    var url: URL?
    var page: Int
    static func show(_ g: [[String]], _ u: URL?, _ page: Int) {
        ToolWindow.show("Tableau du PDF", CGSize(width: 720, height: 480)) { PDFTableView(grid: g, url: u, page: page) }
    }
    private var cells: [[String]] { comma.v ? grid.map { $0.map(PDFTable.comma) } : grid }
    var body: some View {
        let l = Array(cells.prefix(200))
        VStack(alignment: .leading, spacing: 10) {
            Text(
                trWith(
                    "{1} lignes, {2} colonnes. Relis avant d'utiliser : les cases sur deux lignes et les titres à cheval sont mal rendus.",
                    grid.count, grid.first?.count ?? 0)
            ).fixedSize(horizontal: false, vertical: true)
            ScrollView([.horizontal, .vertical]) {
                Grid(alignment: .leading, horizontalSpacing: 0, verticalSpacing: 0) {
                    ForEach(l.indices, id: \.self) { r in
                        GridRow {
                            ForEach(l[r].indices, id: \.self) { c in
                                Text(l[r][c]).font(.bulle(size: 12, weight: r == 0 ? .semibold : .regular)).lineLimit(1)
                                    .frame(maxWidth: 260, alignment: .leading).fixedSize()
                                    .padding(.horizontal, 8).padding(.vertical, 4).frame(maxWidth: .infinity, alignment: .leading)
                                    .background { Rectangle().fill(r % 2 == 0 ? Look.ink.opacity(0.07) : .clear) }
                            }
                        }
                    }
                }.padding(6)
            }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).tile(12)
            if grid.count > l.count {
                Text(trWith("Les {1} premières lignes sont montrées ; tout est copié.", l.count)).font(.bulle(size: 11)).opacity(0.7)
            }
            HStack {
                Toggle("Points décimaux en virgules", isOn: $comma.v)
                Spacer()
                Button("Enregistrer en CSV") { csv() }
                Button("Copier pour Excel") {
                    Self.copy(cells); Toast.show("doc.on.doc", "Tableau copié, à coller dans Excel", seconds: 3)
                }.buttonStyle(.borderedProminent)
            }
        }.font(.bulle(size: 13))
    }
    static func copy(_ g: [[String]], _ p: NSPasteboard? = nil) {
        #if DEBUG
        if Unseen.on, p == nil { return }
        #endif
        guard let p else { Clipboard.shared.copy(PDFTable.tabs(g)); return }
        p.clearContents()
        p.setString(PDFTable.tabs(g), forType: .string)
    }
    private func csv() {
        let u = url ?? FileManager.default.homeDirectoryForCurrentUser.appending(path: "Downloads/PDF.pdf")
        let to = FileOps.free(
            u.deletingLastPathComponent(), u.deletingPathExtension().lastPathComponent + " " + trWith("tableau page {1}", page) + ".csv")
        do {
            try Data(PDFTable.csv(cells).utf8).write(to: to, options: .atomic)
            PDFStudio.told(to, "Tableau enregistré : {1}")
        } catch {
            Toast.show("xmark.octagon", PDFTrouble.text(error), seconds: 7)
        }
    }
}
