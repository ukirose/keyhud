#!/bin/bash
# Build KeyHUD.app.
#
# Signs with the "KeyHUD Dev" self-signed identity when it exists (see setup-signing.sh)
# so that Accessibility / Input Monitoring grants survive rebuilds. Falls back to ad-hoc,
# which works but silently revokes those grants on every build.
set -euo pipefail
cd "$(dirname "$0")"

APP="KeyHUD.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"

cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleExecutable</key>        <string>KeyHUD</string>
  <key>CFBundleIdentifier</key>        <string>dev.rose.keyhud</string>
  <key>CFBundleName</key>              <string>KeyHUD</string>
  <key>CFBundlePackageType</key>       <string>APPL</string>
  <key>CFBundleShortVersionString</key><string>0.1</string>
  <key>CFBundleIconFile</key>          <string>KeyHUD</string>
  <key>LSMinimumSystemVersion</key>    <string>13.0</string>
  <key>LSUIElement</key>               <true/>
</dict>
</plist>
PLIST

# Built through SPM so the same sources the tests import are the ones shipped; the .app
# is then assembled around the executable SPM produces.
swift build -c release --product KeyHUDApp
cp "$(swift build -c release --product KeyHUDApp --show-bin-path)/KeyHUDApp" \
   "$APP/Contents/MacOS/KeyHUD"

# The icon is drawn by the app itself, from the same palette the panel uses, on every
# build. Nothing about it is checked in: a PNG in the repository is a decision made once
# that stops agreeing with the code the moment the palette moves, and it needs an image
# editor to change. `iconutil` ships with macOS.
ICONSET="$(mktemp -d)/KeyHUD.iconset"
mkdir -p "$APP/Contents/Resources"
"$APP/Contents/MacOS/KeyHUD" --write-iconset "$ICONSET" >/dev/null
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/KeyHUD.icns"
rm -rf "$(dirname "$ICONSET")"

IDENTITY="-"
if security find-identity -v -p codesigning 2>/dev/null | grep -q "KeyHUD Dev"; then
  IDENTITY="KeyHUD Dev"
else
  echo "note: signing ad-hoc — run ./setup-signing.sh once to stop losing TCC grants on rebuild"
fi
codesign --force --sign "$IDENTITY" --identifier dev.rose.keyhud "$APP"

echo "built $(pwd)/$APP  (signed with: $IDENTITY)"
