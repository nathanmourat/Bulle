import AppKit
import IOBluetooth
import SwiftUI

struct BTDevice: Identifiable, Equatable {
    let id: String              // adresse
    let name: String
    let symbol: String
    var connected: Bool
    var battery: String?
    func named(_ n: String) -> BTDevice { BTDevice(id: id, name: n, symbol: symbol, connected: connected, battery: battery) }
    /// Niveaux lus dans le texte : « G 80 % · D 75 % · boîtier 40 % ».
    var levels: [Int] { (battery ?? "").matches(of: /(\d{1,3}) %/).compactMap { Int($0.1) } }
}

final class Bluetooth: ObservableObject {
    static let shared = Bluetooth()
    @Published var devices: [BTDevice] = []
    @Published var busy: Set<String> = []
    private var names: [String: String] = [:]
    private let queue = DispatchQueue(label: "bulle.bluetooth.appareils")

    static func clean(_ address: String) -> String { address.uppercased().replacingOccurrences(of: "-", with: ":") }

    func refresh() {
        #if DEBUG       // mesure du démarrage : ni question de macOS, ni effet hors de Bulle
        if Unseen.on { return }
        #endif
        queue.async {
            let list = (IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice] ?? []).map { d in
                BTDevice(id: Self.clean(d.addressString ?? ""), name: d.name ?? d.addressString ?? "Appareil", symbol: Self.symbol(d), connected: d.isConnected())
            }.sorted { ($0.connected ? 0 : 1, $0.name.lowercased()) < ($1.connected ? 0 : 1, $1.name.lowercased()) }
            DispatchQueue.main.async {
                let old = Dictionary(self.devices.map { ($0.id, $0.battery) }, uniquingKeysWith: { a, _ in a })
                self.devices = BTBook.shared.dress(list.map { var d = self.names[$0.id].map($0.named) ?? $0; d.battery = d.connected ? old[d.id] ?? nil : nil; return d })
                BTMore.changed(self.devices)
                if self.names.isEmpty || list.contains(where: \.connected) { self.readReport() }
            }
        }
    }

    private static func symbol(_ d: IOBluetoothDevice) -> String {
        let n = (d.name ?? "").lowercased()
        if n.contains("airpods max") { return "airpods.max" }
        if n.contains("airpods pro") { return "airpods.pro" }
        if n.contains("airpods") { return "airpods" }
        if n.contains("controller") || n.contains("dualsense") || n.contains("xbox") { return "gamecontroller.fill" }
        if n.contains("iphone") { return "iphone" }
        if n.contains("ipad") { return "ipad" }
        if n.contains("watch") { return "applewatch" }
        switch Int(d.deviceClassMajor) {
        case kBluetoothDeviceClassMajorAudio: return "headphones"
        case kBluetoothDeviceClassMajorPeripheral: return n.contains("mouse") || n.contains("souris") ? "computermouse.fill" : "keyboard.fill"
        case kBluetoothDeviceClassMajorPhone: return "iphone"
        case kBluetoothDeviceClassMajorComputer: return "laptopcomputer"
        default: return "dot.radiowaves.left.and.right"
        }
    }

    /// Le rapport système est la seule source qui couvre AirPods, boîtier, souris et clavier. Il donne aussi le nom choisi par l'utilisateur.
    private func readReport() {
        Shell.json("/usr/sbin/system_profiler", ["SPBluetoothDataType", "-json"]) { d in
            let r = Self.report(d)
            self.names = r.names
            for i in self.devices.indices {
                let id = self.devices[i].id, l = r.levels[id]
                if self.devices[i].battery != l { self.devices[i].battery = l }
            }
            self.devices = BTBook.shared.dress(self.devices.map { d in r.names[d.id].map { d.named($0) } ?? d })
        }
    }
    static func report(_ d: [String: Any]) -> (names: [String: String], levels: [String: String]) {
        var names: [String: String] = [:], levels: [String: String] = [:]
        for part in d["SPBluetoothDataType"] as? [[String: Any]] ?? [] {
            for (key, on) in [("device_connected", true), ("device_not_connected", false)] {
                for entry in part[key] as? [[String: Any]] ?? [] {
                    for case let (name, info as [String: Any]) in entry {
                        guard let address = info["device_address"] as? String else { continue }
                        names[clean(address)] = name
                        // Le chiffre seul : selon la langue du Mac, le « % » suit une espace ordinaire, insécable ou rien.
                        let parts = [("device_batteryLevelMain", ""), ("device_batteryLevelLeft", "G "), ("device_batteryLevelRight", "D "), ("device_batteryLevelCase", "boîtier ")]
                            .compactMap { k, label in (info[k] as? String).map { label + $0.filter(\.isNumber) + " %" } }
                        if on, !parts.isEmpty { levels[clean(address)] = parts.joined(separator: " · ") }
                    }
                }
            }
        }
        return (names, levels)
    }

    func toggle(_ id: String) {
        guard !busy.contains(id) else { return }
        busy.insert(id)
        queue.async {
            let d = IOBluetoothDevice(addressString: id.replacingOccurrences(of: ":", with: "-"))
            let wasOn = d?.isConnected() ?? false
            _ = wasOn ? d?.closeConnection() : d?.openConnection()
            Thread.sleep(forTimeInterval: 1)
            let on = d?.isConnected() ?? false, name = d?.name ?? "Appareil"
            DispatchQueue.main.async {
                let name = self.devices.first { $0.id == id }?.name ?? name
                self.busy.remove(id)
                Toast.show(on ? "checkmark.circle.fill" : "xmark.circle", on ? "\(name) connecté" : wasOn ? "\(name) déconnecté" : "\(name) ne répond pas")
                self.refresh()
            }
        }
    }

    /// Raccourci « casque favori ».
    func toggleFavorite() {
        guard !Prefs.shared.favoriteDevice.isEmpty else { Toast.show("headphones", "Choisis d'abord un casque favori (étoile, page Bluetooth)"); return }
        toggle(Prefs.shared.favoriteDevice)
    }
}
