# Bulle pour Windows et Linux

Le même esprit que [Bulle pour Mac](../README.md), réécrit en Rust pour les PC : un dock en verre avec loupe, une recherche et des outils de travail. Le programme pèse 12 Mo sur Windows, 17 Mo sur Linux, et n'a besoin de rien d'autre.

> Version 1.0 en essai : [installateurs et liste de ce qui n'est pas testé](https://github.com/nathanmourat/Bulle/releases/tag/pc-v1.0.0).

## Ce qu'elle fait

- **Dock** : loupe, apps épinglées et ouvertes, dossiers, corbeille, musique, batterie, Wi-Fi, horloge, masquage automatique, 10 thèmes.
- **Recherche** : apps, fichiers, calculs avec unités, commandes, web.
- **Centre de contrôle** : son, luminosité, Wi-Fi, Bluetooth, musique, veille, arrêt.
- **Outils** : copies, minuteurs, notes, captures, calendrier, widgets avec images et GIF.
- **Travail** : tâches en liste ou en Gantt, séances proposées selon les heures libres, fiches de révision et paquets Anki.
- Français, anglais, espagnol.

Pas encore là, contrairement au Mac : l'éditeur de règles, les espaces de travail et l'assistant.

## Installer

| Système | Fichier |
|---|---|
| Windows 10 et 11 | `Bulle-…-Windows.exe`, sans droits d'administration |
| Ubuntu 22.04, Debian 12, Mint 21 et plus récents | `bulle_…_amd64.deb` |
| Fedora | `bulle-….x86_64.rpm` |
| Autres distributions | `Bulle-…-x86_64.AppImage`, ou l'archive `.tar.gz` |

L'installateur Windows n'est pas signé : au premier lancement, Windows peut afficher « Windows a protégé votre ordinateur ».

## Raccourcis

| Touches | Action | Commande |
|---|---|---|
| Ctrl + Alt + Espace | Recherche | `bulle --recherche` |
| Ctrl + Alt + V | Copies | `bulle --copies` |
| Ctrl + Alt + S | Capturer une zone | `bulle --capture` |
| Ctrl + Alt + D | Cacher ou montrer le dock | `bulle --dock` |

Si une touche ne répond pas, crée un raccourci dans les réglages du système avec la commande de droite.

## Limites

- **Linux avec Wayland** (réglage normal de GNOME et de KDE) : le système empêche une app de voir certaines fenêtres, de rester toujours devant et de prendre des raccourcis partout. Une session X11 lève ces limites.
- La luminosité se règle seulement si l'écran le permet.
- PC Intel et AMD 64 bits seulement.

## Vie privée

Tout reste sur le PC, dans `%LOCALAPPDATA%\Bulle` ou `~/.local/share/Bulle`. Bulle contacte GitHub une fois par jour pour les mises à jour, ce qui se coupe dans les réglages. Les mots de passe marqués par un gestionnaire ne sont pas gardés dans les copies. Le mot de passe du Wi-Fi est demandé par le système, jamais par Bulle.

## Construire et vérifier

```bash
cargo build --release
./verif.sh                  # essais, puis vérification du code Linux et Windows depuis un Mac
./album.sh /tmp/album       # dessine toutes les fenêtres avec des données inventées
paquets/linux.sh target/release/bulle 1.0.0 sortie
```

`bulle --diagnostic` écrit ce que Bulle sait faire sur le PC, sans aucun nom de fichier, de fenêtre ni de réseau.
