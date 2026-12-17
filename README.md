<p align="center">
  <img src="Assets/AlloyPlayLogo.png" alt="AlloyPlay Logo" width="112" />
</p>

<h1 align="center">AlloyPlay</h1>

<p align="center">
  <strong>Native Apple Silicon Gaming Mode orchestrator for macOS</strong> — inspired by SteamOS Gaming Mode and DroidDeck, styled with native <strong>Apple Liquid Glass</strong>.
</p>

<p align="center">
  <a href="https://github.com/alloy-play/alloy-play/releases/latest/download/AlloyPlay-arm64.dmg"><strong>Download Latest DMG (Apple Silicon)</strong></a> ·
  <a href="https://github.com/alloy-play/alloy-play/releases">All Releases</a> ·
  <a href="LICENSE">GPL-3.0 License</a>
</p>

<p align="center">
  <strong>English</strong> ·
  <a href="docs/README.zh-CN.md">简体中文</a> ·
  <a href="docs/README.zh-TW.md">繁體中文</a> ·
  <a href="docs/README.vi.md">Tiếng Việt</a> ·
  <a href="docs/README.es.md">Español</a>
</p>

<p align="center">
  <img src="Assets/screenshots/alloyplay-debug-hud.png" alt="AlloyPlay Gaming Mode with Live Apple Silicon Debug Telemetry HUD" width="880" />
</p>

Instead of being a thin launcher wrapper, **AlloyPlay** orchestrates the real **Windows Steam Client** (`-gamepadui`) and Windows PC games on Apple Silicon Macs through an automated, zero-script compatibility and telemetry pipeline:

```text
Windows Game / Steam Client (.exe)
  └─▶ Rosetta 2 (x86_64 ──▶ ARM64 translation)
        └─▶ Wine WoW64 (darwin-patched-11.22, MSync)
              └─▶ DXMT (D3D10/11 ──▶ Metal)  [Default · Global FPS Cap]
                  ├─ DXVK + MoltenVK (D3D9/10/11 ──▶ Vulkan ──▶ Metal)
                  ├─ Apple D3DMetal (External GPTK, D3D11/12 ──▶ Metal)
                  └─ WineD3D (Builtin fallback)
                    └─▶ Apple Metal GPU (Apple M-series Silicon)
```

---

## Table of Contents

- [Screenshots](#screenshots)
- [Highlights](#highlights)
- [System Requirements](#system-requirements)
- [Quick Start](#quick-start)
- [Architecture & Runtime Pipeline](#architecture--runtime-pipeline)
- [Zero-Script In-App CDN Delivery](#zero-script-in-app-cdn-delivery)
- [Global Game Settings & Thermal Control](#global-game-settings--thermal-control)
- [Auto-Compat Engine](#auto-compat-engine)
- [Live Debug Telemetry HUD](#live-debug-telemetry-hud)
- [Controller & Keyboard Navigation](#controller--keyboard-navigation)
- [Verified Windows-Only Game Compatibility Matrix](#verified-windows-only-game-compatibility-matrix)
- [CLI Reference (`alloyplay`)](#cli-reference-alloyplay)
- [Configuration & Data Layout](#configuration--data-layout)
- [Repository Structure](#repository-structure)
- [Legal, License & Binary Policy](#legal-license--binary-policy)
- [Troubleshooting & Known Limitations](#troubleshooting--known-limitations)
- [Roadmap](#roadmap)

---

## Screenshots

| Dark Mode (Liquid Glass) | Light Mode (Liquid Glass) |
| :---: | :---: |
| ![AlloyPlay Dark Mode](Assets/screenshots/alloyplay-dark.png) | ![AlloyPlay Light Mode](Assets/screenshots/alloyplay-light.png) |

| Live Apple Silicon Telemetry HUD (`Debug HUD ON` + Metal FPS HUD) |
| :---: |
| ![AlloyPlay Debug Telemetry HUD](Assets/screenshots/alloyplay-debug-hud.png) |

---

## Highlights

- **Single-Click Steam Gaming Mode:** Clean, distraction-free storefront shell with a single primary **`Start Steam` / `Stop Steam`** control (ready for future Epic / GOG cards). Automatically detects live `steam.exe` status every 1.5s and shows a green **`Running`** indicator with safe asynchronous `wineserver -k` shutdown.
- **Native Apple Liquid Glass UI:** Built in Swift 6 & SwiftUI using Apple's native macOS 26/27 Liquid Glass APIs (`Glass.regular`, `GlassEffectContainer`, frosted behind-window `NSVisualEffectView` blur) with automatic graceful fallback on macOS 14–15.
- **Dark / Light / System Appearance & 5 Languages:** Adaptive high-contrast `AlloyPlayPalette` across Dark and Light modes, with live instant UI switching across **English (`EN`, default)**, **简体中文 (`简中`)**, **繁體中文 (`繁中`)**, **Tiếng Việt (`VN`)**, and **Español (`ES`)**.
- **Zero-Script CDN Auto-Bootstrap:** End users never run manual shell scripts. On first launch, AlloyPlay automatically downloads, verifies (SHA-256), de-quarantines, and extracts Wine WoW64, DXMT, DXVK, MoltenVK, and official `SteamSetup.exe` with live progress.
- **Global FPS Cap (Thermal Control):** Caps frame rate globally via `DXMT_CONFIG=d3d11.preferredMaxFrameRate=<30|60|120>` (default `60 FPS`) to prevent uncapped GPU/shader heat spikes and keep Apple Silicon Macs cool and quiet.
- **Auto-Compat Detection:** Parses Windows PE headers (`64-bit` / `32-bit` / `ARM64`), detects engines (Unity, Unreal Engine 4/5, Godot, GameMaker, Source / Source 2, NW.js / Construct), identifies kernel anti-cheat, disables crashing Steam overlay DLLs under DXMT, and injects flags like `-dx11` into Steam's `localconfig.vdf`.
- **Zero-Sudo Apple Silicon Telemetry HUD:** Floating, non-activating `NSPanel` overlay displaying real Apple Silicon die temperature (average & peak °C via `IOHIDEventSystemClient`), CPU load, Unified Memory usage, active Wine game process stats, one-click Force Kill, and Apple Metal Performance HUD (`MTL_HUD_ENABLED=1`).
- **100% Controller-First UX:** Full `GCController` support (Xbox, PlayStation DualSense, Nintendo Switch Pro, MFi) right out of the box.

---

## System Requirements

| Requirement | Minimum | Recommended |
| :--- | :--- | :--- |
| **Mac Hardware** | Apple Silicon (M1 or newer) | Apple M2 / M3 / M4, 16–24 GB Unified Memory |
| **macOS** | macOS 14.0 (Sonoma) | macOS 15+ (Liquid Glass native on macOS 26+) |
| **Translation** | Rosetta 2 (`softwareupdate --install-rosetta`) | Installed |
| **Build Toolchain** | Swift 6.0 / Xcode Command Line Tools | Latest Xcode CLT |
| **SIP Status** | **Enabled (default)** — no SIP disable required | Enabled |

---

## Quick Start

### Option A: Download Pre-Built Release (Recommended)

1. Download the latest installer: **[AlloyPlay-arm64.dmg](https://github.com/alloy-play/alloy-play/releases/latest/download/AlloyPlay-arm64.dmg)**
2. Open the DMG and drag **AlloyPlay.app** into **`/Applications`**.
3. **First launch (macOS Gatekeeper):** Because this open-source build is ad-hoc signed (not yet notarized with a paid Apple Developer ID), macOS will show *"Apple could not verify AlloyPlay.app is free of malware"*. Allow it once using **either** method:
   - **No Terminal (System Settings):** Click **Done** (do not click *Move to Trash*) → open **System Settings → Privacy & Security** → scroll to the bottom → click **Open Anyway**.
   - **Terminal (1 command):**
     ```bash
     xattr -cr /Applications/AlloyPlay.app
     ```
4. Launch **AlloyPlay** — it automatically fetches Wine WoW64, DXMT, DXVK, MoltenVK, and official Windows Steam from CDN on first run, and checks GitHub Releases automatically for future updates.

### Option B: Build from Source

```bash
./scripts/build_local.sh --test
open ./.build/local/AlloyPlay.app
```

`scripts/build_local.sh` tries `swift build` first and automatically falls back to direct `swiftc` compilation into `.build/local/` if the host Command Line Tools have a SwiftPM `PackageDescription` interface mismatch. To build a portable release DMG/ZIP locally:

```bash
./scripts/package_release.sh 0.1.0
```

On first launch, **AlloyPlay.app** will:
1. Fetch the dynamic runtime catalog from [`cdn/catalog.json`](https://raw.githubusercontent.com/alloy-play/alloy-play/main/cdn/catalog.json) (or custom `ALLOYPLAY_CATALOG_URL`, with built-in upstream fallback).
2. Download and extract **Wine WoW64 (`darwin-patched-11.22`)**, **DXMT (`v0.81`)**, **DXVK (`v1.10.3`)**, and **MoltenVK (`v1.4.2`)** into `~/Library/Application Support/AlloyPlay/runtime/`.
3. Initialize the default 64-bit Wine prefix (`~/Library/Application Support/AlloyPlay/prefixes/default`).
4. When you press **Start Steam** (or `A` / `Enter`), silently download and install official Windows `SteamSetup.exe` from Valve's CDN (if not yet installed) and launch **Steam Big Picture (`-gamepadui`)**.

### 3. Verify Environment Health via CLI

```bash
./.build/local/alloyplay doctor
./.build/local/alloyplay status
./.build/local/alloyplay telemetry
```

---

## Architecture & Runtime Pipeline

### Verified Wine + Metal Stack

AlloyPlay ships its default catalog pinned to **`wine-11.22-patched`** (`fractuscontext/wine-darwin-nix`), which includes:
- **Builtin matched DXMT (`winemetal.so` + `winemetal.dll`):** Loaded via `WINEDLLOVERRIDES="d3d10core=b;d3d11=b;dxgi=b;winemetal=b"`.
- **macdrv Remote Swapchain Patch (`DXMT_ALLOW_CROSS_PROCESS_SWAPCHAIN=1`):** Fixes the Chromium 126 `steamwebhelper.exe` black-screen bug on macOS so Steam Big Picture (`-gamepadui`) renders crisply on Apple Metal GPU with full controller navigation.
- **MSync (`WINEMSYNC=1`):** Low-overhead Mach semaphore synchronization enabled by default.
- **MoltenVK Passthrough (`VK_ICD_FILENAMES`):** Passed automatically even under `DXMT` so Vulkan-native Windows titles (Godot 4 Vulkan, Source 2 Vulkan) work seamlessly without switching global backends.
- **Steam Overlay Guard:** Disables `gameoverlayrenderer` / `gameoverlayrenderer64` in prefix registry overrides to avoid `ID3D11DeviceContext1::SwapDeviceContextState` stalls under DXMT.

### Graphics Backends

| Backend | Translation Path | Best For | Notes |
| :--- | :--- | :--- | :--- |
| **`dxmt`** *(Default)* | D3D10 / D3D11 ──▶ Apple Metal | Modern 64-bit Unity, UE4, UE5 (`-dx11`), GameMaker, NW.js | Best performance & frame pacing on Apple Silicon; supports Global FPS Cap |
| **`dxvk`** | D3D9 / D3D10 / D3D11 ──▶ Vulkan ──▶ MoltenVK ──▶ Metal | Older DirectX 9 titles & fallback testing | Enables `DXVK_ASYNC=1` + bundled MoltenVK ICD |
| **`d3dmetal`** | D3D11 / D3D12 ──▶ Apple Metal | DirectX 12 games | Auto-detects user-installed external Apple GPTK (`D3DMetal.framework`) — never bundled |
| **`wined3d`** | D3D ──▶ OpenGL / Metal fallback | Diagnostics & troubleshooting only | Lowest performance |

---

## Zero-Script In-App CDN Delivery

Runtime components are defined in [`cdn/catalog.json`](cdn/catalog.json) (which can be hosted on Cloudflare R2, jsDelivr, or GitHub Releases and overridden via `ALLOYPLAY_CATALOG_URL`):

| Component | Default Version | Upstream Source |
| :--- | :--- | :--- |
| **Wine WoW64** | `darwin-patched-11.22` | `fractuscontext/wine-darwin-nix` (fallback mirror: `Gcenx/macOS_Wine_builds`) |
| **DXMT** | `v0.81` | `3Shain/dxmt` |
| **DXVK-macOS** | `v1.10.3-20230507-repack` | `Gcenx/DXVK-macOS` |
| **MoltenVK** | `v1.4.2` | `KhronosGroup/MoltenVK` |
| **Steam Installer** | `latest` | Official Valve Fastly / Akamai CDN (`SteamSetup.exe`) |

`RuntimeBootstrapper` compares installed versions in `runtime/manifest.json` against the catalog, streams downloads with mirror failover, validates optional SHA-256 checksums, removes downloaded archives after extraction, and clears macOS `com.apple.quarantine` attributes automatically.

---

## Global Game Settings & Thermal Control

All settings in the **Game Settings** sheet apply globally to Steam and every Windows game launched through it (persisted in `~/Library/Application Support/AlloyPlay/settings.json`):

- **Graphics Backend:** `DXMT` (default) / `DXVK` / `D3DMetal` / `WineD3D`
- **Global FPS Cap:** `Off` / `30 FPS` / `60 FPS` *(default)* / `120 FPS` — maps directly to `DXMT_CONFIG=d3d11.preferredMaxFrameRate=<N>`. Capping at 60 FPS typically lowers Apple M4 SoC temperatures by **15–25 °C** in uncapped 3D Unreal Engine / Unity games.
- **Appearance:** `Dark` *(default)* / `Light` / `System` — synced across SwiftUI views, `NSApp.appearance`, and the floating Debug HUD panel.
- **Language:** `English (EN)` *(default)*, `简体中文 (简中)`, `繁體中文 (繁中)`, `Tiếng Việt (VN)`, `Español (ES)`.
- **Auto-Compat Detection:** Syncs auto-detected launch options (e.g., `-dx11` for UE5 DX12) to Steam's `localconfig.vdf` before launch without overwriting custom user flags.
- **Debug Telemetry HUD & Metal FPS HUD:** Toggle floating corner overlay, permanent `MTL_HUD_ENABLED=1`, and HUD screen corner (`Top Right`, `Top Left`, `Bottom Right`, `Bottom Left`).
- **Maintenance Tools:** One-click **`Install _CommonRedist`** (silently installs Steamworks DirectX Jun2010 & VC++ 2010 x86 with `native,builtin` DLL overrides) and **`Stop Wine`**.

---

## Auto-Compat Engine

`GameCompatibilityDetector` inspects every installed Steam title (`appmanifest_*.acf`) and reports:
1. **PE COFF Binary Architecture:** Reads the `MZ` / `PE\0\0` machine header directly to classify `64-bit (x64)`, `32-bit (x86)`, or `ARM64`.
2. **Engine Classification:** Detects **Unreal Engine 5**, **Unreal Engine 4**, **Unity**, **Godot**, **GameMaker**, **Source 2**, **Source**, and **NW.js / Construct**.
3. **DX12 Auto-Fallback:** For Unreal Engine titles shipping D3D12 without local Apple D3DMetal installed, automatically injects `-dx11` into Steam `LaunchOptions` so the game launches directly on DXMT.
4. **Anti-Cheat & Legacy Warnings:** Flags kernel-level anti-cheat (`EasyAntiCheat`, `BattlEye`) as `Unsupported` and 32-bit legacy titles as `Caution`.

Inspect all installed games from the terminal:

```bash
./.build/local/alloyplay compat
```

---

## Live Debug Telemetry HUD

When Debug Mode is enabled (toolbar button, `RB` on controller, `⌘⇧D`, `alloyplay debug on`, or `ALLOYPLAY_DEBUG=1`), AlloyPlay displays a frosted Liquid Glass floating `NSPanel` (`nonactivatingPanel`, `.statusBar` level, visible across Fullscreen Spaces) without ever stealing focus from games:

- **SoC Temp (Avg & Peak °C):** Direct Apple Silicon die temperature readings via IOKit `IOHIDEventSystemClient` — **zero `sudo` required**.
- **CPU Load & Display Refresh Rate:** Live Mach `PROCESSOR_CPU_LOAD_INFO` percentage + active display Hz.
- **Unified Memory:** Active + wired + compressed VM pages vs total physical RAM.
- **Active Windows Game Tracker:** Isolates real running `.exe` game processes (filtering Wine/Steam daemons) with live per-game CPU %, RAM MB, and a one-click **`Kill`** button.
- **Apple Metal Performance HUD:** Automatically sets `MTL_HUD_ENABLED=1` to draw real-time FPS and frametime graphs directly on the game surface.

---

## Controller & Keyboard Navigation

| Input | Gamepad (`GCController`) | Keyboard | Action |
| :--- | :--- | :--- | :--- |
| Primary Action | **A** / **Y** | `Return` | Start Steam (when idle) / Stop Steam (when running) |
| Game Settings | **X** | — | Toggle Global Game Settings sheet |
| Back / Close | **B** | `Escape` | Close Settings sheet |
| Debug HUD | **RB** | `⌘ ⇧ D` | Toggle Floating Debug Telemetry HUD + Metal FPS HUD |
| HUD Corner | — | `⌘ ⇧ K` | Cycle Debug HUD corner position |

---

## Verified Windows-Only Game Compatibility Matrix

> **Test Bench:** Mac mini **Apple M4** · **24 GB Unified Memory** · **macOS 27.2.1** · **Wine `darwin-patched-11.22`** · **DXMT `v0.81`** + **MoltenVK `v1.4.2`** · **Global FPS Cap: 60 FPS** (unless noted).  
> All **21 titles** below are **Windows-only** (no native macOS build on Steam). The 17 automated demo tests were downloaded, inspected via `alloyplay compat`, launched live with `MTL_HUD_ENABLED=1`, verified for process stability, macOS window rendering, and Apple Silicon IOHID thermals, then uninstalled cleanly.

### Summary by Engine (21 Tested Windows-Only Titles)

| Engine | Tested | Launch / Render Pass | Typical M4 SoC Temp (60 FPS Cap) | Notes |
| :--- | :---: | :---: | :---: | :--- |
| **Unity (64-bit, DX11)** | 6 | **6 / 6 (100%)** | `63.9 – 70.3 °C` | Native Metal rendering up to `2560×1440` out of the box |
| **Unreal Engine 4 (64-bit)** | 5 | **5 / 5 (100%)** | `67.0 – 73.5 °C` *(80.7–84.5 °C uncapped)* | Auto-Compat injects `-dx11` when DX12 is detected; FPS Cap lowers temp by ~10–15 °C |
| **Unreal Engine 5 (64-bit)** | 3 | **3 / 3 (100%)** | `73.8 °C` | Auto-Compat detects UE5 DX12 and automatically applies `-dx11` for DXMT Metal |
| **Godot (64-bit, Vulkan / GL)** | 2 | **2 / 2 (100%)** | `63.1 – 65.9 °C` | MoltenVK ICD passthrough enables Godot 4 Vulkan under DXMT; Godot 3 runs on OpenGL |
| **Source 2 (64-bit, Vulkan)** | 1 | **1 / 1 (100%)** | `72.0 °C` | Renders at `2560×1468` via MoltenVK passthrough under global DXMT profile |
| **GameMaker (64-bit, DX11)** | 1 | **1 / 1 (100%)** | `59.1 °C` | Ultra-lightweight (`~20%` CPU, `726 MB` RAM) + online auth working |
| **NW.js / Construct (64-bit)** | 1 | **1 / 1 (100%)** | `60.2 °C` | ANGLE GLES/D3D11 renders cleanly on DXMT Metal |
| **Legacy 32-bit (4A / GoldSrc)** | 2 | **0 / 2 (Caution)** | `66.1 °C` | Accurately flagged `32-bit · Caution` by Auto-Compat; 32-bit launchers/OOM limitations |

### Full Test Results

| Game (Windows-Only) | AppID | Engine & Arch | Disk Size | Backend & Flags | Status | Verified Window / Render | Peak Game CPU / RAM | SoC Temp (Avg / Peak) | Notes |
| :--- | :---: | :--- | :---: | :--- | :---: | :--- | :---: | :---: | :--- |
| **Hollow Knight: Silksong** | `1030300` | Unity · 64-bit | — | `DXMT` | **Verified** | Fullscreen · Metal | Smooth | Nominal | Verified smooth gameplay + controller via DXMT |
| **Awaria** | `3274300` | Unity · 64-bit | 455 MB | `DXMT` | **Pass** | `2560×1440` · Metal HUD | `24.9%` / `542 MB` | `63.9 °C` / `73.7 °C` | Crisp native 1440p, very low CPU/RAM |
| **Supermarket Simulator: Prologue** | `2772560` | Unity · 64-bit | 2.99 GB | `DXMT` | **Pass** | `2560×1440` · Metal HUD | Low / Stable | `65.7 °C` / `74.9 °C` | Clean 3D Unity DX11 render at 1440p |
| **Schedule I: Free Sample** | `3205720` | Unity · 64-bit | 2.12 GB | `DXMT` | **Pass** | `2560×1440` · Metal HUD | `156.2%` *(52.9% steady)* / `3.2 GB` | `68.6 °C` / `82.1 °C` | 3D open-world Unity; settles to 1.3 GB RAM |
| **Tactical Breach Wizards Demo** | `2998000` | Unity · 64-bit | 1.02 GB | `DXMT` | **Pass** | `2044×1150` · Metal HUD | `67.6%` / `1.26 GB` | `70.3 °C` / `87.4 °C` | Smooth Unity DX11 rendering |
| **Fears to Fathom - Episode 1** | `1671340` | Unity · 64-bit | 1.70 GB | `DXMT` | **Pass** | `464×434` Config · Metal | `1.0%` / `177 MB` | `64.5 °C` / `72.4 °C` | Unity startup config dialog launches cleanly |
| **Dispatch Demo** | `3674060` | UE4 · 64-bit | 853 MB | `DXMT` | **Pass** | `2560×1440` · Metal HUD | `145.5%` / `974 MB` | `67.0 °C` / `77.0 °C` | Fast UE4 boot to native 1440p |
| **Roboquest Demo** | `1324220` | UE4 · 64-bit | 4.44 GB | `DXMT` | **Pass** | `2560×1440` · Metal HUD | `130.7%` / `691 MB` | `73.1 °C` / `89.8 °C` | Fast-paced 3D UE4 FPS at native 1440p |
| **Ghostrunner Demo** | `1249200` | UE4 · 64-bit | 6.69 GB | `DXMT` + `-dx11` *(Auto)* | **Pass** | `2560×1440` · Metal HUD | `126.7%` / `862 MB` | `73.5 °C` / `89.4 °C` | Auto-Compat injected `-dx11`; stable 1440p |
| **Little Nightmares II Demo** | `1443440` | UE4 · 64-bit | 3.65 GB | `DXMT` + `-dx11` *(Auto)* | **Pass** | `2560×1440` Fullscreen · Metal | `128.2%` / `900 MB` | `72.3 °C` / `86.3 °C` | Exclusive fullscreen Metal mode (`DXVK` failed exit 53) |
| **System Shock Demo** | `487390` | UE4 · 64-bit | ~2.0 GB | `DXMT` *(uncapped test)* | **Playable** | Fullscreen · Metal | `243–257%` CPU | `80.7–84.5 °C` / `106.8 °C` | Baseline test that motivated adding **Global 60 FPS Cap** |
| **Echo Point Nova Demo** | `2398180` | UE5 · 64-bit | 2.44 GB | `DXMT` + `-dx11` *(Auto)* | **Pass** | `2560×1440` · Metal HUD | `142.0%` / `2.26 GB` | `73.8 °C` / `88.7 °C` | Full UE5 open-world FPS via Auto-Compat `-dx11` |
| **Severed Steel Demo** | `1631910` | UE5 · 64-bit | 3.50 GB | `DXMT` + `-dx11` *(Auto)* | **Pass** | `1920×1108` · Metal HUD | `120.9%` / `1.16 GB` | `73.8 °C` / `91.6 °C` | UE5 stunt FPS via Auto-Compat `-dx11` |
| **MECCHA CHAMELEON** | `4704690` | UE5 · 64-bit | — | `DXMT` + `-dx11` *(Auto)* | **Playable** | Fullscreen · Metal | Verified | Nominal | First UE5 title verified with Auto-Compat `-dx11` VDF sync |
| **Aperture Desk Job** | `1902490` | Source 2 · 64-bit | 4.44 GB | `DXMT` + MoltenVK ICD | **Pass** | `2560×1468` · Metal HUD | `144.3%` / `1.91 GB` | `72.0 °C` / `91.1 °C` | Valve Source 2 Vulkan renders natively via MoltenVK passthrough |
| **Halls of Torment: Prelude** | `2316660` | Godot 4 · 64-bit | 1.37 GB | `DXMT` + MoltenVK ICD | **Pass** | `960×568` · Metal HUD | `110.6%` / `404 MB` | `65.9 °C` / `76.3 °C` | Godot 4 Vulkan renders on Metal via MoltenVK ICD |
| **Backpack Battles Demo** | `2444170` | Godot 3 · 64-bit | 188 MB | `DXMT` (OpenGL3) | **Pass** | Fullscreen · Apple GL | `50.8%` / `793 MB` | `63.1 °C` / `75.4 °C` | Stable Godot 3 OpenGL rendering |
| **HoloCure - Save the Fans!** | `2420510` | GameMaker · 64-bit | 334 MB | `DXMT` | **Pass** | `1280×748` · Metal HUD | `20.6%` / `726 MB` | `59.1 °C` / `66.0 °C` | Coolest & lightest title; online Firebase auth succeeded |
| **Sheepy: A Short Adventure** | `1568400` | NW.js / Construct · 64-bit | 472 MB | `DXMT` (ANGLE) | **Pass** | `648×394` · Metal HUD | `199.7%` *(44.9% steady)* / `3.18 GB` | `60.2 °C` / `75.1 °C` | Chromium NW.js + ANGLE renders cleanly on Metal |
| **Metro: Last Light (2013)** | `43160` | 4A Engine · 32-bit | — | `DXMT` | **Caution** | Legacy 32-bit | — | — | Hits Apple Metal OOM with PhysX/Tessellation; prefer 64-bit Redux |
| **Cry of Fear** | `223710` | GoldSrc · 32-bit | 4.48 GB | `DXMT` / `DXVK` | **Fail (32-bit)** | Launcher exited (`255`) | — | `66.1 °C` / `72.0 °C` | Auto-Compat flagged `32-bit · Caution`; `CoFLaunchApp.exe` fails on Wine WoW64 |

### Key Takeaways From Testing

- **64-bit Windows-Only Games:** **19 / 19 (100%)** of tested 64-bit Windows-only titles across **Unity, UE4, UE5, Source 2, Godot, GameMaker, and NW.js** launched cleanly and rendered on Apple M4.
- **Thermal Impact of Global 60 FPS Cap:** Limiting frame rate globally in DXMT (`d3d11.preferredMaxFrameRate=60`) kept even heavy 3D Unreal Engine 4/5 and Source 2 titles between **67–74 °C average SoC** (`Thermal: Nominal`), compared to **84.5 °C avg / 106.8 °C peak** uncapped in *System Shock Demo*.
- **Engine-Driven Improvements Shipped From Testing:**
  1. Added automatic **`VK_ICD_FILENAMES` (MoltenVK)** passthrough under `DXMT` so Vulkan games (*Aperture Desk Job*, *Halls of Torment: Prelude*) work without switching away from DXMT.
  2. Expanded `GameCompatibilityDetector` to classify **Godot**, **GameMaker**, **Source 2**, and **NW.js / Construct**, and exclude Valve's `vconsole2.exe` / installer helpers from primary executable detection.
  3. Filtered `steamerrorreporter64.exe` from `SystemTelemetryMonitor` so Steam's 64-bit background helper never pollutes the Debug Telemetry HUD game tracker.

---

## CLI Reference (`alloyplay`)

All CLI commands live in `.build/local/alloyplay` and share `AlloyPlayCore` with the desktop app:

| Command | Description |
| :--- | :--- |
| `alloyplay catalog` | Print resolved CDN catalog source & artifact URLs |
| `alloyplay bootstrap [--force] [--skip-dxvk] [--skip-moltenvk] [--no-prefix]` | Download/verify Wine, DXMT, DXVK, MoltenVK & initialize default prefix |
| `alloyplay doctor` | Check Apple Silicon, macOS 14+, Rosetta 2, Wine, DXMT, D3DMetal & prefix health |
| `alloyplay status` | Show installed runtime versions, paths, and Wine prefixes |
| `alloyplay steam status [--prefix name]` | Show Steam install status and game count |
| `alloyplay steam install [--prefix name] [--force]` | Download official `SteamSetup.exe` from Valve CDN and install silently (`/S`) |
| `alloyplay steam launch [--prefix name] [--backend <b >] [--hud] [--desktop] [--no-gpu-cef] [--wait]` | Launch Windows Steam Client (`-gamepadui` by default) |
| `alloyplay steam games [--prefix name]` | List installed Steam games parsed from `appmanifest_*.acf` |
| `alloyplay steam launch-game <appID> [--prefix name] [--debug]` | Launch a specific Steam game with Auto-Compat flags & optional Metal HUD |
| `alloyplay compat [--prefix name]` | Run Auto-Compat engine, PE architecture, and launch flag inspection |
| `alloyplay telemetry` | Print live Apple Silicon SoC temp, CPU %, RAM GB, Steam status & active Wine games |
| `alloyplay debug <on\|off\|status>` | Toggle persisted Debug Mode setting |
| `alloyplay prefix list` | List initialized Wine prefixes |
| `alloyplay prefix init [name] [--backend dxmt\|dxvk\|d3dmetal\|wined3d]` | Create a new 64-bit Wine prefix with selected graphics backend |
| `alloyplay run [--prefix name] [--backend <b>] [--hud] [--] <exe> [args...]` | Execute any Windows `.exe` directly through AlloyPlay's Wine + Metal pipeline |
| `alloyplay kill [--prefix name]` | Terminate all Wine processes (`wineserver -k`) in the target prefix |

---

## Configuration & Data Layout

AlloyPlay keeps all mutable state outside the Git repository under `~/Library/Application Support/AlloyPlay/` (overridable via `ALLOYPLAY_HOME`):

```text
~/Library/Application Support/AlloyPlay/
├── settings.json               # Global UI, backend, FPS cap, theme, language & HUD settings
├── game_profiles.json          # Optional per-AppID overrides
├── runtime/
│   ├── manifest.json           # Installed Wine / DXMT / DXVK / MoltenVK versions & paths
│   ├── wine/                   # Patched Wine WoW64 runtime
│   ├── dxmt/                   # DXMT Metal backend
│   ├── dxvk/                   # DXVK-macOS fallback backend
│   └── moltenvk/               # MoltenVK Vulkan ICD
└── prefixes/
    └── default/
        ├── alloyplay-prefix.json
        └── drive_c/
            └── Program Files (x86)/Steam/
```

### Environment Variables

| Variable | Purpose |
| :--- | :--- |
| `ALLOYPLAY_HOME` | Override data/runtime directory (default: `~/Library/Application Support/AlloyPlay`) |
| `ALLOYPLAY_CATALOG_URL` | Point to a custom remote `catalog.json` CDN URL |
| `ALLOYPLAY_DEBUG=1` | Force-enable Debug Telemetry HUD + Metal FPS HUD on launch |
| `WINEDEBUG` | Override default `-all` Wine debug logging for diagnostics |

---

## Repository Structure

```text
AlloyPlay/
├── Package.swift                             # Swift 6 package manifest (macOS 14+)
├── cdn/
│   └── catalog.json                          # Hostable CDN runtime manifest
├── scripts/
│   └── build_local.sh                        # Builds Core, UI, CLI, AlloyPlay.app & runs tests
├── Sources/
│   ├── AlloyPlayCore/
│   │   ├── AlloyPlayPaths.swift              # Data paths & external D3DMetal detection
│   │   ├── RuntimeCatalog.swift              # CDN catalog schema + built-in fallback
│   │   ├── RuntimeBootstrapper.swift         # Async downloader, mirror failover, SHA-256 & extractor
│   │   ├── RuntimeManifest.swift             # Local installed runtime state & bundled DXMT check
│   │   ├── GraphicsBackend.swift             # DXMT/DXVK/D3DMetal/WineD3D env + FPS cap builder
│   │   ├── PrefixManager.swift               # Headless wineboot --init & backend DLL setup
│   │   ├── WineProcessRunner.swift           # Sync/async Wine process runner & wineserver control
│   │   ├── SteamManager.swift                # Valve CDN silent installer, CEF/overlay overrides, launch & _CommonRedist
│   │   ├── SteamManifestParser.swift         # Valve KeyValues appmanifest_*.acf parser
│   │   ├── GameCompatibilityDetector.swift   # PE arch parser, engine detector, UE5 -dx11 VDF sync & anti-cheat check
│   │   ├── GameProfileStore.swift            # Global settings (theme, 5 languages, FPS cap) & per-game profiles
│   │   ├── SystemTelemetryMonitor.swift      # Zero-sudo IOHID SoC temp, Mach CPU/RAM & Wine game monitor
│   │   └── EnvironmentDoctor.swift           # System & runtime health diagnostics
│   ├── AlloyPlayUI/
│   │   ├── GamingModeRootView.swift          # Main Steam storefront card, live Running/Stop state & Global Settings sheet
│   │   ├── LiquidGlassHelpers.swift          # Native macOS 26+ Liquid Glass + frosted NSVisualEffectView & AlloyPlayPalette
│   │   ├── DebugTelemetryHUDController.swift # Floating non-activating NSPanel telemetry overlay
│   │   ├── GamepadNavigator.swift            # GCController Xbox/DualSense/Switch Pro bindings
│   │   └── AlloyPlayLocalization.swift       # Live 5-language localization table (EN/简中/繁中/VN/ES)
│   ├── AlloyPlayApp/
│   │   └── AlloyPlayApp.swift                # Native macOS desktop entry point & Debug menu shortcuts
│   └── AlloyPlayCLI/
│       └── AlloyPlayCLI.swift                # Full command-line interface (`alloyplay`)
└── Tests/
    └── AlloyPlayCoreTests/
        ├── AlloyPlayCoreTests.swift          # XCTest suite
        └── StandaloneRunner.swift            # Standalone CLI verification runner
```

---

## Legal, License & Binary Policy

- **License:** AlloyPlay is free and open-source software licensed under the **[GNU General Public License v3.0 (GPL-3.0)](LICENSE)**. It is provided *"as is"*, without warranty of any kind.
- **Zero proprietary binaries in Git:** Never commit Apple `D3DMetal` (Game Porting Toolkit), `SteamSetup.exe`, Wine archives, `.exe`/`.dll`/`.so`/`.dylib` files, or game assets (enforced via `.gitignore`).
- **Dynamic open-source runtime fetch:** All open-source components (Wine — LGPL-2.1, DXMT — MIT, DXVK — zlib, MoltenVK — Apache-2.0) and official Valve `SteamSetup.exe` are fetched directly from their upstream CDNs into `~/Library/Application Support/AlloyPlay/`.
- **Optional external D3DMetal:** If you separately install Apple Game Porting Toolkit on your Mac, AlloyPlay detects it automatically at runtime without bundling or redistributing it.
- **Trademarks & Affiliation Disclaimer:** AlloyPlay is an independent open-source project and is **not** affiliated with, endorsed by, or sponsored by Apple Inc., Valve Corporation, or Microsoft Corporation. *Apple, macOS, Apple Silicon, Metal, Steam, SteamOS, Windows,* and *DirectX* are trademarks or registered trademarks of their respective owners. Users are responsible for complying with the terms of service and EULAs of all third-party software and games they run.

---

## Troubleshooting & Known Limitations

- **High temperatures in 3D games (80–90 °C+):** Uncapped menus or first-time shader compilation can push Apple Silicon GPU/CPU to 100%. Enable **Global FPS Cap = 60 FPS** (default) in **Game Settings** and turn on V-Sync inside the game.
- **Unreal Engine 5 games crash or show a black screen:** Make sure **Auto-Compat Detection** is enabled so AlloyPlay injects `-dx11` (required under DXMT when Apple D3DMetal is not installed).
- **Kernel-level Anti-Cheat (EAC / BattlEye / Vanguard):** Online multiplayer games requiring Windows kernel drivers cannot run under macOS Wine.
- **Legacy 32-bit DirectX 11 titles (e.g., 2013-era games):** Older 32-bit titles with heavy PhysX/Tessellation can hit 32-bit address space / Metal memory pressure; disable Advanced PhysX & Tessellation or prefer 64-bit Remastered/Redux editions.
- **Steam Client stuck or unresponsive:** Click **Stop Steam** on the main card (or run `./.build/local/alloyplay kill`) to cleanly reset `wineserver`.

---

## Roadmap

- [x] **Milestone 1 (Core Runner & CDN Bootstrap):** Swift 6 package architecture, async in-app CDN auto-bootstrapper with mirrors & SHA-256, Wine WoW64 + DXMT/DXVK/MoltenVK prefix orchestration, `alloyplay` CLI & environment doctor.
- [x] **Milestone 2 (Steam Integration):** Silent Valve CDN `SteamSetup.exe` installer, `wine-11.22-patched` builtin DXMT + cross-process swapchain fix for Chromium 126 `steamwebhelper`, Steam overlay guard, `steam.exe -gamepadui` Gaming Mode.
- [x] **Milestone 3 (Native Liquid Glass UI, Auto-Compat & Telemetry):** Single-storefront Steam launcher with live `Running` / `Stop Steam` state, native macOS Liquid Glass frosted UI, Dark/Light/System themes, 5-language switcher (`EN / 简中 / 繁中 / VN / ES`), Global FPS Cap thermal control, Auto-Compat PE/engine detector & `localconfig.vdf` sync, `GCController` navigation, and zero-sudo floating Debug Telemetry HUD.
- [ ] **Milestone 4 (Multi-Storefront Console UX):** Additional storefront cards alongside Steam — **Epic Games (`legendary`)** and **GOG (`gogdl`)**, plus controller-driven in-game Quick Access Menu.
