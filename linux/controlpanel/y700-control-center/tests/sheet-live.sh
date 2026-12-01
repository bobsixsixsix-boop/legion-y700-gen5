#!/bin/sh
# sheet-live.sh [BIN] [OUT]: the curtain's way down and up on the LIVE session, on the panel's own frames, read off
# the control centre's trace (Y700_CC_TRACE=1). Runs BIN (default the installed one) in place of the service, plays
#   3 x  opened and closed over D-Bus, nothing else going on           (the spring from rest, both ways)
#   a pull from the top strip to y 520, held 900 ms, let go            (opens from where the finger left it, at rest)
#   a flick from the top strip, 32 px every 8 ms = 4000 px/s, lifted while moving about 70 px short of the bottom
#                                                                      (the finger's speed goes into the spring)
#   a push: the open curtain's bottom handle dragged up 300 px in 150 ms and let go     (closes, the finger's speed)
# then puts the service back and prints what tests/sheet-live.py reads in the trace (OUT/trace.log; OUT defaults to
# /home/user/cc-sheet-live). No verdict and no checklist item: the tool for looking at the motion on the real
# screen, and for the next round on the two spring numbers in qml/Settle.qml. Pass / fail: tests/motion-test.sh
# (offscreen) and linux/dock/tests/motion.sh (the bed).
# Root. Takes the screen for about 20 s (turns it on if it is off, and off again after): not while the owner uses
# the tablet. The fingers are y700-ftouch's (install.sh builds it); they touch the top strip and the curtain only.
# The coordinates are for the screen lying down (1600 x 1002): upright, the three finger runs are skipped.
set -u
U=user
BIN=${1:-/usr/local/bin/y700-control-center}
OUT=${2:-/home/$U/cc-sheet-live}
LOG=$OUT/trace.log
TESTS=$(cd "$(dirname "$0")" && pwd)
RUN="sudo -u $U env XDG_RUNTIME_DIR=/run/user/1000 DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/1000/bus WAYLAND_DISPLAY=wayland-0 HOME=/home/$U"
cc() { $RUN busctl --user call fyi.y700.ControlCenter /ControlCenter fyi.y700.ControlCenter "$1" >/dev/null 2>&1; }
# X Y0 Y1 STEP: one finger from (X, Y0) to Y1, STEP px (+ down, - up) every 8 ms, lifted 6 ms after the last move and
# where that was, as a touch panel reports a lift (linux/dock/tests/motion.sh, flick)
drag() {
    {
        echo "d 0 $1 $2"
        y=$2
        while [ $(( ($3 - y - $4) * $4 )) -ge 0 ]; do y=$((y + $4)); echo "s 8"; echo "m 0 $1 $y"; done
        echo "s 6"; echo "u 0"
    } | $RUN /usr/local/bin/y700-ftouch
}
[ -x "$BIN" ] || { echo "sheet-live.sh: $BIN is not there"; exit 2; }
[ -x /usr/local/bin/y700-ftouch ] || { echo "sheet-live.sh: /usr/local/bin/y700-ftouch missing (sh install.sh)"; exit 2; }
mkdir -p "$OUT"
dpms_was=on
if $RUN kscreen-doctor --dpms show 2>/dev/null | grep -q 'off$'; then
    dpms_was=off; $RUN kscreen-doctor --dpms on >/dev/null 2>&1; sleep 2.5
fi
$RUN systemctl --user stop y700-control-center.service
sleep 0.5
$RUN env Y700_CC_TRACE=1 setsid "$BIN" > "$LOG" 2>&1 &
sleep 2
$RUN busctl --user status fyi.y700.ControlCenter >/dev/null 2>&1 || { echo "sheet-live.sh: $BIN did not come up on the bus:"; tail -5 "$LOG"; }

for i in 1 2 3; do cc show; sleep 1.5; cc hide; sleep 1.2; done
# the fingers only with the screen lying down (the coordinates), and the push only on a curtain that is open: on a
# closed one that finger would land on the dock
h=$(grep '^cc-sheet' "$LOG" | tail -1 | awk -F'h=' '{ print $2 }')
if [ "$h" = 1002 ]; then
    echo "swipe 1200 2 1200 520 700 900" | $RUN /usr/local/bin/y700-ftouch
    sleep 1.5; cc hide; sleep 1.2
    drag 1200 2 930 32
    sleep 1.5
    if grep '^cc-sheet' "$LOG" | tail -1 | grep -q ' y=0 '; then
        drag 800 990 690 -16          # the bottom handle: the last 40 px of the sheet
        sleep 1.2
    else
        echo "sheet-live.sh: the flick did not leave the curtain open: no push"
    fi
    cc hide; sleep 0.8
else
    echo "sheet-live.sh: the sheet is ${h:-?} high, not 1002 (the screen upright?): the three finger runs skipped"
fi

# anchored: a bare `pkill -f "$BIN"` also matches this script's own command line (tests/blur-trace.sh, 10-22)
pkill -f "^$BIN"; sleep 0.6
$RUN systemctl --user start y700-control-center.service
[ $dpms_was = off ] && { sleep 0.6; $RUN kscreen-doctor --dpms off >/dev/null 2>&1; }
chown -R $U:$U "$OUT"
python3 "$TESTS/sheet-live.py" "$LOG"
