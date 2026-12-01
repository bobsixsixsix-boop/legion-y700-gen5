#!/bin/sh
# linux/osk/tests/term-combo.sh -- the edit panel's select all / cut / copy / paste get Shift in a terminal
# (Y700-linux 8d7cce3, ported to the private tree 2026-11-14). Two probe windows, one after the other: the probe
# under its own app id, then a copy of it named "kitty", so KWin's class for it is a terminal's. In each, type "xy",
# send the panel's select all ("combo a", the same Osk::keyCombo call the panel makes), then type "z":
#   normal window:  Ctrl+A selects all, z replaces it     -> "z"
#   terminal class: Ctrl+Shift+A, which the probe ignores -> "xyz"
# Only "a" is tried: c/x/v would write the owner's clipboard. Types into the focused window, so like e2e.sh it starts
# only with the display off (or --force). Root, on the tablet. Prints one PASS/FAIL line per window; rc 0 = both pass.
# The combo's modifiers are real keys from key-helper, and while the display is off KWin's DPMS filter eats every key
# and wakes the screen instead (11-14, the first run: Ctrl lost, "xyaz"). So it wakes the screen first with a Shift
# tap, waits for it, and turns it off again at the end.
U="sudo -u user env XDG_RUNTIME_DIR=/run/user/1000 DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/1000/bus WAYLAND_DISPLAY=wayland-0"
PROBE=/usr/local/src/y700-osk/tests/probe/build/y700-osk-probe
DIR=/tmp/y700-osk-term
OUT=$DIR/out
dbg() { $U busctl --user call fyi.y700.Osk /Osk fyi.y700.Osk debug ss "$1" "${2:-x}" >/dev/null 2>&1; }
text() { tail -n 1 "$OUT" | sed 's/^TEXT //'; }
if [ "$1" != "--force" ] && ! grep -q Off /sys/class/drm/card*-DSI-1/dpms 2>/dev/null; then echo "display is on; run with --force to override"; exit 3; fi
[ -x "$PROBE" ] || { echo "no probe at $PROBE (build tests/probe first)"; exit 2; }
rm -rf "$DIR"; mkdir -p "$DIR"
# a copy, not a symlink: Qt takes the Wayland app id from /proc/self/exe, which resolves links
cp "$PROBE" "$DIR/kitty"; chmod 755 "$DIR" "$DIR/kitty"
woke=
if grep -q Off /sys/class/drm/card*-DSI-1/dpms 2>/dev/null; then
	dbg raw 50d,50u; i=0
	while [ $i -lt 30 ] && grep -q Off /sys/class/drm/card*-DSI-1/dpms; do sleep 0.1; i=$((i + 1)); done
	grep -q On /sys/class/drm/card*-DSI-1/dpms || { echo "ABORT: the display did not wake"; rm -rf "$DIR"; exit 5; }
	woke=1; sleep 0.5
fi
fail=0
one() {
	: > "$OUT"
	$U QT_QPA_PLATFORM=wayland "$2" 60 > "$OUT" 2>/dev/null &
	pid=$!
	sleep 2.5
	case "$($U busctl --user call fyi.y700.Osk /Osk fyi.y700.Osk debug ss state x 2>&1)" in *'\"zh\":true'*) dbg tap lang; sleep 0.7;; esac
	dbg tap x; dbg tap y; sleep 0.5
	# the keys type into whatever has focus: stop at once if the probe did not get them
	[ "$(text)" = '["xy"]' ] || { echo "ABORT: the probe field does not read xy (focus is elsewhere?)"; kill $pid 2>/dev/null; rm -rf "$DIR"; exit 4; }
	dbg combo a; sleep 0.4; dbg tap z; sleep 0.6
	got=$(text)
	if [ "$got" = "$3" ]; then echo "PASS $1: $got"; else echo "FAIL $1: got $got, want $3"; fail=1; fi
	kill $pid 2>/dev/null; wait $pid 2>/dev/null; sleep 0.5
}
one "normal window, Ctrl+A selects all" "$PROBE" '["z"]'
one "terminal class kitty, Ctrl+Shift+A" "$DIR/kitty" '["xyz"]'
rm -rf "$DIR"
[ -n "$woke" ] && $U kscreen-doctor --dpms off >/dev/null 2>&1
exit $fail
