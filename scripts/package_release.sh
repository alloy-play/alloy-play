#!/usr/bin/env bash
set -euo pipefail

# Packages a portable, release-optimized Apple Silicon AlloyPlay.app, DMG installer,
# ZIP archive, and SHA256SUMS.txt into dist/.
#
# Usage:
#   ./scripts/package_release.sh [version]
# Example:
#   ./scripts/package_release.sh 0.1.0

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
RAW_VERSION="${1:-0.1.0}"
VERSION="${RAW_VERSION#v}"
BUILD_NUMBER="${ALLOYPLAY_BUILD_NUMBER:-1}"
DIST_DIR="$ROOT_DIR/dist"
STAGE_DIR="$DIST_DIR/.stage"
WORK_DIR="$DIST_DIR/.build-release"
TARGET_TRIPLE="arm64-apple-macosx14.0"
SDK_PATH="$(xcrun --show-sdk-path)"

cd "$ROOT_DIR"

echo "==> Packaging AlloyPlay v${VERSION} (arm64, macOS 14+)"
rm -rf "$STAGE_DIR" "$WORK_DIR"
mkdir -p "$DIST_DIR" "$STAGE_DIR" "$WORK_DIR"

# 1. Compile release-optimized AlloyPlayCore
CORE_SOURCES=("$ROOT_DIR"/Sources/AlloyPlayCore/*.swift)
swiftc \
  -O \
  -swift-version 6 \
  -target "$TARGET_TRIPLE" \
  -sdk "$SDK_PATH" \
  -emit-module \
  -emit-module-path "$WORK_DIR/AlloyPlayCore.swiftmodule" \
  -emit-library \
  -module-name AlloyPlayCore \
  -Xlinker -install_name -Xlinker "@rpath/libAlloyPlayCore.dylib" \
  -o "$WORK_DIR/libAlloyPlayCore.dylib" \
  "${CORE_SOURCES[@]}"

# 2. Compile release-optimized AlloyPlayUI
UI_SOURCES=("$ROOT_DIR"/Sources/AlloyPlayUI/*.swift)
swiftc \
  -O \
  -swift-version 6 \
  -target "$TARGET_TRIPLE" \
  -sdk "$SDK_PATH" \
  -I "$WORK_DIR" \
  -L "$WORK_DIR" \
  -lAlloyPlayCore \
  -emit-module \
  -emit-module-path "$WORK_DIR/AlloyPlayUI.swiftmodule" \
  -emit-library \
  -module-name AlloyPlayUI \
  -Xlinker -install_name -Xlinker "@rpath/libAlloyPlayUI.dylib" \
  -o "$WORK_DIR/libAlloyPlayUI.dylib" \
  "${UI_SOURCES[@]}"

# 3. Compile portable alloyplay CLI (links @executable_path/../Frameworks)
CLI_SOURCES=("$ROOT_DIR"/Sources/AlloyPlayCLI/*.swift)
swiftc \
  -O \
  -swift-version 6 \
  -target "$TARGET_TRIPLE" \
  -sdk "$SDK_PATH" \
  -parse-as-library \
  -I "$WORK_DIR" \
  -L "$WORK_DIR" \
  -lAlloyPlayCore \
  -Xlinker -rpath -Xlinker "@executable_path/../Frameworks" \
  -o "$WORK_DIR/alloyplay" \
  "${CLI_SOURCES[@]}"

# 4. Compile portable AlloyPlayApp desktop binary (links ONLY @executable_path/../Frameworks)
APP_SOURCES=("$ROOT_DIR"/Sources/AlloyPlayApp/*.swift)
swiftc \
  -O \
  -swift-version 6 \
  -target "$TARGET_TRIPLE" \
  -sdk "$SDK_PATH" \
  -parse-as-library \
  -I "$WORK_DIR" \
  -L "$WORK_DIR" \
  -lAlloyPlayCore \
  -lAlloyPlayUI \
  -Xlinker -rpath -Xlinker "@executable_path/../Frameworks" \
  -o "$WORK_DIR/AlloyPlayApp" \
  "${APP_SOURCES[@]}"

# 5. Assemble portable AlloyPlay.app bundle
APP_BUNDLE="$STAGE_DIR/AlloyPlay.app"
mkdir -p \
  "$APP_BUNDLE/Contents/MacOS" \
  "$APP_BUNDLE/Contents/Frameworks" \
  "$APP_BUNDLE/Contents/Resources"

cp "$WORK_DIR/AlloyPlayApp" "$APP_BUNDLE/Contents/MacOS/AlloyPlayApp"
cp "$WORK_DIR/alloyplay" "$APP_BUNDLE/Contents/MacOS/alloyplay"
cp "$WORK_DIR/libAlloyPlayCore.dylib" "$APP_BUNDLE/Contents/Frameworks/"
cp "$WORK_DIR/libAlloyPlayUI.dylib" "$APP_BUNDLE/Contents/Frameworks/"

if [[ -f "$ROOT_DIR/Assets/AppIcon.icns" ]]; then
  cp "$ROOT_DIR/Assets/AppIcon.icns" "$APP_BUNDLE/Contents/Resources/AppIcon.icns"
fi
if [[ -f "$ROOT_DIR/Assets/AlloyPlayLogo.png" ]]; then
  cp "$ROOT_DIR/Assets/AlloyPlayLogo.png" "$APP_BUNDLE/Contents/Resources/AlloyPlayLogo.png"
fi

cat > "$APP_BUNDLE/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleDevelopmentRegion</key>
  <string>en</string>
  <key>CFBundleExecutable</key>
  <string>AlloyPlayApp</string>
  <key>CFBundleIconFile</key>
  <string>AppIcon</string>
  <key>CFBundleIdentifier</key>
  <string>dev.alloyplay.app</string>
  <key>CFBundleInfoDictionaryVersion</key>
  <string>6.0</string>
  <key>CFBundleName</key>
  <string>AlloyPlay</string>
  <key>CFBundleDisplayName</key>
  <string>AlloyPlay</string>
  <key>CFBundlePackageType</key>
  <string>APPL</string>
  <key>CFBundleShortVersionString</key>
  <string>${VERSION}</string>
  <key>CFBundleVersion</key>
  <string>${BUILD_NUMBER}</string>
  <key>LSMinimumSystemVersion</key>
  <string>14.0</string>
  <key>LSApplicationCategoryType</key>
  <string>public.app-category.games</string>
  <key>LSSupportsGameMode</key>
  <true/>
  <key>GCSupportsControllerUserInteraction</key>
  <true/>
  <key>NSHighResolutionCapable</key>
  <true/>
</dict>
</plist>
PLIST

# Verify zero hardcoded local build paths in Mach-O load commands
if otool -l "$APP_BUNDLE/Contents/MacOS/AlloyPlayApp" | tail -n +2 | grep -q "$ROOT_DIR"; then
  echo "ERROR: Hardcoded local path found in AlloyPlayApp load commands!" >&2
  exit 1
fi

# 6. Code sign (Developer ID if configured, otherwise ad-hoc for Apple Silicon)
SIGN_IDENTITY="${DEVELOPER_ID_APP:--}"
if [[ "$SIGN_IDENTITY" == "-" ]]; then
  echo "==> Ad-hoc code signing AlloyPlay.app"
  codesign --force --deep --sign - "$APP_BUNDLE"
else
  echo "==> Signing AlloyPlay.app with Developer ID: $SIGN_IDENTITY"
  codesign --force --deep --options runtime --timestamp --sign "$SIGN_IDENTITY" "$APP_BUNDLE"
fi
codesign --verify --deep --strict "$APP_BUNDLE"

# 7. Package DMG (drag-to-Applications) + versioned DMG + ZIP
DMG_STAGING="$STAGE_DIR/dmg-root"
mkdir -p "$DMG_STAGING"
cp -R "$APP_BUNDLE" "$DMG_STAGING/AlloyPlay.app"
ln -s /Applications "$DMG_STAGING/Applications"

DMG_LATEST="$DIST_DIR/AlloyPlay-arm64.dmg"
DMG_VERSIONED="$DIST_DIR/AlloyPlay-v${VERSION}-arm64.dmg"
ZIP_LATEST="$DIST_DIR/AlloyPlay-arm64.zip"

rm -f "$DMG_LATEST" "$DMG_VERSIONED" "$ZIP_LATEST" "$DIST_DIR/SHA256SUMS.txt"

echo "==> Creating DMG installer..."
hdiutil create \
  -volname "AlloyPlay ${VERSION}" \
  -srcfolder "$DMG_STAGING" \
  -ov \
  -format UDZO \
  "$DMG_LATEST" >/dev/null

cp "$DMG_LATEST" "$DMG_VERSIONED"

echo "==> Creating ZIP archive..."
ditto -c -k --sequesterRsrc --keepParent "$APP_BUNDLE" "$ZIP_LATEST"

echo "==> Writing SHA256SUMS.txt..."
(
  cd "$DIST_DIR"
  shasum -a 256 \
    "AlloyPlay-arm64.dmg" \
    "AlloyPlay-v${VERSION}-arm64.dmg" \
    "AlloyPlay-arm64.zip" > SHA256SUMS.txt
)

rm -rf "$STAGE_DIR" "$WORK_DIR"

echo "==> Release artifacts ready in $DIST_DIR:"
ls -lh "$DIST_DIR"
cat "$DIST_DIR/SHA256SUMS.txt"
