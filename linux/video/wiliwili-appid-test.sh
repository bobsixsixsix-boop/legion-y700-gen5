#!/bin/sh
# wiliwili-appid-test.sh [BIN] (root, Gen5 11-15): which Wayland app_id does wiliwili give its window?
# wiliwili-wayland-app-id.patch sets cn.xfangfang.wiliwili, the name of the installed desktop file; without it KWin
# has no desktop file for the window and the keyboard gate (desktop/osk/kwin-gate) drops every touch on it.
# A throwaway headless KWin (own runtime dir, D-Bus session) and a throwaway HOME (logged out, no proxy): nothing of
# the running session is touched. BIN (default /usr/local/bin/wiliwili) runs 15 s with WAYLAND_DEBUG=1; the
# set_app_id requests it sent are counted.
#   PASS  it asked for cn.xfangfang.wiliwili
#   FAIL  anything else (Gen5 11-15: the build before the patch sends no set_app_id at all)
set -u
BIN=$(readlink -f "${1:-/usr/local/bin/wiliwili}"); U=$(getent passwd 1000 | cut -d: -f1)
[ "$(id -u)" = 0 ] || { echo "FAIL: run as root"; exit 2; }
[ -x "$BIN" ] || { echo "FAIL: $BIN not executable"; exit 2; }
T=$(mktemp -d /tmp/y700-appid-XXXXXX); mkdir -p "$T/run" "$T/home"; chmod 755 "$T"; chmod 700 "$T/run"; chown -R $U:$U "$T"
sudo -u $U env -i HOME="$T/home" PATH=/usr/local/bin:/usr/bin:/bin LANG=C.UTF-8 XDG_RUNTIME_DIR="$T/run" \
    XDG_CONFIG_HOME="$T/home/.config" XDG_CACHE_HOME="$T/home/.cache" XDG_DATA_HOME="$T/home/.local/share" \
    timeout 60 dbus-run-session -- sh -c '
kwin_wayland --virtual --no-lockscreen --no-global-shortcuts --width 1600 --height 2560 --socket y700-appid > /dev/null 2>&1 &
K=$!; i=0; while [ ! -S "$XDG_RUNTIME_DIR/y700-appid" ]; do i=$((i+1)); [ $i -gt 60 ] && { echo "kwin did not start"; exit 1; }; sleep 0.25; done
sleep 1
cd "$HOME"; XDG_SESSION_TYPE=wayland WAYLAND_DISPLAY=y700-appid WAYLAND_DEBUG=1 timeout 15 "$0" > /dev/null 2> "$HOME/wl.txt"
grep -a -o "set_app_id(\"[^\"]*\")" "$HOME/wl.txt" | sort | uniq -c > "$HOME/ids.txt"
kill $K; wait $K' "$BIN" > /dev/null 2>&1   # wait: a KWin still exiting writes its qmlcache after the rm
ids=$(cat "$T/home/ids.txt" 2>/dev/null); rm -rf "$T"
echo "set_app_id requests: ${ids:-none}"
case "$ids" in *'set_app_id("cn.xfangfang.wiliwili")'*) echo PASS ;; *) echo FAIL; exit 1 ;; esac
