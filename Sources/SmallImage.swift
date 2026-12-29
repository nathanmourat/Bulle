import AppKit
import ImageIO

/// Image lue à la taille où elle s'affiche. Une photo de 48 Mpx prend 190 Mo en entier, et moins d'un Mo dans une fiche.
enum SmallImage {
    /// Une même image redemandée à chaque dessin n'est lue qu'une fois. 24 Mo au plus, rendus quand macOS manque de mémoire.
    private static let cache: NSCache<NSString, NSImage> = {
        let c = NSCache<NSString, NSImage>()
        c.totalCostLimit = 24 << 20
        return c
    }()
    static func forget() { cache.removeAllObjects() }

    /// `side` : le plus grand côté, en points. Un dessin vectoriel (PDF, SVG) garde sa netteté.
    static func read(_ u: URL, side: CGFloat) -> NSImage? {
        let pixels = Int(side * (NSScreen.screens.map(\.backingScaleFactor).max() ?? 2))
        let date = (try? u.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate?.timeIntervalSince1970 ?? 0
        let key = "\(u.path) \(date) \(pixels)" as NSString
        if let i = cache.object(forKey: key) { return i }
        guard let s = CGImageSourceCreateWithURL(u as CFURL, nil),
            let p = CGImageSourceCopyPropertiesAtIndex(s, 0, nil) as? [CFString: Any], p[kCGImagePropertyPixelWidth] != nil,
            let c = CGImageSourceCreateThumbnailAtIndex(
                s, 0,
                [
                    kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                    kCGImageSourceShouldCacheImmediately: true, kCGImageSourceThumbnailMaxPixelSize: pixels
                ] as CFDictionary)
        else { return NSImage(contentsOf: u) }
        // La taille annoncée reste celle de l'image : la mise en page ne change pas.
        let w = p[kCGImagePropertyPixelWidth] as? Double ?? Double(c.width), h = p[kCGImagePropertyPixelHeight] as? Double ?? Double(c.height)
        let full = max(w, h), k = full > 0 ? full / Double(max(c.width, c.height)) : 1
        let i = NSImage(cgImage: c, size: NSSize(width: Double(c.width) * k, height: Double(c.height) * k))
        cache.setObject(i, forKey: key, cost: c.bytesPerRow * c.height)
        return i
    }
}
