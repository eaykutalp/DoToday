#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
configuration="${1:-release}"
swift build -c "$configuration" -j 4
bin="$(swift build -c "$configuration" --show-bin-path)"
app="$PWD/DoToday.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$bin/DoToday" "$app/Contents/MacOS/DoToday.new"
mv -f "$app/Contents/MacOS/DoToday.new" "$app/Contents/MacOS/DoToday"
cp -Rf "$bin/GRDB_GRDB.bundle" "$app/Contents/Resources/"
swift Scripts/Icon.swift .build/DoToday.iconset
iconutil -c icns .build/DoToday.iconset -o "$app/Contents/Resources/DoToday.icns"
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleName</key><string>DoToday</string>
<key>CFBundleIdentifier</key><string>local.dotoday.mac</string>
<key>CFBundleExecutable</key><string>DoToday</string>
<key>CFBundleIconFile</key><string>DoToday</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>1.0</string>
<key>CFBundleVersion</key><string>1</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>CFBundleLocalizations</key><array><string>tr</string><string>en</string></array>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
codesign --force --deep --sign - "$app"
codesign --verify --deep --strict "$app"
