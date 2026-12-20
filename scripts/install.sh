#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
scripts/build.sh
scripts/models.sh

mkdir -p "$HOME/Applications"
dest="$HOME/Applications/WhisperMouse.app"
stage=$(mktemp -d "$HOME/Applications/.WhisperMouse.XXXXXXXX")
candidate="$stage/WhisperMouse.app"
mode=first
fresh=""
partial=""

# The same-volume exchange leaves the previous bundle in the staging directory.
# A first installation must refuse to replace a destination that appeared mid-install.
exchange() {
    swift - "$1" "$2" "$mode" <<'SWIFT'
import Darwin
let args = CommandLine.arguments
let flag = args[3] == "update" ? RENAME_SWAP : RENAME_EXCL
if renamex_np(args[1], args[2], UInt32(flag)) != 0 {
    perror("WhisperMouse installation")
    exit(1)
}
SWIFT
}

identity() {
    stat -f '%d:%i' "$1" 2>/dev/null || true
}

cleanup() {
    local status=$?
    trap - EXIT
    trap '' HUP INT TERM
    if [[ -n "$partial" ]]; then rm -f "$partial" || true; fi
    if [[ $status -ne 0 && -n "$fresh" ]]; then
        # Inspect the actual rename outcome even if interrupted during the exchange.
        if [[ "$(identity "$dest")" == "$fresh" ]]; then
            if ! exchange "$dest" "$candidate"; then
                echo "Rollback failed. Recovery files were kept in $stage" >&2
                exit 1
            fi
        fi
        if [[ "$(identity "$candidate")" != "$fresh" ]]; then
            echo "Installation changed unexpectedly. Inspect $stage before retrying." >&2
            exit 1
        fi
    fi
    rm -rf "$stage"
    exit "$status"
}
trap cleanup EXIT
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM

ditto dist/WhisperMouse.app "$candidate"
codesign --verify --strict "$candidate"
bundleID=org.noptus.WhisperMouse
[[ "$(plutil -extract CFBundleIdentifier raw "$candidate/Contents/Info.plist")" == "$bundleID" ]]
if [[ -L "$dest" ]]; then
    echo "Refusing to replace a symbolic link at $dest" >&2
    exit 1
fi
if [[ -e "$dest" ]]; then
    if [[ "$(plutil -extract CFBundleIdentifier raw "$dest/Contents/Info.plist")" != "$bundleID" ]]; then
        echo "Another application occupies $dest" >&2
        exit 1
    fi
    if ps -A -o comm= | grep -Fx "$dest/Contents/MacOS/WhisperMouse" >/dev/null; then echo "Quit WhisperMouse before updating." >&2; exit 1; fi
    mode=update
    archive="$PWD/dist/Previous-$(date +%Y%m%d-%H%M%S)-${stage##*.}.zip"
    partial="$archive.part"
    ditto -c -k --sequesterRsrc --keepParent "$dest" "$partial"
    unzip -tq "$partial" >/dev/null
    mv "$partial" "$archive"
    partial=""
    echo "Previous version saved in $archive"
fi

fresh=$(stat -f '%d:%i' "$candidate")
exchange "$candidate" "$dest"
codesign --verify --strict "$dest"
if [[ "${1:-}" != --no-launch ]]; then open "$dest"; fi
