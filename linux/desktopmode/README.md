# 桌面模式（`y700-desktopmode`，2026-11-24）

作者 11-24：「连上键盘鼠标以后，直接回正常桌面模式 kde」。定下来的规矩：

- 连着**真鼠标或触摸板**（蓝牙、USB 都算）→ 标准 KDE 桌面：底下是 KDE 自己的面板；我们的状态栏、顶边下拉条、Dock、左右边缘返回、底边多任务卡片都收起；窗口带标题栏；屏幕键盘不自己弹。
- 桌面模式下**右边缘向内滑叫出控制中心**（11-26 作者：「在桌面模式下，控制面板应该可以右侧侧滑呼出才对」：下拉条跟 shellbar 一起停了，手指原来够不着控制中心）；左边缘不管。
- 鼠标拔掉（蓝牙断开）→ 回平板界面，原样。
- **只连键盘**不切界面，只是屏幕键盘不再自己弹（要用时控制中心磁贴、手柄 X、`y700-osk show` 照样能叫出来）。
- RustDesk 的假鼠标永远不算，也不去停 RustDesk。
- KDE 的样子原样，不换主题。

方案作者 11-24 回「照做」。

## 文件

| 文件 | 装到哪 | 是什么 |
|---|---|---|
| `y700-desktopmode` | `/usr/local/bin/` | 切换器（bash，以桌面用户身份跑）：认设备、决定、切换、`status` |
| `y700-desktopmode-kick` | `/usr/local/libexec/` | udev 的 RUN（root）：会话在才用 `systemd-run --uid=1000` 起一次 `y700-desktopmode kick`，自己马上返回 |
| `90-y700-desktopmode.rules` | `/etc/udev/rules.d/` | 输入设备的 event 节点增删时调上面那个；`/devices/virtual/input/*`（uinput：RustDesk、vtouch……）不触发 |
| `y700-desktopmode.service` | `~user/.config/systemd/user/`，enabled | 每次登录跑一次 `apply --force --login`（排在 KWin、plasmashell、shellbar 后面） |
| `install.sh` | 平板上从 `/usr/local/src/y700-desktopmode/` 跑 | 装、`--remove` 卸 |
| `tests/classify.sh` | — | 认设备的规则，13 个假设备树，1 秒；装之前必过 |
| `tests/dm-bed.sh` | — | 测试床：无头 KWin（3040×1904，缩放 1.9）+ 真 plasmashell、shellbar、y700-klipper，本仓的 y700-edge，假设备树、假手指（`../gesture/tests/ftouch`）、假控制中心，剧本 t1–t7m、t2u |
| `../controlpanel/y700-control-center/kwin-script/` | `~user/.local/share/kwin/scripts/y700-edge`（控制中心的 `install.sh` 装） | 左右边缘手势。平板界面两边都是返回；**桌面模式**（kwinrc `[Script-y700-edge] Desktop=true`，快捷键 `y700-edge-desktop` / `y700-edge-tablet`）右边缘 = 控制中心，左边缘不管 |
| `../osk/src/osk.cpp`、`osk.h` | 屏幕键盘 | `autoShowOff()`：有 `$XDG_RUNTIME_DIR/y700-osk.noauto` 时，自动弹的三条路（门的点按判定、启动器的 Show、fcitx5 的 Show）都不弹 |

切换器的状态：

- `/run/user/1000/y700-desktopmode/`：`lock`、`kick`/`done`（时间戳）、`mode`（上次切到的 desktop/tablet，体检读它）、`keyboards`（上次的键盘数）。登出就没了，无所谓。
- `~/.config/y700-desktopmode/`：`disabled`（手动关了自动切换）、`plugins-off`（桌面模式关掉的 KWin 插件）、`stage-off`（桌面模式关掉了台前调度）。放这里是为了**在桌面模式下重启**以后，回平板时还知道要把什么打开。
- `/run/user/1000/y700-osk.noauto`：屏幕键盘读的标志。

## 用法

```sh
y700-desktopmode status    # 连着什么、该是哪个、现在是哪个；退出码 0 一致、1 不一致、2 正在切、3 没登录
y700-desktopmode devices   # 算数的设备，硬件一律 dev-N
y700-desktopmode off       # 关掉自动切换：不管连着什么都是平板界面，屏幕键盘照旧自己弹
y700-desktopmode on        # 打开自动切换（马上按现在连着的切一次）
y700-desktopmode apply --force   # 照现在连着的重切一次（体检报「对不上」时用）
```

以 user 身份跑（`sudo -u user env XDG_RUNTIME_DIR=/run/user/1000 DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/1000/bus y700-desktopmode status`）。日志：`journalctl --user -b -t y700-desktopmode`。

## 实现要点

**认设备**（`scan`，udev 自己的分类，不用 KWin 的）：

- 鼠标 = 有 `ID_INPUT_MOUSE`、`_TOUCHPAD` 或 `_POINTINGSTICK` 的节点；键盘 = 有 `ID_INPUT_KEYBOARD`（有字母键）的节点，而且同一台设备上没有鼠标节点。
- 「同一台设备」= 往上找到的 USB 设备（`DEVTYPE=usb_device`），没有就是 HID 设备（蓝牙每次连接一个，在 `/devices/virtual/misc/uhid/` 下）。作者的蓝牙鼠标自带一个键盘节点（侧键），算一个鼠标；带触摸板的键盘也算鼠标（桌面模式本来就不弹屏幕键盘）。
- 任何节点有 `ID_INPUT_JOYSTICK` 的设备整台不算（DualSense 的触摸板不是桌面鼠标）。
- `/devices/virtual/input/input*` 下的一律不算：uinput（RustDesk 的鼠标和键盘、fcitx5 的按键助手、vtouch、ftouch、G9 的克隆）和没有父设备的驱动（触摸屏、笔）。已知软件设备的名字（RustDesk、mouce、fcitx5、y700……）再挡一道，防它哪天有了父设备。
- 为什么不用 KWin 自带的自动平板模式：libinput 给每个带滚轮的键盘都标 POINTER，作者的蓝牙键盘就有，KWin 光连键盘就退出平板模式。

**什么时候切**：

- udev 看到输入设备的 event 节点增删 → `y700-desktopmode-kick`（root）→ `systemd-run --uid=1000` 起一个系统临时单元跑 `y700-desktopmode kick`（以桌面用户）→ 记一个时间戳，再用 `systemd-run --user` 起一个用户临时单元跑 `apply`。udev 的 RUN 必须马上返回，所以每一层都 `--no-block`。
- `apply` 先拿锁（`flock`，同一时间只有一个在切），然后**等 2 秒没有新变化**再切（蓝牙连上时节点一个一个出来、睡醒的键盘断了又连，以最后的状态为准），切完把时间戳记成 `done`。排在锁后面的那些看到 `done` 已经包含自己，什么都不做。
- 登录时用户单元跑一次 `apply --force --login`（等 KWin 最多 90 秒）。

**切到桌面**（`to_desktop`，每一步都是「不是这样才做」，没事可做的一次什么日志都不写）：

1. KWin 平板模式关：kwinrc `[Input] TabletMode=off` 加 `--notify`（KWin 只在收到改动信号时重读；值没变就不发信号，所以值一样但 KWin 不一样时先删再写）。窗口出标题栏、KDE 的桌面行为都跟着它走。
2. 台前调度开着就关：和控制中心磁贴一样，先写 kwinrc `[Script-y700-stage] Active=false`，再调快捷键 `y700-stage-off`；记 `stage-off`，回平板时**只有**这种情况才重新打开。
3. 底边多任务卡片（KWin 特效 `y700-taskswitcher`）：kwinrc `[Plugins] y700-taskswitcherEnabled=false` **再**卸载，记进 `plugins-off`。只卸不改 kwinrc 不行：装别的东西、开系统设置都会让 KWin `reconfigure`，它会把所有 enabled 却没加载的插件重新加载回来。
   左右边缘（KWin 脚本 `y700-edge`，11-26 起）**不卸**，切到它的桌面模式（`edge_mode`）：先写 kwinrc `[Script-y700-edge] Desktop=true`（它加载时读，重新登录、装控制中心时重载都对），再调快捷键 `y700-edge-desktop`（加载着的马上换）。桌面模式下只注册右边缘，滑了调控制中心 `showSide("right")`；控制中心或屏幕键盘在场时照旧让开（KWin 的边缘条会吃掉起点在里面的所有触摸）。照台前调度的做法：脚本写不了配置，所以配置和快捷键两样都要。11-24 那版是把它卸掉、记进 `plugins-off`；那时进的桌面模式，下一次 apply 把它重新打开再切过去。
4. 停 y700-klipper（面板的剪贴板小程序自己跑一份 Klipper，同一个库、同一个历史文件）。
5. 停 y700-shellbar（状态栏、下拉条、Dock、横幅、性能浮层的数字），等它放掉通知服务。**必须在加面板之前**：shellbar 和 plasmashell 的通知小程序都用 libnotificationmanager 抢 `org.freedesktop.Notifications`，抢到就不放、抢不到也不重试。
6. plasmashell 在、布局加载完（`desktops().length ≥ 1`；它先拿 D-Bus 名字后加载布局，这之前 `panels()` 总是 0，这时加面板会多出一个）。没面板就 `loadTemplate("org.kde.plasma.desktop.defaultPanel")`，就是 KDE 新用户的默认底栏。
7. 通知服务 10 秒内没到 plasmashell 手里（在桌面模式下登出又登录：面板和 shellbar 登录时抢，shellbar 可能先抢到）→ 重启 plasmashell 一次。

**回平板**（`to_tablet`）：KWin 平板模式开 → 删掉所有面板 → plasmashell 手里有通知服务或剪贴板就停掉它（它不会主动放）→ 起 shellbar、等它拿到通知服务 → 再起 plasmashell → y700-klipper（等 `org.kde.klipper` 空出来）→ `plugins-off` 里的插件 kwinrc 改回 true 再加载（脚本用 `Scripting.start()`，它重读 kwinrc、只加载没加载的；特效用 `loadEffect`）→ y700-edge 切回平板模式（`Desktop=false`、快捷键 `y700-edge-tablet`）→ `stage-off` 在就把台前调度打开。

**屏幕键盘**（`osk_flag`）：要「不弹」（桌面模式，或连着键盘）就建 `y700-osk.noauto`，否则删。键盘数从 0 变成大于 0（键盘插上或睡醒）而屏幕键盘在场，就叫它 `hide` 一次。键盘那边只拦**自动**弹的三条路；已经弹着的在焦点跳来跳去时照样留着（`!m_shown` 才拦）；`toggle`、`ForceShow`、命令行 `show` 都不拦。每次弹的请求多一次 stat，别的不变。

**不改的东西**：缩放 1.9、标题栏、分屏 `y700-split`、双指长按、屏幕键盘的门、转屏动画、底边上滑的 y700-home（作者这台 `BottomEdge=false`，只剩快捷键）、性能浮层的采样器（数字只在状态栏显示，桌面模式下看不到，采样器照跑，开销很小）。

**`status` 怎么算「现在是哪个」**：平板 = KWin 平板模式开、shellbar 在跑、0 个面板、两个手势插件 kwinrc 开着的都加载着、y700-edge 的 `Desktop` 不是 true（`edge=back`）、`plugins-off` 空、通知服务在 shellbar 手里；桌面 = 平板模式关、shellbar 停着、至少 1 个面板、卡片没加载、y700-edge 加载着且 `Desktop=true`（`edge=right`；没装或作者手动关了就不要求）；别的都是 mixed（切了一半）。屏幕键盘的标志也要对。脚本运行中到底是哪个模式问不出来（KWin 脚本没有 D-Bus），看的是 kwinrc；对不上时 `apply --force` 会再调一次快捷键。

## 有意不做的事（及原因）

- **不用 KWin 自带的自动平板模式**（`TabletMode=auto`）：见上，键盘带滚轮就被当成鼠标。也没法排除 RustDesk。
- **不关 KWin 的虚拟键盘**（`VirtualKeyboard Enabled=false`）：那会把输入法进程停掉，fcitx5 跟着没了，实体键盘打中文也没了。只拦自动弹。
- **控制中心里不加「桌面模式」开关**：要手动关自动切换用 `y700-desktopmode off`。作者要入口再加。
- **右边缘叫出的控制中心用它平常的打开动画，不跟手、不从右边滑进来**：KWin 的触摸边缘只在滑完时通知一声，没有过程，跟手得像顶边下拉条那样自己做一条透明的触摸条、再给控制中心加一套侧滑入场，那是改控制中心的界面，按规矩先出设计稿，作者要再做。
- **鼠标顶到右边不叫控制中心**：边缘的鼠标行为留给 KDE（y700-edge 本来就只管触摸）。
- **不换主题、不动 KDE 面板的内容**：作者说「KDE 的样子原样」。面板是 KDE 默认模板，作者自己改的面板内容会留在布局里，但回平板时面板整个删掉，下次进桌面模式又是默认模板（这一点见「周期性义务」）。
- **不停 RustDesk、不碰它的假设备**。
- **桌面模式下不自动转屏**：KWin 只在平板模式下跟着重力转，这是 KDE 的标准行为。要转屏用控制中心的旋转锁或系统设置。作者觉得要转再说。
- **不做常驻进程**：udev 触发一次跑一次，跑完就退；没有轮询。
- **不处理「鼠标睡着断开」**：作者的蓝牙鼠标 11-24 连着一个多小时没断过（断开重连的是键盘，键盘只影响屏幕键盘）。要是换了会睡着断开的鼠标，会出现「鼠标一睡就回平板」，那时再给「拔掉」加长一点的等待。

## 踩坑（根因）

1. **通知服务谁先抢到就是谁的**：libnotificationmanager 注册 `org.freedesktop.Notifications` 时带 ReplaceExisting + DontAllowReplacement，抢不到不重试。所以 shellbar 要先停再加面板；回平板要先停 plasmashell（面板删了它也不放）再起 shellbar；登录时两边抢，抢错了只能重启 plasmashell。`org.kde.klipper` 同理（y700-klipper 名字被占就直接退出）。
2. **KWin `reconfigure` 会把 enabled 的插件加载回来**：只 `unloadScript` / `unloadEffect`，装一次别的东西手势就回来了，界面变成 mixed。要连 kwinrc 一起改。
3. **plasmashell 先拿名字后加载布局**：刚起来时 `panels().length` 是 0，这时 `loadTemplate` 会给已经有面板的布局再加一个。等 `desktops().length ≥ 1`。
4. **`evaluateScript` 的回复是 busctl 的 `s "1\n"`**，出错时是一段文字。用正则取开头的数字，取不到算失败。
5. **kwinrc 写同一个值不发改动信号**：`TabletMode` 值没变但 KWin 那边不一样（以前不带 `--notify` 写过）时，先 `--delete --notify` 再写。
6. **台前调度的开关在 kwinrc，脚本自己写不了配置**：照磁贴的做法，先写 `Active` 再调快捷键；恢复要记「是我关的」，不然要么回不来、要么把作者自己关的打开。
7. **udev 的 RUN 不能久跑**，也不能直接以用户身份碰会话总线：两层 `systemd-run --no-block`。
8. **锁的文件描述符会被起的程序继承走**：`apply` 拿着 `flock` 的 fd 9 去起服务，起来的程序带着 fd 9 一直活着，锁就再也不放，之后每次切换都等锁 180 秒然后放弃（11-24 第二次跑测试床撞上：测试床的假 systemctl 直接派生 plasmashell、shellbar）。真机上服务由 systemd 起，本来继承不到，但 `svc` 一律 `9>&-`，不靠这个运气。
9. **测试床**：测试床自己的 dbus-daemon 只放行 `org.kde.ActivityManager` 一个可激活服务（kded6 带着 bluedevil，会去改真蓝牙适配器的开关；屏幕键盘、门户也不要）。它比测试 KWin 先起来，要 `dbus-update-activation-environment` 把显示环境传给它，不然 kactivitymanagerd 找不到显示、abort，plasmashell 一直起不来（11-24 第一次跑撞上）。假 sysfs 里的 `subsystem` 是悬空链接，判断「已经有了」要用 `-L` 不能用 `-e`。
10. **卸掉 y700-edge 连「显示桌面」也没了**（11-26 发现）：控制中心的「显示桌面」磁贴调的快捷键 `y700-show-desktop` 是 y700-edge 注册的，11-24 那版桌面模式把整个脚本卸了，磁贴点了没反应；顶边下拉条又跟 shellbar 一起停了，手指连控制中心都打不开。改成脚本留着、只换模式，两样都回来了。
11. **认 y700-edge 装没装要照 KWin 的找法**：先 `XDG_DATA_HOME`（默认 `~/.local/share`），再 `XDG_DATA_DIRS`。测试床的 `XDG_DATA_HOME` 是它自己的目录，作者装的脚本是经 `XDG_DATA_DIRS` 找到的；写死 `~/.local/share` 的话测试床里永远是「没装」，测不到。

## 测试

```sh
bash tests/classify.sh                     # 任何用户，1 秒，CLASSIFY_OK
sudo bash tests/dm-bed.sh /tmp/dm-bed-out  # root，平板上，约 5 分钟，DMBED_OK；日志和截图在 /tmp/dm-bed-out
```

测试床（`dm-bed.sh`）：隔离的 HOME、XDG 目录和会话总线，无头 KWin（没有任何输入设备），真 plasmashell、shellbar、y700-klipper（用一个假的 `systemctl --user` 起停）；kwinrc 照作者那台开着手势、台前调度和平板模式。y700-edge 用本仓这份（`DM_EDGE` 可换），放在测试床自己的 `XDG_DATA_HOME`，KWin 先找到它。边缘滑动用 ftouch（`DM_FTOUCH`，每次现编），落到一个假控制中心（`fake-cc.py`，在测试床总线上冒充 `fyi.y700.ControlCenter`，签名和真的一样，只记 `back` / `showSide` 调用，进 `fake-cc.log`）。所以要整个 `linux/` 的这几处一起拷到平板：`desktopmode/`、`controlpanel/y700-control-center/kwin-script/`、`gesture/tests/ftouch/`、`gesture/tests/ts-app.py`。剧本：

- t1 没鼠标：平板界面，左右边缘都是返回；
- t2 插鼠标：桌面（面板、通知在 plasmashell、卡片卸了、kwinrc 关了、y700-edge 在桌面模式、台前调度关了）：右边缘滑 = `showSide right`、左边缘滑什么都没有，开着一个 `y700-control-center` 窗口时右边缘让开、关了又回来，「显示桌面」快捷键还在；再 `reconfigure` 一次卡片不回来；y700-edge 卸了重载，一加载就是桌面模式；`notify-send` 到 plasmashell；
- t2u 从 11-24 那版留下的桌面模式升级（y700-edge 卸着、kwinrc 关着、在 `plugins-off` 里、没有 `Desktop`）：status 仍算桌面，下一次 apply 把它打开、切到桌面模式，右边缘能叫控制中心；
- t3 拔鼠标：回平板，台前调度回来，左右边缘又都是返回；
- t4 只连键盘：不切，shellbar 和 plasmashell 的 pid 不变，屏幕键盘标志在；
- t5 来回插拔：只切一次；
- t6 `off` / `on`；
- t7 登录时没鼠标、布局里留着面板：删面板回平板；
- t7m 登录时有鼠标、shellbar 先抢到通知：重启 plasmashell 拿回来。

结果见「部署记录」。

## 体检

`y700-checklist`「桌面模式」：跑 `y700-desktopmode status`，0 → OK（现在是哪个、几个鼠标几个键盘），1 → WARN（该是哪个、现在各部分的状态、怎么重切），2 → INFO 正在切，3 → INFO 没登录。桌面模式下「状态栏与 dock」「底边上滑手势」改成 OK「按设计关着/停着」，「控制中心手势」OK 说明右边缘叫控制中心、顶边下拉和左右返回关着；y700-edge 没加载两种模式都 WARN（桌面模式下的说法是「右边缘叫不出控制中心」）。「台前调度」关着时注明是桌面模式关的。自测 `tools/y700-checklist-selftest.py` S57a–l。

## 周期性义务

- [ ] plasma-workspace、plasma-desktop 升级后：在平板上跑一遍 `tests/dm-bed.sh`（默认面板模板的名字、`evaluateScript`、通知服务的抢法都可能变）。
- [ ] kwin-wayland 升级后：同上（`TabletModeManager`、`Scripting.start()` 的行为）。
- [ ] 改了 shellbar、y700-klipper、屏幕键盘的单元名或 D-Bus 名：改切换器开头的常量，跑测试床。
- [ ] 改了控制中心的 D-Bus（`showSide`、`back` 的名字或参数）或 y700-edge 的快捷键名：改 y700-edge、切换器的 `edge_mode` 和测试床里的 `fake-cc.py`，跑测试床。
- [ ] 新装了别的 KWin 手势插件、要它在桌面模式下也收起：加进 `to_desktop` 的插件列表，跑测试床。
- [ ] 作者在桌面模式下改过面板、想留着：现在回平板会删掉，要留就得改成把面板配置存起来再删（还没做）。

## 卸载

root 跑 `sh /usr/local/src/y700-desktopmode/install.sh --remove`：先回平板界面（桌面模式关掉的都打开、面板删掉），kwinrc `[Input] TabletMode` 删掉回 KWin 默认，删屏幕键盘标志、文件和 `~/.config/y700-desktopmode`。没登录时只改 kwinrc；布局里留着的面板要手动删（右键 → 编辑模式 → 删除面板）。屏幕键盘的改动不用卸：没有标志就和以前一样。

## 部署记录

- **11-24 17:3x 测试床**：平板上 `tests/classify.sh` `CLASSIFY_OK`，`tests/dm-bed.sh` `DMBED_OK`（第四次跑；前三次撞上踩坑 9 的显示环境、踩坑 8 的锁继承，以及切换器启动时就把假设备树路径解析死、来回插拔时第一个进程一直看旧树——真机上是固定的 `/sys` 不受影响，已改成每次扫描再解析）。截图看过：鼠标在时底下是 KDE 默认面板、窗口带标题栏；回平板时顶上是我们的状态栏。切换耗时：到桌面约 1.5 s，回平板约 0.9 s（不算 2 秒的等待）。
- 屏幕键盘的改动在平板的临时副本里编译通过（`3e55ba1`）。
- **11-24 17:39 装上真机**（作者批方案：「照做」）。分两步：先装新键盘（`linux/osk` 原来的装法），重启键盘进程，17:39:44 起跑的是新二进制（二进制里的 `y700-osk.noauto` 是 UTF-16 存的，`grep -a` 直接搜 ASCII 搜不到）；再 root 跑 `sh install.sh`：`classify.sh` 过、`INSTALL_OK`，装完立刻核对一次，当时连着蓝牙鼠标，1691 ms 切到 KDE 桌面，`status` 对得上（`notifications=plasmashell`、`osk-noauto=yes`）。装之前 KWin 自己的 `tabletMode` 已经是 false（自动模式看到了鼠标），所以窗口标题栏本来就有，变的是状态栏、Dock、手势、面板。
  - 17:42:59 root 手动跑一次 `y700-desktopmode-kick`（模拟 udev）：2 秒后 17:43:01 apply 跑完、重写 `mode`，没变化所以不写日志——`journalctl -b -t y700-desktopmode` 空着是正常的，只有真切换才有行。
  - 新体检（`8b5d6ad`，旧的备份成 `/usr/local/bin/y700-checklist.bak-20261124-dm`）：「桌面模式」OK（1 个鼠标、0 个键盘），「状态栏与 dock」「控制中心手势」「多任务卡片」按设计停着 OK，「剪贴板」由 plasmashell 管着 OK，「台前调度」OK，「旧二进制」OK。唯一 WARN 是内核 2 行 vblank timeout，在 15:46:43，比装早两个小时，跟这里无关。
  - 等作者真机验收：连鼠标、拔鼠标、只连键盘、重启以后。
- **11-26 右边缘叫出控制中心**（作者：「在桌面模式下，控制面板应该可以右侧侧滑呼出才对」，`3725d3f`）。
  - 测试床：平板上 `CLASSIFY_OK`、`DMBED_OK`。没白过：假控制中心的日志里 t1 两次 `back ts-kate`、t2 和 t2u 四次 `showSide right`、t3 两次 `back plasmashell`；KWin 日志里 y700-edge 的模式切换、控制中心窗口在时右边缘让开再回来、「显示桌面」最小化 1 个窗口，都有。
  - 14:5x 装上真机（当时连着鼠标，在桌面模式）。备份：`/root/y700-edge.bak-20261126-edge`、`/root/cc-kwin-script.bak-20261126-edge`、`/root/y700-desktopmode-src.bak-20261126-edge`、`/usr/local/bin/y700-desktopmode.bak-20261126-edge`、`/usr/local/bin/y700-checklist.bak-20261126-edge`。新 kwin-script 拷到 `~user/.local/share/kwin/scripts/y700-edge`（属主 user）和镜像 `/usr/local/src/y700-control-center/kwin-script`（当时没加载，不用先 unload）；切换器从 `/usr/local/src/y700-desktopmode` 跑 `install.sh`：`CLASSIFY_OK`、`INSTALL_OK`，apply 把 11-24 那版留下的状态迁了过来——`plugins-off` 只剩 `y700-taskswitcher`，`y700-edgeEnabled=true`、`Desktop=true`，`isScriptLoaded` true，快捷键里有 `y700-edge-desktop`、`y700-edge-tablet`、`y700-show-desktop`，KWin 日志 `y700-edge: loaded, desktop mode`、`right edge (control centre) on`；`status` 是 `edge=right`。没重启控制中心、状态栏、KWin。
  - 新体检：「控制中心手势」OK（右边缘向内滑叫出控制中心那句），「桌面模式」OK。两条 WARN 跟这次无关：KWin 还映射着被升级替换掉的库、pipewire 几个进程跑着升级前的旧二进制（主线查过：是 11-26 14:36 那次 PackageKit 升级带来的，下次重启或重登就好；这两样都不归这里动）。
  - 改了 y700-edge 的义务（主 README「显示桌面」那段）：15:07 熄屏、没有实验单元时跑，测试用私有仓 `linux/dock/tests/` 拷到平板 `/root/dm-docktests/tests`（`/usr/local/src/y700-dock` 是 11-14 的旧床）。`acttile.sh` `FAIL=0`、`SBBED_OK`，a1 状态栏亮度 107、a2b 15，和 11-01 一样。`tray.sh` `FAIL=1`：从 t0 起 29 条（没有托盘项也读出 1 个格子、格子高 60/84 对不上等），**跟这次改动无关**——把旧 y700-edge（备份）`unshare -m` 绑回去再跑，还是这 29 条，只有闪烁的提醒圆点读数不同。`tray.sh` 跟 11-14 那版一字不差，之后控制中心加过台前调度、分屏、新加坡代理磁贴，像是 `tray-look` 的布局假设过时了；不归这条线，转给了主线。两次的记录在平板 `/root/sb-tray`、`/root/dm-sb-tray-old`（看完可删）。
  - 等作者真机验收：桌面模式下右边缘向内滑、左边缘不出东西、控制中心「显示桌面」、拔鼠标后两边又是返回。
