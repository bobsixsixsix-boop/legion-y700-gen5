# sb-bed scenario: each state's look (screenshots) and the dock's rules around the bottom edge (expects).
# No app icon is tapped: see sb-bed.sh. "y700-shellbar/@0,882" in a wins line = the dock window is mapped.
shot 01-desktop
# the all-apps button: first in the dock; with no recents the dock is drawer + 6 pinned = 572 px wide.
# Open, the grid is KWin's active window (ACT: a Top-layer surface that accepts the keyboard is activated as KWin
# adds it; main.cpp asks on demand from the start) and the back key closes it: the control centre's fake Esc, as
# the side-edge swipe sends it (y700-edge -> fyi.y700.ControlCenter back). Beware the holding finger here: it
# rests on sb-wall.py, which asks for nothing; on the live screen the wallpaper is plasmashell, which asks KWin
# for the focus about 0.8 s after a touch on it (real-look.sh is one-fingered for that reason)
#
# The drawer's way in and out is vivo's standard transition, 300 ms both ways (11-13, the owner's pick from
# linux/design/motion-compare-20261113.html; before: 240 ms in and 180 out on another curve). AppGrid.qml logs how
# long each took ("appgrid open in N ms"). A drawer from before 11-13 logs nothing, which fails here too.
# The window is 265-370: the animation is stepped per frame, so in the bed it comes out as 284-304 (measured 11-13),
# and the old 240 / 180 stay well out of it. The first opening after the shellbar starts is not held to it ("cold"):
# the window is mapped and every icon loaded for the first time, 619 ms in the bed, as before 11-13.
# (The bed runs at 1x: its KWin session has no KDE platform theme, so Kirigami does not read the animation speed
# here. That every duration is times the speed is y700-checklist's to hold.)
grid_ms() {   # grid_ms open|closed [cold]
    ms=$(tail -n +$((SBMARK + 1)) "$SBLOG" | sed -n "s/.*appgrid $1 in \([0-9][0-9]*\) ms.*/\1/p" | tail -n 1)
    if [ -z "$ms" ]; then
        echo "SBBED_EXPECT_FAIL (shellbar): no 'appgrid $1 in N ms' line (a drawer from before 11-13?)"; FAIL=1
    elif [ -n "${2:-}" ]; then
        echo "look: appgrid $1 in $ms ms (cold: the first one loads the icons)"
    elif [ "$ms" -lt 265 ] || [ "$ms" -gt 370 ]; then
        echo "SBBED_EXPECT_FAIL (shellbar): appgrid $1 in $ms ms, want 300 (265-370)"; FAIL=1
    else
        echo "look: appgrid $1 in $ms ms"
    fi
}
tap 560 938
sleep 0.7
wins
expect "y700-shellbar/@0,0+1600x1002 ACT"
grid_ms open cold
shot 02-grid
mark back
busctl --user call fyi.y700.ControlCenter /ControlCenter fyi.y700.ControlCenter back sb y700-shellbar false
sleep 0.7
wins
reject "y700-shellbar/@0,0+1600x1002"
grid_ms closed
# ... and a tap on its empty background closes it too
mark bgtap
tap 560 938
sleep 0.7
grid_ms open
tap 800 40
sleep 0.5
wins
reject "y700-shellbar/@0,0+1600x1002"
grid_ms closed
mark app
app Kate '#3d7bf7'
sleep 1
wins
reject "y700-shellbar/@0,882"
shot 03-app

# B+: a short slow swipe from the bottom edge, back to the same app, the dock comes up (one finger: the switcher)
mark reveal
touch <<'T'
swipe 800 1001 800 955 420 150
T
sleep 0.9
wins
expect "ts-kate/Kate@0,28+1600x974 ACT"
expect "y700-shellbar/@0,882"
sbexpect "reveal"
shot 04-revealed
# ... and goes away by itself after 4 s
mark autohide
sleep 4.5
wins
reject "y700-shellbar/@0,882"
shot 05-autohidden

# a fast flick is still "home" (the switcher minimizes everything): the dock is up as the desktop's, no reveal
mark flick
touch <<'T'
swipe 800 1001 800 820 90
T
sleep 1
wins
expect "Kate@0,28+1600x974 MIN"
expect "y700-shellbar/@0,882"
sbreject "reveal"
eval_js 'workspace.stackingOrder.filter(w => w.caption == "Kate").forEach(w => { w.minimized = false; workspace.activeWindow = w; })'
sleep 1

# a long slow swipe still opens the cards, no reveal; a tap on the card goes back to the app, dock away
mark cards
touch <<'T'
swipe 800 1001 800 520 700 300
T
sleep 1
shot 07-cards
sbreject "reveal"
tap 800 470
sleep 1
wins
expect "ts-kate/Kate@0,28+1600x974 ACT"
reject "y700-shellbar/@0,882"

# pull down from the right half of the status bar: the control centre
pull 1200 10 640 450
sleep 1
shot 06-cc
