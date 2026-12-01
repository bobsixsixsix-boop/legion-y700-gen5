#!/bin/sh
# motion-test.sh [QMLDIR]: the control centre's motion pieces on their own (11-13, the owner's picks from
# linux/design/motion-compare-20261113.html): tests/motion/tst_*.qml against QMLDIR's Press.qml (the press feedback)
# and Settle.qml (the curtain's release spring). QMLDIR: default the installed /usr/local/share/y700-control-center/qml;
# a source tree's qml/ to try a change before it is installed.
# qmltestrunner (qt6-declarative-dev-tools) on the offscreen platform: nothing touches the screen or the session, so
# it can run while the owner uses the tablet. About 20 s. Root (writes the verdict) or the user (prints it only).
# Every test file runs at three animation speeds: kdeglobals' AnimationDurationFactor 1, 0.5 and 0 ("instant") in a
# throw-away config dir - the owner's setting is neither read nor written. The offscreen platform loads no KDE
# platform theme, so the Kirigami units plugin that follows that setting is named outright (QT_QUICK_CONTROLS_STYLE;
# in the session the theme picks the same plugin, org.kde.breeze: see /proc/PID/maps of the running control centre).
# A test file prints "MOTION k=..." and the run fails if that is not the speed set here: durations that ignore the
# setting would pass every other check at 1x. ("Instant" comes out of Kirigami 6.24 as a longDuration of 1 ms, not 0:
# k = 0.005, so 0.01 either way counts as the speed set.)
# Prints MOTION_OK / MOTION_FAIL and, as root on the installed QML, writes the one-line verdict to
# /var/lib/y700/cc-motion-last.txt, stamped with the sha256 (12) of QMLDIR's *.qml (y700-checklist asks for a rerun
# when the installed QML differs). A run on another QMLDIR leaves that verdict alone: it says nothing about what
# is installed.
set -u
export LC_ALL=C
HERE=$(cd "$(dirname "$0")" && pwd)
INST=/usr/local/share/y700-control-center/qml
Q=$(readlink -f "${1:-$INST}")
LAST=/var/lib/y700/cc-motion-last.txt
R=/usr/lib/qt6/bin/qmltestrunner
stamp=$(cat "$Q"/*.qml 2>/dev/null | sha256sum | cut -c1-12)
done_() {
    echo "$1"
    [ "$(id -u)" = 0 ] && [ "$Q" = "$(readlink -f $INST)" ] && { mkdir -p /var/lib/y700; echo "$(date '+%F %T') ${1#MOTION_} qml $stamp" | tr '\n' ' ' | sed 's/ $/\n/' > $LAST; }
    rm -rf "$T"
    case "$1" in MOTION_OK*) exit 0 ;; *) exit 1 ;; esac
}
T=$(mktemp -d /tmp/y700-motion-XXXXXX)
[ -x "$R" ] || done_ "MOTION_FAIL: $R is not there (apt install qt6-declarative-dev-tools)"
[ -f "$Q/Press.qml" ] || done_ "MOTION_FAIL: no Press.qml in $Q"
n=0; bad=""
for t in "$HERE"/motion/tst_*.qml; do
    piece=$(basename "$t" .qml); piece=${piece#tst_}
    for f in 1 0.5 0; do
        d="$T/$piece-$f"; mkdir -p "$d/cfg" "$d/home"
        cp "$t" "$d/"; cp "$Q"/Press.qml "$d/"; [ -f "$Q/Settle.qml" ] && cp "$Q/Settle.qml" "$d/"
        printf '[KDE]\nAnimationDurationFactor=%s\n' "$f" > "$d/cfg/kdeglobals"
        ( cd "$d" && env -i PATH=/usr/bin:/bin HOME="$d/home" XDG_CONFIG_HOME="$d/cfg" XDG_CACHE_HOME="$d/home" LC_ALL=C.UTF-8 \
            QT_QPA_PLATFORM=offscreen QT_QUICK_CONTROLS_STYLE=org.kde.breeze QML_DISABLE_DISK_CACHE=1 \
            timeout 60 "$R" -input "$(basename "$t")" > out.txt 2>&1 ); rc=$?
        k=$(grep -o 'MOTION k=[0-9.]*' "$d/out.txt" | head -1 | cut -d= -f2)
        n=$((n + 1))
        if [ $rc != 0 ]; then
            bad="$bad | $piece at speed $f: $(grep -E '^(FAIL|QWARN|QFATAL)|[Ee]rror' "$d/out.txt" | head -3 | tr '\n' ' ')(rc $rc)"
        elif ! awk -v k="$k" -v f="$f" 'BEGIN { d = k - f; if (d < 0) d = -d; exit !(k != "" && d <= 0.011) }'; then
            bad="$bad | $piece at speed $f: the test ran at k=${k:-nothing} (Kirigami did not follow kdeglobals: the units plugin?)"
        fi
        [ "${MOTION_VERBOSE:-}" = 1 ] && { echo "== $piece at speed $f (rc $rc)"; grep -E '^(PASS|FAIL|SKIP|Totals|QWARN|QDEBUG)|   Loc' "$d/out.txt"; }
    done
done
[ $n -gt 0 ] || done_ "MOTION_FAIL: no tests in $HERE/motion"
[ -z "$bad" ] || done_ "MOTION_FAIL: ${bad# | }"
done_ "MOTION_OK: $n runs ($(ls "$HERE"/motion/tst_*.qml | wc -l) pieces at speeds 1, 0.5 and 0)"
