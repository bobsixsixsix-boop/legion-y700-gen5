#!/bin/bash
# tests/classify.sh: y700-desktopmode's device rules on fixture trees (a fake /sys and udev database per case; no
# session, no root, ~1 s). install.sh runs it before installing. Prints one line per case, CLASSIFY_OK / _FAIL last.
#   DM=<path>   the switcher to test (default: ../y700-desktopmode next to this file)
set -u
DM=${DM:-$(dirname "$(readlink -f "$0")")/../y700-desktopmode}
T=$(mktemp -d /tmp/dm-classify-XXXXXX); trap 'rm -rf "${T:?}"' EXIT
EVN=0; fail=0
usbdev() { mkdir -p "$T/$1/sys/devices/$2"; echo DEVTYPE=usb_device > "$T/$1/sys/devices/$2/uevent"; ln -s "$T/$1/sys/bus/usb" "$T/$1/sys/devices/$2/subsystem"; }
usbif()  { mkdir -p "$T/$1/sys/devices/$2"; echo DEVTYPE=usb_interface > "$T/$1/sys/devices/$2/uevent"; ln -s "$T/$1/sys/bus/usb" "$T/$1/sys/devices/$2/subsystem"; }
hiddev() { mkdir -p "$T/$1/sys/devices/$2"; ln -s "$T/$1/sys/bus/hid" "$T/$1/sys/devices/$2/subsystem"; }
node() {   # node CASE INPUTDIR NAME PROP...: an input device (path under sys/devices) with one event node
    local c=$1 d=$2 name=$3; shift 3
    local S=$T/$c/sys p; EVN=$((EVN + 1)); local ev=event$EVN dn=13:$((63 + EVN))
    mkdir -p "$S/class/input" "$T/$c/udev" "$S/devices/$d/$ev"
    echo "$name" > "$S/devices/$d/name"
    echo "$dn" > "$S/devices/$d/$ev/dev"
    ln -s .. "$S/devices/$d/$ev/device"
    ln -s "../../devices/$d/$ev" "$S/class/input/$ev"
    { echo "E:ID_INPUT=1"; for p in "$@"; do echo "E:$p=1"; done; } > "$T/$c/udev/c$dn"
}
check() {   # check CASE EXPECT-COUNTS EXPECT-WANT [disabled]
    local c=$1 got want
    mkdir -p "$T/$c/sys/class/input" "$T/$c/udev" "$T/$c/conf/y700-desktopmode"
    [ "${4:-}" = disabled ] && : > "$T/$c/conf/y700-desktopmode/disabled"
    got=$(Y700_DM_SYS=$T/$c/sys Y700_DM_UDEVDATA=$T/$c/udev XDG_CONFIG_HOME=$T/$c/conf XDG_RUNTIME_DIR=$T/$c "$DM" devices | tail -1)
    want=$(Y700_DM_SYS=$T/$c/sys Y700_DM_UDEVDATA=$T/$c/udev XDG_CONFIG_HOME=$T/$c/conf XDG_RUNTIME_DIR=$T/$c "$DM" want)
    if [ "$got" = "$2" ] && [ "$want" = "$3" ]; then echo "ok   $c: $got -> $want"
    else echo "FAIL $c: got '$got' -> '$want', expected '$2' -> '$3'"; fail=1; fi
}
U1=platform/soc@0/a600000.usb/xhci-hcd.1.auto/usb1
UH=virtual/misc/uhid

# RustDesk's uinput mouse and keyboard, the touch screen and the pen (parentless), vtouch: nothing
node rustdesk virtual/input/input30 "RustDesk UInput Mouse" ID_INPUT_MOUSE
node rustdesk virtual/input/input31 "RustDesk UInput Keyboard" ID_INPUT_KEY ID_INPUT_KEYBOARD
node rustdesk virtual/input/input2 "dev-touch" ID_INPUT_TOUCHSCREEN
node rustdesk virtual/input/input3 "dev-pen" ID_INPUT_TABLET
node rustdesk virtual/input/input32 "y700 vtouch" ID_INPUT_TOUCHSCREEN
check rustdesk "0 mouse, 0 keyboard" "tablet nopop=0"

# the owner's kind of Bluetooth mouse: a mouse node and a keyboard node on one HID device = one mouse
hiddev btmouse $UH/0005:0001:0002.0002
node btmouse $UH/0005:0001:0002.0002/input/input40 "dev-a" ID_INPUT_MOUSE
node btmouse $UH/0005:0001:0002.0002/input/input41 "dev-a" ID_INPUT_KEY ID_INPUT_KEYBOARD
check btmouse "1 mouse, 0 keyboard" "desktop nopop=1"

# a Bluetooth keyboard (letters, consumer keys; its scroll wheel gives no mouse node): keyboard, no switch, no pop-ups
hiddev btkbd $UH/0005:0003:0004.0001
node btkbd $UH/0005:0003:0004.0001/input/input42 "dev-b" ID_INPUT_KEY ID_INPUT_KEYBOARD
node btkbd $UH/0005:0003:0004.0001/input/input43 "dev-b" ID_INPUT_KEY
check btkbd "0 mouse, 1 keyboard" "tablet nopop=1"

# both, and switched off by hand: the tablet UI, pop-ups as before
hiddev both $UH/0005:0001:0002.0002; hiddev both $UH/0005:0003:0004.0003
node both $UH/0005:0001:0002.0002/input/input40 "dev-a" ID_INPUT_MOUSE
node both $UH/0005:0001:0002.0002/input/input41 "dev-a" ID_INPUT_KEY ID_INPUT_KEYBOARD
node both $UH/0005:0003:0004.0003/input/input44 "dev-b" ID_INPUT_KEY ID_INPUT_KEYBOARD
check both "1 mouse, 1 keyboard" "desktop nopop=1"
cp -a "$T/both" "$T/both-off"
check both-off "1 mouse, 1 keyboard" "tablet nopop=0" disabled

# a USB mouse with a keyboard interface for its side buttons: one USB device = one mouse
usbdev usbmouse $U1; usbdev usbmouse $U1/1-1
usbif usbmouse $U1/1-1/1-1:1.0; usbif usbmouse $U1/1-1/1-1:1.1
hiddev usbmouse $U1/1-1/1-1:1.0/0003:0005:0006.0007; hiddev usbmouse $U1/1-1/1-1:1.1/0003:0005:0006.0008
node usbmouse $U1/1-1/1-1:1.0/0003:0005:0006.0007/input/input50 "dev-c" ID_INPUT_MOUSE
node usbmouse $U1/1-1/1-1:1.1/0003:0005:0006.0008/input/input51 "dev-c" ID_INPUT_KEY ID_INPUT_KEYBOARD
check usbmouse "1 mouse, 0 keyboard" "desktop nopop=1"

# a USB receiver with a keyboard and a touchpad (one device): a mouse; plus a USB keyboard through a hub: a keyboard
usbdev combo $U1; usbdev combo $U1/1-1; usbdev combo $U1/1-1/1-1.2; usbdev combo $U1/1-1/1-1.3
hiddev combo $U1/1-1/1-1.2/1-1.2:1.0/0003:0007:0008.0009; hiddev combo $U1/1-1/1-1.3/1-1.3:1.0/0003:0009:000A.000A
node combo $U1/1-1/1-1.2/1-1.2:1.0/0003:0007:0008.0009/input/input52 "dev-d" ID_INPUT_KEY ID_INPUT_KEYBOARD
node combo $U1/1-1/1-1.2/1-1.2:1.0/0003:0007:0008.0009/input/input53 "dev-d" ID_INPUT_TOUCHPAD
node combo $U1/1-1/1-1.3/1-1.3:1.0/0003:0009:000A.000A/input/input54 "dev-e" ID_INPUT_KEY ID_INPUT_KEYBOARD
check combo "1 mouse, 1 keyboard" "desktop nopop=1"

# the tablet's own keys (volume, power), a touch screen with a parent, the keyboard cover's pogo pins absent: nothing
node platform platform/gpio-keys/input/input0 "dev-f" ID_INPUT_KEY
node platform platform/soc@0/c440000.spmi/pmic/pon/pwrkey/input/input1 "dev-g" ID_INPUT_KEY
node platform platform/soc@0/a90000.spi/spi0.0/input/input4 "dev-h" ID_INPUT_TOUCHSCREEN
check platform "0 mouse, 0 keyboard" "tablet nopop=0"

# a gamepad whose touchpad udev calls a touchpad (DualSense-like), and one with a "mouse mode" node: nothing
hiddev pad $UH/0005:000B:000C.000B
node pad $UH/0005:000B:000C.000B/input/input60 "dev-i" ID_INPUT_JOYSTICK
node pad $UH/0005:000B:000C.000B/input/input61 "dev-i" ID_INPUT_TOUCHPAD ID_INPUT_MOUSE
node pad $UH/0005:000B:000C.000B/input/input62 "dev-i" ID_INPUT_KEY ID_INPUT_KEYBOARD
usbdev pad $U1; usbdev pad $U1/1-1; hiddev pad $U1/1-1/1-1:1.0/0003:000D:000E.000C
node pad $U1/1-1/1-1:1.0/0003:000D:000E.000C/input/input63 "dev-j" ID_INPUT_JOYSTICK
node pad $U1/1-1/1-1:1.0/0003:000D:000E.000C/input/input64 "dev-j" ID_INPUT_MOUSE
check pad "0 mouse, 0 keyboard" "tablet nopop=0"

# a software device that got a parent after all (named): nothing; a USB pointing stick keyboard: a mouse
usbdev named $U1; usbdev named $U1/1-1; hiddev named $U1/1-1/1-1:1.0/0003:000F:0010.000D
node named $U1/1-1/1-1:1.0/0003:000F:0010.000D/input/input70 "RustDesk UInput Mouse" ID_INPUT_MOUSE
check named "0 mouse, 0 keyboard" "tablet nopop=0"
usbdev stick $U1; usbdev stick $U1/1-2; hiddev stick $U1/1-2/1-2:1.0/0003:0011:0012.000E
node stick $U1/1-2/1-2:1.0/0003:0011:0012.000E/input/input71 "dev-k" ID_INPUT_KEY ID_INPUT_KEYBOARD
node stick $U1/1-2/1-2:1.0/0003:0011:0012.000E/input/input72 "dev-k" ID_INPUT_POINTINGSTICK
check stick "1 mouse, 0 keyboard" "desktop nopop=1"

# two Bluetooth mice and a keyboard; nothing at all
hiddev many $UH/0005:0001:0002.0010; hiddev many $UH/0005:0013:0014.0011; hiddev many $UH/0005:0003:0004.0012
node many $UH/0005:0001:0002.0010/input/input80 "dev-a" ID_INPUT_MOUSE
node many $UH/0005:0013:0014.0011/input/input81 "dev-l" ID_INPUT_MOUSE
node many $UH/0005:0003:0004.0012/input/input82 "dev-b" ID_INPUT_KEY ID_INPUT_KEYBOARD
check many "2 mouse, 1 keyboard" "desktop nopop=1"
check empty "0 mouse, 0 keyboard" "tablet nopop=0"

if [ $fail = 0 ]; then echo CLASSIFY_OK; else echo CLASSIFY_FAIL; exit 1; fi
