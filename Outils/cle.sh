#!/bin/zsh
# Clé de signature de Bulle.
#   Outils/cle.sh empreinte          empreinte de la clé actuelle, à annoncer dans Info.plist (BulleClesSuivantes)
#   Outils/cle.sh reprendre <dmg>    remet sur ce Mac une copie faite par Bulle (« Copier la clé de signature… »)
# Pour changer de clé : publier d'abord une version signée par l'ancienne, avec l'empreinte de la nouvelle dans
# BulleClesSuivantes, attendre que les Bulle installées l'aient reçue, puis signer avec la nouvelle.
# macOS redemande alors une fois les autorisations de Bulle.
set -e
sig="$HOME/Library/Application Support/Bulle/signature"
case $1 in
  empreinte) security find-certificate -p "$sig/bulle.keychain-db" | openssl x509 -outform der | shasum -a 256 | cut -d' ' -f1 ;;
  reprendre)
    [[ -f $2 ]] || { echo "Fichier introuvable"; exit 1; }
    [[ ! -e "$sig/bulle.keychain-db" ]] || { echo "Une clé est déjà sur ce Mac : rien n'est remplacé."; exit 1; }
    m=$(mktemp -d); hdiutil attach -readonly -nobrowse -mountpoint "$m" "$2" > /dev/null
    trap 'hdiutil detach "$m" > /dev/null; rmdir "$m"' EXIT
    mkdir -p "$sig"; cp "$m"/* "$sig"/; chmod 600 "$sig"/*; echo "Clé remise en place." ;;
  *) sed -n '2,8p' "$0"; exit 1 ;;
esac
