<p align="center">
  <img src="../Assets/AlloyPlayLogo.png" alt="AlloyPlay Logo" width="112" />
</p>

<h1 align="center">AlloyPlay</h1>

<p align="center">
  <strong>專為 Apple Silicon macOS 打造的原生 SteamOS 風格遊戲模式啟動器</strong> — 靈感源自 SteamOS Gaming Mode 與 DroidDeck，採用原生 <strong>Apple Liquid Glass</strong> 液態玻璃介面。
</p>

<p align="center">
  <a href="https://github.com/alloy-play/alloy-play/releases/latest/download/AlloyPlay-arm64.dmg"><strong>下載最新 DMG 安裝檔 (Apple Silicon)</strong></a> ·
  <a href="https://github.com/alloy-play/alloy-play/releases">所有版本</a> ·
  <a href="../LICENSE">GPL-3.0 授權條款</a>
</p>

<p align="center">
  <a href="../README.md">English</a> ·
  <a href="README.zh-CN.md">简体中文</a> ·
  <strong>繁體中文</strong> ·
  <a href="README.vi.md">Tiếng Việt</a> ·
  <a href="README.es.md">Español</a>
</p>

<p align="center">
  <img src="../Assets/screenshots/alloyplay-debug-hud.png" alt="AlloyPlay 遊戲模式與 Apple Silicon 即時除錯監控浮窗" width="880" />
</p>

**AlloyPlay** 並非單純的啟動器外殼，而是透過全自動、免腳本的相容性與溫控管線，在 Apple Silicon Mac 上直接編排執行真正的 **Windows 版 Steam 用戶端** (`-gamepadui`) 與 Windows PC 遊戲：

```text
Windows 遊戲 / Steam 用戶端 (.exe)
  └─▶ Rosetta 2 (x86_64 ──▶ ARM64 轉譯)
        └─▶ Wine WoW64 (darwin-patched-11.22, MSync)
              └─▶ DXMT (D3D10/11 ──▶ Metal)  [預設 · 全域幀率上限]
                  ├─ DXVK + MoltenVK (D3D9/10/11 ──▶ Vulkan ──▶ Metal)
                  ├─ Apple D3DMetal (使用者外置 GPTK, D3D11/12 ──▶ Metal)
                  └─ WineD3D (內建備援)
                    └─▶ Apple Metal GPU (Apple M 系列晶片)
```

---

## 介面預覽

| 深色模式 (Liquid Glass) | 淺色模式 (Liquid Glass) |
| :---: | :---: |
| ![AlloyPlay 深色模式](../Assets/screenshots/alloyplay-dark.png) | ![AlloyPlay 淺色模式](../Assets/screenshots/alloyplay-light.png) |

| Apple Silicon 即時監控浮窗 (`Debug HUD ON` + Metal FPS HUD) |
| :---: |
| ![AlloyPlay 除錯監控浮窗](../Assets/screenshots/alloyplay-debug-hud.png) |

---

## 核心特色

- **一鍵 Steam 遊戲模式：** 極簡無干擾主介面，單一主要按鈕 **`Start Steam` / `Stop Steam`**，每 1.5 秒自動偵測 `steam.exe` 狀態，顯示綠色 **`Running`** 徽章並支援非同步安全停止 (`wineserver -k`)。
- **原生 Apple Liquid Glass 介面：** 以 Swift 6 與 SwiftUI 打造，原生採用 macOS 26/27 液態玻璃 API（`Glass.regular`、`GlassEffectContainer` 與 `NSVisualEffectView` 霧面毛玻璃），於 macOS 14–15 優雅相容。
- **深色 / 淺色 / 跟隨系統 & 5 國語言：** 高對比度自適應配色，介面即時切換 **English (`EN`)**、**简体中文 (`简中`)**、**繁體中文 (`繁中`)**、**Tiếng Việt (`VN`)** 與 **Español (`ES`)**。
- **免腳本 CDN 自動部署：** 首次啟動自動由遠端 [`cdn/catalog.json`](../cdn/catalog.json) 下載、驗證 SHA-256 並解壓 Wine WoW64、DXMT、DXVK、MoltenVK 及 Valve 官方 `SteamSetup.exe`，並自動檢查 GitHub Releases 新版本。
- **全域幀率上限（溫控）：** 透過 `DXMT_CONFIG=d3d11.preferredMaxFrameRate=<30|60|120>`（預設 `60 FPS`）全域鎖幀，在 3D 遊戲中通常可降低 Apple Silicon 晶片溫度 **15–25 °C**。
- **智慧 Auto-Compat 相容引擎：** 解析 Windows PE 標頭（`64-bit` / `32-bit` / `ARM64`），自動辨識遊戲引擎（Unity、UE4/UE5、Godot、GameMaker、Source 2、NW.js），標記核心反作弊，停用 DXMT 下易當機的 Steam 內嵌覆蓋層 DLL，並為 UE5 遊戲自動寫入 `-dx11`。
- **免 `sudo` 硬體監控浮窗：** 不搶焦點的懸浮 `NSPanel` 即時顯示 Apple Silicon SoC 溫度（平均/峰值 °C，透過 `IOHIDEventSystemClient`）、CPU 使用率、統一記憶體、執行中的 Windows 遊戲、一鍵強制結束與 Apple Metal Performance HUD。
- **完整手把導覽：** 原生 `GCController` 支援 Xbox、PlayStation DualSense、Switch Pro 與 MFi 手把（`A` 啟動/停止 Steam，`X` 遊戲設定，`RB` 除錯浮窗）。

---

## 系統需求

| 項目 | 最低需求 | 建議規格 |
| :--- | :--- | :--- |
| **Mac 硬體** | Apple Silicon (M1 或更新機型) | Apple M2 / M3 / M4，16–24 GB 統一記憶體 |
| **macOS** | macOS 14.0 (Sonoma) | macOS 15+（macOS 26+ 啟用原生 Liquid Glass） |
| **Rosetta 2** | 已安裝 (`softwareupdate --install-rosetta`) | 已安裝 |
| **SIP 狀態** | **維持預設開啟** — 無需關閉 SIP | 預設開啟 |

---

## 快速開始

### 方式一：下載預編譯版本（推薦）

1. 下載最新安裝檔：**[AlloyPlay-arm64.dmg](https://github.com/alloy-play/alloy-play/releases/latest/download/AlloyPlay-arm64.dmg)**
2. 開啟 DMG 並將 **AlloyPlay.app** 拖曳至 **`/Applications`**。
3. **首次開啟（macOS Gatekeeper 提示）：** 由於開源版本採用 ad-hoc 簽章（尚未經過 Apple Developer ID 公證），macOS 會顯示 *"Apple could not verify AlloyPlay.app..."*。只需任選以下方式允許一次即可永久正常開啟：
   - **免用終端機（系統設定）：** 點擊 **完成 (Done)**（勿點移至垃圾桶）→ 開啟 **系統設定 → 隱私權與安全性 (Privacy & Security)** → 捲動至最下方 → 點擊 **強制打開 (Open Anyway)**。
   - **終端機一行指令：**
     ```bash
     xattr -cr /Applications/AlloyPlay.app
     ```
4. 啟動 **AlloyPlay** — 首次執行將自動由上游 CDN 下載執行環境與 Steam。

### 方式二：從原始碼建置

```bash
./scripts/build_local.sh --test
open ./.build/local/AlloyPlay.app
```

於本機打包發佈用 `.dmg` / `.zip`：

```bash
./scripts/package_release.sh 0.1.0
```

---

## 實測 Windows 獨佔遊戲相容性（Mac mini M4 · 21 款遊戲）

> **測試環境：** Mac mini **Apple M4** · **24 GB 統一記憶體** · **macOS 27.2.1** · **Wine `darwin-patched-11.22`** · **DXMT `v0.81`** + **MoltenVK `v1.4.2`** · **全域幀率上限：60 FPS**。  
> **實測結果：** 橫跨 7 大引擎的 **19 / 19 (100%)** 款 64 位元 Windows 獨佔遊戲皆順利啟動與渲染，SoC 平均溫度穩定維持在 **59–74 °C**（`Nominal`）。

| 引擎 | 測試數 | 啟動/渲染通過率 | M4 典型溫度 (60 FPS 上限) | 代表遊戲 |
| :--- | :---: | :---: | :---: | :--- |
| **Unity (64-bit, DX11)** | 6 | **6 / 6 (100%)** | `63.9 – 70.3 °C` | *Silksong, Awaria, Supermarket Simulator, Schedule I, Tactical Breach Wizards, Fears to Fathom* |
| **Unreal Engine 4 (64-bit)** | 5 | **5 / 5 (100%)** | `67.0 – 73.5 °C` | *Dispatch, Roboquest, Ghostrunner, Little Nightmares II, System Shock* |
| **Unreal Engine 5 (64-bit)** | 3 | **3 / 3 (100%)** | `73.8 °C` | *Echo Point Nova, Severed Steel, MECCHA CHAMELEON*（自動 `-dx11`） |
| **Godot (64-bit, Vulkan / GL)** | 2 | **2 / 2 (100%)** | `63.1 – 65.9 °C` | *Halls of Torment: Prelude* (MoltenVK)、*Backpack Battles* |
| **Source 2 (64-bit, Vulkan)** | 1 | **1 / 1 (100%)** | `72.0 °C` | *Aperture Desk Job*（`2560×1468` MoltenVK） |
| **GameMaker (64-bit, DX11)** | 1 | **1 / 1 (100%)** | `59.1 °C` | *HoloCure*（最輕涼，約 20% CPU） |
| **NW.js / Construct (64-bit)** | 1 | **1 / 1 (100%)** | `60.2 °C` | *Sheepy: A Short Adventure* |
| **舊版 32 位元引擎** | 2 | **0 / 2 (警示)** | `66.1 °C` | *Metro: Last Light (2013)*、*Cry of Fear*（Auto-Compat 正確提示 `32-bit · Caution`） |

*(完整 21 款遊戲詳細測試數據與 CLI 指令請參閱 [英文主文件](../README.md#verified-windows-only-game-compatibility-matrix)。)*

---

## 授權條款與免責聲明

- **開源授權：** 本專案依 **[GNU General Public License v3.0 (GPL-3.0)](../LICENSE)** 釋出，按「現狀」(*"as is"*) 提供，不附帶任何明示或默示擔保。
- **二進位合規政策：** Git 儲存庫絕不收錄任何專有二進位檔（不含 Apple `D3DMetal`、`SteamSetup.exe`、Wine 壓縮檔或遊戲檔案），所有執行元件均於執行階段自官方上游 CDN 動態下載。
- **商標聲明：** AlloyPlay 為獨立開源專案，與 Apple Inc.、Valve Corporation 或 Microsoft Corporation **無任何隸屬、背書或贊助關係**。所有商標均屬其各自權利人所有。
