#!/bin/bash
# dpu-mode-ab.sh: does the display controller's 120 Hz sizing cost power on a still screen? (11-12, owner:
# 「那亮屏多出来的 0.45 W 到底花在哪了」)
# On a still screen the panel already idles at 30 Hz (tb323fu helper, Policy auto: LiveRate 30), but the DPU keeps
# sizing its core clock and bandwidth for the 120 Hz mode (crtc state 11-12 19:51: core_clk_rate 815673600,
# bw_ctl 3728794k, runs/diag/20261112-ddrvote/). Arm A = KDE mode 1 (120 Hz, idling at 30); arm B = mode 5 (a real
# 30 Hz mode, so the DPU sizes for 30). Same panel rate, same backlight, every window minimized: the difference is
# what the over-sizing costs (MDP core clock, the MMCX rail's corner).
# ON BATTERY, screen off at the start (= nobody using it); under systemd-run, no ssh while it runs:
#   systemd-run --unit y700-dpumode-ab --collect /root/dpu-mode-ab.sh        (~11 min; SETTLE/SECS/PAIRS override)
#   log /var/log/y700-dpumode-ab.txt, per-second powers /var/log/y700-dpumode-ab.raw (Y700_POWERSAMPLE_RAW format)
# The refresh-auto daemon is stopped for the run (it puts a foreign 30 Hz back to its 120 base within a second,
# logic.rs test "a foreign switch to 30") and the performance HUD is turned off (it repaints every second, so arm A
# would never idle down). 120 <-> 30 is the in-place switch of one timing family (0065/0066): no blanking.
# Everything is put back by the trap: mode, refresh-auto, HUD, windows, brightness, autobright, DPMS.
# Reads besides the power sampler: pm_genpd/mmcx perf_state + current_state, clk/disp_cc_mdss_mdp_clk/clk_rate,
# the qnm_mdp line of interconnect_summary - software state; no register dump, nothing under dri/.
set -u
U=(sudo -u user env XDG_RUNTIME_DIR=/run/user/1000 DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/1000/bus WAYLAND_DISPLAY=wayland-0 HOME=/home/user LANG=C.UTF-8)
LOG=/var/log/y700-dpumode-ab.txt; RAW=/var/log/y700-dpumode-ab.raw
SETTLE=${SETTLE:-20}; SECS=${SECS:-90}; PAIRS=${PAIRS:-3}
OUT=DSI-1; MA=1; MB=5	# kscreen-doctor -o 11-12: 1 = 1904x3040@120 (preferred, the one in use), 5 = 1904x3040@30
log() { echo "$(date +%T) $*" >> $LOG; }
dpms() { cat /sys/class/drm/card*-$OUT/dpms 2>/dev/null | head -1; }
curmode() { "${U[@]}" kscreen-doctor -o 2>/dev/null | sed 's/\x1b\[[0-9;]*m//g' | grep -oE '[0-9]+:[0-9x]+@[0-9.]+\*' | cut -d: -f1; }

bat=$(cat /sys/class/power_supply/qcom-battmgr-bat/status 2>/dev/null)
dpms0=$(dpms)
if [ "$bat" != Discharging ] || [ "$dpms0" != Off ]; then
	log "not started: battery $bat, dpms $dpms0 (needs Discharging + Off = on battery and nobody using it)"; exit 1
fi
mode0=$(curmode)
[ "$mode0" = $MA ] || { log "not started: current mode is '$mode0', expected $MA"; exit 1; }

SB=(busctl --user call org.kde.ScreenBrightness /org/kde/ScreenBrightness/display0 org.kde.ScreenBrightness.Display)
bright() { "${U[@]}" busctl --user get-property org.kde.ScreenBrightness /org/kde/ScreenBrightness/display0 org.kde.ScreenBrightness.Display Brightness | awk '{print $2}'; }
setbright() { "${U[@]}" "${SB[@]}" SetBrightness iu "$1" 1 >/dev/null; }
MINI=/run/y700-dpumode-ab.minimized
desktop() {	# same as y700-powerbench.sh: minimize every normal window, later restore exactly those
	if [ "$1" = true ]; then
		echo 'for (const w of workspace.windowList()) if (w.normalWindow && !w.minimized) { w.minimized = true; out(w.internalId); }' \
			| /usr/local/libexec/kwin-eval.sh > $MINI 2>/dev/null
		log "minimized $(wc -l < $MINI) windows"
	elif [ -s $MINI ]; then
		ids=$(sed 's/.*/"&"/' $MINI | paste -sd, -)
		echo "const ids = [$ids]; for (const w of workspace.windowList()) if (ids.includes(String(w.internalId))) w.minimized = false;" \
			| /usr/local/libexec/kwin-eval.sh >/dev/null 2>&1
		rm -f $MINI
	fi
}
setmode() { "${U[@]}" kscreen-doctor output.$OUT.mode.$1 >/dev/null 2>&1; log "mode -> $1 (now $(curmode))"; }
state() {	# MMCX corner, MDP clock, the display's interconnect vote, and which KDE mode is current
	local d=/sys/kernel/debug
	log "$1 mode=$(curmode) mmcx perf=$(cat $d/pm_genpd/mmcx/perf_state 2>/dev/null) state=$(cat $d/pm_genpd/mmcx/current_state 2>/dev/null)" \
		"mdp_clk=$(cat $d/clk/disp_cc_mdss_mdp_clk/clk_rate 2>/dev/null)" \
		"$(grep -m1 '^qnm_mdp' $d/interconnect/interconnect_summary 2>/dev/null | awk '{print "qnm_mdp avg=" $2 " peak=" $3}')"
}

b0=$(bright)
ab0=$("${U[@]}" systemctl --user is-active y700-autobright.service)
ra0=$("${U[@]}" systemctl --user is-active y700-refresh-auto.service)
HUD=/home/user/.local/bin/y700-hud-toggle
hud0=$("${U[@]}" $HUD status 2>/dev/null)
INH=
restore() {
	[ "$(curmode)" = "$mode0" ] || setmode "$mode0"
	[ "$ra0" = active ] && "${U[@]}" systemctl --user start y700-refresh-auto.service
	[ -n "$hud0" ] && [ "$hud0" != off ] && "${U[@]}" $HUD "$hud0" >/dev/null 2>&1
	desktop false
	setbright "$b0"
	[ "$ab0" = active ] && "${U[@]}" systemctl --user start y700-autobright.service
	[ -n "$INH" ] && { pkill -P "$INH" 2>/dev/null; kill "$INH" 2>/dev/null; }
	[ "$dpms0" = Off ] && "${U[@]}" kscreen-doctor --dpms off >/dev/null 2>&1
	sleep 3
	log "restored: mode $(curmode) (was $mode0), brightness $(bright) (was $b0), autobright $("${U[@]}" systemctl --user is-active y700-autobright.service) (was $ab0), refresh-auto $("${U[@]}" systemctl --user is-active y700-refresh-auto.service) (was $ra0), HUD $("${U[@]}" $HUD status 2>/dev/null) (was $hud0), dpms $(dpms) (was $dpms0)"
}
trap restore EXIT
trap 'exit 1' INT TERM

[ "$ab0" = active ] && "${U[@]}" systemctl --user stop y700-autobright.service	# the backlight must not move between arms
[ "$ra0" = active ] && "${U[@]}" systemctl --user stop y700-refresh-auto.service	# would put mode 5 back to 120
[ -n "$hud0" ] && [ "$hud0" != off ] && "${U[@]}" $HUD off >/dev/null 2>&1
"${U[@]}" kde-inhibit --power --screenSaver sleep 1800 >/dev/null 2>&1 </dev/null & INH=$!	# no idle dim / screen-off
"${U[@]}" kscreen-doctor --dpms on >/dev/null 2>&1; sleep 2
desktop true
log "start: battery $(cat /sys/class/power_supply/qcom-battmgr-bat/capacity)%, brightness $b0, autobright $ab0, refresh-auto $ra0, HUD $hud0, mode $mode0, settle $SETTLE s, $SECS s per arm, $PAIRS pairs"
for i in $(seq "$PAIRS"); do
	for m in $MA $MB; do
		[ "$(curmode)" = $m ] || setmode $m
		sleep "$SETTLE"
		state "pair$i-mode$m start"
		Y700_POWERSAMPLE_RAW=$RAW /usr/local/libexec/y700-powersample.py "$SECS" "pair$i-mode$m" >> $LOG 2>&1
		state "pair$i-mode$m end"
	done
done
log done
