#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
out="${1:-.build/icon-assets}"
mkdir -p "$out"
xcrun actool Resources/AppIcon.icon --compile "$out" --platform macosx \
  --minimum-deployment-target 26.0 --target-device mac --app-icon AppIcon \
  --output-partial-info-plist "$out/icon-info.plist" --warnings --errors
test -s "$out/Assets.car"
test -s "$out/AppIcon.icns"
