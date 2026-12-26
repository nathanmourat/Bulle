import AppKit
import Charts
import CoreWLAN
import Network
import SwiftUI
import WebKit

let netOptions = OptGroup(name: "Réseau", symbol: "wifi", list: [
    pick("net.unit", "Débit affiché en", "", ["Octets (Mo/s)", "Bits (Mbit/s)"]),
    tog("net.open", "Alerte sur un Wi-Fi ouvert, sans mot de passe", "", true),
    rows("net.prefer", "Réseaux préférés, dans l'ordre", "Un nom par ligne. Bulle passe sur le premier disponible, vérifié toutes les 5 minutes. Le Mac doit déjà le connaître."),
    num("net.speedEvery", "Test de vitesse automatique", "Toutes les … heures. Chaque test télécharge plusieurs dizaines de Mo. 0 : jamais.", 0, 0...48, 1, "h"),
    num("net.cap", "Limite sur partage de connexion", "Alerte quand le Mac a consommé autant dans la journée sur le téléphone. 0 : jamais.", 0, 0...50, 1, "Go"),
    num("net.heavy", "Alerte quand une app envoie beaucoup", "En Mo par tranche de 5 minutes. 0 : jamais.", 0, 0...5000, 50, "Mo"),
    tog("net.lean", "Mode léger sur partage de connexion", "Bulle arrête ses propres lectures sur Internet : météo, flux, suggestions."),
    rows("net.dns", "Serveurs DNS au choix", "Nom = adresses.", "Automatique = \nCloudflare = 1.1.1.1 1.0.0.1\nQuad9 = 9.9.9.9 149.112.112.112\nFDN = 80.67.169.12 80.67.169.40"),
    rows("net.fixed", "Profils réseau", "Nom = adresse masque routeur. « Automatique = dhcp » revient au réglage normal.", "Automatique = dhcp"),
    rows("net.proxy", "Proxy selon le réseau", "Wi-Fi = serveur:port. Coupé sur les autres réseaux."),
    rows("net.home", "Réseaux de confiance", "Un nom de Wi-Fi par ligne. Sert au VPN automatique."),
    field("net.vpn", "VPN à allumer hors de ces réseaux", "Nom du VPN dans les réglages de macOS. Vide : aucun."),
    rows("net.shares", "Partages de fichiers", "Nom = smb://serveur/dossier"),
    rows("net.ssh", "Serveurs SSH", "Nom = utilisateur@serveur"),
    rows("net.wake", "Ordinateurs à réveiller", "Nom = adresse MAC"),
    tog("net.quality", "Suivre la qualité de la connexion", "Toutes les cinq minutes, quelques petits paquets vers ta box et vers 1.1.1.1 (Cloudflare)."),
    rows("net.sites", "Sites à surveiller", "Une adresse par ligne. Vérifiés toutes les 5 minutes, avec un message quand l'un tombe ou revient."),
    tog("net.portal", "Ouvrir les portails de connexion dans une petite fenêtre"),
])

enum NetTools {
    static var wifi: CWInterface? { CWWiFiClient.shared().interface() }
    static var device: String { wifi?.interfaceName ?? "en0" }

    /// Contenu d'un code QR Wi-Fi, lu par les téléphones.
    static func qr(_ ssid: String, _ password: String) -> String {
        func e(_ s: String) -> String { s.reduce(into: "") { if "\\;,:\"".contains($1) { $0.append("\\") }; $0.append($1) } }
        return password.isEmpty ? "WIFI:T:nopass;S:\(e(ssid));;" : "WIFI:T:WPA;S:\(e(ssid));P:\(e(password));;"
    }
    static func share(_ ssid: String) {
        let a = NSAlert(); a.messageText = "Code QR pour « \(ssid) »"; a.informativeText = "Tape le mot de passe du réseau. Bulle ne le garde pas. Laisse vide pour un réseau ouvert."
        let f = NSSecureTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24)); a.accessoryView = f; a.addButton(withTitle: "Créer"); a.addButton(withTitle: "Annuler"); a.window.initialFirstResponder = f
        NSApp.activate()
        guard a.runModal() == .alertFirstButtonReturn, let i = QR.image(qr(ssid, f.stringValue)) else { return }
        ToolWindow.show("Wi-Fi « \(ssid) »", CGSize(width: 340, height: 390)) {
            VStack(spacing: 10) {
                Image(nsImage: i).interpolation(.none).resizable().scaledToFit().padding(10).background(.white, in: .rect(cornerRadius: 12))
                Text("Vise ce code avec l'appareil photo du téléphone.").font(.caption)
            }
        }
    }
    static func forget(_ ssid: String) {
        guard AskMore.confirm("Oublier « \(ssid) » ?", "Il faudra retaper le mot de passe pour s'y reconnecter.", ok: "Oublier", danger: true) else { return }
        let q = "'" + ssid.replacingOccurrences(of: "'", with: "'\\''") + "'"
        Admin.run("/usr/sbin/networksetup -removepreferredwirelessnetwork \(device) \(q)", "oublier un réseau Wi-Fi") { Toast.show($0 ? "wifi.slash" : "xmark", $0 ? "« \(ssid) » oublié" : "Réseau gardé", seconds: 3); Net.shared.scan() }
    }
    /// Change la configuration Wi-Fi de macOS : ordre des réseaux, connexion automatique.
    private static func reorder(_ ssid: String, first: Bool) {
        Shell.run("/usr/sbin/networksetup", ["-listpreferredwirelessnetworks", device]) { d in
            let l = String(decoding: d ?? Data(), as: UTF8.self).split(separator: "\n").dropFirst().map { $0.trimmingCharacters(in: .whitespaces) }
            guard l.contains(ssid) else { Toast.show("wifi", "« \(ssid) » n'est pas un réseau connu"); return }
            let q = "'" + ssid.replacingOccurrences(of: "'", with: "'\\''") + "'"
            Admin.run(
                "/usr/sbin/networksetup -removepreferredwirelessnetwork \(device) \(q); /usr/sbin/networksetup -addpreferredwirelessnetworkatindex \(device) \(q) \(first ? 0 : l.count) WPA2",
                "changer l'ordre des réseaux Wi-Fi"
            ) { Toast.show($0 ? "checkmark" : "xmark", $0 ? "Ordre des réseaux changé" : "Ordre gardé", seconds: 3) }
        }
    }
    static func menu(_ n: WifiNetwork) {
        let m = Pop()
        if !n.current { m.add("Se connecter", symbol: "wifi") { Net.shared.join(n) } }
        m.add("Code QR pour partager…", symbol: "qrcode") { share(n.ssid) }
        if n.known {
            m.add("Mettre en premier", symbol: "arrow.up.to.line") { reorder(n.ssid, first: true) }
            m.add("Mettre en dernier", symbol: "arrow.down.to.line") { reorder(n.ssid, first: false) }
            m.add("Ne plus rejoindre automatiquement…", symbol: "hand.raised") {
                Run.settings("com.apple.wifi-settings-extension"); Toast.show("wifi", "Réglages avancés > (…) à droite de « \(n.ssid) » : macOS ne laisse pas d'autre app changer ce choix", seconds: 8)
            }
            m.add("Oublier…", symbol: "trash") { forget(n.ssid) }
        }
        m.add("Copier le nom", symbol: "doc.on.doc") { Clipboard.shared.copy(n.ssid) }
        m.popUp()
    }

    // MARK: Diagnostic

    static func gateway(_ then: @escaping (String?) -> Void) { Shell.run("/sbin/route", ["-n", "get", "default"]) { d in then(String(decoding: d ?? Data(), as: UTF8.self).firstMatch(of: /gateway: (\S+)/).map { String($0.1) }) } }
    /// Temps moyen en millisecondes et part de paquets perdus.
    static func parsePing(_ s: String) -> (ms: Double?, loss: Double) { ((s.firstMatch(of: /= [\d.]+\/([\d.]+)\//)?.1).flatMap { Double($0) }, (s.firstMatch(of: /([\d.]+)% packet loss/)?.1).flatMap { Double($0) } ?? 100) }
    static func valid(_ h: String) -> Bool { h.wholeMatch(of: /[A-Za-z0-9][A-Za-z0-9.:-]{0,252}/) != nil }
    static func ping(_ host: String, _ n: Int = 4) async -> (ms: Double?, loss: Double) {
        guard valid(host) else { return (nil, 100) }
        return await withCheckedContinuation { c in
            Shell.run("/bin/sh", ["-c", "/sbin/ping -c \(n) -i 0.3 -t 6 \(host); true"], timeout: 12) { c.resume(returning: parsePing(String(decoding: $0 ?? Data(), as: UTF8.self))) }
        }
    }
    static func captive() async -> Bool { guard let t = await Web.text(URL(string: "http://captive.apple.com/hotspot-detect.html")!, "portail de connexion") else { return false }; return !t.contains("Success") }

    static func diagnose() {
        let b = Box<[(String, String, Bool?)]>([("Wi-Fi ou câble", "…", nil), ("Box", "…", nil), ("Internet", "…", nil), ("Noms de sites (DNS)", "…", nil), ("Portail de connexion", "…", nil)])
        ToolWindow.show("Diagnostic du réseau", CGSize(width: 440, height: 330)) { DiagView(b: b) }
        Task { @MainActor in
            let ok = Status.shared.wifiOn && Status.shared.wifiRSSI != 0, ip = Net.shared.ip
            b.v[0] = ("Wi-Fi ou câble", ip == nil ? "Aucune adresse : le Mac n'est relié à rien" : ok ? "Relié, signal \(Status.shared.wifiRSSI) dBm" : "Relié par câble", ip != nil)
            let g: String? = await withCheckedContinuation { c in gateway { c.resume(returning: $0) } }
            if let g { let r = await ping(g); b.v[1] = ("Box", r.ms.map { "Répond en \(Fmt.n($0, 3)) ms" } ?? "Ne répond pas (certaines box l'interdisent)", r.ms != nil) } else { b.v[1] = ("Box", "Aucune box trouvée", false) }
            let i = await ping("1.1.1.1"); b.v[2] = ("Internet", i.ms.map { "Répond en \(Fmt.n($0, 3)) ms, \(Int(i.loss)) % de pertes" } ?? "Injoignable", i.ms != nil)
            let t = Date(),
                h: Bool = await withCheckedContinuation { c in
                    DispatchQueue.global().async {
                        var r: UnsafeMutablePointer<addrinfo>?; let e = getaddrinfo("www.apple.com", nil, nil, &r); if let r { freeaddrinfo(r) }; c.resume(returning: e == 0)
                    }
                }
            b.v[3] = ("Noms de sites (DNS)", h ? "Répond en \(Int(Date().timeIntervalSince(t) * 1000)) ms" : "Ne répond pas : essaie un autre DNS", h)
            let p = await captive(); b.v[4] = ("Portail de connexion", p ? "Une page de connexion attend ton accord" : "Aucun", !p)
        }
    }

    static func latency() {
        guard let h = Ask.text("Tester la latence", "Nom d'un site ou adresse", "www.wikipedia.org"), valid(h) else { return }; Toast.show("stopwatch", "Mesure…", seconds: 15)
        Task { @MainActor in
            let r = await ping(h, 10); Toast.show("stopwatch", r.ms.map { "\(h) : \(Fmt.n($0, 3)) ms, \(Int(r.loss)) % de pertes" } ?? "\(h) ne répond pas", seconds: 7)
        }
    }
    static func trace() {
        guard let h = Ask.text("Chemin vers un serveur", "Nom d'un site ou adresse", "www.wikipedia.org"), valid(h) else { return }
        Toast.show("point.topleft.down.to.point.bottomright.curvepath", "Recherche du chemin, jusqu'à une minute…", seconds: 70)
        Shell.run("/bin/sh", ["-c", "/usr/sbin/traceroute -w 1 -q 1 -m 20 \(h) 2>&1; true"], timeout: 60) { d in
            Toast.dismiss(); ToolText.show("Chemin vers \(h)", String(decoding: d ?? Data(), as: UTF8.self), mono: true, size: CGSize(width: 620, height: 420))
        }
    }
    static func site(_ s: String) async -> Int? {
        guard let u = URL(string: s.contains("://") ? s : "https://" + s), ["http", "https"].contains(u.scheme), !Web.blocked else { return nil }
        var r = URLRequest(url: u, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 12); r.setValue("Bulle", forHTTPHeaderField: "User-Agent")
        return ((try? await URLSession.shared.data(for: r))?.1 as? HTTPURLResponse)?.statusCode
    }
    static func publicIP() {
        Task { @MainActor in
            guard let j = await Web.json(URL(string: "https://ipinfo.io/json")!, "adresse publique, à ta demande") as? [String: Any], let ip = j["ip"] as? String else { Toast.show("network", "Service injoignable"); return }
            let c = (j["country"] as? String).flatMap { Locale(identifier: "fr_FR").localizedString(forRegionCode: $0) }, org = (j["org"] as? String)?.replacing(#/^AS\d+\s*/#, with: "")
            Toast.show("network", [ip, org, c].compactMap { $0 }.joined(separator: " · "), seconds: 9, button: "Copier") { Clipboard.shared.copy(ip) }
        }
    }

    // MARK: Réglages réseau

    /// Nom macOS du service relié en ce moment (« Wi-Fi », « Ethernet »…).
    static func service(_ then: @escaping (String?) -> Void) {
        Shell.run("/sbin/route", ["-n", "get", "default"]) { r in
            let dev = String(decoding: r ?? Data(), as: UTF8.self).firstMatch(of: /interface: (\S+)/).map { String($0.1) } ?? device
            Shell.run("/usr/sbin/networksetup", ["-listnetworkserviceorder"]) { then(service(String(decoding: $0 ?? Data(), as: UTF8.self), dev)) }
        }
    }
    static func service(_ s: String, _ dev: String) -> String? { let l = s.rows; for (a, b) in zip(l, l.dropFirst()) where b.contains("Device: \(dev))") { return a.replacing(#/^\([\d*]+\)\s*/#, with: "") }; return nil }
    static func quoted(_ s: String) -> String { "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'" }
    static func dnsMenu() {
        let m = Pop()
        for (n, v) in optPairs("net.dns") {
            m.add(n) {
                let a = v.split(whereSeparator: { " ,".contains($0) }).map(String.init).filter(valid)
                service { s in
                    guard let s else { return }
                    Admin.run("/usr/sbin/networksetup -setdnsservers \(quoted(s)) \(a.isEmpty ? "Empty" : a.joined(separator: " "))", "changer de serveur DNS") {
                        if $0 { Toast.show("checkmark", "DNS : \(n)", seconds: 3) }
                    }
                }
            }
        }; m.popUp()
    }
    static func profileMenu() {
        let m = Pop()
        for (n, v) in optPairs("net.fixed") {
            m.add(n) {
                let a = v.split(separator: " ").map(String.init)
                service { s in
                    guard let s else { return }
                    let c = a.first?.lowercased() == "dhcp" ? "-setdhcp \(quoted(s))" : a.count == 3 && a.allSatisfy(valid) ? "-setmanual \(quoted(s)) \(a.joined(separator: " "))" : ""
                    if c.isEmpty { Toast.show("exclamationmark.triangle", "Profil incomplet : adresse, masque et routeur"); return }
                    Admin.run("/usr/sbin/networksetup " + c, "appliquer un profil réseau") { if $0 { Toast.show("checkmark", "Profil réseau : \(n)", seconds: 3) } }
                }
            }
        }; m.popUp()
    }
    static func order() { Shell.run("/usr/sbin/networksetup", ["-listnetworkserviceorder"]) { d in
        let l = String(decoding: d ?? Data(), as: UTF8.self).split(separator: "\n").compactMap { $0.wholeMatch(of: /\((\d+)\) (.+)/).map { String($0.2) } }
            let m = Pop()
            for n in l {
                m.add("Priorité à « \(n) »", n == l.first) {
                    Admin.run("/usr/sbin/networksetup -ordernetworkservices " + ([n] + l.filter { $0 != n }).map(quoted).joined(separator: " "), "changer la priorité des connexions") {
                        if $0 { Toast.show("checkmark", "\(n) passe en premier", seconds: 3) }
                    }
                }
            }; m.popUp()
        }
    }
    private static var proxied: String?
    static func proxy(_ ssid: String?) {
        let l = optPairs("net.proxy"); guard !l.isEmpty || proxied != nil else { return }
        let want = l.first { $0.0 == ssid }?.1
        guard want != proxied else { return }
        let old = proxied; proxied = want
        service { s in
            guard let s else { return }
            if let want {
                let p = want.split(separator: ":").map(String.init); guard p.count == 2, valid(p[0]), Int(p[1]) != nil else { return }
                Admin.run("/usr/sbin/networksetup -setwebproxy \(quoted(s)) \(p[0]) \(p[1]); /usr/sbin/networksetup -setsecurewebproxy \(quoted(s)) \(p[0]) \(p[1])", "activer le proxy de ce réseau")
            }
            else if old != nil { Admin.run("/usr/sbin/networksetup -setwebproxystate \(quoted(s)) off; /usr/sbin/networksetup -setsecurewebproxystate \(quoted(s)) off", "couper le proxy") }
        }
    }

    /// Paquet magique : six octets FF, puis seize fois l'adresse.
    static func magic(_ mac: String) -> Data? { let b = mac.split(whereSeparator: { ":-".contains($0) }).compactMap { UInt8($0, radix: 16) }; return b.count == 6 ? Data(repeating: 0xFF, count: 6) + Data((0..<16).flatMap { _ in b }) : nil }
    static func wake(_ name: String, _ mac: String) {
        guard let d = magic(mac) else { Toast.show("exclamationmark.triangle", "Adresse MAC illisible"); return }
        let s = socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP); defer { close(s) }
        var on: Int32 = 1; setsockopt(s, SOL_SOCKET, SO_BROADCAST, &on, 4)
        var a = sockaddr_in(); a.sin_family = sa_family_t(AF_INET); a.sin_port = UInt16(9).bigEndian; a.sin_addr.s_addr = INADDR_BROADCAST
        let n = d.withUnsafeBytes { p in withUnsafePointer(to: &a) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { sendto(s, p.baseAddress, d.count, 0, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) } } }
        Toast.show("power", n == d.count ? "Signal de réveil envoyé à \(name)" : "Envoi impossible", seconds: 4)
    }

    struct Neighbour: Identifiable { let ip, mac, name: String; var id: String { ip } }
    static func parseArp(_ s: String) -> [Neighbour] {
        s.split(separator: "\n").compactMap { l in
            l.firstMatch(of: #/^(\S+) \(([\d.]+)\) at ([0-9a-f:]+) /#).map {
                Neighbour(ip: String($0.2), mac: String($0.3).split(separator: ":").map { $0.count == 1 ? "0" + $0 : String($0) }.joined(separator: ":"), name: $0.1 == "?" ? "" : String($0.1))
            }
        }.filter { !$0.ip.hasPrefix("224.") && !$0.ip.hasSuffix(".255") && $0.mac != "ff:ff:ff:ff:ff:ff" }
    }
    static func neighbours() {
        guard let ip = Net.shared.ip else { Toast.show("network", "Pas de réseau local"); return }
        let base = ip.split(separator: ".").dropLast().joined(separator: ".")
        Toast.show("network", "Recherche des appareils…", seconds: 20)
        // Un seul appel par adresse, pour que chaque appareil apparaisse dans la table de macOS.
        Shell.run("/bin/sh", ["-c", "for i in $(seq 1 254); do /sbin/ping -c1 -t1 \(base).$i >/dev/null 2>&1 & done; wait; /usr/sbin/arp -a"], timeout: 25) { d in
            let l = parseArp(String(decoding: d ?? Data(), as: UTF8.self)).sorted { $0.ip.localizedStandardCompare($1.ip) == .orderedAscending }
            Toast.dismiss()
            ToolWindow.show("Appareils du réseau", CGSize(width: 480, height: 460)) {
                VStack(alignment: .leading) {
                    Text("\(l.count) appareils ont répondu.").font(.caption)
                    List(l) { n in
                        HStack {
                            VStack(alignment: .leading) {
                                Text(n.name.isEmpty ? n.ip : n.name); Text(n.ip + " · " + n.mac).font(.caption).foregroundStyle(.secondary)
                            }; Spacer(); Button("Copier") { Clipboard.shared.copy(n.ip) }
                        }
                    }.scrollContentBackground(.hidden)
                }
            }
        }
    }
    static func portal() { ToolWindow.show("Connexion au réseau", CGSize(width: 460, height: 620)) { PortalView() } }
}
private struct DiagView: View {
    @ObservedObject var b: Box<[(String, String, Bool?)]>
    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            ForEach(b.v, id: \.0) { r in
                HStack(spacing: 12) {
                    if let ok = r.2 { Image(systemName: ok ? "checkmark.circle.fill" : "xmark.circle.fill").foregroundStyle(ok ? .good : .bad) } else { ProgressView().controlSize(.small) }
                    VStack(alignment: .leading) {
                        Text(r.0).font(.headline); Text(r.1).font(.callout).foregroundStyle(.secondary)
                    }
                }
            }; Spacer()
            HStack {
                Button("Recommencer") { NetTools.diagnose() }; if b.v.last?.2 == false { Button("Ouvrir le portail") { NetTools.portal() } }
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
}
private struct PortalView: NSViewRepresentable {
    func makeNSView(context: Context) -> WKWebView {
        let c = WKWebViewConfiguration(); c.websiteDataStore = .nonPersistent(); let v = WKWebView(frame: .zero, configuration: c)
        v.load(URLRequest(url: URL(string: "http://captive.apple.com/hotspot-detect.html")!)); return v
    }
    func updateNSView(_ v: WKWebView, context: Context) {}
}

/// Détails du Wi-Fi, courbe du signal, conseil de canal.
struct WifiDetail: View {
    @StateObject private var l = Box<[(Date, Int)]>([])
    @StateObject private var advice = Box("")
    private let tick = Timer.publish(every: 1, on: .main, in: .common).autoconnect()
    static func show() { ToolWindow.show("Signal Wi-Fi", CGSize(width: 480, height: 430)) { WifiDetail() } }
    static func text(_ i: CWInterface) -> String {
        let c = i.wlanChannel(), band = [CWChannelBand.band2GHz: "2,4 GHz", .band5GHz: "5 GHz", .band6GHz: "6 GHz"][c?.channelBand ?? .bandUnknown] ?? "?",
            w = [CWChannelWidth.width20MHz: "20", .width40MHz: "40", .width80MHz: "80", .width160MHz: "160"][c?.channelWidth ?? .widthUnknown] ?? "?"
        let mode = [CWPHYMode.mode11a: "802.11a", .mode11b: "802.11b", .mode11g: "802.11g", .mode11n: "Wi-Fi 4", .mode11ac: "Wi-Fi 5", .mode11ax: "Wi-Fi 6"][i.activePHYMode()] ?? (i.activePHYMode().rawValue == 7 ? "Wi-Fi 7" : "?")
        return
            "Canal \(c?.channelNumber ?? 0), bande \(band), largeur \(w) MHz\nNorme \(mode), débit \(Int(i.transmitRate())) Mbit/s\nSignal \(i.rssiValue()) dBm, bruit \(i.noiseMeasurement()) dBm, écart \(i.rssiValue() - i.noiseMeasurement()) dB"
    }
    /// Canal 1, 6 ou 11 le moins chargé : chaque voisin pèse selon sa force et sa distance en canaux.
    static func best(_ n: [(channel: Int, rssi: Int)]) -> Int { [1, 6, 11].min { a, b in load(a, n) < load(b, n) }! }
    private static func load(_ c: Int, _ n: [(channel: Int, rssi: Int)]) -> Double {
        n.filter { $0.channel <= 14 }.map { x in
            let d = abs(x.channel - c); return d >= 5 ? 0 : pow(10, Double(x.rssi + 100) / 20) * Double(5 - d) / 5
        }.reduce(0, +)
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(NetTools.wifi.map(Self.text) ?? "Wi-Fi absent").monospacedDigit()
            Chart(Array(l.v.enumerated()), id: \.offset) { LineMark(x: .value("t", $0.element.0), y: .value("dBm", $0.element.1)) }.chartYScale(domain: -95 ... -25).frame(height: 170)
            Text("Déplace-toi avec le Mac : plus la courbe est haute, meilleur est l'endroit.").font(.caption)
            HStack { Button("Quel canal choisir ?") { scan() }; Text(advice.v).font(.callout) }
        }.onReceive(tick) { d in if let r = NetTools.wifi?.rssiValue(), r != 0 { l.v = Array((l.v + [(d, r)]).suffix(120)) } }
    }
    private func scan() {
        advice.v = "Écoute des voisins…"
        DispatchQueue.global().async {
            let n = ((try? NetTools.wifi?.scanForNetworks(withSSID: nil)) ?? []).compactMap { x in x.wlanChannel.map { (channel: $0.channelNumber, rssi: x.rssiValue) } }
            let b = Self.best(n), c = n.filter { $0.channel <= 14 }.count
            DispatchQueue.main.async { advice.v = c == 0 ? "Aucun voisin en 2,4 GHz : garde le canal automatique." : "En 2,4 GHz : canal \(b), \(c) réseaux voisins. En 5 GHz, laisse la box choisir." }
        }
    }
}

// MARK: - Suivi du réseau

final class NetWatch: ObservableObject {
    static let shared = NetWatch()
    struct Speed: Codable, Equatable { var t = 0.0, down = 0.0, up = 0.0 }
    struct Cut: Codable, Equatable { var t = 0.0, seconds = 0.0 }
    struct Use: Codable, Equatable { var day = "", down = 0.0, up = 0.0, phone = 0.0 }
    let speeds = Stored<Speed>("vitesses", like: Speed()), cuts = Stored<Cut>("coupures", like: Cut()), uses = Stored<Use>("donnees", like: Use())
    private var last: (rx: UInt64, tx: UInt64)?, cutAt: Date?, warnedDay = "", down: Set<String> = [], minutes = 0, apps: [String: Double] = [:], vpnSince: Date?
    var expensive = false

    func online(_ on: Bool) { if !on { cutAt = Date() } else if let c = cutAt { cutAt = nil; cuts.list = Array((cuts.list + [Cut(t: c.timeIntervalSince1970, seconds: Date().timeIntervalSince(c))]).suffix(300)) } }
    func tested(_ d: Double, _ u: Double) { speeds.list = Array((speeds.list + [Speed(t: Date().timeIntervalSince1970, down: d, up: u)]).suffix(300)) }
    func traffic(_ rx: UInt64, _ tx: UInt64) {
        defer { last = (rx, tx) }
        guard let l = last, rx >= l.rx, tx >= l.tx else { return }
        pendingDown += Double(rx - l.rx); pendingUp += Double(tx - l.tx)
    }
    private var pendingDown = 0.0, pendingUp = 0.0
    func minute() {
        minutes += 1
        if !Prefs.shared.showRate { Net.shared.measure() }
        let day = Energy.stamp.string(from: Date())
        if pendingDown + pendingUp > 0 {
            var u = uses.list.last?.day == day ? uses.list.last! : Use(day: day)
            u.down += pendingDown; u.up += pendingUp; if expensive { u.phone += pendingDown + pendingUp }
            pendingDown = 0; pendingUp = 0
            if uses.list.last?.day == day { uses.list[uses.list.count - 1] = u } else { uses.list = Array((uses.list + [u]).suffix(120)) }
            let cap = optN("net.cap"); if cap > 0, u.phone > cap * 1e9, warnedDay != day { warnedDay = day; Toast.show("personalhotspot", "Déjà \(Fmt.bytes(u.phone)) consommés aujourd'hui sur le téléphone", seconds: 9) }
        }
        let every = optI("net.speedEvery"); if every > 0, !expensive, Net.shared.online, Date().timeIntervalSince1970 - (speeds.list.last?.t ?? 0) > Double(every) * 3600 { Net.shared.test() }
        guard minutes % 5 == 0 else { return }
        prefer(); sites(); heavy()
    }
    private func prefer() {
        let l = optL("net.prefer"); guard !l.isEmpty, Net.shared.located, Status.shared.wifiOn, let now = Net.shared.ssid, l.first != now else { return }
        DispatchQueue.global(qos: .utility).async {
            let seen = Set(((try? NetTools.wifi?.scanForNetworks(withSSID: nil)) ?? []).filter { $0.rssiValue > -70 }.compactMap(\.ssid))
            guard let best = l.first(where: { seen.contains($0) || $0 == now }), best != now else { return }
            Shell.run("/usr/sbin/networksetup", ["-setairportnetwork", NetTools.device, best]) { _ in Net.shared.readCurrent(); Toast.show("wifi", "Passage sur « \(best) »", seconds: 3) }
        }
    }
    private func sites() {
        for s in optL("net.sites") {
            Task { @MainActor in
                let c = await NetTools.site(s), ok = (200..<400).contains(c ?? 0); guard Net.shared.online else { return }
                if !ok, self.down.insert(s).inserted {
                    Toast.show("xmark.icloud", "\(s) ne répond plus" + (c.map { " (erreur \($0))" } ?? ""), seconds: 9)
                } else if ok, self.down.remove(s) != nil {
                    Toast.show("checkmark.icloud", "\(s) est revenu", seconds: 9)
                }
            }
        }
    }
    private func heavy() {
        let limit = optN("net.heavy"); guard limit > 0 else { return }
        Self.perApp { l in
            let now = Dictionary(l.map { ($0.name, $0.up) }, uniquingKeysWith: +)
            for (n, u) in now { if let b = self.apps[n], u - b > limit * 1e6 { Toast.show("arrow.up.circle", "\(n) a envoyé \(Fmt.bytes(u - b)) en 5 minutes", seconds: 9) } }
            self.apps = now
        }
    }
    struct AppUse: Identifiable { let name: String; let down, up: Double; var id: String { name } }
    /// Depuis le lancement de chaque programme.
    static func parse(_ s: String) -> [AppUse] {
        var d: [String: (Double, Double)] = [:]
        for l in s.split(separator: "\n").dropFirst() {
            let p = l.split(separator: ",", omittingEmptySubsequences: false).map(String.init); guard p.count >= 3, let a = Double(p[1]), let b = Double(p[2]) else { continue }
            let n = p[0].replacing(#/\.\d+$/#, with: ""); d[n, default: (0, 0)].0 += a; d[n]!.1 += b
        }
        return d.map { AppUse(name: $0.key, down: $0.value.0, up: $0.value.1) }.filter { $0.down + $0.up > 0 }.sorted { $0.down + $0.up > $1.down + $1.up }
    }
    static func perApp(_ then: @escaping ([AppUse]) -> Void) { Shell.run("/usr/bin/nettop", ["-P", "-L", "1", "-x", "-J", "bytes_in,bytes_out"], timeout: 20) { then(parse(String(decoding: $0 ?? Data(), as: UTF8.self))) } }

    /// Changement de réseau : réseau ouvert, proxy, VPN, portail.
    func changed(_ ssid: String?) {
        NetTools.proxy(ssid)
        guard let ssid else { return }
        let i = NetTools.wifi
        if opt("net.open"), i?.security() == CWSecurity.none { Toast.show("lock.open.trianglebadge.exclamationmark", "« \(ssid) » n'est pas protégé : évite d'y taper des mots de passe", seconds: 9) }
        if opt("net.portal") { DispatchQueue.main.asyncAfter(deadline: .now() + 3) { Task { @MainActor in if await NetTools.captive() { NetTools.portal() } } } }
        let v = optS("net.vpn")
        if !v.isEmpty {
            Net.shared.readVPN()
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                if let x = Net.shared.vpns.first(where: { LauncherModel.fold($0.name) == LauncherModel.fold(v) }) {
                    let want = !optL("net.home").contains(ssid)
                    if x.on != want {
                        Net.shared.toggleVPN(x.id, want); Toast.show("lock.shield", want ? "Réseau inconnu : \(x.name) s'allume" : "Réseau de confiance : \(x.name) s'éteint", seconds: 4)
                    }
                }
            }
        }
    }
    func vpn(_ l: [(id: String, name: String, on: Bool)]) { if l.contains(where: \.on) { if vpnSince == nil { vpnSince = Date() } } else { vpnSince = nil } }
    var vpnTime: String? { vpnSince.map { "connecté depuis " + Fmt.hm(Int(Date().timeIntervalSince($0) / 60)) } }
}
struct NetReport: View {
    @ObservedObject private var s = NetWatch.shared.speeds
    @ObservedObject private var c = NetWatch.shared.cuts
    @ObservedObject private var u = NetWatch.shared.uses
    @StateObject private var apps = Box<[NetWatch.AppUse]>([])
    static func show() { ToolWindow.show("Bilan du réseau", CGSize(width: 640, height: 620)) { NetReport() } }
    var body: some View {
        ScrollView { VStack(alignment: .leading, spacing: 14) {
            Text("Données par jour, en Go").font(.headline)
            Chart(u.list.suffix(30), id: \.day) { BarMark(x: .value("Jour", String($0.day.suffix(5))), y: .value("Go", ($0.down + $0.up) / 1e9), width: .fixed(14)) }.frame(height: 110)
            if let t = u.list.last { Text("Aujourd'hui : ↓ \(Fmt.bytes(t.down)), ↑ \(Fmt.bytes(t.up))" + (t.phone > 0 ? ", dont \(Fmt.bytes(t.phone)) sur le téléphone" : "")) }
            Text("Par app, depuis son lancement").font(.headline)
            ForEach(apps.v.prefix(10)) { a in HStack { Text(a.name); Spacer(); Text("↓ \(Fmt.bytes(a.down))  ↑ \(Fmt.bytes(a.up))").monospacedDigit() } }
            Text("Tests de vitesse, en Mbit/s").font(.headline)
            if s.list.isEmpty { Text("Aucun test pour l'instant.").foregroundStyle(.secondary) }
                Chart(s.list, id: \.t) { x in
                    LineMark(x: .value("Date", Date(timeIntervalSince1970: x.t)), y: .value("Mbit/s", x.down), series: .value("s", "Réception")).foregroundStyle(by: .value("s", "Réception"))
                    LineMark(x: .value("Date", Date(timeIntervalSince1970: x.t)), y: .value("Mbit/s", x.up), series: .value("s", "Envoi")).foregroundStyle(by: .value("s", "Envoi"))
                }.frame(height: 120)
            Text("Coupures").font(.headline)
            if c.list.isEmpty { Text("Aucune coupure relevée.").foregroundStyle(.secondary) }
            ForEach(c.list.suffix(12).reversed(), id: \.t) { x in Text("\(Date(timeIntervalSince1970: x.t).formatted(date: .abbreviated, time: .shortened)) : " + (x.seconds < 90 ? "\(Int(x.seconds)) s" : Fmt.hm(Int(x.seconds / 60)))) }
        }.frame(maxWidth: .infinity, alignment: .leading) }.onAppear { NetWatch.perApp { apps.v = $0 } }
    }
}
struct NetMore: View {
    @ObservedObject private var net = Net.shared
    private func b(_ s: String, _ t: String, _ a: @escaping () -> Void) -> some View {
        Button {
            a()
        } label: {
            VStack(spacing: 4) {
                Image(systemName: s).font(.bulle(size: 15)); Text(t).font(.bulle(size: 9.5)).lineLimit(1).minimumScaleFactor(0.8)
            }.frame(maxWidth: .infinity).frame(height: 48).tile(13)
        }.buttonStyle(PressStyle()).help(t)
    }
    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 8) {
            b("stethoscope", "Diagnostic") { NetTools.diagnose() }; b("waveform.path.ecg", "Signal") { WifiDetail.show() }; b("chart.bar", "Bilan") { NetReport.show() }; b("globe.europe.africa", "IP publique") { NetTools.publicIP() }
            b("server.rack", "DNS") { NetTools.dnsMenu() }; b("list.bullet.rectangle", "Profils") { NetTools.profileMenu() }; b("laptopcomputer.and.iphone", "Appareils") { NetTools.neighbours() }
            b("arrow.up.arrow.down", "Priorité") { NetTools.order() }
        }
        if let v = NetWatch.shared.vpnTime { Text("VPN " + v).font(.bulle(size: 11)).opacity(0.75) }
    }
}
var netCommands: [Command] {
    [cmd("Diagnostic du réseau", "stethoscope", "internet panne wifi box dns") { NetTools.diagnose() },
     cmd("Signal Wi-Fi en direct", "waveform.path.ecg", "canal bande norme bruit") { WifiDetail.show() },
     cmd("Bilan du réseau", "chart.bar", "donnees consommation vitesse coupures journal") { NetReport.show() },
     cmd("Code QR de mon Wi-Fi", "qrcode", "partager") { if let s = Net.shared.ssid { NetTools.share(s) } else { Toast.show("wifi", "Aucun Wi-Fi, ou accès à la position requis") } },
     cmd("Mon adresse IP publique", "globe", "pays operateur fournisseur") { NetTools.publicIP() },
     cmd("Tester la latence vers un site…", "stopwatch", "ping") { NetTools.latency() },
     cmd("Tracer le chemin vers un serveur…", "point.topleft.down.to.point.bottomright.curvepath", "traceroute") { NetTools.trace() },
        cmd("Vérifier qu'un site répond…", "checkmark.icloud", "panne") {
            if let s = Ask.text("Adresse du site", "", "") {
                Task { @MainActor in
                    let c = await NetTools.site(s); Toast.show(c == nil ? "xmark.icloud" : "checkmark.icloud", c.map { "\(s) répond (code \($0))" } ?? "\(s) ne répond pas", seconds: 6)
                }
            }
        },
     cmd("Changer de DNS", "server.rack", "cloudflare") { NetTools.dnsMenu() }, cmd("Profil réseau", "list.bullet.rectangle", "ip fixe") { NetTools.profileMenu() },
     cmd("Appareils du réseau local", "laptopcomputer.and.iphone", "voisins") { NetTools.neighbours() }, cmd("Priorité entre Ethernet et Wi-Fi", "arrow.up.arrow.down", "ordre") { NetTools.order() },
     cmd("Portail de connexion", "rectangle.portrait.and.arrow.right", "hotel gare wifi") { NetTools.portal() },
     cmd("Partager la connexion du Mac", "personalhotspot", "internet") { Run.settings("com.apple.Sharing-Settings.extension") },
        cmd("Allumer ou couper le VPN", "lock.shield", "bascule") {
            Net.shared.readVPN()
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                let v = Net.shared.vpns, w = optS("net.vpn")
                if let x = v.first(where: { $0.name == w }) ?? v.first {
                    Net.shared.toggleVPN(x.id, !x.on); Toast.show("lock.shield", x.on ? "\(x.name) s'éteint" : "\(x.name) s'allume", seconds: 3)
                } else {
                    Toast.show("lock.shield", "Aucun VPN réglé dans macOS")
                }
            }
        }
    ]
    + optPairs("net.shares").map { n, v in cmd("Partage « \(n) »", "externaldrive.connected.to.line.below", "smb serveur") { if let u = URL(string: v), ["smb", "afp", "nfs", "cifs"].contains(u.scheme) { NSWorkspace.shared.open(u) } } }
    + optPairs("net.ssh").map { n, v in cmd("SSH « \(n) »", "terminal", "serveur") { if v.wholeMatch(of: /[A-Za-z0-9._@:-]+/) != nil, let u = URL(string: "ssh://" + v) { NSWorkspace.shared.open(u) } } }
    + optPairs("net.wake").map { n, v in cmd("Réveiller « \(n) »", "power", "wake on lan") { NetTools.wake(n, v) } }
}
/// Vitesse du câble réseau, si l'un est branché.
enum Cable { static func speed() -> String? {
    var h: UnsafeMutablePointer<ifaddrs>?; guard getifaddrs(&h) == 0 else { return nil }; defer { freeifaddrs(h) }
    let w = NetTools.device; var p = h, best: UInt32 = 0, has: Set<String> = []
    while let c = p { let n = String(cString: c.pointee.ifa_name); if n.hasPrefix("en"), n != w, let a = c.pointee.ifa_addr { if a.pointee.sa_family == UInt8(AF_INET) { has.insert(n) } }; p = c.pointee.ifa_next }
    p = h
        while let c = p {
            let n = String(cString: c.pointee.ifa_name)
            if has.contains(n), c.pointee.ifa_addr?.pointee.sa_family == UInt8(AF_LINK), let d = c.pointee.ifa_data?.assumingMemoryBound(to: if_data.self) { best = max(best, d.pointee.ifi_baudrate) }
            p = c.pointee.ifa_next
        }
    return has.isEmpty ? nil : best > 0 ? "Câble, \(best >= 1_000_000_000 ? Fmt.n(Double(best) / 1e9, 2) + " Gbit/s" : "\(best / 1_000_000) Mbit/s")" : "Câble"
} }
