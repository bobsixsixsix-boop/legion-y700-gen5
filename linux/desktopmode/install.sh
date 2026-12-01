#!/bin/sh
# Install y700-desktopmode on the tablet (root, from a copy of this directory: /usr/local/src/y700-desktopmode/;
# README「桌面模式」):
#   /usr/local/bin/y700-desktopmode                              the switcher (runs as the desktop user)
#   /usr/local/libexec/y700-desktopmode-kick                     udev's RUN: starts it when an input device comes or goes
#   /etc/udev/rules.d/90-y700-desktopmode.rules
#   ~<uid 1000>/.config/systemd/user/y700-desktopmode.service    once at every login; enabled
# tests/classify.sh (the device rules on fixture trees) must pass first, or nothing is installed.
# Then the first apply, AT ONCE: with a mouse connected the screen goes to the KDE desktop now (the shellbar stops,
# the KDE panel comes). Y700_DM_NOAPPLY=1: not now, at the next device change or login.
# --remove: back to the tablet UI (what the desktop mode switched off comes back, the panel goes), kwinrc's
# [Input] TabletMode back to KWin's automatic (as before 11-24), the keyboard's flag gone, then the files above and
# the state in ~/.config/y700-desktopmode. Not logged in: the kwinrc part only; a KDE panel left in the layout
# then stays until removed by hand (right-click, 编辑模式, 删除面板).
set -eu
cd "$(dirname "$0")"
U=$(getent passwd 1000 | cut -d: -f1); H=$(getent passwd 1000 | cut -d: -f6)
RUN="sudo -u $U env HOME=$H XDG_RUNTIME_DIR=/run/user/1000 DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/1000/bus"
unit=$H/.config/systemd/user/y700-desktopmode.service
CONF=$H/.config/y700-desktopmode

if [ "${1:-}" = --remove ]; then
    rm -f /etc/udev/rules.d/90-y700-desktopmode.rules
    udevadm control --reload || true
    did_live=0
    if [ -S /run/user/1000/bus ] && [ -x /usr/local/bin/y700-desktopmode ] && \
       $RUN busctl --user --timeout=3 status org.kde.KWin >/dev/null 2>&1; then
        if $RUN /usr/local/bin/y700-desktopmode off; then did_live=1; fi
    fi
    if [ "$did_live" = 0 ]; then
        echo "no live KWin session (or off failed): restoring kwinrc directly"
        if [ -e "$CONF/plugins-off" ]; then
            for p in $(cat "$CONF/plugins-off"); do $RUN kwriteconfig6 --file kwinrc --group Plugins --key "${p}Enabled" true; done
        fi
        [ -e "$CONF/stage-off" ] && $RUN kwriteconfig6 --file kwinrc --group Script-y700-stage --key Active true
    fi
    $RUN kwriteconfig6 --file kwinrc --group Script-y700-edge --key Desktop false || true
    $RUN kwriteconfig6 --file kwinrc --group Input --key TabletMode --delete --notify || true
    systemctl --user -M "$U@" disable y700-desktopmode.service 2>/dev/null || true
    rm -f "$unit" /usr/local/bin/y700-desktopmode /usr/local/libexec/y700-desktopmode-kick /run/user/1000/y700-osk.noauto
    rm -rf "${CONF:?}" /run/user/1000/y700-desktopmode
    systemctl --user -M "$U@" daemon-reload 2>/dev/null || true
    echo REMOVE_OK
    exit 0
fi

out=$(bash tests/classify.sh 2>&1) || { echo "$out" | tail -25; echo "INSTALL_FAIL tests/classify.sh"; exit 1; }
echo "$out" | tail -1
bash -n y700-desktopmode && sh -n y700-desktopmode-kick
install -m755 y700-desktopmode /usr/local/bin/y700-desktopmode.new && mv /usr/local/bin/y700-desktopmode.new /usr/local/bin/y700-desktopmode
install -d /usr/local/libexec
install -m755 y700-desktopmode-kick /usr/local/libexec/y700-desktopmode-kick
install -m644 90-y700-desktopmode.rules /etc/udev/rules.d/90-y700-desktopmode.rules
install -d -o "$U" -g "$U" "$H/.config/systemd/user"
install -o "$U" -g "$U" -m644 y700-desktopmode.service "$unit"
sync
udevadm control --reload
systemctl --user -M "$U@" daemon-reload
systemctl --user -M "$U@" enable y700-desktopmode.service
if [ -z "${Y700_DM_NOAPPLY:-}" ] && [ -S /run/user/1000/bus ]; then
    $RUN /usr/local/bin/y700-desktopmode apply --force || true
    $RUN /usr/local/bin/y700-desktopmode status || true
fi
echo INSTALL_OK
