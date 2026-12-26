#!/bin/zsh
# Erreurs seules, en une ligne chacune.
cd "${0:A:h}"; export PATH="/opt/homebrew/opt/rustup/bin:$HOME/.cargo/bin:$PATH"; cargo check --tests --message-format short 2>&1 | grep -vE 'unused dep|cargo::unused' | cut -c1-${L:-330} | tail -${N:-40}
