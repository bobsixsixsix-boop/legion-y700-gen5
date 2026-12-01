#!/usr/bin/env python3
"""Read-only DRM property lister for CRTCs: GETRESOURCES / OBJ_GETPROPERTIES / GETPROPERTY only.
Never sets anything and never takes DRM master while KWin holds it, so it is safe on a live desktop
(unlike debugfs or dri/*/crtc-*/state, which this tablet must not read).
usage: python3 drmprops.py /dev/dri/card1
2026-11-18 on y21: every CRTC shows only CTM (no GAMMA_LUT / DEGAMMA_LUT): kaanapali's DSPP has PCC, no GC.
"""
import ctypes, fcntl, os, struct, sys


def IOWR(nr, size): return (3 << 30) | (size << 16) | (ord('d') << 8) | nr


GETRES, GETPROPS, GETPROP = IOWR(0xA0, 64), IOWR(0xB9, 32), IOWR(0xAA, 64)
OBJ_CRTC = 0xcccccccc
fd = os.open(sys.argv[1], os.O_RDWR | os.O_CLOEXEC)


def ioctl(req, buf):
    fcntl.ioctl(fd, req, buf, True)
    return buf


def arr(n, wide=False):
    return ((ctypes.c_uint64 if wide else ctypes.c_uint32) * max(n, 1))()


r = ioctl(GETRES, bytearray(64))
ncrtc = struct.unpack_from('<I', r, 36)[0]
crtcs = arr(ncrtc)
b = bytearray(64); struct.pack_into('<Q', b, 8, ctypes.addressof(crtcs)); struct.pack_into('<I', b, 36, ncrtc)
ioctl(GETRES, b)


def props(obj, typ):
    b = bytearray(32); struct.pack_into('<III', b, 16, 0, obj, typ); ioctl(GETPROPS, b)
    n = struct.unpack_from('<I', b, 16)[0]
    ids, vals = arr(n), arr(n, True)
    b = bytearray(32); struct.pack_into('<QQIII', b, 0, ctypes.addressof(ids), ctypes.addressof(vals), n, obj, typ)
    ioctl(GETPROPS, b)
    out = []
    for i in range(n):
        p = bytearray(64); struct.pack_into('<I', p, 16, ids[i]); ioctl(GETPROP, p)
        out.append((bytes(p[24:56]).split(b'\0')[0].decode(), vals[i]))
    return out


for c in crtcs[:ncrtc]:
    print('crtc', c, ' '.join('%s=%d' % (n, v) for n, v in props(c, OBJ_CRTC)))
os.close(fd)
