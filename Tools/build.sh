#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
configuration="${CONFIGURATION:-release}"
output="${OUTPUT_DIR:-$PWD/dist}"
mkdir -p "$output"
stage="$(mktemp -d "$output/build.XXXXXXXX")"
trap 'rm -rf "$stage"' EXIT
app="$stage/Framewell.app"
mkdir -p "$app/Contents/"{MacOS,Resources}
exe="$app/Contents/MacOS/Framewell"

if [[ "${UNIVERSAL:-0}" == 1 ]]; then
  min_os="$(/usr/libexec/PlistBuddy -c 'Print :LSMinimumSystemVersion' Resources/Info.plist)"
  slices=()
  for cpu in arm64 x86_64; do
    args=(-c "$configuration" --triple "$cpu-apple-macosx$min_os" --scratch-path ".build/out/distribution-$cpu")
    swift build "${args[@]}" --product Framewell
    slices+=("$(swift build "${args[@]}" --show-bin-path)/Framewell")
  done
  xcrun lipo -create "${slices[@]}" -output "$exe"
  for cpu in arm64 x86_64; do xcrun lipo "$exe" -verify_arch "$cpu"; done
else
  swift build -c "$configuration" --product Framewell
  cp "$(swift build -c "$configuration" --show-bin-path)/Framewell" "$exe"
fi

cp Resources/Info.plist "$app/Contents/"
cp Resources/AppIcon.icns "$app/Contents/Resources/"
ditto --noextattr --noqtn Resources/Design "$app/Contents/Resources/Design"
ditto --noextattr --noqtn Resources/Scenery "$app/Contents/Resources/Scenery"
ditto --noextattr --noqtn Docs/Examples/Walkthrough.framewell "$app/Contents/Resources/Walkthrough.framewell"
chmod -R a+rX "$app"
identity="${SIGN_IDENTITY:-}"
if [[ -z "$identity" ]]; then
  identity="$(security find-identity -v -p codesigning | awk '/Apple Development:/ && !/CSSMERR|REVOKED|EXPIRED/ && !found {print $2; found=1}')"
fi
timestamp=--timestamp=none
if [[ "${SIGN_TIMESTAMP:-0}" == 1 ]]; then timestamp=--timestamp; fi
codesign --force --options runtime --entitlements Resources/Framewell.entitlements "$timestamp" --sign "${identity:--}" "$app"
codesign --verify --deep --strict "$app"
if [[ -d "$output/Framewell.app" ]]; then mv "$output/Framewell.app" "$stage/Previous.app"; fi
mv "$app" "$output/"
echo "Built $output/Framewell.app"
