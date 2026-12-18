#!/usr/bin/env bash
set -euo pipefail

# Builds AlloyPlayCore, AlloyPlayUI, AlloyPlayCLI (and optionally runs unit tests).
# Tries `swift build` first; if the host's Command Line Tools has a mismatched
# PackageDescription.private.swiftinterface, falls back to direct `swiftc` compilation
# into `.build/local/`.

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT_DIR="$ROOT_DIR/.build/local"
RUN_TESTS=0

for arg in "$@"; do
  case "$arg" in
    --test) RUN_TESTS=1 ;;
    -h|--help)
      echo "Usage: $0 [--test]"
      exit 0
      ;;
  esac
done

cd "$ROOT_DIR"

if swift build 2>/dev/null; then
  echo "[swiftpm] Built successfully via swift build"
  if [[ "$RUN_TESTS" -eq 1 ]]; then
    swift test
  fi
  exit 0
fi

echo "[fallback] swift build hit a host CLT PackageDescription mismatch; compiling directly with swiftc -> $OUT_DIR"
mkdir -p "$OUT_DIR"

SDK_PATH="$(xcrun --show-sdk-path)"
TARGET_TRIPLE="arm64-apple-macosx14.0"

# 1. Compile AlloyPlayCore module + object files
CORE_SOURCES=("$ROOT_DIR"/Sources/AlloyPlayCore/*.swift)
swiftc \
  -O \
  -swift-version 6 \
  -target "$TARGET_TRIPLE" \
  -sdk "$SDK_PATH" \
  -emit-module \
  -emit-module-path "$OUT_DIR/AlloyPlayCore.swiftmodule" \
  -emit-library \
  -module-name AlloyPlayCore \
  -Xlinker -install_name -Xlinker "@rpath/libAlloyPlayCore.dylib" \
  -o "$OUT_DIR/libAlloyPlayCore.dylib" \
  "${CORE_SOURCES[@]}"

# 2. Type-check & compile AlloyPlayUI library
UI_SOURCES=("$ROOT_DIR"/Sources/AlloyPlayUI/*.swift)
swiftc \
  -O \
  -swift-version 6 \
  -target "$TARGET_TRIPLE" \
  -sdk "$SDK_PATH" \
  -I "$OUT_DIR" \
  -L "$OUT_DIR" \
  -lAlloyPlayCore \
  -emit-module \
  -emit-module-path "$OUT_DIR/AlloyPlayUI.swiftmodule" \
  -emit-library \
  -module-name AlloyPlayUI \
  -Xlinker -install_name -Xlinker "@rpath/libAlloyPlayUI.dylib" \
  -o "$OUT_DIR/libAlloyPlayUI.dylib" \
  "${UI_SOURCES[@]}"

# 3. Compile alloyplay CLI executable
CLI_SOURCES=("$ROOT_DIR"/Sources/AlloyPlayCLI/*.swift)
swiftc \
  -O \
  -swift-version 6 \
  -target "$TARGET_TRIPLE" \
  -sdk "$SDK_PATH" \
  -parse-as-library \
  -I "$OUT_DIR" \
  -L "$OUT_DIR" \
  -lAlloyPlayCore \
  -Xlinker -rpath -Xlinker "$OUT_DIR" \
  -o "$OUT_DIR/alloyplay" \
  "${CLI_SOURCES[@]}"

# 4. Compile AlloyPlayApp desktop executable & bundle AlloyPlay.app
APP_SOURCES=("$ROOT_DIR"/Sources/AlloyPlayApp/*.swift)
swiftc \
  -O \
  -swift-version 6 \
  -target "$TARGET_TRIPLE" \
  -sdk "$SDK_PATH" \
  -parse-as-library \
  -I "$OUT_DIR" \
  -L "$OUT_DIR" \
  -lAlloyPlayCore \
  -lAlloyPlayUI \
  -Xlinker -rpath -Xlinker "$OUT_DIR" \
  -Xlinker -rpath -Xlinker "@executable_path/../Frameworks" \
  -o "$OUT_DIR/AlloyPlayApp" \
  "${APP_SOURCES[@]}"

APP_BUNDLE="$OUT_DIR/AlloyPlay.app"
rm -rf "$APP_BUNDLE"
mkdir -p "$APP_BUNDLE/Contents/MacOS" "$APP_BUNDLE/Contents/Frameworks" "$APP_BUNDLE/Contents/Resources"
cp "$OUT_DIR/AlloyPlayApp" "$APP_BUNDLE/Contents/MacOS/AlloyPlayApp"
cp "$OUT_DIR/libAlloyPlayCore.dylib" "$APP_BUNDLE/Contents/Frameworks/"
cp "$OUT_DIR/libAlloyPlayUI.dylib" "$APP_BUNDLE/Contents/Frameworks/"
if [[ -f "$ROOT_DIR/Assets/AppIcon.icns" ]]; then
  cp "$ROOT_DIR/Assets/AppIcon.icns" "$APP_BUNDLE/Contents/Resources/AppIcon.icns"
fi
if [[ -f "$ROOT_DIR/Assets/AlloyPlayLogo.png" ]]; then
  cp "$ROOT_DIR/Assets/AlloyPlayLogo.png" "$APP_BUNDLE/Contents/Resources/AlloyPlayLogo.png"
fi
cat > "$APP_BUNDLE/Contents/Info.plist" <<'PLIST'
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
  <string>0.1.0</string>
  <key>CFBundleVersion</key>
  <string>1</string>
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
codesign --force --deep --sign - "$APP_BUNDLE" >/dev/null 2>&1 || true
touch "$APP_BUNDLE"

echo "[done] Built CLI: $OUT_DIR/alloyplay"
echo "[done] Built App: $APP_BUNDLE"

if [[ "$RUN_TESTS" -eq 1 ]]; then
  echo "[test] Running standalone core test harness..."
  TEST_RUNNER="$OUT_DIR/test-runner"
  swiftc \
    -swift-version 6 \
    -target "$TARGET_TRIPLE" \
    -sdk "$SDK_PATH" \
    -DSTANDALONE_TEST_RUNNER \
    -parse-as-library \
    -I "$OUT_DIR" \
    -L "$OUT_DIR" \
    -lAlloyPlayCore \
    -Xlinker -rpath -Xlinker "$OUT_DIR" \
    -o "$TEST_RUNNER" \
    "$ROOT_DIR/Tests/AlloyPlayCoreTests/StandaloneRunner.swift"
  "$TEST_RUNNER"
fi
