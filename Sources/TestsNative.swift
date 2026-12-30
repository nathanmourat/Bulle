#if DEBUG
import AppKit

/// Essais de ce qui remplace mdfind, route, ping et ps, et du plafond de programmes lancés à la fois.
enum TestsNative {
    static func logic() {
        // Valeurs d'un vrai ping relevé avant le remplacement : moyenne et écart type de population.
        let r = Echo.sum([10, 12, 14, 16], of: 5)
        Tests.near(r.ms, 13, 1e-9, "ping : moyenne")
        Tests.near(r.jitter, 5.0.squareRoot(), 1e-9, "ping : écart type")
        Tests.near(r.loss, 20, 1e-9, "ping : pertes")
        Tests.same(Echo.sum([], of: 4), Echo.Result(), "ping : aucune réponse")
        // Exemple de la RFC 1071 : 0001 f203 f4f5 f6f7 donne ddf2, donc 220d une fois inversé.
        Tests.same(Echo.checksum([0x00, 0x01, 0xF2, 0x03, 0xF4, 0xF5, 0xF6, 0xF7]), 0x220D, "ping : somme de contrôle")
        var near: Echo.Result?, bad: Echo.Result?
        Task.detached {
            let a = await Echo.measure("127.0.0.1", count: 3, every: 0.02, late: 1), b = await Echo.measure("pas.un.nom.invalid", count: 1, every: 0.1, late: 0.1)
            DispatchQueue.main.async { near = a; bad = b }
        }
        let end = Date().addingTimeInterval(8)
        while bad == nil, Date() < end { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
        Tests.same(near?.loss, 0, "ping de ce Mac : aucune perte")
        Tests.same(near.map { $0.ms > 0 && $0.ms < 50 }, true, "ping de ce Mac : délai")
        Tests.same(bad?.loss, 100, "ping : nom introuvable")

        let names = Running.names
        Tests.same(names.contains(ProcessInfo.processInfo.processName), true, "programmes en cours : celui-ci")
        Tests.same(Spotlight("pas une recherche ((", in: "/").paths(), [], "Spotlight : recherche mal écrite")
        let stopped = Spotlight("kMDItemFSSize > 0", in: "/System/Applications")
        stopped.stop()
        Tests.same(stopped.paths(), [], "Spotlight : recherche arrêtée")
        crowd()
        pictures()
    }
    /// Une grande image est lue petite, à la bonne forme, et la photo tournée reste droite.
    private static func pictures() {
        let u = FileManager.default.temporaryDirectory.appending(path: "bulle-grande-\(UUID().uuidString).jpg")
        defer { try? FileManager.default.removeItem(at: u) }
        let c = CGContext(
            data: nil, width: 3000, height: 1500, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        guard let i = c?.makeImage(), let d = CGImageDestinationCreateWithURL(u as CFURL, "public.jpeg" as CFString, 1, nil) else { return }
        CGImageDestinationAddImage(d, i, [kCGImagePropertyOrientation: 6] as CFDictionary)
        CGImageDestinationFinalize(d)
        let s = SmallImage.read(u, side: 100), px = s?.cgImage(forProposedRect: nil, context: nil, hints: nil)
        Tests.same(px.map { max($0.width, $0.height) <= 300 }, true, "image : lue à la taille affichée")
        Tests.same(s.map { [$0.size.width, $0.size.height] }, [1500, 3000], "image : sens et proportions gardés")
        // macOS peut vider ce cache entre deux lectures : trois essais avant de conclure.
        let again = (0..<3).contains { _ in SmallImage.read(u, side: 100).map { $0 === SmallImage.read(u, side: 100) } == true }
        Tests.same(again, true, "image : lue une seule fois")
        Tests.same(SmallImage.read(URL(fileURLWithPath: "/rien.png"), side: 100) == nil, true, "image absente")
    }
    /// Dix programmes demandés d'un coup : jamais plus de trois ensemble, et tous répondent.
    private static func crowd() {
        let f = FileManager.default.temporaryDirectory.appending(path: "bulle-foule-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: f, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: f) }
        var done = 0, most = 0
        for i in 0..<10 {
            Shell.run("/bin/sh", ["-c", "touch '\(f.path)/\(i)'; sleep 0.12; ls '\(f.path)' | wc -l; rm '\(f.path)/\(i)'"]) { d in
                done += 1
                most = max(most, Int(String(decoding: d ?? Data(), as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)) ?? 99)
            }
        }
        let end = Date().addingTimeInterval(15)
        while done < 10, Date() < end { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
        Tests.same(done, 10, "programmes : tous répondent")
        Tests.same(most > 0 && most <= 3, true, "programmes : trois à la fois au plus, vu \(most)")
    }
}
#endif
