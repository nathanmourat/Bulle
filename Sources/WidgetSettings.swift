import AppKit
import AVFoundation
import CoreImage
import ImageIO
import SwiftUI
import UniformTypeIdentifiers
import Vision

// Page « Widgets » des réglages.

// MARK: - Réglages

struct WidgetsTab: View {
    @ObservedObject var store = Widgets.shared
    @ObservedObject var scenes = Widgets.shared.scenes
    @ObservedObject var p = Prefs.shared
    var body: some View {
        Form {
            Section {
                Toggle("Afficher les widgets", isOn: $p.showWidgets)
                HStack {
                    Button("Ajouter une image…") { store.choose() }
                    Button("Coller l'image ou le lien") { store.paste() }
                    Button("Galerie…") { Gallery.show() }
                }
                HStack {
                    Button("Annuler") { store.undo() }
                    Button("Exporter…") { store.export() }
                    Button("Importer…") { store.importFile() }
                }
                Text(
                    "Glisse un widget pour le déplacer, tire son coin bas droit pour l'agrandir, clic droit pour le reste. ⌥ + clic, puis les flèches : au point près. ⇧ + glisser : recadrer une image zoomée."
                ).font(.caption).foregroundStyle(.secondary)
            }
            Section("Compositions") {
                ForEach(scenes.list) { s in
                    HStack {
                        Text(s.name); Text("\(s.list.count) widgets").foregroundStyle(.secondary); Spacer(); Button("Afficher") { store.apply(s) }
                        Button {
                            scenes.list.removeAll { $0.id == s.id }
                        } label: {
                            Image(systemName: "minus.circle")
                        }.buttonStyle(.plain)
                    }
                }
                Button("Enregistrer la composition actuelle…") { store.saveScene() }
            }
            ForEach(store.list) { w in WidgetRow(w: w) }
            OptRows(group: widgetOptions)
        }
        .formStyle(.grouped)
        .onDrop(of: [.fileURL], isTargeted: nil) { p in loadURLs(p) { store.add($0) }; return true }
    }
}

private struct WidgetRow: View {
    var w: ImageWidget
    @StateObject private var open = Box(false)
    private var store: Widgets { .shared }
    private func bind<T>(_ k: WritableKeyPath<ImageWidget, T>) -> Binding<T> {
        Binding(get: { w[keyPath: k] }, set: { v in store.change(w.id) { $0[keyPath: k] = v } })
    }
    var body: some View {
        Section {
            HStack {
                if w.isImage { Thumb(w: w) } else { Image(systemName: Tile.byID[w.kind]?.symbol ?? "square").frame(width: 44, height: 44) }
                TextField("Nom", text: bind(\.name)).labelsHidden()
                Button(open.v ? "Fermer" : "Régler…") { open.v.toggle() }
                Button { store.remove(w.id) } label: { Image(systemName: "minus.circle") }.buttonStyle(.plain).accessibilityLabel("Retirer \(w.name)")
            }
            if w.locked { Toggle("Verrouillé (les clics le traversent)", isOn: bind(\.locked)) }
            if open.v { details }
        }
    }
    @ViewBuilder private var details: some View {
        if w.kind == "compose" { Button("Modifier ce widget…") { MakerView.show(w) } }
        if w.isImage { image } else if let k = Tile.byID[w.kind], !k.hint.isEmpty {
            TextField(k.hint, text: bind(\.text), axis: .vertical).lineLimit(1...6)
            Text(k.help).font(.caption).foregroundStyle(.secondary)
        }
        HStack {
            number("Largeur", Binding(get: { w.width }, set: { v in store.change(w.id) { $0.resize(v, limit: Widgets.limit(nil)) } }))
            number("x", bind(\.x)); number("y", bind(\.y))
        }
        slider("Arrondi", bind(\.radius), 0...80, "\(Int(w.radius)) pt")
        slider("Opacité", bind(\.opacity), 0.15...1, "\(Int((w.opacity * 100).rounded())) %")
        Toggle("Au-dessus des fenêtres", isOn: bind(\.front))
        Toggle("Verrouiller (les clics le traversent)", isOn: bind(\.locked))
        Picker("Bureau virtuel", selection: bind(\.desk)) { Text("Tous").tag(0); ForEach(1..<max(Desk.state?.count ?? 1, w.desk) + 1, id: \.self) { Text("Bureau \($0)").tag($0) } }
        Toggle("Seulement sur un bureau virtuel", isOn: bind(\.oneSpace)).help("Après un redémarrage, il se pose sur le bureau affiché à ce moment-là.")
        HStack {
            Picker("Visible de", selection: bind(\.from)) { ForEach(0..<24, id: \.self) { Text("\($0) h") } }
            Picker("à", selection: bind(\.to)) { ForEach(0..<24, id: \.self) { Text("\($0) h") } }
        }
        Picker("Profil", selection: bind(\.profile)) { Text("Tous").tag(""); ForEach(Profiles.shared.list) { Text($0.name).tag($0.id.uuidString) } }
        TextField("Groupe", text: bind(\.group), prompt: Text("aucun"))
    }
    @ViewBuilder private var image: some View {
        HStack {
            Button("Changer…") { store.choose(replacing: w.id) }
            Button("Détourer") { store.cutOut(w.id) }
            Button("Alléger") { store.lighten(w.id) }
            Button(w.nightFile.isEmpty ? "Image de nuit…" : "Sans image de nuit") { if w.nightFile.isEmpty { store.chooseExtra(w.id, \.nightFile) } else { store.change(w.id) { $0.nightFile = "" } } }
        }
        Picker("Forme", selection: Binding(get: { w.shape }, set: { store.setShape(w.id, $0) })) { ForEach(ImageWidget.Shape.allCases, id: \.self) { Text(tr($0.name)) } }
        if w.shape == .custom { Button("Choisir le SVG de la forme…") { store.chooseExtra(w.id, \.maskFile) } }
        Picker("Filtre", selection: bind(\.filter)) { ForEach(ImageWidget.filters.indices, id: \.self) { Text(ImageWidget.filters[$0]).tag($0) } }
        Toggle("Teinter selon le fond d'écran", isOn: bind(\.tintWall))
        slider("Zoom", bind(\.zoom), 1...4, "×\(Fmt.n(w.zoom, 2))")
        if w.isImage { TextField("Description pour VoiceOver", text: bind(\.alt), prompt: Text(w.name)) }
        slider("Rotation", bind(\.angle), -180...180, "\(Int(w.angle))°")
        Toggle("Miroir", isOn: bind(\.mirror))
        slider("Vitesse", bind(\.speed), 0.1...2, "×\(Fmt.n(w.speed, 2))")
        Picker("Lecture", selection: bind(\.way)) { Text("Normale").tag(0); Text("À l'envers").tag(1); Text("Aller-retour").tag(2) }
        Toggle("Animer seulement au survol", isOn: bind(\.hoverPlay))
        Toggle("Animation en pause", isOn: bind(\.paused))
        Toggle("Suit légèrement le curseur", isOn: bind(\.parallax))
        Toggle("Contour", isOn: bind(\.rim))
        if w.rim {
            ColorPicker("Couleur du contour", selection: Binding(get: { (Opts.rgb(w.rimColor) ?? RGB()).color }, set: { c in store.change(w.id) { $0.rimColor = Opts.hex(RGB(c)) } }), supportsOpacity: false)
            slider("Épaisseur", bind(\.rimWidth), 0.5...12, "\(Fmt.n(w.rimWidth, 2)) pt")
        }
        slider("Ombre", bind(\.shadow), 0...1, "\(Int(w.shadow * 100)) %")
        Toggle("Cadre Polaroid", isOn: bind(\.polaroid))
        if w.polaroid { TextField("Légende", text: bind(\.caption)) }
        TextField("Au clic, ouvrir", text: bind(\.link), prompt: Text("une app, un site, un fichier ou une commande"))
        HStack {
            TextField("Diaporama", text: bind(\.slides), prompt: Text("dossier de photos"))
            Button("Dossier…") { if let u = AskMore.folder("Dossier de photos à faire défiler") { store.change(w.id) { $0.slides = u.path } } }
        }
        if !w.slides.isEmpty { slider("Chaque image", bind(\.every), 3...600, "\(Int(w.every)) s"); Toggle("Ordre au hasard", isOn: bind(\.shuffle)) }
    }
    private func number(_ t: String, _ v: Binding<Double>) -> some View { TextField(t, value: v, format: .number.precision(.fractionLength(0))) }
}

private struct Thumb: View {
    var w: ImageWidget
    @StateObject private var image = Box<CGImage?>(nil)
    var body: some View {
        ZStack { if let i = image.v { Image(i, scale: 2, label: Text(w.name)).resizable().scaledToFit() } }
            .frame(width: 44, height: 44)
            .task(id: w.file) { let u = w.url; image.v = await Task.detached { Picture(u).flatMap { $0.frame($0.index, 88) } }.value }
    }
}
