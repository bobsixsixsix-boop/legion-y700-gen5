#!/bin/bash
# tests/status/run.sh (2026-11-15): does the status bar (src/status.cpp) still follow battery, Wi-Fi, Bluetooth and
# the keyboard's / mouse's battery, and does it stay quiet on the changes it does not show? Until 11-15 any
# PropertiesChanged of UPower, NetworkManager or BlueZ re-read all four (96 UPower calls a minute with the screen off
# on Gen5, Steam asking UPower for a refresh every 2 s; status.h has the story).
# Builds status.cpp alone with probe.cpp (cmake, Qt6 Core + DBus), starts a private bus (dbus-daemon) with
# fake-bus.py on it as the three services, points the probe's system bus there (DBUS_SYSTEM_BUS_ADDRESS) and drives the
# fake: noise steps (changes the bar does not show: the battery's and the charger's own objects, the DisplayDevice's
# EnergyRate, a neighbour access point's Strength, NetworkManager's Connectivity, a device's RSSI) must cause no call
# at all; the real ones must show, the battery's level and the access point's Strength without a call either.
# Nothing of the session or the real system bus is touched: any user, any machine with Qt 6 dev, cmake, dbus-daemon,
# python3-dbus and python3-gi. Tested on Gen5 (as root, outside the session).
#   bash run.sh [SRC]      SRC: a directory with another status.cpp / status.h (the old one: all noise steps FAIL)
# Lines: "PASS step" / "FAIL step: what was seen", last "status: N failures [steps]". Logs in $OUT (/tmp/y700-status-test).
set -u
export LC_ALL=C
HERE=$(cd "$(dirname "$0")" && pwd)
SRC=$(cd "${1:-$HERE/../../y700-shellbar/src}" && pwd)
OUT=${OUT:-/tmp/y700-status-test}
rm -rf "$OUT"
mkdir -p "$OUT"
if ! { cmake -S "$HERE" -B "$OUT/build" -DSRC="$SRC" && cmake --build "$OUT/build" -j4; } >"$OUT/build.log" 2>&1; then
	echo "FAIL build (see $OUT/build.log)"
	echo "status: 1 failures [build]"
	exit 1
fi

dbus-daemon --session --address="unix:path=$OUT/bus" --nofork --nopidfile >"$OUT/bus.log" 2>&1 &
BUS=$!
FAKE= PROBE=
trap 'exec 3>&- 2>/dev/null; kill $PROBE $FAKE $BUS 2>/dev/null; wait 2>/dev/null' EXIT
for _ in $(seq 50); do [ -S "$OUT/bus" ] && break; sleep 0.1; done
export DBUS_SYSTEM_BUS_ADDRESS="unix:path=$OUT/bus"
mkfifo "$OUT/cmd"
python3 "$HERE/fake-bus.py" <"$OUT/cmd" >"$OUT/fake.log" 2>&1 &
FAKE=$!
exec 3>"$OUT/cmd"
for _ in $(seq 50); do grep -q '^READY' "$OUT/fake.log" && break; sleep 0.1; done
"$OUT/build/status-probe" >"$OUT/probe.log" 2>&1 &
PROBE=$!
sleep 1.5

fails=0 FAILS=
check() {	# check STEP OK DETAIL
	if [ "$2" = 1 ]; then echo "PASS $1"; else echo "FAIL $1: $3"; fails=$((fails + 1)); FAILS="$FAILS $1"; fi
}
mark() { C0=$(grep -c '^CALL' "$OUT/fake.log"); S0=$(grep -c '^state' "$OUT/probe.log"); }
calls() { grep '^CALL' "$OUT/fake.log" | tail -n +$((C0 + 1)) | grep -c "^CALL $1 "; }	# calls to svc since mark
states() { grep '^state' "$OUT/probe.log" | tail -n +$((S0 + 1)) | wc -l; }
val() { grep '^state' "$OUT/probe.log" | tail -1 | grep -oE " $1=[-0-9]+" | cut -d= -f2; }
send() { for c in "$@"; do echo "$c" >&3; done; sleep 0.9; }
is() { [ "$(val "$1")" = "$2" ] && echo 1 || echo 0; }
last() { grep '^state' "$OUT/probe.log" | tail -1; }

C0=0 S0=0
check start "$([ "$(last)" = "state b=83 c=0 wifi=3 wired=0 bt=1 kbd=55 kc=0 mouse=-1 mc=0" ] && [ "$(calls up)" -gt 0 ] && echo 1 || echo 0)" \
	"$(last), $(calls up) UPower calls"

mark
cmds=()
for i in $(seq 20); do
	cmds+=("set up battery_bat Device EnergyRate d 1.$i" "set up battery_bat Device UpdateTime t $i"
		"set up DisplayDevice Device EnergyRate d 1.$i" "set up line_power_ac Device Online b $((i % 2))")
done
send "${cmds[@]}"
check upower-noise "$([ "$(calls up)" = 0 ] && [ "$(states)" = 0 ] && echo 1 || echo 0)" \
	"80 changes nobody sees: $(calls up) UPower calls, $(states) state lines"

mark; send "set up DisplayDevice Device Percentage d 82.4"
check battery-pct "$([ "$(is b 82)" = 1 ] && [ "$(calls up)" = 0 ] && echo 1 || echo 0)" "$(last), $(calls up) calls"
mark; send "set up DisplayDevice Device State u 1"
check battery-charging "$([ "$(is c 1)" = 1 ] && [ "$(calls up)" = 0 ] && echo 1 || echo 0)" "$(last), $(calls up) calls"
mark; send "set up keyboard_kb Device Percentage d 40"
check keyboard-level "$(is kbd 40)" "$(last)"
mark; send "add-dev mouse_m 5 70"
check mouse-added "$(is mouse 70)" "$(last)"
mark; send "set up hid_x Device Percentage d 30"
check other-device "$([ "$(calls up)" = 0 ] && [ "$(states)" = 0 ] && echo 1 || echo 0)" "$(calls up) calls, $(states) state lines"
mark; send "set up hid_x Device Type u 6"
check type-change "$(is kbd 30)" "$(last) (two keyboards: the emptier one, 30)"
mark; send "del-dev mouse_m"
check mouse-removed "$(is mouse -1)" "$(last)"

mark
cmds=()
for i in $(seq 20); do cmds+=("set nm AccessPoint/2 AccessPoint Strength y $((30 + i))"); done
send "${cmds[@]}"
check wifi-noise "$([ "$(calls nm)" = 0 ] && echo 1 || echo 0)" "a neighbour's Strength 20 times: $(calls nm) NetworkManager calls"
mark; send "set nm AccessPoint/1 AccessPoint Strength y 20"
check wifi-strength "$([ "$(is wifi 1)" = 1 ] && [ "$(calls nm)" = 0 ] && echo 1 || echo 0)" "$(last), $(calls nm) calls"
mark; send "set nm root NetworkManager Connectivity u 4" "set nm root NetworkManager Metered u 4" "set nm AccessPoint/1 AccessPoint LastSeen n 99"
check wifi-other "$([ "$(calls nm)" = 0 ] && [ "$(states)" = 0 ] && echo 1 || echo 0)" "$(calls nm) calls, $(states) state lines"
mark; send "set nm ActiveConnection/1 Active SpecificObject o /org/freedesktop/NetworkManager/AccessPoint/2"
check wifi-roam "$(is wifi 3)" "$(last) (the neighbour, last at 50)"
mark; send "set nm AccessPoint/2 AccessPoint Strength y 80"
check wifi-roamed "$([ "$(is wifi 4)" = 1 ] && [ "$(calls nm)" = 0 ] && echo 1 || echo 0)" "$(last), $(calls nm) calls"
mark; send "set nm root NetworkManager PrimaryConnectionType s 802-3-ethernet"
check wired "$([ "$(is wired 1)" = 1 ] && [ "$(is wifi -1)" = 1 ] && echo 1 || echo 0)" "$(last)"

mark
cmds=()
for i in $(seq 20); do cmds+=("set bz dev_AA Device1 RSSI n -$((50 + i))"); done
send "${cmds[@]}"
check bt-noise "$([ "$(calls bz)" = 0 ] && echo 1 || echo 0)" "a device's RSSI 20 times: $(calls bz) BlueZ calls"
mark; send "set bz dev_AA Device1 Connected b true"
check bt-connected "$(is bt 2)" "$(last)"
mark; send "set bz /org/bluez/hci0 Adapter1 Powered b false"
check bt-off "$(is bt 0)" "$(last)"

grep -E '^(BAD|Traceback)' "$OUT/fake.log" | head -3
echo "status: $fails failures [${FAILS# }]"
[ "$fails" = 0 ]
