#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
app="dist/Dictate.app"
cache=".build/module-cache"
mkdir -p "$cache" "$app/Contents/MacOS" "$app/Contents/Resources"
xcrun swiftc -swift-version 6 -O -parse-as-library -module-cache-path "$cache" \
  -target arm64-apple-macos26.0 Sources/Dictate/*.swift -o "$app/Contents/MacOS/Dictate"
cp Resources/Info.plist "$app/Contents/Info.plist"
icons="Resources/CompiledIcon"
if xcrun --find actool >/dev/null 2>&1; then
  icons=".build/icon-assets"
  ./scripts/compile-icon.sh "$icons"
fi
cp "$icons/AppIcon.icns" "$icons/Assets.car" "$app/Contents/Resources/"
codesign --force --sign "${VOICEFLOW_SIGN_IDENTITY:--}" --options runtime \
  --entitlements Resources/Dictate.entitlements "$app"
codesign --verify --strict "$app"
echo "$PWD/$app"
