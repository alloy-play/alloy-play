<p align="center">
  <img src="../Assets/AlloyPlayLogo.png" alt="AlloyPlay Logo" width="112" />
</p>

<h1 align="center">AlloyPlay</h1>

<p align="center">
  <strong>Orquestador nativo de Modo Juego estilo SteamOS para macOS en Apple Silicon</strong> — inspirado en SteamOS Gaming Mode y DroidDeck, con interfaz nativa <strong>Apple Liquid Glass</strong>.
</p>

<p align="center">
  <a href="https://github.com/alloy-play/alloy-play/releases/latest/download/AlloyPlay-arm64.dmg"><strong>Descargar último DMG (Apple Silicon)</strong></a> ·
  <a href="https://github.com/alloy-play/alloy-play/releases">Todas las versiones</a> ·
  <a href="../LICENSE">Licencia GPL-3.0</a>
</p>

<p align="center">
  <a href="../README.md">English</a> ·
  <a href="README.zh-CN.md">简体中文</a> ·
  <a href="README.zh-TW.md">繁體中文</a> ·
  <a href="README.vi.md">Tiếng Việt</a> ·
  <strong>Español</strong>
</p>

<p align="center">
  <img src="../Assets/screenshots/alloyplay-debug-hud.png" alt="AlloyPlay Modo Juego con HUD de telemetría en vivo en Apple Silicon" width="880" />
</p>

En lugar de ser un simple lanzador superficial, **AlloyPlay** orquesta el **cliente real de Steam para Windows** (`-gamepadui`) y juegos de PC Windows en Macs con Apple Silicon mediante un flujo automático sin scripts manuales:

```text
Juego de Windows / Cliente Steam (.exe)
  └─▶ Rosetta 2 (traducción x86_64 ──▶ ARM64)
        └─▶ Wine WoW64 (darwin-patched-11.22, MSync)
              └─▶ DXMT (D3D10/11 ──▶ Metal)  [Predeterminado · Límite global FPS]
                  ├─ DXVK + MoltenVK (D3D9/10/11 ──▶ Vulkan ──▶ Metal)
                  ├─ Apple D3DMetal (GPTK externo, D3D11/12 ──▶ Metal)
                  └─ WineD3D (alternativa integrada)
                    └─▶ Apple Metal GPU (Apple Silicon serie M)
```

---

## Capturas de pantalla

| Modo Oscuro (Liquid Glass) | Modo Claro (Liquid Glass) |
| :---: | :---: |
| ![AlloyPlay Modo Oscuro](../Assets/screenshots/alloyplay-dark.png) | ![AlloyPlay Modo Claro](../Assets/screenshots/alloyplay-light.png) |

| HUD de telemetría en vivo para Apple Silicon (`Debug HUD ON` + Metal FPS HUD) |
| :---: |
| ![AlloyPlay Debug Telemetry HUD](../Assets/screenshots/alloyplay-debug-hud.png) |

---

## Características principales

- **Steam Gaming Mode en un clic:** Interfaz limpia con un único botón principal **`Start Steam` / `Stop Steam`**, detección automática de `steam.exe` cada 1,5 s, insignia verde **`Running`** y cierre seguro asíncrono con `wineserver -k`.
- **Interfaz nativa Apple Liquid Glass:** Desarrollada en Swift 6 y SwiftUI con las APIs nativas de macOS 26/27 (`Glass.regular`, `GlassEffectContainer` y desenfoque esmerilado `NSVisualEffectView`), con compatibilidad fluida en macOS 14–15.
- **Modo Oscuro / Claro / Sistema y 5 idiomas:** Paleta adaptable de alto contraste y cambio instantáneo entre **English (`EN`)**, **简体中文 (`简中`)**, **繁體中文 (`繁中`)**, **Tiếng Việt (`VN`)** y **Español (`ES`)**.
- **Descarga automática desde CDN (sin scripts):** En el primer inicio descarga, verifica (SHA-256) y extrae Wine WoW64, DXMT, DXVK, MoltenVK y el instalador oficial `SteamSetup.exe` de Valve, además de comprobar nuevas versiones en GitHub Releases.
- **Límite global de FPS (Control térmico):** Limita los FPS globalmente (`Off / 30 / 60 / 120 FPS`, predeterminado `60 FPS`) mediante `DXMT_CONFIG=d3d11.preferredMaxFrameRate=...`, reduciendo la temperatura del chip Apple Silicon entre **15 y 25 °C** en juegos 3D.
- **Motor Auto-Compat:** Analiza cabeceras PE (`64-bit` / `32-bit` / `ARM64`), detecta motores (Unity, UE4/UE5, Godot, GameMaker, Source 2, NW.js), alerta sobre anti-cheat de kernel, desactiva DLLs conflictivas del overlay de Steam bajo DXMT e inyecta `-dx11` automáticamente para títulos UE5.
- **HUD de telemetría sin `sudo`:** Panel flotante `NSPanel` que nunca roba el foco, mostrando temperatura real del SoC Apple Silicon (media y pico °C vía `IOHIDEventSystemClient`), uso de CPU, memoria unificada, juego activo, cierre forzado en un clic y Apple Metal Performance HUD.
- **Control total con mando:** Compatibilidad nativa `GCController` para mandos Xbox, PlayStation DualSense, Switch Pro y MFi (`A` iniciar/detener Steam, `X` ajustes, `RB` HUD de depuración).

---

## Requisitos del sistema

| Requisito | Mínimo | Recomendado |
| :--- | :--- | :--- |
| **Mac** | Apple Silicon (M1 o superior) | Apple M2 / M3 / M4, 16–24 GB de memoria unificada |
| **macOS** | macOS 14.0 (Sonoma) | macOS 15+ (Liquid Glass nativo en macOS 26+) |
| **Rosetta 2** | Instalado (`softwareupdate --install-rosetta`) | Instalado |
| **SIP** | **Activado (predeterminado)** — no requiere desactivar SIP | Activado |

---

## Inicio rápido

### Opción A: Descargar versión precompilada (Recomendado)

1. Descarga el último instalador: **[AlloyPlay-arm64.dmg](https://github.com/alloy-play/alloy-play/releases/latest/download/AlloyPlay-arm64.dmg)**
2. Abre el DMG y arrastra **AlloyPlay.app** a **`/Applications`**.
3. **Primer inicio (macOS Gatekeeper):** Como esta compilación open-source usa firma ad-hoc (aún sin notarización de pago de Apple Developer), macOS mostrará *"Apple could not verify AlloyPlay.app..."*. Permítelo una sola vez con **cualquiera** de estos métodos:
   - **Sin Terminal (Ajustes del Sistema):** Pulsa **Done / Aceptar** (no pulses *Trasladar a la papelera*) → abre **Ajustes del Sistema → Privacidad y seguridad** → baja hasta el final → pulsa **Abrir igualmente (Open Anyway)**.
   - **Terminal (1 comando):**
     ```bash
     xattr -cr /Applications/AlloyPlay.app
     ```
4. Abre **AlloyPlay** — descargará automáticamente el entorno Wine/DXMT/MoltenVK y Steam desde los CDNs oficiales.

### Opción B: Compilar desde el código fuente

```bash
./scripts/build_local.sh --test
open ./.build/local/AlloyPlay.app
```

Empaquetar un `.dmg` / `.zip` portable localmente:

```bash
./scripts/package_release.sh 0.1.0
```

---

## Compatibilidad verificada (21 juegos exclusivos de Windows en Mac mini M4)

> **Banco de pruebas:** Mac mini **Apple M4** · **24 GB RAM** · **macOS 27.2.1** · **Wine `darwin-patched-11.22`** · **DXMT `v0.81`** + **MoltenVK `v1.4.2`** · **Límite global: 60 FPS**.  
> **Resultado:** **19 / 19 (100%)** de los títulos exclusivos de Windows de 64 bits probados en 7 motores iniciaron y renderizaron correctamente en Metal, manteniendo temperaturas medias de **59–74 °C** (`Nominal`).

| Motor | Probados | Tasa de éxito | Temp. típica M4 (60 FPS) | Títulos verificados |
| :--- | :---: | :---: | :---: | :--- |
| **Unity (64-bit, DX11)** | 6 | **6 / 6 (100%)** | `63.9 – 70.3 °C` | *Silksong, Awaria, Supermarket Simulator, Schedule I, Tactical Breach Wizards, Fears to Fathom* |
| **Unreal Engine 4 (64-bit)** | 5 | **5 / 5 (100%)** | `67.0 – 73.5 °C` | *Dispatch, Roboquest, Ghostrunner, Little Nightmares II, System Shock* |
| **Unreal Engine 5 (64-bit)** | 3 | **3 / 3 (100%)** | `73.8 °C` | *Echo Point Nova, Severed Steel, MECCHA CHAMELEON* (`-dx11` auto) |
| **Godot (64-bit, Vulkan / GL)** | 2 | **2 / 2 (100%)** | `63.1 – 65.9 °C` | *Halls of Torment: Prelude* (MoltenVK), *Backpack Battles* |
| **Source 2 (64-bit, Vulkan)** | 1 | **1 / 1 (100%)** | `72.0 °C` | *Aperture Desk Job* (`2560×1468` vía MoltenVK) |
| **GameMaker (64-bit, DX11)** | 1 | **1 / 1 (100%)** | `59.1 °C` | *HoloCure* (el más fresco, ~20% CPU) |
| **NW.js / Construct (64-bit)** | 1 | **1 / 1 (100%)** | `60.2 °C` | *Sheepy: A Short Adventure* |
| **Motores 32-bit antiguos** | 2 | **0 / 2 (Aviso)** | `66.1 °C` | *Metro: Last Light (2013)*, *Cry of Fear* (detectados como `32-bit · Caution`) |

*(Consulta la matriz completa de 21 juegos y la referencia CLI en el [README principal en inglés](../README.md#verified-windows-only-game-compatibility-matrix).)*

---

## Licencia y aviso legal

- **Licencia:** AlloyPlay es software libre publicado bajo **[GNU General Public License v3.0 (GPL-3.0)](../LICENSE)**, proporcionado *"tal cual"* (*"as is"*), sin garantías.
- **Política de binarios:** El repositorio nunca incluye binarios propietarios (ni Apple `D3DMetal`, ni `SteamSetup.exe`, ni binarios de Wine o juegos); todos los componentes se obtienen dinámicamente desde sus CDNs oficiales al iniciar.
- **Marcas registradas:** AlloyPlay es un proyecto open-source independiente y **no** está afiliado, respaldado ni patrocinado por Apple Inc., Valve Corporation ni Microsoft Corporation. Todas las marcas pertenecen a sus respectivos propietarios.
