#!/bin/bash
# Explicitly run the installed app's own diagnostics, respecting existing permissions.
set -euo pipefail
cd "$(dirname "$0")/.."
case "${1:-}" in
    --lab|--mic-test) ;;
    *) echo "Pass --lab for an isolated test window, or --mic-test for three seconds of microphone timing."; exit 2;;
esac
mkdir -p .bench
out="$PWD/.bench/${1:2}.log"

# LaunchServices can reject redirected output on external drives with error -10810.
temp=$(mktemp -d -t WhisperMouse)
trap 'rm -rf "$temp"' EXIT
: > "$temp/out"
: > "$temp/err"
status=0
open -n -W --stdout "$temp/out" --stderr "$temp/err" \
    "$HOME/Applications/WhisperMouse.app" --args "$1" || status=$?
mv "$temp/out" "$out"
mv "$temp/err" "$out.err"
cat "$out"
if [[ $status -ne 0 || ! -s "$out" ]] || grep -q 'Diagnostic stopped' "$out"; then
    cat "$out.err" >&2
    exit 1
fi
