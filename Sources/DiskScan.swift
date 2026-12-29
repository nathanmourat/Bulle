import Darwin
import Foundation

// Lecture d'un dossier entier : place réellement occupée, sans suivre les liens, sans sortir du disque.

/// Un dossier ou un gros fichier. Les plus petits sont additionnés dans `rest`, pour que la mémoire reste bornée.
final class DiskNode {
    let name: String, folder: Bool
    fileprivate(set) var size: Int64 = 0
    fileprivate(set) var files = 0
    fileprivate(set) var children: [DiskNode] = []
    fileprivate(set) var rest: Int64 = 0
    fileprivate(set) var restCount = 0
    /// macOS a refusé de lire ce dossier.
    fileprivate(set) var closed = false
    fileprivate var floor: Int64 = -1
    init(_ name: String, folder: Bool) { self.name = name; self.folder = folder }

    static let kept = 60
    fileprivate func add(_ c: DiskNode) {
        children.append(c)
        if children.count >= Self.kept * 6 { trim() }
    }
    /// Garde les plus gros, additionne les autres.
    fileprivate func trim(_ n: Int = DiskNode.kept) {
        children.sort { $0.size > $1.size }
        guard children.count > n else { return }
        for c in children[n...] { rest += c.size; restCount += 1 }
        children.removeLast(children.count - n)
        floor = max(floor, children.last?.size ?? 0)
    }
    /// Retire de tout l'arbre ce qui pèse moins que `least`. Rend le nombre d'éléments gardés.
    fileprivate func prune(_ least: Int64) -> Int {
        var keep: [DiskNode] = [], n = 1
        for c in children { if c.size < least { rest += c.size; restCount += 1 } else { keep.append(c); n += c.prune(least) } }
        children = keep
        return n
    }
}

struct DiskResult {
    let path: String, root: DiskNode
    var denied = 0, links = 0, stopped = false
    /// Chemins des « .git » rencontrés, 200 au plus.
    var repos: [String] = []
}

enum DiskScan {
    struct Progress: Equatable { var files = 0, bytes: Int64 = 0, now = "" }
    /// Au-delà, les plus petits dossiers sont réunis : environ 20 Mo de mémoire au plus.
    static let maxNodes = 80_000

    /// À lancer hors du fil principal. `said` est appelé au plus sept fois par seconde, sur le même fil.
    static func run(_ path: String, halt: StopFlag = StopFlag(), most: Int = maxNodes, said: (Progress) -> Void = { _ in }) -> DiskResult? {
        // Un dossier resté dans le nuage ne doit pas se télécharger juste pour être pesé.
        let policy = getiopolicy_np(IOPOL_TYPE_VFS_MATERIALIZE_DATALESS_FILES, IOPOL_SCOPE_THREAD)
        setiopolicy_np(IOPOL_TYPE_VFS_MATERIALIZE_DATALESS_FILES, IOPOL_SCOPE_THREAD, IOPOL_MATERIALIZE_DATALESS_FILES_OFF)
        defer { setiopolicy_np(IOPOL_TYPE_VFS_MATERIALIZE_DATALESS_FILES, IOPOL_SCOPE_THREAD, max(policy, 0)) }

        guard let first = strdup(path) else { return nil }
        defer { free(first) }
        var argv: [UnsafeMutablePointer<CChar>?] = [first, nil]
        // Liens non suivis, volumes montés exclus, dossier de travail de Bulle inchangé.
        guard let tree = fts_open(&argv, FTS_PHYSICAL | FTS_XDEV | FTS_NOCHDIR, nil) else { return nil }
        defer { fts_close(tree) }

        var open: [DiskNode] = [], root: DiskNode?, seen = Set<UInt64>(), count = 0, nodes = 0, least: Int64 = 4096
        var p = Progress(), last = DispatchTime.now().uptimeNanoseconds, denied = 0, links = 0, stopped = false, repos: [String] = []

        func leave(_ closed: Bool) {
            guard let d = open.popLast() else { return }
            d.closed = closed
            d.trim()
            nodes += 1
            guard let up = open.last else { root = d; return }
            up.size += d.size
            up.files += d.files
            up.add(d)
            if nodes > most {
                // Les dossiers encore ouverts restent : seul leur contenu déjà lu est resserré.
                least *= 4
                nodes = open.reduce(0) { $0 + $1.prune(least) }
            }
        }

        while let e = fts_read(tree) {
            count += 1
            if count % 256 == 0 {
                if halt.up { stopped = true; break }
                let t = DispatchTime.now().uptimeNanoseconds
                if t - last > 150_000_000 {
                    last = t
                    p.now = String(cString: e.pointee.fts_path)
                    said(p)
                }
            }
            let info = Int32(e.pointee.fts_info)
            if e.pointee.fts_namelen == 4, info != FTS_DP, repos.count < 200, name(e) == ".git" { repos.append(String(cString: e.pointee.fts_path)) }
            switch info {
            case FTS_D:
                open.append(DiskNode(name(e), folder: true))
            case FTS_DP:
                leave(false)
            case FTS_DNR:
                denied += 1
                leave(true)
            case FTS_NS, FTS_ERR, FTS_DC:
                if info != FTS_DC { denied += 1 }
            default:
                guard let s = e.pointee.fts_statp?.pointee else { continue }
                // Un fichier à deux noms ne prend sa place qu'une fois.
                if s.st_nlink > 1, !seen.insert(UInt64(s.st_ino)).inserted { links += 1; continue }
                let bytes = Int64(s.st_blocks) * 512
                p.files += 1
                p.bytes += bytes
                guard let d = open.last else {
                    let one = DiskNode(name(e), folder: false)
                    one.size = bytes
                    one.files = 1
                    root = one
                    continue
                }
                d.size += bytes
                d.files += 1
                if bytes <= d.floor || bytes == 0 { d.rest += bytes; d.restCount += 1; continue }
                let f = DiskNode(name(e), folder: false)
                f.size = bytes
                f.files = 1
                nodes += 1
                d.add(f)
            }
        }
        guard !stopped, let root else { return stopped ? DiskResult(path: path, root: DiskNode("", folder: true), stopped: true) : nil }
        return DiskResult(path: path, root: root, denied: denied, links: links, repos: repos)
    }
    private static func name(_ e: UnsafeMutablePointer<FTSENT>) -> String {
        // Fin du chemin : plus rapide que de le relire en entier pour chaque fichier.
        let full = Int(e.pointee.fts_pathlen), own = Int(e.pointee.fts_namelen)
        return String(cString: e.pointee.fts_path + max(0, full - own))
    }
}

/// Rectangles d'aires proportionnelles, les moins allongés possible (Bruls, Huizing et van Wijk, « Squarified treemaps », 2000).
enum Treemap {
    /// `sizes` du plus grand au plus petit. Rend un rectangle par taille, dans le même ordre.
    static func layout(_ sizes: [Double], _ r: CGRect) -> [CGRect] {
        let total = sizes.reduce(0, +)
        guard total > 0, total.isFinite, r.width > 0, r.height > 0 else { return sizes.map { _ in .zero } }
        let k = r.width * r.height / total, areas = sizes.map { max(0, $0) * k }
        var out: [CGRect] = [], left = r, i = 0
        while i < areas.count {
            let side = min(left.width, left.height)
            var row = [areas[i]], sum = areas[i]
            while i + row.count < areas.count {
                let next = areas[i + row.count]
                guard worst(row, sum, side) >= worst(row + [next], sum + next, side) else { break }
                row.append(next)
                sum += next
            }
            let last = i + row.count == areas.count, thick = side > 0 ? sum / side : 0
            var at: CGFloat = 0
            if left.width >= left.height {
                let w = last ? left.width : min(thick, left.width)
                for a in row { let h = sum > 0 ? side * a / sum : 0; out.append(CGRect(x: left.minX, y: left.minY + at, width: w, height: h)); at += h }
                left = CGRect(x: left.minX + w, y: left.minY, width: left.width - w, height: left.height)
            } else {
                let h = last ? left.height : min(thick, left.height)
                for a in row { let w = sum > 0 ? side * a / sum : 0; out.append(CGRect(x: left.minX + at, y: left.minY, width: w, height: h)); at += w }
                left = CGRect(x: left.minX, y: left.minY + h, width: left.width, height: left.height - h)
            }
            i += row.count
        }
        return out
    }
    /// Le plus mauvais rapport longueur sur largeur d'une rangée.
    private static func worst(_ row: [Double], _ sum: Double, _ side: Double) -> Double {
        guard let big = row.max(), let small = row.min(), small > 0, sum > 0 else { return .infinity }
        return max(side * side * big / (sum * sum), sum * sum / (side * side * small))
    }

    /// Voisin dans une direction, pour se déplacer au clavier.
    static func next(_ i: Int, _ r: [CGRect], dx: CGFloat, dy: CGFloat) -> Int {
        guard r.indices.contains(i) else { return 0 }
        let a = r[i]
        let l = r.indices.filter { k in
            guard k != i else { return false }
            let ahead = dx != 0 ? (r[k].midX - a.midX) * dx : (r[k].midY - a.midY) * dy
            let shared = dx != 0 ? min(a.maxY, r[k].maxY) - max(a.minY, r[k].minY) : min(a.maxX, r[k].maxX) - max(a.minX, r[k].minX)
            return ahead > 0.5 && shared > 0.5
        }
        return l.min { far(a, r[$0], dx) < far(a, r[$1], dx) } ?? i
    }
    private static func far(_ a: CGRect, _ b: CGRect, _ dx: CGFloat) -> CGFloat {
        let along = dx != 0 ? abs(a.midX - b.midX) : abs(a.midY - b.midY), side = dx != 0 ? abs(a.midY - b.midY) : abs(a.midX - b.midX)
        return along + side * 0.5
    }
}
