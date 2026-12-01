#!/bin/sh
# lockscreen-test.sh [QMLDIR] (11-18): the Gen5 lock screen's LockScreenUi.qml on its own (what it is held to: the top
# of tst_lockscreen.qml). QMLDIR: default the installed /usr/local/share/y700-lockscreen; install.sh runs it on the
# source dir before it puts anything in place. qmltestrunner (qt6-declarative-dev-tools) on the offscreen platform:
# nothing touches the screen, PAM or the session, so it can run while the owner uses the tablet. About 30 s.
# Runs at the animation speeds 1 and 0 ("instant") in a throw-away config dir, the units plugin named outright, the
# way linux/controlpanel/y700-control-center/tests/motion-test.sh does (see there why); the run fails if the test
# did not see the speed set here.
# Prints LOCK_OK / LOCK_FAIL; as root also writes the one-line verdict to /var/lib/y700/lockscreen-test-last.txt,
# stamped with the sha256 (12) of the QML it tested: y700-checklist compares that with the installed QML.
set -u
export LC_ALL=C
HERE=$(cd "$(dirname "$0")" && pwd)
Q=$(readlink -f "${1:-/usr/local/share/y700-lockscreen}")
LAST=/var/lib/y700/lockscreen-test-last.txt
R=/usr/lib/qt6/bin/qmltestrunner
stamp=$(sha256sum < "$Q/LockScreenUi.qml" 2>/dev/null | cut -c1-12)
T=$(mktemp -d /tmp/y700-lock-XXXXXX)
done_() {
    echo "$1"
    [ "$(id -u)" = 0 ] && [ -n "$stamp" ] && { mkdir -p /var/lib/y700; echo "$(date '+%F %T') ${1#LOCK_} qml $stamp" | tr '\n' ' ' | sed 's/ $/\n/' > $LAST; }
    rm -rf "$T"
    case "$1" in LOCK_OK*) exit 0 ;; *) exit 1 ;; esac
}
[ -x "$R" ] || done_ "LOCK_FAIL: $R is not there (apt install qt6-declarative-dev-tools)"
[ -n "$stamp" ] || done_ "LOCK_FAIL: no LockScreenUi.qml in $Q"
bad=""
for f in 1 0; do
    d="$T/$f"; mkdir -p "$d/cfg" "$d/home"
    cp "$HERE/tst_lockscreen.qml" "$Q/LockScreenUi.qml" "$d/"
    printf '[KDE]\nAnimationDurationFactor=%s\n' "$f" > "$d/cfg/kdeglobals"
    ( cd "$d" && env -i PATH=/usr/bin:/bin HOME="$d/home" XDG_CONFIG_HOME="$d/cfg" XDG_CACHE_HOME="$d/home" LC_ALL=C.UTF-8 \
        QT_QPA_PLATFORM=offscreen QT_QUICK_CONTROLS_STYLE=org.kde.breeze QML_DISABLE_DISK_CACHE=1 \
        timeout 90 "$R" -input tst_lockscreen.qml > out.txt 2>&1 ); rc=$?
    k=$(grep -o 'LOCK k=[0-9.e-]*' "$d/out.txt" | head -1 | cut -d= -f2)
    if [ $rc != 0 ]; then
        bad="$bad | speed $f: $(grep -E '^(FAIL|QWARN|QFATAL)|[Ee]rror' "$d/out.txt" | head -3 | tr '\n' ' ')(rc $rc)"
    elif grep -qE '^QWARN|LockScreenUi\.qml:[0-9]+' "$d/out.txt"; then
        # a QML warning passes every test and is still a bug (in the greeter it goes to the journal unseen)
        bad="$bad | speed $f: QML warnings: $(grep -E '^QWARN|LockScreenUi\.qml:[0-9]+' "$d/out.txt" | sort -u | head -2 | tr '\n' ' ')"
    elif ! awk -v k="$k" -v f="$f" 'BEGIN { d = k - f; if (d < 0) d = -d; exit !(k != "" && d <= 0.011) }'; then
        bad="$bad | speed $f: the test ran at k=${k:-nothing} (Kirigami did not follow kdeglobals: the units plugin?)"
    fi
    [ "${LOCK_VERBOSE:-}" = 1 ] && { echo "== speed $f (rc $rc)"; grep -E '^(PASS|FAIL|SKIP|Totals|QWARN|QDEBUG|QML)|   Loc|[Ww]arning|\.qml:[0-9]+' "$d/out.txt"; }
done
[ -z "$bad" ] || done_ "LOCK_FAIL: ${bad# | }"
done_ "LOCK_OK: $(grep -c '^PASS' "$T/1/out.txt") tests at speeds 1 and 0"
