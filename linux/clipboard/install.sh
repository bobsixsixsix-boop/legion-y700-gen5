#!/bin/sh
# Build, test and install y700-klipper on the tablet (root, from a copy of this directory, e.g.
# /usr/local/src/y700-klipper; README "剪贴板"):
#   /usr/local/libexec/y700-klipper                        (the one it replaces: /root/y700-klipper.bak-<time>)
#   ~<uid 1000>/.config/systemd/user/y700-klipper.service  (first install: enabled and started; later: try-restart,
#                                                            so a service the owner switched off stays off)
#   /usr/local/share/y700-klipper/libklipper-version       libklipper6 it was built and tested against (checklist)
# The bed (tests/clipbed.sh, ~45 s, headless KWin + Chrome + Konsole, nothing of the real session) must paste after
# Chrome is closed with the new binary, or nothing is installed. Y700_KLIPPER_NOTEST=1 skips it.
# Undo: systemctl --user -M <user>@ disable --now y700-klipper (the clipboard is then as before 11-14).
set -eu
cd "$(dirname "$0")"
U=$(getent passwd 1000 | cut -d: -f1); H=$(getent passwd 1000 | cut -d: -f6)
LIB=$(ls /usr/lib/*/libklipper.so.6 | head -1)
g++ -O2 -Wall -Wextra -o y700-klipper.new y700-klipper.cpp \
    $(pkg-config --cflags --libs Qt6Widgets Qt6DBus KF6CoreAddons) "$LIB"
if LD_BIND_NOW=1 ldd -r ./y700-klipper.new 2>&1 | grep -qiE 'undefined symbol|not found'; then
    LD_BIND_NOW=1 ldd -r ./y700-klipper.new 2>&1 | grep -iE 'undefined symbol|not found'
    echo "INSTALL_FAIL unresolved symbols"; rm -f y700-klipper.new; exit 1
fi
if [ -z "${Y700_KLIPPER_NOTEST:-}" ]; then
    out=$(mktemp -d /var/tmp/y700-klipper-test-XXXXXX)
    rc=0
    r=$(CLIP_KILL=1 CLIP_KEEPER="$PWD/y700-klipper.new" sh tests/clipbed.sh "$out" 2>&1) || rc=$?
    echo "$r"
    rm -rf "$out"
    if [ "$rc" != 0 ]; then echo "INSTALL_FAIL bed (rc=$rc)"; rm -f y700-klipper.new; exit 1; fi
    case "$r" in *CLIPBED_PASTED*) ;; *) echo "INSTALL_FAIL bed"; rm -f y700-klipper.new; exit 1;; esac
    echo "$r" | grep -q 'keeper exited 0' || { echo "INSTALL_FAIL keeper did not exit cleanly on SIGTERM"; rm -f y700-klipper.new; exit 1; }
fi
now=$(date +%Y%m%d-%H%M%S)
bin=/usr/local/libexec/y700-klipper
unit=$H/.config/systemd/user/y700-klipper.service
first=; [ -e "$unit" ] || first=1
[ -e $bin ] && cp -p $bin /root/y700-klipper.bak-$now
install -m755 y700-klipper.new $bin.new && mv $bin.new $bin && rm -f y700-klipper.new
install -d -o "$U" -g "$U" "$H/.config/systemd/user"
install -o "$U" -g "$U" -m644 y700-klipper.service "$unit"
install -d /usr/local/share/y700-klipper
dpkg-query -W -f '${Version}\n' libklipper6 > /usr/local/share/y700-klipper/libklipper-version
sync
systemctl --user -M "$U@" daemon-reload
if [ -n "$first" ]; then systemctl --user -M "$U@" enable --now y700-klipper.service
else systemctl --user -M "$U@" try-restart y700-klipper.service; fi
echo INSTALL_OK
