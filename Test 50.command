#!/bin/bash
set -euo pipefail
app="$HOME/Applications/WhisperMouse.app"
if [[ -x "$HOME/Applications/Wisp Tasks.app/Contents/MacOS/WhisperMouse" ]]; then
  app="$HOME/Applications/Wisp Tasks.app"
fi
if [[ ! -x "$app/Contents/MacOS/WhisperMouse" ]]; then
  echo "Install WhisperMouse first with Install.command."
  exit 1
fi
open -n "$app" --args --task-bench
