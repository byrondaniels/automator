#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="Automatowl"
BUNDLE_ID="com.localfirst.automatowl"
SIGN_IDENTITY="${SIGN_IDENTITY:--}"
BUILD_DIR="$ROOT_DIR/build"
APP_DIR="$BUILD_DIR/$APP_NAME.app"
INSTALLED_APP_DIR="/Applications/$APP_NAME.app"
CONTENTS_DIR="$APP_DIR/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"
ICON_FILE="$ROOT_DIR/Assets/AppIcon.icns"

cd "$ROOT_DIR"
swift build --product "$APP_NAME"
swift scripts/generate-icon.swift
iconutil -c icns "$ROOT_DIR/Assets/AppIcon.iconset" -o "$ICON_FILE"

rm -rf "$APP_DIR"
rm -rf "$BUILD_DIR/Automator.app"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR"
cp "$ROOT_DIR/.build/debug/$APP_NAME" "$MACOS_DIR/$APP_NAME"
cp "$ICON_FILE" "$RESOURCES_DIR/AppIcon.icns"

cat > "$CONTENTS_DIR/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleExecutable</key>
    <string>$APP_NAME</string>
    <key>CFBundleIdentifier</key>
    <string>$BUNDLE_ID</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>$APP_NAME</string>
    <key>CFBundleDisplayName</key>
    <string>$APP_NAME</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>0.1.0</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>NSPrincipalClass</key>
    <string>NSApplication</string>
    <key>NSScreenCaptureUsageDescription</key>
    <string>Automatowl captures local screenshots during recording so it can run on-device OCR and summarize workflows.</string>
    <key>NSInputMonitoringUsageDescription</key>
    <string>Automatowl listens for global keyboard shortcuts and mouse metadata during recording. Typed text is not stored.</string>
    <key>NSAppleEventsUsageDescription</key>
    <string>Automatowl may inspect app context locally to identify automation opportunities.</string>
</dict>
</plist>
PLIST

if [[ "$SIGN_IDENTITY" == "-" ]]; then
    codesign --force --deep --sign - "$APP_DIR" >/dev/null
    SIGNING_NOTE="ad-hoc signed"
else
    codesign --force --deep --options runtime --timestamp --sign "$SIGN_IDENTITY" "$APP_DIR" >/dev/null
    SIGNING_NOTE="signed with $SIGN_IDENTITY"
fi

rm -rf "$INSTALLED_APP_DIR"
cp -R "$APP_DIR" "$INSTALLED_APP_DIR"
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$INSTALLED_APP_DIR" >/dev/null 2>&1 || true

echo "Built $APP_DIR"
echo "Installed $INSTALLED_APP_DIR"
echo "Open it with: open '$INSTALLED_APP_DIR'"
echo "Signing: $SIGNING_NOTE"
echo "For stable Privacy & Security identity, set SIGN_IDENTITY to a Developer ID or Apple Development certificate."
echo "macOS may create duplicate Privacy & Security entries after ad-hoc rebuilds; quit/reopen after granting permissions."
