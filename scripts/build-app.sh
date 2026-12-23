#!/bin/bash
# Construiește dist/Media Journal.app (semnat local). Cu --install îl pune în /Applications și face scurtătura de pe Desktop.
set -euo pipefail
cd "$(dirname "$0")/.."
swift build -c release --product MediaJournal
APP="dist/Media Journal.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$(swift build -c release --show-bin-path)/MediaJournal" "$APP/Contents/MacOS/"
if [ ! -f dist/AppIcon.icns ] || [ scripts/make_icon.swift -nt dist/AppIcon.icns ]; then
  swift scripts/make_icon.swift dist/AppIcon.iconset
  iconutil -c icns dist/AppIcon.iconset -o dist/AppIcon.icns
fi
cp dist/AppIcon.icns "$APP/Contents/Resources/"
cat > "$APP/Contents/Info.plist" <<'P'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>local.mediajournal</string>
<key>CFBundleName</key><string>Media Journal</string>
<key>CFBundleDisplayName</key><string>Media Journal</string>
<key>CFBundleExecutable</key><string>MediaJournal</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>1.0.0</string>
<key>CFBundleVersion</key><string>1</string>
<key>CFBundleDevelopmentRegion</key><string>ro</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>LSApplicationCategoryType</key><string>public.app-category.entertainment</string>
<key>NSHighResolutionCapable</key><true/>
<key>NSHumanReadableCopyright</key><string>Information courtesy of IMDb (https://www.imdb.com). Used with permission.</string>
</dict></plist>
P
codesign --force --sign - "$APP"
if [ "${1:-}" = "--install" ]; then
  rm -rf "/Applications/Media Journal.app"
  cp -R "$APP" /Applications/
  [ -e "$HOME/Desktop/Media Journal.app" ] || ln -s "/Applications/Media Journal.app" "$HOME/Desktop/Media Journal.app"
  echo "Instalat în /Applications, cu scurtătură pe Desktop."
fi
