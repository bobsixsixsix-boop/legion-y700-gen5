#!/usr/bin/env python3
"""Check a Gen5 display profile with real lcms (the library KWin uses), on the tablet:
sRGB test colours -> profile (relative colorimetric, like KWin's SDR path) -> the profile's own vcgt
-> panel model (fitted primaries/white, gamma 2.2) -> what the eye would get.
Prints dE76 against correct sRGB, and the chroma/lightness change, also for 'no profile' (today).
usage: python3 check-icc.py PROFILE.icc [...]       (needs python3-pil with ImageCms; mkicc.py next to it)
"""
import math, os, struct, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from mkicc import PANEL, D65, rgb2xyz, adapt, mv, xyz, interp
from PIL import Image, ImageCms

SAMPLES = {'red': (255, 0, 0), 'green': (0, 255, 0), 'blue': (0, 0, 255), 'white': (255, 255, 255),
           'grey50': (128, 128, 128), 'grey20': (51, 51, 51), 'skin': (224, 172, 140),
           'sky': (110, 160, 220), 'grass': (100, 160, 60), 'pinkish': (200, 110, 110)}
SRGB_M = rgb2xyz({'r': (0.64, 0.33), 'g': (0.30, 0.60), 'b': (0.15, 0.06)}, D65)
PANEL_M = rgb2xyz(PANEL, PANEL['w'])
def lin(v): return [(c / 255) ** 2.2 for c in v]


def lab(X, Wn):
    f = lambda t: t ** (1 / 3) if t > 216 / 24389 else (24389 / 27 * t + 16) / 116
    fx, fy, fz = [f(X[i] / Wn[i]) for i in range(3)]
    return (116 * fy - 16, 500 * (fx - fy), 200 * (fy - fz))


def vcgt_of(path):
    d = open(path, 'rb').read()
    n = struct.unpack('>I', d[128:132])[0]
    for i in range(n):
        sig, off, ln = struct.unpack('>4sII', d[132 + 12 * i:144 + 12 * i])
        if sig == b'vcgt':
            typ, ch, cnt, sz = struct.unpack('>IHHH', d[off + 8:off + 18])
            assert typ == 0 and ch == 3 and sz == 2
            raw = struct.unpack('>%dH' % (3 * cnt), d[off + 18:off + 18 + 6 * cnt])
            return [[(j / (cnt - 1), raw[c * cnt + j] / 65535) for j in range(cnt)] for c in range(3)]
    return None


def report(name, drive_of, white_target):
    Wp = mv(PANEL_M, [1, 1, 1]) if white_target == 'native' else xyz(*D65)
    Wp = [w / Wp[1] for w in Wp]
    errs = []
    print('== %s' % name)
    for k, v in SAMPLES.items():
        ref = mv(SRGB_M, lin(v))
        if white_target == 'native':
            ref = mv(adapt(xyz(*D65), mv(PANEL_M, [1, 1, 1])), ref)
        got = mv(PANEL_M, [c ** 2.2 for c in drive_of(v)])
        Wg = mv(PANEL_M, [c ** 2.2 for c in drive_of((255, 255, 255))])
        # judge against the white the eye adapts to: the target white (absolute for D65 targets)
        L0, a0, b0 = lab(ref, Wp); L1, a1, b1 = lab([g / Wg[1] for g in got], Wp)
        e = math.dist((L0, a0, b0), (L1, a1, b1)); errs.append(e)
        c0, c1 = math.hypot(a0, b0), math.hypot(a1, b1)
        print('  %-8s dE %5.2f  chroma %+5.0f%%  L %+5.1f' % (k, e, (c1 / c0 - 1) * 100 if c0 > 3 else 0, L1 - L0))
    wx = [c / sum(Wg) for c in Wg]
    print('  -> mean dE %.2f, white xy (%.4f, %.4f)' % (sum(errs) / len(errs), wx[0], wx[1]))


# KWin treats sRGB content as gamma 2.2 (not the piecewise curve), so the source is a pure-2.2 sRGB:
# mkicc with sat=1 declares exactly the sRGB primaries (its vcgt tag is ignored by lcms transforms)
from io import BytesIO
from mkicc import build
srgb = ImageCms.getOpenProfile(BytesIO(build('d65', 1.0, 2.2, 'sRGB gamma 2.2 (KWin SDR)')))
report('no profile (today: sRGB values straight to the panel, judged vs D65)', lambda v: [c / 255 for c in v], 'd65')
for path in sys.argv[1:]:
    prof = ImageCms.getOpenProfile(path)
    t = ImageCms.buildTransform(srgb, prof, 'RGB', 'RGB', renderingIntent=ImageCms.Intent.RELATIVE_COLORIMETRIC)
    vc = vcgt_of(path)
    def drive(v, t=t, vc=vc):
        d = [c / 255 for c in ImageCms.applyTransform(Image.new('RGB', (1, 1), v), t).getpixel((0, 0))]
        return [interp(d[i], vc[i]) for i in range(3)] if vc else d
    report('%s (%s)' % (os.path.basename(path), ImageCms.getProfileDescription(prof).strip()), drive,
           'd65' if vc else 'native')
