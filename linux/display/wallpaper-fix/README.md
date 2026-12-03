# Plasma 6.6 壁纸旋转后退回默认 `Next` 修复（KDE Bug #527150）

## 现象与根因

平板在桌面模式（或任意未重启 `plasmashell` 的会话）下，以分数缩放（`1.9`）旋转屏幕或加减面板时，自定义壁纸会突然变成 KDE 默认的 `Next` 山峰壁纸，但 `~/.config/plasma-org.kde.plasma.desktop-appletsrc` 里的 `Image=` 路径并未被改动；断开键鼠切回平板模式时 `y700-desktopmode` 重启了一次 `plasmashell`，壁纸又会自己恢复。

这是 **KDE Plasma 6.6 上游 Bug #527150**（`plasma-workspace 4:6.6.7-0ubuntu0.1`，上游修复提交 `2cbeb4f9f0fe8e912a65d3420e27f9c0c17fa8e2`，合入 Plasma 6.8.2）：

- Plasma 6.6 引入 `Wallpaper.TransientImage` 减少内存占用，但只要控件尺寸发生变化就会立刻触发异步重载，把 `status` 从 `Image.Ready` 切回 `Image.Loading`。
- `/usr/share/plasma/wallpapers/org.kde.{image,slideshow}/contents/ui/ImageStackView.qml` 的 `replaceWhenLoaded()` 在调用 `view.replace(pendingImage, ...)` **之后**才检查 `if (pendingImage.status !== Image.Ready)`。
- 旋转屏幕或桌面模式增删面板导致 `view` 尺寸变化时，`view.replace()` 会同步把 `pendingImage` 缩放到新尺寸，`TransientImage` 立刻变成 `Image.Loading`，下一行判断 `status !== Image.Ready` 误判为加载失败，直接调用 `mediaProxy.useSingleImageDefaults()` 回退到默认 `Next` 壁纸。

## 修复方式

采用与 `linux/lockscreen/` 一致的用户态 KPackage 覆写 + apt 钩子方案（不改 `/usr/share` 下的系统包文件）：

- `/usr/local/sbin/y700-wallpaper-sync`：
  - 将 `/usr/share/plasma/wallpapers/org.kde.image` 和 `org.kde.slideshow` 完整复制到 `~/.local/share/plasma/wallpapers/`（**不能**把 `contents/config` 软链回 `/usr/share`，KF6 KPackage 会以 `Path traversal attempt detected` 拒绝加载），并在副本的 `contents/ui/ImageStackView.qml` 中打上上游 3 行补丁：在 `view.replace()` 之前缓存 `const imageStatus = pendingImage.status;`，之后仅在 `imageStatus === Image.Error` 时回退默认壁纸。
  - **自动退役**：当系统升级到已包含上游修复的 `plasma-workspace` 时，钩子会自动检测到系统文件已无此 bug 并删除用户覆写目录。
- `/etc/apt/apt.conf.d/80y700-wallpaper-fix`：每次 `dpkg` 执行后自动刷新或退役覆写。

## 安装与卸载

```sh
sudo sh install.sh              # 安装覆写、apt 钩子并重启 plasmashell 立即生效
sudo sh install.sh --no-restart # 仅安装，不重启 plasmashell
sudo /usr/local/sbin/y700-wallpaper-sync --check
sudo sh install.sh --remove     # 卸载并恢复系统原包
```
