#!/bin/bash
# The default uses the same image path as WhisperMouse. To test smaller inputs,
# run VISUAL_MAX_WIDTH=576 scripts/visual-bench.sh. This only changes model input.
set -euo pipefail
cd "$(dirname "$0")/.."
scripts/swift build -c release -j 4
bin="$(scripts/swift build -c release --show-bin-path)/Wisp"
exec "$bin" --visual-bench
