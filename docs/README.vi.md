<p align="center">
  <img src="../Assets/AlloyPlayLogo.png" alt="AlloyPlay Logo" width="112" />
</p>

<h1 align="center">AlloyPlay</h1>

<p align="center">
  <strong>Trình điều phối SteamOS Gaming Mode bản địa cho Apple Silicon macOS</strong> — lấy cảm hứng từ SteamOS Gaming Mode & DroidDeck, giao diện <strong>Apple Liquid Glass</strong> gốc.
</p>

<p align="center">
  <a href="https://github.com/alloy-play/alloy-play/releases/latest/download/AlloyPlay-arm64.dmg"><strong>Tải bản DMG mới nhất (Apple Silicon)</strong></a> ·
  <a href="https://github.com/alloy-play/alloy-play/releases">Tất cả bản phát hành</a> ·
  <a href="../LICENSE">Giấy phép GPL-3.0</a>
</p>

<p align="center">
  <a href="../README.md">English</a> ·
  <a href="README.zh-CN.md">简体中文</a> ·
  <a href="README.zh-TW.md">繁體中文</a> ·
  <strong>Tiếng Việt</strong> ·
  <a href="README.es.md">Español</a>
</p>

<p align="center">
  <img src="../Assets/screenshots/alloyplay-debug-hud.png" alt="AlloyPlay Gaming Mode kèm Debug Telemetry HUD trên Apple Silicon" width="880" />
</p>

**AlloyPlay** không phải một trình bọc launcher đơn giản mà điều phối trực tiếp **Windows Steam Client thật** (`-gamepadui`) cùng các tựa game PC Windows trên máy Mac Apple Silicon thông qua chuỗi tương thích và đo nhiệt độ hoàn toàn tự động, không cần người dùng chạy script thủ công:

```text
Game Windows / Steam Client (.exe)
  └─▶ Rosetta 2 (dịch x86_64 ──▶ ARM64)
        └─▶ Wine WoW64 (darwin-patched-11.22, MSync)
              └─▶ DXMT (D3D10/11 ──▶ Metal)  [Mặc định · Global FPS Cap]
                  ├─ DXVK + MoltenVK (D3D9/10/11 ──▶ Vulkan ──▶ Metal)
                  ├─ Apple D3DMetal (GPTK cài ngoài, D3D11/12 ──▶ Metal)
                  └─ WineD3D (dự phòng tích hợp)
                    └─▶ Apple Metal GPU (Apple Silicon M-series)
```

---

## Ảnh chụp màn hình

| Dark Mode (Liquid Glass) | Light Mode (Liquid Glass) |
| :---: | :---: |
| ![AlloyPlay Dark Mode](../Assets/screenshots/alloyplay-dark.png) | ![AlloyPlay Light Mode](../Assets/screenshots/alloyplay-light.png) |

| Debug Telemetry HUD thời gian thực (`Debug HUD ON` + Metal FPS HUD) |
| :---: |
| ![AlloyPlay Debug Telemetry HUD](../Assets/screenshots/alloyplay-debug-hud.png) |

---

## Điểm nổi bật

- **Steam Gaming Mode 1 chạm:** Giao diện gọn gàng tối giản với nút chính **`Start Steam` / `Stop Steam`**, tự động phát hiện trạng thái `steam.exe` mỗi 1,5 giây, hiển thị badge xanh **`Running`** và dừng an toàn bằng `wineserver -k` bất đồng bộ.
- **Giao diện Apple Liquid Glass gốc:** Viết bằng Swift 6 & SwiftUI với API Liquid Glass bản địa trên macOS 26/27 (`Glass.regular`, `GlassEffectContainer`, kính mờ `NSVisualEffectView`), tự động tương thích mượt mà trên macOS 14–15.
- **Dark / Light / System & 5 ngôn ngữ:** Bảng màu tương phản cao cho cả chế độ tối/sáng, chuyển tức thì giữa **English (`EN`)**, **简体中文 (`简中`)**, **繁體中文 (`繁中`)**, **Tiếng Việt (`VN`)**, và **Español (`ES`)**.
- **Tự tải Runtime qua CDN (Zero-Script):** Lần đầu mở app, AlloyPlay tự tải, kiểm tra SHA-256, gỡ quarantine và giải nén Wine WoW64, DXMT, DXVK, MoltenVK cùng `SteamSetup.exe` chính chủ từ CDN Valve, đồng thời tự kiểm tra bản cập nhật mới từ GitHub Releases.
- **Global FPS Cap (Kiểm soát nhiệt độ):** Giới hạn FPS toàn cục (`Off / 30 / 60 / 120 FPS`, mặc định `60 FPS`) qua `DXMT_CONFIG=d3d11.preferredMaxFrameRate=...`, giúp giảm **15–25 °C** trên chip Apple Silicon trong game 3D nặng.
- **Auto-Compat thông minh:** Tự đọc PE header (`64-bit` / `32-bit` / `ARM64`), nhận diện engine (Unity, Unreal Engine 4/5, Godot, GameMaker, Source / Source 2, NW.js / Construct), cảnh báo anti-cheat kernel, tắt DLL Steam overlay gây crash dưới DXMT và tự chèn cờ `-dx11` cho game UE5 vào `localconfig.vdf`.
- **Debug Telemetry HUD không cần `sudo`:** Cửa sổ nổi không cướp tiêu điểm hiển thị nhiệt độ chip Apple Silicon trực tiếp (trung bình & đỉnh °C qua `IOHIDEventSystemClient`), % CPU, RAM hợp nhất, tiến trình game Windows đang chạy, nút **Kill** nhanh và Apple Metal Performance HUD (`MTL_HUD_ENABLED=1`).
- **Điều khiển 100% bằng tay cầm:** Hỗ trợ `GCController` (Xbox, DualSense, Switch Pro, MFi) ngay khi mở app (`A` khởi chạy/dừng Steam, `X` cài đặt, `RB` bật/tắt Debug HUD).

---

## Yêu cầu hệ thống

| Hạng mục | Tối thiểu | Khuyến nghị |
| :--- | :--- | :--- |
| **Phần cứng Mac** | Apple Silicon (M1 trở lên) | Apple M2 / M3 / M4, RAM 16–24 GB |
| **macOS** | macOS 14.0 (Sonoma) | macOS 15+ (Liquid Glass gốc trên macOS 26+) |
| **Rosetta 2** | Đã cài (`softwareupdate --install-rosetta`) | Đã cài |
| **SIP** | **Bật mặc định** — không cần tắt SIP | Bật mặc định |

---

## Cài đặt & Chạy nhanh

### Cách 1: Tải bản build sẵn (Khuyên dùng)

1. Tải bộ cài mới nhất: **[AlloyPlay-arm64.dmg](https://github.com/alloy-play/alloy-play/releases/latest/download/AlloyPlay-arm64.dmg)**
2. Mở file DMG và kéo **AlloyPlay.app** vào thư mục **`/Applications`**.
3. **Lần mở đầu tiên (macOS Gatekeeper):** Vì bản mã nguồn mở ký ad-hoc (chưa mua chứng chỉ Apple Developer ID), macOS sẽ hiện cảnh báo *"Apple could not verify AlloyPlay.app is free of malware"*. Chỉ cần cho phép **1 lần duy nhất** bằng 1 trong 2 cách:
   - **Không cần Terminal (Cài đặt hệ thống):** Bấm **Done** *(đừng bấm Move to Trash)* → mở **System Settings → Privacy & Security** → kéo xuống dưới cùng → bấm **Open Anyway**.
   - **Qua Terminal (1 lệnh):**
     ```bash
     xattr -cr /Applications/AlloyPlay.app
     ```
4. Mở **AlloyPlay** — ứng dụng sẽ tự tải Wine WoW64, DXMT, DXVK, MoltenVK và Steam từ CDN ở lần chạy đầu tiên.

### Cách 2: Tự build từ mã nguồn

```bash
./scripts/build_local.sh --test
open ./.build/local/AlloyPlay.app
```

Đóng gói file `.dmg` / `.zip` phát hành trên máy:

```bash
./scripts/package_release.sh 0.1.0
```

---

## Kết quả kiểm thử thực tế (21 game Windows-only trên Mac mini M4)

> **Cấu hình test:** Mac mini **Apple M4** · **24 GB RAM** · **macOS 27.2.1** · **Wine `darwin-patched-11.22`** · **DXMT `v0.81`** + **MoltenVK `v1.4.2`** · **Global FPS Cap: 60 FPS**.  
> **Kết quả:** **19 / 19 (100%)** tựa game Windows-only 64-bit trên 7 engine khác nhau khởi chạy và render mượt trên Metal; nhiệt độ trung bình giữ ổn định ở **59–74 °C** (`Nominal`).

| Engine | Số game test | Tỷ lệ chạy thành công | Nhiệt độ M4 tiêu biểu (Cap 60 FPS) | Ghi chú |
| :--- | :---: | :---: | :---: | :--- |
| **Unity (64-bit, DX11)** | 6 | **6 / 6 (100%)** | `63.9 – 70.3 °C` | *Silksong, Awaria, Supermarket Simulator, Schedule I, Tactical Breach Wizards, Fears to Fathom* |
| **Unreal Engine 4 (64-bit)** | 5 | **5 / 5 (100%)** | `67.0 – 73.5 °C` | *Dispatch, Roboquest, Ghostrunner, Little Nightmares II, System Shock* |
| **Unreal Engine 5 (64-bit)** | 3 | **3 / 3 (100%)** | `73.8 °C` | *Echo Point Nova, Severed Steel, MECCHA CHAMELEON* (Auto-Compat `-dx11`) |
| **Godot (64-bit, Vulkan / GL)** | 2 | **2 / 2 (100%)** | `63.1 – 65.9 °C` | *Halls of Torment: Prelude* (MoltenVK), *Backpack Battles* (OpenGL) |
| **Source 2 (64-bit, Vulkan)** | 1 | **1 / 1 (100%)** | `72.0 °C` | *Aperture Desk Job* (`2560×1468` qua MoltenVK) |
| **GameMaker (64-bit, DX11)** | 1 | **1 / 1 (100%)** | `59.1 °C` | *HoloCure* (mát nhất, chỉ ~20% CPU) |
| **NW.js / Construct (64-bit)** | 1 | **1 / 1 (100%)** | `60.2 °C` | *Sheepy: A Short Adventure* |
| **Game 32-bit đời cũ** | 2 | **0 / 2 (Cảnh báo)** | `66.1 °C` | *Metro: Last Light (2013)*, *Cry of Fear* (Auto-Compat cảnh báo đúng `32-bit · Caution`) |

*(Xem bảng chi tiết từng game, thông số CPU/RAM/nhiệt độ và danh sách lệnh CLI tại [README tiếng Anh](../README.md#verified-windows-only-game-compatibility-matrix).)*

---

## Giấy phép & Miễn trừ trách nhiệm

- **Giấy phép:** AlloyPlay là phần mềm mã nguồn mở phát hành theo **[GNU General Public License v3.0 (GPL-3.0)](../LICENSE)**, cung cấp nguyên trạng (*"as is"*), không kèm bảo đảm.
- **Không lưu binary độc quyền trong Git:** Không bao giờ commit Apple `D3DMetal` (GPTK), `SteamSetup.exe`, bộ cài Wine hay dữ liệu game — toàn bộ thành phần được tải động từ CDN gốc vào `~/Library/Application Support/AlloyPlay/`.
- **Miễn trừ thương hiệu:** AlloyPlay là dự án mã nguồn mở độc lập, **không** liên kết hay được tài trợ bởi Apple Inc., Valve Corporation hoặc Microsoft Corporation. Mọi thương hiệu (*Apple, macOS, Metal, Steam, SteamOS, Windows, DirectX*) thuộc về chủ sở hữu tương ứng.
