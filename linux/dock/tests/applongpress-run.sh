#!/bin/sh
# applongpress-run.sh [OUT] (11-23): the app grid's long-press menu (qml/AppGrid.qml; README「全部应用」长按菜单) in the
# headless bed (sb-bed.sh), two scenarios: alp-menu.sh (the menu, quick actions, 加到 / 移出 Dock, 加到桌面, 删除 with its
# undo and the 「已删除的图标」 list, closing it) and alp-uninstall.sh (卸载 by every channel). SB_BAR=BIN for another build (one
# installed under its own prefix, as sb-bed.sh says), else the installed one. SB_SCALE / SB_SIZE as for sb-bed.sh
# (the scenarios' coordinates are for the default 1600x1002).
# The bed's shellbar knows only the fixture apps made here (SB_APPS: 16 made-up apps in DIR/apps, coloured placeholder
# icons, Exec /usr/bin/true), so the screenshots show none of the tablet's own apps and a launch starts nothing.
# 卸载 runs against stand-ins only: PackageKit and the KDE polkit agent are fake-pk.py on the bed's own bus, pkcheck
# and flatpak are DIR/bin's scripts, first on the shellbar's PATH. Nothing is removed from the tablet and no password
# box comes up. The one thing that leaves /tmp's bed: the user copy 终端's uninstall moves to the trash goes to
# /tmp/.Trash-UID (Qt's trash for a file on another disk than home); this script takes it out again.
# Root; nothing touches the screen, so it can run while the tablet is in use. About three minutes.
set -u
HERE=$(cd "$(dirname "$0")" && pwd); U=$(getent passwd 1000 | cut -d: -f1); UID1=$(id -u "$U")
OUT=${1:-/home/$U/applongpress}
TR=/tmp/.Trash-$UID1; [ -d "$TR" ] && TR0=1 || TR0=0
D=$(mktemp -d /tmp/y700-alp-XXXXXX)
trap 'rm -rf "$D"' EXIT

# app DIR ID NAME COLOR [EXEC] [MORE]: a fixture app (DIR under apps/), its icon a coloured rounded square
app() {
    printf '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 96 96"><rect width="96" height="96" rx="22" fill="%s"/><circle cx="48" cy="48" r="20" fill="#ffffff" fill-opacity="0.85"/></svg>\n' "$4" > "$D/icons/$2.svg"
    printf '[Desktop Entry]\nType=Application\nName=%s\nExec=%s\nIcon=%s\n%b' "$3" "${5:-/usr/bin/true $2}" "$D/icons/$2.svg" "${6:-}" > "$D/apps/$1/$2.desktop"
}
stage() {
    rm -rf "${D:?}"/apps "$D"/icons "$D"/run
    mkdir -p "$D"/apps/user "$D"/apps/ours "$D"/apps/deb "$D"/apps/flatpak "$D"/apps/flatpak-user "$D"/apps/snap \
             "$D"/apps/desktop "$D"/icons "$D"/run "$D"/bin
    # sorted by name (pinyin): 便签 词典 地图 翻译 画板 计算器 看图 浏览器 闹钟 拼图 | 软件中心 视频 文件管理 系统设置 音乐 终端.
    # No colour near the dialog's red (#ff4a4a) or the toast's blue (#579cf8): the scenarios find those two by colour
    app ours y700t-bianqian 便签 '#e5c03a'
    app deb y700t-cidian 词典 '#2bb5a0'
    app snap y700t-ditu 地图 '#4caf50'
    app user y700t-fanyi 翻译 '#8e6cf0' '/usr/bin/true --profile-directory=Default --app-id=fixtureapp'
    app deb y700t-huaban 画板 '#f39a2b'
    app deb y700t-jisuanqi 计算器 '#7d8a99'
    app flatpak-user fyi.y700t.Kantu 看图 '#c158dc' '' 'X-Flatpak=fyi.y700t.Kantu\n'
    app deb google-chrome 浏览器 '#a1704a' '/usr/bin/true --browser' \
        'Actions=new-window;new-private-window;\n\n[Desktop Action new-window]\nName=New Window\nName[zh_CN]=新窗口\nExec=/usr/bin/true --new-window\n\n[Desktop Action new-private-window]\nName=New Incognito Window\nName[zh_CN]=新的无痕窗口\nExec=/usr/bin/true --incognito\n'
    app deb y700t-naozhong 闹钟 '#9ccc65'
    app user y700t-pintu 拼图 '#e85d9a' '/usr/bin/true steam://rungameid/123'
    app deb org.kde.discover 软件中心 '#34495e'
    app flatpak fyi.y700t.Shipin 视频 '#ff8a65' '' \
        'X-Flatpak=fyi.y700t.Shipin\nActions=play;next;\n\n[Desktop Action play]\nName=播放 / 暂停\nExec=/usr/bin/true --play\n\n[Desktop Action next]\nName=下一首\nExec=/usr/bin/true --next\n'
    app deb org.kde.dolphin 文件管理 '#5c6b7a'
    app deb systemsettings 系统设置 '#6d7f8c'
    app flatpak fyi.y700t.Yinyue 音乐 '#b0794e' '' 'X-Flatpak=fyi.y700t.Yinyue\n'
    app deb y700t-zhongduan 终端 '#3a3f44'
    app user y700t-zhongduan 终端 '#3a3f44' '/usr/bin/true --user-copy'   # the user's own copy over the deb's file
    app desktop y700t-cidian-desk 词典 '#2bb5a0' '/usr/bin/true y700t-cidian'   # 词典 on the desktop under another name
    A=$D/apps/deb
    cat > "$D/pk.json" <<EOF
{"authms": 1500,
 "files": {"$A/y700t-cidian.desktop": "y700t-cidian;1.0;arm64;fixture",
           "$A/y700t-huaban.desktop": "y700t-huaban;2.1;arm64;fixture",
           "$A/y700t-jisuanqi.desktop": "y700t-jisuanqi;1.0;arm64;fixture",
           "$A/google-chrome.desktop": "y700t-browser;1.0;arm64;fixture",
           "$A/org.kde.dolphin.desktop": "y700t-files;1.0;arm64;fixture",
           "$A/y700t-zhongduan.desktop": "y700t-zhongduan;1.0;arm64;fixture"},
 "remove": {"y700t-huaban;2.1;arm64;fixture": ["huaban-data;2.1;all;fixture", "libhuaban3;2.1;arm64;fixture"],
            "y700t-files;1.0;arm64;fixture": ["plasma-desktop;6.4;arm64;fixture"]},
 "fail": {"y700t-jisuanqi;1.0;arm64;fixture": 48}}
EOF
    install -m 755 "$HERE/fake-pk.py" "$D/fake-pk.py"
    install -m 644 "$HERE/alp-lib.sh" "$D/alp-lib.sh"   # the two scenarios' helpers
    # pkcheck as the tablet's polkit answered (11-23): removing a package wants the password (2), a system flatpak's
    # uninstall does not (0: Ubuntu's rule for the sudo group), anything else is no (1)
    cat > "$D/bin/pkcheck" <<'EOF'
#!/bin/sh
echo "pkcheck $*" >> "$(dirname "$0")/../run/calls.log"
case " $* " in
    *" org.freedesktop.packagekit.package-remove "*) exit 2 ;;
    *" org.freedesktop.Flatpak.app-uninstall "*) exit 0 ;;
esac
exit 1
EOF
    # flatpak uninstall --user|--system -y REF: the fixture's exported file of REF deleted (what the real export does)
    cat > "$D/bin/flatpak" <<'EOF'
#!/bin/sh
D=$(cd "$(dirname "$0")/.." && pwd)
echo "flatpak $*" >> "$D/run/calls.log"
[ "$1" = uninstall ] && [ "$3" = -y ] || { echo "flatpak stand-in: only uninstall --user|--system -y REF" >&2; exit 1; }
case $2 in --user) dir=$D/apps/flatpak-user ;; --system) dir=$D/apps/flatpak ;; *) exit 1 ;; esac
f=$(grep -l "^X-Flatpak=$4\$" "$dir"/*.desktop 2>/dev/null | head -n 1)
[ -n "$f" ] || { echo "error: $4 not installed" >&2; exit 1; }
rm -f "$f"; echo "Uninstalled $4"
EOF
    chmod 755 "$D/bin/pkcheck" "$D/bin/flatpak"
    chown -R "$U:$U" "$D"
}

rc=0; res=
for s in alp-menu alp-uninstall; do
    stage
    SB_APPS="$D" sh "$HERE/sb-bed.sh" "$HERE/$s.sh" "$OUT/$s" > "$D/bed.out" 2>&1; r=$?
    mkdir -p "$OUT/$s"; cp "$D/run/pk.log" "$OUT/$s/pk.log" 2>/dev/null; cp "$D/run/calls.log" "$OUT/$s/calls.log" 2>/dev/null
    grep -E 'SBBED|alp:' "$D/bed.out"
    [ $r = 0 ] || rc=1
    res="$res $s=$([ $r = 0 ] && echo ok || echo FAIL)"
done
# the user copy alp-uninstall.sh moved to the trash: only that file and its .trashinfo, the folders only if we made them
rm -f "$TR"/files/y700t-zhongduan.desktop* "$TR"/info/y700t-zhongduan.desktop*.trashinfo 2>/dev/null
[ $TR0 = 1 ] || { rmdir "$TR"/files "$TR"/info "$TR"/expunged "$TR" 2>/dev/null || true; }
chown -R "$U:$U" "$OUT" 2>/dev/null
echo "applongpress:$res"
exit $rc
