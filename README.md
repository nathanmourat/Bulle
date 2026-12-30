<h1 align="center">Bulle</h1>
<p align="center">Un dock en verre pour Mac : loupe liquide, recherche, centre de contrôle, fenêtres et outils de travail.<br>
Écrit en Swift et SwiftUI, sans aucune dépendance.</p>

<p align="center">Version 6.0.2 · macOS 26 ou plus récent · Mac Apple Silicon (Intel : compilé, non essayé) · français, anglais, espagnol</p>

<p align="center"><img src="docs/images/dock.gif" alt="La loupe du dock suit le curseur" width="900"></p>

---

## Sommaire

1. [En bref](#en-bref)
2. [Installation](#installation)
3. [Premier lancement et autorisations](#premier-lancement-et-autorisations)
4. [Le dock](#le-dock)
5. [Le centre de contrôle](#le-centre-de-contrôle)
6. [La recherche](#la-recherche)
7. [Le presse-papiers](#le-presse-papiers)
8. [Le texte sélectionné](#le-texte-sélectionné)
9. [Les fenêtres](#les-fenêtres)
10. [Travail et cours](#travail-et-cours)
11. [Énergie et mesures](#énergie-et-mesures)
12. [Atelier PDF](#atelier-pdf)
13. [Pont avec mon téléphone](#pont-avec-mon-téléphone)
14. [Code et disque](#code-et-disque)
15. [Menus de l'app dans le dock](#menus-de-lapp-dans-le-dock)
16. [Widgets image et GIF](#widgets-image-et-gif)
17. [Raccourcis clavier](#raccourcis-clavier)
18. [Réglages](#réglages)
19. [Fluidité et consommation](#fluidité-et-consommation)
20. [Vie privée](#vie-privée)
21. [Limites connues](#limites-connues)
22. [Dépannage](#dépannage)
23. [Architecture du code](#architecture-du-code)
24. [Compiler, signer, tester](#compiler-signer-tester)
25. [Désinstaller](#désinstaller)
26. [La version 4](#la-version-4)
27. [Les 100 idées de la version 3](#les-100-idées-de-la-version-3)
28. [Historique](#historique)
29. [Licence](#licence)

## En bref

Bulle ajoute un deuxième dock, en verre, au bord de l'écran. Le Dock de macOS reste en place et n'est jamais modifié.

| | |
|---|---|
| **Widgets** | images et GIF animés posés sur le bureau |
| **Dock** | loupe qui déforme la barre, groupes, séparateurs, profils, pastilles, en bas ou sur les côtés |
| **Batterie** | pourcentage exact, temps restant, watts, cycles, capacité, courbe sur 24 h |
| **Wi-Fi** | liste des réseaux, connexion, débit en direct, test de vitesse, VPN |
| **Bluetooth** | connexion des appareils jumelés, casque favori au clavier |
| **Son** | sortie, micro, volume par app |
| **Fenêtres** | aperçu au survol, placement au clavier, dispositions enregistrées |
| **Recherche** | apps, fichiers, calculs, unités, devises, dictionnaire, commandes, sites |
| **Travail** | minuteurs, Pomodoro, agenda, rappels, tâches et projets, note, compte à rebours |
| **Oral** | répéter une soutenance avec le temps de chaque diapo ; notes reliées au son d'un cours |
| **Texte sélectionné** | calculer, convertir un tableau, typographie, anonymiser, expliquer, dans n'importe quelle app |
| **Énergie et mesures** | fichiers `.csv` tracés et analysés, simulateur solaire avec batterie et rentabilité, air humide, diagramme de Sankey |
| **PDF** | pages, scans cherchables, signature, tableaux et images extraits, données cachées retirées |
| **Téléphone** | fichiers, photos et textes échangés avec un iPhone ou un Android du même réseau, par un code QR |
| **Code et disque** | ports, JSON, CSV, expressions régulières, branches Git, carte du disque, nettoyage des dossiers de compilation |
| **Assistant** | une demande en français, et Bulle propose la bonne commande ; tout se passe sur le Mac |

### En images

Images dessinées par Bulle elle-même, avec des données d'exemple (`Bulle --album`). Le vrai verre de macOS, lui, laisse voir ce qui est derrière.

| | |
|---|---|
| ![Recherche](docs/images/recherche.png) | ![Réglages](docs/images/reglages.png) |
| ![Diagramme de Bode](docs/images/bode.png) | ![Circuit de chauffage](docs/images/chauffage.png) |

![Widgets](docs/images/widgets.png)

![Tableau périodique](docs/images/elements.png)

## Installation

### Avec l'app toute faite

1. Télécharge `Bulle-….dmg` dans les [versions publiées](https://github.com/nathanmourat/Bulle/releases/latest).
2. Ouvre-le et glisse Bulle dans Applications.
3. À la première ouverture, macOS la bloque, car elle n'est pas vérifiée par Apple. Va dans **Réglages Système > Confidentialité et sécurité**, puis **Ouvrir quand même**.

Il faut un Mac Apple Silicon et macOS 26 ou plus récent.

### En la compilant

Il faut un Mac Apple Silicon, macOS 26 ou plus récent, et les outils de développement d'Apple. Xcode n'est pas nécessaire :

```bash
xcode-select --install
```

Puis, depuis le dossier du projet :

```bash
./installe.sh
```

Le script compile Bulle, ferme la version en cours, copie la nouvelle dans `~/Applications/Bulle.app`, vérifie sa signature et l'ouvre. Compter environ trente secondes.

Pour que Bulle s'ouvre avec le Mac : icône à bulles dans la barre des menus, puis **Lancer à l'ouverture de session**. La fenêtre d'accueil le propose aussi.

### Rouvrir Bulle après l'avoir quittée

Tape « Bulle » dans Spotlight, ou ouvre-la depuis le dossier Applications. Si elle est restée dans Téléchargements ou dans l'image disque, l'accueil propose **Ranger…** : Bulle se copie dans Applications et se rouvre de là. L'ancienne copie reste où elle est, tu peux la jeter.

### Mises à jour

Bulle cherche une nouvelle version à l'ouverture, puis une fois par jour. S'il y en a une, un message le dit. Un clic sur **Installer et relancer** suffit : elle télécharge la version, la vérifie, se remplace et se rouvre. Rien ne s'installe sans ce clic.

- **Chercher soi-même** : clic droit sur le dock > **Chercher une mise à jour…**, ou « mise à jour » dans la recherche.
- **Revenir en arrière** : **Réglages > Fiabilité et vie privée > Version précédente**. Les réglages sont sauvegardés avant chaque installation.
- **Sécurité** : une app abîmée, modifiée, signée par quelqu'un d'autre ou d'une autre version que celle annoncée est refusée, et la Bulle en place ne change pas.
- **Aucun compte** n'est demandé : Bulle lit les versions publiées ici.

## Premier lancement et autorisations

La fenêtre d'accueil commence par trois réglages : ranger Bulle dans Applications, l'ouvrir avec le Mac, et n'avoir qu'un seul dock à la fois. Elle se rouvre avec « Accueil et autorisations » dans la recherche.

### Et le Dock d'Apple ?

Bulle ne le modifie jamais. S'ils sont sur le même bord, elle le recouvre. Deux solutions :

- **Masquer celui d'Apple** : <kbd>⌥</kbd><kbd>⌘</kbd><kbd>D</kbd>. Le même raccourci le fait revenir. Une fois masqué, il peut encore sortir derrière Bulle quand la souris touche le bord.
- **Mettre Bulle sur un côté** : **Réglages > Apparence > Position**, à gauche ou à droite.

Bulle peut aussi le garder et le compléter, voir ci-dessous.

### Garder le Dock d'Apple : le mode Complément

Bulle est un dock complet. En option, elle se réduit à une pastille posée à côté du Dock d'Apple, qui ouvre une fenêtre avec seulement ce qu'il ne fait pas : recherche, centre de contrôle, presse-papiers, mini-terminal, atelier PDF, outils de cours et d'énergie.

- **L'activer** : **Réglages > Apparence > Mode**, clic droit sur le dock, ou « complément » dans la recherche.
- **Revenir au dock complet** : bouton **Dock complet** en bas de la fenêtre, ou les mêmes chemins. Les apps, le thème et les réglages n'ont pas bougé.
- **Place de la pastille** : au bout du Dock d'Apple, à sa hauteur, et elle le suit s'il grandit ou change de bord. S'il n'y a pas la place, elle se met juste au-dessus. S'il est masqué, elle va dans le coin.
- **Sans l'autorisation Accessibilité**, Bulle ne connaît pas la longueur du Dock d'Apple : la pastille reste dans le coin de l'écran.
- Les raccourcis, les widgets et la barre d'état de Bulle marchent dans les deux modes. L'aperçu des fenêtres au survol et la loupe n'existent que dans le dock complet.

macOS ne laisse aucune app ajouter un bouton dans le Dock d'Apple : la pastille est à côté, pas dedans.

Bulle fonctionne sans aucune autorisation. Chacune débloque une partie précise :

| Autorisation | Ce qu'elle débloque | Sans elle |
|---|---|---|
| Accessibilité | liste et placement des fenêtres, pastilles, collage direct, volume affiché par Bulle, texte sélectionné, Coller en tapant, comptage des diapos, télécommande du téléphone | ces fonctions restent inactives |
| Enregistrement de l'écran | miniatures des fenêtres | l'aperçu montre seulement les titres |
| Position | **nom** des réseaux Wi-Fi (règle de macOS) | le Wi-Fi s'allume et se coupe, sans liste |
| Bluetooth | activer, connecter, déconnecter | pas de liste d'appareils |
| Calendrier | prochain événement, agenda du jour | rien n'est affiché |
| Rappels | rappels du jour | rien n'est affiché |
| Presse-papiers | historique des copies | pas d'historique |
| Enregistrement audio du système | volume par app | le volume général marche toujours |
| Microphone, reconnaissance vocale | enregistrer un cours ou ta voix, et transcrire sur le Mac | les notes et le chronomètre marchent, sans son ni transcription |

L'état de chacune est dans **Réglages > Système**. Si une autorisation accordée cesse de fonctionner, un bouton **Réparer…** la réinitialise et la redemande.

## Le dock

### Souris et trackpad

| Geste | Effet |
|---|---|
| Clic | ouvre l'app, ou la ramène devant |
| Clic du milieu | nouvelle fenêtre |
| Clic droit | menu de l'app : fenêtres, placement, groupe, icône, quitter, forcer à quitter |
| Survol | aperçu des fenêtres |
| Molette sur une app | passe d'une fenêtre à l'autre |
| Molette sur une app, si tu l'actives | règle le volume de cette app seule, toujours ou en tenant <kbd>⌥</kbd> ; <kbd>⇧</kbd> fait défiler le dock si des icônes sont cachées |
| Molette près de l'heure | règle le volume |
| Glisser une icône | la déplace ; hors du dock, la retire |
| Déposer un fichier sur une app | l'ouvre avec cette app |
| Déposer un fichier sur la corbeille | le met à la corbeille |
| Clic sur la corbeille | montre ses fichiers, avec un bouton pour les ressortir |

### Organisation

- **Séparateurs et groupes** : clic droit sur une app épinglée. Un groupe rassemble plusieurs apps sous une seule icône.
- **Dossiers** : leur contenu s'ouvre au-dessus du dock et se met à jour tout seul.
- **Profils** : plusieurs jeux d'apps et de dossiers, par exemple « Cours » et « Perso ». Un profil peut s'activer selon l'heure, le jour ou le réseau Wi-Fi.
- **Un dock par écran** : chaque écran peut avoir son propre profil.
- **Icônes personnelles** : remplace l'icône d'une app dans Bulle. L'app elle-même n'est pas touchée.
- **Points** : un point par fenêtre ouverte, et la pastille rouge des notifications.
- **Corbeille** : la liste de ses fichiers, avec une recherche. **Sur le bureau** ou **Ailleurs…** en ressort un. Sans l'accès complet au disque, Bulle passe par le Finder, et macOS te demande ton accord la première fois. Pour remettre un fichier à sa place d'origine : **Ouvrir dans le Finder**, clic droit sur le fichier, puis **Remettre**.
- **Position** : en bas, à gauche ou à droite.
- **Masquage** : jamais, quand une fenêtre recouvre le dock, ou toujours.
- **Son sur les icônes** : une petite barre pour une app dont le volume a changé, un point orange pour celle qui utilise le micro. Les deux sont éteints au départ, dans **Réglages > Son et musique**.
- **Tiroir** : un panneau de verre qui sort du haut ou d'un côté de l'écran, avec ta note rapide ou un mini-terminal. <kbd>Échap</kbd> le replie. Son raccourci est vide au départ : **Réglages > Dock : gestes et contenu**.

### Près de l'heure

Au choix : Wi-Fi, débit, son, batterie, pourcentage, temps restant, date, météo, prochain événement, compte à rebours. Un clic sur une icône ouvre directement sa page.

## Le centre de contrôle

Clic sur l'heure, ou <kbd>⌃</kbd><kbd>⌥</kbd><kbd>Espace</kbd>.

**Batterie.** Pourcentage exact, temps restant, puissance en watts, capacité par rapport au neuf, nombre de cycles, courbe des dernières 24 h, mode économie d'énergie. Alertes à 20 et 10 %, et à 80 % en charge pour ménager la batterie. Le niveau des accessoires Bluetooth s'affiche dans la page Bluetooth, pour ceux qui le communiquent.

**Wi-Fi.** Réseaux triés : celui en cours, puis les connus, puis les autres, avec signal et cadenas. Un clic connecte ; un réseau inconnu demande son mot de passe. Dessous : débit en direct, test de vitesse, adresse IP à copier, VPN configurés dans macOS.

**Bluetooth.** Appareils jumelés à connecter ou déconnecter d'un clic. L'étoile désigne le casque favori, que <kbd>⌃</kbd><kbd>⌥</kbd><kbd>H</kbd> connecte de n'importe où.

**Son.** Volume, sortie, micro, et un curseur par app qui joue du son. Un casque qui se connecte peut devenir la sortie automatiquement.

**Et aussi** : luminosité, musique en cours (Spotify ou Musique), minuteurs, agenda, note, fenêtres, concentration, copie de texte à l'écran, capture, bureau, verrouillage, veille, redémarrage et extinction.

## La recherche

Premier bouton du dock, ou <kbd>⇧</kbd><kbd>⌥</kbd><kbd>Espace</kbd>. Flèches pour choisir, <kbd>Entrée</kbd> pour valider, <kbd>Espace</kbd> (après une flèche) ou <kbd>⌘</kbd><kbd>Y</kbd> pour voir un fichier sans l'ouvrir.

| Tu tapes | Tu obtiens |
|---|---|
| `spot` | l'app Spotify |
| `rapport` | les fichiers et dossiers de ce nom |
| `2(3+4)^2` | `98` |
| `5 kWh en MJ` | `18 MJ` |
| `450 W * 6 h` | `2,7 kWh` : des watts pendant des heures ou des minutes donnent des kWh, et des wattheures en restent. Avec des secondes, `60 W * 10 s` donne `600 J` |
| `100 °C en °F` | `212 °F` |
| `100 eur en usd` | la conversion au taux du jour de la BCE |
| `5*g` | `49,03325` (constantes physiques) |
| `ans/2` ou `rep/2` | la moitié du dernier résultat |
| `12 min pâtes` | un minuteur de 12 minutes nommé « pâtes » |
| `air 28 °C 75 %` | rosée, température humide, eau, enthalpie et volume de l'air |
| `air 28 75 altitude 800 m` | la même chose à 800 m ; `pression 950 hPa` marche aussi |
| `air 30 °C 75 % -> 24 °C 50 % pour 500 m3/h` | la puissance de froid ou de chaleur, sa part sensible et latente, les condensats |
| `échangeur contre-courant NUT 2 Cr 0,5` | l'efficacité d'un échangeur, avec sa formule (aussi : co-courant, calandre, croisés) |
| `solaire 3 kWc Marseille` | la production sur un an, puis la simulation avec ta consommation |
| `:8000` ou `port 3000` | le programme qui écoute sur ce port, avec son numéro, sa commande et son dossier ; l'ouvrir, copier le numéro ou l'arrêter |
| `json`, `csv` | la dernière copie vérifiée, mise en forme ou convertie |
| `base64 bonjour`, `url a b&c` | le texte codé, et décodé s'il l'était déjà |
| `ts 1798400000` | la date et l'heure, sur ce Mac et en temps universel. `ts 2026-12-27 10:00` fait l'inverse |
| `sha256 ~/Downloads/app.dmg` | l'empreinte du fichier |
| `regex \d+` | le testeur d'expressions régulières |
| `def énergie` | la définition du dictionnaire de macOS |
| `éteindre`, `veille`, `wifi`, `pomodoro`, `réglages bulle` | la commande correspondante |
| `yt filtre passe-bas` | la recherche sur YouTube |

**Constantes** : `c`, `h`, `hbar`, `kB`, `Na`, `R`, `g`, `G`, `sigma`, `eps0`, `mu0`, `qe`, `me`, `mp`, `F`, `pi`, `e`.

**Sites** : `yt` YouTube, `w` Wikipédia, `gh` GitHub, `maps` Plans, `wa` WolframAlpha, `sch` Google Scholar, `hal` HAL, `tr` DeepL, `img` Google Images, `sp` Spotify.

**Suites** : `notes de cours > majuscules > copier` enchaîne des actions, le résultat de l'une sert à la suivante.

**Images** : un mot comme `chat` ou `plage` retrouve les images par ce qu'elles montrent. **Historique des navigateurs** : éteint au départ, lu sur le Mac seulement.

## Le presse-papiers

<kbd>⌃</kbd><kbd>⌥</kbd><kbd>V</kbd> ouvre l'historique : les 50 dernières copies, textes, images et fichiers. Un clic colle directement dans l'app active. Une copie épinglée reste après un redémarrage.

L'historique vit **en mémoire** et disparaît quand Bulle se ferme. Seules les copies épinglées sont écrites sur le disque. Les mots de passe signalés comme confidentiels par leur app ne sont pas gardés.

## Le texte sélectionné

<kbd>⌃</kbd><kbd>⌥</kbd><kbd>A</kbd> lit le texte sélectionné dans l'app de devant et ouvre une fenêtre d'actions. Le résultat se copie, ou remplace la sélection sur place. Ce qui était copié avant est rendu, et l'historique de Bulle n'en garde pas trace.

| Tu sélectionnes | Bulle propose |
|---|---|
| `450 W * 6 h` | `2,7 kWh`, à mettre à la place ou à la suite |
| `18,5 m/s en km/h` | `66,6 km/h` |
| un tableau (tabulations, `;`, `,`, Markdown ou colonnes alignées) | Markdown aligné, LaTeX, colonnes pour Excel, lignes et colonnes échangées |
| des nombres | somme, moyenne, médiane, extrêmes, écarts types d'échantillon (n-1) et de population (n), pour tout le tableau ou une colonne |
| du texte | guillemets français, espaces insécables, espaces doubles et signes invisibles retirés, tri, doublons |
| un message, un journal | e-mails, téléphones, adresses réseau, chemins personnels, clés, numéros de carte et noms remplacés par `[EMAIL]`, `[TÉL]`… après relecture |
| une erreur, une commande, une formule Excel, du code | une explication écrite par le modèle d'Apple, sur le Mac |

- **Virgules et points décimaux** : les dates, les heures, les versions, les numéros de figure, les adresses IP et les identifiants ne bougent pas.
- **Milliers** : `1 250,50 €` est lu comme un nombre, `10 200 300` comme trois. Quand l'écriture laisse un doute, ou quand des unités différentes sont additionnées, la fenêtre le dit sous la somme.
- **Avant de lancer une commande** : Bulle prévient si elle efface des fichiers, demande les droits d'administrateur ou lance un programme venu d'internet. Ces avertissements suivent des règles fixes, sans modèle.
- **Mini-bulle** : trois boutons près du curseur après une sélection à la souris, dans les apps que tu choisis. Éteinte au départ.
- **Coller en tapant** : écrit la dernière copie lettre par lettre, pour les portails et les machines virtuelles qui refusent <kbd>⌘</kbd><kbd>V</kbd>. Bouger la souris met en pause, <kbd>Échap</kbd> arrête, et un champ de mot de passe demande ton accord. Dans ce champ, macOS cache les touches à Bulle : seule la souris arrête la frappe.
- **Dans le presse-papiers** : clic droit sur une copie pour les mêmes actions, ou pour coller un tableau transposé, en Markdown ou en LaTeX.
- **Copies à surveiller** : un réglage, éteint au départ, prévient quand une copie contient des données personnelles.
- **Dans la recherche** : `typo mon texte`, `anonymiser mon texte`, `taper mon texte`.

## Les fenêtres

- **Aperçu au survol** : miniatures en direct ; un clic affiche la fenêtre. On peut la fermer, la réduire ou la mettre en plein écran depuis l'aperçu.
- **Voir en grand** : survoler une miniature montre la fenêtre à sa place.
- **Aperçu pendant un glisser** : tiens un fichier au-dessus d'une app pour choisir la fenêtre qui le reçoit.
- **Placement** : moitiés, quarts, plein écran, centre, au clavier ou depuis le menu.
- **Dispositions** : enregistre la place de toutes les fenêtres, puis rappelle-la d'un clic ou depuis la recherche.
- **Sélecteur** : <kbd>⌥</kbd><kbd>⇥</kbd> passe d'une fenêtre à l'autre, <kbd>⇧</kbd> en plus pour revenir en arrière.
- **Bureau** : <kbd>⌃</kbd><kbd>⌥</kbd><kbd>D</kbd>.
- **Espaces de travail** : apps, fichiers, onglets et fenêtres rouverts ensemble. La session d'avant un redémarrage se reprend aussi.
- **Toutes les fenêtres** : rangées par app ou par bureau, avec recherche dans le texte affiché.
- **Écran débranché puis rebranché** : les fenêtres reviennent à leur place. Éteint au départ, dans **Réglages > Placement des fenêtres**. Bulle retient les places en mémoire, jamais sur le disque.

## Travail et cours

- **Minuteurs** : plusieurs à la fois, nommés, visibles en haut de l'écran.
- **Pomodoro** : 25 min de travail, 5 min de pause, longue pause après 4 séances.
- **Agenda** : événements du jour, avec un bouton pour rejoindre la visio quand l'événement contient un lien.
- **Rappels** : ceux du jour, à cocher sur place.
- **Note rapide** : enregistrée toute seule.
- **Compte à rebours** : « Partiel J-12 » près de l'heure.
- **Texte à l'écran** : <kbd>⌃</kbd><kbd>⌥</kbd><kbd>T</kbd>, sélectionne une zone, le texte est copié. Marche sur une image, une vidéo ou un PDF scanné.
- **Tâches et projets** : `Rapport vendredi 17h pendant 2h !! #Stage` donne l'échéance, la durée, la priorité et le projet. Vue en liste ou en Gantt.
- **Placer mes tâches** : Bulle propose des séances dans les trous de l'agenda. Rien n'est écrit sans accord.
- **Ma journée** : agenda, rappels, rendus et séances dans une seule liste.
- **Fiches** : révision au clavier au-dessus du dock, lecture et création de paquets Anki (`.apkg`), images comprises.
- **Étagère** : pendant un glisser, une zone apparaît en haut de l'écran pour poser des fichiers ou les envoyer par AirDrop.
- **Répéter une soutenance** : écris la durée et le plan (`1-3 Intro : 2 min`), puis lance ton diaporama. Une barre fine montre le temps, l'avance ou le retard. Bulle compte les diapos dans Keynote, PowerPoint et Aperçu, et le bilan montre celles qui durent trop longtemps. Elle peut enregistrer ta voix pour te réécouter diapo par diapo.
- **Notes reliées au son** : pendant un enregistrement, un bouton écrit `[12:40]`, un autre `★ [12:40]` pour un moment important. Un clic sur le repère lance le son trois secondes avant. La note est un fichier Markdown rangé à côté du son.
- **Chercher un mot prononcé** : une fois l'enregistrement transcrit sur le Mac, un mot tapé ramène à l'instant où il a été dit, dans tous tes enregistrements transcrits.

## Énergie et mesures

- **Analyser un fichier de mesures** : glisse un `.csv`, `.tsv` ou `.txt` dans la fenêtre, ou passe par le menu d'un fichier. Bulle trouve le séparateur, la virgule, l'encodage, les unités, les dates et le pas de temps, d'après le fichier entier. Quand il se lit de deux façons (`1,532`, `03/04/2026`, temps sans unité), elle dit ce qu'elle a retenu, et tu le changes dans la fenêtre. Elle annonce les valeurs manquantes, les trous et les doublons, sans rien combler.
- **Cinq vues** : la courbe (glisse pour zoomer), la répartition avec sa boîte à moustaches, les fréquences, la courbe de charge et le contenu du fichier. Chaque figure s'enregistre en PNG sur fond blanc.
- **Courbe de charge** : pointe, talon, puissance moyenne, énergie en kWh, facteur de charge et puissances classées. La colonne peut être une puissance (du mW au GW), une énergie par pas (du Wh au GWh, MJ ou GJ) ou un index de compteur. Pour une température ou un prix, rien n'est calculé tant que tu n'as pas choisi l'unité toi-même. La définition du talon et la méthode de calcul sont écrites sous la figure.
- **Simulateur solaire** : production, autoconsommation, autoproduction, apport d'une batterie, coût du kWh (LCOE), temps de retour et valeur actuelle nette. La consommation vient d'un fichier mesuré ou d'une forme de journée. Pour un fichier, la colonne, l'unité et l'heure (du lieu ou UTC) sont affichées et se changent. Le bilan se fait heure par heure, à l'heure du lieu.
- **Orientation** : au sud de l'équateur, Bulle propose toujours le plein nord (azimut PVGIS 180°), et le plein sud au nord. Des panneaux qui tournent le dos au soleil sont signalés.
- **Avec ou sans PVGIS** : la fenêtre s'ouvre sur un ordre de grandeur calculé sur le Mac. Un clic sur **Lire les heures de PVGIS** le remplace par les heures de la Commission européenne, pour l'année choisie.
- **Pour un rapport** : hypothèses, résultats et formules se copient d'un clic, et les 8 760 heures s'enregistrent en CSV.
- **Air humide** : un ou deux états, leur bilan et le diagramme psychrométrique, à n'importe quelle altitude jusqu'à 9 000 m, ou à une pression donnée de 200 à 2 000 hPa.
- **Diagramme de Sankey** : un flux par ligne, `Onduleur [96 kWh] Bâtiment`. Les kWh et les MWh se mélangent, un écart entre ce qui entre et ce qui sort est signalé. Un point ou une virgule sert de décimale : `[96.125 kWh]` vaut 96,125 kWh. « Remettre l'exemple » garde ton texte, « Reprendre mon texte » le ramène. Export en SVG ou en PNG.

## Atelier PDF

Tape « Atelier PDF » dans la recherche, ou fais un clic droit sur un PDF dans le dock, un dossier ou l'étagère. Tout se fait sur ce Mac. L'original ne change pas : Bulle écrit une copie à côté.

- **Pages** : glisse les miniatures pour changer l'ordre, tourne, retire, numérote (`1 / 12` en bas). Une plage comme `1-3, 7, 10-12` part dans un nouveau PDF. Le texte, les liens et le sommaire suivent.
- **Texte** : un PDF scanné devient cherchable. Bulle lit les pages sans texte et pose les mots, invisibles, à leur place. Spotlight retrouve ensuite le fichier.
- **Signer** : trace ta signature ou pars d'une photo sur papier blanc, le fond est retiré. Un clic la pose sur la page, avec « Fait à …, le … » si tu veux. Elle est chiffrée sur le Mac, et Touch ID peut la protéger. Des réglages importés peuvent allumer cette protection, pas la couper.
- **Extraire** : toutes les images dans un dossier, ou un tableau vers Excel (copier, ou fichier `.csv`).
- **Retirer les données cachées** : position GPS, appareil, auteur, logiciel, dates, fichiers joints, champs et notes masqués, liens vers des fichiers (Mac, Windows ou dossier partagé), commentaires glissés dans les photos. Marche sur un PDF et sur une image JPEG, PNG, HEIC, WebP ou TIFF. La copie est relue avant de te dire qu'il ne reste rien.

## Pont avec mon téléphone

Tape « Pont avec mon téléphone », scanne le code avec l'appareil photo de l'iPhone ou du téléphone Android, puis clique sur **Accepter** sur le Mac si les deux écrans montrent le même code à trois chiffres. Rien à installer, aucun compte. Les deux appareils doivent être sur le même Wi-Fi ou en partage de connexion.

- **Du Mac vers le téléphone** : glisse des fichiers dans la fenêtre, ou envoie la dernière copie ou l'étagère. Un dossier part en archive `.zip`.
- **Du téléphone vers le Mac** : photo en direct, fichiers, ou texte pour le presse-papiers. Les fichiers vont dans Téléchargements et sur l'étagère. Un bouton lit le texte d'une photo et l'ajoute à une note.
- **Télécommande** : diapo suivante ou précédente, lecture, volume et chronomètre avec paliers. Éteinte au départ, à cocher à chaque ouverture. Elle demande l'autorisation Accessibilité.
- **Sécurité** : rien n'écoute tant que la fenêtre est fermée. Chaque ouverture tire un port et un secret de 128 bits. Un deuxième appareil doit toujours être accepté à son tour, et un téléphone qui change d'adresse redemande l'accord. Déconnecter un appareil arrête ses transferts en cours. Fermer la fenêtre coupe tout, transferts compris, et le pont se coupe seul après 10 minutes sans échange (réglable). Les copies provisoires du pont et de l'atelier PDF sont effacées quand tu fermes la fenêtre ou quittes Bulle, et au démarrage suivant après un arrêt brutal.

## Code et disque

- **Ports** : tape `:8000` pour savoir qui l'occupe. Bulle demande avant d'arrêter un programme, et ne touche ni à macOS ni aux programmes d'un autre compte.
- **Qui utilise ce fichier ou ce disque** : utile quand un disque refuse de s'éjecter.
- **JSON et CSV** : mise en forme, erreur montrée avec sa ligne et sa colonne, passage de l'un à l'autre. Un identifiant de vingt chiffres reste exact.
- **Expressions régulières** : résultats et groupes en couleurs pendant la frappe. Une expression qui tournerait sans fin est arrêtée au bout de deux secondes.
- **Dépôts Git** : changer de branche locale, seulement si rien n'est en attente. Bulle refuse si un fichier que Git ne garde pas, comme un `.env`, serait remplacé. Elle ne touche pas aux sous-modules : elle dit lesquels mettre à jour ensuite. Ouvrir le dossier dans Terminal ou dans le mini-terminal.
- **Carte de l'espace disque** : un rectangle par dossier, à sa taille. Un clic entre dedans, un bouton montre le fichier dans le Finder. Les flèches, <kbd>Entrée</kbd> et <kbd>⌫</kbd> marchent aussi. La couleur d'un fichier dit son genre, une légende l'explique.
- **Dossiers de compilation** : `node_modules`, `target`, `build`, `__pycache__`, `.pytest_cache`, et les environnements Python qui n'ont pas changé depuis 60 jours et dont la liste de paquets est à côté. Un dossier n'est proposé que si le projet sait le refaire, si Git l'ignore, si aucun programme en cours ne s'en sert et si rien dedans n'a l'air écrit à la main. Bulle ne peut pas savoir si un environnement Python a servi : la question le rappelle. Rien n'est coché d'avance, tout part à la corbeille.
- **Suivre un programme** : un anneau près de l'heure, puis un message à la fin avec la durée. Dans un terminal : `bulle suivre 1234`. Il faut d'abord réinstaller la commande avec « Installer la commande « bulle » du terminal ».

## Menus de l'app dans le dock

Le bouton à gauche du Wi-Fi ouvre les menus de l'app active (Fichier, Édition, Présentation…), avec leurs raccourcis, leurs coches et leurs commandes grisées. <kbd>⌃</kbd><kbd>⌥</kbd><kbd>F</kbd> les ouvre sous le curseur. Le menu Pomme est tout en bas.

Pour masquer la barre du haut : **Réglages Système > Barre des menus > Masquer/afficher automatiquement la barre des menus > Toujours**. Elle revient tant que la souris touche le haut de l'écran. Pour la retrouver en permanence, choisis **Jamais**.

- Tiens <kbd>⌥</kbd> ou <kbd>⌃</kbd> pour voir les variantes, comme « Tout fermer ».
- Les icônes de droite (autres apps, horloge de macOS) restent dans la barre du haut.
- Les menus sont lus par l'accessibilité, au moment où tu les ouvres. Une app qui n'expose pas ses menus n'affichera rien.

## Widgets image et GIF

Pose sur le bureau des images fixes ou animées : GIF, PNG et PNG animé, JPEG, HEIC, WebP, SVG, PDF, TIFF.

**Ajouter** : **Réglages > Widgets > Ajouter une image ou un GIF…**, ou clic droit sur le dock, ou `widget` dans la recherche. **Coller l'image copiée** reprend une image du presse-papiers ; copie le fichier lui-même pour garder l'animation d'un GIF.

| Geste | Effet |
|---|---|
| Glisser | déplace le widget |
| Tirer le coin bas droit | l'agrandit ou le réduit |
| Clic droit | changer l'image, forme, au-dessus des fenêtres, pause, verrouiller, dupliquer, retirer |
| Déposer une image dessus | la remplace |
| <kbd>⌃</kbd><kbd>⌥</kbd><kbd>W</kbd> | affiche ou masque tous les widgets |

Largeur, arrondi, opacité, contour et forme (d'origine, carrée ou ronde) se règlent dans **Réglages > Widgets**. Un widget verrouillé laisse passer les clics ; on le libère au même endroit.

Bulle garde sa propre copie de l'image : l'original peut être déplacé ou supprimé. Retirer un widget efface cette copie, jamais l'original. Une animation s'arrête quand une fenêtre la recouvre, et si « Réduire les animations » est actif dans macOS.

**Courbe d'un fichier CSV** : une tuile montre la dernière valeur et la courbe d'une colonne. Bulle regarde la date du fichier une fois par minute et ne le relit que s'il a changé.

## Raccourcis clavier

Tous se changent dans **Réglages > Raccourcis**. Les lettres suivent la disposition du clavier, AZERTY compris.

| Raccourci | Action |
|---|---|
| <kbd>⇧</kbd><kbd>⌥</kbd><kbd>Espace</kbd> | recherche |
| <kbd>⌃</kbd><kbd>⌥</kbd><kbd>Espace</kbd> | centre de contrôle |
| <kbd>⌃</kbd><kbd>⌥</kbd><kbd>F</kbd> | menus de l'app, sous le curseur |
| <kbd>⌥</kbd><kbd>⇥</kbd> | sélecteur de fenêtres |
| <kbd>⌃</kbd><kbd>⌥</kbd><kbd>1</kbd> à <kbd>9</kbd> | les neuf premières apps du dock |
| <kbd>⌃</kbd><kbd>⌥</kbd><kbd>V</kbd> | presse-papiers |
| <kbd>⌃</kbd><kbd>⌥</kbd><kbd>A</kbd> | agir sur le texte sélectionné |
| <kbd>⌃</kbd><kbd>⌥</kbd><kbd>N</kbd> | note rapide |
| <kbd>⌃</kbd><kbd>⌥</kbd><kbd>T</kbd> | copier le texte d'une zone |
| <kbd>⌃</kbd><kbd>⌥</kbd><kbd>M</kbd> | couper le micro |
| <kbd>⌃</kbd><kbd>⌥</kbd><kbd>H</kbd> | casque favori |
| <kbd>⌃</kbd><kbd>⌥</kbd><kbd>D</kbd> | bureau |
| <kbd>⌃</kbd><kbd>⌥</kbd><kbd>W</kbd> | afficher ou masquer les widgets |
| <kbd>⌃</kbd><kbd>⌥</kbd><kbd>P</kbd> | Pomodoro |
| <kbd>⌃</kbd><kbd>⌥</kbd> + flèche | moitié gauche, droite, haute ou basse |
| <kbd>⌃</kbd><kbd>⌥</kbd><kbd>U</kbd> <kbd>I</kbd> <kbd>J</kbd> <kbd>K</kbd> | quarts : haut gauche, haut droit, bas gauche, bas droit |
| <kbd>⌃</kbd><kbd>⌥</kbd><kbd>↩</kbd> | tout l'écran |
| <kbd>⌃</kbd><kbd>⌥</kbd><kbd>C</kbd> | centrer |

En haut de **Réglages > Raccourcis**, Bulle signale une combinaison utilisée deux fois ou déjà prise par macOS. Un triangle orange apparaît à côté de chaque raccourci concerné, sur les autres pages aussi.

## Réglages

| Onglet | Contenu |
|---|---|
| **Apparence** | mode (dock complet ou complément), position, taille, loupe, écart, arrondi, ombre, thème (sombre, clair, coloré, accordé au fond d'écran), icônes d'une même couleur, vitesse des animations, éléments près de l'heure, météo, compte à rebours |
| **Profils** | créer, dupliquer, supprimer, règles d'activation, profil de chaque écran |
| **Widgets** | images et GIF du bureau |
| **Fonctions** | masquage, pastilles, points, apps récentes, haptique, aperçus, presse-papiers, son, alertes, concentration |
| **Raccourcis** | tous les raccourcis, neuf premières apps, conflits signalés |
| **Système** | autorisations, consommation, mode léger, relance, export et import, diagnostic |

L'export produit un fichier avec tous les réglages, à reprendre sur un autre Mac. Les widgets et leurs images n'y sont pas.

## Fluidité et consommation

- Le dock s'affiche en premier. Tout le reste (recherche, batterie, réseau, règles) se prépare juste après, par petits morceaux, et une fenêtre n'est créée qu'au moment où tu l'ouvres. Un raccourci pressé tout de suite marche quand même.
- La loupe est calée sur le rafraîchissement de l'écran, jusqu'à 120 Hz, et ne tourne que lorsqu'elle bouge.
- Seules les icônes proches du curseur sont redessinées ; l'heure et les pastilles sont à part.
- Les icônes et les images sont chargées à la taille affichée, et la liste des apps est gardée d'un lancement à l'autre.
- Bulle réagit aux événements de macOS au lieu de tout relire en boucle. Une vérification reste nécessaire toutes les 3 s, 6 s en mode léger, et la liste des fenêtres se lit à l'écart du dessin.
- Bulle interroge macOS directement (recherche de fichiers, réseau, programmes ouverts). Quand un programme externe reste nécessaire, trois au plus tournent en même temps, et trois autres pour les travaux longs.
- Tout s'arrête quand le Mac dort ou que l'écran est verrouillé.
- Le mode léger s'active seul sur batterie.
- « Réduire les animations » de macOS est respecté.

Mesures de la version 6.0, le 29 décembre 2026, sur un MacBook Air à puce Apple, 16 Go de mémoire. La colonne « avant » est la même version avant sa passe d'optimisation, mesurée le même jour :

| | Avant | Maintenant |
|---|---|---|
| Affichage du dock, médiane de huit lancements | 0,46 s | 0,16 s |
| Premier lancement après une installation | 0,63 s | 0,32 s |
| Mémoire, dock seul | 113 Mo | 84 Mo |
| Processeur au repos, trois relevés de 40 s | 0,10 à 0,19 % d'un cœur | 0,13 à 0,16 % d'un cœur |
| Recherche, par lettre tapée (médiane) | 6,5 ms | 2,9 ms |
| Recherche, 95 % des lettres sous | 19 ms | 5,9 ms |
| Taille de `Bulle.app` | 34 Mo | 17 Mo |
| Fichier `.csv` de 500 000 lignes | non mesuré | tracé en 0,17 s, puis 0,8 ms par image pendant un zoom |

Un GIF très long (240 images de 800 × 600) est converti une fois en vidéo, que la puce graphique lit avec 2,2 % d'un cœur, contre 22,4 % sans la conversion. Ces vidéos restent dans le cache de Bulle, 400 Mo au plus.

Jusqu'à la version 5.1.1, macOS gardait une image de plus pour chaque taille prise par l'icône de la recherche sous la loupe : 469 Mo au bout de 34 heures. C'est corrigé dans la 6.0. Ouvrir une centaine de fenêtres laisse encore environ 0,1 Mo, gardé par macOS pour l'essentiel.

Les valeurs en direct sont dans **Réglages > Système** et dans la commande « Coût de chaque fonction ».

Sur Mac Intel, Bulle se compile ; avec Rosetta, les essais passent sauf les extensions, et aucun vrai Mac Intel n'a été essayé.

## Vie privée

Pas de compte, pas de statistiques, pas de serveur propre à Bulle. Les accès web de Bulle sont notés dans un journal, et un réglage coupe toutes les connexions automatiques vers Internet. Les connexions possibles :

| Service | Quand | Ce qui est envoyé |
|---|---|---|
| open-meteo.com | une ville est saisie pour la météo ou le solaire, ou cherchée dans le simulateur | le nom de la ville, puis ses coordonnées |
| ecb.europa.eu | conversion de devises | rien, simple lecture des taux |
| github.com | recherche d'une nouvelle version, à l'ouverture puis une fois par jour (réglable) ; bibliothèques de thèmes et de widgets ; widget « dépôt » | rien, ou le nom du dépôt suivi |
| re.jrc.ec.europa.eu, power.larc.nasa.gov | « solaire 3 kWc Marseille » validé | les coordonnées de la ville et la puissance |
| re.jrc.ec.europa.eu | clic sur « Lire les heures de PVGIS » | les coordonnées arrondies à un kilomètre, l'inclinaison, l'orientation, les pertes et l'année |
| energy-charts.info, opendatasoft.com | widgets et mesures d'électricité allumés | le code du pays |
| meteoalarm.org | un département est choisi pour la vigilance | rien : le département reste sur le Mac |
| thesportsdb.com | une équipe est suivie | le nom de l'équipe |
| suggestqueries.google.com | suggestions de recherche allumées | le texte tapé |
| itunes.apple.com | recherche des nouvelles versions de tes apps, à la demande | le nom technique de chaque app |
| ipinfo.io | clic sur « Mon adresse IP publique » | ton adresse, comme pour tout site |
| doi.org | citation d'un article demandée | le numéro de l'article |
| 1.1.1.1 (Cloudflare) | suivi de la qualité de connexion allumé, ou diagnostic demandé | des paquets de mesure vides |
| captive.apple.com | recherche d'un portail de connexion | rien, simple lecture |
| Flux et adresses que tu ajoutes | widgets « flux » et « donnée » | ce que contient l'adresse |
| Tes autres Mac | copies ou messages partagés allumés, sur le réseau local | le contenu, chiffré avec votre code |
| Ton téléphone | fenêtre « Pont avec mon téléphone » ouverte, sur le réseau local | les fichiers et textes que tu proposes, sans chiffrement, après ton accord sur le Mac |
| Dépôts Git | clic sur « Vérifier en ligne » | ce que Git envoie d'habitude |
| Test de vitesse d'Apple | clic sur le test | l'outil `networkQuality` de macOS |
| Site choisi | recherche web validée | le texte tapé, dans le navigateur |

Fichiers écrits sur le Mac, dans `~/Library/Application Support/Bulle` :

| Fichier | Contenu |
|---|---|
| `apps.json` | liste des apps installées, pour ouvrir la recherche sans attendre |
| `epingles.json` | copies épinglées |
| `note.txt` | note rapide |
| `dispositions.json` | dispositions de fenêtres |
| `icones/` | icônes personnelles |
| `widgets.json`, `widgets/` | widgets et copies de leurs images |
| `taches.json`, `regles.json`, `Fiches/` | tâches, règles, images des fiches |
| `coffre.bulle` | notes secrètes, chiffrées ; s'ouvre avec Touch ID ou ta phrase de secours |
| `ma-signature.bulle` | ta signature, chiffrée avec une clé rangée dans le trousseau |
| `soutenances.json`, `repetitions.json` | plans de soutenance, et les 60 derniers bilans |
| `solaire.json`, `sankey.json` | dernière étude solaire et dernier diagramme ; le fichier de consommation n'y est pas copié |
| `signature/` | certificat local de signature, **à ne jamais partager** |

Les enregistrements, leur note (`.md`) et leur transcription (`.mots.json`) sont dans `Musique/Enregistrements Bulle`. Les réglages sont dans les préférences macOS `local.bulle.dock`. Le mot de passe d'un réseau Wi-Fi est transmis à macOS sans être gardé. La position ne sert qu'à lire le nom des réseaux.

Ce que Bulle lit sur le Mac, à ta demande :

| Lecture sur le Mac | Quand | Ce qui est gardé |
|---|---|---|
| Taille et nom des fichiers | carte du disque lancée | rien, tout disparaît avec la fenêtre |
| Programmes en cours et tâches planifiées de ce Mac | recherche de dossiers de compilation lancée | rien, seulement pour ne pas proposer un dossier utilisé |
| Programmes et fichiers ouverts (`lsof`) | port ou fichier demandé | rien |
| Place des fenêtres | réglage allumé | en mémoire, jusqu'à la fermeture de Bulle |
| Apps qui utilisent le micro | réglage allumé | rien, et Bulle n'écoute pas le son |
| Commandes du mini-terminal | tiroir ouvert | en mémoire, sans les mots de passe ; zsh les écrit aussi dans `~/.zsh_history`, comme dans Terminal |

Le texte sélectionné n'est jamais écrit sur le disque, et les champs de mot de passe ne sont pas lus. Si tu allumes la mini-bulle, Bulle reçoit les clics et le défilement dans les apps de ta liste, et, tant que la bulle est affichée, le fait qu'une touche soit tapée, sans regarder laquelle. Un texte tapé après `base64`, `url`, `json`, `ts`, `regex`, `anonymiser`, `taper`, `typo` ou `enregistrement` n'est pas envoyé aux suggestions du web. Les fichiers reçus du téléphone vont dans Téléchargements ou le dossier choisi.

## Limites connues

- **Nom des réseaux Wi-Fi** : macOS le réserve aux apps autorisées pour la position. Aucun contournement.
- **Partage de connexion de l'iPhone** : pas d'interface publique pour l'activer. Il apparaît dans la liste s'il est déjà actif ; sinon un bouton ouvre les réglages.
- **Concentration** : macOS n'offre pas de commande directe. Bulle lance un raccourci de l'app Raccourcis, à choisir dans les réglages.
- **Mode économie d'énergie** : macOS demande le mot de passe administrateur à chaque changement.
- **Volume par sortie** : macOS le mémorise déjà lui-même, Bulle n'ajoute rien.
- **120 Hz** : seulement sur un écran qui le permet.
- **Fenêtres des autres bureaux et affichage du bureau** : passent par des fonctions privées de macOS, qu'une mise à jour peut casser. Bulle continue alors sans elles.
- **Batterie des accessoires** : seulement ceux qui la communiquent à macOS.
- **Mac Intel** : `./build.sh universel` produit une version pour les deux puces. Elle compile, mais personne ne l'a encore essayée sur un Mac Intel.
- **Fenêtres des autres apps** : impossible de les garder toujours devant ou de les rendre translucides.
- **iPhone et Apple Watch** : leur batterie n'est pas donnée aux apps du Mac.
- **Presse-papiers** : macOS ne dit pas quelle app le lit.
- **Vérification par Apple** : demande un compte développeur payant. Sur un autre Mac, il faut autoriser l'ouverture dans Réglages > Confidentialité et sécurité.
- **App Store** : impossible, à cause des fonctions ci-dessus.
- **Texte sélectionné** : quand une app ne donne pas sa sélection à l'accessibilité, Bulle fait une copie, puis rend le presse-papiers. Il faut alors l'autorisation du presse-papiers. Un fichier « promis » par une app (une pièce jointe glissée, par exemple) ne peut pas être rendu. Une app lente a six secondes pour répondre ; au-delà, sa copie remplacerait la tienne.
- **Anonymisation** : elle reconnaît des formes connues. Elle peut oublier un nom ou une adresse : relis avant d'envoyer.
- **Coller en tapant** : une machine virtuelle doit avoir la même disposition de clavier que le Mac. Les signes absents du clavier (émojis, lettres à touche morte) n'y passent pas.
- **Barre de soutenance** : macOS la cache aux apps qui respectent sa demande. Certaines apps de visio la montrent quand même, et un projecteur en recopie vidéo affiche tout l'écran.
- **Diapos** : Bulle compte les touches. Une animation compte comme une diapo, et un clic de souris ne compte pas. Les flèches de la barre corrigent.
- **Transcription** : il faut la dictée de macOS dans la langue choisie. Elle se trompe sur les noms propres et les termes techniques.
- **Services de macOS** : le calcul de la sélection passe par le raccourci ou la recherche, pas par le menu Services.
- **Signature** : c'est une image. Elle n'a pas la valeur d'une signature électronique certifiée.
- **PDF scannés** : seules les pages sans aucun texte sont lues. Une page qui porte déjà un numéro ou un tampon en texte est laissée telle quelle. L'écriture à la main se lit mal.
- **Tableaux d'un PDF** : les cases sur deux lignes et les titres à cheval sur plusieurs colonnes sont mal rendus. À relire avant de s'en servir.
- **Images d'un PDF** : celles qui utilisent des encres spéciales d'imprimerie ne sont pas lues ; Bulle dit combien.
- **PDF protégé** : la copie garde le même mot de passe. Bulle respecte les interdictions de l'auteur.
- **Données cachées** : ce qui se voit reste (visage, plaque, nom écrit), comme un texte caché sous un rectangle noir ou écrit en blanc, le nom du fichier et la carte de profondeur d'un portrait HEIC. Les notes et les bulles d'aide d'un PDF restent aussi, et Bulle dit combien. La partie rognée d'une page est signalée, pas effacée. Pour un PDF protégé, passe par l'atelier : la version nettoyée n'a plus de mot de passe. Les GIF ne sont pas pris en charge.
- **Pont téléphone** : l'échange se fait sans chiffrement (HTTP), car un certificat local afficherait une alerte sur le téléphone. Sur un Wi-Fi public, quelqu'un du même réseau pourrait le lire, ou se faire passer pour ton téléphone. Prends ton propre Wi-Fi ou le partage de connexion du téléphone.
- **Pont téléphone** : certains Wi-Fi d'école ou d'entreprise empêchent les appareils de se parler. Le partage de connexion du téléphone règle ce cas. Si le pare-feu de macOS est allumé, il peut demander d'autoriser Bulle.
- **Télécommande** : Safari sur iPhone ne permet pas de vibrer, l'écran clignote à la place. La page ne peut pas empêcher le téléphone de se mettre en veille.
- **Solaire sans PVGIS** : un ciel clair multiplié par une part de soleil (75 % au départ, modifiable). C'est un ordre de grandeur. Ses nuages réguliers surestiment l'autoconsommation.
- **Bilan par heure** : les pointes de quelques minutes sont lissées. L'autoconsommation réelle est un peu plus basse.
- **Une seule année de PVGIS à la fois** : la moyenne de toutes ses années est affichée à côté pour comparer.
- **Formes de journée** : simplifiées, sans saison. Une vraie courbe de charge vaut toujours mieux.
- **Argent** : les prix de départ sont des exemples. Bulle n'annonce aucun tarif officiel, et ne compte ni aide, ni impôt.
- **Ombres proches** : PVGIS connaît le relief, pas l'arbre ou l'immeuble d'à côté.
- **Fichiers de mesures** : 400 Mo et 2 millions de lignes au plus. Les dates avec un nom de mois (« 3 mars 2026 ») ne sont pas lues.
- **Changement d'heure** : reconnu seulement selon la règle européenne, si le fichier en porte la trace. Les heures d'été sont alors ramenées à l'heure d'hiver.
- **Jour et mois** : si aucun jour ne dépasse 12, une date comme 03/04/2026 est lue dans l'ordre qui donne la suite la plus continue. À égalité, c'est l'ordre français, ou l'ordre américain avec des heures en AM et PM. Une remarque le dit, et l'ordre se change.
- **Virgule ou milliers** : si rien dans le fichier ne tranche pour `1,532`, Bulle choisit le plus probable et l'écrit. Vérifie-le avant de citer un chiffre.
- **Heure d'un fichier de consommation** : sans décalage écrit, ses heures sont prises à l'heure du lieu. Les dates Unix et les fichiers PVGIS sont en UTC.
- **Fichier de plus d'un an** : quand une date revient, le simulateur garde l'année la plus récente.
- **Fréquences** : avec un pas irrégulier, un pas qui change ou des trous, les valeurs sont interpolées et les pics approchés. C'est écrit sous la figure.
- **Air humide** : gaz parfaits, de -60 à 150 °C. L'eau contenue est donnée environ 0,5 % plus bas que dans les tables qui tiennent compte des gaz réels.
- **Sankey** : 120 étapes et 400 flux au plus.
- **Code de sortie d'un programme suivi** : macOS ne le donne qu'au terminal qui l'a lancé. Pour l'avoir, lance la commande avec `bulle --fini commande`.
- **Ports et fichiers ouverts** : macOS ne montre que tes propres programmes. Un serveur lancé par un autre compte ou par le système reste invisible.
- **Mini-terminal** : un vrai zsh, affiché en texte simple. Pas de couleurs, pas de programmes plein écran comme `vim` ou `top`, pas de complétion avec <kbd>⇥</kbd>. Il garde les 1 500 dernières lignes. Une commande qui écrit sans fin est lue moins vite, pour laisser le processeur libre.
- **Carte du disque** : les dossiers que macOS ferme à Bulle ne sont pas comptés, leur nombre est affiché. Un fichier copié par le Finder partage parfois sa place avec l'original : il est alors compté deux fois. Les instantanés de Time Machine n'apparaissent pas.
- **YAML** : Bulle convertit entre JSON et CSV seulement.
- **Raccourcis des autres apps** : macOS ne les donne pas, Bulle ne peut donc pas les signaler.
- **Écran rebranché** : seules les fenêtres du bureau affiché sont replacées. Une fenêtre fermée puis rouverte est nouvelle pour macOS, sa place est oubliée.
- **Volume d'une app** : une app qui ne joue rien n'a pas de volume à régler, la jauge le dit.

## Dépannage

**Une autorisation est cochée mais ne marche pas.** Réglages > Système > **Réparer…**. À la main, pour l'accessibilité par exemple :

```bash
tccutil reset Accessibility local.bulle.dock
```

**La corbeille reste fermée.** Autorise Bulle à contrôler le Finder dans **Réglages Système > Confidentialité et sécurité > Automatisation**.

**Le dock a disparu.** Pousse le curseur contre le bord de l'écran où il se trouve. S'il est réglé sur « Toujours masqué », c'est normal.

**Un raccourci ne répond pas.** Une autre app l'utilise sans doute. Change-le dans **Réglages > Raccourcis**.

**Bulle revient après « Forcer à quitter ».** La relance après un plantage est active. Ferme Bulle depuis son menu, ou décoche l'option dans **Réglages > Système**. Au bout de trois plantages en dix minutes, elle ne se relance plus.

**Signaler un problème.** **Réglages > Système > Copier le diagnostic** : version, écrans, mémoire et autorisations, sans donnée personnelle.

## Architecture du code

Environ 57 000 lignes, dont 9 000 pour les essais, et aucune bibliothèque externe.

| Fichier | Rôle |
|---|---|
| `main.swift` | démarrage en deux temps, fenêtres, raccourcis, commandes d'essai |
| `Early.swift` | lecture des réglages et des icônes pendant que macOS prépare l'app |
| `AppMenus.swift` | menus du dock, de ses icônes et de la barre en haut |
| `Native.swift` | recherche de fichiers, réseau, programmes ouverts et ping, demandés directement à macOS |
| `Once.swift`, `SmallImage.swift` | expressions compilées une seule fois, images lues à leur taille d'affichage |
| `Core.swift` | animations, rythme commun, messages, processus externes, consommation, relance |
| `Prefs.swift` | réglages enregistrés, raccourcis, export et import |
| `Glass.swift` | verre, thèmes, fond d'écran, panneaux flottants |
| `Dock.swift`, `DockParts.swift`, `DockController.swift` | géométrie de la loupe et dessin, icônes et pastilles, survol et glisser |
| `Profiles.swift` | profils, groupes, séparateurs, modèle du dock |
| `Badges.swift`, `Trash.swift`, `TrashView.swift`, `Folders.swift` | pastilles, corbeille et ses fichiers, dossiers |
| `Arrival.swift` | rangement dans Applications, ouverture avec le Mac, Dock d'Apple |
| `Unfold.swift` | ouverture des panneaux confiée à macOS, sans redessiner le texte |
| `Companion.swift` | mode Complément : place de la pastille à côté du Dock d'Apple, fenêtre d'outils |
| `Windows.swift` | liste, placement et dispositions des fenêtres |
| `Preview.swift`, `Switcher.swift` | aperçu au survol, sélecteur |
| `Control.swift`, `ControlParts.swift` | centre de contrôle, minuteurs, éléments partagés |
| `Power.swift`, `Network.swift`, `Bluetooth.swift`, `Sound.swift` | batterie, réseau, Bluetooth, son |
| `System.swift` | luminosité, musique, fonctions privées de macOS |
| `Launcher.swift`, `Calc.swift`, `Clipboard.swift` | recherche, calculs, presse-papiers |
| `Agenda.swift`, `Extras.swift` | agenda et rappels, météo, devises, note, texte à l'écran, commandes, diagnostic |
| `Island.swift` | messages et étagère en haut de l'écran |
| `Settings.swift` | fenêtre de réglages |
| `Menus.swift` | menus de l'app active dans le dock |
| `Widgets.swift`, `WidgetPanel.swift` | images et GIF posés sur le bureau, leur fenêtre |
| `Registry.swift`, `Opts.swift` | actions écrites en texte, réglages déclarés en une ligne, accès réseau commun, journal |
| `Tiles.swift`, `TileKinds.swift`, `TileFeeds.swift` | horloge, agenda, notes, mesures et autres widgets du bureau, leurs données |
| `Place.swift`, `SwitchPlus.swift` | zones, dispositions, sélecteur, vue de toutes les fenêtres |
| `Science.swift`, `Quantity.swift`, `CalcPlus.swift` | calcul avec unités, électricité, incertitudes, LaTeX |
| `Study.swift`, `StudyPlus.swift`, `PlanPlus.swift` | fiches, rendus, cours, agenda, notes, minuteurs |
| `SafetyPlus.swift` | sauvegardes, mises à jour, mode sans échec, vie privée |
| `CapturePlus.swift`, `Film.swift` | captures, annotations, texte à l'écran, vidéo et GIF |
| `SoundPlus.swift`, `MusicPlus.swift` | égaliseur, micro, sons d'ambiance, musique |
| `AutoPlus.swift`, `MessagePlus.swift` | règles, liens `bulle://`, commande de terminal, messages |
| `AccessPlus.swift` | accessibilité, langues, commande vocale |
| `LabPlus.swift` | mesures, animations allégées, extensions isolées |
| `…Plus.swift` | suite du fichier du même nom |
| `Assistant.swift`, `Find.swift`, `Filing.swift` | assistant, recherche enchaînée, fichiers à deux volets et rangement |
| `Workspace.swift`, `Share.swift`, `ShotPlus.swift` | espaces de travail, bibliothèques, longues captures |
| `Quality.swift`, `Hungry.swift`, `Vault.swift` | qualité de connexion, apps gourmandes, coffre de notes |
| `Anki.swift`, `Zstd.swift`, `Revise.swift`, `Tasks.swift` | paquets Anki, leur décompression, révision au clavier, tâches et Gantt |
| `RuleBlocks.swift`, `Dev.swift` | éditeur de règles à blocs, dépôts Git et serveurs locaux |
| `Selected.swift`, `BoardLoan.swift` | lire et remplacer la sélection d'une autre app, rendre le presse-papiers |
| `SelectionPlus.swift`, `SelectionView.swift`, `SelectionTip.swift` | commandes, fenêtre d'actions, mini-bulle |
| `TextNumbers.swift`, `TextTable.swift`, `TextTypo.swift`, `TextMask.swift`, `TextGuess.swift` | nombres, tableaux, typographie, anonymisation, reconnaissance du contenu |
| `TextThousands.swift`, `TextRefs.swift`, `TextAccounts.swift` | milliers écrits avec des espaces, versions et numéros de figure, comptes et cartes |
| `Explain.swift`, `Typist.swift` | explication locale, frappe lettre par lettre |
| `OralPlan.swift`, `OralLive.swift`, `OralViews.swift`, `OralPlus.swift` | plan et chronomètre, barre, réglage et bilan, commandes |
| `AudioWords.swift`, `AudioListen.swift`, `AudioNotes.swift`, `AudioNotesView.swift` | repères et mots, lecture et transcription, notes, fenêtre |
| `PDFStudio.swift`, `PDFStudioView.swift`, `PDFStudioTabs.swift` | atelier PDF : état, fenêtre, onglets |
| `PDFPages.swift`, `PDFText.swift`, `PDFFigures.swift`, `PDFScratch.swift` | pages et copie écrite, lecture des scans et tableaux, images, copies provisoires |
| `Signature.swift`, `SignatureView.swift` | signature tracée ou lue sur une photo, coffre, fenêtre |
| `HiddenBytes.swift`, `HiddenPhotos.swift`, `HiddenPDF.swift`, `HiddenData.swift` | données cachées des images, des photos d'un PDF et des PDF, fenêtre |
| `PhoneBridge.swift`, `PhoneView.swift` | pont téléphone : état et fenêtre |
| `PhoneServer.swift`, `PhoneLink.swift`, `PhoneHTTP.swift`, `PhonePage.swift` | serveur local, connexions, règles strictes des demandes, page du téléphone |
| `Figures.swift`, `EnergyParts.swift` | axes, courbes, lecture au curseur, export PNG, champs chiffrés |
| `CSVRead.swift`, `CSVShape.swift`, `CSVBytes.swift` | lecture des fichiers de mesures, dates, encodages, changement d'heure |
| `CSVSigns.swift`, `CSVUnits.swift`, `ReadingChoices.swift` | virgule ou point, unités des en-têtes, choix de lecture dans les fenêtres |
| `DataMath.swift`, `LoadMath.swift`, `LoadUnit.swift` | statistiques, fréquences, courbe allégée, courbe de charge, unité et colonne proposées |
| `DataBoard.swift`, `DataFigures.swift`, `DataView.swift`, `DataTile.swift` | fenêtre d'analyse et tuile du bureau |
| `SunPath.swift`, `PVBalance.swift` | position du soleil, PVGIS, batterie, rentabilité |
| `SolarBoard.swift`, `SolarView.swift`, `SolarReport.swift` | simulateur solaire et son rapport |
| `HumidAir.swift`, `AirView.swift` | air humide, échangeurs, diagramme psychrométrique |
| `Sankey.swift`, `SankeyView.swift` | diagramme de Sankey |
| `EnergyLab.swift` | réglages, recherche, commandes et menu des fichiers de cette partie |
| `DevPlus.swift`, `DevJSON.swift`, `DevCSV.swift`, `DevTexts.swift` | outils de code dans la recherche, JSON, CSV, base 64, dates, branches Git |
| `DevLab.swift`, `RegexLab.swift`, `CodeEditor.swift` | fenêtres de conversion et testeur d'expressions régulières |
| `DevPorts.swift`, `Follow.swift` | ports, fichiers retenus, suivi d'un programme |
| `DiskScan.swift`, `DiskMap.swift`, `BuildCleaner.swift`, `BuildTraces.swift` | carte de l'espace disque, dossiers de compilation |
| `DockAudioPlus.swift` | volume à la molette, marques sur les icônes |
| `Drawer.swift`, `MiniTerm.swift` | tiroir et mini-terminal |
| `ScreenReturn.swift`, `KeyClash.swift` | fenêtres d'un écran débranché, raccourcis en conflit |
| `Tests….swift`, `Bench….swift` | tests, essais de clics et mesures, version d'essai seulement |

Trois principes :

1. **Un seul rythme.** `Pulse` déclenche toutes les vérifications périodiques, ralentit sur batterie et s'arrête en veille.
2. **La géométrie est calculée à part.** `DockLayout` ne dépend d'aucune vue ; les tests vérifient que l'icône sous le curseur est toujours la bonne.
3. **Les fonctions privées sont facultatives.** Chacune est cherchée au lancement ; si elle manque, la fonction liée se désactive.

## Compiler, signer, tester

| Commande | Effet |
|---|---|
| `./build.sh` | compile dans `build/Bulle.app`, et garde dans `build/symboles` de quoi lire un rapport de plantage |
| `./build.sh debug` | version d'essai, avec tests et commandes d'essai |
| `./build.sh vite` | version d'essai compilée le plus vite possible |
| `./build.sh universel` | une seule app pour Apple Silicon et Intel |
| `./installe.sh` | compile, installe et ouvre |
| `Outils/publier.sh 4.2 notes.md` | teste, compile, signe et publie une version sur GitHub |
| `Outils/dmg.sh` | fabrique le fichier DMG |
| `Outils/analyse.sh` | cherche secrets, réglages en double, accès réseau non prévus |
| `Outils/orphelins.py` | cherche les fonctions jamais appelées et les réglages sans effet |
| `Bulle --album dossier` | dessine les fenêtres dans des images, sans rien afficher (version d'essai) |
| `Outils/fuites.sh` | suit la mémoire de Bulle pendant quelques minutes |
| `Outils/notes.sh` | note de version à partir des changements |
| `Outils/essais.sh` | tests, clics dans les vraies fenêtres, temps d'ouverture, frappe dans la recherche, loupe, fichiers énormes, dock refait au changement d'écran, mémoire et repos |
| `Outils/bizarre.sh` | envoie des textes abîmés (nombres géants, signes perdus) à tout ce qui lit du texte, et note ce qui plante, bloque ou traîne |
| `Outils/fils.sh` | cherche les données lues et écrites par deux tâches au même instant, avec l'outil d'Apple |
| `Outils/secours.py` | dit si le site connaît la dernière version publiée, et le met à jour avec `--ecrire` |
| `Outils/video.swift` | compose le film du site à partir des images |
| `Outils/etat.py` | met à jour l'état des idées dans `IDEES.md` et `IDEES-2.md` |

Lancer les tests :

```bash
./build.sh debug && build/Bulle.app/Contents/MacOS/Bulle --tests
```

Ils couvrent les calculs, les minuteurs, les règles, la géométrie du dock, neuf formats d'image, plusieurs écrans simulés, les fichiers des anciennes versions, les traductions, cinq dispositions de clavier et l'isolement des extensions. Trois affichages sont comparés à des images de référence, dans `Essais/`. Aucun test ne fait de bruit.

Le fichier `.github/workflows/verifier.yml` lance l'analyse et les tests sur GitHub à chaque envoi de code sur `main`.

**Signature.** macOS rattache les autorisations à la signature. Si `~/Library/Application Support/Bulle/signature` contient le trousseau local, le script s'en sert et les autorisations survivent aux mises à jour. Sinon, la signature est ad hoc et il faut les redonner après chaque compilation. Ce trousseau n'est pas dans le dépôt et ne doit jamais y entrer.

## Désinstaller

1. Si tu avais masqué la barre du haut, remets **Réglages Système > Barre des menus > Masquer/afficher automatiquement** sur **En plein écran uniquement**.
2. Quitte Bulle depuis son menu.
3. Mets `~/Applications/Bulle.app` à la corbeille.
4. Pour effacer aussi les données, supprime `~/Library/Application Support/Bulle`, puis :

```bash
defaults delete local.bulle.dock
```

## La version 4

Elle part des 1000 idées de [IDEES.md](IDEES.md). Ce fichier donne l'état de chacune : faite, faite en partie avec la limite, ou impossible avec la raison. La liste complète des réglages et des commandes est dans [docs/CATALOGUE.md](docs/CATALOGUE.md).

**Tout ce qui change le comportement du Mac est éteint au départ.** Rien ne change donc après la mise à jour, tant que tu n'allumes rien. Le plus simple est de chercher un mot en haut des réglages, par exemple « molette » ou « encoche ».

| Domaine | Exemples |
|---|---|
| Bureau | horloge, agenda, notes, cartes à retourner, météo, mesures, compositions enregistrées |
| Dock | une action par type de clic, deuxième rangée, dock flottant, mini-dock sous le curseur, 7 formes |
| Fenêtres | bords, zones dessinées, mosaïque, paires d'apps, miniature à surveiller |
| Recherche | fautes tolérées, initiales, onglets, conjugaison, émojis en français, mots magiques |
| Calcul | unités gardées, équations, matrices, incertitudes, section de câble, triphasé, Bode |
| Études | cours, rendus, fiches, temps par matière, mode examen, articles, candidatures |
| Captures | annotations, floutage, GIF, vidéo, tableau à l'écran vers Excel |
| Automatisation | règles « quand… alors… », menu circulaire, raccourcis en deux temps, terminal |
| Accessibilité | contraste, daltonisme, police, voix, animations figées, clic unique |
| Extensions | petits programmes JavaScript, sans réseau ni accès aux fichiers : [mode d'emploi](Extensions/LISEZMOI.md) |

### Traductions

L'anglais et l'espagnol sont traduits sur le Mac, puis corrigés en partie à la main. Le créole réunionnais ne couvre qu'environ 75 mots et doit être relu par quelqu'un qui le parle. Tous les textes sont modifiables dans `Langues/`.

## Les 100 idées de la version 3

<details>
<summary>Afficher la liste, avec les cas particuliers</summary>

**Batterie** : 1 pourcentage exact · 2 temps restant · 3 couleur selon le niveau · 4 alertes 20 et 10 % · 5 alerte 80 % · 6 capacité et cycles · 7 puissance en watts · 8 batterie des accessoires · 9 mode économie d'énergie *(mot de passe administrateur)* · 10 courbe sur 24 h

**Réseau** : 11 liste des Wi-Fi *(position)* · 12 réseaux connus, cadenas, signal · 13 nom du réseau *(position)* · 14 saisie du mot de passe · 15 partage de l'iPhone *(sans activation directe)* · 16 débit en direct · 17 test de vitesse · 18 copie de l'IP · 19 VPN · 20 alerte de coupure

**Bluetooth et son** : 21 liste des appareils · 22 sortie du son · 23 micro · 24 casque favori au clavier · 25 volume par app *(enregistrement audio)* · 26 volume à la molette · 27 micro coupé au clavier · 28 volume par sortie *(déjà fait par macOS)* · 29 casque automatique · 30 affichage du volume

**Fluidité** : 31 jusqu'à 120 Hz *(selon l'écran)* · 32 dessin limité aux icônes proches · 33 heure et pastilles à part · 34 recherche préparée d'avance · 35 rebond naturel · 36 icônes qui s'écartent · 37 aperçu qui glisse d'une app à l'autre · 38 haptique · 39 réduction des animations · 40 vitesse réglable

**Optimisation** : 41 réaction aux événements · 42 idem pour les fenêtres qui recouvrent · 43 pause en veille · 44 mode léger · 45 icônes à la bonne taille · 46 miniatures réutilisées · 47 pastilles lues moins souvent · 48 liste d'apps gardée · 49 dossiers en direct · 50 consommation affichée

**Dock** : 51 séparateurs · 52 côtés de l'écran · 53 groupes · 54 un point par fenêtre · 55 clic du milieu · 56 molette entre fenêtres · 57 apps récentes · 58 icônes personnelles · 59 retrait en glissant dehors · 60 dock par écran

**Fenêtres** : 61 fermer depuis l'aperçu · 62 réduire et plein écran · 63 voir en grand · 64 placement par le menu · 65 moitiés et quarts · 66 dispositions · 67 autres bureaux *(fonction privée)* · 68 aperçu en direct · 69 aperçu pendant un glisser · 70 bureau *(fonction privée)*

**Recherche et presse-papiers** : 71 devises · 72 commandes · 73 dictionnaire · 74 sites · 75 fichiers récents · 76 aperçu avec Espace · 77 images et fichiers copiés · 78 textes épinglés · 79 collage direct · 80 constantes et dernier résultat

**Travail** : 81 minuteurs et Pomodoro · 82 profil automatique · 83 rejoindre une visio · 84 agenda du jour · 85 compte à rebours · 86 note rapide · 87 rappels · 88 météo · 89 texte à l'écran · 90 concentration *(par un raccourci)*

**Apparence et fiabilité** : 91 thèmes · 92 couleur du fond d'écran · 93 arrondi, ombre, écart · 94 éléments près de l'heure · 95 icônes teintées · 96 export et import · 97 relance après plantage · 98 diagnostic · 99 raccourcis modifiables · 100 réparation des autorisations

</details>

## Historique

- **6.0.2** (31 décembre 2026) : premiers retours d'utilisateurs. La corbeille montre ses fichiers et les remet sur le bureau ou ailleurs. L'accueil propose de ranger Bulle dans Applications, de l'ouvrir avec le Mac et de ne pas recouvrir le Dock d'Apple. En option, le mode Complément garde le Dock d'Apple et réduit Bulle à une pastille qui ouvre ses outils. Chaque ouverture de la recherche gardait environ 0,5 Mo en mémoire : le texte n'est plus redessiné pendant l'ouverture des panneaux. Une nouvelle mesure refait les gestes du quotidien et vérifie que la mémoire ne monte plus.
- **6.0.1** (30 décembre 2026) : quand un écran était branché, débranché ou réglé, d'anciens docks pouvaient rester en mémoire. Ils sont maintenant libérés en entier. Un nouvel essai refait le dock douze fois et vérifie qu'il n'en reste rien.
- **6.0** (29 décembre 2026) : sept nouveautés, toutes à lancer soi-même. Agir sur le texte sélectionné, atelier PDF, pont avec le téléphone, énergie et mesures (fichiers `.csv`, solaire, air humide, Sankey), répétition de soutenance et notes reliées au son, outils de code et carte du disque, volume par app sur son icône, tiroir et fenêtres remises à leur place quand un écran revient. Raccourcis en conflit signalés. Le dock s'affiche presque trois fois plus vite (0,16 s au lieu de 0,46 s), prend un quart de mémoire en moins, et la mémoire ne grossit plus quand la loupe bouge.
- **5.2** (27 décembre 2026) : la recherche trouve les apps sous tous leurs noms, en français, en anglais et avec des mots courants (« settings », « paramètres » ou « sys pref » pour Réglages Système), même avec une faute. Les apps passent devant les émojis, le Finder et Trousseaux d'accès se trouvent aussi. Une app installée pendant que Bulle tourne se trouve sans la relancer. Un défaut rare qui pouvait faire quitter Bulle toute seule est corrigé. Le haut des pages de réglages s'affiche un peu plus vite.
- **5.1.1** (27 décembre 2026) : les barres de musique ne font plus travailler le processeur, même centre de contrôle fermé (15 % mesurés avant), et une app de musique fermée n'est plus affichée en lecture.
- **5.1** (27 décembre 2026) : solidité et légèreté. Résoudre une équation dans la recherche ne fige plus l'app (4,6 s avant, 0,03 s maintenant). Une dizaine de saisies absurdes ou de fichiers abîmés qui la faisaient quitter sont réparés. Au repos, plus aucun programme lancé toutes les 5 s, presse-papiers endormi avec l'écran, tâches de la minute jamais faites deux fois.
- **5.0** (26 décembre 2026) : 54 des 61 idées prioritaires de [IDEES-2.md](IDEES-2.md). Assistant, espaces de travail, thèmes et widgets partagés, tâches et Gantt, paquets Anki, règles à blocs, coffre de notes, dépôts Git.
- **4.3** (26 décembre 2026) : batterie et nom des écouteurs corrigés.
- **4.2** (26 décembre 2026) : mises à jour sans compte ni outil à installer.
- **4.1** (26 décembre 2026) : mises à jour depuis Bulle, sorties de son inutilisables masquées.
- **4.0** (26 décembre 2026) : les 1000 idées de [IDEES.md](IDEES.md), avec leur état réel.
- **3.2** (26 décembre 2026) : widgets image et GIF.
- **3.1** (26 décembre 2026) : menus de l'app dans le dock, survol des sous-menus corrigé.
- **3.0** (25 décembre 2026) : les 100 idées ci-dessus.
- **2.0** : profils, sélecteur de fenêtres, presse-papiers, agenda, étagère, calculs, miniatures.
- **1.0** : dock en verre, loupe, recherche, centre de contrôle, dossiers, corbeille.

## Licence

Copyright (C) 2026 Nathan Mourat. Bulle est distribué sous licence [GNU GPL v3](LICENSE) : tu peux l'utiliser, le modifier et le partager. Si tu distribues une version, modifiée ou non, son code source doit être fourni sous la même licence. Bulle est fourni sans aucune garantie.
