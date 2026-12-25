import AppKit
import AudioToolbox
import CoreAudio
import SwiftUI

struct AudioDevice: Identifiable, Equatable {
    let id: AudioDeviceID
    let uid: String
    let name: String
    let bluetooth: Bool
}

/// Lecture et écriture des propriétés CoreAudio.
enum CA {
    static let system = AudioObjectID(kAudioObjectSystemObject)
    static func address(_ s: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: s, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }
    static func get<T>(_ o: AudioObjectID, _ s: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal, _ initial: T) -> T? {
        var a = address(s, scope), v = initial, size = UInt32(MemoryLayout<T>.size)
        return withUnsafeMutablePointer(to: &v) { AudioObjectGetPropertyData(o, &a, 0, nil, &size, $0) } == noErr ? v : nil
    }
    static func set<T>(_ o: AudioObjectID, _ s: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal, _ value: T) {
        var a = address(s, scope), v = value
        _ = withUnsafePointer(to: &v) { AudioObjectSetPropertyData(o, &a, 0, nil, UInt32(MemoryLayout<T>.size), $0) }
    }
    static func string(_ o: AudioObjectID, _ s: AudioObjectPropertySelector) -> String? {
        var a = address(s), v: Unmanaged<CFString>?, size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard withUnsafeMutablePointer(to: &v, { AudioObjectGetPropertyData(o, &a, 0, nil, &size, $0) }) == noErr else { return nil }
        return v?.takeRetainedValue() as String?
    }
    static func ids(_ o: AudioObjectID, _ s: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> [AudioObjectID] {
        var a = address(s, scope), size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(o, &a, 0, nil, &size) == noErr, size > 0 else { return [] }
        var out = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        return AudioObjectGetPropertyData(o, &a, 0, nil, &size, &out) == noErr ? out : []
    }
}

final class Sound: ObservableObject {
    static let shared = Sound()
    @Published var outputs: [AudioDevice] = []
    @Published var inputs: [AudioDevice] = []
    @Published var output: AudioDeviceID = 0
    @Published var input: AudioDeviceID = 0
    @Published var micMuted = false
    @Published var apps: [(id: AudioObjectID, name: String, icon: NSImage?)] = []       // apps qui jouent du son
    @Published var gains: [AudioObjectID: Float] = [:]
    private var taps: [AudioObjectID: AppTap] = [:]
    private var watched: AudioDeviceID = 0
    private lazy var volumeChanged: AudioObjectPropertyListenerBlock = { _, _ in Status.shared.readVolume() }

    func start() {
        for s in [kAudioHardwarePropertyDefaultOutputDevice, kAudioHardwarePropertyDefaultInputDevice, kAudioHardwarePropertyDevices] {
            var a = CA.address(s)
            AudioObjectAddPropertyListenerBlock(CA.system, &a, .main) { [weak self] _, _ in self?.refresh() }
        }
        refresh()
    }

    private func list(_ scope: AudioObjectPropertyScope) -> [AudioDevice] {
        CA.ids(CA.system, kAudioHardwarePropertyDevices).compactMap { d in
            guard !CA.ids(d, kAudioDevicePropertyStreams, scope).isEmpty, let uid = CA.string(d, kAudioDevicePropertyDeviceUID), !uid.hasPrefix("bulle.") else { return nil }
            let t = CA.get(d, kAudioDevicePropertyTransportType, kAudioObjectPropertyScopeGlobal, UInt32(0))
            return AudioDevice(id: d, uid: uid, name: CA.string(d, kAudioObjectPropertyName) ?? uid, bluetooth: t == kAudioDeviceTransportTypeBluetooth || t == kAudioDeviceTransportTypeBluetoothLE)
        }
    }

    func refresh() {
        let before = Set(outputs.map(\.uid)), known = !outputs.isEmpty
        let out = list(kAudioDevicePropertyScopeOutput), inp = list(kAudioDevicePropertyScopeInput)
        if out != outputs { outputs = out }
        if inp != inputs { inputs = inp }
        let o = CA.get(CA.system, kAudioHardwarePropertyDefaultOutputDevice, kAudioObjectPropertyScopeGlobal, AudioDeviceID(0)) ?? 0
        let i = CA.get(CA.system, kAudioHardwarePropertyDefaultInputDevice, kAudioObjectPropertyScopeGlobal, AudioDeviceID(0)) ?? 0
        if i != input { input = i }
        if o != output { output = o; rebuildTaps() }
        watch(o)
        micMuted = CA.get(i, kAudioDevicePropertyMute, kAudioDevicePropertyScopeInput, UInt32(0)) == 1
        Status.shared.readVolume()
        if known, Prefs.shared.autoHeadphones, let new = out.first(where: { $0.bluetooth && !before.contains($0.uid) }) { choose(new) }
    }

    private func watch(_ d: AudioDeviceID) {
        guard d != watched else { return }
        for s in [kAudioHardwareServiceDeviceProperty_VirtualMainVolume, kAudioDevicePropertyMute] {
            var a = CA.address(s, kAudioDevicePropertyScopeOutput)
            if watched != 0 { AudioObjectRemovePropertyListenerBlock(watched, &a, .main, volumeChanged) }
            AudioObjectAddPropertyListenerBlock(d, &a, .main, volumeChanged)
        }
        watched = d
    }

    func choose(_ d: AudioDevice) { CA.set(CA.system, kAudioHardwarePropertyDefaultOutputDevice, kAudioObjectPropertyScopeGlobal, d.id) }
    func chooseInput(_ d: AudioDevice) { CA.set(CA.system, kAudioHardwarePropertyDefaultInputDevice, kAudioObjectPropertyScopeGlobal, d.id) }

    func toggleMic() {
        CA.set(input, kAudioDevicePropertyMute, kAudioDevicePropertyScopeInput, UInt32(micMuted ? 0 : 1))
        let now = CA.get(input, kAudioDevicePropertyMute, kAudioDevicePropertyScopeInput, UInt32(0)) == 1
        if now == micMuted { Toast.show("mic", "Ce micro ne peut pas être coupé par macOS"); return }
        micMuted = now
        Toast.show(now ? "mic.slash.fill" : "mic.fill", now ? "Micro coupé" : "Micro activé", seconds: 2)
    }

    // MARK: Volume par app

    func readApps() {
        apps = CA.ids(CA.system, kAudioHardwarePropertyProcessObjectList).compactMap { o in
            guard CA.get(o, kAudioProcessPropertyIsRunningOutput, kAudioObjectPropertyScopeGlobal, UInt32(0)) == 1 || gains[o] != nil,
                  let pid = CA.get(o, kAudioProcessPropertyPID, kAudioObjectPropertyScopeGlobal, pid_t(0)), pid != getpid() else { return nil }
            let bundle = CA.string(o, kAudioProcessPropertyBundleID) ?? ""
            let running = NSWorkspace.shared.runningApplications
            let app = running.first { $0.processIdentifier == pid && $0.activationPolicy == .regular }
                ?? running.first { $0.activationPolicy == .regular && $0.bundleIdentifier.map { bundle.hasPrefix($0) } == true }
            guard let app else { return nil }
            return (o, app.localizedName ?? bundle, app.icon)
        }
        for id in taps.keys where !apps.contains(where: { $0.id == id }) { taps[id] = nil; gains[id] = nil }
    }

    func setGain(_ id: AudioObjectID, _ g: Float) {
        if g > 0.99 { taps[id] = nil; gains[id] = nil; return }
        if let t = taps[id] { gains[id] = g; t.gain.pointee = g; return }
        Private.audioCapture { ok in
            guard ok, let uid = self.outputs.first(where: { $0.id == self.output })?.uid, let t = AppTap(process: id, output: uid, gain: g) else {
                Toast.show("speaker.slash", "Autorise Bulle à capter le son dans Réglages Système > Confidentialité")
                return
            }
            self.gains[id] = g
            self.taps[id] = t
        }
    }

    private func rebuildTaps() {
        let old = gains
        taps = [:]
        gains = [:]
        for (id, g) in old { setGain(id, g) }
    }
}

/// Capte le son d'une app, le coupe à la source et le rejoue plus bas sur la sortie choisie.
final class AppTap {
    let gain: UnsafeMutablePointer<Float>
    private var tap = AudioObjectID(0)
    private var aggregate = AudioObjectID(0)
    private var proc: AudioDeviceIOProcID?

    init?(process: AudioObjectID, output: String, gain g: Float) {
        gain = .allocate(capacity: 1)
        gain.initialize(to: g)
        let d = CATapDescription(stereoMixdownOfProcesses: [process])
        d.uuid = UUID()
        d.muteBehavior = .mutedWhenTapped
        d.isPrivate = true
        guard AudioHardwareCreateProcessTap(d, &tap) == noErr else { return nil }
        let config: [String: Any] = [
            kAudioAggregateDeviceNameKey: "Bulle", kAudioAggregateDeviceUIDKey: "bulle." + UUID().uuidString,
            kAudioAggregateDeviceMainSubDeviceKey: output, kAudioAggregateDeviceIsPrivateKey: true, kAudioAggregateDeviceIsStackedKey: false,
            kAudioAggregateDeviceTapAutoStartKey: true, kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: output]],
            kAudioAggregateDeviceTapListKey: [[kAudioSubTapUIDKey: d.uuid.uuidString, kAudioSubTapDriftCompensationKey: true]],
        ]
        guard AudioHardwareCreateAggregateDevice(config as CFDictionary, &aggregate) == noErr else { return nil }
        let level = gain
        let err = AudioDeviceCreateIOProcIDWithBlock(&proc, aggregate, nil) { _, input, _, output, _ in
            let from = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: input)), to = UnsafeMutableAudioBufferListPointer(output)
            // La captation est le dernier flux d'entrée : le micro d'un casque peut précéder.
            guard let src = from.last, let s = src.mData?.assumingMemoryBound(to: Float.self), src.mNumberChannels > 0 else { return }
            let inCh = Int(src.mNumberChannels), frames = Int(src.mDataByteSize) / 4 / inCh, g = level.pointee
            for b in to {
                guard let o = b.mData?.assumingMemoryBound(to: Float.self), b.mNumberChannels > 0 else { continue }
                let ch = Int(b.mNumberChannels), n = min(frames, Int(b.mDataByteSize) / 4 / ch)
                for f in 0..<n { for c in 0..<ch { o[f * ch + c] = c < 2 ? s[f * inCh + min(c, inCh - 1)] * g : 0 } }
            }
        }
        guard err == noErr, AudioDeviceStart(aggregate, proc) == noErr else { return nil }
    }

    deinit {
        if aggregate != 0 {
            if let proc { AudioDeviceStop(aggregate, proc); AudioDeviceDestroyIOProcID(aggregate, proc) }
            AudioHardwareDestroyAggregateDevice(aggregate)
        }
        if tap != 0 { AudioHardwareDestroyProcessTap(tap) }
        gain.deallocate()
    }
}

/// Touches de volume et de luminosité : Bulle règle le niveau et l'affiche dans sa pastille à la place de macOS.
final class MediaKeys {
    static let shared = MediaKeys()
    private var tap: CFMachPort?

    func update() {
        let wanted = Prefs.shared.mediaKeys && AXIsProcessTrusted()
        if !wanted { if let tap { CGEvent.tapEnable(tap: tap, enable: false); CFMachPortInvalidate(tap) }; tap = nil; return }
        guard tap == nil else { return }
        tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap, eventsOfInterest: 1 << 14, callback: { _, type, event, _ in
            if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                if let t = MediaKeys.shared.tap { CGEvent.tapEnable(tap: t, enable: true) }
                return Unmanaged.passUnretained(event)
            }
            return MediaKeys.shared.handle(event) ? nil : Unmanaged.passUnretained(event)
        }, userInfo: nil)
        guard let tap else { return }
        CFRunLoopAddSource(CFRunLoopGetMain(), CFMachPortCreateRunLoopSource(nil, tap, 0), .commonModes)
    }

    /// Vrai si l'appui a été traité ici.
    private func handle(_ cg: CGEvent) -> Bool {
        guard let e = NSEvent(cgEvent: cg), e.type == .systemDefined, e.subtype.rawValue == 8 else { return false }
        let key = (e.data1 & 0xFFFF0000) >> 16, down = (e.data1 & 0xFF00) >> 8 == 0xA
        let step: Float = e.modifierFlags.contains([.shift, .option]) ? 1 / 64 : 1 / 16
        switch key {
        case 0, 1:
            guard Audio.canSetVolume else { return false }
            if down {
                Status.shared.setVolume(min(max(Status.shared.volume + (key == 0 ? step : -step), 0), 1))
                showVolume()
            }
        case 7:
            guard Audio.canSetVolume else { return false }
            if down { Status.shared.toggleMute(); showVolume() }
        case 2, 3:
            guard let b = Private.brightness else { return false }
            if down {
                let v = min(max(b + (key == 2 ? step : -step), 0), 1)
                Status.shared.setBrightness(v)
                Toast.show("sun.max.fill", "\(Int((v * 100).rounded())) %", level: v, seconds: 1.5)
            }
        default: return false
        }
        return true
    }

    func showVolume() {
        let s = Status.shared, v = s.muted ? 0 : s.volume
        Toast.show(s.volumeSymbol, s.muted ? "Muet" : "\(Int((v * 100).rounded())) %", level: v, seconds: 1.5)
    }
}
