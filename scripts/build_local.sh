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

# 4. Compile AlloyPlayApp desktop executable
APP_SOURCES=("$ROOT_DIR"/Sources/AlloyPlayApp/*.swift)
swiftc \
  -swift-version 6 \
  -target "$TARGET_TRIPLE" \
  -sdk "$SDK_PATH" \
  -parse-as-library \
  -I "$OUT_DIR" \
  -L "$OUT_DIR" \
  -lAlloyPlayCore \
  -lAlloyPlayUI \
  -Xlinker -rpath -Xlinker "$OUT_DIR" \
  -o "$OUT_DIR/AlloyPlayApp" \
  "${APP_SOURCES[@]}"

echo "[done] Built CLI: $OUT_DIR/alloyplay"
echo "[done] Built App: $OUT_DIR/AlloyPlayApp"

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
