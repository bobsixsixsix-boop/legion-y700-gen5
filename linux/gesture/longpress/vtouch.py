# virtual touchscreen via /dev/uinput: one finger at (fx, fy) of the panel, held for argv[1] s, then lifted
# usage: vtouch.py HOLD_S [FX FY]   (fractions of the panel, default centre)
import fcntl, os, struct, sys, time
SET_EV, SET_KEY, SET_ABS, SET_PROP = 0x40045564, 0x40045565, 0x40045567, 0x4004556e
CREATE, DESTROY = 0x5501, 0x5502
EV_SYN, EV_KEY, EV_ABS, BTN_TOUCH = 0, 1, 3, 0x14a
X, Y, SLOT, MX, MY, TID = 0x00, 0x01, 0x2f, 0x35, 0x36, 0x39
W, H = 1600, 2560   # any range: libinput maps a direct device onto the whole output
hold = float(sys.argv[1]); fx = float(sys.argv[2]) if len(sys.argv) > 2 else 0.5; fy = float(sys.argv[3]) if len(sys.argv) > 3 else 0.5
fd = os.open('/dev/uinput', os.O_WRONLY | os.O_NONBLOCK)
for e in (EV_SYN, EV_KEY, EV_ABS): fcntl.ioctl(fd, SET_EV, e)
fcntl.ioctl(fd, SET_KEY, BTN_TOUCH); fcntl.ioctl(fd, SET_PROP, 1)   # INPUT_PROP_DIRECT
mx = [0] * 64
for a, m in ((X, W - 1), (Y, H - 1), (SLOT, 9), (MX, W - 1), (MY, H - 1), (TID, 65535)):
    fcntl.ioctl(fd, SET_ABS, a); mx[a] = m
z = [0] * 64
os.write(fd, struct.pack('80sHHHHi', b'y700-test-touch', 0x18, 0x1234, 0x5679, 1, 0) + struct.pack('64i', *mx) + struct.pack('64i', *z) * 3)
fcntl.ioctl(fd, CREATE); time.sleep(2)
def ev(t, c, v): os.write(fd, struct.pack('llHHi', 0, 0, t, c, v))
px, py = int(fx * (W - 1)), int(fy * (H - 1))
for c, v in ((SLOT, 0), (TID, 7), (MX, px), (MY, py), (X, px), (Y, py)): ev(EV_ABS, c, v)
ev(EV_KEY, BTN_TOUCH, 1); ev(EV_SYN, 0, 0)
time.sleep(hold)
ev(EV_ABS, TID, -1); ev(EV_KEY, BTN_TOUCH, 0); ev(EV_SYN, 0, 0)
time.sleep(1.5); fcntl.ioctl(fd, DESTROY); os.close(fd)
