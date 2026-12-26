#!/bin/zsh
# Note de version à partir des changements depuis la dernière étiquette : Outils/notes.sh [depuis]
cd "${0:A:h}/.."
from=${1:-$(git describe --tags --abbrev=0 2>/dev/null || git rev-list --max-parents=0 HEAD)}
echo "## Bulle $(plutil -extract CFBundleShortVersionString raw Info.plist), $(date +%d/%m/%Y)"; echo
git log --reverse --format='- %s' "$from"..HEAD | awk '!vu[$0]++'
