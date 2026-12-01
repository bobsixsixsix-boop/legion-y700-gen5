#!/bin/sh
# ts-spring-test.sh [UIDIR]: the task switcher's springs on their own (taskswitcher/ui/stack.js; since 11-13 they
# follow the system's animation speed): tests/ts-spring/tst_spring.qml in qmltestrunner (qt6-declarative-dev-tools)
# on the offscreen platform. No KWin, nothing on the screen or in the session, so it can run while the owner uses
# the tablet. A few seconds.
# UIDIR: default the checkout's taskswitcher/ui next to this script; the installed effect's contents/ui
# (~user/.local/share/kwin/effects/y700-taskswitcher/contents/ui) to check what KWin loads.
# Prints SPRING_OK or SPRING_FAIL; SPRING_VERBOSE=1 lists the tests.
set -u
export LC_ALL=C
HERE=$(cd "$(dirname "$0")" && pwd)
UI=$(readlink -f "${1:-$HERE/../taskswitcher/ui}")
R=/usr/lib/qt6/bin/qmltestrunner
[ -x "$R" ] || { echo "SPRING_FAIL: $R is not there (apt install qt6-declarative-dev-tools)"; exit 1; }
[ -f "$UI/stack.js" ] || { echo "SPRING_FAIL: no stack.js in $UI"; exit 1; }
T=$(mktemp -d /tmp/y700-spring-XXXXXX)
trap 'rm -rf "$T"' EXIT
mkdir -p "$T/home"
cp "$HERE/ts-spring/tst_spring.qml" "$UI/stack.js" "$T/"
( cd "$T" && env -i PATH=/usr/bin:/bin HOME="$T/home" XDG_CACHE_HOME="$T/home" LC_ALL=C.UTF-8 QT_QPA_PLATFORM=offscreen \
    QML_DISABLE_DISK_CACHE=1 timeout 120 "$R" -input tst_spring.qml > out.txt 2>&1 ); rc=$?
[ "${SPRING_VERBOSE:-}" = 1 ] && grep -E '^(PASS|FAIL|SKIP|Totals|QWARN|QDEBUG)|   Loc' "$T/out.txt"
if [ $rc = 0 ] && grep -q '^Totals: [1-9][0-9]* passed, 0 failed' "$T/out.txt"; then
    echo "SPRING_OK: $(grep '^Totals' "$T/out.txt" | cut -c1-80); $(grep -o 'SPRING scroll settles.*' "$T/out.txt" | head -1)"
else
    echo "SPRING_FAIL: $(grep -E '^(FAIL|QWARN|QFATAL)|   Loc|[Ee]rror' "$T/out.txt" | head -5 | tr '\n' ' ')(rc $rc)"
    exit 1
fi
