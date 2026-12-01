# 转屏特效 y700_screentransform

> **2026-11-24 起独立维护**：不再兼容无极（wuji）、不再跟 Y700-linux 合并。这份从 Y700-linux `gen5` `645047a` 迁入并替换路径为 `linux/…`；下面写到无极（wuji）、两台共用、Y700-linux 的地方是迁入前的记录。

最初为 wuji 改写的 KWin 转屏特效，基于 KWin 自带的 `screentransform` 修改（GPL-2.0-or-later，原版权行保留在源码里）。2026-11-13 起平板上跑的就是它，替下了此前的 `y700_rotate2`。

- **装**：整个目录拷到平板 `/usr/local/src/y700-screentransform/`，root 跑 `sh install.sh`；`--rebuild`（KWin 升级后 apt 钩子自动跑）、`--remove` 见脚本开头。
- **改之前**：凡是跟尺寸、坐标、贴图大小沾边的，先在测试台缩放 1.9 下转几次，看日志不黑、KWin 不崩，再确认是否装机。
