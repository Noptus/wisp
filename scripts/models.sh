#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
[[ -x dist/WhisperMouse.app/Contents/MacOS/WhisperMouse ]] || scripts/build.sh
dist/WhisperMouse.app/Contents/MacOS/WhisperMouse --download
