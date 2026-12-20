#!/bin/bash
set -euo pipefail
for app in "$HOME/Applications/Wisp Tasks.app" "$HOME/Applications/WhisperMouse.app"; do
  if [[ -x "$app/Contents/MacOS/WhisperMouse" ]] &&
     [[ "$(plutil -extract CFBundleVersion raw "$app/Contents/Info.plist")" -ge 5 ]]; then
    open -n "$app" --args --browser-test auto guided 0 local
    exit 0
  fi
done
echo "Install the browser benchmark first with scripts/install-tasks.sh."
exit 1
