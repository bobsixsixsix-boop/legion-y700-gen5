# sheet-live.py TRACE.LOG: what the curtain did, off the control centre's trace (Y700_CC_TRACE=1: "cc-sheet t=MS y=Y
# h=H" every time the sheet moves a pixel, "cc-trace pullEnd ... t=MS" when a finger lets go). tests/sheet-live.sh
# makes the log on the real screen; this prints one block per journey of the sheet (one way down or one way up):
#   how long, straight or not, never above the wall, the frame gaps while it moves (a late frame shows as a gap),
#   and how far it is from the spring of qml/Settle.qml (stiffness 350, damping ratio 1.1: from rest the part of the
#   way still to go after t s is 1.7001 e^(-12.005 t) - 0.7001 e^(-29.153 t)). A push on the bottom handle shows as
#   a close with no finger (only the pull's release is in the trace); its first steps are the finger's.
# No verdict: this is the tool for looking at the motion on the panel (and for tuning the two spring numbers by
# feel); the pass / fail tests are tests/motion-test.sh and linux/dock/tests/motion.sh.
import math
import re
import sys

pts, ends = [], []
for line in open(sys.argv[1], errors="replace"):
    m = re.match(r"cc-sheet t=([0-9.]+) y=(-?\d+) h=(\d+)", line)
    if m:
        pts.append((float(m[1]), int(m[2]), int(m[3])))
        continue
    m = re.match(r"cc-trace pullEnd .* t=(\d+)", line)
    if m:
        ends.append(float(m[1]) + 1)      # whole ms, cut off: the last move may be up to 1 ms "after" it
if not pts:
    sys.exit("no cc-sheet lines: a control centre built since 11-13, run with Y700_CC_TRACE=1?")
H = pts[-1][2]


def togo(t):
    return 1.0 if t <= 0 else 1.7001 * math.exp(-12.005 * t) - 0.7001 * math.exp(-29.153 * t)


def pace(seg):
    gaps = [(b[0] - a[0], a[1]) for a, b in zip(seg, seg[1:]) if abs(b[1] - a[1]) >= 3]
    if len(gaps) < 4:
        return "too few steps to tell the frame gaps"
    g = sorted(x for x, _ in gaps)
    med = g[len(g) // 2]
    late = [f"{x:.0f} ms at y {y}" for x, y in gaps if x > 1.6 * med]
    return f"frame gaps median {med:.1f} ms, longest {g[-1]:.1f}" + (f"; late frames: {', '.join(late)}" if late else "; none late")


def crossing(seg, y):
    return next((t for t, yy, _ in seg if yy >= y), None)


# journeys: a stretch of lines that ends on 0 or on -H
trips, cur = [], []
for p in pts:
    cur.append(p)
    if p[1] == 0 or p[1] <= -H:
        trips.append(cur); cur = []
if cur:
    trips.append(cur)
# the lines of the start (the window gets its size: y 0 h 0, then y -H) are no journey
trips = [t for t in trips if len(t) >= 3]

print(f"H {H}; {len(pts)} sheet lines, {len(ends)} finger releases, {len(trips)} journeys")
for n, seg in enumerate(trips, 1):
    ys = [p[1] for p in seg]
    T = next((e for e in ends if seg[0][0] <= e <= seg[-1][0] + 5), None)
    if ys[-1] <= -H and T is None:
        ok = all(b <= a for a, b in zip(ys, ys[1:]))
        print(f"{n}. close, no finger: {ys[0]} .. {ys[-1]} in {seg[-1][0] - seg[0][0]:.0f} ms from its first step ({len(seg)} steps),"
              f" {'straight up' if ok else 'NOT straight up'}; {pace(seg)}")
        print(f"     the first steps (ms after the first, y): " + " ".join(f"{p[0] - seg[0][0]:.0f}:{p[1]}" for p in seg[:6]))
    elif ys[-1] == 0 and T is None:
        ok = all(b >= a for a, b in zip(ys, ys[1:])) and max(ys) <= 0
        t50, t90, t99 = (crossing(seg, -H * f) for f in (0.5, 0.1, 0.01))
        # the call's own time is not in the trace, so no gap to the spring in px here (a frame is 30 px at halfway):
        # the two intervals tell the spring from the old curve (79 and 139 ms)
        print(f"{n}. open, no finger: {ys[0]} .. 0 in {seg[-1][0] - seg[0][0]:.0f} ms ({len(seg)} steps), {'straight down, never above 0' if ok else 'NOT straight down'};"
              f" halfway -> 10 % short {t90 - t50:.0f} ms (spring 141), -> 1 % short {t99 - t50:.0f} ms (spring 333); {pace(seg)}")
    elif T is not None:
        before = [p for p in seg if p[0] < T]
        after = [p for p in seg if p[0] >= T]
        y0 = before[-1][1] if before else ys[0]
        last = [p for p in before if p[0] >= T - 70]
        v = (last[-1][1] - last[0][1]) * 1000 / (last[-1][0] - last[0][0]) if len(last) >= 3 else 0
        ok = all(b[1] >= a[1] for a, b in zip(after, after[1:])) if ys[-1] == 0 else all(b[1] <= a[1] for a, b in zip(after, after[1:]))
        end = "the wall" if ys[-1] == 0 else "off the screen"
        txt = (f"{n}. a finger, let go at y {y0} moving at {v:.0f} px/s (the sheet's own trace, the last 70 ms): {end} "
               f"{seg[-1][0] - T:.0f} ms later, first step {after[0][0] - T:.1f} ms after the release, "
               f"{'straight there' if ok else 'NOT straight there'}, highest {max(ys)}; {pace(after)}")
        if abs(v) < 30 and ys[-1] == 0 and len(after) > 3:
            worst = max(abs(y - y0 * togo((t - T) / 1000)) for t, y, _ in after)
            txt += f"; from rest, so against the spring: worst gap {worst:.0f} px"
        print(txt)
    else:
        print(f"{n}. cut off: {ys[0]} .. {ys[-1]}, {len(seg)} steps")
