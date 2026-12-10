#!/bin/zsh
# Builds the app and creates "Activity Switchboard.app" in this folder.
set -e
cd "$(dirname "$0")"
swift build -c release --arch arm64
BIN="$(swift build -c release --arch arm64 --show-bin-path)"
APP="Activity Switchboard.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN/ActivitySwitchboard" "$APP/Contents/MacOS/"
cp -R Resources/*.lproj "$APP/Contents/Resources/"     # languages: macOS picks the system one
iconutil -c icns Resources/icon.iconset -o "$APP/Contents/Resources/icon.icns"
strip -x "$APP/Contents/MacOS/ActivitySwitchboard" 2>/dev/null || true
# Fan helper: the app installs it only if Manual mode is chosen.
cp "$BIN/FanHelper" Resources/fan-helper.sh "$APP/Contents/Resources/"
strip -x "$APP/Contents/Resources/FanHelper" 2>/dev/null || true
codesign --force --sign - -i app.activityswitchboard.fan "$APP/Contents/Resources/FanHelper"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleDevelopmentRegion</key><string>en</string>
  <key>CFBundleName</key><string>Activity Switchboard</string>
  <key>CFBundleDisplayName</key><string>Activity Switchboard</string>
  <key>LSHasLocalizedDisplayName</key><true/>
  <key>CFBundleIdentifier</key><string>app.activityswitchboard</string>
  <key>CFBundleExecutable</key><string>ActivitySwitchboard</string>
  <key>CFBundleIconFile</key><string>icon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.2.0</string>
  <key>CFBundleVersion</key><string>8</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
PLIST
codesign --force --sign - "$APP"
echo "Done: $(pwd)/$APP ($(du -sh "$APP" | cut -f1))"
