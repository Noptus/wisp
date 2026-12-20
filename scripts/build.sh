#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
scripts/swift build -c release -j 4
bin="$(scripts/swift build -c release --show-bin-path)/Wisp"
app=dist/WhisperMouse.app
mkdir -p "$app/Contents/"{MacOS,Resources}
install -m 755 "$bin" "$app/Contents/MacOS/WhisperMouse"
cp Resources/Info.plist "$app/Contents/"
cp -f Resources/*.{json,py,txt,md,icns} "$app/Contents/Resources/"
cp Benchmarks/tasks.tsv "$app/Contents/Resources/"
cp LICENSE "$app/Contents/Resources/LICENSE.txt"
codesign --force --sign "${SIGN_IDENTITY:--}" --identifier org.noptus.WhisperMouse "$app"
codesign --verify --strict "$app"
