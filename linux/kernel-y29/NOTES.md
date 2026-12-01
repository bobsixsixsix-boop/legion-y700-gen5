# kernel-y29 (`7.3.0-tb323fu-t52-y29`)

在 `kernel-y28`（`t52` + `y26/y27` 精选补丁 + 原生 Novatek TDDI LPWG 双击亮屏 `1070–1071`）之上，增量合入上游 `joonhoekim/tb323fu-linux` `kernel-t69`（`2026-12-01`，`ae20d09a`）的全部增量修复：

1. **`0155b-drm-bridge-aux-hpd-bridge-defer-HPD-replay-to-work-item.patch`**：升级 `aux-hpd-bridge` 至 Yongxing Mou 的异步 `hpd_work` 版本（带 `.hpd_disable` 与 `devm_add_action` 取消），配合 `y27` 已合入的 `0228`，避免休眠期间拔出 USB-C 显示器阻塞唤醒。
2. **`0229-drm-msm-dpu-flush-a-shared-CTL-once-per-kickoff.patch`**（PR #72）：修复内屏双 DSI + DSC 共享单一 CTL 时每帧重复写入 `CTL_FLUSH` / `CTL_DSC_FLUSH` 导致偶发 `CTL_FLUSH.DSC` 卡死、出现 ~200 ms 画面停顿与成对 `vblank timeout: 400000` 的根因。

沿用 clang 18.1.3（`/opt/llvm-18/bin/`）全链路构建以保持 ARM64 BTI、`ath12k` `y700-1041` 与零配置漂移。
