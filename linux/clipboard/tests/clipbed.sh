#!/bin/sh
# clipbed.sh OUT (root, 11-14): copy in Chrome, paste in Konsole, inside a throwaway headless KWin. Own runtime dir,
# D-Bus, HOME and config: nothing of the real session (its clipboard included) is touched. Chrome gets the owner's
# desktop-entry flags and a throwaway profile. Copy with Ctrl+A Ctrl+C in a textarea holding "echo y700-clip-ok",
# paste with Ctrl+Shift+V into `read` in Konsole, which writes the line to OUT/got.txt. clipwatch logs every
# clipboard change to OUT/watch.txt (mime types only, it never reads the data).
#   CLIP_KILL=1      Chrome is closed after the copy, before Konsole starts (the owner's 11-14 case)
#   CLIP_KEEPER=BIN  started before the copy (y700-klipper); its log is OUT/keeper.log, ends with its exit code
#                    after a SIGTERM (0: it left cleanly, through Klipper's destructor)
#   CLIP_EXTRA="K=V ..."   more environment for everything in the bed (QT_LOGGING_RULES=org.kde.klipper*=true)
# Last line: CLIPBED_PASTED or CLIPBED_NOT_PASTED. Without a keeper and with CLIP_KILL=1 it is NOT_PASTED: that is
# the bug, and the control that the bed reproduces it.
set -u
OUT=$(readlink -m "$1"); U=$(getent passwd 1000 | cut -d: -f1); HERE=$(cd "$(dirname "$0")" && pwd)
FI=/usr/share/plasma-wayland-protocols/fake-input.xml
XD=/usr/share/wayland-protocols/staging/ext-data-control/ext-data-control-v1.xml
CHROME=/usr/bin/google-chrome
[ -x $CHROME ] || { echo "CLIPBED_FAIL no $CHROME"; exit 1; }
mkdir -p "$OUT"; rm -f "$OUT"/*
T=$(mktemp -d /tmp/y700-clipbed-XXXXXX)
mkdir -p "$T/config" "$T/data" "$T/run" "$T/bin" "$T/cache" "$T/home"
( cd "$T/bin" && wayland-scanner client-header $FI fake-input.h && wayland-scanner private-code $FI fake-input.c \
  && cc -O2 -I. -o clipkeys "$HERE/clipkeys.c" fake-input.c -lwayland-client \
  && wayland-scanner client-header $XD ext-data-control-v1.h && wayland-scanner private-code $XD ext-data-control-v1.c \
  && cc -O2 -I. -o clipwatch "$HERE/clipwatch.c" ext-data-control-v1.c -lwayland-client ) || { echo "CLIPBED_FAIL build"; exit 1; }
printf '<!doctype html><textarea autofocus style="position:fixed;inset:0;width:100%%;height:100%%;font-size:40px">echo y700-clip-ok</textarea>\n' > "$T/page.html"
cat > "$T/inner.sh" <<'IN'
set -u
T=$1; OUT=$2; CHROME=$3; SOCK=y700-clipbed-$$
env KWIN_WAYLAND_NO_PERMISSION_CHECKS=1 KWIN_SCREENSHOT_NO_PERMISSION_CHECKS=1 \
    kwin_wayland --virtual --no-lockscreen --width 1280 --height 800 --socket $SOCK > "$OUT/kwin.log" 2>&1 &
KPID=$!
trap 'kill $KPID 2>/dev/null; pkill -P $$ 2>/dev/null' EXIT
i=0; while [ ! -S "$XDG_RUNTIME_DIR/$SOCK" ]; do i=$((i+1)); [ $i -gt 80 ] && { echo "CLIPBED_FAIL kwin"; exit 1; }; sleep 0.25; done
sleep 1.5
export WAYLAND_DISPLAY=$SOCK QT_QPA_PLATFORM=wayland
shot() { spectacle -b -n -f -o "$OUT/$1.png" >/dev/null 2>&1 || echo "shot $1 failed" >> "$OUT/kwin.log"; }
# history size only ("as N"), never the entries
hist() { [ -n "${CLIP_KEEPER:-}" ] && echo "clipbed history $1: $(busctl --user call org.kde.klipper /klipper org.kde.klipper.klipper getClipboardHistoryMenu 2>&1 | awk '$1 == "as" { print $1, $2; next } { print substr($0, 1, 160) }')" >> "$OUT/keeper.log"; }
"$T/bin/clipwatch" 80 > "$OUT/watch.txt" 2>&1 &
if [ -n "${CLIP_KEEPER:-}" ]; then
    : > "$OUT/keeper.log"
    ( "$CLIP_KEEPER"; echo "clipbed: keeper exited $?" ) >> "$OUT/keeper.log" 2>&1 &
    sleep 3
    busctl --user list --no-pager 2>&1 | awk '$1 == "org.kde.klipper" { print "clipbed: org.kde.klipper owned by", $3 }' >> "$OUT/keeper.log"
fi
$CHROME --user-data-dir="$T/chrome" --no-first-run --no-default-browser-check \
    --password-store=basic --ozone-platform=wayland --enable-wayland-ime --wayland-text-input-version=3 \
    --enable-features=WebRtcPipeWireCamera "file://$T/page.html" > /dev/null 2>&1 &
sleep 12; shot 1-chrome
printf 't 640 400\ns 500\nkd 29\nk 30\nk 46\nku 29\ns 800\n' | "$T/bin/clipkeys"
sleep 1
hist "after copy"
if [ -n "${CLIP_KILL:-}" ]; then
    pkill -f "user-data-dir=$T/chrome"; sleep 3
    pgrep -f "user-data-dir=$T/chrome" > /dev/null && echo "clipbed: chrome still running" >> "$OUT/kwin.log"
    echo "clipbed: chrome closed $(date +%T.%N | cut -c1-12)" >> "$OUT/watch.txt"
    hist "after chrome closed"
fi
( WAYLAND_DEBUG=1 konsole --separate --nofork -e sh -c 'IFS= read -r l; printf "%s\n" "$l" > "$1"; sleep 1' sh "$OUT/got.txt" 2>&1 \
  | grep -aE 'wl_data_(device|offer)' | cut -c1-200 > "$OUT/konsole-wl.txt" ) &
sleep 6; shot 2-konsole
printf 't 640 400\ns 500\nkd 29\nkd 42\nk 47\nku 42\nku 29\ns 1000\n' | "$T/bin/clipkeys"
shot 3-pasted
printf 'k 28\ns 500\n' | "$T/bin/clipkeys"
sleep 2
if [ -n "${CLIP_KEEPER:-}" ]; then pkill -TERM -f "^$CLIP_KEEPER"; sleep 2; fi
true
IN
chown -R $U:$U "$T" "$OUT"; chmod 700 "$T/run"
sudo -u $U env -i HOME="$T/home" PATH=/usr/local/bin:/usr/bin:/bin LANG=C.UTF-8 XDG_RUNTIME_DIR="$T/run" \
    XDG_CONFIG_HOME="$T/config" XDG_DATA_HOME="$T/data" XDG_CACHE_HOME="$T/cache" \
    CLIP_KILL="${CLIP_KILL:-}" CLIP_KEEPER="${CLIP_KEEPER:-}" ${CLIP_EXTRA:-} \
    timeout 100 dbus-run-session -- sh "$T/inner.sh" "$T" "$OUT" "$CHROME" > "$OUT/bed.log" 2>&1
pkill -u $U -f "user-data-dir=$T/chrome" 2>/dev/null
rm -rf "$T"
grep -h CLIPBED_FAIL "$OUT/bed.log"
[ -n "${CLIP_KEEPER:-}" ] && grep -hE '^clipbed: (org|keeper)' "$OUT/keeper.log"
if [ "$(cat "$OUT/got.txt" 2>/dev/null)" = "echo y700-clip-ok" ]; then echo CLIPBED_PASTED; else echo "CLIPBED_NOT_PASTED got=[$(head -c 80 "$OUT/got.txt" 2>/dev/null)]"; fi
