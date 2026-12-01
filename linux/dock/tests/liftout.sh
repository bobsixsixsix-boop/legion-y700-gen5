# sb-bed scenario (11-14): an app icon lifted out of the dock opens that app beside the one in front (wuji's 5adc201,
# on Gen5's dock structure since af1e195), against the bed's own KWin running a checkout of Gen5's split screen script
# (linux/split/y700-split: shortcuts y700-split-next and y700-split-next-left, abf037e):
#   SB_BAR=<a build's bin/y700-shellbar> SB_SPLIT=<checkout>/linux/split/y700-split LIFT_AT='X Y' \
#     sh ./sb-bed.sh liftout.sh /root/sb-liftout      (root; chmod -R a+rX the checkout first: the bed runs as user)
# LIFT_AT: the centre of the dock's org.kde.dolphin icon in this bed with Kate in front (look at l0-dock.png; the
# bed's dock has the default pins, Dolphin last of them).
# No app really starts here: the dock launches through systemd-run --user, and the bed has no user manager on its
# runtime dir ("Failed to connect to user scope bus" in shellbar.log; on the live session that is how every app
# starts). So once the dock has asked for Dolphin, a test window called Dolphin comes up in its place, and split
# screen takes it as the app the dock opened (the picker takes the next window that is activated).
# Nothing is tapped on the live session; each touch here is one real haptic tick on the tablet (the dock's press).
# Steps and shots (OUT/*.png):
#   l0-dock     Kate in front, the dock revealed (B+: in an app it only comes up when asked for)
#   short       long press on the icon, a little up but still over the dock, let go: nothing opens (that is the
#               reorder drag's ground; with the finger back on its own slot the order stays)
#   l1-held     long press, then up over the right half: the icon at the finger, the right half lit
#   l2-right    let go: Kate on the left half (797 wide), the stand-in Dolphin in the right one (y700-split-next)
#   l3-left     the stand-in closed (Kate full screen again), then the same over the left half: Kate on the right
#               (from 803), the stand-in in the left one (y700-split-next-left)
# A failed check prints SBBED_EXPECT_FAIL (the bed's verdict); "liftout.sh: ..." lines are notes.
# Split screen is loaded by path, as splitpick.sh (a package copied in after the bed's KWin started is not loaded by
# reconfigure)
if [ ! -f "${SB_SPLIT:-}/contents/ui/Split.qml" ]; then
    echo "SBBED_EXPECT_FAIL: SB_SPLIT='${SB_SPLIT:-}' has no contents/ui/Split.qml"; FAIL=1; return 0
fi
mkdir -p "$T/data/kwin/scripts" && cp -r "$SB_SPLIT" "$T/data/kwin/scripts/y700-split"
kwriteconfig6 --file kwinrc --group Plugins --key y700-splitEnabled true
kwriteconfig6 --file kwinrc --group Script-y700-split --key Debug true
busctl --user call org.kde.KWin /Scripting org.kde.kwin.Scripting loadDeclarativeScript ss \
    "$T/data/kwin/scripts/y700-split/contents/ui/main.qml" y700-split >/dev/null 2>&1
busctl --user call org.kde.KWin /Scripting org.kde.kwin.Scripting start >/dev/null 2>&1
sleep 1.5
set -- ${LIFT_AT:-1040 939}
LX=$1; LY=$2
# lift DX DY HOLD: long press on the icon (0.8 s, the button's threshold is 0.5 s), up to (DX,DY) in steps, held
# HOLD ms there, let go. The second finger rests on Kate the whole time, as tap() in sb-bed.sh
lift() {
    {
        printf 'd 1 %s\ns %s\nd 0 %s %s\ns 800\n' "$HOLD_AT" "$HOLD_MS" "$LX" "$LY"
        python3 -I -c 'import sys
x0, y0, x1, y1 = map(float, sys.argv[1:])
for i in range(1, 25):
    t = i / 24
    print("m 0 %d %d\ns 16" % (round(x0 + (x1 - x0) * t), round(y0 + (y1 - y0) * t)))' "$LX" "$LY" "$1" "$2"
        printf 's %s\nu 0\ns 30\nu 1\n' "$3"
    } | "$T/bin/ftouch"
}
state() {
    eval_js 'workspace.windowList().filter(w => w.normalWindow && w.caption && !/^y700-/.test(w.caption)).forEach(w => { const g = w.frameGeometry; print("liftout geo " + w.resourceClass + " " + Math.round(g.x) + "," + Math.round(g.y) + " " + Math.round(g.width) + "x" + Math.round(g.height)) })'
}

app Kate '#3d7bf7'
sleep 1
expect 'y700-split: loaded'
sbcall reveal
sleep 0.8
shot l0-dock
wins

mark short
lift "$LX" $((LY - 30)) 200
sleep 1
sbreject 'split open'
reject 'y700-split: state pick'

mark right
sbcall reveal
sleep 0.8
lift 1200 450 1500 &
LP=$!   # not a bare wait: Kate (app) runs in the background too
sleep 2.6
shot l1-held
wait $LP
sleep 0.5
sbexpect 'split open org.kde.dolphin'
sbreject 'split open org.kde.dolphin left'
expect 'y700-split: state pick mode=pick pair= pick=Kate/0'
app Dolphin '#f0a030'
sleep 1
expect 'mode=split pair=Kate+Dolphin'
state
expect 'liftout geo ts-kate 0,28 797x'
shot l2-right

mark left
eval_js 'workspace.windowList().filter(w => w.caption === "Dolphin").forEach(w => w.closeWindow())'
sleep 2
expect 'y700-split: state'
sbcall reveal
sleep 0.8
lift 400 450 300
sleep 0.5
sbexpect 'split open org.kde.dolphin left'
expect 'y700-split: state pick mode=pick pair= pick=Kate/1'
app Dolphin '#f0a030'
sleep 1
expect 'mode=split pair='
state
expect 'liftout geo ts-kate 803,28 797x'
shot l3-left
