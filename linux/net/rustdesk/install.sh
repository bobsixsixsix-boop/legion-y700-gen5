#!/bin/sh
# Install on-demand RustDesk wrapper + sudoers and disable rustdesk.service autostart.
set -eu
HERE=$(cd "$(dirname "$0")" && pwd)
install -m 755 -o root -g root "$HERE/y700-rustdesk" /usr/local/bin/y700-rustdesk
install -m 440 -o root -g root "$HERE/sudoers" /etc/sudoers.d/y700-rustdesk
visudo -cf /etc/sudoers.d/y700-rustdesk
if systemctl list-unit-files rustdesk.service >/dev/null 2>&1; then
    systemctl disable --now rustdesk.service || true
    pkill -f "rustdesk --(server|tray|service)" 2>/dev/null || true
fi
sync
echo "RUSTDESK_ONDEMAND_OK"
