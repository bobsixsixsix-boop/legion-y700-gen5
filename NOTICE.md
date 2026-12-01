# NOTICE

[English](#english)

y700：联想拯救者 Y700 第五代（TB323FU）上的 Linux 个人调校、内核补丁与直刷镜像工具链。
版权归 2026 bobsixsixsix-boop 以及下文和各文件中列出的其他权利人所有。

非官方项目，与联想、高通、OPPO、vivo、Apple 及其他任何厂商都没有关系，也没有得到它们的认可或赞助。它们的名称只用来指明设备和与之配合的软件，均为各自所有者的商标。本仓库是上游 [tb323fu-linux](https://github.com/joonhoekim/tb323fu-linux) 的下游补充，不是上游项目，也不是它的官方构建；`tb323fu-linux` 和 `tb323fu-*` 是上游的名字。

## 许可证

文件里自带的 SPDX 头优先；没有 SPDX 头的文件按 [REUSE.toml](REUSE.toml) 确定。许可证全文在 `LICENSES/` 目录。

| 范围 | 许可证 | 权利人 |
|---|---|---|
| 下面没有单独列出的文件（脚本、程序、配置等） | GPL-3.0-or-later | bobsixsixsix-boop |
| 文档正文（`*.md`） | CC-BY-SA-4.0 | bobsixsixsix-boop；`y700-recovery/notes/recovery.md` 是上游文档的副本，权利人为 Joonhoe Kim and contributors（改动：开头加了说明，相对链接改为指向上游仓库） |
| 整机直刷镜像与一键刷机工具链（`image/` 下的脚本与测试，文件头自带 SPDX） | MIT | bobsixsixsix-boop |
| `linux/kernel-*/` 下的内核补丁（`*.patch`） | GPL-2.0-only | 各补丁 `From:` / `Signed-off-by:` 中的作者，见 [PATCHES.md](PATCHES.md) |
| 其他目录里针对内核的补丁：`linux/wifi/ath12k-wcn7860-mlo-param.patch` | GPL-2.0-only | bobsixsixsix-boop |
| 内嵌了 Linux 内核源码片段（用作定位锚点）的脚本：`linux/carplay/aptest/txdbg-patch.py`、`linux/carplay/aptest/noenc-patch.py` | GPL-2.0-only | bobsixsixsix-boop；Linux 内核的贡献者 |
| tb323fu-linux 文件的原样副本：`y700-recovery/tools/boot-repack-kernel.py`、`y700-recovery/tools/build-boot.sh`、`linux/usbport/tb323fu-usb-port.upstream-0.4.2` | MIT | Joonhoe Kim and contributors |
| 改写自 tb323fu-linux 的文件：`linux/usbport/y700-usb-port`、`linux/usbport/70-tb323fu-usb-port.rules`、`switcher/device/switch-to-linux.sh`、`linux/power/keyhold.c`、`linux/power/keyhold-event-driven.patch`、`linux/power/keyhold-model-test.py`、`linux/power/tb323fu-dsp-no-cdsp.conf`、`linux/kernel-initramfs/init`（上游 kernel-t54 的 initramfs init 加开机磁盘检查） | MIT | Joonhoe Kim and contributors；bobsixsixsix-boop |
| 针对上游 helper 的补丁：`linux/power/helperd-slow-poll.patch` | GPL-3.0-or-later（与上游 helper 相同） | Joonhoe Kim and contributors；bobsixsixsix-boop |
| libcamera 补丁：`linux/camera/patches/*.patch` | LGPL-2.1-or-later（与 libcamera 相同） | 0001–0004 的作者 Osilvfe、mzak（取自 mzakamin-hub/iceland-mainline `990a0597`，见各补丁的 `Author:`）；libcamera 的贡献者（上下文行）；bobsixsixsix-boop（0005 和移植改动） |
| `linux/carplay/livi/`（LIVI 的集成脚本和 `y700-gst-colorimetry.c`） | GPL-3.0-or-later | bobsixsixsix-boop |
| 多任务卡片：`linux/gesture/taskswitcher/y700-taskswitcher.patch`、`ui/`、`metadata.json` | GPL-2.0-or-later（与 Plasma Mobile 的任务切换器相同） | Devin Lin 及 Plasma Mobile 的贡献者；bobsixsixsix-boop |
| 转屏特效：`linux/display/screentransform/`（基于 KWin 6.6 内置 `screentransform` 改写） | GPL-2.0-or-later | Aleix Pol Gonzalez（KDE KWin）；bobsixsixsix-boop |
| 自有 KWin C++ 特效插件：`linux/stage/kwin-corners/`、`linux/gesture/longpress/`、`linux/osk/kwin-gate/` | GPL-2.0-or-later | bobsixsixsix-boop |
| 台前调度和分屏 KWin 脚本：`linux/stage/y700-stage/`、`linux/split/y700-split/` | MIT | bobsixsixsix-boop |
| Wayland 协议描述：`linux/controlpanel/y700-control-center/protocol/blur.xml`、`fake-input.xml`，`linux/gesture/tests/ftouch/fake-input.xml` | LGPL-2.1-or-later（文件头） | Martin Gräßlin、Marco Martin（KDE plasma-wayland-protocols） |
| Wayland 协议描述：`linux/display/rotsync/kde-output-device-v2.xml`、`kde-output-management-v2.xml` | MIT-CMU（文件头） | Kristian Høgsberg、Intel、Collabora、Sebastian Kügler、Méven Car、Xaver Hugl（KDE plasma-wayland-protocols） |
| `linux/power/cx-collapse/dczva-stress.c` | GPL-2.0-or-later | bobsixsixsix-boop |

对其他项目的补丁（`linux/video/wiliwili-*.patch`、`linux/video/libva-v4l2-patches/`、`linux/camera/patches/`）只包含为该项目写的改动和少量上下文行；上下文行仍属于原项目，适用原项目的许可证。

## 第三方代码与来源

- **tb323fu-linux**（Joonhoe Kim and contributors，<https://github.com/joonhoekim/tb323fu-linux>）：本仓库的基础。上面列出的副本、改写文件与 `linux/kernel-y28/base-patches/`、`linux/kernel-y29/patches/` 中的上游补丁来自上游主线及 `kernel-t52` / `kernel-t54` / `kernel-t69`（含 Joonhoe Kim、sotiomake、Qianhui Xu、li-yiyang、Yongxing Mou 的补丁）；`linux/kernel-initramfs/init` 改写自上游 `kernel-t54` tag 的 `kernel/initramfs/init`。逐个补丁的说明见 [PATCHES.md](PATCHES.md)。
- **mzakamin-hub/iceland-mainline**（<https://github.com/mzakamin-hub/iceland-mainline>）：`linux/camera/patches/` 的 0001–0004（libcamera 的反差式自动对焦，作者 Osilvfe、mzak）取自它的 `packaging/libcamera/`（提交 `990a0597`）。
- **LIVI**（GPL-3.0，<https://github.com/f-io/LIVI>）：CarPlay 与无线 Android Auto 的接收端，原样运行，不随附。集成脚本先后针对 9.4.0、10.0.0、10.3.0 和 10.5.0 编写，用到了上游提交 `b82707ad`（经 Wi‑Fi 使用 Siri 的修复）。
- **hostapd / wpa_supplicant**（<https://w1.fi/>）与 Linux 的 **ath12k** 驱动：热点调试工具参照和修补的对象。
- **KDE KWin**（Aleix Pol Gonzalez 等，GPL-2.0-or-later）：`linux/display/screentransform/` 基于 KWin 6.6 内置 `screentransform` 特效修改。
- **Plasma Mobile** 的任务切换器 mobiletaskswitcher（Devin Lin 等，GPL-2.0-or-later）：多任务卡片的基础。
- **KDE plasma-wayland-protocols**：`blur.xml`、`fake-input.xml`（LGPL-2.1-or-later）；`kde-output-device-v2.xml`、`kde-output-management-v2.xml`（MIT-CMU）。
- **研究参考**（没有复制代码）：icecream95/x1e-crash（`dczva-stress.c` 独立重写了它的触发指令序列）、justririll/x1e-sleep、TF-A 的 PSCI OS-initiated 模式文档（<https://trustedfirmware-a.readthedocs.io/en/v2.11/design_documents/psci_osi_mode.html>）、CodeLinaro 的 msm 内核（pci-msm，<https://git.codelinaro.org/clo/la/kernel/qcom>）、pciutils、systemd。

## 使用但不随附的外部项目

下面这些由脚本在设备上下载、构建或调用，本仓库不包含它们的代码或二进制，它们各自适用自己的许可证：bkerler/edl、KernelSU、LIVI、FEX 及其 x86 rootfs、Steam、Moonlight、wiliwili、libva-v4l2、libcamera、e2fsprogs（`e2fsck-static`）、fcitx5、Plasma Mobile、Tailscale、RustDesk。

## 不随附的专有文件

固件、厂商 APK 与配置文件、ROM 包、EDL loader 镜像、原厂分区镜像、Apple MFi 认证材料都不随本仓库发布。需要的地方只给哈希和说明，请从合法渠道自行获取。

## English

y700: personal Linux tuning, kernel patches and flashable image tooling for the Lenovo Legion Y700 5th generation (TB323FU).
Copyright 2026 bobsixsixsix-boop and the other holders named below and in individual files.

Unofficial project, not affiliated with, endorsed by or sponsored by Lenovo, Qualcomm, OPPO, vivo, Apple or any other vendor. Their names are used only to identify the device and the software it works with, and are trademarks of their respective owners. This repository is a downstream companion to upstream [tb323fu-linux](https://github.com/joonhoekim/tb323fu-linux); it is not that project and not an official build of it. `tb323fu-linux` and `tb323fu-*` are upstream's names.

### Licenses

A file's own SPDX header takes precedence; files without one are covered by [REUSE.toml](REUSE.toml). Full license texts are in `LICENSES/`.

- Everything not listed below: GPL-3.0-or-later, bobsixsixsix-boop.
- Documentation prose (`*.md`): CC-BY-SA-4.0. `y700-recovery/notes/recovery.md` is a copy of an upstream document by Joonhoe Kim and contributors (changes: a note at the top; relative links now point to the upstream repository).
- Flashable image builder & flasher tooling (`image/` scripts and tests, SPDX header in each file): MIT, bobsixsixsix-boop.
- Kernel patches under `linux/kernel-*/`: GPL-2.0-only, held by the authors named in each patch (see [PATCHES.md](PATCHES.md)).
- Kernel patch elsewhere (`linux/wifi/ath12k-wcn7860-mlo-param.patch`): GPL-2.0-only.
- Scripts that embed Linux kernel source excerpts as anchors (`linux/carplay/aptest/txdbg-patch.py`, `noenc-patch.py`): GPL-2.0-only.
- Verbatim copies of tb323fu-linux files (`y700-recovery/tools/boot-repack-kernel.py`, `build-boot.sh`, `linux/usbport/tb323fu-usb-port.upstream-0.4.2`): MIT, Joonhoe Kim and contributors. Adaptations of them (`linux/usbport/y700-usb-port`, `70-tb323fu-usb-port.rules`, `switcher/device/switch-to-linux.sh`, `linux/power/keyhold.c`, `keyhold-event-driven.patch`, `keyhold-model-test.py`, `tb323fu-dsp-no-cdsp.conf`, `linux/kernel-initramfs/init` — upstream kernel-t54's initramfs init with a boot-time disk check added): MIT, with bobsixsixsix-boop.
- The patch against the upstream helper (`linux/power/helperd-slow-poll.patch`): GPL-3.0-or-later.
- libcamera patches (`linux/camera/patches/`): LGPL-2.1-or-later, as libcamera. 0001–0004 are by Osilvfe and mzak (from mzakamin-hub/iceland-mainline `990a0597`; see each patch's `Author:`), 0005 and the porting changes by bobsixsixsix-boop; the context lines belong to the libcamera contributors.
- `linux/carplay/livi/`: GPL-3.0-or-later.
- Task cards (`linux/gesture/taskswitcher/` patch, `ui/`, `metadata.json`): GPL-2.0-or-later (Devin Lin and the Plasma Mobile contributors, bobsixsixsix-boop).
- Rotation crossfade effect (`linux/display/screentransform/`): GPL-2.0-or-later (Aleix Pol Gonzalez / KDE KWin, bobsixsixsix-boop).
- Own KWin C++ effect plugins (`linux/stage/kwin-corners/`, `linux/gesture/longpress/`, `linux/osk/kwin-gate/`): GPL-2.0-or-later.
- Stage Manager and split-screen KWin scripts (`linux/stage/y700-stage/`, `linux/split/y700-split/`): MIT.
- Wayland protocol files: `blur.xml` and `fake-input.xml` are LGPL-2.1-or-later (Martin Gräßlin, Marco Martin; KDE plasma-wayland-protocols); `kde-output-device-v2.xml` and `kde-output-management-v2.xml` are MIT-CMU (Kristian Høgsberg, Intel, Collabora, Sebastian Kügler, Méven Car, Xaver Hugl; KDE plasma-wayland-protocols).
- `linux/power/cx-collapse/dczva-stress.c`: GPL-2.0-or-later.

Patches against other projects (`linux/video/wiliwili-*.patch`, `linux/video/libva-v4l2-patches/`, `linux/camera/patches/`) contain only the changes written for that project plus a few context lines; the context lines remain the original project's and fall under its license.

### Third-party code and sources

- **tb323fu-linux** (Joonhoe Kim and contributors): the base of this work. The copies, adaptations, `linux/kernel-initramfs/init` (from `kernel-t54`), and the upstream kernel patches under `linux/kernel-y28/base-patches/` and `linux/kernel-y29/patches/` come from upstream (Joonhoe Kim, sotiomake, Qianhui Xu, li-yiyang, Yongxing Mou). See [PATCHES.md](PATCHES.md) for each patch.
- **mzakamin-hub/iceland-mainline** (<https://github.com/mzakamin-hub/iceland-mainline>): patches 0001–0004 under `linux/camera/patches/` (contrast-detect autofocus for libcamera, by Osilvfe and mzak) come from its `packaging/libcamera/` at commit `990a0597`.
- **LIVI** (GPL-3.0, <https://github.com/f-io/LIVI>): the CarPlay and wireless Android Auto receiver, run unmodified and not included. The integration targeted 9.4.0, 10.0.0, 10.3.0 and now 10.5.0, and relies on upstream commit `b82707ad` (the Siri-over-Wi-Fi fix).
- **hostapd / wpa_supplicant** (<https://w1.fi/>) and the Linux **ath12k** driver: referenced and patched by the hotspot debugging tools.
- **KDE KWin** (Aleix Pol Gonzalez and contributors, GPL-2.0-or-later): `linux/display/screentransform/` adapts KWin 6.6's built-in `screentransform` effect.
- **Plasma Mobile** mobiletaskswitcher (Devin Lin and others, GPL-2.0-or-later): base of the task cards.
- **KDE plasma-wayland-protocols**: `blur.xml`, `fake-input.xml` (LGPL-2.1-or-later); `kde-output-device-v2.xml`, `kde-output-management-v2.xml` (MIT-CMU).
- **Research references** (no code copied): icecream95/x1e-crash (`dczva-stress.c` independently reimplements its instruction sequence), justririll/x1e-sleep, the TF-A PSCI OS-initiated mode documentation, the CodeLinaro msm kernel (pci-msm), pciutils, systemd.

### External projects used but not included

The scripts download, build or call the following on the device; none of their code or binaries is included here, and each comes under its own license: bkerler/edl, KernelSU, LIVI, FEX and its x86 rootfs, Steam, Moonlight, wiliwili, libva-v4l2, libcamera, e2fsprogs (`e2fsck-static`), fcitx5, Plasma Mobile, Tailscale, RustDesk.

### Proprietary files not included

Firmware, vendor APKs and configuration files, ROM packages, EDL loader images, stock partition images and Apple MFi authentication material are not distributed with this repository. Where they are needed, only hashes and instructions are given; obtain them yourself through legitimate channels.
