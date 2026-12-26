import AppKit
import AVFoundation
import CoreImage
import ImageIO
import SwiftUI
import UniformTypeIdentifiers
import Vision

// Images et GIF des widgets : lecture, affichage et effets.

// MARK: - Lecture des images

/// Une image fixe ou animée : GIF, APNG, WebP et HEIC animés, PNG, JPEG, SVG, PDF…
struct Picture {
    let source: CGImageSource?
    let still: NSImage?                  // SVG et PDF : dessinés à la taille voulue
    private(set) var delays: [Double]    // vide : image fixe
    private var order: [Int]?            // ordre de lecture, s'il change
    let ratio: Double
    let index: Int
    var side = Int.max                   // grand côté du fichier, en pixels : une image n'est jamais agrandie en mémoire

    static let types: [UTType] = [.image, .pdf, .movie]
    /// Au-delà, les images d'une animation sont lues au fur et à mesure au lieu d'être gardées en mémoire.
    static let budget = 100_000_000

    init?(_ url: URL) {
        let type = UTType(filenameExtension: url.pathExtension)
        if type?.conforms(to: .pdf) == true || type?.conforms(to: .svg) == true {
            guard let i = NSImage(contentsOf: url), i.size.width > 0, i.size.height > 0 else { return nil }
            source = nil; still = i; delays = []; index = 0; ratio = i.size.width / i.size.height
            return
        }
        guard let s = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary) else { return nil }
        let count = CGImageSourceGetCount(s)
        func props(_ i: Int) -> [String: Any] { CGImageSourceCopyPropertiesAtIndex(s, i, nil) as? [String: Any] ?? [:] }
        func length(_ p: [String: Any], _ k: CFString) -> Double { p[k as String] as? Double ?? 0 }
        guard count > 0 else { return nil }
        var found = count > 1 ? (0..<count).map { Self.delay(props($0)) } : []
        if found.contains(where: { $0 == nil }) { found = [] }
        // Sans durée, plusieurs images sont les tailles d'une même icône ou les pages d'un TIFF : on prend la plus grande.
        let best = found.isEmpty ? (0..<count).max { length(props($0), kCGImagePropertyPixelWidth) < length(props($1), kCGImagePropertyPixelWidth) } ?? 0 : 0
        let p = props(best), w = length(p, kCGImagePropertyPixelWidth), h = length(p, kCGImagePropertyPixelHeight)
        guard w > 0, h > 0 else { return nil }
        let turned = (p[kCGImagePropertyOrientation as String] as? Int ?? 1) > 4
        source = s; still = nil; delays = found.compactMap { $0 }; index = best; ratio = turned ? h / w : w / h; side = Int(max(w, h))
    }

    /// Durée d'une image. Chaque format la range dans son propre dictionnaire, avec les mêmes noms.
    static func delay(_ props: [String: Any]) -> Double? {
        for case let d as [String: Any] in props.values {
            guard let t = d["UnclampedDelayTime"] as? Double ?? d["DelayTime"] as? Double else { continue }
            return t <= 0.011 ? 0.1 : t               // comme les navigateurs : 0 veut dire « vitesse normale »
        }
        return nil
    }

    func frame(_ i: Int, _ pixels: Int) -> CGImage? {
        if let still {
            let k = CGFloat(pixels) / max(still.size.width, still.size.height)
            let r = NSRect(x: 0, y: 0, width: max(1, (still.size.width * k).rounded()), height: max(1, (still.size.height * k).rounded()))
            guard
                let c = CGContext(
                    data: nil, width: Int(r.width), height: Int(r.height), bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { return nil }
            NSGraphicsContext.saveGraphicsState()
            defer { NSGraphicsContext.restoreGraphicsState() }
            NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: false)
            still.draw(in: r)
            return c.makeImage()
        }
        guard let source else { return nil }
        let i = order?[i] ?? i
        return CGImageSourceCreateThumbnailAtIndex(source, i, [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true, kCGImageSourceThumbnailMaxPixelSize: pixels] as CFDictionary)
    }

    var signature: String { (order ?? []).isEmpty ? "0" : String(order!.first!) + "x\(order!.count)" }
    func ordered(_ o: [Int]) -> Picture { var p = self; p.delays = o.map { delays[$0] }; p.order = o; return p }

    /// Toute l'animation, chaque image du fichier lue une seule fois.
    func frames(_ pixels: Int, _ effect: ((CGImage) -> CGImage)?) -> [(Any, Double)] {
        var done: [Int: (Any, Double)] = [:]
        let box = Compact(weight: weight(pixels))
        return delays.indices.compactMap { i in
            let k = order?[i] ?? i
            if let d = done[k] { return d }
            let f = autoreleasepool { frame(i, pixels).map { effect?($0) ?? $0 }.map { (box.pack($0), Flashing.light($0)) } }
            done[k] = f
            return f
        }
    }

    /// Poids de l'animation entière en mémoire, à cette taille.
    func weight(_ pixels: Int) -> Int { let s = min(pixels, side); return Int(Double(Set(order ?? Array(delays.indices)).count * 4 * s * s) * min(ratio, 1 / ratio)) }

    /// Taille à laquelle toute l'animation tient en mémoire, ou nil s'il faudrait trop perdre en netteté.
    func fit(_ pixels: Int) -> Int? {
        let k = sqrt(Double(Self.budget) / Double(max(weight(pixels), 1)))
        return k >= 1 ? pixels : k >= 0.6 ? Int(Double(min(pixels, side)) * k) : nil
    }
}

// MARK: - Vue

/// Affiche l'image et la fait bouger. Une animation courte est confiée à macOS, sans travail pour Bulle ; une longue est lue image par image.
final class PictureView: NSView {
    private let picture = CALayer()
    private var current: Picture?
    private var pixels = 0
    private var token = 0                // change à chaque nouvelle image : les lectures en cours s'arrêtent
    private var streaming = false
    private(set) var playing = true
    #if DEBUG
    var kind: String { movie != nil ? "vidéo" : streaming ? "lue au fil de l'eau" : "images en mémoire" }
    #endif
    private static let queue = DispatchQueue(label: "bulle.widgets", qos: .utility, attributes: .concurrent)

    override init(frame: NSRect) {
        super.init(frame: frame)
        layer = CALayer()
        wantsLayer = true
        layer?.masksToBounds = true
        layer?.cornerCurve = .continuous
        picture.contentsGravity = .resizeAspectFill
        layer?.addSublayer(picture)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        // Le cadrage : l'image agrandie glisse sous le cadre.
        let (z, cx, cy) = zoom, extra = CGSize(width: bounds.width * (z - 1), height: bounds.height * (z - 1)), room: CGFloat = shift == .zero ? 0 : 8
        picture.transform = CATransform3DIdentity
        picture.frame = CGRect(x: -extra.width / 2 * (1 + cx) - room + shift.x, y: -extra.height / 2 * (1 + cy) - room + shift.y, width: bounds.width + extra.width + 2 * room, height: bounds.height + extra.height + 2 * room)
        movie?.frame = picture.bounds
        if mirrored { picture.transform = CATransform3DMakeScale(-1, 1, 1) }
        CATransaction.commit()
    }

    // Vidéo : confiée à AVFoundation, toujours sans le son.
    private var player: AVQueuePlayer?
    private var looper: AVPlayerLooper?
    private var movie: AVPlayerLayer?
    private var rate = 1.0

    func loadMovie(_ u: URL, speed: Double) {
        load(nil, pixels: 0)
        rate = speed
        addMovie(u)
    }
    private var shared: Shared.Frames?
    private func addMovie(_ u: URL) {
        let q = AVQueuePlayer()
        q.isMuted = true
        q.preventsDisplaySleepDuringVideoPlayback = false
        looper = AVPlayerLooper(player: q, templateItem: AVPlayerItem(url: u))
        let l = AVPlayerLayer(player: q)
        l.videoGravity = .resizeAspectFill
        l.frame = picture.bounds
        picture.addSublayer(l)
        player = q; movie = l
        if playing { q.playImmediately(atRate: Float(rate)) }
    }

    private var zoom = (1.0, 0.0, 0.0), shift = CGPoint.zero, mirrored = false
    func crop(_ z: Double, _ x: Double, _ y: Double, mirror: Bool) { zoom = (max(1, z), x, y); mirrored = mirror; needsLayout = true }
    /// Léger déplacement selon le curseur.
    func lean(_ p: CGPoint) { shift = p; needsLayout = true }

    func load(_ p: Picture?, pixels px: Int, speed: Double = 1, way: Int = 0, file: URL? = nil, effect: ((CGImage) -> CGImage)? = nil) {
        player?.pause(); movie?.removeFromSuperlayer(); player = nil; looper = nil; movie = nil
        rate = speed
        let p = p.map { Self.arranged($0, way) }
        self.effect = effect
        current = p
        pixels = px
        token += 1
        streaming = false; shared = nil
        guard let p else { picture.removeAllAnimations(); picture.contents = nil; return }
        let mine = token, small = p.fit(px)
        Self.queue.async {
            let fx = self.effect, first = p.frame(p.index, px).map { fx?($0) ?? $0 }
            DispatchQueue.main.async { if mine == self.token { self.show(first); self.picture.removeAllAnimations() } }
            guard p.delays.count > 1 else { return }
            // Longue animation sans filtre : une vidéo lue par la puce graphique remplace les images en mémoire.
            if opt("lab.movie"), effect == nil, small == nil || p.weight(px) > GifMovie.heavy,
                !opt("access.flashing") || !Flashing.risky(p.delays.indices.map { i in p.frame(i, 16).map(Flashing.light) ?? 0 }, p.delays), let u = GifMovie.url(p, file, min(px, 1600))
            {
                DispatchQueue.main.async { if mine == self.token { self.current = nil; self.addMovie(u) } }
                return
            }
            if let small {
                let set = Shared.frames(effect == nil ? file.flatMap(Shared.stamp).map { "\($0) \(small) \(p.signature)" } : nil) { p.frames(small, fx) }, frames = set.list
                guard frames.count == p.delays.count else { return }
                if opt("access.flashing"), Flashing.risky(set.light, p.delays) {
                    DispatchQueue.main.async {
                        if mine == self.token { Toast.show("eye.trianglebadge.exclamationmark", "Image animée arrêtée : elle clignote trop. Réglable dans Accessibilité.", seconds: 8) }
                    }; return
                }
                DispatchQueue.main.async { if mine == self.token { self.shared = set; self.animate(frames, p.delays) } }
            } else {
                DispatchQueue.main.async { if mine == self.token { self.streaming = true; self.stream(0, mine) } }
            }
        }
    }

    private func show(_ i: CGImage?) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        picture.contents = i
        CATransaction.commit()
    }

    private func animate(_ frames: [Any], _ delays: [Double]) {
        let a = CAKeyframeAnimation(keyPath: "contents"), total = delays.reduce(0, +)
        var t = 0.0
        a.values = frames
        a.keyTimes = delays.map { d in defer { t += d }; return NSNumber(value: t / total) } + [1]
        a.calculationMode = .discrete
        a.duration = total / rate
        a.repeatCount = .infinity
        a.isRemovedOnCompletion = false
        picture.add(a, forKey: "gif")
        current = nil                    // toutes les images sont prêtes : le fichier peut quitter la mémoire
    }

    private func stream(_ i: Int, _ mine: Int) {
        guard mine == token, playing, let p = current else { return }
        next = i
        let start = CACurrentMediaTime(), px = pixels
        let fx = effect
        Self.queue.async {
            let image = p.frame(i, px).map { fx?($0) ?? $0 }
            DispatchQueue.main.async {
                guard mine == self.token, self.playing else { return }
                self.show(image)
                let wait = max(0.01, p.delays[i] / self.rate - (CACurrentMediaTime() - start))
                DispatchQueue.main.asyncAfter(deadline: .now() + wait) { self.stream((i + 1) % p.delays.count, mine) }
            }
        }
    }
    private var next = 0
    private var effect: ((CGImage) -> CGImage)?

    /// À l'envers, ou aller-retour.
    private static func arranged(_ p: Picture, _ way: Int) -> Picture {
        let n = p.delays.count
        guard way > 0, n > 1 else { return p }
        return p.ordered(way == 1 ? Array((0..<n).reversed()) : Array(0..<n) + Array((1..<max(n - 1, 1)).reversed()))
    }

    func play(_ on: Bool) {
        guard on != playing else { return }
        playing = on
        if let player { if on { player.playImmediately(atRate: Float(rate)) } else { player.pause() }; return }
        if on {
            let t = picture.timeOffset
            picture.speed = 1; picture.timeOffset = 0; picture.beginTime = 0
            picture.beginTime = picture.convertTime(CACurrentMediaTime(), from: nil) - t
            if streaming { token += 1; stream(next, token) }
        } else {
            picture.timeOffset = picture.convertTime(CACurrentMediaTime(), from: nil)
            picture.speed = 0
        }
    }
}

// MARK: - Effets

enum Effects {
    static let context = CIContext(options: [.cacheIntermediates: false])
    static func make(_ filter: Int, tint: NSColor?) -> ((CGImage) -> CGImage)? {
        guard filter > 0 || tint != nil else { return nil }
        let theme = NSColor(Prefs.shared.themeColor.color)
        return { image in
            let source = CIImage(cgImage: image)
            var i = source
            func use(_ n: String, _ v: [String: Any] = [:]) { i = i.applyingFilter(n, parameters: v) }
            switch filter {
            case 1: use("CIPhotoEffectNoir")
            case 2: use("CISepiaTone", ["inputIntensity": 0.9])
            case 3: i = i.clampedToExtent().applyingGaussianBlur(sigma: Double(image.width) / 60)
            case 4: use("CIColorMonochrome", ["inputColor": CIColor(color: theme) ?? .blue, "inputIntensity": 0.9])
            case 5: use("CIColorControls", ["inputContrast": 1.35, "inputSaturation": 1.3])
            case 6: use("CIColorInvert")
            default: break
            }
            if let tint { use("CIColorMonochrome", ["inputColor": CIColor(color: tint) ?? .gray, "inputIntensity": 0.45]) }
            return context.createCGImage(i.cropped(to: source.extent), from: source.extent) ?? image
        }
    }

    /// Détoure le sujet, sur le Mac.
    static func subject(_ url: URL, then: @escaping (URL?) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            let r = VNGenerateForegroundInstanceMaskRequest(), h = VNImageRequestHandler(url: url)
            var out: URL?
            if (try? h.perform([r])) != nil, let o = r.results?.first, let b = try? o.generateMaskedImage(ofInstances: o.allInstances, from: h, croppedToInstancesExtent: true) {
                let c = CIImage(cvPixelBuffer: b), u = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString + ".png")
                if (try? context.writePNGRepresentation(of: c, to: u, format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!)) != nil { out = u }
            }
            DispatchQueue.main.async { then(out) }
        }
    }

    /// Réécrit une image fixe ou un GIF en plus petit. Faux si rien n'a été écrit.
    static func shrink(_ from: URL, to: URL, side: Int) -> Bool {
        guard let s = CGImageSourceCreateWithURL(from as CFURL, nil), let type = CGImageSourceGetType(s), case let n = CGImageSourceGetCount(s), n > 0,
              let d = CGImageDestinationCreateWithURL(to as CFURL, type, n, nil) else { return false }
        if let g = CGImageSourceCopyProperties(s, nil) { CGImageDestinationSetProperties(d, g) }
        for i in 0..<n {
            guard
                let f = CGImageSourceCreateThumbnailAtIndex(
                    s, i, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: side] as CFDictionary)
            else { return false }
            var p = CGImageSourceCopyPropertiesAtIndex(s, i, nil) as? [CFString: Any] ?? [:]
            p[kCGImagePropertyOrientation] = 1
            CGImageDestinationAddImage(d, f, p.filter { [kCGImagePropertyGIFDictionary, kCGImagePropertyPNGDictionary, kCGImagePropertyOrientation].contains($0.key) } as CFDictionary)
        }
        return CGImageDestinationFinalize(d)
    }
}
