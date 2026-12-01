#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
app="dist/Dictate.app"
cache=".build/module-cache"
mkdir -p "$cache" "$app/Contents/MacOS" "$app/Contents/Resources"
xcrun swiftc -swift-version 6 -O -parse-as-library -module-cache-path "$cache" \
  -target arm64-apple-macos26.0 Sources/Dictate/*.swift -o "$app/Contents/MacOS/Dictate"
cp Resources/Info.plist "$app/Contents/Info.plist"
if [[ -f Resources/Dictate.icns ]]; then
  cp Resources/Dictate.icns "$app/Contents/Resources/"
fi
codesign --force --sign "${VOICEFLOW_SIGN_IDENTITY:--}" --options runtime \
  --entitlements Resources/Dictate.entitlements "$app"
codesign --verify --strict "$app"
echo "$PWD/$app"
