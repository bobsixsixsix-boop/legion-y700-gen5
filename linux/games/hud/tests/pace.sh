#!/bin/bash
# pace.sh [LOG]: the HUD sampler's cadence on the live panel (README「性能浮层」第三轮、第四轮): one sample every
# 0.5 s while the screen is in use (per second until 11-23), every 6 s once it is still. Run as root, the screen off (= nobody using the tablet) and the
# HUD on (y700-hud-toggle), detached so an ssh drop cannot cut it short:
#   systemd-run --unit hud-pace --collect /bin/bash <this dir>/pace.sh
# Lights the screen for about 65 s (kde-inhibit keeps it on) and runs pace.py; nothing in the session is touched:
# no input, no windows moved; idle_refresh_min_hz is raised to 120 for 16 s to stand in for a hand on the screen
# (pace.py writes idle_refresh_policy's own value back after each change so it lands at once).
# Puts back min_hz (pace.py), DPMS and the inhibit. Also logs the kernel's base mode after the wake and the touch
# chip's resets and the display errors during the run. LOG (default /root/hud-pace.log): numbers only, the verdict
# is the HUDPACE_PASS / HUDPACE_FAIL line.
set -u
export LC_ALL=C
LOG=${1:-/root/hud-pace.log}; : > "$LOG"
TESTS=$(cd "$(dirname "$0")" && pwd)
P=/sys/module/msm/parameters
U=(sudo -u user env XDG_RUNTIME_DIR=/run/user/1000 DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/1000/bus WAYLAND_DISPLAY=wayland-0 HOME=/home/user LANG=C.UTF-8)
log() { echo "$(date +%T.%3N) $*" >> "$LOG"; }
dpms() { cat /sys/class/drm/card*-DSI-1/dpms 2>/dev/null | head -1; }
field() { awk -v k="$1" '{for (i = 1; i < NF; i++) if ($i == k) print $(i + 1)}' $P/idle_refresh_state; }
dpms0=$(dpms)
if [ "$dpms0" != Off ]; then log "ABORT: screen is $dpms0 (someone may be using the tablet)"; exit 0; fi
hud=$("${U[@]}" systemctl --user is-active y700-hud-overlay.service)
if [ "$hud" != active ]; then log "ABORT: HUD service $hud"; exit 0; fi
[ -f "$TESTS/pace.py" ] || { log "ABORT: $TESTS/pace.py missing"; exit 0; }
T0=$(date +%s); INH=
restore() {
	trap - EXIT
	[ "$(cat $P/idle_refresh_min_hz)" = "$MIN0" ] || echo "$MIN0" > $P/idle_refresh_min_hz
	"${U[@]}" kscreen-doctor --dpms off >/dev/null 2>&1
	[ -n "$INH" ] && { pkill -P $INH 2>/dev/null; kill $INH 2>/dev/null; }
	sleep 3
	log "restored: min_hz $(cat $P/idle_refresh_min_hz), dpms $(dpms)"
	log "touch-chip resets since the start: $(journalctl --no-hostname -k --since "@$T0" 2>/dev/null | grep -a -c 'Recover for fw reset')"
	log "kernel display errors since the start: $(journalctl --no-hostname -k --since "@$T0" 2>/dev/null | grep -a -ciE 'underrun|vblank timeout|dpu error|pp_done|frame done timeout')"
	log "HUD unit lines since the start: $("${U[@]}" journalctl --user --no-hostname -u y700-hud-overlay.service --since "@$T0" -o cat 2>/dev/null | grep -c .)"
}
MIN0=$(cat $P/idle_refresh_min_hz)
trap restore EXIT
trap 'exit 1' INT TERM
log "start: min_hz $MIN0, policy $(field policy), base $(field base) (screen off: the last mode's)"
"${U[@]}" kde-inhibit --power --screenSaver sleep 120 >/dev/null 2>&1 </dev/null & INH=$!
"${U[@]}" kscreen-doctor --dpms on >/dev/null 2>&1; sleep 2
log "screen $(dpms); kernel base $(field base) live $(field live) hz $(field hz); KDE mode $("${U[@]}" kscreen-doctor -o 2>/dev/null | sed 's/\x1b\[[0-9;]*m//g' | grep -oE '[0-9]+:[0-9x]+@[0-9.]+\*' | cut -d: -f1)"
python3 "$TESTS/pace.py" >> "$LOG" 2>&1
