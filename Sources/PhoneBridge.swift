import AppKit
import Network
import SwiftUI

// L'identifiant reste sur la ligne de tog(, num(… : les scripts de contrôle le cherchent là.
let phoneOptions = OptGroup(name: "Téléphone", symbol: "iphone", list: [
    tog("phone.ask", "Demander mon accord au premier appareil",
        "Le téléphone qui scanne le code attend ton clic sur le Mac. Les suivants attendent toujours.", true),
    num("phone.idle", "Couper le pont après un temps sans échange",
        "Fermer la fenêtre le coupe tout de suite. Un chronomètre en marche le garde ouvert.", 10, 2...60, 1, "min"),
    pick("phone.to", "Fichiers reçus", "Ils sont écrits dans le dossier ci-dessous. L'étagère les garde en plus sous la main.",
         ["Dossier et étagère", "Dossier seulement"]),
    field("phone.folder", "Dossier des fichiers reçus", "Vide : Téléchargements.", "", "~/Downloads"),
    num("phone.biggest", "Taille maximale d'un fichier reçu", "", 2000, 50...10_000, 50, "Mo"),
    field("phone.marks", "Paliers du chronomètre", "En minutes. À chaque palier, le téléphone clignote, et vibre s'il est sous Android.",
          "10, 13, 15", "10, 13, 15"),
])

var phoneCommands: [Command] {
    [
        cmd("Pont avec mon téléphone", "iphone.gen3.radiowaves.left.and.right", "iphone android qr code envoyer recevoir photo fichier partager") {
            PhoneBridge.show()
        },
        cmd("Envoyer la dernière copie sur mon téléphone", "doc.on.clipboard", "iphone android presse-papiers pont qr") {
            PhoneBridge.show { $0.addCopy() }
        },
        cmd("Envoyer l'étagère sur mon téléphone", "tray.and.arrow.up", "iphone android pont fichiers qr") { PhoneBridge.show { $0.addShelf() } },
        cmd("Télécommande de diapos sur mon téléphone", "av.remote", "iphone android presentation soutenance oral keynote powerpoint chronometre") {
            PhoneBridge.show { $0.remote = true }
        },
        cmd("Couper le pont avec mon téléphone", "iphone.slash", "fermer arreter serveur") { ToolWindow.close("Pont avec mon téléphone") }
    ]
}

/// Ce que ce chantier ajoute au menu des fichiers.
func phoneMenu(_ m: Pop, _ l: [URL]) {
    m.add("Envoyer sur mon téléphone", symbol: "iphone.gen3.radiowaves.left.and.right") { PhoneBridge.show { $0.add(l) } }
}

/// Le pont : une fenêtre ouverte, un serveur local. Rien n'écoute avant, rien n'écoute après.
final class PhoneBridge: ObservableObject {
    enum State: Equatable { case off, starting, on(String), idle, wrong(String) }
    enum Got: Identifiable {
        case file(UUID, URL), text(UUID, String)
        var id: UUID {
            switch self {
            case .file(let i, _), .text(let i, _): i
            }
        }
    }

    @Published private(set) var state = State.off
    @Published private(set) var places: [PhoneAddress] = []
    @Published private(set) var place = ""
    @Published private(set) var devices: [PhoneDevice] = []
    @Published private(set) var shares: [PhoneShare] = []
    @Published private(set) var got: [Got] = []
    /// Fichier en route : son nom et son avancement.
    @Published private(set) var moving: (name: String, part: Double)?
    /// Éteinte à chaque ouverture : elle laisse le téléphone appuyer sur des touches du Mac.
    @Published var remote = false { didSet { if remote != oldValue { push(); touch() } } }
    @Published private(set) var chrono = PhoneChrono()
    @Published private(set) var small = false
    private(set) var server: PhoneServer?
    /// Un numéro par serveur : ce que dit un serveur déjà coupé ne compte plus.
    private var turn = 0
    private var next = 1, sleep: DispatchWorkItem?, last = Date(), watch: NWPathMonitor?, temp: URL?
    private weak var window: NSWindow?
    private(set) static weak var current: PhoneBridge?

    // MARK: Ce qui touche au Mac, remplaçable pendant un essai

    static var paste: (String) -> Void = { t in
        #if DEBUG
        if Unseen.on { return }
        #endif
        Clipboard.shared.copy(t)
    }
    static var copy: () -> Clip.Content? = { Clipboard.shared.items.first?.content }
    static var act: (PhoneKey) -> Void = { k in
        #if DEBUG
        if Unseen.on { return }
        #endif
        let v = Status.shared.volume
        switch k {
        case .next: Keystroke.send("→")
        case .back: Keystroke.send("←")
        case .play: MusicPlus.press("playpause")
        case .louder: Status.shared.setVolume(min(v + 0.0625, SoundRules.cap()))
        case .quieter: Status.shared.setVolume(max(v - 0.0625, 0))
        case .start, .pause, .zero: break
        }
    }
    static var note: (String) -> Void = { t in
        #if DEBUG
        if Unseen.on { return }
        #endif
        Notebook.shared.append(t, to: tr("Photos du téléphone"))
    }
    /// Dossier des fichiers reçus, créé au besoin.
    static var folder: () -> URL = {
        let f = NSString(string: optS("phone.folder")).expandingTildeInPath
        var u = f.isEmpty ? FileManager.default.homeDirectoryForCurrentUser.appending(path: "Downloads") : URL(fileURLWithPath: f)
        #if DEBUG
        if Unseen.on { u = Store.folder.appending(path: "recu-du-telephone") }
        #endif
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }

    /// Secondes sans échange avant de couper.
    static var patience: () -> Double = { optN("phone.idle") * 60 }

    // MARK: Ouvrir et couper

    static func show(_ then: ((PhoneBridge) -> Void)? = nil) {
        if let b = current, let w = b.window, w.isVisible, b.state != .off { b.bigger(); then?(b); w.makeKeyAndOrderFront(nil); return }
        let b = PhoneBridge()
        current = b
        let w = ToolWindow.show("Pont avec mon téléphone", PhoneView.size, onClose: { b.stop() }) { PhoneView(b: b) }
        b.window = w
        then?(b)
    }

    /// Lance un serveur neuf : autre port, autre secret. Les appareils d'avant doivent rescanner.
    func start() {
        guard state != .starting else { return }
        end()
        places = PhoneAddress.all()
        guard let a = places.first(where: { $0.ip == place }) ?? places.first else {
            state = .wrong(tr("Aucun réseau. Connecte le Mac au même Wi-Fi que le téléphone, ou au partage de connexion du téléphone."))
            follow()
            return
        }
        place = a.ip
        state = .starting
        if chrono.marks.isEmpty { chrono.marks = PhoneHTTP.marks(optS("phone.marks")) }
        turn += 1
        let mine = turn
        let s = PhoneServer(ip: a.ip, folder: Self.folder(), page: PhonePage.html) { [weak self] e in
            if case .came(let u) = e { Self.told(u); self?.came(u) } else if let self, self.turn == mine { self.hear(e) }
        }
        guard let s else { state = .wrong(tr("macOS n'a pas pu tirer un code secret.")); return }
        server = s
        push()
        s.start()
        follow()
        touch()
    }
    func use(_ ip: String) { guard ip != place else { return }; place = ip; state = .off; start() }

    /// Ferme le serveur sans oublier ce qui était proposé, pour pouvoir rouvrir.
    private func end() {
        turn += 1
        server?.stop()
        server = nil
        devices = []
        moving = nil
        sleep?.cancel()
        sleep = nil
        watch?.cancel()
        watch = nil
    }
    /// La fenêtre se ferme : tout s'arrête et tout s'oublie.
    func stop() {
        end()
        state = .off
        shares = []
        got = []
        remote = false
        chrono = PhoneChrono()
        if let temp { try? FileManager.default.removeItem(at: temp) }
        temp = nil
    }

    /// Suit les changements de réseau tant que la fenêtre est ouverte.
    private func follow() {
        #if DEBUG
        if Unseen.on { return }
        #endif
        guard watch == nil else { return }
        let m = NWPathMonitor()
        m.pathUpdateHandler = { [weak self] _ in
            guard let self, self.watch != nil else { return }
            let l = PhoneAddress.all()
            guard l != self.places else { return }
            if l.contains(where: { $0.ip == self.place }), self.server != nil {
                self.places = l
            } else if self.state != .idle {
                self.state = .off; self.start()
            }
        }
        watch = m
        m.start(queue: .main)
    }

    /// Un échange vient d'avoir lieu : le compte à rebours repart.
    func touch() {
        last = Date()
        guard server != nil, sleep == nil else { return }
        rest()
    }
    private func rest() {
        let left = max(0.05, Self.patience() - Date().timeIntervalSince(last))
        let w = DispatchWorkItem { [weak self] in
            guard let self, self.server != nil else { return }
            self.sleep = nil
            if self.chrono.running || self.moving != nil { self.last = Date() }
            if Date().timeIntervalSince(self.last) >= Self.patience() - 0.01 { self.end(); self.state = .idle; self.bigger() } else { self.rest() }
        }
        sleep = w
        DispatchQueue.main.asyncAfter(deadline: .now() + left, execute: w)
    }

    // MARK: Ce que dit le serveur

    private func hear(_ e: PhoneServer.Event) {
        guard let server else { return }
        switch e {
        case .ready(let port): state = .on(server.address(port))
        case .down(let why): end(); state = .wrong(trWith("Le pont s'est arrêté : {1}", why))
        case .asks(let d): devices.append(d); touch(); if d.state == .waiting { bigger() }
        case .active: touch()
        case .came: break
        case .text(let t):
            touch()
            Self.paste(t)
            keep(.text(UUID(), t))
            Toast.show("doc.on.clipboard", "Texte reçu du téléphone, prêt à coller", seconds: 4)
        case .key(let k):
            touch()
            switch k {
            case .start: if !chrono.running { toggle() }
            case .pause: if chrono.running { toggle() }
            case .zero: zero()
            default: Self.act(k)
            }
        case .moving(let n, let p): touch(); moving = (n, p)
        case .stopped(let n):
            moving = nil
            Toast.show("xmark.octagon", trWith("« {1} » n'est pas arrivé en entier : rien n'a été gardé", n), seconds: 6)
        }
    }
    private func came(_ u: URL) {
        moving = nil
        keep(.file(UUID(), u))
        touch()
    }
    private func keep(_ g: Got) { got = Array(([g] + got).prefix(50)) }
    /// Un fichier arrivé se signale même si la fenêtre vient de se fermer.
    private static func told(_ u: URL) {
        if optI("phone.to") == 0 { IslandModel.shared.add([u]) }
        Toast.show("iphone.gen3.radiowaves.left.and.right", trWith("Reçu du téléphone : {1}", u.lastPathComponent), seconds: 5, button: "Montrer") {
            NSWorkspace.shared.activateFileViewerSelecting([u])
        }
    }
    func answer(_ d: PhoneDevice, _ yes: Bool) {
        guard let i = devices.firstIndex(where: { $0.id == d.id }) else { return }
        devices[i].state = yes ? .welcome : .refused
        push(devices: true)
        touch()
    }

    /// Redonne au serveur l'état voulu sur le Mac.
    private func push(devices tell: Bool = false) {
        let l = shares, r = remote, c = chrono, d = devices, ask = opt("phone.ask"), big = Int(near: optN("phone.biggest") * 1_000_000)
        server?.change { k in
            k.shares = l
            k.remote = r
            k.chrono = c
            k.ask = ask
            k.biggest = big
            // Seules les réponses données ici comptent ; un appareil arrivé entre-temps garde son attente.
            if tell { for x in d { if let i = k.devices.firstIndex(where: { $0.id == x.id }) { k.devices[i].state = x.state } } }
        }
    }

    // MARK: Proposer au téléphone

    func add(_ l: [URL]) {
        for u in l where !shares.contains(where: { $0.url == u }) {
            if (try? u.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true { pack(u); continue }
            put(PhoneShare(name: u.lastPathComponent, size: Int(near: FileOps.size(u)), url: u))
        }
    }
    private func put(_ s: PhoneShare) {
        guard shares.count < 200 else { Toast.show("exclamationmark.triangle", "200 fichiers à la fois au plus", seconds: 4); return }
        var s = s
        s.id = next
        next += 1
        shares.append(s)
        push()
        touch()
    }
    private func scratch() -> URL {
        if let temp { return temp }
        let u = Scratch.url(.bridge)
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        temp = u
        return u
    }
    /// Un téléphone ne sait pas recevoir un dossier : il part en archive, faite dans un dossier provisoire.
    private func pack(_ u: URL) {
        Toast.show("hourglass", "Compression…", seconds: 60)
        let to = FileOps.free(scratch(), u.deletingPathExtension().lastPathComponent + ".zip")
        Shell.run("/usr/bin/ditto", ["-c", "-k", "--sequesterRsrc", "--keepParent", u.path, to.path], timeout: 3600) { [weak self] d in
            guard let self, self.temp != nil else { try? FileManager.default.removeItem(at: to); return }
            if d == nil {
                Toast.show("xmark.octagon", trWith("Impossible de compresser « {1} »", u.lastPathComponent))
            } else {
                Toast.dismiss(); self.add([to])
            }
        }
    }
    func remove(_ s: PhoneShare) { shares.removeAll { $0.id == s.id }; push(); touch() }
    func addText(_ t: String) {
        if !t.isEmpty, t.utf8.count <= 200_000 {
            put(PhoneShare(name: tr("Texte"), size: t.utf8.count, text: t))
        } else {
            Toast.show("exclamationmark.triangle", "Texte vide ou trop long", seconds: 3)
        }
    }
    func addCopy() {
        switch Self.copy() {
        case .text(let t): addText(t)
        case .files(let l): add(l)
        case .image(let d):
            let u = FileOps.free(scratch(), tr("Copie") + ".png")
            if (try? d.write(to: u)) != nil { add([u]) }
        case nil: Toast.show("doc.on.clipboard", "Aucune copie à envoyer. Bulle doit avoir accès au presse-papiers.", seconds: 5)
        }
    }
    func addShelf() { let l = IslandModel.shared.files; if l.isEmpty { Toast.show("tray", "L'étagère est vide", seconds: 3) } else { add(l) } }

    // MARK: Chronomètre et petite fenêtre

    func toggle() { chrono.toggle(); push(); touch() }
    func zero() { chrono = PhoneChrono(marks: PhoneHTTP.marks(optS("phone.marks"))); push(); touch() }
    func setMarks(_ s: String) { setOpt("phone.marks", s); chrono.marks = PhoneHTTP.marks(s); push() }

    /// Réduite, la fenêtre reste ouverte dans un coin de l'écran du Mac et disparaît des partages d'écran.
    func smaller() {
        guard let w = window else { return }
        small = true
        w.setContentSize(PhoneView.tiny)
        w.sharingType = .none
        let screen =
            NSScreen.screens.first { s in
                (s.deviceDescription[.init("NSScreenNumber")] as? CGDirectDisplayID).map { CGDisplayIsBuiltin($0) != 0 } ?? false
            } ?? w.screen
        #if DEBUG
        if ToolWindow.testing { return }
        #endif
        if let r = screen?.visibleFrame { w.setFrameOrigin(CGPoint(x: r.maxX - w.frame.width - 16, y: r.minY + 16)) }
    }
    func bigger() {
        guard small, let w = window else { return }
        small = false
        w.setContentSize(PhoneView.size)
        w.sharingType = opt("safety.hideCapture") ? .none : .readOnly
        #if DEBUG
        if ToolWindow.testing { return }
        #endif
        w.center()
    }
}
