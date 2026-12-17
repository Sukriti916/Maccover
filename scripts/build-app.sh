#!/bin/bash
# Build a universal macOS 13+ CozyDesktop.app with swiftc (no Xcode project, no third-party packages).
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

APP="$ROOT/build/CozyDesktop.app"
BIN="$APP/Contents/MacOS/CozyDesktop"
ICONSET="$ROOT/build/AppIcon.iconset"
SDK="$(xcrun --sdk macosx --show-sdk-path)"
IDENTITY="${SIGN_IDENTITY:--}"

export MACOSX_DEPLOYMENT_TARGET="13.0"

echo "swiftc:"
xcrun swiftc --version
echo "SDK: $SDK"

plutil -lint "$ROOT/Info.plist"
plutil -lint "$ROOT/scripts/entitlements.plist"

shopt -s nullglob
files=(Sources/CozyDesktop/*.swift)
shopt -u nullglob
if [[ ${#files[@]} -eq 0 ]]; then
  echo "No Swift sources in Sources/CozyDesktop" >&2
  exit 1
fi

wallpaper_count="$(find "$ROOT/Resources/Wallpapers" -name '*.jpg' | wc -l | tr -d ' ')"
if [[ "$wallpaper_count" -lt 6 ]]; then
  echo "Expected 6 wallpapers in Resources/Wallpapers, found $wallpaper_count" >&2
  exit 1
fi
if [[ ! -f "$ROOT/Resources/appicon-source.jpg" ]]; then
  echo "Missing Resources/appicon-source.jpg" >&2
  exit 1
fi

rm -rf "$APP" "$ICONSET"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources/Wallpapers" "$ICONSET"

SRC="$ROOT/Resources/appicon-source.jpg"
render_icon() {
  local size="$1"
  local name="$2"
  sips -s format png -z "$size" "$size" "$SRC" --out "$ICONSET/$name" >/dev/null
}
render_icon 16 "icon_16x16.png"
render_icon 32 "icon_16x16@2x.png"
render_icon 32 "icon_32x32.png"
render_icon 64 "icon_32x32@2x.png"
render_icon 128 "icon_128x128.png"
render_icon 256 "icon_128x128@2x.png"
render_icon 256 "icon_256x256.png"
render_icon 512 "icon_256x256@2x.png"
render_icon 512 "icon_512x512.png"
render_icon 1024 "icon_512x512@2x.png"
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"

compile_arch() {
  local arch="$1"
  local output="$2"
  echo "Compiling ${arch}..."
  xcrun swiftc -O -wmo -swift-version 5 \
    -target "${arch}-apple-macos13.0" \
    -sdk "$SDK" \
    -framework AppKit \
    -framework SwiftUI \
    -framework Combine \
    -framework CoreGraphics \
    -framework QuartzCore \
    -framework CoreImage \
    -framework AVFoundation \
    -framework Foundation \
    -o "$output" \
    "${files[@]}"
}

compile_arch "arm64" "$ROOT/build/CozyDesktop-arm64"
compile_arch "x86_64" "$ROOT/build/CozyDesktop-x86_64"
lipo -create -output "$BIN" "$ROOT/build/CozyDesktop-arm64" "$ROOT/build/CozyDesktop-x86_64"
rm -f "$ROOT/build/CozyDesktop-arm64" "$ROOT/build/CozyDesktop-x86_64"
lipo "$BIN" -verify_arch arm64
lipo "$BIN" -verify_arch x86_64
lipo -info "$BIN"

cp "$ROOT/Info.plist" "$APP/Contents/Info.plist"
printf 'APPL????' > "$APP/Contents/PkgInfo"
cp "$ROOT/Resources/Wallpapers/"*.jpg "$APP/Contents/Resources/Wallpapers/"

if [[ "$IDENTITY" == "-" ]]; then
  echo "Ad-hoc signing…"
  codesign --force --sign - "$APP"
else
  echo "Developer ID signing with hardened runtime (${IDENTITY})..."
  codesign --force --options runtime --timestamp --entitlements "$ROOT/scripts/entitlements.plist" --sign "$IDENTITY" "$APP"
fi

codesign --verify --deep --strict --verbose=2 "$APP"
echo "Built $APP"
