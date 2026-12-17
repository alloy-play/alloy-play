<p align="center">
  <img src="../Assets/AlloyPlayLogo.png" alt="AlloyPlay Logo" width="112" />
</p>

<h1 align="center">AlloyPlay</h1>

<p align="center">
  <strong>专为 Apple Silicon macOS 打造的原生 SteamOS 风格游戏模式启动器</strong> — 灵感源自 SteamOS Gaming Mode 与 DroidDeck，采用原生 <strong>Apple Liquid Glass</strong> 液态玻璃界面。
</p>

<p align="center">
  <a href="https://github.com/alloy-play/alloy-play/releases/latest/download/AlloyPlay-arm64.dmg"><strong>下载最新 DMG 安装包 (Apple Silicon)</strong></a> ·
  <a href="https://github.com/alloy-play/alloy-play/releases">所有版本</a> ·
  <a href="../LICENSE">GPL-3.0 许可证</a>
</p>

<p align="center">
  <a href="../README.md">English</a> ·
  <strong>简体中文</strong> ·
  <a href="README.zh-TW.md">繁體中文</a> ·
  <a href="README.vi.md">Tiếng Việt</a> ·
  <a href="README.es.md">Español</a>
</p>

<p align="center">
  <img src="../Assets/screenshots/alloyplay-debug-hud.png" alt="AlloyPlay 游戏模式与 Apple Silicon 实时调试监控浮窗" width="880" />
</p>

**AlloyPlay** 并非简单的套壳启动器，而是通过全自动、零脚本的兼容性与温控管线，在 Apple Silicon Mac 上直接编排运行真正的 **Windows 版 Steam 客户端** (`-gamepadui`) 及 Windows PC 游戏：

```text
Windows 游戏 / Steam 客户端 (.exe)
  └─▶ Rosetta 2 (x86_64 ──▶ ARM64 转译)
        └─▶ Wine WoW64 (darwin-patched-11.22, MSync)
              └─▶ DXMT (D3D10/11 ──▶ Metal)  [默认 · 全局帧率上限]
                  ├─ DXVK + MoltenVK (D3D9/10/11 ──▶ Vulkan ──▶ Metal)
                  ├─ Apple D3DMetal (用户外置 GPTK, D3D11/12 ──▶ Metal)
                  └─ WineD3D (内置兜底)
                    └─▶ Apple Metal GPU (Apple M 系列芯片)
```

---

## 界面预览

| 深色模式 (Liquid Glass) | 浅色模式 (Liquid Glass) |
| :---: | :---: |
| ![AlloyPlay 深色模式](../Assets/screenshots/alloyplay-dark.png) | ![AlloyPlay 浅色模式](../Assets/screenshots/alloyplay-light.png) |

| Apple Silicon 实时监控浮窗 (`Debug HUD ON` + Metal FPS HUD) |
| :---: |
| ![AlloyPlay 调试监控浮窗](../Assets/screenshots/alloyplay-debug-hud.png) |

---

## 核心特性

- **一键 Steam 游戏模式：** 极简无干扰主界面，单一核心按钮 **`Start Steam` / `Stop Steam`**，每 1.5 秒自动检测 `steam.exe` 运行状态，显示绿色 **`Running`** 徽章并支持异步安全退出 (`wineserver -k`)。
- **原生 Apple Liquid Glass 界面：** 基于 Swift 6 与 SwiftUI 开发，原生调用 macOS 26/27 液态玻璃 API（`Glass.regular`、`GlassEffectContainer` 与 `NSVisualEffectView` 磨砂背景），在 macOS 14–15 上优雅降级。
- **深色 / 浅色 / 跟随系统 & 5 国语言：** 自适应高对比度配色，界面支持实时切换 **English (`EN`)**、**简体中文 (`简中`)**、**繁體中文 (`繁中`)**、**Tiếng Việt (`VN`)** 与 **Español (`ES`)**。
- **零脚本 CDN 自动部署：** 首次启动自动从远端 [`cdn/catalog.json`](../cdn/catalog.json) 拉取、校验 SHA-256 并解压 Wine WoW64、DXMT、DXVK、MoltenVK 以及 Valve 官方 `SteamSetup.exe`，并自动检查 GitHub Releases 新版本。
- **全局帧率上限（温控）：** 通过 `DXMT_CONFIG=d3d11.preferredMaxFrameRate=<30|60|120>`（默认 `60 FPS`）全局锁帧，在 3D 游戏中通常可将 M4 芯片温度降低 **15–25 °C**。
- **智能 Auto-Compat 兼容引擎：** 解析 Windows PE 文件头（`64-bit` / `32-bit` / `ARM64`），识别引擎（Unity、UE4/UE5、Godot、GameMaker、Source 2、NW.js），标记内核反作弊，自动禁用 DXMT 下易崩溃的 Steam 覆盖层 DLL，并为 UE5 游戏自动写入 `-dx11` 启动项。
- **免 `sudo` 硬件监控浮窗：** 悬浮不抢焦点的 `NSPanel` 实时显示 Apple Silicon SoC 温度（均温/峰值 °C，基于 `IOHIDEventSystemClient`）、CPU 占用、统一内存、运行中的 Windows 游戏进程、一键强杀以及 Apple Metal Performance HUD。
- **完整手柄导航：** 原生 `GCController` 支持 Xbox、PlayStation DualSense、Switch Pro 与 MFi 手柄（`A` 启动/停止 Steam，`X` 游戏设置，`RB` 调试浮窗）。

---

## 系统要求

| 项目 | 最低要求 | 推荐配置 |
| :--- | :--- | :--- |
| **Mac 硬件** | Apple Silicon (M1 及以上) | Apple M2 / M3 / M4，16–24 GB 统一内存 |
| **macOS** | macOS 14.0 (Sonoma) | macOS 15+（macOS 26+ 启用原生 Liquid Glass） |
| **Rosetta 2** | 已安装 (`softwareupdate --install-rosetta`) | 已安装 |
| **SIP 状态** | **保持默认开启** — 无需关闭 SIP | 默认开启 |

---

## 快速开始

### 方式一：下载预编译版本（推荐）

1. 下载最新安装包：**[AlloyPlay-arm64.dmg](https://github.com/alloy-play/alloy-play/releases/latest/download/AlloyPlay-arm64.dmg)**
2. 打开 DMG 并将 **AlloyPlay.app** 拖入 **`/Applications`**。
3. **首次打开（macOS Gatekeeper 提示）：** 由于开源版本采用 ad-hoc 签名（暂未购买 Apple Developer ID 公证），macOS 会弹出 *"Apple could not verify AlloyPlay.app..."* 提示。只需任选以下方式放行一次即可永久正常打开：
   - **无需终端（系统设置）：** 点击 **完成 (Done)**（不要点移到废纸篓）→ 打开 **系统设置 → 隐私与安全性 (Privacy & Security)** → 滚动到底部 → 点击 **仍要打开 (Open Anyway)**。
   - **终端一键放行：**
     ```bash
     xattr -cr /Applications/AlloyPlay.app
     ```
4. 启动 **AlloyPlay** — 首次运行将自动从上游 CDN 下载运行环境与 Steam。

### 方式二：从源码编译

```bash
./scripts/build_local.sh --test
open ./.build/local/AlloyPlay.app
```

本地打包发布版 `.dmg` / `.zip`：

```bash
./scripts/package_release.sh 0.1.0
```

---

## 实测 Windows 独占游戏兼容性（Mac mini M4 · 21 款游戏）

> **测试平台：** Mac mini **Apple M4** · **24 GB 统一内存** · **macOS 27.2.1** · **Wine `darwin-patched-11.22`** · **DXMT `v0.81`** + **MoltenVK `v1.4.2`** · **全局帧率上限：60 FPS**。  
> **实测结论：** 跨 7 大引擎的 **19 / 19 (100%)** 64 位 Windows 独占游戏均成功启动并流畅渲染，SoC 平均温度稳定控制在 **59–74 °C**（`Nominal`）。

| 引擎 | 测试数量 | 启动/渲染通过率 | M4 典型温度 (60 FPS 上限) | 代表游戏 |
| :--- | :---: | :---: | :---: | :--- |
| **Unity (64-bit, DX11)** | 6 | **6 / 6 (100%)** | `63.9 – 70.3 °C` | *Silksong, Awaria, Supermarket Simulator, Schedule I, Tactical Breach Wizards, Fears to Fathom* |
| **Unreal Engine 4 (64-bit)** | 5 | **5 / 5 (100%)** | `67.0 – 73.5 °C` | *Dispatch, Roboquest, Ghostrunner, Little Nightmares II, System Shock* |
| **Unreal Engine 5 (64-bit)** | 3 | **3 / 3 (100%)** | `73.8 °C` | *Echo Point Nova, Severed Steel, MECCHA CHAMELEON*（自动 `-dx11`） |
| **Godot (64-bit, Vulkan / GL)** | 2 | **2 / 2 (100%)** | `63.1 – 65.9 °C` | *Halls of Torment: Prelude* (MoltenVK)、*Backpack Battles* |
| **Source 2 (64-bit, Vulkan)** | 1 | **1 / 1 (100%)** | `72.0 °C` | *Aperture Desk Job*（`2560×1468` MoltenVK） |
| **GameMaker (64-bit, DX11)** | 1 | **1 / 1 (100%)** | `59.1 °C` | *HoloCure*（最轻凉，约 20% CPU） |
| **NW.js / Construct (64-bit)** | 1 | **1 / 1 (100%)** | `60.2 °C` | *Sheepy: A Short Adventure* |
| **旧版 32 位引擎** | 2 | **0 / 2 (警告)** | `66.1 °C` | *Metro: Last Light (2013)*、*Cry of Fear*（Auto-Compat 准确提示 `32-bit · Caution`） |

*(完整 21 款游戏逐项数据与 CLI 命令参考请见 [英文主文档](../README.md#verified-windows-only-game-compatibility-matrix)。)*

---

## 许可证与免责声明

- **开源协议：** 本项目基于 **[GNU General Public License v3.0 (GPL-3.0)](../LICENSE)** 开源发布，按“原样”(*"as is"*) 提供，不附带任何担保。
- **二进制合规政策：** Git 仓库绝不包含任何专有二进制文件（不含 Apple `D3DMetal`、不含 `SteamSetup.exe`、不含 Wine 归档或游戏文件），所有组件均在运行时从官方上游 CDN 动态获取。
- **商标声明：** AlloyPlay 为独立开源项目，与 Apple Inc.、Valve Corporation 或 Microsoft Corporation **无任何隶属、背书或赞助关系**。文中提及的各商标归其各自所有者所有。
