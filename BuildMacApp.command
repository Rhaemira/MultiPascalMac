#!/bin/zsh
# Created by Amirali Yazdani on 10/16/26.
set -euo pipefail
cd "${0:A:h}"

VERSION="${VERSION:-1.1.0}"
swift build -c release --product MultiPascalMac

BIN=".build/release/MultiPascalMac"
APP="Multi-Pascal Mac.app"
ICON_SOURCE="Sources/MultiPascalMac/Resources/AppIcon.png"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/MultiPascalMac"
cp "$ICON_SOURCE" "$APP/Contents/Resources/AppIconPreview.png"

# Build the complete macOS .icns family from the 1024px master image.
ICONSET="$(mktemp -d)/AppIcon.iconset"
mkdir -p "$ICONSET"
trap 'rm -rf "${ICONSET:h}"' EXIT
make_icon() {
  local file="$1" size="$2"
  sips -z "$size" "$size" "$ICON_SOURCE" --out "$ICONSET/$file" >/dev/null
}
make_icon icon_16x16.png 16
make_icon icon_16x16@2x.png 32
make_icon icon_32x32.png 32
make_icon icon_32x32@2x.png 64
make_icon icon_128x128.png 128
make_icon icon_128x128@2x.png 256
make_icon icon_256x256.png 256
make_icon icon_256x256@2x.png 512
make_icon icon_512x512.png 512
make_icon icon_512x512@2x.png 1024
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"

cp "Sources/MultiPascalMac/Info.plist" "$APP/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleVersion ${VERSION}" "$APP/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString ${VERSION}" "$APP/Contents/Info.plist"

echo "Built app bundle with custom icon: $APP"
