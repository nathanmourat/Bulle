import AppKit
import AudioToolbox
import CoreAudio
import CoreWLAN
import IOBluetooth
import SwiftUI

/// Remplace @State : dans le SDK 27, @State est une macro qui exige Xcode complet.
final class Box<T>: ObservableObject {
    @Published var v: T
    init(_ v: T) { self.v = v }
    /// Écriture hors du fil principal, avant que quiconque observe la boîte.
    func raw(_ n: T) { v = n }
}

// MARK: - Son

enum Audio {
    private static func address(_ selector: AudioObjectPropertySelector,
                                _ scope: AudioObjectPropertyScope = kAudioDevicePropertyScopeOutput) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    private static var device: AudioDeviceID {
        var id = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var a = address(kAudioHardwarePropertyDefaultOutputDevice, kAudioObjectPropertyScopeGlobal)
        AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &a, 0, nil, &size, &id)
        return id
    }

    static var canSetVolume: Bool {
        var a = address(kAudioHardwareServiceDeviceProperty_VirtualMainVolume), ok: DarwinBoolean = false
        return AudioObjectIsPropertySettable(device, &a, &ok) == noErr && ok.boolValue
    }

    static var volume: Float {
        get {
            var v: Float32 = 0
            var size = UInt32(MemoryLayout<Float32>.size)
            var a = address(kAudioHardwareServiceDeviceProperty_VirtualMainVolume)
            AudioObjectGetPropertyData(device, &a, 0, nil, &size, &v)
            return v
        }
        set {
            var v = Float32(min(max(newValue, 0), 1))
            var a = address(kAudioHardwareServiceDeviceProperty_VirtualMainVolume)
            AudioObjectSetPropertyData(device, &a, 0, nil, UInt32(MemoryLayout<Float32>.size), &v)
        }
    }

    static var muted: Bool {
        get {
            var v: UInt32 = 0
            var size = UInt32(MemoryLayout<UInt32>.size)
            var a = address(kAudioDevicePropertyMute)
            AudioObjectGetPropertyData(device, &a, 0, nil, &size, &v)
            return v != 0
        }
        set {
            var v: UInt32 = newValue ? 1 : 0
            var a = address(kAudioDevicePropertyMute)
            AudioObjectSetPropertyData(device, &a, 0, nil, UInt32(MemoryLayout<UInt32>.size), &v)
        }
    }
}

// MARK: - Fonctions système sans API publique (chargées dynamiquement, ignorées si absentes)

enum Private {
    private static func symbol<T>(_ path: String?, _ name: String, as type: T.Type) -> T? {
        let handle = path.map { dlopen($0, RTLD_LAZY) } ?? dlopen(nil, RTLD_LAZY)
        guard let handle, let s = dlsym(handle, name) else { return nil }
        return unsafeBitCast(s, to: type)
    }

    private static let displayServices = "/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices"
    private static let getBrightness = symbol(displayServices, "DisplayServicesGetBrightness",
        as: (@convention(c) (UInt32, UnsafeMutablePointer<Float>) -> Int32).self)
    private static let setBrightness = symbol(displayServices, "DisplayServicesSetBrightness",
        as: (@convention(c) (UInt32, Float) -> Int32).self)
    private static let lock = symbol("/System/Library/PrivateFrameworks/login.framework/Versions/Current/login",
        "SACLockScreenImmediate", as: (@convention(c) () -> Int32).self)
    private static let btGet = symbol(nil, "IOBluetoothPreferenceGetControllerPowerState",
        as: (@convention(c) () -> Int32).self)
    private static let btSet = symbol(nil, "IOBluetoothPreferenceSetControllerPowerState",
        as: (@convention(c) (Int32) -> Void).self)
    static let windowID = symbol(nil, "_AXUIElementGetWindow",
        as: (@convention(c) (AXUIElement, UnsafeMutablePointer<CGWindowID>) -> AXError).self)

    static var brightness: Float? {
        get {
            var v: Float = 0
            guard let getBrightness, getBrightness(CGMainDisplayID(), &v) == 0 else { return nil }
            return v
        }
        set { if let newValue { _ = setBrightness?(CGMainDisplayID(), min(max(newValue, 0.02), 1)) } }
    }

    static var bluetooth: Bool {
        get { btGet?() == 1 }
        set { btSet?(newValue ? 1 : 0) }
    }

    static func lockScreen() { _ = lock?() }

    // Bureau, fenêtres des autres bureaux et capture du son
    private static let dockNotify = symbol("/System/Library/Frameworks/ApplicationServices.framework/ApplicationServices", "CoreDockSendNotification",
        as: (@convention(c) (CFString, Int32) -> Void).self)
    private static let skyLight = "/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight"
    private static let connection = symbol(skyLight, "CGSMainConnectionID", as: (@convention(c) () -> Int32).self)
    private static let spaces = symbol(skyLight, "CGSCopySpacesForWindows", as: (@convention(c) (Int32, Int32, CFArray) -> Unmanaged<CFArray>?).self)
    private static let managed = symbol(skyLight, "CGSCopyManagedDisplaySpaces", as: (@convention(c) (Int32) -> Unmanaged<CFArray>?).self)
    /// Bureaux virtuels de chaque écran.
    static func displays() -> [[String: Any]] { guard let connection, let managed else { return [] }; return managed(connection())?.takeRetainedValue() as? [[String: Any]] ?? [] }
    private static let front = symbol(skyLight, "_SLPSSetFrontProcessWithOptions", as: (@convention(c) (UnsafeMutableRawPointer, UInt32, UInt32) -> Int32).self)
    private static let psn = symbol(nil, "GetProcessForPID", as: (@convention(c) (pid_t, UnsafeMutableRawPointer) -> Int32).self)
    private static let tcc = "/System/Library/PrivateFrameworks/TCC.framework/Versions/A/TCC"
    private static let tccCheck = symbol(tcc, "TCCAccessPreflight", as: (@convention(c) (CFString, CFDictionary?) -> Int).self)
    private static let tccAsk = symbol(tcc, "TCCAccessRequest", as: (@convention(c) (CFString, CFDictionary?, @escaping @convention(block) (Bool) -> Void) -> Void).self)

    static func showDesktop() { dockNotify?("com.apple.showdesktop.awake" as CFString, 0) }

    /// Une fenêtre fantôme (fermée mais gardée par son app) n'est sur aucun bureau.
    static func onSomeSpace(_ id: CGWindowID) -> Bool { !spaceIDs(id).isEmpty }
    /// Bureaux où se trouve une fenêtre.
    static func spaceIDs(_ id: CGWindowID) -> [Int] {
        guard let connection, let spaces else { return [] }
        return (spaces(connection(), 7, [id] as CFArray)?.takeRetainedValue() as? [NSNumber])?.map(\.intValue) ?? []
    }

    /// Met devant une fenêtre précise, même sur un autre bureau.
    static func bringForward(_ pid: pid_t, _ window: CGWindowID) -> Bool {
        guard let psn, let front else { return false }
        var serial: (UInt32, UInt32) = (0, 0)
        return withUnsafeMutableBytes(of: &serial) { psn(pid, $0.baseAddress!) == 0 && front($0.baseAddress!, window, 0x200) == 0 }
    }

    /// Sans cet accord, capter le son d'une app la rendrait muette : on demande avant.
    static func audioCapture(_ then: @escaping (Bool) -> Void) {
        guard let tccCheck, let tccAsk else { then(false); return }
        if tccCheck("kTCCServiceAudioCapture" as CFString, nil) == 0 { then(true); return }
        tccAsk("kTCCServiceAudioCapture" as CFString, nil) { ok in DispatchQueue.main.async { then(ok) } }
    }
}

// MARK: - État affiché (Wi-Fi, volume, luminosité, heure)

/// Mis à jour par les notifications de macOS (Sound, Net, Power) ; plus rien n'est relu en boucle.
final class Status: ObservableObject {
    static let shared = Status()
    @Published var volume: Float = 0
    @Published var muted = false
    @Published var brightness: Float?
    @Published var wifiOn = false
    @Published var wifiRSSI = 0
    @Published var bluetooth = false
    @Published var now = Date()

    /// N'assigne que ce qui change, pour ne rien redessiner sans raison.
    private func set<V: Equatable>(_ key: ReferenceWritableKeyPath<Status, V>, _ value: V) {
        if self[keyPath: key] != value { self[keyPath: key] = value }
    }

    func readVolume() { set(\.volume, Audio.volume); set(\.muted, Audio.muted) }

    func readWifi() {
        let wifi = CWWiFiClient.shared().interface()
        set(\.wifiOn, wifi?.powerOn() ?? false)
        set(\.wifiRSSI, (wifi?.rssiValue() ?? 0) / 10 * 10)
    }

    /// À l'ouverture du centre de contrôle.
    func refresh() {
        readVolume()
        readWifi()
        set(\.brightness, Private.brightness)
        readBluetooth()
    }

    private let btQueue = DispatchQueue(label: "bulle.bluetooth")
    private var btBusy = false

    /// Hors du fil principal : l'appel attend la réponse à la demande d'autorisation de macOS.
    private func readBluetooth() {
        #if DEBUG       // mesure du démarrage : ni question de macOS, ni effet hors de Bulle
        if Unseen.on { return }
        #endif
        guard !btBusy else { return }
        btBusy = true
        btQueue.async {
            let on = Private.bluetooth
            DispatchQueue.main.async { self.btBusy = false; self.set(\.bluetooth, on) }
        }
    }

    var wifiLabel: String {
        guard wifiOn else { return "Désactivé" }
        if let name = Net.shared.ssid { return name }
        guard wifiRSSI != 0 else { return "Non connecté" }
        return wifiRSSI >= -60 ? "Signal fort" : wifiRSSI >= -70 ? "Signal moyen" : "Signal faible"
    }

    var wifiSymbol: String { wifiOn ? (wifiRSSI == 0 ? "wifi.exclamationmark" : "wifi") : "wifi.slash" }

    var volumeSymbol: String {
        if muted || volume == 0 { return "speaker.slash.fill" }
        return volume < 0.34 ? "speaker.wave.1.fill" : volume < 0.67 ? "speaker.wave.2.fill" : "speaker.wave.3.fill"
    }

    func setVolume(_ v: Float) {
        Audio.volume = v
        if muted && v > 0 { Audio.muted = false; muted = false }
        volume = v
    }

    func toggleMute() { Audio.muted.toggle(); muted = Audio.muted }
    func setBrightness(_ v: Float) { Private.brightness = v; brightness = v }

    func toggleWifi() {
        guard let i = CWWiFiClient.shared().interface() else { return }
        do { try i.setPower(!i.powerOn()) } catch { NSSound.beep() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { self.readWifi(); Net.shared.readCurrent() }
    }

    func toggleBluetooth() {
        let on = !bluetooth
        btQueue.async { Private.bluetooth = on }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { self.refresh(); Bluetooth.shared.refresh() }
    }
}

// MARK: - Commandes

enum Run {
    static func process(_ path: String, _ args: [String]) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = args
        try? p.run()
    }

    private static let scriptQueue = DispatchQueue(label: "bulle.applescript")

    /// AppleScript hors du fil principal ; renvoie nil si l'autorisation est refusée.
    static func script(_ source: String, then: ((NSAppleEventDescriptor?) -> Void)? = nil) {
        #if DEBUG       // mesure du démarrage : ni question de macOS, ni effet hors de Bulle
        if Unseen.on { then?(nil); return }
        #endif
        scriptQueue.async {
            var error: NSDictionary?
            let result = NSAppleScript(source: source)?.executeAndReturnError(&error)
            DispatchQueue.main.async { then?(error == nil ? result : nil) }
        }
    }

    static func settings(_ pane: String = "") {
        let s = pane.isEmpty ? "x-apple.systempreferences:" : "x-apple.systempreferences:\(pane)"
        if let url = URL(string: s) { NSWorkspace.shared.open(url) }
    }
}

// MARK: - Musique (Spotify et Apple Music)

final class Media: ObservableObject {
    static let shared = Media()
    @Published var title = ""
    @Published var artist = ""
    @Published var playing = false
    @Published var artwork: NSImage? { didSet { AppColor.shared.art = opt("look.artColor") ? AppColor.main(artwork) : nil } }
    @Published var app = ""          // "Spotify" ou "Music"
    @Published var flash = false     // mini-lecteur visible quelques secondes
    private var hideWork: DispatchWorkItem?
    private static let ids = ["Spotify": "com.spotify.client", "Music": "com.apple.Music"]

    func start() {
        let c = DistributedNotificationCenter.default()
        c.addObserver(forName: .init("com.spotify.client.PlaybackStateChanged"), object: nil, queue: .main) { [weak self] n in
            self?.update(app: "Spotify", info: n.userInfo)
        }
        c.addObserver(forName: .init("com.apple.Music.playerInfo"), object: nil, queue: .main) { [weak self] n in
            self?.update(app: "Music", info: n.userInfo)
        }
        // Une app de musique qui se ferme n'annonce pas toujours l'arrêt.
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main) { [weak self] n in
            self?.closed((n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier)
        }
    }

    func closed(_ id: String?) { if let id, Self.ids[app] == id { empty() } }
    private func empty() { playing = false; title = ""; artist = ""; artwork = nil; app = "" }

    private func isRunning(_ name: String) -> Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: Self.ids[name] ?? "").isEmpty
    }

    private func update(app name: String, info: [AnyHashable: Any]?) {
        let state = info?["Player State"] as? String ?? ""
        let newTitle = info?["Name"] as? String ?? ""
        let changed = newTitle != title && !newTitle.isEmpty
        app = name
        playing = state == "Playing"
        if state == "Stopped" { title = ""; artist = ""; artwork = nil; return }
        title = newTitle
        artist = info?["Artist"] as? String ?? ""
        if changed {
            artwork = nil
            fetchArtwork()
            showFlash()
            MusicPlus.track(self)
        }
    }

    func showFlash() {
        hideWork?.cancel()
        withAnimation(Motion.spring(0.45, 0.3)) { flash = true }
        let work = DispatchWorkItem { withAnimation(Motion.spring(0.4)) { self.flash = false } }
        hideWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 5, execute: work)
    }

    /// Appelé à l'ouverture du centre de contrôle (macOS demande l'autorisation une fois).
    func query() {
        guard let name = ["Spotify", "Music"].first(where: isRunning) else { empty(); return }
        Run.script("""
        tell application "\(name)"
            if player state is stopped then return {"", "", false}
            return {name of current track, artist of current track, player state is playing}
        end tell
        """) { r in
            guard let r, r.numberOfItems == 3 else { return }
            let t = r.atIndex(1)?.stringValue ?? ""
            let changed = t != self.title
            self.app = name
            self.title = t
            self.artist = r.atIndex(2)?.stringValue ?? ""
            self.playing = r.atIndex(3)?.booleanValue ?? false
            if changed || self.artwork == nil { self.fetchArtwork() }
        }
    }

    private func fetchArtwork() {
        if app == "Music" { Run.script("tell application \"Music\" to return raw data of artwork 1 of current track") { r in if let d = r?.data, let i = NSImage(data: d) { self.artwork = i } }; return }
        guard app == "Spotify" else { return }
        Run.script("tell application \"Spotify\" to return artwork url of current track") { r in
            guard let s = r?.stringValue, let url = URL(string: s), url.scheme == "https" else { return }
            Task { @MainActor in
                guard let data = await Web.data(url, "pochette de Spotify"), let image = NSImage(data: data) else { return }
                self.artwork = image
            }
        }
    }

    func command(_ c: String) {
        guard !app.isEmpty, isRunning(app) else { return }
        Run.script("tell application \"\(app)\" to \(c)")
        if c == "playpause" { playing.toggle() }
    }
}
