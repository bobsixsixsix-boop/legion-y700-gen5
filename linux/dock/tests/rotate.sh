# sb-bed scenario (11-13): the screen's turn by y700_rotate (linux/display/kwin-rotate) while an app follows late.
#   sh ./rotate-run.sh [PLUGDIR]      runs it twice, as below; or by hand:
#   SB_ANIM=1 SB_ROT=PLUGDIR Y700_ROTATE_FRAMES=OUT/fr sh ./sb-bed.sh rotate.sh OUT
# The owner, 11-13: 「屏幕旋转的时候会黑屏会闪烁不好看不够优雅」. KWin's own effect fades to the new screen at once,
# while every window still has its old size; y700_rotate holds the old picture until they have followed (rotate.h).
# The screen is turned with kscreen-doctor, which is where KWin's auto rotation ends up too (an output change set
# with another transform). Steps:
#   r1  Slow, an app that needs 250 ms to draw at a new size, maximized; the screen turned right. The effect's line
#       must say: held at least about those 250 ms, less than its HOLD_MAX (500), turned with nobody behind
#   r2  ... and back upright: the same
#   r3  upside down: 180 degrees. No window changes its size, so it holds only its minimum; and back
#   r4  Late, an app that needs 1200 ms, on top: held HOLD_MAX and turned anyway, with 1 behind (Late)
# The control, Y700_ROTATE_HOLD_MAX=0 (never hold: KWin's own effect's timing): r1 and r2 only, and they must say
# "turned with N behind", N >= 1. That is the fault itself, and proof that the checks above can fail.
# "Behind" in that line counts from when the new picture begins to show, 83 ms into the turn - 332 ms here, where
# the turn runs four times as slow. So the control's app needs 600 ms, not 250 (it would have followed by then),
# and Late needs to be behind well past 500 + 332 ms, yet done before the turn ends at 500 + 1132.
# Frames: with Y700_ROTATE_FRAMES the effect saves every frame it draws; rotate-frames.py checks them against a
# screenshot of the plain screen before and after each turn (the first frame is the old screen, it stands still
# while held, the last frame is the new screen, nothing turns black) and puts each turn on one sheet,
# OUT/sheet-NN.png.
say() { echo "rotate.sh: $*"; echo "rotate.sh: $*" >> "$LOG"; }
CONTROL=0
[ "${Y700_ROTATE_HOLD_MAX:-}" = 0 ] && CONTROL=1
OUTN=$(kscreen-doctor -j 2>/dev/null | python3 -c 'import json, sys; print(json.load(sys.stdin)["outputs"][0]["name"])')
[ -n "$OUTN" ] || { say "no output name from kscreen-doctor"; FAIL=1; }
say "output: $(kscreen-doctor -j 2>/dev/null | python3 -c 'import json, sys; o = json.load(sys.stdin)["outputs"][0]; print("%sx%s, scale %s" % (o["size"]["width"], o["size"]["height"], o["scale"]))' 2>&1 | tail -1)"
grep -q 'y700-rotate: loaded' "$LOG" || { say "the effect is not loaded (SB_ANIM=1 SB_ROT=...?)"; FAIL=1; }
SLOW=250
[ $CONTROL = 1 ] && SLOW=600
app Slow '#3d7bf7' --slow-resize $SLOW
sleep 1
# turn STEP ROTATION: sets HELD (ms) and LATE (windows behind while it turned) from the effect's line. A screenshot
# of the plain screen before and after (the effect does not show in screenshots), for rotate-frames.py; numbered as
# the effect numbers its turns
N=0
turn() {
    N=$((N + 1))
    shot "before-$(printf %02d $N)"
    mark "$1"
    kscreen-doctor "output.$OUTN.rotation.$2" >> "$LOG" 2>&1
    sleep 3    # the hold (0.5 s at most) and the turn, four times as slow here (sb-bed.sh, SB_ROT): 1.1 s, 1.5 s for 180
    shot "after-$(printf %02d $N)"
    L=$(tail -n +$((MARK + 1)) "$LOG" | grep -o 'y700-rotate: -\{0,1\}[0-9]* deg, held.*' | tail -1)
    HELD=; LATE=
    [ -n "$L" ] || { say "$1: no line from the effect"; FAIL=1; return 1; }
    say "$1: ${L#y700-rotate: }"
    HELD=$(echo "$L" | sed -n 's/.*held \([0-9]*\) ms.*/\1/p')
    LATE=$(echo "$L" | sed -n 's/.*turned with \([0-9]*\) behind.*/\1/p')
    [ -n "$HELD" ] && [ -n "$LATE" ] || { say "$1: cannot read the line"; FAIL=1; return 1; }
}
bad() { say "FAIL $*"; FAIL=1; }
if [ $CONTROL = 1 ]; then
    for s in "r1 right" "r2 none"; do
        turn $s || continue
        [ "$HELD" -le 20 ] || bad "${s%% *}: held $HELD ms with Y700_ROTATE_HOLD_MAX=0"
        [ "$LATE" -ge 1 ] || bad "${s%% *}: nobody was behind while it turned: the slow app is not slow, or not seen"
    done
else
    for s in "r1 right" "r2 none"; do
        turn $s || continue
        [ "$HELD" -ge 230 ] || bad "${s%% *}: held only $HELD ms, the app needs 250"
        [ "$HELD" -lt 480 ] || bad "${s%% *}: held $HELD ms, the app needs only 250"
        [ "$LATE" = 0 ] || bad "${s%% *}: $LATE window(s) behind while it turned"
    done
    for s in "r3 inverted" "r3b none"; do
        turn $s || continue
        case $L in *"180 deg"*) ;; *) bad "${s%% *}: not 180 degrees" ;; esac
        [ "$HELD" -lt 200 ] || bad "${s%% *}: held $HELD ms though no window changes its size"
        [ "$LATE" = 0 ] || bad "${s%% *}: $LATE window(s) behind while it turned"
    done
    app Late '#d9482b' --slow-resize 1200
    sleep 1
    if turn r4 right; then
        [ "$HELD" -ge 480 ] && [ "$HELD" -lt 620 ] || bad "r4: held $HELD ms, not the 500 of HOLD_MAX"
        [ "$LATE" -ge 1 ] || bad "r4: nobody behind though Late needs 1200 ms"
    fi
fi
if [ -n "${Y700_ROTATE_FRAMES:-}" ]; then
    if [ $CONTROL = 1 ]; then
        python3 "$T/bin/rotate-frames.py" "$Y700_ROTATE_FRAMES" "$OUT" --control || FAIL=1
    else
        python3 "$T/bin/rotate-frames.py" "$Y700_ROTATE_FRAMES" "$OUT" || FAIL=1
    fi
    rm -rf "$Y700_ROTATE_FRAMES"
fi
say "done"
