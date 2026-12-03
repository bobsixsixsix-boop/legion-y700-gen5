# Lenovo Legion Y700 Gen 5 (`TB323FU`) — Linux Tuning & Image Tooling

[简体中文](README.md) · **English**

Downstream personal companion repository to [tb323fu-linux](https://github.com/joonhoekim/tb323fu-linux) for running **Ubuntu 26.04 + KDE Plasma 6.6** daily alongside Android on the Lenovo Legion Y700 5th generation (Qualcomm SM8850 / `kaanapali` / `baldur`): kernel patches, tablet/desktop dual-mode UI components, power & battery tooling, flashable image builder/flasher, and working notes.

> [!WARNING]
> **Unofficial personal project.** Not affiliated with or endorsed by Lenovo, Qualcomm, OPPO, vivo, Apple or any other vendor. Flashing and partition writes can brick the device, void the warranty and destroy all data; use at your own risk. This repository **ships no kernels, disk images or other binaries**, and **includes no proprietary firmware or Apple MFi authentication material**. Read every script before running it.

## Overview

| Item | Status (as of 2026-12-04) |
|---|---|
| **Hardware** | Lenovo Legion Y700 Gen 5 (`TB323FU`, Qualcomm SM8850 / `baldur`; tested on one device only) |
| **OS Setup** | Ubuntu 26.04 + KDE Plasma 6.6 (dual-bootable with Android, on internal `baldur-root` or microSD) |
| **Upstream Base** | [joonhoekim/tb323fu-linux](https://github.com/joonhoekim/tb323fu-linux) (this repository is a downstream companion, not an official build) |
| **Daily Kernel** | `7.3.0-tb323fu-t52-y29` (`t52` + `y26/y27` fixes + `y28` native DT2W + upstream `t69` fixes + boot-time `e2fsck` initramfs) |
| **Archived History** | Retired `kernel-y1`–`y20` and legacy Android/ColorOS debloat scripts remain in earlier commit `39ac88f` |

### Highlights

- **Tablet / Desktop Dual-Mode KDE Shell**: Custom dock & status bar (background-app tray menus, app-grid long-press uninstall, HUD pill & 3×3 desktop widget), control center, gestures & task cards, Stage Manager, split screen, on-screen keyboard, custom lock screen, headless Klipper, and automatic Desktop Mode on external USB-C/DP monitors.
- **Kernel Stack & Native DT2W**: `y28`/`y29` patch stack with native Novatek TDDI LPWG Double-Tap-to-Wake (`1070–1071`) and upstream `kernel-t69` display/HPD fixes (full provenance in [PATCHES.md](PATCHES.md)).
- **Deep Power Saving & Battery Page v2**: Screen-off always-on power optimization (wakeup sources, PCIe L1.2, event-driven watchdogs, runtime CX experiments) plus a real-ledger-calibrated (`coeffs-v2.json`) per-app Battery page with unexplained-drain breakdown, `r/root` tracking, and firmware `state_of_health` readout.
- **Dual-Track Flashable Image Builder & Flasher (`image/`)**: Builds a shareable `--profile public` image (auto-scrubbed, proprietary firmware stripped) or a `--profile personal` backup natively on the tablet, paired with a cross-platform flasher (native Windows without WSL, Linux, macOS) that extracts and repacks the target device's own `boot_b` and vendor firmware locally.
- **Media, Gaming & In-Car**: VA-API video power tuning & video-matched refresh rate, FEX + Steam / HUD v2 sampler & session stats, and LIVI 10.6.0 wireless CarPlay / Android Auto integration (no MFi auth component included).

## Getting Started

1. **Install upstream first**: Get [tb323fu-linux](https://github.com/joonhoekim/tb323fu-linux) booting cleanly, or follow [image/README.md](image/README.md) to build and flash a full image.
2. **Read scripts before running**: There is **no unified installer**. Each directory's `install*.sh` hard-codes the author's setup (desktop user `user` / uid 1000, placeholder addresses, etc.), **does not check the device model**, and usually requires `root`.
3. **Browse by area below**: Directories without a `README.md` are documented in the header comments of their scripts.

---

## Module & Directory Guide

### 1. Kernel, Image & Recovery

| Path | Description | Docs |
|---|---|---|
| `linux/kernel-y29/` | **Current daily kernel**: `y28` plus upstream `kernel-t69` fixes (`0155b`, `0229`) | [NOTES.md](linux/kernel-y29/NOTES.md) · [PATCHES.md](PATCHES.md) |
| `linux/kernel-y28/` | Native Novatek TDDI LPWG Double-Tap-to-Wake (`1070–1071`) and `y26/y27` base patches | [NOTES.md](linux/kernel-y28/NOTES.md) |
| `linux/kernel-initramfs/` | Built-in initramfs `init` (adapted from upstream `t54` with boot-time `e2fsck`) | — |
| `image/` | Dual-track image builder, scrub audit (`scrub-audit.py`), and cross-platform one-click flasher | [image/README.md](image/README.md) |
| `switcher/` | Android ↔ Linux switching (Android app, on-device scripts, `y700-to-android`) | — |
| `y700-recovery/` | EDL flashing & unbricking (`sahara_min.py`, `edl.sh`, upstream boot-repack copies; no loader) | [README.md](y700-recovery/README.md) · [Upstream copy](y700-recovery/notes/recovery.md) |
| `stock-zui/` | Read-only stock ZUI research and Dolby KernelSU module `ksu-y700-dax` (no vendor files) | [stock-zui/README.md](stock-zui/README.md) |

### 2. Tablet / Desktop Shell & Interaction

| Path | Description | Docs |
|---|---|---|
| `linux/dock/` | Dock & status bar `y700-shellbar` (notifications, background tray menus, app-grid uninstall, HUD widgets, test bed) | [linux/dock/README.md](linux/dock/README.md) |
| `linux/controlpanel/` | Qt/QML control center `y700-control-center` (profiles, refresh rate, Stage Manager, split screen, DT2W, etc.) & auto-rotation | — |
| `linux/desktopmode/` | Tablet/Desktop dual-mode daemon `y700-desktopmode` (auto-switches on external USB-C/DP monitor) | [linux/desktopmode/README.md](linux/desktopmode/README.md) |
| `linux/stage/` | Stage Manager KWin script `y700-stage`, rounded-corner effect `kwin-corners/`, and mockups | [linux/stage/README.md](linux/stage/README.md) |
| `linux/split/` | Split-screen KWin script `y700-split` (edge drag, control center, task-card menu, dock lift-out) | [linux/split/README.md](linux/split/README.md) |
| `linux/gesture/` | Bottom-edge swipe home, task cards, two-finger long-press right click & drag-to-dock (`longpress/`) | [longpress/README.md](linux/gesture/longpress/README.md) |
| `linux/osk/` | Qt6/QML on-screen keyboard `y700-osk` (fcitx5 add-on, KWin input gate, optional voice, pinyin table) | — |
| `linux/lockscreen/` | Custom KDE lock screen (`LockScreenUi.qml`) and sync helper | — |
| `linux/clipboard/` | Headless Klipper daemon `y700-klipper` (hosts `libklipper.so.6` without a Plasma panel) | — |

### 3. Display, Media & Gaming

| Path | Description | Docs |
|---|---|---|
| `linux/display/` | Auto-brightness (Rust), video-matched refresh rate, `dt2w/`, `rotsync/`, `screentransform/`, `wallpaper-fix/` (Plasma 6.6 Bug #527150 workaround), ICC profiles, Chrome helpers | [rotsync](linux/display/rotsync/README.md) · [screentransform](linux/display/screentransform/README.md) · [wallpaper-fix](linux/display/wallpaper-fix/README.md) |
| `linux/video/` | VA-API / Chrome / wiliwili video power tuning, `yuv709` shim, and patches | [VIDEO-POWER-MEMO.md](linux/video/VIDEO-POWER-MEMO.md) |
| `linux/audio/` | Speaker guard `y700-speaker-guard` (Rust), tuning-chain interface (no vendor params), pop & suspend notes | [README.md](linux/audio/README.md) · [POPS.md](linux/audio/POPS.md) · [SUSPEND.md](linux/audio/SUSPEND.md) |
| `linux/camera/` | libcamera 0.7.0 rear-camera autofocus & lens-power patches, build scripts, and power A/B | [linux/camera/README.md](linux/camera/README.md) |
| `linux/games/` | FEX x86 Steam rootfs mounts, `steam-arm64/` helpers, HUD v2 sampler & game session stats | — |
| `linux/gpu/` | Chrome `y700-no-waitboost` preload shim, drirc, and reproducers | — |
| `linux/streaming/` | Moonlight 120 fps streaming tuning and analysis scripts | — |
| `linux/gamepad/` | Gamepad Home-key mapping and G9 screen-off lights / wake-on-button (Rust) | — |

### 4. Power, Networking & System Tools

| Path | Description | Docs |
|---|---|---|
| `linux/power/` | Screen-off power saving, emergency key chord, debloat, `flightrec/`, `cx-collapse/`, **Battery Page v2** (`battery/`) | [Power §0](linux/power/PLAN-deep-powersave.md) · [Battery Page](linux/power/BATTERY-PAGE.md) · [CX Collapse](linux/power/cx-collapse/PROTOCOL.md) |
| `linux/net/` | Event-driven watchdog `y700-kmsg-watch` (Rust), Wi‑Fi/display watchdogs, stable MAC, Tailscale & RustDesk | [KMSG-WATCH.md](linux/net/KMSG-WATCH.md) |
| `linux/wifi/` | 6 GHz preference, regulatory-domain udev rule, ath12k parameter patch, and 5 GHz notes | — |
| `linux/usbport/` | Local `y700-usb-port` (shared dual-port controller) and `y700-dp-source` (power DP monitors) | — |
| `linux/sensors/` | Sensor-hub boot-race fix | — |
| `linux/zram/` | zram swap configuration (zram-generator and sysctl) | — |
| `linux/owner-devices/` | Magic Mouse 2 / Magic Keyboard udev rules and module options | — |
| `linux/daily/` | Everyday configs (input method, media player, refresh rate & power, etc.) | — |
| `linux/devaccess/`, `linux/usbstick/` | USB gadget SSH config and one-shot USB-stick SSH enabler (substitute your own public key) | — |
| `tools/` | On-tablet health check `y700-checklist.py` + self-test, power and frame-time measurement tools | — |

### 5. In-Car

| Path | Description | Docs |
|---|---|---|
| `linux/carplay/` | LIVI (up to 10.6.0) wireless CarPlay / Android Auto integration and `aptest/` offline hotspot tools (no MFi auth component) | [linux/carplay/README.md](linux/carplay/README.md) |

---

## Scope & Caveats

- **Working-note style**: Subdirectory documentation is mostly in Chinese; references to "a section of the main README", `runs/` logs, or working-tree commit hashes point to unpublished development logs and raw data. First-person voice usually reflects the AI assistant writing the note; "the author" is the project maintainer.
- **AI participation**: Most code and documentation was written by AI coding assistants under the author's direction and tested on real hardware; the author decides what is kept. Review everything before use.
- **Single-device testing**: Verified only on the author's TB323FU (recovery tools verified only on ROW `18.0.12.187`). Most of the author's own kernel patches have not been submitted upstream.

<details>
<summary><strong>Expand: What is intentionally not included</strong></summary>

- **Development log & working git history**: Each public release is exported as one scrubbed commit without personal environment history. Retired `kernel-y1`–`y20` directories and legacy Android debloat scripts remain in earlier commit `39ac88f`.
- **Raw measurement data**: Raw `runs/` and flight-recorder logs contain usage times, window titles and firmware logs; only summaries are published. The Battery page tests include only 3 minimal fixture files and auto-skip the rest.
- **Personal proxy configuration & scripts**: Scripts tied to personal endpoints/subscriptions are excluded, and the corresponding tile is removed from the public Control Center.
- **Car TPMS & OBD tools**: Still in development, not published yet.
- **CarPlay / MFi authentication components & material**: Apple MFi material must not be published or redistributed; deploy with a legitimately obtained MFi coprocessor.
- **Proprietary files & derivatives**: Firmware, vendor APKs/configs, ROM packages, EDL loaders, stock partition images and Dolby-derived speaker tuning configs are omitted (see [linux/audio/README.md](linux/audio/README.md)).
- **Personal upstream watch jobs**: `tools/upstream-check.py`, `upstream-discover.py` and scheduled scripts are workstation-specific and excluded.
- **Device-unique identifiers & keys**: Serials, HWIDs, unlock data, MAC/BT addresses, Wi‑Fi credentials, real IPs/hostnames and signing keys are replaced with placeholders (`100.64.0.x`, `02:00:00:00:00:xx`, `example-tailnet.ts.net`, `user`).
- **Binaries**: Kernel Images, disk images, kernel modules, APKs and archives are never committed.

</details>

<details>
<summary><strong>Expand: Full disclaimer & trademark notice</strong></summary>

- Unofficial personal project; not affiliated with, endorsed by or sponsored by Lenovo, Qualcomm, OPPO, vivo, Apple or any other vendor.
- Lenovo, Legion, Qualcomm, Snapdragon, OPPO, ColorOS, vivo, OriginOS, Jovi, Apple, iPhone, CarPlay, Google, Android, Android Auto, Chrome, Dolby, Steam, Ubuntu, KDE, Plasma, Tailscale and others are trademarks of their respective owners, used only to identify hardware, software and design references. `TB323FU` is Lenovo's model number.
- Visuals and motion for the control center, dock, on-screen keyboard and task cards take vivo OriginOS 6 as a design reference; some parameters were measured and the rest tuned by hand. No vivo code, layouts, images or audio are included.
- **Flashing, EDL writes and partition changes can brick the device, void the warranty and destroy all data.** Partition names, sector numbers and hashes apply only to the author's device and firmware; verify everything yourself at your own risk.
- Provided as is, without warranty or support promise (see [SUPPORT.md](SUPPORT.md)).

</details>

## Licensing, Contributing & Acknowledgements

A file's own SPDX header takes precedence; files without one are governed by [REUSE.toml](REUSE.toml). Full license texts are in `LICENSES/`:

| Scope | License |
|---|---|
| Default (scripts, programs, configs) and upstream helper patch | `GPL-3.0-or-later` |
| Documentation prose (`*.md`) | `CC-BY-SA-4.0` |
| Image builder & flasher (`image/`), `tb323fu-linux` copies/adaptations (incl. `kernel-initramfs/init`), Stage Manager & split-screen scripts | `MIT` |
| Kernel patches (`linux/kernel-*/` and `ath12k` patch) | `GPL-2.0-only` |
| KWin C++ effects (`kwin-corners`, `longpress`, `kwin-gate`, `screentransform`) & task cards | `GPL-2.0-or-later` |
| Other third-party derived code & Wayland protocol XMLs | Original project's license; see [NOTICE.md](NOTICE.md) |

- **Patch provenance & credits**: [PATCHES.md](PATCHES.md) · [NOTICE.md](NOTICE.md)
- **Contributing, support & security**: [CONTRIBUTING.md](CONTRIBUTING.md) (DCO sign-off required) · [SUPPORT.md](SUPPORT.md) · [SECURITY.md](SECURITY.md)

Thanks to upstream [tb323fu-linux](https://github.com/joonhoekim/tb323fu-linux) (Joonhoe Kim and contributors sotiomake, Qianhui Xu, li-yiyang, Yongxing Mou, and others), plus ArmadaOS, Kettle, code002-2, Radxa's libva-v4l2, h0cheung, Shenghan Gao, mzakamin-hub/iceland-mainline (Osilvfe, mzak), justririll, icecream95, LIVI, KDE KWin, Plasma Mobile and their authors.
