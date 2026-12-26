#if DEBUG
import AppKit

/// Bulle --tests : vérifie la logique sans ouvrir l'interface ni toucher aux réglages.
enum Tests {
    static func run() -> Never {
        setbuf(stdout, nil)
        var failed = 0, total = 0
        func same<T: Equatable>(_ a: T, _ b: T, _ name: String) { total += 1; if a != b { failed += 1; print("ÉCHEC \(name) : \(a) au lieu de \(b)") } }
        func calc(_ s: String, _ r: String?) { same(Calc.answer(s)?.text.replacingOccurrences(of: "\u{202f}", with: " "), r, s) }

        calc("2+3*4", "14"); calc("12*3,5", "42"); calc("(1+2)^3", "27"); calc("5 kWh en MJ", "18 MJ"); calc("100 °C en °F", "212 °F"); calc("sqrt(16)", "4")
        calc("2(3+4)", "14"); calc("20%*50", "10"); calc("1/0", nil); calc("log10(1000)", "3"); calc("cos(0)+0", "1"); calc("exp(0)", "1")
        calc("safari", nil); calc("5 g", nil); calc("g", nil); calc("h", nil); calc("e", nil); calc("notes", nil); calc("R*300", "2 494,338785")
        calc("5*g", "49,03325"); calc("hbar/h*2*pi", "1"); calc("Na*kB/R", "1"); calc("mu0*eps0*c^2", Calc.answer("mu0*eps0*c^2")?.text)
        same(abs((Double(Calc.answer("mu0*eps0*c^2")!.copy.replacingOccurrences(of: ",", with: ".")) ?? 0) - 1) < 1e-8, true, "mu0·eps0·c² = 1")
        Calc.last = 21; calc("ans*2", "42"); calc("rep+1", "22")

        same(Currency.code("€"), "EUR", "€"); same(Currency.code("usd"), "USD", "usd"); same(Currency.code("abc"), nil, "abc")
        same(Countdown.parse("12 min pâtes")?.label, "pâtes", "nom du minuteur"); same(Countdown.parse("12 min pâtes")?.minutes, 12, "durée")
        same(Countdown.parse("minuteur 5")?.minutes, 5, "minuteur 5"); same(Countdown.parse("1h30 révisions")?.minutes, 90, "1h30")
        same(Countdown.parse("90 min en h") == nil, true, "conversion, pas minuteur"); same(Countdown.parse("minecraft") == nil, true, "minecraft"); same(Countdown.format(3725), "1:02:05", "format")

        // Export puis import, dans un domaine à part : les vrais réglages ne sont pas touchés.
        let dom = "bulle.essai.export", ud = UserDefaults(suiteName: dom)!
        ud.removePersistentDomain(forName: dom)
        ud.set(64.0, forKey: "iconSize"); ud.set(3, forKey: "relances")
        let file = try? Prefs.pack(ud, dom)
        ud.set(40.0, forKey: "iconSize"); ud.set("Lyon", forKey: "city"); ud.set(9, forKey: "relances")
        if let d = file.flatMap(Prefs.unpack) { Prefs.restore(d, ud, dom) }
        same(ud.double(forKey: "iconSize"), 64, "import : valeur rendue"); same(ud.string(forKey: "city"), nil, "import : ajout effacé")
        same(ud.integer(forKey: "relances"), 9, "import : suivi interne gardé"); same(Prefs.unpack(Data("non".utf8)) == nil, true, "import : fichier étranger refusé")
        ud.removePersistentDomain(forName: dom)

        same(AppMenus.modifiers(0), .command, "menus : ⌘"); same(AppMenus.modifiers(3), [.command, .shift, .option], "menus : ⌥⇧⌘")
        same(AppMenus.modifiers(12), .control, "menus : ⌃ sans ⌘"); same(AppMenus.key(36), "\r", "menus : retour"); same(AppMenus.key(0), nil, "menus : touche à caractère")
        same(AppMenus.variant(1, of: 0), false, "menus : Rétablir visible"); same(AppMenus.variant(2, of: 0), true, "menus : Tout fermer avec ⌥"); same(AppMenus.variant(8, of: 8), false, "menus : sans raccourci")

        // GIF de 4 × 2 : fond rouge, puis un seul pixel bleu repeint, comme les GIF allégés du web.
        let gif = FileManager.default.temporaryDirectory.appending(path: "bulle-essai.gif")
        try? Data(base64Encoded: "R0lGODlhBAACAPEAAP8AAAAA/wD/AAAAACH5BAQAAAAALAAAAAAEAAIAAAIHBEEQBEEQBQAh+QQEGQAAACwDAAAAAQABAAACAkwBADs=")!.write(to: gif)
        let pic = Picture(gif)
        same(pic?.delays, [0.1, 0.25], "gif : durées, 0 devient 0,1 s"); same(pic?.ratio, 2, "gif : proportions"); same(pic?.weight(1000), 64, "gif : poids en mémoire"); same(pic?.fit(1000), 1000, "gif : court, gardé en mémoire")
        func pixel(_ i: CGImage?, _ x: Int) -> [UInt8] {
            var px = [UInt8](repeating: 0, count: 4 * 8)
            guard let i, let c = CGContext(data: &px, width: 4, height: 2, bitsPerComponent: 8, bytesPerRow: 16, space: i.colorSpace ?? CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return [] }
            c.interpolationQuality = .none
            c.draw(i, in: CGRect(x: 0, y: 0, width: 4, height: 2))
            return Array(px[(x * 4)..<(x * 4 + 3)])
        }
        same(pixel(pic?.frame(1, 4), 3), [0, 0, 255], "gif : pixel repeint"); same(pixel(pic?.frame(1, 4), 0), [255, 0, 0], "gif : le reste de l'image est gardé")
        try? Data("<svg xmlns='http://www.w3.org/2000/svg' width='30' height='10'><rect width='30' height='10' fill='red'/></svg>".utf8).write(to: gif.deletingPathExtension().appendingPathExtension("svg"))
        let svg = Picture(gif.deletingPathExtension().appendingPathExtension("svg"))
        same(svg?.ratio, 3, "svg : proportions"); same(svg?.frame(0, 300)?.width, 300, "svg : dessiné à la taille voulue")
        try? Data("non".utf8).write(to: gif); same(Picture(gif) == nil, true, "fichier qui n'est pas une image")
        for e in ["gif", "svg"] { try? FileManager.default.removeItem(at: gif.deletingPathExtension().appendingPathExtension(e)) }
        var wi = ImageWidget(name: "", file: "", ratio: 2)
        wi.resize(5000, limit: CGSize(width: 1000, height: 300)); same(wi.size, CGSize(width: 600, height: 300), "widget : pas plus grand que l'écran")
        wi.shape = .circle; wi.resize(10, limit: CGSize(width: 1000, height: 300)); same(wi.size, CGSize(width: 48, height: 48), "widget : taille minimale")

        let t = Countdown.shared
        Countdown.silent = true
        t.start(minutes: 0.03, label: "Court"); t.start(minutes: 5, label: "Long")
        RunLoop.main.run(until: Date().addingTimeInterval(1)); same(t.items.count, 2, "deux minuteurs en cours"); same(t.finished, nil, "pas fini trop tôt")
        RunLoop.main.run(until: Date().addingTimeInterval(1.6)); same(t.finished, "Court", "fin annoncée"); same(t.items.map(\.label), ["Long"], "l'autre continue")
        t.cancel(t.items[0].id); same(t.items.isEmpty, true, "annulation")

        func at(_ day: Int, _ h: Int, _ m: Int = 0) -> Date { Calendar.current.date(from: DateComponents(year: 2026, month: 9, day: day, hour: h, minute: m))! }      // le 7 est un lundi
        var r = ProfileRule()
        same(r.matches(at(7, 10), ssid: "x"), false, "règle vide"); r.hours = true; r.from = 480; r.to = 1080
        same(r.matches(at(7, 8), ssid: nil), true, "8 h"); same(r.matches(at(7, 18), ssid: nil), false, "18 h"); same(r.matches(at(6, 10), ssid: nil), false, "dimanche")
        r.from = 1320; r.to = 360; same(r.matches(at(7, 23), ssid: nil), true, "nuit"); same(r.matches(at(7, 12), ssid: nil), false, "midi, plage de nuit")
        r.ssid = "Fac"; same(r.matches(at(7, 23), ssid: "Maison"), false, "autre Wi-Fi"); same(r.matches(at(7, 23), ssid: "Fac"), true, "bon Wi-Fi")

        // Un profil de la version 2 (sans groupes ni règle) doit se relire.
        let old = Data(#"[{"id":"4B1F0B0E-0F0B-4D55-9F54-0E7C5C1A2B3C","name":"Perso","apps":["/a.app"],"folders":["/d"]}]"#.utf8)
        same((try? JSONDecoder().decode([Profile].self, from: old))?.first?.folders, ["/d"], "profil v2")

        let h = DockHover(); h.length = 1715; h.status = 200; h.mouse = 300; h.amp = 1
        for n in [3, 12, 30] {
            let units: [CGFloat] = [1] + (0..<n).map { $0 % 5 == 4 ? 0.3 : 1 } + [1], l = DockLayout(units: units, hover: h)
            same(l.length <= h.length, true, "largeur avec \(n) apps"); same(l.index(at: l.middle(2)), 2, "case sous le curseur"); same(l.index(at: 0), nil, "bord")
            for x in stride(from: DockLayout.padH, to: l.baseLength - l.status - DockLayout.padH, by: 7) {
                h.mouse = x
                let m = DockLayout(units: units, hover: h), i = m.index(at: x)!
                let left = m.offset + (m.baseLength - m.length) / 2 + m.center(i) - m.width(i) / 2
                if x < left - 0.01 || x > left + m.width(i) + 0.01 { same(x, left, "icône \(i) sous le curseur (\(n) apps)") }
            }
            h.mouse = 300
        }
        same(Shortcut(key: 49, mods: Shortcut.carbon([.control, .option])).label, "⌃⌥Espace", "raccourci")
        for l in ["V", "N", "T", "M", "H", "D", "P", "C", "U", "I", "J", "K", "W"] { same(Shortcut(key: Shortcut.key(l), mods: 0).label, l, "touche \(l)") }
        let all = Action.allCases.map(\.shortcut).filter { $0.key >= 0 }
        same(all.enumerated().contains { i, s in all.dropFirst(i + 1).contains(s) }, false, "raccourcis en double")
        print("\(total - failed)/\(total) tests réussis")
        exit(failed == 0 ? 0 : 1)
    }
}
#endif
