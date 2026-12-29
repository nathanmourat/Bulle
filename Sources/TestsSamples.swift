#if DEBUG
import AppKit
import SwiftUI

/// Fenêtres remplies avec des données d'exemple, pour relire la mise en page : Bulle --album <dossier> "outils:Exemple : carte|Exemple : jauge".
enum TestsSamples {
    /// À côté des images : l'album ne laisse rien ailleurs.
    private static let top = (Album.folder ?? FileManager.default.temporaryDirectory).appending(path: "exemples")
    private static func write(_ p: String, _ kb: Int) {
        let u = top.appending(path: p)
        try? FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? Data((0..<kb * 1024).map { UInt8(truncatingIfNeeded: $0 &* 131 &+ $0 >> 7) }).write(to: u)
    }
    static var commands: [Command] {
        guard Album.folder != nil, Album.probe == nil else { return [] }
        return [
            cmd("Exemple : carte", "eye") {
                try? FileManager.default.removeItem(at: top)
                for (p, kb) in [
                    ("Films/voyage.mov", 5200), ("Films/anniversaire.mp4", 2600), ("Photos/2026/plage.heic", 900), ("Photos/2026/volcan.heic", 1100),
                    ("Photos/2025/fête.jpg", 700),
                    ("Cours/Énergie/tp solaire.pdf", 1500), ("Cours/Énergie/mesures.csv", 600), ("Cours/Thermique/cours.pdf", 1900),
                    ("Code/simulateur/target/debug", 2100),
                    ("Code/site/node_modules/paquets", 1400), ("Archives/ancien mac.zip", 1700), ("machine virtuelle.dmg", 3100), ("notes.txt", 40),
                    ("liste.txt", 20), ("a.txt", 9)
                ] { write(p, kb) }
                let m = DiskMap()
                m.read(top.path)
                _ = TestsCode.until { m.state == .ready }
                m.picked = 1
                ToolWindow.show("Carte de l'espace disque", CGSize(width: 860, height: 620)) { DiskMapView(m: m) }
            },
            cmd("Exemple : nettoyage", "eye") {
                try? FileManager.default.removeItem(at: top)
                for (p, kb) in [
                    ("simulateur/Cargo.toml", 1), ("simulateur/target/debug/app", 2300), ("site/package.json", 1), ("site/node_modules/a/index.js", 1400),
                    ("tp/calcul.py", 1),
                    ("tp/__pycache__/calcul.pyc", 30), ("tableau/CMakeLists.txt", 1), ("tableau/build/main.o", 640)
                ] { write(p, kb) }
                let m = CleanerModel()
                TestsDisk.with(["o.dev.roots": top.path]) {
                    m.look()
                    _ = TestsCode.until { !m.busy }
                    m.chosen = Set(m.list.prefix(2).map(\.path))
                    ToolWindow.show("Dossiers de compilation", CGSize(width: 720, height: 540)) { CleanerView(m: m) }
                }
            },
            cmd("Exemple : regex", "eye") {
                let l = RegexLab(#"(\d+(?:,\d+)?)\s?(?<unite>k?Wh?)"#, "Pointe : 4,5 kW à 13 h.\nTalon : 310 W la nuit.\nJournée : 38,2 kWh au total.")
                l.template = "$1 [$2]"
                _ = TestsCode.until { !l.out.replaced.isEmpty }
                ToolWindow.show("Testeur d'expressions régulières", CGSize(width: 760, height: 620)) { RegexView(l: l) }
            },
            cmd("Exemple : json", "eye") {
                let l = JSONLab(#"[{"ville":"Saint-Denis","pv":{"kWc":3,"inclinaison":15}},{"ville":"Lyon","pv":{"kWc":6.5,"inclinaison":35}}]"#, .csv)
                _ = TestsCode.until { !l.result.isEmpty }
                ToolWindow.show("JSON et CSV", CGSize(width: 860, height: 560)) { JSONLabView(l: l) }
            },
            cmd("Exemple : terminal", "eye") {
                let t = Drawer.shared.term
                t.start(in: "/usr/share", columns: 96)
                _ = TestsCode.until { t.text.contains("% ") }
                t.send("ls -d s* | head -5; echo \"Total : $((3 * 14)) kWh\"")
                _ = TestsCode.until { t.text.contains("\nTotal") && t.idle }
                Drawer.shared.open(.terminal)
                Drawer.shared.sample(.left)
                Album.add("Tiroir étroit", CGSize(width: 420, height: 420), DrawerFrame(d: Drawer.shared))
            },
            cmd("Exemple : tiroir", "eye") {
                Note.shared.text = "Oral lundi à 10 h\n- relire les diapos 4 à 9\n- apporter l'adaptateur"
                for (s, w, h) in [(Drawer.Side.top, 760.0, 330.0), (.right, 460, 600)] {
                    let d = Drawer()
                    d.kind = .note
                    d.sample(s)
                    Album.add("Tiroir sorti", CGSize(width: w, height: h), DrawerFrame(d: d))
                }
            },
            cmd("Exemple : conflits", "eye") {
                CustomKeys.shared.list = [
                    CustomKey(name: "Ouvrir mes notes", key: Action.search.shortcut.key, mods: Action.search.shortcut.mods, deed: "Notes")
                ]
                KeyWatch.shared.look()
                _ = TestsCode.until { !KeyWatch.shared.list.isEmpty }
                ClashView.show()
            },
            cmd("Exemple : page raccourcis", "eye") {
                SettingsTab.shared.v = .keys
                Album.add(
                    "Réglages : raccourcis", CGSize(width: 900, height: 660), SettingsView().background(Color(nsColor: .windowBackgroundColor)),
                    seconds: 0.4)
            },
            cmd("Exemple : conflit du tiroir", "eye") {
                // Pour cette image seulement : rien ne s'écrit dans les vraies préférences.
                TestsDisk.with(["o.drawer.key": "⌃⌥V"]) {
                    Album.add(
                        "Réglages : tiroir", CGSize(width: 640, height: 260),
                        Form { ForEach(["dock.second", "drawer.key", "drawer.what"], id: \.self) { id in Opts.byID[id].map { OptRow(o: $0) } } }
                            .formStyle(.grouped).background(Color(nsColor: .windowBackgroundColor)), seconds: 0.8)
                }
            },
            cmd("Exemple : suivi", "eye") {
                let p = Process()
                p.executableURL = URL(fileURLWithPath: "/bin/sleep")
                p.arguments = ["60"]
                try? p.run()
                Follow.shared.add(p.processIdentifier)
                let l = FollowList()
                l.sample([
                    ("python3 simulation.py", 98.0, 4210.0), ("cargo build", 71, 95), ("node serveur.js", 2, 90_000),
                    ("simpleFoam -parallel", 310, 12_400)
                ])
                ToolWindow.show("Suivre un programme", CGSize(width: 580, height: 540)) { FollowView(l: l) }
                p.terminate()
            },
            cmd("Exemple : jauge", "eye") {
                let p = Process()
                p.executableURL = URL(fileURLWithPath: "/bin/sleep")
                p.arguments = ["60"]
                try? p.run()
                Follow.shared.add(p.processIdentifier)
                defer { Follow.shared.remove(p.processIdentifier); p.terminate() }
                AppMarks.shared.set(mic: ["/System/Applications/Mail.app"])
                AppMarks.shared.set(gains: ["/System/Applications/Music.app": 0.45])
                let a = WheelGauge.sample("Musique", 0.45), b = WheelGauge.sample("Calculette", nil)
                Album.add(
                    "Molette et marques", CGSize(width: 520, height: 260),
                    VStack(spacing: 0) {
                        HStack {
                            WheelGaugeView(g: a); WheelGaugeView(g: b)
                        }
                        HStack(spacing: 14) {
                            ForEach(["Mail", "Music", "Notes"], id: \.self) { n in
                                let p = "/System/Applications/\(n).app"
                                AppIcon(
                                    app: DockApp(id: p, path: p, name: n, icon: NSWorkspace.shared.icon(forFile: p), pinned: true, running: true),
                                    size: 84, launching: false, windows: 1, edge: .bottom)
                            }
                        }
                        FollowPiece().padding(.top, 12)
                    }.foregroundStyle(.white).environment(\.colorScheme, .dark))
            },
            cmd("Exemple : disque retenu", "eye") {
                write("clé/rapport.txt", 1)
                let p = Process(), m = Holders()
                p.executableURL = URL(fileURLWithPath: "/usr/bin/tail")
                p.arguments = ["-f", top.appending(path: "clé/rapport.txt").path]
                p.standardOutput = FileHandle.nullDevice
                try? p.run()
                m.look(top.appending(path: "clé"))
                _ = TestsCode.until { !m.list.isEmpty }
                ToolWindow.show("Qui utilise ce fichier ou ce disque", CGSize(width: 620, height: 460)) { HoldersView(m: m) }
                p.terminate()
            },
            cmd("Exemple : empreinte", "eye") {
                write("installateur.dmg", 200)
                let l = HashLab()
                l.read(top.appending(path: "installateur.dmg"))
                _ = TestsCode.until { !l.hash.isEmpty }
                l.given = l.hash
                ToolWindow.show("Empreinte d'un fichier", CGSize(width: 560, height: 290)) { HashView(l: l) }
            }
        ]
    }
}
#endif
