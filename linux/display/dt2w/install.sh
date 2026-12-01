#!/bin/sh
# Install y700-dt2w CLI, udev boot-persistence rule, and sudoers rule on the tablet (run as root).
set -eu
SRC=$(cd "$(dirname "$0")" && pwd)
install -D -m 0755 "$SRC/y700-dt2w" /usr/local/bin/y700-dt2w
install -D -m 0644 "$SRC/90-y700-dt2w.rules" /etc/udev/rules.d/90-y700-dt2w.rules
install -D -m 0440 "$SRC/y700-dt2w.sudoers" /etc/sudoers.d/y700-dt2w
visudo -cf /etc/sudoers.d/y700-dt2w
[ -f /etc/y700-dt2w.conf ] || printf '1\n' > /etc/y700-dt2w.conf
udevadm control --reload-rules 2>/dev/null || true
/usr/local/bin/y700-dt2w apply || true
sync
echo DT2W_INSTALL_OK
