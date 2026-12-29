import Foundation

// Ce qu'un dossier « build » ou « target » contient vraiment. Un nom de dossier comme « release » ne prouve rien : seuls comptent la marque
// d'un outil et de vrais fichiers compilés. Un seul fichier qui a l'air fait à la main, à n'importe quelle profondeur, et le dossier reste.

enum BuildTraces {
    /// Marque qu'un outil laisse à la racine de son dossier, et sous-dossiers qu'il remplit seul : du code, des pages ou des réglages
    /// recopiés y sont normaux. Un sous-dossier n'est cru que si la marque est là.
    private static let tools: [(mark: String, owns: Set<String>)] = [
        ("CMakeCache.txt", ["_deps", "Testing", ".cmake", "vcpkg_installed"]),
        ("meson-info/meson-info.json", ["meson-info", "meson-logs", "meson-private"]), (".ninja_log", []),
        (".rustc_info.json", ["doc", "package", "tmp"]), ("CACHEDIR.TAG", []),
        ("maven-status/maven-compiler-plugin", maven), ("maven-archiver/pom.properties", maven)
    ]
    private static let maven: Set<String> = [
        "maven-status", "maven-archiver", "classes", "test-classes", "generated-sources", "generated-test-sources", "surefire-reports", "failsafe-reports",
        "site"
    ]
    /// Gradle ne laisse pas de marque : il faut une vraie classe compilée là où lui seul les range.
    private static let gradle = (
        marks: ["classes/java", "classes/kotlin", "classes/groovy", "classes/scala", "intermediates"],
        owns: Set(["classes", "intermediates", "resources", "generated", "reports", "test-results", "tmp", "kotlin", "logs"])
    )
    /// Dossiers de Cargo, à côté de « .fingerprint » dans « debug », « release » ou un profil.
    private static let cargo: Set<String> = [".fingerprint", "deps", "build", "examples", "incremental"]
    /// Une app ou un cadre compilé contient des icônes et des réglages recopiés.
    private static let bundles: Set<String> = ["app", "framework", "bundle", "dsym", "xctest", "appex"]

    private static let objects: Set<String> = ["o", "obj", "a", "so", "dylib", "class", "rlib"]
    /// Sans marque d'outil, rien d'autre que ces fichiers n'est admis à côté des objets.
    private static let products: Set<String> = [
        "d", "lo", "la", "lai", "gch", "pch", "pyc", "jar", "rmeta", "swiftmodule", "swiftdoc", "swiftdeps", "dia", "elf", "hex", "lst",
        "map", "lib", "dll", "exe", "pdb"
    ]
    /// Avec une marque d'outil : ce qu'on écrit ou qu'on garde soi-même. Scripts, réglages, notes, images, mesures, paquets prêts à envoyer.
    private static let own: Set<String> = [
        "sh", "zsh", "bash", "command", "py", "rb", "js", "ts", "swift", "rs", "go", "java", "c", "cc", "cpp", "h", "hpp", "m", "sql", "md", "rst", "txt",
        "tex", "bib", "ipynb", "env", "yml", "yaml", "toml", "ini", "conf", "json", "plist", "entitlements", "icns", "png", "jpg", "jpeg", "heic", "svg", "psd",
        "pdf", "csv", "tsv", "dat", "xls", "xlsx", "doc", "docx", "odt", "ods", "pages", "numbers", "key", "html", "css", "ppt", "pptx", "mov", "mp4", "zip",
        "dmg", "pkg", "db", "sqlite", "odg", "odp", "rtf", "drawio", "gif", "tif", "tiff", "webp", "mp3", "wav", "m4a", "h5", "mat", "stl", "step",
        "dxf", "patch", "diff"
    ]

    /// Au moins une marque ou un objet compilé, et aucun fichier qui a l'air fait à la main.
    static func made(_ p: String) -> Bool {
        let fm = FileManager.default, top = names(p)
        var found = tools.filter { fm.fileExists(atPath: p + "/" + $0.mark) }
        if let m = gradle.marks.first(where: { classes(p + "/" + $0) }) { found.append((m, gradle.owns)) }
        let python = top.contains { n in ["bdist.macosx", "temp.macosx", "bdist.linux", "temp.linux"].contains(where: n.hasPrefix) }
        let marked = !found.isEmpty || python, configured = found.contains { $0.mark == "CMakeCache.txt" || $0.mark.hasPrefix("meson-info") }
        let owned = found.reduce(into: Set<String>()) { $0.formUnion($1.owns) }
        var object = false

        func skipped(_ n: String, _ first: Bool, _ profile: Bool) -> Bool {
            if bundles.contains((n as NSString).pathExtension.lowercased()) || profile && cargo.contains(n) { return true }
            if configured, n == "CMakeFiles" || n.hasSuffix("_autogen") { return true }
            // Android range ses journaux dans « outputs/logs ».
            if owned.contains(n), first || n == "logs" { return true }
            return python && first && (["lib", "bdist", "temp"].contains(n.prefix { $0 != "." }) || n.hasPrefix("scripts-"))
        }
        func fine(_ d: String, _ l: [String], _ first: Bool) -> Bool {
            let profile = l.contains(".fingerprint")
            if profile { object = true }
            for n in l where n != ".DS_Store" {
                let x = d + "/" + n
                var s = stat()
                guard lstat(x, &s) == 0 else { return false }
                switch s.st_mode & S_IFMT {
                case S_IFDIR:
                    // « build/debug » et « build/release » : une configuration par sous-dossier, jugée avec sa propre marque.
                    if first, !marked, tools.prefix(2).contains(where: { fm.fileExists(atPath: x + "/" + $0.mark) }) {
                        guard made(x) else { return false }
                        object = true
                    } else if !skipped(n, first, profile), !fine(x, names(x), false) {
                        return false
                    }
                case S_IFREG:
                    let end = (n as NSString).pathExtension.lowercased()
                    if objects.contains(end) { object = true; continue }
                    if marked ? handmade(n, end, first, configured) : !(s.st_size == 0 || products.contains(end) || compiled(x)) { return false }
                default: continue  // un lien ne garde rien lui-même
                }
            }
            return true
        }
        return fine(p, top, true) && (marked || object)
    }

    private static func handmade(_ n: String, _ end: String, _ first: Bool, _ configured: Bool) -> Bool {
        if n == ".env" || n.hasPrefix(".env.") { return true }
        // Écrits par l'outil : la liste des fichiers installés, celle des commandes, et les fiches cachées de Cargo.
        if first, n == "CMakeCache.txt" || n == "install_manifest.txt" || n.hasPrefix(".rust") { return false }
        if n == "compile_commands.json" { return false }
        // « config.h » et « version.h » sont remplis par CMake ou Meson à partir d'un modèle.
        if configured, end == "h" || end == "hpp", ["config", "version", "export"].contains(where: n.lowercased().contains) { return false }
        return own.contains(end)
    }
    /// Programme ou bibliothèque, reconnu à ses premiers octets : macOS, Linux ou archive d'objets.
    private static func compiled(_ p: String) -> Bool {
        guard let f = FileHandle(forReadingAtPath: p) else { return false }
        defer { try? f.close() }
        let b = [UInt8]((try? f.read(upToCount: 4)) ?? Data())
        return [[0xCF, 0xFA, 0xED, 0xFE], [0xCE, 0xFA, 0xED, 0xFE], [0xCA, 0xFE, 0xBA, 0xBE], [0x7F, 0x45, 0x4C, 0x46], [0x21, 0x3C, 0x61, 0x72]].contains(b)
    }
    private static func classes(_ d: String) -> Bool {
        guard let e = FileManager.default.enumerator(atPath: d) else { return false }
        while let n = e.nextObject() as? String { if ["class", "dex", "jar"].contains((n as NSString).pathExtension) { return true } }
        return false
    }
    private static func names(_ dir: String) -> [String] { (try? FileManager.default.contentsOfDirectory(atPath: dir)) ?? [] }
}
