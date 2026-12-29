import AppKit
import AVFoundation
import CoreImage
import ImageIO
import ScreenCaptureKit
import SwiftUI
import UniformTypeIdentifiers
import Vision
import NaturalLanguage

final class Film: NSObject, ObservableObject, SCStreamDelegate, SCRecordingOutputDelegate {
    static let shared = Film()
    @Published var on = false
    private var stream: SCStream?, gif = false, file: URL?, face: Veil?, cam: AVCaptureSession?, border: Veil?
    static func pixels(_ r: CGRect, _ s: Double) -> (Int, Int) { (Int(r.width * s) / 2 * 2, Int(r.height * s) / 2 * 2) }
    func toggle(gif g: Bool) { if on { stop(); return }; guard Shots.allowed else { return }; Pick.ask { r in self.start(r, g) } }
    private func start(_ r: CGRect, _ g: Bool) {
        gif = g; on = true; let u = FileManager.default.temporaryDirectory.appending(path: "bulle-film-\(UUID().uuidString).mp4"); file = u
        Task { @MainActor in
            if opt("cap.face"), !g { await showFace(r) }
            guard let c = try? await SCShareableContent.current, let d = c.displays.first(where: { $0.frame.contains(CGPoint(x: r.midX, y: r.midY)) }) else { on = false; Toast.show("xmark.octagon", "Écran introuvable"); return }
            let k = SCStreamConfiguration(), scale = g ? min(2, optN("cap.gifWidth") / r.width) : 2; (k.width, k.height) = Self.pixels(r, scale)
            k.sourceRect = r.offsetBy(dx: -d.frame.minX, dy: -d.frame.minY); k.minimumFrameInterval = CMTime(value: 1, timescale: g ? CMTimeScale(optI("cap.gifRate")) : 60)
            k.showsCursor = opt("cap.pointer"); k.capturesAudio = !g && opt("cap.sound"); k.excludesCurrentProcessAudio = false
            let s = SCStream(filter: SCContentFilter(display: d, excludingWindows: []), configuration: k, delegate: self), o = SCRecordingOutputConfiguration(); o.outputURL = u; o.outputFileType = .mp4
            do {
                try s.addRecordingOutput(SCRecordingOutput(configuration: o, delegate: self)); try await s.startCapture(); stream = s; frame(r)
                Toast.show("record.circle", g ? "GIF en cours" : "Film en cours", seconds: 86_400, button: "Arrêter") { self.stop() }
            } catch { on = false; clean(); Toast.show("xmark.octagon", "Enregistrement impossible") }
        }
    }
    private func frame(_ r: CGRect) { let v = Veil(Pick.flip(r).insetBy(dx: -4, dy: -4), Rectangle().stroke(.bad, lineWidth: 2)); v.sharingType = .none; v.orderFrontRegardless(); border = v }
    @MainActor private func showFace(_ r: CGRect) async {
        guard await AVCaptureDevice.requestAccess(for: .video), let d = AVCaptureDevice.default(for: .video), let i = try? AVCaptureDeviceInput(device: d) else {
            Toast.show("video.slash", "Caméra indisponible : film sans médaillon"); return
        }
        let s = AVCaptureSession(); s.addInput(i); cam = s; let f = Pick.flip(r), z = min(180, f.width / 3)
        let v = Veil(CGRect(x: f.maxX - z - 16, y: f.minY + 16, width: z, height: z), CameraLayer(session: s).clipShape(.circle).overlay(Circle().stroke(.white, lineWidth: 3))); v.orderFrontRegardless(); face = v
        DispatchQueue.global().async { s.startRunning() }
    }
    func stop() { guard on else { return }; Toast.dismiss(); let s = stream; stream = nil; Task { @MainActor in try? await s?.stopCapture() } }
    private func clean() { face?.close(); face = nil; border?.close(); border = nil; let c = cam; cam = nil; DispatchQueue.global().async { c?.stopRunning() } }
    func stream(_ s: SCStream, didStopWithError e: Error) { DispatchQueue.main.async { self.on = false; self.stream = nil; self.clean(); Toast.show("xmark.octagon", "L'enregistrement s'est arrêté") } }
    func recordingOutput(_ o: SCRecordingOutput, didFailWithError e: Error) { DispatchQueue.main.async { self.on = false; self.clean(); Toast.show("xmark.octagon", "Enregistrement impossible") } }
    func recordingOutputDidFinishRecording(_ o: SCRecordingOutput) { DispatchQueue.main.async {
        self.on = false; self.clean(); guard let u = self.file else { return }
            if self.gif {
                Gif.make(u, delete: true)
            } else {
                try? FileManager.default.createDirectory(at: Shots.folder, withIntermediateDirectories: true); let to = FileOps.free(Shots.folder, Shots.name("Film") + ".mp4")
                if (try? FileManager.default.moveItem(at: u, to: to)) != nil { Trim.show(to) }
            }
    } }
}
struct CameraLayer: NSViewRepresentable {
    let session: AVCaptureSession
    func makeNSView(context: Context) -> NSView { let v = NSView(), l = AVCaptureVideoPreviewLayer(session: session); l.videoGravity = .resizeAspectFill; v.layer = l; v.wantsLayer = true; return v }
    func updateNSView(_ v: NSView, context: Context) {}
}
enum Gif {
    /// Réduit la largeur jusqu'à passer sous la taille demandée.
    static func next(_ w: Double, bytes: Double, limit: Double) -> Double? { guard bytes > limit, w > 160 else { return nil }; return max(160, w * min(0.85, (limit / bytes).squareRoot() * 0.95)) }
    static func make(_ u: URL, delete: Bool = false) {
        Toast.show("photo.stack", "Création du GIF…", seconds: 120); let limit = optN("cap.gifMax") * 1e6, rate = optN("cap.gifRate"), first = optN("cap.gifWidth")
        try? FileManager.default.createDirectory(at: Shots.folder, withIntermediateDirectories: true); let to = FileOps.free(Shots.folder, Shots.name("GIF") + ".gif")
        Task { @MainActor in
            let ok = await Task.detached(priority: .userInitiated) { () -> Bool in
                var w: Double? = first, good = false
                while let x = w { good = await write(u, to, x, rate); guard good else { break }; w = next(x, bytes: FileOps.size(to), limit: limit) }
                return good }.value
            if delete { try? FileManager.default.removeItem(at: u) }; Toast.dismiss()
            guard ok else { Toast.show("xmark.octagon", "Le GIF n'a pas pu être créé"); return }
            Toast.show("photo.stack", "GIF prêt : \(Fmt.bytes(FileOps.size(to)))", seconds: 9, button: "Montrer") { NSWorkspace.shared.activateFileViewerSelecting([to]) }
        }
    }
    private static func write(_ u: URL, _ to: URL, _ w: Double, _ rate: Double) async -> Bool {
        let a = AVURLAsset(url: u); guard let t = try? await a.load(.duration), t.seconds > 0 else { return false }
        let n = max(1, Int(min(t.seconds, 120) * rate)), g = AVAssetImageGenerator(asset: a); g.appliesPreferredTrackTransform = true; g.maximumSize = CGSize(width: w, height: 0)
        g.requestedTimeToleranceBefore = .zero; g.requestedTimeToleranceAfter = CMTime(seconds: 0.5 / rate, preferredTimescale: 600)
        guard let d = CGImageDestinationCreateWithURL(to as CFURL, UTType.gif.identifier as CFString, n, nil) else { return false }
        CGImageDestinationSetProperties(d, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary); var count = 0
        for await r in g.images(for: (0..<n).map { CMTime(seconds: Double($0) / rate, preferredTimescale: 600) }) {
            if case .success(_, let i, _) = r {
                CGImageDestinationAddImage(d, i, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFUnclampedDelayTime: 1 / rate, kCGImagePropertyGIFDelayTime: 1 / rate]] as CFDictionary); count += 1
            }
        }
        return count > 0 && CGImageDestinationFinalize(d)
    }
    static func choose() { if let u = AskMore.files("Quelle vidéo convertir ?", many: false).first { make(u) } }
}
struct Trim: View {
    let url: URL
    @StateObject private var a = Box(0.0)
    @StateObject private var b = Box(1.0)
    @StateObject private var length = Box(1.0)
    @StateObject private var image = Box<CGImage?>(nil)
    static func show(_ u: URL) { ToolWindow.show("Couper un film", CGSize(width: 680, height: 540)) { Trim(url: u) } }
    var body: some View { VStack(alignment: .leading) {
        if let i = image.v { Image(decorative: i, scale: 1).resizable().scaledToFit().frame(maxWidth: .infinity, maxHeight: .infinity) } else { Spacer() }
            HStack {
                Text("Début \(Fmt.n(a.v, 3)) s").frame(width: 100, alignment: .leading); Slider(value: $a.v, in: 0...max(length.v, 0.1))
            }
            HStack {
                Text("Fin \(Fmt.n(b.v, 3)) s").frame(width: 100, alignment: .leading); Slider(value: $b.v, in: 0...max(length.v, 0.1))
            }
            HStack {
                Button("Lire le film") { NSWorkspace.shared.open(url) }; Button("Montrer") { NSWorkspace.shared.activateFileViewerSelecting([url]) }; Button("En GIF") { Gif.make(url) }
                Button("Texte de cette image") { if let i = image.v { Reader.read(i) } }; Spacer(); Button("Enregistrer la partie choisie") { cut() }.disabled(b.v - a.v < 0.1)
            }
        }.task { if let t = try? await AVURLAsset(url: url).load(.duration) { length.v = t.seconds; b.v = t.seconds; await still(0) } }.onChange(of: a.v) { _, t in Task { await still(t) } }.onChange(
            of: b.v
        ) { _, t in Task { await still(t) } }
    }
    private func still(_ t: Double) async {
        let g = AVAssetImageGenerator(asset: AVURLAsset(url: url)); g.appliesPreferredTrackTransform = true
        if let i = try? await g.image(at: CMTime(seconds: min(t, length.v - 0.05), preferredTimescale: 600)).image { image.v = i }
    }
    private func cut() {
        let to = FileOps.free(url.deletingLastPathComponent(), url.deletingPathExtension().lastPathComponent + " (coupé).mp4"),
            r = CMTimeRange(start: CMTime(seconds: a.v, preferredTimescale: 600), end: CMTime(seconds: b.v, preferredTimescale: 600))
        Task { @MainActor in
            guard let x = AVAssetExportSession(asset: AVURLAsset(url: url), presetName: AVAssetExportPresetPassthrough) else { return }; x.timeRange = r
            do {
                try await x.export(to: to, as: .mp4)
                Toast.show("scissors", "Partie enregistrée, l'original reste", seconds: 6, button: "Montrer") { NSWorkspace.shared.activateFileViewerSelecting([to]) }
            } catch { Toast.show("xmark.octagon", "Découpe impossible") }
        }
    }
}
