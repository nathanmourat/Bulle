import AppKit
import EventKit
import SwiftUI
import WebKit

/// Une sorte de tuile : son nom, sa taille de départ et ce qu'on peut y écrire.
struct Tile: Identifiable {
    let id: String, name: String, symbol: String, size: CGSize
    var hint = "", help = "", standard = ""
    static let all: [Tile] = [
        .init(id: "horloge", name: "Horloge", symbol: "clock", size: .init(width: 200, height: 110), hint: "Style", help: "« aiguilles », « secondes », ou rien pour l'heure simple."),
        .init(id: "agenda", name: "Agenda du jour", symbol: "calendar", size: .init(width: 260, height: 220)),
        .init(id: "note", name: "Note autocollante", symbol: "note.text", size: .init(width: 230, height: 200)),
        .init(id: "mois", name: "Calendrier du mois", symbol: "calendar.badge.clock", size: .init(width: 240, height: 230)),
        .init(id: "meteo", name: "Météo sur cinq jours", symbol: "cloud.sun", size: .init(width: 300, height: 150), hint: "Ville", help: "Vide : la ville des réglages. Le nom est envoyé à open-meteo.com."),
        .init(id: "rebours", name: "Compte à rebours", symbol: "hourglass", size: .init(width: 230, height: 120), hint: "Événement et date", help: "Exemple : Partiel, 12 mai 2027. Vide : l'examen des réglages."),
        .init(id: "rappels", name: "Rappels à cocher", symbol: "checklist", size: .init(width: 250, height: 210)),
        .init(id: "minuteur", name: "Minuteur en grand", symbol: "timer", size: .init(width: 240, height: 120)),
        .init(id: "batterie", name: "Batteries en anneaux", symbol: "battery.75percent", size: .init(width: 280, height: 120)),
        .init(id: "cpu", name: "Processeur et mémoire", symbol: "cpu", size: .init(width: 260, height: 130)),
        .init(id: "debit", name: "Débit du réseau", symbol: "arrow.up.arrow.down", size: .init(width: 260, height: 130)),
        .init(id: "disque", name: "Espace disque", symbol: "internaldrive", size: .init(width: 220, height: 100)),
        .init(id: "musique", name: "Morceau en cours", symbol: "music.note", size: .init(width: 280, height: 110)),
        .init(id: "paroles", name: "Paroles", symbol: "quote.bubble", size: .init(width: 280, height: 320)),
        .init(id: "villes", name: "Heures du monde", symbol: "globe", size: .init(width: 220, height: 150), hint: "Villes", help: "Séparées par des virgules : Paris, La Réunion, Tokyo.", standard: "Paris, La Réunion, New York, Tokyo"),
        .init(id: "soleil", name: "Lever et coucher du soleil", symbol: "sunrise", size: .init(width: 220, height: 110), hint: "Ville", help: "Vide : la ville des réglages."),
        .init(id: "lune", name: "Phase de la lune", symbol: "moonphase.waxing.crescent", size: .init(width: 160, height: 150)),
        .init(id: "citation", name: "Phrase du jour", symbol: "quote.opening", size: .init(width: 280, height: 130), hint: "Tes phrases, une par ligne", help: "Une nouvelle chaque jour.", standard: "Commence par le plus petit pas."),
        .init(
            id: "mot", name: "Mot du jour", symbol: "character.book.closed", size: .init(width: 280, height: 180), hint: "Tes mots, séparés par des virgules",
            help: "La définition vient du dictionnaire de macOS.",
            standard:
                "enthalpie, entropie, exergie, anergie, isotherme, adiabatique, convection, rayonnement, conductance, impédance, réluctance, harmonique, cavitation, viscosité, laminaire, turbulence, inertie, résilience, sobriété, albédo"
        ),
        .init(id: "formule", name: "Formule du jour", symbol: "function", size: .init(width: 280, height: 130)),
        .init(id: "carte", name: "Carte mémoire", symbol: "rectangle.on.rectangle.angled", size: .init(width: 260, height: 160)),
        .init(
            id: "habitudes", name: "Suivi d'habitudes", symbol: "square.grid.3x3.fill", size: .init(width: 280, height: 170), hint: "Tes habitudes, séparées par des virgules",
            help: "Une case par jour.", standard: "Sport, Lecture, Révisions"),
        .init(id: "eau", name: "Verres d'eau", symbol: "drop.fill", size: .init(width: 200, height: 110), hint: "Objectif", help: "Nombre de verres par jour.", standard: "8"),
        .init(id: "compteur", name: "Compteur", symbol: "plusminus", size: .init(width: 180, height: 110)),
        .init(id: "dossier", name: "Dossier en grille", symbol: "folder", size: .init(width: 300, height: 220), hint: "Dossier", help: "Chemin du dossier, par exemple ~/Downloads.", standard: "~/Downloads"),
        .init(
            id: "sites", name: "Raccourcis de sites", symbol: "safari", size: .init(width: 260, height: 90), hint: "Sites", help: "Un par ligne : Nom = https://adresse.",
            standard: "GitHub = https://github.com\nWikipédia = https://fr.wikipedia.org"),
        .init(id: "bouton", name: "Bouton d'action", symbol: "play.circle.fill", size: .init(width: 130, height: 100), hint: "Action", help: Deed.help, standard: "Pomodoro"),
        .init(id: "page", name: "Page web miniature", symbol: "macwindow", size: .init(width: 360, height: 260), hint: "Adresse", help: "Actualisée toutes les heures.", standard: "https://fr.m.wikipedia.org"),
        .init(
            id: "rss", name: "Titres d'un flux RSS", symbol: "dot.radiowaves.up.forward", size: .init(width: 320, height: 230), hint: "Adresse du flux", help: "Actualisé toutes les 30 minutes.",
            standard: "https://www.lemonde.fr/rss/une.xml"),
        .init(
            id: "devise", name: "Cours d'une devise", symbol: "eurosign.arrow.circlepath", size: .init(width: 200, height: 100), hint: "Devise",
            help: "Code à trois lettres. Taux du jour de la Banque centrale européenne.", standard: "USD"),
        .init(
            id: "prix", name: "Prix de l'électricité", symbol: "bolt.badge.clock", size: .init(width: 320, height: 160), hint: "Zone",
            help: "Prix de gros heure par heure (energy-charts.info). FR : France métropolitaine. Pas de données pour La Réunion.", standard: "FR"),
        .init(id: "renouvelable", name: "Part d'électricité renouvelable", symbol: "leaf", size: .init(width: 220, height: 120), hint: "Pays", help: "Code à deux lettres (energy-charts.info).", standard: "fr"),
        .init(
            id: "commande", name: "Résultat d'une commande", symbol: "terminal", size: .init(width: 300, height: 140), hint: "Commande du terminal",
            help: "Relancée toutes les 5 minutes, avec tes droits. N'y mets que ce que tu comprends.", standard: "uptime"),
        .init(id: "fichier", name: "Fichier texte", symbol: "doc.text", size: .init(width: 280, height: 220), hint: "Chemin du fichier", help: "Affiché, et relu quand il change.", standard: "~/Documents/liste.txt"),
        .init(
            id: "mesures", name: "Courbe d'un fichier CSV", symbol: "chart.xyaxis.line", size: .init(width: 320, height: 190), hint: "Fichier, puis colonne",
            help: "Chemin d'un fichier .csv, puis « ; » et le nom d'une colonne si besoin. Regardé une fois par minute, relu seulement s'il a changé."),
        .init(
            id: "github", name: "Dépôt GitHub", symbol: "chevron.left.forwardslash.chevron.right", size: .init(width: 310, height: 210), hint: "Dépôt",
            help: "propriétaire/nom. Un dépôt privé demande l'outil gh, déjà connecté.", standard: ""),
        .init(id: "progression", name: "Progression du temps", symbol: "chart.bar.fill", size: .init(width: 260, height: 150), hint: "Semestre", help: "Début et fin : 1/9/2026 - 31/1/2027.", standard: ""),
        .init(id: "compose", name: "Widget à composer", symbol: "plus.square.dashed", size: .init(width: 220, height: 140), standard: ""),
        .init(
            id: "tableau", name: "Tableau de bord", symbol: "square.grid.2x2", size: .init(width: 460, height: 330), hint: "Tuiles réunies",
            help: "Noms séparés par des virgules : horloge, agenda, cpu, meteo…", standard: "horloge, meteo, cpu, disque")
    ]
    static let byID = Dictionary(uniqueKeysWithValues: all.map { ($0.id, $0) })
}

// MARK: - Données partagées

// MARK: - Vues

struct TileHost: View {
    var id: UUID
    @ObservedObject private var store = Widgets.shared
    var body: some View {
        if let w = store[id] {
            let s = RoundedRectangle(cornerRadius: w.radius, style: .continuous)
            TileView(kind: w.kind, text: w.text, id: w.id)
                .padding(14).frame(maxWidth: .infinity, maxHeight: .infinity).clipShape(s)
                .background { if w.kind == "note" { s.fill(Color(red: 1, green: 0.9, blue: 0.5).opacity(0.28)) } }
                .bulleGlass(s, tint: 0.35).overlay { s.strokeBorder(.white.opacity(w.rim ? 0.6 : 0), lineWidth: 1.5) }
        }
    }
}

struct TileView: View {
    var kind: String, text: String
    var id = UUID()
    @ObservedObject private var status = Status.shared      // une mise à jour par minute
    @ObservedObject private var feeds = Feeds.shared
    @ObservedObject private var tally = Tally.shared

    private var frLocale: Locale { Locale(identifier: "fr_FR") }
    private func head(_ s: String) -> some View { Text(s).font(.bulle(size: 12, weight: .semibold)).opacity(0.75) }
    private func wait(_ s: String = "Chargement…") -> some View { Text(Web.blocked ? "Réseau de Bulle coupé" : s).font(.bulle(size: 12)).opacity(0.7) }
    private func big(_ s: String) -> some View { Text(s).font(.bulle(size: 34, weight: .semibold, design: .rounded)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.4) }
    private func list(_ s: String, _ sep: Character = ",") -> [String] { s.split(separator: sep).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty } }
    private var dayNumber: Int { Int(Calendar.current.startOfDay(for: status.now).timeIntervalSince1970 / 86400) }

    var body: some View {
        switch kind {
        case "horloge": clock
        case "agenda": AgendaTile()
        case "note": NoteTile(id: id, text: text)
        case "mois": MonthTile()
        case "meteo": weather
        case "rebours": countdown
        case "rappels": RemindersTile()
        case "minuteur": TimerTile()
        case "batterie": BatteryTile()
        case "cpu": MeterTile(net: false)
        case "debit": MeterTile(net: true)
        case "disque": disk
        case "musique": MusicTile()
        case "paroles": LyricsTile()
        case "villes": cities
        case "soleil": sun
        case "lune": let (n, s) = Sky.moonName(Sky.moon(status.now)); VStack(spacing: 8) { Image(systemName: s).font(.bulle(size: 54)); Text(n).font(.bulle(size: 12, weight: .medium)) }
        case "citation":
            let l = list(text, "\n")
            Text(l.isEmpty ? "Ajoute tes phrases par le clic droit." : l[dayNumber % l.count]).font(.bulle(size: 17, weight: .medium, design: .serif)).minimumScaleFactor(0.5).multilineTextAlignment(
                .center
            ).frame(maxWidth: .infinity, maxHeight: .infinity)
        case "mot": word
        case "formule": formula
        case "carte": CardTile()
        case "habitudes": habits
        case "eau": water
        case "compteur": counter
        case "dossier": FolderTile(path: (text as NSString).expandingTildeInPath)
        case "sites": sites
        case "bouton":
            Button {
                Deed.run(text)
            } label: {
                VStack(spacing: 8) {
                    Image(systemName: Deed.find(text)?.symbol ?? "play.circle.fill").font(.bulle(size: 30))
                    Text(text).font(.bulle(size: 12, weight: .semibold)).lineLimit(2).multilineTextAlignment(.center)
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            }.buttonStyle(PressStyle())
        case "page": if let u = URL(string: text), !Web.blocked { WebTile(url: u, hour: Calendar.current.component(.hour, from: status.now)).clipShape(.rect(cornerRadius: 10)) } else { wait() }
        case "rss": rss
        case "devise": currency
        case "prix": price
        case "renouvelable":
            VStack(alignment: .leading, spacing: 6) {
                head("Électricité renouvelable")
                if let v = feeds.get("ren" + text, every: 900, { await Power2.renewable(text) }) {
                    big("\(Int(v.rounded())) %"); ProgressView(value: min(v, 100), total: 100).tint(.good)
                } else {
                    wait()
                }
            }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        case "commande": ScrollView { Text(feeds.get("cmd" + text, every: 300, { await Sh.text("/bin/zsh", ["-lc", text], timeout: 30) }) ?? "…").font(.bulle(size: 11, design: .monospaced)).frame(maxWidth: .infinity, alignment: .leading) }
        case "fichier": FileTile(path: (text as NSString).expandingTildeInPath)
        case "mesures": DataTile(text: text)
        case "github": github
        case "progression": progress
        case "compose": if let m = Made.read(text) { MadeTile(made: m) } else { Text("Modifie ce widget par le clic droit.").font(.caption) }
        case "tableau":
            let k = list(text).filter { Tile.byID[$0] != nil && $0 != "tableau" }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 2), spacing: 10) {
                ForEach(k, id: \.self) { TileView(kind: $0, text: Tile.byID[$0]!.standard).padding(8).frame(height: 135).frame(maxWidth: .infinity).tile(16) }
            }
        default: Text("Tuile inconnue").opacity(0.7)
        }
    }

    @ViewBuilder private var clock: some View {
        if text.contains("aiguille") { Dial(date: status.now) }
        else {
            VStack(spacing: 2) {
                if text.contains("seconde") {
                    TimelineView(.periodic(from: .now, by: 1)) { big($0.date.formatted(.dateTime.hour().minute().second().locale(frLocale))) }
                } else {
                    big(status.now.formatted(.dateTime.hour().minute().locale(frLocale)))
                }
                Text(status.now.formatted(.dateTime.weekday(.wide).day().month(.wide).locale(frLocale))).font(.bulle(size: 13)).opacity(0.85)
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var weather: some View {
        VStack(alignment: .leading, spacing: 8) {
            head(text.isEmpty ? Prefs.shared.city : text)
            if text.isEmpty && Prefs.shared.city.isEmpty { Text("Écris une ville par le clic droit.").font(.bulle(size: 12)).opacity(0.7) }
            else if let d = feeds.get("meteo" + text + Prefs.shared.city, every: 3600, { await Forecast.days(text) }) {
                HStack { ForEach(d, id: \.date) { x in VStack(spacing: 5) {
                    Text(x.date.formatted(.dateTime.weekday(.abbreviated).locale(frLocale))).font(.bulle(size: 11))
                    Image(systemName: x.symbol).symbolRenderingMode(.multicolor).font(.bulle(size: 18)).frame(height: 22)
                    Text("\(x.high)°").font(.bulle(size: 14, weight: .semibold)); Text("\(x.low)°").font(.bulle(size: 11)).opacity(0.7)
                }.frame(maxWidth: .infinity).help("Pluie : \(x.rain) %") } }
            } else { wait() }
        }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var countdown: some View {
        let p = list(text), date = p.count > 1 ? When.day(p[1...].joined(separator: " ")) : Prefs.shared.examDate, name = p.first ?? Prefs.shared.examName
        let n = date.map { Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: status.now), to: Calendar.current.startOfDay(for: $0)).day ?? 0 }
        return VStack(spacing: 2) {
            if name.isEmpty {
                Text("Écris l'événement par le clic droit.").font(.bulle(size: 12))
            } else {
                head(name); big(n.map { $0 == 0 ? "Aujourd'hui" : $0 > 0 ? "J-\($0)" : "J+\(-$0)" } ?? "Date ?")
            }
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var disk: some View {
        let v = Disk.space()
        return VStack(alignment: .leading, spacing: 6) {
            head("Disque du Mac"); Text("\(Fmt.bytes(v.free)) libres").font(.bulle(size: 17, weight: .semibold))
            ProgressView(value: v.total > 0 ? 1 - v.free / v.total : 0).tint(v.free / max(v.total, 1) < 0.1 ? .bad : .blue); Text("sur \(Fmt.bytes(v.total))").font(.bulle(size: 11)).opacity(0.7)
        }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    private var cities: some View {
        VStack(spacing: 6) { ForEach(list(text), id: \.self) { c in HStack {
            Text(c).font(.bulle(size: 13)); Spacer()
                    if let z = Science.zones[Science.low(c)].flatMap({ TimeZone(identifier: $0) }) {
                        Text(status.now.formatted(Date.FormatStyle(locale: frLocale, timeZone: z).hour().minute())).font(.bulle(size: 15, weight: .semibold)).monospacedDigit()
                    } else {
                        Text("?")
                    }
        } } }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var sun: some View {
        VStack(spacing: 8) {
            if let p = feeds.get("lieu" + text + Prefs.shared.city, every: 86400, { await Forecast.place(text) }), let s = Sky.sun(p.lat, p.lon, status.now) {
                head(p.name)
                HStack(spacing: 18) {
                    Label(s.rise.formatted(.dateTime.hour().minute().locale(frLocale)), systemImage: "sunrise.fill")
                    Label(s.set.formatted(.dateTime.hour().minute().locale(frLocale)), systemImage: "sunset.fill")
                }.font(.bulle(size: 15, weight: .semibold)).symbolRenderingMode(.multicolor)
                Text("Durée du jour : \(Fmt.hm(Int(s.set.timeIntervalSince(s.rise) / 60)))").font(.bulle(size: 11)).opacity(0.75)
            } else { wait(text.isEmpty && Prefs.shared.city.isEmpty ? "Écris une ville par le clic droit." : "Chargement…") }
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var word: some View {
        // Le mot du jour, ou le suivant que le dictionnaire connaît.
        let l = list(text), k = l.isEmpty ? 0 : dayNumber % l.count, w = (l[k...] + l[..<k]).first { Words.define($0) != nil } ?? l[safe: k] ?? "énergie"
        return VStack(alignment: .leading, spacing: 5) {
            Text(w).font(.bulle(size: 18, weight: .semibold, design: .serif))
            ScrollView(showsIndicators: false) { Text(Words.define(w) ?? "Pas de définition dans le dictionnaire de macOS.").font(.bulle(size: 12)).frame(maxWidth: .infinity, alignment: .leading) }
        }
    }
    private var formula: some View {
        let l = Formulas.shared.all, f = l[dayNumber % max(l.count, 1)]
        return VStack(spacing: 8) {
            head(f.name); Text(f.formula).font(.bulle(size: 20, weight: .medium, design: .serif)).minimumScaleFactor(0.4).multilineTextAlignment(.center)
            Text(f.note).font(.bulle(size: 11)).opacity(0.75).multilineTextAlignment(.center)
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var habits: some View {
        VStack(alignment: .leading, spacing: 8) { ForEach(list(text), id: \.self) { h in HStack(spacing: 5) {
            Text(h).font(.bulle(size: 12)).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
            ForEach((0..<7).reversed(), id: \.self) { d in
                let k = "h:\(h):\(Tally.day(d))"
                        Button {
                            tally[k] = tally[k] == 0 ? 1 : 0
                        } label: {
                            RoundedRectangle(cornerRadius: 5).fill(tally[k] > 0 ? AnyShapeStyle(.good) : AnyShapeStyle(Look.ink.opacity(0.18))).frame(width: 19, height: 19).overlay {
                                if tally[k] > 0 {
                                    Image(systemName: "checkmark").font(.bulle(size: 9, weight: .bold)).foregroundStyle(.white)
                                } else if d == 0 {
                                    RoundedRectangle(cornerRadius: 5).strokeBorder(Look.ink.opacity(0.7))
                                }
                            }
                        }
                    .buttonStyle(.plain).accessibilityLabel("\(h), \(d == 0 ? "aujourd'hui" : "il y a \(d) j")")
            }
        } } }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    private var water: some View {
        let k = "eau:\(Tally.day())", n = tally[k], goal = Int(text) ?? 8
        return HStack(spacing: 12) {
            Button { tally[k] = max(0, n - 1) } label: { Image(systemName: "minus.circle.fill").font(.bulle(size: 22)) }.buttonStyle(PressStyle()).accessibilityLabel("Un verre de moins")
            VStack { Label("\(n) / \(goal)", systemImage: "drop.fill").font(.bulle(size: 20, weight: .semibold)).monospacedDigit(); ProgressView(value: Double(min(n, goal)), total: Double(max(goal, 1))).tint(.cyan) }
            Button { tally[k] = n + 1 } label: { Image(systemName: "plus.circle.fill").font(.bulle(size: 22)) }.buttonStyle(PressStyle()).accessibilityLabel("Un verre de plus")
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    private var counter: some View {
        let k = "c:\(id)"
        return HStack(spacing: 14) {
            Button {
                tally[k] -= 1
            } label: {
                Image(systemName: "minus.circle.fill").font(.bulle(size: 24))
            }.buttonStyle(PressStyle()); big("\(tally[k])").contentTransition(.numericText())
            Button {
                tally[k] += 1
            } label: {
                Image(systemName: "plus.circle.fill").font(.bulle(size: 24))
            }.buttonStyle(PressStyle())
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var sites: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 70))]) { ForEach(list(text, "\n"), id: \.self) { l in
            let p = l.split(separator: "=", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
                Button {
                    Deed.run(p.last ?? "")
                } label: {
                    VStack(spacing: 4) {
                        Text(p[0].prefix(1).uppercased()).font(.bulle(size: 17, weight: .bold)).frame(width: 34, height: 34).background(
                            Color(hue: Double(abs(p[0].hashValue % 100)) / 100, saturation: 0.6, brightness: 0.75), in: .rect(cornerRadius: 9)
                        ).foregroundStyle(.white); Text(p[0]).font(.bulle(size: 10.5)).lineLimit(1)
                    }
                }.buttonStyle(PressStyle())
        } }.frame(maxHeight: .infinity)
    }

    private var rss: some View {
        VStack(alignment: .leading, spacing: 7) {
            if let l = feeds.get("rss" + text, every: 1800, { await Rss.titles(text) }) {
                ForEach(l.prefix(7), id: \.title) { t in
                    Button {
                        if let u = URL(string: t.link), u.scheme?.hasPrefix("http") == true { NSWorkspace.shared.open(u) }
                    } label: {
                        Text(t.title).font(.bulle(size: 12)).lineLimit(2).multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
                    }.buttonStyle(.plain)
                }
            } else {
                wait()
            }
        }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
    private var currency: some View {
        let c = text.uppercased(), v = Currency.shared.convert(1, "EUR", c) { feeds.forget("x") }
        return VStack(spacing: 3) { head("1 € en \(c)"); big(v.map { Fmt.n($0, 5) } ?? "…") }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    private var price: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let l = feeds.get("prix" + text, every: 3600, { await Power2.prices(text) }), let lo = l.map(\.1).min(), let hi = l.map(\.1).max() {
                let now = l.last { $0.0 <= status.now }
                HStack { head("Prix de gros \(text)"); Spacer(); Text("\(Fmt.n((now?.1 ?? 0).rounded(), 5)) €/MWh").font(.bulle(size: 14, weight: .semibold)) }
                HStack(alignment: .bottom, spacing: 1) {
                    ForEach(l, id: \.0) { h in
                        RoundedRectangle(cornerRadius: 1).fill(h.0 == now?.0 ? Color.orange : h.1 < lo + (hi - lo) / 3 ? .good : .blue).frame(
                            height: max(2, 80 * (h.1 - min(lo, 0)) / max(hi - min(lo, 0), 1)))
                    }
                }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
            } else { wait() }
        }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
    private var github: some View {
        let repo = text.isEmpty ? optS("widget.repo") : text
        return VStack(alignment: .leading, spacing: 6) {
            head(repo.isEmpty ? "Écris le dépôt par le clic droit" : repo)
            if !repo.isEmpty { if let l = feeds.get("gh" + repo, every: 900, { await GitHub.lines(repo) }) { ForEach(l, id: \.self) { Text($0).font(.bulle(size: 12)).lineLimit(1) } } else { wait() } }
        }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
    private var progress: some View {
        let c = Calendar.current, n = status.now
        func share(_ u: Calendar.Component) -> Double { c.dateInterval(of: u, for: n).map { n.timeIntervalSince($0.start) / $0.duration } ?? 0 }
        let s = text.components(separatedBy: " - ").compactMap { When.day($0) }
        return VStack(spacing: 9) {
            bar("Année", share(.year)); if s.count == 2, s[1] > s[0] { bar("Semestre", min(1, max(0, n.timeIntervalSince(s[0]) / s[1].timeIntervalSince(s[0])))) }; bar("Mois", share(.month)); bar("Semaine", share(.weekOfYear))
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    private func bar(_ t: String, _ v: Double) -> some View {
        HStack {
            Text(t).font(.bulle(size: 12)).frame(width: 66, alignment: .leading); ProgressView(value: v)
            Text("\(Int(v * 100)) %").font(.bulle(size: 11)).monospacedDigit().frame(width: 38, alignment: .trailing)
        }
    }
}

// MARK: - Galerie

enum Gallery {
    static func show() { ToolWindow.show("Galerie de widgets", CGSize(width: 640, height: 620)) { GalleryView() } }
}
private struct GalleryView: View {
    @StateObject private var q = Box("")
    var body: some View {
        VStack {
            TextField("Rechercher un widget", text: $q.v).textFieldStyle(.roundedBorder)
            ScrollView { LazyVGrid(columns: [GridItem(.adaptive(minimum: 180), spacing: 12)], spacing: 12) {
                Button { Widgets.shared.choose() } label: { cell("photo.badge.plus", "Image, GIF ou vidéo") }.buttonStyle(PressStyle())
                ForEach(Tile.all.filter { q.v.isEmpty || LauncherModel.fold($0.name).contains(LauncherModel.fold(q.v)) }) { t in
                    Button { if t.id == "compose" { MakerView.show(nil); return }; Widgets.shared.addTile(t.id); Toast.show("plus.circle.fill", "\(t.name) ajouté au bureau", seconds: 2) } label: {
                        VStack(spacing: 6) {
                            // Aperçu réel pour ce qui se calcule sur place ; les autres ne se connectent qu'une fois ajoutés.
                                if ["horloge", "villes", "lune", "citation", "mot", "formule", "disque", "progression", "eau", "compteur", "habitudes"].contains(t.id) {
                                    TileView(kind: t.id, text: t.standard).frame(width: t.size.width, height: t.size.height).scaleEffect(min(170 / t.size.width, 82 / t.size.height)).frame(
                                        width: 170, height: 84
                                    ).allowsHitTesting(false)
                                }
                            else { Image(systemName: t.symbol).font(.bulle(size: 30)).frame(width: 170, height: 84) }
                            Text(tr(t.name)).font(.bulle(size: 12, weight: .medium))
                        }.padding(8).frame(maxWidth: .infinity).tile(16)
                    }.buttonStyle(PressStyle())
                }
            } }
        }
    }
    private func cell(_ s: String, _ t: String) -> some View {
        VStack(spacing: 6) {
            Image(systemName: s).font(.bulle(size: 30)).frame(width: 170, height: 84); Text(tr(t)).font(.bulle(size: 12, weight: .medium))
        }.padding(8).frame(maxWidth: .infinity).tile(16)
    }
}
