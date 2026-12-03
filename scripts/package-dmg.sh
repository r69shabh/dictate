#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

app="dist/Dictate.app"
version=${1:?Usage: scripts/package-dmg.sh VERSION}
app_version=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$app/Contents/Info.plist")
if [[ ! "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+(-[A-Za-z0-9.-]+)?$ || "${version%%-*}" != "$app_version" ]]; then
  echo "Expected a release version matching the app version $app_version." >&2
  exit 1
fi
codesign --verify --deep --strict "$app"
lipo -verify_arch arm64 "$app/Contents/MacOS/Dictate"

asset="Dictate-$version-arm64.dmg"
stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
mkdir "$stage/contents"
ditto "$app" "$stage/contents/Dictate.app"
ln -s /Applications "$stage/contents/Applications"
cp LICENSE "$stage/contents/LICENSE.txt"
hdiutil create -volname "Dictate $version" -srcfolder "$stage/contents" -format UDZO "$stage/$asset"
hdiutil verify "$stage/$asset"
(cd "$stage" && shasum -a 256 "$asset" > "$asset.sha256")
mv "$stage/$asset" "$stage/$asset.sha256" dist/
echo "$PWD/dist/$asset"
