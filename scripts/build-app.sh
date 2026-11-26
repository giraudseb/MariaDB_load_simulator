#!/bin/bash
# Builds dist/LoadSimulator.app and dist/LoadSimulator.app.zip
# Usage: scripts/build-app.sh [version]
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION="${1:-1.0.0}"
WORK="$(mktemp -d)"
APP="$WORK/LoadSimulator.app"
trap 'rm -rf "$WORK"' EXIT

swift build -c release
BIN="$(swift build -c release --show-bin-path)"

mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN/LoadSimulator" "$APP/Contents/MacOS/LoadSimulator"
cp -R "$BIN/LoadSimulator_LoadSimulator.bundle" "$APP/Contents/Resources/"

# Icon: official vertical logo on a white tile
swift scripts/make-icon.swift Assets/Logos/mariadb-vertical-black.svg "$WORK/icon-1024.png"
ICONSET="$WORK/AppIcon.iconset"
mkdir -p "$ICONSET"
for s in 16 32 128 256 512; do
    sips -z $s $s "$WORK/icon-1024.png" --out "$ICONSET/icon_${s}x${s}.png" >/dev/null
    sips -z $((s * 2)) $((s * 2)) "$WORK/icon-1024.png" --out "$ICONSET/icon_${s}x${s}@2x.png" >/dev/null
done
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"

cat > "$APP/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key><string>LoadSimulator</string>
    <key>CFBundleIdentifier</key><string>io.github.giraudseb.loadsimulator</string>
    <key>CFBundleName</key><string>MariaDB Load Simulator</string>
    <key>CFBundleDisplayName</key><string>MariaDB Load Simulator</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>${VERSION}</string>
    <key>CFBundleVersion</key><string>${VERSION}</string>
    <key>LSMinimumSystemVersion</key><string>14.0</string>
    <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
EOF

# macOS may re-add com.apple.provenance between cleaning and signing, so retry.
for attempt in 1 2 3 4 5; do
    xattr -cr "$APP"
    if codesign --force --deep --sign - "$APP" 2>/dev/null; then break; fi
    [ "$attempt" = 5 ] && { echo "codesign failed" >&2; exit 1; }
done
codesign --verify --deep --strict "$APP"

mkdir -p dist
rm -rf dist/LoadSimulator.app dist/LoadSimulator.app.zip
ditto -c -k --keepParent --norsrc --noextattr "$APP" dist/LoadSimulator.app.zip
ditto -x -k dist/LoadSimulator.app.zip dist
echo "Built dist/LoadSimulator.app and dist/LoadSimulator.app.zip (version $VERSION)"
