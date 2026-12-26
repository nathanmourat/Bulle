// Compose le petit film du site à partir des images de docs/images.
//   swiftc -O Outils/video.swift -o /tmp/film && /tmp/film docs/images docs/bulle.mp4
import AppKit
import AVFoundation

let from = URL(fileURLWithPath: CommandLine.arguments[1]), to = URL(fileURLWithPath: CommandLine.arguments[2])
let W = 1280, H = 720, fps = 30, fade = 0.5
struct Scene { let image: String, title: String, line: String, seconds: Double }
let scenes = [
    Scene(image: "", title: "Bulle", line: "Un deuxième dock pour Mac, en verre", seconds: 2.4),
    Scene(image: "dock.gif", title: "Tes apps sous la main", line: "Loupe, dossiers, pastilles, aperçu des fenêtres", seconds: 4),
    Scene(image: "recherche.png", title: "Une recherche pour tout", line: "Apps, fichiers, calculs, commandes", seconds: 3.4),
    Scene(image: "widgets.png", title: "Des widgets sur le bureau", line: "Images et GIF compris", seconds: 3.4),
    Scene(image: "projets.png", title: "Tes projets jusqu'au rendu", line: "Tâches, échéances, séances dans l'agenda", seconds: 3.4),
    Scene(image: "regles.png", title: "Des règles sans écrire de code", line: "Quand, seulement si, faire", seconds: 3.4),
    Scene(image: "", title: "Bulle", line: "Gratuit, sans compte, sans statistiques", seconds: 2.6),
]
func frames(_ name: String) -> [CGImage] {
    guard !name.isEmpty else { return [] }
    guard let s = CGImageSourceCreateWithURL(from.appending(path: name) as CFURL, nil) else { fatalError("Image absente : \(name)") }
    return (0..<CGImageSourceGetCount(s)).compactMap { CGImageSourceCreateImageAtIndex(s, $0, nil) }
}
let pictures = scenes.map { frames($0.image) }
func text(_ s: String, _ size: Double, _ weight: NSFont.Weight, _ alpha: Double, y: Double) {
    let a = NSAttributedString(string: s, attributes: [.font: NSFont.systemFont(ofSize: size, weight: weight), .foregroundColor: NSColor(white: 1, alpha: alpha)])
    a.draw(at: NSPoint(x: (Double(W) - a.size().width) / 2, y: y))
}
func ease(_ x: Double) -> Double { let t = min(max(x, 0), 1); return t * t * (3 - 2 * t) }
func draw(_ c: CGContext, _ i: Int, _ t: Double) {
    let s = scenes[i], show = min(ease(t / fade), ease((s.seconds - t) / fade)), rise = (1 - ease(t / 0.8)) * 18
    c.setAlpha(show); c.beginTransparencyLayer(auxiliaryInfo: nil); defer { c.endTransparencyLayer(); c.setAlpha(1) }
    if pictures[i].isEmpty { text(s.title, 110, .bold, 1, y: 330 - rise); text(s.line, 30, .regular, 0.75, y: 270 - rise); return }
    text(s.title, 40, .semibold, 1, y: 632 - rise); text(s.line, 22, .regular, 0.7, y: 594 - rise)
    let l = pictures[i], g = l[Int(t * 20) % l.count], k = min(1120 / Double(g.width), 520 / Double(g.height)) * (1 + 0.015 * t / s.seconds), w = Double(g.width) * k, h = Double(g.height) * k
    let box = CGRect(x: (Double(W) - w) / 2, y: 305 - h / 2 - rise, width: w, height: h)
    c.saveGState(); c.addPath(CGPath(roundedRect: box, cornerWidth: 16, cornerHeight: 16, transform: nil)); c.clip(); c.interpolationQuality = .high; c.draw(g, in: box); c.restoreGState()
}

try? FileManager.default.removeItem(at: to)
let w = try AVAssetWriter(outputURL: to, fileType: .mp4); w.shouldOptimizeForNetworkUse = true
let input = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: W, AVVideoHeightKey: H,
    AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 900_000, AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel, AVVideoMaxKeyFrameIntervalKey: 90]])
input.expectsMediaDataInRealTime = false
let pool = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA, kCVPixelBufferWidthKey as String: W, kCVPixelBufferHeightKey as String: H])
w.add(input); w.startWriting(); w.startSession(atSourceTime: .zero)
let rgb = CGColorSpace(name: CGColorSpace.sRGB)!, sky = CGGradient(colorsSpace: rgb, colors: [CGColor(red: 0.17, green: 0.20, blue: 0.27, alpha: 1), CGColor(red: 0.09, green: 0.11, blue: 0.15, alpha: 1)] as CFArray, locations: [0, 1])!
var n = 0
for (i, s) in scenes.enumerated() {
    for f in 0..<Int(s.seconds * Double(fps)) { autoreleasepool {
        while !input.isReadyForMoreMediaData { Thread.sleep(forTimeInterval: 0.002) }
        var b: CVPixelBuffer?; CVPixelBufferPoolCreatePixelBuffer(nil, pool.pixelBufferPool!, &b); CVPixelBufferLockBaseAddress(b!, [])
        let c = CGContext(data: CVPixelBufferGetBaseAddress(b!), width: W, height: H, bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(b!), space: rgb, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
        NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: false); c.drawLinearGradient(sky, start: CGPoint(x: 0, y: H), end: .zero, options: [])
        draw(c, i, Double(f) / Double(fps)); CVPixelBufferUnlockBaseAddress(b!, []); pool.append(b!, withPresentationTime: CMTime(value: CMTimeValue(n), timescale: CMTimeScale(fps))); n += 1
    } }
}
input.markAsFinished(); let done = DispatchSemaphore(value: 0); w.finishWriting { done.signal() }; done.wait()
guard w.status == .completed else { fatalError("\(String(describing: w.error))") }
print("\(n) images, \(n / fps) s")
