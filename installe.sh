#!/bin/zsh
# Compile Bulle, remplace la version installée dans ~/Applications et l'ouvre.
set -e
cd "${0:A:h}"
./build.sh
app="$HOME/Applications/Bulle.app"
osascript -e 'tell application id "local.bulle.dock" to quit' 2>/dev/null || true
for i in {1..25}; do pgrep -qf "Bulle.app/Contents/MacOS/Bulle" || break; sleep 0.2; done
if pgrep -qf "Bulle.app/Contents/MacOS/Bulle"; then echo "Bulle tourne encore : quitte-la depuis son menu, puis relance ce script."; exit 1; fi
mkdir -p "$HOME/Applications"; rm -rf "$app"; ditto build/Bulle.app "$app"
codesign --verify --strict "$app"
open "$app"
echo "Installée : $app"
