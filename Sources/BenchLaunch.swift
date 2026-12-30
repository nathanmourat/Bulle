#if DEBUG
import AppKit

/// Bulle --mesures demarrage [secondes] : lance vraiment Bulle, dock compris, sans rien montrer, puis mesure ce qu'elle coûte sans qu'on y touche.
/// Fenêtres transparentes, aucun raccourci pris, aucune icône en haut, aucune connexion, aucune question de macOS.
enum Launch {
    static let wanted = CommandLine.arguments.contains("demarrage")
    private static var tools: [String: Int] = [:]
    private static let lock = NSLock()

    static func start() {
        var d = UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain)
        d["o.safety.offline"] = true
        if CommandLine.arguments.contains("--complement") { d["companion"] = true; TestsCompanion.fake() }
        UserDefaults.standard.setVolatileDomain(d, forName: UserDefaults.argumentDomain)
        // Un arrêt brutal dit d'où il vient : sans débogueur, macOS n'en garde pas toujours la trace.
        signal(SIGABRT) { _ in
            var l = [UnsafeMutableRawPointer?](repeating: nil, count: 40)
            backtrace_symbols_fd(&l, backtrace(&l, 40), 2)
            _exit(134)
        }
        count()
        // « --raccourci » : la recherche est demandée dès le premier tour de boucle, avant que les services soient prêts.
        if CommandLine.arguments.contains("--raccourci") {
            DispatchQueue.main.async {
                let t = CACurrentMediaTime()
                delegate.perform(.search)
                LauncherModel.shared.query = "12*3"
                let ok = LauncherModel.shared.shown && !LauncherModel.shared.results.isEmpty
                print("raccourci pressé aussitôt : \(ok ? "la recherche répond" : "SANS EFFET") en \(Fmt.n((CACurrentMediaTime() - t) * 1000, 3)) ms")
                delegate.perform(.search)
            }
        }
        if CommandLine.arguments.contains("--complement") { Timer.scheduledTimer(withTimeInterval: 4, repeats: false) { _ in TestsCompanion.live() } }
        if CommandLine.arguments.contains("--usage") { setbuf(stdout, nil); Timer.scheduledTimer(withTimeInterval: 6, repeats: false) { _ in Use.run() }; return }
        let rest = CommandLine.arguments.last.flatMap(Double.init) ?? 20
        DispatchQueue.main.asyncAfter(deadline: .now() + (rest > 15 ? 30 : 8)) {
            let early = tools
            let a = Bench.busy, t = CACurrentMediaTime()
            DispatchQueue.main.asyncAfter(deadline: .now() + rest) {
                let cpu = 100 * (Bench.busy - a) / (CACurrentMediaTime() - t)
                let docks = NSApp.windows.filter { $0.isVisible }.count
                print("dock affiché : \(Int(Boot.length * 1000)) ms")
                print("mémoire du dock seul : \(Fmt.n(Bench.megabytes, 4)) Mo, dont \(Fmt.n(Bench.graphics, 3)) Mo graphiques ; \(docks) fenêtres")
                print("processeur au repos : \(Fmt.n(cpu, 3)) % d'un cœur sur \(Int(rest)) s")
                print("programmes lancés : \(said(early)) au démarrage ; \(said(tools.merging(early) { $0 - $1 }.filter { $0.value > 0 })) ensuite")
                if CommandLine.arguments.contains("--detail") { print(Cost.text) }
                exit(0)
            }
        }
    }
    private static func said(_ l: [String: Int]) -> String {
        l.isEmpty ? "aucun" : l.sorted { $0.key < $1.key }.map { "\($0.key) × \($0.value)" }.joined(separator: ", ")
    }
    /// Compte chaque programme externe lancé par Bulle.
    private static func count() {
        let real: AnyClass = type(of: Process()), s = NSSelectorFromString("launchAndReturnError:")
        guard let m = class_getInstanceMethod(real, s) else { return }
        typealias Run = @convention(c) (Process, Selector, UnsafeMutableRawPointer?) -> Bool
        let old = unsafeBitCast(method_getImplementation(m), to: Run.self)
        let new: @convention(block) (Process, UnsafeMutableRawPointer?) -> Bool = { p, e in
            lock.withLock { tools[p.executableURL?.lastPathComponent ?? "?", default: 0] += 1 }
            return old(p, s, e)
        }
        method_setImplementation(m, imp_implementationWithBlock(new))
    }
}
#endif
