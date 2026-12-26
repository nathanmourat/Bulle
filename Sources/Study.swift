import AppKit
import CoreServices
import SwiftUI

// MARK: - Fiches de révision

struct Card: Codable, Equatable, Identifiable {
    var id = UUID()
    var deck = "", front = "", back = ""
    var step = 0.0, ease = 2.5, next = Date.distantPast
    var pic = "", picBack = "", origin = ""        // images (dossier « Fiches ») et repère du paquet Anki

    /// Répétition espacée : 1 jour, 3 jours, puis de plus en plus loin. Une erreur ramène la fiche au lendemain.
    mutating func grade(_ known: Bool, _ now: Date = Date()) {
        if known { step = step < 1 ? 1 : step < 3 ? 3 : min(step * ease, 365); ease = min(ease + 0.05, 3) }
        else { step = 0; ease = max(1.3, ease - 0.2) }
        next = Calendar.current.startOfDay(for: now).addingTimeInterval(max(1, step.rounded()) * 86400)
    }
}

final class Cards: Stored<Card> {
    static let shared = Cards("fiches", like: Card())
    var due: [Card] { let n = Date(); return list.filter { $0.next <= n } }
    func grade(_ id: UUID, _ known: Bool) { if let i = list.firstIndex(where: { $0.id == id }) { list[i].grade(known) } }
    static func show() { ToolWindow.show("Fiches de révision", CGSize(width: 620, height: 560)) { CardsView() } }

    /// Une fiche par ligne : « question ; réponse » ou séparées par une tabulation (export d'Anki ou de Quizlet).
    static func parse(_ text: String, deck: String) -> [Card] {
        text.split(whereSeparator: \.isNewline).filter { !$0.hasPrefix("#") }.compactMap { l in
            let sep: Character = l.contains("\t") ? "\t" : ";"
            let p = l.split(separator: sep, maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            return p.count == 2 && !p[0].isEmpty && !p[1].isEmpty ? Card(deck: deck, front: p[0], back: p[1]) : nil
        }
    }
}

private struct CardsView: View {
    @ObservedObject var cards = Cards.shared
    @StateObject var front = Box("")
    @StateObject var back = Box("")
    @StateObject var deck = Box("Général")
    @StateObject var shown = Box(false)
    var body: some View {
        VStack(spacing: 12) {
            if let c = cards.due.first {
                Text("\(cards.due.count) à revoir · \(c.deck)").font(.caption).foregroundStyle(.secondary)
                Button {
                    shown.v = true
                } label: {
                    VStack(spacing: 14) {
                        CardFace(text: c.front, pic: c.pic).font(.title2)
                        if shown.v { Divider(); CardFace(text: c.back, pic: c.picBack).font(.title3) } else { Text("Clique pour voir la réponse").font(.caption).foregroundStyle(.secondary) }
                    }.padding(20).frame(maxWidth: .infinity, minHeight: 150)
                }.buttonStyle(.plain).background(.quaternary, in: .rect(cornerRadius: 14))
                if shown.v { HStack { Button("À revoir") { cards.grade(c.id, false); shown.v = false }.keyboardShortcut("1", modifiers: []); Button("Su") { cards.grade(c.id, true); shown.v = false }.keyboardShortcut("2", modifiers: []) } }
                HStack { Button("Réviser au clavier") { Reviser.show() }; Text("Espace, puis 1 ou 2, sans quitter ce que tu fais.").font(.caption).foregroundStyle(.secondary) }
            } else { Text(cards.list.isEmpty ? "Écris ta première fiche ci-dessous." : "Rien à revoir aujourd'hui.").padding(30) }
            Divider()
            HStack {
                TextField("Matière", text: $deck.v).frame(width: 110); TextField("Question", text: $front.v); TextField("Réponse", text: $back.v).onSubmit(add)
                Button("Ajouter", action: add).disabled(front.v.isEmpty || back.v.isEmpty)
            }
            List {
                ForEach(cards.list) { c in
                    HStack {
                        Text(c.deck).foregroundStyle(.secondary).frame(width: 90, alignment: .leading); Text(c.front).lineLimit(1); Spacer(); Text(c.back).lineLimit(1).foregroundStyle(.secondary)
                        Button {
                            cards.list.removeAll { $0.id == c.id }
                        } label: {
                            Image(systemName: "minus.circle")
                        }.buttonStyle(.plain).accessibilityLabel("Retirer")
                    }
                }
            }.scrollContentBackground(.hidden)
            Text("Import d'un texte : une ligne « question ; réponse » par fiche.").font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
            HStack {
                Button("Ouvrir un paquet Anki…") { Anki.bring() }
                Menu("Créer un paquet Anki") { Button("Toutes les fiches") { Anki.share() }; ForEach(Set(cards.list.map(\.deck)).sorted(), id: \.self) { d in Button(d) { Anki.share(d) } } }.fixedSize().disabled(cards.list.isEmpty)
                Spacer(); Button("Importer un texte…") { if let u = AskMore.files("Choisis le fichier de fiches", many: false).first, let t = try? String(contentsOf: u, encoding: .utf8) { cards.list += Cards.parse(t, deck: deck.v) } }
            }
        }.padding(4)
    }
    private func add() { guard !front.v.isEmpty, !back.v.isEmpty else { return }; cards.list.append(Card(deck: deck.v, front: front.v, back: back.v)); front.v = ""; back.v = "" }
}

// MARK: - Formulaire

struct Formula: Codable, Equatable, Identifiable { var id = UUID(); var name = "", formula = "", note = "" }

final class Formulas: Stored<Formula> {
    static let shared = Formulas("formules", like: Formula())
    static let basic: [Formula] = [
        .init(name: "Puissance triphasée", formula: "P = √3 · U · I · cos φ", note: "U entre phases, régime équilibré"),
        .init(name: "Conduction (Fourier)", formula: "φ = λ · S · ΔT / e", note: "paroi plane, régime permanent"),
        .init(name: "Convection (Newton)", formula: "φ = h · S · (Tp − T∞)", note: "h en W/(m²·K)"),
        .init(name: "Rayonnement (Stefan-Boltzmann)", formula: "φ = ε · σ · S · T⁴", note: "σ = 5,67·10⁻⁸ W/(m²·K⁴), T en kelvins"),
        .init(name: "Rendement de Carnot", formula: "η = 1 − Tf / Tc", note: "températures en kelvins"),
        .init(name: "Premier principe", formula: "ΔU = W + Q", note: "système fermé, sans variation d'énergie mécanique"),
        .init(name: "Gaz parfait", formula: "p · V = n · R · T", note: "R = 8,314 J/(mol·K)"),
        .init(name: "Nombre de Reynolds", formula: "Re = ρ · v · D / μ", note: "conduite : laminaire sous environ 2300"),
        .init(name: "Bernoulli", formula: "p + ½ρv² + ρgz = constante", note: "fluide parfait incompressible, permanent, le long d'une ligne de courant"),
        .init(name: "Pertes de charge (Darcy)", formula: "Δp = f · (L/D) · ρv²/2", note: "f : coefficient de Darcy"),
        .init(name: "Puissance d'une éolienne", formula: "P = ½ · ρ · S · v³ · Cp", note: "Cp ≤ 16/27 (limite de Betz)"),
        .init(name: "Productible photovoltaïque", formula: "E = Pc · H · PR", note: "H en kWh/m² (heures équivalentes), PR ≈ 0,75 à 0,85"),
        .init(name: "Fréquence de coupure RC", formula: "fc = 1 / (2π · R · C)", note: "premier ordre, à −3 dB"),
        .init(name: "Chute de tension en triphasé", formula: "ΔU = √3 · I · L · (r cos φ + x sin φ)", note: "r et x par unité de longueur"),
        .init(name: "Chauffer de l'eau", formula: "Q = m · c · ΔT", note: "eau : c ≈ 4,18 kJ/(kg·K)")]
    var all: [Formula] { list + Self.basic }
    func matching(_ q: String) -> [Formula] { let q = LauncherModel.fold(q); return q.count < 3 ? [] : all.filter { LauncherModel.fold($0.name + " " + $0.note).contains(q) } }
    static func show() { ToolWindow.show("Formulaire", CGSize(width: 620, height: 520)) { FormulasView() } }
}

private struct FormulasView: View {
    @ObservedObject var f = Formulas.shared
    @StateObject var q = Box("")
    @StateObject var new = Box(Formula())
    var body: some View {
        VStack {
            TextField("Rechercher", text: $q.v).textFieldStyle(.roundedBorder)
            List { ForEach(q.v.isEmpty ? f.all : f.all.filter { LauncherModel.fold($0.name + $0.note).contains(LauncherModel.fold(q.v)) }) { x in
                HStack { VStack(alignment: .leading) { Text(x.name).font(.headline); Text(x.formula).font(.bulle(size: 15, design: .serif)).textSelection(.enabled); Text(x.note).font(.caption).foregroundStyle(.secondary) }; Spacer()
                    Button("Copier") { Clipboard.shared.copy(x.formula) }
                    if f.list.contains(x) { Button { f.list.removeAll { $0.id == x.id } } label: { Image(systemName: "minus.circle") }.buttonStyle(.plain).accessibilityLabel("Retirer") } }
            } }
            HStack {
                TextField("Nom", text: $new.v.name); TextField("Formule", text: $new.v.formula); TextField("Remarque", text: $new.v.note)
                Button("Ajouter") {
                    f.list.append(new.v); new.v = Formula()
                }.disabled(new.v.name.isEmpty || new.v.formula.isEmpty)
            }
        }
    }
}

enum Words {
    /// Dictionnaire intégré à macOS, sans réseau.
    static func define(_ w: String) -> String? {
        guard let r = DCSCopyTextDefinition(nil, w as CFString, CFRange(location: 0, length: (w as NSString).length)) else { return nil }
        return String((r.takeRetainedValue() as String).prefix(900))
    }
}

/// Semaine française par défaut : elle commence le lundi.
enum Weeks {
    static var calendar: Calendar { var c = Calendar.current; c.firstWeekday = optI("access.week") == 1 ? 1 : 2; c.locale = Locale(identifier: "fr_FR"); return c }
}

var studyCommands: [Command] { [
    cmd("Fiches de révision", "rectangle.on.rectangle.angled", "cartes reviser memoire") { Cards.show() },
    cmd("Réviser au clavier", "keyboard", "fiches cartes anki dock") { Reviser.show() },
    cmd("Ouvrir un paquet Anki…", "square.and.arrow.down", "apkg importer fiches") { Anki.bring() },
    cmd("Créer un paquet Anki…", "square.and.arrow.up", "apkg exporter fiches") { Anki.share() },
    cmd("Formulaire", "function", "formules equation physique") { Formulas.show() },
] }
var widgetCommands: [Command] { [
    cmd("Galerie de widgets", "square.grid.2x2", "widget tuile ajouter horloge") { Gallery.show() },
    cmd("Annuler le dernier changement de widget", "arrow.uturn.backward", "widget annuler") { Widgets.shared.undo() },
    cmd("Enregistrer la composition de widgets…", "square.stack.3d.up", "widget composition") { Widgets.shared.saveScene() },
] + Widgets.shared.scenes.list.map { s in cmd("Composition « \(s.name) »", "square.stack.3d.up", "widget composition") { Widgets.shared.apply(s) } } }
