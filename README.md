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

## Structure

```text
AlloyPlay/
├── Package.swift
├── Sources/
│   ├── AlloyPlayCore/       # Runtime/prefix management, Process Runner, DXMT/DXVK/D3DMetal config, Steam .acf parser
│   ├── AlloyPlayUI/         # SwiftUI Gaming Mode interface + GCController navigation (Milestone 3)
│   └── AlloyPlayCLI/        # CLI tool (`alloyplay`) to verify and operate each stage
├── Tests/
│   └── AlloyPlayCoreTests/  # Unit tests for core orchestration logic
└── scripts/
    └── bootstrap_runtime.sh # Download & extract Wine (WoW64) + DXMT + DXVK + MoltenVK
```

## Quick Start (Milestone 1 — Local Staging)

```bash
# 1. Build AlloyPlayCore, AlloyPlayUI, AlloyPlayCLI and run unit tests
./scripts/build_local.sh --test

# 2. Download Wine WoW64 + DXMT + DXVK + MoltenVK into ~/Library/Application Support/AlloyPlay/runtime
./scripts/bootstrap_runtime.sh

# 3. Check host prerequisites (Rosetta 2, runtime, prefix)
./.build/local/alloyplay doctor

# 4. Initialize default Wine prefix and install DXMT overrides
./.build/local/alloyplay prefix init

# 5. Verify running a Windows command via Wine + Metal backend
./.build/local/alloyplay run -- cmd /c ver
```

## Roadmap

- **Milestone 1 (Core Runner):** Swift package structure, `bootstrap_runtime.sh`, runtime/prefix orchestration, CLI runner, Wine + DXMT verification.
- **Milestone 2 (Steam Integration):** Official `SteamSetup.exe` downloader, unattended install into `drive_c`, `steamwebhelper` compatibility tuning, `steam.exe -gamepadui`.
- **Milestone 3 (Native Gaming Mode UI):** Fullscreen SwiftUI shell with `GCController` navigation, Steam `.acf` library scanner, per-game graphics backend (`DXMT` / `DXVK` / `D3DMetal`) and Metal HUD toggle.
- **Milestone 4 (Console UX):** Non-activating `NSPanel` Quick Access Overlay (FPS / process kill), optional Epic (`legendary`) & GOG (`gogdl`) integration.
