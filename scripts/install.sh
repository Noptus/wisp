#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
scripts/build.sh
scripts/models.sh
dest="$HOME/Applications/WhisperMouse.app"
mkdir -p "$HOME/Applications"
if [[ -e "$dest" ]]; then
    [[ "$(plutil -extract CFBundleIdentifier raw "$dest/Contents/Info.plist")" == org.noptus.WhisperMouse ]] || exit 1
    if pgrep -x WhisperMouse >/dev/null; then echo "Quit WhisperMouse before updating."; exit 1; fi
    mv "$dest" "$PWD/dist/Previous-$(date +%s).app"
fi
ditto dist/WhisperMouse.app "$dest"
codesign --verify --strict "$dest"
if [[ "${1:-}" != --no-launch ]]; then open "$dest"; fi
