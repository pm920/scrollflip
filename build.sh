#!/bin/bash
# Builds ScrollFlip.app (universal: Apple silicon + Intel) into ./build and
# installs it into /Applications. Pass --no-install to only build.
set -euo pipefail

SRC="$(cd "$(dirname "$0")" && pwd)"
OUT="$SRC/build"
APP="$OUT/ScrollFlip.app"
ID="io.github.pm920.scrollflip"
VERSION="1.0.0"
MIN_OS="13.0"

INSTALL=1
[[ "${1:-}" == "--no-install" ]] && INSTALL=0

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key>              <string>ScrollFlip</string>
    <key>CFBundleDisplayName</key>       <string>ScrollFlip</string>
    <key>CFBundleIdentifier</key>        <string>${ID}</string>
    <key>CFBundleExecutable</key>        <string>ScrollFlip</string>
    <key>CFBundlePackageType</key>       <string>APPL</string>
    <key>CFBundleShortVersionString</key><string>${VERSION}</string>
    <key>CFBundleVersion</key>           <string>${VERSION}</string>
    <key>LSMinimumSystemVersion</key>    <string>${MIN_OS}</string>
    <key>LSUIElement</key>               <true/>
    <key>NSPrincipalClass</key>          <string>NSApplication</string>
    <key>NSHumanReadableCopyright</key>  <string>MIT License</string>
</dict>
</plist>
PLIST

printf 'APPL????' > "$APP/Contents/PkgInfo"

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
for arch in arm64 x86_64; do
    swiftc -O \
        -target "$arch-apple-macos$MIN_OS" \
        -framework Cocoa \
        -o "$TMP/ScrollFlip-$arch" \
        "$SRC/main.swift"
done
lipo -create -output "$APP/Contents/MacOS/ScrollFlip" "$TMP/ScrollFlip-arm64" "$TMP/ScrollFlip-x86_64"

# Ad-hoc signature with the hardened runtime, so the Accessibility grant is tied
# to a stable code identity. A build with changed code may need a fresh grant.
codesign --force --sign - --options runtime --identifier "$ID" "$APP"
codesign --verify --verbose "$APP"
plutil -lint "$APP/Contents/Info.plist"
echo "Built $APP"

if [[ $INSTALL == 1 ]]; then
    pkill -x ScrollFlip 2>/dev/null || true
    rm -rf "/Applications/ScrollFlip.app"
    ditto "$APP" "/Applications/ScrollFlip.app"
    open "/Applications/ScrollFlip.app"
    echo "Installed /Applications/ScrollFlip.app"
fi
