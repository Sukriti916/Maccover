#!/bin/bash
# Package build/CozyDesktop.app into a compressed drag-to-Applications disk image.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP="$ROOT/build/CozyDesktop.app"
DMG="$ROOT/build/CozyDesktop.dmg"
STAGING="$ROOT/build/dmg-staging"
IDENTITY="${SIGN_IDENTITY:-}"

if [[ ! -d "$APP" ]]; then
  echo "Missing $APP. Run scripts/build-app.sh first." >&2
  exit 1
fi

rm -rf "$STAGING" "$DMG"
mkdir -p "$STAGING"
cp -R "$APP" "$STAGING/CozyDesktop.app"
ln -s /Applications "$STAGING/Applications"

hdiutil create \
  -volname "CozyDesktop" \
  -srcfolder "$STAGING" \
  -ov \
  -format UDZO \
  "$DMG"

rm -rf "$STAGING"

if [[ -n "$IDENTITY" ]]; then
  codesign --force --sign "$IDENTITY" "$DMG"
  codesign --verify --verbose=2 "$DMG"
fi

echo "Packaged $DMG"
