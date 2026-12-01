#!/bin/bash
# ddrvote-probe.sh: who holds DDR at >= 1353 MHz while the screen is on (README「续航速查」11-12 线索).
# Run as root under systemd-run (no ssh in the windows: ssh logins wake every core and move the CPU votes):
#   systemd-run --unit=y700-ddrvote-$(date +%H%M) /root/ddrvote-probe.sh /root/ddrvote-<tag>
# Reads only, except DPMS: lights the panel if it was off and puts it back off at the end.
# debugfs it reads (作者 11-12「查一下亮屏 DDR 1353 那个」): qcom_stats/ddr_stats (each read sends one QMP freqsync
# to AOP, up to 1 s) and interconnect/interconnect_summary - both software state. No register file, nothing written.
# The 11-12 run also read dri/*/crtc-*/state (cached DPU perf numbers, no register access); taken out after: live-ro3.sh
# keeps all of dri/* out, and qnm_mdp in interconnect_summary carries the same avg/peak. qcom_cmd_db is not on this kernel.
# NEVER read crtc-*/state: every read is one kernel WARNING (dpu_crtc_debugfs_state_show -> dpu_crtc_get_intf_mode()
# without crtc->mutex, WARN_ON(!drm_modeset_is_locked), dpu_crtc.c:630 in y21) - 36 of them on 11-12, kernel tainted W.
# Results of that run: runs/diag/20261112-ddrvote/ (README「续航速查」11-12).
set -u
D=${1:-/root/ddrvote-$(date +%Y%m%d-%H%M)}
mkdir -p "$D" || exit 1
U=(sudo -u user env XDG_RUNTIME_DIR=/run/user/1000 DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/1000/bus WAYLAND_DISPLAY=wayland-0 LANG=C.UTF-8)
DS=/sys/kernel/debug/qcom_stats/ddr_stats
IC=/sys/kernel/debug/interconnect/interconnect_summary
GPU=/sys/devices/platform/soc@0/3d00000.gpu
log() { echo "$(date +%T.%N | cut -c1-12) $*" >> "$D/log.txt"; }
snap() {	# $1 = tag: ddr_stats, the devfreq votes, GPU runtime state, the DPU crtc perf state
	cat $DS > "$D/ddr-$1.txt" 2>&1
	{ for n in ddr llcc 3d00000.gpu; do echo "devfreq $n $(cat /sys/class/devfreq/$n/cur_freq 2>/dev/null)"; done
	  echo "gpu runtime $(cat $GPU/power/runtime_status 2>/dev/null)"
	} > "$D/state-$1.txt" 2>&1
	log "snap $1"
}
dpms0=$(cat /sys/class/drm/card*-DSI-1/dpms 2>/dev/null | head -1)
log "start dpms=$dpms0 $(cat /sys/class/power_supply/battery/status 2>/dev/null)"
tb323fu-ctl refresh > "$D/refresh-start.txt" 2>&1

# screen-off baseline: 30 s
snap off0; sleep 30; snap off1
cat $IC > "$D/icc-off.txt" 2>&1

# screen on, idle desktop: settle 15 s (the panel's idle downclock goes 120 -> 60 after 1 s, -> 30 after 5 s), then 30 s
"${U[@]}" kscreen-doctor --dpms on >/dev/null 2>&1
log "dpms on -> $(cat /sys/class/drm/card*-DSI-1/dpms 2>/dev/null | head -1)"
sleep 15
snap on0; sleep 30; snap on1
cat $IC > "$D/icc-on.txt" 2>&1
tb323fu-ctl refresh > "$D/refresh-on.txt" 2>&1
for i in $(seq 20); do cat /sys/class/devfreq/ddr/cur_freq; sleep 1; done > "$D/ddr-devfreq-1s-on.txt" 2>&1

[ "$dpms0" = Off ] && "${U[@]}" kscreen-doctor --dpms off >/dev/null 2>&1
sleep 3	# 11-12: read straight after kscreen-doctor it still said On; the panel was Off a minute later
log "done dpms=$(cat /sys/class/drm/card*-DSI-1/dpms 2>/dev/null | head -1)"
