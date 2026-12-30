#!/bin/bash
# Xcode's automatic Developer ID workflow supports cloud-managed certificates.
# Keep the archive outside the checkout. Only a verified, stapled app is zipped.
set -euo pipefail
cd "$(dirname "$0")/.."

case "${1:-}" in
  submit)
    work="$(mktemp -d "${TMPDIR:-/tmp}/framewell-release.XXXXXXXX")"
    trap 'rm -rf "$work"' EXIT
    archive="$work/Framewell.xcarchive"
    dest="$archive/Products/Applications"
    OUTPUT_DIR="$dest" UNIVERSAL=1 CONFIGURATION=release Tools/build.sh
    python3 - "$archive" <<'PY'
import datetime
from pathlib import Path
import plistlib
import subprocess
import sys

archive = Path(sys.argv[1])
app = archive / "Products/Applications/Framewell.app"
bundle = plistlib.loads((app / "Contents/Info.plist").read_bytes())
details = subprocess.run(["codesign", "-dvv", str(app)], capture_output=True, text=True, check=True).stderr.splitlines()
team = next((x.partition("=")[2] for x in details if x.startswith("TeamIdentifier=")), "")
signer = next((x.partition("=")[2] for x in details if x.startswith("Authority=Apple Development:")), "")
if not signer or len(team) != 10:
    sys.exit("Choose an Apple Development identity for your team with SIGN_IDENTITY and sign in to Xcode.")
props = {
    "ApplicationPath": "Applications/Framewell.app",
    "Architectures": ["arm64", "x86_64"],
    "SigningIdentity": signer,
    "Team": team,
    "IconPaths": ["Applications/Framewell.app/Contents/Resources/AppIcon.icns"],
}
for key in ("CFBundleIdentifier", "CFBundleShortVersionString", "CFBundleVersion"):
    props[key] = bundle[key]
info = {
    "ArchiveVersion": 2,
    "CreationDate": datetime.datetime.now(datetime.timezone.utc).replace(tzinfo=None),
    "Name": "Framewell",
    "SchemeName": "Framewell",
    "ApplicationProperties": props,
}
(archive / "Info.plist").write_bytes(plistlib.dumps(info))
options = {
    "destination": "upload",
    "method": "developer-id",
    "teamID": team,
    "signingStyle": "automatic",
    "manageAppVersionAndBuildNumber": False,
}
(archive.parent / "Upload.plist").write_bytes(plistlib.dumps(options))
PY
    # Organizer refreshes the notarization state used by -exportNotarizedApp.
    folder="$HOME/Library/Developer/Xcode/Archives/$(date +%Y-%m-%d)"
    mkdir -p "$folder"
    saved="$folder/Framewell $(date +%H.%M.%S) $$.xcarchive"
    test ! -e "$saved"
    mv "$archive" "$saved"
    archive="$saved"
    echo "Archive: $archive"
    xcodebuild -exportArchive -archivePath "$archive" -exportOptionsPlist "$work/Upload.plist" \
      -exportPath "$work/Upload" -allowProvisioningUpdates
    open -g -a Xcode "$archive" || echo "Open the archive in Xcode to refresh its status."
    printf 'When Apple finishes notarization, run Tools/release.sh finish %q\n' "$archive"
    ;;
  finish)
    archive="${2:?Pass the path to the submitted Framewell.xcarchive}"
    test -f "$archive/Info.plist"
    work="$(mktemp -d "${TMPDIR:-/tmp}/framewell-finish.XXXXXXXX")"
    trap 'rm -rf "$work"' EXIT
    app="$work/Export/Framewell.app"
    # Stapling a copy of the exact uploaded app needs no new signing session.
    # For archives with a different layout, ask Xcode to locate the product.
    submitted=("$archive"/Submissions/*/Framewell.app)
    if [[ "${#submitted[@]}" == 1 && -d "${submitted[0]}" ]]; then
      id="$(plutil -extract Distributions.0.identifier raw "$archive/Info.plist")"
      test "${submitted[0]}" = "$archive/Submissions/$id/Framewell.app"
      test "$(plutil -extract Distributions.0.uploadEvent.state raw "$archive/Info.plist")" = success
      mkdir -p "$work/Export"
      ditto "${submitted[0]}" "$app"
      xcrun stapler staple "$app"
    else
      xcodebuild -exportNotarizedApp -archivePath "$archive" -exportPath "$work/Export"
    fi
    test -f "$app/Contents/Info.plist"
    xcrun stapler validate "$app"
    ditto -c -k --sequesterRsrc --keepParent "$app" "$work/Framewell.zip"
    ditto -x -k "$work/Framewell.zip" "$work/Unpacked"
    app="$work/Unpacked/Framewell.app"
    xcrun lipo "$app/Contents/MacOS/Framewell" -verify_arch arm64 x86_64
    test ! -e "$app/Contents/embedded.provisionprofile"
    for dir in Design Scenery; do
      diff -qr "Resources/$dir" "$app/Contents/Resources/$dir"
    done
    diff -qr Docs/Examples/Walkthrough.framewell "$app/Contents/Resources/Walkthrough.framewell"
    for key in CFBundleIdentifier CFBundleVersion CFBundleShortVersionString LSMinimumSystemVersion; do
      test "$(plutil -extract "$key" raw "$app/Contents/Info.plist")" = "$(plutil -extract "$key" raw Resources/Info.plist)"
    done
    codesign --verify --deep --strict --all-architectures "$app"
    team="$(plutil -extract ApplicationProperties.Team raw "$archive/Info.plist")"
    for arch in arm64 x86_64; do
      info="$(codesign -dvvv --arch "$arch" "$app" 2>&1)"
      grep -q "^TeamIdentifier=$team$" <<< "$info"
      grep -q '^Authority=Developer ID Application:' <<< "$info"
      grep -q '^Timestamp=' <<< "$info"
      grep -q '(runtime)' <<< "$info"
      codesign -d --arch "$arch" --entitlements - --xml "$app" > "$work/entitlements.plist"
      python3 - "$work/entitlements.plist" <<'PY'
import plistlib
from pathlib import Path
import sys

signed = plistlib.loads(Path(sys.argv[1]).read_bytes())
declared = plistlib.loads(Path("Resources/Framewell.entitlements").read_bytes())
if signed.get("com.apple.security.get-task-allow") or signed != declared:
    sys.exit("Unexpected distribution entitlements")
PY
    done
    xcrun stapler validate "$app"
    syspolicy_check distribution "$app"
    spctl --assess --type execute --verbose=2 "$app"
    mkdir -p dist/public
    mv "$work/Framewell.zip" dist/public/
    (cd dist/public && shasum -a 256 Framewell.zip >Framewell.zip.sha256)
    echo "Created dist/public/Framewell.zip and Framewell.zip.sha256"
    ;;
  *) echo "Usage: Tools/release.sh submit | finish /path/to/Framewell.xcarchive" >&2; exit 2 ;;
esac
