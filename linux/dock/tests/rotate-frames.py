#!/usr/bin/env python3
# rotate-frames.py DIR OUT [--control]: the frames y700_rotate saved in the bed (Y700_ROTATE_FRAMES=DIR, its rotate.h:
# f-<turn>-<ms>-<h|t>.png, the output's buffer at a quarter of its size; h = holding, t = turning) against the
# screenshots rotate.sh took of the plain screen before and after each turn (OUT/before-NN.png, OUT/after-NN.png),
# turn by turn:
#   - the first frame is the old screen, whole and where it was (the old screenshot, turned into the new screen's
#     orientation, is the same picture)
#   - held: every frame is that same picture (the old screen stands still until the turn begins)
#   - the last frame is the new screen (the turn ends on what follows it: no jump when the effect lets go)
#   - no frame is blacker than the first (KWin's own effect has black behind its quad; ours a grey)
#   - the turn has frames at all
# and each turn laid out on one sheet, OUT/sheet-<turn>.png (the bed's own test windows only), to look at.
# The bed's buffer is not what a panel gets: KWin's virtual output keeps it at the mode's size and draws the turned
# screen stretched into it. So the screenshots are stretched the same way before they are compared, and for the
# sheet every frame is unstretched and then turned back to how the glass of a tablet would show it: the old picture
# upright, the new one lying on its side (the tablet itself has been turned by then).
# Which way "turned back" is, +90 or -90, is taken from the first frame: this script cannot tell whether the effect
# turns the right way round, only that old and new picture are whole. (The angle's sign is KWin's own code.)
# --control: the run with Y700_ROTATE_HOLD_MAX=0 - nothing is held, so that check has nothing to look at.
# Exit 1 when a check fails. sb-bed's rotate.sh runs it.
import glob
import os
import re
import sys

import numpy as np
from PIL import Image, ImageDraw

SAME = 4.0   # mean difference per channel, of 255: scaled twice by two libraries, the same picture stays under 2

src, out = sys.argv[1], sys.argv[2]
control = "--control" in sys.argv
turns = {}
for f in sorted(glob.glob(os.path.join(src, "f-*.png"))):
    m = re.match(r"f-(\d+)-(\d+)-([ht])\.png$", os.path.basename(f))
    if m:
        turns.setdefault(int(m.group(1)), []).append((int(m.group(2)), m.group(3), f))
if not turns:
    print("rotate-frames: no frames in", src)
    sys.exit(1)


def diff(a, b):
    return float(np.abs(np.asarray(a, dtype=np.int16) - np.asarray(b, dtype=np.int16)).mean())


fail = False
for n in sorted(turns):
    frames = [(ms, ph, Image.open(f).convert("RGB")) for ms, ph, f in sorted(turns[n])]
    size = frames[0][2].size
    held = [im for _, ph, im in frames if ph == "h"]
    nturn = sum(1 for _, ph, _ in frames if ph == "t")
    black = [float((np.asarray(im).max(axis=2) < 10).mean() * 100) for _, _, im in frames]
    still = max((diff(im, held[0]) for im in held), default=0.0)
    last_h = max((ms for ms, ph, _ in frames if ph == "h"), default=-1)
    why = []
    back, first, last = 0, -1.0, -1.0
    logical = size
    try:
        before = Image.open(os.path.join(out, "before-%02d.png" % n)).convert("RGB")
        after = Image.open(os.path.join(out, "after-%02d.png" % n)).convert("RGB")
    except OSError:
        why.append("no screenshots of before and after")
    else:
        logical = after.size
        # a half turn keeps the screen's shape; a quarter turn does not, and lies one way or the other
        ks = (2,) if before.size == after.size else (1, 3)
        cand = {k: diff(before.rotate(90 * k, expand=True).resize(size, Image.BILINEAR), frames[0][2]) for k in ks}
        back = min(cand, key=cand.get)
        first = cand[back]
        last = diff(after.resize(size, Image.BILINEAR), frames[-1][2])
        if first > SAME:
            why.append("the first frame is not the old screen")
        if last > SAME:
            why.append("the last frame is not the new screen")
    if not control and held and still > 1.0:
        why.append("the held picture moved")
    if max(black) > black[0] + 3:
        why.append("a frame went black")
    if nturn < 3:
        why.append("hardly any frames of the turn")
    msg = "turn %d: %d frame(s) held (to %d ms, moved %.2f), %d turning; first frame off the old screen by %.2f, last off the new by %.2f; black %.1f %% at first, %.1f %% at most" % (
        n, len(held), last_h, still, nturn, first, last, black[0], max(black))
    if why:
        fail = True
        msg += "  FAIL: " + ", ".join(why)
    print("rotate-frames:", msg)
    # the sheet: the held frames thinned to four, those of the turn to a dozen; as a tablet's glass would show them
    ti = [i for i, (_, ph, _) in enumerate(frames) if ph == "t"]
    hi = [i for i, (_, ph, _) in enumerate(frames) if ph == "h"]
    keep = sorted(set(ti[:: max(1, -(-len(ti) // 12))] + ti[-1:] + hi[:: max(1, len(hi) // 4)][:4] + hi[-1:]))
    # a cell's long side is 267 px whatever the output's scale (the screenshots, and so "logical", are in its pixels)
    div = max(logical) / 267.0
    cells = [(frames[i][0], frames[i][1],
              frames[i][2].resize((round(logical[0] / div), round(logical[1] / div)), Image.LANCZOS).rotate(-90 * back, expand=True))
             for i in keep]
    cw = max(c.width for _, _, c in cells)
    ch = max(c.height for _, _, c in cells) + 16
    cols = 6
    rows = (len(cells) + cols - 1) // cols
    sheet = Image.new("RGB", (cols * (cw + 4), rows * (ch + 4)), (90, 0, 90))
    d = ImageDraw.Draw(sheet)
    for k, (ms, ph, im) in enumerate(cells):
        x, y = (k % cols) * (cw + 4), (k // cols) * (ch + 4)
        sheet.paste(im, (x, y + 16))
        d.text((x + 2, y + 2), "%d ms %s" % (ms, "held" if ph == "h" else "turning"), fill=(255, 255, 255))
    sheet.save(os.path.join(out, "sheet-%02d.png" % n))
sys.exit(1 if fail else 0)
