#!/bin/zsh
# Publie une version de Bulle sur GitHub : Outils/publier.sh 4.2 notes.md
# Change le numéro, analyse, teste, compile, signe, enregistre, envoie. S'arrête à la première erreur, avant tout envoi.
# À lancer sur ce Mac : la signature n'est jamais sur GitHub, et Bulle refuse une mise à jour signée autrement.
set -e
cd "${0:A:h}/.."
v=$1; notes=${2:A}
[[ $v =~ '^[0-9]+(\.[0-9]+)+$' && -f $notes ]] || { echo "Usage : Outils/publier.sh 4.2 notes.md"; exit 1; }
repo=$(plutil -extract BulleRepo raw Info.plist); now=$(plutil -extract CFBundleShortVersionString raw Info.plist)
[[ $(git branch --show-current) == main && -z $(git status --porcelain) ]] || { echo "Il faut être sur main, sans changement en attente."; exit 1; }
git fetch -q --tags origin; [[ $(git rev-list --count HEAD..origin/main) == 0 ]] || { echo "GitHub a des changements que tu n'as pas."; exit 1; }
[[ -z $(git tag -l "v$v") ]] || { echo "La version $v existe déjà."; exit 1; }
[[ $v != $now && $(printf '%s\n' $v $now | sort -V | tail -1) == $v ]] || { echo "La version $v n'est pas plus récente que $now."; exit 1; }

plutil -replace CFBundleShortVersionString -string "$v" Info.plist
plutil -replace CFBundleVersion -string $(($(plutil -extract CFBundleVersion raw Info.plist) + 1)) Info.plist
trap 'git checkout -q Info.plist; echo "Arrêté : rien n'"'"'a été publié."' ZERR
mkdir -p build; Outils/analyse.sh > build/analyse.log 2>&1 & a=$!
./build.sh vite > build/publier.log 2>&1
wait $a || { cat build/analyse.log; false; }
tail -1 build/analyse.log; Outils/essais.sh
./build.sh > build/publier.log 2>&1
codesign -d -r- build/Bulle.app 2>&1 | grep -q "certificate leaf" || { echo "Signature locale absente."; false; }
codesign --verify --strict build/Bulle.app
Outils/dmg.sh > /dev/null; rm -f "build/Bulle-$v.zip"; ditto -c -k --keepParent build/Bulle.app "build/Bulle-$v.zip"
git commit -q -m "Version $v

Co-Authored-By: Claude Opus 5.6 <noreply@anthropic.com>" Info.plist
trap - ZERR
git tag "v$v"; git push -q origin main "v$v"
gh release create "v$v" "build/Bulle-$v.dmg" "build/Bulle-$v.zip" --repo "$repo" --title "Bulle $v" --notes-file "$notes"
# Le site garde une copie des chiffres de la dernière version, pour les jours où GitHub ne répond pas.
if Outils/secours.py --ecrire; then
  git commit -q -m "Site : version $v

Co-Authored-By: Claude Opus 5.6 <noreply@anthropic.com>" docs/js/versions.js; git push -q origin main
else
  echo "Version publiée, mais le site n'est pas à jour : relance Outils/secours.py --ecrire, puis envoie docs/js/versions.js."
fi
