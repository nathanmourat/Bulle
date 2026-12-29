#!/bin/zsh
# Cherche les données lues et écrites par deux tâches au même instant : le genre de défaut rare qui fait quitter l'app sans raison visible.
# Compile une version surveillée par l'outil d'Apple (ThreadSanitizer), ouvre tout, et montre chaque accès fautif. Rien ne se voit à l'écran.
#   Outils/fils.sh        sort en erreur si un accès fautif est trouvé
cd "${0:A:h}/.."
d=$PWD/build/fils; mkdir -p $d/objets $d/Bulle.app/Contents/{MacOS,Resources}
cp Info.plist $d/Bulle.app/Contents/; plutil -replace CFBundleIdentifier -string local.bulle.dock.essai $d/Bulle.app/Contents/Info.plist; cp README.md $d/Bulle.app/Contents/Resources/; cp -R Partage $d/Bulle.app/Contents/Resources/
{ echo '{"": {}'; for f in Sources/*.swift; do echo ", \"$f\": {\"object\": \"build/fils/objets/${f:t:r}.o\"}"; done; echo '}'; } > $d/carte.json
swiftc -Onone -g -D DEBUG -sanitize=thread -enable-batch-mode -j 6 -output-file-map $d/carte.json -swift-version 5 -enable-bare-slash-regex \
  -target arm64-apple-macosx26.0 -module-name Bulle Sources/*.swift -o $d/Bulle.app/Contents/MacOS/Bulle 2>&1 | grep error: && exit 1
codesign --force --sign - $d/Bulle.app 2>/dev/null
export TSAN_OPTIONS="halt_on_error=0:history_size=4" b=$d/Bulle.app/Contents/MacOS/Bulle
for x in "tests" "mesures repos 0 2" "mesures repos 1 2" "mesures clics"; do
  n=${x// /-}; mkdir -p $d/donnees-$n
  { [[ $x == tests ]] && $b --tests || $b --${=x} --donnees $d/donnees-$n } > $d/$n.txt 2> $d/$n.err &
done; wait
e=0
for n in tests mesures-repos-0-2 mesures-repos-1-2 mesures-clics; do
  k=$(grep -c "WARNING: ThreadSanitizer" $d/$n.err); (( e += k )); echo "$n : $k accès fautif(s) ; $(tail -1 $d/$n.txt | cut -c1-120)"
done
grep -hA30 "WARNING: ThreadSanitizer" $d/*.err | grep -E "\.swift:[0-9]+" | grep -v "Bench.swift\|main.swift" | sed -E 's/^ *#[0-9]+ //; s/ \(Bulle.*//' | sort | uniq -c | sort -rn | head -30
[[ $e == 0 ]]
