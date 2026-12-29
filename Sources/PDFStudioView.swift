import PDFKit
import SwiftUI

// Fenêtre de l'atelier PDF : ouverture, onglets, et la grille des pages.

struct PDFStudioView: View {
    @ObservedObject var s: PDFStudio
    @StateObject private var over = Box(false)
    @StateObject private var key = Box("")

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            head
            Group {
                if s.opening {
                    VStack {
                        ProgressView(); Text("Ouverture…")
                    }.frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if let t = s.trouble {
                    wrong(t)
                } else if s.pages.isEmpty {
                    empty
                } else {
                    switch s.tab {
                    case .pages: PDFPagesTab(s: s)
                    case .text: PDFScanTab(s: s)
                    case .sign: PDFSignTab(s: s)
                    case .take: PDFTakeTab(s: s)
                    }
                }
            }
            .disabled(s.busy != nil)
            foot
        }
        .font(.bulle(size: 13))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .onDrop(of: [.fileURL], isTargeted: $over.v) { p in
            loadURLs(p) { if let u = $0.first { s.open(u) } }; return true
        }
    }

    private var head: some View {
        HStack(spacing: 12) {
            Picker("Onglet", selection: $s.tab) {
                Text("Pages").tag(PDFStudio.Tab.pages)
                Text("Texte").tag(PDFStudio.Tab.text)
                Text("Signer").tag(PDFStudio.Tab.sign)
                Text("Extraire").tag(PDFStudio.Tab.take)
            }.pickerStyle(.segmented).labelsHidden().fixedSize()
            if let u = s.url {
                Text(u.lastPathComponent).font(.bulle(size: 13, weight: .semibold)).lineLimit(1).truncationMode(.middle)
                if !s.pages.isEmpty { Text(s.pages.count == 1 ? tr("1 page") : trWith("{1} pages", s.pages.count)).opacity(0.7).fixedSize() }
            }
            Spacer(minLength: 0)
            Button("Ouvrir un PDF…") { choose() }.disabled(s.busy != nil)
        }
    }
    private var empty: some View {
        VStack(spacing: 10) {
            Image(systemName: "doc.richtext").font(.bulle(size: 40)).accessibilityHidden(true)
            Text("Glisse un PDF ici").font(.bulle(size: 17, weight: .semibold))
            Text(
                "Range, tourne, retire et numérote les pages, lis un scan, signe, reprends un tableau. Tout se fait sur ce Mac et l'original ne change pas."
            )
            .multilineTextAlignment(.center).opacity(0.75).frame(maxWidth: 470)
            Button("Choisir un PDF…") { choose() }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity).tile(18, active: over.v)
    }
    private func wrong(_ t: String) -> some View {
        VStack(spacing: 10) {
            Image(systemName: s.locked ? "lock.doc" : "exclamationmark.triangle").font(.bulle(size: 34)).accessibilityHidden(true)
            Text(t).font(.bulle(size: 15, weight: .semibold)).multilineTextAlignment(.center).frame(maxWidth: 460)
            if s.locked {
                HStack {
                    SecureField("Mot de passe du PDF", text: $key.v).textFieldStyle(.roundedBorder).frame(width: 220).onSubmit(unlock)
                    Button("Déverrouiller", action: unlock).disabled(key.v.isEmpty)
                }
                Text("Bulle ne garde pas ce mot de passe. La copie enregistrée reste protégée par le même.").font(.bulle(size: 11)).opacity(0.7)
            }
        }.frame(maxWidth: .infinity, maxHeight: .infinity).tile(18, active: over.v)
    }
    private func unlock() { if let u = s.url, !key.v.isEmpty { s.open(u, key.v); key.v = "" } }
    private func choose() { if let u = AskMore.files("Quel PDF ?", many: false).first { s.open(u) } }

    @ViewBuilder private var foot: some View {
        if let b = s.busy {
            HStack {
                ProgressView(value: min(1, max(0, b.part))).frame(maxWidth: 260).accessibilityLabel(b.name)
                Text(b.name).opacity(0.8)
                Spacer()
                Button("Arrêter") { s.cancel() }
            }
        } else if !s.pages.isEmpty {
            HStack {
                Button("Annuler le dernier changement") { s.undo() }.disabled(s.past.isEmpty)
                Spacer()
                Button("Enregistrer sous…") { s.saveAs() }
                Button("Enregistrer une copie") { s.save(s.pages.contains { !$0.marks.isEmpty } ? "signé" : "modifié") }.buttonStyle(
                    .borderedProminent)
            }
        }
    }
}

// MARK: - Pages

struct PDFPagesTab: View {
    @ObservedObject var s: PDFStudio
    @StateObject private var range = Box("")
    @StateObject private var target = Box<UUID?>(nil)

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 6) {
                tool("rotate.left", "Tourner à gauche") { s.turn(-90) }
                tool("rotate.right", "Tourner à droite") { s.turn(90) }
                tool("arrow.left", "Déplacer vers le début", !s.chosen.isEmpty) { s.shift(-1) }
                tool("arrow.right", "Déplacer vers la fin", !s.chosen.isEmpty) { s.shift(1) }
                tool("trash", "Retirer les pages choisies", !s.chosen.isEmpty) { s.remove() }
                Toggle("Numéroter les pages", isOn: $s.number).padding(.leading, 8).fixedSize()
                Spacer(minLength: 8)
                TextField("1-3, 7, 10-12", text: $range.v).textFieldStyle(.roundedBorder).frame(width: 150).onSubmit(extract)
                Button("Extraire", action: extract).disabled(range.v.isEmpty && s.chosen.isEmpty)
            }
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 124), spacing: 12)], spacing: 12) {
                    ForEach(Array(s.pages.enumerated()), id: \.element.id) { i, x in cell(i, x) }
                }.padding(2)
            }
            .onDrop(of: [.fileURL, .utf8PlainText], isTargeted: nil) { land($0, nil) }
            Text("Clique pour choisir, ⌘ ou ⇧ pour en prendre plusieurs, glisse pour changer l'ordre. Sans choix, tourner agit sur toutes les pages.")
                .font(.bulle(size: 11)).opacity(0.7).frame(maxWidth: .infinity, alignment: .leading)
        }
    }
    private func tool(_ symbol: String, _ name: String, _ on: Bool = true, _ act: @escaping () -> Void) -> some View {
        Button(action: act) { Image(systemName: symbol).font(.bulle(size: 14, weight: .medium)).frame(width: 32, height: 28).tile(9) }
            .buttonStyle(PressStyle()).disabled(!on).opacity(on ? 1 : 0.4).help(tr(name)).accessibilityLabel(tr(name))
    }
    /// Sans plage écrite, les pages choisies servent de plage.
    private func extract() {
        s.extract(range.v.isEmpty ? PDFPages.say(s.pages.indices.filter { s.chosen.contains(s.pages[$0].id) }) : range.v)
    }
    private func cell(_ i: Int, _ x: PDFItem) -> some View {
        let on = s.chosen.contains(x.id)
        return VStack(spacing: 5) {
            PDFThumb(thumbs: s.thumbs, page: x.source, turn: x.turn).frame(height: 150)
                .overlay(alignment: .bottom) {
                    if s.number, i > 0 || !opt("pdf.skipFirst") {
                        Text("\(i + 1) / \(s.pages.count)").font(.system(size: 7)).foregroundStyle(.black).padding(.horizontal, 3).background(
                            .white.opacity(0.8)
                        ).padding(.bottom, 2)
                    }
                }
            HStack(spacing: 4) {
                Text("\(i + 1)").font(.bulle(size: 12, weight: .semibold))
                if x.source != i { Text(trWith("était {1}", x.source + 1)).font(.bulle(size: 10)).opacity(0.65) }
                if !x.marks.isEmpty { Image(systemName: "signature").font(.bulle(size: 10)).accessibilityLabel("Signée") }
            }
        }
        .padding(8).frame(maxWidth: .infinity)
        .background(on ? Color.accentColor.opacity(0.4) : .clear, in: .rect(cornerRadius: 12)).tile(12)
        .overlay(alignment: .leading) {
            if target.v == x.id { Capsule().fill(Color.accentColor).frame(width: 4).padding(.vertical, 6).offset(x: -8) }
        }
        .contentShape(.rect)
        .onTapGesture { s.choose(x.id, NSEvent.modifierFlags) }
        .onDrag { NSItemProvider(object: x.id.uuidString as NSString) }
        .onDrop(
            of: [.fileURL, .utf8PlainText],
            isTargeted: Binding(get: { target.v == x.id }, set: { target.v = $0 ? x.id : target.v == x.id ? nil : target.v })
        ) { land($0, x.id) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(trWith("Page {1}", i + 1)).accessibilityValue(on ? tr("choisie") : "").accessibilityAddTraits(.isButton)
        .accessibilityAction { s.choose(x.id, .command) }
        .contextMenu {
            Button("Tourner à droite") {
                only(x); s.turn(90)
            }
            Button("Mettre au début") { if let f = s.pages.first { s.drop(x.id, before: f.id) } }
            Button("Mettre à la fin") { s.drop(x.id, before: nil) }
            Button("Retirer") {
                only(x); s.remove()
            }
        }
    }
    private func only(_ x: PDFItem) { if !s.chosen.contains(x.id) { s.chosen = [x.id] } }
    /// Une page glissée se range ici ; un fichier venu d'ailleurs s'ouvre à la place.
    private func land(_ p: [NSItemProvider], _ before: UUID?) -> Bool {
        if p.contains(where: { $0.hasItemConformingToTypeIdentifier("public.file-url") }) {
            loadURLs(p) { if let u = $0.first { s.open(u) } }; return true
        }
        guard let f = p.first(where: { $0.canLoadObject(ofClass: NSString.self) }) else { return false }
        _ = f.loadObject(ofClass: NSString.self) { t, _ in
            guard let id = (t as? String).flatMap(UUID.init(uuidString:)) else { return }
            DispatchQueue.main.async { withAnimation(Motion.spring(0.3)) { s.drop(id, before: before) } }
        }
        return true
    }
}

/// Une miniature, dessinée quand elle arrive à l'écran et oubliée quand elle en sort.
struct PDFThumb: View {
    final class Holder: ObservableObject {
        @Published var shot: PDFThumbs.Shot?
        var flag = StopFlag(), now = ""
    }
    @StateObject private var h = Holder()
    var thumbs: PDFThumbs?
    var page: Int
    var turn: Int
    var body: some View {
        Group {
            if let s = h.shot {
                Image(decorative: s.image, scale: 2).resizable().aspectRatio(contentMode: .fit).shadow(color: .black.opacity(0.3), radius: 2, y: 1)
            } else {
                RoundedRectangle(cornerRadius: 3).fill(.white.opacity(0.15)).aspectRatio(0.7, contentMode: .fit)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear { load() }
        .onDisappear {
            h.flag.raise(); h.shot = nil; h.now = ""
        }
        .onChange(of: "\(page) \(turn)") { load() }
    }
    private func load() {
        let want = "\(page) \(turn)"
        guard h.now != want else { return }
        h.flag.raise()
        let flag = StopFlag()
        h.flag = flag
        h.now = want
        thumbs?.get(page, turn: turn, side: 320, wanted: { !flag.up }) { [weak h] i in if !flag.up { h?.shot = i } }
    }
}

// MARK: - Texte

struct PDFScanTab: View {
    @ObservedObject var s: PDFStudio
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Rendre cherchable").font(.bulle(size: 20, weight: .bold))
            Text(
                "Un PDF scanné est une suite de photos : rien ne s'y cherche. Bulle lit le texte des pages qui n'en ont pas et pose les mots, invisibles, à leur place. Tu peux ensuite chercher, sélectionner et copier, et Spotlight retrouve le fichier."
            )
            Text(
                "La lecture se fait sur ce Mac, en français et en anglais, ou dans les langues choisies pour les captures. Compte moins d'une seconde par page, et une demi-minute de plus la toute première fois. Des mots mal imprimés ou écrits à la main seront faux : relis avant de copier."
            ).opacity(0.75)
            Button("Lire les pages et enregistrer une copie") { s.scan() }.buttonStyle(.borderedProminent).controlSize(.large)
            Text("Une page couchée se lit mal : tourne-la d'abord dans l'onglet « Pages ».").font(.bulle(size: 12)).opacity(0.7)
        }
        .fixedSize(horizontal: false, vertical: true).padding(22).frame(maxWidth: 620, alignment: .leading).tile(18)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
