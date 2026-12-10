#!/bin/zsh
# Builds the app and packs it into dist/ActivitySwitchboard-<version>.dmg.
set -e
cd "$(dirname "$0")"
./build.sh
APP="Activity Switchboard.app"
VERSION="$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$APP/Contents/Info.plist")"
TMP="$(mktemp -d)"
cp -R "$APP" "$TMP/"
ln -s /Applications "$TMP/Applications"
mkdir -p dist
DMG="dist/ActivitySwitchboard-$VERSION.dmg"
hdiutil create -quiet -ov -volname "Activity Switchboard" -srcfolder "$TMP" -format UDZO "$DMG"
rm -rf "$TMP"
shasum -a 256 "$DMG"
# Same file under a fixed name: upload both, so releases/latest/download/ActivitySwitchboard.dmg always works.
cp "$DMG" dist/ActivitySwitchboard.dmg
