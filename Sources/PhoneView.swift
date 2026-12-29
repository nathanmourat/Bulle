import SwiftUI

/// Fenêtre « Pont avec mon téléphone ». Le serveur vit exactement aussi longtemps qu'elle.
struct PhoneView: View {
    static let size = CGSize(width: 800, height: 640), tiny = CGSize(width: 330, height: 108)
    @ObservedObject var b: PhoneBridge
    @StateObject private var over = Box(false)
    @StateObject private var marks = Box(optS("phone.marks"))
    @StateObject private var reading = Box<UUID?>(nil)
    /// Demande affichée depuis assez longtemps pour qu'un clic lui soit bien destiné.
    @StateObject private var settled = Box("")

    var body: some View {
        Group { if b.small { strip } else { full } }
            .font(.bulle(size: 13))
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .onAppear { if b.state == .off { b.start() } }
            .onDisappear { b.stop() }
    }
    private var full: some View {
        HStack(alignment: .top, spacing: 18) {
            VStack(alignment: .leading, spacing: 12) { link }.frame(width: 262, alignment: .leading)
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    give; got; tele
                }
            }
        }
        .onDrop(of: [.fileURL], isTargeted: $over.v) { p in
            loadURLs(p, then: b.add); return true
        }
    }

    // MARK: Le code

    @ViewBuilder private var link: some View {
        if let d = b.devices.first(where: { $0.state == .waiting }) {
            asks(d)
        } else {
            switch b.state {
            case .on(let u): code(u)
            case .starting, .off: Text("Ouverture du pont…").frame(maxWidth: .infinity, minHeight: 240)
            case .idle: closed("moon.zzz", tr("Pont coupé après un temps sans échange."))
            case .wrong(let t): closed("wifi.exclamationmark", t)
            }
        }
        ForEach(b.devices.filter { $0.state == .welcome }) { d in
            HStack {
                Label(d.name, systemImage: "checkmark.circle.fill").foregroundStyle(Color.good)
                Spacer()
                Button("Déconnecter") { b.answer(d, false) }.controlSize(.small)
            }
        }
        if b.places.count > 1, b.state != .idle {
            Picker("Réseau", selection: Binding(get: { b.place }, set: { b.use($0) })) {
                ForEach(b.places) { Text("\($0.label), \($0.ip)").tag($0.ip) }
            }.font(.bulle(size: 12))
        }
        Spacer(minLength: 0)
        Text(
            "L'échange n'est pas chiffré : quelqu'un du même réseau pourrait le lire, ou se faire passer pour ton téléphone. Évite un Wi-Fi public, prends le tien ou le partage de connexion du téléphone."
        )
        .font(.bulle(size: 11)).opacity(0.75).fixedSize(horizontal: false, vertical: true)
        Text("Fermer cette fenêtre coupe tout.").font(.bulle(size: 11, weight: .semibold)).opacity(0.75)
    }
    private func code(_ u: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            QRView(text: u).frame(width: 214, height: 214).padding(12).background(.white, in: .rect(cornerRadius: 18)).frame(maxWidth: .infinity)
            Text("Scanne ce code avec l'appareil photo du téléphone, sur le même réseau.").fontWeight(.semibold).fixedSize(
                horizontal: false, vertical: true)
            Text(
                "Rien à installer. Si la page ne s'ouvre pas, ce Wi-Fi sépare peut-être les appareils : utilise le partage de connexion du téléphone."
            )
            .font(.bulle(size: 12)).opacity(0.75).fixedSize(horizontal: false, vertical: true)
        }
    }
    private func asks(_ d: PhoneDevice) -> some View {
        let first = b.devices.first?.id == d.id
        return VStack(alignment: .leading, spacing: 10) {
            Text(first ? trWith("« {1} » veut se connecter", d.name) : trWith("Un autre appareil demande à entrer : « {1} »", d.name))
                .font(.bulle(size: 16, weight: .bold)).fixedSize(horizontal: false, vertical: true)
            Text(d.code).font(.bulle(size: 44, weight: .bold)).monospacedDigit().kerning(6).frame(maxWidth: .infinity)
                .accessibilityLabel(trWith("Code {1}", d.code.map(String.init).joined(separator: " ")))
            Text("Accepte seulement si ton téléphone affiche ce code.").fontWeight(.semibold).fixedSize(horizontal: false, vertical: true)
            if b.devices.contains(where: { $0.state == .welcome }) {
                Text("Si tu n'as pas scanné le code avec un deuxième appareil, refuse.").fixedSize(horizontal: false, vertical: true)
            }
            Text(trWith("Adresse {1}", d.ip)).font(.bulle(size: 11)).opacity(0.75)
            // Après le premier appareil, « Refuser » devient le grand bouton, même quand la fenêtre n'est pas devant et perd ses couleurs.
            if first {
                HStack {
                    Button("Refuser") { b.answer(d, false) }
                    Button("Accepter") { b.answer(d, true) }.buttonStyle(.borderedProminent)
                }
            } else {
                Group {
                    Button {
                        b.answer(d, false)
                    } label: {
                        Text("Refuser").frame(maxWidth: .infinity)
                    }.buttonStyle(.borderedProminent).controlSize(.large)
                    Button("Accepter") { b.answer(d, true) }.controlSize(.small)
                }.disabled(settled.v != d.id)
            }
        }
        .padding(16).frame(maxWidth: .infinity, minHeight: 240, alignment: .leading).tile(18)
        .task(id: d.id) {
            // Une nouvelle question à la même place ne reçoit pas le clic destiné à la précédente.
            try? await Task.sleep(for: .seconds(1))
            if !Task.isCancelled { settled.v = d.id }
        }
    }
    private func closed(_ symbol: String, _ t: String) -> some View {
        VStack(spacing: 12) {
            Image(systemName: symbol).font(.bulle(size: 34)).accessibilityHidden(true)
            Text(t).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            Button("Rouvrir le pont") { b.start() }.buttonStyle(.borderedProminent)
        }.padding(14).frame(maxWidth: .infinity, minHeight: 240).tile(18)
    }

    // MARK: Échanges

    private func title(_ s: String) -> some View { Text(tr(s)).font(.bulle(size: 15, weight: .bold)) }
    private var give: some View {
        VStack(alignment: .leading, spacing: 10) {
            title("Vers le téléphone")
            if b.shares.isEmpty { Text("Glisse des fichiers dans cette fenêtre. Leur lien apparaît aussitôt sur le téléphone.").opacity(0.75) }
            ForEach(b.shares) { s in
                HStack {
                    Image(systemName: s.text == nil ? s.picture ? "photo" : "doc" : "text.quote").frame(width: 20).accessibilityHidden(true)
                    Text(s.text.map { String($0.prefix(80)).replacingOccurrences(of: "\n", with: " ") } ?? s.name).lineLimit(1).truncationMode(
                        .middle)
                    Spacer()
                    Text(Fmt.bytes(Double(s.size))).opacity(0.6)
                    Button {
                        b.remove(s)
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                    }.buttonStyle(PressStyle()).accessibilityLabel(trWith("Ne plus proposer {1}", s.name)).help(tr("Ne plus proposer"))
                }
            }
            HStack {
                Button("Choisir…") { b.add(AskMore.files("Que veux-tu envoyer sur le téléphone ?")) }
                Button("La dernière copie") { b.addCopy() }
                Button("L'étagère") { b.addShelf() }
            }
        }.padding(14).frame(maxWidth: .infinity, alignment: .leading).tile(18, active: over.v)
    }
    private var got: some View {
        VStack(alignment: .leading, spacing: 10) {
            title("Reçu du téléphone")
            if let m = b.moving {
                HStack {
                    Text(m.name).lineLimit(1).truncationMode(.middle)
                    ProgressView(value: min(1, max(0, m.part))).frame(maxWidth: 140).accessibilityLabel(m.name)
                }
            }
            if b.got.isEmpty, b.moving == nil {
                Text(
                    optI("phone.to") == 0
                        ? "Les photos et les fichiers arrivent dans Téléchargements, ou le dossier choisi dans les réglages, et sur l'étagère. Un texte va dans le presse-papiers."
                        : "Les photos et les fichiers arrivent dans Téléchargements, ou le dossier choisi dans les réglages. Un texte va dans le presse-papiers."
                ).opacity(0.75).fixedSize(horizontal: false, vertical: true)
            }
            ForEach(b.got) { g in
                HStack {
                    switch g {
                    case .file(let id, let u):
                        Image(systemName: "arrow.down.doc").frame(width: 20).accessibilityHidden(true)
                        Text(u.lastPathComponent).lineLimit(1).truncationMode(.middle)
                        Spacer()
                        if FileOps.kind(u) == "Images" {
                            Button(reading.v == id ? "Lecture…" : "Lire le texte") { read(id, u) }.disabled(reading.v != nil).help(
                                tr("Le texte de la photo s'ajoute à la note « Photos du téléphone »"))
                        }
                        Button("Montrer") { NSWorkspace.shared.activateFileViewerSelecting([u]) }
                    case .text(_, let t):
                        Image(systemName: "text.quote").frame(width: 20).accessibilityHidden(true)
                        Text(t.replacingOccurrences(of: "\n", with: " ")).lineLimit(1)
                        Spacer()
                        Button("Copier") {
                            PhoneBridge.paste(t); Toast.show("doc.on.doc", "Copié", seconds: 1.5)
                        }
                    }
                }.controlSize(.small)
            }
        }.padding(14).frame(maxWidth: .infinity, alignment: .leading).tile(18)
    }
    private func read(_ id: UUID, _ u: URL) {
        reading.v = id
        DispatchQueue.global(qos: .userInitiated).async {
            let opts =
                [
                    kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                    kCGImageSourceThumbnailMaxPixelSize: 4000
                ] as CFDictionary
            let i = CGImageSourceCreateWithURL(u as CFURL, nil).flatMap { s in
                CGImageSourceCopyPropertiesAtIndex(s, 0, nil) == nil ? nil : CGImageSourceCreateThumbnailAtIndex(s, 0, opts)
            }
            let t = i.map { Reader.text(Reader.boxes($0)) } ?? ""
            DispatchQueue.main.async {
                reading.v = nil
                if t.isEmpty {
                    Toast.show("text.viewfinder", "Aucun texte trouvé dans cette photo", seconds: 4)
                } else {
                    PhoneBridge.note("**\(u.lastPathComponent)**\n\n\(t)\n")
                }
            }
        }
    }

    // MARK: Présentation

    private var tele: some View {
        VStack(alignment: .leading, spacing: 10) {
            Toggle(isOn: $b.remote) { title("Télécommande de présentation") }
            Text(
                "Le téléphone peut alors passer les diapos, mettre en pause, régler le volume et suivre le chronomètre. À cocher à chaque ouverture."
            ).opacity(0.75).fixedSize(horizontal: false, vertical: true)
            if b.remote {
                if !AXIsProcessTrusted() {
                    HStack {
                        Label("Sans l'autorisation Accessibilité, les diapos ne changeront pas.", systemImage: "exclamationmark.triangle")
                            .foregroundStyle(Color.bad).fixedSize(horizontal: false, vertical: true)
                        Button("Autoriser…") { Run.settings("com.apple.preference.security?Privacy_Accessibility") }
                    }
                }
                HStack(spacing: 12) {
                    clock(34)
                    Button(b.chrono.running ? "Pause" : "Départ") { b.toggle() }.buttonStyle(.borderedProminent)
                    Button("Remettre à zéro") { b.zero() }
                }
                HStack {
                    Text("Paliers, en minutes")
                    TextField(
                        "10, 13, 15",
                        text: Binding(
                            get: { marks.v },
                            set: {
                                marks.v = $0; b.setMarks($0)
                            })
                    ).textFieldStyle(.roundedBorder).frame(maxWidth: 160)
                }
                Text(
                    "À chaque palier l'écran du téléphone clignote. Il vibre aussi sous Android ; Safari sur iPhone ne le permet pas. Le téléphone peut se mettre en veille : règle son verrouillage automatique avant l'oral."
                )
                .font(.bulle(size: 11)).opacity(0.75).fixedSize(horizontal: false, vertical: true)
                Button("Réduire dans un coin pendant l'oral") { b.smaller() }
            }
        }.padding(14).frame(maxWidth: .infinity, alignment: .leading).tile(18)
    }
    /// Le temps ne se redessine que lorsqu'il avance.
    @ViewBuilder private func clock(_ size: CGFloat) -> some View {
        if b.chrono.running { TimelineView(.periodic(from: .now, by: 1)) { _ in face(size) } } else { face(size) }
    }
    private func face(_ size: CGFloat) -> some View {
        Text(Countdown.format(Int(near: b.chrono.elapsed()))).font(.bulle(size: size, weight: .bold)).monospacedDigit().accessibilityLabel(
            "Chronomètre")
    }

    /// Petite fenêtre : dire que le pont est ouvert, sans gêner les diapos.
    private var strip: some View {
        HStack(spacing: 12) {
            Image(systemName: "iphone.gen3.radiowaves.left.and.right").font(.bulle(size: 20)).foregroundStyle(
                b.devices.contains { $0.state == .welcome } ? Color.good : Look.ink
            ).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text("Pont ouvert").font(.bulle(size: 12, weight: .semibold))
                clock(20)
            }
            Spacer(minLength: 0)
            Button(b.chrono.running ? "Pause" : "Départ") { b.toggle() }
            Button("Agrandir") { b.bigger() }
        }.frame(maxHeight: .infinity)
    }
}

/// Code QR net, refait seulement quand l'adresse change.
private struct QRView: View {
    @StateObject private var image = Box<NSImage?>(nil)
    var text: String
    var body: some View {
        Group { if let i = image.v { Image(nsImage: i).interpolation(.none).resizable().scaledToFit() } else { Color.white } }
            .accessibilityElement().accessibilityLabel("Code QR à scanner avec le téléphone")
            .onAppear { image.v = QR.image(text) }
            .onChange(of: text) { image.v = QR.image(text) }
    }
}
