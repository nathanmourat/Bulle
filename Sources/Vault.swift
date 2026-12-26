import AppKit
import CommonCrypto
import CryptoKit
import LocalAuthentication
import SwiftUI

// Coffre de notes chiffré. La clé est gardée par la puce du Mac et ne sort qu'avec Touch ID, ou avec ta phrase de secours.

var vaultCommands: [Command] { [cmd("Coffre de notes", "lock.square.stack", "chiffre touch id secret mot de passe prive") { VaultView.show() }] }

struct VaultNote: Codable, Equatable, Identifiable { var id = UUID(), title = "", text = "", date = Date() }

/// Le fichier : une clé tirée au hasard, enfermée deux fois (puce, phrase), et les notes chiffrées avec elle.
struct VaultFile: Codable, Equatable {
    var version = 1, chip = Data(), lone = Data(), byChip = Data(), salt = Data(), byPhrase = Data(), notes = Data()
    enum Trouble: Error { case random, chip, phrase }
    private static let mark = Data("bulle.coffre.1".utf8)

    static func random(_ n: Int) throws -> Data { var d = Data(count: n); guard d.withUnsafeMutableBytes({ SecRandomCopyBytes(kSecRandomDefault, n, $0.baseAddress!) }) == errSecSuccess else { throw Trouble.random }; return d }
    static func stretch(_ phrase: String, _ salt: Data) -> SymmetricKey {
        let p = phrase.precomposedStringWithCanonicalMapping; var out = [UInt8](repeating: 0, count: 32)
        _ = salt.withUnsafeBytes { s in CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2), p, p.utf8.count, s.bindMemory(to: UInt8.self).baseAddress, salt.count, CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), 600_000, &out, 32) }
        return SymmetricKey(data: out)
    }
    private static func shut(_ d: Data, _ k: SymmetricKey) throws -> Data { try AES.GCM.seal(d, using: k, authenticating: mark).combined! }
    private static func unshut(_ d: Data, _ k: SymmetricKey) throws -> Data { try AES.GCM.open(AES.GCM.SealedBox(combined: d), using: k, authenticating: mark) }
    private static func agree(_ s: SharedSecret) -> SymmetricKey { s.hkdfDerivedSymmetricKey(using: SHA256.self, salt: mark, sharedInfo: Data(), outputByteCount: 32) }

    static func make(_ phrase: String, touch: Bool = true) throws -> (VaultFile, SymmetricKey) {
        let k = SymmetricKey(size: .bits256); var f = VaultFile()
        f.salt = try random(16); f.byPhrase = try shut(k.withUnsafeBytes { Data($0) }, stretch(phrase, f.salt))
        if SecureEnclave.isAvailable { try f.bind(k, touch: touch) }
        try f.put([], k); return (f, k)
    }
    /// Confie la clé à la puce de ce Mac. Rien n'est demandé ici : Touch ID sert à la reprendre.
    mutating func bind(_ k: SymmetricKey, touch: Bool = true) throws {
        guard let a = SecAccessControlCreateWithFlags(nil, kSecAttrAccessibleWhenUnlockedThisDeviceOnly, touch ? [.privateKeyUsage, .userPresence] : [.privateKeyUsage], nil) else { throw Trouble.chip }
        let own = try SecureEnclave.P256.KeyAgreement.PrivateKey(accessControl: a), once = P256.KeyAgreement.PrivateKey()
        chip = own.dataRepresentation; lone = once.publicKey.x963Representation
        byChip = try Self.shut(k.withUnsafeBytes { Data($0) }, Self.agree(once.sharedSecretFromKeyAgreement(with: own.publicKey)))
    }
    /// macOS demande Touch ID, ou le mot de passe du Mac.
    func byTouch(_ why: String) throws -> SymmetricKey {
        guard !chip.isEmpty else { throw Trouble.chip }
        let c = LAContext(); c.localizedReason = why
        let own = try SecureEnclave.P256.KeyAgreement.PrivateKey(dataRepresentation: chip, authenticationContext: c)
        return SymmetricKey(data: try Self.unshut(byChip, Self.agree(own.sharedSecretFromKeyAgreement(with: P256.KeyAgreement.PublicKey(x963Representation: lone)))))
    }
    func by(_ phrase: String) throws -> SymmetricKey { SymmetricKey(data: try Self.unshut(byPhrase, Self.stretch(phrase, salt))) }
    func get(_ k: SymmetricKey) throws -> [VaultNote] { try JSONDecoder().decode([VaultNote].self, from: Self.unshut(notes, k)) }
    mutating func put(_ l: [VaultNote], _ k: SymmetricKey) throws { notes = try Self.shut(JSONEncoder().encode(l), k) }
}

final class Vault: ObservableObject {
    static let shared = Vault()
    @Published private(set) var open = false
    @Published private(set) var busy = false
    @Published private(set) var trouble = ""
    @Published var notes: [VaultNote] = [] { didSet { if open, notes != oldValue { touched = Date(); save() } } }
    private static let place = Store.folder.appending(path: "coffre.bulle")
    private var file: VaultFile?, key: SymmetricKey?, touched = Date(), wait: DispatchWorkItem?, watching = false
    var exists: Bool { FileManager.default.fileExists(atPath: Self.place.path) }
    static func strong(_ p: String) -> Bool { p.count >= 12 && Set(p).count >= 6 }

    private static func read(_ u: URL = place) -> VaultFile? { (try? Data(contentsOf: u)).flatMap { try? JSONDecoder().decode(VaultFile.self, from: $0) } }
    private func job(_ f: @escaping () throws -> (VaultFile, SymmetricKey), _ failed: String) {
        guard !busy else { return }; busy = true; trouble = ""
        DispatchQueue.global(qos: .userInitiated).async {
            let r = Result { () -> (VaultFile, SymmetricKey, [VaultNote]) in let (f, k) = try f(); return (f, k, try f.get(k)) }
            DispatchQueue.main.async {
                self.busy = false
                switch r {
                case .success(let (f, k, l)): self.file = f; self.key = k; self.notes = l; self.open = true; self.touched = Date(); self.watch()
                case .failure(let e): self.trouble = (e as? LAError)?.code == .userCancel ? "" : failed
                }
            }
        }
    }
    func create(_ phrase: String) {
        guard !exists else { return }
        job({ let (f, k) = try VaultFile.make(phrase); try JSONEncoder().encode(f).write(to: Self.place, options: [.atomic, .completeFileProtection]); return (f, k) }, "macOS a refusé de créer le coffre.")
    }
    func byTouch() { job({ guard let f = Self.read() else { throw VaultFile.Trouble.chip }; return (f, try f.byTouch("ouvrir ton coffre de notes")) }, "Touch ID n'a pas ouvert le coffre. Sur un autre Mac, utilise la phrase de secours.") }
    /// La phrase ouvre aussi une copie venue d'un autre Mac ; la puce d'ici prend alors le relais.
    func by(_ phrase: String) {
        job({
            guard var f = Self.read() else { throw VaultFile.Trouble.phrase }; let k = try f.by(phrase)
            let mine = (try? SecureEnclave.P256.KeyAgreement.PrivateKey(dataRepresentation: f.chip)) != nil
            if !mine, SecureEnclave.isAvailable { try f.bind(k); try JSONEncoder().encode(f).write(to: Self.place, options: .atomic) }
            return (f, k)
        }, "Cette phrase n'ouvre pas le coffre.")
    }
    private func save() { wait?.cancel(); let w = DispatchWorkItem { [weak self] in self?.write() }; wait = w; DispatchQueue.main.asyncAfter(deadline: .now() + 0.6, execute: w) }
    private func write() {
        wait?.cancel(); wait = nil; guard open, var f = file, let key else { return }
        do { try f.put(notes, key); try JSONEncoder().encode(f).write(to: Self.place, options: .atomic); file = f } catch { Toast.show("xmark.octagon", "Le coffre n'a pas pu être enregistré : \(error.localizedDescription)", seconds: 10) }
    }
    func lock() { guard open else { return }; write(); open = false; notes = []; key = nil; file = nil }
    /// Se referme avec l'écran, à la veille, et après cinq minutes sans y toucher.
    private func watch() {
        guard !watching else { return }; watching = true
        for n in [NSWorkspace.willSleepNotification, NSWorkspace.screensDidSleepNotification, NSWorkspace.sessionDidResignActiveNotification] {
            NSWorkspace.shared.notificationCenter.addObserver(forName: n, object: nil, queue: .main) { _ in Vault.shared.lock() }
        }
        DistributedNotificationCenter.default().addObserver(forName: .init("com.apple.screenIsLocked"), object: nil, queue: .main) { _ in Vault.shared.lock() }
        Hooks.everyMinute.append { if Vault.shared.open, Date().timeIntervalSince(Vault.shared.touched) > 300 { Vault.shared.lock() } }
        Hooks.onQuit.append { Vault.shared.lock() }
    }
    func export() {
        write()
        if let u = AskMore.save("Coffre de notes.bulle") {
            do { try Data(contentsOf: Self.place).write(to: u); Toast.show("checkmark", "Copie chiffrée enregistrée. Elle s'ouvre avec la phrase de secours", seconds: 5) } catch {
                Toast.show("xmark.octagon", "Copie impossible")
            }
        }
    }
    /// Reprend une copie. Le coffre présent est gardé à côté, jamais écrasé.
    func bring() {
        guard let u = AskMore.files("Choisis une copie du coffre (.bulle)", many: false).first else { return }
        guard let d = try? Data(contentsOf: u), Self.read(u) != nil else { Toast.show("xmark.octagon", "Ce fichier n'est pas un coffre de Bulle"); return }
        lock()
        if exists {
            guard AskMore.confirm("Remplacer le coffre de ce Mac ?", "L'actuel est gardé dans le dossier de Bulle, sous un autre nom.", ok: "Remplacer"),
                (try? FileManager.default.moveItem(at: Self.place, to: FileOps.free(Store.folder, "coffre-ancien.bulle"))) != nil
            else { return }
        }
        try? d.write(to: Self.place, options: .atomic); trouble = ""; objectWillChange.send()
    }
    func copy(_ t: String) {
        let p = NSPasteboard.general; p.clearContents(); p.setString(t, forType: .string); p.setString("", forType: .init("org.nspasteboard.ConcealedType")); let n = p.changeCount
        Toast.show("doc.on.doc", "Copié pour 60 secondes, hors de l'historique", seconds: 3)
        DispatchQueue.main.asyncAfter(deadline: .now() + 60) { if p.changeCount == n { p.clearContents() } }
    }
}

struct VaultView: View {
    @ObservedObject private var v = Vault.shared
    @StateObject private var one = Box("")
    @StateObject private var two = Box("")
    @StateObject private var at = Box<UUID?>(nil)
    @StateObject private var q = Box("")
    static func show() {
        ToolWindow.show("Coffre de notes", CGSize(width: 720, height: 500), onClose: { Vault.shared.lock() }) { VaultView() }
        NSApp.windows.first { $0.title == "Coffre de notes" }?.sharingType = .none      // absent des captures et des partages d'écran
    }
    var body: some View { if v.open { notes } else if v.exists { locked } else { new } }
    private var new: some View {
        VStack(spacing: 12) {
            Image(systemName: "lock.square.stack").font(.system(size: 44)); Text("Créer ton coffre").font(.title2.bold())
            Text("Tes notes sont chiffrées sur ce Mac et s'ouvrent avec Touch ID. Choisis aussi une phrase de secours, d'au moins 12 caractères : elle rouvre le coffre sur un autre Mac ou si la puce change.").multilineTextAlignment(.center)
            Text("Si tu perds Touch ID et la phrase, personne ne pourra lire ces notes, pas même Bulle.").fontWeight(.medium).multilineTextAlignment(.center)
            SecureField("Phrase de secours", text: $one.v).textFieldStyle(.roundedBorder).frame(width: 320)
            SecureField("La même, une deuxième fois", text: $two.v).textFieldStyle(.roundedBorder).frame(width: 320)
            Text(one.v.isEmpty ? " " : !Vault.strong(one.v) ? "Encore trop courte ou trop simple." : two.v.isEmpty ? " " : one.v == two.v ? "Les deux sont identiques." : "Les deux sont différentes.")
                .font(.caption).foregroundStyle(.secondary)
            HStack {
                Button("Reprendre une copie…") { v.bring() }
                Button(v.busy ? "Création…" : "Créer le coffre") {
                    v.create(one.v); one.v = ""; two.v = ""
                }.buttonStyle(.borderedProminent).disabled(v.busy || !Vault.strong(one.v) || one.v != two.v)
            }
            if !v.trouble.isEmpty { Text(v.trouble).foregroundStyle(.orange) }
        }.frame(maxWidth: 460, maxHeight: .infinity).frame(maxWidth: .infinity)
    }
    private var locked: some View {
        VStack(spacing: 14) {
            Image(systemName: "lock.fill").font(.system(size: 44)); Text("Coffre fermé").font(.title2.bold())
            Button(v.busy ? "Ouverture…" : "Ouvrir avec Touch ID") { v.byTouch() }.buttonStyle(.borderedProminent).controlSize(.large).disabled(v.busy)
            HStack {
                SecureField("Ou ta phrase de secours", text: $one.v).textFieldStyle(.roundedBorder).frame(width: 260).onSubmit {
                    v.by(one.v); one.v = ""
                }
                Button("Ouvrir") {
                    v.by(one.v); one.v = ""
                }.disabled(v.busy || one.v.isEmpty)
            }
            if !v.trouble.isEmpty { Text(v.trouble).foregroundStyle(.orange) }
            Button("Reprendre une copie…") { v.bring() }.buttonStyle(.link)
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    private var notes: some View {
        let f = LauncherModel.fold(q.v), l = v.notes.filter { f.isEmpty || LauncherModel.fold($0.title + " " + $0.text).contains(f) }.sorted { $0.date > $1.date }
        return HStack(alignment: .top, spacing: 14) {
            VStack(spacing: 8) {
                TextField("Chercher", text: $q.v).textFieldStyle(.roundedBorder)
                List(l, selection: Binding(get: { at.v }, set: { at.v = $0 })) { n in
                    VStack(alignment: .leading) {
                        Text(n.title.isEmpty ? "Sans titre" : n.title).lineLimit(1); Text(n.date.formatted(date: .abbreviated, time: .shortened)).font(.caption).foregroundStyle(.secondary)
                    }
                }.scrollContentBackground(.hidden)
                HStack {
                    Button("Nouvelle note") {
                        let n = VaultNote(); v.notes.append(n); at.v = n.id; q.v = ""
                    }; Spacer()
                    Menu("Autres actions") {
                        Button("Enregistrer une copie chiffrée…") { v.export() }; Button("Reprendre une copie…") { v.bring() }
                    }.menuStyle(.borderlessButton).fixedSize()
                }
            }.frame(width: 240)
            VStack(alignment: .leading, spacing: 8) {
                if let i = v.notes.firstIndex(where: { $0.id == at.v }) {
                    TextField("Titre", text: Binding(get: { v.notes[safe: i]?.title ?? "" }, set: { if v.notes.indices.contains(i) { v.notes[i].title = $0; v.notes[i].date = Date() } })).textFieldStyle(.plain).font(.title3.bold())
                    TextEditor(text: Binding(get: { v.notes[safe: i]?.text ?? "" }, set: { if v.notes.indices.contains(i) { v.notes[i].text = $0; v.notes[i].date = Date() } })).font(.body)
                        .scrollContentBackground(.hidden).padding(8).tile(12)
                    HStack {
                        Button("Copier") { v.copy(v.notes[i].text) }; Spacer()
                        Button("Supprimer…") {
                            if AskMore.confirm(
                                "Supprimer « \(v.notes[i].title) » ?", "Cette note chiffrée ne passe pas par la corbeille : elle ne pourra pas être reprise.", ok: "Supprimer", danger: true)
                            {
                                v.notes.removeAll { $0.id == at.v }; at.v = nil
                            }
                        }
                    }
                } else { Text("Choisis une note, ou crées-en une.").foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity) }
                HStack { Text("Se referme seul après cinq minutes ou avec l'écran.").font(.caption).foregroundStyle(.secondary); Spacer(); Button("Fermer le coffre") { v.lock() } }
            }
        }
    }
}
