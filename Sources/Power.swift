import AppKit
import IOKit.ps
import SwiftUI

final class Power: ObservableObject {
    static let shared = Power()
    struct Sample: Codable, Equatable { let t: Double; let p: Int; let c: Bool }
    @Published var percent: Int?
    @Published var plugged = false
    @Published var charging = false
    @Published var minutes: Int?          // avant charge complète ou batterie vide
    @Published var watts = 0.0            // > 0 : la batterie se charge
    @Published var cycles: Int?
    @Published var health: String?
    @Published var lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
    @Published var history: [Sample] = []
    private var warned: Set<Int> = [], known = false

    func start() {
        history = UserDefaults.standard.data(forKey: "historiqueBatterie").flatMap { try? JSONDecoder().decode([Sample].self, from: $0) } ?? []
        let context = Unmanaged.passUnretained(self).toOpaque()
        if let source = IOPSNotificationCreateRunLoopSource({ c in
            if let c { Unmanaged<Power>.fromOpaque(c).takeUnretainedValue().refresh() }
        }, context)?.takeRetainedValue() { CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes) }
        NotificationCenter.default.addObserver(forName: .NSProcessInfoPowerStateDidChange, object: nil, queue: .main) { [weak self] _ in
            self?.set(\.lowPower, ProcessInfo.processInfo.isLowPowerModeEnabled)
        }
        refresh()
    }

    private func set<V: Equatable>(_ key: ReferenceWritableKeyPath<Power, V>, _ value: V) {
        if self[keyPath: key] != value { self[keyPath: key] = value }
    }

    func refresh() {
        guard let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef] else { return }
        for source in list {
            guard let info = IOPSGetPowerSourceDescription(blob, source)?.takeUnretainedValue() as? [String: Any],
                  info[kIOPSTypeKey] as? String == kIOPSInternalBatteryType, let level = info[kIOPSCurrentCapacityKey] as? Int else { continue }
            let onMains = info[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue
            if percent != level { percent = level; NotificationCenter.default.post(name: .init("bulle.batterie"), object: nil) }
            if plugged != onMains || !known { known = true; plugged = onMains; Energy.shared.plug(onMains); NotificationCenter.default.post(name: .init("bulle.batterie"), object: nil) }
            set(\.charging, info[kIOPSIsChargingKey] as? Bool ?? false)
            let m = info[onMains ? kIOPSTimeToFullChargeKey : kIOPSTimeToEmptyKey] as? Int ?? -1
            set(\.minutes, m > 0 && (!onMains || charging) ? m : nil)
            warn(level)
        }
        readHardware()
    }

    private func readHardware() {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        guard service != 0 else { return }
        defer { IOObjectRelease(service) }
        func number(_ key: String) -> Int64? {
            (IORegistryEntryCreateCFProperty(service, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? NSNumber)?.int64Value
        }
        if let v = number("Voltage"), let a = number("InstantAmperage") ?? number("Amperage") { set(\.watts, (Double(v) * Double(a) / 1e5).rounded() / 10) }
        set(\.cycles, number("CycleCount").map(Int.init))
    }

    /// Capacité maximale : seul le rapport système la donne sans calcul, il est lu une fois.
    func readHealth() {
        guard health == nil else { return }
        Shell.json("/usr/sbin/system_profiler", ["SPPowerDataType", "-json"]) { d in
            for part in d["SPPowerDataType"] as? [[String: Any]] ?? [] {
                if let h = part["sppower_battery_health_info"] as? [String: Any] { self.health = h["sppower_battery_health_maximum_capacity"] as? String }
            }
        }
    }

    private func warn(_ level: Int) {
        guard Prefs.shared.batteryAlerts else { return }
        let low = optI("power.low2"), mid = max(optI("power.low1"), low), high = optI("power.high")
        if plugged { warned.subtract([1, 2]) } else { warned.remove(3) }
        if !plugged, level <= mid, !warned.contains(level <= low ? 2 : 1) {
            warned.formUnion(level <= low ? [1, 2] : [1])
            Toast.show("battery.25percent", "Batterie à \(level) %", seconds: 8)
        }
        if charging, high < 100, level >= high, warned.insert(3).inserted {
            Toast.show("battery.75percent", "\(level) % : tu peux débrancher", seconds: 8)
        }
    }

    /// Un point toutes les 5 minutes, sur 24 h.
    func sample() {
        let now = Date().timeIntervalSince1970
        guard let percent, now - (history.last?.t ?? 0) >= 290 else { return }
        history = history.filter { now - $0.t < 86_400 } + [Sample(t: now, p: percent, c: charging)]
        UserDefaults.standard.set(try? JSONEncoder().encode(history), forKey: "historiqueBatterie")
    }

    /// macOS demande le mot de passe administrateur dans sa propre fenêtre.
    func toggleLowPower() {
        Run.script("do shell script \"/usr/bin/pmset -a lowpowermode \(lowPower ? 0 : 1)\" with administrator privileges") { _ in
            self.lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        }
    }

    var symbol: String {
        if plugged { return "battery.100percent.bolt" }
        let b = percent ?? 100
        return b > 87 ? "battery.100percent" : b > 62 ? "battery.75percent" : b > 37 ? "battery.50percent" : b > 12 ? "battery.25percent" : "battery.0percent"
    }
    var color: Color { charging ? .good : (percent ?? 100) <= 20 && !plugged ? .bad : .white }
    var remaining: String? { opt("power.clock") ? minutes.map { "\(Date().addingTimeInterval(Double($0) * 60).formatted(date: .omitted, time: .shortened))" } : duration }
    var duration: String? { minutes.map { $0 >= 60 ? "\($0 / 60) h \(String(format: "%02d", $0 % 60))" : "\($0) min" } }
}
