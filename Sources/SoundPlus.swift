import Accelerate
import AppKit
import AVFoundation
import CoreAudio
import Speech
import SwiftUI

let soundOptions = OptGroup(name: "Son et musique", symbol: "speaker.wave.2", list: [
    num("sound.max", "Volume maximal", "Bulle redescend le volume s'il passe au-dessus. 100 : pas de limite.", 100, 20...100, 5, "%"),
    rows("sound.night", "Volume limité la nuit", "Une plage par ligne : 22:00-07:00."),
    num("sound.nightMax", "Volume maximal la nuit", "", 40, 5...100, 5, "%"),
    tog("sound.fine", "Touches de volume au centième", "Un appui change le volume de 1 % au lieu de 6 %."),
    tog("sound.remember", "Retenir le volume et la sortie de chaque app"),
    rows("sound.duck", "Couper une app quand une autre a du son", "App qui passe devant = app à couper. Exemple : Zoom = Spotify."),
    num("sound.meeting", "Volume de la musique pendant une réunion", "Quand une app utilise le micro. 100 : ne rien changer.", 100, 0...100, 5, "%"),
    rows("sound.hours", "Sortie selon l'heure", "22:00-07:00 = nom de la sortie."),
    rows("sound.screens", "Sortie selon l'écran branché", "Nom de l'écran = nom de la sortie."),
    tog("sound.micOff", "Couper le micro au début d'une réunion"),
    pick("sound.ptt", "Parler en maintenant une touche", "Le micro reste coupé tant que la touche n'est pas tenue.", ["Désactivé", "Option de droite", "Commande de droite", "Fn"], then: { Mic.update() }),
    tog("sound.muted", "Alerte quand tu parles micro coupé", "", then: { Mic.update() }),
    num("sound.fade", "Fondu à l'arrêt de la musique", "Quand l'arrêt vient de Bulle. 0 : arrêt net.", 0, 0...10, 0.5, "s"),
    tog("sound.track", "Message à chaque nouveau morceau"),
    tog("sound.history", "Garder l'historique des morceaux", "500 morceaux, sur ce Mac seulement."),
    tog("sound.progress", "Barre de progression du morceau dans le dock"),
    tog("sound.bars", "Visualiseur dans le dock", "Capte le son du Mac pour en dessiner le niveau. Rien n'est enregistré. Consomme un peu plus de batterie.", then: { Visual.shared.update() }),
    tog("sound.headset", "Reprendre la musique au retour du casque", "Et la mettre en pause à son départ."),
    field("sound.playlist", "Liste où ajouter le morceau en cours", "Nom d'une liste de lecture de Musique."),
    rows("sound.lists", "Listes favorites", "Nom = liste de Musique, ou lien Spotify. Elles deviennent des commandes, épinglables dans le dock."),
    field("sound.ambience", "Fichier d'ambiance personnel", "Chemin d'un son joué en boucle, par exemple un café."),
])

// MARK: - Égaliseur

struct EQSet: Codable, Equatable { var uid = "", name = "", on = false, gains = [Double](repeating: 0, count: 10), boost = 1.0 }
/// Traitement appliqué dans le fil audio : aucune allocation, aucun verrou.
final class Mix {
    static let bands: [Double] = [32, 64, 125, 250, 500, 1000, 2000, 4000, 8000, 16000]
    static let presets: [(String, [Double])] = [
        ("Plat", [Double](repeating: 0, count: 10)), ("Voix plus claires", [-6, -5, -3, -2, 0, 3, 5, 4, 1, 0]), ("Plus de graves", [6, 5, 4, 2, 0, 0, 0, 0, 0, 0]),
        ("Moins de graves", [-8, -6, -4, -2, 0, 0, 0, 0, 0, 0]), ("Plus d'aigus", [0, 0, 0, 0, 0, 0, 2, 4, 5, 6]), ("Écoute douce", [2, 2, 1, 0, 0, 0, -1, -3, -4, -5])
    ]
    let gain = UnsafeMutablePointer<Float>.allocate(capacity: 1), count = UnsafeMutablePointer<Int32>.allocate(capacity: 1)
    private let k = UnsafeMutablePointer<Float>.allocate(capacity: 50), z = UnsafeMutablePointer<Float>.allocate(capacity: 40)
    init(_ g: Float) { gain.initialize(to: g); count.initialize(to: 0); k.initialize(repeating: 0, count: 50); z.initialize(repeating: 0, count: 40) }
    deinit { gain.deallocate(); count.deallocate(); k.deallocate(); z.deallocate() }
    /// Filtre en cloche (formules de Robert Bristow-Johnson).
    static func peak(_ f: Double, _ db: Double, _ rate: Double) -> [Double] {
        let a = pow(10, db / 40), w = 2 * Double.pi * min(f, rate * 0.45) / rate, al = sin(w) / (2 * 1.41), c = cos(w), a0 = 1 + al / a
        return [(1 + al * a) / a0, -2 * c / a0, (1 - al * a) / a0, -2 * c / a0, (1 - al / a) / a0]
    }
    func set(_ gains: [Double], rate: Double) {
        count.pointee = 0
        guard gains.contains(where: { abs($0) > 0.1 }) else { return }
        for (i, f) in Self.bands.enumerated() { for (j, v) in Self.peak(f, gains[safe: i] ?? 0, rate).enumerated() { k[i * 5 + j] = Float(v) } }
        count.pointee = 10
    }
    @inline(__always) func run(_ x: Float, _ c: Int) -> Float {
        var v = x
        for i in 0..<Int(count.pointee) { let q = k + i * 5, s = z + (i * 2 + c) * 2, y = q[0] * v + s[0]; s[0] = q[1] * v - q[3] * y + s[1]; s[1] = q[2] * v - q[4] * y; v = y }
        v *= gain.pointee
        return abs(v) > 0.95 ? tanhf(v) : v          // évite la saturation dure
    }
}
final class EQ: Stored<EQSet> {
    static let shared = EQ("egaliseurs", like: EQSet())
    var now: EQSet {
        get { let d = Sound.shared.outputs.first { $0.id == Sound.shared.output }; return list.first { $0.uid == d?.uid } ?? EQSet(uid: d?.uid ?? "", name: d?.name ?? "") }
        set { if let i = list.firstIndex(where: { $0.uid == newValue.uid }) { list[i] = newValue } else { list.append(newValue) }; Sound.shared.applyEQ() }
    }
}
struct EQSliders: View {
    @Binding var gains: [Double]
    var body: some View {
        HStack(spacing: 10) { ForEach(0..<10, id: \.self) { i in VStack {
            Text("\(Int(gains[safe: i] ?? 0))").font(.caption).monospacedDigit()
                    Slider(
                        value: Binding(
                            get: { gains[safe: i] ?? 0 },
                            set: { v in
                                var x = gains; if x.count < 10 { x = [Double](repeating: 0, count: 10) }; x[i] = v.rounded(); gains = x
                            }), in: -12...12
                    ).frame(width: 150).rotationEffect(.degrees(-90)).frame(width: 34, height: 150).accessibilityLabel("\(Int(Mix.bands[i])) hertz")
            Text(Mix.bands[i] >= 1000 ? "\(Int(Mix.bands[i] / 1000)) k" : "\(Int(Mix.bands[i]))").font(.caption)
        } } }
    }
}
struct AppEQView: View {
    let id: AudioObjectID, name: String
    @StateObject var g: Box<[Double]>
    static func show(_ id: AudioObjectID, _ n: String) { ToolWindow.show("Égaliseur de \(n)", CGSize(width: 560, height: 340)) { AppEQView(id: id, name: n, g: Box(Sound.shared.curves[id] ?? [])) } }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Seulement pour \(name). S'ajoute à l'égaliseur de la sortie, et revient à chaque lancement de l'app.").foregroundStyle(.secondary)
            EQSliders(gains: Binding(get: { g.v }, set: { g.v = $0; Sound.shared.setCurve(id, $0) }))
            HStack { Menu("Réglages prêts") { ForEach(Mix.presets, id: \.0) { p in Button(p.0) { g.v = p.1; Sound.shared.setCurve(id, p.1) } } }.fixedSize(); Button("Remettre à plat") { g.v = []; Sound.shared.setCurve(id, []) } }
        }
    }
}
struct EQView: View {
    @ObservedObject private var e = EQ.shared
    @ObservedObject private var s = Sound.shared
    static func show() { ToolWindow.show("Égaliseur", CGSize(width: 560, height: 380)) { EQView() } }
    var body: some View {
        let n = e.now
        VStack(alignment: .leading, spacing: 12) {
            HStack { Text(n.name).font(.headline); Spacer(); Toggle("Activé", isOn: Binding(get: { n.on }, set: { v in var x = n; x.on = v; e.now = x })) }
            EQSliders(gains: Binding(get: { n.gains }, set: { v in var x = n; x.gains = v; e.now = x })).disabled(!n.on)
            HStack { Text("Renfort"); Slider(value: Binding(get: { n.boost }, set: { v in var x = n; x.boost = v; e.now = x }), in: 1...3); Text("\(Int(n.boost * 100)) %").monospacedDigit() }.disabled(!n.on)
            HStack {
                Menu("Réglages prêts") {
                    ForEach(Mix.presets, id: \.0) { p in
                        Button(p.0) {
                            var x = n; x.gains = p.1; x.on = true; e.now = x
                        }
                    }
                }.fixedSize(); Text("Chaque sortie garde son propre réglage. macOS demande l'accès au son la première fois.").font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

// MARK: - Réglages de chaque app

struct AppSound: Codable, Equatable { var app = "", gain = 1.0, output = "", eq: [Double] = [] }
enum AppSounds {
    static let book = Stored<AppSound>("sonsParApp", like: AppSound())
    static func get(_ n: String) -> AppSound { book.list.first { $0.app == n } ?? AppSound(app: n) }
    static func set(_ s: AppSound) { book.list.removeAll { $0.app == s.app }; if s.gain != 1 || !s.output.isEmpty || !s.eq.isEmpty { book.list.append(s) } }
    static func menu(_ id: AudioObjectID, _ name: String) {
        let s = Sound.shared, m = Pop()
        for g in [Float(0), 0.25, 0.5, 1, 1.25, 1.5, 2] { m.add(g == 0 ? "Couper" : "Volume \(Int(g * 100)) %", abs((s.gains[id] ?? 1) - g) < 0.01) { s.setGain(id, g) } }
        m.line()
        m.sub("Égaliseur de cette app") { x in
            let now = s.curves[id] ?? []
            for p in Mix.presets { x.add(p.0, p.1 == now || now.isEmpty && !p.1.contains { $0 != 0 }) { s.setCurve(id, p.1) } }
            x.line(); x.add("Régler…") { AppEQView.show(id, name) }
        }
        m.sub("Sortie de cette app") { x in
            x.add("Celle du Mac", s.routes[id] == nil) { s.route(id, nil) }
            for o in s.outputs { x.add(o.name, s.routes[id] == o.uid) { s.route(id, o.uid) } }
        }
        m.popUp()
    }
}

// MARK: - Micro

enum Mic {
    private static var monitor: Any?, held = false, vad: AudioDeviceID = 0, warned = Date.distantPast
    private static let heard: AudioObjectPropertyListenerBlock = { _, _ in Mic.voice() }
    static func update() {
        if let m = monitor { NSEvent.removeMonitor(m); monitor = nil }
        let k = optI("sound.ptt")
        if k > 0 {
            let code = [0, 61, 54, 63][k], flag = [NSEvent.ModifierFlags(), .option, .command, .function][k]
            mute(true)
            monitor = NSEvent.addGlobalMonitorForEvents(matching: .flagsChanged) { e in
                guard Int(e.keyCode) == code else { return }; let on = e.modifierFlags.contains(flag)
                if on != held { held = on; mute(!on); if on { Toast.show("mic.fill", "Micro ouvert", seconds: 60) } else { Toast.dismiss() } }
            }
        }
        listen()
    }
    static func mute(_ on: Bool) { let s = Sound.shared; CA.set(s.input, kAudioDevicePropertyMute, kAudioDevicePropertyScopeInput, UInt32(on ? 1 : 0)); s.refresh() }
    /// Détecteur de voix de CoreAudio : il marche même quand le micro est coupé.
    static func listen() {
        var a = CA.address(kAudioDevicePropertyVoiceActivityDetectionState, kAudioDevicePropertyScopeInput)
        if vad != 0 { AudioObjectRemovePropertyListenerBlock(vad, &a, .main, heard); CA.set(vad, kAudioDevicePropertyVoiceActivityDetectionEnable, kAudioDevicePropertyScopeInput, UInt32(0)); vad = 0 }
        guard opt("sound.muted"), Sound.shared.input != 0 else { return }
        vad = Sound.shared.input
        CA.set(vad, kAudioDevicePropertyVoiceActivityDetectionEnable, kAudioDevicePropertyScopeInput, UInt32(1))
        AudioObjectAddPropertyListenerBlock(vad, &a, .main, heard)
    }
    private static func voice() {
        guard Sound.shared.micMuted, CA.get(vad, kAudioDevicePropertyVoiceActivityDetectionState, kAudioDevicePropertyScopeInput, UInt32(0)) == 1, Date().timeIntervalSince(warned) > 20 else { return }
        warned = Date(); Toast.show("mic.slash.fill", "Tu parles, mais ton micro est coupé", seconds: 5, button: "Activer") { mute(false) }
    }
    static var gain: Float? {
        get { CA.get(Sound.shared.input, kAudioDevicePropertyVolumeScalar, kAudioDevicePropertyScopeInput, Float(0)) }
        set { if let v = newValue { CA.set(Sound.shared.input, kAudioDevicePropertyVolumeScalar, kAudioDevicePropertyScopeInput, v) } }
    }
}
/// Niveau du micro et enregistrement.
final class Recorder: ObservableObject {
    static let shared = Recorder()
    @Published var level = 0.0
    @Published var recording = false
    @Published var since: Date?
    private var rec: AVAudioRecorder?, timer: Timer?
    static var folder: URL { FileManager.default.urls(for: .musicDirectory, in: .userDomainMask)[0].appending(path: "Enregistrements Bulle") }
    private func open(_ u: URL, _ then: @escaping () -> Void) {
        AVCaptureDevice.requestAccess(for: .audio) { ok in DispatchQueue.main.async {
                guard ok, let r = try? AVAudioRecorder(url: u, settings: [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 44100, AVNumberOfChannelsKey: 1, AVEncoderBitRateKey: 96000]) else {
                    Toast.show("mic.slash", "Autorise le micro dans Réglages Système > Confidentialité"); return
                }
            r.isMeteringEnabled = true; self.rec = r; r.record(); then()
            self.timer = Timer.scheduledTimer(withTimeInterval: 0.08, repeats: true) { [weak self] _ in self?.rec?.updateMeters(); self?.level = Double(max(0, (self?.rec?.averagePower(forChannel: 0) ?? -60) + 60) / 60) }
        } }
    }
    func toggle() {
        if recording { stop(); return }
        try? FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd HH.mm.ss"
        let u = Self.folder.appending(path: "Enregistrement \(f.string(from: Date())).m4a")
        open(u) { self.recording = true; self.since = Date(); Toast.show("record.circle", "Enregistrement en cours", seconds: 86400, button: "Arrêter") { self.stop() } }
    }
    func stop() {
        timer?.invalidate(); timer = nil; level = 0; rec?.stop()
        guard recording, let u = rec?.url else { rec = nil; return }
        recording = false; since = nil; rec = nil
        Toast.show("waveform", "Enregistrement gardé dans Musique", seconds: 8, button: "Transcrire") { Transcript.run(u) }
    }
    /// Écoute sans rien garder : le fichier /dev/null reçoit le son.
    func meter() { guard !recording else { return }; open(URL(fileURLWithPath: "/dev/null")) {} }
}
struct MicView: View {
    @ObservedObject private var r = Recorder.shared
    @StateObject private var g = Box(Mic.gain ?? -1)
    static func show() { ToolWindow.show("Micro", CGSize(width: 380, height: 210), onClose: { if !Recorder.shared.recording { Recorder.shared.stop() } }) { MicView() }; Recorder.shared.meter() }
    var body: some View { VStack(alignment: .leading, spacing: 14) {
        Text(Sound.shared.inputs.first { $0.id == Sound.shared.input }?.name ?? "Micro").font(.headline)
        ProgressView(value: min(1, r.level)).tint(r.level > 0.9 ? .bad : .good).accessibilityLabel("Niveau du micro")
            if g.v >= 0 {
                HStack {
                    Text("Gain")
                    Slider(
                        value: Binding(
                            get: { g.v },
                            set: {
                                g.v = $0; Mic.gain = $0
                            }), in: 0...1)
                    Text("\(Int(g.v * 100)) %").monospacedDigit()
                }
            } else {
                Text("Ce micro n'a pas de gain réglable.").font(.caption)
            }
        Button(r.recording ? "Arrêter l'enregistrement" : "Enregistrer") { r.recording ? r.stop() : { r.stop(); r.toggle() }() }
    } }
}
enum Transcript {
    static func pick() { if let u = AskMore.files("Quel enregistrement transcrire ?").first { run(u) } }
    static func run(_ u: URL) {
        SFSpeechRecognizer.requestAuthorization { a in DispatchQueue.main.async {
                guard a == .authorized, let r = SFSpeechRecognizer(locale: Locale(identifier: "fr_FR")), r.supportsOnDeviceRecognition else {
                    Toast.show("text.bubble", "La transcription sur le Mac n'est pas disponible : active la dictée en français"); return
                }
            let q = SFSpeechURLRecognitionRequest(url: u); q.requiresOnDeviceRecognition = true; q.addsPunctuation = true; q.shouldReportPartialResults = false
            Toast.show("text.bubble", "Transcription en cours…", seconds: 600)
            var text = ""
            r.recognitionTask(with: q) { x, e in
                if let x { text += (text.isEmpty ? "" : " ") + x.bestTranscription.formattedString }
                if x?.isFinal == true || e != nil { Toast.dismiss(); ToolText.show("Transcription de \(u.deletingPathExtension().lastPathComponent)", text.isEmpty ? "Aucune parole reconnue." : text) }
            }
        } }
    }
}

// MARK: - Sons d'ambiance et test

final class Ambience: ObservableObject {
    static let shared = Ambience()
    @Published private(set) var kind = ""
    private var engine: AVAudioEngine?, file: AVAudioPlayer?
    static let kinds = ["Bruit blanc", "Bruit rose", "Bruit brun", "Pluie", "Vagues"]
    /// Un échantillon de bruit, avec sa mémoire.
    struct Noise { let kind: Int; var a = 0.0, b = 0.0, c = 0.0, t = 0.0, drop = 0.0, r = SystemSeed()
        mutating func next(_ dt: Double) -> Float {
            let w = r.unit(); t += dt
            a = 0.99765 * a + w * 0.0990460; b = 0.96300 * b + w * 0.2965164; c = 0.57000 * c + w * 1.0526913
            let pink = (a + b + c + w * 0.1848) * 0.12
            switch kind {
            case 0: return Float(w * 0.25)
            case 1: return Float(pink)
            case 2: a = min(max(a, -4), 4); return Float(a * 0.2)
            case 3: if abs(r.unit()) < 0.0008 { drop = 0.5 }; drop *= 0.994; return Float(pink * 0.8 + drop * r.unit() * 0.5)
            default: return Float(pink * (0.35 + 0.65 * pow(sin(t * 0.55) * 0.5 + 0.5, 2)))
            }
        } }
    /// Générateur rapide, sans appel système dans le fil audio.
    struct SystemSeed { var s: UInt64 = 0x9E3779B97F4A7C15; mutating func unit() -> Double { s ^= s << 13; s ^= s >> 7; s ^= s << 17; return Double(Int64(bitPattern: s)) / Double(Int64.max) } }
    func play(_ k: String) {
        stop(); kind = k
        if let i = Self.kinds.firstIndex(of: k) {
            let e = AVAudioEngine(), f = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 1)!
            var n = Noise(kind: i)
            let s = AVAudioSourceNode(format: f) { _, _, count, list in let b = UnsafeMutableAudioBufferListPointer(list)[0].mData!.assumingMemoryBound(to: Float.self); for x in 0..<Int(count) { b[x] = n.next(1 / 44100) }; return noErr }
            e.attach(s); e.connect(s, to: e.mainMixerNode, format: f); e.mainMixerNode.outputVolume = 0.6; try? e.start(); engine = e
        } else if let p = try? AVAudioPlayer(contentsOf: URL(fileURLWithPath: NSString(string: optS("sound.ambience")).expandingTildeInPath)) {
            p.numberOfLoops = -1; p.play(); file = p
        } else {
            kind = ""; Toast.show("speaker.slash", "Choisis un fichier d'ambiance dans les réglages")
        }
    }
    func stop() { engine?.stop(); engine = nil; file?.stop(); file = nil; kind = "" }
    func menu() {
        let m = Pop(); for k in Self.kinds { m.add(k, kind == k) { self.kind == k ? self.stop() : self.play(k) } }; m.add("Mon fichier", kind == "Mon fichier") { self.play("Mon fichier") }
        if !kind.isEmpty { m.line(); m.add("Arrêter") { self.stop() } }; m.popUp()
    }
}
enum SpeakerTest {
    private static var engine: AVAudioEngine?
    static func run() {
        let e = AVAudioEngine(), f = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 2)!; var t = 0
        let s = AVAudioSourceNode(format: f) { _, _, n, l in
            let b = UnsafeMutableAudioBufferListPointer(l)
            for i in 0..<Int(n) {
                let v = sinf(Float(t) * 2 * .pi * 440 / 44100) * 0.2, sec = Double(t) / 44100; b[0].mData!.assumingMemoryBound(to: Float.self)[i] = sec < 1 ? v : 0
                b[1].mData!.assumingMemoryBound(to: Float.self)[i] = sec > 1.4 && sec < 2.4 ? v : 0; t += 1
            }; return noErr
        }
        e.attach(s); e.connect(s, to: e.mainMixerNode, format: f); try? e.start(); engine = e
        Toast.show("speaker.wave.2", "Gauche", seconds: 1.4); DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) { Toast.show("speaker.wave.2", "Droite", seconds: 1.4) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.8) { engine?.stop(); engine = nil }
    }
}
/// Une sortie qui en réunit deux.
enum Duo {
    private static var id: AudioObjectID = 0, before: AudioDeviceID = 0
    static var on: Bool { id != 0 }
    static func menu() {
        let s = Sound.shared, m = Pop(), now = s.outputs.first { $0.id == s.output }
        if on { m.add("Revenir à une seule sortie") { stop() } }
        else { for o in s.outputs where o.id != s.output { m.add("\(now?.name ?? "Sortie") et \(o.name)") { if let n = now { start(n, o) } } }; if s.outputs.count < 2 { m.add("Il faut deux sorties branchées", enabled: false) {} } }
        m.popUp()
    }
    private static func start(_ a: AudioDevice, _ b: AudioDevice) {
        before = a.id
        let c: [String: Any] = [
            kAudioAggregateDeviceNameKey: "Deux sorties", kAudioAggregateDeviceUIDKey: "bulle.duo", kAudioAggregateDeviceIsStackedKey: true, kAudioAggregateDeviceMainSubDeviceKey: a.uid,
            kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: a.uid], [kAudioSubDeviceUIDKey: b.uid, kAudioSubDeviceDriftCompensationKey: true]]
        ]
        guard AudioHardwareCreateAggregateDevice(c as CFDictionary, &id) == noErr else { id = 0; Toast.show("speaker.slash", "macOS refuse cette association"); return }
        CA.set(CA.system, kAudioHardwarePropertyDefaultOutputDevice, kAudioObjectPropertyScopeGlobal, id)
        Toast.show("hifispeaker.2", "\(a.name) et \(b.name) ensemble. Le volume se règle sur chaque appareil.", seconds: 6)
    }
    static func stop() { guard id != 0 else { return }; CA.set(CA.system, kAudioHardwarePropertyDefaultOutputDevice, kAudioObjectPropertyScopeGlobal, before); AudioHardwareDestroyAggregateDevice(id); id = 0 }
}

// MARK: - Règles suivies chaque minute ou à chaque changement

enum SoundRules {
    private static var ducked: Set<String> = [], meeting = false, hour = "", screens: Set<String> = [], back = -1.0
    static func output(_ n: String) {
        if let d = Sound.shared.outputs.first(where: { LauncherModel.fold($0.name).contains(LauncherModel.fold(n)) }), d.id != Sound.shared.output {
            Sound.shared.choose(d); Toast.show("hifispeaker", "Son sur \(d.name)", seconds: 2)
        }
    }
    /// Volume permis en ce moment, de 0 à 1.
    static func cap(_ d: Date = Date()) -> Float { let n = optL("sound.night"); return Float(min(optN("sound.max"), !n.isEmpty && Hours.now(n, d) ? optN("sound.nightMax") : 100) / 100) }
    static func limit() { let c = cap(); if c < 1, Audio.canSetVolume, Status.shared.volume > c + 0.005 { Status.shared.setVolume(c) } }
    static func minute() {
        limit()
        let h = optPairs("sound.hours").first { Hours.now([$0.0]) }?.1 ?? ""; if h != hour { hour = h; if !h.isEmpty { output(h) } }
        let s = Set(NSScreen.screens.map(\.localizedName))
        if s != screens {
            let new = s.subtracting(screens); screens = s
            if let r = optPairs("sound.screens").first(where: { r in new.contains { LauncherModel.fold($0).contains(LauncherModel.fold(r.0)) } }) { output(r.1) }
        }
    }
    /// Appelé quand la liste des programmes qui jouent ou écoutent change.
    static func changed() {
        let s = Sound.shared
        s.readApps()
        for a in s.apps where s.curves[a.id] == nil { let c = AppSounds.get(a.name).eq; if !c.isEmpty { s.setCurve(a.id, c, save: false) } }
        if opt("sound.remember") {
            for a in s.apps {
                let m = AppSounds.get(a.name); if s.gains[a.id] == nil, m.gain != 1 { s.setGain(a.id, Float(m.gain), save: false) }
                if s.routes[a.id] == nil, !m.output.isEmpty, s.outputs.contains(where: { $0.uid == m.output }) { s.route(a.id, m.output, save: false) }
            }
        }
        for (x, y) in optPairs("sound.duck") {
            let loud = s.apps.contains { LauncherModel.fold($0.name) == LauncherModel.fold(x) && $0.playing }
            for a in s.apps where LauncherModel.fold(a.name) == LauncherModel.fold(y) {
                if loud, ducked.insert(a.name).inserted { s.setGain(a.id, 0, save: false) } else if !loud, ducked.remove(a.name) != nil { s.setGain(a.id, 1, save: false) }
            }
        }
        let on = !Machine.watching().mic.isEmpty
        guard on != meeting else { return }
        meeting = on
        if on, opt("sound.micOff"), !s.micMuted { Mic.mute(true); Toast.show("mic.slash.fill", "Réunion : micro coupé", seconds: 5, button: "Activer") { Mic.mute(false) } }
        let v = optN("sound.meeting"); guard v < 100 else { return }
        if on { MusicPlus.volume { now in if now > v { back = now; MusicPlus.setVolume(v) } } } else if back >= 0 { MusicPlus.setVolume(back); back = -1 }
    }
    private static var listening = Set<AudioObjectID>()
    private static let block: AudioObjectPropertyListenerBlock = { _, _ in SoundRules.soon() }
    private static var work: DispatchWorkItem?
    private static func soon() { work?.cancel(); let w = DispatchWorkItem { watch(); changed() }; work = w; DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: w) }
    static var wanted: Bool { opt("sound.remember") || opt("sound.micOff") || optN("sound.meeting") < 100 || !optL("sound.duck").isEmpty }
    /// Suit chaque programme qui joue ou écoute, seulement si une règle en a besoin.
    static func watch() {
        guard wanted else { return }
        let now = Set(CA.ids(CA.system, kAudioHardwarePropertyProcessObjectList))
        for o in now.subtracting(listening) { for k in [kAudioProcessPropertyIsRunningOutput, kAudioProcessPropertyIsRunningInput] { var a = CA.address(k); AudioObjectAddPropertyListenerBlock(o, &a, .main, block) } }
        listening = now
    }
    static func start() {
        var a = CA.address(kAudioHardwarePropertyProcessObjectList); AudioObjectAddPropertyListenerBlock(CA.system, &a, .main) { _, _ in if wanted { soon() } }
        watch(); screens = Set(NSScreen.screens.map(\.localizedName))
        Hooks.everyMinute.append(minute); Hooks.onQuit += [Duo.stop, Ambience.shared.stop]
        if optI("sound.ptt") > 0 || opt("sound.muted") { Mic.update() }
        MusicPlus.start()
    }
}

// MARK: - Musique

struct Played: Codable, Equatable { var t = 0.0, title = "", artist = "", app = "" }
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
var soundCommands: [Command] {
    [cmd("Égaliseur", "slider.vertical.3", "graves aigus voix casque") { EQView.show() },
        cmd("Voix plus claires", "person.wave.2", "dialogue video renforcer") {
            var e = EQ.shared.now; let v = Mix.presets[1].1; if e.on, e.gains == v { e.on = false } else { e.on = true; e.gains = v }; EQ.shared.now = e
            Toast.show("person.wave.2", e.on ? "Voix renforcées" : "Son normal", seconds: 2)
        },
     cmd("Jouer sur deux sorties", "hifispeaker.2", "ensemble multi") { Duo.menu() },
        cmd("Sortie de son suivante", "hifispeaker", "bascule casque enceinte") {
            let s = Sound.shared
            if let i = s.outputs.firstIndex(where: { $0.id == s.output }), s.outputs.count > 1 {
                let d = s.outputs[(i + 1) % s.outputs.count]; s.choose(d); Toast.show("hifispeaker", d.name, seconds: 2)
            }
        },
        cmd("Volume exact…", "speaker.wave.2", "pourcentage precis") {
            if let t = Ask.text("Volume", "De 0 à 100, avec une décimale si tu veux", "\(Int(Status.shared.volume * 100))"), let v = Double(fr: t) {
                Status.shared.setVolume(Float(min(max(v, 0), 100) / 100)); SoundRules.limit()
            }
        },
     cmd("Tester les haut-parleurs gauche et droit", "speaker.wave.2", "stereo") { SpeakerTest.run() }, cmd("Niveau et gain du micro", "mic", "entree") { MicView.show() },
     cmd("Enregistrer le micro", "record.circle", "dictaphone") { Recorder.shared.toggle() }, cmd("Transcrire un enregistrement…", "text.bubble", "texte audio") { Transcript.pick() },
        cmd("Sons d'ambiance", "cloud.rain", "pluie bruit blanc concentration") { Ambience.shared.menu() }, cmd("Arrêter la musique dans…", "moon.zzz", "minuteur sommeil") { MusicPlus.sleep() },
        cmd("Arrêter la musique en fondu", "stop.circle", "pause") { MusicPlus.stop() },
     cmd("Aimer le morceau", "heart", "favori") { MusicPlus.like() }, cmd("Ajouter le morceau à ma liste", "text.badge.plus", "playlist") { MusicPlus.add() },
     cmd("Copier le titre et l'artiste", "doc.on.doc", "morceau") { let m = Media.shared; if m.title.isEmpty { Toast.show("music.note", "Aucun morceau") } else { Clipboard.shared.copy("\(m.title) · \(m.artist)") } },
     cmd("Morceaux écoutés", "clock", "historique musique") { MusicPlus.showHistory() }, cmd("File d'attente de Musique", "list.bullet", "a suivre") { MusicPlus.queue() }]
    + optPairs("sound.lists").map { n, v in cmd("Écouter « \(n) »", "music.note.list", "playlist") { MusicPlus.open(v) } }
}
