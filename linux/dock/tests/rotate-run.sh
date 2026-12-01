#!/bin/sh
# rotate-run.sh [PLUGDIR [OUT]]: the screen's turn (y700_rotate, linux/display/kwin-rotate) in the headless bed,
# three times:
#   held     rotate.sh as it is, on a screen of the tablet's logical size (1600x1002 at scale 1): the effect waits
#            for a slow app, then turns
#   scaled   the same at the tablet's scale, 1.9 (11-13: the old picture was a quarter of the screen and black
#            around it on the tablet, and whole in the bed - at scale 1 a size in pixels and one in logical units are
#            the same number). On a screen of 842x527 logical, i.e. the pixels of the other two runs: this KWin
#            draws in software, and at 1600x1002 times 1.9 a frame takes so long that the hold's times are off
#            (sb-bed.sh, SB_SCALE)
#   control  as held with Y700_ROTATE_HOLD_MAX=0: no waiting, as KWin's own effect - the windows must then be seen
#            behind while it turns (a test that cannot fail proves nothing)
# PLUGDIR holds kwin/effects/plugins/y700_rotate2.so (any y700_rotate*.so, the last by name: the file's name is the
# effect's, and it carries a number - kwin-rotate/CMakeLists.txt): a build's bin/ to try a candidate, default the
# installed one.
# The .so is copied under OUT (the bed's KWin runs as user, who cannot read /root). Sheets of every turn's
# frames: OUT/held/sheet-NN.png, OUT/scaled/sheet-NN.png, OUT/control/sheet-NN.png (the bed's own test windows;
# nothing of the real screen).
# Prints ROTATE_OK or ROTATE_FAIL. Run as root; about a minute and a half. Nothing touches the real session.
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
PLUG=${1:-/usr/lib/aarch64-linux-gnu/qt6/plugins}
OUT=${2:-/var/tmp/y700-rotate-test}
SO=$(LC_ALL=C ls "$PLUG"/kwin/effects/plugins/y700_rotate*.so 2>/dev/null | tail -1)
[ -f "$SO" ] || { echo "ROTATE_FAIL: no y700_rotate*.so in $PLUG/kwin/effects/plugins"; exit 1; }
rm -rf "$OUT"
mkdir -p "$OUT/plug/kwin/effects/plugins" "$OUT/held" "$OUT/scaled" "$OUT/control"
install -m 644 "$SO" "$OUT/plug/kwin/effects/plugins/"
rc=0
SB_ANIM=1 SB_ROT="$OUT/plug" Y700_ROTATE_FRAMES="$OUT/held/fr" \
    sh "$HERE/sb-bed.sh" "$HERE/rotate.sh" "$OUT/held" || rc=1
SB_SIZE=842x527 SB_SCALE=1.9 SB_ANIM=1 SB_ROT="$OUT/plug" Y700_ROTATE_FRAMES="$OUT/scaled/fr" \
    sh "$HERE/sb-bed.sh" "$HERE/rotate.sh" "$OUT/scaled" || rc=1
SB_ANIM=1 SB_ROT="$OUT/plug" Y700_ROTATE_FRAMES="$OUT/control/fr" Y700_ROTATE_HOLD_MAX=0 \
    sh "$HERE/sb-bed.sh" "$HERE/rotate.sh" "$OUT/control" || rc=1
rm -rf "$OUT/plug"
if [ $rc = 0 ]; then echo "ROTATE_OK $OUT"; else echo "ROTATE_FAIL, logs: $OUT/held/log $OUT/scaled/log $OUT/control/log"; fi
exit $rc
