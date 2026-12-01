# 内核补丁的来源

[English summary](#english-summary)

本文列出当前仓库 `linux/kernel-y*/` 下每个内核补丁的作者、来源，以及本项目对它做过的处理。早期的 `kernel-y1`–`kernel-y20`（含 `kernel-next`）目录已在 2026-12-01 的仓库整理中从活跃目录树退役，保留在更早的公开提交历史（`39ac88f`）中。

- 外来补丁保留原作者的 `From:` 和 `Signed-off-by:`。
- `From:` 写作 `bobsixsixsix-boop`、`y700 workspace`、`y700-kbuild` 或 `y700` 的补丁出自本项目。
- 「自有」指本项目自己写的补丁。除非另有说明，自有补丁都没有提交给上游。

当前两代活跃内核的基线：

| 内核 | 基线与构建说明 |
|---|---|
| `y28` | 基于上游 tb323fu-linux `kernel-t52`（Linux v7.3）加 `y26/y27` 精选补丁（见下表 `base-patches/`），再叠加原生 Novatek TDDI LPWG 双击亮屏补丁 `1070–1071`；内置 initramfs 使用 `linux/kernel-initramfs/init` |
| `y29`（当前日常内核） | 在 `y28` 之上增量合入上游 `joonhoekim/tb323fu-linux` `kernel-t69`（`2026-12-01`，`ae20d09a`）的全部增量修复（`0155b`、`0229`），2026-12-01 起作为日常内核 |

## linux/kernel-y28

### `base-patches/`（`y26`/`y27` 在 `t52` 之上叠加的上游与自有修复）

| 补丁 | 作者 | 来源 | 处理 |
|---|---|---|---|
| `0207-arm64-dts-qcom-kaanapali-lenovo-baldur-Add-DisplayPo.patch` | sotiomake（Signed-off-by: Joonhoe Kim） | 上游 tb323fu-linux | 原样 |
| `0215-arm64-dts-qcom-baldur-drive-the-SD-card-pads-at-6-mA.patch` | Joonhoe Kim | 上游 tb323fu-linux | 原样 |
| `0216a-Input-aw86927-revert-old-0038-hack.patch` | 本项目（`y700-kbuild`） | 自有：合入上游 AW86937 系列前先撤掉旧的 0038 临时补丁 | — |
| `0217-Input-aw86927-fix-the-7-V-boost-reference-for-AW8693.patch` … `0222-Input-aw86927-stop-playback-over-suspend-and-on-shut.patch`（6 个） | Qianhui Xu（`xiaqinghuan`） | 上游 tb323fu-linux（AW86937/AW86938 线性马达驱动系列） | 原样 |
| `0222a-arm64-dts-qcom-baldur-use-aw86937-compatible.patch` | 本项目（`y700-kbuild`） | 自有：baldur 设备树切到 `awinic,aw86937` compatible | — |
| `0224-dt-bindings-mmc-qcom-sdhci-msm-document-lenovo-bh201.patch` … `0226-arm64-dts-qcom-baldur-describe-the-microSD-slot-s-BH.patch`（3 个） | li-yiyang（Signed-off-by: Joonhoe Kim） | 上游 tb323fu-linux（BayHub BH201 microSD retimer 支持） | 原样 |
| `0227-arm64-dts-qcom-kaanapali-raise-the-GPU-DDR-votes-at-.patch` | Joonhoe Kim | 上游 tb323fu-linux | 原样 |
| `0228-soc-qcom-pmic_glink_altmode-Report-HPD-low-when-leav-t52.patch` | Joonhoe Kim | 上游 tb323fu-linux | 变基至 `t52` |
| `1064-media-iris-cleanup-on-core-init-timeout.patch` | 本项目（`y700 workspace`） | 自有：Iris 核心初始化超时后清理硬件状态 | — |
| `1065-drm-msm-dpu-baldur-idle-refresh-fixes.patch` | 本项目（`y700 workspace`） | 自有：修复 baldur 面板空闲降频竞态与无缝 VFP 基准更新 | — |

### `patches/`（`y28` 新增：原生 Novatek TDDI LPWG 双击亮屏）

| 补丁 | 作者 | 来源 | 处理 |
|---|---|---|---|
| `1070-drm-panel-novatek-nt36523-keep-baldur-TDDI-alive-for-DT2W.patch` | 本项目（`y700`） | 自有：息屏且开启双击亮屏时保持 baldur TDDI 供电与复位脚不拉低 | — |
| `1071-input-nt36536-add-LPWG-double-tap-to-wake-with-sysfs-toggle.patch` | 本项目（`y700`） | 自有：通过 `/sys/bus/spi/devices/spi0.0/dt2w` 开关 Novatek LPWG 手势唤醒，在独立 `NVTWakeup` 输入设备上发送 `KEY_F24` | — |

## linux/kernel-y29（当前内核）

在 `y28` 之上增量合入上游 `kernel-t69` 的两个补丁：

| 补丁 | 作者 | 来源 | 处理 |
|---|---|---|---|
| `0155b-drm-bridge-aux-hpd-bridge-defer-HPD-replay-to-work-item.patch` | Yongxing Mou（Qualcomm，Signed-off-by: Joonhoe Kim） | 上游 tb323fu-linux `kernel-t69` | 原样 |
| `0229-drm-msm-dpu-flush-a-shared-CTL-once-per-kickoff.patch` | li-yiyang | 上游 tb323fu-linux `kernel-t69`（PR #72） | 原样 |

## linux/kernel-initramfs

- `init`：基于上游 tb323fu-linux `kernel-t54` 的 `kernel/initramfs/init` 改写，加入挂根之前的磁盘检查（`rootfsck` / `e2fsck`）。与上游一样以 MIT 发布，版权归 Joonhoe Kim and contributors 与本项目所有。构建时内置的 `/bin/e2fsck` 取自 Ubuntu 的 `e2fsck-static` 包，不随附。

## 其他目录里的补丁

这些补丁不在 `linux/kernel-y*/` 下，许可证随它们所修改的项目：

| 补丁 | 修改的对象 | 许可证 | 状态 |
|---|---|---|---|
| `linux/wifi/ath12k-wcn7860-mlo-param.patch` | 内核 ath12k 驱动 | GPL-2.0-only | — |
| `linux/power/helperd-slow-poll.patch` | 上游 helper（`helper-v0.4.2`） | GPL-3.0-or-later | 没有编译、没有安装；没有提交给上游 |
| `linux/power/keyhold-event-driven.patch` | 上游 `userspace/platform/src/keyhold.c` | MIT | 没有编译，也没有上机验证；没有提交给上游 |
| `linux/gesture/taskswitcher/y700-taskswitcher.patch` | Plasma Mobile 的 mobiletaskswitcher | GPL-2.0-or-later | — |
| `linux/video/wiliwili-*.patch` | wiliwili（含内置 glfw 的 Wayland 断连修复、平板模式、零拷贝 VA-API、平滑 vsync、视频状态上报、app-id、大陆镜像优先） | 本项目的改动按仓库默认许可证；上下文行属于原项目 | — |
| `linux/video/libva-v4l2-patches/retired/0001-*.patch` | libva-v4l2 | 同上 | 已退役：内核侧 1052 修好了同一个问题 |
| `linux/camera/patches/y700-0001-*.patch` … `y700-0005-*.patch` | libcamera 0.7.0（Ubuntu 26.04 的包） | LGPL-2.1-or-later，与 libcamera 相同 | 0001–0004 来自 mzakamin-hub/iceland-mainline `990a0597` 的 `packaging/libcamera/`（作者 Osilvfe、mzak，见各补丁的 `Author:` 和 `Origin:`），其中 0002 手工移植到 0.7.0；0005 自有 |

## 许可证

`linux/kernel-*/` 下的补丁与 Linux 内核一样以 GPL-2.0-only 发布，版权归各补丁 `From:` 和 `Signed-off-by:` 中列出的作者所有。补丁所修改的文件保留各自原有的许可证标识（例如设备树文件的 BSD-3-Clause 或绑定文档的 GPL-2.0-only OR BSD-2-Clause）；作为整体，这些补丁按 GPL-2.0-only 提供。许可证全文见 `LICENSES/GPL-2.0-only.txt`，各文件的许可证见 [REUSE.toml](REUSE.toml)。

## English summary

This file records, for every kernel patch currently under `linux/kernel-y*/`, its author, its origin and what this project did to it. Earlier kernel generations (`kernel-y1`–`kernel-y20` and `kernel-next`) were retired from the active tree in the December 2026 repository cleanup and remain in the earlier public commit history (`39ac88f`).

Imported patches keep their original `From:` and `Signed-off-by:` lines. Patches authored as `bobsixsixsix-boop`, `y700 workspace`, `y700-kbuild` or `y700` are this project's own; most have not been submitted upstream.

Active kernels:
- **`y28`** (`linux/kernel-y28/`): built on upstream tb323fu-linux `kernel-t52` (Linux v7.3) plus `y26`/`y27` backports and fixes in `base-patches/` (DisplayPort DTS `0207` by sotiomake; SD drive strength `0215`, GPU DDR votes `0227`, and HPD-low on DP altmode exit `0228` by Joonhoe Kim; AW86937 haptics series `0217–0222` by Qianhui Xu plus glue `0216a`/`0222a`; BayHub BH201 microSD retimer `0224–0226` by li-yiyang; and this project's Iris init cleanup `1064` and baldur idle-refresh fix `1065`), topped with this project's native Novatek TDDI LPWG Double-Tap-to-Wake patches `1070–1071`.
- **`y29`** (`linux/kernel-y29/`, current daily kernel since 2026-12-01): incremental build over `y28` adding the two upstream `kernel-t69` fixes — `0155b` by Yongxing Mou (async HPD replay in `aux-hpd-bridge`) and `0229` by li-yiyang (PR #72: flush a shared DPU CTL once per kickoff).
- **`linux/kernel-initramfs/init`**: adapted from upstream `kernel-t54`'s `kernel/initramfs/init` with boot-time `e2fsck` (`rootfsck`), MIT like upstream.

License: the patches under `linux/kernel-*/` are released under GPL-2.0-only, like the Linux kernel, with copyright held by the authors named in each patch's `From:` and `Signed-off-by:` lines. Patches in other directories follow the license of the project they modify, as listed in the table above; the libcamera patches under `linux/camera/patches/` are LGPL-2.1-or-later (0001–0004 by Osilvfe and mzak from mzakamin-hub/iceland-mainline, 0002 hand-ported to 0.7.0, and 0005 this project's own).
