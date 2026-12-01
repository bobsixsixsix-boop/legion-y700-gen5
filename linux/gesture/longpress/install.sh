#!/bin/sh
# Build + install the y700_longpress KWin effect on the tablet (root, from a copy of this folder) and load it: two
# fingers held still = a right click, and the dock comes up while something is dragged (longpress.h). Both tablets:
# wuji (where it was written), gen5 (11-14, loaded into a running session). The desktop user is uid 1000.
#   /usr/lib/aarch64-linux-gnu/qt6/plugins/kwin/effects/plugins/y700_longpress.so
#   /usr/local/src/y700-longpress/                this folder, for the apt hook
#   /usr/local/share/y700-longpress/kwin-version  the kwin-wayland it was built for
#   /etc/apt/apt.conf.d/99y700-longpress          after every dpkg run: rebuilds when kwin-wayland changed (a plugin
#                                                 built for another KWin is not loaded: no long press until rebuilt)
#   kwinrc [Plugins] y700_longpressEnabled=true
# --rebuild  what the apt hook runs (as linux/display/screentransform's): only when kwin-wayland is not what the stamp
#            says; build, check, replace the file and the stamp. No session calls (the new build is loaded at the next
#            KWin start). Never fails the apt run.
# --remove   unload, key gone, files and hook gone.
# A running KWin keeps a plugin library it has once loaded (unloadEffect + loadEffect gets the old code back,
# y700-screentransform 11-13): a reinstall into a session that has it loaded runs the new build from the next login.
set -e
HERE=$(cd "$(dirname "$0")" && pwd)
ID=y700_longpress
DEST=/usr/lib/aarch64-linux-gnu/qt6/plugins/kwin/effects/plugins/$ID.so
SRC=/usr/local/src/y700-longpress
STAMP=/usr/local/share/y700-longpress/kwin-version
HOOK=/etc/apt/apt.conf.d/99y700-longpress
log() { logger -t y700-longpress "$*" 2>/dev/null || true; echo "y700-longpress: $*"; }

if [ "${1:-}" = "--rebuild" ]; then
	set +e
	ver=$(dpkg-query -W -f '${Version}' kwin-wayland 2>/dev/null)
	[ -n "$ver" ] || exit 0
	[ "$(cat "$STAMP" 2>/dev/null)" = "$ver" ] && exit 0
	if [ "$(dpkg-query -W -f '${Version}' kwin-dev 2>/dev/null)" != "$ver" ]; then
		log "kwin-dev does not match kwin-wayland $ver: not rebuilding (apt install kwin-dev, then sh $SRC/install.sh)"; exit 0
	fi
	rm -rf "$SRC/build"
	if ! { cmake -S "$SRC" -B "$SRC/build" -DCMAKE_BUILD_TYPE=RelWithDebInfo >/dev/null 2>&1 && cmake --build "$SRC/build" -j4 >/dev/null 2>&1; }; then
		log "build FAILED for KWin $ver (no two finger right click): sh $SRC/install.sh"; exit 0
	fi
	SO="$SRC/build/bin/kwin/effects/plugins/$ID.so"
	if LD_BIND_NOW=1 ldd -r "$SO" 2>&1 | grep -qiE 'undefined symbol|not found'; then
		log "rebuilt plugin has unresolved symbols: NOT installed"; exit 0
	fi
	install -D -m 644 "$SO" "$DEST" && mkdir -p "$(dirname "$STAMP")" && echo "$ver" > "$STAMP"
	log "installed for KWin $ver (active after the next login)"
	exit 0
fi

U=$(getent passwd 1000 | cut -d: -f1)
[ -n "$U" ] || { echo "INSTALL_FAIL: no user with uid 1000"; exit 1; }
RUN="sudo -u $U env XDG_RUNTIME_DIR=/run/user/1000 DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/1000/bus"
fx() { $RUN busctl --user call org.kde.KWin /Effects org.kde.kwin.Effects "$1" s "$2" 2>/dev/null; }
KPID=$(pgrep -o -u "$U" -x kwin_wayland || true)   # the oldest: the session's, not a test bed's

if [ "${1:-}" = "--remove" ]; then
	fx unloadEffect $ID >/dev/null || true
	$RUN kwriteconfig6 --file kwinrc --group Plugins --key ${ID}Enabled --delete
	rm -f "$DEST" "$HOOK"; rm -rf "$SRC" "$(dirname "$STAMP")"
	echo REMOVE_OK; exit 0
fi

dpkg -s kwin-dev >/dev/null 2>&1 || DEBIAN_FRONTEND=noninteractive apt-get install -y kwin-dev >/dev/null
if [ "$HERE" != "$SRC" ]; then
	rm -rf "$SRC"; mkdir -p "$SRC"
	cp "$HERE/CMakeLists.txt" "$HERE/main.cpp" "$HERE/longpress.cpp" "$HERE/longpress.h" "$HERE/metadata.json" \
		"$HERE/install.sh" "$HERE/vtouch.py" "$SRC/"
fi
rm -rf "$SRC/build"
# ECM's KDECMakeSettings asks git about the source folder: a "fatal: not a git repository" here is harmless
cmake -S "$SRC" -B "$SRC/build" -DCMAKE_BUILD_TYPE=RelWithDebInfo >/dev/null
cmake --build "$SRC/build" -j8 >/dev/null
SO="$SRC/build/bin/kwin/effects/plugins/$ID.so"
# plugins resolve lazily: an unresolved symbol would abort kwin_wayland (the whole session) on first call
if LD_BIND_NOW=1 ldd -r "$SO" 2>&1 | grep -qiE 'undefined symbol|not found'; then
	echo "INSTALL_FAIL: unresolved symbols (built against another KWin?)"; LD_BIND_NOW=1 ldd -r "$SO" 2>&1 | grep -iE 'undefined|not found' | head; exit 1
fi
install -D -m 644 "$SO" "$DEST"
mkdir -p "$(dirname "$STAMP")"; dpkg-query -W -f '${Version}' kwin-wayland > "$STAMP"
echo "DPkg::Post-Invoke { \"sh $SRC/install.sh --rebuild || true\"; };" > "$HOOK"
$RUN kwriteconfig6 --file kwinrc --group Plugins --key ${ID}Enabled true
if [ -n "$KPID" ] && grep -q "/$ID.so" /proc/"$KPID"/maps 2>/dev/null; then
	echo "INSTALL_OK: installed; this KWin already has $ID loaded, the new build runs from the next login"; exit 0
fi
fx loadEffect $ID >/dev/null || true
case $(fx isEffectLoaded $ID) in *true*) echo "INSTALL_OK: loaded" ;; *) echo "INSTALL_FAIL: KWin did not load $ID"; exit 1 ;; esac
