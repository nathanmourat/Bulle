import SwiftUI

// Éditeur visuel de règles : trois colonnes, des blocs à glisser ou à cliquer. Et une bibliothèque de règles prêtes.

/// Un bloc de la palette. Le texte produit est celui des règles écrites à la main : on passe de l'un à l'autre sans rien perdre.
struct Block3: Identifiable {
    enum Side: String { case when, only, then }
    let id: String, side: Side, name: String, symbol: String, hint: String
    static let only: [Block3] = [
        ("wifi:", "Sur ce réseau Wi-Fi", "wifi", "Nom du réseau"), ("app:", "Cette app est devant", "macwindow", "Nom de l'app"), ("ouverte:", "Cette app est ouverte", "app", "Nom de l'app"),
        ("jour:", "Ces jours-là", "calendar", "lundi,mardi"),
        ("heure:", "Entre ces heures", "clock", "8h-18h"), ("batterie<", "Batterie sous", "battery.25percent", "30"), ("batterie>", "Batterie au-dessus de", "battery.100percent", "80"), ("secteur", "Sur secteur", "powerplug", ""),
        ("reunion", "Pendant un événement", "person.2", ""), ("evenement:", "Événement dont le titre contient", "calendar.badge.clock", "TD"),
        ("profil:", "Avec ce profil", "person.crop.circle", "Nom du profil"), ("ecran:", "Avec cet écran", "display", "Nom de l'écran"),
        ("bureau:", "Sur ce bureau", "squares.below.rectangle", "2"), ("appareil:", "Avec cet appareil Bluetooth", "headphones", "Nom"),
    ].map { Block3(id: $0.0, side: .only, name: $0.1, symbol: $0.2, hint: $0.3) }
    static let then: [Block3] = [
        ("", "App, site, fichier ou commande", "play", "Notes, https://…, Note du jour"), ("message:", "Afficher un message", "bubble.left", "Texte"),
        ("attendre:", "Attendre", "hourglass", "3 (secondes)"), ("profil:", "Changer de profil", "person.crop.circle", "Nom du profil"),
        ("disposition:", "Placer les fenêtres", "rectangle.3.group", "Nom de la disposition"), ("zone:", "Placer la fenêtre", "rectangle.lefthalf.filled", "gauche, centre…"),
        ("raccourci:", "Lancer un raccourci", "square.stack.3d.up", "Nom du raccourci"), ("reglage:", "Ouvrir un réglage de macOS", "gearshape", "Wi-Fi"),
        ("touche:", "Taper un raccourci clavier", "keyboard", "⌘S"), ("menu:", "Choisir une commande de menu", "filemenu.and.selection", "Fichier > Enregistrer"), ("script:", "Commande du terminal", "terminal", "say bonjour"),
    ].map { Block3(id: $0.0, side: .then, name: $0.1, symbol: $0.2, hint: $0.3) }
    static let marks = [
        "heure": "clock", "ouvre": "app.badge", "ferme": "xmark.app", "devant": "macwindow", "secteur": "powerplug", "batterie": "battery.50percent", "wifi": "wifi", "reveil": "sun.max",
        "veille": "moon", "fichier": "doc.badge.arrow.up", "inactif": "zzz", "appareil": "headphones", "ecran": "display", "profil": "person.crop.circle"
    ]
    static var when: [Block3] { Rules.events.map { Block3(id: $0.0, side: .when, name: $0.1, symbol: marks[$0.0] ?? "bolt", hint: $0.2) } }
    static func list(_ s: Side) -> [Block3] { s == .when ? when : s == .only ? only : then }
}

/// Une pièce posée : un bloc et ce qu'on y a écrit.
struct Piece3: Equatable, Identifiable {
    var id = UUID(), block = "", value = "", not = false
    static func == (a: Piece3, b: Piece3) -> Bool { (a.block, a.value, a.not) == (b.block, b.value, b.not) }

    /// Nil quand la condition a des parenthèses, ou mêle « et » et « ou » : elle reste alors écrite à la main.
    static func only(_ s: String) -> (any: Bool, list: [Piece3])? {
        let w = s.split(separator: " ").map(String.init); if w.isEmpty { return (false, []) }
        guard !s.contains("("), !s.contains(")") else { return nil }
        let and = w.contains { LauncherModel.fold($0) == "et" }, or = w.contains { LauncherModel.fold($0) == "ou" }; if and && or { return nil }
        var out: [Piece3] = []
        for g in w.split(whereSeparator: { ["et", "ou"].contains(LauncherModel.fold($0)) }) {
            var t = Array(g), p = Piece3(); if let f = t.first, ["non", "pas"].contains(LauncherModel.fold(f)) { p.not = true; t.removeFirst() }
            let x = t.joined(separator: " "); guard let b = Block3.only.first(where: { $0.hint.isEmpty ? LauncherModel.fold(x) == $0.id : LauncherModel.fold(x).hasPrefix($0.id) }) else { return nil }
            p.block = b.id; p.value = String(x.dropFirst(b.id.count)).trimmingCharacters(in: .whitespaces); out.append(p)
        }
        return (or, out)
    }
    static func text(_ l: [Piece3], any: Bool) -> String { l.map { ($0.not ? "non " : "") + $0.block + $0.value }.joined(separator: any ? " ou " : " et ") }
    static func then(_ s: String) -> [Piece3] {
        s.components(separatedBy: " ; ").flatMap { $0.split(separator: "\n") }.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.map { x in
            let b = Block3.then.first { !$0.id.isEmpty && x.lowercased().hasPrefix($0.id) }?.id ?? ""; return Piece3(block: b, value: String(x.dropFirst(b.count)).trimmingCharacters(in: .whitespaces))
        }
    }
    static func text(_ l: [Piece3]) -> String { l.map { $0.block + $0.value }.filter { !$0.isEmpty }.joined(separator: " ; ") }
}

struct RuleEditor: View {
    @ObservedObject private var r = Rules.shared
    @StateObject private var at = Box<UUID?>(nil)
    @StateObject private var draft = Box(Rule())
    @StateObject private var only = Box<[Piece3]>([])
    @StateObject private var any = Box(false)
    @StateObject private var hand = Box(false)              // condition trop riche pour les blocs
    @StateObject private var then = Box<[Piece3]>([])
    static func show(_ id: UUID? = nil) { ToolWindow.show("Éditeur de règles", CGSize(width: 980, height: 660)) { RuleEditor(first: id) } }
    let first: UUID?
    init(first: UUID? = nil) { self.first = first }

    private func load(_ x: Rule) { draft.v = x; then.v = Piece3.then(x.deed); if let o = Piece3.only(x.when) { only.v = o.list; any.v = o.any; hand.v = false } else { only.v = []; hand.v = true } }
    private var built: Rule { var x = draft.v; if !hand.v { x.when = Piece3.text(only.v, any: any.v) }; x.deed = Piece3.text(then.v); if x.name.isEmpty { x.name = Rules.events.first { $0.0 == x.event }?.1 ?? "Règle" }; return x }
    private var trouble: String? {
        let x = built, e = Rules.events.first { $0.0 == x.event }
        if x.deed.isEmpty { return "Ajoute au moins une action dans « Faire »." }
        if ["ouvre", "ferme", "devant", "heure", "fichier", "appareil", "profil"].contains(x.event), x.value.isEmpty { return "Précise « \(e?.1 ?? "") »." }
        if !Cond.valid(x.when) { return "Une condition est vide ou mal écrite." }
        let bad = then.v.filter { $0.block.isEmpty ? !Deed.known($0.value) : $0.value.isEmpty }; return bad.isEmpty ? nil : "Action inconnue ou vide : « \(bad[0].block + bad[0].value) »."
    }
    private func add(_ raw: String) {
        let p = raw.split(separator: "|", maxSplits: 1, omittingEmptySubsequences: false).map(String.init); guard p.count == 2, let s = Block3.Side(rawValue: p[0]) else { return }
        switch s { case .when: draft.v.event = p[1]; draft.v.value = ""; case .only: if !hand.v { only.v.append(Piece3(block: p[1])) }; case .then: then.v.append(Piece3(block: p[1])) }
    }
    private func save() { let x = built; if let i = r.list.firstIndex(where: { $0.id == x.id }) { r.list[i] = x } else { r.list.append(x) }; at.v = x.id; Toast.show("checkmark", "Règle « \(x.name) » enregistrée", seconds: 3) }

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            side.frame(width: 190, alignment: .leading)
            VStack(alignment: .leading, spacing: 12) {
                TextField("Nom de la règle", text: $draft.v.name).textFieldStyle(.roundedBorder)
                HStack(alignment: .top, spacing: 12) { column(.when, "Quand"); column(.only, "Seulement si"); column(.then, "Faire") }
                HStack {
                    Text(trouble ?? "La règle est complète.").font(.caption).foregroundStyle(trouble == nil ? Color.secondary : .orange); Spacer()
                    Button("Voir ce qu'elle ferait") { ToolText.show("Essai de « \(built.name) »", r.test(built)) }
                    Button("Enregistrer") { save() }.buttonStyle(.borderedProminent).disabled(trouble != nil)
                }
            }
        }.onAppear { if let x = r.list.first(where: { $0.id == first }) ?? r.list.first { at.v = x.id; load(x) } else { load(Rule(value: "08:00")) } }
    }
    private var side: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Mes règles").font(.headline)
            ScrollView { VStack(spacing: 4) { ForEach(r.list) { x in
                HStack { Button { at.v = x.id; load(x) } label: { HStack { Image(systemName: Block3.marks[x.event] ?? "bolt").frame(width: 18); Text(x.name).lineLimit(1); Spacer() }.contentShape(.rect) }.buttonStyle(.plain)
                            Toggle(
                                "Règle active : \(x.name)",
                                isOn: Binding(get: { x.on }, set: { v in if let i = r.list.firstIndex(where: { $0.id == x.id }) { r.list[i].on = v; if at.v == x.id { draft.v.on = v } } })
                            ).labelsHidden().toggleStyle(.switch).controlSize(.mini)
                }.padding(7).background(at.v == x.id ? Color.accentColor.opacity(0.3) : .clear, in: .rect(cornerRadius: 9))
            } } }
            if r.list.isEmpty { Text("Aucune règle pour l'instant.").font(.caption).foregroundStyle(.secondary) }
            Button("Nouvelle règle") { at.v = nil; load(Rule(value: "08:00")) }; Button("Règles prêtes…") { RuleLibrary.show() }
            if let i = r.list.first(where: { $0.id == at.v }) {
                Button("Supprimer cette règle") {
                    let old = r.list; r.list.removeAll { $0.id == i.id }; at.v = nil; load(Rule(value: "08:00"))
                    Toast.show("trash", "« \(i.name) » supprimée", seconds: 8, button: "Annuler") { Rules.shared.list = old }
                }
            }
        }
    }
    private func column(_ s: Block3.Side, _ title: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.headline)
            VStack(alignment: .leading, spacing: 6) {
                switch s {
                case .when: whenCard
                case .only: onlyCards
                case .then: thenCards
                }
                Spacer(minLength: 0)
            }.frame(maxWidth: .infinity, minHeight: 210, alignment: .topLeading).padding(8).background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 14))
            .dropDestination(for: String.self) { l, _ in l.filter { $0.hasPrefix(s.rawValue + "|") }.forEach(add); return true }
            Text("Blocs à glisser ou à cliquer").font(.caption).foregroundStyle(.secondary)
            ScrollView { VStack(spacing: 4) { ForEach(Block3.list(s)) { b in
                        Button {
                            add(s.rawValue + "|" + b.id)
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: b.symbol).frame(width: 18); Text(tr(b.name)).font(.callout).lineLimit(1).minimumScaleFactor(0.8); Spacer(minLength: 0)
                            }.padding(7).tile(9)
                        }.buttonStyle(PressStyle()).draggable(s.rawValue + "|" + b.id)
            } } }
        }.frame(maxWidth: .infinity)
    }
    private func card<V: View>(_ b: Block3?, _ remove: (() -> Void)?, @ViewBuilder _ more: () -> V) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: b?.symbol ?? "questionmark"); Text(tr(b?.name ?? "")).font(.callout.weight(.medium)).lineLimit(1).minimumScaleFactor(0.8); Spacer(minLength: 0)
                if let remove {
                    Button {
                        remove()
                    } label: {
                        Image(systemName: "xmark")
                    }.buttonStyle(.plain).accessibilityLabel("Retirer « \(b?.name ?? "") »")
                }
            }
            more()
        }.padding(8).background(Color.accentColor.opacity(0.22), in: .rect(cornerRadius: 10))
    }
    private var whenCard: some View { let b = Block3.when.first { $0.id == draft.v.event }; return card(b, nil) { if let h = b?.hint, !h.isEmpty { TextField(h, text: $draft.v.value).textFieldStyle(.roundedBorder) } } }
    @ViewBuilder private var onlyCards: some View {
        if hand.v {
            Text("Cette condition est trop riche pour les blocs. Elle reste modifiable ici.").font(.caption).foregroundStyle(.secondary); TextField("Condition", text: $draft.v.when).textFieldStyle(.roundedBorder)
            Button("La refaire avec des blocs") { draft.v.when = ""; hand.v = false }
        } else {
            if only.v.isEmpty { Text("Toujours. Ajoute un bloc pour limiter.").font(.caption).foregroundStyle(.secondary) }
            if only.v.count > 1 { Picker("Il faut", selection: $any.v) { Text("Toutes").tag(false); Text("Une seule").tag(true) }.pickerStyle(.segmented) }
            ForEach($only.v) { $p in let b = Block3.only.first { $0.id == p.block }; card(b, { let id = p.id; only.v.removeAll { $0.id == id } }) {
                HStack { Toggle("Sauf", isOn: $p.not).toggleStyle(.checkbox); if let h = b?.hint, !h.isEmpty { TextField(h, text: $p.value).textFieldStyle(.roundedBorder) } }
            } }
        }
    }
    @ViewBuilder private var thenCards: some View {
        if then.v.isEmpty { Text("Dépose une action ici.").font(.caption).foregroundStyle(.secondary) }
        ForEach($then.v) { $p in let b = Block3.then.first { $0.id == p.block }, i = then.v.firstIndex { $0.id == p.id } ?? 0; card(b, { let id = p.id; then.v.removeAll { $0.id == id } }) {
            HStack { TextField(b?.hint ?? "", text: $p.value).textFieldStyle(.roundedBorder)
                Button { then.v.swapAt(i, i - 1) } label: { Image(systemName: "arrow.up") }.buttonStyle(.plain).disabled(i == 0).accessibilityLabel("Monter l'action \(i + 1)")
            }
        } }
    }
}

// MARK: - Règles prêtes

struct ReadyRule: Identifiable {
    let group: String, why: String, rule: Rule
    var id: String { rule.name }
    /// Ce que l'utilisateur doit remplacer par ses propres noms.
    var ask: Bool { [rule.value, rule.when].contains { $0.contains("…") } }
    private static func r(_ g: String, _ n: String, _ w: String, _ e: String, _ v: String = "", if c: String = "", _ d: String) -> ReadyRule { ReadyRule(group: g, why: w, rule: Rule(name: n, event: e, value: v, when: c, deed: d)) }
    static let all: [ReadyRule] = [
        r("Études", "Cours : tout préparer", "Quand Teams passe devant, baisse les distractions et ouvre la note du jour.", "devant", "Teams", "Mode discret ; Note du jour"),
        r("Études", "Révision du soir", "Chaque jour à 18 h, propose les fiches à revoir.", "heure", "18:00", "Réviser au clavier"),
        r("Études", "Ma journée à 7 h 30", "Ouvre la vue du jour avant de partir.", "heure", "lundi,mardi,mercredi,jeudi,vendredi 7:30", "Ma journée"),
        r("Études", "Planifier la semaine", "Le dimanche soir, place les tâches dans les trous de l'agenda.", "heure", "dimanche 18:30", "Placer mes tâches…"),
        r("Études", "PDF téléchargé", "Prévient quand un PDF arrive dans Téléchargements.", "fichier", "~/Downloads/*.pdf", "message:Un PDF est arrivé"),
        r("Études", "Rendus du dimanche", "Rappelle les rendus de la semaine.", "heure", "dimanche 19:00", "Rendus"),
        r("Études", "Sauver mes cours", "Le vendredi soir, sauvegarde le dossier de cours choisi dans les réglages.", "heure", "vendredi 20:00", "Sauvegarder mon dossier de cours"),
        r("Batterie", "Batterie basse au débranchement", "Prévient avant de partir avec peu de charge.", "batterie", "", if: "batterie<40", "message:Pense à prendre le chargeur"),
        r("Batterie", "Qui vide la batterie ?", "Au débranchement, montre les apps gourmandes si la charge est basse.", "batterie", "", if: "batterie<30", "Apps qui vident la batterie"),
        r("Batterie", "Charge finie", "Rappelle de débrancher au bureau.", "heure", "17:30", if: "secteur et batterie>95", "message:Le Mac est chargé, tu peux débrancher"),
        r("Fenêtres", "Deux apps côte à côte", "Quand un écran est branché, range les deux dernières apps.", "ecran", "", "Deux dernières apps côte à côte"),
        r("Fenêtres", "Fenêtres perdues", "Au réveil du Mac, ramène les fenêtres restées hors écran.", "reveil", "", "Retrouver les fenêtres hors écran"),
        r("Fenêtres", "Notes au centre", "Place Notes au centre dès qu'elle s'ouvre.", "ouvre", "Notes", "attendre:1 ; zone:centre"),
        r("Fenêtres", "Pause des yeux", "Après dix minutes sans bouger, cache tout.", "inactif", "10", if: "non reunion", "Tout masquer ou remettre"),
        r("Rangement", "Bureau rangé le vendredi", "Range les fichiers du bureau par type. Annulable.", "heure", "vendredi 17:00", "Ranger le bureau par type…"),
        r("Rangement", "Téléchargements en ordre", "Range le dossier Téléchargements le dimanche.", "heure", "dimanche 20:00", "Ranger Téléchargements par type…"),
        r("Rangement", "Images reçues", "Prévient quand une image arrive dans Téléchargements.", "fichier", "~/Downloads/*.png", "message:Une image est arrivée"),
        r("Rangement", "Gros fichiers du mois", "Montre les gros fichiers oubliés le lundi matin.", "heure", "lundi 9:00", "Gros fichiers oubliés"),
        r("Son", "Casque branché", "Ouvre Musique quand ton casque se connecte.", "appareil", "Nom du casque…", "Musique"),
        r("Son", "Voix plus claires en visio", "Active les voix claires quand FaceTime passe devant.", "devant", "FaceTime", "Voix plus claires"),
        r("Son", "Musique coupée la nuit", "Arrête la musique en douceur à 23 h 30.", "heure", "23:30", "Arrêter la musique en fondu"),
        r("Réseau", "Wi-Fi changé", "Mesure la connexion à chaque nouveau réseau.", "wifi", "", "message:Nouveau réseau Wi-Fi ; Qualité de ma connexion"),
        r("Réseau", "Wi-Fi inconnu", "Ouvre le portail de connexion hors de chez toi.", "wifi", "", if: "non wifi:Maison…", "Portail de connexion"),
        r("Réseau", "Autre app selon le lieu", "Ouvre Mail en arrivant au travail.", "wifi", "Bureau…", "Mail"),
        r("Matin et soir", "Routine du matin", "Lance ta routine écrite dans les réglages.", "heure", "08:00", "Routine du matin"),
        r("Matin et soir", "Routine du soir", "Lance ta routine du soir.", "heure", "21:00", "Routine du soir"),
        r("Matin et soir", "Reprise du matin", "Au réveil du Mac entre 6 h et 10 h, montre la journée.", "reveil", "", if: "heure:6h-10h", "Ma journée"),
        r("Matin et soir", "Couper le travail", "À 19 h en semaine, rappelle de s'arrêter.", "heure", "lundi,mardi,mercredi,jeudi,vendredi 19:00", "message:La journée est finie ; Bilan de ma semaine de travail"),
        r("Présentation", "Projecteur branché", "Passe en mode présentation avec un écran externe.", "ecran", "", if: "non wifi:Maison…", "Mode présentation"),
        r("Présentation", "Keynote au calme", "Coupe les messages pendant Keynote.", "ouvre", "Keynote", "Mode discret"),
        r("Code", "État des dépôts", "Montre les dépôts Git à envoyer en fin de journée.", "heure", "lundi,mardi,mercredi,jeudi,vendredi 18:00", "Dépôts Git"),
        r("Code", "Serveurs oubliés", "Avant de fermer Terminal, montre les serveurs encore ouverts.", "ferme", "Terminal", "Serveurs locaux"),
        r("Sécurité", "Copies en pause à la veille", "Suspend l'historique des copies avant la veille.", "veille", "", "Mettre l'historique en pause une heure"),
        r("Sécurité", "Réseau public", "Allume le VPN quand un réseau n'est pas le tien.", "wifi", "", if: "non wifi:Maison…", "Allumer ou couper le VPN"),
    ]
}
struct RuleLibrary: View {
    @ObservedObject private var r = Rules.shared
    @StateObject private var q = Box("")
    static func show() { ToolWindow.show("Règles prêtes", CGSize(width: 680, height: 620)) { RuleLibrary() } }
    var body: some View {
        let f = LauncherModel.fold(q.v), l = ReadyRule.all.filter { f.isEmpty || LauncherModel.fold([$0.group, $0.rule.name, $0.why].joined(separator: " ")).contains(f) }
        VStack(alignment: .leading, spacing: 10) {
            TextField("Chercher une règle", text: $q.v).textFieldStyle(.roundedBorder)
            ScrollView { LazyVStack(alignment: .leading, spacing: 6) {
                ForEach(l.reduce(into: [String]()) { if !$0.contains($1.group) { $0.append($1.group) } }, id: \.self) { g in
                    Text(tr(g)).font(.headline).padding(.top, 8); ForEach(l.filter { $0.group == g }) { row($0) }
                }
            } }
            Text("Une règle ajoutée marche tout de suite. Celles à compléter restent coupées jusqu'à ce que tu y mettes tes propres noms.").font(.caption).foregroundStyle(.secondary)
        }
    }
    private func row(_ x: ReadyRule) -> some View {
        let has = r.list.contains { $0.name == x.rule.name }
        return HStack(spacing: 10) {
            Image(systemName: Block3.marks[x.rule.event] ?? "bolt").frame(width: 24)
            VStack(alignment: .leading, spacing: 2) { Text(tr(x.rule.name)).fontWeight(.medium); Text(tr(x.why)).font(.caption).foregroundStyle(.secondary) }
            Spacer(); Button("Voir") { ToolText.show(x.rule.name, r.test(x.rule)) }
            Button(has ? "Ajoutée" : x.ask ? "Compléter…" : "Ajouter") {
                var n = x.rule; n.id = UUID(); n.on = !x.ask; r.list.append(n)
                if x.ask { RuleEditor.show(n.id) } else { Toast.show("bolt", "« \(n.name) » ajoutée", seconds: 5, button: "Modifier") { RuleEditor.show(n.id) } }
            }.disabled(has)
        }.padding(9).tile(12)
    }
}

var ruleCommands: [Command] {
    [
        cmd("Éditeur de règles à blocs", "square.stack.3d.up", "automatisation visuel glisser") { RuleEditor.show() },
        cmd("Règles prêtes à l'emploi", "books.vertical", "automatisation bibliotheque modeles") { RuleLibrary.show() }
    ]
}
