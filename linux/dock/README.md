# linux/dock：状态栏、Dock、应用网格、通知横幅（y700-shellbar）

> **2026-11-24 起只在私有仓维护**：作者定了不再兼容无极、不再跟 Y700-linux 合并。这份从 Y700-linux `gen5` `645047a` 原样搬来，只把路径换成了私有仓的（`linux/…`）；下面写到无极（wuji）、两台共用、Y700-linux 的地方是搬家前的记录，以后改不用再管无极上能不能跑。

两台共用。Gen5 写的（2026-10-22 起），wuji 原来在 `linux/stage/` 有一份 11-04 公开版的拷贝，2026-11-11 起装着；2026-11-13 三方合并成这一份（提交 `02a4788`）：结构用 Gen5 现在的，wuji 加的功能搬到这个结构上。说明主要在各文件头里，这里只是索引。

## 文件

| 文件 | 装到 | 作用 |
|---|---|---|
| `y700-shellbar/`（`src/`、`qml/`、`CMakeLists.txt`） | `/usr/local/bin/y700-shellbar`、`/usr/local/share/y700-shellbar/qml` | 一个进程管顶上的状态栏、底部 Dock、应用网格（`AppGrid.qml`；长按菜单和卸载见下面「「全部应用」长按菜单」，卸载在 `src/uninstall.cpp`）、通知横幅（`Banners.qml`）、性能数字（`HudLine.qml`、`HudWidget.qml`，数字来自 `linux/games/hud/`）、台前调度时的背景、状态栏上的后台应用图标和它们的菜单（`src/background.cpp`、`qml/TrayMenu.qml`，见下面「状态栏的后台应用」）。启动后它就是会话的通知服务（从 plasmashell 的通知小程序手里接过 `org.freedesktop.Notifications`）。编译时把控制中心的 `src/wlblur.cpp`、`src/tray.cpp` 一起编进来（仓里优先用旁边 `../controlpanel/y700-control-center/` 那份，没有才用平板上的 `/usr/local/src/y700-control-center`） |
| `y700-shellbar.service` | 桌面用户的 `~/.config/systemd/user/` | 随会话启动 |
| `y700-shellbar.desktop` | `/usr/local/share/applications/`（隐藏） | 让 KWin 给它 `org_kde_plasma_window_management`（任务列表要用） |
| `y700-dnd-toggle.desktop` | `/usr/local/share/applications/`（隐藏） | Magic Keyboard 的 fn+F6（Sleep 键）切换勿扰 |
| `y700-shellbar/install.sh` | — | root 在平板上跑。会停掉并关掉控制中心的下拉条 `y700-cc-pull.service`（由 shellbar 接管）。要先装过控制中心（编译用它的模糊代码，见仓库根 README「控制中心」一节）、`qt6-base-private-dev` 和 `qml6-module-qtquick-effects`。`--no-start` 只装不启动 |
| `rom-report.md` | — | Dock 照着做的 vivo OriginOS 测量结果（尺寸、时长、曲线），只有名字和数字 |
| `design/` | — | 设计稿。拖动排序的可交互稿在这里，Gen5 这边还没定（`Y700-linux:docs/gen5-merge.md` 第 7 节第 5 条） |
| `tests/` | 不装 | 平板上跑的测试和截图（`shots/` 里有九张带桌面壁纸，它们的许可单列在 `NOTICE.md`）；`hud-keys.sh` 在电脑上就能跑。`sb-bed.sh` 是无头 KWin 测试床，`liftout.sh` 测从 Dock 拖出分屏（要 `SB_SPLIT` 指向 `../split/y700-split`），`dockw.sh` 连转 20 次屏、每次量 Dock、状态栏、下拉条的窗口是不是和屏一样宽（`7ecbad5` 修的那种转屏后 Dock 偏到一边；要带 `SB_SCALE`）。测试床的 `HOME` 是桌面用户真的家目录，但 `XDG_CONFIG_HOME`、`XDG_DATA_HOME` 指到它自己的临时目录：拖动排序、长按菜单改的 `pinned`、`hidden` 都写在那里，不碰真会话的。`sbtray.sh` 测状态栏的后台应用（假托盘项 `fake-sni.py`、假应用单元、假 `y700-appquit`，约 80 秒，步骤见文件头）。`applongpress-run.sh` 测「全部应用」的长按菜单（见下面那一节；`alp-menu.sh`、`alp-uninstall.sh` 两个场景，共用 `alp-lib.sh`，`fake-pk.py` 是假 PackageKit） |
| `tests/status/` | 不装 | 状态栏右边那几样（电池、Wi-Fi、蓝牙、键盘鼠标电量，`src/status.cpp`）的测试。`run.sh` 单独编 `status.cpp`（配 `probe.cpp`，只要 Qt6 Core + DBus），起一条私有总线、`fake-bus.py` 在上面装 UPower、NetworkManager、BlueZ，再一步步改属性：显示的东西要跟着变，不显示的变化（电池和充电器自己的对象、DisplayDevice 的 EnergyRate、别的热点的信号、NetworkManager 的 Connectivity、设备的 RSSI）一次调用都不许有。不碰会话和真的系统总线，哪台机器都能跑；`bash run.sh <旧的 src 目录>` 拿旧代码对照。`live.sh [秒]` 是 root 在平板上数正在跑的 shellbar 在真系统总线上发了多少调用 |
| `collect-icons.sh`、`probe.sh` | 不装 | 收集应用图标、探测窗口信息的小工具 |

## 状态栏的后台应用（Gen5 写的，2026-11-15）

起因：Steam 关了窗口还在后台跑，Dock 上看不出来，上滑多任务也看不到。原来 Plasma 面板的托盘里有它的图标、能右键退出，面板换成这个 Dock 以后就没地方退了。Gen5 这边定的：「把状态栏搞成类似 macOS 那样」，照一份拍板的可交互稿做（稿子不放仓里）。

- **放哪**：状态栏右边系统那排（Wi-Fi、蓝牙、电池）左边空 20 px 起，从右往左排，最新的在最左。一格 36×28，彩色图标 16×16；按着、菜单开着时底下一块 32×24、圆角 12 的灰底。
- **谁有图标**（`src/background.cpp` 文件头写得最全）：
  1. 应用自己的托盘项（StatusNotifierItem：Telegram、Claude 那种），用它自己的图标。输入法这种 `Category=SystemServices` 的、`Passive` 的不放。
  2. 没有托盘项的应用（Steam 那种），下面几条都满足才用它的桌面图标代一个：它在桌面用户 `app.slice` 下有应用单元（Dock、Plasma、flatpak 起的应用都在这里），单元名对得上一个显示的 `.desktop`；没有窗口满 10 秒；自己没有托盘项。只靠随系统启动（`@autostart.service`）的单元、这次开机从没出过窗口的不算（geoclue 那种代理程序永远没窗口）。
  - 单元列表靠 inotify 盯 `app.slice` 目录，窗口来自 Dock 的任务模型，10 秒只用一个定时器：没有应用起停、没有开关窗口时这里什么都不跑。
- **点图标**：弹菜单（macOS 那样，状态栏下面 34 px，从图标那里长出来）。应用自己的菜单原样列出；它的菜单里没有「打开」类的项（「显示应用」「打开 Telegram」「Show window」算，「打开设置」不算）就加我们的「打开 <名字>」，没有「退出」类的就加我们的「退出 <名字>」。点外面关，点别的图标直接换过去，再点自己的图标也关。真鼠标（Magic Mouse）左键点一样。
  - 我们的「打开」：托盘项先 `Activate`，应用不理（或 1 秒没回音）再用 Dock 的方式起它；没托盘项的直接用 Dock 的方式。
  - 我们的「退出」：菜单一开就先问 `y700-appquit --plan menu-<PID>_<窗口 PID…>`，点的时候按答案办：能退就起 `y700-appquit@menu-….service`（多任务卡片划走用的同一个，`../gesture/taskswitcher/appquit.py`，Steam 是请它自己关、Electron 整家子一起），图标变淡，最多等 20 秒；Steam 里有游戏在跑，这一行换成「Steam 里有游戏在跑，先退出游戏」；随系统启动的换成「「<名字>」随系统启动，这里不退出」。应用自己的退出项点了也一样变淡。
  - 控制中心的「后台应用」没动，两边各开各的菜单。
- **数字**：尺寸、颜色、动效时长和曲线都照稿子，写在 `qml/StatusBar.qml`、`qml/TrayMenu.qml` 里。和稿子不一样的只有一处：菜单宽度按最长那行算（180 到 320），稿子是死的 180。「Steam · 没有窗口，在后台跑」13 px 的字就有 167 px，放不进稿子两边各留 20 以后的 140。
- **有意不做**：
  - 应用菜单项自带的小图标不显示（稿子里没有）。
  - 熄屏时托盘这边也一直听着（控制中心是面板开着才听）：不然亮屏那一下图标是旧的。熄屏开销见「测过」。
  - shellbar 起来时就已经没窗口的随系统启动程序不算，等它出过一次窗口再算：分不清它是应用还是服务。
  - 在图标上往下拉还是拉出通知中心、控制中心，只有不拉（移动不到 24 px）才算点。
  - 没窗口的应用的「打开」测试床里不点：它会在真的用户管理器里起应用（`sb-bed.sh` 文件头）。
- **周期性义务**：
  - [ ] 改了 `../controlpanel/y700-control-center/src/tray.cpp`（托盘主机）：控制中心和 shellbar 两边都要编、都要装，再跑一遍 `tests/sbtray.sh`。
  - [ ] 装 shellbar 时 `/usr/local/libexec/y700-appquit` 也得是 11-15 以后的（认 `--plan` 和 `menu-`）。旧的不认：菜单里的「退出」点了只变淡，20 秒后日志 `still there 20 s after 退出`，什么都没退。Gen5 的体检（`../../tools/y700-checklist.py`「状态栏与 dock」）会报这一条，也报跑着的 shellbar 没占 `org.kde.StatusNotifierHost-<pid>`；自测是 `y700-checklist-selftest.py` 的 S22m–q。
- **坑**（根因）：
  - 菜单里的点按用 `TapHandler`，不用 `MouseArea`：`MouseArea` 只跟第一根手指，测试床那根一直按着的手指（真机上搭在屏上的手指也一样）会把点按抢走。
  - `tests/ts-app.py` 的窗口在任务模型里叫 `python3`，对不上桌面 id（11-10 就记过，`rundot.sh` 文件头）：测「关了窗口 10 秒后出图标」要在测试床里起真的 Dolphin。第一次用 ts-app 测，图标在窗口还开着时就出来了。
  - 行列表的绑定和 `Timer.running` 的绑定都跟着 `menuLoading` 变，谁先算不一定：拿 `slow.running` 判断会在同一轮里先算出一行「正在读取…」。改成计时器到点才置的 `loadSlow`。
  - 我们自己加的行（打开、退出）没有 `on`、`sub` 字段，`modelData.on || modelData.sub` 是 `undefined`，赋给 `bool` 属性就报 `Unable to assign [undefined] to bool`：要写 `!!(…)`。

## 「全部应用」长按菜单（Gen5 写的，2026-11-23）

起因：原来在「全部应用」里长按图标是直接固定到 Dock。Gen5 这边要的是「长按弹出一个菜单，卸载、删除、固定到 Dock 这样子」。照一份拍板的可交互稿做（稿子不放仓里），定下来的是：一排图标按钮照 vivo 桌面，带应用自己的快捷操作，按钮字 13 号；删除只拿掉图标，能撤销、能恢复；卸载走系统正规渠道，每次弹密码框。

- **长按（或右键）**：图标浮到压暗、模糊的网格上面，菜单从图标那里长出来（默认在图标上面，上面放不下就放下面）。上面几行是应用自己的快捷操作（`.desktop` 的 `Actions`，有 `Name[zh_CN]` 用中文），点了就起它、关网格。下面一排按钮：「加到 Dock」或「移出 Dock」、「加到桌面」、「删除」，能卸载的再加「卸载」。
- **加到桌面**（同一天后加的，Gen5 这边要「长按还能加到桌面」）：把应用的 `.desktop` 文件拷一份到 `~/Desktop`（Plasma 桌面显示的就是这个文件夹），加上可执行位：Plasma 对桌面上不可执行的 `.desktop` 会先问信不信任，原有的启动器也都是可执行的。网格上还是一个图标：扫描本来就把 `~/Desktop` 里同 id、或者 Exec 和已有应用一样的文件当成那个应用的拷贝（CarPlay 那种）。已经在桌面上的（按同一条规则认），按钮变灰、写「已在桌面」，点了只提示一句。拷不过去提示「没加上，原因在日志里」，日志 `desktop <id>: could not copy its .desktop file there`；成功是 `desktop <id>: added`。
- **删除**：只把图标从网格上拿掉，记在 `~/.config/y700-shellbar/hidden`（和 `pinned` 一样一行一个 id）。应用照样装着，Dock 上固定的照样在。底下提示「已删除“…”的图标　撤销」4 秒；过了以后，最后一行下面有「已删除的图标（N）」，点开列表点一行放回。
- **卸载**（`src/uninstall.h` 文件头写得最全）：先弹确认框，先显示「检查中」，再写清会连带删掉哪几个包、会不会弹密码框；点「卸载」才动。
  - deb：走 PackageKit（Discover 用的同一个系统服务）。按应用的 `.desktop` 文件查出属于哪个包（SearchFiles），先模拟一遍看要连带删什么（不要密码），再真删；PackageKit 问 polkit，polkit 弹会话自己的密码框（polkit-kde-agent）。弹框前先给密码框一个激活令牌，它才能到最前面；框在的时候网格退到 Bottom 层（日志 `appgrid layer bottom` / `top`）。会连带删掉桌面组件的不做（`CORE` 名单：Plasma、KWin、SDDM、NetworkManager、Tailscale、sudo、systemd 这些），查不到属于哪个包的也不做，框里直接说原因。
  - flatpak：`flatpak uninstall --system|--user -y <应用>`。系统装的要问 polkit 的 `org.freedesktop.Flatpak.app-uninstall`，Ubuntu 的规则给 sudo 组的用户免密码（Gen5 上 `pkcheck` 实测答 0）。
  - Steam 游戏：交给 Steam（`steam://uninstall/<游戏号>`），由 Steam 自己的对话框问、自己删。提示出完网格就关，免得挡住 Steam 的框。
  - 卸完：图标从网格、Dock、已删除列表一起拿掉。用户自己 `~/.local` 里的拷贝盖着系统文件的：删的是系统那个包，那份拷贝挪进回收站（它的 Exec 已经没了）。
- **关**：点菜单外面，或返回键（Esc），先关最上面那层（对话框、菜单），再按一次关网格。
- **数字**：照稿子，写在 `qml/AppGrid.qml` 里。菜单宽至少 168，按最长那行快捷操作和按钮个数算（按钮一个 80 宽、左右共留 12，四个按钮的菜单 332 宽），快捷操作一行 48 高，按钮栏 68 高；确认框 304 宽、圆角 30；遮罩 200 ms，提示进 150 ms、出 200 ms；都乘系统动画速度 k。
- **有意不做**：
  - 应用信息、分身（vivo 桌面的菜单里有）：Gen5 这边拍板的方案里没有。
  - snap、Chrome 网页应用（PWA）、我们自己装在 `/usr/local` 的、只在桌面（`~/Desktop`）上的，不给「卸载」：snap 不走 PackageKit 的 apt 后端，PWA 要 Chrome 自己卸（`chrome://apps`），我们自己的东西各有各的 install.sh。
  - 不另开免密码的 root 通道。卸载只走 PackageKit、flatpak、Steam 自己的路，要密码时永远是系统的框问人；我们的进程看不到密码，也不替人输。
  - 菜单不接键盘（方向键选项）：平板以触摸为主。
  - 密码框在的时候网格只退到 Bottom 层：要是后面还开着应用窗口，网格会被它盖住。不影响输密码，框一直在最前面。
  - Steam 卸完游戏，它的 `.desktop` 有时还留着（Steam 自己的事），图标就还在网格上，用「删除」拿掉。
  - 要密码的 flatpak（不在 sudo 组的账号）提示还是「正在卸载…」，不会变成「等你输密码」：flatpak 命令行不报这个状态。
  - 没有搜索框、没有分页（以前就没有）。
  - 菜单里没有「移出桌面」：在桌面上删那个图标就行（Plasma 自己的菜单，进回收站）。
  - 桌面文件夹认死 `~/Desktop`（`src/apps.cpp` 的 `appDirs()`，扫描一直这么认），不读 `XDG_DESKTOP_DIR`：Gen5 上它就是 `~/Desktop`。桌面文件夹改过名的机器（比如中文的「桌面」）要改那一行。
- **周期性义务**：
  - [ ] 改了 `qml/AppGrid.qml`、`src/apps.*`、`src/uninstall.*`：root 在平板上跑 `tests/applongpress-run.sh`（约 3 分钟，要 `alp-menu=ok alp-uninstall=ok`）。装在别的前缀的版本用 `SB_BAR=<那个 y700-shellbar>`。
  - [ ] 新机器：`qml6-module-qtquick-effects` 要装（网格的模糊用它，install.sh 会查）。
  - [ ] 真机上的卸载要人在：密码框要人自己输，测试不替输。
- **坑**（根因）：
  - 测试床里 Dock 只有抽屉加两个默认固定的应用，比真桌面窄、在屏中间，抽屉按钮在 x 720 左右。第一次照真桌面点 x 560，网格没打开。
  - 场景按颜色找「撤销」（提示里的蓝字）：容差 32 时，旁边白字边上带蓝的像素比「撤销」自己的还多，取平均落在白字上，点不中。改成容差 24、取中位数。
  - 菜单、列表、提示里的点按用 `TapHandler`（按钮 ReleaseWithinBounds，底板 WithinBounds 挡住穿透），不用 `MouseArea`：同上一节，测试床那根一直按着的手指会把 `MouseArea` 的点按抢走。
  - 场景用一个合成触摸设备从头用到尾（经 fifo 喂），开头先在壁纸上点一下：新起的设备第一下会丢。
  - 平板上 `/tmp` 是 tmpfs、家目录是另一个盘：`/tmp` 下的文件挪回收站进的是 `/tmp/.Trash-<uid>`，`applongpress-run.sh` 跑完只把它挪进去的那一份清掉。

## 两台不同的地方

- 状态栏和 Dock 的防烧屏位移只在 `/proc/device-tree/compatible` 有 `lenovo,wuji` 时开（`Shell.oledPanel`，wuji 是 OLED）；Gen5 的 LCD 上位移是 0。
- wuji 加的功能都在：文件拖到 Dock 图标上用那个应用打开、按住 600 ms 先分屏（要分屏脚本的 `y700-split-next` 快捷键）、拖动时 Dock 不收（拖动一开始就叫出 Dock 的是 `../gesture/longpress/`，它经 D-Bus 调 `dragging()`；没装它的话只有 Dock 本来就在的时候能拖上去，比如桌面上）；在应用里长按 Dock 图标往上拖出 Dock，图标跟手、要开的那半边亮框，松手就在那半边分屏打开（11-13 晚，要 `y700-split-next-left`，固定的和最近用的都行，桌面上不触发）；固定的应用长按拖动换顺序（wuji 原来的做法，Gen5 照 vivo Dock 重做的稿子定了再换）。
- 在应用里从底边上滑：wuji 两段（第一下只叫出 Dock），Gen5 一段。这个在 `../gesture/` 的多任务卡片里按 `compatible` 定，`DOCKFIRST=1/0` 可以改。

## 测过

- Gen5：日常在用。合并后的这份在 Gen5 的 `/tmp` 里编过（cmake）、`qmllint` 过改到的 QML、每个脚本 `bash -n`。11-13 晚并进拖出分屏后又在 Gen5 的 `/tmp` 里 `qmllint` 过一次（0 个错误）。
- Gen5，2026-11-14：装上真会话的就是这份（`gen5` 分支 `343587b`，连同 `../split/`；当天晚些时候又装了 `../gesture/longpress/`，见下一条）。装前在 Gen5 的 sb-bed（缩放 1）跑过 `tests/look.sh`、`splitpick.sh`、`liftout.sh`（右半边、左半边）和一次手动的拖动排序（Dolphin 从第 6 个挪到第 4 个），都过、没有 QML 报错。跑的时候发现合并（`af1e195`）把跟手的 `PointHandler` 放在了按钮外面那层 `Item` 上：按钮的 `TapHandler`（WithinBounds）按下就独占这个触点、不再往外传，那个 `PointHandler` 从来没启动过，所以拖出分屏和拖动排序在合并版里都不灵。`866921d` 把它挪回按钮里、`TapHandler` 旁边（wuji 原来就是这样）；松手时先收拖出、再收排序，因为排序一改列表 Dock 就当场重建图标，这个按钮跟着没了，后面的代码够不着（`win is not defined`）。装上后体检的「分屏就绪」「Dock 动效」「状态栏与 dock 就绪」都 OK。真机上手指拖出、排序、拖文件还要 Gen5 这边试。
- Gen5，2026-11-14 晚：装了叫出 Dock 的 `../gesture/longpress/`（ts-bed 测过右键那一半）。拖动时它调 `dragging()` 这一半测试床测不到（没有 shellbar，合成触摸也起不了真的拖放），要真机拖一次文件，看 shellbar 日志里有没有拖动开始和放下的记录。Gen5 这边 11-14 夜里用手指试过：拖文件时 Dock 出来、停在 Telegram 图标上分屏（日志 `drag started` → `split open org.telegram.desktop` → `drag ended`）；从 Dock 拖出 wiliwili 松在左半边（`split open cn.xfangfang.wiliwili left`）、Claude 松在右半边都对；没有 QML 报错，KWin 没断。拖动排序这次没留下记录（`~/.config/y700-shellbar/pinned` 没生成），真机排序还算没试过。
- Gen5，2026-11-14 白天：装了 PR #1 合并后 wuji 改的两笔，`7ecbad5`（锚定的窗口由 KWin 定宽，不再绑 `Screen.width`）和 `281ecc5`（横幅的模糊跟着滑动走）。装的是 `gen5` 的 `28675a0`，这里的代码和 `main` 一样。装前在 sb-bed（842x527，缩放 1.9）跑了 `tests/dockw.sh`（连转 20 次，新版旧版都 21/21）、`curtain.sh`、`dnd.sh`，都过。装上后服务没重启过，日志里没有 QML 报错，体检「状态栏与 dock 就绪」「Dock 动效」「Dock 玻璃」「分屏就绪」都 OK；真会话横屏 1600x1002 下状态栏、下拉条都和屏一样宽。横幅的模糊跟不跟手要真手指划一下，还没试。
- Gen5，2026-11-15：状态栏只重读变了的那一样（`src/status.cpp`）。原来 UPower、NetworkManager、BlueZ 任何对象有属性变化，电池、Wi-Fi、蓝牙、键盘鼠标电量四样全读一遍，熄屏也读。电池和充电器自己的对象每次刷新都变（EnergyRate、UpdateTime），后台开着的 Steam 每 2 秒叫 UPower 刷新一次，热点的信号强度也一直在跳。
  - Gen5 熄屏、Steam 在后台，一分钟（`tests/status/live.sh`）：改前 UPower 96 次（12 次 EnumerateDevices、60 次 GetAll、24 次 Get）、NetworkManager 40 次、BlueZ 10 次；改后 0 / 0 / 0。
  - 现在：电量、充电状态、Wi-Fi 格数直接从信号里取，不回头读；键盘鼠标只在它们自己的对象变了、有设备加减、或者某个设备的 Type 变了时才重新列一遍；NetworkManager 只认 PrimaryConnection、PrimaryConnectionType 和当前连接的 SpecificObject（换热点）；蓝牙只认适配器的 Powered 和设备的 Connected。
  - `tests/status/run.sh` 在 Gen5 上 18 项全过；拿改前的代码跑，显示的值都对，但 9 步多发了调用。装上后用测试探针连真系统总线读了一次（电量、充电、Wi-Fi、蓝牙都和系统一致），体检「状态栏与 dock 就绪」OK，日志没有 QML 报错。键盘、鼠标电量这一路真机没试（当时没连 Magic Keyboard），是假总线上测的。
  - 改之前的程序备份在 Gen5 的 `/usr/local/bin/y700-shellbar.bak-20261115`。
- Gen5，2026-11-15 早上：状态栏的后台应用（上面一节）。
  - 测试床：`tests/sbtray.sh` `SBBED_OK`（假托盘项四个上栏、输入法不上；每种菜单的行、点「显示应用」和应用自己的「退出」、点外面关、点别的图标换；测试床里起的 Dolphin 关窗 10 秒后出图标，不早不晚；`--plan` 说有游戏时「退出」变成提示、说能退时起 `y700-appquit@menu-…`；单元没了图标走）。截图对过稿子的位置和尺寸。`../gesture/tests/test-appquit.py` 97 项全过。
  - 装上真会话（从仓的拷贝跑 `y700-shellbar/install.sh`，`y700-appquit` 单独换）：通知服务还在 shellbar 手里，日志没有 QML 报错，认出了一个带托盘项的应用。
  - 熄屏 300 秒，只数 shellbar 进程：单核 0.017 %、每秒醒 0.61 次（同一天早些时候 30 分钟那次是 0.058 % / 1.83 次，当时 Steam 开着、状态栏还没改重读）。托盘一直听着没看出多花。
  - 没试的：真 Steam 那一路（当时没开 Steam；测试床用的是假单元加 Dolphin）；真手指点真应用的菜单。
  - 改之前的程序和 QML 备份在 Gen5 的 `/usr/local/bin/y700-shellbar.bak-20261115b`、`/usr/local/share/y700-shellbar/qml.bak-20261115b`、`/usr/local/libexec/y700-appquit.bak-20261115b`。
- Gen5，2026-11-23：「全部应用」长按菜单（上面一节）。
  - 测试床（缩放 1，1600x1002）：`tests/applongpress-run.sh` 两个场景都 `SBBED_OK`，没有 QML 报错。`alp-menu.sh`：浏览器的两个快捷操作、点第一个起它并关网格；便签加到 Dock 再移出（`pinned` 跟着变）；网页应用、系统设置没有「卸载」；地图删除后点「撤销」放回，再删一次从「已删除的图标」列表放回；点菜单外面换到别的图标、返回键先关菜单再关网格。`alp-uninstall.sh`：deb 先取消（什么都没删）再卸载（网格退到 Bottom 层、密码框拿到令牌、连带的两个包一起删）、密码被拒（图标留着）、查不到属于哪个包、会连带删掉桌面组件，系统和用户两种 flatpak，用户拷贝盖着 deb 的，Steam 游戏；共 14 个 PackageKit 事务、7 次替身调用。截图对过稿子（图标都是测试用的色块）。
  - 装上真会话（从仓的拷贝跑 `y700-shellbar/install.sh`）：shellbar 和 plasmashell 都在跑，日志没有 QML 报错。这次没留旧程序的备份，回退就从上一笔提交跑 install.sh。
  - 没试的：真手指长按、真应用的菜单，真卸载一个 deb（要人输密码）、真 flatpak、真 Steam。缩放 1.9 的测试床没跑。wuji 上没编过、没装过。
  - 同一天后加的「加到桌面」：测试床两个场景照旧 `SBBED_OK`（按钮栏多了一个，场景里的按钮位置跟着改了）。`alp-menu.sh` 新加的一步：便签「加到桌面」，测试床自己的桌面文件夹里出现一份可执行、和原文件一字不差的拷贝；2 秒重扫以后网格上还是一个便签，再长按按钮变灰的「已在桌面」，点了只提示；词典在桌面上有一份换了名字、Exec 一样的拷贝，一打开菜单就是「已在桌面」。截图看过。装上真会话：shellbar 在跑、plasmashell 在跑、日志没有 QML 报错。真会话的 `~/Desktop` 没往里加过东西，真手指没点过。
- wuji：装的是合并前那份；合并后的没在 wuji 上编过、装过。
