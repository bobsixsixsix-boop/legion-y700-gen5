# alp-lib.sh (11-23): helpers of alp-menu.sh and alp-uninstall.sh (applongpress-run.sh copies it into SB_APPS),
# sourced inside the bed after sb-bed.sh's own (LOG, SBLOG, SBMARK, FAIL, shot, wins, sbexpect ...).
[ -n "${SB_APPS:-}" ] || { echo "SBBED_EXPECT_FAIL: no SB_APPS (run applongpress-run.sh, not sb-bed.sh directly)"; FAIL=1; return 0; }
PIN=$XDG_CONFIG_HOME/y700-shellbar/pinned
HID=$XDG_CONFIG_HOME/y700-shellbar/hidden
CALLS=$SB_APPS/run/calls.log
PKLOG=$SB_APPS/run/pk.log
fail() { echo "SBBED_EXPECT_FAIL: $*"; FAIL=1; }
say() { echo "alp: $*"; echo "alp $(date +%T.%N | cut -c1-12) $*" >> "$LOG"; }
# fake-pk.py first: nothing may ask PackageKit or the polkit agent on the bed's bus before it owns their names
python3 "$SB_APPS/fake-pk.py" "$SB_APPS/pk.json" >> "$PKLOG" 2>&1 &
i=0
until grep -q "FAKEPK up as" "$PKLOG" 2>/dev/null; do
    i=$((i + 1)); [ $i -gt 40 ] && { fail "fake-pk.py not up: $(tail -n 2 "$PKLOG" 2>/dev/null)"; break; }
    sleep 0.1
done
# one fake touch device for the whole scenario, fed through a fifo: a fresh device loses its first touch (sb-bed.sh,
# at tap()), so one throwaway touch on the wallpaper first, and none of sb-bed.sh's two-finger taps after it
mkfifo "$T/run/alp-touch"
"$T/bin/ftouch" < "$T/run/alp-touch" >> "$LOG" 2>&1 &
exec 7> "$T/run/alp-touch"
ft() { printf '%s\n' "$@" >&7; }
ft "d 0 800 500" "s 200" "u 0" "s 100"
sleep 0.6
tp() { ft "d 0 $1 $2" "s 70" "u 0"; sleep "${3:-0.6}"; }      # a tap, then time for what it starts
lp() { ft "d 0 $1 $2" "s 700" "u 0"; sleep 1.2; }             # a long press (the grid's 0.4 s) and the menu's 400 ms
back() { busctl --user call fyi.y700.ControlCenter /ControlCenter fyi.y700.ControlCenter back sb y700-shellbar false >/dev/null 2>&1; sleep 0.6; }
# the grid at 1600x1002: 10 columns of 140 from x 96, rows of 140 from y 72; ic C R = the icon's centre
ic() { echo $((166 + 140 * $1)) $((122 + 140 * $2)); }
opengrid() { tp 720 938 0.8; }   # the dock's first button: drawer + the fixture's two default pins, centred
# menu_geo ID: MX MY MW MH of ID's menu, from its line (AppGrid.qml openMenu)
menu_geo() {
    l=$(tail -n +$((SBMARK + 1)) "$SBLOG" | grep "appgrid menu $1 " | tail -n 1)
    MX=0; MY=0; MW=0; MH=0
    [ -n "$l" ] || { fail "no menu line for $1"; return 1; }
    g=${l##* at }; MX=${g%%,*}; g=${g#*,}; MY=${g%% *}; g=${g#* }; MW=${g%x*}; MH=${g#*x}
}
row() { tp $((MX + MW / 2)) $((MY + 6 + 48 * $1 + 24)); }                                  # quick action N
btn() { tp $((MX + 6 + (MW - 12) * (2 * $1 + 1) / (2 * $2))) $((MY + MH - 34)) "${3:-0.6}"; }   # bar button K of N
# menu ID C R KEYS: long press ID's icon at column C row R, its menu must show KEYS (say unpin/hide/uninstall)
menu() {
    mark "menu $1"
    lp $(ic "$2" "$3")
    tail -n +$((SBMARK + 1)) "$SBLOG" | grep -q "appgrid menu $1 (.*actions, $4) at" \
        || fail "long press at $2,$3: want $1's menu with $4, got: $(tail -n +$((SBMARK + 1)) "$SBLOG" | grep 'appgrid menu' | tail -n 1)"
    sbreject "launch "
    menu_geo "$1"
}
# findcol SHOT RRGGBB X0 Y0 X1 Y1: the logical median "X Y" of that colour's pixels (each channel within 24) in the
# logical box, nothing when there are fewer than 8. Not 32 and the mean: the toast's white text has blue-tinted edge
# pixels, at 32 more of them than 撤销's own and the mean landed on the message (11-23)
findcol() {
    python3 - "$OUT/$1.png" "$2" "${SB_SCALE:-1}" "$3" "$4" "$5" "$6" <<'PY'
import sys
import numpy as np
from PIL import Image
path, col, s = sys.argv[1], sys.argv[2], float(sys.argv[3] or 1)
x0, y0, x1, y1 = (int(float(v) * s) for v in sys.argv[4:8])
im = np.asarray(Image.open(path).convert("RGB"), dtype=np.int16)[y0:y1, x0:x1]
c = np.array([int(col[i:i + 2], 16) for i in (0, 2, 4)], dtype=np.int16)
ys, xs = np.nonzero((np.abs(im - c) <= 24).all(axis=2))
if len(xs) >= 8:
    print(int((np.median(xs) + x0) / s), int((np.median(ys) + y0) / s))
PY
}
has() { grep -qx -- "$2" "$1" 2>/dev/null; }
