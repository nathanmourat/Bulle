import Accelerate
import AppKit
import AVFoundation
import CoreAudio
import Speech
import SwiftUI

enum MusicPlus {
    static let history = Stored<Played>("morceaux", like: Played())
    private static var paused = false, timer: Timer?, stopAt: DispatchWorkItem?
    static func start() { if opt("sound.bars") { Visual.shared.update() } }
    static func track(_ m: Media) {
        guard !m.title.isEmpty else { return }
        if opt("sound.track") { Toast.show("music.note", [m.title, m.artist].filter { !$0.isEmpty }.joined(separator: " · "), seconds: 3) }
        if opt("sound.history"), history.list.last?.title != m.title { history.list = Array((history.list + [Played(t: Date().timeIntervalSince1970, title: m.title, artist: m.artist, app: m.app)]).suffix(500)) }
    }
    static func volume(_ then: @escaping (Double) -> Void) { guard !Media.shared.app.isEmpty else { return }; Run.script("tell application \"\(Media.shared.app)\" to return sound volume") { if let v = $0?.int32Value { then(Double(v)) } } }
    static func setVolume(_ v: Double) { guard !Media.shared.app.isEmpty else { return }; Run.script("tell application \"\(Media.shared.app)\" to set sound volume to \(Int(v))") }
    /// Baisse la musique, l'arrête, puis remet le volume d'avant.
    static func stop() {
        let m = Media.shared, d = optN("sound.fade"); guard m.playing else { return }
        guard d > 0 else { m.command("playpause"); return }
        volume { v in
            var i = 0.0; timer?.invalidate()
            timer = Timer.scheduledTimer(withTimeInterval: d / 15, repeats: true) { t in
                i += 1; setVolume(v * (1 - i / 15)); if i >= 15 { t.invalidate(); m.command("pause"); m.playing = false; DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { setVolume(v) } }
            }
        }
    }
    static func sleep() {
        stopAt?.cancel(); stopAt = nil
        guard let s = Ask.text("Arrêter la musique dans combien de minutes ?", "Vide : annuler le minuteur en cours.", "30"), let n = Double(fr: s), n > 0 else { return }
        let w = DispatchWorkItem { stop(); Ambience.shared.stop() }; stopAt = w; DispatchQueue.main.asyncAfter(deadline: .now() + n * 60, execute: w)
        Toast.show("moon.zzz", "La musique s'arrêtera dans \(Fmt.n(n)) min", seconds: 3)
    }
    static func headphones(_ d: BTDevice, _ on: Bool) {
        guard opt("sound.headset"), d.symbol.contains("airpods") || d.symbol == "headphones" else { return }
        if !on, Media.shared.playing { paused = true; Media.shared.command("pause"); Media.shared.playing = false }
        else if on, paused { paused = false; DispatchQueue.main.asyncAfter(deadline: .now() + 2) { Media.shared.command("play"); Media.shared.playing = true } }
    }
    static func like() {
        guard Media.shared.app == "Music" else { Toast.show("heart", Media.shared.app == "Spotify" ? "Spotify ne laisse pas les autres apps aimer un morceau" : "Aucun morceau dans Musique"); return }
        Run.script("tell application \"Music\" to set favorited of current track to true") { Toast.show($0 == nil ? "heart.slash" : "heart.fill", $0 == nil ? "Musique a refusé" : "Ajouté aux favoris", seconds: 2) }
    }
    private static func quoted(_ s: String) -> String { "\"" + s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\"" }
    static func add() {
        let p = optS("sound.playlist"); guard Media.shared.app == "Music", !p.isEmpty else { Toast.show("text.badge.plus", p.isEmpty ? "Choisis d'abord la liste dans les réglages" : "Possible seulement avec Musique"); return }
        Run.script("tell application \"Music\" to duplicate current track to playlist \(quoted(p))") {
            Toast.show($0 == nil ? "xmark" : "checkmark", $0 == nil ? "Musique a refusé : le morceau doit être dans ta bibliothèque" : "Ajouté à « \(p) »", seconds: 3)
        }
    }
    static func open(_ s: String) {
        if s.hasPrefix("spotify:") || s.hasPrefix("https://open.spotify.com/"), let u = URL(string: s) {
            NSWorkspace.shared.open(u)
        } else {
            Run.script("tell application \"Music\" to play playlist \(quoted(s))") { if $0 == nil { Toast.show("music.note.list", "Liste introuvable dans Musique") } }
        }
    }
    static func queue() {
        guard Media.shared.app == "Music" else { Toast.show("list.bullet", "Seule l'app Musique donne sa liste aux autres apps"); return }
        Run.script(
            "tell application \"Music\"\nset i to index of current track\nset p to current playlist\nset n to count of tracks of p\nset o to {}\nrepeat with k from i to (i + 25)\nif k > n then exit repeat\nset end of o to (name of track k of p) & \" · \" & (artist of track k of p)\nend repeat\nreturn o\nend tell"
        ) { r in
            guard let r, r.numberOfItems > 0 else { Toast.show("list.bullet", "Pas de liste en cours"); return }
            ToolText.show(
                "À suivre",
                (1...r.numberOfItems).compactMap { r.atIndex($0)?.stringValue }.enumerated().map { ($0.offset == 0 ? "▶ " : "   ") + $0.element }.joined(separator: "\n")
                    + "\n\nOrdre de la liste ; la lecture aléatoire n'est pas prise en compte.")
        }
    }
    static func showHistory() {
        ToolText.show(
            "Morceaux écoutés",
            history.list.isEmpty
                ? "L'historique est vide. Active-le dans Réglages > Son et musique."
                : history.list.reversed().map { "\(Date(timeIntervalSince1970: $0.t).formatted(date: .numeric, time: .shortened))  \($0.title) · \($0.artist)" }.joined(separator: "\n"))
    }
    /// Touches multimédias : elles commandent aussi un navigateur ou VLC.
    static func key(_ k: Int32) {
        for down in [true, false] {
            NSEvent.otherEvent(
                with: .systemDefined, location: .zero, modifierFlags: .init(rawValue: down ? 0xA00 : 0xB00), timestamp: 0, windowNumber: 0, context: nil, subtype: 8,
                data1: Int(k) << 16 | (down ? 0xA : 0xB) << 8, data2: -1)?.cgEvent?.post(tap: .cghidEventTap)
        }
    }
    static func press(_ c: String) {
        if Media.shared.app.isEmpty {
            key(["playpause": 16, "next track": 17, "previous track": 18][c] ?? 16)
        } else if c == "playpause", Media.shared.playing, optN("sound.fade") > 0 {
            stop()
        } else {
            Media.shared.command(c)
        }
    }
}

/// Position dans le morceau, demandée au lecteur toutes les 5 secondes tant qu'elle s'affiche.
final class Progress2: ObservableObject {
    static let shared = Progress2()
    @Published var part = 0.0
    private var length = 0.0, position = 0.0, at = Date(), ticks = 0
    func tick() {
        let m = Media.shared; guard !m.app.isEmpty, m.playing else { return }
        ticks += 1
        if ticks % 5 == 1 {
            Run.script("tell application \"\(m.app)\" to return {player position, duration of current track}") { r in
                guard let r, r.numberOfItems == 2 else { return }; self.position = r.atIndex(1)?.doubleValue ?? 0; let d = r.atIndex(2)?.doubleValue ?? 0
                self.length = m.app == "Spotify" ? d / 1000 : d; self.at = Date()
            }
        }
        if length > 0 { part = min(1, (position + Date().timeIntervalSince(at)) / length) }
    }
}
struct MusicPiece: View {
    @ObservedObject private var m = Media.shared
    @ObservedObject private var p = Progress2.shared
    private let tick = Timer.publish(every: 1, on: .main, in: .common).autoconnect()
    let side: Bool
    var body: some View {
        let l = side ? AnyLayout(VStackLayout(spacing: 7)) : AnyLayout(HStackLayout(spacing: 9))
        l {
            Image(systemName: "backward.fill").button("Morceau précédent") { MusicPlus.press("previous track") }
            Image(systemName: m.playing ? "pause.fill" : "play.fill").button(m.title.isEmpty ? "Lecture" : "\(m.title), \(m.artist)") { MusicPlus.press("playpause") }
            Image(systemName: "forward.fill").button("Morceau suivant") { MusicPlus.press("next track") }
            if opt("sound.bars") { VisualBars() }
        }
        .overlay(alignment: .bottom) {
            if opt("sound.progress"), !m.title.isEmpty {
                GeometryReader { g in Capsule().fill(Look.ink.opacity(0.2)).overlay(alignment: .leading) { Capsule().fill(Look.ink.opacity(0.85)).frame(width: g.size.width * p.part) } }.frame(
                    height: 2
                ).offset(y: 5).onReceive(tick) { _ in p.tick() }
            }
        }
    }
}

/// Niveau sonore en cinq bandes, lu sur une copie du son du Mac.
final class Visual: ObservableObject {
    static let shared = Visual()
    @Published var bars = [Float](repeating: 0, count: 5)
    private var tap: AppTap?, timer: Timer?
    static let size = 1024
    private let ring = UnsafeMutablePointer<Float>.allocate(capacity: size), at = UnsafeMutablePointer<Int>.allocate(capacity: 1)
    private init() { ring.initialize(repeating: 0, count: Self.size); at.initialize(to: 0) }
    func update() {
        timer?.invalidate(); timer = nil; tap = nil
        guard opt("sound.bars") else { return }
        Private.audioCapture { ok in
            guard ok, let u = Sound.shared.outputs.first(where: { $0.id == Sound.shared.output })?.uid, let t = AppTap(process: nil, excluding: Sound.me, output: u, gain: 0, listen: (self.ring, self.at)) else { return }
            self.tap = t
            self.timer = Timer.scheduledTimer(withTimeInterval: 1 / 15, repeats: true) { [weak self] _ in self?.draw() }
        }
    }
    static func levels(_ x: [Float]) -> [Float] {
        let n = x.count; guard let f = vDSP.FFT(log2n: vDSP_Length(log2(Double(n))), radix: .radix2, ofType: DSPSplitComplex.self) else { return [] }
        var re = [Float](repeating: 0, count: n / 2), im = re, m = re
        let w = vDSP.multiply(x, vDSP.window(ofType: Float.self, usingSequence: .hanningDenormalized, count: n, isHalfWindow: false))
        re.withUnsafeMutableBufferPointer { r in im.withUnsafeMutableBufferPointer { i in
            var s = DSPSplitComplex(realp: r.baseAddress!, imagp: i.baseAddress!)
            w.withUnsafeBytes { vDSP_ctoz($0.bindMemory(to: DSPComplex.self).baseAddress!, 2, &s, 1, vDSP_Length(n / 2)) }
            f.forward(input: s, output: &s); vDSP.absolute(s, result: &m)
        } }
        return [1..<4, 4..<10, 10..<28, 28..<90, 90..<300].map { b in let e = m[b].reduce(0, +) / Float(b.count) / Float(n) * 2; return min(1, max(0, (20 * log10(max(e, 1e-6)) + 70) / 60)) }
    }
    private func draw() {
        guard !Pulse.shared.paused else { return }
        let i = at.pointee, l = Self.levels((0..<Self.size).map { ring[(i + $0) % Self.size] })
        let next = zip(bars, l).map { max($1, $0 * 0.82) }.map { $0 < 0.02 ? 0 : $0 }
        if next != bars { bars = next }
    }
}
private struct VisualBars: View {
    @ObservedObject private var v = Visual.shared
    var body: some View {
        HStack(alignment: .bottom, spacing: 2) { ForEach(0..<5, id: \.self) { i in Capsule().fill(Look.ink.opacity(0.85)).frame(width: 3, height: 3 + 15 * CGFloat(v.bars[safe: i] ?? 0)) } }.frame(
            height: 18, alignment: .bottom
        ).accessibilityHidden(true)
    }
}

struct SoundMore: View {
    @ObservedObject private var s = Sound.shared
    @StateObject private var pan = Box(Float(0.5))
    private func b(_ i: String, _ t: String, _ a: @escaping () -> Void) -> some View {
        Button {
            a()
        } label: {
            VStack(spacing: 4) {
                Image(systemName: i).font(.bulle(size: 15)); Text(t).font(.bulle(size: 9.5)).lineLimit(1).minimumScaleFactor(0.8)
            }.frame(maxWidth: .infinity).frame(height: 48).tile(13)
        }.buttonStyle(PressStyle()).help(t)
    }
    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 8) {
            b("slider.vertical.3", "Égaliseur") { EQView.show() }; b("hifispeaker.2", "Deux sorties") { Duo.menu() }; b("mic", "Micro") { MicView.show() }; b("record.circle", "Enregistrer") { Recorder.shared.toggle() }
            b("cloud.rain", "Ambiance") { Ambience.shared.menu() }; b("moon.zzz", "Arrêt dans…") { MusicPlus.sleep() }; b("speaker.wave.2", "Test G / D") { SpeakerTest.run() }; b("list.bullet", "À suivre") { MusicPlus.queue() }
        }
        if let v = CA.get(s.output, kAudioHardwareServiceDeviceProperty_VirtualMainBalance, kAudioDevicePropertyScopeOutput, Float(0.5)) {
            HStack {
                Text("G")
                Slider(
                    value: Binding(
                        get: { pan.v },
                        set: { x in
                            let y = abs(x - 0.5) < 0.03 ? 0.5 : x; pan.v = y; CA.set(s.output, kAudioHardwareServiceDeviceProperty_VirtualMainBalance, kAudioDevicePropertyScopeOutput, y)
                        }), in: 0...1)
                Text("D")
            }.font(.bulle(size: 12, weight: .semibold)).padding(10).tile(14).onAppear { pan.v = v }.accessibilityLabel("Équilibre gauche et droite")
        }
    }
}
