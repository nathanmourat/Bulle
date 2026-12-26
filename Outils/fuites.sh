#!/bin/zsh
# Suit la mémoire de Bulle pendant quelques minutes, puis cherche les fuites : Outils/fuites.sh [minutes]
pid=$(pgrep -f "Bulle.app/Contents/MacOS/Bulle" | head -1); [[ -n $pid ]] || { echo "Bulle n'est pas ouverte"; exit 1; }
mo() { footprint -p $pid 2>/dev/null | grep -m1 -oE 'Footprint: [0-9.]+ [KMG]B'; }
n=${1:-10}; echo "Début : $(mo)"
for i in $(seq 1 $n); do sleep 60; echo "$i min : $(mo), $(ps -o %cpu= -p $pid) % processeur"; done
leaks $pid 2>/dev/null | grep -E 'leaks for|total leaked' || echo "Outil leaks refusé : macOS ne l'autorise que sur une version d'essai"
