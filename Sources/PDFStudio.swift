import AppKit
import PDFKit
import SwiftUI
import UniformTypeIdentifiers

// L'identifiant reste sur la ligne de tog(, num(… : les scripts de contrôle le cherchent là.
let pdfOptions = OptGroup(name: "PDF", symbol: "doc.richtext", list: [
    pick("pdf.numberPlace", "Place du numéro de page", "Utilisé par « Numéroter les pages » dans l'atelier PDF.",
         ["En bas au centre", "En bas à droite", "En bas à gauche"]),
    tog("pdf.skipFirst", "Ne pas numéroter la première page", "Pratique avec une page de garde. Elle compte quand même dans le total."),
    num("pdf.dpi", "Finesse de lecture des pages scannées", "Plus haut : petits caractères mieux lus, lecture plus lente.", 300, 150...400, 50, "ppp"),
    tog("pdf.comma", "Tableaux : points décimaux en virgules", "1,234.5 devient 1 234,5 et 1,100 devient 1 100. Pour un PDF en anglais ouvert dans Excel en français."),
    field("pdf.city", "Ville de la mention « Fait à »", "Vide : la ville de la météo de Bulle. Sans ville, la mention ne donne que la date.", "", "Ville"),
    num("pdf.signWidth", "Largeur de la signature posée", "Tu peux la changer sur chaque page.", 50, 15...120, 5, "mm"),
    tog("pdf.flat", "Figer aussi les champs de la page signée",
        "Les champs remplis et les notes de cette page deviennent du dessin. Les liens restent.", true),
    tog("pdf.signLock", "Touch ID avant d'utiliser ma signature", "Bulle vérifie que c'est toi avant de la montrer ou de la poser.",
        then: { SignatureBook.lockChanged() }),
])

var pdfCommands: [Command] {
    [
        cmd("Atelier PDF", "doc.richtext", "pages reordonner tourner supprimer extraire numeroter organiser") { PDFStudio.show() },
        cmd("Rendre un PDF scanné cherchable", "text.viewfinder", "ocr texte lire scan reconnaissance") { PDFStudio.show(tab: .text) },
        cmd("Signer un PDF", "signature", "signature fait a mention contrat") { PDFStudio.show(tab: .sign) },
        cmd("Extraire les images ou un tableau d'un PDF", "tablecells", "csv excel figures photos") { PDFStudio.show(tab: .take) },
        cmd("Ma signature", "scribble.variable", "tracer importer photo enregistrer pdf") { SignatureView.show() },
        cmd("Retirer les données cachées", "eraser.line.dashed", "metadonnees exif gps position auteur photo pdf vie privee") {
            HiddenDataView.show()
        }
    ]
}

/// Ce que ce chantier ajoute au menu des fichiers (dock, dossiers, étagère, recherche).
func pdfMenu(_ m: Pop, _ l: [URL], _ done: @escaping () -> Void) {
    if l.count == 1, let u = l.first, UTType(filenameExtension: u.pathExtension)?.conforms(to: .pdf) == true {
        m.sub("Atelier PDF") { s in
            s.add("Organiser les pages…", symbol: "square.grid.2x2") { PDFStudio.show(u) }
            s.add("Rendre cherchable…", symbol: "text.viewfinder") { PDFStudio.show(u, tab: .text) }
            s.add("Signer…", symbol: "signature") { PDFStudio.show(u, tab: .sign) }
            s.add("Extraire images et tableaux…", symbol: "tablecells") { PDFStudio.show(u, tab: .take) }
        }
    }
    if !l.isEmpty, l.allSatisfy(HiddenData.handles) { m.add("Retirer les données cachées", symbol: "eraser.line.dashed") { HiddenData.run(l, done) } }
}

/// L'atelier ouvert. Tout se prépare en mémoire ; le fichier de départ ne change jamais.
final class PDFStudio: ObservableObject {
    enum Tab: Int, CaseIterable { case pages, text, sign, take }
    /// Ce qu'il faut pour rouvrir un travail fermé sans l'avoir enregistré.
    struct Draft { var url: URL; var password: String; var pages: [PDFItem]; var number: Bool }

    @Published var tab = Tab.pages
    @Published private(set) var url: URL?
    @Published private(set) var trouble: String?
    @Published private(set) var locked = false
    @Published private(set) var opening = false
    @Published var pages: [PDFItem] = [] { didSet { if pages != oldValue { saved = false } } }
    @Published var number = false { didSet { if number != oldValue { saved = false } } }
    @Published var chosen = Set<UUID>()
    /// Page montrée en grand dans « Signer » et « Extraire ».
    @Published var at = 0
    /// Travail en cours : son nom et son avancement de 0 à 1.
    @Published private(set) var busy: (name: String, part: Double)?
    @Published private(set) var past: [[PDFItem]] = []
    private(set) var saved = true
    private(set) var password = ""
    private(set) var thumbs: PDFThumbs?
    /// Copie instantanée du fichier : il peut changer ou disparaître pendant le travail sans rien casser ici.
    private(set) var work: URL?
    private var first: [PDFItem] = [], flag = StopFlag(), closed = false, turnID = 0
    /// Travail fermé pendant l'écriture de sa copie : rendu si elle échoue.
    private var writing = false, leaving: Draft?
    private(set) static weak var current: PDFStudio?

    // MARK: Ouvrir et fermer

    static func show(_ u: URL? = nil, tab: Tab = .pages, draft: Draft? = nil) {
        let s = PDFStudio()
        s.tab = tab
        if let u = draft?.url ?? u { s.open(u, draft?.password ?? "", draft) }
        ToolWindow.show("Atelier PDF", CGSize(width: 900, height: 660), onClose: { s.close() }) { PDFStudioView(s: s) }
        current = s
    }

    func open(_ u: URL, _ password: String = "", _ draft: Draft? = nil) {
        turnID += 1
        let id = turnID
        opening = true
        trouble = nil
        DispatchQueue.global(qos: .userInitiated).async {
            let copy = Scratch.url(.studio, ".pdf")
            let r = Result { () -> Int in
                guard (try? FileManager.default.copyItem(at: u, to: copy)) != nil else {
                    throw PDFTrouble(tr("Ce fichier est introuvable ou illisible."))
                }
                return try PDFPages.open(copy, password).pageCount
            }
            DispatchQueue.main.async {
                guard !self.closed, id == self.turnID else { try? FileManager.default.removeItem(at: copy); return }
                self.leave()
                self.forget()
                self.opening = false
                self.url = u
                switch r {
                case .success(let n):
                    self.work = copy
                    self.password = password
                    self.thumbs = PDFThumbs(copy, password)
                    self.first = (0..<n).map { PDFItem(source: $0) }
                    self.pages = draft?.pages.filter { $0.source < n } ?? self.first
                    self.number = draft?.number ?? false
                    self.saved = draft == nil
                case .failure(let e):
                    try? FileManager.default.removeItem(at: copy)
                    self.locked = (e as? PDFTrouble)?.locked ?? false
                    self.trouble = PDFTrouble.text(e)
                }
            }
        }
    }
    private func forget() {
        // Un travail en cours lit encore ce fichier : il l'effacera lui-même en finissant.
        if let work, busy == nil { try? FileManager.default.removeItem(at: work) }
        (work, thumbs, trouble, locked, password, at) = (nil, nil, nil, false, "", 0)
        (pages, first, past, chosen, number) = ([], [], [], [], false)
        saved = true
    }
    func close() {
        guard !closed else { return }
        closed = true
        if !writing { flag.raise() }
        leave()
        forget()
    }
    /// Rien ne se perd en silence : un travail non enregistré peut se rouvrir.
    private func leave() {
        guard !saved, let url, !pages.isEmpty else { return }
        let d = Draft(url: url, password: password, pages: pages, number: number)
        if writing { leaving = d } else { Self.offer(d, trWith("Tes changements dans « {1} » ne sont pas enregistrés", url.lastPathComponent)) }
    }
    private static func offer(_ d: Draft, _ say: String) {
        Toast.show("doc.badge.clock", say, seconds: 12, button: "Rouvrir") { PDFStudio.show(draft: d) }
    }

    // MARK: Changer les pages

    /// `quiet` : suite d'un même geste, qui ne s'annule qu'en une fois.
    private func change(quiet: Bool = false, _ f: (inout [PDFItem]) -> Void) {
        var l = pages
        f(&l)
        guard l != pages else { return }
        if !quiet { past = past.suffix(49) + [pages] }
        pages = l
        at = min(at, max(0, l.count - 1))
        chosen.formIntersection(l.map(\.id))
    }
    func undo() {
        guard let l = past.popLast() else { return }
        pages = l
        at = min(at, max(0, l.count - 1))
        chosen.formIntersection(l.map(\.id))
    }
    /// Les pages choisies, ou toutes si aucune ne l'est.
    func turn(_ quarter: Int) {
        change { l in for i in l.indices where chosen.isEmpty || chosen.contains(l[i].id) { l[i].turn = PDFPages.turned(l[i].turn + quarter) } }
    }
    func remove() {
        guard chosen.count < pages.count else { Toast.show("exclamationmark.triangle", "Il faut garder au moins une page.", seconds: 3); return }
        change { $0.removeAll { chosen.contains($0.id) } }
    }
    /// Avance ou recule le groupe choisi d'une place.
    func shift(_ step: Int) {
        change { l in
            let order = step < 0 ? Array(l.indices) : l.indices.reversed()
            for i in order where chosen.contains(l[i].id) { let j = i + step; if l.indices.contains(j), !chosen.contains(l[j].id) { l.swapAt(i, j) } }
        }
    }
    /// Pose les pages glissées devant celle-ci, ou à la fin.
    func drop(_ id: UUID, before target: UUID?) {
        guard id != target else { return }
        change { l in
            let group = chosen.contains(id) ? chosen : [id]
            guard target.map({ !group.contains($0) }) ?? true else { return }
            let moved = l.filter { group.contains($0.id) }
            l.removeAll { group.contains($0.id) }
            l.insert(contentsOf: moved, at: target.flatMap { t in l.firstIndex { $0.id == t } } ?? l.count)
        }
    }
    func choose(_ id: UUID, _ f: NSEvent.ModifierFlags) {
        if f.contains(.shift), let a = pages.firstIndex(where: { chosen.contains($0.id) }), let b = pages.firstIndex(where: { $0.id == id }) {
            chosen.formUnion(pages[min(a, b)...max(a, b)].map(\.id))
        } else if f.contains(.command) {
            if chosen.remove(id) == nil { chosen.insert(id) }
        } else {
            chosen = chosen == [id] ? [] : [id]
        }
    }
    /// Change les signatures de la page montrée.
    func mark(quiet: Bool = false, _ f: (inout [PDFMark]) -> Void) { change(quiet: quiet) { l in if l.indices.contains(at) { f(&l[at].marks) } } }

    // MARK: Travaux longs, hors du fil principal

    /// Lance un travail. Il reçoit la copie de travail, le mot de passe et une fonction qui note l'avancement et rend faux pour arrêter.
    /// `file` : une copie s'écrit ; fermer la fenêtre ne l'arrête pas, seul « Arrêter » le fait.
    /// Un travail arrêté lance PDFStop et ne laisse aucun fichier. S'il réussit, `made` dit qu'un fichier existe : on l'annonce toujours.
    private func run<T>(
        _ name: String, file: Bool = false, made: @escaping (T) -> Bool = { _ in false },
        _ job: @escaping (URL, String, @escaping (Double) -> Bool) throws -> T, _ then: @escaping (T) -> Void
    ) {
        guard busy == nil, let work else { return }
        let password = password, flag = StopFlag()
        self.flag = flag
        writing = file
        busy = (name, 0)
        DispatchQueue.global(qos: .userInitiated).async {
            var told = 0.0
            let r = Result {
                try job(work, password) { p in
                    if p - told > 0.004 { told = p; DispatchQueue.main.async { if self.busy != nil { self.busy?.part = p } } }
                    return !flag.up
                }
            }
            DispatchQueue.main.async {
                self.busy = nil
                self.writing = false
                if self.work != work { try? FileManager.default.removeItem(at: work) }
                switch r {
                case .success(let v): if made(v) || !flag.up && !self.closed { then(v) }
                case .failure(is PDFStop):
                    if let d = self.leaving {
                        Self.offer(d, trWith("Tes changements dans « {1} » ne sont pas enregistrés", d.url.lastPathComponent))
                    } else if !self.closed {
                        Toast.show("stop.circle", "Arrêté, aucun fichier écrit", seconds: 4)
                    }
                case .failure(let e):
                    if let d = self.leaving { Self.offer(d, PDFTrouble.text(e)) } else { Toast.show("xmark.octagon", PDFTrouble.text(e), seconds: 7) }
                }
                self.leaving = nil
            }
        }
    }
    /// Écrire un gros PDF ne s'interrompt pas : le travail s'arrête avant de poser le fichier, et l'écran le dit en attendant.
    func cancel() {
        flag.raise()
        busy?.name = tr("Arrêt en cours…")
    }

    private func target(_ word: String, _ to: URL?) -> URL {
        if let to { return to }
        let u = url ?? FileManager.default.homeDirectoryForCurrentUser.appending(path: "Downloads/PDF.pdf")
        return FileOps.free(u.deletingLastPathComponent(), u.deletingPathExtension().lastPathComponent + " " + tr(word) + ".pdf")
    }
    static func told(_ u: URL, _ say: String) {
        Toast.show("checkmark", trWith(say, u.lastPathComponent), seconds: 7, button: "Montrer") {
            NSWorkspace.shared.activateFileViewerSelecting([u])
        }
    }

    /// Écrit une copie avec tous les changements, à côté de l'original ou là où on a dit.
    func save(_ word: String = "modifié", to: URL? = nil) {
        let w = PDFWork(pages: pages, number: number, flat: opt("pdf.flat")), to = target(word, to), was = (pages, number)
        run(
            tr("Écriture de la copie…"), file: true, made: { true },
            { u, p, step in try PDFPages.save(PDFPages.build(u, p, w), to: to, go: { step(0) }) }
        ) {
            if self.pages == was.0, self.number == was.1 { self.saved = true }
            Self.told(to, "Copie enregistrée : {1}")
        }
    }
    func saveAs() {
        if let u = AskMore.save((url?.deletingPathExtension().lastPathComponent ?? "PDF") + " " + tr("modifié") + ".pdf") { save(to: u) }
    }

    /// Écrit les pages demandées dans un nouveau PDF. Les numéros sont ceux affichés dans la grille.
    func extract(_ s: String) {
        do {
            let l = try PDFPages.ranges(s, count: pages.count), w = PDFWork(pages: l.map { pages[$0] }, number: number, flat: opt("pdf.flat")),
                to = target("extrait", nil)
            run(
                tr("Écriture de la copie…"), file: true, made: { true },
                { u, p, step in try PDFPages.save(PDFPages.build(u, p, w), to: to, go: { step(0) }) }
            ) {
                Self.told(to, "Pages extraites : {1}")
            }
        } catch { Toast.show("exclamationmark.triangle", PDFTrouble.text(error), seconds: 6) }
    }

    /// Lit les pages sans texte, puis écrit une copie où l'on peut chercher et sélectionner.
    func scan() {
        let l = pages, number = number, flat = opt("pdf.flat"), to = target("cherchable", nil)
        run(
            tr("Lecture des pages…"), made: { $0.0 > 0 },
            { u, p, step -> (Int, Int) in
                let d = try PDFPages.open(u, p)
                guard d.allowsDocumentChanges else { throw PDFTrouble(tr("L'auteur de ce PDF interdit de le modifier.")) }
                var words: [Int: PDFScan.Page] = [:], seen = 0
                for (i, x) in l.enumerated() {
                    guard step(Double(i) / Double(l.count)) else { throw PDFStop() }
                    autoreleasepool {
                        guard let page = d.page(at: x.source), PDFScan.needed(page) else { return }
                        seen += 1
                        let r = PDFScan.read(page, turn: x.turn)
                        if !r.words.isEmpty { words[x.source] = r }
                    }
                }
                guard step(1) else { throw PDFStop() }
                if !words.isEmpty {
                    try PDFPages.save(PDFPages.build(u, p, PDFWork(pages: l, number: number, words: words, flat: flat)), to: to, go: { step(1) })
                }
                return (words.count, seen)
            }
        ) { read, seen in
            if read > 0, self.pages == l, self.number == number { self.saved = true }
            if read > 0 {
                Self.told(to, "PDF cherchable : {1}")
            } else {
                Toast.show("text.viewfinder", seen == 0 ? "Toutes les pages ont déjà du texte" : "Aucun texte reconnu sur ces pages", seconds: 5)
            }
        }
    }

    func images() {
        let u = url ?? URL(fileURLWithPath: "/"),
            dir = FileOps.free(u.deletingLastPathComponent(), trWith("Images de {1}", u.deletingPathExtension().lastPathComponent))
        run(
            tr("Recherche des images…"), made: { !$0.files.isEmpty },
            { u, p, step -> PDFFigures.Result in
                let d = try PDFPages.open(u, p), n = Double(d.pageCount)
                let r = try PDFFigures.extract(d, to: dir) { step(Double($0) / n) }
                // Un dossier à moitié rempli passerait pour complet.
                guard step(1) else { try? FileManager.default.removeItem(at: dir); throw PDFStop() }
                if r.files.isEmpty { try? FileManager.default.removeItem(at: dir) }
                return r
            }
        ) { r in
            guard let f = r.files.first else {
                Toast.show(
                    "photo",
                    r.unknown > 0 ? trWith("{1} images dans un format que Bulle ne sait pas lire", r.unknown) : tr("Aucune image dans ce PDF"),
                    seconds: 5)
                return
            }
            let more = r.unknown > 0 ? " " + trWith("({1} illisibles laissées de côté)", r.unknown) : ""
            let say =
                r.files.count == 1
                ? trWith("1 image dans « {1} »", dir.lastPathComponent) : trWith("{1} images dans « {2} »", r.files.count, dir.lastPathComponent)
            Toast.show("photo.on.rectangle", say + more, seconds: 7, button: "Montrer") { NSWorkspace.shared.activateFileViewerSelecting([f]) }
        }
    }

    /// Tableau de la page montrée, dans la zone entourée s'il y en a une.
    func table(_ zone: CGRect?, _ then: @escaping ([[String]]) -> Void) {
        guard let x = pages[safe: at] else { return }
        run(
            tr("Lecture du tableau…"),
            { u, p, _ -> [[String]] in
                let d = try PDFPages.open(u, p)
                guard d.allowsCopying else { throw PDFTrouble(tr("L'auteur de ce PDF interdit d'en copier le contenu.")) }
                guard let page = d.page(at: x.source) else { return [] }
                var l = PDFTable.words(page, turn: x.turn)
                if l.isEmpty { l = PDFScan.read(page, turn: x.turn).words }
                if let zone { l = l.filter { zone.contains(CGPoint(x: $0.rect.midX, y: $0.rect.midY)) } }
                return PDFTable.grid(l, whole: zone != nil)
            }
        ) { g in
            if g.isEmpty {
                Toast.show(
                    "tablecells",
                    zone == nil ? "Aucun tableau trouvé sur cette page. Entoure-le à la souris pour aider Bulle." : "Aucun texte dans cette zone",
                    seconds: 6)
            }
            then(g)
        }
    }
}

/// Miniatures dessinées à la demande, une à la fois. La mémoire est bornée, même pour un PDF de 500 pages.
final class PDFThumbs {
    /// Une page dessinée, avec ses mesures en points et sa rotation.
    final class Shot {
        let image: CGImage, media: CGRect, crop: CGRect, rotation: Int
        init(_ i: CGImage, _ media: CGRect, _ crop: CGRect, _ rotation: Int) {
            image = i; self.media = media; self.crop = crop; self.rotation = rotation
        }
        var size: CGSize { PDFPages.size(crop, rotation) }
    }
    private let queue = DispatchQueue(label: "bulle.pdf.miniatures", qos: .userInitiated), cache = NSCache<NSString, Shot>()
    private let url: URL, password: String
    private var d: PDFDocument?, drawn = 0
    private var watch: Any?
    init(_ u: URL, _ p: String) {
        url = u
        password = p
        cache.totalCostLimit = 48 << 20
        watch = NotificationCenter.default.addObserver(forName: Pressure.tight, object: nil, queue: nil) { [weak self] _ in
            self?.cache.removeAllObjects()
            self?.queue.async { [weak self] in self?.d = nil }
        }
    }
    deinit { if let watch { NotificationCenter.default.removeObserver(watch) } }

    /// `side` : le plus grand côté, en points de l'image. `wanted` est relu juste avant de dessiner.
    func get(_ page: Int, turn: Int = 0, side: CGFloat, wanted: @escaping () -> Bool = { true }, _ then: @escaping (Shot?) -> Void) {
        let key = "\(page) \(turn) \(Int(side))" as NSString
        if let i = cache.object(forKey: key) { then(i); return }
        queue.async { [weak self] in
            guard let self, wanted() else { return }
            let i = autoreleasepool { () -> Shot? in
                // PDFKit garde en mémoire ce qu'il a lu : on repart d'un document neuf de temps en temps.
                if self.d == nil || self.drawn > 60 { self.d = try? PDFPages.open(self.url, self.password); self.drawn = 0 }
                self.drawn += 1
                guard let p = self.d?.page(at: page), let i = PDFPages.picture(p, turn: turn, side: side) else { return nil }
                let (media, crop) = PDFPages.boxes(p)
                return Shot(i, media, crop, PDFPages.turned(p.rotation + turn))
            }
            if let i { self.cache.setObject(i, forKey: key, cost: i.image.bytesPerRow * i.image.height) }
            DispatchQueue.main.async { then(i) }
        }
    }
}
