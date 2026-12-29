import AppKit
import Carbon.HIToolbox
import SwiftUI

// Raccourcis en double : entre deux actions de Bulle, ou avec un raccourci de macOS.
// macOS ne dit pas quels raccourcis les autres apps utilisent : Bulle ne peut donc pas les signaler.

/// Une combinaison et ce qu'elle fait. `profile` vide : valable dans tous les profils.
struct KeyUse: Equatable { let id: String, name: String, shortcut: Shortcut; var profile = "" }

struct KeyProblem: Identifiable, Equatable {
    enum Kind { case twice, system, refused }
    let kind: Kind, shortcut: Shortcut, uses: [KeyUse], other: String
    var id: String { "\(kind)-\(shortcut.key)-\(shortcut.mods)-\(uses.map(\.id).joined(separator: ","))" }
    var said: String {
        let names = uses.map { "« " + tr($0.name) + " »" }.joined(separator: ", ")
        return switch kind {
        case .twice: trFormat("%@ sert à plusieurs actions : %@. Une seule répondra.", shortcut.label, names)
        case .system: trFormat("%@ est déjà pris par macOS (%@). %@ risque de ne pas répondre.", shortcut.label, tr(other), names)
        case .refused: trFormat("macOS a refusé %@ pour %@.", shortcut.label, names)
        }
    }
}

enum KeyClash {
    // MARK: Détection, sans rien lire du Mac

    static func find(_ uses: [KeyUse], system: [(shortcut: Shortcut, name: String)], refused: [Shortcut]) -> [KeyProblem] {
        let live = uses.filter { $0.shortcut.key >= 0 }
        var groups: [(Shortcut, [KeyUse])] = []
        for u in live { if let i = groups.firstIndex(where: { $0.0 == u.shortcut }) { groups[i].1.append(u) } else { groups.append((u.shortcut, [u])) } }
        var out: [KeyProblem] = []
        for (s, l) in groups {
            // Deux raccourcis réservés à deux profils différents ne sont jamais actifs ensemble.
            let double = l.filter { a in l.contains { b in a.id != b.id && (a.profile.isEmpty || b.profile.isEmpty || a.profile == b.profile) } }
            if double.count > 1 { out.append(KeyProblem(kind: .twice, shortcut: s, uses: double, other: "")) }
            if let m = system.first(where: { $0.shortcut == s }) {
                out.append(KeyProblem(kind: .system, shortcut: s, uses: l, other: m.name))
            } else if double.count < 2, refused.contains(s) {
                out.append(KeyProblem(kind: .refused, shortcut: s, uses: l, other: ""))
            }
        }
        return out
    }

    // MARK: Relevé

    /// Tous les raccourcis de Bulle, d'où qu'ils viennent.
    static func uses() -> [KeyUse] {
        var out: [KeyUse] = []
        for a in Action.allCases {
            out.append(KeyUse(id: "action:" + a.rawValue, name: a.name, shortcut: a.shortcut))
            if a == .switcher, a.shortcut.key >= 0, a.shortcut.mods & shiftKey == 0 {
                out.append(
                    KeyUse(
                        id: "action:switcher:retour", name: "Passer d'une fenêtre à l'autre, en arrière",
                        shortcut: Shortcut(key: a.shortcut.key, mods: a.shortcut.mods | shiftKey)))
            }
        }
        let numbers = Prefs.shared.numberKeys
        if numbers != .off {
            let mods = numbers == .option ? optionKey : optionKey | controlKey
            let keys = [kVK_ANSI_1, kVK_ANSI_2, kVK_ANSI_3, kVK_ANSI_4, kVK_ANSI_5, kVK_ANSI_6, kVK_ANSI_7, kVK_ANSI_8, kVK_ANSI_9]
            out += keys.enumerated().map { KeyUse(id: "app:\($0)", name: trFormat("App numéro %d du dock", $0 + 1), shortcut: Shortcut(key: $1, mods: mods)) }
        }
        out += CustomKeys.shared.list.filter { !$0.deed.isEmpty }.map {
            KeyUse(id: "perso:\($0.id)", name: $0.name.nilIfEmpty ?? $0.deed, shortcut: $0.shortcut, profile: $0.profile)
        }
        out += ProfileExtras.shared.list.filter { $0.key >= 0 }.map { x in
            let n = Profiles.shared.list.first { $0.id == x.id }?.name ?? "?"
            return KeyUse(id: "profil:\(x.id)", name: trFormat("Passer au profil %@", n), shortcut: Shortcut(key: x.key, mods: x.mods))
        }
        // Un réglage qui montre un raccourci en exemple attend un raccourci : tiroir, menu circulaire, deux temps, révision…
        for o in Opts.groups.flatMap(\.list) {
            guard asksKey(o), let k = Leader.parse(optS(o.id)), k.key >= 0 else { continue }
            out.append(KeyUse(id: "reglage:" + o.id, name: o.name, shortcut: k))
        }
        return out
    }

    /// Ce réglage attend-il un raccourci ?
    static func asksKey(_ o: Opt) -> Bool { if case .text(let prompt) = o.kind { Leader.parse(prompt) != nil || o.id == "study.reviseKey" } else { false } }

    /// Raccourcis de macOS allumés en ce moment (Réglages Système > Clavier). macOS donne la touche, pas le nom.
    static func system() -> [(shortcut: Shortcut, name: String)] {
        var raw: Unmanaged<CFArray>?
        guard CopySymbolicHotKeys(&raw) == noErr, let l = raw?.takeRetainedValue() as? [[String: Any]] else { return [] }
        return read(l)
    }
    static func read(_ l: [[String: Any]]) -> [(shortcut: Shortcut, name: String)] {
        l.compactMap { d in
            guard d[kHISymbolicHotKeyEnabled as String] as? Bool == true, let k = d[kHISymbolicHotKeyCode as String] as? Int,
                let m = d[kHISymbolicHotKeyModifiers as String] as? Int
            else { return nil }
            let mods = m & (cmdKey | shiftKey | optionKey | controlKey)
            // Les flèches et les touches F portent toujours la marque « fn ». Sur une lettre, elle veut dire que fn est vraiment demandée : Bulle n'en utilise pas.
            guard (0..<128).contains(k), m & (1 << 17) == 0 || k > 95, mods != 0 || k > 95 else { return nil }
            let s = Shortcut(key: k, mods: mods)
            return (s, known.first { $0.0 == s }?.1 ?? "Clavier > Raccourcis clavier")
        }
    }
    private static let known: [(Shortcut, String)] = [
        (Shortcut(key: kVK_Space, mods: cmdKey), "Spotlight"), (Shortcut(key: kVK_Space, mods: cmdKey | optionKey), "Recherche du Finder"),
        (Shortcut(key: kVK_Space, mods: controlKey), "Méthode de saisie précédente"),
        (Shortcut(key: kVK_Space, mods: controlKey | optionKey), "Méthode de saisie suivante"),
        (Shortcut(key: kVK_UpArrow, mods: controlKey), "Mission Control"), (Shortcut(key: kVK_DownArrow, mods: controlKey), "Fenêtres de l'app"),
        (Shortcut(key: kVK_LeftArrow, mods: controlKey), "Bureau de gauche"), (Shortcut(key: kVK_RightArrow, mods: controlKey), "Bureau de droite"),
        (Shortcut(key: kVK_ANSI_3, mods: cmdKey | shiftKey), "Capture de l'écran"),
        (Shortcut(key: kVK_ANSI_4, mods: cmdKey | shiftKey), "Capture d'une zone"),
        (Shortcut(key: kVK_ANSI_5, mods: cmdKey | shiftKey), "Options de capture"), (Shortcut(key: kVK_ANSI_D, mods: cmdKey | optionKey), "Masquer le Dock"),
        (Shortcut(key: kVK_F11, mods: 0), "Afficher le bureau"), (Shortcut(key: kVK_Tab, mods: cmdKey), "Passer d'une app à l'autre"),
        (Shortcut(key: kVK_Escape, mods: cmdKey | optionKey), "Forcer à quitter"), (Shortcut(key: kVK_F5, mods: cmdKey), "VoiceOver")
    ]
}

/// Relevé en cours, refait quand un raccourci change et seulement si la page est ouverte.
final class KeyWatch: ObservableObject {
    static let shared = KeyWatch()
    @Published private(set) var list: [KeyProblem] = []
    private var work: DispatchWorkItem?
    /// Un instant après le changement : les raccourcis sont alors enregistrés, ou refusés.
    func look() {
        work?.cancel()
        let w = DispatchWorkItem { [weak self] in
            let l = KeyClash.find(KeyClash.uses(), system: KeyClash.system(), refused: Array(HotKeys.refused.values))
            if self?.list != l { self?.list = l }
        }
        work = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15, execute: w)
    }
    func of(_ id: String) -> [KeyProblem] { list.filter { p in p.uses.contains { $0.id == id } } }
}

/// Triangle à côté d'un raccourci en conflit. Un clic explique.
struct KeyAlert: View {
    @ObservedObject private var w = KeyWatch.shared
    let id: String
    var body: some View {
        let l = w.of(id)
        if !l.isEmpty {
            let said = l.map(\.said).joined(separator: "\n")
            Button {
                Toast.show("exclamationmark.triangle", said, seconds: 8)
            } label: {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
            }
            .buttonStyle(.plain).help(said).accessibilityLabel(trFormat("Conflit : %@", said))
        }
    }
}
/// Le même triangle sur les autres pages : il fait lui-même le relevé, à l'ouverture de la page puis à chaque changement.
struct KeyAlertAlone: View {
    @ObservedObject private var opts = Opts.shared
    @ObservedObject private var profiles = ProfileExtras.shared
    let id: String
    var body: some View {
        HStack(spacing: 0) { KeyAlert(id: id) }
            .onAppear { KeyWatch.shared.look() }
            .onReceive(opts.objectWillChange) { KeyWatch.shared.look() }
            .onReceive(profiles.objectWillChange) { KeyWatch.shared.look() }
    }
}
/// En haut de la page Raccourcis, seulement s'il y a quelque chose à dire.
struct KeyClashSection: View {
    @ObservedObject private var w = KeyWatch.shared
    @ObservedObject private var prefs = Prefs.shared
    @ObservedObject private var custom = CustomKeys.shared
    @ObservedObject private var opts = Opts.shared
    var body: some View {
        Section(tr("Conflits")) {
            if w.list.isEmpty { Label(tr("Aucun raccourci de Bulle n'est en double."), systemImage: "checkmark.circle").foregroundStyle(.secondary) }
            ForEach(w.list) { p in
                Label {
                    Text(p.said)
                } icon: {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                }
            }
            Text(tr("Bulle compare ses raccourcis entre eux et avec ceux de macOS. Ceux des autres apps restent inconnus : macOS ne les donne pas.")).font(
                .caption
            ).foregroundStyle(.secondary)
        }
        .onAppear { w.look() }
        .onReceive(prefs.objectWillChange) { w.look() }
        .onReceive(custom.objectWillChange) { w.look() }
        .onReceive(opts.objectWillChange) { w.look() }
    }
}
struct ClashView: View {
    static func show() { ToolWindow.show("Raccourcis en conflit", CGSize(width: 520, height: 360)) { ClashView() } }
    var body: some View {
        VStack {
            Form { KeyClashSection() }.formStyle(.grouped).scrollContentBackground(.hidden)
            Button(tr("Ouvrir la page Raccourcis")) {
                SettingsTab.shared.v = .keys; Command.settings()
            }
        }
    }
}
