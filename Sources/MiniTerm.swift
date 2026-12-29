import AppKit
import SwiftUI

// Mini-terminal : un vrai zsh dans un pseudo-terminal, avec un affichage en texte simple.
// Pas de couleurs ni de programmes plein écran (vim, top, less) : pour ceux-là, il faut Terminal.

/// Ce que le programme écrit, rangé en lignes. Comprend le retour chariot, l'effacement et les petits déplacements, ignore le reste.
struct TermScreen {
    static let maxLines = 1500
    /// Une ligne plus longue passe à la suivante, comme zsh s'y attend pour placer son invite.
    var width: Int
    /// `follows` : suite de la ligne d'avant, coupée au bord. Elle s'y recolle dans le texte, pour qu'un long chemin se copie entier.
    struct Line { var signs: [Unicode.Scalar] = [], follows = false }
    private(set) var lines = [Line()]
    private var row = 0, column = 0
    init(width: Int = 100) { self.width = max(2, width) }
    private enum Mode { case text, escape, command, title, titleEnd, skip }
    private var mode = Mode.text, numbers = "", pending: [UInt8] = []

    var text: String {
        var out: [UInt8] = []
        out.reserveCapacity(lines.count * 64)
        for (i, l) in lines.enumerated() {
            if i > 0, !l.follows { out.append(10) }
            // zsh remplit le bout des lignes d'espaces : ils gêneraient pour copier. Ceux d'avant le curseur restent.
            let used = i + 1 < lines.count && lines[i + 1].follows ? l.signs.count : (l.signs.lastIndex { $0 != " " } ?? -1) + 1
            for u in l.signs[..<max(used, i == row ? min(column, l.signs.count) : 0)] {
                if u.value < 128 { out.append(UInt8(u.value)) } else { out.append(contentsOf: UTF8.encode(u) ?? UTF8.encodedReplacementCharacter) }
            }
        }
        return String(decoding: out, as: UTF8.self)
    }

    mutating func feed(_ new: [UInt8]) {
        let all = pending + new
        // Une lettre accentuée peut arriver coupée en deux : la fin attend la suite.
        var end = all.count
        for back in 1...3 where all.count >= back {
            let b = all[all.count - back]
            if b & 0xC0 == 0x80 { continue }
            let need = b >= 0xF0 ? 4 : b >= 0xE0 ? 3 : b >= 0xC0 ? 2 : 1
            if need > back { end = all.count - back }
            break
        }
        pending = Array(all[end...])
        for u in String(decoding: all[..<end], as: UTF8.self).unicodeScalars { take(u) }
    }

    private mutating func take(_ u: Unicode.Scalar) {
        switch mode {
        case .text: plain(u)
        case .escape:
            mode = .text
            switch u {
            case "[": mode = .command; numbers = ""
            case "]", "P", "_", "^": mode = .title
            case "(", ")", "#", "%": mode = .skip
            case "c": self = TermScreen(width: width)
            default: break
            }
        case .command:
            if (0x40...0x7E).contains(u.value) { mode = .text; command(u) } else if numbers.count < 40 { numbers.unicodeScalars.append(u) }
        case .title: if u == "\u{7}" { mode = .text } else if u == "\u{1b}" { mode = .titleEnd }
        case .titleEnd: mode = u == "\\" ? .text : .title
        case .skip: mode = .text
        }
    }
    private mutating func plain(_ u: Unicode.Scalar) {
        switch u {
        case "\u{1b}": mode = .escape
        case "\n": down()
        case "\r": column = 0
        case "\u{8}": column = max(0, column - 1)
        case "\t": repeat { put(" ") } while column % 8 != 0
        default: if u.value >= 32, u.value != 127 { put(u) }
        }
    }
    private mutating func put(_ u: Unicode.Scalar) {
        if column >= width {
            down()
            column = 0
            lines[row].follows = true
        } else if column == 0 {
            lines[row].follows = false
        }  // réécrite depuis le début : ce n'est plus une suite
        while lines[row].signs.count < column { lines[row].signs.append(" ") }
        if column < lines[row].signs.count { lines[row].signs[column] = u } else { lines[row].signs.append(u) }
        column += 1
    }
    private mutating func down() {
        row += 1
        if row >= lines.count { lines.append(Line()) }
        if lines.count > Self.maxLines {
            // Par paquets : retirer une ligne à la fois coûterait cher pendant un long affichage.
            lines.removeFirst(200)
            row = max(0, row - 200)
        }
    }
    private mutating func command(_ u: Unicode.Scalar) {
        let n = min(4000, Int(numbers.split(separator: ";").first ?? "") ?? 0), one = max(1, n), count = lines[row].signs.count
        switch u {
        case "K":
            if n == 2 {
                lines[row].signs = []
            } else if n == 1 {
                for i in 0..<min(column + 1, count) { lines[row].signs[i] = " " }
            } else if column < count {
                lines[row].signs.removeLast(count - column)
            }
        case "J":
            if n >= 2 {
                lines = [Line()]; row = 0; column = 0
            } else if n == 0 {
                if column < count { lines[row].signs.removeLast(count - column) }; if row + 1 < lines.count { lines.removeLast(lines.count - row - 1) }
            }
        case "A": row = max(0, row - one)
        case "B": row = min(lines.count - 1, row + one)
        case "C": column = min(width - 1, column + one)
        case "D": column = max(0, column - one)
        case "G": column = min(width, one) - 1
        case "P": if column < count { lines[row].signs.removeSubrange(column..<min(count, column + one)) }
        default: break
        }
    }
}

final class MiniTerm: ObservableObject {
    @Published private(set) var text = ""
    @Published private(set) var alive = false
    /// Le programme attend un mot de passe : la saisie se cache et n'entre pas dans l'historique.
    @Published private(set) var secret = false
    private(set) var pid: pid_t = 0
    private(set) var history: [String] = []
    private var master: Int32 = -1, reader: DispatchSourceRead?, ending: DispatchSourceProcess?
    private let queue = DispatchQueue(label: "bulle.terminal"), output = DispatchQueue(label: "bulle.terminal.saisie")
    // Utilisés seulement sur `queue`.
    private var screen = TermScreen(), seen = true, planned = false, dirty = false, next = 0.0, burst = 0.0, last = 0.0
    /// Faux quand le tiroir est replié : la commande continue, mais rien n'est préparé pour l'écran.
    var watched = true {
        didSet {
            guard watched != oldValue else { return }
            let on = watched
            queue.async { [weak self] in
                self?.seen = on
                if on { self?.plan() }
            }
        }
    }

    /// Ouvre zsh dans ce dossier. Sa configuration habituelle (~/.zshrc) est lue, comme dans Terminal.
    func start(in folder: String, columns: Int = 100) {
        guard !alive else { return }
        var m: Int32 = -1, s: Int32 = -1, name = [CChar](repeating: 0, count: 128)
        let wide = Self.wide(columns)
        var size = winsize(ws_row: 30, ws_col: UInt16(wide), ws_xpixel: 0, ws_ypixel: 0)
        guard openpty(&m, &s, &name, nil, &size) == 0 else { text = tr("macOS n'a pas pu ouvrir de terminal."); return }

        var actions: posix_spawn_file_actions_t?, attributes: posix_spawnattr_t?
        posix_spawn_file_actions_init(&actions)
        posix_spawnattr_init(&attributes)
        defer { posix_spawn_file_actions_destroy(&actions); posix_spawnattr_destroy(&attributes) }
        posix_spawn_file_actions_addopen(&actions, 0, "/dev/null", O_RDONLY, 0)
        posix_spawn_file_actions_addopen(&actions, 1, "/dev/null", O_WRONLY, 0)
        posix_spawn_file_actions_addopen(&actions, 2, "/dev/null", O_WRONLY, 0)
        posix_spawn_file_actions_addchdir(&actions, folder)
        // Une session à part : ⌃C n'atteint que la commande en cours, et rien d'autre de Bulle n'est transmis.
        posix_spawnattr_setflags(&attributes, Int16(POSIX_SPAWN_SETSID | POSIX_SPAWN_CLOEXEC_DEFAULT))

        // sh ouvre le terminal lui-même : c'est ce qui en fait le terminal de la session. +Z : pas d'édition de ligne, Bulle s'en charge.
        var shell = ["/bin/zsh", "-l", "-i", "+Z"], env = Self.environment
        #if DEBUG
        if Unseen.on { shell = ["/bin/zsh", "-f", "-i", "+Z"]; env["HOME"] = NSTemporaryDirectory(); env["PS1"] = "%% " }
        #endif
        let tty = String(cString: name)
        let args = ["/bin/sh", "-c", "exec <\"$1\" >\"$1\" 2>&1; shift; exec \"$@\"", "bulle", tty] + shell
        var argv = args.map { strdup($0) } + [nil], envp = env.map { strdup("\($0)=\($1)") } + [nil]
        defer { argv.forEach { free($0) }; envp.forEach { free($0) } }
        var p: pid_t = 0
        guard posix_spawn(&p, "/bin/sh", &actions, &attributes, &argv, &envp) == 0 else {
            close(m)
            close(s)
            text = tr("macOS n'a pas pu ouvrir de terminal.")
            return
        }
        master = m
        pid = p
        alive = true
        _ = fcntl(m, F_SETFL, O_NONBLOCK)
        // L'autre bout reste ouvert ici : sinon, le temps que le shell l'ouvre à son tour, macOS croirait le terminal déjà fermé.
        for f in [m, s] { _ = fcntl(f, F_SETFD, FD_CLOEXEC) }
        queue.async { [self] in screen = TermScreen(width: wide) }

        let r = DispatchSource.makeReadSource(fileDescriptor: m, queue: queue)
        r.setEventHandler { [weak self] in self?.read(m) }
        // Fermé après les dernières saisies : elles passent par la même file.
        r.setCancelHandler { [output] in
            output.async {
                close(m)
                close(s)
            }
        }
        reader = r
        r.resume()
        let e = DispatchSource.makeProcessSource(identifier: p, eventMask: .exit, queue: .main)
        e.setEventHandler { [weak self] in
            // macOS prévient un peu avant que le programme soit vraiment rendu : on l'attend à part, pour ne pas laisser de zombie.
            DispatchQueue.global(qos: .utility).async {
                var status: Int32 = 0; waitpid(p, &status, 0)
            }
            self?.ended(p)
        }
        ending = e
        e.resume()
    }

    private static func wide(_ n: Int) -> Int { min(max(n, 40), 300) }
    /// Le tiroir s'est ouvert sur un autre écran : le shell apprend sa nouvelle largeur.
    func resize(_ columns: Int) {
        guard alive else { return }
        let wide = Self.wide(columns)
        var size = winsize(ws_row: 30, ws_col: UInt16(wide), ws_xpixel: 0, ws_ypixel: 0)
        _ = ioctl(master, TIOCSWINSZ, &size)
        queue.async { [self] in screen.width = wide }
    }

    private static var environment: [String: String] {
        let now = ProcessInfo.processInfo.environment
        var e = now.filter { ["HOME", "USER", "LOGNAME", "TMPDIR", "SSH_AUTH_SOCK", "PATH"].contains($0.key) }
        let l = Locale.current, code = "\(l.language.languageCode?.identifier ?? "fr")_\(l.region?.identifier ?? "FR").UTF-8"
        e["LANG"] = now["LANG"] ?? (FileManager.default.fileExists(atPath: "/usr/share/locale/" + code) ? code : "en_US.UTF-8")
        e["SHELL"] = "/bin/zsh"
        e["TERM"] = "dumb"
        e["TERM_PROGRAM"] = "Bulle"
        // « less » attend un écran complet : les longs textes s'affichent d'un coup.
        e["PAGER"] = "cat"
        e["GIT_PAGER"] = "cat"
        return e
    }

    /// Un paquet de lignes. macOS ne donne qu'un kilo-octet à la fois : lire à chaque avis prenait un cœur entier avec une commande comme « yes ».
    /// Une courte attente entre deux lectures laisse le tuyau se remplir. Quand il est plein, la commande attend, rien n'est perdu.
    @discardableResult private func read(_ m: Int32) -> Int {
        let begin = CACurrentMediaTime()
        if begin - last > 0.3 { burst = begin }
        // Pleine vitesse la première seconde : un long texte s'affiche d'un coup. Ensuite, la commande est sans doute sans fin.
        let long = begin - burst > 1, pause: UInt32 = !seen ? 1000 : long ? 200 : 20
        var b = [UInt8](repeating: 0, count: 4096), packet: [UInt8] = [], dry = 0
        while dry < 3, packet.count < 262_144, CACurrentMediaTime() - begin < 0.025 {
            let n = Darwin.read(m, &b, b.count)
            if n > 0 { packet += b[0..<n]; dry = 0; continue }
            dry += 1
            usleep(pause)
        }
        guard !packet.isEmpty else { return 0 }
        let ready = CACurrentMediaTime()
        screen.feed(packet)
        plan()
        last = CACurrentMediaTime()
        // Le repos suit le travail : jamais plus d'un cinquième d'un cœur pour une commande sans fin, bien moins tiroir replié.
        if long || !seen { usleep(UInt32(min(0.2, (last - ready) * (seen ? 4 : 20)) * 1e6)) }
        return packet.count
    }
    /// Un affichage toutes les 50 ms au plus, et jamais deux à la fois : si la mise en page est lente, le suivant attend davantage.
    private func plan() {
        guard seen else { return }
        guard !planned else { dirty = true; return }
        planned = true
        queue.asyncAfter(deadline: .now() + max(0.01, next - CACurrentMediaTime())) { [weak self] in
            guard let self else { return }
            dirty = false
            guard seen else { planned = false; return }
            let t = screen.text
            DispatchQueue.main.async { self.show(t) }
        }
    }
    private func show(_ t: String) {
        let begin = CACurrentMediaTime(), hidden = Self.hides(master)
        if text != t { text = t }
        if secret != hidden { secret = hidden }
        // La mise en page se fait à la fin de ce tour : sa durée se lit au suivant.
        DispatchQueue.main.async { [weak self] in
            let end = CACurrentMediaTime()
            self?.queue.async { [weak self] in self?.rest(until: end + min(1, max(0.05, (end - begin) * 4))) }
        }
    }
    private func rest(until t: Double) {
        next = t
        planned = false
        if dirty { plan() }
    }
    /// Lignes entières sans écho : c'est ainsi que sudo ou ssh demandent un mot de passe.
    private static func hides(_ m: Int32) -> Bool {
        var a = termios()
        return m >= 0 && tcgetattr(m, &a) == 0 && a.c_lflag & tcflag_t(ECHO) == 0 && a.c_lflag & tcflag_t(ICANON) != 0
    }
    private func ended(_ p: pid_t) {
        guard p == pid else { return }
        ending?.cancel()
        ending = nil
        // Les dernières lignes écrites avant la fin sont encore dans le tuyau.
        let m = master, r = reader
        queue.async { [self] in
            var most = 40
            while m >= 0, r?.isCancelled == false, most > 0, read(m) > 0 { most -= 1 }
            r?.cancel()
        }
        reader = nil
        master = -1
        pid = 0
        alive = false
        secret = false
    }

    // MARK: Saisie

    /// Vrai si le shell attend une commande, faux si un programme tourne.
    var idle: Bool { alive && tcgetpgrp(master) == pid }

    func send(_ line: String) {
        // Le noyau coupe une ligne de plus de 1 024 octets : mieux vaut le dire que d'envoyer la moitié d'une commande.
        guard line.utf8.count < 1000 else { Toast.show("terminal", "Cette ligne est trop longue pour le mini-terminal"); return }
        guard secret || !Self.risky(line, but: "\n\r\t") else {
            Toast.show("terminal", "Ce texte contient des signes invisibles que le terminal prendrait pour des touches"); return
        }
        if !secret, !line.trimmingCharacters(in: .whitespaces).isEmpty, history.last != line {
            history.append(line)
            if history.count > 200 { history.removeFirst() }
        }
        write(line + "\n")
    }
    /// ⌃C, ⌃D ou ⌃Z.
    func control(_ c: Character) { if let v = c.asciiValue { write(String(UnicodeScalar(v & 0x1F))) } }
    func go(to folder: String) {
        guard idle, !Self.hides(master) else { Toast.show("terminal", "Une commande tourne encore dans le mini-terminal"); return }
        // Le terminal lit ces signes comme des touches, même entre guillemets : ⌃U effacerait le début, et la suite du nom deviendrait une commande.
        guard !Self.risky(folder) else {
            Toast.show("hand.raised", "Le nom de ce dossier contient des signes invisibles qui pourraient lancer une commande. Bulle n'y va pas.", seconds: 8)
            return
        }
        let line = "cd -- " + Self.quoted(folder)
        guard line.utf8.count < 1000 else { Toast.show("terminal", "Ce chemin est trop long pour le mini-terminal"); return }
        write(line + "\n")
    }
    /// Contient une touche de contrôle : ⌃A à ⌃Z, Échap, effacement…
    static func risky(_ s: String, but allowed: String = "") -> Bool {
        s.unicodeScalars.contains { ($0.value < 32 || $0.value == 127) && !allowed.unicodeScalars.contains($0) }
    }
    static func quoted(_ s: String) -> String { "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'" }

    private func write(_ s: String) {
        guard alive, master >= 0 else { return }
        let m = master
        output.async {
            var d = Array(s.utf8)[...], tries = 0
            while !d.isEmpty, tries < 100 {
                let n = d.withUnsafeBytes { Darwin.write(m, $0.baseAddress, $0.count) }
                if n > 0 { d = d.dropFirst(n) } else if errno == EAGAIN { tries += 1; usleep(20_000) } else { break }
            }
        }
    }

    /// Ferme la session : le shell et la commande en cours reçoivent le même signal qu'à la fermeture d'une fenêtre de Terminal.
    func stop() {
        guard alive else { return }
        let p = pid, group = tcgetpgrp(master)
        if group > 0, group != p { killpg(group, SIGHUP) }
        kill(p, SIGHUP)
        master = -1  // plus aucune saisie : ce numéro pourra servir à un autre fichier
        reader?.cancel()
        reader = nil
        // Un shell qui ignore ce signal est arrêté pour de bon.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [self] in if pid == p { kill(p, SIGKILL) } }
    }
    deinit { reader?.cancel(); ending?.cancel(); if pid > 0 { kill(pid, SIGHUP) } }
}

/// Texte du terminal : sélectionnable, collé en bas tant qu'on n'est pas remonté.
struct TermText: NSViewRepresentable {
    let text: String
    /// Ce qui est déjà montré, gardé pour ne réécrire que ce qui change.
    final class Shown { var text = "", units: [UInt16] = [] }
    func makeCoordinator() -> Shown { Shown() }
    func makeNSView(context: Context) -> NSScrollView {
        let s = NSTextView.scrollableTextView()
        s.drawsBackground = false
        s.borderType = .noBorder
        if let t = s.documentView as? NSTextView {
            t.isEditable = false
            t.drawsBackground = false
            t.isAutomaticLinkDetectionEnabled = false
            t.textContainerInset = NSSize(width: 4, height: 6)
            t.setAccessibilityLabel(tr("Texte du terminal"))
        }
        return s
    }
    func updateNSView(_ s: NSScrollView, context: Context) {
        let was = context.coordinator
        guard let t = s.documentView as? NSTextView, was.text != text else { return }
        let low = s.contentView.bounds.maxY >= t.frame.height - 40
        let font = NSFont.monospacedSystemFont(ofSize: 12 * Access.scale, weight: .regular), units = Array(text.utf16)
        let looks: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: Look.light ? NSColor.black : NSColor.white]
        // Le début ne change presque jamais : n'écrire que la fin évite de tout remettre en page.
        var same = 0
        while same < min(units.count, was.units.count), units[same] == was.units[same] { same += 1 }
        if same > 0, UTF16.isLeadSurrogate(units[same - 1]) { same -= 1 }  // jamais au milieu d'un émoji
        t.textStorage?.replaceCharacters(
            in: NSRange(location: same, length: was.units.count - same),
            with: NSAttributedString(string: String(decoding: units[same...], as: UTF16.self), attributes: looks))
        was.text = text
        was.units = units
        if low { t.scrollToEndOfDocument(nil) }
    }
}
