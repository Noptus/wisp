#!/bin/bash
# Optional GPU recognizer. Install after the app. No server, network needed only here.
set -euo pipefail
cd "$(dirname "$0")/.."
dest="$HOME/Library/Application Support/WhisperMouse/speech"
uv venv --allow-existing --python 3.12 "$dest"
uv pip install --python "$dest/bin/python" 'mlx-audio==0.6.12'
scripts/swift build -c release -j 4
"$(scripts/swift build -c release --show-bin-path)/Wisp" --download-qwen
