# y700-longpress：双指长按出右键，拖动时叫出 Dock

> **2026-11-24 起只在私有仓维护**：作者定了不再兼容无极、不再跟 Y700-linux 合并。这份从 Y700-linux `gen5` `645047a` 原样搬来，只把路径换成了私有仓的（`linux/…`）；下面写到无极（wuji）、两台共用、Y700-linux 的地方是搬家前的记录，以后改不用再管无极上能不能跑。

wuji 写的 KWin effect 插件 `y700_longpress`（2026-11-12 单指，11-13 改成双指），两台都能用。设计和不触发的情况写在 `longpress.h` 开头，开发经过在 Y700-linux 仓的 `NOTES.md`「长按 = 右键」「长按右键失灵」「双指长按右键、拖文件到 Dock 上的应用、自动分屏」三节（那份没搬过来；那里的路径还是旧的 `linux/stage/y700-longpress/`）。

它做两件事：

- **右键**：两根手指同时按住 500 ms、都没挪动超过 10 px，就取消这次触摸（应用收到 `wl_touch.cancel`），在第一根手指下面发一个右键。单指长按留给应用自己（Dolphin 按住再拖就是拖文件）。全屏 effect（多任务卡片）、KWin 自己的窗口、全屏窗口（游戏、CarPlay）不触发；kwinrc `[Effect-y700_longpress] IgnoreClasses` 里的类名也不触发（逗号分隔，`*` 结尾是前缀），默认是 Chrome、Chromium、Firefox（自己会弹长按菜单）和 `y700-*`、wiliwili、LIVI、Plasma Mobile 的窗口。
- **拖动时叫出 Dock**：KWin 里开始和结束一次拖放（拖文件、拖文字）时经 D-Bus 调 `fyi.y700.Shellbar /Shellbar dragging(bool)`，Dock（`../../dock/y700-shellbar`）拖动期间一直显示，文件才能拖到 Dock 图标上（放下用那个应用打开，停 600 ms 先分屏）。

## 装

在平板上用 root 跑 `sh install.sh`（从这个目录的任意一份拷贝都行）：

- 把这个目录拷到 `/usr/local/src/y700-longpress/`，对着装着的 `kwin-dev` 编（没有就先装），`ldd -r` 查过没有解析不了的符号才装进 `/usr/lib/aarch64-linux-gnu/qt6/plugins/kwin/effects/plugins/y700_longpress.so`。插件里一个解析不了的符号会在第一次调用时把 `kwin_wayland`、也就是整个会话带走。
- 记下编的时候的 `kwin-wayland` 版本（`/usr/local/share/y700-longpress/kwin-version`），写 apt 钩子 `/etc/apt/apt.conf.d/99y700-longpress`：每次 dpkg 跑完调 `install.sh --rebuild`，KWin 版本变了就重编重装。给别的 KWin 版本编的插件 KWin 不加载，不重编的话升级后右键会悄悄没了。`--rebuild` 的结果进日志（`journalctl -t y700-longpress`），失败也不让 apt 报错；`kwin-dev` 和 `kwin-wayland` 版本对不上时不编，只记一条。
- kwinrc `[Plugins] y700_longpressEnabled=true`，然后让当前会话的 KWin 加载。**这个 KWin 已经加载过它的话**（重装、升级），新编的要下次登录才生效：KWin 进程一直映射着第一次加载的那份，unload 再 load 拿到的还是旧代码（`../../display/screentransform` 11-13 踩过）。`install` 先删再写，换文件不会弄坏正在用的那份。Gen5 的体检（`tools/y700-checklist.py`「双指长按」「KWin 旧库」）这时会报一条 WARN「换了新版，KWin 还在跑换掉之前的那份」，下次登录才消；`--rebuild` 在已加载的会话里重编也一样。
- `sh install.sh --remove`：卸载、删 kwinrc 的键、删插件、钩子、`/usr/local/src/y700-longpress/` 和版本记录。

装的时候 cmake 会打一行 `fatal: 不是 Git 仓库`（ECM 的 KDECMakeSettings 拿 git 问源码目录的上游），不碍事。

## 测

- `../tests/ts-scenarios/longpress.sh`（Gen5 11-14）：在 ts-bed 里起一个嵌套 KWin、加载这个插件，测试窗口（`ts-app.py --clicks`）记下自己收到的按键和触摸取消。双指按住出一个右键、连着两次都行；单指、第二根手指挪动、第三根手指、提前抬起、Chrome 窗口、全屏窗口都不出。用法在剧本开头。11-24 搬家时剧本和 `ts-app.py` 的 `--clicks` 一起搬进私有仓（`ts-bed.sh` 本来就和那边只差注释和取用户名），搬来后还没在私有仓重跑过。
- 测不到的：拖放时调 `dragging()`（测试床里没有 shellbar，合成的触摸也拖不起真的拖放）、右键之后鼠标指针会不会留在手指那里显示出来、真手指。
- `vtouch.py` 是 wuji 改双指之前的单指工具（uinput 虚拟触摸屏，一根手指），现在用它测不出右键了。

## 两台的情况

- wuji：11-12 装上，11-13 改成双指（经过在 NOTES.md）。用的是 wuji 原来那份 `install.sh`（不写钩子、不拷到 `/usr/local/src`），这份新的 `install.sh` 在 wuji 上没跑过。
- Gen5：2026-11-14 装上，在 ts-bed 里先过了 `longpress.sh`；用新的 `install.sh` 装、`--rebuild`（版本没变时什么都不做，改掉版本记录后重编重装）都试过，会话 KWin 一直没断。`--remove` 没跑过。Gen5 这边 11-14 夜里用手指试过：双指按住出右键正常；在应用里拖文件时 Dock 自己出来了，停在 Telegram 图标上分了屏（shellbar 日志依次是 `drag started`、`split open org.telegram.desktop`、`drag ended`）。
