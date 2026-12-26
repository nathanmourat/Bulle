#!/bin/zsh
# Vérifie Bulle pour PC depuis un Mac : tests ici, puis compilation pour Windows et Linux, en même temps.
cd "${0:A:h}"; export PATH="/opt/homebrew/opt/rustup/bin:$HOME/.cargo/bin:$PATH"; t=$(mktemp -d); trap 'rm -rf $t' EXIT
{ cargo test > $t/tests 2>&1; echo $? > $t/tests.code } &
# Chaque système a son dossier : sinon les compilations s'attendent l'une l'autre.
{ CARGO_TARGET_DIR=target/linux cargo-zigbuild check --target x86_64-unknown-linux-gnu > $t/linux 2>&1; echo $? > $t/linux.code } &
{ CARGO_TARGET_DIR=target/win cargo-zigbuild check --target x86_64-pc-windows-gnu > $t/windows 2>&1; echo $? > $t/windows.code } &
wait; ko=0
for x in tests linux windows; do
  f() { grep -vE 'unused dependency|cargo::unused' $t/$x | grep -E "$1" -A${A:-6} | grep -vE '^--$|^ *\|$|^$' | cut -c1-240 | head -${N:-60} }
  # Les erreurs d'abord ; les avertissements seulement quand il n'y en a plus.
  [[ $(<$t/$x.code) == 0 ]] && f '^warning: (unused|variable|unreach|value|use of)|test result' || f '^error|panicked|FAILED|^failures'
  echo "$x : $([[ $(<$t/$x.code) == 0 ]] && echo bon || { ko=1; echo ERREUR })"
done; exit $ko
