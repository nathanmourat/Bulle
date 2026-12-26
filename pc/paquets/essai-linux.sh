#!/bin/bash
# Lance Bulle sur un écran virtuel, clique dedans et prend des photos : essai-linux.sh <dossier>
set -uo pipefail
mkdir -p "$1"; O=$(realpath "$1"); export HOME=$(mktemp -d) XDG_SESSION_TYPE=x11 XDG_RUNTIME_DIR=$(mktemp -d) LANG=fr_FR.UTF-8; mkdir -p "$HOME"/{Documents,Images}; echo x > "$HOME/Documents/Rapport de stage.txt"
export DISPLAY=:77; Xvfb :77 -screen 0 1600x900x24 > /dev/null 2>&1 & sleep 1; eval "$(dbus-launch --sh-syntax)"; trap 'kill $(jobs -p) $DBUS_SESSION_BUS_PID 2>/dev/null' EXIT
convert -size 1600x900 plasma:tomato-steelblue "$HOME/fond.png"; hsetroot -fill "$HOME/fond.png"; openbox & picom --backend xrender & sleep 1; xterm -title "Fenetre d essai" -geometry 80x20+100+80 & sleep 1
KO=0; ok() { if eval "$2" > /dev/null 2>&1; then echo "OK   $1"; else echo "KO   $1"; KO=1; fi; }; photo() { import -window root "$O/$1.png"; }
bulle --diagnostic | tee "$O/diagnostic.txt"
bulle > "$O/journal.txt" 2>&1 & P=$!; sleep 6; photo 1-depart; ok "tourne" "kill -0 $P"
ok "la fenêtre du dock existe" "xdotool search --name '^Bulle.*dock$'"; W=$(xdotool search --name '^Bulle.*dock$' | head -1); xdotool getwindowgeometry "$W"; xprop -id "$W" _NET_WM_WINDOW_TYPE _NET_WM_STATE
ok "premier lancement : réglages ouverts" "xdotool search --name 'Bulle\$'"; bulle --recherche; sleep 2; photo 2-recherche; ok "la recherche s'ouvre" "xdotool search --name '^(Recherche|Search).*Bulle'"
xdotool type --delay 40 "12*4"; sleep 1; photo 3-calcul; xdotool key Return; sleep 1; ok "le calcul est copié" "[[ \$(timeout 3 xclip -o -selection clipboard) == 48 ]]"
echo -n "copie d'essai" | xclip -selection clipboard; sleep 2; xdotool key ctrl+alt+v; sleep 2; photo 4-copies; ok "raccourci des copies" "xdotool search --name '^(Copies|Clips).*Bulle'"; ok "copie gardée" "grep -q \"copie d'essai\" $HOME/.local/share/Bulle/copies.json"
xdotool mousemove 800 868; sleep 2; photo 5-loupe; import -window "$W" "$O/6-dock-seul.png"; xdotool mousemove 800 300; sleep 1
a=$(awk '{print $14+$15}' /proc/$P/stat); sleep 10; b=$(awk '{print $14+$15}' /proc/$P/stat); echo "processeur au repos : $((b-a)) centièmes en 10 s"; ok "calme au repos" "(( b - a < 100 ))"; grep VmRSS /proc/$P/status
bulle --quitter; sleep 2; ok "se ferme" "! kill -0 $P"; cat "$O/journal.txt" | head -30; exit $KO
