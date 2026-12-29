#if DEBUG
import AppKit
import PDFKit
import SwiftUI

extension Bench {
    /// Bulle --mesures gros : fichiers énormes dans les vraies fenêtres. Le fil principal ne doit jamais rester bloqué, et tout doit se rendre à la fermeture.
    static func heavy() {
        let dir = FileManager.default.temporaryDirectory.appending(path: "bulle-gros-\(getpid())")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        var bad = 0
        // Une image à 120 Hz dure 8,3 ms. La version d'essai rapide n'est pas optimisée : le même calcul y prend cinquante fois plus de temps.
        let smooth = _isDebugAssertConfiguration() ? 150 : 8.3
        /// Le plus long tour de boucle du fil principal pendant un travail, en ms.
        func stall(_ name: String, limit: Double, _ done: () -> Bool) {
            let from = CACurrentMediaTime()
            var most = 0.0
            while !done(), CACurrentMediaTime() - from < 60 {
                let t = CACurrentMediaTime()
                autoreleasepool { _ = RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.004)) }
                most = max(most, (CACurrentMediaTime() - t) * 1000)
            }
            if most > limit || !done() { bad += 1 }
            print("\(name) : \(Int((CACurrentMediaTime() - from) * 1000)) ms, plus long blocage \(Fmt.n(most, 3)) ms\(done() ? "" : " PAS FINI")")
        }
        func calm() { wait(1.5); malloc_zone_pressure_relief(nil, 0) }

        // Un premier passage charge les cadres de macOS, qui restent.
        for round in 0..<2 {
            for lines in [200_000, 500_000] {
                let u = dir.appending(path: "mesures-\(lines).csv")
                if round == 0 {
                    var s = "Date;Puissance (kW)\n"
                    let f = DateFormatter()
                    f.locale = Locale(identifier: "en_US_POSIX")
                    f.timeZone = TimeZone(identifier: "UTC")
                    f.dateFormat = "dd/MM/yyyy HH:mm"
                    let start = 1_735_689_600.0
                    for i in 0..<lines { s += "\(f.string(from: Date(timeIntervalSince1970: start + Double(i) * 60)));\(100 + (i * 7919) % 900 / 10),\(i % 10)\n" }
                    try? Data(s.utf8).write(to: u)
                }
                let was = alive
                weak var left: DataBoard?
                autoreleasepool {
                let b = DataBoard()
                left = b
                let w = ToolWindow.show("Gros fichier", CGSize(width: 980, height: 740), onClose: { b.stop() }) { DataView(b: b) }
                b.open(u)
                stall("CSV de \(lines) lignes, fenêtre comprise", limit: 100) { b.table != nil && !b.busy && b.result != nil }
                if let d = b.result?.track, let a = d.t.first, let z = d.t.last {
                    var l: [Double] = []
                    for k in 0..<60 {
                        let t = CACurrentMediaTime(), side = (z - a) * Double(k) / 130
                        _ = DataMath.reduce(d, a + side, z - side)
                        l.append((CACurrentMediaTime() - t) * 1000)
                    }
                    print("  courbe pendant un zoom : \(Fmt.n(l.sorted()[30], 3)) ms en médiane, \(Fmt.n(l.max() ?? 0, 3)) ms au plus")
                    if (l.max() ?? 0) > smooth { bad += 1 }
                }
                w.close()
                }
                calm()
                if left != nil { bad += 1 }
                print("  après fermeture : \(left == nil ? "libérée" : "ENCORE EN MÉMOIRE"), \(Fmt.n(alive - was, 3)) Mo")
            }
            let p = dir.appending(path: "long.pdf"), was = alive
            if round == 0 {
                let d = PDFDocument()
                for i in 0..<200 {
                    let v = NSTextView(frame: NSRect(x: 0, y: 0, width: 595, height: 842))
                    v.string = (0..<40).map { "Page \(i + 1), ligne \($0) : texte d'essai fabriqué." }.joined(separator: "\n")
                    if let x = PDFDocument(data: v.dataWithPDF(inside: v.bounds))?.page(at: 0) { d.insert(x, at: i) }
                }
                d.write(to: p)
            }
            PDFStudio.show(p)
            stall("PDF de 200 pages, fenêtre comprise", limit: 100) { PDFStudio.current?.pages.count == 200 }
            var drawn = 0
            for i in 0..<200 { PDFStudio.current?.thumbs?.get(i, side: 320) { _ in drawn += 1 } }
            stall("200 miniatures", limit: 60) { drawn == 200 }
            ToolWindow.closeAll()
            calm()
            print("  gardé après fermeture : \(Fmt.n(alive - was, 3)) Mo")
        }
        let halt = StopFlag()
        var ended = 0.0
        DispatchQueue.global().async { _ = DiskScan.run("/System/Library", halt: halt); DispatchQueue.main.async { ended = CACurrentMediaTime() } }
        wait(0.15)
        let t = CACurrentMediaTime()
        halt.raise()
        stall("analyse du disque annulée en plein vol", limit: 60) { ended > 0 }
        if (ended - t) > 0.25 { bad += 1 }
        exit(bad == 0 ? 0 : 1)
    }
}
#endif
