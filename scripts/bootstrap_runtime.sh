#!/usr/bin/env bash
set -euo pipefail

# AlloyPlay Runtime Bootstrap Script
# Downloads open-source Wine (WoW64), DXMT, DXVK-macOS, and MoltenVK
# into ~/Library/Application Support/AlloyPlay/runtime (never committed to git).

ALLOYPLAY_HOME="${ALLOYPLAY_HOME:-$HOME/Library/Application Support/AlloyPlay}"
RUNTIME_DIR="$ALLOYPLAY_HOME/runtime"
DOWNLOAD_DIR="$RUNTIME_DIR/.downloads"

WINE_VERSION="${WINE_VERSION:-11.23}"
WINE_VARIANT="${WINE_VARIANT:-staging}"
WINE_URL="${WINE_URL:-https://github.com/Gcenx/macOS_Wine_builds/releases/download/${WINE_VERSION}/wine-${WINE_VARIANT}-${WINE_VERSION}-macos-x64.tar.xz}"

DXMT_VERSION="${DXMT_VERSION:-v0.81}"
DXMT_URL="${DXMT_URL:-https://github.com/3Shain/dxmt/releases/download/${DXMT_VERSION}/dxmt-${DXMT_VERSION}.tar.gz}"

DXVK_VERSION="${DXVK_VERSION:-v1.10.3-20230507-repack}"
DXVK_URL="${DXVK_URL:-https://github.com/Gcenx/DXVK-macOS/releases/download/${DXVK_VERSION}/dxvk-macOS-async-${DXVK_VERSION}.tar.gz}"

MOLTENVK_VERSION="${MOLTENVK_VERSION:-v1.4.2}"
MOLTENVK_URL="${MOLTENVK_URL:-https://github.com/KhronosGroup/MoltenVK/releases/download/${MOLTENVK_VERSION}/MoltenVK-macos.tar}"

FORCE=0
SKIP_DXVK=0
SKIP_MOLTENVK=0

for arg in "$@"; do
  case "$arg" in
    --force) FORCE=1 ;;
    --skip-dxvk) SKIP_DXVK=1 ;;
    --skip-moltenvk) SKIP_MOLTENVK=1 ;;
    -h|--help)
      cat <<EOF
Usage: $0 [--force] [--skip-dxvk] [--skip-moltenvk]

Environment overrides:
  ALLOYPLAY_HOME    Target base directory (default: ~/Library/Application Support/AlloyPlay)
  WINE_VERSION      Gcenx Wine version (default: $WINE_VERSION)
  WINE_VARIANT      staging | devel (default: $WINE_VARIANT)
  DXMT_VERSION      DXMT release tag (default: $DXMT_VERSION)
  DXVK_VERSION      DXVK-macOS release tag (default: $DXVK_VERSION)
  MOLTENVK_VERSION  MoltenVK release tag (default: $MOLTENVK_VERSION)
EOF
      exit 0
      ;;
    *)
      echo "Unknown option: $arg" >&2
      exit 1
      ;;
  esac
done

mkdir -p "$RUNTIME_DIR" "$DOWNLOAD_DIR"

download_file() {
  local url="$1"
  local dest="$2"
  if [[ -f "$dest" && "$FORCE" -eq 0 ]]; then
    echo "[cache] $(basename "$dest")"
    return
  fi
  echo "[download] $url"
  curl -fL --retry 3 --progress-bar "$url" -o "$dest.part"
  mv "$dest.part" "$dest"
}

# 1. Wine (WoW64 macOS x64)
WINE_ARCHIVE="$DOWNLOAD_DIR/wine-${WINE_VARIANT}-${WINE_VERSION}-macos-x64.tar.xz"
WINE_DIR="$RUNTIME_DIR/wine"
if [[ ! -d "$WINE_DIR" || "$FORCE" -eq 1 ]]; then
  download_file "$WINE_URL" "$WINE_ARCHIVE"
  rm -rf "$WINE_DIR"
  mkdir -p "$WINE_DIR"
  echo "[extract] Wine -> $WINE_DIR"
  tar -xf "$WINE_ARCHIVE" -C "$WINE_DIR"
else
  echo "[skip] Wine already installed at $WINE_DIR"
fi

# 2. DXMT (D3D10/11 -> Metal)
DXMT_ARCHIVE="$DOWNLOAD_DIR/dxmt-${DXMT_VERSION}.tar.gz"
DXMT_DIR="$RUNTIME_DIR/dxmt"
if [[ ! -d "$DXMT_DIR" || "$FORCE" -eq 1 ]]; then
  download_file "$DXMT_URL" "$DXMT_ARCHIVE"
  rm -rf "$DXMT_DIR"
  mkdir -p "$DXMT_DIR"
  echo "[extract] DXMT -> $DXMT_DIR"
  tar -xzf "$DXMT_ARCHIVE" -C "$DXMT_DIR"
else
  echo "[skip] DXMT already installed at $DXMT_DIR"
fi

# 3. DXVK-macOS (optional D3D9/10/11 -> Vulkan)
DXVK_DIR="$RUNTIME_DIR/dxvk"
if [[ "$SKIP_DXVK" -eq 0 ]]; then
  DXVK_ARCHIVE="$DOWNLOAD_DIR/dxvk-macOS-async-${DXVK_VERSION}.tar.gz"
  if [[ ! -d "$DXVK_DIR" || "$FORCE" -eq 1 ]]; then
    download_file "$DXVK_URL" "$DXVK_ARCHIVE"
    rm -rf "$DXVK_DIR"
    mkdir -p "$DXVK_DIR"
    echo "[extract] DXVK -> $DXVK_DIR"
    tar -xzf "$DXVK_ARCHIVE" -C "$DXVK_DIR"
  else
    echo "[skip] DXVK already installed at $DXVK_DIR"
  fi
fi

# 4. MoltenVK (Vulkan -> Metal)
MOLTENVK_DIR="$RUNTIME_DIR/moltenvk"
if [[ "$SKIP_MOLTENVK" -eq 0 ]]; then
  MOLTENVK_ARCHIVE="$DOWNLOAD_DIR/MoltenVK-${MOLTENVK_VERSION}-macos.tar"
  if [[ ! -d "$MOLTENVK_DIR" || "$FORCE" -eq 1 ]]; then
    download_file "$MOLTENVK_URL" "$MOLTENVK_ARCHIVE"
    rm -rf "$MOLTENVK_DIR"
    mkdir -p "$MOLTENVK_DIR"
    echo "[extract] MoltenVK -> $MOLTENVK_DIR"
    tar -xf "$MOLTENVK_ARCHIVE" -C "$MOLTENVK_DIR"
  else
    echo "[skip] MoltenVK already installed at $MOLTENVK_DIR"
  fi
fi

# Clear macOS quarantine flags on downloaded open-source binaries
echo "[macos] Clearing quarantine attributes under $RUNTIME_DIR"
xattr -dr com.apple.quarantine "$RUNTIME_DIR" 2>/dev/null || true

# Locate Wine binaries inside extracted directory
WINE_BIN="$(find "$WINE_DIR" -maxdepth 6 -type f -name 'wine' -path '*/bin/wine' | head -n 1 || true)"
WINESERVER_BIN="$(find "$WINE_DIR" -maxdepth 6 -type f -name 'wineserver' -path '*/bin/wineserver' | head -n 1 || true)"

if [[ -z "$WINE_BIN" ]]; then
  echo "[error] Could not locate bin/wine inside $WINE_DIR" >&2
  exit 1
fi

# Write runtime manifest.json
INSTALLED_AT="$(date -u +"%Y-%m-%dT%H:%M:%SZ")"
python3 - <<PY
import json, os

runtime_dir = os.path.abspath("$RUNTIME_DIR")
wine_bin = os.path.abspath("$WINE_BIN")
wineserver_bin = os.path.abspath("$WINESERVER_BIN") if "$WINESERVER_BIN" else ""

manifest = {
    "schemaVersion": 1,
    "installedAt": "$INSTALLED_AT",
    "wineVersion": "$WINE_VARIANT-$WINE_VERSION",
    "dxmtVersion": "$DXMT_VERSION",
    "dxvkVersion": None if $SKIP_DXVK == 1 else "$DXVK_VERSION",
    "moltenVKVersion": None if $SKIP_MOLTENVK == 1 else "$MOLTENVK_VERSION",
    "wineBinaryPath": wine_bin,
    "wineserverBinaryPath": wineserver_bin,
    "dxmtRootPath": os.path.join(runtime_dir, "dxmt"),
    "dxvkRootPath": None if $SKIP_DXVK == 1 else os.path.join(runtime_dir, "dxvk"),
    "moltenVKRootPath": None if $SKIP_MOLTENVK == 1 else os.path.join(runtime_dir, "moltenvk"),
}

manifest_path = os.path.join(runtime_dir, "manifest.json")
with open(manifest_path, "w", encoding="utf-8") as f:
    json.dump(manifest, f, indent=2)
    f.write("\n")

print(f"[done] Wrote manifest: {manifest_path}")
print(f"       Wine binary:    {wine_bin}")
PY
