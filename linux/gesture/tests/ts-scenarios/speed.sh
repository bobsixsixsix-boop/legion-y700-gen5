# ts-bed scenario (11-13): the system's animation speed. Run it twice, TSBED_SPEED=0.5 (twice as fast) and
# TSBED_SPEED=0 (instant); at 1x it fails, that is what every other scenario runs at.
#   - the view says which speed it read from Kirigami ("y700-taskswitcher: animation speed 0.5", one line per view
#     when it is not 1): the units plugin in the test KWin follows kdeglobals as the one in the real KWin does
#     (KirigamiPlasmaStyle.so, see /proc/PID/maps of kwin_wayland). Durations that ignored the setting would pass
#     every other scenario
#   - and the flow works at that speed, flow.sh's steps with the same waits: a tap on a card opens it, a card swiped
#     up closes its window, the clear button's two taps close the rest. At 0 nothing slides (reduced: the springs
#     jump), a path nothing else here walks
# How long the springs take at a speed is tests/ts-spring-test.sh's (stack.js on its own); that every duration in the
# QML is times the speed is y700-checklist's (「多任务卡片动效自检」).
wins() { eval_js 'print("tsbed wins=" + workspace.stackingOrder.filter(w => w.normalWindow && !w.deleted).map(w => w.caption).sort().join(",") + " active=" + (workspace.activeWindow ? workspace.activeWindow.caption : "none"))'; }
case "${TSBED_SPEED:-}" in
    0.5) want='y700-taskswitcher: animation speed 0.5' ;;
    0) want='(instant)' ;;
    *) echo "TSBED_EXPECT_FAIL: speed.sh is run with TSBED_SPEED=0.5 or TSBED_SPEED=0"; FAIL=1; want='y700-taskswitcher: animation speed' ;;
esac
app Kate '#3d7bf7'
app Konsole '#2b2f36'
app Browser '#1fa27a'
shortcut
sleep 1
expect "$want"
shot s0-recents
mark tap
touch <<'T'
d 0 200 450
s 60
u 0
T
sleep 1
wins
expect 'active=Konsole'
mark close
shortcut
sleep 1
touch <<'T'
swipe 800 500 800 80 160
T
sleep 2
wins
expect 'tsbed wins=Browser,Kate active=none'
mark clear
touch <<'T'
d 0 800 905
s 60
u 0
s 400
d 0 800 905
s 60
u 0
T
sleep 0.3
shot s1-clearing
sleep 2.5
wins
expect 'tsbed wins= active=none'
