#!/bin/bash
# Builds build/Mole GUI.app (Intel x86_64) and a zip next to it.
# Usage: scripts/build-app.sh
set -euo pipefail
cd "$(dirname "$0")/.."

ARCH=x86_64
VERSION="$(tr -d '[:space:]' < VERSION)"
BUILD="$(git rev-list --count HEAD 2> /dev/null || echo 1)"
APP="build/Mole GUI.app"

swift build -c release --arch "$ARCH" --product MoleGUI
BIN="$(swift build -c release --arch "$ARCH" --show-bin-path)"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN/MoleGUI" "$APP/Contents/MacOS/MoleGUI"
strip -x "$APP/Contents/MacOS/MoleGUI"
cp THIRD_PARTY_NOTICES.md "$APP/Contents/Resources/"
sed -e "s/__VERSION__/$VERSION/" -e "s/__BUILD__/$BUILD/" Resources/Info.plist > "$APP/Contents/Info.plist"
plutil -lint "$APP/Contents/Info.plist"

# Ad-hoc signature: enough to run locally. Set SIGN_IDENTITY for a Developer ID build.
codesign --force --options runtime --entitlements Resources/MoleGUI.entitlements \
    --sign "${SIGN_IDENTITY:--}" "$APP"
codesign --verify --strict "$APP"

ditto -c -k --keepParent "$APP" "build/Mole-GUI-$VERSION-intel.zip"
echo "Built $APP $VERSION ($BUILD), $(lipo -archs "$APP/Contents/MacOS/MoleGUI")"
