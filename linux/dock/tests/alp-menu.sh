# sb-bed scenario (11-23, run by applongpress-run.sh, which makes the fixture apps): the app grid's long-press menu
# (qml/AppGrid.qml). A long press opens the app's menu: its own quick actions, then 加到 / 移出 Dock, 加到桌面 (已在桌面),
# 删除, and 卸载 only for the kinds that have one (deb, flatpak, steam; alp-uninstall.sh does that one). A quick action
# runs its Exec line and closes the grid; the Dock buttons change the pinned file; 加到桌面 puts an executable copy of
# the app's file in the desktop dir; 删除 takes the icon off the grid only (the
# hidden file), and the toast's 撤销 or the 「已删除的图标」 list after the last row puts it back; a tap beside the menu
# or the back key closes the menu and not the grid, the back key again the grid.
# Sorted by name: row 0 便签 词典 地图 翻译 画板 计算器 看图 浏览器 闹钟 拼图, row 1 软件中心 视频 文件管理 系统设置 音乐 终端.
. "$SB_APPS/alp-lib.sh"
opengrid
shot m01-grid
# 0 short touch tap on an icon launches the app and closes the grid, never opening the long-press menu
mark tap
tp $(ic 0 0) 0.9
sbexpect "launch y700t-bianqian: /usr/bin/true y700t-bianqian"
sbexpect "appgrid closed in"
sbreject "appgrid menu "
opengrid
# 1 浏览器: two quick actions (Name[zh_CN]); pinned by default, so 移出 Dock; a deb, so 卸载. The first action runs
menu google-chrome 7 0 unpin/desktop/hide/uninstall
sbexpect "appgrid menu google-chrome (deb, 2 actions,"
shot m02-menu
row 0
sbexpect "appgrid qa google-chrome"
sbexpect "launch google-chrome: /usr/bin/true --new-window"
sbexpect "appgrid closed in"
# 2 便签 (ours: no 卸载): 加到 Dock, then 移出 Dock
opengrid
menu y700t-bianqian 0 0 pin/desktop/hide
btn 0 3
sbexpect "appgrid pin y700t-bianqian"
has "$PIN" y700t-bianqian || fail "加到 Dock: y700t-bianqian not in $PIN"
shot m03-pinned
menu y700t-bianqian 0 0 unpin/desktop/hide
btn 0 3
has "$PIN" y700t-bianqian && fail "移出 Dock: y700t-bianqian still in $PIN"
# 2b 便签 加到桌面: an executable copy of its file in the desktop dir (the fixture's, never the real ~/Desktop), then
# 已在桌面 (dimmed; a tap only says so). After the rescan (2 s) the grid still has one 便签: the later steps' positions
# depend on it. 词典 has a launcher there under another name with its Exec (applongpress-run.sh): 已在桌面 from the start
menu y700t-bianqian 0 0 pin/desktop/hide
btn 1 3
sbexpect "appgrid desktop y700t-bianqian"
sbexpect "desktop y700t-bianqian: added"
DK=$SB_APPS/apps/desktop/y700t-bianqian.desktop
[ -x "$DK" ] || fail "加到桌面: no executable y700t-bianqian.desktop in the desktop dir"
cmp -s "$SB_APPS/apps/ours/y700t-bianqian.desktop" "$DK" || fail "加到桌面: the copy is not the app's file"
sleep 2.5
menu y700t-bianqian 0 0 pin/ondesktop/hide
shot m03b-ondesktop
btn 1 3
sbexpect "appgrid ondesktop y700t-bianqian"
# the kinds without 卸载: a snap, a Chrome web app, the system's own
menu y700t-fanyi 3 0 pin/desktop/hide
sbexpect "appgrid menu y700t-fanyi (pwa,"
back
menu systemsettings 3 1 pin/desktop/hide
sbexpect "appgrid menu systemsettings (core,"
back
# 3 地图 (snap) 删除: gone from the grid, in the hidden file; the toast's 撤销 brings it back
menu y700t-ditu 2 0 pin/desktop/hide
btn 2 3 0.9
sbexpect "appgrid hide y700t-ditu"
has "$HID" y700t-ditu || fail "删除: y700t-ditu not in $HID"
shot m04-hidden
xy=$(findcol m04-hidden 579cf8 500 870 1100 940)
if [ -n "$xy" ]; then
    mark undo; say "undo at $xy"
    tp $xy 0.9
    sbexpect "appgrid unhide y700t-ditu"
    has "$HID" y700t-ditu && fail "撤销: y700t-ditu still in $HID"
else
    fail "no 撤销 on the toast (m04-hidden)"
fi
shot m05-undone
# 4 删除 again; after the toast the pill under the last row, its list, a tap on the row puts the icon back
menu y700t-ditu 2 0 pin/desktop/hide
btn 2 3
sleep 4.2
shot m06-pill
mark list
tp 800 $((72 + 2 * 140 + 30))
sbexpect "appgrid hidden list (1) at"
shot m07-list
l=$(tail -n +$((SBMARK + 1)) "$SBLOG" | grep "appgrid hidden list" | tail -n 1); g=${l##* at }
LX=${g%%,*}; g=${g#*,}; LY=${g%% *}; g=${g#* }; LW=${g%x*}
tp $((LX + LW / 2)) $((LY + 42 + 24)) 0.9
sbexpect "appgrid unhide y700t-ditu"
has "$HID" y700t-ditu && fail "放回: y700t-ditu still in $HID"
shot m08-restored
# 5 a tap beside the menu closes it (the next long press opens another), the back key the menu, then the grid
menu y700t-cidian 1 0 pin/ondesktop/hide/uninstall
tp 800 900
menu y700t-huaban 4 0 pin/desktop/hide/uninstall
mark back
back
menu y700t-cidian 1 0 pin/ondesktop/hide/uninstall
sbreject "appgrid closed in"
back
mark back2
back
sbexpect "appgrid closed in"
sbreject "appgrid uninstall"
wins
