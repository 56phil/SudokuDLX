#!/bin/bash
# Build SudokuDLX.app from the Swift package.
set -e

PROJECT_DIR="$(cd "$(dirname "$0")" && pwd)"
DIST_DIR="$PROJECT_DIR/dist"
APP_DIR="$DIST_DIR/SudokuDLX.app"
BINARY="$PROJECT_DIR/.build/release/SudokuDLX"
BUILD_NUMBER="${BUILD_NUMBER:-1}"

# The newest tag is the version; without one, fall back to the version this
# first release ships as.
VERSION="${VERSION:-$(git -C "$PROJECT_DIR" describe --tags --abbrev=0 2>/dev/null | sed 's/^v//')}"
VERSION="${VERSION:-0.1.0}"

echo "=== Version $VERSION ==="
echo "=== Building release binary ==="
cd "$PROJECT_DIR"
swift build -c release

echo "=== Assembling .app bundle ==="
rm -rf "$APP_DIR"
mkdir -p "$APP_DIR/Contents/MacOS" "$APP_DIR/Contents/Resources"

cp "$BINARY" "$APP_DIR/Contents/MacOS/SudokuDLX"
chmod +x "$APP_DIR/Contents/MacOS/SudokuDLX"

cp "$PROJECT_DIR/Sources/SudokuDLXUI/Resources/AppIcon.icns" \
  "$APP_DIR/Contents/Resources/AppIcon.icns"

# The privacy manifest belongs at the bundle root, in Contents/Resources; App
# Review reads it there, and nothing in a SwiftPM build puts one in an app
# bundle. This root copy serves macOS; Sources/SudokuDLXiOS/PrivacyInfo.xcprivacy
# serves the iOS app. Both declare UserDefaults (reason CA92.1), the only
# required-reason API either app uses.
cp "$PROJECT_DIR/PrivacyInfo.xcprivacy" \
  "$APP_DIR/Contents/Resources/PrivacyInfo.xcprivacy"

# SwiftPM resource bundles land next to the binary; the app needs them under
# Contents/Resources to find them at runtime. Both the UI bundle (samples, icon)
# and the kit bundle (the corpus) are copied.
cp -R "$PROJECT_DIR/.build/release/"*.bundle \
  "$APP_DIR/Contents/Resources/" 2>/dev/null || true

echo -n "APPL????" > "$APP_DIR/Contents/PkgInfo"

cat > "$APP_DIR/Contents/Info.plist" << PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleDisplayName</key>
    <string>Sudoku DLX</string>
    <key>CFBundleExecutable</key>
    <string>SudokuDLX</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>com.philhuffman.sudokudlx</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>Sudoku DLX</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>${VERSION}</string>
    <key>CFBundleVersion</key>
    <string>${BUILD_NUMBER}</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSPrincipalClass</key>
    <string>NSApplication</string>
    <key>LSUIElement</key>
    <false/>
</dict>
</plist>
PLIST

# An ad-hoc signature covers Contents/Resources; the linker's own signature
# does not, and `codesign --verify` reports the missing resource seal.
echo "=== Signing (ad-hoc) ==="
codesign --force --deep --sign - "$APP_DIR"

echo "=== App bundle ready: $APP_DIR ==="
