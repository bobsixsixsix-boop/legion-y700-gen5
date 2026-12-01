#!/usr/bin/env python3
"""Display ICC profiles for the Gen5 (TB323FU) CSOT NT36523 LCD, for KWin's colorProfileSource=ICC.

Without a profile KWin sends sRGB values straight to this P3-wide panel: saturated colours come out
20-30 % too strong and white sits at ~7540 K (bluish). These profiles tell KWin what the panel
really is, so it maps sRGB onto it.

Panel data (no colorimeter here): fitted from Lenovo's own factory calibration in vendor_a
(etc/display/panel_baldur_nt36523_csot_3k_dsc_vid_C3D_cali_{srgb,p3}.txt, 17^3 3D LUTs that map
sRGB / P3 targets to panel drive values). Fitting one 3x3 matrix (gamma 2.2) over all 4913 points
reproduces the LUT to median dE76 0.28 / p95 2.1, and the P3 and sRGB LUTs agree on the primaries;
the dtbo's qcom,mdss-dsi-panel-hdr-color-primaries say the same within 0.004. The vendor files stay
out of git; only the fitted numbers below are kept.

Knobs (one profile per combination you ask for):
  --white d65     a 'vcgt' curve does Lenovo's own white balance (their sRGB LUT's grey axis: blue
                  down to ~92.5 %), white becomes 6500 K like ColorOS/ZUI's standard mode.
  --white native  no vcgt; KWin adapts white to the panel's ~7540 K (what the friend's wuji profile does).
  --sat K         0 = accurate. K > 0 declares primaries K of the way from the panel's towards sRGB,
                  so KWin desaturates less: K 0.35 ~ +7 % chroma on saturated colours (Lenovo's
                  'vivid' mode is +6 %), K 1 == no profile at all.
  --gamma G       the TRC KWin encodes for. 2.2 = neutral. 2.0 makes the effective tone curve
                  ~2.42 (darker mid-tones and shadows, more 'contrasty', loses some shadow detail).
usage: mkicc.py OUT.icc [--white d65|native] [--sat K] [--gamma G] [--desc TEXT]
"""
import argparse, struct

# fitted from the vendor sRGB LUT (see above); CIE 1931 xy
PANEL = {'r': (0.6760, 0.3179), 'g': (0.2655, 0.6880), 'b': (0.1445, 0.0553), 'w': (0.2997, 0.3100)}
SRGB = {'r': (0.64, 0.33), 'g': (0.30, 0.60), 'b': (0.15, 0.06)}
D65, D50 = (0.3127, 0.3290), [0.9642, 1.0, 0.8249]
# grey axis of the vendor sRGB LUT: input, then R G B drive (all 0..1), 17 points
GREY = [(0.0000, 0.0, 0.0, 0.0), (0.0623, .0635, .0628, .0549), (0.1248, .1265, .1255, .1136),
        (0.1873, .1895, .1883, .1722), (0.2498, .2527, .2510, .2308), (0.3123, .3158, .3138, .2894),
        (0.3748, .3790, .3766, .3480), (0.4374, .4420, .4393, .4066), (0.4999, .5053, .5021, .4652),
        (0.5624, .5683, .5648, .5241), (0.6249, .6315, .6276, .5827), (0.6874, .6945, .6904, .6413),
        (0.7499, .7578, .7531, .6999), (0.8125, .8208, .8159, .7585), (0.8750, .8838, .8786, .8171),
        (0.9375, .9470, .9414, .8757), (1.0000, 1.0, .9941, .9250)]


def mm(a, b): return [[sum(a[i][k] * b[k][j] for k in range(3)) for j in range(3)] for i in range(3)]
def mv(a, v): return [sum(a[i][k] * v[k] for k in range(3)) for i in range(3)]


def inv(m):
    a, b, c = m[0]; d, e, f = m[1]; g, h, i = m[2]
    det = a * (e * i - f * h) - b * (d * i - f * g) + c * (d * h - e * g)
    return [[(e * i - f * h) / det, (c * h - b * i) / det, (b * f - c * e) / det],
            [(f * g - d * i) / det, (a * i - c * g) / det, (c * d - a * f) / det],
            [(d * h - e * g) / det, (b * g - a * h) / det, (a * e - b * d) / det]]


def xyz(x, y): return [x / y, 1.0, (1 - x - y) / y]


def rgb2xyz(prim, white):
    """RGB->XYZ matrix whose columns are the primaries, scaled so (1,1,1) == white (Y=1)."""
    M = [[xyz(*prim[c])[i] for c in 'rgb'] for i in range(3)]
    s = mv(inv(M), xyz(*white))
    return [[M[i][j] * s[j] for j in range(3)] for i in range(3)]


BRADFORD = [[0.8951, 0.2664, -0.1614], [-0.7502, 1.7135, 0.0367], [0.0389, -0.0685, 1.0296]]


def adapt(src_XYZ, dst_XYZ):
    cs, cd = mv(BRADFORD, src_XYZ), mv(BRADFORD, dst_XYZ)
    return mm(inv(BRADFORD), mm([[cd[0] / cs[0], 0, 0], [0, cd[1] / cs[1], 0], [0, 0, cd[2] / cs[2]]], BRADFORD))


def interp(x, pts):
    for (x0, y0), (x1, y1) in zip(pts, pts[1:]):
        if x <= x1:
            return y0 + (y1 - y0) * (x - x0) / (x1 - x0)
    return pts[-1][1]


def build(white='d65', sat=0.0, gamma=2.2, desc=None):
    prim = {c: (PANEL[c][0] + (SRGB[c][0] - PANEL[c][0]) * sat, PANEL[c][1] + (SRGB[c][1] - PANEL[c][1]) * sat)
            for c in 'rgb'}
    wp = D65 if white == 'd65' else PANEL['w']
    M = rgb2xyz(prim, wp)                     # device (after vcgt) -> XYZ, white == wp
    CHAD = adapt(xyz(*wp), D50)
    Ma = mm(CHAD, M)                          # what goes into rXYZ/gXYZ/bXYZ (PCS, D50)

    def s15(v): return struct.pack('>i', round(v * 65536))
    def XYZ(v): return b'XYZ \0\0\0\0' + b''.join(s15(c) for c in v)

    def tdesc(t):
        a = t.encode() + b'\0'
        return b'desc\0\0\0\0' + struct.pack('>I', len(a)) + a + b'\0' * 12 + b'\0' * 67

    def text(t): return b'text\0\0\0\0' + t.encode() + b'\0'
    def curv(g): return b'curv\0\0\0\0' + struct.pack('>IH', 1, round(g * 256)) + b'\0\0'
    def sf32(m): return b'sf32\0\0\0\0' + b''.join(s15(m[i][j]) for i in range(3) for j in range(3))

    def vcgt(n=256):
        out = b'vcgt\0\0\0\0' + struct.pack('>IHHH', 0, 3, n, 2)
        for ch in range(3):
            pts = [(p[0], p[1 + ch]) for p in GREY]
            out += b''.join(struct.pack('>H', round(min(1.0, max(0.0, interp(i / (n - 1), pts))) * 65535))
                            for i in range(n))
        return out

    if desc is None:
        desc = 'Y700 Gen5 NT36523 %s white, sat %.2f, g%.2f' % ('D65' if white == 'd65' else 'native', sat, gamma)
    trc = curv(gamma)
    tags = [(b'desc', tdesc(desc)), (b'cprt', text('No copyright, use freely')),
            (b'wtpt', XYZ(D50)), (b'chad', sf32(CHAD)),
            (b'rXYZ', XYZ([Ma[i][0] for i in range(3)])), (b'gXYZ', XYZ([Ma[i][1] for i in range(3)])),
            (b'bXYZ', XYZ([Ma[i][2] for i in range(3)])),
            (b'rTRC', trc), (b'gTRC', trc), (b'bTRC', trc)]
    if white == 'd65':
        tags.append((b'vcgt', vcgt()))

    off = 128 + 4 + 12 * len(tags); table = b''; data = b''
    for sig, d in tags:
        while (off + len(data)) % 4:
            data += b'\0'
        table += sig + struct.pack('>II', off + len(data), len(d)); data += d
    body = struct.pack('>I', len(tags)) + table + data
    size = 128 + len(body)
    hdr = struct.pack('>I4sI4s4s4s', size, b'none', 0x02400000, b'mntr', b'RGB ', b'XYZ ')
    hdr += struct.pack('>6H', 2026, 11, 18, 0, 0, 0) + b'acsp' + b'APPL' + struct.pack('>I', 0)
    hdr += b'\0' * 8 + b'\0' * 8 + struct.pack('>I', 0) + b''.join(s15(c) for c in D50) + b'\0' * 4
    hdr += b'\0' * (128 - len(hdr))
    # self-check: adapted primaries sum to D50, i.e. device white == the declared white
    assert all(abs(sum(Ma[i]) - D50[i]) < 1e-3 for i in range(3)), [sum(r) for r in Ma]
    return hdr + body


if __name__ == '__main__':
    ap = argparse.ArgumentParser(description=__doc__.split('\n')[0])
    ap.add_argument('out')
    ap.add_argument('--white', choices=('d65', 'native'), default='d65')
    ap.add_argument('--sat', type=float, default=0.0)
    ap.add_argument('--gamma', type=float, default=2.2)
    ap.add_argument('--desc')
    a = ap.parse_args()
    assert 0.0 <= a.sat <= 1.0 and 1.6 <= a.gamma <= 2.8
    blob = build(a.white, a.sat, a.gamma, a.desc)
    open(a.out, 'wb').write(blob)
    print(a.out, len(blob), 'bytes')
