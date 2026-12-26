#if DEBUG
import AppKit
import CoreAudio
import CoreWLAN

/// Essais du son, du Bluetooth et du Wi-Fi sur le vrai matériel : `essai:son:/rapport.txt`, `essai:bluetooth:…`, `essai:wifi:…`.
/// Chaque essai note l'état de départ, le remet à la fin et écrit une ligne par contrôle.
@MainActor enum Essais {
    private static var lines: [String] = [], to = ""
    private static func note(_ s: String) { lines.append(s); try? lines.joined(separator: "\n").write(toFile: to, atomically: true, encoding: .utf8) }
    private static func skip(_ s: String) { note("PASSÉ  \(s)") }
    private static func check(_ ok: Bool, _ s: String) { note((ok ? "OK     " : "ÉCHEC  ") + s) }
    private static func wait(_ s: Double) async { try? await Task.sleep(for: .seconds(s)) }
    private static func until(_ s: Double, _ c: () -> Bool) async -> Bool { let end = Date().addingTimeInterval(s); while Date() < end { if c() { return true }; await wait(0.2) }; return c() }

    static func run(_ what: String) {
        let p = what.split(separator: ":", maxSplits: 1).map { (x: Substring) -> String in String(x) }
        lines = []; to = p.last ?? ""
        Task { @MainActor in
                switch p.first {
                case "son": await sound()
                case "bluetooth": await bluetooth()
                case "wifi": await wifi()
                case "maj": await upgrade()
                case "airpods": await airpods()
                case "ecoute":
                    Bluetooth.shared.refresh(); await wait(3)
                    for d in Bluetooth.shared.devices where d.connected { note("\(d.name) : \(Listening.raw(d.id)), modes proposés \(Listening.modes().map(\.name))") }
                default: break
                }
            note("FIN")
        }
    }

    // MARK: Son

    /// Niveau du son joué par un programme, copié sans être modifié. Zéro quand il ne joue rien.
    private static func level(_ o: AudioObjectID?, _ uid: String) async -> Float {
        guard let o else { return 0 }
        let n = 1024, ring = UnsafeMutablePointer<Float>.allocate(capacity: n), at = UnsafeMutablePointer<Int>.allocate(capacity: 1)
        ring.initialize(repeating: 0, count: n); at.initialize(to: 0)
        var tap: AppTap? = AppTap(process: o, output: uid, gain: 1, listen: (ring, at))
        guard tap != nil else { return -1 }
        await wait(1)
        var sum: Float = 0; for i in 0..<n { sum += ring[i] * ring[i] }
        tap = nil; await wait(0.2)
        ring.deallocate(); at.deallocate()
        return (sum / Float(n)).squareRoot()
    }
    private static func near(_ a: Float, _ b: Float) -> Bool { abs(a - b) <= max(0.004, b * 0.12) }
    private static func f(_ x: Float) -> String { String(format: "%.3f", x) }

    private static func sound() async {
        let s = Sound.shared, st = Status.shared, v0 = Audio.volume, m0 = Audio.muted, out0 = s.output, mic0 = s.micMuted, keys0 = Prefs.shared.mediaKeys, fine0 = opt("sound.fine"), max0 = optN("sound.max")
        note("départ : volume \(f(v0)), muet \(m0), sortie \(s.outputs.first { $0.id == out0 }?.name ?? "?")")
        st.setVolume(0.12); await wait(0.4)
        check(near(Audio.volume, 0.12) && !Audio.muted, "régler le volume à 12 % : \(f(Audio.volume)), muet \(Audio.muted)")
        st.toggleMute(); await wait(0.3); check(Audio.muted, "couper le son"); st.toggleMute(); await wait(0.3); check(!Audio.muted, "remettre le son")

        // Touches : au centième, pour ne pas confondre avec le pas de macOS.
        Prefs.shared.mediaKeys = true; setOpt("sound.fine", true); await wait(0.5)
        let a = Audio.volume; MusicPlus.key(0); await wait(0.5); let b = Audio.volume
        check(abs(b - a - 0.01) < 0.004, "touche volume + : \(f(a)) → \(f(b))"); check(Toast.shared.item?.level != nil, "pastille du volume : \(Toast.shared.item?.text ?? "aucune")")
        MusicPlus.key(1); await wait(0.5); check(abs(Audio.volume - a) < 0.004, "touche volume − : \(f(Audio.volume))")
        MusicPlus.key(7); await wait(0.5); check(Audio.muted, "touche muet"); MusicPlus.key(7); await wait(0.5); check(!Audio.muted, "touche muet, second appui")
        setOpt("sound.fine", fine0); Prefs.shared.mediaKeys = keys0

        setOpt("sound.max", 20.0); Audio.volume = 0.3; await wait(0.8); check(near(Audio.volume, 0.2), "volume maximal à 20 % : 0.300 → \(f(Audio.volume))"); setOpt("sound.max", max0)
        st.setVolume(0.12)

        s.toggleMic(); await wait(0.4); check(s.micMuted != mic0, "couper le micro"); s.toggleMic(); await wait(0.4); check(s.micMuted == mic0, "remettre le micro")

        guard let uid = s.outputs.first(where: { $0.id == out0 })?.uid else { return note("pas de sortie") }
        var allowed: Bool?; Private.audioCapture { allowed = $0 }
        _ = await until(30) { allowed != nil }
        check(allowed == true, "autorisation de capter le son")
        if allowed == true {
            _ = await until(8) { s.readApps(); return s.apps.contains { $0.name == "EssaiSon" } }
            if let app = s.apps.first(where: { $0.name == "EssaiSon" }) {
                let base = await level(app.id, uid); check(base > 0.02, "l'app d'essai joue un son de 1000 Hz : \(f(base))")
                for g in [Float(0.5), 0, 1.5] {
                    s.setGain(app.id, g, save: false); await wait(1.2)
                    let l = await level(Sound.me.first, uid); check(near(l, base * g), "volume de l'app à \(Int(g * 100)) % : \(f(l)), attendu \(f(base * g))")
                }
                s.setGain(app.id, 1, save: false); await wait(1)
                let l = await level(Sound.me.first, uid); check(l < 0.002, "retour à 100 % : Bulle ne rejoue plus rien (\(f(l)))")
                var e = EQ.shared.now; e.on = true; e.gains = [Double](repeating: 0, count: 10); e.gains[5] = -12; EQ.shared.now = e; await wait(1.5)
                let q = await level(Sound.me.first, uid); check(near(q, base * 0.251), "égaliseur, −12 dB à 1000 Hz : \(f(q)), attendu \(f(base * 0.251))")
                e.on = false; EQ.shared.now = e; await wait(0.8)
            } else { check(false, "app d'essai introuvable : \(s.apps.map(\.name))") }
        }
        // Une voie sur deux : la moyenne vaut la moitié du son joué.
        SpeakerTest.run(); await wait(0.7); let l = await level(Sound.me.first, uid); check(l > 0.02, "test des haut-parleurs, côté droit : \(f(l))"); await wait(1.5)
        for k in Ambience.kinds { Ambience.shared.play(k); await wait(0.5); let l = await level(Sound.me.first, uid); check(l > 0.002 && l < 0.5, "ambiance \(k) : \(f(l))") }
        Ambience.shared.stop(); await wait(0.4); let z = await level(Sound.me.first, uid); check(z < 0.002, "ambiance arrêtée : \(f(z))")
        if let other = s.outputs.first(where: { $0.id != out0 }) {
            s.choose(other); check(await until(3) { s.output == other.id }, "changer de sortie vers \(other.name)")
            s.choose(s.outputs.first { $0.id == out0 }!); check(await until(3) { s.output == out0 }, "revenir à la première sortie")
        } else { skip("changer de sortie : une seule sortie branchée") }
        Audio.volume = v0; Audio.muted = m0; await wait(0.4)
        check(near(Audio.volume, v0) && Audio.muted == m0 && s.output == out0 && Prefs.shared.mediaKeys == keys0, "tout est remis : volume \(f(Audio.volume)), muet \(Audio.muted)")
    }

    // MARK: Mise à jour

    /// Cherche puis installe, avec le faux GitHub donné par `--github`. En cas de succès, Bulle se relance et le rapport s'arrête là.
    private static func upgrade() async {
        let u = Upgrade.shared
        u.look(quiet: true); _ = await until(40) { !u.busy }
        note("trouvée : \(u.release?.version ?? "aucune"), état \(u.step)")
        guard u.release != nil else { return }
        u.install(); _ = await until(120) { !u.busy }
        note("après installation : \(u.step)")
    }

    // MARK: Écouteurs

    /// Écouteurs connectés, sinon le casque favori : connexion, batterie, sortie du son, volume d'une app, modes d'écoute.
    private static func airpods() async {
        let b = Bluetooth.shared, s = Sound.shared, v0 = Audio.volume, m0 = Audio.muted
        // Le numéro d'une sortie change à chaque connexion ; son identifiant reste.
        func uid() -> String { s.outputs.first { $0.id == s.output }?.uid ?? "" }
        let out0 = uid()
        b.refresh(); _ = await until(5) { !b.devices.isEmpty }
            guard let d = b.devices.first(where: { $0.connected && ($0.symbol.contains("airpods") || $0.symbol == "headphones") }) ?? b.devices.first(where: { $0.id == Prefs.shared.favoriteDevice })
            else { return check(false, "aucun écouteur") }
        func pods() -> BTDevice? { b.devices.first { $0.id == d.id } }
        let already = d.connected
        note("départ : \(d.name), niveaux \(d.levels), \(already ? "déjà connecté" : "pas connecté"), sortie \(s.outputs.first { $0.uid == out0 }?.name ?? "?"), volume \(f(v0))")
        if already { b.toggle(d.id); _ = await until(15) { b.busy.isEmpty }; await wait(3); check(pods()?.connected == false, "déconnecter : « \(Toast.shared.item?.text ?? "") »") }
        if pods()?.connected != true {
            let t = Date(); b.toggle(d.id); _ = await until(40) { b.busy.isEmpty }; await wait(1)
            guard pods()?.connected == true else { return check(false, "connecter : « \(Toast.shared.item?.text ?? "") » en \(Int(Date().timeIntervalSince(t))) s") }
            check(true, "connecter, en \(Int(Date().timeIntervalSince(t))) s : « \(Toast.shared.item?.text ?? "") »")
        }
        check(await until(20) { b.refresh(); return pods()?.battery != nil }, "batterie : \(pods()?.battery ?? "aucune"), lue \(pods()?.levels ?? []), nom \(pods()?.name ?? "?")")
        _ = await until(12) { s.outputs.contains { $0.bluetooth } }
        guard let air = s.outputs.first(where: { $0.bluetooth }), let mac = s.outputs.first(where: { !$0.bluetooth }) else { return check(false, "les écouteurs ne sont pas dans les sorties : \(s.outputs.map(\.name))") }
        note("sorties proposées : \(s.outputs.count) ; sortie après connexion : \(s.output == air.id ? "écouteurs" : "Mac")")
        s.choose(mac); check(await until(4) { s.output == mac.id }, "passer le son sur le Mac"); await wait(1)
        s.choose(air); check(await until(4) { s.output == air.id }, "passer le son sur les écouteurs"); await wait(1.5)
        let va = Audio.volume, ma = Audio.muted
        Status.shared.setVolume(0.12); await wait(0.6); check(near(Audio.volume, 0.12) || abs(Audio.volume - 0.12) < 0.04, "volume des écouteurs à 12 % : \(f(Audio.volume))")
        _ = await until(6) { s.readApps(); return s.apps.contains { $0.name == "EssaiSon" } }
        if let app = s.apps.first(where: { $0.name == "EssaiSon" }) {
            let base = await level(app.id, air.uid); check(base > 0.02, "l'app d'essai joue dans les écouteurs : \(f(base))")
            s.setGain(app.id, 0.5, save: false); await wait(1.5); let l = await level(Sound.me.first, air.uid); check(near(l, base / 2), "volume de l'app à 50 % : \(f(l)), attendu \(f(base / 2))")
            s.choose(mac); _ = await until(4) { s.output == mac.id }; await wait(2); let k = await level(Sound.me.first, mac.uid); check(near(k, base / 2), "réglage gardé en changeant de sortie : \(f(k))")
            s.choose(air); _ = await until(4) { s.output == air.id }; await wait(1.5)
            s.setGain(app.id, 1, save: false)
        } else { check(false, "app d'essai introuvable") }
        let modes = Listening.modes(), was = modes.first { $0.on }
        note("modes d'écoute : \(modes.map { $0.name + ($0.on ? " (actif)" : "") })")
        if modes.isEmpty { note("réponse de macOS : \(Listening.raw(d.id))") }
        if let was, let other = modes.first(where: { !$0.on }) {
            Listening.set(other.key); check(await until(5) { Listening.modes().first { $0.on }?.key == other.key }, "passer en « \(other.name) »"); await wait(1)
            Listening.set(was.key); check(await until(5) { Listening.modes().first { $0.on }?.key == was.key }, "revenir en « \(was.name) »")
        }
        Audio.volume = va; Audio.muted = ma; await wait(0.4)
        if !already { b.toggle(d.id); _ = await until(15) { b.busy.isEmpty }; await wait(2); check(pods()?.connected == false, "déconnecter") }
        if let back = s.outputs.first(where: { $0.uid == out0 }), uid() != out0 { s.choose(back); _ = await until(4) { uid() == out0 } }
        if uid() == out0 { Audio.volume = v0; Audio.muted = m0; await wait(0.4) }
        check(uid() == out0 && abs(Audio.volume - v0) < 0.04 && Audio.muted == m0, "tout est remis : volume \(f(Audio.volume)), muet \(Audio.muted)")
    }

    // MARK: Bluetooth

    private static func bluetooth() async {
        let b = Bluetooth.shared, st = Status.shared, fav = Prefs.shared.favoriteDevice
        b.refresh(); _ = await until(5) { !b.devices.isEmpty }
        note("départ : allumé \(st.bluetooth), \(b.devices.count) appareils, connectés \(b.devices.filter(\.connected).count)")
        check(!b.devices.isEmpty, "liste des appareils jumelés")
        if let d = b.devices.first(where: { $0.id == fav }), !d.connected {
            let t = Date(); b.toggleFavorite()
            _ = await until(40) { b.busy.isEmpty }; await wait(2)
            let on = b.devices.first { $0.id == fav }?.connected == true
            note((on ? "OK     " : "ABSENT ") + "connecter le casque favori : \(on ? "connecté" : "ne répond pas") en \(Int(Date().timeIntervalSince(t))) s, message « \(Toast.shared.item?.text ?? "") »")
            if on {
                check(await until(12) { b.devices.first { $0.id == fav }?.battery != nil }, "batterie : \(b.devices.first { $0.id == fav }?.battery ?? "aucune")")
                note("sortie du son : \(Sound.shared.outputs.first { $0.id == Sound.shared.output }?.name ?? "?")")
                b.toggleFavorite(); _ = await until(15) { b.busy.isEmpty }; await wait(2)
                check(b.devices.first { $0.id == fav }?.connected == false, "déconnecter le casque favori")
            }
        } else { skip("casque favori absent ou déjà connecté") }
        let on0 = st.bluetooth
        st.toggleBluetooth(); check(await until(6) { Private.bluetooth == !on0 && st.bluetooth == !on0 }, "éteindre le Bluetooth")
        await wait(2)
        st.toggleBluetooth(); check(await until(8) { Private.bluetooth == on0 && st.bluetooth == on0 }, "rallumer le Bluetooth")
        await wait(2); b.refresh(); check(await until(6) { !b.devices.isEmpty }, "la liste revient : \(b.devices.count) appareils")
    }

    // MARK: Wi-Fi

    private static func wifi() async {
        let n = Net.shared, st = Status.shared
        check(n.located, "accès à la position, pour le nom des réseaux")
        n.readCurrent(); _ = await until(5) { n.ssid != nil }
        guard let home = n.ssid else { return check(false, "nom du réseau en cours") }
        func scan() async { n.scan(); _ = await until(25) { !n.scanning } }
        await scan(); check(!n.networks.isEmpty, "recherche : \(n.networks.count) réseaux, dont \(n.networks.filter(\.known).count) connus")
        check(n.networks.first?.ssid == home, "le réseau en cours est en tête")
        // Pas de partage de connexion : il prendrait les données du téléphone.
        if let other = n.networks.first(where: { $0.known && !$0.current && !$0.enterprise && !LauncherModel.fold($0.ssid).contains("iphone") }) {
            n.join(other); _ = await until(40) { n.joining == nil }; await wait(1)
            check(n.failed == nil && CWWiFiClient.shared().interface()?.ssid() == other.ssid, "changer pour un autre réseau connu"); await scan()
        } else { skip("changer de réseau : aucun autre réseau connu à portée") }
        st.toggleWifi(); check(await until(6) { !st.wifiOn }, "éteindre le Wi-Fi"); await wait(2)
        st.toggleWifi(); check(await until(6) { st.wifiOn }, "rallumer le Wi-Fi")
        check(await until(30) { CWWiFiClient.shared().interface()?.ssid() != nil }, "macOS se reconnecte seul")
        await scan()
        if CWWiFiClient.shared().interface()?.ssid() != home, let h = n.networks.first(where: { $0.ssid == home }) { n.join(h); _ = await until(40) { n.joining == nil } }
        await wait(1); check(CWWiFiClient.shared().interface()?.ssid() == home, "retour sur le réseau de départ")
        check(await until(20) { n.online }, "internet est revenu")
    }
}
#endif
