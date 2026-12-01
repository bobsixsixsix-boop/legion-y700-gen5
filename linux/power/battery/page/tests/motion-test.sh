#!/bin/sh
# motion-test.sh [QMLDIR]: the battery page's look and motion pieces on their own (11-13, the owner's pick from
# linux/design/motion-compare-20261113.html: vivo's radius ladder, press 0.97 on vivo's pair of curves, the segmented
# block's 250 ms slide, every duration times the system's animation speed). QMLDIR: default
# /root/src/y700-battery-page/qml, the sources install.sh --page built the installed page from (the page's QML is
# compiled into its binary: there is no installed QML directory to read); a source tree's page/qml to try a change
# before it is installed.
# Two parts:
#   the lines   every pressable of the page rides Press.qml at 0.97, none is left on the old 0.96 / 0.98, and the
#               animations of Main.qml and Chart.qml are times the animation speed (read in the files: the button,
#               the back key and the health row need the page's backend to stand up)
#   the pieces  tests/motion/tst_*.qml against QMLDIR (Segmented.qml and UsageRow.qml stood up alone) with
#               qmltestrunner (qt6-declarative-dev-tools) on the offscreen platform, at three animation speeds:
#               kdeglobals' AnimationDurationFactor 1, 0.5 and 0 ("instant") in a throw-away config dir - the owner's
#               setting is neither read nor written. As the control centre's tests/motion-test.sh: the Kirigami units
#               plugin that follows that setting is named outright (QT_QUICK_CONTROLS_STYLE=org.kde.breeze), a test
#               prints "MOTION k=..." and the run fails if that is not the speed set here.
# Nothing touches the screen or the session, so it can run while the owner uses the tablet. About 15 s. Root (writes
# the verdict) or the user (prints it only).
# Prints MOTION_OK / MOTION_FAIL and, as root on the default QMLDIR, writes the one-line verdict to
# /var/lib/y700/batpage-motion-last.txt, stamped with the sha256 (12) of the installed page
# (/usr/local/libexec/y700-battery-page; y700-checklist asks for a rerun when the installed page is another one). The
# stamp is the binary's although the test reads the sources: install.sh --page copies the sources, builds and installs
# in one go, so the two only part when someone copies sources there by hand - rerun install.sh --page then.
set -u
export LC_ALL=C
HERE=$(cd "$(dirname "$0")" && pwd)
DEF=/root/src/y700-battery-page/qml
PAGE=/usr/local/libexec/y700-battery-page
Q=$(readlink -f "${1:-$DEF}")
LAST=/var/lib/y700/batpage-motion-last.txt
R=/usr/lib/qt6/bin/qmltestrunner
T=$(mktemp -d /tmp/y700-bpmotion-XXXXXX)
done_() {
    echo "$1"
    if [ "$(id -u)" = 0 ] && [ "$Q" = "$(readlink -f $DEF)" ] && [ -f $PAGE ]; then
        mkdir -p /var/lib/y700
        echo "$(date '+%F %T') ${1#MOTION_} page $(sha256sum $PAGE | cut -c1-12)" | tr '\n' ' ' | sed 's/ $/\n/' > $LAST
    fi
    rm -rf "$T"
    case "$1" in MOTION_OK*) exit 0 ;; *) exit 1 ;; esac
}
[ -f "$Q/Segmented.qml" ] || done_ "MOTION_FAIL: no Segmented.qml in $Q"
[ -f "$Q/Press.qml" ] || done_ "MOTION_FAIL: no Press.qml in $Q (a page from before 11-13)"
[ -x "$R" ] || done_ "MOTION_FAIL: $R is not there (apt install qt6-declarative-dev-tools)"

bad=""
# the lines: FILE and how many `Press on scale {}` it must have
for want in Segmented.qml:1 UsageRow.qml:1 UsageList.qml:1 Detail.qml:1 Main.qml:1; do
    f=${want%:*}; n=$(grep -c 'Press on scale {}' "$Q/$f" 2>/dev/null)
    [ "${n:-0}" -ge "${want#*:}" ] || bad="$bad | $f: no pressable on Press.qml"
done
old=$(grep -lE 'pressed \? 0\.9[0-689] : 1' "$Q"/*.qml 2>/dev/null | tr '\n' ' ')
[ -z "$old" ] || bad="$bad | a press scale other than 0.97 in: $old"
# every animation's duration carries the animation speed (k, or longDuration itself); a PauseAnimation is time to
# read, not motion
loose=$(grep -nE '(^|[^A-Za-z])duration: *[0-9]+ *($|[;}/])' "$Q"/*.qml 2>/dev/null | grep -v PauseAnimation | sed 's|.*/||' | tr '\n' ' ')
[ -z "$loose" ] || bad="$bad | durations that ignore the animation speed: $loose"

n=0
for t in "$HERE"/motion/tst_*.qml; do
    piece=$(basename "$t" .qml); piece=${piece#tst_}
    for f in 1 0.5 0; do
        d="$T/$piece-$f"; mkdir -p "$d/cfg" "$d/home" "$d/qml"
        cp "$t" "$d/"; cp "$Q"/*.qml "$Q"/*.js "$d/qml/"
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
done_ "MOTION_OK: the lines of 5 files, $n runs ($(ls "$HERE"/motion/tst_*.qml | wc -l) piece(s) at speeds 1, 0.5 and 0)"
