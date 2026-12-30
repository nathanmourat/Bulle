#!/bin/zsh
# Compile Bulle.app.
#   ./build.sh          version à installer, optimisée
#   ./build.sh debug    version d'essai, optimisée, avec les essais
#   ./build.sh universel  version à installer, pour Mac Apple Silicon et Intel (macOS 26)
#   ./build.sh vite     version d'essai rapide : seuls les fichiers modifiés sont recompilés
set -e
cd "${0:A:h}"
flags=(-O -wmo -num-threads 8); [[ "$1" == debug ]] && flags+=(-D DEBUG)
rm -rf build/Bulle.app; mkdir -p build/Bulle.app/Contents/{MacOS,Resources}
common=(-swift-version 5 -enable-bare-slash-regex -target arm64-apple-macosx26.0 -module-name Bulle)
if [[ "$1" == vite ]]; then
  mkdir -p build/objets
  { echo '{"": {"swift-dependencies": "build/objets/module.swiftdeps"}'
    for f in Sources/*.swift; do n=${f:t:r}; echo ", \"$f\": {\"object\": \"build/objets/$n.o\", \"swift-dependencies\": \"build/objets/$n.swiftdeps\"}"; done
    echo '}'; } > build/objets/carte.json
  swiftc -Onone -D DEBUG -incremental -enable-batch-mode -j 8 -output-file-map build/objets/carte.json $common Sources/*.swift -o build/Bulle.app/Contents/MacOS/Bulle
elif [[ "$1" == universel ]]; then
  mkdir -p build/puces
  for a in arm64 x86_64; do swiftc $flags ${common/arm64-/$a-} Sources/*.swift -o build/puces/$a & done; wait
  lipo -create build/puces/arm64 build/puces/x86_64 -output build/Bulle.app/Contents/MacOS/Bulle
else
  swiftc $flags $common Sources/*.swift -o build/Bulle.app/Contents/MacOS/Bulle
fi
# Les noms internes ne servent qu'à lire un rapport de plantage : l'app part sans eux, deux fois plus légère, et la version complète reste ici.
if [[ "$1" != debug && "$1" != vite ]]; then
  mkdir -p build/symboles; cp build/Bulle.app/Contents/MacOS/Bulle build/symboles/Bulle
  strip -x build/Bulle.app/Contents/MacOS/Bulle
fi
cp Info.plist build/Bulle.app/Contents/
plutil -replace BulleDate -string "$(date +%d/%m/%Y)" build/Bulle.app/Contents/Info.plist
cp README.md LICENSE build/Bulle.app/Contents/Resources/
cp -R Partage build/Bulle.app/Contents/Resources/
for l in Langues/*.strings; do d=build/Bulle.app/Contents/Resources/${l:t:r}.lproj; mkdir -p $d; cp $l $d/Localizable.strings; done; mkdir -p build/Bulle.app/Contents/Resources/fr.lproj; echo "/* textes écrits dans le code */" > build/Bulle.app/Contents/Resources/fr.lproj/Localizable.strings
if [[ "$1" == debug || "$1" == vite ]]; then
  plutil -remove LSUIElement build/Bulle.app/Contents/Info.plist
  # Un autre identifiant : la version d'essai a ses propres réglages et ne touche jamais à ceux de l'app installée.
  plutil -replace CFBundleIdentifier -string local.bulle.dock.essai build/Bulle.app/Contents/Info.plist
fi
if [[ -f AppIcon.icns ]]; then cp AppIcon.icns build/Bulle.app/Contents/Resources/; fi
# Signature fixe : macOS garde les autorisations d'une version à l'autre. Sans le trousseau, signature ad hoc.
sig="$HOME/Library/Application Support/Bulle/signature"
if [[ -f "$sig/bulle.keychain-db" ]]; then
  security unlock-keychain -p "$(<"$sig/mot-de-passe")" "$sig/bulle.keychain-db"
  id=$(security find-identity -p codesigning "$sig/bulle.keychain-db" | awk '/Bulle \(signature locale\)/ {print $2; exit}')
  codesign --force --keychain "$sig/bulle.keychain-db" --sign "$id" build/Bulle.app
else
  echo "Trousseau de signature absent : signature ad hoc, autorisations à redonner."
  codesign --force --sign - build/Bulle.app
fi
echo "OK : $PWD/build/Bulle.app"
