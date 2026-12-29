import Foundation
import Network
import UniformTypeIdentifiers

/// Une connexion : une demande, une réponse, puis on raccroche.
final class PhoneLink {
    /// Les transferts portent l'identifiant de l'appareil : le déconnecter les coupe.
    enum Reply { case send(Data), file(URL, PhoneShare, inline: Bool, String), take(String, String), read(String, (Data) -> Bool) }
    static let chunk = 256 << 10
    /// Secondes laissées pour écrire l'en-tête, puis entre deux morceaux.
    static var patience = (head: 3.0, body: 30.0)

    /// D'où vient la connexion, puis l'appareil accepté et le fichier qu'elle transporte.
    let from: String
    private(set) var device: String?, share: Int?
    private let c: NWConnection, queue: DispatchQueue
    private weak var server: PhoneServer?
    private var kept = Data(), closed = false, last = Date(), limit = 0.0, out: FileHandle?, part: URL?, name = "", told = 0.0, beat = Date()

    init(_ c: NWConnection, _ q: DispatchQueue, _ s: PhoneServer) { self.c = c; queue = q; server = s; from = Self.address(c) }
    static func address(_ c: NWConnection) -> String {
        guard case .hostPort(let host, _) = c.endpoint else { return "?" }
        return "\(host)".split(separator: "%").first.map(String.init) ?? "?"
    }

    func start() {
        limit = Self.patience.head
        c.stateUpdateHandler = { [weak self] s in if case .failed = s { self?.close() } else if case .cancelled = s { self?.close() } }
        c.start(queue: queue)
        watch()
        head()
    }
    /// Raccroche si rien ne bouge. Un seul rendez-vous à la fois, et aucun une fois la connexion fermée.
    private func watch() {
        let wait = max(0.05, limit - Date().timeIntervalSince(last) + 0.01)
        queue.asyncAfter(deadline: .now() + wait) { [weak self] in
            guard let self, !self.closed else { return }
            if Date().timeIntervalSince(self.last) >= self.limit { self.close() } else { self.watch() }
        }
    }
    func close() {
        guard !closed else { return }
        closed = true
        c.stateUpdateHandler = nil
        c.forceCancel()
        try? out?.close()
        if let part { try? FileManager.default.removeItem(at: part); server?.stopped(name) }
        out = nil
        part = nil
        server?.gone(self)
    }

    // MARK: Lire

    private func head() {
        c.receive(minimumIncompleteLength: 1, maximumLength: 4096) { [weak self] d, _, done, e in
            guard let self, !self.closed else { return }
            // Le délai de l'en-tête compte depuis le début : l'envoyer lettre par lettre ne le prolonge pas.
            if let d { self.kept += d }
            guard let end = self.kept.range(of: Data([13, 10, 13, 10])) else {
                if self.kept.count > PhoneHTTP.maxHead { self.send(PhoneHTTP.nothing) } else if done || e != nil { self.close() } else { self.head() }
                return
            }
            guard let server = self.server else { self.close(); return }
            guard let h = PhoneHTTP.parse(self.kept[..<end.lowerBound]) else { self.send(PhoneHTTP.nothing); return }
            let early = Data(self.kept[end.upperBound...])
            self.kept = Data()
            self.last = Date()
            self.limit = Self.patience.body
            guard early.count <= h.length else { self.send(PhoneHTTP.nothing); return }
            switch server.answer(h, self.from) {
            case .send(let d): self.send(d)
            case .file(let u, let s, let inline, let who):
                (self.device, self.share) = (who, s.id)
                self.give(u, s, inline)
            case .read(let who, let use):
                self.device = who
                self.small(early, h.length) { self.send(use($0) ? PhoneHTTP.head(204) : PhoneHTTP.head(403)) }
            case .take(let n, let who):
                self.device = who
                self.take(n, h.length, early, h.headers["expect"]?.lowercased() == "100-continue")
            }
        }
    }
    /// Petit corps gardé en mémoire ; sa taille a déjà été bornée.
    private func small(_ d: Data, _ total: Int, _ then: @escaping (Data) -> Void) {
        guard d.count < total else { then(d); return }
        c.receive(minimumIncompleteLength: 1, maximumLength: total - d.count) { [weak self] x, _, _, e in
            guard let self, !self.closed else { return }
            guard let x, !x.isEmpty, e == nil else { self.close(); return }
            self.last = Date()
            self.small(d + x, total, then)
        }
    }

    // MARK: Recevoir un fichier

    private func take(_ n: String, _ total: Int, _ early: Data, _ wait: Bool) {
        guard let server else { close(); return }
        let u = server.part()
        guard FileManager.default.createFile(atPath: u.path, contents: nil, attributes: [.posixPermissions: 0o600]),
            let f = try? FileHandle(forWritingTo: u)
        else { send(PhoneHTTP.head(507)); return }
        name = n
        part = u
        out = f
        if wait { c.send(content: Data("HTTP/1.1 100 Continue\r\n\r\n".utf8), completion: .contentProcessed { _ in }) }
        server.moving(n, 0)
        write(early, total, total)
    }
    /// Chaque morceau va sur le disque avant de demander le suivant : la mémoire ne dépend pas de la taille du fichier.
    private func write(_ d: Data, _ left: Int, _ total: Int) {
        guard let out, let server else { close(); return }
        do { try out.write(contentsOf: d) } catch { refuse(); return }
        let left = left - d.count, done = 1 - Double(left) / Double(max(1, total))
        if done - told > 0.02 { told = done; server.moving(name, done) }
        guard left > 0 else {
            let ok = (try? out.close()) != nil && part.map { server.keep($0, name) } ?? false
            self.out = nil
            if ok { part = nil; send(PhoneHTTP.head(204)) } else { refuse() }
            return
        }
        c.receive(minimumIncompleteLength: 1, maximumLength: min(Self.chunk, left)) { [weak self] x, _, _, e in
            guard let self, !self.closed else { return }
            guard let x, !x.isEmpty, e == nil else { self.close(); return }
            self.last = Date()
            self.write(x, left, total)
        }
    }
    /// Plus de place, ou dossier refusé.
    private func refuse() {
        try? out?.close()
        out = nil
        if let part { try? FileManager.default.removeItem(at: part); server?.stopped(name) }
        part = nil
        send(PhoneHTTP.head(507))
    }

    // MARK: Répondre

    private func send(_ d: Data) {
        c.send(content: d, contentContext: .finalMessage, isComplete: true, completion: .contentProcessed { [weak self] _ in self?.wind(5) })
    }
    /// Laisse au téléphone le temps de lire la fin : il raccroche de lui-même quand il a tout reçu.
    private func wind(_ seconds: Double) {
        last = Date()
        limit = seconds
        drain()
        queue.asyncAfter(deadline: .now() + seconds) { [weak self] in self?.close() }
    }
    private func drain() {
        c.receive(minimumIncompleteLength: 1, maximumLength: Self.chunk) { [weak self] _, _, done, e in
            guard let self, !self.closed else { return }
            if done || e != nil { self.close() } else { self.drain() }
        }
    }
    private func give(_ u: URL, _ s: PhoneShare, _ inline: Bool) {
        guard let f = try? FileHandle(forReadingFrom: u), let size = try? f.seekToEnd(), (try? f.seek(toOffset: 0)) != nil else {
            send(PhoneHTTP.head(404)); return
        }
        out = f
        // Seuls les types sans programme dedans gardent leur nom : une page web partagée ne doit pas s'ouvrir ici.
        let t = UTType(filenameExtension: u.pathExtension),
            safe =
                t.map { x in
                    [UTType.jpeg, .png, .heic, .gif, .webP, .pdf, .mpeg4Movie, .quickTimeMovie, .mp3, .mpeg4Audio].contains { x.conforms(to: $0) }
                } ?? false
        let head = PhoneHTTP.head(
            200, safe ? t?.preferredMIMEType ?? "application/octet-stream" : "application/octet-stream", Int(size),
            [PhoneHTTP.attached(s.name, inline: inline)], csp: "default-src 'none'; sandbox")
        c.send(content: head, completion: .contentProcessed { [weak self] e in if e == nil { self?.more(Int(size)) } else { self?.close() } })
    }
    private func more(_ left: Int) {
        guard !closed, let out else { return }
        last = Date()
        if last.timeIntervalSince(beat) >= 1 { beat = last; server?.busy() }
        if left == 0 {
            try? out.close(); self.out = nil
            c.send(content: nil, contentContext: .finalMessage, isComplete: true, completion: .contentProcessed { [weak self] _ in self?.wind(60) })
            return
        }
        // Le fichier a raccourci entre-temps : on coupe, le téléphone verra un échec plutôt qu'un fichier abîmé.
        guard let d = try? out.read(upToCount: min(Self.chunk, left)), !d.isEmpty else { close(); return }
        c.send(content: d, completion: .contentProcessed { [weak self] e in if e == nil { self?.more(left - d.count) } else { self?.close() } })
    }
}
