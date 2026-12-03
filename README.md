# Lenovo Legion Y700 Gen 5 (`TB323FU`) — Linux 调校与镜像工具链

**简体中文** · [English](README.en.md)

基于上游 [tb323fu-linux](https://github.com/joonhoekim/tb323fu-linux) 的下游个人调校仓库：涵盖联想拯救者 Y700 第五代（高通 SM8850 / `kaanapali` / `baldur`）日常运行 **Ubuntu 26.04 + KDE Plasma 6.6** 的内核补丁、平板/桌面双形态交互组件、省电与电池统计、整机直刷工具链及工作笔记。

> [!WARNING]
> **非官方个人项目。** 与联想、高通、OPPO、vivo、Apple 等厂商无关。刷机与改写分区可能导致设备变砖、失去保修或丢失数据，一切风险自负；本仓库**不发布内核、整机镜像等二进制文件**，也**不含任何专有固件或 Apple MFi 认证材料**。使用任何脚本前请先通读源码。

## 概览

| 项目 | 当前状态（截至 2026-12-04） |
|---|---|
| **设备与平台** | Lenovo Legion Y700 Gen 5（`TB323FU`，Qualcomm SM8850 / `baldur`，仅在作者单台设备验证） |
| **系统环境** | Ubuntu 26.04 + KDE Plasma 6.6（与 Android 双系统切换，支持内置 `baldur-root` 或 microSD 卡） |
| **上游基础** | [joonhoekim/tb323fu-linux](https://github.com/joonhoekim/tb323fu-linux)（本仓库为下游补充，非上游官方构建） |
| **当前日常内核** | `7.3.0-tb323fu-t52-y29`（`t52` + `y26/y27` 修复 + `y28` 原生双击亮屏 + 上游 `t69` 修复 + 开机 `e2fsck` initramfs） |
| **历史归档** | 旧 `kernel-y1`–`y20` 与 Android/ColorOS 精简脚本已于 2026-12 退役，保留在历史提交 `39ac88f` |

### 核心特性

- **平板 / 桌面双形态 KDE 界面**：自研 Dock 与状态栏（含后台应用托盘菜单、长按卸载、HUD 胶囊与 3×3 桌面组件）、控制中心、手势与多任务卡片、台前调度、分屏、屏幕键盘、定制锁屏、无面板剪贴板守护，以及接外接显示器自动切回传统桌面的桌面模式。
- **内核增强与原生双击亮屏**：`y28`/`y29` 补丁栈，包含原生 Novatek TDDI LPWG 息屏双击亮屏（`1070–1071`）与上游 `t69` 显示/HPD 修复（详情见 [PATCHES.md](PATCHES.md)）。
- **深度省电与「电池」页 v2**：熄屏不休眠功耗治理（唤醒源、PCIe L1.2、看门狗、运行时 CX 实验）及实测台账校准（`coeffs-v2.json`）的用电统计页，支持「没算清的部分」拆解、`r/root` 追踪与电池固件健康度（`state_of_health`）读数。
- **双轨直刷包与跨平台一键刷机（`image/`）**：在平板上原生制作可分享公开包（自动脱敏并剥离专有固件）或个人备份包，配套 Windows（免 WSL）/ Linux / macOS 刷机脚本，刷机时现场提取本机 `boot_b` 与厂商固件。
- **影音、游戏与车载**：VA-API 视频硬解与动态刷新率、FEX + Steam / 性能 HUD 会话统计、LIVI 10.6.0 无线 CarPlay / Android Auto 集成（不含 MFi 认证组件）。

## 快速上手

1. **先装好上游系统**：安装 [tb323fu-linux](https://github.com/joonhoekim/tb323fu-linux) 确认能正常启动，或参考 [image/README.md](image/README.md) 制作与刷写整机包。
2. **先读脚本再运行**：本仓库**没有统一安装器**。各目录的 `install*.sh` 按作者环境（桌面用户 `user` / uid 1000、占位地址等）编写，**不检查机型**且多数需要 `root` 权限。
3. **按需查阅下方模块导览**：没有单独 `README.md` 的目录，说明写在脚本开头注释里。

---

## 模块与目录导览

### 一、内核、镜像与恢复

| 目录 | 说明 | 文档入口 |
|---|---|---|
| `linux/kernel-y29/` | **当前日常内核**：在 `y28` 上合入上游 `kernel-t69` 修复（`0155b`、`0229`） | [NOTES.md](linux/kernel-y29/NOTES.md) · [PATCHES.md](PATCHES.md) |
| `linux/kernel-y28/` | 原生 Novatek TDDI LPWG 双击亮屏（`1070–1071`）及 `y26/y27` 基础补丁 | [NOTES.md](linux/kernel-y28/NOTES.md) |
| `linux/kernel-initramfs/` | 内置 initramfs `init`（基于上游 `t54`，加入挂根前 `e2fsck`） | — |
| `image/` | 双轨整机直刷包构建、脱敏审计（`scrub-audit.py`）与跨平台一键刷机 | [image/README.md](image/README.md) |
| `switcher/` | Android ↔ Linux 双系统切换（Android App、设备端脚本、`y700-to-android`） | — |
| `y700-recovery/` | EDL 刷写与救砖工具（`sahara_min.py`、`edl.sh`、boot 重打包副本；不含 loader） | [README.md](y700-recovery/README.md) · [上游指南副本](y700-recovery/notes/recovery.md) |
| `stock-zui/` | 原厂 ZUI 固件只读研究与杜比 KernelSU 模块 `ksu-y700-dax`（不含厂商文件） | [stock-zui/README.md](stock-zui/README.md) |

### 二、平板 / 桌面双形态与交互

| 目录 | 说明 | 文档入口 |
|---|---|---|
| `linux/dock/` | Dock 与状态栏 `y700-shellbar`（通知、后台托盘菜单、长按菜单与卸载、HUD 组件、测试床） | [linux/dock/README.md](linux/dock/README.md) |
| `linux/controlpanel/` | Qt/QML 控制中心 `y700-control-center`（性能、刷新率、台前调度、分屏、双击亮屏等）与自动旋转 | — |
| `linux/desktopmode/` | 平板 / 桌面双形态守护 `y700-desktopmode`（外接 USB-C/DP 显示器自动切换） | [linux/desktopmode/README.md](linux/desktopmode/README.md) |
| `linux/stage/` | 台前调度 KWin 脚本 `y700-stage`、圆角特效 `kwin-corners/` 与设计稿 | [linux/stage/README.md](linux/stage/README.md) |
| `linux/split/` | 分屏 KWin 脚本 `y700-split`（拖边、控制中心、多任务菜单、Dock 拖出分屏） | [linux/split/README.md](linux/split/README.md) |
| `linux/gesture/` | 底边上滑回桌面、多任务卡片、双指长按右键与拖放唤醒 Dock（`longpress/`） | [longpress/README.md](linux/gesture/longpress/README.md) |
| `linux/osk/` | Qt6/QML 屏幕键盘 `y700-osk`（fcitx5 插件、KWin 输入门控、可选语音、词表） | — |
| `linux/lockscreen/` | 定制 KDE 锁屏界面（`LockScreenUi.qml`）与同步脚本 | — |
| `linux/clipboard/` | 无面板剪贴板守护 `y700-klipper`（直接托管 `libklipper.so.6`） | — |

### 三、显示、音视频与游戏

| 目录 | 说明 | 文档入口 |
|---|---|---|
| `linux/display/` | 自动亮度（Rust）、视频动态刷新率、`dt2w/`、`rotsync/`、`screentransform/`、`wallpaper-fix/`（Plasma 6.6 旋屏壁纸回退修复）、ICC 校色、Chrome 辅助 | [rotsync](linux/display/rotsync/README.md) · [screentransform](linux/display/screentransform/README.md) · [wallpaper-fix](linux/display/wallpaper-fix/README.md) |
| `linux/video/` | VA-API / Chrome / wiliwili 视频功耗优化、`yuv709` 垫片与相关补丁 | [VIDEO-POWER-MEMO.md](linux/video/VIDEO-POWER-MEMO.md) |
| `linux/audio/` | 扬声器保护 `y700-speaker-guard`（Rust）、调音链约定（不含专有参数）、爆音与挂起研究 | [README.md](linux/audio/README.md) · [POPS.md](linux/audio/POPS.md) · [SUSPEND.md](linux/audio/SUSPEND.md) |
| `linux/camera/` | libcamera 0.7.0 后摄自动对焦与镜头断电补丁、构建及功耗 A/B | [linux/camera/README.md](linux/camera/README.md) |
| `linux/games/` | FEX x86 Steam rootfs 挂载、`steam-arm64/` 辅助、性能 HUD 采样器与游戏会话统计 | — |
| `linux/gpu/` | Chrome `y700-no-waitboost` 垫片、drirc 与复现脚本 | — |
| `linux/streaming/` | Moonlight 120 fps 串流调校与分析脚本 | — |
| `linux/gamepad/` | 手柄 Home 键映射与 G9 手柄熄屏关灯 / 按键亮屏（Rust） | — |

### 四、功耗、网络与系统工具

| 目录 | 说明 | 文档入口 |
|---|---|---|
| `linux/power/` | 熄屏省电治理、紧急组合键、系统精简、`flightrec/`、`cx-collapse/`、**「电池」页 v2**（`battery/`） | [省电总览 §0](linux/power/PLAN-deep-powersave.md) · [电池页](linux/power/BATTERY-PAGE.md) · [CX 下电](linux/power/cx-collapse/PROTOCOL.md) |
| `linux/net/` | 事件驱动看门狗 `y700-kmsg-watch`（Rust）、Wi‑Fi/显示看门狗、固定 MAC、Tailscale & RustDesk | [KMSG-WATCH.md](linux/net/KMSG-WATCH.md) |
| `linux/wifi/` | 6 GHz 优先、监管域 udev 规则、ath12k 参数补丁与 5 GHz 评估 | — |
| `linux/usbport/` | 本地 `y700-usb-port`（双口共控制器）与接 DP 显示器反向供电 `y700-dp-source` | — |
| `linux/sensors/` | 传感器 hub 开机竞争修复 | — |
| `linux/zram/` | zram 交换配置（zram-generator 与 sysctl） | — |
| `linux/owner-devices/` | Magic Mouse 2 / Magic Keyboard udev 规则与模块参数 | — |
| `linux/daily/` | 日常配置（输入法、播放器、刷新率与功耗等） | — |
| `linux/devaccess/`、`linux/usbstick/` | USB gadget 网络 SSH 配置与 U 盘一次性开启 SSH 脚本（须替换为自己的公钥） | — |
| `tools/` | 平板体检 `y700-checklist.py` 及自测、功耗与帧率测量工具 | — |

### 五、车载集成

| 目录 | 说明 | 文档入口 |
|---|---|---|
| `linux/carplay/` | LIVI（至 10.6.0）无线 CarPlay / Android Auto 集成脚本与 `aptest/` 离线热点调试工具（不含 MFi 认证组件） | [linux/carplay/README.md](linux/carplay/README.md) |

---

## 说明与边界

- **工作笔记体裁**：子目录文档以中文工作记录为主，文中提及的「主 README 某节」、`runs/` 日志或工作仓提交哈希指向未公开的开发日志与原始数据；第一人称多为执笔的 AI 助手，「作者」指项目维护者。
- **AI 参与**：大部分代码与文档由 AI 编程助手在作者指导下编写并在真机测试，具体取舍由作者决定；使用前请自行审查。
- **单机验证**：仅在作者的 TB323FU 上实测（恢复工具仅在 ROW `18.0.12.187` 验证）；自有内核补丁大多尚未提交上游。

<details>
<summary><strong>展开查看：有意不包含的内容</strong></summary>

- **开发日志与私仓提交历史**：原仓库逐日开发记录、历史归档与 git 历史含个人环境信息，本仓库每次导出记为单个提交；退役的 `kernel-y1`–`y20` 与旧 Android 精简脚本可于本仓提交 `39ac88f` 查阅。
- **原始测量数据**：`runs/` 与飞行记录器原始日志含使用时段、窗口标题与固件日志，仅公开汇总结论；电池页测试仅保留 3 个最小样例，其余依赖真实采集的测试会自动跳过。
- **个人网络代理配置与脚本**：与个人节点/订阅绑定的代理脚本不随附，公开版控制中心已移除对应磁贴。
- **车载胎压与 OBD 工具**：仍在开发中，暂不公开。
- **CarPlay / MFi 认证组件与材料**：Apple MFi 认证材料不可公开或再分发，自行部署需合法取得的 MFi 协处理器。
- **专有文件及派生物**：固件、厂商 APK/配置、ROM 包、EDL loader、原厂分区镜像、由杜比参数换算的扬声器调音配置等均不随附（详见 [linux/audio/README.md](linux/audio/README.md)）。
- **个人巡检脚本**：`tools/upstream-check.py`、`upstream-discover.py` 及定时任务与作者工作站绑定，不随附。
- **设备唯一数据与密钥**：序列号、HWID、解锁数据、MAC/蓝牙地址、Wi‑Fi 名称密码、真实 IP/主机名、签名密钥等均已替换为占位符（`100.64.0.x`、`02:00:00:00:00:xx`、`example-tailnet.ts.net`、`user`）。
- **二进制文件**：内核 Image、整机镜像、内核模块、APK、压缩包一律不收。

</details>

<details>
<summary><strong>展开查看：完整免责声明与商标说明</strong></summary>

- 本项目为非官方个人项目，与联想、高通、OPPO、vivo、Apple 及其他任何厂商均无关联，未获任何认可或赞助。
- Lenovo、Legion、Qualcomm、Snapdragon、OPPO、ColorOS、vivo、OriginOS、Jovi、Apple、iPhone、CarPlay、Google、Android、Android Auto、Chrome、Dolby、Steam、Ubuntu、KDE、Plasma、Tailscale 等均为各自所有者的商标，仅用于指明设备、软件与设计参照。`TB323FU` 为联想型号。
- 控制中心、Dock、屏幕键盘和多任务卡片的视觉与动效参照了 vivo OriginOS 6，部分参数为测算值，其余为手工调校；本仓库不含任何 vivo 代码、布局文件、图片或音频。
- **刷机、EDL 写入和改写分区可能使设备变砖、失去保修或丢失全部数据。** 文中的分区名、扇区号与哈希仅对作者的设备和固件成立，操作风险自负。
- 所有内容按现状提供，不附带任何明示或暗示的担保，亦无支持承诺（见 [SUPPORT.md](SUPPORT.md)）。

</details>

## 许可证、参与与致谢

文件自带 SPDX 头优先，其余按 [REUSE.toml](REUSE.toml) 确定，许可证全文见 `LICENSES/`：

| 范围 | 许可证 |
|---|---|
| 默认（脚本、程序、配置）与上游 helper 补丁 | `GPL-3.0-or-later` |
| 文档正文（`*.md`） | `CC-BY-SA-4.0` |
| 整机镜像与刷机工具链（`image/`）、`tb323fu-linux` 副本/改写（含 `kernel-initramfs/init`）、台前调度与分屏脚本 | `MIT` |
| 内核补丁（`linux/kernel-*/` 及 `ath12k` 补丁） | `GPL-2.0-only` |
| KWin C++ 特效（`kwin-corners`、`longpress`、`kwin-gate`、`screentransform`）与多任务卡片 | `GPL-2.0-or-later` |
| 其他第三方派生代码与 Wayland 协议 XML | 沿用原项目许可证，见 [NOTICE.md](NOTICE.md) |

- **补丁溯源与致谢**：[PATCHES.md](PATCHES.md) · [NOTICE.md](NOTICE.md)
- **参与、支持与安全**：[CONTRIBUTING.md](CONTRIBUTING.md)（需 DCO 签名） · [SUPPORT.md](SUPPORT.md) · [SECURITY.md](SECURITY.md)

感谢上游 [tb323fu-linux](https://github.com/joonhoekim/tb323fu-linux)（Joonhoe Kim 及贡献者 sotiomake、Qianhui Xu、li-yiyang、Yongxing Mou 等），以及 ArmadaOS、Kettle、code002-2、Radxa libva-v4l2、h0cheung、Shenghan Gao、mzakamin-hub/iceland-mainline（Osilvfe、mzak）、justririll、icecream95、LIVI、KDE KWin、Plasma Mobile 等项目与作者。
