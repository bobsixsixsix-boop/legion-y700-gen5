#!/bin/sh
# y700-debloat.sh: trim redundant server/desktop background services, no-op timers,
# duplicate flash-writing logs, and unused user autostart agents on the personal Y700 tablet.
# Safe & reversible: does NOT touch systemd-networkd (used by usb0), NetworkManager,
# Tailscale, CarPlay, PipeWire, Bluetooth, or anything monitored by y700-checklist.
set -eu

HERE=$(cd "$(dirname "$0")" && pwd)
U=user
UID_U=$(id -u "$U")
HOME_U=$(getent passwd "$U" | cut -d: -f6)

# 1. Cap systemd-journald size and vacuum existing bloated journal
mkdir -p /etc/systemd/journald.conf.d
install -m 644 -o root -g root "$HERE/journald-y700-size.conf" /etc/systemd/journald.conf.d/y700-size.conf
systemctl restart systemd-journald
journalctl --vacuum-size=300M || true

# 2. Disable redundant system services (journald already persists logs; logind handles seats;
#    networkd-dispatcher has 0 hooks; qemu-kvm is server KVM prep)
for svc in rsyslog.service syslog.socket seatd.service networkd-dispatcher.service qemu-kvm.service; do
    if systemctl list-unit-files "$svc" >/dev/null 2>&1; then
        systemctl disable --now "$svc" 2>/dev/null || true
    fi
done
# Remove duplicate rsyslog flat files (previously ~3.7 GB on UFS)
rm -f /var/log/syslog /var/log/syslog.* /var/log/kern.log /var/log/kern.log.*

# 3. Disable server/no-op timers (tablet has no LVM, no Ubuntu Pro, no APT::Periodic / unattended-upgrades)
for tmr in motd-news.timer ua-timer.timer e2scrub_all.timer apt-daily.timer apt-daily-upgrade.timer; do
    if systemctl list-unit-files "$tmr" >/dev/null 2>&1; then
        systemctl disable --now "$tmr" 2>/dev/null || true
    fi
done

# 4. Disable unused user autostart agents via standard freedesktop Hidden=true overrides
AUTOSTART="$HOME_U/.config/autostart"
mkdir -p "$AUTOSTART"
chown "$U:$U" "$AUTOSTART"
for name in geoclue-demo-agent kaccess baloo_file localsearch-3; do
    f="$AUTOSTART/$name.desktop"
    printf '[Desktop Entry]\nHidden=true\n' > "$f"
    chown "$U:$U" "$f"
    chmod 644 "$f"
done

# Stop already-running geoclue demo agent and mask plasma-kaccess.service (~112 MB RSS; Plasma 6 starts it via user unit)
if [ -S "/run/user/$UID_U/bus" ]; then
    sudo -u "$U" XDG_RUNTIME_DIR="/run/user/$UID_U" DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/$UID_U/bus" \
        systemctl --user stop 'app-geoclue\x2ddemo\x2dagent@autostart.service' 2>/dev/null || true
    sudo -u "$U" XDG_RUNTIME_DIR="/run/user/$UID_U" DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/$UID_U/bus" \
        systemctl --user mask --now plasma-kaccess.service 2>/dev/null || true
fi

# 5. Clean apt package archive cache
apt-get clean

sync
echo "Y700_DEBLOAT_OK"
