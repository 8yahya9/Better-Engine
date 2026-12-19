#!/usr/bin/env bash
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
BINARY_NAME="AuraEngine"
DISPLAY_NAME="Better Engine"
BUILD_DIR="$PROJECT_DIR/.build/release"
DIST_DIR="$PROJECT_DIR/dist"
APP_BUNDLE="$DIST_DIR/$DISPLAY_NAME.app"

cd "$PROJECT_DIR"

echo "==> Building $DISPLAY_NAME (release)..."
swift build -c release --disable-sandbox

echo "==> Packaging $APP_BUNDLE..."
rm -rf "$DIST_DIR/AuraEngine.app" "$APP_BUNDLE"
mkdir -p "$APP_BUNDLE/Contents/MacOS" "$APP_BUNDLE/Contents/Resources"

cp "$BUILD_DIR/$BINARY_NAME" "$APP_BUNDLE/Contents/MacOS/BetterEngine"
chmod +x "$APP_BUNDLE/Contents/MacOS/BetterEngine"

# Generate crisp multi-resolution .icns app icon + in-app AppLogo.png from Resources/AppLogo.jpg
swift "$PROJECT_DIR/Scripts/generate_icon.swift" \
    "$PROJECT_DIR/Resources/AppLogo.jpg" \
    "$APP_BUNDLE/Contents/Resources/AppIcon.icns" \
    "$APP_BUNDLE/Contents/Resources/AppLogo.png"

# Bundle authentic open-source Rainmeter fonts
if [ -d "$PROJECT_DIR/Resources/Fonts" ]; then
    mkdir -p "$APP_BUNDLE/Contents/Resources/Fonts"
    cp "$PROJECT_DIR/Resources/Fonts/"*.ttf "$APP_BUNDLE/Contents/Resources/Fonts/" 2>/dev/null || true
    cp "$PROJECT_DIR/Resources/Fonts/"*.otf "$APP_BUNDLE/Contents/Resources/Fonts/" 2>/dev/null || true
    echo "==> Bundled $(ls -1 "$APP_BUNDLE/Contents/Resources/Fonts" | wc -l | tr -d ' ') Rainmeter font files"
fi

cat > "$APP_BUNDLE/Contents/Info.plist" << 'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleExecutable</key>
    <string>BetterEngine</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>com.betterengine.macos</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>Better Engine</string>
    <key>CFBundleDisplayName</key>
    <string>Better Engine</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>1.0.0</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSMicrophoneUsageDescription</key>
    <string>Better Engine optionally uses audio input for real-time audio-reactive wallpapers and spectrum visualizers.</string>
    <key>NSScreenCaptureUsageDescription</key>
    <string>Better Engine uses Screen Recording only when you choose to mirror a live macOS application window as an Application Wallpaper.</string>
    <key>NSAppTransportSecurity</key>
    <dict>
        <key>NSAllowsArbitraryLoads</key>
        <true/>
    </dict>
</dict>
</plist>
PLIST

echo "==> Ad-hoc code signing $APP_BUNDLE..."
codesign --force --deep --sign - "$APP_BUNDLE"

echo "==> Done! App bundle created at: $APP_BUNDLE"
