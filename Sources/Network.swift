import AppKit
import CoreLocation
import CoreWLAN
import Network
import SwiftUI

struct WifiNetwork: Identifiable, Equatable {
    let ssid: String
    let rssi: Int
    let secure: Bool
    let enterprise: Bool
    let known: Bool
    let current: Bool
    var id: String { ssid }
}

final class Net: NSObject, ObservableObject, CLLocationManagerDelegate, CWEventDelegate {
    static let shared = Net()
    @Published var networks: [WifiNetwork] = []
    @Published var ssid: String?
    @Published var scanning = false
    @Published var joining: String?
    @Published var failed: String?            // réseau dont la connexion a échoué
    @Published var down = 0.0                 // octets par seconde
    @Published var up = 0.0
    @Published var ip: String?
    @Published var speedTest: String?
    @Published var testing = false
    @Published var vpns: [(id: String, name: String, on: Bool)] = []
    @Published var online = true
    private let location = CLLocationManager()
    var place: CLLocationCoordinate2D? { location.location?.coordinate }
    private let queue = DispatchQueue(label: "bulle.wifi")
    private let monitor = NWPathMonitor()
    private var last: (rx: UInt64, tx: UInt64, at: Date)?
    private var found: [String: CWNetwork] = [:]

    var located: Bool { location.authorizationStatus == .authorizedAlways }

    func start() {
        location.delegate = self
        let c = CWWiFiClient.shared()
        c.delegate = self
        for e in [CWEventType.linkDidChange, .powerDidChange, .ssidDidChange] { try? c.startMonitoringEvent(with: e) }
        monitor.pathUpdateHandler = { path in
            DispatchQueue.main.async {
                let on = path.status == .satisfied
                NetWatch.shared.expensive = path.isExpensive
                guard on != self.online else { return }
                self.online = on
                NetWatch.shared.online(on)
                if Prefs.shared.netAlerts { Toast.show(on ? "wifi" : "wifi.slash", on ? "Internet est revenu" : "Internet est coupé") }
            }
        }
        monitor.start(queue: queue)
        readCurrent()
    }

    func linkDidChangeForWiFiInterface(withName interfaceName: String) { changed() }
    func powerStateDidChangeForWiFiInterface(withName interfaceName: String) { changed() }
    func ssidDidChangeForWiFiInterface(withName interfaceName: String) { changed() }
    private func changed() { DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { Status.shared.readWifi(); self.readCurrent() } }

    /// macOS ne donne le nom des réseaux qu'aux apps qui ont accès à la position.
    func askLocation() {
        if location.authorizationStatus == .notDetermined { NSApp.activate(); location.requestWhenInUseAuthorization() }
        else { Run.settings("com.apple.preference.security?Privacy_LocationServices") }
    }
    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        DispatchQueue.main.async { self.objectWillChange.send(); self.readCurrent(); if ControlModel.shared.shown, self.located { self.scan() } }
    }

    func readCurrent() {
        queue.async {
            let name = CWWiFiClient.shared().interface()?.ssid(), ip = Self.address()
            DispatchQueue.main.async {
                if self.ssid != name { self.ssid = name; AutoProfile.evaluate(); NetWatch.shared.changed(name) }
                if self.ip != ip { self.ip = ip }
            }
        }
    }

    func scan() {
        guard located, !scanning else { return }
        scanning = true
        queue.async {
            let i = CWWiFiClient.shared().interface()
            let known = Set((i?.configuration()?.networkProfiles.array as? [CWNetworkProfile] ?? []).compactMap(\.ssid))
            let current = i?.ssid()
            var best: [String: CWNetwork] = [:]
            for n in (try? i?.scanForNetworks(withSSID: nil)) ?? [] {
                guard let s = n.ssid, !s.isEmpty else { continue }
                if (best[s]?.rssiValue ?? -999) < n.rssiValue { best[s] = n }
            }
            let list = best.map { s, n in
                WifiNetwork(ssid: s, rssi: n.rssiValue, secure: !n.supportsSecurity(.none),
                            enterprise: [.wpaEnterprise, .wpa2Enterprise, .wpa3Enterprise].contains { n.supportsSecurity($0) },
                            known: known.contains(s), current: s == current)
            }.sorted { ($0.current ? 0 : $0.known ? 1 : 2, -$0.rssi) < ($1.current ? 0 : $1.known ? 1 : 2, -$1.rssi) }
            DispatchQueue.main.async { self.found = best; self.networks = list; self.ssid = current; self.scanning = false }
        }
    }

    /// Réseau connu : macOS retrouve lui-même le mot de passe. Sinon, celui que l'utilisateur vient de taper ; Bulle ne le garde pas.
    func join(_ n: WifiNetwork, password: String? = nil) {
        guard joining == nil, !n.current, let target = found[n.ssid] else { return }
        joining = n.ssid
        failed = nil
        queue.async {
            guard let i = CWWiFiClient.shared().interface() else { return }
            if password == nil, n.known, n.secure {
                let p = Process()
                p.executableURL = URL(fileURLWithPath: "/usr/sbin/networksetup")
                p.arguments = ["-setairportnetwork", i.interfaceName ?? "en0", n.ssid]
                p.standardOutput = FileHandle.nullDevice
                p.standardError = FileHandle.nullDevice
                try? p.run()
                p.waitUntilExit()
            } else { try? i.associate(to: target, password: password) }
            Thread.sleep(forTimeInterval: 1.5)
            let ok = i.ssid() == n.ssid
            DispatchQueue.main.async {
                self.joining = nil
                self.failed = ok ? nil : n.ssid
                if ok { Toast.show("wifi", "Connecté à \(n.ssid)") }
                self.readCurrent()
                self.scan()
            }
        }
    }

    // MARK: Débit, adresse, test

    private static func interfaces(_ body: (String, UnsafeMutablePointer<ifaddrs>) -> Void) {
        var head: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&head) == 0 else { return }
        defer { freeifaddrs(head) }
        var p = head
        while let c = p { if c.pointee.ifa_addr != nil { body(String(cString: c.pointee.ifa_name), c) }; p = c.pointee.ifa_next }
    }

    private static func address() -> String? {
        var out: [String: String] = [:]
        interfaces { name, p in
            guard name.hasPrefix("en"), p.pointee.ifa_addr.pointee.sa_family == UInt8(AF_INET), out[name] == nil else { return }
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            if getnameinfo(p.pointee.ifa_addr, socklen_t(p.pointee.ifa_addr.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 { out[name] = String(cString: host) }
        }
        return out.min { $0.key < $1.key }?.value
    }

    func measure() {
        var rx: UInt64 = 0, tx: UInt64 = 0
        Self.interfaces { name, p in
            guard name.hasPrefix("en"), p.pointee.ifa_addr.pointee.sa_family == UInt8(AF_LINK), let d = p.pointee.ifa_data?.assumingMemoryBound(to: if_data.self) else { return }
            rx += UInt64(d.pointee.ifi_ibytes)
            tx += UInt64(d.pointee.ifi_obytes)
        }
        NetWatch.shared.traffic(rx, tx)
        let now = Date()
        if let last, now > last.at {
            let dt = now.timeIntervalSince(last.at)
            // Les compteurs de macOS repassent à zéro tous les 4 Go : on ignore cette mesure.
            if rx >= last.rx { down = Double(rx - last.rx) / dt }
            if tx >= last.tx { up = Double(tx - last.tx) / dt }
        }
        last = (rx, tx, now)
    }

    static func rate(_ bytes: Double) -> String {
        if optI("net.unit") == 1 { let b = bytes * 8; return b >= 1e6 ? String(format: "%.1f Mbit/s", b / 1e6).replacingOccurrences(of: ".", with: ",") : "\(Int(b / 1e3)) kbit/s" }
        return bytes >= 1e6 ? String(format: "%.1f Mo/s", bytes / 1e6).replacingOccurrences(of: ".", with: ",") : "\(Int(bytes / 1e3)) ko/s"
    }

    /// Outil de mesure fourni par macOS (serveurs d'Apple).
    func test() {
        guard !testing else { return }
        testing = true
        speedTest = nil
        Shell.json("/usr/bin/networkQuality", ["-c", "-M", "15"], timeout: 40) { d in
            self.testing = false
            guard let dl = d["dl_throughput"] as? Double, let ul = d["ul_throughput"] as? Double else { self.speedTest = "Mesure impossible"; return }
            NetWatch.shared.tested(dl / 1e6, ul / 1e6)
            self.speedTest = "↓ \(Int(dl / 1e6)) Mbit/s   ↑ \(Int(ul / 1e6)) Mbit/s"
        }
    }

    // MARK: VPN configurés dans macOS

    func readVPN() {
        Shell.run("/usr/sbin/scutil", ["--nc", "list"]) { data in
            self.vpns = String(decoding: data ?? Data(), as: UTF8.self).split(separator: "\n").compactMap { line in
                let quoted = line.split(separator: "\"", omittingEmptySubsequences: false)
                guard line.hasPrefix("*") || line.hasPrefix(" "), quoted.count >= 2,
                      let id = line.split(separator: " ").map(String.init).first(where: { UUID(uuidString: $0) != nil }) else { return nil }
                return (id, String(quoted[1]), line.contains("(Connected)"))
            }
            NetWatch.shared.vpn(self.vpns)
        }
    }
    func toggleVPN(_ id: String, _ on: Bool) {
        Shell.run("/usr/sbin/scutil", ["--nc", on ? "start" : "stop", id]) { _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { self.readVPN() }
        }
    }
}
