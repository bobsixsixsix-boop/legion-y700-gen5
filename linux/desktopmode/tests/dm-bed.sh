#!/bin/bash
# tests/dm-bed.sh OUT: y700-desktopmode switching a throwaway headless session between the tablet UI and the KDE
# desktop: a virtual KWin at 1600x1002 logical, scale 1.9 (DM_SIZE / DM_SCALE), the installed y700-shellbar,
# Plasma's plasmashell, y700-klipper, and the installed edge gestures (y700-edge, y700-taskswitcher) and Stage
# Manager. The devices come from fixture trees (Y700_DM_SYS / _UDEVDATA), systemctl --user from a stand-in that
# starts and stops the bed's programs (Y700_DM_SVC), the udev kick runs the apply in the background
# (Y700_DM_NOSYSTEMD). Leaves the logs (kwin.log, dm.log, svc.log, one per program) and screenshots in OUT, prints
# DMBED_OK or DMBED_FAIL. Run as root (switches to the desktop user), ~5 min. README「桌面模式」.
#
# Nothing of the real session is touched: own D-Bus (a private config: only the activity manager may be started on
# demand, so no kded6, whose Bluetooth module would set the real adapter's power, no y700-osk, no portal), own HOME,
# config, data, cache, state and runtime dirs (sb-bed links the owner's cache and state in: plasmashell writes
# there, so not here), no input devices (the virtual backend), no sound (no PipeWire socket in the runtime dir).
# XDG_DATA_DIRS reaches ~user/.local/share for the installed KWin scripts, read only.
#
# y700-edge is this checkout's (linux/controlpanel/y700-control-center/kwin-script, DM_EDGE), in the bed's own
# XDG_DATA_HOME, which KWin searches first. Its swipes come from the fake finger (linux/gesture/tests/ftouch, DM_FTOUCH,
# built here as ts-bed does) and land at a stand-in control centre (fake-cc.py below, its calls in fake-cc.log).
#
#   t1 tablet     the bed as the tablet's login leaves it: status says tablet (exit 0); both side edges = back
#   t2 mouse      a Bluetooth mouse: the KDE desktop (KWin tablet mode off, the panel, notifications with
#                 plasmashell, shellbar / klipper stopped, the task cards unloaded and off in kwinrc, y700-edge in
#                 its desktop mode, Stage Manager off, the keyboard's no-pop-up flag): the right edge opens the
#                 control centre, the left edge does nothing, nothing while a control-centre window is up, "show
#                 desktop" still there; a reconfigure does not bring the task cards back; y700-edge reloaded (a
#                 login, an installer) comes up in the desktop mode from kwinrc
#   t2u upgrade   the desktop mode as the first y700-desktopmode left it (y700-edge unloaded, off in kwinrc, in
#                 plugins-off): the next apply loads it in its desktop mode
#   t3 unplug     back to the tablet UI, every part as in t1, Stage Manager back on, both edges back again
#   t4 keyboard   a keyboard alone: still the tablet UI (the shellbar not even restarted), the flag on
#   t5 flapping   five changes 0.5 s apart, a mouse last: one switch, to the desktop
#   t6 off / on   switched off by hand with the mouse there: tablet UI, flag off; on again: desktop
#   t7 login      a login with the panel still in the layout and the shellbar first to the notifications, no
#                 mouse: apply --force --login gives the tablet UI; the same with the mouse: the desktop, with the
#                 notifications at the panel (plasmashell restarted once)
set -u
OUT=$(readlink -m "${1:?usage: dm-bed.sh OUT}"); U=$(getent passwd 1000 | cut -d: -f1); UH=/home/$U
HERE=$(cd "$(dirname "$0")" && pwd); DM=$(readlink -f "${DM:-$HERE/../y700-desktopmode}")
BAR=${DM_BAR:-/usr/local/bin/y700-shellbar}; KLIP=/usr/local/libexec/y700-klipper
FX=$UH/.local/share/kwin/effects/y700-taskswitcher
SIZE=${DM_SIZE:-1600x1002}; SCALE=${DM_SCALE:-1.9}
[ -x "$BAR" ] || { echo "DMBED_FAIL: $BAR not installed"; exit 1; }
[ -x "$DM" ] || { echo "DMBED_FAIL: $DM not executable"; exit 1; }
W=${SIZE%x*}; H=${SIZE#*x}
PXW=$(LC_ALL=C awk -v n="$W" -v s="$SCALE" 'BEGIN { printf "%d", n * s + 0.5 }')
PXH=$(LC_ALL=C awk -v n="$H" -v s="$SCALE" 'BEGIN { printf "%d", n * s + 0.5 }')
mkdir -p "$OUT"; rm -f "$OUT"/*.png "$OUT"/*.log
T=$(mktemp -d /tmp/dm-bed-XXXXXX)
mkdir -p "$T"/home "$T"/config "$T"/data/kwin/effects "$T"/cache "$T"/state "$T"/run "$T"/bin "$T"/svc "$T"/trees \
    "$T"/dbus-services "$T"/appslice
chmod 700 "$T/run"
cp "$DM" "$T/bin/y700-desktopmode"; chmod 755 "$T/bin/y700-desktopmode"
TSAPP=$HERE/../../gesture/tests/ts-app.py; [ -f "$TSAPP" ] || TSAPP=/usr/local/src/y700-gesture/tests/ts-app.py
[ -f "$TSAPP" ] || { echo "DMBED_FAIL: no ts-app.py (linux/gesture/tests)"; rm -rf "${T:?}"; exit 1; }
cp "$TSAPP" "$T/bin/"
[ -f "$FX/contents/ui/main.qml" ] && cp -r "$FX" "$T/data/kwin/effects/y700-taskswitcher"
EDGEPKG=$(readlink -f "${DM_EDGE:-$HERE/../../controlpanel/y700-control-center/kwin-script}")
FT=$(readlink -f "${DM_FTOUCH:-$HERE/../../gesture/tests/ftouch}")
[ -f "$EDGEPKG/metadata.json" ] || { echo "DMBED_FAIL: no y700-edge package at $EDGEPKG (DM_EDGE)"; rm -rf "${T:?}"; exit 1; }
mkdir -p "$T/data/kwin/scripts"; cp -r "$EDGEPKG" "$T/data/kwin/scripts/y700-edge"
( cd "$FT" && wayland-scanner client-header fake-input.xml "$T/bin/fake-input.h" \
  && wayland-scanner private-code fake-input.xml "$T/bin/fake-input.c" \
  && cc -O2 -I"$T/bin" -o "$T/bin/ftouch" ftouch.c "$T/bin/fake-input.c" -lwayland-client -lm ) \
  || { echo "DMBED_FAIL: could not build ftouch from $FT (DM_FTOUCH)"; rm -rf "${T:?}"; exit 1; }
# the control centre as y700-edge sees it: fyi.y700.ControlCenter /ControlCenter back(sb) and showSide(s), the real
# signatures (GDBus checks them as strictly as Qt does). Records each call, does nothing; never on the real bus
cat > "$T/bin/fake-cc.py" <<'PY'
import os
import sys
import warnings
from gi.repository import Gio, GLib

warnings.filterwarnings("ignore", category=DeprecationWarning)


def out(*a):
    print(*a, flush=True)


if "/run/user/%d/bus" % os.getuid() in Gio.dbus_address_get_for_bus_sync(Gio.BusType.SESSION, None):
    out("FAKECC REFUSED: this is the real session bus")
    sys.exit(2)
bus = Gio.bus_get_sync(Gio.BusType.SESSION, None)
XML = """<node><interface name="fyi.y700.ControlCenter">
<method name="back"><arg name="resourceClass" type="s" direction="in"/><arg name="fullScreen" type="b" direction="in"/></method>
<method name="showSide"><arg name="side" type="s" direction="in"/></method>
</interface></node>"""


def call(conn, sender, path, iface, method, params, inv):
    out("FAKECC", method, *[str(v) for v in params.unpack()])
    inv.return_value(None)


bus.register_object("/ControlCenter", Gio.DBusNodeInfo.new_for_xml(XML).interfaces[0], call, None, None)
r = bus.call_sync("org.freedesktop.DBus", "/org/freedesktop/DBus", "org.freedesktop.DBus", "RequestName",
                  GLib.Variant("(su)", ("fyi.y700.ControlCenter", 4)), None, Gio.DBusCallFlags.NONE, 2000, None)
if r.unpack()[0] != 1:
    out("FAKECC REFUSED: fyi.y700.ControlCenter already has an owner")
    sys.exit(2)
out("FAKECC up")
GLib.MainLoop().run()
PY
cp /usr/share/dbus-1/services/org.kde.ActivityManager.service "$T/dbus-services/" 2>/dev/null
cat > "$T/bus.conf" <<EOF
<!DOCTYPE busconfig PUBLIC "-//freedesktop//DTD D-Bus Bus Configuration 1.0//EN"
 "http://www.freedesktop.org/standards/dbus/1.0/busconfig.dtd">
<busconfig>
  <type>session</type>
  <keep_umask/>
  <listen>unix:dir=$T/run</listen>
  <auth>EXTERNAL</auth>
  <servicedir>$T/dbus-services</servicedir>
  <policy context="default">
    <allow send_destination="*" eavesdrop="true"/>
    <allow eavesdrop="true"/>
    <allow own="*"/>
  </policy>
</busconfig>
EOF
# the session as the tablet has it: the gestures and Stage Manager on (Active, the build the owner runs), the
# tablet mode on
bid=$(awk -F= '/^\[Script-y700-stage\]/ { p = 1; next } /^\[/ { p = 0 } p && $1 == "BuildId" { print $2 }' "$UH/.config/kwinrc" 2>/dev/null)
STAGE=; [ -d "$UH/.local/share/kwin/scripts/y700-stage" ] && [ -n "$bid" ] && STAGE=1
{
    printf '[Plugins]\ny700-edgeEnabled=true\ny700-taskswitcherEnabled=true\n'
    [ -n "$STAGE" ] && printf 'y700-stageEnabled=true\n'
    printf '\n[Script-y700-home]\nBottomEdge=false\n\n[Input]\nTabletMode=on\n'
    [ -n "$STAGE" ] && printf '\n[Script-y700-stage]\nActive=true\nBuildId=%s\n' "$bid"
} > "$T/config/kwinrc"
printf '[General]\nnavigationPanelEnabled=false\nconvergenceModeEnabled=true\n' > "$T/config/plasmamobilerc"
# systemctl --user's stand-in: the three units the switcher starts and stops are the bed's programs
cat > "$T/bin/svc" <<EOF
#!/bin/bash
T=$T; OUT=$OUT; act=\$1; u=\$2; pf=\$T/svc/\$u.pid
alive() { [ -f "\$pf" ] && kill -0 "\$(cat "\$pf")" 2>/dev/null; }
run() {
    case \$u in
        y700-shellbar.service) exec env Y700_SHELLBAR_APPSLICE=\$T/appslice Y700_APPQUIT=/bin/true $BAR ;;
        plasma-plasmashell.service) exec plasmashell --no-respawn ;;
        y700-klipper.service) exec $KLIP ;;
    esac
}
case \$act in
    is-active) alive ;;
    is-enabled) [ "\$u" = y700-klipper.service ] && [ -e \$T/svc/klipper-enabled ] ;;
    start)
        alive && exit 0
        case \$u in y700-shellbar.service|plasma-plasmashell.service|y700-klipper.service) ;; *) exit 5 ;; esac
        run >> "\$OUT/\${u%.service}.log" 2>&1 < /dev/null &
        echo \$! > "\$pf"; echo \$! >> \$T/pids
        echo "\$(date +%T.%N | cut -c1-12) start \$u (\$!)" >> "\$OUT/svc.log" ;;
    stop)
        alive || exit 0
        p=\$(cat "\$pf"); kill "\$p"
        for i in \$(seq 100); do kill -0 "\$p" 2>/dev/null || break; sleep 0.1; done
        kill -9 "\$p" 2>/dev/null; rm -f "\$pf"
        echo "\$(date +%T.%N | cut -c1-12) stop \$u (\$p)" >> "\$OUT/svc.log" ;;
    restart) "\$0" stop "\$u"; "\$0" start "\$u" ;;
    *) exit 2 ;;
esac
EOF
chmod 755 "$T/bin/svc"

cat > "$T/inner.sh" <<'IN'
set -u
T=$1; OUT=$2; PXW=$3; PXH=$4; SCALE=$5; SOCK=dm-bed-$$; LOG=$OUT/kwin.log; DMLOG=$OUT/dm.log
FAIL=0
fail() { echo "DMBED_CHECK_FAIL: $*"; echo "DMBED_CHECK_FAIL: $*" >> "$DMLOG"; FAIL=1; }
note() { echo "dm-bed: $*"; echo "== dm-bed: $*" >> "$DMLOG"; }
env KWIN_WAYLAND_NO_PERMISSION_CHECKS=1 KWIN_SCREENSHOT_NO_PERMISSION_CHECKS=1 \
    kwin_wayland --virtual --no-lockscreen --width "$PXW" --height "$PXH" --socket "$SOCK" >> "$LOG" 2>&1 &
KPID=$!; echo $KPID >> "$T/pids"
i=0
while [ ! -S "$XDG_RUNTIME_DIR/$SOCK" ]; do
    i=$((i + 1)); [ $i -gt 120 ] && { echo "DMBED_FAIL: KWin not up within 30 s"; exit 1; }
    kill -0 $KPID 2>/dev/null || { echo "DMBED_FAIL: test KWin exited"; exit 1; }
    sleep 0.25
done
sleep 1.5
export WAYLAND_DISPLAY=$SOCK QT_QPA_PLATFORM=wayland GDK_BACKEND=wayland XDG_SESSION_TYPE=wayland \
    XDG_CURRENT_DESKTOP=KDE KDE_FULL_SESSION=true KDE_SESSION_VERSION=6
# the bed's dbus-daemon came up before KWin: what it activates (kactivitymanagerd) needs the display too
dbus-update-activation-environment WAYLAND_DISPLAY QT_QPA_PLATFORM XDG_SESSION_TYPE XDG_CURRENT_DESKTOP \
    KDE_FULL_SESSION KDE_SESSION_VERSION >> "$LOG" 2>&1
on=$(kscreen-doctor -j 2>/dev/null | python3 -c 'import json, sys; print(json.load(sys.stdin)["outputs"][0]["name"])')
kscreen-doctor "output.$on.scale.$SCALE" >> "$LOG" 2>&1
sleep 1
note "output $PXW x $PXH px, scale $(kscreen-doctor -j 2>/dev/null | python3 -c 'import json, sys; print(json.load(sys.stdin)["outputs"][0]["scale"])')"

export Y700_DM_SVC=$T/bin/svc Y700_DM_SYS=$T/dev/sys Y700_DM_UDEVDATA=$T/dev/udev Y700_DM_NOSYSTEMD=1 Y700_DM_LOG=$DMLOG
DMX=$T/bin/y700-desktopmode; ST=$XDG_RUNTIME_DIR/y700-desktopmode; CONF=$XDG_CONFIG_HOME/y700-desktopmode
# ---- fixture trees: none, mouse (the owner's kind: a mouse and a keyboard node on one HID device), keyboard
EVN=0
tree_node() {   # tree_node TREE HIDDEV NAME PROP...
    local tr=$T/trees/$1 hd=$2 name=$3 p; shift 3
    local S=$tr/sys; EVN=$((EVN + 1)); local d=$hd/input/input$((40 + EVN)) ev=event$EVN dn=13:$((63 + EVN))
    mkdir -p "$S/class/input" "$tr/udev" "$S/devices/$d/$ev"
    [ -L "$S/devices/$hd/subsystem" ] || ln -s "$S/bus/hid" "$S/devices/$hd/subsystem"
    echo "$name" > "$S/devices/$d/name"; echo "$dn" > "$S/devices/$d/$ev/dev"
    ln -s .. "$S/devices/$d/$ev/device"; ln -s "../../devices/$d/$ev" "$S/class/input/$ev"
    { echo E:ID_INPUT=1; for p in "$@"; do echo "E:$p=1"; done; } > "$tr/udev/c$dn"
}
mkdir -p "$T/trees/none/sys/class/input" "$T/trees/none/udev"
tree_node mouse virtual/misc/uhid/0005:0001:0002.0002 dev-a ID_INPUT_MOUSE
tree_node mouse virtual/misc/uhid/0005:0001:0002.0002 dev-a ID_INPUT_KEY ID_INPUT_KEYBOARD
tree_node keyboard virtual/misc/uhid/0005:0003:0004.0001 dev-b ID_INPUT_KEY ID_INPUT_KEYBOARD
devs() { ln -sfn "$T/trees/$1" "$T/dev"; }
devs none

# ---- helpers
bus() { busctl --user --timeout=5 "$@" 2>/dev/null; }
owner() { bus status "$1" | sed -n 's/^Comm=//p'; }
pjs() { bus call org.kde.plasmashell /PlasmaShell org.kde.PlasmaShell evaluateScript s "$1"; }
pnum() { local r; r=$(pjs "print($1)") || return 1; [[ $r =~ ^s\ \"([0-9]+) ]] && echo "${BASH_REMATCH[1]}"; }
waitfor() { local n=$(( $1 * 5 )); shift; until "$@"; do n=$((n - 1)); [ $n -gt 0 ] || return 1; sleep 0.2; done; }
shell_up() { [ "$(pnum 'desktops().length')" -ge 1 ] 2>/dev/null; }
notif_is() { [ "$(owner org.freedesktop.Notifications)" = "$1" ]; }
loaded_s() { [ "$(bus call org.kde.KWin /Scripting org.kde.kwin.Scripting isScriptLoaded s "$1")" = "b true" ]; }
loaded_e() { [ "$(bus call org.kde.KWin /Effects org.kde.kwin.Effects isEffectLoaded s "$1")" = "b true" ]; }
kv() { kreadconfig6 --file kwinrc --group "$1" --key "$2"; }
svc() { "$T/bin/svc" "$@"; }
spid() { cat "$T/svc/$1.service.pid" 2>/dev/null; }
shot() { spectacle -b -n -f -o "$OUT/$1.png" >/dev/null 2>&1 || note "screenshot $1 failed"; }
mark() { note "---- $*"; MK=$(wc -l < "$DMLOG"); KMK=$(wc -l < "$LOG"); }
since() { tail -n +$(($MK + 1)) "$DMLOG"; }
ksince() { tail -n +$(($KMK + 1)) "$LOG"; }
settle() {   # the kicks so far are applied and no apply is running (90 s at most)
    local n=450
    while :; do
        if [ -f "$ST/kick" ] && [ "$(cat "$ST/kick")" = "$(cat "$ST/done" 2>/dev/null)" ] && flock -n "$ST/lock" true; then return 0; fi
        n=$((n - 1)); [ $n -gt 0 ] || { fail "applies did not settle within 90 s"; return 1; }
        sleep 0.2
    done
}
kick() { "$DMX" kick; }
shortcut_kwin() { bus call org.kde.kglobalaccel /component/kwin org.kde.kglobalaccel.Component invokeShortcut s "$1" >/dev/null; }
status_is() {   # status_is tablet|desktop: status exit 0 and "now: $1"
    local s rc; s=$("$DMX" status); rc=$?
    echo "$s" | sed 's/^/   status: /' >> "$DMLOG"
    [ $rc = 0 ] && echo "$s" | grep -q "^now: $1 " || fail "$CASE: status rc=$rc, not '$1': $(echo "$s" | grep '^now:')"
}
check() { "$@" || fail "$CASE: not so: $*"; }
not() { ! "$@"; }
# ---- the side edges: a finger in from the right / left edge (logical px, 180 px in 250 ms, as linux/dock/tests/
# real-look.sh's back swipe), and what the stand-in control centre got from it
LW=$(LC_ALL=C awk -v p="$PXW" -v s="$SCALE" 'BEGIN { printf "%d", p / s + 0.5 }')
LH=$(LC_ALL=C awk -v p="$PXH" -v s="$SCALE" 'BEGIN { printf "%d", p / s + 0.5 }')
CCLOG=$OUT/fake-cc.log
edge_swipe() {
    local y=$((LH / 2))
    if [ "$1" = right ]; then printf 'swipe %d %d %d %d 250\n' $((LW - 2)) $y $((LW - 180)) $y
    else printf 'swipe 2 %d 180 %d 250\n' $y $y; fi | "$T/bin/ftouch" >> "$LOG" 2>&1
    sleep 0.8
}
swipe_gives() {   # swipe_gives right|left back|showSide|nothing: what one swipe from that edge makes the centre see
    local n0 got; n0=$(wc -l < "$CCLOG"); edge_swipe "$1"
    got=$(tail -n +$((n0 + 1)) "$CCLOG" | sed -n 's/^FAKECC //p' | tr '\n' ';')
    case $2 in
        nothing) [ -z "$got" ] ;;
        back) [[ $got =~ ^back\ [^\;]*\;$ ]] ;;
        showSide) [ "$got" = "showSide right;" ] ;;
    esac || fail "$CASE: a $1 edge swipe gave '${got:-nothing}', not $2"
}
check_tablet() {
    status_is tablet
    check notif_is y700-shellbar; check svc is-active y700-klipper.service; check svc is-active plasma-plasmashell.service
    check loaded_s y700-edge; check loaded_e y700-taskswitcher
    check [ "$(kv Plugins y700-edgeEnabled)" = true ]; check [ "$(kv Plugins y700-taskswitcherEnabled)" = true ]
    check [ "$(kv Script-y700-edge Desktop)" != true ]
    check [ ! -e "$CONF/plugins-off" ]; check [ "$(kv Input TabletMode)" = on ]
    [ -n "$STAGE" ] && { check [ "$(kv Script-y700-stage Active)" = true ]; check [ ! -e "$CONF/stage-off" ]; }
}
check_desktop() {
    status_is desktop
    check notif_is plasmashell; check [ "$(pnum 'panels().length')" = 1 ]
    check not svc is-active y700-shellbar.service; check not svc is-active y700-klipper.service
    check loaded_s y700-edge; check not loaded_e y700-taskswitcher
    check [ "$(kv Plugins y700-edgeEnabled)" = true ]; check [ "$(kv Plugins y700-taskswitcherEnabled)" = false ]
    check [ "$(kv Script-y700-edge Desktop)" = true ]; check [ "$(cat "$CONF/plugins-off" 2>/dev/null)" = y700-taskswitcher ]
    check [ "$(kv Input TabletMode)" = off ]; check [ -e "$XDG_RUNTIME_DIR/y700-osk.noauto" ]
    [ -n "$STAGE" ] && { check [ "$(kv Script-y700-stage Active)" = false ]; check [ -e "$CONF/stage-off" ]; }
}
STAGE=; [ "$(kv Plugins y700-stageEnabled)" = true ] && STAGE=1

# ---- the tablet's login state: plasmashell's first start makes Plasma's default layout (a panel), which the tablet
# has not: remove it, and restart plasmashell (it took the notification server for that panel), the shellbar first
python3 -I "$T/bin/fake-cc.py" >> "$CCLOG" 2>&1 & echo $! >> "$T/pids"
waitfor 10 grep -q '^FAKECC up' "$CCLOG" || { echo "DMBED_FAIL: the stand-in control centre did not come up"; exit 1; }
note "setup: plasmashell's first layout"
svc start plasma-plasmashell.service
waitfor 90 shell_up || { echo "DMBED_FAIL: plasmashell not up in 90 s"; exit 1; }
sleep 3
pjs 'panels().forEach(function (p) { p.remove(); })' >/dev/null; sleep 2
svc stop plasma-plasmashell.service
svc start y700-shellbar.service
waitfor 20 notif_is y700-shellbar || { echo "DMBED_FAIL: the shellbar has no notification server"; exit 1; }
svc start plasma-plasmashell.service
waitfor 90 shell_up || { echo "DMBED_FAIL: plasmashell not up again"; exit 1; }
: > "$T/svc/klipper-enabled"; svc start y700-klipper.service
sleep 4
[ -f "$T/bin/ts-app.py" ] && { python3 "$T/bin/ts-app.py" Kate '#3070c0' >> "$LOG" 2>&1 & echo $! >> "$T/pids"; sleep 2; }
note "setup done: panels=$(pnum 'panels().length') notifications=$(owner org.freedesktop.Notifications) stage=${STAGE:-not installed}"

CASE=t1; mark "t1 tablet"
check_tablet; shot t1-tablet
swipe_gives right back; swipe_gives left back

CASE=t2; mark "t2 mouse"
devs mouse; kick; settle
check_desktop
since | grep -q 'mode .* -> desktop' || fail "t2: no 'mode -> desktop' line"
[ -n "$STAGE" ] && { ksince | grep -q 'y700-stage: off' || fail "t2: no 'y700-stage: off' in the KWin log"; }
ksince | grep -q 'y700-edge: desktop mode' || fail "t2: y700-edge did not switch to its desktop mode"
swipe_gives right showSide; swipe_gives left nothing
# a control-centre window up (the real sheet is one): the right edge stays out of its way
python3 "$T/bin/ts-app.py" CC '#808080' y700-control-center >> "$LOG" 2>&1 & ccw=$!; echo $ccw >> "$T/pids"; sleep 2
swipe_gives right nothing
kill $ccw; sleep 1.5
swipe_gives right showSide
ksince | grep -q 'y700-edge: right edge (control centre) off' || fail "t2: no 'right edge off' while the window was up"
n0=$(wc -l < "$LOG"); shortcut_kwin y700-show-desktop; sleep 0.5
tail -n +$((n0 + 1)) "$LOG" | grep -q 'y700-edge: show desktop' || fail "t2: no 'show desktop' from y700-edge"
sleep 3; shot t2-desktop
qdbus6 org.kde.KWin /KWin org.kde.KWin.reconfigure >/dev/null 2>&1; sleep 3
check loaded_s y700-edge; check not loaded_e y700-taskswitcher
# reloaded (an installer, the next login): kwinrc's Desktop puts it in the desktop mode from the start
bus call org.kde.KWin /Scripting org.kde.kwin.Scripting unloadScript s y700-edge >/dev/null
n0=$(wc -l < "$LOG"); bus call org.kde.KWin /Scripting org.kde.kwin.Scripting start >/dev/null
waitfor 3 loaded_s y700-edge || fail "t2: y700-edge did not load again"
sleep 0.5; tail -n +$((n0 + 1)) "$LOG" | grep -q 'y700-edge: loaded, desktop mode' || fail "t2: reloaded, not in the desktop mode"
swipe_gives right showSide; swipe_gives left nothing
status_is desktop
notify-send -a dm-bed "dm-bed" "desktop mode" >> "$DMLOG" 2>&1 || fail "t2: notify-send failed"

CASE=t2u; mark "t2u upgrade from the first desktop mode"
# as the 11-24 y700-desktopmode left the desktop mode: y700-edge unloaded and off, in plugins-off, no Desktop key
kwriteconfig6 --file kwinrc --group Plugins --key y700-edgeEnabled false
kwriteconfig6 --file kwinrc --group Script-y700-edge --key Desktop --delete
printf 'y700-edge\ny700-taskswitcher\n' > "$CONF/plugins-off"
bus call org.kde.KWin /Scripting org.kde.kwin.Scripting unloadScript s y700-edge >/dev/null; sleep 0.5
status_is desktop      # that was the desktop mode then: no WARN for it before the next apply
"$DMX" apply --force >> "$DMLOG" 2>&1
check_desktop
swipe_gives right showSide

CASE=t3; mark "t3 unplug"
devs none; kick; settle
check_tablet
since | grep -q 'mode desktop -> tablet' || fail "t3: no 'mode desktop -> tablet' line"
[ -n "$STAGE" ] && { ksince | grep -q 'y700-stage: on' || fail "t3: no 'y700-stage: on' in the KWin log"; }
ksince | grep -q 'y700-edge: tablet mode' || fail "t3: y700-edge did not switch back to the tablet mode"
swipe_gives right back; swipe_gives left back
check [ ! -e "$XDG_RUNTIME_DIR/y700-osk.noauto" ]
sleep 3; shot t3-tablet

CASE=t4; mark "t4 keyboard alone"
b0=$(spid y700-shellbar); p0=$(spid plasma-plasmashell)
devs keyboard; kick; settle
check_tablet
check [ -e "$XDG_RUNTIME_DIR/y700-osk.noauto" ]
check [ "$(spid y700-shellbar)" = "$b0" ]; check [ "$(spid plasma-plasmashell)" = "$p0" ]
since | grep -q -- '->' && fail "t4: a mode change"

CASE=t5; mark "t5 flapping"
for t in none mouse none mouse none mouse; do devs $t; kick; sleep 0.5; done
settle
check_desktop
n=$(since | grep -c 'mode .* -> ')
[ "$n" = 1 ] || fail "t5: $n mode changes, not 1"

CASE=t6; mark "t6 off / on"
"$DMX" off >> "$DMLOG" 2>&1
CASE=t6-off; check_tablet; check [ ! -e "$XDG_RUNTIME_DIR/y700-osk.noauto" ]
"$DMX" on >> "$DMLOG" 2>&1
CASE=t6-on; check_desktop

CASE=t7; mark "t7 login, panel in the layout, no mouse"
# a logout in the desktop mode: everything goes; a login: the shellbar first (it wins the notification server),
# plasmashell with the panel; the tablet's units come up in this order too (graphical-session.target)
svc stop plasma-plasmashell.service; svc stop y700-shellbar.service; svc stop y700-klipper.service
svc start y700-shellbar.service; waitfor 20 notif_is y700-shellbar
svc start plasma-plasmashell.service; waitfor 90 shell_up; sleep 3
note "login: panels=$(pnum 'panels().length') notifications=$(owner org.freedesktop.Notifications)"
devs none; "$DMX" apply --force --login >> "$DMLOG" 2>&1
check_tablet
CASE=t7m; mark "t7m login, panel in the layout, the shellbar first, a mouse"
devs mouse; "$DMX" apply --force >> "$DMLOG" 2>&1   # to the desktop (a panel)
svc stop plasma-plasmashell.service; svc start y700-shellbar.service; waitfor 20 notif_is y700-shellbar
svc start plasma-plasmashell.service; waitfor 90 shell_up; sleep 3
note "login: panels=$(pnum 'panels().length') notifications=$(owner org.freedesktop.Notifications)"
"$DMX" apply --force --login >> "$DMLOG" 2>&1
check_desktop
since | grep -q 'restarting plasmashell' || fail "t7m: plasmashell was not restarted for the notifications"
sleep 3; shot t7m-desktop
# back to the tablet UI before the end (nothing left for the next run to start from)
devs none; "$DMX" apply --force >> "$DMLOG" 2>&1
am=$(owner org.kde.ActivityManager); ap=$(bus status org.kde.ActivityManager | sed -n 's/^PID=//p')
[ -n "$ap" ] && [ "$am" = kactivitymanage ] && echo "$ap" >> "$T/pids"
kill -0 $KPID 2>/dev/null || fail "the test KWin died"
exit $FAIL
IN
chown -R "$U:$U" "$T" "$OUT"
sudo -u "$U" env -i HOME="$T/home" PATH=/usr/bin:/bin LANG=zh_CN.UTF-8 XDG_RUNTIME_DIR="$T/run" \
    XDG_CONFIG_HOME="$T/config" XDG_DATA_HOME="$T/data" XDG_CACHE_HOME="$T/cache" XDG_STATE_HOME="$T/state" \
    XDG_DATA_DIRS=/usr/local/share:/usr/share:$UH/.local/share \
    timeout 900 dbus-run-session --config-file="$T/bus.conf" -- bash "$T/inner.sh" "$T" "$OUT" "$PXW" "$PXH" "$SCALE"
rc=$?
# whatever the bed started and is still there (pids of the desktop user only)
if [ -f "$T/pids" ]; then
    for p in $(cat "$T/pids"); do
        [ -d /proc/$p ] && [ "$(stat -c %u /proc/$p)" = 1000 ] && kill "$p" 2>/dev/null && echo "dm-bed: $p still running, killed" >> "$OUT/dm.log"
    done
    sleep 1
    for p in $(cat "$T/pids"); do [ -d /proc/$p ] && [ "$(stat -c %u /proc/$p)" = 1000 ] && kill -9 "$p" 2>/dev/null; done
fi
err=$(grep -hE 'qml:[0-9]+|\.qml:[0-9]+: ' "$OUT"/y700-shellbar.log 2>/dev/null | head -5)
[ -n "$err" ] && { echo "dm-bed: shellbar QML messages (see y700-shellbar.log):"; echo "$err" | sed 's/^/  | /'; }
rm -rf "${T:?}"
[ $rc = 0 ] && echo "DMBED_OK $OUT" || echo "DMBED_FAIL (rc $rc), logs: $OUT"
exit $rc
