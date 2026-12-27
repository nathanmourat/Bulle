<h1 align="center">Bulle</h1>
<p align="center">Un dock en verre pour Mac : loupe liquide, recherche, centre de contrôle, fenêtres et outils de travail.<br>
Écrit en Swift et SwiftUI, sans aucune dépendance.</p>

<p align="center">Version 5.1.1 · macOS 26 ou plus récent · Mac Apple Silicon (Intel : compilé, non essayé) · français, anglais, espagnol</p>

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
8. [Les fenêtres](#les-fenêtres)
9. [Travail et cours](#travail-et-cours)
10. [Menus de l'app dans le dock](#menus-de-lapp-dans-le-dock)
11. [Widgets image et GIF](#widgets-image-et-gif)
12. [Raccourcis clavier](#raccourcis-clavier)
13. [Réglages](#réglages)
14. [Fluidité et consommation](#fluidité-et-consommation)
15. [Vie privée](#vie-privée)
16. [Limites connues](#limites-connues)
17. [Dépannage](#dépannage)
18. [Architecture du code](#architecture-du-code)
19. [Compiler, signer, tester](#compiler-signer-tester)
20. [Désinstaller](#désinstaller)
21. [La version 4](#la-version-4)
22. [Les 100 idées de la version 3](#les-100-idées-de-la-version-3)
23. [Historique](#historique)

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

Pour que Bulle s'ouvre avec le Mac : icône à bulles dans la barre des menus, puis **Lancer à l'ouverture de session**.

### Mises à jour

Bulle cherche une nouvelle version à l'ouverture, puis une fois par jour. S'il y en a une, un message le dit. Un clic sur **Installer et relancer** suffit : elle télécharge la version, la vérifie, se remplace et se rouvre. Rien ne s'installe sans ce clic.

- **Chercher soi-même** : clic droit sur le dock > **Chercher une mise à jour…**, ou « mise à jour » dans la recherche.
- **Revenir en arrière** : **Réglages > Fiabilité et vie privée > Version précédente**. Les réglages sont sauvegardés avant chaque installation.
- **Sécurité** : une app abîmée, modifiée, signée par quelqu'un d'autre ou d'une autre version que celle annoncée est refusée, et la Bulle en place ne change pas.
- **Aucun compte** n'est demandé : Bulle lit les versions publiées ici.

## Premier lancement et autorisations

Bulle fonctionne sans aucune autorisation. Chacune débloque une partie précise :

| Autorisation | Ce qu'elle débloque | Sans elle |
|---|---|---|
| Accessibilité | liste et placement des fenêtres, pastilles, collage direct, volume affiché par Bulle | ces fonctions restent inactives |
| Enregistrement de l'écran | miniatures des fenêtres | l'aperçu montre seulement les titres |
| Position | **nom** des réseaux Wi-Fi (règle de macOS) | le Wi-Fi s'allume et se coupe, sans liste |
| Bluetooth | activer, connecter, déconnecter | pas de liste d'appareils |
| Calendrier | prochain événement, agenda du jour | rien n'est affiché |
| Rappels | rappels du jour | rien n'est affiché |
| Presse-papiers | historique des copies | pas d'historique |
| Enregistrement audio du système | volume par app | le volume général marche toujours |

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
| Molette près de l'heure | règle le volume |
| Glisser une icône | la déplace ; hors du dock, la retire |
| Déposer un fichier sur une app | l'ouvre avec cette app |
| Déposer un fichier sur la corbeille | le met à la corbeille |

### Organisation

- **Séparateurs et groupes** : clic droit sur une app épinglée. Un groupe rassemble plusieurs apps sous une seule icône.
- **Dossiers** : leur contenu s'ouvre au-dessus du dock et se met à jour tout seul.
- **Profils** : plusieurs jeux d'apps et de dossiers, par exemple « Cours » et « Perso ». Un profil peut s'activer selon l'heure, le jour ou le réseau Wi-Fi.
- **Un dock par écran** : chaque écran peut avoir son propre profil.
- **Icônes personnelles** : remplace l'icône d'une app dans Bulle. L'app elle-même n'est pas touchée.
- **Points** : un point par fenêtre ouverte, et la pastille rouge des notifications.
- **Position** : en bas, à gauche ou à droite.
- **Masquage** : jamais, quand une fenêtre recouvre le dock, ou toujours.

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
| `100 °C en °F` | `212 °F` |
| `100 eur en usd` | la conversion au taux du jour de la BCE |
| `5*g` | `49,03325` (constantes physiques) |
| `ans/2` ou `rep/2` | la moitié du dernier résultat |
| `12 min pâtes` | un minuteur de 12 minutes nommé « pâtes » |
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

## Réglages

| Onglet | Contenu |
|---|---|
| **Apparence** | position, taille, loupe, écart, arrondi, ombre, thème (sombre, clair, coloré, accordé au fond d'écran), icônes d'une même couleur, vitesse des animations, éléments près de l'heure, météo, compte à rebours |
| **Profils** | créer, dupliquer, supprimer, règles d'activation, profil de chaque écran |
| **Widgets** | images et GIF du bureau |
| **Fonctions** | masquage, pastilles, points, apps récentes, haptique, aperçus, presse-papiers, son, alertes, concentration |
| **Raccourcis** | tous les raccourcis, neuf premières apps |
| **Système** | autorisations, consommation, mode léger, relance, export et import, diagnostic |

L'export produit un fichier avec tous les réglages, à reprendre sur un autre Mac. Les widgets et leurs images n'y sont pas.

## Fluidité et consommation

- La loupe est calée sur le rafraîchissement de l'écran, jusqu'à 120 Hz, et ne tourne que lorsqu'elle bouge.
- Seules les icônes proches du curseur sont redessinées ; l'heure et les pastilles sont à part.
- Les icônes sont chargées à la taille affichée, les miniatures réutilisées pendant 5 s, la liste des apps gardée d'un lancement à l'autre.
- Bulle réagit aux événements de macOS au lieu de tout relire en boucle. Une vérification reste nécessaire toutes les 2 s, 4 s en mode léger.
- Tout s'arrête quand le Mac dort ou que l'écran est verrouillé.
- Le mode léger s'active seul sur batterie.
- « Réduire les animations » de macOS est respecté.

Mesures de la version 4.0 sur un MacBook Air à puce Apple, 16 Go de mémoire :

| | |
|---|---|
| Ouverture | 0,40 à 0,48 s (trois essais) |
| Mémoire, dock seul | 108 Mo |
| Processeur au repos | 0,2 à 0,5 % d'un cœur |
| GIF très long (240 images de 800 × 600) | + 8 Mo, contre + 105 Mo sans la conversion en vidéo |
| Fuites de mémoire | aucune trouvée par l'outil `leaks` |

Les valeurs en direct sont dans **Réglages > Système** et dans la commande « Coût de chaque fonction ».

Un GIF long est converti une fois en vidéo, que la puce graphique lit presque sans mémoire. Ces vidéos restent dans le cache de Bulle, 400 Mo au plus. Sur Mac Intel, Bulle se compile ; avec Rosetta, les essais passent sauf les extensions, et aucun vrai Mac Intel n'a été essayé.

## Vie privée

Pas de compte, pas de statistiques, pas de serveur propre à Bulle. Les accès web de Bulle sont notés dans un journal, et un réglage coupe toutes les connexions automatiques vers Internet. Les connexions possibles :

| Service | Quand | Ce qui est envoyé |
|---|---|---|
| open-meteo.com | une ville est saisie pour la météo ou le solaire | le nom de la ville, puis ses coordonnées |
| ecb.europa.eu | conversion de devises | rien, simple lecture des taux |
| github.com | recherche d'une nouvelle version, à l'ouverture puis une fois par jour (réglable) ; bibliothèques de thèmes et de widgets ; widget « dépôt » | rien, ou le nom du dépôt suivi |
| re.jrc.ec.europa.eu, power.larc.nasa.gov | calcul de production solaire demandé | les coordonnées de la ville et la puissance |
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
| `signature/` | certificat local de signature, **à ne jamais partager** |

Les réglages sont dans les préférences macOS `local.bulle.dock`. Le mot de passe d'un réseau Wi-Fi est transmis à macOS sans être gardé. La position ne sert qu'à lire le nom des réseaux.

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

## Dépannage

**Une autorisation est cochée mais ne marche pas.** Réglages > Système > **Réparer…**. À la main, pour l'accessibilité par exemple :

```bash
tccutil reset Accessibility local.bulle.dock
```

**Le dock a disparu.** Pousse le curseur contre le bord de l'écran où il se trouve. S'il est réglé sur « Toujours masqué », c'est normal.

**Un raccourci ne répond pas.** Une autre app l'utilise sans doute. Change-le dans **Réglages > Raccourcis**.

**Bulle revient après « Forcer à quitter ».** La relance après un plantage est active. Ferme Bulle depuis son menu, ou décoche l'option dans **Réglages > Système**. Au bout de trois plantages en dix minutes, elle ne se relance plus.

**Signaler un problème.** **Réglages > Système > Copier le diagnostic** : version, écrans, mémoire et autorisations, sans donnée personnelle.

## Architecture du code

Environ 30 000 lignes, aucune bibliothèque externe.

| Fichier | Rôle |
|---|---|
| `main.swift` | démarrage, fenêtres, menus, raccourcis, commandes d'essai |
| `Core.swift` | animations, rythme commun, messages, processus externes, consommation, relance |
| `Prefs.swift` | réglages enregistrés, raccourcis, export et import |
| `Glass.swift` | verre, thèmes, fond d'écran, panneaux flottants |
| `Dock.swift` | géométrie de la loupe, dessin, survol, glisser |
| `Profiles.swift` | profils, groupes, séparateurs, modèle du dock |
| `Badges.swift`, `Trash.swift`, `Folders.swift` | pastilles, corbeille, dossiers |
| `Windows.swift` | liste, placement et dispositions des fenêtres |
| `Preview.swift`, `Switcher.swift` | aperçu au survol, sélecteur |
| `Control.swift` | centre de contrôle, minuteurs |
| `Power.swift`, `Network.swift`, `Bluetooth.swift`, `Sound.swift` | batterie, réseau, Bluetooth, son |
| `System.swift` | luminosité, musique, fonctions privées de macOS |
| `Launcher.swift`, `Calc.swift`, `Clipboard.swift` | recherche, calculs, presse-papiers |
| `Agenda.swift`, `Extras.swift` | agenda et rappels, météo, devises, note, texte à l'écran, commandes, diagnostic |
| `Island.swift` | messages et étagère en haut de l'écran |
| `Settings.swift` | fenêtre de réglages |
| `Menus.swift` | menus de l'app active dans le dock |
| `Widgets.swift` | images et GIF posés sur le bureau |
| `Registry.swift`, `Opts.swift` | actions écrites en texte, réglages déclarés en une ligne, accès réseau commun, journal |
| `Tiles.swift` | horloge, agenda, notes, mesures et autres widgets du bureau |
| `Place.swift`, `SwitchPlus.swift` | zones, dispositions, sélecteur, vue de toutes les fenêtres |
| `Science.swift`, `CalcPlus.swift` | calcul avec unités, électricité, incertitudes, LaTeX |
| `Study.swift`, `StudyPlus.swift`, `PlanPlus.swift` | fiches, rendus, cours, agenda, notes, minuteurs |
| `SafetyPlus.swift` | sauvegardes, mises à jour, mode sans échec, vie privée |
| `CapturePlus.swift` | captures, annotations, vidéo, texte à l'écran |
| `AutoPlus.swift`, `MessagePlus.swift` | règles, liens `bulle://`, commande de terminal, messages |
| `AccessPlus.swift` | accessibilité, langues, commande vocale |
| `LabPlus.swift` | mesures, animations allégées, extensions isolées |
| `…Plus.swift` | suite du fichier du même nom |
| `Assistant.swift`, `Find.swift`, `Filing.swift` | assistant, recherche enchaînée, fichiers à deux volets et rangement |
| `Workspace.swift`, `Share.swift`, `ShotPlus.swift` | espaces de travail, bibliothèques, longues captures |
| `Quality.swift`, `Hungry.swift`, `Vault.swift` | qualité de connexion, apps gourmandes, coffre de notes |
| `Anki.swift`, `Zstd.swift`, `Revise.swift`, `Tasks.swift` | paquets Anki, leur décompression, révision au clavier, tâches et Gantt |
| `RuleBlocks.swift`, `Dev.swift` | éditeur de règles à blocs, dépôts Git et serveurs locaux |
| `Tests.swift`, `Bench.swift` | tests, essais de clics et mesures, version d'essai seulement |

Trois principes :

1. **Un seul rythme.** `Pulse` déclenche toutes les vérifications périodiques, ralentit sur batterie et s'arrête en veille.
2. **La géométrie est calculée à part.** `DockLayout` ne dépend d'aucune vue ; les tests vérifient que l'icône sous le curseur est toujours la bonne.
3. **Les fonctions privées sont facultatives.** Chacune est cherchée au lancement ; si elle manque, la fonction liée se désactive.

## Compiler, signer, tester

| Commande | Effet |
|---|---|
| `./build.sh` | compile dans `build/Bulle.app` |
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
| `Outils/essais.sh` | tests, clics dans les vraies fenêtres, temps d'ouverture, mémoire et repos |
| `Outils/bizarre.sh` | envoie des textes abîmés (nombres géants, signes perdus) à tout ce qui lit du texte, et note ce qui plante, bloque ou traîne |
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
