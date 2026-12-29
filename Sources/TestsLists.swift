#if DEBUG
import AppKit

/// Listes réelles : montants, puissances, noms, milliers, copies d'Excel et de PDF, fichiers CSV.
/// Les sommes attendues sont calculées avec Python (fractions), jamais relevées dans la réponse de Bulle.
enum TestsLists {
    static func logic() { sums(); grids(); warnings(); conversions() }

    /// Le vrai chemin de la fenêtre : ce qu'elle affiche pour ce texte.
    static func open(_ s: String) -> SelectionWork {
        let w = SelectionWork(s, app: "") { _ in }
        w.analyse(.stats)
        let end = Date().addingTimeInterval(10)
        while w.busy, Date() < end { RunLoop.main.run(until: Date().addingTimeInterval(0.002)) }
        return w
    }

    private static func sums() {
        let nb = "\u{a0}", thin = "\u{202f}", pdf = "\u{2009}"
        // Texte, combien de nombres, somme.
        let l: [(String, Int, Double)] = [
            ("12,5 €\n13,5 €\n9,9 €", 3, 35.9), ("1,5 kW\n2,3 kW\n0,8 kW", 3, 4.6), ("Loyer 850,00\nEau 32,50\nGaz 41,20", 3, 923.7),
            ("Pompe : 1,5 kW\nLampe : 0,1 kW", 2, 1.6), ("1\(nb)234,56\n2\(nb)345,67", 2, 3580.23), ("1\(thin)234,56\n2\(thin)345,67", 2, 3580.23),
            ("1\(pdf)234,56\n2\(pdf)345,67", 2, 3580.23), ("1 234,56\n2 345,67", 2, 3580.23), ("2 000\n3 000\n4 000", 3, 9000),
            ("312 500\n189 900\n245 700", 3, 748_100), ("850\n1 250\n12 300", 3, 14_400), ("1 234 567\n2 345 678", 2, 3_580_245),
            ("1 200,5 kWh\n980 kWh\n2 050 kWh", 3, 4230.5), ("12\(nb)500,00\(nb)€\n-1\(nb)200,50\(nb)€\n300,00\(nb)€", 3, 11_599.5),
            ("Total : 1 234 567 €\nAcompte : 200 000 €", 2, 1_434_567), ("Paris 2 145 906\nLyon 522 250\nMarseille 870 731", 3, 3_538_887),
            ("Loyer 1 250,00 1 300,00\nEau 32,50 33,10", 4, 2615.6), ("Vis inox 3 1 250,00 3 750,00", 3, 5003), ("Pompe 2 1 250 €", 2, 1252),
            ("1,234.56\n5,678.90", 2, 6913.46), ("Rent $1,250.00\nCar $12,300.00", 2, 13_550), ("1,000,000\n2,500,000", 2, 3_500_000),
            ("1'234.50\n2'345.60", 2, 3580.1), ("12,5 %\n13,5 %", 2, 26), ("Dupont 12\nMartin 15,5\nLéa 9", 3, 36.5),
            ("La production est de 1 234 567 kWh, puis de 987 654 kWh.", 2, 2_222_221), ("67 123 456 habitants, 2 145 906 à Paris", 2, 69_269_362),
            // Des nombres séparés par des espaces restent des nombres.
            ("10 200 300", 3, 510), ("10 200 300 et 400", 4, 910), ("100 200 300\n400 500 600", 6, 2100), ("1 2 3\n4 5 6", 6, 21), ("9,8 10 100,5", 3, 120.3),
            ("A 10 200\nB 20 98\nC 30 450", 6, 808), ("10 20 300", 3, 330), ("1 2\n3 400", 4, 406),
            ("1 000 000,00\n250 000,00", 2, 1_250_000), ("1 050,00\n2 060,50", 2, 3110.5), ("0,5\n1 000\n12 000,25", 3, 13_000.75),
            // Dates, heures, téléphones et noms de lignes ne comptent pas.
            ("Janvier 2025 : 1 254 kWh\nFévrier 2025 : 987 kWh", 2, 2241), ("Moteur 1 : 1 500 W\nMoteur 2 : 750 W\nMoteur 3 : 2 200 W", 3, 4450),
            ("De 15 h 30 à 17 h 00 : 2 000 € et 12 €", 2, 2012), ("Le 12 mars 2025, 40 €\nLe 3 avril 2025, 12,50 €", 2, 52.5), ("12 h\n6 h", 2, 18),
            ("Tél 06 92 12 34 56, facture 2 450,90 € du 12/03/2026, reste 10 €", 2, 2460.9), ("12:30 15,2\n12:45 15,8", 2, 31)
        ]
        for (s, n, sum) in l {
            let w = open(s), name = s.replacingOccurrences(of: "\n", with: " / ").prefix(44)
            Tests.same(w.stats?.count, n, "nombres dans « \(name) »"); Tests.near(w.stats?.sum, sum, 1e-6, "somme de « \(name) »")
        }
    }

    private static func grids() {
        // Texte, cases attendues (nil : pas un tableau), somme.
        let l: [(String, [[String]]?, Double)] = [
            ("A\t1 234,56\nB\t2 345,67", [["A", "1 234,56"], ["B", "2 345,67"]], 3580.23),
            ("Mois\tVentes\nJanvier\t1 234 567\nFévrier\t987 654", [["Mois", "Ventes"], ["Janvier", "1 234 567"], ["Février", "987 654"]], 2_222_221),
            ("Poste\t2024\t2025\nLoyer\t850\t870", [["Poste", "2024", "2025"], ["Loyer", "850", "870"]], 1720),
            ("Nom\tMontant\nPose\t12 500,00 €\nRemise\t- 1 200,50 €\nAvoir\t(300,00 €)", nil, 10_999.5),
            // La première ligne porte un nombre : ce n'est pas un en-tête, même si une autre case n'en est pas un.
            ("-\t12\n3\t10\n4\t11", nil, 40), ("n.d.\t12\n3\t10\n4\t11", nil, 40), ("NaN;12\n3;10\n4;11", nil, 40), ("12 kg\t100\n5\t200", nil, 317),
            ("12 kg\tn.d.\n5\t200", nil, 217), ("+5\tn.d.\n3\t10", nil, 18), ("≈ 12\tn.d.\n3\t10", nil, 25),
            ("Écart\tMasse\nA\t- 12 kg\nB\t3 kg", nil, -9), ("Site\tMesure 1\nA\t10\nB\t20", nil, 30), ("-\t2024\t2025\nLoyer\t850\t870", nil, 1720),
            ("1 234,56 2 345,67\n3 456,78 4 567,89", [["1 234,56", "2 345,67"], ["3 456,78", "4 567,89"]], 11_604.9),
            ("2024 1 234\n2025 1 345", [["2024", "1 234"], ["2025", "1 345"]], 6628),
            ("Mois;Énergie;Coût\nJanvier;1 250,5;312,60\nFévrier;980;245", nil, 2788.1), ("0;12,5\n1;12,6", [["0", "12,5"], ["1", "12,6"]], 26.1),
            (
                "Libellé;Débit;Crédit\nLoyer;-850,00;\nSalaire;;1 950,40\nCourses;-1 234,5;",
                [["Libellé", "Débit", "Crédit"], ["Loyer", "-850,00", ""], ["Salaire", "", "1 950,40"], ["Courses", "-1 234,5", ""]], -134.1
            ), ("Pompe,1 250,50\nLampe,60,00", [["Pompe", "1 250,50"], ["Lampe", "60,00"]], 1310.5),
            ("id,valeur\n1,\"1 250,5\"\n2,\"980,2\"", [["id", "valeur"], ["1", "1 250,5"], ["2", "980,2"]], 2233.7),
            // Virgules : celles des nombres et celles des colonnes.
            ("Nom,Prix\nPomme,1,20\nPoire,2,35", [["Nom", "Prix"], ["Pomme", "1,20"], ["Poire", "2,35"]], 3.55),
            ("Date,Temp\n2026-01-01,12.5\n2026-01-02,13.1", [["Date", "Temp"], ["2026-01-01", "12.5"], ["2026-01-02", "13.1"]], 25.6),
            ("2026-01-01,12\n2026-01-02,13", [["2026-01-01", "12"], ["2026-01-02", "13"]], 25), ("10.5,20.3\n11.2,21.4", nil, 63.4),
            ("1,2,3\n4,5,6", [["1", "2", "3"], ["4", "5", "6"]], 21), ("a,1,2\nb,3,4", [["a", "1", "2"], ["b", "3", "4"]], 10),
            ("x,y\n1,2\n3,4", [["x", "y"], ["1", "2"], ["3", "4"]], 10), ("1, 2\n3, 4", [["1", "2"], ["3", "4"]], 10),
            ("1,5, 2,5\n3,5, 4,5", [["1,5", "2,5"], ["3,5", "4,5"]], 12),
            ("Pompe : 1,5 kW, 230 V\nLampe : 0,1 kW, 230 V", [["Pompe : 1,5 kW", "230 V"], ["Lampe : 0,1 kW", "230 V"]], 461.6),
            ("\"Nom, prénom\",\"1,5\"\n\"Martin, Léa\",\"2,5\"", [["Nom, prénom", "1,5"], ["Martin, Léa", "2,5"]], 4)
        ]
        for (s, r, sum) in l {
            let w = open(s), name = s.replacingOccurrences(of: "\n", with: " / ").prefix(44)
            if let r { Tests.same(w.grid?.rows, r, "cases de « \(name) »") } else { Tests.same(w.grid == nil, false, "tableau : « \(name) »") }
            Tests.near(w.stats?.sum, sum, 1e-6, "somme du tableau « \(name) »")
        }
        for s in [
            "12,5 €\n13,5 €", "1,5 kW\n2,3 kW", "Loyer 850,00\nEau 32,50", "1\u{a0}234,56\n2\u{a0}345,67", "2 000\n3 000", "1,234.56\n5,678.90", "850\n1 250"
        ] {
            Tests.same(TextGrid.parse(s) == nil, true, "une liste, pas un tableau : " + s.replacingOccurrences(of: "\n", with: " / "))
        }
        let w = open("Poste\t2024\t2025\nLoyer\t850\t870\nEau\t30\t35")
        w.column = 1
        Tests.same(w.stats?.sum, 880, "l'année en tête de colonne n'est pas additionnée")
    }

    /// Ce que la fenêtre doit dire avant qu'on croie la somme.
    private static func warnings() {
        Tests.same(open("312 500\n189 900").doubts, ["« 312 500 » est lu comme un seul nombre."], "lecture douteuse annoncée")
        Tests.same(open("2 000\n3 000").doubts, [], "« 2 000 » est sans ambiguïté"); Tests.same(open("12,5 €\n1 250 €").doubts, [], "un montant aussi")
        Tests.same(
            open("Pompe 1,5 kW\nLampe 60 W").doubts, ["Unités différentes (kW, W) : rien n'est converti avant l'addition."], "unités mélangées annoncées")
    }

    private static func conversions() {
        func act(_ a: TextAct, _ s: String, _ r: String?, _ n: String) { Tests.same(a.run(s), r, a.name + " : " + n) }
        for s in ["12,5 €\n13,5 €\n9,9 €", "1,5 kW\n2,3 kW", "Loyer 850,00\nEau 32,50", "Loyer, charges 850,00\nEau, gaz 32,50"] {
            act(.comma, s, nil, "rien ne change dans « \(s.prefix(14)) »")
            if !s.contains(", ") { act(.markdown, s, nil, "« \(s.prefix(14)) » n'est pas un tableau") }
        }
        act(.point, "12,5 €\n1 234,5 €", "12.5 €\n1234.5 €", "milliers retirés"); act(.comma, "12.5 €\n1 234.5 €", "12,5 €\n1 234,5 €", "milliers gardés")
        act(.point, "A\t1 234,56\nB\t2,5", "A\t1234.56\nB\t2.5", "dans des cases"); act(.comma, "a,b\n1.5,2.5", "a;b\n1,5;2,5", "vrai CSV")
        act(
            .markdown, "Nom,Prix\nPomme,1,20\nPoire,12,35", "| Nom   |  Prix |\n| ----- | ----: |\n| Pomme |  1,20 |\n| Poire | 12,35 |", "décimales entières")
        act(.point, "x,y\n1,2\n3,4", nil, "un CSV d'entiers ne change pas")
        act(.point, "Pompe,1 250,50\nLampe,60,00", "Pompe,1250.50\nLampe,60.00", "les décimales d'un CSV, pas ses séparateurs")
        act(.point, "Pompe : 1,5 kW, 230 V\nLampe : 0,1 kW, 230 V", "Pompe : 1.5 kW, 230 V\nLampe : 0.1 kW, 230 V", "la phrase garde ses espaces")
        act(.transpose, "a, 1,5\nb, 2,5", "a,b\n\"1,5\",\"2,5\"", "décimales entre guillemets")
    }
}

/// Anonymisation : les écritures qui passaient au travers. Les numéros sont faux, leur clé de contrôle est calculée avec Python.
enum TestsMask {
    static func logic() {
        func only(_ t: String, _ r: String, _ n: String) { Tests.same(TextMask.apply(t, TextMask.find(t, names: false)), r, "anonymisation : " + n) }
        let gaps = [(" ", "espaces"), ("\u{a0}", "espaces insécables"), ("\u{202f}", "espaces fines"), ("-", "tirets"), (".", "points"), ("", "rien")]
        for (gap, name) in gaps {
            for iban in [["FR76", "3000", "6000", "0112", "3456", "7890", "189"], ["fr76", "3000", "6000", "0112", "3456", "7890", "189"]] {
                only("IBAN " + iban.joined(separator: gap) + " merci", "IBAN [NUMÉRO] merci", "\(iban[0]) avec \(name)")
            }
            only("Carte " + ["4970", "1012", "3456", "7893"].joined(separator: gap) + ", fin 12/27", "Carte [NUMÉRO], fin 12/27", "carte avec \(name)")
            only("Sécu " + ["1", "85", "05", "78", "006", "084", "36"].joined(separator: gap), "Sécu [NUMÉRO]", "sécurité sociale avec \(name)")
        }
        only("be68 5390 0754 7034 et gb29 nwbk 6016 1331 9268 19", "[NUMÉRO] et [NUMÉRO]", "autres pays, en minuscules")
        only("fr77 3000 6000 0112 3456 7890 189".replacingOccurrences(of: " ", with: ""), "fr7730006000011234567890189", "clé fausse, en minuscules : gardé")
        only("4970 1012 3456 7893 12/27 123", "[NUMÉRO] 12/27 123", "carte suivie de sa date")
        only("CB 12 4970 1012 3456 7893", "CB 12 [NUMÉRO]", "carte après un nombre")
        only("3782 822463 10005", "[NUMÉRO]", "American Express")
        only("06/12/34/56/78 et 06\u{a0}12\u{a0}34\u{a0}56\u{a0}78", "[TÉL] et [TÉL]", "téléphones")
        for t in ["01/02/2026 10:30", "01-02-2026 10:30", "01.02.2026 10:30"] { only(t, t, "une date n'est pas un téléphone : " + t) }
        only("ip:2001:db8::1", "ip:[IP]", "IPv6 après une étiquette"); only("addr:fe80::1c2b:3dff:fe4e:5f60 dev", "addr:[IP] dev", "IPv6 après « addr: »")
        only("eth0:fe80::1%en0 et [::1]:80", "eth0:[IP] et [[IP]]:80", "IPv6 avec sa carte réseau")
        only("std::cout, 12:30:45", "std::cout, 12:30:45", "ni du code ni une heure")
        // Fausses clés, montées par morceaux.
        let pair = Data("lea:motdepasse".utf8).base64EncodedString(), aws = "wJalrXUtnFEMI/K7MDENG/" + "bPxRfiCYEXAMPLEKEY",
            tail = "a1B2c3D4e5F6g7H8i9J0k1L2m3N4"
        only("Authorization: Basic \(pair)", "Authorization: Basic [CLÉ]", "en-tête HTTP Basic")
        only("Basic information", "Basic information", "un mot anglais")
        only("GOCS" + "PX-" + tail, "[CLÉ]", "secret Google")
        only("S" + "G." + tail.prefix(22) + "." + tail + tail, "[CLÉ]", "clé SendGrid")
        only(aws, "[CLÉ]", "clé AWS seule")
        for t in ["cours/2026/Semestre1/Electricite/TP3Redresseur/Enonce", "src/main/java/com/exemple/Service2026/ClientFactory1/index"] {
            only(t, t, "un chemin n'est pas une clé")
        }
        for t in [
            "https://www.edf.fr/Docs/PV2026/Bat3/Lot2/PlanDeMasseV4", "/Volumes/DATA/Master1/S1/TP3/RapportFinalV2", "Docs/PV2026/Bat3/Lot2/PlanDeMasseV4/A1",
            "https://ex.fr/M1/S2/UE3/TP4/CR5/V6/F7/AnnexeB8"
        ] {
            only(t, t, "ni une adresse ni un chemin de noms courts")
        }
        only("https://hooks.sl" + "ack.com/services/T0A1B2C3D/B4E5F6G7H/" + tail.prefix(24), "https://hooks.slack.com/services/[CLÉ]", "adresse secrète de Slack")
        only("secret " + String(aws.reversed()), "secret [CLÉ]", "clé AWS à l'envers, autres places des barres")

        func names(_ t: String, _ r: String) { Tests.same(TextMask.apply(t, TextMask.find(t)), r, "noms : " + t) }
        if !Tests.virtual { names("Bonjour Léa Martin, écris à lea@ex.fr", "Bonjour [NOM], écris à [EMAIL]") }
        for (s, r) in [("Bonjour Léa Martin", "Léa Martin"), ("Bonsoir Madame Martin", "Martin"), ("Léa Martin", "Léa Martin"), ("Bonjour", "")] {
            Tests.same(TextMask.surname(s, s.startIndex..<s.endIndex).map { String(s[$0]) } ?? "", r, "politesse retirée : " + s)
        }
        let hits = [TextMask.Kind.email, .path, .name].enumerated().map { TextMask.Hit(id: $0.offset, range: NSRange(), kind: $0.element, text: "x") }
        Tests.same(MaskList.kinds(hits), [.name, .email, .path], "les noms, devinés, sont relus en premier")
    }
}
#endif
