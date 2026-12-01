#!/bin/sh
# Build, test and install the Rust y700-refresh-auto on the tablet (run as root from this directory):
#   /usr/local/libexec/y700-refresh-auto                              (one it replaces: /root/y700-refresh-auto.bak-<time>)
#   /home/user/.config/systemd/user/y700-refresh-auto.service     (../y700-refresh-auto.service: ExecStart and
#                                                                      ExecStopPost --restore point at the binary above)
#   /etc/tmpfiles.d/y700-refresh-hint.conf                            (../y700-refresh-hint.conf: the desktop user's
#                                                                      group may write the kernel's idle_refresh_cap,
#                                                                      the video hint; applied at once and at every
#                                                                      boot; nothing happens on a kernel without it)
#   /home/user/.local/share/kwin/scripts/y700-refresh-auto/      (../kwin-script, since 11-21: its coveringWindow
#                                                                      report and this daemon go together; the daemon
#                                                                      reloads it in KWin when it starts)
# The unit it replaces is kept as /root/y700-refresh-auto.service.bak-<time>. try-restart: a stopped service stays
# stopped; a running one gets SIGTERM (the old daemon puts the base rate back itself, ExecStopPost --restore too) and
# the new one starts. The mpv script, wiliwili's patch, the Chrome host, the config file
# (~/.config/y700-refresh-auto.json), the state files and the fg log stay as they are.
# Not ../install.sh: that one installs the Python daemon to ~/.local/bin and would put this unit in place without the
# binary it starts.
# Rollback to Python (git 669f79f linux/display/refresh-auto/y700-refresh-auto, still at ~/.local/bin/y700-refresh-auto;
# same config and state files, nothing to convert):
#   install -o user -g user -m644 /root/y700-refresh-auto.service.bak-<time> /home/user/.config/systemd/user/y700-refresh-auto.service
#   systemctl --user -M user@ daemon-reload && systemctl --user -M user@ try-restart y700-refresh-auto
set -e
cd "$(dirname "$0")"
cargo build --release --offline
cargo test --release --offline
now=$(date +%Y%m%d-%H%M%S)
bin=/usr/local/libexec/y700-refresh-auto
unit=/home/user/.config/systemd/user/y700-refresh-auto.service
[ -e $bin ] && cp -p $bin /root/y700-refresh-auto.bak-$now
[ -e $unit ] && cp -p $unit /root/y700-refresh-auto.service.bak-$now
install -m755 target/release/y700-refresh-auto $bin.new
mv $bin.new $bin
install -o user -g user -m644 ../y700-refresh-auto.service $unit
install -m644 ../y700-refresh-hint.conf /etc/tmpfiles.d/y700-refresh-hint.conf
systemd-tmpfiles --create /etc/tmpfiles.d/y700-refresh-hint.conf
kw=/home/user/.local/share/kwin/scripts/y700-refresh-auto   # its parents: ../install.sh made them (10-16)
install -d -o user -g user $kw $kw/contents $kw/contents/code
install -o user -g user -m644 ../kwin-script/metadata.json $kw/metadata.json
install -o user -g user -m644 ../kwin-script/contents/code/main.js $kw/contents/code/main.js
sync
systemctl --user -M user@ daemon-reload
systemctl --user -M user@ try-restart y700-refresh-auto
echo INSTALL_OK
