#!/bin/zsh
# Tous les contrôles de la version d'essai (./build.sh vite), en parallèle. Sort en erreur si l'un échoue.
# Rien ne se voit à l'écran : les fenêtres d'essai sont transparentes (Unseen, dans Bench.swift).
#   tests     la logique
#   clics     ouvre les vraies fenêtres hors de l'écran, tape et appuie dedans
#   panneaux  temps d'ouverture et mémoire, comparés à Essais/mesures.json
#   frappe    temps de réponse de la recherche, lettre par lettre
#   loupe     le pointeur traverse le dock : durée d'une image et mémoire qui ne doit pas monter
#   gros      fichiers énormes dans les vraies fenêtres : aucun blocage, tout est rendu à la fermeture
#   complement  la vraie app en mode Complément, avec un faux Dock d'Apple : la pastille le suit, les panneaux se remplacent
#   usage     la vraie app refait chaque geste du quotidien 24 fois : passé la première ouverture, la mémoire ne doit plus monter
#   repos     ce que chaque panneau coûte quand personne n'y touche, musique en cours
#   docks     refait le dock comme quand un écran se branche : l'ancien ne doit pas rester en mémoire
#   usure     ouvre tout 24 fois : la mémoire des objets vivants doit se stabiliser
cd "${0:A:h}/.."
defaults delete local.bulle.dock.essai >/dev/null 2>&1      # réglages de la version d'essai seulement
b=build/Bulle.app/Contents/MacOS/Bulle; t=$(mktemp -d); trap 'rm -rf "$t"' EXIT
for x in clics complement usage panneaux docks usure frappe loupe gros repos0 repos1 repos2; do mkdir -p $t/d-$x; done
# Le temps d'ouverture se mesure seul : les autres contrôles le fausseraient.
for x in panneaux frappe loupe gros; do $b --mesures $x --donnees $t/d-$x > $t/$x 2>/dev/null; echo $? > $t/$x.code; done
# La vraie app ne démarre pas si une autre tourne : elle passe seule, elle aussi.
$b --mesures demarrage --complement --donnees $t/d-complement 40 > $t/complement 2>/dev/null; echo $? > $t/complement.code
$b --mesures demarrage --donnees $t/d-usage --usage tout 24 > $t/usage 2>/dev/null; echo $? > $t/usage.code
{ $b --tests > $t/tests 2>/dev/null; echo $? > $t/tests.code } &
{ $b --mesures clics --donnees $t/d-clics > $t/clics 2>/dev/null; echo $? > $t/clics.code } &
{ $b --mesures docks --donnees $t/d-docks > $t/docks 2>/dev/null; echo $? > $t/docks.code } &
{ $b --mesures usure --donnees $t/d-usure > $t/usure 2>/dev/null; echo $? > $t/usure.code } &
for i in 0 1 2; do { $b --mesures repos $i 3 --donnees $t/d-repos$i > $t/repos$i 2>/dev/null; echo $? > $t/repos$i.code } & done
wait
ko=0
for x in tests clics complement usage panneaux frappe loupe gros docks usure repos0 repos1 repos2; do
  grep -E '^(ÉCHEC|TROP)' $t/$x; echo "$x : $(tail -1 $t/$x)"
  [[ $(<$t/$x.code) == 0 ]] || ko=1
done
exit $ko
