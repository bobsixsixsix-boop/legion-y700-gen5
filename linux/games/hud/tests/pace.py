#!/usr/bin/env python3
# pace.py (root; pace.sh runs it with the screen on and the HUD service running): watch when the HUD sampler
# (y700-hud-overlay --sampler, `Pace` in overlay/src/main.rs) writes its .kv file and what rate the panel runs at,
# over three phases:
#   still  0-24 s   a quiet screen: after the wake, a write every ~6 s, the panel mostly at 30 Hz
#   busy  24-40 s   idle_refresh_min_hz 120 holds the panel at the mode, as a hand on the screen does (no input,
#                   nothing in the session touched): from the moment the panel is above 60 the sampler must write
#                   within 0.6 s (its next 200 ms poll), then every ~0.5 s (FAST_MS; until 11-23 within 1.2 s, then
#                   every ~1 s)
# min_hz has no kick of its own (it would land with the next commit or timer: in one run 9 s late), so each change
# is followed by writing idle_refresh_policy's own value back: its set op (idle_refresh_set_kick) only stores the
# value and runs the kernel's evaluation at once.
#   still 40-60 s   min_hz back: the panel drops to 30 again and the writes go back to ~6 s
# A commit nobody of ours made (the status bar's clock turning a minute, ...) is "foreign": the sampler then
# rightly writes at once and twice more 0.5 s apart (QUIET), so a short gap within 2.5 s of a foreign commit is
# allowed in the still phases. Foreign = the kernel's idle_ms says a commit came in the last poll, more than 0.4 s
# (the sampler's OWN_MS) after our last write (our own repaint commits within ~0.1 s of it).
# Prints per phase: the writes (time, gap, the kv's hz), foreign commits, the share of 50 ms polls at each rate,
# the longest stretch at 60 Hz (the kernel holds 60 for 0.5 s after any commit; once, 11-22 02:29, it held it 12 s),
# NVT touch IRQs. Numbers only. Exit 0 always; the verdict is the last line (HUDPACE_PASS / HUDPACE_FAIL ...).
import re
import os
import time

KV = "/run/user/1000/y700-hud.txt.kv"
P = "/sys/module/msm/parameters/"
MIN0 = open(P + "idle_refresh_min_hz").read().strip()
OWN = 0.4


def rs():
    s = open(P + "idle_refresh_state").read()
    hz = re.search(r" hz (\d+)", s)
    idle = re.search(r" idle_ms (\d+)", s)
    return (int(hz.group(1)) if hz else 0), (int(idle.group(1)) if idle else 10 ** 9)


def kv_hz():
    try:
        for ln in open(KV):
            if ln.startswith("hz="):
                return ln.strip()[3:]
    except OSError:
        return "?"
    return ""


def touches():
    for ln in open("/proc/interrupts"):
        if "NVT-ts" in ln:
            n = 0
            for x in ln.split()[1:]:
                if not x.isdigit():
                    break
                n += int(x)
            return n
    return 0


def mtime():
    try:
        return os.stat(KV).st_mtime_ns
    except OSError:
        return 0


def setmin(v):
    with open(P + "idle_refresh_min_hz", "w") as f:
        f.write(v)
    pol = open(P + "idle_refresh_policy").read().strip()
    with open(P + "idle_refresh_policy", "w") as f:
        f.write(pol)


# (name, from s, to s, check the gaps of the writes after this s; None = the busy phase)
PH = [("still", 0, 24, 12), ("busy", 24, 40, None), ("still2", 40, 60, 46)]
writes = {p[0]: [] for p in PH}
rates = {p[0]: {} for p in PH}
foreign = {p[0]: [] for p in PH}
held = {p[0]: 0.0 for p in PH}
up_at = {}  # phase -> (s, idle_ms) of the first poll above 60
tch = {}
t0 = time.monotonic()
m0 = mtime()
last_w = None
cur = None
run60 = None
try:
    while True:
        t = time.monotonic() - t0
        if t >= PH[-1][2]:
            break
        ph = next(p for p in PH if p[1] <= t < p[2])[0]
        if ph != cur:
            if ph == "busy":
                setmin("120")
            elif ph == "still2":
                setmin(MIN0)
            tch[ph] = touches()
            cur = ph
            run60 = None
        m = mtime()
        if m != m0:
            m0 = m
            writes[ph].append((t, (t - last_w) if last_w is not None else None, kv_hz()))
            last_w = t
        hz, idle = rs()
        rates[ph][hz] = rates[ph].get(hz, 0) + 1
        if hz > 60 and ph not in up_at:
            up_at[ph] = (t, idle)
        if hz == 60:
            run60 = t if run60 is None else run60
            held[ph] = max(held[ph], t - run60)
        else:
            run60 = None
        f = foreign[ph]
        if idle < 60 and (last_w is None or t - last_w > OWN) and (not f or t - f[-1] > 0.1):
            f.append(t)
        time.sleep(0.05)
finally:
    setmin(MIN0)
tch["end"] = touches()

verdict = []
names = [p[0] for p in PH] + ["end"]
allf = [x for p in PH for x in foreign[p[0]]]
for i, (ph, a, b, after) in enumerate(PH):
    w = writes[ph]
    n = sum(rates[ph].values()) or 1
    share = " ".join("%d Hz %.0f%%" % (h, 100.0 * c / n) for h, c in sorted(rates[ph].items()))
    print("== %s %d-%d s: %d writes; polls: %s; longest at 60 Hz %.1f s; touch IRQs %d"
          % (ph, a, b, len(w), share, held[ph], tch[names[i + 1]] - tch[ph]))
    for t, d, h in w:
        print("   %6.2f s  %s  hz=%s" % (t, ("+%.2f" % d) if d is not None else "  -  ", h))
    print("   foreign commits at:", " ".join("%.2f" % x for x in foreign[ph]) or "none")
    if after is not None:
        late = [(t, d) for t, d, h in w if d is not None and t > after]
        odd = [(t, d) for t, d in late if d < 5.5 and not any(t - 2.5 <= x <= t for x in allf)]
        if not any(d >= 5.5 for t, d in late) or odd:
            verdict.append("%s: gaps after %d s %s, want >= 5.5 unless a foreign commit came just before"
                           % (ph, after, ["%.1f" % d for t, d in late]))
    else:
        up = up_at.get(ph)
        if up is None:
            verdict.append("busy: the panel never went above 60 (min_hz 120 did not take)")
        else:
            print("   panel above 60 from %.2f s (the last commit %d ms before)" % up)
            w2 = [t for t, d, h in w if t >= up[0]]
            gaps = [b - a for a, b in zip(w2, w2[1:])]
            med = sorted(gaps)[len(gaps) // 2] if gaps else 0.0
            print("   gaps after it: median %.2f s, longest %.2f s" % (med, max(gaps) if gaps else 0.0))
            if not w2 or w2[0] - up[0] > 0.6:
                verdict.append("busy: the first write came %s after the panel went up, want at once (<= 0.6 s)"
                               % (("%.2f s" % (w2[0] - up[0])) if w2 else "never"))
            if len(w2) < 20 or not gaps or max(gaps) > 0.75 or not 0.4 <= med <= 0.65:
                verdict.append("busy: %d writes after the panel went up, gaps %s, want >= 20, <= 0.75, median ~0.5"
                               % (len(w2), ["%.2f" % d for d in gaps]))
tot = tch["end"] - tch["still"]
if tot > 3:
    verdict.append("%d touch IRQs during the run: someone touched the screen, not valid" % tot)
print("min_hz restored to", open(P + "idle_refresh_min_hz").read().strip())
print("HUDPACE_PASS" if not verdict else "HUDPACE_FAIL " + "; ".join(verdict))
