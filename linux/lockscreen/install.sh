#!/bin/sh
# install.sh [--remove] (11-18): the Gen5 lock screen with its own keyboard (README「锁屏自带键盘」).
# Run as root on the tablet from a copy of linux/lockscreen/. It first runs the offscreen test bed on this copy's QML
# (it must pass, or nothing is put in place), then installs
#   /usr/local/share/y700-lockscreen/LockScreenUi.qml    the lock screen (what y700-lockscreen-sync puts in the copy)
#   /usr/local/share/y700-lockscreen/tests/              the test bed (y700-checklist asks for a rerun when the QML changes)
#   /usr/local/sbin/y700-lockscreen-sync                 builds the user copy of Plasma's shell package (see there)
#   /etc/apt/apt.conf.d/80y700-lockscreen                reruns the sync after every dpkg run (Plasma upgrades)
# and runs the sync. It takes effect at the next lock; nothing running is restarted.
# Nothing here touches PAM or the greeter's settings: Gen5 has no fingerprint or NFC (wuji's install.sh edits
# kde-fingerprint for his tablet's reader; not here).
#   --remove   the copy, the hook, the script and the QML go: Plasma's own lock screen from the next lock
set -eu
SRC=$(cd "$(dirname "$0")" && pwd)
L=/usr/local/share/y700-lockscreen
HOOK=/etc/apt/apt.conf.d/80y700-lockscreen
[ "$(id -u)" = 0 ] || { echo "INSTALL_FAIL: run as root"; exit 1; }
if [ "${1:-}" = --remove ]; then
    [ -x /usr/local/sbin/y700-lockscreen-sync ] && /usr/local/sbin/y700-lockscreen-sync --remove
    rm -f "$HOOK" /usr/local/sbin/y700-lockscreen-sync
    rm -rf "$L"
    echo REMOVED
    exit 0
fi
for f in LockScreenUi.qml y700-lockscreen-sync tests/lockscreen-test.sh tests/tst_lockscreen.qml; do
    [ -f "$SRC/$f" ] || { echo "INSTALL_FAIL: no $f"; exit 1; }
    if grep -q "$(printf '\r')" "$SRC/$f"; then echo "INSTALL_FAIL: $f has CRLF line ends"; exit 1; fi
done
sh "$SRC/tests/lockscreen-test.sh" "$SRC" || { echo "INSTALL_FAIL: the test bed did not pass (LOCK_VERBOSE=1 to see why)"; exit 1; }
install -D -m 644 "$SRC/LockScreenUi.qml" "$L/LockScreenUi.qml"
install -D -m 644 "$SRC/tests/tst_lockscreen.qml" "$L/tests/tst_lockscreen.qml"
install -m 755 "$SRC/tests/lockscreen-test.sh" "$L/tests/lockscreen-test.sh"
install -m 755 "$SRC/y700-lockscreen-sync" /usr/local/sbin/y700-lockscreen-sync
cat > "$HOOK" <<'EOF'
// y700 lock screen (linux/lockscreen/install.sh): refresh the user copy of Plasma's shell package after a Plasma
// upgrade. Quiet and never fails apt; y700-checklist reports a copy that is out of date.
DPkg::Post-Invoke { "if [ -x /usr/local/sbin/y700-lockscreen-sync ]; then /usr/local/sbin/y700-lockscreen-sync >/dev/null 2>&1 || true; fi"; };
EOF
/usr/local/sbin/y700-lockscreen-sync
echo INSTALL_OK
