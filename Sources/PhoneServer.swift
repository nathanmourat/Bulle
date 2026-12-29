import Foundation
import Network
import UniformTypeIdentifiers

/// Ce que le Mac propose au téléphone. Le téléphone ne connaît que le numéro, jamais l'emplacement.
struct PhoneShare: Identifiable, Equatable {
    var id = 0
    var name = ""
    var size = 0
    var url: URL?
    var text: String?
    /// Montrée dans la page, pour pouvoir la garder dans Photos d'un appui long.
    var picture: Bool {
        url.flatMap { UTType(filenameExtension: $0.pathExtension) }.map { t in [UTType.jpeg, .png, .heic, .gif, .webP].contains { t.conforms(to: $0) }
        } ?? false && size < 25_000_000
    }
}
struct PhoneDevice: Identifiable, Equatable {
    enum State { case waiting, welcome, refused }
    let id: String, name: String, ip: String
    /// Trois chiffres montrés sur le téléphone et sur le Mac : deux « iPhone » qui attendent ne se confondent plus.
    var code = "000"
    var state = State.waiting
}
enum PhoneKey: String, CaseIterable {
    case next = "suivante", back = "precedente", play = "lecture", louder = "plus", quieter = "moins", start = "depart", pause = "pause", zero =
        "zero"
}

/// Chronomètre partagé : le téléphone reçoit le temps écoulé et le fait avancer lui-même.
struct PhoneChrono: Equatable {
    var since: Date?, before = 0.0, marks: [Int] = []
    var running: Bool { since != nil }
    func elapsed(_ now: Date = Date()) -> Double { before + (since.map { max(0, now.timeIntervalSince($0)) } ?? 0) }
    mutating func toggle(_ now: Date = Date()) { if running { before = elapsed(now); since = nil } else { since = now } }
}

/// Serveur d'une seule ouverture du pont : une adresse, un port tiré par macOS, un secret. Il s'arrête une fois pour toutes.
/// Tout se passe dans une seule file, y compris l'état : rien n'est lu par deux fils à la fois.
final class PhoneServer {
    enum Event {
        case ready(UInt16), down(String), asks(PhoneDevice), came(URL), text(String), key(PhoneKey), active, moving(String, Double), stopped(String)
    }
    /// Ce que le Mac peut changer en cours de route.
    struct Desk {
        var shares: [PhoneShare] = []; var devices: [PhoneDevice] = []; var remote = false; var chrono = PhoneChrono(); var ask = true
        var biggest = 2_000_000_000
    }

    let secret: String, ip: String
    private let queue = DispatchQueue(label: "bulle.telephone", qos: .userInitiated)
    private var desk = Desk(), listener: NWListener?, links: [ObjectIdentifier: PhoneLink] = [:], port: UInt16 = 0, over = false, taps: [Date] = []
    private let folder: URL, tell: (Event) -> Void, page: (String) -> String
    /// Connexions en tout, par adresse encore inconnue, et pour toutes ces adresses réunies : les autres places restent aux appareils acceptés.
    static let most = 16, each = 6, strangers = 10

    /// `tell` est appelé sur le fil principal ; `page` rend la page à servir pour un numéro à usage unique.
    init?(ip: String, folder: URL, page: @escaping (String) -> String, tell: @escaping (Event) -> Void) {
        guard let s = PhoneHTTP.secret() else { return nil }
        secret = s
        self.ip = ip
        self.folder = folder
        self.page = page
        self.tell = { e in DispatchQueue.main.async { tell(e) } }
    }
    deinit { listener?.cancel() }
    func address(_ port: UInt16) -> String { "http://\(ip):\(port)/\(secret)" }

    func start() {
        queue.async { [self] in
            let p = NWParameters.tcp
            p.requiredLocalEndpoint = .hostPort(host: NWEndpoint.Host(ip), port: .any)
            p.includePeerToPeer = false
            guard !over, listener == nil, let l = try? NWListener(using: p) else {
                tell(.down(tr("macOS refuse d'ouvrir le pont sur ce réseau."))); return
            }
            l.stateUpdateHandler = { [weak self, weak l] s in
                guard let self, !self.over else { return }
                switch s {
                case .ready: self.port = l?.port?.rawValue ?? 0; self.tell(.ready(self.port))
                case .failed(let e): self.tell(.down(e.localizedDescription)); self.end()
                case .waiting(let e): self.tell(.down(e.localizedDescription)); self.end()
                default: break
                }
            }
            l.newConnectionHandler = { [weak self] c in
                guard let self, !self.over, self.room(PhoneLink.address(c)) else { c.forceCancel(); return }
                let k = PhoneLink(c, self.queue, self)
                self.links[ObjectIdentifier(k)] = k
                k.start()
            }
            listener = l
            l.start(queue: queue)
        }
    }
    /// Coupe tout de suite : l'écoute, les transferts en cours, les fichiers à moitié reçus.
    func stop() { queue.async { self.end() } }
    private func end() {
        guard !over else { return }
        over = true
        listener?.stateUpdateHandler = nil
        listener?.newConnectionHandler = nil
        listener?.cancel()
        listener = nil
        links.values.forEach { $0.close() }
        links = [:]
        desk = Desk()
    }
    func change(_ f: @escaping (inout Desk) -> Void) {
        queue.async {
            guard !self.over else { return }
            f(&self.desk)
            self.cut()
        }
    }
    /// Un appareil déconnecté ou un fichier retiré : ce qui était en route s'arrête aussi.
    private func cut() {
        for k in Array(links.values) {
            let out = k.device.map { id in !desk.devices.contains { $0.id == id && $0.state == .welcome } } ?? false
            if out || k.share.map({ n in !desk.shares.contains { $0.id == n } }) ?? false { k.close() }
        }
    }
    private func room(_ ip: String) -> Bool {
        Self.room(ip, links.values.map(\.from), Set(desk.devices.filter { $0.state == .welcome }.map(\.ip)))
    }
    /// Une place est-elle libre pour cette adresse ? Des connexions muettes venues d'ailleurs ne prennent jamais celles d'un appareil accepté.
    static func room(_ ip: String, _ open: [String], _ known: Set<String>) -> Bool {
        guard open.count < most else { return false }
        if known.contains(ip) { return true }
        return open.filter { $0 == ip }.count < each && open.filter { !known.contains($0) }.count < strangers
    }
    func gone(_ k: PhoneLink) { links[ObjectIdentifier(k)] = nil }
    #if DEBUG
    /// Nombre de connexions ouvertes, et vrai si l'écoute est coupée.
    var pulse: (links: Int, over: Bool) { queue.sync { (links.count, over) } }
    #endif

    // MARK: Demandes

    /// Vérifie le secret, l'adresse demandée et l'appareil, puis rend quoi faire. Appelé dans la file du serveur.
    func answer(_ h: PhoneHTTP.Head, _ from: String) -> PhoneLink.Reply {
        // Tout se compare, même quand le début est déjà faux.
        let right = PhoneHTTP.same(h.path.first ?? "", secret), host = PhoneHTTP.same(h.headers["host"] ?? "", "\(ip):\(port)")
        guard right, host else { return .send(PhoneHTTP.nothing) }
        if let o = h.headers["origin"], o != "http://\(ip):\(port)" { return .send(PhoneHTTP.nothing) }
        // Le témoin voyage sans chiffrement : lu puis rejoué depuis une autre adresse, il ne vaut rien et l'accord est redemandé.
        let known = PhoneHTTP.cookie(h).flatMap { c in desk.devices.first { PhoneHTTP.same($0.id, c) } }.flatMap { $0.ip == from ? $0 : nil }
        let route = h.path.count > 1 ? h.path[1] : "", rest = h.path.count > 2 ? h.path[2] : nil
        if route.isEmpty { return h.method == "GET" ? welcome(known, h, from) : .send(PhoneHTTP.nothing) }
        guard let known else { return .send(PhoneHTTP.head(403)) }
        if route == "etat", rest == nil, h.method == "GET" { return json(state(known)) }
        guard known.state == .welcome else { return .send(PhoneHTTP.head(403)) }
        switch (h.method, route) {
        case ("GET", "f"), ("GET", "v"):
            guard let s = rest.flatMap({ Int($0) }).flatMap({ n in desk.shares.first { $0.id == n } }), let u = s.url, route == "f" || s.picture
            else { return .send(PhoneHTTP.head(404)) }
            tell(.active)
            return .file(u, s, inline: route == "v", known.id)
        case ("POST", "envoi") where rest == nil:
            guard h.length > 0 else { return .send(PhoneHTTP.head(403)) }
            guard h.length <= desk.biggest else { return .send(PhoneHTTP.head(413)) }
            let free =
                (try? folder.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]))?.volumeAvailableCapacityForImportantUsage
                ?? .max
            guard Int64(h.length) < free - 200_000_000 else { return .send(PhoneHTTP.head(507)) }
            return .take(PhoneHTTP.dated(PhoneHTTP.name(h.headers["x-nom"] ?? "")), known.id)
        case ("POST", "texte") where rest == nil:
            return h.length > 0 && h.length <= 200_000 ? .read(known.id) { [weak self] d in self?.text(d) ?? false } : .send(PhoneHTTP.head(413))
        case ("POST", "touche") where rest == nil:
            return desk.remote && h.length <= 20 ? .read(known.id) { [weak self] d in self?.key(d) ?? false } : .send(PhoneHTTP.head(403))
        default: return .send(PhoneHTTP.head(404))
        }
    }
    private func json(_ o: [String: Any]) -> PhoneLink.Reply {
        let d = (try? JSONSerialization.data(withJSONObject: o)) ?? Data("{}".utf8)
        return .send(PhoneHTTP.head(200, "application/json; charset=utf-8", d.count) + d)
    }

    /// Première visite : l'appareil reçoit un témoin et, sauf réglage contraire, attend un clic sur le Mac.
    private func welcome(_ known: PhoneDevice?, _ h: PhoneHTTP.Head, _ from: String) -> PhoneLink.Reply {
        guard let once = PhoneHTTP.secret() else { return .send(PhoneHTTP.nothing) }
        var more: [(String, String)] = []
        if known == nil {
            guard desk.devices.count < 12, let id = PhoneHTTP.secret() else { return .send(PhoneHTTP.nothing) }
            // Le tout premier entre seul si on l'a permis ; les suivants demandent toujours, même quand plus personne n'est connecté.
            var d = PhoneDevice(id: id, name: PhoneHTTP.device(h.headers["user-agent"] ?? ""), ip: from, code: code())
            if !desk.ask, desk.devices.isEmpty { d.state = .welcome }
            desk.devices.append(d)
            tell(.asks(d))
            more.append(("Set-Cookie", "bulle=\(id); Path=/\(secret); HttpOnly; SameSite=Strict"))
        }
        let d = Data(page(once).utf8)
        let csp = [
            "default-src 'none'", "style-src 'nonce-\(once)'", "script-src 'nonce-\(once)'", "img-src 'self'", "connect-src 'self'",
            "base-uri 'none'", "form-action 'none'",
            "frame-ancestors 'none'"
        ].joined(separator: "; ")
        return .send(PhoneHTTP.head(200, "text/html; charset=utf-8", d.count, more, csp: csp) + d)
    }
    /// Trois chiffres au hasard, jamais les mêmes pour deux appareils de cette ouverture.
    private func code() -> String {
        let used = Set(desk.devices.map(\.code))
        return (0..<1000).map { String(format: "%03d", $0) }.filter { !used.contains($0) }.randomElement() ?? "000"
    }
    private func state(_ d: PhoneDevice) -> [String: Any] {
        guard d.state == .welcome else { return ["ok": false, "non": d.state == .refused, "code": d.code] }
        let c = desk.chrono
        return [
            "ok": true, "max": desk.biggest, "remote": desk.remote,
            "files": desk.shares.map { s -> [String: Any] in
                s.text.map { ["id": s.id, "t": $0] } ?? ["id": s.id, "n": s.name, "s": Fmt.bytes(Double(s.size)), "i": s.picture]
            },
            "chrono": ["on": c.running, "t": (c.elapsed() * 1000).rounded() / 1000, "marks": c.marks] as [String: Any]
        ]
    }
    private func text(_ d: Data) -> Bool {
        guard let s = String(data: d, encoding: .utf8), !s.contains("\0"), !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return false
        }
        tell(.text(s))
        return true
    }
    /// Quinze appuis par seconde au plus : un doigt n'en fait pas autant.
    private func key(_ d: Data) -> Bool {
        guard desk.remote, let k = PhoneKey(rawValue: String(decoding: d, as: UTF8.self)) else { return false }
        let now = Date()
        taps = taps.filter { now.timeIntervalSince($0) < 1 }
        guard taps.count < 15 else { return false }
        taps.append(now)
        tell(.key(k))
        return true
    }

    // MARK: Fichiers reçus

    func part() -> URL { Scratch.url(.inbox) }
    /// Des morceaux partent encore vers le téléphone : le pont ne doit pas se croire oublié.
    func busy() { tell(.active) }
    /// Range le fichier reçu sous un nom libre, avec la marque « vient d'ailleurs » que macOS vérifie à l'ouverture.
    func keep(_ part: URL, _ name: String) -> Bool {
        var u = part, v = URLResourceValues()
        v.quarantineProperties = [
            kLSQuarantineTypeKey as String: kLSQuarantineTypeOtherDownload as String, kLSQuarantineAgentNameKey as String: "Bulle"
        ]
        try? u.setResourceValues(v)
        let to = FileOps.free(folder, name)
        guard (try? FileManager.default.moveItem(at: part, to: to)) != nil else { return false }
        tell(.came(to))
        return true
    }
    func moving(_ n: String, _ p: Double) { tell(.moving(n, p)) }
    func stopped(_ n: String) { if !over { tell(.stopped(n)) } }
}
