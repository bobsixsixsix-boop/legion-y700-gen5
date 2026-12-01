# ts-bed scenario (Gen5, 11-14): linux/gesture/longpress, wuji's KWin effect y700_longpress: two fingers held still for
# 500 ms = a right click under the first one. Run with
#   TSBED_PLUGINS=<a build of linux/gesture/longpress>/build/bin TSBED_KWINRC='[Plugins]\ny700_longpressEnabled=true' \
#     sh ts-bed.sh BUILD ts-scenarios/longpress.sh OUT
# The test windows note what they get from the seat (ts-app.py --clicks): a right click is "NAME button 3 X Y", X Y in
# the window (maximized here under a 36 px title bar: a finger at 600,500 is 600 464). Each step's lines follow a
# "-- STEP" line in the file, copied into the log at the end ("longpress: ...").
# Steps:
#   two         two fingers held 800 ms: one right click under the first finger, the touch cancelled for the app
#   again       the same once more (one click per hold, and the next hold works again)
#   one         one finger held 900 ms: nothing (that long press is the app's own, e.g. Dolphin's drag)
#   moved       the second finger moves 30 px within the hold: nothing (a pinch, a two finger scroll)
#   three       a third finger comes down: nothing
#   early       one of the two lifts after 300 ms: nothing
#   ignored     a window of class google-chrome (in the default IgnoreClasses): nothing
#   fullscreen  a fullscreen window (games, CarPlay): nothing
# No shellbar here, so the other half of the effect (dragging() over D-Bus while a drag and drop runs) is not tried.
C=$T/run/clicks
: > "$C"
CM=0
cmark() { echo "-- $*" >> "$C"; CM=$(wc -l < "$C"); echo "TSBED-MARK $*" >> "$LOG"; }
cexpect() { tail -n +$((CM + 1)) "$C" | grep -qF -- "$*" || { echo "TSBED_EXPECT_FAIL: $*"; FAIL=1; }; }
# ccount TEXT N: TEXT in exactly N lines since the mark
ccount() {
    n=$(tail -n +$((CM + 1)) "$C" | grep -cF -- "$1")
    [ "$n" = "$2" ] || { echo "TSBED_EXPECT_FAIL: '$1' x$n, wanted x$2"; FAIL=1; }
}
# hold2 X0 Y0 X1 Y1 MS: first finger, 40 ms later the second, both held MS, then lifted
hold2() { printf 'd 0 %s %s\ns 40\nd 1 %s %s\ns %s\nu 1\ns 30\nu 0\n' "$@" | touch; sleep 0.5; }

loaded=$(qdbus6 org.kde.KWin /Effects org.kde.kwin.Effects.isEffectLoaded y700_longpress 2>&1)
echo "longpress: loaded $loaded" >> "$LOG"
[ "$loaded" = true ] || { echo "TSBED_EXPECT_FAIL: y700_longpress not loaded ($loaded)"; FAIL=1; }

app Kate '#3d7bf7' --clicks "$C"
sleep 1
printf 'd 0 300 300\ns 60\nu 0\n' | touch   # warm up: a new fake input device may cut its first touch short
sleep 0.5

cmark two
hold2 600 500 900 500 800
ccount 'Kate button 3' 1
cexpect 'Kate button 3 600 464'
cexpect 'Kate touch-cancel'
shot two

cmark again
hold2 1000 300 1200 600 800
ccount 'Kate button 3' 1
cexpect 'Kate button 3 1000 264'

cmark one
printf 'd 0 600 500\ns 900\nu 0\n' | touch; sleep 0.5
ccount 'button 3' 0
ccount 'touch-cancel' 0

cmark moved
printf 'd 0 600 500\ns 40\nd 1 900 500\ns 100\nm 1 915 500\ns 16\nm 1 930 500\ns 700\nu 1\ns 30\nu 0\n' | touch
sleep 0.5
ccount 'button 3' 0

cmark three
printf 'd 0 600 500\ns 40\nd 1 900 500\ns 100\nd 2 750 700\ns 700\nu 2\ns 30\nu 1\ns 30\nu 0\n' | touch
sleep 0.5
ccount 'button 3' 0

cmark early
printf 'd 0 600 500\ns 40\nd 1 900 500\ns 300\nu 1\ns 600\nu 0\n' | touch
sleep 0.5
ccount 'button 3' 0

cmark ignored
app Chrome '#808080' google-chrome --clicks "$C"
sleep 1
hold2 600 500 900 500 800
ccount 'button 3' 0
eval_js 'workspace.windowList().filter(w => w.caption === "Chrome").forEach(w => w.closeWindow())'
sleep 1

cmark fullscreen
app Game '#30a050' --fullscreen --clicks "$C"
sleep 1
hold2 600 500 900 500 800
ccount 'button 3' 0
eval_js 'workspace.windowList().filter(w => w.caption === "Game").forEach(w => w.closeWindow())'
sleep 1

cmark after
hold2 600 500 900 500 800
ccount 'Kate button 3' 1
sed 's/^/longpress: /' "$C" >> "$LOG"
