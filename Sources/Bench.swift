#if DEBUG
import AppKit
import Metal
import QuartzCore
import SwiftUI

/// Pendant un essai, rien ne se voit à l'écran : toute fenêtre reste transparente, où qu'elle s'ouvre et quoi qu'elle demande.
enum Unseen {
    private(set) static var on = false
    static func start() {
        guard !on else { return }; on = true
        for (a, b) in [
            (#selector(setter: NSWindow.alphaValue), #selector(NSWindow.unseenAlpha(_:))), (#selector(NSWindow.orderFrontRegardless), #selector(NSWindow.unseenFront)),
            (#selector(NSWindow.makeKeyAndOrderFront(_:)), #selector(NSWindow.unseenKey(_:))), (#selector(NSWindow.orderFront(_:)), #selector(NSWindow.unseenOrder(_:))),
            (#selector(NSWindow.orderBack(_:)), #selector(NSWindow.unseenBack(_:))), (#selector(NSWindow.order(_:relativeTo:)), #selector(NSWindow.unseenPlace(_:_:)))
        ] { if let x = class_getInstanceMethod(NSWindow.self, a), let y = class_getInstanceMethod(NSWindow.self, b) { method_exchangeImplementations(x, y) } }
    }
}
extension NSWindow {
    // Les méthodes sont échangées : chacune appelle ici celle de macOS.
    @objc fileprivate func unseenAlpha(_ v: CGFloat) { unseenAlpha(0) }
    @objc fileprivate func unseenFront() { alphaValue = 0; unseenFront() }
    @objc fileprivate func unseenKey(_ s: Any?) { alphaValue = 0; unseenKey(s) }
    @objc fileprivate func unseenOrder(_ s: Any?) { alphaValue = 0; unseenOrder(s) }
    @objc fileprivate func unseenBack(_ s: Any?) { alphaValue = 0; unseenBack(s) }
    @objc fileprivate func unseenPlace(_ m: NSWindow.OrderingMode, _ n: Int) { alphaValue = 0; unseenPlace(m, n) }
}

/// Mesures sans le dock, pour comparer deux versions de Bulle : `Bulle --mesures …`.
enum Bench {
    static func wait(_ s: Double) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }
    static var megabytes: Double { Cost.usage.memory / 1_048_576 }
    /// Surfaces des fenêtres affichées. macOS en garde environ 47 Mo un moment après leur fermeture, puis les reprend : comptées à part.
    static var graphics: Double {
        var i = task_vm_info_data_t(), n = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / 4)
        _ = withUnsafeMutablePointer(to: &i) { $0.withMemoryRebound(to: integer_t.self, capacity: Int(n)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &n) } }
        return Double(i.ledger_tag_graphics_footprint) / 1_048_576
    }
    static var steady: Double { megabytes - graphics }
    static func window(_ v: NSView, _ size: CGSize) -> NSWindow {
        let w = NSWindow(contentRect: NSRect(origin: CGPoint(x: -30_000, y: -30_000), size: size), styleMask: .borderless, backing: .buffered, defer: false)
        w.isReleasedWhenClosed = false
        w.contentView = v
        return w
    }

    static func run(_ a: [String]) -> Never {
        NSApplication.shared.setActivationPolicy(.prohibited)
        Countdown.silent = true
        switch a.first {
        case "gif": if let f = a[safe: 1] { gif(URL(fileURLWithPath: f), Int(a[safe: 2] ?? "") ?? 996) }
        case "panneaux": OptRows.first = .max; panels(references: a.contains("--references"))
        case "usure": OptRows.first = .max; wear(Int(a[safe: 1] ?? "") ?? 24)
        case "loupe": magnify(Int(a[safe: 1] ?? "") ?? 40)
        case "docks": docks(Int(a[safe: 1] ?? "") ?? 12)
        case "repos": rest(Int(a[safe: 1] ?? "") ?? 0, Int(a[safe: 2] ?? "") ?? 1)
        case "lignes": lines()
        case "cherche":
            let m = LauncherModel.shared; m.loadApps(); wait(4); print(m.apps.count, "apps,", m.extras.count, "en plus")
            for q in a.dropFirst() where !q.hasPrefix("--") {
                let t = CACurrentMediaTime(); m.query = q; let d = (CACurrentMediaTime() - t) * 1000
                print("\(q) (\(Fmt.n(d, 2)) ms) : " + m.results.prefix(7).map { ($0.kind == .app ? "" : "[") + $0.name.prefix(26) + ($0.kind == .app ? "" : "]") }.joined(separator: ", "))
            }
        case "frappe": typing(Int(a[safe: 1] ?? "") ?? 6)
        case "gros": heavy()
        case "clics": Clicks.run()
        case "assistant": assistant()
        default: print("Mesure inconnue")
        }
        exit(0)
    }

    /// Les points d'un calque dessinés par la puce graphique, comme à l'écran, sans autorisation de capture. Première ligne en bas.
    static func pixels(_ layer: CALayer, _ w: Int, _ h: Int) -> [UInt8] {
        var bytes = [UInt8](repeating: 0, count: w * h * 4)
        guard let gpu = MTLCreateSystemDefaultDevice(), let queue = gpu.makeCommandQueue() else { return bytes }
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: w, height: h, mipmapped: false)
        d.usage = [.renderTarget, .shaderRead]
        d.storageMode = .shared
        guard let t = gpu.makeTexture(descriptor: d) else { return bytes }
        let r = CARenderer(mtlTexture: t, options: [kCARendererMetalCommandQueue: queue, kCARendererColorSpace: CGColorSpace(name: CGColorSpace.sRGB)!])
        r.layer = layer
        r.bounds = CGRect(x: 0, y: 0, width: w, height: h)
        CATransaction.flush()
        r.beginFrame(atTime: CACurrentMediaTime(), timeStamp: nil)
        r.addUpdate(r.bounds)
        r.render()
        r.endFrame()
        if let b = queue.makeCommandBuffer() { b.commit(); b.waitUntilCompleted() }
        t.getBytes(&bytes, bytesPerRow: w * 4, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0)
        return bytes
    }
    /// Écart moyen, de 0 à 1, entre une image et la même rangée pour la puce graphique.
    static func compactGap(_ i: CGImage, weight: Int) -> Double {
        func draw(_ c: Any) -> [UInt8] {
            let l = CALayer()
            l.frame = CGRect(x: 0, y: 0, width: 128, height: 96)
            l.contents = c
            return pixels(l, 128, 96)
        }
        let a = draw(i), b = draw(Compact(weight: weight).pack(i))
        guard a.contains(where: { $0 > 0 }) else { return 1 }
        return zip(a, b).reduce(0.0) { $0 + abs(Double($1.0) - Double($1.1)) } / Double(a.count) / 255
    }

    /// Mémoire et processeur d'une image animée, selon la façon de la lire.
    static func gif(_ file: URL, _ pixels: Int) {
        let size = CGSize(width: CGFloat(pixels) / 2, height: CGFloat(pixels) / 2)
        wait(1)
        let before = Cost.usage
        let v = PictureView(frame: CGRect(origin: .zero, size: size)), w = window(v, size)
        w.setFrameOrigin(.zero); w.level = .init(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) + 1); w.orderBack(nil)
        v.load(Picture(file), pixels: pixels, file: file)
        wait(4)
        let a = Cost.usage
        wait(10)
        let b = Cost.usage
        print("vidéo \(opt("lab.movie")) : \(v.kind), \(Int((b.memory - before.memory) / 1_048_576)) Mo, \(Fmt.n((b.cpu - a.cpu) * 10, 3)) % d'un cœur")
    }

    // MARK: Assistant

    /// Demandes écrites comme on parle, avec les commandes attendues. Le modèle doit en trouver au moins 80 %.
    private static let wishes: [(String, [String])] = [
        ("verrouille mon mac s'il te plaît", ["Verrouiller l'écran"]), ("je veux vider la poubelle", ["Vider la corbeille…"]),
        ("coupe le wifi", ["Activer ou couper le Wi-Fi"]), ("mets l'ordinateur en veille", ["Mettre en veille"]),
        ("montre moi le bureau", ["Afficher le bureau"]), ("copie le texte qui est à l'écran", ["Copier le texte d'une zone de l'écran"]),
        ("coupe mon micro", ["Couper ou activer le micro"]), ("je veux réviser mes fiches", ["Fiches de révision"]),
        ("corrige les fautes du texte sélectionné", ["Corriger le texte sélectionné"]), ("fais un résumé du texte que j'ai copié", ["Résumer le texte copié"]),
        ("ouvre le tableau périodique", ["Tableau périodique"]), ("lance un minuteur de 10 minutes", ["Minuteur de 10:00"]),
        ("change de réseau wifi", ["Choisir un réseau Wi-Fi"]), ("ouvre les réglages du bluetooth", ["Ouvrir le réglage « Bluetooth »"]),
        ("je veux un diagramme de bode", ["Diagramme de Bode"]), ("redémarre le mac", ["Redémarrer…"]),
        ("ouvre l'égaliseur du son", ["Égaliseur"]), ("coupe le micro et verrouille l'écran", ["Couper ou activer le micro", "Verrouiller l'écran"]),
        // Écrites après coup, sans retoucher le code ensuite.
        ("je voudrais voir toutes mes notes", ["Notes"]), ("lance un chronomètre", ["Chronomètre"]), ("transforme mon texte copié en fiches de révision", ["Créer des fiches depuis le texte copié"]),
        ("pose une question à mon cours en pdf", ["Poser une question à un document…"]), ("éteins l'ordinateur", ["Éteindre…"]), ("affiche les constantes physiques", ["Constantes physiques"]),
        ("je veux changer de fond d'écran depuis les réglages", ["Ouvrir le réglage « Fond d'écran »"]), ("montre mes captures récentes", ["Bibliothèque de captures"]),
        ("commande une pizza à la livraison", []), ("quelle est la capitale du pérou", []),
    ]
    private static func assistant() {
        guard Brain.ready else { print(Brain.missing); exit(2) }
        Task { @MainActor in
            var good = 0, listed = 0, t = Date(), slow = 0.0
            for (q, want) in wishes {
                t = Date()
                let near = Wish.near(q).map(\.name); let got: [String]; do { got = try await Wish.understand(q).steps.map(\.name) } catch { got = ["ERREUR \(error)"] }
                slow = max(slow, Date().timeIntervalSince(t))
                if want.allSatisfy({ near.contains($0) || $0.hasPrefix("Minuteur") }) { listed += 1 } else { print("  hors liste : « \(q) » → \(near.prefix(6))") }
                if got == want { good += 1 } else { print("  « \(q) » → \(got) au lieu de \(want)") }
            }
            print("commandes : \(good)/\(wishes.count) justes, \(listed) dans la liste courte, \(Fmt.n(slow, 1)) s au plus")
                func show(_ n: String, _ f: () async throws -> String) async {
                    let t = Date(); let r: String; do { r = try await f() } catch { r = "ERREUR \(Brain.say(error)) \(error)" }; print("\n[\(n), \(Fmt.n(Date().timeIntervalSince(t), 1)) s]\n\(r)")
                }
            let letter = "Salut, sa te dit de venir manger à la maison jeudi a 19h30 ? On habite au 12 rue des Lilas. Il y auras aussi Paul et Léa. Ils on dit qu'ils ramenait le dessert !"
            await show("correction") { try await Assistant.correct(letter) }
            await show("plus formel") { try await Assistant.apply(.formal, letter) }
            await show("événement") { try await Assistant.meeting(letter).map { "\($0.title) | \($0.start.formatted()) | \($0.minutes) min | \($0.place)" } ?? "rien" }
            let course = ["Un panneau photovoltaïque convertit la lumière en courant continu. Son rendement courant est de 20 à 23 %. La puissance crête se mesure sous 1000 W/m² et à 25 °C.",
                          "La tension d'une cellule en silicium baisse d'environ 0,3 % par degré au-dessus de 25 °C. Un panneau chaud produit donc moins.",
                          "L'onduleur transforme le courant continu en courant alternatif. Il cherche en permanence le point de puissance maximale : c'est la fonction MPPT.",
                          "La garantie de production est souvent de 25 ans. Le nettoyage annuel suffit dans la plupart des régions."].enumerated().map { Paper.Page(number: $0.offset + 1, text: $0.element) }
            for q in ["À quoi sert l'onduleur ?", "Combien de tension perd une cellule par degré ?", "Quel est le prix d'un panneau ?"] {
                await show(q) { try await Assistant.question(q, course).map { "\($0.answer) | page \($0.page) | « \($0.quote) »" } ?? "introuvable" }
            }
            await show("fiches") { var l: [String] = []; for p in course.prefix(3) { l += try await Assistant.drafts(p).map { "\($0.front) → \($0.back)" } }; return l.joined(separator: "\n") }
            await show("résumé") { try await Assistant.apply(.short, course.map(\.text).joined(separator: "\n")) }
            exit(good * 10 >= wishes.count * 8 ? 0 : 1)
        }
        RunLoop.main.run()
    }

    // MARK: Temps d'ouverture et mémoire

    /// Milliseconde pour construire et dessiner une vue, la plus rapide de trois.
    private static func open(_ size: CGSize, _ v: AnyView, times: Int = 3) -> Double {
        var best = Double.infinity
        for _ in 0..<times {
            autoreleasepool {
                let t = CACurrentMediaTime(), h = NSHostingView(rootView: v.frame(width: size.width, height: size.height))
                h.sizingOptions = []
                let w = window(h, size)
                // Comme à l'écran. Copier la vue en image coûtait 19 ms par interrupteur et faussait la mesure.
                h.layoutSubtreeIfNeeded(); w.orderFrontRegardless(); w.displayIfNeeded(); CATransaction.flush()
                best = min(best, (CACurrentMediaTime() - t) * 1000)
                w.orderOut(nil); w.contentView = nil
            }
        }
        wait(0.01)
        return best
    }
    private static func all(settings: (Int) -> Bool = { _ in true }, _ see: (String, CGSize, AnyView) -> Void) {
        withoutActuallyEscaping(see) { see in
            Album.probe = see
            for p in [ControlModel.Page.main, .sound, .battery, .timers, .note, .system] {
                ControlModel.shared.page = p
                Album.add("Centre : \(p)", ControlView.size, ControlView())
            }
            LauncherModel.shared.shown = true
            for q in ["", "230 V * 16 A en kW", "reglages", "conjuguer aller"] {
                LauncherModel.shared.query = q
                Album.add("Recherche : \(q.isEmpty ? "vide" : q)", LauncherFrame.size, LauncherView())
            }
            for d in Album.tools { Deed.find(d)?.run() }
            for (i, g) in Opts.groups.enumerated() where !g.list.isEmpty && g.name != widgetOptions.name && settings(i) {
                SettingsTab.shared.v = .group(g.name)
                Album.add("Réglages : \(g.name)", CGSize(width: 900, height: 660), SettingsView())
            }
            Album.probe = nil
        }
    }
    private static let reference = URL(fileURLWithPath: "Essais/mesures.json")
    /// Compare chaque panneau à la référence du projet ; sort en erreur s'il est devenu bien plus lent ou si la mémoire monte.
    private static func panels(references: Bool) {
        Album.folder = Store.folder
        let old = references ? [:] : (try? JSONDecoder().decode([String: Double].self, from: Data(contentsOf: reference))) ?? [:]
        var ms: [String: Double] = [:], grew: [(String, Double)] = []
        // La mémoire se compare sur les mêmes panneaux que la référence ; les nouveaux s'ouvrent après.
        all { n, s, v in if references || old[n] != nil { let m = megabytes; ms[n] = open(s, v); grew.append((n, megabytes - m)) } }
        // Sans ce rappel, les pages déjà libérées comptent encore, et le total varie de 30 Mo selon l'état du Mac.
        wait(1); malloc_zone_pressure_relief(nil, 0); wait(0.2)
        ms["mémoire (Mo)"] = steady
        if references {
            let e = JSONEncoder(); e.outputFormatting = [.prettyPrinted, .sortedKeys]
            try? e.encode(ms.mapValues { ($0 * 10).rounded() / 10 }).write(to: reference)
        } else {
            all { n, s, v in if old[n] == nil { let m = megabytes; ms[n] = open(s, v); grew.append((n, megabytes - m)) } }
        }
        // Le Mac travaille aussi pour d'autres apps : un panneau trop lent se remesure, et seul un panneau lent à chaque fois est refusé.
        func limit(_ n: String, _ o: Double) -> Double { n.hasPrefix("mémoire") ? o * 1.2 + 10 : max(o * 2.5, o + 30) }
        for _ in 0..<3 {
            let late = Set(ms.filter { n, v in !n.hasPrefix("mémoire") && old[n].map { v > limit(n, $0) } ?? false }.keys)
            guard !late.isEmpty else { break }
            wait(2); all { n, s, v in if late.contains(n) { ms[n] = min(ms[n]!, open(s, v)) } }
        }
        if CommandLine.arguments.contains("--detail") { for (n, m) in grew.sorted(by: { $0.1 > $1.1 }).prefix(14) { print("  garde \(Fmt.n(m, 3)) Mo : \(n)") } }
        var bad = 0
        for (n, v) in ms.sorted(by: { $0.value > $1.value }) {
            guard let o = old[n] else { if !references { print("nouveau : \(n), \(Int(v))") }; continue }
            if v > limit(n, o) { bad += 1; print("TROP : \(n), \(Int(v)) au lieu de \(Int(o))") }
        }
        let slow = ms.filter { !$0.key.hasPrefix("mémoire") }.max { $0.value < $1.value }
        print("\(ms.count - 1) panneaux, le plus lent : \(slow?.key ?? "?") (\(Int(slow?.value ?? 0)) ms), mémoire \(Int(ms["mémoire (Mo)"] ?? 0)) Mo, \(bad) au-dessus de la limite")
        exit(bad == 0 ? 0 : 1)
    }

    static var busy: Double { var u = rusage(); getrusage(RUSAGE_SELF, &u); return Double(u.ru_utime.tv_sec + u.ru_stime.tv_sec) + Double(u.ru_utime.tv_usec + u.ru_stime.tv_usec) / 1e6 }
    /// Un panneau que personne ne touche ne doit presque rien coûter, même avec une musique en cours. `part` sur `parts` : pour en lancer plusieurs à la fois.
    private static func rest(_ part: Int, _ parts: Int) {
        Album.folder = Store.folder
        let m = Media.shared; m.app = "Spotify"; m.title = "Morceau d'essai"; m.artist = "Bulle"; m.playing = true
        var use: [(String, Double)] = [], k = 0
        all { n, s, v in
            defer { k += 1 }; guard k % parts == part else { return }
            autoreleasepool {
                let h = NSHostingView(rootView: v.frame(width: s.width, height: s.height)); h.sizingOptions = []
                let w = window(h, s); w.orderFrontRegardless(); wait(0.7)
                // La plus calme de trois mesures : une tâche de fond qui passe ne compte pas, une animation si.
                let c = (0..<3).map { _ in let a = busy, t = CACurrentMediaTime(); wait(0.3); return 100 * (busy - a) / (CACurrentMediaTime() - t) }.min()!
                use.append((n, c)); w.orderOut(nil); w.contentView = nil
            }
        }
        let bad = use.filter { $0.1 > 4 }.sorted { $0.1 > $1.1 }
        for (n, c) in bad { print("TROP : \(n) prend \(Fmt.n(c, 3)) % du processeur au repos") }
        print("\(use.count) panneaux au repos, le plus actif : \(use.max { $0.1 < $1.1 }.map { "\($0.0) (\(Fmt.n($0.1, 2)) %)" } ?? "?")")
        exit(bad.isEmpty ? 0 : 1)
    }

    /// Ce qu'on ressent en vrai : première ouverture des réglages, puis passage d'un onglet à l'autre dans la même fenêtre.
    private static func lines() {
        let size = CGSize(width: 900, height: 660); SettingsTab.shared.v = .look
        func now() -> Double { CACurrentMediaTime() * 1000 }
        let t0 = now(), h = NSHostingView(rootView: SettingsView()); h.sizingOptions = []; let w = window(h, size)
        h.layoutSubtreeIfNeeded(); w.orderFrontRegardless(); w.displayIfNeeded(); CATransaction.flush(); print("première ouverture : \(Int(now() - t0)) ms"); wait(0.5)
        for round in ["premier passage", "deuxième passage"] {
            var l: [(name: String, first: Double, whole: Double)] = []
            for g in Opts.groups where !g.list.isEmpty && g.name != widgetOptions.name {
                func draw() { RunLoop.main.run(mode: .default, before: Date()); h.layoutSubtreeIfNeeded(); w.displayIfNeeded(); CATransaction.flush() }
                let a = now(); SettingsTab.shared.v = .group(g.name); draw(); let one = now() - a, busy0 = busy
                wait(0.06); draw(); l.append((g.name, one, one + (busy - busy0) * 1000)); wait(0.1)          // les lignes du bas arrivent 0,03 s après
            }
            func mean(_ k: KeyPath<(name: String, first: Double, whole: Double), Double>) -> Int { Int(l.map { $0[keyPath: k] }.reduce(0, +) / Double(l.count)) }
            print(round, ": première image \(mean(\.first)) ms, page complète \(mean(\.whole)) ms ;", l.sorted { $0.first > $1.first }.prefix(5).map { "\($0.name) \(Int($0.first)) puis \(Int($0.whole))" }.joined(separator: ", "))
        }
    }
    /// Mémoire des objets encore vivants. Le total du programme compte aussi des pages à moitié vides que macOS ne reprend pas : il monte de 30 Mo sans aucune fuite.
    static var alive: Double { var s = malloc_statistics_t(); malloc_zone_statistics(nil, &s); return Double(s.size_in_use) / 1_048_576 }
    /// Ouvre et ferme tout, encore et encore : les objets vivants doivent se stabiliser, et le total rester raisonnable.
    private static func wear(_ rounds: Int) {
        Album.folder = Store.folder
        var seen: [Double] = [], total = 0.0, glass = 0.0
        for k in 0..<rounds {
            autoreleasepool { all(settings: { $0 % 8 == k % 8 }) { _, s, v in _ = open(s, v, times: 1) } }
            // Les lectures lancées par les fenêtres comptent tant qu'elles ne sont pas finies : on attend que la mémoire ne baisse plus.
            wait(0.4); var now = alive
            for _ in 0..<16 { wait(0.25); let next = alive; if next > now - 0.05 { break }; now = next }
            seen.append(min(now, alive)); total = max(total, steady); glass = max(glass, graphics)
            if CommandLine.arguments.contains("--detail") { print("tour \(k + 1) : \(Fmt.n(alive, 3)) Mo vivants, \(Int(steady)) en tout, \(Int(graphics)) graphiques"); fflush(stdout) }
        }
        // Une page de réglages sur huit s'ouvre à chaque tour : on compare des tours pareils, à huit d'écart.
        let gap = rounds >= 16 ? 8 : max(1, rounds / 2), late = Array(seen.suffix(gap)), early = Array(seen.dropLast(gap).suffix(gap))
        let per = zip(late, early).map { ($0 - $1) / Double(gap) }.reduce(0, +) / Double(max(1, min(late.count, early.count)))
        print("mémoire vivante : \(seen.enumerated().filter { $0.offset % max(1, rounds / 8) == 0 }.map { "\(Int($0.element))" }.joined(separator: " → ")) → \(Int(seen.last ?? 0)) Mo, \(Fmt.n(per, 2)) Mo par tour à la fin ; au plus \(Int(total)) Mo en tout et \(Int(glass)) Mo graphiques")
        exit(per < 0.5 && total < 220 && glass < 150 ? 0 : 1)
    }
}

/// Essais qui cliquent et tapent dans les vraies fenêtres, gardées hors de l'écran.
enum Clicks {
    struct Node { let role, label, value: String; let frame: CGRect; let element: AXUIElement }
    private static var good = 0, bad = 0
    static func check(_ ok: Bool, _ s: String) { if ok { good += 1 } else { bad += 1; print("ÉCHEC \(s)") } }

    /// Ce qu'un lecteur d'écran voit dans une fenêtre. Tout se passe sur le fil principal, comme l'exige SwiftUI.
    static func tree(_ w: NSWindow) -> [Node] {
        let title = w.title
        var origin = CGPoint.zero            // cadres comptés depuis le bas gauche de la fenêtre
        var out: [Node] = []
        func get(_ e: AXUIElement, _ k: String) -> CFTypeRef? { var v: CFTypeRef?; return AXUIElementCopyAttributeValue(e, k as CFString, &v) == .success ? v : nil }
        func walk(_ e: AXUIElement, _ depth: Int) {
            guard depth < 40, out.count < 1500 else { return }
            var at = CGPoint.zero, size = CGSize.zero
            if let v = get(e, kAXPositionAttribute) { AXValueGetValue(v as! AXValue, .cgPoint, &at) }
            if let v = get(e, kAXSizeAttribute) { AXValueGetValue(v as! AXValue, .cgSize, &size) }
            let role = get(e, kAXRoleAttribute) as? String ?? "", v = get(e, kAXValueAttribute)
            let names = [get(e, kAXDescriptionAttribute) as? String, get(e, kAXTitleAttribute) as? String, role == "AXStaticText" ? v as? String : nil, get(e, kAXPlaceholderValueAttribute) as? String]
            let value = (v as? String) ?? (v as? NSNumber).map { "\($0)" } ?? ""
            if depth == 0 { origin = CGPoint(x: at.x, y: at.y + size.height) }
            out.append(Node(role: role, label: names.compactMap { $0 }.first { !$0.isEmpty } ?? "", value: value, frame: CGRect(x: at.x - origin.x, y: origin.y - at.y - size.height, width: size.width, height: size.height), element: e))
            if ["AXScrollBar", "AXIncrementor"].contains(role) { return }
            for c in get(e, kAXChildrenAttribute) as? [AXUIElement] ?? [] { walk(c, depth + 1) }
        }
        let app = AXUIElementCreateApplication(getpid())
        for x in get(app, kAXWindowsAttribute) as? [AXUIElement] ?? [] where get(x, kAXTitleAttribute) as? String == title { walk(x, 0) }
        return out
    }
    static func find(_ w: NSWindow, _ label: String, role: String? = nil) -> Node? {
        let l = tree(w).filter { role == nil || $0.role == role }
        return l.first { $0.label == label && $0.frame.width > 0 } ?? l.first { $0.label.hasPrefix(label) && $0.frame.width > 0 }
    }
    /// Appuie comme VoiceOver, après avoir vérifié que l'endroit est bien dans la fenêtre et touchable.
    /// Un vrai clic simulé n'atteint pas les boutons de SwiftUI quand l'app est en arrière-plan.
    static func press(_ w: NSWindow, _ n: Node) {
        let p = CGPoint(x: n.frame.midX, y: n.frame.midY)
        guard let root = w.contentView, let v = root.hitTest(root.superview?.convert(p, from: nil) ?? p) else { return check(false, "« \(n.label) » n'est pas touchable dans « \(w.title) »") }
        if let f = v as? NSTextField, f.acceptsFirstResponder { w.makeFirstResponder(f); return pump(0.05) }
        if n.role == "AXTextArea" { w.makeFirstResponder(v); return pump(0.05) }
        let r = AXUIElementPerformAction(n.element, kAXPressAction as CFString)
        // La première fois qu'un appui change le texte d'un TextEditor, SwiftUI répond « échec » alors que l'action a eu lieu : la vérification qui suit tranche.
        let ok = r == .success || r == .failure && tree(w).contains { $0.role == "AXTextArea" } || r == .failure && !w.isVisible
        check(ok, "appui sur « \(n.label) » dans « \(w.title) »")
        pump(0.15)
    }
    /// Fait vivre l'app un instant, comme sa boucle normale.
    static func pump(_ s: Double) {
        let end = Date().addingTimeInterval(s)
        while Date() < end { if let e = NSApp.nextEvent(matching: .any, until: Date().addingTimeInterval(0.02), inMode: .default, dequeue: true) { NSApp.sendEvent(e) } }
    }
    @discardableResult static func click(_ w: NSWindow, _ label: String, role: String? = nil) -> Bool {
        guard let n = find(w, label, role: role) else { check(false, "« \(label) » introuvable dans « \(w.title) » : \(tree(w).filter { !$0.label.isEmpty }.map { "\($0.role)=\($0.label.prefix(24))" }.prefix(30))"); return false }
        press(w, n)
        return true
    }
    static func type(_ w: NSWindow, _ s: String) {
        if let t = w.firstResponder as? NSTextView { t.insertText(s, replacementRange: t.selectedRange()) } else { check(false, "aucun champ actif dans « \(w.title) »") }
        pump(0.1)
    }
    static func field(_ w: NSWindow, _ i: Int = 0, _ s: String) {
        let l = tree(w).filter { ["AXTextField", "AXTextArea"].contains($0.role) && $0.frame.width > 0 }
        guard let n = l[safe: i] else { return check(false, "champ \(i) introuvable dans « \(w.title) »") }
        press(w, n)
        type(w, s)
    }
    static func open(_ name: String) -> NSWindow? {
        let before = Set(NSApp.windows.filter(\.isVisible).map(ObjectIdentifier.init))
        if CommandLine.arguments.contains("--detail") { print(name, Deed.find(name)?.name ?? "commande introuvable") }
        Deed.find(name)?.run()
        pump(0.4)
        let w = NSApp.windows.first { $0 is ToolWindow && $0.isVisible && !before.contains(ObjectIdentifier($0)) }
        check(w != nil, "fenêtre « \(name) » : \(NSApp.windows.filter { $0 is ToolWindow }.map { "\($0.title) \($0.isVisible)" })")
        // SwiftUI ne remplit l'arbre d'accessibilité qu'après une première demande, quand la vue a changé depuis son ouverture.
        if let w { _ = tree(w); pump(0.1) }
        return w
    }

    static func run() {
        guard CommandLine.arguments.contains("--donnees") else { print("Il faut --donnees <dossier> : ces essais écrivent"); exit(1) }
        NSApp.finishLaunching()
        ToolWindow.testing = true
        pump(1)
        cards()
        work()
        files()
        if Brain.ready { assistant() }
        for f in [TestsSelection.clicks, TestsPDF.clicks, TestsPhone.clicks, TestsEnergy.clicks, TestsOral.clicks, TestsCode.clicks, TestsAudio.clicks, TestsArrival.clicks, TestsCompanion.clicks] { f() }
        sweep()
        print("\(good)/\(good + bad) essais de clics réussis")
        exit(bad == 0 ? 0 : 1)
    }

    /// Chaque fenêtre s'ouvre, contient quelque chose, et tous ses boutons ont un nom pour VoiceOver.
    private static func sweep() {
        for name in Album.tools where name != "Vérifier un contraste" {          // celle-là demande une couleur à l'écran
            guard let w = open(name) else { continue }
            let l = tree(w).dropFirst()
            check(l.contains { !$0.label.isEmpty && $0.label != w.title }, "« \(name) » est vide")
            // Les trois premiers boutons sans nom sont ceux de la fenêtre : fermer, réduire, agrandir.
            let mute = l.filter { ["AXButton", "AXPopUpButton", "AXCheckBox", "AXSlider"].contains($0.role) && $0.label.isEmpty && $0.value.isEmpty && $0.frame.minY < w.frame.height - 30 }
            check(mute.isEmpty, "« \(name) » : \(mute.count) boutons sans nom, \(mute.prefix(3).map { "\($0.role) \(Int($0.frame.minX)),\(Int($0.frame.minY))" })")
            w.close()
        }
    }
    static func pick(_ w: NSWindow, _ name: String) {
        var e = tree(w).first { $0.label == name || $0.value == name }?.element
            while let x = e {
                var v: CFTypeRef?; AXUIElementCopyAttributeValue(x, kAXRoleAttribute as CFString, &v); if v as? String == "AXRow" { break }; var p: CFTypeRef?
                AXUIElementCopyAttributeValue(x, kAXParentAttribute as CFString, &p); e = p.map { $0 as! AXUIElement }
            }
        check(e.map { AXUIElementSetAttributeValue($0, kAXSelectedAttribute as CFString, kCFBooleanTrue) == .success } ?? false, "choisir « \(name) »"); pump(0.3)
    }
    /// Deux volets, règles et annulation, avec de vrais fichiers dans un dossier jetable.
    private static func files() {
        let fm = FileManager.default, top = fm.temporaryDirectory.appending(path: "clics-\(UUID().uuidString)"), a = top.appending(path: "a"), b = top.appending(path: "b")
        for d in [a, b] { try? fm.createDirectory(at: d, withIntermediateDirectories: true) }; for n in ["un.txt", "deux.txt", "photo.png"] { try? Data(n.utf8).write(to: a.appending(path: n)) }
        let names = { (d: URL) in ((try? fm.contentsOfDirectory(atPath: d.path)) ?? []).sorted() }, was = ["volet.gauche", "volet.droit"].map { UserDefaults.standard.string(forKey: $0) }
        UserDefaults.standard.set(a.path, forKey: "volet.gauche"); UserDefaults.standard.set(b.path, forKey: "volet.droit")
        if let w = open("Fichiers à deux volets") {
            check(until { find(w, "un.txt") != nil }, "volet rempli")
            pick(w, "un.txt"); click(w, "Copier (F5)"); check(until { names(b) == ["un.txt"] } && names(a).count == 3, "copié : \(names(b))")
            pick(w, "deux.txt"); click(w, "Déplacer (F6)"); check(until { names(b).contains("deux.txt") } && !names(a).contains("deux.txt"), "déplacé : \(names(b))")
            TidyLog.shared.undo(); check(names(a).contains("deux.txt") && !names(b).contains("deux.txt"), "déplacement annulé")
            try? Data("x".utf8).write(to: b.appending(path: "venu.txt")); check(until { find(w, "venu.txt") != nil }, "le volet suit le dossier")
            w.close()
        }
        for (k, v) in zip(["volet.gauche", "volet.droit"], was) { UserDefaults.standard.set(v, forKey: k) }
        let rules = TidyRules.shared.list; TidyRules.shared.list = [TidyRule(dossier: a.path, genre: "Images", vers: "Rangées")]
        if let w = open("Règles de rangement") {
            check(find(w, "Ranger tout seul : regarde d'abord l'aperçu") != nil, "seul après l'aperçu"); click(w, "Voir l'aperçu"); pump(0.4)
                if let p = NSApp.windows.first(where: { $0.title == "Aperçu du rangement" && $0.isVisible }) {
                    check(names(a).contains("photo.png"), "l'aperçu ne bouge rien"); click(p, "Ranger 1 fichier")
                    check(until { names(a.appending(path: "Rangées")) == ["photo.png"] }, "rangé après accord")
                } else {
                    check(false, "aperçu du rangement")
                }
                check(find(w, "Ranger tout seul, toutes les dix minutes") != nil, "seul possible ensuite"); click(w, "Annuler le dernier rangement")
                check(names(a) == ["deux.txt", "photo.png", "un.txt"], "rangement annulé, dossier vide retiré : \(names(a))"); w.close()
        }
        TidyRules.shared.list = rules; try? fm.removeItem(at: top)
    }
    /// Attend que le modèle ait fini, vingt secondes au plus.
    static func until(_ ok: () -> Bool) -> Bool { let end = Date().addingTimeInterval(20); while Date() < end { if ok() { return true }; pump(0.2) }; return ok() }
    private static func assistant() {
        func made(_ title: String, _ run: () -> Void) -> NSWindow? { run(); pump(0.4); let w = NSApp.windows.first { $0.title == title && $0.isVisible }; check(w != nil, "fenêtre « \(title) »"); return w }
        if let w = made("Demander à Bulle", { Assistant.ask("verrouille mon mac") }) {
            check(until { find(w, "Verrouiller l'écran", role: "AXButton") != nil }, "commande proposée"); check(find(w, "Tout lancer dans l'ordre") == nil, "une seule étape"); w.close()
        }
        let day = Calendar.current.date(byAdding: .day, value: 3, to: Date())!, said = day.formatted(.dateTime.day().month(.wide).locale(Locale(identifier: "fr_FR")))
        if let w = made("Nouvel événement", { Assistant.event("Réunion de projet le \(said) à 14h30, salle B12") }) {
            check(until { tree(w).contains { $0.role == "AXTextField" && $0.value.contains("B12") } }, "lieu lu dans le message : \(tree(w).filter { $0.role == "AXTextField" }.map(\.value))"); w.close()
        }
        let before = Cards.shared.list.count
            if let w = made(
                "Fiches proposées",
                {
                    Assistant.cards("Cours") {
                        [
                            Paper.Page(
                                number: 1, text: "La puissance électrique vaut la tension multipliée par l'intensité. Elle se mesure en watts. L'énergie est la puissance multipliée par le temps.")
                        ]
                    }
                })
            {
            if until({ find(w, "Ajouter ", role: "AXButton") != nil && !tree(w).contains { $0.label.hasPrefix("Partie") } }) { click(w, "Ajouter ", role: "AXButton") } else { check(false, "aucune fiche proposée") }
            check(Cards.shared.list.count > before, "fiches ajoutées"); check(Cards.shared.list.last?.deck == "Cours", "matière reprise du titre")
            NSApp.windows.filter { $0 is ToolWindow && $0.isVisible }.forEach { $0.close() }
        }
    }
    /// Une tâche écrite, ouverte, terminée ; une règle montée avec des blocs ; une révision menée au clavier.
    private static func work() {
        if let w = open("Tâches et projets") {
            field(w, 0, "Relire le cours demain 45 min ! #Maths"); click(w, "Ajouter", role: "AXButton"); let t = Todos.shared.list.last
                check(t?.title == "Relire le cours" && t?.minutes == 45 && t?.project == "Maths", "tâche ajoutée : \(String(describing: t))"); click(w, "Détails de Relire le cours")
                check(find(w, "Supprimer", role: "AXButton") != nil, "détails ouverts")
            click(w, "Terminer Relire le cours"); check((Todos.shared.list.last?.done ?? 0) > 0, "tâche terminée"); w.close()
        }
        let n = Rules.shared.list.count
        if let w = open("Éditeur de règles à blocs") {
            click(w, "Nouvelle règle", role: "AXButton"); click(w, "Le Mac se réveille", role: "AXButton"); click(w, "Sur secteur", role: "AXButton"); click(w, "Afficher un message", role: "AXButton")
            if let i = tree(w).filter({ $0.role == "AXTextField" }).indices.last { field(w, i, "Bonjour") }
            click(w, "Enregistrer", role: "AXButton"); let r = Rules.shared.list.last
            check(Rules.shared.list.count == n + 1 && r?.event == "reveil" && r?.when == "secteur" && r?.deed == "message:Bonjour", "règle montée avec des blocs : \(String(describing: r))"); w.close()
        }
        if let w = open("Règles prêtes à l'emploi") { click(w, "Ajouter", role: "AXButton"); check(Rules.shared.list.count == n + 2, "règle prête ajoutée"); w.close() }
        let cards = Cards.shared.list; Cards.shared.list = [Card(deck: "D", front: "un", back: "1"), Card(deck: "D", front: "deux", back: "2")]; let r = Reviser.shared; r.start()
        r.press("2"); check(r.shown && r.done == 0, "pas de réponse sans avoir vu la fiche"); r.press("2"); check(r.done == 1 && r.good == 1 && r.card?.front == "deux", "fiche sue au clavier")
        r.press(" "); r.press("1"); check(r.card == nil && r.done == 2 && r.good == 1, "fin de la révision"); r.press("z"); check(r.card?.front == "deux" && r.shown && r.done == 1, "retour à la fiche d'avant"); Cards.shared.list = cards
    }
    /// Écrire une fiche, la retourner, dire « Su » : elle ne doit plus être à revoir.
    private static func cards() {
        guard let w = open("Fiches de révision") else { return }
        field(w, 0, "Énergie"); field(w, 1, "Unité de la puissance ?"); field(w, 2, "le watt")
        click(w, "Ajouter", role: "AXButton")
        check(Cards.shared.list.last?.back == "le watt", "fiche ajoutée : \(Cards.shared.list.map(\.back))")
        click(w, "Unité de la puissance ?", role: "AXButton")
        check(find(w, "le watt") != nil, "réponse montrée")
        click(w, "Su", role: "AXButton")
        check(Cards.shared.due.isEmpty, "fiche sue")
        w.close()
    }
}
#endif
