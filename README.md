# AlloyPlay

Native Apple Silicon Gaming Mode orchestrator for macOS — inspired by SteamOS Gaming Mode and DroidDeck.

Instead of being a simple UI launcher, **AlloyPlay** orchestrates the real **Windows Steam Client** (`-gamepadui`) and Windows games on Apple Silicon through an automated compatibility pipeline:

```text
Windows Game / Steam (.exe)
  -> Rosetta 2 (x86_64 -> ARM64)
  -> Wine WoW64
  -> DXMT / DXVK + MoltenVK (or local Apple D3DMetal if present)
  -> Apple Metal
```

## Legal & Repo Policy

- **No proprietary binaries in Git:** Never commit Apple `D3DMetal` binaries, `SteamSetup.exe`, Wine binaries, or game files.
- All open-source runtimes are downloaded dynamically via `scripts/bootstrap_runtime.sh` into `~/Library/Application Support/AlloyPlay/`.

## Runtime Delivery (Automatic In-App CDN Fetch)

End users **never** run manual download scripts. On first launch:

1. **AlloyPlay** fetches `catalog.json` from the configured CDN (`ALLOYPLAY_CATALOG_URL`, or falls back automatically to the built-in upstream CDN catalog in `cdn/catalog.json`).
2. `RuntimeBootstrapper` compares installed versions in `~/Library/Application Support/AlloyPlay/runtime/manifest.json` against the CDN catalog and downloads only missing/updated components (Wine WoW64, DXMT, DXVK, MoltenVK) with live progress and optional SHA-256 verification.
3. The default Wine prefix is initialized automatically with DXMT before entering Gaming Mode.

## Structure

```text
AlloyPlay/
├── Package.swift
├── cdn/
│   └── catalog.json         # Hostable CDN manifest (Cloudflare R2 / jsDelivr / GitHub Releases)
├── Sources/
│   ├── AlloyPlayCore/       # CDN Catalog client, async RuntimeBootstrapper, PrefixManager, Process Runner, Steam .acf parser
│   ├── AlloyPlayUI/         # SwiftUI First-Run auto-fetch progress + Gaming Mode shell + GCController
│   ├── AlloyPlayApp/        # Native macOS desktop app entry point
│   └── AlloyPlayCLI/        # CLI tool (`alloyplay`) sharing the exact same CDN auto-bootstrapper
└── Tests/
    └── AlloyPlayCoreTests/  # Unit tests for core orchestration & CDN catalog logic
```

## Quick Start (Milestone 1 + 2 — Local Staging)

```bash
# 1. Build AlloyPlayCore, AlloyPlayUI, AlloyPlay.app, AlloyPlayCLI and run unit tests
./scripts/build_local.sh --test

# 2. Launch the desktop app (automatically fetches runtime from CDN on first launch, then install/launch Steam -gamepadui)
open ./.build/local/AlloyPlay.app

# Or operate via CLI:
./.build/local/alloyplay catalog
./.build/local/alloyplay bootstrap
./.build/local/alloyplay steam install
./.build/local/alloyplay steam launch --backend dxmt --hud
./.build/local/alloyplay doctor
```

## Roadmap

- **Milestone 1 (Core Runner):** Swift package structure, `bootstrap_runtime.sh`, runtime/prefix orchestration, CLI runner, Wine + DXMT verification.
- **Milestone 2 (Steam Integration):** Official `SteamSetup.exe` downloader, unattended install into `drive_c`, `steamwebhelper` compatibility tuning, `steam.exe -gamepadui`.
- **Milestone 3 (Native Gaming Mode UI):** Fullscreen SwiftUI shell with `GCController` navigation, Steam `.acf` library scanner, per-game graphics backend (`DXMT` / `DXVK` / `D3DMetal`) and Metal HUD toggle.
- **Milestone 4 (Console UX):** Non-activating `NSPanel` Quick Access Overlay (FPS / process kill), optional Epic (`legendary`) & GOG (`gogdl`) integration.
