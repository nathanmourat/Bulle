#!/bin/zsh
# Fabrique build/Bulle-<version>.dmg : on ouvre, on glisse Bulle dans Applications.
# Signature locale, sans passage chez Apple : sur un autre Mac, il faut autoriser l'ouverture dans Réglages > Confidentialité et sécurité.
set -e
cd "${0:A:h}/.."
[[ -d build/Bulle.app ]] || ./build.sh
v=$(plutil -extract CFBundleShortVersionString raw build/Bulle.app/Contents/Info.plist)
d=$(mktemp -d); trap 'rm -rf "$d"' EXIT
ditto build/Bulle.app "$d/Bulle.app"; ln -s /Applications "$d/Applications"
rm -f "build/Bulle-$v.dmg"
hdiutil create -quiet -volname "Bulle $v" -srcfolder "$d" -format ULFO "build/Bulle-$v.dmg"
hdiutil verify -quiet "build/Bulle-$v.dmg"
echo "OK : $PWD/build/Bulle-$v.dmg ($(du -h "build/Bulle-$v.dmg" | cut -f1 | tr -d ' '))"
shasum -a 256 "build/Bulle-$v.dmg"
