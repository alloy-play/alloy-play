import Foundation
import AlloyPlayCore

/// Full live-switching localization table for AlloyPlay UI.
/// Default language is English (`en`), supporting Simplified Chinese (`zh-Hans`),
/// Traditional Chinese (`zh-Hant`), Vietnamese (`vi`), and Spanish (`es`).
public struct AlloyPlayStrings: Sendable {
    public let language: AppLanguage

    public init(_ language: AppLanguage) {
        self.language = language
    }

    public func t(_ key: Key) -> String {
        switch language {
        case .en: return Self.en[key] ?? ""
        case .zhHans: return Self.zhHans[key] ?? Self.en[key] ?? ""
        case .zhHant: return Self.zhHant[key] ?? Self.en[key] ?? ""
        case .vi: return Self.vi[key] ?? Self.en[key] ?? ""
        case .es: return Self.es[key] ?? Self.en[key] ?? ""
        }
    }

    public func cornerName(_ corner: HUDCorner) -> String {
        switch corner {
        case .topRight: return t(.cornerTopRight)
        case .topLeft: return t(.cornerTopLeft)
        case .bottomRight: return t(.cornerBottomRight)
        case .bottomLeft: return t(.cornerBottomLeft)
        }
    }

    public enum Key: Hashable, Sendable {
        case preparingRuntime
        case setupInterrupted
        case retryCDNFetch
        case noGamepad
        case debugHUDOn
        case debugHUDOff
        case gameSettings
        case gameSettingsSubtitle
        case steamGamingMode
        case steamSubtitleInstalled
        case steamSubtitleNotInstalled
        case startSteam
        case stopSteam
        case running
        case autoCompatOn
        case autoCompatOff
        case metalFPSHUDOn
        case fpsCapBadge
        case graphicsBackend
        case fpsCapTitle
        case fpsUnlimited
        case appearanceTitle
        case themeDark
        case themeLight
        case themeSystem
        case languageTitle
        case autoCompatTitle
        case autoCompatDesc
        case debugHUDTitle
        case debugHUDDesc
        case alwaysMetalHUDTitle
        case alwaysMetalHUDDesc
        case hudCornerTitle
        case installRedist
        case stopWine
        case close
        case saveSettings
        case backendDXMTDesc
        case backendDXVKDesc
        case backendD3DMetalFoundDesc
        case backendD3DMetalMissingDesc
        case backendWineD3DDesc
        case promptStartSteam
        case promptStopSteam
        case promptSettings
        case promptDebugHUD
        case hudHeader
        case hudSocTemp
        case hudCpuLoad
        case hudMemory
        case hudPipeline
        case hudGame
        case hudKill
        case hudMetalHintOn
        case hudMetalHintOff
        case hudIdle
        case hudRunning
        case cornerTopRight
        case cornerTopLeft
        case cornerBottomRight
        case cornerBottomLeft
        case bannerSteamInstalled
        case bannerSteamInstallFailed
        case bannerSteamStopped
        case bannerRedistChecking
        case bannerRedistUpToDate
        case bannerRedistInstalled
        case bannerNoActiveGame
        case bannerForceStopped
        case bannerStoppingSteam
        case updateAvailable
        case steamDesktopTitle
        case steamSubtitleDesktop
        case steamModeTitle
        case steamModeDesktop
        case steamModeBigPicture
        case steamModeDesktopDesc
        case steamModeBigPictureDesc
        case steamDesktopPill
        case steamBigPicturePill
        case metalFXTitle
        case metalFXOff
        case metalFXQuality
        case metalFXPerformance
        case metalFXDesc
        case metalFXBadge
        case wineEngineTitle
        case wineEngineMSync
        case wineEngineStandard
        case wineEngineMSyncDesc
        case wineEngineStandardDesc
        case msyncPill
    }

    private static let en: [Key: String] = [
        .preparingRuntime: "Preparing Gaming Mode Runtime from CDN",
        .setupInterrupted: "Runtime Setup Interrupted",
        .retryCDNFetch: "Retry CDN Fetch",
        .noGamepad: "No Gamepad",
        .debugHUDOn: "Debug HUD",
        .debugHUDOff: "Debug HUD OFF",
        .gameSettings: "Game Settings",
        .gameSettingsSubtitle: "Global settings applied to Steam & all Windows games",
        .steamGamingMode: "Steam Gaming Mode",
        .steamSubtitleInstalled: "Windows Steam Client · Big Picture (-gamepadui)",
        .steamSubtitleNotInstalled: "Auto-downloads Steam from Valve CDN on first launch",
        .startSteam: "Start Steam",
        .stopSteam: "Stop Steam",
        .running: "Running",
        .autoCompatOn: "Auto-Compat ON",
        .autoCompatOff: "Auto-Compat OFF",
        .metalFPSHUDOn: "Metal FPS HUD",
        .fpsCapBadge: "Cap",
        .graphicsBackend: "Graphics Backend",
        .fpsCapTitle: "Global FPS Cap (Thermal Control)",
        .fpsUnlimited: "Off",
        .appearanceTitle: "Appearance",
        .themeDark: "Dark",
        .themeLight: "Light",
        .themeSystem: "System",
        .languageTitle: "Language",
        .autoCompatTitle: "Auto-Compat Detection",
        .autoCompatDesc: "Auto-apply flags like -dx11 for Unreal Engine 5 games",
        .debugHUDTitle: "Debug Telemetry HUD",
        .debugHUDDesc: "Floating corner popup (Temp, CPU, RAM) + Metal FPS HUD",
        .alwaysMetalHUDTitle: "Always Show Apple Metal FPS HUD",
        .alwaysMetalHUDDesc: "Draws real-time FPS & frame time on game window",
        .hudCornerTitle: "Debug HUD Corner",
        .installRedist: "Install _CommonRedist",
        .stopWine: "Stop Wine",
        .close: "Close",
        .saveSettings: "Save Settings",
        .backendDXMTDesc: "Recommended — translates DirectX 10/11 directly to Apple Metal (best speed on Apple Silicon).",
        .backendDXVKDesc: "DirectX 9/10/11 via Vulkan + MoltenVK. Useful fallback for older games.",
        .backendD3DMetalFoundDesc: "Local Apple Game Porting Toolkit detected — supports DirectX 11 & DirectX 12.",
        .backendD3DMetalMissingDesc: "Apple D3DMetal (GPTK) not detected on this Mac. Install GPTK locally to enable DX12.",
        .backendWineD3DDesc: "Built-in Wine fallback renderer (lowest speed, compatibility testing only).",
        .promptStartSteam: "Start Steam",
        .promptStopSteam: "Stop Steam",
        .promptSettings: "Settings",
        .promptDebugHUD: "Debug HUD",
        .hudHeader: "ALLOYPLAY DEBUG",
        .hudSocTemp: "SoC TEMP",
        .hudCpuLoad: "CPU LOAD",
        .hudMemory: "MEMORY",
        .hudPipeline: "PIPELINE",
        .hudGame: "GAME",
        .hudKill: "Kill",
        .hudMetalHintOn: "Live FPS & frametime shown on game via Apple Metal HUD",
        .hudMetalHintOff: "Enable Metal HUD to draw real-time FPS on game window",
        .hudIdle: "Idle",
        .hudRunning: "Running",
        .cornerTopRight: "Top Right",
        .cornerTopLeft: "Top Left",
        .cornerBottomRight: "Bottom Right",
        .cornerBottomLeft: "Bottom Left",
        .bannerSteamInstalled: "Steam installed cleanly. Ready to start Gaming Mode.",
        .bannerSteamInstallFailed: "Steam install failed",
        .bannerSteamStopped: "Stopped Steam and all Wine processes.",
        .bannerRedistChecking: "Checking & installing DirectX / VC++ redistributables...",
        .bannerRedistUpToDate: "DirectX & VC++ redistributables are already up to date.",
        .bannerRedistInstalled: "Installed redistributables",
        .bannerNoActiveGame: "No active Windows game process found.",
        .bannerForceStopped: "Force-stopped",
        .bannerStoppingSteam: "Stopping Steam & Wine processes...",
        .updateAvailable: "Update",
        .steamDesktopTitle: "Steam",
        .steamSubtitleDesktop: "Windows Steam Client · Lightweight Desktop",
        .steamModeTitle: "Steam Mode",
        .steamModeDesktop: "Desktop (Light)",
        .steamModeBigPicture: "Big Picture",
        .steamModeDesktopDesc: "Lightweight desktop Steam (UI capped at 30 FPS via dxmt.conf, no Big Picture overhead).",
        .steamModeBigPictureDesc: "Fullscreen controller UI (-gamepadui). Uses more background GPU while playing.",
        .steamDesktopPill: "Desktop",
        .steamBigPicturePill: "Big Picture",
        .metalFXTitle: "Apple MetalFX Upscaling (DXMT)",
        .metalFXOff: "Off",
        .metalFXQuality: "Quality (1.5×)",
        .metalFXPerformance: "Perf (2.0×)",
        .metalFXDesc: "Lower in-game resolution (1080p→1.33×, 900p→1.5×, 720p→2.0×) to boost FPS. Leaving native 1440p with MetalFX ON supersamples to 4K/5K.",
        .metalFXBadge: "MetalFX",
        .wineEngineTitle: "Wine Engine",
        .wineEngineMSync: "MSync (Wiage 11.13)",
        .wineEngineStandard: "Standard (Wine 11.22)",
        .wineEngineMSyncDesc: "Recommended — real Mach-semaphore MSync + DXMT v0.81 (higher CPU-bound FPS, CrossOver 26.2 Rosetta patches).",
        .wineEngineStandardDesc: "Fallback — wine-11.22-patched with bundled DXMT v0.80 (no MSync).",
        .msyncPill: "MSync"
    ]

    private static let zhHans: [Key: String] = [
        .preparingRuntime: "正在从 CDN 准备游戏模式运行环境",
        .setupInterrupted: "运行环境初始化中断",
        .retryCDNFetch: "重试 CDN 下载",
        .noGamepad: "未连接手柄",
        .debugHUDOn: "调试悬浮窗",
        .debugHUDOff: "调试窗已关",
        .gameSettings: "游戏设置",
        .gameSettingsSubtitle: "全局设置，应用于 Steam 及所有 Windows 游戏",
        .steamGamingMode: "Steam 游戏模式",
        .steamSubtitleInstalled: "Windows 版 Steam 客户端 · 大屏幕模式 (-gamepadui)",
        .steamSubtitleNotInstalled: "首次启动将自动从 Valve CDN 下载安装 Steam",
        .startSteam: "启动 Steam",
        .stopSteam: "停止 Steam",
        .running: "运行中",
        .autoCompatOn: "自动兼容已开",
        .autoCompatOff: "自动兼容已关",
        .metalFPSHUDOn: "Metal 帧率 HUD",
        .fpsCapBadge: "限帧",
        .graphicsBackend: "图形后端",
        .fpsCapTitle: "全局帧率上限（控温）",
        .fpsUnlimited: "不限",
        .appearanceTitle: "外观主题",
        .themeDark: "深色",
        .themeLight: "浅色",
        .themeSystem: "跟随系统",
        .languageTitle: "界面语言",
        .autoCompatTitle: "自动兼容检测",
        .autoCompatDesc: "自动为虚幻 5 等游戏添加 -dx11 等启动参数",
        .debugHUDTitle: "调试监控悬浮窗",
        .debugHUDDesc: "屏幕角落显示芯片温度、CPU、内存并开启 Metal FPS HUD",
        .alwaysMetalHUDTitle: "始终显示 Apple Metal FPS HUD",
        .alwaysMetalHUDDesc: "在游戏画面上直接显示实时帧率与帧时间",
        .hudCornerTitle: "悬浮窗位置",
        .installRedist: "安装运行库",
        .stopWine: "停止 Wine",
        .close: "关闭",
        .saveSettings: "保存设置",
        .backendDXMTDesc: "推荐 — 将 DirectX 10/11 直接转为 Apple Metal，Apple Silicon 性能最佳。",
        .backendDXVKDesc: "通过 Vulkan + MoltenVK 运行 DirectX 9/10/11，适合老游戏备用。",
        .backendD3DMetalFoundDesc: "已检测到本地 Apple GPTK (D3DMetal)，支持 DirectX 11 与 DirectX 12。",
        .backendD3DMetalMissingDesc: "本机未检测到 Apple D3DMetal (GPTK)，需本地安装 GPTK 才能支持 DX12。",
        .backendWineD3DDesc: "Wine 内置兼容渲染器（性能最低，仅用于排障测试）。",
        .promptStartSteam: "启动 Steam",
        .promptStopSteam: "停止 Steam",
        .promptSettings: "设置",
        .promptDebugHUD: "调试窗",
        .hudHeader: "ALLOYPLAY 调试",
        .hudSocTemp: "芯片温度",
        .hudCpuLoad: "CPU 负载",
        .hudMemory: "内存占用",
        .hudPipeline: "运行管线",
        .hudGame: "当前游戏",
        .hudKill: "强退",
        .hudMetalHintOn: "实时 FPS 与帧时间由 Apple Metal HUD 显示在游戏画面中",
        .hudMetalHintOff: "开启 Metal HUD 可在游戏窗口中查看实时 FPS",
        .hudIdle: "待机",
        .hudRunning: "运行中",
        .cornerTopRight: "右上",
        .cornerTopLeft: "左上",
        .cornerBottomRight: "右下",
        .cornerBottomLeft: "左下",
        .bannerSteamInstalled: "Steam 安装完成，可立即启动游戏模式。",
        .bannerSteamInstallFailed: "Steam 安装失败",
        .bannerSteamStopped: "已停止 Steam 及所有 Wine 进程。",
        .bannerRedistChecking: "正在检查并安装 DirectX / VC++ 运行库...",
        .bannerRedistUpToDate: "DirectX 与 VC++ 运行库已是最新。",
        .bannerRedistInstalled: "已安装运行库",
        .bannerNoActiveGame: "未检测到正在运行的 Windows 游戏进程。",
        .bannerForceStopped: "已强制结束",
        .bannerStoppingSteam: "正在停止 Steam 与 Wine 进程...",
        .updateAvailable: "更新",
        .steamDesktopTitle: "Steam",
        .steamSubtitleDesktop: "Windows 版 Steam 客户端 · 轻量桌面模式",
        .steamModeTitle: "Steam 模式",
        .steamModeDesktop: "桌面模式（轻量）",
        .steamModeBigPicture: "大屏幕模式",
        .steamModeDesktopDesc: "轻量桌面版 Steam（通过 dxmt.conf 将界面限帧至 30 FPS，无大屏幕模式开销）。",
        .steamModeBigPictureDesc: "全屏手柄界面 (-gamepadui)，游戏时后台 GPU 占用更高。",
        .steamDesktopPill: "桌面轻量",
        .steamBigPicturePill: "大屏幕",
        .metalFXTitle: "Apple MetalFX 超分辨率 (DXMT)",
        .metalFXOff: "关闭",
        .metalFXQuality: "画质 (1.5×)",
        .metalFXPerformance: "性能 (2.0×)",
        .metalFXDesc: "需调低游戏内分辨率（1080p配1.33×、900p配1.5×、720p配2.0×）才能提帧；原生 2K 开启会超采样到 4K/5K 反而降帧。",
        .metalFXBadge: "MetalFX",
        .wineEngineTitle: "Wine 引擎",
        .wineEngineMSync: "MSync (Wiage 11.13)",
        .wineEngineStandard: "标准版 (Wine 11.22)",
        .wineEngineMSyncDesc: "推荐 — 启用真正 Mach 信号量 MSync + DXMT v0.81（显著提升多线程游戏帧率）。",
        .wineEngineStandardDesc: "备用 — wine-11.22-patched 内置 DXMT v0.80（无 MSync）。",
        .msyncPill: "MSync"
    ]

    private static let zhHant: [Key: String] = [
        .preparingRuntime: "正在從 CDN 準備遊戲模式執行環境",
        .setupInterrupted: "執行環境初始化中斷",
        .retryCDNFetch: "重試 CDN 下載",
        .noGamepad: "未連接手把",
        .debugHUDOn: "除錯懸浮窗",
        .debugHUDOff: "除錯窗已關",
        .gameSettings: "遊戲設定",
        .gameSettingsSubtitle: "全域設定，套用於 Steam 與所有 Windows 遊戲",
        .steamGamingMode: "Steam 遊戲模式",
        .steamSubtitleInstalled: "Windows 版 Steam 用戶端 · Big Picture (-gamepadui)",
        .steamSubtitleNotInstalled: "首次啟動將自動從 Valve CDN 下載安裝 Steam",
        .startSteam: "啟動 Steam",
        .stopSteam: "停止 Steam",
        .running: "執行中",
        .autoCompatOn: "自動相容已開",
        .autoCompatOff: "自動相容已關",
        .metalFPSHUDOn: "Metal 幀率 HUD",
        .fpsCapBadge: "限幀",
        .graphicsBackend: "圖形後端",
        .fpsCapTitle: "全域幀率上限（控溫）",
        .fpsUnlimited: "不限",
        .appearanceTitle: "外觀主題",
        .themeDark: "深色",
        .themeLight: "淺色",
        .themeSystem: "跟隨系統",
        .languageTitle: "介面語言",
        .autoCompatTitle: "自動相容偵測",
        .autoCompatDesc: "自動為 Unreal Engine 5 等遊戲套用 -dx11 參數",
        .debugHUDTitle: "除錯監控懸浮窗",
        .debugHUDDesc: "角落顯示晶片溫度、CPU、記憶體並啟用 Metal FPS HUD",
        .alwaysMetalHUDTitle: "一律顯示 Apple Metal FPS HUD",
        .alwaysMetalHUDDesc: "於遊戲畫面直接顯示即時 FPS 與影格時間",
        .hudCornerTitle: "懸浮窗角落",
        .installRedist: "安裝執行階段庫",
        .stopWine: "停止 Wine",
        .close: "關閉",
        .saveSettings: "儲存設定",
        .backendDXMTDesc: "推薦 — 將 DirectX 10/11 直接轉換為 Apple Metal，Apple Silicon 效能最佳。",
        .backendDXVKDesc: "透過 Vulkan + MoltenVK 執行 DirectX 9/10/11，適合舊遊戲備用。",
        .backendD3DMetalFoundDesc: "已偵測到本機 Apple GPTK (D3DMetal)，支援 DirectX 11 與 DirectX 12。",
        .backendD3DMetalMissingDesc: "未偵測到本機 Apple D3DMetal (GPTK)，需先安裝 GPTK 才能啟用 DX12。",
        .backendWineD3DDesc: "Wine 內建備用渲染器（效能最低，僅供測試相容性）。",
        .promptStartSteam: "啟動 Steam",
        .promptStopSteam: "停止 Steam",
        .promptSettings: "設定",
        .promptDebugHUD: "除錯窗",
        .hudHeader: "ALLOYPLAY 除錯",
        .hudSocTemp: "晶片溫度",
        .hudCpuLoad: "CPU 負載",
        .hudMemory: "記憶體",
        .hudPipeline: "圖形管線",
        .hudGame: "執行中遊戲",
        .hudKill: "強制關閉",
        .hudMetalHintOn: "即時 FPS 與影格時間由 Apple Metal HUD 顯示於遊戲畫面",
        .hudMetalHintOff: "開啟 Metal HUD 以在遊戲視窗顯示即時 FPS",
        .hudIdle: "待機",
        .hudRunning: "執行中",
        .cornerTopRight: "右上",
        .cornerTopLeft: "左上",
        .cornerBottomRight: "右下",
        .cornerBottomLeft: "左下",
        .bannerSteamInstalled: "Steam 安裝完成，可立即啟動遊戲模式。",
        .bannerSteamInstallFailed: "Steam 安裝失敗",
        .bannerSteamStopped: "已停止 Steam 與所有 Wine 處理程序。",
        .bannerRedistChecking: "正在檢查並安裝 DirectX / VC++ 執行階段庫...",
        .bannerRedistUpToDate: "DirectX 與 VC++ 執行階段庫已是最新。",
        .bannerRedistInstalled: "已安裝執行階段庫",
        .bannerNoActiveGame: "未偵測到執行中的 Windows 遊戲。",
        .bannerForceStopped: "已強制結束",
        .bannerStoppingSteam: "正在停止 Steam 與 Wine...",
        .updateAvailable: "更新",
        .steamDesktopTitle: "Steam",
        .steamSubtitleDesktop: "Windows 版 Steam 用戶端 · 輕量桌面模式",
        .steamModeTitle: "Steam 模式",
        .steamModeDesktop: "桌面模式（輕量）",
        .steamModeBigPicture: "Big Picture",
        .steamModeDesktopDesc: "輕量桌面版 Steam（透過 dxmt.conf 將介面限幀至 30 FPS，無大螢幕額外負載）。",
        .steamModeBigPictureDesc: "全螢幕手把介面 (-gamepadui)，遊玩時背景 GPU 負載較高。",
        .steamDesktopPill: "桌面輕量",
        .steamBigPicturePill: "Big Picture",
        .metalFXTitle: "Apple MetalFX 超解析度 (DXMT)",
        .metalFXOff: "關閉",
        .metalFXQuality: "畫質 (1.5×)",
        .metalFXPerformance: "效能 (2.0×)",
        .metalFXDesc: "需調低遊戲解析度（1080p配1.33×、900p配1.5×、720p配2.0×）才可提幀；原生 2K 開啟會超採樣至 4K/5K 反而降幀。",
        .metalFXBadge: "MetalFX",
        .wineEngineTitle: "Wine 引擎",
        .wineEngineMSync: "MSync (Wiage 11.13)",
        .wineEngineStandard: "標準版 (Wine 11.22)",
        .wineEngineMSyncDesc: "推薦 — 啟用真正 Mach 訊號量 MSync + DXMT v0.81（提升多執行緒遊戲效能）。",
        .wineEngineStandardDesc: "備用 — wine-11.22-patched 內建 DXMT v0.80（無 MSync）。",
        .msyncPill: "MSync"
    ]

    private static let vi: [Key: String] = [
        .preparingRuntime: "Đang tải môi trường Gaming Mode từ CDN",
        .setupInterrupted: "Thiết lập bị gián đoạn",
        .retryCDNFetch: "Thử tải lại từ CDN",
        .noGamepad: "Chưa có tay cầm",
        .debugHUDOn: "Debug HUD",
        .debugHUDOff: "Tắt Debug HUD",
        .gameSettings: "Cài đặt game",
        .gameSettingsSubtitle: "Áp dụng chung cho Steam và toàn bộ game Windows",
        .steamGamingMode: "Steam Gaming Mode",
        .steamSubtitleInstalled: "Steam Client bản Windows · Big Picture (-gamepadui)",
        .steamSubtitleNotInstalled: "Tự động tải Steam từ Valve CDN ở lần mở đầu tiên",
        .startSteam: "Mở Steam",
        .stopSteam: "Dừng Steam",
        .running: "Đang chạy",
        .autoCompatOn: "Auto-Compat BẬT",
        .autoCompatOff: "Auto-Compat TẮT",
        .metalFPSHUDOn: "Metal FPS HUD",
        .fpsCapBadge: "Giới hạn",
        .graphicsBackend: "Lớp đồ họa (Backend)",
        .fpsCapTitle: "Giới hạn FPS chung (Giữ mát máy)",
        .fpsUnlimited: "Không giới hạn",
        .appearanceTitle: "Giao diện",
        .themeDark: "Tối",
        .themeLight: "Sáng",
        .themeSystem: "Hệ thống",
        .languageTitle: "Ngôn ngữ",
        .autoCompatTitle: "Tự nhận diện tương thích",
        .autoCompatDesc: "Tự gắn cờ như -dx11 cho game Unreal Engine 5",
        .debugHUDTitle: "Popup thông số Debug HUD",
        .debugHUDDesc: "Hiện nhiệt độ chip, CPU, RAM ở góc + bật Metal FPS HUD",
        .alwaysMetalHUDTitle: "Luôn bật Apple Metal FPS HUD",
        .alwaysMetalHUDDesc: "Hiển thị trực tiếp FPS và frametime lên cửa sổ game",
        .hudCornerTitle: "Vị trí popup HUD",
        .installRedist: "Cài _CommonRedist",
        .stopWine: "Tắt Wine",
        .close: "Đóng",
        .saveSettings: "Lưu cài đặt",
        .backendDXMTDesc: "Khuyên dùng — dịch DirectX 10/11 thẳng sang Apple Metal (hiệu năng cao nhất trên Apple Silicon).",
        .backendDXVKDesc: "DirectX 9/10/11 qua Vulkan + MoltenVK. Dự phòng cho game đời cũ.",
        .backendD3DMetalFoundDesc: "Đã tìm thấy Apple GPTK cục bộ — hỗ trợ DirectX 11 và DirectX 12.",
        .backendD3DMetalMissingDesc: "Chưa có Apple D3DMetal (GPTK) trên máy. Cài cục bộ để bật DX12.",
        .backendWineD3DDesc: "Trình dựng mặc định của Wine (chậm nhất, chỉ dùng để kiểm tra lỗi).",
        .promptStartSteam: "Mở Steam",
        .promptStopSteam: "Dừng Steam",
        .promptSettings: "Cài đặt",
        .promptDebugHUD: "Bật/tắt HUD",
        .hudHeader: "ALLOYPLAY DEBUG",
        .hudSocTemp: "NHIỆT ĐỘ",
        .hudCpuLoad: "TẢI CPU",
        .hudMemory: "BỘ NHỚ",
        .hudPipeline: "HỆ THỐNG",
        .hudGame: "GAME",
        .hudKill: "Tắt",
        .hudMetalHintOn: "FPS & frametime hiển thị trực tiếp trên game qua Metal HUD",
        .hudMetalHintOff: "Bật Metal HUD để hiển thị FPS trực tiếp trên cửa sổ game",
        .hudIdle: "Nghỉ",
        .hudRunning: "Đang chạy",
        .cornerTopRight: "Trên phải",
        .cornerTopLeft: "Trên trái",
        .cornerBottomRight: "Dưới phải",
        .cornerBottomLeft: "Dưới trái",
        .bannerSteamInstalled: "Đã cài xong Steam. Sẵn sàng mở Gaming Mode.",
        .bannerSteamInstallFailed: "Cài Steam thất bại",
        .bannerSteamStopped: "Đã dừng Steam và toàn bộ tiến trình Wine.",
        .bannerRedistChecking: "Đang kiểm tra & cài gói DirectX / VC++...",
        .bannerRedistUpToDate: "Gói DirectX & VC++ đã đầy đủ.",
        .bannerRedistInstalled: "Đã cài gói hỗ trợ",
        .bannerNoActiveGame: "Không có game Windows nào đang chạy.",
        .bannerForceStopped: "Đã tắt nhanh",
        .bannerStoppingSteam: "Đang dừng Steam & Wine...",
        .updateAvailable: "Cập nhật",
        .steamDesktopTitle: "Steam",
        .steamSubtitleDesktop: "Steam Client bản Windows · Desktop nhẹ",
        .steamModeTitle: "Chế độ Steam",
        .steamModeDesktop: "Desktop (Nhẹ)",
        .steamModeBigPicture: "Big Picture",
        .steamModeDesktopDesc: "Steam Desktop gọn nhẹ (tự giới hạn UI Steam ở 30 FPS qua dxmt.conf, không chạy Big Picture nặng nền).",
        .steamModeBigPictureDesc: "Giao diện tay cầm toàn màn hình (-gamepadui), tốn thêm GPU nền khi chơi.",
        .steamDesktopPill: "Desktop nhẹ",
        .steamBigPicturePill: "Big Picture",
        .metalFXTitle: "Nâng độ phân giải Apple MetalFX (DXMT)",
        .metalFXOff: "Tắt",
        .metalFXQuality: "Chất lượng (1.5×)",
        .metalFXPerformance: "Hiệu năng (2.0×)",
        .metalFXDesc: "Hạ độ phân giải trong game (1080p→1.33×, 900p→1.5×, 720p→2.0×) để tăng FPS. Để nguyên 1440p sẽ bị nâng lên 4K/5K làm giảm FPS.",
        .metalFXBadge: "MetalFX",
        .wineEngineTitle: "Engine Wine",
        .wineEngineMSync: "MSync (Wiage 11.13)",
        .wineEngineStandard: "Chuẩn (Wine 11.22)",
        .wineEngineMSyncDesc: "Khuyên dùng — chạy MSync Mach semaphore thật + DXMT v0.81 (tăng FPS các game 3D đa luồng).",
        .wineEngineStandardDesc: "Dự phòng — wine-11.22-patched kèm DXMT v0.80 (không có MSync).",
        .msyncPill: "MSync"
    ]

    private static let es: [Key: String] = [
        .preparingRuntime: "Preparando entorno Gaming Mode desde CDN",
        .setupInterrupted: "Configuración interrumpida",
        .retryCDNFetch: "Reintentar descarga CDN",
        .noGamepad: "Sin mando",
        .debugHUDOn: "HUD Depuración",
        .debugHUDOff: "HUD Desactivado",
        .gameSettings: "Ajustes de juegos",
        .gameSettingsSubtitle: "Configuración global para Steam y todos los juegos",
        .steamGamingMode: "Steam Gaming Mode",
        .steamSubtitleInstalled: "Cliente Steam para Windows · Big Picture (-gamepadui)",
        .steamSubtitleNotInstalled: "Descarga Steam automáticamente desde el CDN de Valve",
        .startSteam: "Iniciar Steam",
        .stopSteam: "Detener Steam",
        .running: "En ejecución",
        .autoCompatOn: "Auto-Compat ACT.",
        .autoCompatOff: "Auto-Compat DES.",
        .metalFPSHUDOn: "HUD FPS Metal",
        .fpsCapBadge: "Límite",
        .graphicsBackend: "Motor gráfico",
        .fpsCapTitle: "Límite global de FPS (Temperatura)",
        .fpsUnlimited: "Sin límite",
        .appearanceTitle: "Apariencia",
        .themeDark: "Oscuro",
        .themeLight: "Claro",
        .themeSystem: "Sistema",
        .languageTitle: "Idioma",
        .autoCompatTitle: "Detección Auto-Compat",
        .autoCompatDesc: "Aplica opciones como -dx11 automáticamente para juegos UE5",
        .debugHUDTitle: "HUD de telemetría (Debug)",
        .debugHUDDesc: "Ventana flotante (Temp, CPU, RAM) + HUD FPS de Metal",
        .alwaysMetalHUDTitle: "Mostrar siempre Apple Metal FPS HUD",
        .alwaysMetalHUDDesc: "Muestra FPS y frametime en vivo sobre el juego",
        .hudCornerTitle: "Esquina del HUD",
        .installRedist: "Instalar _CommonRedist",
        .stopWine: "Detener Wine",
        .close: "Cerrar",
        .saveSettings: "Guardar",
        .backendDXMTDesc: "Recomendado — traduce DirectX 10/11 directo a Apple Metal (mejor rendimiento en Apple Silicon).",
        .backendDXVKDesc: "DirectX 9/10/11 vía Vulkan + MoltenVK. Alternativa para títulos antiguos.",
        .backendD3DMetalFoundDesc: "Apple GPTK detectado localmente — compatible con DirectX 11 y DirectX 12.",
        .backendD3DMetalMissingDesc: "Apple D3DMetal (GPTK) no está instalado en este Mac. Instálalo para DX12.",
        .backendWineD3DDesc: "Renderizador alternativo integrado de Wine (menor rendimiento).",
        .promptStartSteam: "Iniciar Steam",
        .promptStopSteam: "Detener Steam",
        .promptSettings: "Ajustes",
        .promptDebugHUD: "HUD Debug",
        .hudHeader: "ALLOYPLAY DEBUG",
        .hudSocTemp: "TEMP SoC",
        .hudCpuLoad: "USO CPU",
        .hudMemory: "MEMORIA",
        .hudPipeline: "PIPELINE",
        .hudGame: "JUEGO",
        .hudKill: "Cerrar",
        .hudMetalHintOn: "FPS y frametime en vivo sobre el juego con Apple Metal HUD",
        .hudMetalHintOff: "Activa Metal HUD para ver FPS en tiempo real en el juego",
        .hudIdle: "Inactivo",
        .hudRunning: "Activo",
        .cornerTopRight: "Sup. Der.",
        .cornerTopLeft: "Sup. Izq.",
        .cornerBottomRight: "Inf. Der.",
        .cornerBottomLeft: "Inf. Izq.",
        .bannerSteamInstalled: "Steam instalado correctamente. Listo para Gaming Mode.",
        .bannerSteamInstallFailed: "Error al instalar Steam",
        .bannerSteamStopped: "Steam y todos los procesos de Wine detenidos.",
        .bannerRedistChecking: "Comprobando e instalando DirectX / VC++...",
        .bannerRedistUpToDate: "DirectX y VC++ ya están actualizados.",
        .bannerRedistInstalled: "Paquetes instalados",
        .bannerNoActiveGame: "No se encontraron juegos de Windows activos.",
        .bannerForceStopped: "Detenido",
        .bannerStoppingSteam: "Deteniendo Steam y Wine...",
        .updateAvailable: "Actualizar",
        .steamDesktopTitle: "Steam",
        .steamSubtitleDesktop: "Cliente Steam para Windows · Escritorio ligero",
        .steamModeTitle: "Modo de Steam",
        .steamModeDesktop: "Escritorio (Ligero)",
        .steamModeBigPicture: "Big Picture",
        .steamModeDesktopDesc: "Steam de escritorio ligero (UI limitada a 30 FPS con dxmt.conf, sin sobrecarga de Big Picture).",
        .steamModeBigPictureDesc: "Interfaz de mando a pantalla completa (-gamepadui). Usa más GPU en segundo plano.",
        .steamDesktopPill: "Escritorio",
        .steamBigPicturePill: "Big Picture",
        .metalFXTitle: "Escalado Apple MetalFX (DXMT)",
        .metalFXOff: "Desactivado",
        .metalFXQuality: "Calidad (1.5×)",
        .metalFXPerformance: "Rend. (2.0×)",
        .metalFXDesc: "Baja la resolución del juego (1080p→1.33×, 900p→1.5×, 720p→2.0×) para ganar FPS. Dejar 1440p nativo con MetalFX activo escala a 4K/5K.",
        .metalFXBadge: "MetalFX",
        .wineEngineTitle: "Motor Wine",
        .wineEngineMSync: "MSync (Wiage 11.13)",
        .wineEngineStandard: "Estándar (Wine 11.22)",
        .wineEngineMSyncDesc: "Recomendado — MSync real con semáforos Mach + DXMT v0.81 (más FPS en juegos multihilo).",
        .wineEngineStandardDesc: "Alternativo — wine-11.22-patched con DXMT v0.80 integrado (sin MSync).",
        .msyncPill: "MSync"
    ]
}
