# Y700 五代（TB323FU）双轨整机直刷包与一键刷机指南

本目录提供一套完整的 **双轨直刷包构建（平板原生 arm64）** 与 **跨平台一键刷机（Windows 原生免 WSL / Linux / macOS）** 工具链，面向联想拯救者 Y700 五代（`TB323FU`）。

---

## 一、快速一键刷机（拿到成品包后）

### 前置条件
1. 平板已解锁并完成 Root（**已异机备份完整 EDL 救砖包**，安装 KernelSU 并在超管中放行 **Shell**，系统运行在槽位 `_a`）。
2. 平板当前处于 **Android** 系统，开启「USB 调试」，电量 ≥ 50%，使用 USB-C 数据线连接电脑。
3. 电脑已安装 **Python 3** 与 **Android platform-tools (`adb`)**：
   - Windows：`winget install Google.PlatformTools`（无需安装 WSL！）
   - Linux：`sudo apt install android-tools-adb python3`
4. 准备一张 ≥ 64 GB 的 microSD 卡（推荐，零风险不碰内置存储），或已在内置 UFS 划好的 `baldur-root` 分区。

### 运行刷机脚本
- **Windows**：双击成品包内的 `flash-windows.bat`，或在 PowerShell 中运行：
  ```powershell
  python flash.py . --target sd        # 刷入 microSD 卡（baldur-root-sd）
  python flash.py . --target ufs       # 刷入内置 UFS（已有 baldur-root 分区）
  python flash.py . --dry-run          # 先干跑预览全部步骤，不写盘
  ```
- **Linux / macOS**：
  ```bash
  ./flash-linux.sh . --target sd
  ```

### 刷机安全机制
- **不分发预打包 `boot.img`**：脚本自动拉取你平板自己的 `boot_b`（原厂安卓 `stock-boot.img`），现场用 `tools/boot-repack-kernel.py` 把 `Image-t52-y28-release.gz` 装入你自己的 boot header，跨 ZUI 版本安全启动。
- **公开版自动提取本机固件**：刷入 `public` 包时，脚本自动在 Android 端调用 `firmware/extract-on-device.sh` 从你自己的 `/vendor` 提取高通 GPU/DSP、Wi-Fi、蓝牙、触摸与功放固件注入目标根分区，不分发任何专有固件。
- **退路校验与自动回滚**：写 `boot_a` 前强制校验 `boot_b` 保存着原厂安卓并把其 SHA-256 写入目标根分区 `/etc/tb323fu/android-boot.sha256`；写完 `boot_a` 立即回读校验，若异常自动从 `boot_b` 恢复安卓。

### 首次开机与双系统切换
- **首次开机**：自动运行 `y700-firstboot.service` 在线扩容根分区、更新 `/etc/fstab`、生成独立 `machine-id`、SSH Host Keys 与随机固定 Wi-Fi/蓝牙 MAC（`tb323fu-gen-ids`），直接进入 KDE Plasma 6.6 平板桌面。
- **`public` 版默认账户**：用户名 `y700`，初始密码 `y700`（首次登录后建议在终端运行 `passwd` 修改密码；SSH 默认关闭）。
- **切回 Android**：
  - 正常方式：控制中心 / 终端运行 `y700-to-android`；
  - 紧急救砖方式（系统卡死或进不去桌面时）：**同时长按「音量+」和「音量-」10 秒**，自动把 `boot_b` 还原到 `boot_a` 重启回安卓。
- **从 Android 切回 Linux**：KernelSU App → 模块 → Switch to Linux → Action。

---

## 二、开发者侧：在平板上制作双轨直刷包

在运行中的 Y700 Linux 平板上以 `root` 执行（所有操作均在临时稀疏镜像中进行，**不修改平板现役系统**）：

### 1. 生成通用发布版内核（仅首次或更新内核后需运行，约 25 秒）
```bash
sudo bash image/build-kernel-release.sh /var/tmp/y700-kernel-y28-release
```
产出无硬编码本机 `android-boot.sha256`、无内嵌专有触摸固件、带 `y17` `e2fsck` initramfs 的 `Image-t52-y28-release.gz`。

### 2. 制作公开可分享包（`--profile public`）
```bash
sudo bash image/build-image.sh \
    --profile public \
    --kernel /var/tmp/y700-kernel-y28-release/Image-t52-y28-release.gz \
    --out /var/tmp/y700-dist/y700-public-$(date -u +%Y%m%d)-y28
```
- 自动剥离全部个人文件、游戏、编译树、Wi-Fi netplan YAML、蓝牙配对、Tailscale、SSH 密钥、代理订阅、CarPlay 证书、Rime 同步与用户词库、高通/联想/Novatek 专有固件，并将账户泛化为 `y700`。
- 封包前强制运行 `scrub-audit.py --profile public`，**命中任意隐私或专有固件即直接中止构建**。
- 可选参数：`--no-guestos`（省 1.3 GiB FEX 镜像）、`--no-chrome`（省 ~450 MiB）、`--compress zst`。

### 3. 制作个人自用备份包（`--profile personal`）
```bash
sudo bash image/build-image.sh \
    --profile personal \
    --kernel /var/tmp/y700-kernel-y28-release/Image-t52-y28-release.gz \
    --out /var/tmp/y700-dist/y700-personal-$(date -u +%Y%m%d)-y28
```
- 保留 `user` 账户、本机完整 `/lib/firmware`、SSH `authorized_keys` 公钥与个人实用套件；仍自动剔除游戏/Steam/编译树/日志/缓存与实时高危凭据（如需纯离线冷备可显式追加 `--include-personal-secrets`）。
