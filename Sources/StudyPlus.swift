import AppKit
import Charts
import FoundationModels
import NaturalLanguage
import PDFKit
import SwiftUI

let studyOptions = OptGroup(name: "Études", symbol: "graduationcap", list: [
    tog("study.place", "Salle du prochain cours près de l'heure"),
    tog("study.open", "Ouvrir le dossier de la matière au début du cours", "Quand le titre de l'événement contient le nom de la matière."),
    tog("study.record", "Mode cours : enregistrer aussi le micro", "Demande l'accord de l'enseignant avant d'enregistrer un cours."),
    tog("study.due", "Rappel des rendus", "Une semaine puis un jour avant.", true),
    num("study.week", "Objectif d'heures par semaine", "0 : pas d'objectif.", 0, 0...60, 1, "h"),
    tog("study.report", "Bilan de travail le dimanche soir"),
    rows("study.exam", "Apps autorisées en mode examen", "Un nom par ligne. Les autres se masquent quand tu les ouvres."),
    rows("study.sims", "Logiciels dont le temps est compté", "Un nom par ligne.", "MATLAB\nSimulink\nLTspice\nCOMSOL Multiphysics\nTRNSYS\nPVsyst"),
    field("study.backup", "Dossier à sauvegarder le soir", "Un fichier zip par jour de la semaine, soit sept au maximum."),
    field("study.backupTo", "Où ranger ces sauvegardes", "", "~/Documents/Sauvegardes Bulle"),
    num("study.backupHour", "Heure de cette sauvegarde", "", 20, 0...23, 1, "h"),
    field("study.reviseKey", "Raccourci pour réviser au clavier", "Une combinaison, par exemple ⌃⌥F. Vide : aucun.", "", "", then: { Reviser.register() }),
    num("study.reviseAt", "Proposer de réviser chaque jour à", "Un message, seulement s'il reste des fiches. 0 : jamais.", 0, 0...23, 1, "h"),
    field("study.author", "Nom écrit dans les comptes rendus"),
])

struct Grade: Codable, Equatable, Identifiable { var id = UUID(); var name = "", value = 0.0, coef = 1.0 }
struct Course: Codable, Equatable, Identifiable { var id = UUID(); var name = "", folder = "", coef = 1.0, credits = 0.0, semester = 1, grades: [Grade] = []
    static func mean(_ l: [(Double, Double)]) -> Double? { let w = l.map(\.1).reduce(0, +); return w > 0 ? l.map { $0.0 * $0.1 }.reduce(0, +) / w : nil }
    var mean: Double? { Self.mean(grades.map { ($0.value, $0.coef) }) }
    /// Note à obtenir à une épreuve de poids `next` pour atteindre `goal`.
    static func needed(_ l: [(Double, Double)], next: Double, goal: Double) -> Double? { next > 0 ? (goal * (l.map(\.1).reduce(0, +) + next) - l.map { $0.0 * $0.1 }.reduce(0, +)) / next : nil }
}
struct Due: Codable, Equatable, Identifiable { var id = UUID(); var title = "", course = "", date = Date(), progress = 0.0, told = 0 }
struct Work: Codable, Equatable { var course = "", start = 0.0, seconds = 0.0 }
struct Reading: Codable, Equatable, Identifiable { var id = UUID(); var title = "", path = "", doi = "", state = 0, note = "" }
struct Job: Codable, Equatable, Identifiable {
    var id = UUID(); var company = "", role = "", sent = Date(), remind = Date().addingTimeInterval(10 * 86400), state = 0, note = ""
    static let states = ["Envoyée", "Relancée", "Entretien", "Acceptée", "Refusée"]
}

final class Studies: ObservableObject {
    static let shared = Studies()
    let courses = Stored<Course>("matieres", like: Course()), dues = Stored<Due>("rendus", like: Due()), works = Stored<Work>("temps", like: Work()),
        readings = Stored<Reading>("lectures", like: Reading()), jobs = Stored<Job>("candidatures", like: Job()), sims = Stored<Work>("logiciels", like: Work())
    @Published var current: (course: String, start: Date)?
    @Published var exam = false

    func toggle(_ c: String) {
        if let n = current {
            works.list.append(Work(course: n.course, start: n.start.timeIntervalSince1970, seconds: Date().timeIntervalSince(n.start))); current = nil
            if n.course == c { Toast.show("stopwatch", "\(c) : \(Fmt.hm(Int(Date().timeIntervalSince(n.start) / 60)))", seconds: 4); return }
        }
        current = (c, Date()); Toast.show("stopwatch.fill", "\(c) : c'est parti", seconds: 2)
    }
    /// Secondes par matière depuis une date.
    static func totals(_ l: [Work], from: Date) -> [(String, Double)] {
        Dictionary(l.filter { $0.start >= from.timeIntervalSince1970 }.map { ($0.course, $0.seconds) }, uniquingKeysWith: +).sorted { $0.value > $1.value }.map { ($0.key, $0.value) }
    }
    static var monday: Date { var c = Calendar(identifier: .iso8601); c.timeZone = .current; return c.dateInterval(of: .weekOfYear, for: Date())!.start }

    /// Dossier, note et chronomètre de la matière.
    func begin(_ c: Course) {
        if !c.folder.isEmpty { NSWorkspace.shared.open(URL(fileURLWithPath: NSString(string: c.folder).expandingTildeInPath)) }
        if current?.course != c.name { toggle(c.name) }
        let title = "\(c.name) \(Date().formatted(.dateTime.day(.twoDigits).month(.twoDigits).year()))"
        Notebook.shared.open(titled: title, "# \(title)\n\n")
        if opt("study.record"), !Recorder.shared.recording { Recorder.shared.toggle() }
    }
    func start() { Hooks.everyMinute.append(minute); Hooks.onActivate.append { [weak self] in self?.activated($0) }; Hooks.onQuit.append { [weak self] in if let c = self?.current { self?.toggle(c.course) }; self?.flushSim() } }
    private var opened = "", backed = "", reported = "", sim: (String, Date)?
    private func minute() {
        let now = Date(), h = Calendar.current.component(.hour, from: now), day = Energy.stamp.string(from: now)
        if opt("study.open"), let n = Agenda.shared.next, abs(n.start.timeIntervalSince(now)) < 90, opened != n.title,
            let c = courses.list.first(where: { !$0.name.isEmpty && LauncherModel.fold(n.title).contains(LauncherModel.fold($0.name)) })
        {
            opened = n.title; if !c.folder.isEmpty { NSWorkspace.shared.open(URL(fileURLWithPath: NSString(string: c.folder).expandingTildeInPath)) }
        }
        if opt("study.due") {
            for (i, d) in dues.list.enumerated() where d.progress < 1 {
                let left = d.date.timeIntervalSince(now) / 86400, step = left <= 1 ? 2 : left <= 7 ? 1 : 0
                if left > 0, step > d.told { dues.list[i].told = step; Toast.show("tray.and.arrow.up", "« \(d.title) » est à rendre \(d.date.formatted(.relative(presentation: .named)))", seconds: 9) }
            }
        }
        for (i, j) in jobs.list.enumerated() where j.state < 2 && j.remind < now { jobs.list[i].remind = now.addingTimeInterval(7 * 86400); Toast.show("envelope", "Pense à relancer \(j.company)", seconds: 9) }
        if h == optI("study.backupHour"), backed != day, !optS("study.backup").isEmpty { backed = day; backup() }
        if opt("study.report"), h == 19, Calendar.current.component(.weekday, from: now) == 1, reported != day { reported = day; report() }
    }
    func report() {
        let t = Self.totals(works.list, from: Self.monday), all = t.map(\.1).reduce(0, +), goal = optN("study.week")
        ToolText.show(
            "Ma semaine de travail",
            ([
                "Total : \(Fmt.hm(Int(all / 60)))" + (goal > 0 ? " sur \(Fmt.n(goal)) h, soit \(Int(all / 36 / goal)) %" : ""),
                "Séances : \(works.list.filter { $0.start >= Self.monday.timeIntervalSince1970 }.count)", ""
            ] + t.map { "\($0.0) : \(Fmt.hm(Int($0.1 / 60)))" }
                + (sims.list.isEmpty ? [] : ["", "Logiciels"] + Self.totals(sims.list, from: Self.monday).map { "\($0.0) : \(Fmt.hm(Int($0.1 / 60)))" })).joined(separator: "\n"))
    }
    private func activated(_ a: NSRunningApplication) {
        let n = a.localizedName ?? "", q = LauncherModel.fold(n)
        flushSim(); if optL("study.sims").contains(where: { q.hasPrefix(LauncherModel.fold($0)) }) { sim = (n, Date()) }
        if exam, a.activationPolicy == .regular, a.bundleIdentifier != "com.apple.finder", !optL("study.exam").contains(where: { LauncherModel.fold($0) == q }) {
            a.hide(); Toast.show("lock", "« \(n) » n'est pas autorisée en mode examen", seconds: 4, button: "Terminer le mode") { self.exam = false }
        }
    }
    private func flushSim() {
        guard let s = sim else { return }; sim = nil; let d = Date().timeIntervalSince(s.1), day = Calendar.current.startOfDay(for: s.1).timeIntervalSince1970
        if d > 20 { if let i = sims.list.firstIndex(where: { $0.course == s.0 && $0.start == day }) { sims.list[i].seconds += d } else { sims.list.append(Work(course: s.0, start: day, seconds: d)) } }
    }
    func toggleExam() {
        if optL("study.exam").isEmpty { Toast.show("lock", "Choisis d'abord les apps autorisées dans les réglages, page Études"); return }; exam.toggle()
        Toast.show(exam ? "lock.fill" : "lock.open", exam ? "Mode examen : seules les apps choisies s'ouvrent" : "Mode examen terminé", seconds: 4)
    }
    /// Compresse dans un fichier provisoire, puis remplace celui du même jour de la semaine passée.
    func backup() {
        func p(_ k: String) -> String { NSString(string: optS(k)).expandingTildeInPath }
        let from = p("study.backup"), to = p("study.backupTo"); guard FileManager.default.fileExists(atPath: from), !to.isEmpty else { Toast.show("externaldrive", "Choisis le dossier à sauvegarder dans les réglages"); return }
        try? FileManager.default.createDirectory(atPath: to, withIntermediateDirectories: true)
        let f = DateFormatter(); f.locale = Locale(identifier: "fr_FR"); f.dateFormat = "EEEE"
        let out = URL(fileURLWithPath: to).appending(path: "\((from as NSString).lastPathComponent)-\(f.string(from: Date())).zip"), tmp = out.appendingPathExtension("part")
        Shell.run("/usr/bin/ditto", ["-c", "-k", "--keepParent", from, tmp.path], timeout: 1800) { r in
            guard r != nil, (try? tmp.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0 > 0 else {
                try? FileManager.default.removeItem(at: tmp); Toast.show("externaldrive.badge.xmark", "La sauvegarde du dossier de cours a échoué", seconds: 9); return
            }
            _ = try? FileManager.default.replaceItemAt(out, withItemAt: tmp); Toast.show("externaldrive.badge.checkmark", "Dossier de cours sauvegardé", seconds: 3)
        }
    }
    /// Répartit les chapitres jusqu'à la veille, avec une relecture à la fin.
    static func plan(_ chapters: [String], from: Date, to: Date) -> [(Date, [String])] {
        let c = Calendar.current, a = c.startOfDay(for: from), n = c.dateComponents([.day], from: a, to: c.startOfDay(for: to)).day ?? 0
        guard n > 0, !chapters.isEmpty else { return [] }
        let learn = max(1, n - max(n > 2 ? 1 : 0, n / 5)); var days = [[String]](repeating: [], count: n)
        for (i, x) in chapters.enumerated() { days[i * learn / chapters.count].append(x) }
        if learn < n { for (i, x) in chapters.enumerated() { days[learn + i * (n - learn) / chapters.count].append("Relire : " + x) } }
        return days.enumerated().filter { !$0.element.isEmpty }.map { (c.date(byAdding: .day, value: $0.offset, to: a)!, $0.element) }
    }
}

struct StudyView: View {
    @ObservedObject private var s = Studies.shared
    @ObservedObject private var courses = Studies.shared.courses
    @ObservedObject private var dues = Studies.shared.dues
    @ObservedObject private var works = Studies.shared.works
    @ObservedObject private var readings = Studies.shared.readings
    @ObservedObject private var jobs = Studies.shared.jobs
    @StateObject private var tab: Box<Int>
    @StateObject private var picked = Box<UUID?>(nil)
    @StateObject private var goal = Box(12.0)
    @StateObject private var next = Box(1.0)
    init(_ t: Int) { _tab = StateObject(wrappedValue: Box(t)) }
    static func show(_ t: Int = 0) { ToolWindow.show("Études", CGSize(width: 720, height: 580)) { StudyView(t) } }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Picker("", selection: $tab.v) { ForEach(Array(["Matières", "Rendus", "Temps", "Lectures", "Candidatures"].enumerated()), id: \.offset) { Text($0.element).tag($0.offset) } }.pickerStyle(.segmented).labelsHidden()
            switch tab.v { case 0: subjects; case 1: works1; case 2: time; case 3: reads; default: applications }
        }
    }
    private func number(_ t: String, _ b: Binding<Double>, _ w: CGFloat = 54) -> some View { TextField(t, value: b, format: .number.locale(Locale(identifier: "fr_FR"))).frame(width: w).multilineTextAlignment(.trailing) }
    private var subjects: some View {
        VStack(alignment: .leading) {
            let l = courses.list, all = Course.mean(l.compactMap { c in c.mean.map { ($0, c.coef) } })
            Text(
                "Moyenne générale : \(all.map { Fmt.n($0, 4) } ?? "aucune note") " + (l.isEmpty ? "" : " · Crédits validés : ")
                    + Set(l.map(\.semester)).sorted().map { n in
                        "S\(n) \(Fmt.n(l.filter { $0.semester == n && ($0.mean ?? 0) >= 10 }.map(\.credits).reduce(0, +)))/\(Fmt.n(l.filter { $0.semester == n }.map(\.credits).reduce(0, +)))"
                    }.joined(separator: ", ")
            ).font(.headline)
            List { ForEach($courses.list) { $c in VStack(alignment: .leading) {
                        HStack {
                            TextField("Matière", text: $c.name).font(.headline); Text("Coef."); number("", $c.coef); Text("Crédits"); number("", $c.credits)
                            Stepper("S\(c.semester)", value: $c.semester, in: 1...10); Text(c.mean.map { Fmt.n($0, 4) } ?? "–").bold().monospacedDigit()
                            Button {
                                picked.v = picked.v == c.id ? nil : c.id
                            } label: {
                                Image(systemName: "chevron.down")
                            }.buttonStyle(.plain).accessibilityLabel("Détails")
                        }
                if picked.v == c.id {
                            HStack {
                                Button("Commencer") { s.begin(c) }
                                Button(c.folder.isEmpty ? "Dossier…" : (c.folder as NSString).lastPathComponent) { if let u = AskMore.folder("Dossier de la matière") { c.folder = u.path } }
                                Button("Nommer ses fichiers…") { CourseFiles.rename(c) }.disabled(c.folder.isEmpty); Spacer()
                                Button("Retirer", role: .destructive) {
                                    let id = c.id
                                    if AskMore.confirm("Retirer « \(c.name) » ?", "Ses notes seront effacées de Bulle. Ses fichiers ne bougent pas.", ok: "Retirer", danger: true) {
                                        courses.list.removeAll { $0.id == id }
                                    }
                                }
                            }
                            ForEach($c.grades) { $g in
                                HStack {
                                    TextField("Épreuve", text: $g.name); number("", $g.value); Text("/ 20, coef."); number("", $g.coef)
                                    Button {
                                        let id = g.id; c.grades.removeAll { $0.id == id }
                                    } label: {
                                        Image(systemName: "minus.circle")
                                    }.buttonStyle(.plain).accessibilityLabel("Retirer la note")
                                }
                            }
                            HStack {
                                Button("Ajouter une note") { c.grades.append(Grade(name: "Épreuve \(c.grades.count + 1)", value: 10)) }; Spacer(); Text("Pour"); number("", $goal.v)
                                Text("avec une épreuve de coef."); number("", $next.v)
                                Text(
                                    Course.needed(c.grades.map { ($0.value, $0.coef) }, next: next.v, goal: goal.v).map {
                                        $0 <= 0 ? ": déjà atteint" : $0 > 20 ? ": il faudrait \(Fmt.n($0, 4)), impossible" : ": il faut \(Fmt.n($0, 4))"
                                    } ?? "")
                            }.font(.callout)
                }
            }.padding(.vertical, 3) } }.scrollContentBackground(.hidden)
            Button("Ajouter une matière") { let c = Course(name: "Nouvelle matière"); courses.list.append(c); picked.v = c.id }
        }
    }
    private var works1: some View {
        VStack(alignment: .leading) {
            List {
                ForEach($dues.list) { $d in
                    HStack {
                        TextField("Rendu", text: $d.title); TextField("Matière", text: $d.course).frame(width: 110)
                        DatePicker("", selection: $d.date, displayedComponents: [.date, .hourAndMinute]).labelsHidden(); Slider(value: $d.progress, in: 0...1, step: 0.1).frame(width: 90)
                        Text("\(Int(d.progress * 100)) %").monospacedDigit().frame(width: 44)
                        Button {
                            let id = d.id; dues.list.removeAll { $0.id == id }
                        } label: {
                            Image(systemName: "minus.circle")
                        }.buttonStyle(.plain).accessibilityLabel("Retirer")
                    }
                }
            }.scrollContentBackground(.hidden)
            HStack {
                Button("Ajouter un rendu") { dues.list.append(Due(title: "Nouveau rendu", date: Date().addingTimeInterval(7 * 86400))) }; Button("Plan de révision…") { RevisionPlan.make() }; Spacer()
                Button("Compte rendu à partir d'un modèle…") { ReportTemplate.make() }
            }
        }
    }
    private var time: some View {
        let t = Studies.totals(works.list, from: Studies.monday), all = t.map(\.1).reduce(0, +) / 3600, goal = optN("study.week")
        return VStack(alignment: .leading, spacing: 12) {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 130))]) {
                ForEach(courses.list) { c in
                    Button {
                        s.toggle(c.name)
                    } label: {
                        Label(c.name, systemImage: s.current?.course == c.name ? "stop.fill" : "play.fill").frame(maxWidth: .infinity)
                    }.controlSize(.large)
                }
            }
            Text(
                "Cette semaine : \(Fmt.n(all, 3)) h" + (goal > 0 ? " sur \(Fmt.n(goal)) h" : "")
                    + " · aujourd'hui : \(works.list.filter { $0.start >= Calendar.current.startOfDay(for: Date()).timeIntervalSince1970 }.count) séances"
            ).font(.headline)
            if goal > 0 { ProgressView(value: min(all / goal, 1)) }
            if courses.list.isEmpty { Text("Ajoute d'abord tes matières dans le premier onglet.").foregroundStyle(.secondary) }
            Chart(t, id: \.0) { BarMark(x: .value("Heures", $0.1 / 3600), y: .value("Matière", $0.0)) }.frame(height: CGFloat(max(1, t.count)) * 30 + 20)
            Spacer(); HStack { Button("Bilan de la semaine") { s.report() }; Button(s.exam ? "Finir le mode examen" : "Mode examen") { s.toggleExam() } }
        }
    }
    private var reads: some View {
        VStack(alignment: .leading) {
            List {
                ForEach($readings.list) { $r in
                    HStack {
                        Picker("", selection: $r.state) {
                            Text("À lire").tag(0); Text("En cours").tag(1); Text("Lu").tag(2)
                        }.labelsHidden().frame(width: 95); TextField("Titre", text: $r.title)
                        if !r.path.isEmpty {
                            Button("Ouvrir") {
                                NSWorkspace.shared.open(URL(fileURLWithPath: r.path)); Notebook.shared.open(titled: "Lecture : \(r.title)", "# \(r.title)\n\n")
                            }; Button("Mots clés") { Papers.keywords(URL(fileURLWithPath: r.path)) }
                        }; if !r.doi.isEmpty { Button("Citer") { Papers.cite(r.doi) } }
                        Button {
                            let id = r.id; readings.list.removeAll { $0.id == id }
                        } label: {
                            Image(systemName: "minus.circle")
                        }.buttonStyle(.plain).accessibilityLabel("Retirer de la liste")
                    }
                }
            }.scrollContentBackground(.hidden)
            HStack {
                Button("Ajouter des PDF…") { for u in AskMore.files("Articles à lire") { readings.list.append(Reading(title: Papers.title(u), path: u.path, doi: Papers.doi(u) ?? "")) } }
                Button("Ajouter un DOI…") { if let d = Ask.text("DOI de l'article", "", "") { readings.list.append(Reading(title: d, doi: d)) } }
            }
            Text("« Ouvrir » affiche l'article et sa note côte à côte.").font(.caption).foregroundStyle(.secondary)
        }
    }
    private var applications: some View {
        VStack(alignment: .leading) {
            List {
                ForEach($jobs.list) { $j in
                    HStack {
                        TextField("Entreprise", text: $j.company).frame(width: 120); TextField("Poste", text: $j.role); DatePicker("", selection: $j.sent, displayedComponents: .date).labelsHidden()
                        Picker("", selection: $j.state) { ForEach(Array(Job.states.enumerated()), id: \.offset) { Text($0.element).tag($0.offset) } }.labelsHidden().frame(width: 105)
                        DatePicker("Relance", selection: $j.remind, displayedComponents: .date).disabled(j.state > 1)
                        Button {
                            let id = j.id; jobs.list.removeAll { $0.id == id }
                        } label: {
                            Image(systemName: "minus.circle")
                        }.buttonStyle(.plain).accessibilityLabel("Retirer")
                    }
                }
            }.scrollContentBackground(.hidden)
            Button("Ajouter une candidature") { jobs.list.append(Job(company: "Entreprise")) }
        }
    }
}

enum RevisionPlan {
    static func make() {
        guard let l = Ask.text("Chapitres à réviser", "Séparés par des virgules", ""),
            let d = Ask.text(
                "Date de l'examen", "jj/mm/aaaa",
                Prefs.shared.examDate > Date() ? Prefs.shared.examDate.formatted(.dateTime.day(.twoDigits).month(.twoDigits).year().locale(Locale(identifier: "fr_FR"))) : "")
        else { return }
        let f = DateFormatter(); f.locale = Locale(identifier: "fr_FR"); f.dateFormat = "dd/MM/yyyy"
        guard let end = f.date(from: d) else { Toast.show("calendar", "Date illisible"); return }
        let p = Studies.plan(l.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }, from: Date(), to: end)
        guard !p.isEmpty else { Toast.show("calendar", "Il faut au moins un chapitre et un jour devant toi"); return }
        ToolText.show("Plan de révision", p.map { "\($0.0.formatted(.dateTime.weekday(.wide).day().month(.wide)).capitalized)\n" + $0.1.map { "   • " + $0 }.joined(separator: "\n") }.joined(separator: "\n\n"))
        Toast.show("calendar.badge.plus", "Ajouter ce plan au calendrier ?", seconds: 15, button: "Ajouter") { for (d, x) in p { Agenda.shared.create("Réviser : " + x.joined(separator: ", "), d, minutes: 1440, allDay: true) } }
    }
}
enum CourseFiles {
    /// « TD3 - corrigé (1).pdf » du 5 mars devient « 2026-03-05 Thermique - TD3 - corrigé.pdf ».
    static func name(_ n: String, course: String, _ d: Date) -> String {
        if n.firstMatch(of: #/^\d{4}-\d{2}-\d{2} /#) != nil { return n }
        let e = (n as NSString).pathExtension; var b = (n as NSString).deletingPathExtension.replacing(/\s*\(\d+\)$/, with: "").replacing(/[_\s]+/, with: " ").trimmingCharacters(in: .whitespaces)
        if LauncherModel.fold(b).hasPrefix(LauncherModel.fold(course)) { b = String(b.dropFirst(course.count)).trimmingCharacters(in: CharacterSet(charactersIn: " -")) }
        return "\(Energy.stamp.string(from: d)) \(course)" + (b.isEmpty ? "" : " - \(b)") + (e.isEmpty ? "" : "." + e)
    }
    static func rename(_ c: Course) {
        let dir = URL(fileURLWithPath: NSString(string: c.folder).expandingTildeInPath), clean = c.name.replacingOccurrences(of: "/", with: "-")
        let l = ((try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.contentModificationDateKey, .isDirectoryKey], options: .skipsHiddenFiles)) ?? []).compactMap { u -> (URL, URL)? in
            let v = try? u.resourceValues(forKeys: [.contentModificationDateKey, .isDirectoryKey]); guard v?.isDirectory == false else { return nil }
            let n = name(u.lastPathComponent, course: clean, v?.contentModificationDate ?? Date()); return n == u.lastPathComponent ? nil : (u, dir.appending(path: n)) }
        guard !l.isEmpty else { Toast.show("checkmark", "Tous les noms sont déjà bons", seconds: 3); return }
        guard
            AskMore.confirm(
                "Renommer \(l.count) fichiers ?", l.prefix(6).map { "\($0.0.lastPathComponent)\n→ \($0.1.lastPathComponent)" }.joined(separator: "\n") + (l.count > 6 ? "\n…" : ""), ok: "Renommer",
                danger: false)
        else { return }
        var done: [(URL, URL)] = []; for (a, b) in l where !FileManager.default.fileExists(atPath: b.path) { if (try? FileManager.default.moveItem(at: a, to: b)) != nil { done.append((a, b)) } }
        Toast.show("pencil", "\(done.count) fichiers renommés", seconds: 9, button: "Annuler") { for (a, b) in done { try? FileManager.default.moveItem(at: b, to: a) } }
    }
}
enum ReportTemplate {
    static let kinds: [(String, [String])] = [
        ("Compte rendu de TP", ["Objectif", "Matériel et schéma de montage", "Protocole", "Mesures", "Exploitation et incertitudes", "Discussion", "Conclusion"]),
        ("Rapport de projet", ["Résumé", "Contexte et objectif", "Méthode", "Résultats", "Discussion", "Conclusion", "Bibliographie", "Annexes"]),
        ("Rapport de stage", ["Remerciements", "Présentation de l'entreprise", "Missions", "Travail réalisé", "Résultats", "Bilan personnel", "Conclusion", "Annexes"]),
        ("Note de lecture", ["Référence", "Question posée", "Méthode", "Résultats principaux", "Limites", "Ce que j'en retiens"])
    ]
    static func make() { let m = Pop(); for (n, p) in kinds { m.add(n) { create(n, p) } }; m.popUp() }
    private static func create(_ n: String, _ parts: [String]) {
        guard let title = Ask.text("Titre", n, n), let u = AskMore.save("\(title).docx") else { return }
        func e(_ s: String) -> String { s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;") }
        let h =
            "<html><head><meta charset='utf-8'></head><body style='font-family:Calibri,Helvetica;font-size:11pt'><h1>\(e(title))</h1><p>\(e(optS("study.author"))) · \(Date().formatted(date: .long, time: .omitted))</p>"
            + parts.enumerated().map { "<h2>\($0.offset + 1). \($0.element)</h2><p>&nbsp;</p>" }.joined() + "</body></html>"
        let t = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString + ".html"); try? Data(h.utf8).write(to: t)
        Shell.run("/usr/bin/textutil", ["-convert", "docx", "-output", u.path, t.path], timeout: 30) { r in
            try? FileManager.default.removeItem(at: t); if r != nil { NSWorkspace.shared.open(u) } else { Toast.show("xmark.octagon", "Document non créé") }
        }
    }
}

// MARK: - Articles

enum Papers {
    static func text(_ u: URL, pages: Int = 40) -> String { guard let d = PDFDocument(url: u) else { return "" }; return (0..<min(pages, d.pageCount)).compactMap { d.page(at: $0)?.string }.joined(separator: "\n") }
    static func find(_ s: String) -> String? { s.firstMatch(of: /\b10\.\d{4,9}\/[^\s"<>]+/).map { String($0.0).trimmingCharacters(in: CharacterSet(charactersIn: ".,;)]")) } }
    static func doi(_ u: URL) -> String? { find(text(u, pages: 2)) }
    static func title(_ u: URL) -> String {
        ((PDFDocument(url: u)?.documentAttributes?[PDFDocumentAttribute.titleAttribute] as? String)?.nilIfEmpty).flatMap { $0.count > 8 && !$0.hasSuffix(".pdf") ? $0 : nil }
            ?? u.deletingPathExtension().lastPathComponent
    }
    static func cite(_ raw: String) {
        guard let d = find(raw), let u = URL(string: "https://doi.org/" + (d.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? d)), !Web.blocked else { Toast.show("quote.opening", "DOI illisible"); return }
        // Réseau vérifié : Web.blocked et journal autour. L'en-tête Accept change la réponse de doi.org.
        @Sendable func get(_ type: String) async -> String? {
            var r = URLRequest(url: u, timeoutInterval: 20); r.setValue(type, forHTTPHeaderField: "Accept"); r.setValue("Bulle", forHTTPHeaderField: "User-Agent")
            guard let (x, a) = try? await URLSession.shared.data(for: r), (a as? HTTPURLResponse)?.statusCode == 200 else { return nil }          // vérifié
            return String(decoding: x, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        Journal.note("doi.org", "citation d'un article")
        Task { @MainActor in
            async let a = get("text/x-bibliography; style=apa; locale=fr-FR"), i = get("text/x-bibliography; style=ieee; locale=fr-FR"), b = get("application/x-bibtex")
            let r = await (a, i, b); guard r.0 != nil || r.2 != nil else { Toast.show("quote.opening", "Article introuvable avec ce DOI"); return }
            ToolText.show("Citation", ["APA\n" + (r.0 ?? "–"), "IEEE\n" + (r.1 ?? "–"), "BibTeX\n" + (r.2 ?? "–")].joined(separator: "\n\n"))
        }
    }
    /// Noms les plus fréquents, ramenés à leur forme du dictionnaire.
    static func words(_ s: String, _ n: Int = 12) -> [String] {
        let t = NLTagger(tagSchemes: [.lexicalClass, .lemma]); t.string = s; var c: [String: Int] = [:]
        t.enumerateTags(in: s.startIndex..<s.endIndex, unit: .word, scheme: .lexicalClass, options: [.omitPunctuation, .omitWhitespace]) { tag, r in
            if tag == .noun, s[r].count > 3 { c[(t.tag(at: r.lowerBound, unit: .word, scheme: .lemma).0?.rawValue.nilIfEmpty ?? String(s[r])).lowercased(), default: 0] += 1 }; return true }
        return c.filter { $0.value > 1 }.sorted { ($0.value, $1.key) > ($1.value, $0.key) }.prefix(n).map(\.key)
    }
    static func keywords(_ u: URL) {
        Toast.show("doc.text.magnifyingglass", "Lecture du PDF…", seconds: 60)
        Task { @MainActor in
            let s = await Task.detached { Papers.text(u) }.value; Toast.dismiss()
            guard s.count > 200 else { Toast.show("doc.text", "Ce PDF ne contient pas de texte"); return }
            var out = "Mots clés\n" + words(s).joined(separator: ", ")
            if case .available = SystemLanguageModel.default.availability,
                let r = try? await LanguageModelSession(instructions: "Tu résumes des articles scientifiques en français, en cinq phrases courtes, sans rien inventer.").respond(
                    to: String(s.prefix(9000)))
            {
                out += "\n\nRésumé écrit par le modèle d'Apple, sur ce Mac. À vérifier dans l'article.\n" + r.content
            } else {
                out += "\n\nLe résumé demande Apple Intelligence, qui n'est pas active."
            }
            ToolText.show(title(u), out)
        }
    }
}

// MARK: - Tables

enum Tables {
    struct Element: Identifiable { let id: Int; let symbol, name: String; let mass: Double
        /// Colonne et ligne dans la présentation habituelle ; lanthanides et actinides en dessous.
        var place: (col: Int, row: Int) {
            let z = id
            if z == 1 { return (1, 1) }; if z == 2 { return (18, 1) }
            if (57...71).contains(z) { return (z - 57 + 3, 9) }; if (89...103).contains(z) { return (z - 89 + 3, 10) }
            for (first, row) in [(3, 2), (11, 3)] where z >= first && z < first + 8 { let i = z - first; return (i < 2 ? i + 1 : i + 11, row) }
            for (first, row) in [(19, 4), (37, 5)] where z >= first && z < first + 18 { return (z - first + 1, row) }
            let first = z < 87 ? 55 : 87, i = z - first; return (i < 2 ? i + 1 : i - 14 + 1, z < 87 ? 6 : 7)
        } }
    static let elements: [Element] =
        "H Hydrogène 1.008|He Hélium 4.0026|Li Lithium 6.94|Be Béryllium 9.0122|B Bore 10.81|C Carbone 12.011|N Azote 14.007|O Oxygène 15.999|F Fluor 18.998|Ne Néon 20.180|Na Sodium 22.990|Mg Magnésium 24.305|Al Aluminium 26.982|Si Silicium 28.085|P Phosphore 30.974|S Soufre 32.06|Cl Chlore 35.45|Ar Argon 39.95|K Potassium 39.098|Ca Calcium 40.078|Sc Scandium 44.956|Ti Titane 47.867|V Vanadium 50.942|Cr Chrome 51.996|Mn Manganèse 54.938|Fe Fer 55.845|Co Cobalt 58.933|Ni Nickel 58.693|Cu Cuivre 63.546|Zn Zinc 65.38|Ga Gallium 69.723|Ge Germanium 72.630|As Arsenic 74.922|Se Sélénium 78.971|Br Brome 79.904|Kr Krypton 83.798|Rb Rubidium 85.468|Sr Strontium 87.62|Y Yttrium 88.906|Zr Zirconium 91.224|Nb Niobium 92.906|Mo Molybdène 95.95|Tc Technétium 98|Ru Ruthénium 101.07|Rh Rhodium 102.91|Pd Palladium 106.42|Ag Argent 107.87|Cd Cadmium 112.41|In Indium 114.82|Sn Étain 118.71|Sb Antimoine 121.76|Te Tellure 127.60|I Iode 126.90|Xe Xénon 131.29|Cs Césium 132.91|Ba Baryum 137.33|La Lanthane 138.91|Ce Cérium 140.12|Pr Praséodyme 140.91|Nd Néodyme 144.24|Pm Prométhium 145|Sm Samarium 150.36|Eu Europium 151.96|Gd Gadolinium 157.25|Tb Terbium 158.93|Dy Dysprosium 162.50|Ho Holmium 164.93|Er Erbium 167.26|Tm Thulium 168.93|Yb Ytterbium 173.05|Lu Lutécium 174.97|Hf Hafnium 178.49|Ta Tantale 180.95|W Tungstène 183.84|Re Rhénium 186.21|Os Osmium 190.23|Ir Iridium 192.22|Pt Platine 195.08|Au Or 196.97|Hg Mercure 200.59|Tl Thallium 204.38|Pb Plomb 207.2|Bi Bismuth 208.98|Po Polonium 209|At Astate 210|Rn Radon 222|Fr Francium 223|Ra Radium 226|Ac Actinium 227|Th Thorium 232.04|Pa Protactinium 231.04|U Uranium 238.03|Np Neptunium 237|Pu Plutonium 244|Am Américium 243|Cm Curium 247|Bk Berkélium 247|Cf Californium 251|Es Einsteinium 252|Fm Fermium 257|Md Mendélévium 258|No Nobélium 259|Lr Lawrencium 262|Rf Rutherfordium 267|Db Dubnium 268|Sg Seaborgium 269|Bh Bohrium 270|Hs Hassium 269|Mt Meitnérium 278|Ds Darmstadtium 281|Rg Roentgenium 282|Cn Copernicium 285|Nh Nihonium 286|Fl Flérovium 289|Mc Moscovium 290|Lv Livermorium 293|Ts Tennesse 294|Og Oganesson 294"
        .split(separator: "|").enumerated().map { i, s in
            let p = s.split(separator: " "); return Element(id: i + 1, symbol: String(p[0]), name: String(p[1]), mass: Double(p[2])!)
        }
    static let constants: [[String]] = [
        ["Vitesse de la lumière", "c", "299 792 458 m/s"], ["Constante de Planck", "h", "6,62607015·10⁻³⁴ J·s"], ["Charge élémentaire", "e", "1,602176634·10⁻¹⁹ C"],
        ["Constante de Boltzmann", "k", "1,380649·10⁻²³ J/K"], ["Nombre d'Avogadro", "Nₐ", "6,02214076·10²³ /mol"], ["Constante des gaz parfaits", "R", "8,314462618 J/(mol·K)"],
        ["Stefan-Boltzmann", "σ", "5,670374419·10⁻⁸ W/(m²·K⁴)"], ["Constante de Faraday", "F", "96 485,33212 C/mol"], ["Gravitation", "G", "6,6743·10⁻¹¹ m³/(kg·s²)"],
        ["Pesanteur normale", "g", "9,80665 m/s²"], ["Permittivité du vide", "ε₀", "8,8541878·10⁻¹² F/m"], ["Perméabilité du vide", "μ₀", "1,25663706·10⁻⁶ H/m"],
        ["Masse de l'électron", "mₑ", "9,1093837·10⁻³¹ kg"], ["Masse du proton", "mₚ", "1,67262192·10⁻²⁷ kg"], ["Atmosphère normale", "p₀", "101 325 Pa"], ["Constante solaire", "Gₛ", "1361 W/m²"],
        ["Constante de Wien", "b", "2,897771955·10⁻³ m·K"]
    ]
    static let materials: [[String]] = [
        ["Cuivre", "8 960", "390", "385", "1,7·10⁻⁸"], ["Aluminium", "2 700", "237", "897", "2,7·10⁻⁸"], ["Acier au carbone", "7 850", "50", "470", "1,5·10⁻⁷"],
        ["Inox 304", "7 900", "15", "500", "7,2·10⁻⁷"], ["Fonte", "7 200", "50", "460", "1·10⁻⁶"], ["Laiton", "8 500", "110", "380", "7·10⁻⁸"], ["Zinc", "7 140", "116", "388", "5,9·10⁻⁸"],
        ["Plomb", "11 340", "35", "129", "2,1·10⁻⁷"], ["Silicium", "2 330", "150", "700", "–"], ["Béton plein", "2 300", "2", "1 000", "–"], ["Brique pleine", "1 800", "0,8", "850", "–"],
        ["Plâtre", "900", "0,3", "1 000", "–"], ["Verre", "2 500", "1", "750", "–"], ["Bois résineux", "500", "0,13", "1 600", "–"], ["Bois feuillu", "700", "0,18", "1 600", "–"],
        ["Laine de verre", "20", "0,035", "1 030", "–"], ["Laine de roche", "50", "0,037", "1 030", "–"], ["Polystyrène expansé", "20", "0,036", "1 450", "–"],
        ["Polyuréthane", "35", "0,025", "1 400", "–"], ["Ouate de cellulose", "50", "0,040", "1 900", "–"], ["PVC", "1 400", "0,17", "900", "–"], ["PEHD", "950", "0,45", "1 900", "–"],
        ["Eau à 20 °C", "998", "0,60", "4 184", "–"], ["Glace à 0 °C", "917", "2,2", "2 100", "–"], ["Air sec à 20 °C", "1,20", "0,026", "1 005", "–"], ["Terre sèche", "1 500", "0,5", "1 000", "–"]
    ]
    static let laplace: [[String]] = [
        ["δ(t)", "1"], ["1", "1/p"], ["t", "1/p²"], ["tⁿ", "n!/pⁿ⁺¹"], ["e^(−at)", "1/(p + a)"], ["t·e^(−at)", "1/(p + a)²"], ["1 − e^(−at)", "a/(p(p + a))"], ["sin(ωt)", "ω/(p² + ω²)"],
        ["cos(ωt)", "p/(p² + ω²)"], ["e^(−at)·sin(ωt)", "ω/((p + a)² + ω²)"], ["e^(−at)·cos(ωt)", "(p + a)/((p + a)² + ω²)"], ["sh(at)", "a/(p² − a²)"], ["ch(at)", "p/(p² − a²)"],
        ["t·sin(ωt)", "2ωp/(p² + ω²)²"], ["f(t − τ)", "e^(−τp)·F(p)"], ["f′(t)", "p·F(p) − f(0)"], ["∫₀ᵗ f", "F(p)/p"], ["Valeur finale", "lim p·F(p) quand p → 0, si elle existe"]
    ]
    static let integrals: [[String]] = [
        ["xⁿ (n ≠ −1)", "xⁿ⁺¹/(n + 1)"], ["1/x", "ln|x|"], ["e^(ax)", "e^(ax)/a"], ["ln x", "x·ln x − x"], ["sin(ax)", "−cos(ax)/a"], ["cos(ax)", "sin(ax)/a"], ["tan x", "−ln|cos x|"],
        ["1/cos² x", "tan x"], ["sin² x", "x/2 − sin(2x)/4"], ["cos² x", "x/2 + sin(2x)/4"], ["1/(x² + a²)", "arctan(x/a)/a"], ["1/√(a² − x²)", "arcsin(x/a)"], ["1/√(x² + a²)", "ln(x + √(x² + a²))"],
        ["1/(x² − a²)", "ln|(x − a)/(x + a)|/(2a)"], ["x·e^(ax)", "(ax − 1)·e^(ax)/a²"], ["sh x", "ch x"], ["ch x", "sh x"], ["u′·v", "u·v − ∫u·v′"]
    ]
    static func show(_ t: String, _ head: [String], _ l: [[String]], _ note: String = "") { ToolWindow.show(t, CGSize(width: 620, height: 540)) { TableView(head: head, rows: l, note: note) } }
    private struct TableView: View {
        let head: [String], rows: [[String]], note: String
        @StateObject private var q = Box("")
        var body: some View { VStack(alignment: .leading) {
            TextField("Rechercher", text: $q.v).textFieldStyle(.roundedBorder)
            HStack { ForEach(head, id: \.self) { Text($0).font(.caption.bold()).frame(maxWidth: .infinity, alignment: .leading) } }
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(rows.filter { q.v.isEmpty || LauncherModel.fold($0.joined(separator: " ")).contains(LauncherModel.fold(q.v)) }, id: \.self) { r in
                            Button {
                                let c = r.last!; Clipboard.shared.copy(c); Toast.show("doc.on.doc", "\(c) copié", seconds: 2)
                            } label: {
                                HStack { ForEach(Array(r.enumerated()), id: \.offset) { Text($0.element).font(.bulle(size: 13)).frame(maxWidth: .infinity, alignment: .leading) } }.padding(
                                    .vertical, 6
                                ).contentShape(.rect)
                            }.buttonStyle(.plain); Divider()
                        }
                    }
                }
            Text(note.isEmpty ? "Clique une ligne pour copier." : note).font(.caption).foregroundStyle(.secondary)
        } }
    }
    static func periodic() { ToolWindow.show("Tableau périodique", CGSize(width: 900, height: 560)) { Periodic() } }
    private struct Periodic: View {
        @StateObject private var now = Box<Element?>(nil)
        var body: some View { VStack {
                HStack {
                    if let e = now.v {
                        Text("\(e.id)  \(e.symbol)  \(e.name)").font(.title2.bold()); Text("\(Fmt.n(e.mass, 6)) g/mol")
                    } else {
                        Text("Passe sur un élément, clique pour copier sa masse molaire.").foregroundStyle(.secondary)
                    }
                }.frame(height: 34)
            GeometryReader { g in let w = g.size.width / 18, h = g.size.height / 10.4
                ForEach(elements) { e in let p = e.place
                        Button {
                            Clipboard.shared.copy(Fmt.n(e.mass, 6)); Toast.show("doc.on.doc", "\(e.name) : \(Fmt.n(e.mass, 6)) g/mol", seconds: 2)
                        } label: {
                            VStack(spacing: 0) {
                                Text("\(e.id)").font(.bulle(size: 8)); Text(e.symbol).font(.bulle(size: 15, weight: .bold)); Text(Fmt.n(e.mass, 4)).font(.bulle(size: 7.5))
                            }.frame(width: w - 3, height: h - 3).background(color(p), in: .rect(cornerRadius: 5))
                        }.buttonStyle(.plain).onHover { if $0 { now.v = e } }.position(x: (CGFloat(p.col) - 0.5) * w, y: (CGFloat(p.row) - 0.5) * h - (p.row > 7 ? h * 0.6 : 0)).accessibilityLabel(
                            e.name)
                } }
        } }
        private func color(_ p: (col: Int, row: Int)) -> Color { p.row > 7 ? .purple.opacity(0.35) : p.col < 3 ? .bad.opacity(0.35) : p.col < 13 ? .blue.opacity(0.3) : p.col == 18 ? .teal.opacity(0.4) : .good.opacity(0.32) }
    }
}

// MARK: - Outils d'énergie et d'automatique

enum Bode {
    /// Coefficients du plus haut degré au plus bas : « 10 / 1 0.5 1 » pour 10/(p² + 0,5p + 1).
    static func parse(_ s: String) -> (num: [Double], den: [Double])? {
        let p = s.split(separator: "/").map { $0.split(whereSeparator: { " ;".contains($0) }).compactMap { Double(fr: String($0)) } }
        return p.count == 2 && !p[0].isEmpty && !p[1].isEmpty && p[1].contains { $0 != 0 } ? (p[0], p[1]) : nil
    }
    static func value(_ c: [Double], _ w: Double) -> (re: Double, im: Double) { c.reduce((0, 0)) { a, k in (-a.1 * w + k, a.0 * w) } }
    /// Pulsation, gain en décibels, phase en degrés sans saut.
    static func points(_ n: [Double], _ d: [Double], from: Double = 0.01, to: Double = 1000, _ count: Int = 300) -> [(w: Double, db: Double, phase: Double)] {
        var last: Double?
        return (0..<count).map { i in
            let w = from * pow(to / from, Double(i) / Double(count - 1)), a = value(n, w), b = value(d, w)
            var ph = (atan2(a.im, a.re) - atan2(b.im, b.re)) * 180 / .pi
            if let l = last { while ph - l > 180 { ph -= 360 }; while ph - l < -180 { ph += 360 } } else { while ph > 180 { ph -= 360 }; while ph <= -270 { ph += 360 } }
            last = ph; return (w, 20 * log10(max(hypot(a.re, a.im) / max(hypot(b.re, b.im), 1e-300), 1e-300)), ph)
        }
    }
    static func show() { ToolWindow.show("Diagramme de Bode", CGSize(width: 640, height: 560)) { BodeView() } }
    private struct BodeView: View {
        @StateObject private var t = Box("10 / 1 0,5 1")
        @StateObject private var a = Box(0.01)
        @StateObject private var b = Box(100.0)
        var body: some View {
            VStack(alignment: .leading) {
                HStack {
                    Text("H(p) ="); TextField("numérateur / dénominateur", text: $t.v).font(.body.monospaced()); Text("ω de"); TextField("", value: $a.v, format: .number).frame(width: 60); Text("à")
                    TextField("", value: $b.v, format: .number).frame(width: 70); Text("rad/s")
                }
                Text("Coefficients du plus haut degré au plus bas : « 10 / 1 0,5 1 » pour 10/(p² + 0,5p + 1).").font(.caption).foregroundStyle(.secondary)
                if let p = Bode.parse(t.v), a.v > 0, b.v > a.v { let l = Bode.points(p.num, p.den, from: a.v, to: b.v)
                    Text("Gain (dB)").font(.headline); Chart(Array(l.enumerated()), id: \.offset) { LineMark(x: .value("ω", $0.element.w), y: .value("dB", $0.element.db)) }.chartXScale(type: .log)
                    Text("Phase (°)").font(.headline); Chart(Array(l.enumerated()), id: \.offset) { LineMark(x: .value("ω", $0.element.w), y: .value("°", $0.element.phase)) }.chartXScale(type: .log)
                } else { Text("Fonction illisible.") ; Spacer() }
            }
        }
    }
}
enum Thermal {
    /// Perte de charge linéaire de l'eau (Darcy, Blasius au-delà de 2300, laminaire en dessous), en Pa/m.
    static func drop(m3h: Double, mm: Double) -> (pam: Double, v: Double) {
        let d = mm / 1000, v = m3h / 3600 / (.pi * d * d / 4), re = 985 * v * d / 0.0005, f = re < 2300 ? 64 / max(re, 1) : 0.3164 / pow(re, 0.25); return (f / d * 985 * v * v / 2, v)
    }
    /// Déperditions d'une pièce en watts : parois, fenêtres, plafond et renouvellement d'air.
    static func room(surface: Double, height: Double, wall: Double, uWall: Double, window: Double, uWindow: Double, uRoof: Double, air: Double, dt: Double) -> [(String, Double)] {
        [("Murs", wall * uWall * dt), ("Fenêtres", window * uWindow * dt), ("Plafond", surface * uRoof * dt), ("Air neuf", 0.34 * air * surface * height * dt)]
    }
    static func showRoom() { ToolWindow.show("Bilan thermique d'une pièce", CGSize(width: 440, height: 540)) { RoomView() } }
    static func showLoop() { ToolWindow.show("Circuit de chauffage", CGSize(width: 440, height: 400)) { LoopView() } }
    private struct Line: View {
        let t: String; @Binding var v: Double; let u: String
        var body: some View {
            HStack {
                Text(t); Spacer(); TextField("", value: $v, format: .number.locale(Locale(identifier: "fr_FR"))).frame(width: 80).multilineTextAlignment(.trailing)
                Text(u).frame(width: 78, alignment: .leading)
            }
        }
    }
    private struct RoomView: View {
        @StateObject private var v = Box([20.0, 2.5, 25, 0.36, 4, 1.4, 0.2, 0.5, 20])
        var body: some View { let r = Thermal.room(surface: v.v[0], height: v.v[1], wall: v.v[2], uWall: v.v[3], window: v.v[4], uWindow: v.v[5], uRoof: v.v[6], air: v.v[7], dt: v.v[8]), s = r.map(\.1).reduce(0, +)
            VStack(alignment: .leading, spacing: 8) {
                ForEach(
                    Array(
                        [
                            ("Surface au sol", "m²"), ("Hauteur", "m"), ("Murs extérieurs, sans fenêtres", "m²"), ("U des murs", "W/(m²·K)"), ("Fenêtres", "m²"), ("U des fenêtres", "W/(m²·K)"),
                            ("U du plafond", "W/(m²·K)"), ("Renouvellement d'air", "vol/h"), ("Écart de température", "K")
                        ].enumerated()), id: \.offset
                ) { i, x in Line(t: x.0, v: $v.v[i], u: x.1) }
                Divider(); ForEach(r, id: \.0) { x in HStack { Text(x.0); Spacer(); Text("\(Int(x.1.rounded())) W").monospacedDigit() } }
                Text("Puissance à fournir : \(Fmt.n(s, 4)) W").font(.headline); Text("Régime permanent, sans apports solaires ni ponts thermiques.").font(.caption).foregroundStyle(.secondary)
            } }
    }
    private struct LoopView: View {
        @StateObject private var v = Box([10.0, 10, 30])
        var body: some View { let q = Science.heatingFlow(watts: v.v[0] * 1000, delta: max(v.v[1], 0.1))
            VStack(alignment: .leading, spacing: 8) {
                Line(t: "Puissance", v: $v.v[0], u: "kW"); Line(t: "Écart départ et retour", v: $v.v[1], u: "K"); Line(t: "Longueur aller et retour", v: $v.v[2], u: "m"); Divider()
                Text("Débit : \(Fmt.n(q.m3h, 3)) m³/h").font(.headline)
                ForEach([10.0, 13, 16, 20, 25, 32, 40, 50, 65], id: \.self) { d in
                    let p = Thermal.drop(m3h: q.m3h, mm: d)
                    if p.v < 1.6, p.v > 0.15 {
                        HStack {
                            Text("Ø int. \(Int(d)) mm"); Spacer()
                            Text("\(Fmt.n(p.v, 2)) m/s · \(Int(p.pam)) Pa/m · \(Fmt.n(p.pam * v.v[2] / 1000, 2)) kPa").foregroundStyle(p.pam <= 150 ? .good : .primary)
                        }.monospacedDigit()
                    }
                }
                Text("En vert : 150 Pa/m ou moins, un choix courant. Tubes lisses, eau vers 55 °C, sans les coudes ni les vannes.").font(.caption).foregroundStyle(.secondary)
            } }
    }
}
/// Mesures de TP : moyenne, écart type et incertitude.
struct MeasureTable: View {
    @StateObject private var rows = Box<[[String]]>([["", ""], ["", ""], ["", ""], ["", ""]])
    @StateObject private var heads = Box(["Grandeur 1", "Grandeur 2"])
    static func show() { ToolWindow.show("Tableau de mesures", CGSize(width: 560, height: 520)) { MeasureTable() } }
    /// Moyenne, écart type expérimental, incertitude élargie (k = 2) sur la moyenne.
    static func stats(_ l: [Double]) -> (mean: Double, sd: Double, u: Double)? {
        guard !l.isEmpty else { return nil }; let n = Double(l.count), m = l.reduce(0, +) / n; guard l.count > 1 else { return (m, 0, 0) }
        let s = (l.reduce(0) { $0 + ($1 - m) * ($1 - m) } / (n - 1)).squareRoot(); return (m, s, 2 * s / n.squareRoot())
    }
    var body: some View { VStack(alignment: .leading) {
        HStack { ForEach(heads.v.indices, id: \.self) { TextField("", text: $heads.v[$0]).font(.headline) } }
            ScrollView {
                ForEach(rows.v.indices, id: \.self) { i in
                    HStack {
                        ForEach(heads.v.indices, id: \.self) { j in
                            TextField(
                                "",
                                text: Binding(
                                    get: { rows.v[safe: i]?[safe: j] ?? "" },
                                    set: { x in
                                        rows.v[i][j] = x; if i == rows.v.count - 1 { rows.v.append(heads.v.map { _ in "" }) }
                                    })
                            ).textFieldStyle(.roundedBorder)
                        }
                    }
                }
            }
            HStack(alignment: .top) {
                ForEach(heads.v.indices, id: \.self) { j in
                    VStack(alignment: .leading) {
                        if let s = Self.stats(rows.v.compactMap { Double(fr: $0[j]) }) {
                            Text("Moyenne \(Fmt.n(s.mean, 5))"); Text("Écart type \(Fmt.n(s.sd, 3))"); Text("U = \(Fmt.n(s.u, 2)) (k = 2)")
                        }
                    }.font(.callout).frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            HStack {
                Button("Colonne") {
                    heads.v.append("Grandeur \(heads.v.count + 1)"); rows.v = rows.v.map { $0 + [""] }
                }
                Button("Coller") {
                    let l = (NSPasteboard.general.string(forType: .string) ?? "").split(separator: "\n").map { $0.split(whereSeparator: { "\t;".contains($0) }).map(String.init) }
                    if let n = l.map(\.count).max(), n > 0 {
                        heads.v = (0..<n).map { heads.v[safe: $0] ?? "Grandeur \($0 + 1)" }; rows.v = l.map { r in (0..<n).map { r[safe: $0] ?? "" } } + [heads.v.map { _ in "" }]
                    }
                }
                Button("Copier pour Excel") {
                    Clipboard.shared.copy(([heads.v] + rows.v.filter { $0.contains { !$0.isEmpty } }).map { $0.joined(separator: "\t") }.joined(separator: "\n"))
                    Toast.show("doc.on.doc", "Tableau copié", seconds: 2)
                }
            }
        Text("U ne couvre que la dispersion des mesures, pas la précision de l'appareil.").font(.caption).foregroundStyle(.secondary)
    } }
}
var classCommands: [Command] {
    let s = Studies.shared
    return [
        cmd("Mes études", "graduationcap", "matieres notes moyenne credits") { StudyView.show() }, cmd("Rendus", "tray.and.arrow.up", "devoirs dates") { StudyView.show(1) },
        cmd("Temps de travail", "stopwatch", "seances heures") { StudyView.show(2) }, cmd("Articles à lire", "books.vertical", "lecture pdf") { StudyView.show(3) },
        cmd("Candidatures", "envelope", "stage alternance relance") { StudyView.show(4) },
        cmd("Bilan de ma semaine de travail", "chart.bar", "temps") { s.report() }, cmd("Mode examen", "lock", "apps autorisees concentration") { s.toggleExam() },
        cmd("Plan de révision…", "calendar", "examen chapitres") { RevisionPlan.make() }, cmd("Sauvegarder mon dossier de cours", "externaldrive", "zip") { s.backup() },
        cmd("Citer un article…", "quote.opening", "doi bibtex apa") {
            if let d = Ask.text("DOI de l'article", "Par exemple 10.1016/j.solener.2020.01.001", NSPasteboard.general.string(forType: .string).flatMap(Papers.find) ?? "") { Papers.cite(d) }
        }, cmd("Mots clés d'un PDF…", "doc.text.magnifyingglass", "resume article") { if let u = AskMore.files("Quel PDF ?", many: false).first { Papers.keywords(u) } },
     cmd("Compte rendu à partir d'un modèle…", "doc.badge.plus", "rapport word tp") { ReportTemplate.make() }, cmd("Tableau de mesures", "tablecells", "tp moyenne incertitude") { MeasureTable.show() },
        cmd("Tableau périodique", "atom", "elements chimie masse molaire") { Tables.periodic() },
        cmd("Constantes physiques", "number", "planck avogadro") { Tables.show("Constantes physiques", ["Constante", "Symbole", "Valeur"], Tables.constants) },
        cmd("Propriétés des matériaux", "cube", "conductivite densite chaleur") {
            Tables.show(
                "Matériaux", ["Matériau", "ρ (kg/m³)", "λ (W/(m·K))", "cp (J/(kg·K))", "Résistivité (Ω·m)"], Tables.materials,
                "Valeurs usuelles vers 20 °C. Prends la fiche du fabricant pour un vrai dimensionnement.")
        },
        cmd("Transformées de Laplace", "function", "automatique") { Tables.show("Transformées de Laplace", ["f(t), pour t ≥ 0", "F(p)"], Tables.laplace) },
        cmd("Intégrales usuelles", "sum", "primitives") { Tables.show("Primitives usuelles", ["Fonction", "Une primitive"], Tables.integrals, "À une constante près. Clique une ligne pour copier.") },
        cmd("Diagramme de Bode", "waveform.path.ecg.rectangle", "gain phase transfert") { Bode.show() }, cmd("Bilan thermique d'une pièce", "house", "deperditions chauffage") { Thermal.showRoom() },
        cmd("Circuit de chauffage", "drop", "debit diametre perte de charge") { Thermal.showLoop() },
        cmd("Formule en image vers LaTeX", "function", "ocr equation") {
            ScreenText.grab { i in
                ScreenText.recognize(i) { t in
                    guard !t.isEmpty else { Toast.show("function", "Rien de lisible"); return }; Clipboard.shared.copy(Latex.of(t) ?? t)
                    ToolText.show("LaTeX", (Latex.of(t) ?? t) + "\n\nLu dans l'image : \(t)\nLes fractions, racines et exposants dessinés sont souvent mal lus : vérifie le résultat.")
                }
            }
        }
    ]
    + s.courses.list.flatMap { c in [cmd("Mode cours « \(c.name) »", "play.circle", "commencer dossier note") { s.begin(c) }, cmd("Compter le temps de « \(c.name) »", "stopwatch", "matiere") { s.toggle(c.name) }] }
}
