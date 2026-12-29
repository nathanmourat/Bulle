import AppKit
import AVFoundation
import CryptoKit
import JavaScriptCore
import SwiftUI
import VideoToolbox

let labOptions = OptGroup(name: "Mesures et essais", symbol: "gauge", list: [
    tog("lab.movie", "Alléger les longues images animées", "Elles sont converties une fois en vidéo, que la puce graphique lit presque sans mémoire.", true, then: { Widgets.shared.reload() }),
    tog("lab.hidden", "Mettre en pause les widgets presque cachés", "Ceux dont moins d'un cinquième se voit.", true), tog("lab.hot", "Arrêter les aperçus en direct quand le Mac chauffe", "", true),
    tog("lab.fps", "Afficher les images par seconde", then: { Rate.shared.update() }), tog("lab.slow", "Noter les ralentissements et leur cause", "Dans le journal de Bulle.", then: { Stall.update() }),
        tog("lab.dev", "Mode développeur", "Le journal note aussi chaque commande lancée et chaque travail de plus de 20 ms.", then: { if opt("lab.dev") { Lab.live() } }),
        tog("lab.ext", "Activer les extensions", "De petits programmes écrits par d'autres. Ils tournent à part, sans accès au réseau ni à tes fichiers.", then: { Extensions.shared.load() })
])

// MARK: - Mesures

/// Temps passé sur le fil principal, par fonction.
enum Cost {
    struct Line { var n = 0, total = 0.0, worst = 0.0 }
    private(set) static var lines: [String: Line] = [:]; static let since = Date(); private(set) static var last = "affichage"
    static func time(_ name: String, _ f: () -> Void) {
        _ = since; let t = CACurrentMediaTime(); last = name; f(); let d = CACurrentMediaTime() - t; var l = lines[name] ?? Line(); l.n += 1; l.total += d; l.worst = max(l.worst, d); lines[name] = l
        last = "affichage"
        if d > 0.02, opt("lab.dev") { Journal.note("Travail", "\(name) : \(Int(d * 1000)) ms") } }
    /// Mémoire réellement prise à macOS et temps de processeur du programme.
    static var usage: (memory: Double, cpu: Double) {
        var i = task_vm_info_data_t(), n = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / 4)
        _ = withUnsafeMutablePointer(to: &i) { $0.withMemoryRebound(to: integer_t.self, capacity: Int(n)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &n) } }
        var r = rusage(); getrusage(RUSAGE_SELF, &r); return (Double(i.phys_footprint), Double(r.ru_utime.tv_sec + r.ru_stime.tv_sec) + Double(r.ru_utime.tv_usec + r.ru_stime.tv_usec) / 1e6)
    }
    static var text: String {
        let m = max(1, Date().timeIntervalSince(since)) / 60, u = usage, up = max(1, Date().timeIntervalSince(NSRunningApplication.current.launchDate ?? since))
        return
            "Mémoire : \(Fmt.bytes(u.memory))\nProcesseur depuis le lancement : \(Fmt.n(u.cpu / up * 100, 2)) % d'un cœur\nDémarrage : \(Fmt.n(Boot.length * 1000, 3)) ms\n\nTravail régulier, mesuré depuis \(Fmt.n(m, 2)) min\n"
            + "fonction".padding(toLength: 34, withPad: " ", startingAt: 0) + "ms/min   fois   pire (ms)\n"
            + lines.sorted { $0.value.total > $1.value.total }.map { k, v in
                k.padding(toLength: 34, withPad: " ", startingAt: 0) + String(format: "%6.2f %6d %8.1f", v.total * 1000 / m, v.n, v.worst * 1000)
            }.joined(separator: "\n")
    }
}
enum Boot { static var length = 0.0
    static func ready() {
        var i = kinfo_proc(), n = MemoryLayout<kinfo_proc>.stride, m = [CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()]; guard length == 0, sysctl(&m, 4, &i, &n, nil, 0) == 0 else { return }
        let s = i.kp_proc.p_starttime; length = Date().timeIntervalSince1970 - Double(s.tv_sec) - Double(s.tv_usec) / 1e6; Journal.note("Démarrage", "\(Int(length * 1000)) ms")
    }
}

/// Actions de chaque minute, mesurées une par une.
struct Beats {
    private var list: [(name: String, run: () -> Void)] = []
    init(_ first: @escaping () -> Void) { append(first) }
    mutating func append(_ f: @escaping () -> Void, file: String = #fileID, line: Int = #line) { list.append(("minute " + (file.split(separator: "/").last ?? "") + ":\(line)", f)) }
    mutating func add(_ l: [() -> Void], file: String = #fileID, line: Int = #line) { for f in l { append(f, file: file, line: line) } }
    func fire() { for b in list { Cost.time(b.name, b.run) } }
}
/// Un tour de boucle trop long du fil principal se voit : le dock saccade.
enum Stall {
    private static var observer: CFRunLoopObserver?, began = 0.0
    static func update() {
        if let o = observer { CFRunLoopRemoveObserver(CFRunLoopGetMain(), o, .commonModes); observer = nil }; guard opt("lab.slow") else { return }; began = CACurrentMediaTime()
        observer = CFRunLoopObserverCreateWithHandler(nil, CFRunLoopActivity([.afterWaiting, .beforeWaiting]).rawValue, true, 0) { _, a in
            let t = CACurrentMediaTime()
            if a == .afterWaiting { began = t } else if t - began > 0.12 { Journal.note("Ralentissement", "\(Int((t - began) * 1000)) ms, pendant : \(Cost.last)"); began = t }
        }
        CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
    }
}
final class Rate: NSObject {
    static let shared = Rate()
    private var link: CADisplayLink?, panel: Veil?, n = 0, from = 0.0; private let text = Box("…")
    func update() {
        link?.invalidate(); link = nil; panel?.close(); panel = nil; guard opt("lab.fps"), let s = NSScreen.main else { return }
        let v = Veil(CGRect(x: s.visibleFrame.minX + 10, y: s.visibleFrame.maxY - 34, width: 110, height: 24), RateView(text: text)); v.orderFrontRegardless(); panel = v
        link = s.displayLink(target: self, selector: #selector(step)); link?.add(to: .main, forMode: .common); from = CACurrentMediaTime(); n = 0
    }
    @objc private func step() { n += 1; let t = CACurrentMediaTime(); if t - from >= 1 { text.v = "\(Int((Double(n) / (t - from)).rounded())) images/s"; n = 0; from = t } }
    private struct RateView: View {
        @ObservedObject var text: Box<String>
        var body: some View { Text(text.v).font(.caption.monospacedDigit().bold()).foregroundStyle(.white).padding(.horizontal, 8).padding(.vertical, 4).background(.black.opacity(0.7), in: .capsule) }
    }
}

/// Une seule lecture de la liste des fenêtres pour toutes les fonctions qui la demandent au même moment.
enum WinList {
    private static let lock = NSLock()
    private static var cache: (at: Double, list: [[String: Any]]) = (0, [])
    static func get(fresh: Bool = false) -> [[String: Any]] {
        lock.lock(); defer { lock.unlock() }; let t = CACurrentMediaTime(); if !fresh, t - cache.at < 0.08 { return cache.list }
        cache = (t, CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []); return cache.list
    }
    /// La même lecture hors du fil principal : macOS met plusieurs millisecondes à répondre, assez pour manquer une image.
    /// Si quelqu'un a relu la liste entre-temps, la sienne est plus récente et celle-ci est oubliée.
    static func later(_ then: @escaping ([[String: Any]]) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            let list = get(fresh: true), mine = lock.withLock { cache.at }
            DispatchQueue.main.async { if lock.withLock({ cache.at }) == mine { then(list) } }
        }
    }
    /// Part visible d'un rectangle sous des fenêtres, sur une grille de 36 points.
    static func seen(_ r: CGRect, under l: [CGRect]) -> Double {
        var n = 0
        for i in 0..<6 {
            for j in 0..<6 { let p = CGPoint(x: r.minX + r.width * (Double(i) + 0.5) / 6, y: r.minY + r.height * (Double(j) + 0.5) / 6); if !l.contains(where: { $0.contains(p) }) { n += 1 } }
        }; return Double(n) / 36
    }
}
/// Rend la mémoire inutile quand macOS en manque.
enum Pressure {
    /// macOS manque de mémoire : chaque fenêtre rend ce qu'elle peut recalculer.
    static let tight = Notification.Name("bulle.memoire")
    private static var source: DispatchSourceMemoryPressure?
    static func start() { let s = DispatchSource.makeMemoryPressureSource(eventMask: [.warning, .critical], queue: .main); s.setEventHandler { free() }; s.resume(); source = s }
    static func free() {
        let a = Cost.usage.memory; Thumbs.forget(); SmallImage.forget(); NotificationCenter.default.post(name: tight, object: nil); URLCache.shared.removeAllCachedResponses(); Shared.trim(); malloc_zone_pressure_relief(nil, 0)
        Journal.note("Mémoire", "\(Fmt.bytes(max(0, a - Cost.usage.memory))) rendus à macOS")
    }
    static var hot: Bool { opt("lab.hot") && [.serious, .critical].contains(ProcessInfo.processInfo.thermalState) }
}
/// Deux widgets qui montrent le même fichier à la même taille partagent les mêmes images en mémoire.
final class Shared {
    /// Les images, et la clarté de chacune pour repérer un clignotement.
    final class Frames { let list: [Any], light: [Double]; init(_ l: [(Any, Double)]) { list = l.map(\.0); light = l.map(\.1) } }
    private struct Weak { weak var f: Frames? }
    private static let lock = NSLock()
    private static var table: [String: Weak] = [:]
    static func frames(_ key: String?, _ make: () -> [(Any, Double)]) -> Frames {
        guard let key else { return Frames(make()) }; lock.lock(); if let f = table[key]?.f { lock.unlock(); return f }; lock.unlock()
        let f = Frames(make()); lock.lock(); table[key] = Weak(f: f); lock.unlock(); return f
    }
    static func trim() { lock.lock(); table = table.filter { $0.value.f != nil }; lock.unlock() }
    /// Le contenu compte, pas le nom : une image ajoutée deux fois a deux fichiers.
    static func stamp(_ u: URL) -> String? { guard let d = try? Data(contentsOf: u, options: .mappedIfSafe) else { return nil }; return Insecure.MD5.hash(data: d).map { String(format: "%02x", $0) }.joined() }
}

/// Images d'une animation dans la mémoire de la puce graphique : une seule copie, et 1,5 octet par point au lieu de 4 si rien n'est transparent.
final class Compact {
    private var session: VTPixelTransferSession?
    private var clear: Bool?
    private let small: Bool             // une petite animation garde toutes ses couleurs
    private static let space = CGColorSpace(name: CGColorSpace.sRGB)!
    init(weight: Int) { small = weight < 12_000_000; VTPixelTransferSessionCreate(allocator: nil, pixelTransferSessionOut: &session) }

    private static func buffer(_ w: Int, _ h: Int, _ format: OSType) -> CVPixelBuffer? {
        var b: CVPixelBuffer?
        CVPixelBufferCreate(nil, w, h, format, [kCVPixelBufferIOSurfacePropertiesKey as String: [:]] as CFDictionary, &b)
        return b
    }
    private static func surface(_ b: CVPixelBuffer) -> Any? { CVPixelBufferGetIOSurface(b).map { unsafeBitCast($0.takeUnretainedValue(), to: IOSurface.self) } }
    /// Vrai si aucun point de l'image n'est transparent.
    static func opaque(_ i: CGImage) -> Bool {
        if [.none, .noneSkipLast, .noneSkipFirst].contains(i.alphaInfo) { return true }
        var a = [UInt8](repeating: 0, count: i.width * i.height)
        a.withUnsafeMutableBytes { p in
            let c = CGContext(data: p.baseAddress, width: i.width, height: i.height, bitsPerComponent: 8, bytesPerRow: i.width, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.alphaOnly.rawValue)
            c?.draw(i, in: CGRect(x: 0, y: 0, width: i.width, height: i.height))
        }
        return a.allSatisfy { $0 > 250 }
    }
    /// L'image rangée pour la puce graphique, ou l'image elle-même si ce n'est pas possible.
    func pack(_ i: CGImage) -> Any {
        let w = i.width & ~1, h = i.height & ~1
        guard w > 0, h > 0, let a = Self.buffer(w, h, kCVPixelFormatType_32BGRA) else { return i }
        CVPixelBufferLockBaseAddress(a, [])
        let info = CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        let c = CGContext(data: CVPixelBufferGetBaseAddress(a), width: w, height: h, bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(a), space: Self.space, bitmapInfo: info)
        c?.clear(CGRect(x: 0, y: 0, width: w, height: h))
        c?.draw(i, in: CGRect(x: 0, y: 0, width: w, height: h))
        CVPixelBufferUnlockBaseAddress(a, [])
        CVBufferSetAttachment(a, kCVImageBufferCGColorSpaceKey, Self.space, .shouldPropagate)
        if clear != true, !small { clear = !Self.opaque(i) }
        guard clear == false, !small, let session, let b = Self.buffer(w, h, kCVPixelFormatType_420YpCbCr8BiPlanarFullRange) else { return Self.surface(a) ?? i }
        CVBufferSetAttachment(b, kCVImageBufferYCbCrMatrixKey, kCVImageBufferYCbCrMatrix_ITU_R_709_2, .shouldPropagate)
        CVBufferSetAttachment(b, kCVImageBufferColorPrimariesKey, kCVImageBufferColorPrimaries_ITU_R_709_2, .shouldPropagate)
        CVBufferSetAttachment(b, kCVImageBufferTransferFunctionKey, kCVImageBufferTransferFunction_sRGB, .shouldPropagate)
        return VTPixelTransferSessionTransferImage(session, from: a, to: b) == noErr ? Self.surface(b) ?? i : Self.surface(a) ?? i
    }
}

/// Longue image animée → petite vidéo HEVC avec transparence, gardée dans les caches de macOS.
enum GifMovie {
    static let folder = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appending(path: "local.bulle.dock/animations")
    static let heavy = 40_000_000
    static func cached(_ key: String) -> URL { folder.appending(path: key + ".mov") }
    /// Écrit la vidéo image par image : jamais plus de quelques images en mémoire.
    static func write(_ p: Picture, _ pixels: Int, to u: URL) -> Bool {
        guard let first = p.frame(0, pixels) else { return false }; let w = max(16, first.width & ~1), h = max(16, first.height & ~1), fm = FileManager.default
        try? fm.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true); let tmp = u.deletingLastPathComponent().appending(path: UUID().uuidString + ".mov"); defer { try? fm.removeItem(at: tmp) }
        let clear = ![.none, .noneSkipLast, .noneSkipFirst].contains(first.alphaInfo)
        guard let a = try? AVAssetWriter(outputURL: tmp, fileType: .mov) else { return false }
        let i = AVAssetWriterInput(
            mediaType: .video,
            outputSettings: [
                AVVideoCodecKey: clear ? AVVideoCodecType.hevcWithAlpha : .hevc, AVVideoWidthKey: w, AVVideoHeightKey: h,
                AVVideoColorPropertiesKey: [
                    AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2, AVVideoTransferFunctionKey: AVVideoTransferFunction_IEC_sRGB, AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2
                ], AVVideoCompressionPropertiesKey: [AVVideoQualityKey: 0.8]
            ])
        i.expectsMediaDataInRealTime = false
        let b = AVAssetWriterInputPixelBufferAdaptor(
            assetWriterInput: i,
            sourcePixelBufferAttributes: [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA, kCVPixelBufferWidthKey as String: w, kCVPixelBufferHeightKey as String: h,
                kCVPixelBufferIOSurfacePropertiesKey as String: [:]
            ])
        a.add(i); guard a.startWriting() else { return false }; a.startSession(atSourceTime: .zero); var t = 0.0; let space = CGColorSpace(name: CGColorSpace.sRGB)!
        for k in p.delays.indices {
            let ok: Bool = autoreleasepool {
                while !i.isReadyForMoreMediaData { guard a.status == .writing else { return false }; Thread.sleep(forTimeInterval: 0.002) }
                var x: CVPixelBuffer?; guard let pool = b.pixelBufferPool, CVPixelBufferPoolCreatePixelBuffer(nil, pool, &x) == 0, let x, let img = p.frame(k, pixels) else { return false }
                CVBufferSetAttachment(x, kCVImageBufferCGColorSpaceKey, space, .shouldPropagate); CVPixelBufferLockBaseAddress(x, []); defer { CVPixelBufferUnlockBaseAddress(x, []) }
                guard
                    let c = CGContext(
                        data: CVPixelBufferGetBaseAddress(x), width: w, height: h, bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(x), space: space,
                        bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
                else { return false }
                c.clear(CGRect(x: 0, y: 0, width: w, height: h)); c.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h)); return b.append(x, withPresentationTime: CMTime(seconds: t, preferredTimescale: 6000))
            }
            guard ok else { a.cancelWriting(); return false }; t += p.delays[k]
        }
        i.markAsFinished(); a.endSession(atSourceTime: CMTime(seconds: t, preferredTimescale: 6000)); let s = DispatchSemaphore(value: 0); a.finishWriting { s.signal() }; s.wait()
        guard a.status == .completed else { return false }; try? fm.removeItem(at: u); return (try? fm.moveItem(at: tmp, to: u)) != nil
    }
    private static var bad: Set<String> = []; private static let lock = NSLock()
    static func url(_ p: Picture, _ file: URL?, _ pixels: Int) -> URL? {
        guard let file, let s = Shared.stamp(file) else { return nil }; let u = cached("\(s)-\(min(pixels, p.side))-\(p.signature)"); if FileManager.default.fileExists(atPath: u.path) { return u }
        lock.lock(); let no = bad.contains(u.path); lock.unlock(); if no { return nil }; if write(p, pixels, to: u) { return u }; lock.lock(); bad.insert(u.path); lock.unlock(); return nil
    }
    /// Au plus 400 Mo ; les plus anciennes partent d'abord.
    static func clean(in folder: URL = folder, _ limit: Int = 400_000_000) {
        let k: [URLResourceKey] = [.fileSizeKey, .contentAccessDateKey]
        let l = ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: k)) ?? []).map { u in (u, (try? u.resourceValues(forKeys: Set(k)))) }.sorted {
            ($0.1?.contentAccessDate ?? .distantPast) > ($1.1?.contentAccessDate ?? .distantPast)
        }; var t = 0; for (u, v) in l { t += v?.fileSize ?? 0; if t > limit { try? FileManager.default.removeItem(at: u) } }
    }
}

// MARK: - Extensions

/// Un fichier JavaScript par extension. Bulle se relance elle-même dans un bac à sable de macOS, sans réseau, sans écriture et sans tes fichiers.
final class Extensions: ObservableObject {
    static let shared = Extensions()
    struct Offer: Codable, Equatable { var id = "", nom = "", mots = "", symbole = "puzzlepiece" }
    struct Row: Codable, Equatable, Identifiable { var titre = "", detail: String?, copier: String?, ouvrir: String?; var id: String { titre + (detail ?? "") } }
    static let folder = Store.folder.appending(path: "Extensions")
    @Published private(set) var list: [(file: URL, offers: [Offer])] = []
    /// Tout est refusé, sauf lire macOS et Bulle elle-même pour démarrer.
    static func profile(_ binary: String) -> String {
        "(version 1)(deny default)(allow process-exec (literal \"\(binary)\"))(allow sysctl-read)(allow file-read* (literal \"/\") (subpath \"/System\") (subpath \"/usr/lib\") (subpath \"/usr/share\") (subpath \"/Library/Apple\") (subpath \"/private/var/db/dyld\") (literal \"/dev/null\") (literal \"/dev/urandom\") (literal \"/dev/autofs_nowait\") (subpath \"\(Bundle.main.bundlePath)\"))(allow file-read-metadata)"
    }
    static let api = "var __c=[];var bulle={commande:function(o,f){__c.push({o:o,f:f})}};"
    /// Côté bac à sable : lit le programme et la demande sur l'entrée, répond en JSON sur la sortie.
    static func child() -> Never {
        let d = FileHandle.standardInput.readDataToEndOfFile(); guard let q = try? JSONDecoder().decode([String: String].self, from: d), let c = JSContext() else { exit(1) }
        var error: String?; c.exceptionHandler = { _, e in error = e?.toString() }; c.evaluateScript(api); c.evaluateScript(q["code"] ?? "")
        let js =
            q["id"].map { "JSON.stringify(__c[\(Int($0) ?? 0)].f(\(String(decoding: (try? JSONEncoder().encode(q["texte"] ?? "")) ?? Data("\"\"".utf8), as: UTF8.self)))||[])" }
            ?? "JSON.stringify(__c.map(function(x,i){return {id:String(i),nom:String(x.o.nom||''),mots:String(x.o.mots||''),symbole:String(x.o.symbole||'puzzlepiece')}}))"
        let r = c.evaluateScript(js)?.toString() ?? "[]"; print(error.map { "ERREUR " + $0 } ?? r); exit(0)
    }
    static func call(_ code: String, id: String? = nil, text: String = "", binary: String = Bundle.main.executablePath ?? "", timeout: Double = 5) -> (Data?, String?) {
        let p = Process(), i = Pipe(), o = Pipe(); p.executableURL = URL(fileURLWithPath: "/usr/bin/sandbox-exec"); p.arguments = ["-p", profile(binary), binary, "--extension"]
        p.standardInput = i; p.standardOutput = o; p.standardError = FileHandle.nullDevice; p.environment = [:]; guard (try? p.run()) != nil else { return (nil, "bac à sable indisponible") }
        var q = ["code": code, "texte": text]; q["id"] = id; DispatchQueue.global().async { try? i.fileHandleForWriting.write(contentsOf: (try? JSONEncoder().encode(q)) ?? Data()); try? i.fileHandleForWriting.close() }
        let k = DispatchWorkItem {
            p.terminate(); kill(p.processIdentifier, SIGKILL)
        }; DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: k); let d = o.fileHandleForReading.readData(ofLength: 200_000); p.terminate(); p.waitUntilExit(); k.cancel()
        let s = String(decoding: d, as: UTF8.self)
        if s.hasPrefix("ERREUR ") { return (nil, String(s.dropFirst(7))) }
        return d.isEmpty ? (Data?.none, "pas de réponse en \(Int(timeout)) secondes") : (d, nil)
    }
    #if DEBUG
    /// Essaie de sortir du bac à sable, avec les outils de Swift et non ceux de l'extension.
    static func escape() -> String {
            let bin = Bundle.main.executablePath ?? "", p = Process(), o = Pipe(); p.executableURL = URL(fileURLWithPath: "/usr/bin/sandbox-exec")
            p.arguments = ["-p", profile(bin), bin, "--evasion"]; p.standardOutput = o; p.standardError = FileHandle.nullDevice; try? p.run()
        return String(decoding: o.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
    }
    static func tryOut() -> Never {
        let read = (try? FileManager.default.contentsOfDirectory(atPath: NSHomeDirectory())) != nil, write = FileManager.default.createFile(atPath: "/private/tmp/bulle-evasion", contents: Data()), s = socket(AF_INET, SOCK_STREAM, 0)
            var a = sockaddr_in(); a.sin_family = sa_family_t(AF_INET); a.sin_port = in_port_t(443).bigEndian; a.sin_addr.s_addr = inet_addr("1.1.1.1")
            let net = s >= 0 && withUnsafePointer(to: &a) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(s, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) } } == 0
        print([read, write, net].map { $0 ? "ouvert" : "refusé" }.joined(separator: " ")); exit(0)
    }
    #endif
    func load() {
        guard opt("lab.ext"), !Safe.mode else { list = []; return }; try? FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
        DispatchQueue.global(qos: .utility).async {
            let l = ((try? FileManager.default.contentsOfDirectory(at: Self.folder, includingPropertiesForKeys: nil)) ?? []).filter { $0.pathExtension == "js" }.sorted { $0.path < $1.path }.compactMap
            { u -> (URL, [Offer])? in
                guard let c = try? String(contentsOf: u, encoding: .utf8), c.count < 500_000 else { return nil }; let r = Self.call(c)
                if let e = r.1 { Journal.note("Extension", "\(u.lastPathComponent) : \(e)") }; return r.0.flatMap { try? JSONDecoder().decode([Offer].self, from: $0) }.map { (u, $0) }
            }
            DispatchQueue.main.async {
                self.list = l; Command.forget()
            }
        }
    }
    func run(_ u: URL, _ o: Offer) {
        guard let t = Ask.text(o.nom, "Extension « \(u.deletingPathExtension().lastPathComponent) »", ""), let c = try? String(contentsOf: u, encoding: .utf8) else { return }
        DispatchQueue.global(qos: .userInitiated).async {
            let r = Self.call(c, id: o.id, text: t), l = r.0.flatMap { try? JSONDecoder().decode([Row].self, from: $0) }
            DispatchQueue.main.async {
                guard let l else { Toast.show("exclamationmark.triangle", "\(o.nom) : \(r.1 ?? "réponse illisible")"); return }
                ToolWindow.show(o.nom, CGSize(width: 440, height: 360)) { ResultView(rows: l) }
            }
        }
    }
    private struct ResultView: View {
        let rows: [Row]
        var body: some View {
            List(rows.prefix(100)) { r in
                HStack {
                    VStack(alignment: .leading) {
                        Text(verbatim: r.titre).textSelection(.enabled); if let d = r.detail { Text(verbatim: d).font(.caption).foregroundStyle(.secondary) }
                    }; Spacer(); if let c = r.copier { Button("Copier") { Clipboard.shared.copy(c) } }
                    if let s = r.ouvrir, let u = URL(string: s), ["http", "https"].contains(u.scheme?.lowercased()) { Button("Ouvrir") { NSWorkspace.shared.open(u) }.help(s) }
                }
            }
        }
    }
    static func add() {
        guard let u = AskMore.files("Choisis une extension (fichier .js)", many: false).first, u.pathExtension == "js" else { return }
        guard AskMore.confirm("Ajouter « \(u.lastPathComponent) » ?", "Elle tourne à part, sans réseau et sans accès à tes fichiers. Elle voit seulement le texte que tu lui donnes.", ok: "Ajouter") else { return }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true); let to = FileOps.free(folder, u.lastPathComponent); try? FileManager.default.copyItem(at: u, to: to)
        setOpt("lab.ext", true); shared.load(); Toast.show("puzzlepiece", "Extension ajoutée", seconds: 3)
    }
}
struct LabSection: View {
    @ObservedObject private var e = Extensions.shared
    var body: some View {
        Section("Extensions") { ForEach(e.list, id: \.file) { x in LabeledContent(x.file.lastPathComponent) { Text(x.offers.map(\.nom).joined(separator: ", ")) } }
            HStack {
                Button("Ajouter une extension…") { Extensions.add() }
                Button("Ouvrir le dossier") {
                    try? FileManager.default.createDirectory(at: Extensions.folder, withIntermediateDirectories: true); NSWorkspace.shared.open(Extensions.folder)
                }; Button("Recharger") { e.load() }
            }
        }
        Section("Mesures") {
            HStack {
                Button("Coût de chaque fonction") { Lab.costs() }; Button("Journal en direct") { Lab.live() }; Button("Libérer la mémoire") { Pressure.free() }
            }; Text("Bulle \(Lab.version)").font(.caption).foregroundStyle(.secondary)
        }
    }
}
enum Lab {
    static var version: String { let i = Bundle.main.infoDictionary; return "\(i?["CFBundleShortVersionString"] as? String ?? "?") (\(i?["CFBundleVersion"] as? String ?? "?"))" + ((i?["BulleDate"] as? String).map { ", du \($0)" } ?? "") }
    static func costs() {
        ToolWindow.show("Coût de chaque fonction", CGSize(width: 560, height: 480)) {
            TimelineView(.periodic(from: .now, by: 2)) { _ in
                ScrollView { Text(Cost.text).font(.system(size: 12, design: .monospaced)).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading).padding() }
            }
        }
    }
    static func live() { ToolWindow.show("Journal en direct", CGSize(width: 620, height: 460)) { LiveView() } }
    private struct LiveView: View { @ObservedObject private var j = Journal.shared; @StateObject private var q = Box("")
        var body: some View {
            VStack {
                HStack {
                    TextField("Filtrer", text: $q.v); Button("Copier") { Clipboard.shared.copy(Journal.text) }
                }
                List(j.lines.filter { q.v.isEmpty || LauncherModel.fold($0.who + " " + $0.what).contains(LauncherModel.fold(q.v)) }) { l in
                    HStack(alignment: .top) {
                        Text(l.at.formatted(date: .omitted, time: .standard)).foregroundStyle(.secondary); Text(l.who).bold(); Text(l.what).textSelection(.enabled)
                    }.font(.system(size: 11, design: .monospaced))
                }
            }.padding()
        }
    }
}
var labCommands: [Command] {
    [
        cmd("Santé de Bulle", "heart.text.square", "memoire fuite sante semaine") { Health.show() }, cmd("Coût de chaque fonction", "gauge", "mesure memoire processeur performance") { Lab.costs() },
        cmd("Journal en direct", "list.bullet.rectangle", "developpeur log") { Lab.live() },
        cmd("Libérer la mémoire de Bulle", "memorychip", "ram vider") {
            Pressure.free(); Toast.show("memorychip", "Bulle utilise \(Fmt.bytes(Cost.usage.memory))", seconds: 3)
        }, cmd("Ajouter une extension…", "puzzlepiece", "plugin module") { Extensions.add() }
    ]
    + (KeyBackup.present ? [cmd("Copier la clé de signature…", "key", "sauvegarde cle signature mise a jour usb") { KeyBackup.ask() }] : [])
        + Extensions.shared.list.flatMap { x in
            x.offers.map { o in
                cmd(o.nom, NSImage(systemSymbolName: o.symbole, accessibilityDescription: nil) == nil ? "puzzlepiece" : o.symbole, o.mots + " extension") { Extensions.shared.run(x.file, o) }
            }
        }
}

#if DEBUG
/// Liste de tous les réglages et de toutes les commandes, pour docs/CATALOGUE.md.
enum Catalogue {
    static var text: String {
        let groups = Opts.groups.filter { !$0.list.isEmpty }, own = Command.all.filter { !$0.name.hasPrefix("Disposition «") && !$0.name.hasPrefix("Profil «") }
        return "# Réglages et commandes de Bulle\n\nFait par `Bulle --catalogue` (version d'essai). \(groups.flatMap(\.list).count) réglages, \(own.count) commandes de recherche.\n\n## Réglages\n"
            + groups.map { g in "\n### \(g.name)\n\n" + g.list.map { "- **\($0.name)**" + ($0.help.isEmpty ? "" : " : " + $0.help.replacingOccurrences(of: "\n", with: " ")) }.joined(separator: "\n") }.joined(separator: "\n")
            + "\n\n## Commandes\n\n" + own.map { "- " + $0.name }.joined(separator: "\n")
    }
}
#endif
