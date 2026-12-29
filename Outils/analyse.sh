#!/bin/zsh
# Vérifie le code sans le lancer. Sort en erreur si un point important ne va pas.
cd "${0:A:h}/.."
ko=0; dit() { echo "$1"; ko=1; }
double=$(grep -ohE '\b(tog|num|pick|field|rows|hue)\("[^"]+"' Sources/*.swift | sed -E 's/.*\("//; s/"//' | sort | uniq -d)
[[ -z $double ]] || dit "Réglages en double : $double"
secret=$(git grep -nIE '(BEGIN [A-Z ]*PRIVATE KEY|ghp_[A-Za-z0-9]{30}|AKIA[A-Z0-9]{16}|xox[bp]-)' -- . ':!Outils/analyse.sh' || true)
[[ -z $secret ]] || dit "Secret possible : $secret"
git ls-files | grep -E '\.(keychain-db|p12|pem|key)$|mot-de-passe' && dit "Fichier de signature suivi par git"
# ns.adobe.com : signature de notes XMP, jamais visitée. PhoneServer : adresse du pont vers le téléphone, sur le réseau local.
http=$(grep -nE '"http://' Sources/*.swift | grep -vE '^Sources/Tests|localhost|127\.0\.0\.1|w3\.org|hasPrefix|captive|192\.168|ns\.adobe\.com|^Sources/PhoneServer\.swift:[0-9]+:.*"http://\\\(ip\):\\\(port\)' || true)
[[ -z $http ]] || echo "À vérifier, adresses sans chiffrement :\n$http" | cut -c1-200
direct=$(grep -nE 'URLSession\.shared' Sources/*.swift | grep -vE 'Opts\.swift|NetPlus\.swift|vérifié|Accept' || true)
[[ -z $direct ]] || echo "À vérifier, accès réseau hors de Web :\n$direct" | cut -c1-200
python3 Outils/orphelins.py || ko=1
v=$(plutil -extract CFBundleShortVersionString raw Info.plist); grep -q "version: '$v'" docs/js/versions.js || echo "À vérifier, le site ne connaît pas encore la version $v : Outils/secours.py --ecrire"
for f in Langues/*.strings; do plutil -lint -s "$f" || dit "$f illisible"; done
plutil -lint -s Info.plist || dit "Info.plist illisible"
echo "$(cat Sources/*.swift | wc -l | tr -d ' ') lignes, $(ls Sources | wc -l | tr -d ' ') fichiers, $(grep -oE '\b(tog|num|pick|field|rows|hue)\("' Sources/*.swift | wc -l | tr -d ' ') réglages"
(( ko )) && exit 1; echo "Analyse : rien d'important"
