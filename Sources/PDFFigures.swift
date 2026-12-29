import AppKit
import CryptoKit
import PDFKit

/// Images rangées dans un PDF, reprises telles quelles quand c'est possible : une photo JPEG sort sans être recompressée.
enum PDFFigures {
    struct Result { var files: [URL] = []; var small = 0; var unknown = 0 }
    private enum Found { case raw(Data, String), picture(CGImage) }

    /// Écrit les images dans un nouveau dossier. `step` reçoit la page en cours et rend faux pour arrêter.
    static func extract(_ d: PDFDocument, to dir: URL, step: (Int) -> Bool = { _ in true }) throws -> Result {
        guard d.allowsCopying else { throw PDFTrouble(tr("L'auteur de ce PDF interdit d'en copier le contenu.")) }
        var r = Result(), seen = Set<Data>()
        do { try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true) } catch {
            throw PDFTrouble(trWith("Impossible de créer le dossier « {1} ».", dir.lastPathComponent))
        }
        for n in 0..<d.pageCount {
            guard step(n) else { break }
            autoreleasepool {
                guard let page = d.page(at: n)?.pageRef?.dictionary else { return }
                var k = 0
                for s in streams(page) {
                    guard let dic = CGPDFStreamGetDictionary(s) else { continue }
                    guard let (w, h) = size(dic) else { r.unknown += 1; continue }
                    guard w >= 8, h >= 8 else { r.small += 1; continue }
                    var kind = CGPDFDataFormat.raw
                    guard let data = CGPDFStreamCopyData(s, &kind) as Data? else { r.unknown += 1; continue }
                    // Un logo répété sur chaque page ne sort qu'une fois.
                    guard seen.insert(Data(SHA256.hash(data: data)) + Data("\(w)x\(h)".utf8)).inserted else { continue }
                    guard let f = figure(dic, data, kind, w, h) else { r.unknown += 1; continue }
                    k += 1
                    let name = String(format: "Page %03d image %d", n + 1, k)
                    switch f {
                    case .raw(let data, let ext):
                        let u = dir.appending(path: "\(name).\(ext)")
                        if (try? data.write(to: u, options: .atomic)) != nil { r.files.append(u) }
                    case .picture(let i):
                        let u = dir.appending(path: "\(name).png")
                        guard let out = CGImageDestinationCreateWithURL(u as CFURL, "public.png" as CFString, 1, nil) else { continue }
                        CGImageDestinationAddImage(out, i, nil)
                        if CGImageDestinationFinalize(out) { r.files.append(u) }
                    }
                }
            }
        }
        return r
    }

    /// Début des photos JPEG rangées telles quelles : c'est là que se cachent leurs propres notes.
    static func photos(_ d: PDFDocument) -> [Data] {
        var out: [Data] = []
        for n in 0..<d.pageCount where out.count < 300 {
            autoreleasepool {
                for s in d.page(at: n)?.pageRef?.dictionary.map(streams) ?? [] {
                    var kind = CGPDFDataFormat.raw
                    guard out.count < 300, let i = CGPDFStreamGetDictionary(s), size(i) != nil, let data = CGPDFStreamCopyData(s, &kind) as Data?,
                        kind == .jpegEncoded
                    else { continue }
                    if data.prefix(200_000).range(of: Data("Exif\0\0".utf8)) != nil
                        || data.prefix(200_000).range(of: Data("ns.adobe.com".utf8)) != nil
                    {
                        out.append(Data(data.prefix(400_000)))
                    }
                }
            }
        }
        return out
    }

    /// Toutes les images d'une page, y compris dans les dessins emboîtés.
    private static func streams(_ page: CGPDFDictionaryRef) -> [CGPDFStreamRef] {
        final class Bag { var list: [(name: String, s: CGPDFStreamRef)] = []; var forms: [CGPDFStreamRef] = [] }
        var out: [CGPDFStreamRef] = [], seen = Set<CGPDFStreamRef>()
        func look(_ dic: CGPDFDictionaryRef, _ depth: Int) {
            var res: CGPDFDictionaryRef?, x: CGPDFDictionaryRef?
            guard depth < 12, out.count < 5000 else { return }
            if !CGPDFDictionaryGetDictionary(dic, "Resources", &res) { res = inherited(dic) }
            guard let res, CGPDFDictionaryGetDictionary(res, "XObject", &x), let x else { return }
            let bag = Bag()
            CGPDFDictionaryApplyFunction(
                x,
                { key, o, info in
                    var s: CGPDFStreamRef?, name: UnsafePointer<CChar>?
                    guard let info, CGPDFObjectGetValue(o, .stream, &s), let s, let d = CGPDFStreamGetDictionary(s),
                        CGPDFDictionaryGetName(d, "Subtype", &name), let name
                    else { return }
                    let bag = Unmanaged<Bag>.fromOpaque(info).takeUnretainedValue()
                    if strcmp(name, "Image") == 0 {
                        bag.list.append((String(cString: key), s))
                    } else if strcmp(name, "Form") == 0 {
                        bag.forms.append(s)
                    }
                }, Unmanaged.passUnretained(bag).toOpaque())
            out += bag.list.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }.map(\.s).filter { seen.insert($0).inserted }
            for f in bag.forms where seen.insert(f).inserted { if let d = CGPDFStreamGetDictionary(f) { look(d, depth + 1) } }
        }
        look(page, 0)
        return out
    }
    /// Une page peut reprendre les ressources de son dossier parent.
    private static func inherited(_ dic: CGPDFDictionaryRef) -> CGPDFDictionaryRef? {
        var d = dic
        for _ in 0..<30 {
            var up: CGPDFDictionaryRef?, res: CGPDFDictionaryRef?
            guard CGPDFDictionaryGetDictionary(d, "Parent", &up), let up else { return nil }
            if CGPDFDictionaryGetDictionary(up, "Resources", &res) { return res }
            d = up
        }
        return nil
    }

    private static func figure(_ dic: CGPDFDictionaryRef, _ data: Data, _ kind: CGPDFDataFormat, _ w: Int, _ h: Int) -> Found? {
        let veil = mask(dic)
        if kind != .raw {
            guard let veil else { return .raw(data, kind == .jpegEncoded ? "jpg" : "jp2") }
            guard let s = CGImageSourceCreateWithData(data as CFData, nil), let i = CGImageSourceCreateImageAtIndex(s, 0, nil) else {
                return .raw(data, kind == .jpegEncoded ? "jpg" : "jp2")
            }
            return .picture(faded(i, veil) ?? i)
        }
        guard let i = plain(dic, data, w, h) else { return nil }
        return .picture(veil.flatMap { faded(i, $0) } ?? i)
    }

    /// L'image vue à travers son masque, avec une vraie transparence.
    private static func faded(_ i: CGImage, _ veil: CGImage) -> CGImage? {
        let space = i.colorSpace.flatMap { $0.model == .rgb ? $0 : nil } ?? CGColorSpace(name: CGColorSpace.sRGB)!,
            r = CGRect(x: 0, y: 0, width: i.width, height: i.height)
        guard
            let c = CGContext(
                data: nil, width: i.width, height: i.height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        c.clip(to: r, mask: veil)
        c.draw(i, in: r)
        return c.makeImage()
    }

    private static func int(_ d: CGPDFDictionaryRef, _ k: String) -> Int? {
        var v = CGPDFInteger(0)
        return CGPDFDictionaryGetInteger(d, k, &v) ? v : nil
    }

    /// Largeur et hauteur annoncées, si elles sont vraisemblables. Un PDF peut écrire n'importe quel nombre.
    private static func size(_ d: CGPDFDictionaryRef) -> (Int, Int)? {
        guard let w = int(d, "Width"), let h = int(d, "Height"), (1...30_000).contains(w), (1...30_000).contains(h), w * h <= 150_000_000 else {
            return nil
        }
        return (w, h)
    }

    /// Points écrits sans compression JPEG : on refait l'image d'après sa description.
    private static func plain(_ dic: CGPDFDictionaryRef, _ data: Data, _ w: Int, _ h: Int) -> CGImage? {
        var stencil = CGPDFBoolean(0)
        CGPDFDictionaryGetBoolean(dic, "ImageMask", &stencil)
        let bits = stencil != 0 ? 1 : int(dic, "BitsPerComponent") ?? 8
        var o: CGPDFObjectRef?
        CGPDFDictionaryGetObject(dic, "ColorSpace", &o)
        guard [1, 2, 4, 8, 16].contains(bits), let space = stencil != 0 ? CGColorSpaceCreateDeviceGray() : o.flatMap({ color($0, 0) }) else {
            return nil
        }
        let n = space.numberOfComponents, row = (w * n * bits + 7) / 8
        guard n > 0, n <= 4, data.count >= row * h, let p = CGDataProvider(data: data as CFData) else { return nil }
        let range = decode(dic, n)
        return CGImage(
            width: w, height: h, bitsPerComponent: bits, bitsPerPixel: bits * n, bytesPerRow: row, space: space,
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue),
            provider: p, decode: range, shouldInterpolate: false, intent: .defaultIntent)
    }
    private static func decode(_ dic: CGPDFDictionaryRef, _ n: Int) -> [CGFloat]? {
        var a: CGPDFArrayRef?
        guard CGPDFDictionaryGetArray(dic, "Decode", &a), let a, CGPDFArrayGetCount(a) == n * 2 else { return nil }
        return (0..<n * 2).map {
            var v = CGPDFReal(0); CGPDFArrayGetNumber(a, $0, &v); return v
        }
    }
    /// Transparence rangée à part : une image grise, blanche là où l'image se voit.
    private static func mask(_ dic: CGPDFDictionaryRef) -> CGImage? {
        var s: CGPDFStreamRef?, kind = CGPDFDataFormat.raw
        guard CGPDFDictionaryGetStream(dic, "SMask", &s), let s, let d = CGPDFStreamGetDictionary(s), let (w, h) = size(d),
            let data = CGPDFStreamCopyData(s, &kind) as Data?
        else { return nil }
        let gray =
            kind == .raw
            ? plain(d, data, w, h) : CGImageSourceCreateWithData(data as CFData, nil).flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) }
        return gray.flatMap { g in
            guard
                let c = CGContext(
                    data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceGray(),
                    bitmapInfo: CGImageAlphaInfo.none.rawValue)
            else { return nil }
            c.draw(g, in: CGRect(x: 0, y: 0, width: w, height: h))
            return c.makeImage()
        }
    }

    /// Espace de couleur écrit dans le PDF. Les encres spéciales (Separation, DeviceN) ne sont pas lues.
    private static func color(_ o: CGPDFObjectRef, _ depth: Int) -> CGColorSpace? {
        guard depth < 4 else { return nil }
        var name: UnsafePointer<CChar>?, a: CGPDFArrayRef?
        if CGPDFObjectGetValue(o, .name, &name), let name { return named(String(cString: name)) }
        guard CGPDFObjectGetValue(o, .array, &a), let a, CGPDFArrayGetName(a, 0, &name), let name else { return nil }
        switch String(cString: name) {
        case "ICCBased":
            var s: CGPDFStreamRef?, kind = CGPDFDataFormat.raw
            guard CGPDFArrayGetStream(a, 1, &s), let s, let d = CGPDFStreamGetDictionary(s), let n = int(d, "N") else { return nil }
            if let data = CGPDFStreamCopyData(s, &kind), let c = CGColorSpace(iccData: data), c.numberOfComponents == n { return c }
            return named([1: "DeviceGray", 3: "DeviceRGB", 4: "DeviceCMYK"][n] ?? "")
        case "Indexed", "I":
            var base: CGPDFObjectRef?, high = CGPDFInteger(0), s: CGPDFStringRef?, t: CGPDFStreamRef?, kind = CGPDFDataFormat.raw
            guard CGPDFArrayGetObject(a, 1, &base), let base, let b = color(base, depth + 1), CGPDFArrayGetInteger(a, 2, &high),
                (0...255).contains(high)
            else { return nil }
            var table = Data()
            if CGPDFArrayGetString(a, 3, &s), let s, let p = CGPDFStringGetBytePtr(s) {
                table = Data(bytes: p, count: CGPDFStringGetLength(s))
            } else if CGPDFArrayGetStream(a, 3, &t), let t, let d = CGPDFStreamCopyData(t, &kind) as Data? {
                table = d
            }
            let need = (high + 1) * b.numberOfComponents
            guard table.count >= need else { return nil }
            return [UInt8](table).withUnsafeBufferPointer { CGColorSpace(indexedBaseSpace: b, last: high, colorTable: $0.baseAddress!) }
        case let k: return named(k)
        }
    }
    private static func named(_ s: String) -> CGColorSpace? {
        switch s {
        case "DeviceGray", "CalGray", "G": CGColorSpaceCreateDeviceGray()
        case "DeviceRGB", "CalRGB", "RGB": CGColorSpace(name: CGColorSpace.sRGB)
        case "DeviceCMYK", "CMYK": CGColorSpaceCreateDeviceCMYK()
        default: nil
        }
    }
}
