#!/bin/zsh
# Dessine les fenêtres puis des planches : album.sh <dossier>
cd "${0:A:h}"; export PATH="/opt/homebrew/opt/rustup/bin:$HOME/.cargo/bin:$PATH"; cargo build 2>&1 | grep -E '^error' -A8 && exit 1; A=${1:?dossier}; rm -rf $A/images; B=$PWD/target/debug/bulle; $B --album $A/images > /dev/null || exit 1; cd $A/images
$B --planche ../docks.png 1 1400 dock-0[0-5]*.png & $B --planche ../docks2.png 1 1400 dock-0[6-9]*.png dock-10*.png &
$B --planche ../a.png 3 620 sombre-{search,control,clips,timers,calendar,question-1}.png & $B --planche ../b.png 2 900 sombre-{tasks,gantt,placer,notes}.png &
$B --planche ../c.png 2 900 sombre-{cards,reviser,settings,widgets}.png & $B --planche ../d.png 3 620 reglages-[1-7].png & $B --planche ../e.png 3 620 clair-*.png & $B --planche ../f.png 3 400 widget-*.png & wait
