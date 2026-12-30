#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
configuration="${CONFIGURATION:-release}"
swift build -c "$configuration" --product Framewell
bin="$(swift build -c "$configuration" --show-bin-path)"
mkdir -p dist
stage="$(mktemp -d "$PWD/dist/build.XXXXXXXX")"
trap 'rm -rf "$stage"' EXIT
app="$stage/Framewell.app"
mkdir -p "$app/Contents/"{MacOS,Resources}
cp "$bin/Framewell" "$app/Contents/MacOS/"
cp Resources/Info.plist "$app/Contents/"
if [ -f Resources/AppIcon.icns ]; then cp Resources/AppIcon.icns "$app/Contents/Resources/"; fi
ditto Resources/Scenery "$app/Contents/Resources/Scenery"
ditto Docs/Examples/Walkthrough.framewell "$app/Contents/Resources/Walkthrough.framewell"
identity="${SIGN_IDENTITY:-}"
if [ -z "$identity" ]; then
  identity="$(security find-identity -v -p codesigning | awk '/Apple Development:/ && !/CSSMERR|REVOKED|EXPIRED/ && !found {print $2; found=1}')"
fi
codesign --force --options runtime --entitlements Resources/Framewell.entitlements --timestamp=none --sign "${identity:--}" "$app"
codesign --verify --deep --strict "$app"
if [ -d dist/Framewell.app ]; then mv dist/Framewell.app "$stage/Previous.app"; fi
mv "$app" dist/
echo "Built $PWD/dist/Framewell.app"
