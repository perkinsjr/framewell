#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
src="${SOURCE_APP:-$PWD/dist/Framewell.app}"
codesign --verify --deep --strict "$src"
destination="${DESTINATION:-/Applications}"
target="$destination/Framewell.app"
mkdir -p "$destination"
if [ -e "$target" ]; then
  [ "$(/usr/libexec/PlistBuddy -c Print:CFBundleIdentifier "$target/Contents/Info.plist")" = "app.framewell.mac" ] || { echo "A different app uses this name."; exit 1; }
  if pgrep -x Framewell > /dev/null; then echo "Quit Framewell before updating."; exit 1; fi
fi
stage="$(mktemp -d "$destination/.framewell.XXXXXXXX")"
cleanup_install_stage() {
  if [ -d "$stage/Previous.app" ]; then
    if [ ! -e "$target" ]; then mv "$stage/Previous.app" "$target"; else echo "Previous build preserved in $stage"; return; fi
  fi
  rm -rf "$stage"
}
trap cleanup_install_stage EXIT
ditto "$src" "$stage/Framewell.app"
codesign --verify --deep --strict "$stage/Framewell.app"
if [ -e "$target" ]; then
  mv "$target" "$stage/Previous.app"
fi
mv "$stage/Framewell.app" "$target"
if ! codesign --verify --deep --strict "$target"; then
  mv "$target" "$stage/Framewell.app"
  exit 1
fi
trap - EXIT
rm -rf "$stage"
echo "Installed $target"
