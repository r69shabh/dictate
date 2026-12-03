#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
# Keep experimental ad-hoc builds separate from the copy with privacy grants.
output="$PWD/dist"
identity="${VOICEFLOW_SIGN_IDENTITY:-Dictate Development}"
if [[ "${1:-}" == "--preview" ]]; then
  output="$PWD/.build/preview"
  identity="-"
elif [[ "$identity" == "-" ]]; then
  echo "Use --preview for an ad-hoc build, or set VOICEFLOW_SIGN_IDENTITY to a signing certificate." >&2
  exit 1
fi
app="$output/Dictate.app"
cache=".build/module-cache"
if [[ -z "${DEVELOPER_DIR:-}" && "$(xcode-select -p)" == "/Library/Developer/CommandLineTools" ]]; then
  for xcode_app in /Applications/Xcode.app /Applications/Xcode-beta.app; do
    if [[ -x "$xcode_app/Contents/Developer/usr/bin/xcodebuild" ]]; then
      export DEVELOPER_DIR="$xcode_app/Contents/Developer"
      break
    fi
  done
fi
sdk_version=$(xcrun --sdk macosx --show-sdk-version)
IFS=. read -r sdk_major sdk_minor _ <<< "$sdk_version"
if (( sdk_major > 27 || (sdk_major == 27 && sdk_minor >= 3) )) && xcrun --find xcodebuild >/dev/null 2>&1; then
  xcodebuild -project Dictate.xcodeproj -target Dictate -configuration Release \
    CONFIGURATION_BUILD_DIR="$output" OBJROOT="$PWD/.build/xcode" \
    CODE_SIGN_IDENTITY="$identity" build
  test -x "$app/Contents/PlugIns/DictateActivity.appex/Contents/MacOS/DictateActivity"
  codesign --verify --deep --strict "$app"
  echo "$app"
  exit 0
fi
# A previous Xcode build may have left a widget in this generated bundle.
if [[ -d "$app/Contents/PlugIns/DictateActivity.appex" ]]; then
  rm -rf "$app/Contents/PlugIns/DictateActivity.appex"
fi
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
codesign --force --sign "$identity" --options runtime \
  --entitlements Resources/Dictate.entitlements "$app"
codesign --verify --strict "$app"
echo "$app"
