#!/bin/zsh
# Compile Bulle.app. Usage : ./build.sh [debug]
set -e
cd "${0:A:h}"
flags=(-O); [[ "$1" == debug ]] && flags=(-O -D DEBUG)
rm -rf build/Bulle.app; mkdir -p build/Bulle.app/Contents/{MacOS,Resources}
swiftc $flags -swift-version 5 -enable-bare-slash-regex -target arm64-apple-macosx26.0 Sources/*.swift -o build/Bulle.app/Contents/MacOS/Bulle
cp Info.plist build/Bulle.app/Contents/
if [[ "$1" == debug ]]; then plutil -remove LSUIElement build/Bulle.app/Contents/Info.plist; fi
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
