#!/usr/bin/env python3
"""Reporte l'état de chaque idée dans IDEES.md et IDEES-2.md : fait, partiel, impossible ou pas encore. À relancer après chaque changement."""
import re, sys, pathlib
racine = pathlib.Path(__file__).resolve().parent.parent
IMPOSSIBLE = {
 225: "macOS ne laisse pas une app garder devant la fenêtre d'une autre. À la place : une miniature flottante (280)",
 226: "macOS ne laisse pas changer la transparence de la fenêtre d'une autre app",
 439: "macOS ne dit pas quelle app lit le presse-papiers",
 512: "l'iPhone ne donne pas sa batterie aux apps du Mac",
 513: "la montre ne donne pas sa batterie aux apps du Mac",
 991: "demande un compte développeur Apple payant",
}
PARTIEL = {
 227: "la fenêtre est réduite à sa hauteur minimale : beaucoup d'apps gardent une hauteur imposée",
 260: "bouton à régler soi-même par app, dans « Actions rapides par app »",
 293: "icônes des menus Pomme et Services seulement",
 296: "seulement les icônes que macOS laisse lire", 297: "seulement les icônes que macOS laisse lire", 298: "le menu s'ouvre à sa place d'origine",
 353: "mots de sens proche calculés sur le Mac ; les contraires ouvrent le Wiktionnaire",
 454: "ouvre le réglage de macOS",
 465: "état thermique et capteurs lisibles ; ce Mac n'a pas de ventilateur",
 475: "le micro se coupe ; macOS ne laisse pas couper la caméra, seulement la surveiller",
 499: "ouvre le réglage de macOS, qui la gère lui-même",
 506: "à l'essai : une app suspendue peut mal le supporter",
 521: "certains réseaux demandent le mot de passe administrateur",
 578: "macOS ne donne pas le nom du codec : fréquence et mode (musique ou appel) affichés",
 596: "aucun réglage propre à la tablette, seulement un profil de Bulle quand elle est branchée",
 600: "ouvre les effets vidéo de macOS",
 632: "app Musique seulement", 633: "app Musique seulement", 637: "app Musique seulement",
 625: "pluie, vagues et bruits calculés ; le bruit de café demande ton propre fichier",
 636: "Musique et Spotify ; les autres par les touches média",
 651: "l'écran est noirci, pas éteint",
 698: "formules simples, à relire", 834: "formules simples, à relire",
 713: "par la dictée de macOS",
 736: "le navigateur se masque quand son onglet actif est sur un site bloqué",
 741: "le Mac doit rester allumé et éveillé",
 781: "l'app est masquée tant que Touch ID n'est pas validé : ce n'est pas un vrai coffre",
 782: "partage d'écran reconnu avec Zoom et l'outil de macOS ; sinon à la main",
 784: "la plupart des outils de capture, pas tous",
 842: "par la commande « bulle » dans « Exécuter un script shell », et par les liens bulle://",
 848: "par une automatisation de Raccourcis",
 901: "temps écoulé et fin ; pas de pourcentage",
 916: "ouvre la page du transporteur",
 917: "dernier match terminé",
 945: "environ 75 mots, à relire par quelqu'un qui parle créole",
 954: "les groupes de réglages les plus techniques sont cachés", 955: "les réglages ont une aide en mots simples ; quelques termes techniques restent",
 972: "macOS n'envoie pas de signal : lecture espacée quand rien ne change",
 973: "événements d'abord, vérification de sécurité toutes les 3 secondes",
 979: "une sauvegarde datée par jour, en plusieurs fichiers",
 980: "un fichier par thème, sans modules séparés",
 990: "se compile ; sous Rosetta, tous les essais passent sauf ceux des extensions ; aucun vrai Mac Intel essayé",
 993: "fichier prêt, installation jamais essayée",
}
A_FAIRE = {}
ESSAI = {   # écrits, jamais essayés pour de vrai : matériel, réseau, son ou autorisation
 985: "outil prêt ; contrôle de quelques secondes seulement, sans fuite", 564: "les écouteurs essayés n'ont pas de réduction de bruit", 583: "bibliothèque trouvée et trackpad lu ; reconnaissance vérifiée avec des doigts simulés seulement", 595: "aucune manette essayée", 597: "aucune imprimante essayée", 598: "aucun scanner essayé",
 679: "aucun iPad essayé", 766: "un seul Mac", 919: "dépend de ton raccourci", 933: "Contrôle de sélection non essayé",
}
def note(n):
    if n in IMPOSSIBLE: return "❌ impossible : " + IMPOSSIBLE[n]
    if n in A_FAIRE: return "⬜ pas fait : " + A_FAIRE[n]
    if n in PARTIEL: return "🟡 en partie : " + PARTIEL[n]
    if n in ESSAI: return "✅ écrit, 🔸 non essayé : " + ESSAI[n]
    return "✅"
p = racine / "IDEES.md"; s = p.read_text()
corps = s.index("### Widgets image et GIF", s.index("\n1. ") - 400) if "### Widgets image et GIF" in s else s.index("\n1. ")
tete, liste = s[:corps], s[corps:]
liste = re.sub(r"(?m)^(\d+)\. (.*?)(?: → .*)?$", lambda m: f"{m[1]}. {m[2]} → {note(int(m[1]))}", liste)
nums = [int(x) for x in re.findall(r"(?m)^(\d+)\. ", liste)]
assert sorted(nums) == list(range(1, 1001)), len(nums)
p.write_text(tete + liste)
print(f"{1000 - len(IMPOSSIBLE) - len(PARTIEL) - len(A_FAIRE)} faites dont {len(ESSAI)} non essayées, {len(PARTIEL)} en partie, {len(IMPOSSIBLE)} impossibles, {len(A_FAIRE)} pas faites")

# Deuxième liste : seules les idées commencées portent un état.
FAIT2 = [*range(1001, 1006), 1007, 1008, *range(1024, 1032), 1112, 1113, 1168, 1169, 1209, 1210, 1279, 1280, 1323, 1324, 1325, 1390, 1391, 1423, 1424, 1425, 1469, 1488, 1520, 1521, 1555, 1580, 1581, 1610,
         1635, 1636, 1637, 1720, 1721, 1722, 1758, 1759, 1793, 1794, 1880, 1912, 1913, 1914, 1915]
LIMITE2 = {
 1002: "outil prêt ; à toi de copier la clé et de choisir le mot de passe",
 1005: "outil prêt et essai accéléré : toutes les fenêtres ouvertes 240 fois ; jamais 24 heures d'affilée",
 1006: "production solaire et trackpad vérifiés ; les autres demandent une manette, une imprimante, un scanner, un iPad ou un second Mac",
 1169: "la bibliothèque n'est en ligne qu'après l'envoi du code", 1210: "la bibliothèque n'est en ligne qu'après l'envoi du code",
 1325: "essayé sur des historiques fabriqués", 1390: "essayé entre deux Bulle du même Mac, jamais entre deux vrais Mac",
 1469: "essayé sur des onglets fabriqués", 1488: "calcul vérifié, jamais écouté", 1520: "essayé sur des images fabriquées, pas sur une vraie page",
 1610: "la fenêtre Touch ID n'a pas été essayée", 1635: "relu par Bulle, jamais ouvert dans l'app Anki", 1880: "prêt sur ce Mac, pas en ligne",
}
PAS2 = {
 1084: "demande Xcode", 1085: "demande Xcode", 1281: "à essayer d'abord : macOS peut l'empêcher", 1468: "à essayer d'abord : règles des navigateurs",
 1611: "à essayer d'abord : macOS peut l'empêcher", 1857: "demande une personne qui utilise VoiceOver",
}
# Version 6.0 : les sept chantiers. Aucune de ces idées ne porte d'étoile.
FAIT3 = [1039, 1040, 1043, 1044, 1063, 1064, 1145, 1146, 1147, 1212, 1304, 1315, 1338, 1369, 1370, 1371, 1372, 1374, 1375, 1376, 1377, 1396, 1398, 1399, 1400,
         *range(1402, 1407), 1409, 1413, 1420, 1428, 1439, 1440, 1441, 1443, 1445, 1447, 1449, 1450, 1452, 1454, 1455, 1646, 1647, 1671, 1674, 1675, 1676, 1682,
         1685, 1689, 1690, 1691, 1692, 1718, 1719, 1781, 1798, 1799, 1801, 1804, 1906]
LIMITE3 = {
 1064: "les noms sont devinés par macOS : à relire avant d'envoyer",
 1145: "seulement quand le volume de l'app a changé ; vu sur une image d'exemple", 1146: "essayé avec un faux moteur audio", 1147: "pas essayé avec un vrai micro",
 1304: "vrai zsh en texte simple : ni couleurs, ni programmes plein écran, ni complétion", 1315: "pas essayé avec un vrai écran externe ; bureau affiché seulement",
 1338: "enregistrements déjà transcrits seulement ; transcription réelle non essayée", 1369: "SHA-256 seulement",
 1376: "programmes de ton compte seulement", 1377: "programmes de ton compte seulement", 1396: "aucune vraie touche envoyée pendant les essais",
 1398: "collage dans une vraie app non essayé", 1399: "collage dans une vraie app non essayé", 1400: "collage dans une vraie app non essayé",
 1420: "détourage essayé sur une photo fabriquée", 1428: "les dossiers fermés par macOS ne sont pas comptés, mais signalés",
 1445: "seulement les pages sans aucun texte ; essayé sur des scans fabriqués", 1447: "une image, sans valeur de signature électronique certifiée",
 1449: "sauf les encres spéciales d'imprimerie", 1450: "cases sur deux lignes et titres étalés mal rendus", 1452: "PDF, JPEG, PNG, HEIC, WebP et TIFF ; ni GIF, ni RAW",
 1454: "jamais essayé avec un vrai téléphone", 1455: "jamais essayé avec un vrai téléphone", 1906: "jamais essayé avec un vrai téléphone",
 1781: "jamais essayé avec un vrai téléphone ; pas de vibration sur iPhone", 1646: "essayé avec un enregistrement simulé, pas avec le micro",
 1682: "efficacité à partir du nombre d'unités de transfert, dans la recherche", 1685: "bilan d'énergie seulement : ni chaînes, ni câbles, ni protections",
 1718: "compte les touches : une animation compte comme une diapo", 1719: "enregistrement réel de la voix non essayé",
}
PARTIEL3 = {
 1099: "calcul sur place par raccourci et par la recherche, pas dans le menu Services de macOS",
 1373: "JSON et CSV dans les deux sens, pas YAML",
 1686: "lecture de PVGIS écrite, jamais essayée sur une vraie réponse : le service était en panne ; calcul de secours sur le Mac",
 1790: "entre les actions de Bulle et avec macOS ; macOS ne donne pas les raccourcis des autres apps",
 1800: "durée et message de fin d'un programme déjà lancé ; son code de sortie demande « bulle --fini commande »",
 1905: "échange à la demande dans les deux sens, pas de presse-papiers synchronisé en continu",
}
def note2(n):
    if n in PARTIEL3: return " → 🟡 en partie : " + PARTIEL3[n]
    if n in FAIT3: return " → ✅" + (" 🔸 " + LIMITE3[n] if n in LIMITE3 else "")
    if n in PAS2: return " → ⬜ " + PAS2[n]
    if n == 1006: return " → 🟡 en partie : " + LIMITE2[n]
    if n in FAIT2: return " → ✅" + (" 🔸 " + LIMITE2[n] if n in LIMITE2 else "")
    return ""
p = racine / "IDEES-2.md"; s = p.read_text()
s = re.sub(r"(?m)^(\d{4})\. (.*?)(?: → .*)?$", lambda m: f"{m[1]}. {m[2]}{note2(int(m[1]))}", s)
etoiles = [int(x) for x in re.findall(r"(?m)^(\d{4})\. ★", s)]
assert set(etoiles) == set(FAIT2) | set(PAS2) | {1006}, set(etoiles) ^ (set(FAIT2) | set(PAS2) | {1006})
s = re.sub(r"(?m)^(Suite de \[IDEES\.md\]\(IDEES\.md\), qui contient les 1000 premières\.).*$", rf"\1 Les idées ★ possibles sur ce Mac sont faites, et {len(FAIT3) + len(PARTIEL3)} autres depuis la version 6.0, dont {len(PARTIEL3)} en partie. Le reste n'est pas commencé. Les numéros continuent à partir de 1001.", s)
p.write_text(s)
assert not set(FAIT3) & set(PARTIEL3) and set(LIMITE3) <= set(FAIT3) and not set(FAIT3 + list(PARTIEL3)) & set(etoiles)
print(f"Version 6.0 : {len(FAIT3)} faites dont {len(LIMITE3)} avec une réserve, {len(PARTIEL3)} en partie")
print(f"Deuxième liste : {len(FAIT2)} ★ faites dont {len(set(LIMITE2) - {1006})} avec une réserve, 1 en partie, {len(PAS2)} pas faites")
