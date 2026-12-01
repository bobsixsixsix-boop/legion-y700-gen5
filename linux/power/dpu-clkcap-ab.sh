#!/bin/bash
# dpu-clkcap-ab.sh: what does the MDP core clock pinned at its 650 MHz top OPP (MMCX at TURBO) cost on a still screen?
# (11-12, owner: 「测吧，我不碰平板」 to README「续航速查」11-12 第二轮.) Upstream _dpu_core_perf_calc_clk sizes the clock
# for the whole width: 1904 x vtotal 3400 x 120 x 1.05 = 815.7 MHz, above the top OPP, so it sits at 650 MHz whenever
# the screen is on. Per layer mixer (dual DSI, two LMs) it is 407.8 MHz. This caps the clock through the DPU driver's
# debugfs variable core_perf/max_core_clk_rate (a u64 in struct dpu_core_perf, not a register) and measures each cap.
# A new cap only takes effect when the crtc is enabled again (_dpu_core_perf_crtc_update sets the clock only when the
# computed rate changes), so every arm is: write the cap with the screen off -> DPMS on -> settle -> sample -> DPMS off.
# 532 MHz passes upstream's own mode check (dpu_crtc_mode_valid: mode clock 915.6 MHz x 1.05 / 2 for 3D merge =
# 480.7 MHz); 417 MHz passes the per-pipe plane check (952 x 3400 x 120 = 388.4 MHz) but not that mode check, and
# KWin's DPMS on IS a full modeset test that runs it: 11-12 22:55 the 417 arm got "Atomic modeset test failed!
# Invalid argument" x6 and the screen stayed off (also the trap's first DPMS on, right after; a later one worked).
# So 532 MHz (NOM) is the lowest cap that can work, and the default runs only 650 / 532. Guard: the DSI encoder's underrun counter
# (dri/1/encoder-0/status, software counters; reset at every enable) going above 2 per interface in the first 5 s or
# rising at all after the settle, a vblank / pp-done timeout in the kernel log, or a KWin commit failure stops the run;
# the trap writes the original cap back and cycles DPMS once to check the clock is back.
# NOT a guard: a devcoredump. Every screen-on already has one underrun per interface at 650 MHz, and the DPU
# snapshots itself on the first underrun after an enable (dpu_encoder_underrun_callback -> msm_disp_snapshot_state,
# no log line, kept 5 min) - the first run, 11-12 22:35, stopped on that at the unchanged cap.
# ON BATTERY, screen off at the start; under systemd-run, no ssh while it runs (~13 min):
#   systemd-run --unit y700-dpuclk-ab --collect /root/dpu-clkcap-ab.sh      CAPS / SETTLE / SECS override
#   log /var/log/y700-dpuclk-ab.txt, per-second powers /var/log/y700-dpuclk-ab.raw (Y700_POWERSAMPLE_RAW format)
# Reads besides the sampler: pm_genpd/mmcx, clk/disp_cc_mdss_mdp_clk/clk_rate, core_perf/{core_clk_rate,
# max_core_clk_rate}, the qnm_mdp line of interconnect_summary - software state; no register file.
set -u
U=(sudo -u user env XDG_RUNTIME_DIR=/run/user/1000 DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/1000/bus WAYLAND_DISPLAY=wayland-0 HOME=/home/user LANG=C.UTF-8)
LOG=/var/log/y700-dpuclk-ab.txt; RAW=/var/log/y700-dpuclk-ab.raw
CP=/sys/kernel/debug/dri/9801000.display-controller/debug/core_perf	# dri/1 and dri/128 are the same device
SETTLE=${SETTLE:-20}; SECS=${SECS:-90}
CAPS=${CAPS:-"650000000 532000000 650000000 532000000 650000000 532000000"}	# never below 480700000 (see above)
OUT=DSI-1
log() { echo "$(date +%T) $*" >> $LOG; }
dpms() { cat /sys/class/drm/card*-$OUT/dpms 2>/dev/null | head -1; }
curmode() { "${U[@]}" kscreen-doctor -o 2>/dev/null | sed 's/\x1b\[[0-9;]*m//g' | grep -oE '[0-9]+:[0-9x]+@[0-9.]+\*' | cut -d: -f1; }
dpms_set() { "${U[@]}" kscreen-doctor --dpms "$1" >/dev/null 2>&1; sleep 3; }

bat=$(cat /sys/class/power_supply/qcom-battmgr-bat/status 2>/dev/null)
dpms0=$(dpms)
if [ "$bat" != Discharging ] || [ "$dpms0" != Off ]; then
	log "not started: battery $bat, dpms $dpms0 (needs Discharging + Off = on battery and nobody using it)"; exit 1
fi
cap0=$(cat $CP/max_core_clk_rate 2>/dev/null)
[ "$cap0" = 650000000 ] || { log "not started: max_core_clk_rate is '$cap0', expected 650000000"; exit 1; }
mode0=$(curmode)
[ "$mode0" = 1 ] || { log "not started: mode '$mode0', expected 1 (120 Hz)"; exit 1; }

SB=(busctl --user call org.kde.ScreenBrightness /org/kde/ScreenBrightness/display0 org.kde.ScreenBrightness.Display)
bright() { "${U[@]}" busctl --user get-property org.kde.ScreenBrightness /org/kde/ScreenBrightness/display0 org.kde.ScreenBrightness.Display Brightness | awk '{print $2}'; }
setbright() { "${U[@]}" "${SB[@]}" SetBrightness iu "$1" 1 >/dev/null; }
MINI=/run/y700-dpuclk-ab.minimized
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
state() {
	local d=/sys/kernel/debug
	log "$1 cap=$(cat $CP/max_core_clk_rate) core_clk_rate=$(cat $CP/core_clk_rate) underruns=$(urun) devcoredumps=$(ncd)" \
		"mmcx perf=$(cat $d/pm_genpd/mmcx/perf_state 2>/dev/null) state=$(cat $d/pm_genpd/mmcx/current_state 2>/dev/null)" \
		"mdp_clk=$(cat $d/clk/disp_cc_mdss_mdp_clk/clk_rate 2>/dev/null) dpms=$(dpms) mode=$(curmode)" \
		"$(grep -m1 '^qnm_mdp' $d/interconnect/interconnect_summary 2>/dev/null | awk '{print "qnm_mdp avg=" $2 " peak=" $3}')"
}
ncd() { ls -d /sys/class/devcoredump/devcd* 2>/dev/null | wc -l; }
ENC=/sys/kernel/debug/dri/1/encoder-0/status	# intf 1 + 2 = the two DSI halves (checked 11-12)
urun() { grep -oE 'underrun: *[0-9]+' $ENC 2>/dev/null | awk '{s += $2} END {print s + 0}'; }
bad() {	# $1 = epoch: display trouble since then? prints it into the log
	local k w
	k=$(journalctl -k --no-hostname -q --since "@$1" 2>/dev/null | grep -iE 'underrun|vblank timeout|pp.?done|timeout.*(vsync|vblank|frame)|dpu.*(error|fail)|\[dpu error\]|E2BIG' | head -5)
	w=$(journalctl --no-hostname -q _UID=1000 --since "@$1" 2>/dev/null | grep -iE 'kwin.*(atomic|commit|pageflip|page flip).*(fail|error)|Atomic modeset test failed' | head -5)
	if [ -n "$k$w" ]; then
		log "TROUBLE since $(date -d @$1 +%T)"
		[ -n "$k" ] && echo "$k" | sed 's/^/    kernel: /' >> $LOG
		[ -n "$w" ] && echo "$w" | sed 's/^/    user: /' >> $LOG
		return 0
	fi
	return 1
}

b0=$(bright)
ab0=$("${U[@]}" systemctl --user is-active y700-autobright.service)
HUD=/home/user/.local/bin/y700-hud-toggle
hud0=$("${U[@]}" $HUD status 2>/dev/null)
INH=
restore() {
	echo "$cap0" > $CP/max_core_clk_rate
	# the cap is only applied on the next crtc enable: cycle once and check the clock really is back at 650 MHz
	[ "$(dpms)" = On ] && dpms_set off
	dpms_set on; sleep 2
	[ "$(dpms)" = On ] || { dpms_set off; dpms_set on; sleep 2; }	# 11-12 22:55: the first on after a failed commit was ignored
	state "restored cap"
	[ -n "$hud0" ] && [ "$hud0" != off ] && "${U[@]}" $HUD "$hud0" >/dev/null 2>&1
	desktop false
	setbright "$b0"
	[ "$ab0" = active ] && "${U[@]}" systemctl --user start y700-autobright.service
	[ -n "$INH" ] && { pkill -P "$INH" 2>/dev/null; kill "$INH" 2>/dev/null; }
	[ "$dpms0" = Off ] && dpms_set off
	log "restored: cap $(cat $CP/max_core_clk_rate) (was $cap0), mode $(curmode) (was $mode0), brightness $(bright) (was $b0), autobright $("${U[@]}" systemctl --user is-active y700-autobright.service) (was $ab0), HUD $("${U[@]}" $HUD status 2>/dev/null) (was $hud0), dpms $(dpms) (was $dpms0)"
}
trap restore EXIT
trap 'exit 1' INT TERM

[ "$ab0" = active ] && "${U[@]}" systemctl --user stop y700-autobright.service	# the backlight must not move between arms
[ -n "$hud0" ] && [ "$hud0" != off ] && "${U[@]}" $HUD off >/dev/null 2>&1
"${U[@]}" kde-inhibit --power --screenSaver sleep 1800 >/dev/null 2>&1 </dev/null & INH=$!	# no idle dim / screen-off
dpms_set on
desktop true
dpms_set off
log "start: battery $(cat /sys/class/power_supply/qcom-battmgr-bat/capacity)%, brightness $b0, autobright $ab0, HUD $hud0, mode $mode0, cap $cap0, settle $SETTLE s, $SECS s per arm, caps $CAPS"
i=0
for cap in $CAPS; do
	i=$((i + 1)); tag="arm$i-$((cap / 1000000))MHz"
	echo "$cap" > $CP/max_core_clk_rate
	t0=$(date +%s)
	dpms_set on
	sleep 2
	bad "$t0" && { log "STOP at $tag (settle)"; exit 1; }
	u5=$(urun)
	[ "$u5" -gt 4 ] && { log "STOP at $tag: $u5 underruns 5 s after the screen came on"; exit 1; }
	sleep $((SETTLE - 5))
	state "$tag start"
	u1=$(urun)
	[ "$u1" -gt "$u5" ] && { log "STOP at $tag: underruns still rising in the settle ($u5 -> $u1)"; exit 1; }
	Y700_POWERSAMPLE_RAW=$RAW /usr/local/libexec/y700-powersample.py "$SECS" "$tag" >> $LOG 2>&1
	state "$tag end"
	bad "$t0" && { log "STOP at $tag (during the sample)"; exit 1; }
	[ "$(urun)" -gt "$u1" ] && { log "STOP at $tag: underruns during the sample ($u1 -> $(urun))"; exit 1; }
	dpms_set off
done
log done
