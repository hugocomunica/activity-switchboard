#!/bin/zsh
# Builds the app and creates "Activity Switchboard.app" in this folder.
set -e
cd "$(dirname "$0")"
# One copy for Apple silicon and one for Intel, joined in a universal app.
# Recent Command Line Tools no longer include Swift's Intel compatibility library for macOS 12, hence the
# last flags: the app uses the Swift runtime that macOS 12 already has (tested on a Mac with Monterey).
swift build -c release --arch arm64 --scratch-path .build/arm64
swift build -c release --arch x86_64 --scratch-path .build/x86_64 -Xswiftc -runtime-compatibility-version -Xswiftc none
BIN="$(swift build -c release --arch arm64 --scratch-path .build/arm64 --show-bin-path)"
BIN_INTEL="$(swift build -c release --arch x86_64 --scratch-path .build/x86_64 --show-bin-path)"
APP="Activity Switchboard.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
lipo -create "$BIN/ActivitySwitchboard" "$BIN_INTEL/ActivitySwitchboard" -output "$APP/Contents/MacOS/ActivitySwitchboard"
cp -R Resources/*.lproj "$APP/Contents/Resources/"     # languages: macOS picks the system one
iconutil -c icns Resources/icon.iconset -o "$APP/Contents/Resources/icon.icns"
strip -x "$APP/Contents/MacOS/ActivitySwitchboard" 2>/dev/null || true
# Fan helper: the app installs it only if Manual mode is chosen.
cp Resources/fan-helper.sh "$APP/Contents/Resources/"
lipo -create "$BIN/FanHelper" "$BIN_INTEL/FanHelper" -output "$APP/Contents/Resources/FanHelper"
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
  <key>CFBundleShortVersionString</key><string>1.3.1</string>
  <key>CFBundleVersion</key><string>10</string>
  <key>LSMinimumSystemVersion</key><string>12.0</string>
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
PLIST
codesign --force --sign - "$APP"
echo "Done: $(pwd)/$APP ($(du -sh "$APP" | cut -f1))"
