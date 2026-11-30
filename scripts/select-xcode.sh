#!/usr/bin/env bash
# Selects Xcode 26.x on the CI runner: Xcode_26.6 if present, else the newest non-beta 26.x,
# else the newest 26.x of any kind; keeps the runner default if none is found.
set -euo pipefail
echo "Installed Xcodes:"
ls -d /Applications/Xcode*.app 2>/dev/null || true
X=""
if [ -d /Applications/Xcode_26.6.app ]; then
  X=/Applications/Xcode_26.6.app
else
  X=$(ls -d /Applications/Xcode_26*.app 2>/dev/null | grep -vi beta | sort -V | tail -1 || true)
fi
if [ -z "$X" ]; then
  X=$(ls -d /Applications/Xcode_26*.app 2>/dev/null | sort -V | tail -1 || true)
fi
if [ -n "$X" ]; then
  echo "Selecting $X"
  sudo xcode-select -s "$X"
else
  echo "No Xcode_26*.app found; keeping the runner default"
fi
xcode-select -p
xcodebuild -version
