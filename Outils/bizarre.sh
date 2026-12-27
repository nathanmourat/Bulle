#!/bin/zsh
# Envoie des textes abîmés à toutes les fonctions qui lisent du texte (./build.sh vite d'abord).
#   Outils/bizarre.sh [nombre par cible] [graine]
# Une ligne PLANTE, BLOQUE ou LENT donne le texte en cause.
cd "${0:A:h}/.."
export b=$PWD/build/Bulle.app/Contents/MacOS/Bulle n=${1:-20000} g=${2:-1} t=$(mktemp -d); trap 'rm -rf "$t"' EXIT
[[ -x $b ]] || { echo "Version d'essai absente : ./build.sh vite"; exit 1 }
un() {
  for k in 1 2 3 4 5; do      # après un plantage, on repart avec une autre graine
    $b --bizarre $1 $((g * 1000 + k)) $n $t/$1.cas 2>/dev/null; c=$?
    [[ $c == 0 ]] && return
    [[ $c == 142 ]] && m=BLOQUE || m="PLANTE($c)"
    echo "$m $1 : $(head -c 300 $t/$1.cas | LC_ALL=C tr '\n\r\t' '   ')"
  done
}
export UN="$(functions un)"
$b --bizarre | xargs -P 6 -I% zsh -c 'eval "$UN"; un %' | sort -u | tee $t/bilan
e=$(grep -cE '^(PLANTE|BLOQUE)' $t/bilan)
echo "bizarre : $($b --bizarre | wc -l | tr -d ' ') cibles, $n textes chacune, $e problème(s)"
[[ $e == 0 ]]
