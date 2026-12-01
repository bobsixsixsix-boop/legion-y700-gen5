#!/bin/bash
# drawer-real.sh [N] [--force]: the app drawer's way in and out on the LIVE session's real screen, N times
# (default 5), timed by the shellbar's own log line (AppGrid.qml: "appgrid open|closed in N ms", from gridOpen
# changing to the animation at rest). look.sh holds the same 300 ms in the bed, but that is a headless KWin
# stepping virtual frames at 1x; this is the real panel's frame clock and the owner's animation speed.
#
# Run as root. Takes the screen for about 25 s: turns it on if it is off and puts it back off afterwards.
# Refuses while the screen is on (the owner may be using it) unless --force.
# Only from the desktop: with an app window showing the dock is away and a fake tap would land in the owner's
# app, so then nothing is tapped and the screen stays off (the check runs before the screen is turned on).
# The all-apps button is found in a screenshot by its nine dots (the dock is centred: every recent app moves
# it), no fixed coordinate is trusted; no nine dots, no tap. The screenshot is cropped to the dock's band and
# deleted; the band stays in /var/tmp/drawer-real/band.png for a look - delete it afterwards, it shows which
# apps were used last.
# The window is look.sh's 265-370 ms times the animation speed (kdeglobals AnimationDurationFactor). The first
# opening is printed but not judged: the first one after the shellbar starts maps the window and loads every icon.
# Prints the numbers and DRAWER_REAL_OK / DRAWER_REAL_FAIL.
set -u
export LC_ALL=C
N=5; FORCE=0
for a in "$@"; do case $a in --force) FORCE=1 ;; *) N=$a ;; esac; done
U=$(getent passwd 1000 | cut -d: -f1)
W=/var/tmp/drawer-real   # not under /root: KWin and spectacle run as the user
RUN="sudo -u $U env XDG_RUNTIME_DIR=/run/user/1000 DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/1000/bus WAYLAND_DISPLAY=wayland-0 HOME=/home/$U"
FT=/usr/local/bin/y700-ftouch
DP=$(ls /sys/class/drm/card*-DSI-1/dpms 2>/dev/null | head -1)
[ -x $FT ] || { echo "DRAWER_REAL_FAIL: $FT missing (sh linux/controlpanel/y700-control-center/install.sh)"; exit 1; }
dpms0=$(cat "$DP" 2>/dev/null)
[ "$dpms0" = Off ] || [ $FORCE = 1 ] || { echo "DRAWER_REAL_FAIL: the screen is '$dpms0' (in use?); --force to run anyway"; exit 1; }
rm -rf $W; mkdir -p $W; chown $U:$U $W

# what KWin has up, without a caption or an app's name: its normal windows counted the way the shellbar decides
# "on the desktop" (Main.qml recompute(): a task window that is not minimized is an app showing; windows that
# skip the taskbar do not count - 10 of those were up and never minimized on 11-13), and the shellbar's own
# windows (status bar @0,0+1600x28, dock @0,882+1600x120, the open drawer @0,0+1600x1002).
# Not the deleted ones: a window closed while the screen is off stays in KWin's stacking order (deleted=true, its
# process long gone) until frames are painted again - no frame, no end to its closing animation. 11-13: a battery
# page a test had opened and closed at 03:02 was still listed at 05:28, "active" and not minimized.
probe() {
    cat > $W/probe.js <<EOF
const ws = workspace.stackingOrder.filter(w => !w.deleted), n = ws.filter(w => w.normalWindow);
print("drawer-probe $1: up=" + n.filter(w => !w.minimized && !w.skipTaskbar).length + " normal=" + n.length + " minimized=" + n.filter(w => w.minimized).length + " skip=" + n.filter(w => w.skipTaskbar).length + " sb=" + ws.filter(w => w.resourceClass == "y700-shellbar").map(w => "@" + Math.round(w.x) + "," + Math.round(w.y) + "+" + Math.round(w.width) + "x" + Math.round(w.height) + (w.active ? "ACT" : "")).join(" "));
EOF
    chmod 644 $W/probe.js
    local id; id=$($RUN qdbus6 org.kde.KWin /Scripting org.kde.kwin.Scripting.loadScript $W/probe.js "drawer-probe-$$-$1" 2>/dev/null)
    $RUN qdbus6 org.kde.KWin "/Scripting/Script$id" org.kde.kwin.Script.run >/dev/null 2>&1
    sleep 0.6
    $RUN qdbus6 org.kde.KWin /Scripting org.kde.kwin.Scripting.unloadScript "drawer-probe-$$-$1" >/dev/null 2>&1
    journalctl -b --no-hostname -o cat --since "-20s" 2>/dev/null | grep "drawer-probe $1: " | tail -1
}
p=$(probe before); p=${p#*before: }; echo "before: $p"
case "$p" in
"up=0 "*"@0,882+1600x120"*) ;;
*) echo "DRAWER_REAL_FAIL: an app window is showing or the dock is away (or KWin did not answer): nothing tapped, screen left as it was"; exit 1 ;;
esac

FAIL=
bad() { echo "DRAWER_REAL_EXPECT_FAIL: $*"; FAIL=1; }
finish() {
    if [ "$dpms0" = Off ]; then $RUN kscreen-doctor --dpms off >/dev/null 2>&1; sleep 3; fi
    echo "screen: $(cat "$DP" 2>/dev/null)"
    [ -z "$FAIL" ] && { echo DRAWER_REAL_OK; exit 0; }
    echo DRAWER_REAL_FAIL; exit 1
}
if [ "$dpms0" = Off ]; then $RUN kscreen-doctor --dpms on >/dev/null 2>&1; sleep 3; fi

K=$($RUN kreadconfig6 --file kdeglobals --group KDE --key AnimationDurationFactor 2>/dev/null); K=${K:-1}
LO=$(awk -v k="$K" 'BEGIN { printf "%d", 265 * k }'); HI=$(awk -v k="$K" 'BEGIN { printf "%d", 370 * k }')
echo "animation speed: x$K, so 300 ms is $(awk -v k="$K" 'BEGIN { printf "%d", 300 * k }') ms here, window $LO-$HI"

# the all-apps button: nine 8 px dots, 15 px apart, centred in the first button, 938 down the 1002 px screen
$RUN spectacle -b -n -f -o $W/full.png >/dev/null 2>&1
G=$(python3 - $W/full.png $W/band.png <<'EOF'
import sys
import numpy as np
from PIL import Image
im = Image.open(sys.argv[1])
s = im.width / 1600.0
im.crop((0, int(882 * s), im.width, im.height)).save(sys.argv[2])
a = np.asarray(im.convert("L"), dtype=np.float32)
def px(x, y): return a[min(a.shape[0] - 1, int(round(y * s))), int(round(x * s))]
c = []
for g2 in range(120, 3080):
    gx = g2 / 2
    dots = [px(gx + dx, 938 + dy) for dx in (-15, 0, 15) for dy in (-15, 0, 15)]
    gaps = [px(gx + dx, 938 + dy) for dx in (-7.5, 7.5) for dy in (-15, -7.5, 0, 7.5, 15)]
    gaps += [px(gx + dx, 938 + dy) for dx in (-15, 0, 15) for dy in (-7.5, 7.5)]
    c.append((min(dots) - max(gaps), gx, min(dots), max(gaps)))
best = max(c)
near = [x for x in c if x[0] > 0.6 * best[0]]
gx = sum(x[1] for x in near) / len(near)
spread = max(x[1] for x in near) - min(x[1] for x in near)
print(f"{round(gx)} contrast={best[0]:.0f} dots>={best[2]:.0f} gaps<={best[3]:.0f} spread={spread:.1f}")
# every dot brighter than everything between the dots, in one place only
sys.exit(0 if best[0] >= 40 and best[2] >= 150 and spread <= 8 else 1)
EOF
)
ok=$?
rm -f $W/full.png
echo "all-apps button: $G"
[ $ok = 0 ] || { bad "no nine dots in the dock (is the dock up?): nothing tapped"; finish; }
GX=${G%% *}

SINCE=$(date '+%Y-%m-%d %H:%M:%S')
# grep -o: only our own words leave the journal
lines() { journalctl -b --no-hostname -o cat --since "$SINCE" 2>/dev/null | grep -oE 'appgrid (open|closed) in [0-9]+ ms'; }
# one finger, a throwaway drag along the status bar first: see real-look.sh
PRIME='swipe 800 10 840 10 60\ns 400\n'
tap() { printf "${PRIME}d 0 %s %s\ns 70\nu 0\n" "$1" "$2" | $RUN $FT; }
i=1
while [ "$i" -le "$N" ]; do
    tap "$GX" 938; sleep 1.2
    [ "$(lines | grep -c open)" = "$i" ] || { bad "tap $i at $GX,938 did not open the drawer"; break; }
    tap 800 40; sleep 1.2   # its empty background, as look.sh
    if [ "$(lines | grep -c closed)" != "$i" ]; then
        bad "tap $i on the background did not close the drawer; the back key instead"
        $RUN busctl --user call fyi.y700.ControlCenter /ControlCenter fyi.y700.ControlCenter back sb y700-shellbar false >/dev/null 2>&1
        sleep 1.2; break
    fi
    i=$((i + 1))
done
OPEN=$(lines | sed -n 's/appgrid open in \([0-9]*\) ms/\1/p' | tr '\n' ' ')
CLOSED=$(lines | sed -n 's/appgrid closed in \([0-9]*\) ms/\1/p' | tr '\n' ' ')
echo "open:   $OPEN(the first is not judged)"
echo "closed: $CLOSED"
first=1
for ms in $OPEN; do
    [ $first = 1 ] && { first=0; continue; }
    { [ "$ms" -ge "$LO" ] && [ "$ms" -le "$HI" ]; } || bad "open in $ms ms, want $LO-$HI"
done
for ms in $CLOSED; do
    { [ "$ms" -ge "$LO" ] && [ "$ms" -le "$HI" ]; } || bad "closed in $ms ms, want $LO-$HI"
done
q=$(probe after); q=${q#*after: }; echo "after:  $q"
[ "${q%% sb=*}" = "${p%% sb=*}" ] || bad "the windows are not as they were before"
case "$q" in *"+1600x1002"*) bad "the drawer is still open" ;; esac
finish
