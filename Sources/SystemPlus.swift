import AppKit
import Carbon.HIToolbox
import CoreMediaIO
import IOKit.pwr_mgt
import SwiftUI

/// Commande lancée avec l'accord de l'administrateur : macOS affiche sa propre demande de mot de passe.
enum Admin {
    static func run(_ c: String, _ why: String, then: @escaping (Bool) -> Void = { _ in }) {
        let q = c.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        Run.script("do shell script \"\(q)\" with administrator privileges with prompt \"Bulle : \(why.replacingOccurrences(of: "\"", with: ""))\"") { then($0 != nil) }
    }
}

/// Réglages d'affichage que macOS ne documente pas. Chaque appel vérifie que la fonction existe.
enum Light {
    private static let ready = dlopen("/System/Library/PrivateFrameworks/CoreBrightness.framework/CoreBrightness", RTLD_LAZY) != nil
    private static func make(_ n: String) -> NSObject? { ready ? (NSClassFromString(n) as? NSObject.Type)?.init() : nil }
    private static let night = make("CBBlueLightClient"), tone = make("CBTrueToneClient"), keys = make("KeyboardBrightnessClient")
    private static func fn<T>(_ o: NSObject?, _ s: String, _ t: T.Type) -> (NSObject, Selector, T)? {
        let k = NSSelectorFromString(s); guard let o, o.responds(to: k), let i = o.method(for: k) else { return nil }; return (o, k, unsafeBitCast(i, to: t))
    }
    typealias SetB = @convention(c) (NSObject, Selector, Bool) -> Bool
    typealias GetB = @convention(c) (NSObject, Selector) -> Bool

    static var nightShift: Bool? {
        guard let f = fn(night, "getBlueLightStatus:", (@convention(c) (NSObject, Selector, UnsafeMutableRawPointer) -> Bool).self) else { return nil }
        let p = UnsafeMutableRawPointer.allocate(byteCount: 256, alignment: 16); defer { p.deallocate() }
        p.initializeMemory(as: UInt8.self, repeating: 0, count: 256)
        return f.2(f.0, f.1, p) ? p.load(fromByteOffset: 1, as: UInt8.self) != 0 : nil
    }
    static func setNightShift(_ on: Bool) -> Bool { fn(night, "setEnabled:", SetB.self).map { $0.2($0.0, $0.1, on) } ?? false }
    static var trueTone: Bool? { guard let s = fn(tone, "supported", GetB.self), s.2(s.0, s.1) else { return nil }; return fn(tone, "enabled", GetB.self).map { $0.2($0.0, $0.1) } }
    static func setTrueTone(_ on: Bool) -> Bool { fn(tone, "setEnabled:", SetB.self).map { $0.2($0.0, $0.1, on) } ?? false }

    private static var keyboard: UInt64? {
        let s = NSSelectorFromString("copyKeyboardBacklightIDs")
        guard let keys, keys.responds(to: s) else { return nil }
        return (keys.perform(s)?.takeRetainedValue() as? [NSNumber])?.first?.uint64Value
    }
    static var keyboardLevel: Float? {
        get { guard let k = keyboard, let f = fn(keys, "brightnessForKeyboard:", (@convention(c) (NSObject, Selector, UInt64) -> Float).self) else { return nil }; return f.2(f.0, f.1, k) }
        set { if let v = newValue, let k = keyboard, let f = fn(keys, "setBrightness:forKeyboard:", (@convention(c) (NSObject, Selector, Float, UInt64) -> Bool).self) { _ = f.2(f.0, f.1, min(max(v, 0), 1), k) } }
    }

    private static let sky = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY)
    static var dark: Bool { UserDefaults.standard.string(forKey: "AppleInterfaceStyle") == "Dark" }
    static func setDark(_ on: Bool) {
        if let s = dlsym(sky, "SLSSetAppearanceThemeLegacy") { unsafeBitCast(s, to: (@convention(c) (Bool) -> Void).self)(on) }
        else { Run.script("tell application \"System Events\" to tell appearance preferences to set dark mode to \(on)") }
    }
}

/// Garde le Mac éveillé, pour une durée ou tant qu'une app tourne.
final class Awake: ObservableObject {
    static let shared = Awake()
    @Published private(set) var until: Date?
    @Published private(set) var app: String?
    private var id: IOPMAssertionID = 0, timer: Timer?
    var on: Bool { until != nil || app != nil }
    func start(minutes: Double? = nil, app a: NSRunningApplication? = nil) {
        stop()
        guard IOPMAssertionCreateWithName(kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString, IOPMAssertionLevel(kIOPMAssertionLevelOn), "Bulle garde le Mac éveillé" as CFString, &id) == kIOReturnSuccess else { return }
        if let a { app = a.localizedName } else { until = minutes.map { Date().addingTimeInterval($0 * 60) } ?? .distantFuture }
        timer = Timer.scheduledTimer(withTimeInterval: 15, repeats: true) { [weak self] _ in
            if (self?.until ?? .distantFuture) < Date() || a?.isTerminated == true { self?.stop(); Toast.show("cup.and.saucer", "Le Mac peut de nouveau se mettre en veille", seconds: 3) }
        }
        Toast.show("cup.and.saucer.fill", label, seconds: 3)
    }
    func stop() { if id != 0 { IOPMAssertionRelease(id); id = 0 }; timer?.invalidate(); timer = nil; until = nil; app = nil }
    var label: String { app.map { "Éveillé tant que \($0) tourne" } ?? until.map { $0 == .distantFuture ? "Éveillé jusqu'à nouvel ordre" : "Éveillé jusqu'à \($0.formatted(date: .omitted, time: .shortened))" } ?? "Veille normale" }
    func menu() {
        let m = Pop()
        if on { m.add("Arrêter : \(label)", symbol: "xmark") { self.stop() }; m.line() }
        for (n, v) in [("15 minutes", 15.0), ("1 heure", 60), ("2 heures", 120), ("5 heures", 300)] { m.add(n) { self.start(minutes: v) } }
        m.add("Jusqu'à nouvel ordre") { self.start() }
        m.sub("Tant qu'une app tourne") { s in for a in NSWorkspace.shared.runningApplications where a.activationPolicy == .regular { s.add(a.localizedName ?? "?") { self.start(app: a) } } }
        m.popUp()
    }
}

/// Bloque le clavier le temps de le nettoyer. La souris reste active et tout se débloque seul après deux minutes.
enum CleanKeys {
    private static var tap: CFMachPort?, end: DispatchWorkItem?
    static func start() {
        guard tap == nil else { return }
        guard AXIsProcessTrusted(),
            let t = CGEvent.tapCreate(
                tap: .cghidEventTap, place: .headInsertEventTap, options: .defaultTap,
                eventsOfInterest: 1 << CGEventType.keyDown.rawValue | 1 << CGEventType.keyUp.rawValue | 1 << CGEventType.flagsChanged.rawValue | 1 << 14,
                callback: { _, type, e, _ in
            if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput { if let t = CleanKeys.tap { CGEvent.tapEnable(tap: t, enable: true) }; return Unmanaged.passUnretained(e) }
            return nil
        }, userInfo: nil) else { Toast.show("hand.raised", "Autorise l'accessibilité pour bloquer le clavier"); return }
        tap = t
        CFRunLoopAddSource(CFRunLoopGetMain(), CFMachPortCreateRunLoopSource(nil, t, 0), .commonModes)
        let w = DispatchWorkItem { stop() }; end = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 120, execute: w)
        ToolWindow.show("Clavier bloqué", CGSize(width: 340, height: 190), onClose: { stop() }) {
            VStack(spacing: 14) {
                Image(systemName: "keyboard").font(.bulle(size: 34)); Text("Tu peux nettoyer le clavier. Il se débloque seul dans deux minutes.").multilineTextAlignment(.center)
                Button("Débloquer maintenant") { stop() }
            }.frame(maxWidth: .infinity)
        }
    }
    static func stop() { guard let t = tap else { return }; tap = nil; end?.cancel(); CGEvent.tapEnable(tap: t, enable: false); CFMachPortInvalidate(t); ToolWindow.close("Clavier bloqué") }
}

// MARK: - État de la machine

enum Machine {
    static var uptime: String {
        var t = timeval(), s = MemoryLayout<timeval>.size; guard sysctlbyname("kern.boottime", &t, &s, nil, 0) == 0 else { return "?" }
        let m = Int(Date().timeIntervalSince1970 - Double(t.tv_sec)) / 60; return m >= 1440 ? "\(m / 1440) j \(m / 60 % 24) h" : Fmt.hm(m)
    }
    /// Octets utilisés, total, et pression : 1 normale, 2 élevée, 4 critique.
    static func memory() -> (used: Double, total: Double, pressure: Int) {
        var v = vm_statistics64(), n = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)
        _ = withUnsafeMutablePointer(to: &v) { $0.withMemoryRebound(to: integer_t.self, capacity: Int(n)) { host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &n) } }
        var p: Int32 = 1, s = 4; sysctlbyname("kern.memorystatus_vm_pressure_level", &p, &s, nil, 0)
        let page = Double(vm_kernel_page_size)
        return ((Double(v.internal_page_count) - Double(v.purgeable_count) + Double(v.wire_count) + Double(v.compressor_page_count)) * page, Double(ProcessInfo.processInfo.physicalMemory), Int(p))
    }
    static var pressure: String { [1: "normale", 2: "élevée", 4: "critique"][memory().pressure] ?? "normale" }
    static var heat: String { switch ProcessInfo.processInfo.thermalState { case .nominal: "normale"; case .fair: "un peu élevée"; case .serious: "élevée, le Mac ralentit"; case .critical: "critique"; @unknown default: "?" } }

    /// Capteurs de température des puces Apple, par une voie non documentée.
    static func sensors() -> [(String, Double)] {
        func f<T>(_ n: String, _ t: T.Type) -> T? { dlsym(UnsafeMutableRawPointer(bitPattern: -2), n).map { unsafeBitCast($0, to: t) } }
        guard let make = f("IOHIDEventSystemClientCreate", (@convention(c) (CFAllocator?) -> Unmanaged<AnyObject>?).self), let match = f("IOHIDEventSystemClientSetMatching", (@convention(c) (AnyObject, CFDictionary) -> Int32).self),
            let list = f("IOHIDEventSystemClientCopyServices", (@convention(c) (AnyObject) -> Unmanaged<CFArray>?).self),
            let prop = f("IOHIDServiceClientCopyProperty", (@convention(c) (AnyObject, CFString) -> Unmanaged<AnyObject>?).self),
              let event = f("IOHIDServiceClientCopyEvent", (@convention(c) (AnyObject, Int64, Int32, Int64) -> Unmanaged<AnyObject>?).self), let value = f("IOHIDEventGetFloatValue", (@convention(c) (AnyObject, Int32) -> Double).self),
              let c = make(kCFAllocatorDefault)?.takeRetainedValue() else { return [] }
        _ = match(c, ["PrimaryUsagePage": 0xff00, "PrimaryUsage": 5] as CFDictionary)
        return ((list(c)?.takeRetainedValue() as? [AnyObject]) ?? []).compactMap { s in
            guard let n = prop(s, "Product" as CFString)?.takeRetainedValue() as? String, let e = event(s, 15, 0, 0)?.takeRetainedValue() else { return nil }
            let v = value(e, 15 << 16); return v > 0 && v < 130 ? (n, v) : nil
        }
    }
    /// Moyenne des capteurs du processeur.
    static var chip: Double? { let l = sensors().filter { $0.0.contains("tdie") }.map(\.1); return l.isEmpty ? nil : l.reduce(0, +) / Double(l.count) }

    struct Proc: Identifiable { let id: pid_t; let cpu, memory: Double; let name: String }
    static func parse(_ s: String) -> [Proc] {
        s.split(separator: "\n").compactMap { l in
            let p = l.split(separator: " ", maxSplits: 3, omittingEmptySubsequences: true).map(String.init)
            guard p.count == 4, let i = Int32(p[0]), let c = Double(fr: p[1]), let m = Double(p[2]) else { return nil }
            return Proc(id: i, cpu: c, memory: m * 1024, name: p[3].trimmingCharacters(in: .whitespaces))
        }
    }
    static func processes(_ then: @escaping ([Proc]) -> Void) { Shell.run("/bin/ps", ["-Aceo", "pid=,pcpu=,rss=,comm="], timeout: 10) { d in then(parse(String(decoding: d ?? Data(), as: UTF8.self))) } }
    /// Demande poliment à un programme de se fermer.
    static func quit(_ p: Proc) {
        if let a = NSRunningApplication(processIdentifier: p.id), a.activationPolicy != .prohibited { a.terminate(); return }
        guard AskMore.confirm("Quitter « \(p.name) » ?", "Ce programme n'est pas une app classique. macOS en a peut-être besoin.", ok: "Quitter", danger: true) else { return }
        if kill(p.id, SIGTERM) != 0 { Toast.show("xmark.octagon", "macOS refuse : ce programme appartient au système") }
    }

    /// Caméra ou micro en cours d'utilisation, et par qui quand macOS le dit.
    static func watching() -> (camera: Bool, mic: [String]) {
        var
            a = CMIOObjectPropertyAddress(
                mSelector: CMIOObjectPropertySelector(kCMIOHardwarePropertyDevices), mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
                mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain)), size: UInt32 = 0, used: UInt32 = 0
        CMIOObjectGetPropertyDataSize(CMIOObjectID(kCMIOObjectSystemObject), &a, 0, nil, &size)
        var ids = [CMIOObjectID](repeating: 0, count: Int(size) / 4)
        if size > 0 { CMIOObjectGetPropertyData(CMIOObjectID(kCMIOObjectSystemObject), &a, 0, nil, size, &used, &ids) }
        a.mSelector = CMIOObjectPropertySelector(kCMIODevicePropertyDeviceIsRunningSomewhere)
        let cam = ids.contains { d in var on: UInt32 = 0; return CMIOObjectGetPropertyData(d, &a, 0, nil, 4, &used, &on) == 0 && on != 0 }
        let mic = CA.ids(CA.system, kAudioHardwarePropertyProcessObjectList).compactMap { o -> String? in
            guard CA.get(o, kAudioProcessPropertyIsRunningInput, kAudioObjectPropertyScopeGlobal, UInt32(0)) == 1, let p = CA.get(o, kAudioProcessPropertyPID, kAudioObjectPropertyScopeGlobal, pid_t(0)), p != getpid() else { return nil }
            return NSRunningApplication(processIdentifier: p)?.localizedName ?? CA.string(o, kAudioProcessPropertyBundleID)
        }
        return (cam, Array(Set(mic)).sorted())
    }
}

// MARK: - Finder, disques, sauvegardes, clavier

enum Maintenance {
    private static func finder(_ key: String, _ on: Bool) { Shell.run("/usr/bin/defaults", ["write", "com.apple.finder", key, "-bool", on ? "true" : "false"]) { _ in relaunch() } }
    static func flag(_ key: String, _ standard: Bool) -> Bool {
        CFPreferencesAppSynchronize("com.apple.finder" as CFString)
        return (CFPreferencesCopyAppValue(key as CFString, "com.apple.finder" as CFString) as? NSNumber)?.boolValue
            ?? (CFPreferencesCopyAppValue(key as CFString, "com.apple.finder" as CFString) as? String).map { ["true", "yes", "1"].contains($0.lowercased()) } ?? standard
    }
    static func hiddenFiles() { let on = !flag("AppleShowAllFiles", false); finder("AppleShowAllFiles", on); Toast.show(on ? "eye" : "eye.slash", on ? "Fichiers cachés visibles" : "Fichiers cachés masqués", seconds: 2) }
    static func desktopIcons() { let on = !flag("CreateDesktop", true); finder("CreateDesktop", on); Toast.show("menubar.dock.rectangle", on ? "Icônes du bureau visibles" : "Icônes du bureau masquées", seconds: 2) }
    static func relaunch() { Shell.run("/usr/bin/killall", ["Finder"]) { _ in } }
    static func dns() { Admin.run("/usr/bin/dscacheutil -flushcache; /usr/bin/killall -HUP mDNSResponder", "vider le cache des adresses Internet") { Toast.show($0 ? "checkmark" : "xmark", $0 ? "Cache DNS vidé" : "Annulé", seconds: 2) } }
    static var volumes: [URL] {
        (FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: [.volumeIsInternalKey, .volumeIsEjectableKey, .volumeIsRemovableKey], options: .skipHiddenVolumes) ?? []).filter {
            let v = try? $0.resourceValues(forKeys: [.volumeIsInternalKey, .volumeIsEjectableKey]); return $0.path != "/" && (v?.volumeIsInternal != true || v?.volumeIsEjectable == true)
        }
    }
    static func eject(_ l: [URL] = volumes) {
        guard !l.isEmpty else { Toast.show("eject", "Aucun disque à éjecter", seconds: 2); return }
        for v in l {
            let n = v.lastPathComponent
            FileManager.default.unmountVolume(at: v, options: [.allPartitionsAndEjectDisk, .withoutUI]) { e in
                DispatchQueue.main.async { Toast.show(e == nil ? "eject.fill" : "exclamationmark.triangle", e == nil ? "« \(n) » peut être débranché" : "« \(n) » est encore utilisé", seconds: 4) }
            }
        }
    }
    static func airdrop(_ mode: String) {
        Shell.run("/usr/bin/defaults", ["write", "com.apple.sharingd", "DiscoverableMode", "-string", mode]) { _ in
            Shell.run("/usr/bin/killall", ["sharingd"]) { _ in
                Toast.show("dot.radiowaves.left.and.right", ["Off": "AirDrop coupé", "Contacts Only": "AirDrop : contacts seulement", "Everyone": "AirDrop : tout le monde"][mode] ?? mode, seconds: 3)
            }
        }
    }
    static func airdropMenu() { let m = Pop(); for (n, k) in [("Tout le monde", "Everyone"), ("Contacts seulement", "Contacts Only"), ("Personne", "Off")] { m.add(n) { airdrop(k) } }; m.popUp() }
    static func layouts() -> [(TISInputSource, String, Bool)] {
        let f = [kTISPropertyInputSourceCategory: kTISCategoryKeyboardInputSource as Any, kTISPropertyInputSourceIsSelectCapable: true] as CFDictionary
        let now = TISCopyCurrentKeyboardInputSource().takeRetainedValue()
        return ((TISCreateInputSourceList(f, false)?.takeRetainedValue() as? [TISInputSource]) ?? []).map { s in
            (s, TISGetInputSourceProperty(s, kTISPropertyLocalizedName).map { Unmanaged<CFString>.fromOpaque($0).takeUnretainedValue() as String } ?? "?", CFEqual(s, now))
        }
    }
    static func layoutMenu() { let m = Pop(); for (s, n, on) in layouts() { m.add(n, on) { TISSelectInputSource(s) } }; m.line(); m.add("Ajouter une disposition…") { Run.settings("com.apple.Keyboard-Settings.extension") }; m.popUp() }
    static func layout(_ name: String) { if let l = layouts().first(where: { LauncherModel.fold($0.1) == LauncherModel.fold(name) }) { TISSelectInputSource(l.0) } }
    static func backup() { Shell.run("/usr/bin/tmutil", ["startbackup", "--auto"], timeout: 20) { Toast.show("clock.arrow.circlepath", $0 == nil ? "Time Machine n'est pas réglée sur ce Mac" : "Sauvegarde lancée", seconds: 3) } }
    static func lastBackup(_ then: @escaping (String) -> Void) {
        Shell.run("/usr/bin/tmutil", ["latestbackup"], timeout: 15) { d in
            let s = String(decoding: d ?? Data(), as: UTF8.self), f = DateFormatter(); f.dateFormat = "yyyy-MM-dd-HHmmss"
            if let m = s.firstMatch(of: /\d{4}-\d{2}-\d{2}-\d{6}/), let t = f.date(from: String(m.0)) { then(t.formatted(.relative(presentation: .named))) } else { then("Aucune, ou accès complet au disque requis") }
        }
    }
    static func updates() {
        Toast.show("arrow.down.circle", "Recherche des mises à jour…", seconds: 60)
        Shell.run("/usr/sbin/softwareupdate", ["-l"], timeout: 120) { d in
            Toast.dismiss(); let l = String(decoding: d ?? Data(), as: UTF8.self).matches(of: /Title: ([^,\n]+)/).map { String($0.1) }
            if l.isEmpty {
                Toast.show("checkmark.circle", d == nil ? "Recherche impossible" : "macOS est à jour", seconds: 4)
            } else {
                Toast.show("arrow.down.circle", l.joined(separator: ", "), seconds: 10, button: "Ouvrir") { Run.settings("com.apple.Software-Update-Settings.extension") }
            }
        }
    }
    static func bigFolders() {
        guard let d = AskMore.folder("Mesurer quel dossier ?") else { return }
        Toast.show("internaldrive", "Mesure en cours…", seconds: 300)
        Shell.run("/usr/bin/du", ["-xk", "-d", "1", d.path], timeout: 300) { r in
            Toast.dismiss()
            let l = String(decoding: r ?? Data(), as: UTF8.self).split(separator: "\n").compactMap { x -> (URL, Double)? in
                let p = x.split(separator: "\t", maxSplits: 1); return p.count == 2 ? Double(p[0]).map { (URL(fileURLWithPath: String(p[1])), $0 * 1024) } : nil
            }.filter { $0.0.path != d.path }.sorted { $0.1 > $1.1 }.prefix(40)
            let top = l.first?.1 ?? 1
            ToolWindow.show("Plus gros dossiers", CGSize(width: 480, height: 480)) { VStack(alignment: .leading) {
                if l.isEmpty { Text("Mesure impossible, ou dossier vide.") }
                    ScrollView {
                        ForEach(Array(l), id: \.0) { u, s in
                            Button {
                                NSWorkspace.shared.open(u)
                            } label: {
                                HStack {
                                    Text(u.lastPathComponent).lineLimit(1).frame(width: 170, alignment: .leading)
                                    GeometryReader { g in Capsule().fill(.blue.opacity(0.6)).frame(width: max(3, g.size.width * s / top)) }.frame(height: 8)
                                    Text(Fmt.bytes(s)).monospacedDigit().frame(width: 80, alignment: .trailing)
                                }
                            }.buttonStyle(.plain)
                        }
                    }
            } }
        }
    }
    /// Rendez-vous, météo, batterie, rappels.
    static func day() {
        Agenda.shared.loadDay()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
            let a = Agenda.shared, p = Power.shared, w = Weather.shared.now
            var l = [Date().formatted(.dateTime.weekday(.wide).day().month(.wide)).capitalized, ""]
            l.append(w.map { "Météo : \($0.temperature)°, \($0.text)" } ?? "Météo : pas de ville choisie")
            l.append("Batterie : \(p.percent ?? 0) %" + (p.remaining.map { p.plugged ? ", pleine dans \($0)" : ", encore \($0)" } ?? ""))
            l += ["", "Rendez-vous"] + (a.today.isEmpty ? ["Rien de prévu"] : a.today.map { "\($0.time)  \($0.title)" })
            l += ["", "Rappels"] + (a.reminders.isEmpty ? ["Aucun"] : a.reminders.map { "• " + ($0.title ?? "") })
            if let e = Exam.label(Date()) { l += ["", e] }
            ToolText.show("Ma journée", l.joined(separator: "\n"))
        }
    }
}

// MARK: - Tuiles du centre de contrôle

let controlOptions = OptGroup(name: "Centre de contrôle", symbol: "switch.2", list: [
    tog("ctl.compact", "Mode compact", "Seulement les icônes."),
    tog("ctl.search", "Recherche en haut du centre de contrôle"),
    tog("ctl.perProfile", "Tuiles différentes selon le profil"),
    tog("ctl.art", "Pochette du morceau en arrière-plan"),
    tog("ctl.watch", "Prévenir quand le micro ou la caméra s'allume", "Vérifié chaque minute."),
])

struct CtlTile: Codable, Equatable, Identifiable { var id = UUID(); var kind = ""; var cols = 1; var profile = ""; var name = "", symbol = "", deed = "" }
final class CtlTiles: Stored<CtlTile> {
    static let shared = CtlTiles("tuilesControle", like: CtlTile())
    static let standard: [CtlTile] = [
        ("net", 2), ("music", 2), ("battery", 1), ("agenda", 1), ("note", 1), ("windows", 1), ("timer", 4), ("light", 1), ("volume", 1), ("sound", 2), ("focus", 1), ("text", 1), ("capture", 1),
        ("desktop", 1), ("lock", 1), ("sleep", 1), ("restart", 1), ("shutdown", 1)
    ].enumerated().map { CtlTile(id: UUID(uuidString: String(format: "00000000-0000-0000-0000-%012d", $0))!, kind: $1.0, cols: $1.1) }
    private var profile: String { opt("ctl.perProfile") ? Profiles.shared.list[Profiles.shared.index(nil)].name : "" }
    var now: [CtlTile] {
        get { let l = list.filter { $0.profile == profile }; return l.isEmpty ? Self.standard : l }
        set { let p = profile; list = list.filter { $0.profile != p } + newValue.map { var t = $0; t.profile = p; return t } }
    }
    func reset() { let p = profile; list = list.filter { $0.profile != p } }
}
struct CtlDef { let name, symbol: String; var stay = false; var on: () -> Bool = { false }; let run: () -> Void
    static let blocks: [String: String] = ["net": "Wi-Fi et Bluetooth", "music": "Musique", "timer": "Minuteurs rapides", "light": "Luminosité", "volume": "Volume", "sound": "Sortie, muet et micro"]
    static let order = [
        "battery", "agenda", "note", "windows", "system", "focus", "text", "capture", "desktop", "lock", "sleep", "restart", "shutdown", "dark", "night", "tone", "awake", "clean", "keys", "layout",
        "airdrop", "mirror", "eject", "hidden", "icons", "finder", "dns", "disk", "updates", "backup", "day", "calc", "search"
    ]
    static func of(_ k: String) -> CtlDef? {
        let m = ControlModel.shared, p = Power.shared
        switch k {
        case "battery": return CtlDef(name: p.percent.map { "\($0) %" } ?? "Batterie", symbol: p.symbol, stay: true) { m.go(.battery) }
        case "agenda": return CtlDef(name: "Agenda", symbol: "calendar", stay: true) { m.go(.agenda) }
        case "note": return CtlDef(name: "Note", symbol: "note.text", stay: true) { m.go(.note) }
        case "windows": return CtlDef(name: "Fenêtres", symbol: "macwindow.on.rectangle", stay: true) { m.go(.windows) }
        case "system": return CtlDef(name: "Système", symbol: "gauge.with.dots.needle.50percent", stay: true) { m.go(.system) }
        case "focus": return CtlDef(name: "Concentr.", symbol: "moon.circle.fill") { Focus.toggle() }
        case "text": return CtlDef(name: "Texte", symbol: "text.viewfinder") { DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { ScreenText.copy() } }
        case "capture": return CtlDef(name: "Capture", symbol: "viewfinder") { Run.process("/usr/bin/open", ["-b", "com.apple.screenshot.launcher"]) }
        case "desktop": return CtlDef(name: "Bureau", symbol: "menubar.dock.rectangle") { Private.showDesktop() }
        case "lock": return CtlDef(name: "Verrouiller", symbol: "lock.fill") { Private.lockScreen() }
        case "sleep": return CtlDef(name: "Veille", symbol: "moon.fill") { Run.process("/usr/bin/pmset", ["sleepnow"]) }
        case "restart": return CtlDef(name: "Redémarrer", symbol: "arrow.clockwise") { Session.restart() }
        case "shutdown": return CtlDef(name: "Éteindre", symbol: "power") { Session.shutDown() }
        case "dark": return CtlDef(name: "Mode sombre", symbol: "circle.lefthalf.filled", stay: true, on: { Light.dark }) { Light.setDark(!Light.dark) }
        case "night":
            return CtlDef(name: "Night Shift", symbol: "sun.haze.fill", stay: true, on: { Light.nightShift ?? false }) {
                if let n = Light.nightShift, Light.setNightShift(!n) {} else { Toast.show("sun.haze", "Night Shift n'est pas accessible sur ce Mac") }
            }
        case "tone":
            return CtlDef(name: "True Tone", symbol: "sun.max.circle", stay: true, on: { Light.trueTone ?? false }) {
                if let n = Light.trueTone, Light.setTrueTone(!n) {} else { Toast.show("sun.max", "True Tone n'est pas accessible sur cet écran") }
            }
        case "awake": return CtlDef(name: Awake.shared.on ? "Éveillé" : "Veille auto", symbol: "cup.and.saucer.fill", stay: true, on: { Awake.shared.on }) { Awake.shared.menu() }
        case "clean": return CtlDef(name: "Nettoyer", symbol: "keyboard.badge.ellipsis") { CleanKeys.start() }
        case "keys":
            return CtlDef(name: "Clavier", symbol: "light.max", stay: true, on: { (Light.keyboardLevel ?? 0) > 0 }) {
                if let v = Light.keyboardLevel {
                    let l: [Float] = [0, 0.25, 0.5, 1]; let n = l.first { $0 > v + 0.02 } ?? 0; Light.keyboardLevel = n; Toast.show("light.max", "Clavier \(Int(n * 100)) %", level: n, seconds: 1.5)
                } else {
                    Toast.show("light.max", "Ce clavier n'a pas de lumière réglable")
                }
            }
        case "layout": return CtlDef(name: "Langue", symbol: "globe", stay: true) { Maintenance.layoutMenu() }
        case "airdrop": return CtlDef(name: "AirDrop", symbol: "dot.radiowaves.left.and.right", stay: true) { Maintenance.airdropMenu() }
        case "mirror": return CtlDef(name: "Recopie", symbol: "airplayvideo") { Run.settings("com.apple.Displays-Settings.extension") }
        case "eject": return CtlDef(name: "Éjecter", symbol: "eject.fill") { Maintenance.eject() }
        case "hidden": return CtlDef(name: "Cachés", symbol: "eye", stay: true, on: { Maintenance.flag("AppleShowAllFiles", false) }) { Maintenance.hiddenFiles() }
        case "icons": return CtlDef(name: "Icônes", symbol: "square.grid.3x3", stay: true, on: { Maintenance.flag("CreateDesktop", true) }) { Maintenance.desktopIcons() }
        case "finder": return CtlDef(name: "Finder", symbol: "arrow.triangle.2.circlepath") { Maintenance.relaunch() }
        case "dns": return CtlDef(name: "Cache DNS", symbol: "network") { Maintenance.dns() }
        case "disk": return CtlDef(name: "Disque", symbol: "internaldrive") { Maintenance.bigFolders() }
        case "updates": return CtlDef(name: "Mises à jour", symbol: "arrow.down.circle") { Maintenance.updates() }
        case "backup": return CtlDef(name: "Sauvegarde", symbol: "clock.arrow.circlepath") { Maintenance.backup() }
        case "day": return CtlDef(name: "Journée", symbol: "sun.horizon") { Maintenance.day() }
        case "calc": return CtlDef(name: "Calculs", symbol: "function") { CalcHistory.show() }
        case "search": return CtlDef(name: "Recherche", symbol: "magnifyingglass") { Deed.run("launcher") }
        default: return nil
        }
    }
}

struct Cols: LayoutValueKey { static let defaultValue = 1 }
struct Tall: LayoutValueKey { static let defaultValue: CGFloat = 62 }
/// Quatre colonnes ; chaque tuile en occupe une, deux ou quatre.
struct TileFlow: Layout {
    var gap: CGFloat = 12
    static func rows(_ cols: [Int]) -> [[Int]] {
        var out: [[Int]] = [], left = 0
        for (i, c) in cols.enumerated() { let n = min(max(c, 1), 4); if n > left { out.append([]); left = 4 }; out[out.count - 1].append(i); left -= n }
        return out
    }
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let r = Self.rows(subviews.map { $0[Cols.self] })
        return CGSize(width: proposal.width ?? 334, height: r.map { $0.map { subviews[$0][Tall.self] }.max() ?? 0 }.reduce(0, +) + gap * CGFloat(max(0, r.count - 1)))
    }
    func placeSubviews(in b: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let unit = (b.width - gap * 3) / 4; var y = b.minY
        for r in Self.rows(subviews.map { $0[Cols.self] }) {
            let h = r.map { subviews[$0][Tall.self] }.max() ?? 0; var x = b.minX
            for i in r { let n = CGFloat(subviews[i][Cols.self]), w = unit * n + gap * (n - 1); subviews[i].place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(width: w, height: h)); x += w + gap }
            y += h + gap
        }
    }
}

struct CtlSection: View {
    @ObservedObject private var s = CtlTiles.shared
    var body: some View {
        Section("Tuiles") {
            List {
                ForEach(s.now) { t in
                    HStack {
                        Image(systemName: t.kind == "deed" ? (t.symbol.isEmpty ? "star" : t.symbol) : CtlDef.of(t.kind)?.symbol ?? "square.grid.2x2").frame(width: 22)
                        Text(tr(t.kind == "deed" ? t.name : CtlDef.blocks[t.kind] ?? CtlDef.of(t.kind)?.name ?? t.kind)); Spacer()
                        Picker("", selection: Binding(get: { t.cols }, set: { v in change { l in if let i = l.firstIndex(where: { $0.id == t.id }) { l[i].cols = v } } })) {
                            Text("Petite").tag(1); Text("Moyenne").tag(2); Text("Large").tag(4)
                        }.labelsHidden().fixedSize()
                        Button { change { $0.removeAll { $0.id == t.id } } } label: { Image(systemName: "minus.circle") }.buttonStyle(.plain).accessibilityLabel("Retirer")
                    }
                }.onMove { a, b in change { $0.move(fromOffsets: a, toOffset: b) } }
            }.frame(height: 330)
            HStack {
                Menu("Ajouter") {
                    ForEach(CtlDef.blocks.keys.sorted(), id: \.self) { k in Button(CtlDef.blocks[k]!) { change { $0.append(CtlTile(kind: k, cols: k == "timer" ? 4 : ["light", "volume"].contains(k) ? 1 : 2)) } } }
                    Divider()
                    ForEach(CtlDef.order, id: \.self) { k in Button(CtlDef.of(k)?.name ?? k) { change { $0.append(CtlTile(kind: k)) } } }
                }.fixedSize()
                Button("Tuile personnelle…") { if let n = Ask.text("Nom de la tuile", "", ""), let d = Ask.text("Action de « \(n) »", Deed.help, "") { change { $0.append(CtlTile(kind: "deed", name: n, symbol: "star.fill", deed: d)) } } }
                Spacer(); Button("Revenir à l'origine") { s.reset() }
            }
        }
    }
    /// Une copie du modèle d'origine reçoit de nouveaux identifiants au premier changement.
    private func change(_ f: (inout [CtlTile]) -> Void) { var l = s.now; f(&l); s.now = l }
}

struct SystemPage: View {
    @StateObject private var procs = Box<[Machine.Proc]>([])
    @StateObject private var byMemory = Box(false)
    @StateObject private var backup = Box("…")
    private let tick = Timer.publish(every: 3, on: .main, in: .common).autoconnect()
    var body: some View {
        let m = Machine.memory(), w = Machine.watching(), d = (try? URL(fileURLWithPath: "/").resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeTotalCapacityKey]))
        VStack(alignment: .leading, spacing: 8) {
            line("memorychip", "Mémoire", "\(Fmt.bytes(m.used)) sur \(Fmt.bytes(m.total)), pression \(Machine.pressure)")
            line("internaldrive", "Disque", "\(Fmt.bytes(Double(d?.volumeAvailableCapacityForImportantUsage ?? 0))) libres sur \(Fmt.bytes(Double(d?.volumeTotalCapacity ?? 0)))")
            line("thermometer.medium", "Température", (Machine.chip.map { "puce \(Int($0)) °C, " } ?? "") + Machine.heat)
            line("clock", "Allumé depuis", Machine.uptime)
            line("clock.arrow.circlepath", "Dernière sauvegarde", backup.v)
            line(
                "video", "Caméra et micro",
                w.camera || !w.mic.isEmpty
                    ? (w.camera ? "caméra allumée" : "") + (w.camera && !w.mic.isEmpty ? ", " : "") + (w.mic.isEmpty ? "" : "micro utilisé par " + w.mic.joined(separator: ", "))
                    : "personne ne les utilise")
            HStack {
                Text("Programmes gourmands").font(.bulle(size: 12, weight: .semibold)).opacity(0.75); Spacer()
                Button(byMemory.v ? "Par mémoire" : "Par processeur") { byMemory.v.toggle() }.buttonStyle(PressStyle()).font(.bulle(size: 11))
            }.padding(.top, 6)
            ForEach(procs.v.sorted { byMemory.v ? $0.memory > $1.memory : $0.cpu > $1.cpu }.prefix(8)) { p in
                HStack {
                    Text(p.name).font(.bulle(size: 12, weight: .medium)).lineLimit(1); Spacer(); Text(byMemory.v ? Fmt.bytes(p.memory) : "\(Int(p.cpu)) %").font(.bulle(size: 12)).monospacedDigit()
                    Button {
                        Machine.quit(p)
                    } label: {
                        Image(systemName: "xmark.circle")
                    }.buttonStyle(PressStyle()).accessibilityLabel("Quitter \(p.name)")
                }.padding(.horizontal, 10).frame(height: 32).tile(12)
            }
        }
        .onAppear { load(); Maintenance.lastBackup { backup.v = $0 } }
        .onReceive(tick) { _ in load() }
    }
    private func load() { Machine.processes { procs.v = $0 } }
    private func line(_ s: String, _ n: String, _ v: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: s).frame(width: 24)
            VStack(alignment: .leading, spacing: 1) {
                Text(n).font(.bulle(size: 11)).opacity(0.75); Text(v).font(.bulle(size: 13, weight: .semibold)).lineLimit(2)
            }; Spacer(minLength: 0)
        }.padding(9).tile(14)
    }
}

enum WatchDogs { private static var last = false
    static func minute() {
        guard opt("ctl.watch") else { return }; let w = Machine.watching(), on = w.camera || !w.mic.isEmpty
        if on, !last { Toast.show(w.camera ? "video.fill" : "mic.fill", w.mic.isEmpty ? "La caméra est allumée" : "Micro utilisé par \(w.mic.joined(separator: ", "))", seconds: 5) }; last = on
    }
}

var systemCommands: [Command] {
    CtlDef.order.dropFirst(5).compactMap { k in
        ["focus", "text", "capture", "desktop", "lock", "sleep", "restart", "shutdown", "calc", "search"].contains(k)
            ? nil
            : CtlDef.of(k).map { d in
                cmd(
                    [
                        "dark": "Mode sombre ou clair", "night": "Night Shift", "tone": "True Tone", "awake": "Garder le Mac éveillé…", "clean": "Bloquer le clavier pour le nettoyer",
                        "keys": "Lumière du clavier", "layout": "Changer de disposition de clavier", "airdrop": "Qui peut me voir sur AirDrop", "mirror": "Recopier l'écran vers un téléviseur",
                        "eject": "Éjecter tous les disques", "hidden": "Fichiers cachés du Finder", "icons": "Icônes du bureau", "finder": "Relancer le Finder", "dns": "Vider le cache DNS",
                        "disk": "Plus gros dossiers…", "updates": "Mises à jour de macOS en attente", "backup": "Lancer une sauvegarde Time Machine", "day": "Résumé de la journée"
                    ][k] ?? d.name, d.symbol, "systeme reglage", d.run)
            }
    }
        + ([(.wifi, "Wi-Fi"), (.bluetooth, "Bluetooth"), (.sound, "Son"), (.battery, "Batterie"), (.agenda, "Agenda"), (.timers, "Minuteurs"), (.windows, "Fenêtres"), (.system, "Système")]
        as [(ControlModel.Page, String)]).flatMap { p, n in
            [cmd("Page \(n)", "switch.2", "centre de controle") { ControlModel.open(p) }, cmd("Page \(n) dans sa fenêtre", "macwindow", "centre de controle detacher") { ControlModel.detach(p, n) }]
        }
}
