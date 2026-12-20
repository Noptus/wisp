#!/bin/bash
set -eu
cd "$(dirname "$0")"
echo 'WhisperMouse will install in ~/Applications and download local speech models.'
echo 'See Resources/ThirdParty.md for model licenses. Quit a running copy before updating.'
exec scripts/install.sh
