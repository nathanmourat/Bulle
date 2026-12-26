import AppKit
import CommonCrypto
import CryptoKit
import Network
import SwiftUI

// Copies : actions automatiques, et historique partagé entre deux Mac.

var clipAutoCommands: [Command] {[
    cmd("Actions automatiques sur les copies", "wand.and.stars.inverse", "presse-papiers regle nettoyer lien traduire") { ClipAutoView.show() },
    cmd("Relier les copies de deux Mac…", "laptopcomputer.and.arrow.down", "presse-papiers partage reseau chiffre") { TwinView.show() },
]}

// MARK: - Actions automatiques

struct ClipRule: Codable, Equatable, Identifiable {
    var id = UUID(), genre = "", contient = "", app = "", geste = "suivi", action = "", on = true
}

final class ClipAuto: Stored<ClipRule> {
    static let shared = ClipAuto("copies-auto", like: ClipRule())
    /// Transformations immédiates du texte copié.
    static let edits: [(id: String, name: String, run: (String) -> String)] = [
        ("suivi", "Retirer le suivi de l'adresse", TextTools.untrack), ("recoller", "Recoller les lignes coupées d'un PDF", TextTools.unwrap), ("brut", "Retirer la mise en forme", { $0 }),
        ("bords", "Retirer les espaces au début et à la fin", { $0.trimmingCharacters(in: .whitespacesAndNewlines) }), ("maj", "Mettre en majuscules", { $0.uppercased() }), ("min", "Mettre en minuscules", { $0.lowercased() }),
        ("csv", "Convertir le tableau en CSV", { t in ClipKind.table(t).map { TextTools.csv($0) } ?? t })]
    static let acts: [(id: String, name: String)] = [("traduire", "Traduire, puis montrer"), ("epingler", "Épingler"), ("ouvrir", "Ouvrir le lien"), ("lire", "Lire le texte de l'image"), ("bulle", "Lancer une action de Bulle")]

    static func fits(_ r: ClipRule, _ kind: ClipKind, _ text: String, _ app: String) -> Bool {
        r.on && (r.genre.isEmpty || r.genre == kind.rawValue) && (r.contient.isEmpty || LauncherModel.fold(text).contains(LauncherModel.fold(r.contient))) && (r.app.isEmpty || LauncherModel.fold(app) == LauncherModel.fold(r.app))
    }
    /// Texte transformé et règles qui agissent. Le genre est jugé une fois, sur ce qui a été copié.
    static func result(_ t: String, _ app: String, _ rules: [ClipRule]) -> (text: String, plain: Bool, acts: [ClipRule]) {
        let k = ClipKind.of(t), l = rules.filter { fits($0, k, t, app) }; var out = t
        for r in l { if let e = edits.first(where: { $0.id == r.geste }) { out = e.run(out) } }
        return (out, l.contains { $0.geste == "brut" }, l.filter { r in acts.contains { $0.id == r.geste } })
    }
    func run(_ c: Clip.Content, _ app: String) {
        guard !list.isEmpty else { return }
        switch c {
        case .text(let t):
            let r = Self.result(t, app, list)
            if (r.text != t || r.plain), !r.text.isEmpty { Clipboard.shared.replace(t, r.text) }
            for x in r.acts { act(x, r.text) }
        case .image(let d):
            if list.contains(where: { $0.on && $0.genre == ClipKind.image.rawValue && $0.geste == "lire" && ($0.app.isEmpty || LauncherModel.fold($0.app) == LauncherModel.fold(app)) }),
                let g = NSImage(data: d)?.cgImage(forProposedRect: nil, context: nil, hints: nil)
            {
                ScreenText.read(g)
            }
            for x in list where Self.fits(x, .image, "", app) && x.geste == "bulle" { Deed.run(x.action) }
        case .files(let u): for x in list where Self.fits(x, .file, u.map(\.path).joined(separator: "\n"), app) && x.geste == "bulle" { Deed.run(x.action) }
        }
    }
    private func act(_ r: ClipRule, _ t: String) {
        switch r.geste {
        case "epingler": let c = Clip(content: .text(t)); if !Clipboard.shared.isPinned(c) { Clipboard.shared.togglePin(c) }
        case "ouvrir": if let u = URL(string: t.trimmingCharacters(in: .whitespacesAndNewlines)), ["http", "https"].contains(u.scheme) { NSWorkspace.shared.open(u) }
        case "traduire": Task { @MainActor in if let x = await Translate.run(String(t.prefix(5000))), x != t { Toast.show("character.bubble", String(x.prefix(160)), seconds: 8, button: "Copier") { Clipboard.shared.copy(x) } } }
        case "bulle": Deed.run(r.action)
        default: break
        }
    }
}

struct ClipAutoView: View {
    @ObservedObject private var store = ClipAuto.shared
    static func show() { ToolWindow.show("Actions automatiques sur les copies", CGSize(width: 600, height: 520)) { ClipAutoView() } }
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("À chaque copie, Bulle applique les règles qui conviennent, de haut en bas.").foregroundStyle(.secondary)
            if !Prefs.shared.clipboard || !Clipboard.allowed { Label("L'historique du presse-papiers doit être actif et autorisé.", systemImage: "exclamationmark.triangle").foregroundStyle(.orange) }
            ScrollView { VStack(spacing: 10) { ForEach($store.list) { $r in row($r) } } }
            HStack {
                Button("Ajouter une règle") { store.list.append(ClipRule()) }.buttonStyle(.borderedProminent)
                Menu("Exemples") {
                    Button("Liens sans suivi") { store.list.append(ClipRule(genre: ClipKind.link.rawValue, geste: "suivi")) }
                    Button("Texte de PDF recollé, depuis Aperçu") { store.list.append(ClipRule(genre: ClipKind.text.rawValue, app: "Aperçu", geste: "recoller")) }
                    Button("Tableaux en CSV") { store.list.append(ClipRule(genre: ClipKind.table.rawValue, geste: "csv")) }
                }.fixedSize()
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
    private func row(_ r: Binding<ClipRule>) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Toggle("Active", isOn: r.on).labelsHidden().accessibilityLabel("Règle active")
                Picker("Quand je copie", selection: r.genre) { Text("n'importe quoi").tag(""); ForEach(ClipKind.allCases) { Text(tr($0.rawValue)).tag($0.rawValue) } }
                Button { store.list.removeAll { $0.id == r.wrappedValue.id } } label: { Image(systemName: "minus.circle") }.buttonStyle(.plain).accessibilityLabel("Retirer la règle")
            }
            HStack { TextField("Contient (facultatif)", text: r.contient); TextField("Depuis l'app (facultatif)", text: r.app) }
            Picker("Alors", selection: r.geste) { ForEach(ClipAuto.edits, id: \.id) { Text(tr($0.name)).tag($0.id) }; Divider(); ForEach(ClipAuto.acts, id: \.id) { Text(tr($0.name)).tag($0.id) } }
            if r.wrappedValue.geste == "bulle" {
                TextField("Action", text: r.action).help(Deed.help)
                if !r.wrappedValue.action.isEmpty, !Made.steps(r.wrappedValue.action).allSatisfy(Deed.known) { Text("Bulle ne connaît pas cette action").font(.caption).foregroundStyle(.orange) }
            }
        }.padding(12).tile(14)
    }
}

// MARK: - Deux Mac, un même historique

/// Textes copiés, envoyés directement à l'autre Mac du réseau local. Rien ne passe par un serveur.
final class Twin: ObservableObject {
    static let shared = Twin()
    struct Parcel: Codable, Equatable { var t = "", d = 0.0, n = "", h = "" }
    static let type = "_bullecopie._tcp", max = 60_000, mark = Data("bulle.copies.1".utf8)
    @Published private(set) var peers: [String] = []
    private var listener: NWListener?, browser: NWBrowser?, found: [NWEndpoint] = [], key: SymmetricKey?, seen: [String] = [], open = 0, last = ""
    private let me = "Bulle-" + String(UUID().uuidString.prefix(8))

    /// Le code est long et tiré au hasard ; la dérivation lente protège aussi un code choisi à la main.
    static func key(_ code: String) -> SymmetricKey {
        let c = code.uppercased().filter { $0.isLetter || $0.isNumber }; var out = [UInt8](repeating: 0, count: 32)
        _ = mark.withUnsafeBytes { s in CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2), c, c.utf8.count, s.bindMemory(to: UInt8.self).baseAddress, mark.count, CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), 300_000, &out, 32) }
        return SymmetricKey(data: out)
    }
    static func newCode() -> String { let a = Array("ABCDEFGHJKLMNPQRSTUVWXYZ23456789"); return (0..<5).map { _ in String((0..<4).map { _ in a.randomElement()! }) }.joined(separator: "-") }
    static func good(_ code: String) -> Bool { code.filter { $0.isLetter || $0.isNumber }.count >= 12 }
    static func seal(_ p: Parcel, _ k: SymmetricKey) -> Data? { (try? JSONEncoder().encode(p)).flatMap { try? AES.GCM.seal($0, using: k, authenticating: mark).combined } }
    static func unseal(_ d: Data, _ k: SymmetricKey, now: Date = Date()) -> Parcel? {
        guard let b = try? AES.GCM.SealedBox(combined: d), let j = try? AES.GCM.open(b, using: k, authenticating: mark), let p = try? JSONDecoder().decode(Parcel.self, from: j),
            abs(now.timeIntervalSince1970 - p.d) < 120, p.t.utf8.count <= max
        else { return nil }
        return p
    }
    static func framed(_ d: Data) -> Data { withUnsafeBytes(of: UInt32(d.count).bigEndian) { Data($0) } + d }

    private static let slot: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "Bulle : code des copies partagées", kSecAttrAccount as String: "bulle"]
    static var code: String {
        get { var r: CFTypeRef?; return SecItemCopyMatching(slot.merging([kSecReturnData as String: true]) { $1 } as CFDictionary, &r) == errSecSuccess ? (r as? Data).map { String(decoding: $0, as: UTF8.self) } ?? "" : "" }
        set {
            SecItemDelete(slot as CFDictionary)
            if !newValue.isEmpty {
                SecItemAdd(slot.merging([kSecValueData as String: Data(newValue.utf8), kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly]) { $1 } as CFDictionary, nil)
            }
        }
    }

    func update() {
        listener?.cancel(); browser?.cancel(); listener = nil; browser = nil; found = []; peers = []; key = nil
        guard opt("clip.share"), !Safe.mode else { return }
        DispatchQueue.global(qos: .userInitiated).async {
            let c = Self.code; guard Self.good(c) else { return }
            let k = Self.key(c); DispatchQueue.main.async { if opt("clip.share") { self.key = k; self.start() } }
        }
    }
    private func start() {
        guard let l = try? NWListener(using: .tcp) else { return }
        l.service = .init(name: me, type: Self.type)
        l.newConnectionHandler = { [weak self] c in self?.take(c) }
        l.start(queue: .main); listener = l
        let b = NWBrowser(for: .bonjour(type: Self.type, domain: nil), using: .tcp)
        b.browseResultsChangedHandler = { [weak self] r, _ in
            guard let self else { return }
            self.found = r.map(\.endpoint).filter { if case .service(let n, _, _, _) = $0 { n != self.me } else { false } }
            self.peers = self.found.compactMap { if case .service(let n, _, _, _) = $0 { n } else { nil } }
        }
        b.start(queue: .main); browser = b
    }
    private func take(_ c: NWConnection) {
        guard open < 6, let key else { c.cancel(); return }
        open += 1; c.start(queue: .main)
        Self.receive(c) { [weak self] d in
            guard let self else { return }; self.open -= 1
            guard let d, let p = Self.unseal(d, key), self.fresh(p.n) else { return }
            self.last = p.t; Clipboard.shared.receive(p.t, from: p.h)
        }
    }
    func fresh(_ n: String) -> Bool { guard !seen.contains(n) else { return false }; seen.append(n); if seen.count > 300 { seen.removeFirst(100) }; return true }
    /// Longueur sur 4 octets, puis le message. Dix secondes au plus ; `then` est appelé une fois.
    static func receive(_ c: NWConnection, _ then: @escaping (Data?) -> Void) {
        var done = false
        let end: (Data?) -> Void = { d in if !done { done = true; c.cancel(); then(d) } }
        DispatchQueue.main.asyncAfter(deadline: .now() + 10) { end(nil) }
        c.receive(minimumIncompleteLength: 4, maximumLength: 4) { h, _, _, _ in
            guard let h, h.count == 4 else { end(nil); return }
            let n = Int(h.reduce(UInt32(0)) { $0 << 8 | UInt32($1) }); guard n > 28, n < max * 2 + 2000 else { end(nil); return }
            c.receive(minimumIncompleteLength: n, maximumLength: n) { d, _, _, _ in end(d?.count == n ? d : nil) }
        }
    }
    static func send(_ d: Data, to e: NWEndpoint) {
        let c = NWConnection(to: e, using: .tcp)
        c.stateUpdateHandler = { s in if case .ready = s { c.send(content: framed(d), completion: .contentProcessed { _ in DispatchQueue.main.asyncAfter(deadline: .now() + 1) { c.cancel() } }) } }
        c.start(queue: .main); DispatchQueue.main.asyncAfter(deadline: .now() + 8) { c.cancel() }
    }
    /// Une copie faite ici, jamais celle qu'on vient de recevoir.
    func share(_ t: String) {
        guard opt("clip.share"), let key, !found.isEmpty, t != last, t.utf8.count <= Self.max, !Safe.sharing else { return }
        guard let d = Self.seal(Parcel(t: t, d: Date().timeIntervalSince1970, n: UUID().uuidString, h: Host.current().localizedName ?? "Autre Mac"), key) else { return }
        found.forEach { Self.send(d, to: $0) }
    }
}

struct TwinView: View {
    @ObservedObject private var twin = Twin.shared
    @StateObject private var code = Box(Twin.code)
    @StateObject private var on = Box(opt("clip.share"))
    static func show() { ToolWindow.show("Relier les copies de deux Mac", CGSize(width: 480, height: 440)) { TwinView() } }
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Les textes que tu copies sur un Mac arrivent dans l'historique de l'autre. Tout est chiffré et reste sur ton réseau. Les mots de passe signalés par leur app ne partent jamais.").foregroundStyle(.secondary)
            Text("1. Sur le premier Mac, crée un code.").fontWeight(.medium)
            Text("2. Sur l'autre, ouvre cette fenêtre et écris le même code.").fontWeight(.medium)
            HStack { TextField("Code", text: $code.v).textFieldStyle(.roundedBorder).font(.system(.title3, design: .monospaced)); Button("Créer un code") { code.v = Twin.newCode(); save() } }
            if !code.v.isEmpty, !Twin.good(code.v) { Text("Au moins 12 lettres ou chiffres.").font(.caption).foregroundStyle(.orange) }
            Toggle("Partager mes copies de texte", isOn: Binding(get: { on.v }, set: { on.v = $0; setOpt("clip.share", $0); save() })).disabled(!Twin.good(code.v))
            Label(
                !on.v ? "Partage coupé" : twin.peers.isEmpty ? "Aucun autre Mac avec Bulle pour l'instant" : "\(twin.peers.count) Mac trouvé sur le réseau",
                systemImage: twin.peers.isEmpty ? "circle.dashed" : "checkmark.circle.fill"
            ).foregroundStyle(twin.peers.isEmpty ? AnyShapeStyle(.secondary) : AnyShapeStyle(.green))
            Spacer()
            HStack {
                Button("Oublier le code") {
                    code.v = ""; on.v = false; setOpt("clip.share", false); save()
                }.disabled(code.v.isEmpty); Spacer()
                Button("Enregistrer") {
                    save(); Toast.show("checkmark", "Code enregistré dans ton trousseau", seconds: 2)
                }.buttonStyle(.borderedProminent).disabled(!Twin.good(code.v))
            }
        }
    }
    private func save() { if code.v != Twin.code { Twin.code = code.v }; twin.update() }
}
