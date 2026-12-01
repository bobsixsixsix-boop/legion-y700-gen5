#!/bin/bash
# cpufreq-verify.sh - read-only: does the SCMI firmware deliver the CPU frequency the kernel asks for?
# Builds freqprobe next to itself, then loads the last CPU of every cpufreq policy for SECS seconds (default 8).
# Writes nothing under /sys or /proc; no debugfs.  Run as root on the tablet: bash cpufreq-verify.sh [SECS]
set -u
export LC_ALL=C
D=$(dirname "$(readlink -f "$0")")
SECS=${1:-8}
CF=/sys/devices/system/cpu/cpufreq

echo "== $(date '+%F %T') $(uname -r) online=$(cat /sys/devices/system/cpu/online)"
echo "bat=$(cat /sys/class/power_supply/*/status 2>/dev/null | tr '\n' ' ') boost=$(cat $CF/boost 2>/dev/null)"
for z in /sys/class/thermal/thermal_zone*; do
    t=$(cat "$z/temp" 2>/dev/null) || continue
    echo "$t $(cat "$z/type")"
done | sort -rn | head -3 | awk '{printf "hot: %s %.1f C\n", $2, $1/1000}'
for c in /sys/class/thermal/cooling_device*; do
    s=$(cat "$c/cur_state" 2>/dev/null) || continue
    [ "$s" != 0 ] && echo "cooling: $(cat "$c/type") cur_state=$s"
done

cc -O2 -Wall -o "$D/freqprobe" "$D/freqprobe.c" || { echo "build failed"; exit 2; }

tis() { cat "$1/stats/time_in_state" 2>/dev/null; }
for p in "$CF"/policy*; do
    cpus=$(cat "$p/related_cpus")
    cpu=${cpus##* }
    echo
    echo "== ${p##*/}: cpus=[$cpus] driver=$(cat "$p/scaling_driver") gov=$(cat "$p/scaling_governor")" \
         "min=$(cat "$p/scaling_min_freq") max=$(cat "$p/scaling_max_freq") hwmax=$(cat "$p/cpuinfo_max_freq")"
    echo "levels: $(cat "$p/scaling_available_frequencies")"
    echo "boost:  $(cat "$p/scaling_boost_frequencies" 2>/dev/null)"
    before=$(tis "$p")
    "$D/freqprobe" "$cpu" "$SECS"
    after=$(tis "$p")
    # time_in_state is in 10 ms units: what the kernel believes it ran at during the probe
    if [ -n "$before" ]; then
        echo "time_in_state delta (kHz: s):"
        paste <(echo "$before") <(echo "$after") | awk '$4 > $2 {printf "  %s: %.2f\n", $1, ($4 - $2) / 100}'
    fi
done
echo
echo "== scmi lines in dmesg"
dmesg 2>/dev/null | grep -i 'scmi' | head -20
