#!/bin/bash
# Install only the native test window, without disturbing an approved voice build.
set -euo pipefail
cd "$(dirname "$0")/.."
scripts/build.sh
dest="$HOME/Applications/Wisp Tasks.app"
mkdir -p "$HOME/Applications"
stage=$(mktemp -d "$HOME/Applications/.WispTasks.XXXXXXXX")
trap 'rm -rf "$stage"' EXIT
candidate="$stage/Wisp Tasks.app"
id=org.noptus.WispTasks
ditto dist/WhisperMouse.app "$candidate"
plist="$candidate/Contents/Info.plist"
plutil -replace CFBundleIdentifier -string "$id" "$plist"
plutil -replace CFBundleName -string "Wisp Tasks" "$plist"
plutil -replace CFBundleDisplayName -string "Wisp Tasks" "$plist"
plutil -replace LSUIElement -bool false "$plist"
plutil -remove NSMicrophoneUsageDescription "$plist"
codesign --force --sign "${SIGN_IDENTITY:--}" --identifier "$id" "$candidate"
codesign --verify --strict "$candidate"
if [[ -L "$dest" ]]; then echo "Refusing to replace a symlink" >&2; exit 1; fi
mode=first
if [[ -e "$dest" ]]; then
    [[ "$(plutil -extract CFBundleIdentifier raw "$dest/Contents/Info.plist")" == "$id" ]] || exit 1
    if ps -A -o comm= | grep -Fx "$dest/Contents/MacOS/WhisperMouse" >/dev/null; then
        echo "Quit Wisp Tasks before updating." >&2; exit 1
    fi
    mode=update
fi
swift - "$candidate" "$dest" "$mode" <<'SWIFT'
import Darwin
let args = CommandLine.arguments
let flag = args[3] == "update" ? RENAME_SWAP : RENAME_EXCL
if renamex_np(args[1], args[2], UInt32(flag)) != 0 {
    perror("Wisp Tasks installation")
    exit(1)
}
SWIFT
echo "Installed $dest"
