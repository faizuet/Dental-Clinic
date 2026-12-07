#!/bin/bash
# Wraps the built app in a disk image. Run on the Mac after package-app.sh.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
APP="$ROOT/nabi_dental_app/build/macos/Build/Products/Release/Nabi Dental Clinic.app"
STAGE="$ROOT/dist/dmg-stage"
DMG="$ROOT/dist/Nabi Dental Clinic.dmg"

if [[ ! -d "$APP" ]]; then
  echo "Build the app first with scripts/macos/package-app.sh." >&2
  exit 1
fi

rm -rf "$STAGE"
mkdir -p "$STAGE" "$ROOT/dist"
cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Applications"
rm -f "$DMG"
hdiutil create -volname "Nabi Dental Clinic" -srcfolder "$STAGE" -ov -format UDZO "$DMG"
echo "Installer ready: $DMG"
