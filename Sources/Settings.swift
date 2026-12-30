import AppKit
import EventKit
import Combine
import SwiftUI

/// Parties sur mesure ajoutées sous les options d'un groupe.
struct GroupExtras: View {
    var name: String
    var body: some View {
        switch name {
        case placeOptions.name: LayoutsSection()
        case menuOptions.name: MenuListsSection()
        case controlOptions.name: CtlSection()
        case safetyOptions.name: SafetySection()
        case autoOptions.name: RulesSection()
        case labOptions.name: LabSection()
        default: EmptyView()
        }
    }
}

/// État des autorisations, relu tant que la fenêtre est ouverte.
final class Permissions: ObservableObject {
    static let shared = Permissions()
    struct Row: Identifiable { let name: String; let use: String; let service: String; let ok: Bool; let ask: () -> Void; var id: String { service } }
    @Published var rows: [Row] = []

    func refresh() {
        let new = [
            Row(name: "Accessibilité", use: "fenêtres, aperçus, pastilles, collage direct", service: "Accessibility", ok: AXIsProcessTrusted()) {
                AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary)
            },
            Row(name: "Enregistrement de l'écran", use: "miniatures des fenêtres", service: "ScreenCapture", ok: CGPreflightScreenCaptureAccess()) {
                if !CGRequestScreenCaptureAccess() { Run.settings("com.apple.preference.security?Privacy_ScreenCapture") }
            },
            Row(name: "Position", use: "nom des réseaux Wi-Fi, rien d'autre", service: "Location", ok: Net.shared.located) { Net.shared.askLocation() },
            Row(name: "Calendrier", use: "prochain événement et agenda du jour", service: "Calendar", ok: Agenda.shared.eventsAllowed) { Agenda.shared.ask() },
            Row(name: "Rappels", use: "rappels du jour", service: "Reminders", ok: Agenda.shared.remindersAllowed) { Agenda.shared.askReminders() },
            Row(name: "Presse-papiers", use: "historique, gardé en mémoire", service: "Pasteboard", ok: Clipboard.allowed) { Clipboard.shared.ask() },
        ]
        new.forEach { Doctor.note($0.service, $0.ok) }
        rows = new
    }
}

enum SettingsTab: Hashable { case look, profiles, widgets, functions, keys, system, group(String)
    static let shared = Box(SettingsTab.look)
    static let main: [(SettingsTab, String, String)] = [
        (.look, "Apparence", "paintbrush"), (.profiles, "Profils", "rectangle.stack"), (.widgets, "Widgets", "photo.stack"), (.functions, "Fonctions", "switch.2"), (.keys, "Raccourcis", "keyboard"),
        (.system, "Système", "gearshape")
    ]
}

struct SettingsView: View {
    @ObservedObject private var tab = SettingsTab.shared
    @StateObject private var query = Box("")
    private var groups: [OptGroup] { Opts.groups.filter { !$0.list.isEmpty && $0.name != widgetOptions.name } }
    var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: 6) {
                TextField(tr("Rechercher un réglage"), text: $query.v).textFieldStyle(.roundedBorder).padding([.horizontal, .top], 10)
                List(selection: Binding(get: { Optional(tab.v) }, set: { if let t = $0 { tab.v = t; query.v = "" } })) {
                    Section { ForEach(SettingsTab.main, id: \.0) { t in Label(tr(t.1), systemImage: t.2).tag(t.0) } }
                    Section(tr("Options")) {
                        ForEach(opt("access.simple") ? groups.filter { [accessOptions.name, safetyOptions.name].contains($0.name) } : groups, id: \.name) { g in
                            Label(tr(g.name), systemImage: g.symbol).tag(SettingsTab.group(g.name))
                        }
                    }
                }.listStyle(.sidebar)
            }.frame(width: 215)
            Divider()
            page.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(width: 900, height: 660)
    }
    @ViewBuilder private var page: some View {
        if !query.v.isEmpty {
            let hits = Opts.groups.filter { g in g.list.contains { OptRows.hit($0, query.v) } }
            if hits.isEmpty { Text(tr("Aucun réglage trouvé")).foregroundStyle(.secondary) } else { Form { ForEach(hits, id: \.name) { OptRows(group: $0, filter: query.v) } }.formStyle(.grouped) }
        } else {
            switch tab.v {
            case .look: LookTab()
            case .profiles: ProfilesTab()
            case .widgets: WidgetsTab()
            case .functions: FunctionsTab()
            case .keys: KeysTab()
            case .system: SystemTab()
            case .group(let n): if let g = groups.first(where: { $0.name == n }) { Form { OptRows(group: g); GroupExtras(name: g.name) }.formStyle(.grouped).id(n) }
            }
        }
    }
}

private struct LookTab: View {
    @ObservedObject var p = Prefs.shared
    var body: some View {
        Form {
            Section("Dock") {
                Picker(selection: $p.companion) {
                    Text(tr("Dock complet")).tag(false)
                    Text(tr("Complément du Dock d'Apple")).tag(true)
                } label: {
                    Text(tr("Mode"))
                    if p.companion { Text(tr("Le Dock d'Apple reste en place. Une pastille à côté ouvre les outils de Bulle. Tes apps et tes réglages sont gardés pour le dock complet.")).font(.caption).foregroundStyle(.secondary) }
                }
                Group {
                    Picker("Position", selection: $p.edge) { ForEach(Edge.allCases, id: \.self) { Text(tr($0.name)) } }
                    slider("Taille des icônes", $p.iconSize, 30...72, "\(Int(p.iconSize)) pt")
                    slider("Force de la loupe", $p.magnify, 0...1, p.magnify < 0.01 ? "Aucune" : "+\(Int((p.magnify * 100).rounded())) %")
                    slider("Espacement", $p.gap, 0...24, "\(Int(p.gap)) pt")
                    slider("Arrondi", $p.radius, 6...40, "\(Int(p.radius)) pt")
                }.disabled(p.companion)
                slider("Ombre", $p.shadow, 0...0.8, "\(Int((p.shadow * 100).rounded())) %")
            }
            Section("Verre") {
                Picker("Thème", selection: $p.theme) { ForEach(Theme.allCases, id: \.self) { Text(tr($0.name)) } }
                if p.theme == .color { color("Couleur", $p.themeColor) }
                slider("Teinte", $p.tint, 0...0.7, "\(Int((p.tint * 100).rounded())) %")
                Toggle("Icônes d'une même couleur", isOn: $p.tintIcons)
                if p.tintIcons { color("Couleur des icônes", $p.iconColor) }
            }
            Section("Animations") {
                slider("Vitesse", $p.speed, 0.5...2, "×\(String(format: "%.1f", p.speed).replacingOccurrences(of: ".", with: ","))")
                if Motion.reduced { Text("« Réduire les animations » est activé dans macOS : Bulle le respecte.").font(.caption).foregroundStyle(.secondary) }
            }
            Section("Près de l'heure") {
                Toggle("Batterie", isOn: $p.showBattery)
                Toggle("Pourcentage exact", isOn: $p.showPercent).disabled(!p.showBattery)
                Toggle("Temps restant", isOn: $p.showTimeLeft).disabled(!p.showBattery)
                Toggle("Menus de l'app (Fichier, Édition…)", isOn: $p.showMenus)
                Toggle("Wi-Fi", isOn: $p.showWifi)
                Toggle("Débit du réseau", isOn: $p.showRate)
                Toggle("Son", isOn: $p.showVolume)
                Toggle("Date", isOn: $p.showDate)
                Toggle("Prochain événement", isOn: $p.agenda)
                TextField("Météo : ville", text: $p.city, prompt: Text("aucune"))
                TextField("Compte à rebours", text: $p.examName, prompt: Text("Partiel"))
                if !p.examName.isEmpty { DatePicker("Date", selection: $p.examDate, displayedComponents: .date) }
            }
            ThemesSection()
            StatusOrderSection()
            Button("Revenir à l'apparence d'origine") { p.resetLook() }
        }
        .formStyle(.grouped)
    }

    private func color(_ title: String, _ value: Binding<RGB>) -> some View {
        ColorPicker(tr(title), selection: Binding(get: { value.wrappedValue.color }, set: { value.wrappedValue = RGB($0) }), supportsOpacity: false)
    }
}

func slider(_ title: String, _ value: Binding<Double>, _ range: ClosedRange<Double>, _ text: String) -> some View {
    LabeledContent(tr(title)) {
        HStack {
            Slider(value: value, in: range).labelsHidden().accessibilityLabel(tr(title))
            Text(text).monospacedDigit().foregroundStyle(.secondary).frame(width: 60, alignment: .trailing)
        }
    }
}

private struct ProfilesTab: View {
    @ObservedObject var store = Profiles.shared
    @ObservedObject var p = Prefs.shared
    @ObservedObject var net = Net.shared
    var body: some View {
        Form {
            ForEach($store.list) { $profile in
                Section {
                    HStack {
                        Button { store.select(profile.id) } label: { Image(systemName: profile.id == store.current ? "checkmark.circle.fill" : "circle") }
                            .buttonStyle(.plain).accessibilityLabel("Utiliser le profil \(profile.name)")
                        TextField("Nom", text: $profile.name).labelsHidden().onChange(of: profile.name) { store.save() }
                        Button { confirmDelete(profile) } label: { Image(systemName: "minus.circle") }
                            .buttonStyle(.plain).disabled(store.list.count < 2).accessibilityLabel("Supprimer le profil \(profile.name)")
                    }
                    rule(Binding(get: { profile.rule ?? ProfileRule() }, set: { profile.rule = $0; store.save(); AutoProfile.evaluate() }))
                    ProfileExtraRows(id: profile.id)
                }
            }
            Button("Ajouter un profil à partir de celui-ci") { store.duplicate() }
            if NSScreen.screens.count > 1 || !p.screenProfiles.isEmpty {
                Section("Dock de chaque écran") {
                    ForEach(NSScreen.screens.map(\.localizedName), id: \.self) { name in
                        Picker(name, selection: Binding(get: { p.screenProfiles[name] }, set: { p.screenProfiles[name] = $0 })) {
                            Text("Profil actif").tag(UUID?.none)
                            ForEach(store.list) { Text($0.name).tag(UUID?.some($0.id)) }
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
    }

    @ViewBuilder private func rule(_ r: Binding<ProfileRule>) -> some View {
        Toggle("L'activer à certaines heures", isOn: r.hours)
        if r.wrappedValue.hours {
            HStack {
                DatePicker("De", selection: time(r.from), displayedComponents: .hourAndMinute)
                DatePicker("à", selection: time(r.to), displayedComponents: .hourAndMinute)
            }
            Toggle("Du lundi au vendredi seulement", isOn: r.weekdaysOnly)
        }
        HStack {
            TextField("Seulement sur le Wi-Fi", text: r.ssid, prompt: Text("n'importe lequel"))
            if let now = net.ssid, now != r.wrappedValue.ssid { Button("Celui-ci") { r.wrappedValue.ssid = now }.help(now) }
        }
    }

    private func time(_ m: Binding<Int>) -> Binding<Date> {
        Binding(get: { Calendar.current.startOfDay(for: Date()).addingTimeInterval(Double(m.wrappedValue) * 60) },
                set: { let c = Calendar.current.dateComponents([.hour, .minute], from: $0); m.wrappedValue = (c.hour ?? 0) * 60 + (c.minute ?? 0) })
    }

    private func confirmDelete(_ p: Profile) {
        let a = NSAlert()
        a.messageText = "Supprimer le profil « \(p.name) » ?"
        a.informativeText = "Sa liste d'apps et de dossiers sera perdue. Les apps et les fichiers ne sont pas touchés."
        a.addButton(withTitle: "Supprimer").hasDestructiveAction = true
        a.addButton(withTitle: "Annuler")
        if a.runModal() == .alertFirstButtonReturn { store.delete(p.id) }
    }
}

private struct FunctionsTab: View {
    @ObservedObject var p = Prefs.shared
    @StateObject private var shortcuts = Box<[String]>([])
    var body: some View {
        Form {
            Section("Dock") {
                Picker("Masquage", selection: $p.hideMode) {
                    Text("Toujours visible").tag(HideMode.never)
                    Text("Quand une fenêtre le recouvre").tag(HideMode.smart)
                    Text("Toujours masqué").tag(HideMode.always)
                }
                Toggle("Pastilles de notification", isOn: $p.badges)
                Toggle("Un point par fenêtre ouverte", isOn: $p.windowDots)
                Toggle("Dernières apps quittées", isOn: $p.recents)
                Toggle("Retour haptique du trackpad", isOn: $p.haptics)
                LabeledContent {
                    Button("Ouvrir…") { Run.settings("com.apple.ControlCenter-Settings.extension") }
                } label: {
                    Text("Masquer la barre du haut")
                    Text("Dans macOS : « Masquer et afficher automatiquement la barre des menus » > Toujours").font(.caption).foregroundStyle(.secondary)
                }
            }
            Section("Fenêtres") {
                Toggle("Aperçu au survol", isOn: $p.previews)
                Toggle("Aperçu en direct", isOn: $p.livePreviews).disabled(!p.previews)
                Toggle("Voir en grand la miniature survolée", isOn: $p.peek).disabled(!p.previews)
            }
            Section("Presse-papiers") {
                Toggle("Historique", isOn: $p.clipboard)
                Toggle("Coller directement dans l'app active", isOn: $p.pasteDirect).disabled(!p.clipboard)
            }
            Section("Son et alertes") {
                Toggle("Passer sur le casque quand il se connecte", isOn: $p.autoHeadphones)
                Toggle("Volume et luminosité affichés par Bulle", isOn: $p.mediaKeys)
                Toggle("Alertes de batterie à 20, 10 et 80 %", isOn: $p.batteryAlerts)
                Toggle("Alerte quand Internet est coupé", isOn: $p.netAlerts)
            }
            Section("Concentration") {
                Picker("Raccourci à lancer", selection: $p.focusShortcut) {
                    Text("Aucun").tag("")
                    ForEach(Set(shortcuts.v + (p.focusShortcut.isEmpty ? [] : [p.focusShortcut])).sorted(), id: \.self) { Text($0).tag($0) }
                }
                Text("Dans l'app Raccourcis, crée un raccourci avec l'action « Définir le mode de concentration » réglée sur « Activer/Désactiver ».").font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .onAppear { Shell.run("/usr/bin/shortcuts", ["list"]) { shortcuts.v = String(decoding: $0 ?? Data(), as: UTF8.self).rows } }
    }
}

private struct KeysTab: View {
    @ObservedObject var p = Prefs.shared
    var body: some View {
        Form {
            KeyClashSection()
            Section("Général") {
                ForEach(Action.general) { KeyRow(action: $0) }
                Picker("Ouvrir les 9 premières apps", selection: $p.numberKeys) {
                    Text("⌃⌥1 à ⌃⌥9").tag(NumberKeys.controlOption)
                    Text("⌥1 à ⌥9").tag(NumberKeys.option)
                    Text("Désactivé").tag(NumberKeys.off)
                }
                if p.numberKeys == .option { Text("Avec ⌥ seul, tu ne peux plus taper { « ¶ sur un clavier français.").font(.caption).foregroundStyle(.secondary) }
            }
            Section("Placer la fenêtre active") { ForEach(Action.windows) { KeyRow(action: $0) } }
            CustomKeysSection()
            Button("Revenir aux raccourcis d'origine") { p.shortcuts = [:] }.disabled(p.shortcuts.isEmpty)
        }
        .formStyle(.grouped)
    }
}

/// Clic, puis la combinaison voulue. Échap annule, ⌫ désactive.
private struct KeyRow: View {
    var action: Action
    @ObservedObject private var p = Prefs.shared
    @StateObject private var monitor = Box<Any?>(nil)
    var body: some View {
        LabeledContent(tr(action.name)) {
            HStack {
                KeyAlert(id: "action:" + action.rawValue)
                Button(monitor.v == nil ? action.shortcut.label : tr("Tape la combinaison…")) { monitor.v == nil ? listen() : stop() }.monospaced().frame(minWidth: 90)
            }
        }
        .onDisappear(perform: stop)
    }

    private func stop() { if let m = monitor.v { NSEvent.removeMonitor(m) }; monitor.v = nil }

    private func listen() {
        monitor.v = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { e in
            let mods = Shortcut.carbon(e.modifierFlags), key = Int(e.keyCode)
            if key == 53, mods == 0 { stop(); return nil }
            if key == 51, mods == 0 { p.shortcuts[action.rawValue] = Shortcut.none; stop(); return nil }
            let functionKey = [122, 120, 99, 118, 96, 97, 98, 100, 101, 109, 103, 111].contains(key)
            guard functionKey || e.modifierFlags.intersection([.control, .option, .command]) != [] else { NSSound.beep(); return nil }
            let new = Shortcut(key: key, mods: mods)
            if let other = Action.allCases.first(where: { $0 != action && $0.shortcut == new }) { p.shortcuts[other.rawValue] = Shortcut.none }      // une combinaison, une action
            p.shortcuts[action.rawValue] = new
            stop()
            return nil
        }
    }
}

private struct SystemTab: View {
    @ObservedObject var p = Prefs.shared
    @ObservedObject var perms = Permissions.shared
    @ObservedObject var usage = Usage.shared
    private let tick = Timer.publish(every: 1.5, on: .main, in: .common).autoconnect()
    var body: some View {
        Form {
            Section("Autorisations") {
                ForEach(perms.rows) { r in
                    LabeledContent {
                        if r.ok { Label("Accordée", systemImage: "checkmark.circle.fill").foregroundStyle(.good) }
                        else {
                            if Doctor.blocked(r.service, r.ok), ["Accessibility", "ScreenCapture", "Calendar", "Reminders"].contains(r.service) { Button("Réparer…") { Doctor.repair(r.service, then: r.ask) } }
                            Button("Autoriser…", action: r.ask)
                        }
                    } label: {
                        Text(tr(r.name))
                        Text(tr(Doctor.blocked(r.service, r.ok) ? "Elle marchait avant : macOS la bloque, ou tu l'as retirée." : r.use))
                    }
                }
            }
            Section("Consommation de Bulle") {
                LabeledContent("Processeur", value: String(format: "%.1f %%", usage.cpu).replacingOccurrences(of: ".", with: ","))
                LabeledContent("Mémoire", value: "\(Int(usage.memory)) Mo")
                Toggle("Mode léger sur batterie", isOn: $p.eco)
                Toggle("Relancer Bulle après un plantage", isOn: $p.relaunch)
            }
            Section("Réglages") {
                HStack {
                    Button("Exporter…") { p.export() }
                    Button("Importer…") { p.importFile() }
                    Spacer()
                    Button("Copier le diagnostic") { Clipboard.shared.copy(Doctor.report()); Toast.show("stethoscope", "Diagnostic copié", seconds: 2) }
                }
            }
        }
        .formStyle(.grouped)
        .onAppear { perms.refresh(); usage.refresh() }
        .onReceive(tick) { _ in perms.refresh(); usage.refresh() }
    }
}
