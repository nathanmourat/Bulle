import AppKit

/// Pendant que macOS prépare l'app (environ 75 ms au lancement), les autres cœurs lisent les réglages, le profil et les icônes du dock.
/// Le dock les trouve prêts au moment de se dessiner.
enum Early {
    private static let group = DispatchGroup(), lock = NSLock()
    private static var icons: [String: DockModel.Info] = [:], saved: (list: [Profile], current: UUID)?, started = false

    static func start() {
        started = true
        DispatchQueue.global(qos: .userInteractive).async(group: group) {
            _ = Opts.byID
            let p = Profiles.read()
            lock.withLock { saved = p }
            // « clock: », « group: » et « https: » ne sont pas des fichiers.
            let now = p.list.first { $0.id == p.current }, pinned = (now?.apps ?? []) + (now?.groups ?? []).flatMap(\.apps)
            let open = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }.compactMap { $0.bundleURL?.path }
            let all = Array(Set(pinned.filter { $0.hasPrefix("/") } + open)).filter { FileManager.default.fileExists(atPath: $0) }
            DispatchQueue.concurrentPerform(iterations: all.count) { i in
                let x = autoreleasepool { DockModel.read(all[i]) }
                lock.withLock { icons[all[i]] = x }
            }
        }
    }
    static var profiles: (list: [Profile], current: UUID)? {
        guard started else { return nil }
        group.wait()
        return lock.withLock { defer { saved = nil }; return saved }
    }
    /// Une icône ne sert qu'une fois : le dock la garde ensuite lui-même.
    static func icon(_ path: String) -> DockModel.Info? {
        guard started else { return nil }
        group.wait()
        return lock.withLock { icons.removeValue(forKey: path) }
    }
}
