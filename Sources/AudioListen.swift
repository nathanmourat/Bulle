import AppKit
import AVFoundation
import Speech
import SwiftUI

/// Lecture d'un enregistrement, avec saut au moment voulu.
final class Listen: ObservableObject {
    @Published private(set) var url: URL?
    @Published private(set) var time = 0.0
    @Published private(set) var length = 0.0
    @Published private(set) var playing = false
    @Published var rate: Float = 1 { didSet { player?.rate = rate } }
    private var player: AVAudioPlayer?, timer: Timer?

    @discardableResult func load(_ u: URL?) -> Bool {
        guard u != url || player == nil else { return true }
        stop()
        url = u
        player = u.flatMap { try? AVAudioPlayer(contentsOf: $0) }
        player?.enableRate = true
        length = player?.duration ?? 0
        time = 0
        return player != nil
    }
    /// Va à cet instant et lance la lecture.
    func seek(_ t: Double) {
        guard let p = player else { Toast.show("waveform.slash", "Cet enregistrement ne se lit pas"); return }
        p.currentTime = min(max(0, t), max(0, length - 0.05))
        time = p.currentTime
        play()
    }
    func toggle() { playing ? pause() : play() }
    private func play() {
        guard let p = player else { return }
        playing = true
        #if DEBUG
        if Unseen.on { return }      // un essai ne fait aucun bruit
        #endif
        p.rate = rate
        p.play()
        timer?.invalidate()
        let t = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in self?.follow() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }
    private func follow() {
        guard let p = player else { return }
        time = p.currentTime
        if !p.isPlaying { pause(); if length - p.currentTime < 0.3 || p.currentTime == 0 { time = 0 } }
    }
    func pause() { player?.pause(); timer?.invalidate(); timer = nil; if playing { playing = false } }
    func stop() { pause(); player?.stop(); player = nil; url = nil; time = 0; length = 0 }
    deinit { timer?.invalidate() }
}

struct PlayerBar: View {
    @ObservedObject var player: Listen
    private static let rates: [Float] = [0.75, 1, 1.25, 1.5, 2]
    var body: some View {
        HStack(spacing: 10) {
            button("Reculer de 10 s", "gobackward.10") { player.seek(player.time - 10) }
            button(player.playing ? "Pause" : "Écouter", player.playing ? "pause.fill" : "play.fill") { player.toggle() }
            button("Avancer de 10 s", "goforward.10") { player.seek(player.time + 10) }
            Text(OralRun.clock(player.time)).monospacedDigit().font(.caption).frame(width: 52, alignment: .trailing)
            Slider(value: Binding(get: { min(player.time, player.length) }, set: { player.seek($0) }), in: 0...max(1, player.length)).accessibilityLabel(
                tr("Position dans l'enregistrement"))
            Text(OralRun.clock(player.length)).monospacedDigit().font(.caption).frame(width: 52, alignment: .leading)
            Picker("Vitesse", selection: $player.rate) { ForEach(Self.rates, id: \.self) { Text("× \(Fmt.n(Double($0)))").tag($0) } }.labelsHidden()
                .accessibilityLabel(tr("Vitesse")).frame(width: 74)
        }.padding(.horizontal, 10).frame(height: 38).tile(12).disabled(player.length == 0)
    }
    private func button(_ n: String, _ s: String, _ run: @escaping () -> Void) -> some View {
        Button(action: run) { Image(systemName: s).frame(width: 24, height: 24).contentShape(.rect) }.buttonStyle(PressStyle()).accessibilityLabel(tr(n))
            .help(tr(n))
    }
}

/// Transcription sur le Mac, morceau par morceau. L'heure de chaque mot est celle du morceau plus celle que donne macOS.
final class Scribe: ObservableObject {
    /// 0 à 1 pendant le travail, nil sinon.
    @Published private(set) var progress: Double?
    @Published private(set) var state = ""
    private var job: Task<Void, Never>?
    static var locale: Locale { Locale(identifier: ["fr-FR", "en-US", "es-ES"][safe: optI("oral.lang")] ?? "fr-FR") }
    static let piece = 55.0      // la dictée de macOS travaille bien jusqu'à une minute

    func stop() { job?.cancel(); job = nil; progress = nil }
    /// `done` reçoit nil après un échec, expliqué dans `state`. Rien n'est appelé après un arrêt demandé.
    func run(_ u: URL, _ done: @escaping ([Heard]?) -> Void) {
        #if DEBUG
        if Unseen.on { return }
        #endif
        guard job == nil else { return }
        progress = 0
        state = ""
        SFSpeechRecognizer.requestAuthorization { a in
            DispatchQueue.main.async { [weak self] in
                guard let self, self.progress != nil else { return }
                guard a == .authorized, let r = SFSpeechRecognizer(locale: Self.locale), r.supportsOnDeviceRecognition else {
                    self.progress = nil
                    self.state = "La transcription sur le Mac n'est pas disponible : active la dictée dans cette langue"
                    return
                }
                self.job = Task { @MainActor [weak self] in
                    let l = await self?.work(u, r)
                    guard let self, !Task.isCancelled else { return }
                    self.job = nil
                    self.progress = nil
                    if l?.isEmpty == true { self.state = "Aucune parole reconnue" }
                    done(l)
                }
            }
        }
    }

    /// nil : échec, déjà expliqué dans `state`.
    @MainActor private func work(_ u: URL, _ r: SFSpeechRecognizer) async -> [Heard]? {
        guard let f = try? AVAudioFile(forReading: u), f.length > 0 else { state = "Cet enregistrement ne se lit pas"; return nil }
        let rate = f.processingFormat.sampleRate
        var out: [Heard] = [], missed = 0, pieces = 0
        while f.framePosition < f.length {
            guard !Task.isCancelled else { return nil }
            let at = f.framePosition
            guard let b = await Task.detached(priority: .userInitiated, operation: { Self.next(f) }).value else { break }
            pieces += 1
            do { out += HeardWords.shifted(try await Self.hear(b, r), by: Double(at) / rate) } catch { missed += 1 }
            progress = Double(f.framePosition) / Double(f.length)
        }
        if missed > 0, missed == pieces { state = "macOS n'a rien pu transcrire. Vérifie que la dictée marche dans cette langue."; return nil }
        if missed > 0 { state = trFormat("%ld passages sans parole reconnue", missed) }
        return out
    }
    /// Le morceau suivant, coupé à l'endroit le plus calme de ses dix dernières secondes.
    static func next(_ f: AVAudioFile) -> AVAudioPCMBuffer? {
        let format = f.processingFormat, rate = format.sampleRate, from = f.framePosition, left = f.length - from
        let want = AVAudioFrameCount(min(Double(left), piece * rate))
        guard want > 0, let b = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: want), (try? f.read(into: b, frameCount: want)) != nil, b.frameLength > 0
        else { return nil }
        guard left > AVAudioFramePosition(want), let x = b.floatChannelData?[0] else { return b }
        let step = Int(rate * 0.2), n = Int(b.frameLength) / max(1, step)
        let levels = (0..<n).map { k in (0..<step).reduce(Float(0)) { $0 + abs(x[k * step + $1]) } }
        let cut = HeardWords.quiet(levels, from: n - 50) * step + step / 2
        guard cut > step else { return b }
        b.frameLength = AVAudioFrameCount(cut)
        f.framePosition = from + AVAudioFramePosition(cut)
        return b
    }
    /// Une demande à la dictée, avec une seule réponse, deux minutes au plus.
    private static func hear(_ b: AVAudioPCMBuffer, _ r: SFSpeechRecognizer) async throws -> [Heard] {
        let q = SFSpeechAudioBufferRecognitionRequest()
        q.requiresOnDeviceRecognition = true
        q.addsPunctuation = true
        q.shouldReportPartialResults = false
        q.append(b)
        q.endAudio()
        let once = Once()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { c in
                once.set(c)
                once.task = r.recognitionTask(with: q) { x, e in
                    if let x { once.add(x.bestTranscription.segments.map { Heard(t: $0.timestamp, d: $0.duration, m: $0.substring) }) }
                    if x?.isFinal == true { once.end(nil) } else if let e { once.end(e) }
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 120) { once.end(CancellationError()) }
            }
        } onCancel: {
            once.end(CancellationError())
        }
    }
    /// Garde la réponse jusqu'à la fin, puis ne répond qu'une fois. macOS appelle depuis plusieurs fils.
    private final class Once: @unchecked Sendable {
        private let lock = NSLock()
        private var c: CheckedContinuation<[Heard], Error>?, got: [Heard] = [], over = false
        var task: SFSpeechRecognitionTask?
        /// Un arrêt demandé avant même le départ : la réponse part dès que quelqu'un l'attend.
        private var early: Error?
        func set(_ x: CheckedContinuation<[Heard], Error>) {
            let e = lock.withLock { () -> Error? in
                c = early == nil ? x : nil
                return early
            }
            if let e { x.resume(throwing: e) }
        }
        func add(_ l: [Heard]) { lock.withLock { got = HeardWords.join(got, l) } }
        func end(_ e: Error?) {
            let (k, l) = lock.withLock { () -> (CheckedContinuation<[Heard], Error>?, [Heard]) in
                if c == nil, !over { early = e }
                guard !over, let k = c else { return (nil, []) }
                over = true
                c = nil
                return (k, got)
            }
            guard let k else { return }
            if e != nil { task?.cancel() }
            // Des mots déjà reçus valent mieux qu'une erreur en fin de morceau.
            if let e, l.isEmpty { k.resume(throwing: e) } else { k.resume(returning: l) }
        }
    }
}
