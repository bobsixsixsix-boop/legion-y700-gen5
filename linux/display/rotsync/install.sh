#!/bin/sh
# root on the tablet, from a copy of linux/display/rotsync. Undo: systemctl --user disable --now y700-rotsync (as the user).
set -e
SRC=$(cd "$(dirname "$0")" && pwd); U=$(getent passwd 1000 | cut -d: -f1); H=$(getent passwd 1000 | cut -d: -f6)
RUN="runuser -u $U -- env XDG_RUNTIME_DIR=/run/user/1000 DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/1000/bus WAYLAND_DISPLAY=wayland-0"
B=$(mktemp -d); cd "$B"
for p in kde-output-device-v2 kde-output-management-v2; do
	wayland-scanner client-header "$SRC/$p.xml" $p.h; wayland-scanner private-code "$SRC/$p.xml" $p.c
done
cc -O2 -Wall -I. -o y700-keeprot "$SRC/y700-keeprot.c" kde-output-device-v2.c kde-output-management-v2.c -lwayland-client
install -m 755 y700-keeprot /usr/local/bin/y700-keeprot; cd /; rm -rf "$B"
install -m 755 "$SRC/y700-rotsync" /usr/local/bin/y700-rotsync
install -D -m 644 -o $U -g $U "$SRC/y700-rotsync.service" "$H/.config/systemd/user/y700-rotsync.service"
$RUN systemctl --user daemon-reload
$RUN systemctl --user enable y700-rotsync.service >/dev/null 2>&1
$RUN systemctl --user restart y700-rotsync.service
echo INSTALL_OK
