#!/bin/zsh
# Tous les contrôles de la version d'essai (./build.sh vite), en parallèle. Sort en erreur si l'un échoue.
#   tests     la logique
#   clics     ouvre les vraies fenêtres hors de l'écran, tape et appuie dedans
#   panneaux  temps d'ouverture et mémoire, comparés à Essais/mesures.json
#   usure     ouvre tout 24 fois : la mémoire doit se stabiliser
cd "${0:A:h}/.."
b=build/Bulle.app/Contents/MacOS/Bulle; t=$(mktemp -d); trap 'rm -rf "$t"' EXIT
for x in clics panneaux usure; do mkdir -p $t/d-$x; done
# Le temps d'ouverture se mesure seul : les autres contrôles le fausseraient.
$b --mesures panneaux --donnees $t/d-panneaux > $t/panneaux 2>/dev/null; echo $? > $t/panneaux.code
{ $b --tests > $t/tests 2>/dev/null; echo $? > $t/tests.code } &
{ $b --mesures clics --donnees $t/d-clics > $t/clics 2>/dev/null; echo $? > $t/clics.code } &
{ $b --mesures usure --donnees $t/d-usure > $t/usure 2>/dev/null; echo $? > $t/usure.code } &
wait
ko=0
for x in tests clics panneaux usure; do
  grep -E '^(ÉCHEC|TROP)' $t/$x; echo "$x : $(tail -1 $t/$x)"
  [[ $(<$t/$x.code) == 0 ]] || ko=1
done
exit $ko
