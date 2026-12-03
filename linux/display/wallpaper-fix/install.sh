#!/bin/sh
# install.sh [--remove] [--no-restart]: install y700-wallpaper-sync (workaround for KDE Bug 527150: Plasma 6.6
# image/slideshow wallpaper falling back to default "Next" on rotation or panel resize at fractional scale).
# Run as root on the tablet.
set -eu
SRC=$(cd "$(dirname "$0")" && pwd)
HOOK=/etc/apt/apt.conf.d/80y700-wallpaper-fix
U=$(getent passwd 1000 | cut -d: -f1)
RUN="sudo -u $U env XDG_RUNTIME_DIR=/run/user/1000 DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/1000/bus"

[ "$(id -u)" = 0 ] || { echo "INSTALL_FAIL: run as root"; exit 1; }

if [ "${1:-}" = --remove ]; then
    [ -x /usr/local/sbin/y700-wallpaper-sync ] && /usr/local/sbin/y700-wallpaper-sync --remove
    rm -f "$HOOK" /usr/local/sbin/y700-wallpaper-sync
    echo "REMOVED"
    exit 0
fi

[ -f "$SRC/y700-wallpaper-sync" ] || { echo "INSTALL_FAIL: no y700-wallpaper-sync"; exit 1; }
if grep -q "$(printf '\r')" "$SRC/y700-wallpaper-sync"; then
    echo "INSTALL_FAIL: y700-wallpaper-sync has CRLF line ends"
    exit 1
fi
sh -n "$SRC/y700-wallpaper-sync"

install -D -m 755 "$SRC/y700-wallpaper-sync" /usr/local/sbin/y700-wallpaper-sync
cat > "$HOOK" <<'EOF'
// y700 wallpaper fix (linux/display/wallpaper-fix/install.sh, KDE Bug 527150): refresh or auto-retire the user copy
// of Plasma's org.kde.image / org.kde.slideshow wallpaper packages after dpkg runs. Quiet and never fails apt.
DPkg::Post-Invoke { "if [ -x /usr/local/sbin/y700-wallpaper-sync ]; then /usr/local/sbin/y700-wallpaper-sync >/dev/null 2>&1 || true; fi"; };
EOF

/usr/local/sbin/y700-wallpaper-sync
/usr/local/sbin/y700-wallpaper-sync --check

if [ "${1:-}" != --no-restart ] && [ -S /run/user/1000/bus ]; then
    if $RUN systemctl --user is-active --quiet plasma-plasmashell.service; then
        $RUN systemctl --user restart plasma-plasmashell.service
    fi
fi
echo "INSTALL_OK"
