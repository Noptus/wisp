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
: > "$out"
: > "$out.err"
open -n -W --stdout "$out" --stderr "$out.err" "$HOME/Applications/WhisperMouse.app" --args "$1"
cat "$out"
if ! [[ -s "$out" ]] || grep -q 'Diagnostic stopped' "$out"; then exit 1; fi
