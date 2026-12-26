#!/bin/zsh
# Lance la vraie app quelques secondes sur un Mac, avec des données inventées, et mesure sa consommation.
cd "${0:A:h}"; B=$PWD/target/release/bulle; [[ -x $B ]] || exit 1; $B > /tmp/bulle-pc-essai.txt 2>&1 & P=$!; trap 'kill $P 2>/dev/null' EXIT
t() { ps -o cputime= -p $P | awk -F'[:.]' '{print $1*60+$2+$3/100}' }
# Une deuxième Bulle transmet son ordre et se ferme ; au bout de 5 s, elle est arrêtée.
o() { $B $1 & local q=$!; for i in {1..50}; do kill -0 $q 2>/dev/null || return 0; sleep .1; done; kill $q; echo "$1 : pas transmis"; return 1 }
sleep 4; a=$(t); sleep 10; b=$(t); echo "repos : $(( (b-a)*10 )) %"; o --recherche; sleep 2; a=$(t); sleep 6; b=$(t); echo "recherche ouverte : $(( (b-a)/6*100 )) %"; ps -o rss= -p $P | awk '{print "mémoire :", int($1/1024), "Mo"}'
o --recherche; o --quitter; sleep 1; kill -0 $P 2>/dev/null && echo "ne quitte pas" || echo "quitte : oui"; cat /tmp/bulle-pc-essai.txt | head -20
