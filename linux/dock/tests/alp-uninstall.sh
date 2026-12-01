# sb-bed scenario (11-23, run by applongpress-run.sh): the app grid's 「卸载」 (qml/AppGrid.qml, src/uninstall.cpp)
# against stand-ins (fake-pk.py for PackageKit and the polkit agent, the fixture's pkcheck and flatpak):
#   画板    deb taking two packages along, the password box: 取消 first (nothing removed), then 卸载: the grid under
#           the box while PackageKit waits for it (Bottom layer), the agent given an activation token, the package
#           removed, the icon gone
#   计算器  deb, the password refused (PackageKit error 48): the icon stays
#   闹钟    deb whose file no package owns: refused before anything runs; a tap beside the box closes it
#   文件管理 a removal that would take plasma-desktop along: refused as a part of the desktop; the back key closes it
#   视频    system flatpak (no password on this tablet): flatpak uninstall --system
#   看图    user flatpak: flatpak uninstall --user
#   终端    a user copy over a deb's file: PackageKit asked by the deb's file, the user copy to the trash after
#   拼图    a Steam game: handed to Steam at once (its uninstall URL), no dialog, the grid goes after the toast
# The dialog's 卸载 is found by its red, 取消 is its mirror about the screen's middle.
. "$SB_APPS/alp-lib.sh"
D=$SB_APPS/apps
red() {   # red SHOT: RX RY of the dialog's 卸载, or a failure
    xy=$(findcol "$1" ff4a4a 648 150 952 850)
    [ -n "$xy" ] || { fail "no 卸载 button in $1"; RX=800; RY=40; return 1; }
    RX=${xy% *}; RY=${xy#* }
}
opengrid
# 画板: 取消
menu y700t-huaban 4 0 pin/desktop/hide/uninstall
btn 3 4 1.0
sbexpect "uninstall plan y700t-huaban: ok, 2 more packages, password yes"
sbexpect "appgrid dialog ok y700t-huaban"
shot u01-dialog
red u01-dialog
tp $((1600 - RX)) "$RY"
grep -q 'RemovePackages \[1,' "$PKLOG" && fail "取消 removed something"
# 画板: 卸载
menu y700t-huaban 4 0 pin/desktop/hide/uninstall
btn 3 4 1.0
sbexpect "appgrid dialog ok y700t-huaban"
tp "$RX" "$RY" 0.5
sbexpect "appgrid layer bottom"
shot u02-auth
sleep 1.8
sbexpect "appgrid layer top"
sbexpect "uninstall y700t-huaban: done"
grep -q 'agent org.freedesktop.packagekit.package-remove token [1-9]' "$PKLOG" || fail "the polkit agent got no activation token"
grep -q 'RemovePackages \[1, \["y700t-huaban;2.1;arm64;fixture"\], true, false\]' "$PKLOG" || fail "no removal of y700t-huaban"
[ -e "$D/deb/y700t-huaban.desktop" ] && fail "y700t-huaban.desktop still there"
shot u03-gone
# now row 0: 便签 词典 地图 翻译 计算器 看图 浏览器 闹钟 拼图 软件中心, row 1: 视频 文件管理 系统设置 音乐 终端
# 计算器: the password refused
menu y700t-jisuanqi 4 0 pin/desktop/hide/uninstall
btn 3 4 1.0
sbexpect "uninstall plan y700t-jisuanqi: ok, 0 more packages, password yes"
shot u04-dialog
red u04-dialog
tp "$RX" "$RY" 2.2
sbexpect "uninstall y700t-jisuanqi: PackageKit error 48"
sbexpect "appgrid uninstall y700t-jisuanqi failed"
[ -e "$D/deb/y700t-jisuanqi.desktop" ] || fail "y700t-jisuanqi.desktop gone after a refused password"
shot u05-refused
# 闹钟: no package owns it
menu y700t-naozhong 7 0 pin/desktop/hide/uninstall
btn 3 4 1.0
sbexpect "uninstall plan y700t-naozhong: no: noowner"
sbexpect "appgrid dialog blocked y700t-naozhong noowner"
shot u06-noowner
tp 800 60
# 文件管理: would take plasma-desktop along
menu org.kde.dolphin 1 1 unpin/desktop/hide/uninstall
btn 3 4 1.0
sbexpect "uninstall plan org.kde.dolphin: no: core"
shot u07-core
back
# 视频: a system flatpak, with its two quick actions
menu fyi.y700t.Shipin 0 1 pin/desktop/hide/uninstall
sbexpect "appgrid menu fyi.y700t.Shipin (flatpak, 2 actions,"
btn 3 4 1.0
sbexpect "uninstall plan fyi.y700t.Shipin: ok, 0 more packages, password no"
shot u08-flatpak
red u08-flatpak
tp "$RX" "$RY" 1.0
sbexpect "uninstall fyi.y700t.Shipin: done"
grep -q '^flatpak uninstall --system -y fyi.y700t.Shipin$' "$CALLS" || fail "no flatpak uninstall --system of fyi.y700t.Shipin"
# row 1 now: 文件管理 系统设置 音乐 终端
# 看图: a user flatpak
menu fyi.y700t.Kantu 5 0 pin/desktop/hide/uninstall
btn 3 4 1.0
sbexpect "uninstall plan fyi.y700t.Kantu: ok, 0 more packages, password no"
shot u09-kantu
red u09-kantu
tp "$RX" "$RY" 1.0
sbexpect "uninstall fyi.y700t.Kantu: done"
grep -q '^flatpak uninstall --user -y fyi.y700t.Kantu$' "$CALLS" || fail "no flatpak uninstall --user of fyi.y700t.Kantu"
# row 0 now: 便签 词典 地图 翻译 计算器 浏览器 闹钟 拼图 软件中心 文件管理, row 1: 系统设置 音乐 终端
# 终端: the user's copy over the deb's file
menu y700t-zhongduan 2 1 pin/desktop/hide/uninstall
btn 3 4 1.0
sbexpect "uninstall plan y700t-zhongduan: ok, 0 more packages, password yes"
shot u10-shadow
red u10-shadow
tp "$RX" "$RY" 2.4
sbexpect "uninstall y700t-zhongduan: done"
grep -q "SearchFiles \[4, \[\"$D/deb/y700t-zhongduan.desktop\"\]\]" "$PKLOG" || fail "PackageKit not asked by the deb's own file"
[ -e "$D/user/y700t-zhongduan.desktop" ] && fail "the user copy of y700t-zhongduan still there"
# 拼图: Steam
menu y700t-pintu 7 0 pin/desktop/hide/uninstall
sbexpect "appgrid menu y700t-pintu (steam,"
btn 3 4 0.4
sbexpect "uninstall y700t-pintu: handed to Steam"
sbexpect "launch y700t-pintu: /usr/bin/true steam://uninstall/123"
shot u11-steam
sleep 2
sbexpect "appgrid closed in"
say "pk: $(grep -c CreateTransaction "$PKLOG") transactions, calls: $(wc -l < "$CALLS")"
