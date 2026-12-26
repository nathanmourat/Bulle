import AppKit
import AVFoundation
import CoreLocation
import GameController
import ImageCaptureCore
import IOBluetooth
import IOKit.hid
import IOKit.hidsystem
import SwiftUI

let bluetoothOptions = OptGroup(name: "Bluetooth et accessoires", symbol: "headphones", list: [
    tog("bt.panel", "Panneau de batterie quand des écouteurs se connectent", "", true),
    tog("bt.never", "Masquer les appareils pas utilisés depuis 3 mois"),
    tog("bt.wake", "Reconnecter après la veille", "Les appareils connectés avant la veille."),
    tog("bt.lid", "Déconnecter le casque à la mise en veille", "Fermer le capot met le Mac en veille."),
    tog("bt.lost", "Alerte quand un appareil se déconnecte"),
    tog("bt.place", "Retenir où un appareil a été vu", "Ta position est gardée sur ce Mac, dans les réglages de Bulle, et nulle part ailleurs."),
    rows("bt.night", "Couper le Bluetooth la nuit", "Une plage par ligne : 23:00-07:00."),
    rows("bt.apps", "Connecter un appareil au lancement d'une app", "App = appareil."),
    rows("bt.profiles", "Profil quand un appareil est présent", "Appareil = profil."),
    num("bt.mouse", "Vitesse du pointeur de la souris", "Indépendante du trackpad. 0 : laisser celle de macOS.", 0, 0...10, 0.5, "", then: { Pointer.speed() }),
    num("bt.pad", "Vitesse du pointeur du trackpad", "0 : laisser celle de macOS.", 0, 0...10, 0.5, "", then: { Pointer.speed() }),
    tog("bt.scroll", "Inverser la molette de la souris seulement", "Le trackpad garde son sens.", then: { Pointer.update() }),
    rows("bt.buttons", "Boutons de souris", "Numéro du bouton = action. Le bouton du milieu est le 3, les boutons de côté sont le 4 et le 5.", then: { Pointer.update() }),
    rows("bt.taps", "Gestes du trackpad", "Nombre de doigts (3, 4 ou 5) = action, pour une tape brève. Passe par une voie non documentée de macOS.", then: { Trackpad.update() }),
    rows("bt.keys", "Touches d'un clavier externe", "Touche = touche, par exemple « Verr. maj = Échap ». Le clavier du Mac ne change pas.", then: { Keyboards.apply() }),
    rows("bt.layouts", "Disposition selon le clavier branché", "Nom du clavier = disposition."),
    tog("usb.slow", "Alerte si un disque est sur un port USB lent"),
    tog("usb.sleep", "Éjecter les disques avant la veille"),
    tog("usb.dock", "Montrer les disques externes dans le dock", then: { DockModel.each { $0.refresh() } }),
    rows("usb.backup", "Sauvegarder au branchement de ces disques", "Un nom de disque par ligne."),
    tog("usb.photos", "Proposer l'import des photos au branchement"),
    rows("pad.buttons", "Boutons de manette", "Bouton = action. A, B, X, Y, L1, R1, Menu.", then: { Pads.shared.update() }),
    tog("cam.before", "Proposer l'aperçu de la caméra avant une visio", "Dans les 5 minutes avant un événement qui a un lien de visio."),
])

/// Réglages gardés pour chaque appareil : nom, icône, dernière connexion, lieu.
struct BTInfo: Codable, Equatable { var id = "", name = "", symbol = "", hidden = false, order = 0, seen = 0.0, lat = 0.0, lon = 0.0 }
final class BTBook: Stored<BTInfo> {
    static let shared = BTBook("appareils", like: BTInfo())
    subscript(_ id: String) -> BTInfo {
        get { list.first { $0.id == id } ?? BTInfo(id: id) }
        set { if let i = list.firstIndex(where: { $0.id == id }) { list[i] = newValue } else { list.append(newValue) } }
    }
    func dress(_ l: [BTDevice]) -> [BTDevice] {
        let old = Date().timeIntervalSince1970 - 90 * 86400
        return l.map { d in let i = self[d.id]; return BTDevice(id: d.id, name: i.name.isEmpty ? d.name : i.name, symbol: i.symbol.isEmpty ? d.symbol : i.symbol, connected: d.connected, battery: d.battery) }
            .filter { d in let i = self[d.id]; return d.connected || !i.hidden && !(opt("bt.never") && i.seen > 0 && i.seen < old) }
            .enumerated().sorted { a, b in let x = self[a.element.id].order, y = self[b.element.id].order; return x != y ? x < y : a.offset < b.offset }.map(\.element)
    }
    func move(_ id: String, _ by: Int, in l: [BTDevice]) {
        var ids = l.map(\.id); guard let i = ids.firstIndex(of: id), ids.indices.contains(i + by) else { return }
        ids.swapAt(i, i + by)
        for (n, x) in ids.enumerated() { self[x].order = n + 1 }
        for x in list where !ids.contains(x.id) { self[x.id].order = 1000 }
    }
}

enum BTMore {
    static func raw(_ id: String) -> IOBluetoothDevice? { IOBluetoothDevice(addressString: id.replacingOccurrences(of: ":", with: "-")) }
    static func named(_ n: String) -> BTDevice? { let q = LauncherModel.fold(n); return Bluetooth.shared.devices.first { LauncherModel.fold($0.name) == q } ?? Bluetooth.shared.devices.first { LauncherModel.fold($0.name).contains(q) } }
    static func connect(_ d: BTDevice, _ on: Bool = true) { if d.connected != on { Bluetooth.shared.toggle(d.id) } }

    static func menu(_ d: BTDevice) {
        let m = Pop(), b = BTBook.shared
        m.add(d.connected ? "Déconnecter" : "Connecter", symbol: "link") { Bluetooth.shared.toggle(d.id) }
        m.add("Détails…", symbol: "info.circle") { details(d) }
        if d.connected, d.symbol.contains("airpods") || d.symbol == "headphones" {
            m.sub("Réduction de bruit") { s in
                let l = Listening.modes(); if l.isEmpty { s.add("Non proposée par cet appareil", enabled: false) {} }; for x in l { s.add(x.name, x.on) { Listening.set(x.key) } }
            }
        }
        m.line()
        m.add("Renommer dans Bulle…", symbol: "pencil") { if let n = Ask.text("Nom de l'appareil", "Ce nom s'affiche dans Bulle. Vide : nom d'origine.", b[d.id].name) { b[d.id].name = n; Bluetooth.shared.refresh() } }
        m.sub("Icône") { s in
            for (n, k) in [
                ("D'origine", ""), ("Casque", "headphones"), ("AirPods", "airpods"), ("Enceinte", "hifispeaker.fill"), ("Souris", "computermouse.fill"), ("Clavier", "keyboard.fill"),
                ("Manette", "gamecontroller.fill"), ("Voiture", "car.fill"), ("Télévision", "tv.fill"), ("Montre", "applewatch")
            ] {
                s.add(n, b[d.id].symbol == k, symbol: k.isEmpty ? nil : k) {
                    b[d.id].symbol = k; Bluetooth.shared.refresh()
                }
            }
        }
        m.add("Monter", symbol: "arrow.up") { b.move(d.id, -1, in: Bluetooth.shared.devices); Bluetooth.shared.refresh() }
        m.add("Descendre", symbol: "arrow.down") { b.move(d.id, 1, in: Bluetooth.shared.devices); Bluetooth.shared.refresh() }
        m.add("Masquer dans Bulle", symbol: "eye.slash") { b[d.id].hidden = true; Bluetooth.shared.refresh() }
        if b.list.contains(where: \.hidden) { m.add("Montrer les appareils masqués", symbol: "eye") { for x in b.list where x.hidden { b[x.id].hidden = false }; Bluetooth.shared.refresh() } }
        m.line()
        m.add("Oublier l'appareil…", symbol: "trash") { forget(d) }
        m.popUp()
    }
    static func forget(_ d: BTDevice) {
        guard AskMore.confirm("Oublier « \(d.name) » ?", "Il faudra le jumeler de nouveau pour s'en servir.", ok: "Oublier", danger: true) else { return }
        let s = NSSelectorFromString("remove")
        if let r = raw(d.id), r.responds(to: s) { r.perform(s); Toast.show("trash", "« \(d.name) » oublié", seconds: 3) } else { Run.settings("com.apple.BluetoothSettings") }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { Bluetooth.shared.refresh() }
    }
    static func quality(_ rssi: Int) -> String { rssi == 0 || rssi == 127 ? "inconnue" : (rssi > -55 ? "excellente" : rssi > -67 ? "bonne" : rssi > -78 ? "moyenne" : "faible") + " (\(rssi) dBm)" }
    static func details(_ d: BTDevice) {
        let i = BTBook.shared[d.id], r = raw(d.id)
        var l = [d.connected ? "Connecté" : "Déconnecté", "Batterie : \(d.battery ?? "non communiquée")"]
        if d.connected { l.append("Liaison : " + quality(Int(r?.rawRSSI() ?? 127))) }
        if let o = Sound.shared.outputs.first(where: { $0.bluetooth && LauncherModel.fold($0.name) == LauncherModel.fold(r?.name ?? d.name) }) {
            let hz = CA.get(o.id, kAudioDevicePropertyNominalSampleRate, kAudioObjectPropertyScopeGlobal, Double(0)) ?? 0
            l.append("Son : \(Fmt.n(hz / 1000, 3)) kHz, " + (hz >= 44100 ? "mode musique" : "mode appel, qualité réduite tant que son micro sert")); l.append("macOS ne donne pas le nom du codec aux apps.")
        }
        if i.seen > 0 { l.append("Dernière connexion : " + Date(timeIntervalSince1970: i.seen).formatted(date: .long, time: .shortened)) }
        if i.lat != 0 { l.append("Vu près de : \(i.lat), \(i.lon)") }
        ToolText.show(d.name, l.joined(separator: "\n"), size: CGSize(width: 420, height: 260))
        if i.lat != 0 { Toast.show("mappin", "Dernier endroit connu", seconds: 6, button: "Ouvrir dans Plans") { if let u = URL(string: "maps://?ll=\(i.lat),\(i.lon)&q=\(i.lat),\(i.lon)") { NSWorkspace.shared.open(u) } } }
    }

    // MARK: Suivi des connexions

    private static var known: Set<String>?, asleep: [String] = [], cut = false
    static func changed(_ l: [BTDevice]) {
        let on = Set(l.filter(\.connected).map(\.id)), before = known
        known = on
        for id in on { if Date().timeIntervalSince1970 - BTBook.shared[id].seen > 600 { BTBook.shared[id].seen = Date().timeIntervalSince1970 } }
        guard let before else { return }
        for d in l where on.contains(d.id) && !before.contains(d.id) {
            BTBook.shared[d.id].seen = Date().timeIntervalSince1970
            if opt("bt.place"), let p = Place.last { BTBook.shared[d.id].lat = p.latitude; BTBook.shared[d.id].lon = p.longitude }
            if let p = optPairs("bt.profiles").first(where: { LauncherModel.fold($0.0) == LauncherModel.fold(d.name) })?.1 { Deed.run("profil:" + p) }
            if opt("bt.panel"), d.symbol.contains("airpods") || d.symbol == "headphones" { DispatchQueue.main.asyncAfter(deadline: .now() + 3) { AirPanel.toast(d.id) } }
            MusicPlus.headphones(d, true)
        }
        for d in l where before.contains(d.id) && !on.contains(d.id) {
            if opt("bt.lost"), asleep.isEmpty { Toast.show(d.symbol, "\(d.name) s'est déconnecté", seconds: 5) }
            MusicPlus.headphones(d, false)
        }
    }
    static func willSleep() {
        asleep = opt("bt.wake") ? Bluetooth.shared.devices.filter(\.connected).map(\.id) : []
        if opt("bt.lid") { for d in Bluetooth.shared.devices where d.connected && (d.symbol.contains("airpods") || d.symbol == "headphones") { _ = raw(d.id)?.closeConnection() } }
        if opt("usb.sleep") { Maintenance.eject() }
    }
    static func didWake() {
        let l = asleep; asleep = []
        guard !l.isEmpty else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) { for id in l where raw(id)?.isConnected() == false { Bluetooth.shared.toggle(id) } }
    }
    static func minute() {
        let l = optL("bt.night")
        if !l.isEmpty {
            let night = Hours.now(l)
            if night != cut {
                cut = night; if Status.shared.bluetooth == night { Status.shared.toggleBluetooth(); Toast.show("moon.zzz", night ? "Bluetooth coupé pour la nuit" : "Bluetooth rallumé", seconds: 4) }
            }
        }
        if opt("cam.before"), let n = Agenda.shared.next, n.link != nil, (0..<300).contains(n.start.timeIntervalSinceNow), Camera.offered != n.title {
            Camera.offered = n.title; Toast.show("video", "« \(n.title) » va commencer", seconds: 12, button: "Voir ma caméra") { Camera.show() }
        }
    }
    enum Place {
        static var last: CLLocationCoordinate2D? {
            guard let c = Net.shared.place else { return nil }; return CLLocationCoordinate2D(latitude: (c.latitude * 1000).rounded() / 1000, longitude: (c.longitude * 1000).rounded() / 1000)
        }
    }
}

/// Réduction de bruit, par des fonctions non documentées d'IOBluetooth. Rien ne s'affiche si elles changent ou si l'écouteur n'en a pas.
enum Listening {
    static let names = ["1": "Normal", "2": "Réduction de bruit", "3": "Transparence"]
    private static func yes(_ d: IOBluetoothDevice, _ k: String) -> Bool { d.responds(to: NSSelectorFromString(k)) && d.value(forKey: k) as? Bool == true }
    private static var device: IOBluetoothDevice? {
        Bluetooth.shared.devices.lazy.filter(\.connected).compactMap { BTMore.raw($0.id) }.first { $0.responds(to: NSSelectorFromString("setListeningMode:")) && (yes($0, "isANCSupported") || yes($0, "isTransparencySupported")) }
    }
    #if DEBUG
    static func raw(_ id: String) -> String {
        guard let d = BTMore.raw(id) else { return "appareil introuvable" }
        return ["isANCSupported", "isTransparencySupported", "listeningMode"].map { k in "\(k) = " + (d.responds(to: NSSelectorFromString(k)) ? "\(d.value(forKey: k) ?? "nil")" : "absent") }.joined(separator: ", ")
    }
    #endif
    static func modes() -> [(key: String, name: String, on: Bool)] {
        guard let d = device else { return [] }
        let now = d.responds(to: NSSelectorFromString("listeningMode")) ? "\(d.value(forKey: "listeningMode") ?? "")" : ""
        return ["1", yes(d, "isANCSupported") ? "2" : nil, yes(d, "isTransparencySupported") ? "3" : nil].compactMap { $0 }.map { ($0, names[$0] ?? $0, $0 == now) }
    }
    static func set(_ k: String) {
        let s = NSSelectorFromString("setListeningMode:")
        guard let d = device, let n = UInt8(k), let i = d.method(for: s) else { return }
        unsafeBitCast(i, to: (@convention(c) (NSObject, Selector, UInt8) -> Void).self)(d, s, n)
        Toast.show("ear", names[k] ?? k, seconds: 2)
    }
    static func next() { let l = modes(); guard !l.isEmpty else { Toast.show("ear", "Aucun écouteur avec réduction de bruit"); return }; set(l[((l.firstIndex { $0.on } ?? -1) + 1) % l.count].key) }
}

struct AirPanel: View {
    let d: BTDevice
    /// « G 80 % · D 75 % · boîtier 40 % » en trois anneaux.
    static func parts(_ s: String) -> [(String, Int)] {
        s.components(separatedBy: " · ").compactMap { p in
            p.firstMatch(of: /^(.*?)(\d{1,3}) %/).flatMap { m in Int(m.2).map { (["G ": "Gauche", "D ": "Droite", "boîtier ": "Boîtier"][String(m.1)] ?? "Batterie", $0) } }
        }
    }
    static func toast(_ id: String) { if let d = Bluetooth.shared.devices.first(where: { $0.id == id }), let b = d.battery { Toast.show(d.symbol, "\(d.name) · \(b)", level: d.levels.min().map { Float($0) / 100 }, seconds: 5) } }
    var body: some View {
        HStack(spacing: 18) {
            ForEach(Self.parts(d.battery ?? ""), id: \.0) { n, v in
                VStack(spacing: 5) {
                    ZStack {
                        Circle().stroke(Look.ink.opacity(0.18), lineWidth: 5)
                        Circle().trim(from: 0, to: CGFloat(v) / 100).stroke(v <= 20 ? Color.bad : .good, style: .init(lineWidth: 5, lineCap: .round)).rotationEffect(.degrees(-90))
                        Text("\(v)").font(.bulle(size: 14, weight: .bold)).monospacedDigit()
                    }.frame(width: 52, height: 52)
                    Text(n).font(.bulle(size: 10.5)).opacity(0.8)
                }.accessibilityElement().accessibilityLabel("\(n), \(v) %")
            }
        }.frame(maxWidth: .infinity).padding(10).tile(16)
    }
}

// MARK: - Jumelage

final class Pairing: NSObject, ObservableObject, IOBluetoothDeviceInquiryDelegate, IOBluetoothDevicePairDelegate {
    static let shared = Pairing()
    @Published var found: [(id: String, name: String)] = []
    @Published var state = ""
    private var inquiry: IOBluetoothDeviceInquiry?, pair: IOBluetoothDevicePair?
    func start() {
        found = []; state = "Mets l'appareil en mode jumelage. Recherche…"
        inquiry?.stop(); inquiry = IOBluetoothDeviceInquiry(delegate: self); inquiry?.updateNewDeviceNames = true; inquiry?.inquiryLength = 20
        if inquiry?.start() != kIOReturnSuccess { state = "Recherche impossible : vérifie que le Bluetooth est allumé" }
        ToolWindow.show("Jumeler un appareil", CGSize(width: 420, height: 360), onClose: { self.inquiry?.stop() }) { PairView() }
    }
    func deviceInquiryDeviceFound(_ sender: IOBluetoothDeviceInquiry!, device: IOBluetoothDevice!) { list() }
    func deviceInquiryDeviceNameUpdated(_ sender: IOBluetoothDeviceInquiry!, device: IOBluetoothDevice!, devicesRemaining: UInt32) { list() }
    func deviceInquiryComplete(_ sender: IOBluetoothDeviceInquiry!, error: IOReturn, aborted: Bool) { state = found.isEmpty ? "Rien trouvé." : "Recherche terminée." }
    private func list() { found = ((inquiry?.foundDevices() as? [IOBluetoothDevice]) ?? []).filter { !$0.isPaired() }.map { ($0.addressString ?? "", $0.name ?? $0.addressString ?? "Appareil") } }
    func join(_ id: String) {
        inquiry?.stop()
        guard let d = IOBluetoothDevice(addressString: id) else { return }
        pair = IOBluetoothDevicePair(device: d); pair?.delegate = self
        state = pair?.start() == kIOReturnSuccess ? "Jumelage avec \(d.name ?? id)…" : "Jumelage refusé"
    }
    func devicePairingUserConfirmationRequest(_ sender: Any!, numericValue: BluetoothNumericValue) {
        pair?.replyUserConfirmation(AskMore.confirm("Le même code s'affiche sur l'appareil ?", String(format: "%06d", numericValue), ok: "Oui", danger: false))
    }
    func devicePairingUserPasskeyNotification(_ sender: Any!, passkey: BluetoothPasskey) { state = "Tape \(String(format: "%06d", passkey)) sur l'appareil, puis Entrée" }
    func devicePairingFinished(_ sender: Any!, error: IOReturn) { state = error == kIOReturnSuccess ? "Appareil jumelé" : "Le jumelage a échoué"; Bluetooth.shared.refresh() }
}
private struct PairView: View {
    @ObservedObject private var p = Pairing.shared
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(p.state)
            List(p.found, id: \.id) { d in
                HStack {
                    Text(d.name); Spacer(); Button("Jumeler") { p.join(d.id) }
                }
            }.scrollContentBackground(.hidden)
            HStack {
                Button("Relancer") { p.start() }; Button("Réglages de macOS") { Run.settings("com.apple.BluetoothSettings") }; Spacer()
            }; Text("Les appareils à basse énergie (certaines souris, balises) n'apparaissent que dans les réglages de macOS.").font(.caption).foregroundStyle(.secondary)
        }
    }
}

// MARK: - Souris, trackpad, claviers

enum Pointer {
    private static var tap: CFMachPort?, buttons: [Int64: String] = [:], flip = false
    /// Une seule écoute, posée seulement si un réglage en a besoin.
    static func update() {
        buttons = Dictionary(optPairs("bt.buttons").compactMap { k, v in Int64(k).flatMap { $0 >= 3 ? ($0 - 1, v) : nil } }, uniquingKeysWith: { $1 })
        flip = opt("bt.scroll")
        if let t = tap { CGEvent.tapEnable(tap: t, enable: false); CFMachPortInvalidate(t); tap = nil }
        guard flip || !buttons.isEmpty, AXIsProcessTrusted() else { return }
        var mask: CGEventMask = 0
        if flip { mask |= 1 << CGEventType.scrollWheel.rawValue }
        if !buttons.isEmpty { mask |= 1 << CGEventType.otherMouseDown.rawValue | 1 << CGEventType.otherMouseUp.rawValue }
        tap = CGEvent.tapCreate(tap: .cghidEventTap, place: .headInsertEventTap, options: .defaultTap, eventsOfInterest: mask, callback: { _, type, e, _ in Pointer.handle(type, e) }, userInfo: nil)
        if let t = tap { CFRunLoopAddSource(CFRunLoopGetMain(), CFMachPortCreateRunLoopSource(nil, t, 0), .commonModes) }
    }
    private static func handle(_ type: CGEventType, _ e: CGEvent) -> Unmanaged<CGEvent>? {
        switch type {
        case .tapDisabledByTimeout, .tapDisabledByUserInput: if let t = tap { CGEvent.tapEnable(tap: t, enable: true) }
        case .scrollWheel: if flip, e.getIntegerValueField(.scrollWheelEventIsContinuous) == 0 { invert(e) }
        case .otherMouseDown: if let d = buttons[e.getIntegerValueField(.mouseEventButtonNumber)] { DispatchQueue.main.async { Deed.run(d) }; return nil }
        case .otherMouseUp: if buttons[e.getIntegerValueField(.mouseEventButtonNumber)] != nil { return nil }
        default: break
        }
        return Unmanaged.passUnretained(e)
    }
    static func invert(_ e: CGEvent) {
        for f in [CGEventField.scrollWheelEventDeltaAxis1, .scrollWheelEventDeltaAxis2] { e.setIntegerValueField(f, value: -e.getIntegerValueField(f)) }
        for f in [CGEventField.scrollWheelEventFixedPtDeltaAxis1, .scrollWheelEventFixedPtDeltaAxis2] { e.setDoubleValueField(f, value: -e.getDoubleValueField(f)) }
        for f in [CGEventField.scrollWheelEventPointDeltaAxis1, .scrollWheelEventPointDeltaAxis2] { e.setIntegerValueField(f, value: -e.getIntegerValueField(f)) }
    }
    static func speed() {
        for (id, key) in [("bt.mouse", "HIDMouseAcceleration"), ("bt.pad", "HIDTrackpadAcceleration")] where optN(id) > 0 {
            Shell.run("/usr/bin/hidutil", ["property", "--set", "{\"\(key)\":\(Int(optN(id) * 65536))}"]) { _ in }
        }
    }
}

/// Tape brève à trois, quatre ou cinq doigts, lue par une bibliothèque non documentée.
enum Trackpad {
    private static var deeds: [Int: String] = [:], device: UnsafeMutableRawPointer?, start: Double?, most = 0, from = CGPoint.zero, moved = 0.0
    private typealias Frame = @convention(c) (UnsafeMutableRawPointer?, UnsafeMutableRawPointer?, Int32, Double, Int32) -> Int32
    private static let lib = dlopen("/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport", RTLD_LAZY)
    private static func f<T>(_ n: String, _ t: T.Type) -> T? { dlsym(lib, n).map { unsafeBitCast($0, to: t) } }
    private static let frame: Frame = { _, data, n, time, _ in if let k = Trackpad.touch(data, Int(n), time), let d = Trackpad.deeds[k] { DispatchQueue.main.async { Deed.run(d) } }; return 0 }
    static func update() {
        deeds = Dictionary(optPairs("bt.taps").compactMap { k, v in Int(k.prefix(1)).map { ($0, v) } }, uniquingKeysWith: { $1 })
        if deeds.isEmpty { if let d = device { _ = f("MTDeviceStop", (@convention(c) (UnsafeMutableRawPointer) -> Int32).self)?(d); device = nil }; return }
        guard device == nil, let d = f("MTDeviceCreateDefault", (@convention(c) () -> UnsafeMutableRawPointer?).self)?() else { return }
        f("MTRegisterContactFrameCallback", (@convention(c) (UnsafeMutableRawPointer, Frame) -> Void).self)?(d, frame)
        _ = f("MTDeviceStart", (@convention(c) (UnsafeMutableRawPointer, Int32) -> Int32).self)?(d, 0)
        device = d
    }
    /// Chaque doigt occupe 96 octets ; sa position (0 à 1) commence à l'octet 32.
    /// Rend le nombre de doigts quand une tape brève et immobile se termine.
    static func touch(_ data: UnsafeMutableRawPointer?, _ n: Int, _ t: Double) -> Int? {
        if n == 0 {
            defer { start = nil; most = 0; moved = 0 }
            return start.map { t - $0 < 0.25 && moved < 0.03 } == true ? most : nil
        }
        guard let data else { return nil }
        let p = CGPoint(x: Double(data.load(fromByteOffset: 32, as: Float.self)), y: Double(data.load(fromByteOffset: 36, as: Float.self)))
        if start == nil { start = t; from = p }
        if n > most { most = n; from = p } else if n == most { moved = max(moved, hypot(p.x - from.x, p.y - from.y)) }
        return nil
    }
    /// La bibliothèque répond et ce Mac a un trackpad.
    static var ready: Bool {
        ["MTRegisterContactFrameCallback", "MTDeviceStart", "MTDeviceStop"].allSatisfy { (n: String) in dlsym(lib, n) != nil }
            && f("MTDeviceCreateDefault", (@convention(c) () -> UnsafeMutableRawPointer?).self)?() != nil
    }
}

enum Keyboards {
    struct Board: Equatable { let name: String; let vendor, product: Int }
    private static var manager: IOHIDManager?
    private(set) static var boards: [Board] = []
    static let codes: [String: Int] = [
        "verr. maj": 0x39, "echap": 0x29, "tab": 0x2B, "retour": 0x28, "entree": 0x28, "effacer": 0x2A, "supprimer": 0x4C, "espace": 0x2C, "ctrl": 0xE0, "controle": 0xE0, "maj": 0xE1, "option": 0xE2,
        "alt": 0xE2, "cmd": 0xE3, "commande": 0xE3, "windows": 0xE3, "ctrl droite": 0xE4, "maj droite": 0xE5, "option droite": 0xE6, "alt gr": 0xE6, "cmd droite": 0xE7, "impr. ecran": 0x46,
        "arret defil": 0x47, "pause": 0x48, "inser": 0x49, "origine": 0x4A, "fin": 0x4D, "page haut": 0x4B, "page bas": 0x4E, "menu": 0x65
    ]
    static func code(_ s: String) -> Int? {
        let k = LauncherModel.fold(s).trimmingCharacters(in: .whitespaces); if let c = codes[k] { return c }
        if let n = k.wholeMatch(of: /f(\d{1,2})/).flatMap({ Int($0.1) }), n >= 1 { return n <= 12 ? 0x39 + n : n <= 20 ? 0x68 + n - 13 : nil }; return nil
    }
    static func mapping(_ l: [(String, String)]) -> String {
        "{\"UserKeyMapping\":[" + l.compactMap { a, b in code(a).flatMap { x in code(b).map { "{\"HIDKeyboardModifierMappingSrc\":\(0x700000000 + x),\"HIDKeyboardModifierMappingDst\":\(0x700000000 + $0)}" } } }.joined(separator: ",") + "]}"
    }
    static func start() {
        guard manager == nil, !optPairs("bt.keys").isEmpty || !optPairs("bt.layouts").isEmpty else { return }
        let m = IOHIDManagerCreate(kCFAllocatorDefault, 0); manager = m
        IOHIDManagerSetDeviceMatching(m, [kIOHIDDeviceUsagePageKey: kHIDPage_GenericDesktop, kIOHIDDeviceUsageKey: kHIDUsage_GD_Keyboard] as CFDictionary)
        IOHIDManagerRegisterDeviceMatchingCallback(m, { _, _, _, d in
            func p(_ k: String) -> Any? { IOHIDDeviceGetProperty(d, k as CFString) }
            guard (p("Built-In") as? Bool) != true, let v = p(kIOHIDVendorIDKey) as? Int, let i = p(kIOHIDProductIDKey) as? Int else { return }
            let b = Board(name: p(kIOHIDProductKey) as? String ?? "Clavier", vendor: v, product: i)
            guard !Keyboards.boards.contains(b) else { return }
            Keyboards.boards.append(b); Keyboards.apply(b)
            if let l = optPairs("bt.layouts").first(where: { LauncherModel.fold(b.name).contains(LauncherModel.fold($0.0)) }) { Maintenance.layout(l.1); Toast.show("keyboard", "\(b.name) : disposition \(l.1)", seconds: 3) }
        }, nil)
        IOHIDManagerRegisterDeviceRemovalCallback(m, { _, _, _, d in let i = IOHIDDeviceGetProperty(d, kIOHIDProductIDKey as CFString) as? Int; Keyboards.boards.removeAll { $0.product == i } }, nil)
        IOHIDManagerScheduleWithRunLoop(m, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
    }
    static func apply() { start(); boards.forEach(apply) }
    /// Dure jusqu'au redémarrage ; Bulle le repose à chaque branchement.
    private static func apply(_ b: Board) { Shell.run("/usr/bin/hidutil", ["property", "--matching", "{\"VendorID\":\(b.vendor),\"ProductID\":\(b.product)}", "--set", mapping(optPairs("bt.keys"))]) { _ in } }
}

// MARK: - USB et disques

enum USB {
    struct Item: Identifiable, Equatable { let id: UInt64; let name, maker: String; let speed: Int; let version: Int; let disk, camera: Bool
        /// Un appareil USB 3 branché sur une liaison USB 2 s'annonce en version 2.10.
        var slow: Bool { disk && version >= 0x210 && speed <= 480 }
        var label: String { speed >= 1000 ? Fmt.n(Double(speed) / 1000, 2) + " Gbit/s" : speed > 0 ? "\(speed) Mbit/s" : "vitesse inconnue" } }
    static func list() -> [Item] {
        var it: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOUSBHostDevice"), &it) == KERN_SUCCESS else { return [] }
        defer { IOObjectRelease(it) }
        var out: [Item] = []
        while case let s = IOIteratorNext(it), s != 0 {
            defer { IOObjectRelease(s) }
            func p(_ k: String) -> Any? { IORegistryEntryCreateCFProperty(s, k as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() }
            var id: UInt64 = 0; IORegistryEntryGetRegistryEntryID(s, &id)
            var kids: Set<Int> = [], ki: io_iterator_t = 0
            if IORegistryEntryCreateIterator(s, kIOServicePlane, IOOptionBits(kIORegistryIterateRecursively), &ki) == KERN_SUCCESS {
                while case let c = IOIteratorNext(ki), c != 0 {
                    if let n = IORegistryEntryCreateCFProperty(c, "bInterfaceClass" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? Int { kids.insert(n) }; IOObjectRelease(c)
                }; IOObjectRelease(ki)
            }
            let bps = (p("UsbLinkSpeed") as? NSNumber)?.doubleValue ?? 0, code = p("Device Speed") as? Int ?? p("USBSpeed") as? Int ?? -1
            out.append(
                Item(
                    id: id, name: (p("USB Product Name") as? String ?? p("kUSBProductString") as? String ?? "Appareil USB").trimmingCharacters(in: .whitespaces),
                    maker: p("USB Vendor Name") as? String ?? "", speed: bps > 0 ? Int(bps / 1e6) : [0: 1, 1: 12, 2: 480, 3: 5000, 4: 10000, 5: 20000][code] ?? 0, version: p("bcdUSB") as? Int ?? 0,
                    disk: kids.contains(8), camera: kids.contains(6)))
        }
        return out
    }
    static func show() {
        let l = list()
        ToolWindow.show("Appareils USB", CGSize(width: 440, height: 380)) { VStack(alignment: .leading) {
            if l.isEmpty { Text("Aucun appareil USB branché.") }
                List(l) { d in
                    HStack {
                        Image(systemName: d.disk ? "externaldrive" : d.camera ? "camera" : "cable.connector")
                        VStack(alignment: .leading) {
                            Text(d.name); Text([d.maker, d.label].filter { !$0.isEmpty }.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary)
                        }; Spacer(); if d.slow { Label("Port lent", systemImage: "tortoise").foregroundStyle(.orange) }
                    }
                }.scrollContentBackground(.hidden)
        } }
    }
    static func mounted(_ u: URL) {
        let n = u.lastPathComponent
        if opt("usb.dock") { DockModel.each { $0.refresh() } }
        if optL("usb.backup").contains(where: { LauncherModel.fold($0) == LauncherModel.fold(n) }) { Maintenance.backup() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
            if opt("usb.slow"), let d = list().first(where: \.slow) { Toast.show("tortoise", "\(d.name) est limité à \(d.label) : essaie un autre port ou un autre câble", seconds: 9) }
            if opt("usb.photos"), FileManager.default.fileExists(atPath: u.path + "/DCIM") { offer(n) }
        }
    }
    private static var cameras: Set<UInt64> = []
    static func minute() { guard opt("usb.photos") else { return }; let l = list().filter(\.camera), new = l.filter { !cameras.contains($0.id) }; cameras = Set(l.map(\.id)); if let d = new.first { offer(d.name) } }
    private static func offer(_ n: String) { Toast.show("photo.on.rectangle", "« \(n) » contient des photos", seconds: 10, button: "Importer") { NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Image Capture.app")) } }
    static func free(_ path: String) -> String? {
        guard path.hasPrefix("/Volumes/"), let v = try? URL(fileURLWithPath: path).resourceValues(forKeys: [.volumeAvailableCapacityKey, .volumeTotalCapacityKey]), let a = v.volumeAvailableCapacity,
            let t = v.volumeTotalCapacity, t > 0
        else { return nil }; return "\(Fmt.bytes(Double(a))) libres sur \(Fmt.bytes(Double(t)))"
    }
}

// MARK: - Manette, imprimante, scanner, caméra

final class Pads {
    static let shared = Pads()
    private var token: NSObjectProtocol?
    static let names = ["a": GCInputButtonA, "b": GCInputButtonB, "x": GCInputButtonX, "y": GCInputButtonY, "l1": GCInputLeftShoulder, "r1": GCInputRightShoulder, "menu": GCInputButtonMenu]
    func update() {
        let map = optPairs("pad.buttons"); guard !map.isEmpty || token != nil else { return }
        GCController.shouldMonitorBackgroundEvents = !map.isEmpty
        if token == nil { token = NotificationCenter.default.addObserver(forName: .GCControllerDidConnect, object: nil, queue: .main) { [weak self] _ in self?.update() } }
        for c in GCController.controllers() {
            for (n, k) in Self.names {
                let d = map.first { LauncherModel.fold($0.0) == n }?.1; c.physicalInputProfile.buttons[k]?.pressedChangedHandler = d.map { d in { _, _, on in if on { Deed.run(d) } } }
            }
        }
    }
    static func show() { GCController.startWirelessControllerDiscovery {}; ToolWindow.show("Manette", CGSize(width: 420, height: 320), onClose: { GCController.stopWirelessControllerDiscovery() }) { PadView() } }
}
private struct PadView: View {
    private let tick = Timer.publish(every: 0.1, on: .main, in: .common).autoconnect()
    @StateObject private var n = Box(0)
    var body: some View {
        let l = GCController.controllers()
        VStack(alignment: .leading, spacing: 10) {
            if l.isEmpty { Text("Aucune manette. Branche-la ou jumelle-la, puis appuie sur un bouton.") }
            ForEach(l, id: \.self) { c in
                Text(c.vendorName ?? "Manette").font(.headline)
                if let b = c.battery { Text("Batterie : \(Int(b.batteryLevel * 100)) %" + (b.batteryState == .charging ? ", en charge" : "")) }
                Text("Appuyés : " + (c.physicalInputProfile.buttons.filter { $0.value.isPressed }.map { $0.value.localizedName ?? $0.key }.sorted().joined(separator: ", ").nilIfEmpty ?? "aucun")).monospacedDigit()
            }
        }.frame(maxWidth: .infinity, alignment: .leading).onReceive(tick) { _ in n.v += 1 }
    }
}

enum Printers {
    static func parseInk(_ s: String) -> [(String, Int)] {
        func v(_ k: String) -> [String] { s.firstMatch(of: try! Regex("\(k) \\([^)]*\\) = (.+)"))?[1].substring.map { $0.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) } } ?? [] }
        return zip(v("marker-names"), v("marker-levels")).compactMap { n, l in Int(l).flatMap { $0 >= 0 ? (n, $0) : nil } }
    }
    static func show() {
        Shell.run("/bin/sh", ["-c", "/usr/bin/lpstat -e; echo ---; /usr/bin/lpstat -o; true"], timeout: 15) { d in
            let p = String(decoding: d ?? Data(), as: UTF8.self).components(separatedBy: "---\n"), names = p[0].rows, jobs = (p[safe: 1] ?? "").rows, ink = Box<[String: [(String, Int)]]>([:])
            for n in names where NetTools.valid(n) || n.wholeMatch(of: /[\w.-]+/) != nil {
                Shell.run("/usr/bin/ipptool", ["-tv", "ipp://localhost/printers/" + n, "/usr/share/cups/ipptool/get-printer-attributes.test"], timeout: 15) {
                    ink.v[n] = parseInk(String(decoding: $0 ?? Data(), as: UTF8.self))
                }
            }
            ToolWindow.show("Imprimantes", CGSize(width: 460, height: 380)) { PrinterView(names: names, jobs: jobs, ink: ink) }
        }
    }
    private struct PrinterView: View {
        let names, jobs: [String]; @ObservedObject var ink: Box<[String: [(String, Int)]]>
        var body: some View { ScrollView { VStack(alignment: .leading, spacing: 10) {
            if names.isEmpty { Text("Aucune imprimante réglée sur ce Mac.") }
                    ForEach(names, id: \.self) { n in
                        Text(n.replacingOccurrences(of: "_", with: " ")).font(.headline)
                        if let l = ink.v[n] {
                            if l.isEmpty { Text("Niveau d'encre non communiqué").foregroundStyle(.secondary) }
                            ForEach(l, id: \.0) { x in
                                HStack {
                                    Text(x.0).frame(width: 150, alignment: .leading); ProgressView(value: Double(min(x.1, 100)), total: 100); Text("\(x.1) %").monospacedDigit()
                                }
                            }
                        }
                    }
            Text("File d'attente").font(.headline); if jobs.isEmpty { Text("Vide").foregroundStyle(.secondary) }
            ForEach(jobs, id: \.self) { j in HStack { Text(j).lineLimit(1).font(.callout); Spacer(); Button("Annuler") { if let id = j.split(separator: " ").first { Shell.run("/usr/bin/cancel", [String(id)]) { _ in Printers.show() } } } } }
        }.frame(maxWidth: .infinity, alignment: .leading) } }
    }
}

/// Numérise vers un dossier choisi avec le premier scanner trouvé.
final class Scanner2: NSObject, ICDeviceBrowserDelegate, ICScannerDeviceDelegate {
    static let shared = Scanner2()
    private let browser = ICDeviceBrowser(); private var device: ICScannerDevice?, folder: URL?
    func start() {
        guard let f = AskMore.folder("Où ranger la numérisation ?") else { return }
        folder = f; browser.delegate = self
        browser.browsedDeviceTypeMask = ICDeviceTypeMask(rawValue: ICDeviceTypeMask.scanner.rawValue | ICDeviceLocationTypeMask.local.rawValue | ICDeviceLocationTypeMask.bonjour.rawValue | ICDeviceLocationTypeMask.shared.rawValue)!
        browser.start(); Toast.show("scanner", "Recherche d'un scanner…", seconds: 20)
        DispatchQueue.main.asyncAfter(deadline: .now() + 20) { if self.device == nil { self.browser.stop(); Toast.show("scanner", "Aucun scanner trouvé") } }
    }
    func deviceBrowser(_ b: ICDeviceBrowser, didAdd d: ICDevice, moreComing: Bool) {
        guard device == nil, let s = d as? ICScannerDevice else { return }; device = s; s.delegate = self; Toast.show("scanner", "\(s.name ?? "Scanner") : préparation…", seconds: 30)
        s.requestOpenSession()
    }
    func deviceBrowser(_ b: ICDeviceBrowser, didRemove d: ICDevice, moreGoing: Bool) { if d === device { device = nil } }
    func didRemove(_ device: ICDevice) { self.device = nil }
    func device(_ d: ICDevice, didOpenSessionWithError e: Error?) { if e != nil { end("Le scanner refuse la connexion") } }
    func device(_ d: ICDevice, didCloseSessionWithError e: Error?) { device = nil }
    func scannerDevice(_ s: ICScannerDevice, didSelect u: ICScannerFunctionalUnit, error: Error?) { scan(s) }
    func deviceDidBecomeReady(_ d: ICDevice) { if let s = d as? ICScannerDevice { scan(s) } }
    private var going = false
    private func scan(_ s: ICScannerDevice) {
        guard !going else { return }; going = true
        let u = s.selectedFunctionalUnit, f = DateFormatter(); f.dateFormat = "yyyy-MM-dd HH.mm.ss"
        u.pixelDataType = .RGB; u.bitDepth = .depth8Bits; u.measurementUnit = .centimeters
        u.resolution = u.supportedResolutions.contains(300) ? 300 : u.supportedResolutions.first ?? 150
        u.scanArea = NSRect(origin: .zero, size: u.physicalSize)
        s.transferMode = .fileBased; s.downloadsDirectory = folder!; s.documentName = "Numérisation " + f.string(from: Date()); s.documentUTI = "public.jpeg"
        Toast.show("scanner", "Numérisation…", seconds: 90); s.requestScan()
    }
    func scannerDevice(_ s: ICScannerDevice, didScanTo url: URL) { Toast.show("checkmark", "Numérisation enregistrée", seconds: 6, button: "Montrer") { NSWorkspace.shared.activateFileViewerSelecting([url]) } }
    func scannerDevice(_ s: ICScannerDevice, didCompleteScanWithError e: Error?) { end(e == nil ? nil : "La numérisation a échoué") }
    private func end(_ t: String?) { if let t { Toast.show("scanner", t) }; going = false; device?.requestCloseSession(); browser.stop() }
}

enum Camera {
    static var offered = ""
    static func show() {
        AVCaptureDevice.requestAccess(for: .video) { ok in DispatchQueue.main.async {
            guard ok else { Toast.show("video.slash", "Autorise la caméra dans Réglages Système > Confidentialité"); return }
            let s = AVCaptureSession()
            guard let d = AVCaptureDevice.default(for: .video), let i = try? AVCaptureDeviceInput(device: d), s.canAddInput(i) else { Toast.show("video.slash", "Aucune caméra"); return }
            s.addInput(i); DispatchQueue.global().async { s.startRunning() }
                ToolWindow.show("Ma caméra", CGSize(width: 560, height: 400), onClose: { DispatchQueue.global().async { s.stopRunning() } }) {
                    VStack {
                        CameraView(session: s).clipShape(.rect(cornerRadius: 14))
                        HStack {
                            Text(d.localizedName).font(.caption); Spacer(); Button("Effets vidéo de macOS…") { AVCaptureDevice.showSystemUserInterface(.videoEffects) }
                        }
                    }
                }
        } }
    }
}
struct CameraView: NSViewRepresentable {
    let session: AVCaptureSession
    func makeNSView(context: Context) -> NSView {
        let v = NSView(), l = AVCaptureVideoPreviewLayer(session: session); l.videoGravity = .resizeAspectFill
        if let c = l.connection, c.isVideoMirroringSupported { c.automaticallyAdjustsVideoMirroring = false; c.isVideoMirrored = true }; v.layer = l; v.wantsLayer = true; return v
    }
    func updateNSView(_ v: NSView, context: Context) {}
}

enum Accessories {
    static func start() {
        let c = NSWorkspace.shared.notificationCenter
        func on(_ n: Notification.Name, _ f: @escaping (Notification) -> Void) { c.addObserver(forName: n, object: nil, queue: .main, using: f) }
        on(NSWorkspace.willSleepNotification) { _ in BTMore.willSleep() }
        on(NSWorkspace.didWakeNotification) { _ in BTMore.didWake(); Pointer.speed(); Keyboards.apply() }
        on(NSWorkspace.didMountNotification) { if let u = $0.userInfo?[NSWorkspace.volumeURLUserInfoKey] as? URL { USB.mounted(u) } }
        on(NSWorkspace.didUnmountNotification) { _ in if opt("usb.dock") { DockModel.each { $0.refresh() } } }
        Hooks.onLaunch.append { a in for (n, d) in optPairs("bt.apps") where LauncherModel.fold(n) == LauncherModel.fold(a.localizedName ?? "") { if let x = BTMore.named(d) { BTMore.connect(x) } } }
        Hooks.everyMinute.add([BTMore.minute, USB.minute])
        Pointer.speed(); Pointer.update(); Trackpad.update(); Keyboards.start(); Pads.shared.update()
    }
}
var accessoryCommands: [Command] {
    [cmd("Jumeler un appareil Bluetooth…", "plus.circle", "associer bluetooth") { Pairing.shared.start() }, cmd("Réduction de bruit suivante", "ear", "airpods transparence anc") { Listening.next() },
     cmd("Appareils USB branchés", "cable.connector", "vitesse port") { USB.show() }, cmd("Imprimantes et niveau d'encre", "printer", "file attente") { Printers.show() },
        cmd("Numériser vers un dossier…", "scanner", "scanner document") { Scanner2.shared.start() }, cmd("Aperçu de ma caméra", "video", "webcam visio") { Camera.show() },
        cmd("Tester une manette", "gamecontroller", "jeu boutons batterie") { Pads.show() }
    ]
    + Bluetooth.shared.devices.map { d in cmd("Connecter « \(d.name) »", d.symbol, "bluetooth deconnecter") { Bluetooth.shared.toggle(d.id) } }
    + Maintenance.volumes.map { v in cmd("Éjecter « \(v.lastPathComponent) »", "eject", "disque") { Maintenance.eject([v]) } }
}
