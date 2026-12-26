import AppKit
import ScreenCaptureKit
import SwiftUI
import Vision

// Captures : longue page assemblée proprement, bibliothèque avec recherche.

/// Assemble des images prises pendant un défilement. Les bandeaux fixes n'apparaissent qu'une fois.
final class LongShot {
    typealias Rows = [[UInt8]]
    private struct Strip { let image: CGImage, y: Int }
    private var strips: [Strip] = [], rows: Rows = [], last: CGImage, foot = 0, offset = 0
    private(set) var still = false
    var height: Int { offset + last.height }

    init(_ first: CGImage) { last = first; rows = Shots.rows(first, 64); strips = [Strip(image: first, y: 0)] }

    /// Écart moyen entre deux lignes, sans la colonne de droite où passe l'ascenseur.
    private static func gap(_ a: [UInt8], _ b: [UInt8]) -> Double { let n = a.count * 95 / 100; var t = 0; for x in 0..<n { t += abs(Int(a[x]) - Int(b[x])) }; return Double(t) / Double(n) }
    /// Bandeaux fixes en haut et en bas : mêmes lignes au même endroit alors que le reste a bougé.
    static func bands(_ a: Rows, _ b: Rows) -> (top: Int, bottom: Int) {
        let h = a.count, most = h * 35 / 100; var t = 0, d = 0
        while t < most, gap(a[t], b[t]) < 1.5 { t += 1 }
        while d < most, gap(a[h - 1 - d], b[h - 1 - d]) < 1.5 { d += 1 }
        return (t, d)
    }
    static func same(_ a: Rows, _ b: Rows) -> Bool { a.count == b.count && zip(a, b).allSatisfy { gap($0, $1) < 1.5 } }
    /// Défilement entre deux images, en lignes. Sur un fond vide, l'écart le plus proche du défilement demandé l'emporte.
    static func shift(_ a: Rows, _ b: Rows, _ top: Int, _ bottom: Int, hint: Int) -> Int? {
        let lo = top, hi = a.count - bottom, room = hi - lo; guard a.count == b.count, room > 20 else { return nil }
        var best: (d: Int, cost: Double)?
        for d in 1..<(room * 9 / 10) {
            var t = 0.0, n = 0.0; let limit = (best?.cost ?? 8) + 0.3
            for y in stride(from: lo, to: hi - d, by: 3) { t += gap(a[y + d], b[y]); n += 1; if n == 40, t / n > limit * 4 { break } }
            let c = t / max(n, 1)
            guard c < 8 else { continue }
            if let x = best { if c < x.cost - 0.3 || abs(c - x.cost) <= 0.3 && abs(d - hint) < abs(x.d - hint) { best = (d, min(c, x.cost)) } } else { best = (d, c) }
        }
        return best?.d
    }
    /// Ligne de raccord, comptée dans la nouvelle image : là où les deux se ressemblent le plus et où rien n'est écrit.
    static func seam(_ a: Rows, _ b: Rows, _ d: Int, _ top: Int, _ bottom: Int) -> Int {
        let end = a.count - bottom - d; guard end > top + 4 else { return top }
        func flat(_ r: [UInt8]) -> Double { let n = r.count * 95 / 100, l = r.prefix(n); return Double(l.max()! - l.min()!) }
        return (top..<end).min { x, y in gap(a[x + d], b[x]) * 8 + flat(b[x]) < gap(a[y + d], b[y]) * 8 + flat(b[y]) } ?? top
    }
    /// Ajoute l'image suivante. Faux quand rien ne se recouvre.
    func add(_ i: CGImage, hint: Int) -> Bool {
        let r = Shots.rows(i, 64); guard i.width == last.width, i.height == last.height else { return false }
        still = Self.same(rows, r); if still { return true }
        let (top, bottom) = Self.bands(rows, r), low = max(foot, bottom)
        guard let d = Self.shift(rows, r, top, low, hint: hint) else { return false }
        let s = Self.seam(rows, r, d, top, low), end = i.height - low
        guard let c = i.cropping(to: CGRect(x: 0, y: s, width: i.width, height: end - s)), let own = Shots.draw(c.width, c.height, { $0.draw(c, in: CGRect(x: 0, y: 0, width: c.width, height: c.height)) }) else { return false }
        offset += d; foot = low; strips.append(Strip(image: own, y: offset + s)); rows = r; last = i
        return true
    }
    func image() -> CGImage? {
        guard strips.count > 1 else { return last }
        let h = height, w = last.width
        return Shots.draw(w, h) { g in
            for s in strips { g.draw(s.image, in: CGRect(x: 0, y: h - s.y - s.image.height, width: w, height: s.image.height)) }
            if foot > 0, let f = last.cropping(to: CGRect(x: 0, y: last.height - foot, width: w, height: foot)) { g.draw(f, in: CGRect(x: 0, y: 0, width: w, height: foot)) }
        }
    }
    /// Défile, attend que la page soit immobile, et assemble.
    @MainActor static func run(_ r: CGRect, going: () -> Bool) async -> CGImage? {
        func shot() async -> CGImage? { await withCheckedContinuation { c in SCScreenshotManager.captureImage(in: r) { i, _ in c.resume(returning: i) } } }
        /// Images chargées en retard, ascenseur qui s'efface : deux vues identiques de suite, deux secondes au plus.
        func calm() async -> CGImage? {
            var a = await shot()
            for _ in 0..<8 {
                try? await Task.sleep(for: .milliseconds(220)); guard let x = a, let y = await shot() else { return a }
                let ok = await Task.detached { same(Shots.rows(x, 64), Shots.rows(y, 64)) }.value; a = y; if ok { break }
            }
            return a
        }
        guard let first = await calm() else { return nil }
        let work = LongShot(first), step = Int(r.height * 0.6), hint = Int(Double(step) * Double(first.height) / r.height)
        CGWarpMouseCursorPosition(CGPoint(x: r.midX, y: r.midY))
        while going(), work.height < 60_000 {
            CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: -Int32(step), wheel2: 0, wheel3: 0)?.post(tap: .cghidEventTap)
            try? await Task.sleep(for: .milliseconds(250))
            guard let i = await calm() else { break }
            let ok = await Task.detached { work.add(i, hint: hint) }.value
            if !ok || work.still { break }
        }
        return await Task.detached { work.image() }.value
    }
}

// MARK: - Bibliothèque

struct ShotInfo: Codable, Equatable, Identifiable { var path = "", app = "", words = "", date = 0.0, read = false; var id: String { path } }

/// Texte et app de chaque capture. Seulement une liste : les images restent où elles sont.
final class ShotBook: Stored<ShotInfo> {
    static let shared = ShotBook("captures-texte", like: ShotInfo())
    private static let work = DispatchQueue(label: "bulle.captures", qos: .utility)
    private var busy = false

    /// « Safari - Titre 2026-12-26 10.20.30 » : l'app est avant le tiret.
    static func app(_ name: String) -> String { let n = name.replacing(/\ \d{4}-\d{2}-\d{2} \d{2}\.\d{2}\.\d{2}.*$/, with: ""); return n == "Capture" ? "" : n.components(separatedBy: " - ").first ?? "" }
    static func words(_ i: CGImage) -> String {
        let r = VNRecognizeTextRequest(); r.recognitionLevel = .accurate; r.recognitionLanguages = ["fr-FR", "en-US"]
        try? VNImageRequestHandler(cgImage: i).perform([r]); return String((r.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator: " ").prefix(4000))
    }
    static func match(_ l: [ShotInfo], _ q: String, _ app: String) -> [ShotInfo] {
        let w = LauncherModel.fold(q).split(separator: " ").map(String.init)
        return l.filter { x in (app.isEmpty || x.app == app) && { let t = LauncherModel.fold([x.app, (x.path as NSString).lastPathComponent, x.words].joined(separator: " ")); return w.allSatisfy(t.contains) }() }
    }
    static func found() -> [ShotInfo] {
        let folder = Shots.root, k: [URLResourceKey] = [.creationDateKey]
        let kept = (FileManager.default.enumerator(at: folder, includingPropertiesForKeys: k, options: [.skipsHiddenFiles, .skipsPackageDescendants])?.prefix(5000).compactMap { $0 as? URL } ?? [])
            .filter { ["png", "jpg", "heic", "tiff"].contains($0.pathExtension) }
        var seen = Set<String>()
        return (kept + Shots.recent()).filter { seen.insert($0.deletingPathExtension().lastPathComponent).inserted }.map {
            ShotInfo(path: $0.path, app: app($0.deletingPathExtension().lastPathComponent), date: ((try? $0.resourceValues(forKeys: Set(k)))?.creationDate ?? .distantPast).timeIntervalSince1970)
        }.sorted { $0.date > $1.date }
    }
    /// Retrouve les fichiers, garde ce qui a déjà été lu, puis lit le reste par petits paquets.
    func sync() {
        guard !busy else { return }; busy = true; let known = Dictionary(list.map { ($0.path, $0) }) { a, _ in a }
        Self.work.async {
            var l = Self.found().map { known[$0.path] ?? $0 }
            DispatchQueue.main.async { self.list = l }
            if opt("cap.read") {
                for (k, i) in l.indices.filter({ !l[$0].read }).prefix(400).enumerated() {
                    autoreleasepool { l[i].words = Shots.load(URL(fileURLWithPath: l[i].path)).map(Self.words) ?? ""; l[i].read = true }
                    if k % 8 == 7 { let now = l; DispatchQueue.main.async { self.list = now } }
                }
            }
            DispatchQueue.main.async { self.list = l; self.busy = false }
        }
    }
}

struct ShotLibrary: View {
    @ObservedObject private var book = ShotBook.shared
    @StateObject private var q = Box("")
    @StateObject private var app = Box("")
    @StateObject private var two = Box<[String]>([])
    static func show() { ToolWindow.show("Bibliothèque de captures", CGSize(width: 820, height: 600)) { ShotLibrary() }; ShotBook.shared.sync() }
    private func open(_ p: String) { if let i = Shots.load(URL(fileURLWithPath: p)) { Editor.open(i, URL(fileURLWithPath: p).deletingPathExtension().lastPathComponent) } }
    var body: some View {
        let l = ShotBook.match(book.list, q.v, app.v), left = opt("cap.read") ? book.list.filter { !$0.read }.count : 0
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                TextField("Un mot écrit dans la capture, une app, une date", text: $q.v).textFieldStyle(.roundedBorder)
                Picker("App", selection: $app.v) { Text("Toutes les apps").tag(""); ForEach(Set(book.list.map(\.app)).filter { !$0.isEmpty }.sorted(), id: \.self) { Text($0).tag($0) } }.labelsHidden().fixedSize()
            }
            if l.isEmpty {
                Text(book.list.isEmpty ? "Aucune capture pour l'instant. Celles que tu feras avec Bulle arriveront ici." : "Aucune capture ne correspond.").foregroundStyle(.secondary).frame(
                    maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 170), spacing: 10)], spacing: 10) {
                        ForEach(l.prefix(300)) { x in
                VStack(spacing: 4) {
                    PathThumb(path: x.path).frame(height: 105)
                    Text(x.app.isEmpty ? "Capture" : x.app).font(.caption.weight(.medium)).lineLimit(1)
                    Text(Date(timeIntervalSince1970: x.date).formatted(date: .abbreviated, time: .shortened)).font(.caption2).foregroundStyle(.secondary)
                }.padding(8).background(two.v.contains(x.path) ? Color.accentColor.opacity(0.35) : .clear, in: .rect(cornerRadius: 12)).tile(12).contentShape(.rect)
                .onTapGesture(count: opt("access.single") ? 1 : 2) { open(x.path) }.onTapGesture { if two.v.contains(x.path) { two.v.removeAll { $0 == x.path } } else { two.v = two.v.suffix(1) + [x.path] } }
                .onDrag { NSItemProvider(contentsOf: URL(fileURLWithPath: x.path)) ?? NSItemProvider() }
                .accessibilityElement(children: .combine).accessibilityAddTraits(.isButton).accessibilityAction { open(x.path) }
                .contextMenu {
                    Button("Annoter") { open(x.path) }; Button("Copier l'image") { if let i = Shots.load(URL(fileURLWithPath: x.path)) { Shots.copy(i) } }
                    Button("Copier le texte lu") { Clipboard.shared.copy(x.words) }.disabled(x.words.isEmpty)
                    Button("Montrer dans le Finder") { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: x.path)]) }
                    Button("Mettre à la corbeille") { Trash.shared.add([URL(fileURLWithPath: x.path)]); book.list.removeAll { $0.path == x.path } }
                }
            } } } }
            HStack {
                Text(left > 0 ? "Lecture du texte : encore \(left)" : "\(l.count) captures. Double clic pour ouvrir, choisis-en deux pour comparer.").font(.caption).foregroundStyle(.secondary); Spacer()
                Button("Comparer") { if let a = Shots.load(URL(fileURLWithPath: two.v[0])), let b = Shots.load(URL(fileURLWithPath: two.v[1])) { Compare.show(a, b) } }.disabled(two.v.count < 2)
                Button("Vider l'historique…") {
                    if AskMore.confirm("Mettre les captures de l'historique à la corbeille ?", "Celles que tu as enregistrées dans ton dossier restent.", ok: "Corbeille", danger: true) {
                        for u in Shots.recent() { try? FileManager.default.trashItem(at: u, resultingItemURL: nil) }; book.sync()
                    }
                }
            }
        }
    }
}
