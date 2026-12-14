#!/bin/zsh
# Builds dist/Mopsy.app (menu bar app + the mopsy CLI inside it). Needs only the Swift command line tools.
set -euo pipefail
cd "${0:A:h}/.."

VERSION=${VERSION:-$(cat VERSION)}
BUILD=$(git rev-list --count HEAD 2>/dev/null || echo 1)
APP=dist/Mopsy.app
ICON_DIR=$(mktemp -d "${TMPDIR:-/tmp}/mopsy-icon.XXXXXX")
trap 'rm -rf "$ICON_DIR"' EXIT

swift build -c release --product MopsyApp
swift build -c release --product mopsy
BIN=$(swift build -c release --show-bin-path)

swift scripts/make-icon.swift "$ICON_DIR/AppIcon.icns"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN/MopsyApp" "$APP/Contents/MacOS/MopsyApp"
cp "$BIN/mopsy" "$APP/Contents/Resources/mopsy"
cp "$ICON_DIR/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
# `mopsy update` and `mopsy remove` run the same installer users download.
cp scripts/install-release.sh "$APP/Contents/Resources/install-release.sh"
sed -e "s/__VERSION__/$VERSION/" -e "s/__BUILD__/$BUILD/" Resources/Info.plist > "$APP/Contents/Info.plist"
plutil -lint "$APP/Contents/Info.plist" >/dev/null

# Ad-hoc signature: no developer account needed. Not sandboxed, because it must inspect and signal other processes.
codesign --force --sign - "$APP/Contents/Resources/mopsy"
codesign --force --sign - "$APP"
codesign --verify --strict "$APP"
echo "built $APP ($VERSION, build $BUILD)"
