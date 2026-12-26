#!/usr/bin/env python3
"""Reporte l'état de chaque idée dans IDEES.md : fait, partiel, impossible ou pas encore. À relancer après chaque changement."""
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
 25: "un widget reste sur le bureau où il est posé ; pas de choix par numéro de bureau",
 227: "la fenêtre est réduite à sa hauteur minimale : beaucoup d'apps gardent une hauteur imposée",
 260: "bouton à régler soi-même par app, dans « Actions rapides par app »",
 279: "toutes les fenêtres de tous les bureaux, rangées par app et non par bureau",
 293: "icônes des menus Pomme et Services seulement",
 296: "seulement les icônes que macOS laisse lire", 297: "seulement les icônes que macOS laisse lire", 298: "le menu s'ouvre à sa place d'origine",
 338: "Chrome et Brave ; Safari demande l'accès complet au disque",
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
 840: "axes linéaires seulement",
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
 993: "fichier prêt, utilisable seulement avec un accès au dépôt privé",
}
A_FAIRE = {}
ESSAI = {   # écrits, jamais essayés pour de vrai : matériel, réseau, son ou autorisation
 985: "outil prêt ; contrôle de quelques secondes seulement, sans fuite", 396: "source solaire indisponible pendant l'essai", 564: "aucun AirPods essayé", 583: "geste non essayé", 595: "aucune manette essayée", 597: "aucune imprimante essayée", 598: "aucun scanner essayé",
 608: "son non écouté", 611: "son non écouté", 612: "son non écouté", 679: "aucun iPad essayé", 762: "aucune version publiée", 764: "aucune version publiée", 766: "un seul Mac", 919: "dépend de ton raccourci", 933: "Contrôle de sélection non essayé",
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
