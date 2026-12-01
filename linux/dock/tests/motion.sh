# sb-bed scenario (11-13): the control centre's motion under a finger, measured on the real binary.
#   Y700_CC_TRACE=1 sh ./sb-bed.sh motion.sh /root/sb-motion            the installed control centre
#   Y700_CC_TRACE=1 SB_CC=/opt/y700-motion/bin/y700-control-center sh ./sb-bed.sh motion.sh /root/sb-motion     a build not installed yet
# The owner's picks from linux/design/motion-compare-20261113.html. tests/motion-test.sh of the control centre holds
# its two motion pieces (qml/Press.qml, qml/Settle.qml) to their numbers offscreen; this scenario is the other half:
# that the real binary uses them.
#
# 1. The press feedback: two tiers, 0.90 for the small pieces (icon-only buttons under 64 px) and 0.97 for everything
#    else. A finger held on a real button, the button's width measured in a screenshot.
#      the power button     60 x 60 at (840, 800)    small: 54.0 wide while held (it was 0.95 = 57.0 until 11-13)
#      「切换到 Android」    268 x 60 at (912, 800)   large: 260.0 wide while held
#    Both are harmless to hold: a tap on either only opens a confirmation in place, a long press does nothing, and the
#    finger slides off before it lifts (ReleaseWithinBounds: no tap at all). Do not point this at a tile: the bed's
#    control centre runs the tiles' commands for real (the flashlight is the flashlight).
#    The width: the mean brightness of the rows 815-845 (inside the button pressed or not, clear of nothing but its
#    icon in the middle), the edge where it crosses halfway between the curtain outside and the fill inside, to a
#    fraction of a pixel. +-1.2 px each; the shot before any press must read 60 and 268, or the layout moved (update
#    the numbers here).
#
# 2. The curtain let go: a spring (stiffness 350, damping ratio 1.1) that sets off at the finger's speed, in place of
#    a fixed 240 ms OutCubic. Read off the control centre's trace (Y700_CC_TRACE=1: a "cc-sheet t=MS y=Y h=H" line
#    every time the sheet moves a pixel, "cc-trace pullEnd ... t=MS" when the finger lets go), three ways:
#      closed over D-Bus from rest   straight up, lands on -H, about 240 ms on the way, and the full-screen window is
#                                    gone 0.45 s after the call (a spring creeping up to -H would still be mapped)
#      opened over D-Bus from rest   never above 0, lands on 0; from halfway to 10 % short takes 141 ms and to 1 %
#                                    short 333 ms (the old curve: 79 and 139 ms - this is what tells the two apart)
#      a flick                       a finger from the top strip, 88 px a move, lifted while moving 32 px short of
#                                    the bottom (in the bed a move takes about 14 ms, not ftouch's 8: 6000 px/s or
#                                    so). The sheet is on the wall within 90 ms of the release (a frame or two by
#                                    the numbers; the old curve took its 240 ms, a spring from rest 0.4 s) and
#                                    never above it. And the speed y700-shellbar handed over (in its log) is the
#                                    finger's, as the sheet's own trace has it over the last 70 ms of the pull,
#                                    0.6 to 1.5 of it: until 11-13 the shellbar counted the lift as a move of 0 px
#                                    and handed over 0.4 of every speed. Under 2800 px/s the bed's finger was too
#                                    slow for any of this to tell, and that is a FAIL too.
#    ftouch's own swipe eases out (it ends at no speed), so the flick is spelled out in moves.
#
# Verdict, one line, in OUT/motion.txt.
verdict() {
    [ -n "$1" ] || set -- "FAIL the analysis printed no verdict: $(head -c 160 "$OUT/verdict.err" 2>/dev/null | tr '\n' ' ') ($OUT/verdict.err)"
    echo "$*" > "$OUT/motion.txt"; echo "motion: $*"; case "$1" in FAIL*) FAIL=1 ;; esac
}
cc() { busctl --user call fyi.y700.ControlCenter /ControlCenter fyi.y700.ControlCenter "$@" >/dev/null 2>&1 || { echo "SBBED_EXPECT_FAIL: cc $*"; FAIL=1; }; }
app Kate '#3d7bf7'
sleep 1
cc show
sleep 1.5
mark controls
wins
expect "y700-control-center/"
shot m0-idle
# a finger held on the button: the holding finger first (ftouch's first-touch quirk, sb-bed.sh; on the empty left
# half, held long enough to be a long press there, which closes nothing), ours down for 2.2 s, the shot 1 s in,
# then off the button upwards and up
hold() {
    { printf 'd 1 300 700\ns 150\nd 0 %s 830\ns 2200\nm 0 %s 780\ns 40\nm 0 %s 730\ns 40\nu 0\ns 300\nu 1\n' "$1" "$1" "$1" | touch; } &
    fingers=$!                  # wait for this job only: the bed's own KWin / shellbar run in the background too
    sleep 1.15; shot "$2"
    wait $fingers
    sleep 0.6
}
hold 870 m1-power
hold 1046 m2-android
shot m3-after
wins
expect "y700-control-center/"

# ---- 2. the curtain let go. seg NAME: the log from here on is NAME's (line numbers into OUT/segs.txt)
: > "$OUT/segs.txt"
seg() { echo "$1 $(wc -l < "$LOG") $(wc -l < "$SBLOG")" >> "$OUT/segs.txt"; }
seg close
cc hide
sleep 0.45
mark hidden
wins
reject "y700-control-center/"
sleep 0.4
seg open
cc show
sleep 1.3
seg between
cc hide
sleep 0.8
# X Y0 Y1 STEP: one finger straight down from (X, Y0), STEP px every 8 ms (STEP x 125 px/s), lifted while it moves:
# 6 ms after the last move and where that was, as a touch panel reports a lift (with its next report). Lifted in
# the same ms as the last move, the shellbar's old sum (the lift as a move of 0 px) came out right by accident.
# The holding finger is on the app (the curtain is closed when it goes down)
flick() {
    {
        printf 'd 1 300 560\ns 150\nd 0 %s %s\n' "$1" "$2"
        y=$2
        while [ $((y + $4)) -le "$3" ]; do y=$((y + $4)); printf 's 8\nm 0 %s %s\n' "$1" "$y"; done
        printf 's 6\nu 0\ns 30\nu 1\n'
    } | touch
}
seg flick
flick 1200 2 970 88
sleep 1.2
seg end
mark flicked
wins
expect "y700-control-center/"
cc hide
sleep 0.8

verdict "$(python3 - "$OUT" 2> "$OUT/verdict.err" <<'PY'
import re
import sys

import numpy as np
from PIL import Image

out = sys.argv[1]


def profile(name):
    im = np.asarray(Image.open(f"{out}/{name}.png").convert("RGB"), dtype=float)
    return im[815:846].sum(axis=2).mean(axis=0)


def edge(p, outside, inside, lo, hi):
    """x where p crosses halfway between its level outside and inside the button, searched from lo towards hi"""
    a, b = np.median(p[outside[0]:outside[1]]), np.median(p[inside[0]:inside[1]])
    if b - a < 6:
        return None
    half = (a + b) / 2
    step = 1 if hi > lo else -1
    for x in range(lo, hi, step):
        if p[x] < half <= p[x + step]:
            f = (half - p[x]) / (p[x + step] - p[x])
            # the pixel centres are at x + 0.5; the button's edge is where the ramp is halfway
            return x + 0.5 + step * f
    return None


def width(name, which):
    p = profile(name)
    if which == "power":
        l = edge(p, (822, 834), (848, 855), 834, 856)
        r = edge(p, (903, 909), (886, 892), 909, 884)
    else:
        l = edge(p, (903, 909), (922, 930), 905, 930)
        r = edge(p, (1184, 1190), (1164, 1172), 1190, 1162)
    return None if l is None or r is None else r - l


bad, got = [], []


def press():
    want = (("m0-idle", "power", 60.0), ("m0-idle", "android", 268.0), ("m1-power", "power", 54.0), ("m1-power", "android", 268.0),
            ("m2-android", "android", 268 * 0.97), ("m2-android", "power", 60.0), ("m3-after", "power", 60.0), ("m3-after", "android", 268.0))
    for name, which, w in want:
        g = width(name, which)
        got.append(f"{name}/{which} {'none' if g is None else format(g, '.1f')}")
        if g is None or abs(g - w) > 1.2:
            bad.append(f"{name}: {which} is {'not found' if g is None else format(g, '.1f') + ' px'} wide, want {w:.1f}")


WRAP = 4294967.296      # the trace's clock: wall-clock us mod 2^32, in ms


def segment(name):
    """(the sheet's (t, y) points, H, the pullEnd times) of the part of the KWin log that is NAME's, and the
    shellbar's log lines of that part"""
    segs = [l.split() for l in open(f"{out}/segs.txt")]
    i = [s[0] for s in segs].index(name)
    a, b, sa, sb = int(segs[i][1]), int(segs[i + 1][1]), int(segs[i][2]), int(segs[i + 1][2])
    pts, ends, h = [], [], 0
    for l in open(f"{out}/log", errors="replace").read().split("\n")[a:b]:
        m = re.match(r"cc-sheet t=([0-9.]+) y=(-?[0-9]+) h=([0-9]+)", l)
        if m:
            pts.append([float(m[1]), int(m[2])]); h = int(m[3])
        m = re.match(r"cc-trace pullEnd .* t=([0-9]+)", l)
        if m:
            ends.append(float(m[1]))
    t0 = pts[0][0] if pts else 0
    for p in pts:
        if p[0] < t0 - WRAP / 2:
            p[0] += WRAP
    ends = [e + WRAP if e < t0 - WRAP / 2 else e for e in ends]
    return pts, h, ends, open(f"{out}/shellbar.log", errors="replace").read().split("\n")[sa:sb]


def crossing(pts, y):
    """when the sheet, on its way down, passes y"""
    for (t0, y0), (t1, y1) in zip(pts, pts[1:]):
        if y0 < y <= y1:
            return t0 + (t1 - t0) * (y - y0) / (y1 - y0)
    return None


def curtain():
    pts, h, _, _ = segment("close")
    if not pts:
        bad.append("no cc-sheet lines in the log: run it with Y700_CC_TRACE=1, on a control centre built since 11-13")
        return
    ys = [y for _, y in pts]
    ms = pts[-1][0] - pts[0][0]
    got.append(f"close {ms:.0f} ms in {len(pts)} steps")
    if ys[-1] != -h or any(b > a for a, b in zip(ys, ys[1:])) or max(ys) > 0:
        bad.append(f"closing: the sheet went {ys[0]} .. {ys[-1]} (H {h}), not straight up to -H: {ys[:40]}")
    elif not 150 <= ms <= 330:
        bad.append(f"closing from rest took {ms:.0f} ms from its first step to the last, want about 225")

    pts, h, _, _ = segment("open")
    ys = [y for _, y in pts]
    t50, t90, t99 = (crossing(pts, -h * f) for f in (0.5, 0.1, 0.01)) if pts else (None, None, None)
    if not pts or ys[-1] != 0 or max(ys) > 0 or any(b < a for a, b in zip(ys, ys[1:])) or None in (t50, t90, t99):
        bad.append(f"opening: the sheet did not come straight down to 0: {ys[:40]} .. {ys[-3:]}")
    else:
        got.append(f"open halfway -> 10 % short {t90 - t50:.0f} ms, -> 1 % short {t99 - t50:.0f} ms")
        if not (105 <= t90 - t50 <= 185 and 270 <= t99 - t50 <= 400):
            bad.append(f"opening from rest: halfway to 10 % short took {t90 - t50:.0f} ms and to 1 % short {t99 - t50:.0f} ms; "
                       "the spring takes 141 and 333 (the old 240 ms curve: 79 and 139)")

    pts, h, ends, sblog = segment("flick")
    v = [float(m[1]) for m in (re.search(r"pull \w+: from .* (-?[0-9.]+) px/s at the end", l) for l in sblog) if m]
    if not pts or not ends or not v:
        bad.append(f"the flick: {len(pts)} sheet steps, {len(ends)} releases in the trace, {len(v)} pulls in shellbar.log")
        return
    T = ends[-1] + 1        # the release's stamp is in whole ms, cut off: the last move may be up to 1 ms "after" it
    before = [(t, y) for t, y in pts if t < T]
    landed = [t for t, y in pts if t >= T and y == 0]
    y0 = before[-1][1] if before else None
    last = [(t, y) for t, y in before if t >= T - 70]
    finger = (last[-1][1] - last[0][1]) * 1000 / (last[-1][0] - last[0][0]) if len(last) >= 3 else 0
    got.append(f"flick let go at y {y0}, the finger at {finger:.0f} px/s, {v[-1]:.0f} px/s handed over, "
               f"on the wall {'never' if not landed else format(landed[0] - T, '.0f') + ' ms'} later")
    if max(y for _, y in pts) > 0 or pts[-1][1] != 0:
        bad.append(f"the flick: the sheet went above the wall or did not end on it: max {max(y for _, y in pts)}, last {pts[-1][1]}")
    elif finger < 2800 or y0 is None or not -70 <= y0 <= -10:
        bad.append(f"the flick: the bed's finger let go at y {y0} and {finger:.0f} px/s; it takes 2800 px/s 10 to 70 px short of the bottom to tell")
    elif not 0.6 * finger <= v[-1] <= 1.5 * finger:
        bad.append(f"the flick: the finger was moving at {finger:.0f} px/s (the sheet's trace) and y700-shellbar handed over {v[-1]:.0f} "
                   "(its lift counted as a move again? main.cpp touch())")
    elif not landed or landed[0] - T > 90:
        bad.append(f"the flick: let go at y {y0} and {v[-1]:.0f} px/s, the sheet was on the wall {'never' if not landed else format(landed[0] - T, '.0f') + ' ms'} "
                   "later, want within 90 (the release speed is not handed to the spring? pullEnd in Main.qml)")


try:
    press()
    curtain()
except Exception as e:
    print(f"FAIL the analysis died: {e!r}"); sys.exit(0)
if bad:
    print("FAIL " + "; ".join(bad) + " | all: " + ", ".join(got))
else:
    print("OK held: the power button 60 -> 54 (0.90), the Android button 268 -> 260 (0.97), both back after; the curtain: a spring "
          "both ways, the flick's speed kept; " + ", ".join(got))
PY
)"
