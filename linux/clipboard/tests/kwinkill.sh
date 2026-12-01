#!/bin/sh
# desktop/clipboard/tests/kwinkill.sh [BIN] (root, Gen5 11-15): does y700-klipper leave when KWin dies (48c3e59)?
# A throwaway headless KWin with its own runtime dir, D-Bus, HOME and config: nothing of the real session, and the
# real session's y700-klipper is never looked up by name (only the PID this script started is measured or killed).
# BIN (default: the installed one) runs with QT_WAYLAND_RECONNECT=1, as Plasma sets it; KWin gets SIGKILL (a crash).
# Before 48c3e59 BIN stays up and spins a core (KSystemClipboard's thread polls a hung-up wl_display); after it, Qt
# exits non-zero and in the real session the unit's Restart=on-failure starts a fresh one.
# Last line: KWINKILL_EXITED <exit code>, or KWINKILL_SPINNING <cpu ticks in 5 s> (BIN is then killed), or KWINKILL_FAIL.
set -u
BIN=$(readlink -f "${1:-/usr/local/libexec/y700-klipper}"); U=$(getent passwd 1000 | cut -d: -f1)
[ -x "$BIN" ] || { echo "KWINKILL_FAIL no $BIN"; exit 1; }
T=$(mktemp -d /tmp/y700-kwinkill-XXXXXX)
mkdir -p "$T/config" "$T/data" "$T/run" "$T/cache" "$T/home"
cat > "$T/inner.sh" <<'IN'
set -u
BIN=$1; SOCK=y700-kwinkill-$$
kwin_wayland --virtual --no-lockscreen --width 1280 --height 800 --socket $SOCK > /dev/null 2>&1 &
KPID=$!
i=0; while [ ! -S "$XDG_RUNTIME_DIR/$SOCK" ]; do i=$((i+1)); [ $i -gt 80 ] && { echo "KWINKILL_FAIL kwin"; exit 1; }; sleep 0.25; done
sleep 1.5
WAYLAND_DISPLAY=$SOCK QT_QPA_PLATFORM=wayland QT_WAYLAND_RECONNECT=1 "$BIN" > /dev/null 2>&1 &
P=$!
sleep 3
kill -0 $P 2>/dev/null || { wait $P; echo "KWINKILL_FAIL $BIN left before the kill ($?)"; kill $KPID; exit 1; }
busctl --user list --no-pager 2>/dev/null | grep -q '^org\.kde\.klipper ' && echo "kwinkill: org.kde.klipper is on the bed's bus"
kill -KILL $KPID
i=0; while kill -0 $P 2>/dev/null && [ $i -lt 12 ]; do i=$((i+1)); sleep 0.25; done
if ! kill -0 $P 2>/dev/null; then wait $P; echo "KWINKILL_EXITED $?"; exit 0; fi
t0=$(awk '{ print $14 + $15 }' /proc/$P/stat); sleep 5
if ! kill -0 $P 2>/dev/null; then wait $P; echo "KWINKILL_EXITED $? (after more than 3 s)"; exit 0; fi
t1=$(awk '{ print $14 + $15 }' /proc/$P/stat); kill -KILL $P
echo "KWINKILL_SPINNING $((t1 - t0)) ticks in 5 s (100 a second is one core)"
IN
chown -R $U:$U "$T"; chmod 700 "$T/run"
sudo -u $U env -i HOME="$T/home" PATH=/usr/local/bin:/usr/bin:/bin LANG=C.UTF-8 XDG_RUNTIME_DIR="$T/run" \
    XDG_CONFIG_HOME="$T/config" XDG_DATA_HOME="$T/data" XDG_CACHE_HOME="$T/cache" \
    timeout 60 dbus-run-session -- sh "$T/inner.sh" "$BIN" 2>/dev/null
rm -rf "$T"
