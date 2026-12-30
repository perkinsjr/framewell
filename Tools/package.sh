#!/bin/bash
# Produce a universal disk image without touching the developer's installed app.
set -euo pipefail
cd "$(dirname "$0")/.."
out="$PWD/dist/public"
mkdir -p "$out"
work="$(mktemp -d "$out/pack.XXXXXXXX")"
trap 'rm -rf "$work"' EXIT

identity="${SIGN_IDENTITY:--}"
timestamp=0
if [[ "$identity" != "-" ]]; then
  : "${NOTARY_PROFILE:?Set NOTARY_PROFILE to a notarytool Keychain profile when signing with Developer ID}"
  timestamp=1
elif [[ -n "${NOTARY_PROFILE:-}" ]]; then
  echo "Notarization requires SIGN_IDENTITY to be a Developer ID Application identity." >&2
  exit 1
else
  echo "Ad hoc build. This disk image will not be notarized." >&2
fi

OUTPUT_DIR="$out" UNIVERSAL=1 CONFIGURATION=release SIGN_IDENTITY="$identity" SIGN_TIMESTAMP="$timestamp" Tools/build.sh
app="$out/Framewell.app"
if [[ "$identity" != "-" ]]; then
  details="$(codesign -dv --verbose=4 "$app" 2>&1)"
  grep -q '^Authority=Developer ID Application:' <<< "$details" || {
    echo 'Use a Developer ID Application signing identity for distribution.' >&2
    exit 1
  }
fi
codesign --verify --strict --deep --all-architectures "$app"

# The layout stores the Finder window dimensions and the two icon positions.
root="$work/volume"
mkdir "$root"
ditto --noextattr --noqtn "$app" "$root/Framewell.app"
ln -s /Applications "$root/Applications"
cp Tools/InstallLayout.dat "$root/.DS_Store"
chmod a+rx "$root"
dmg="$work/Framewell.dmg"
hdiutil create -quiet -volname Framewell -fs HFS+ -format UDZO -imagekey zlib-level=9 -srcfolder "$root" "$dmg"
if [[ "$identity" != "-" ]]; then
  codesign --timestamp --sign "$identity" "$dmg"
  xcrun notarytool submit "$dmg" --keychain-profile "$NOTARY_PROFILE" --wait
  xcrun stapler staple "$dmg"
  xcrun stapler validate "$dmg"
  spctl -a -t open --context context:primary-signature "$dmg"
fi
hdiutil verify -quiet "$dmg"
mv "$dmg" "$out/Framewell.dmg"
(cd "$out" && shasum -a 256 Framewell.dmg >Framewell.dmg.sha256)
echo "Created $out/Framewell.dmg"
