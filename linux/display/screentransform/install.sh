#!/bin/sh
# Build + install the y700_screentransform KWin effect (rotation crossfade) on the tablet (root, from a copy of this folder) and load it.
# Both tablets: wuji (where it was written), gen5 (11-13, installed into a running session). The desktop user is uid 1000.
#   /usr/lib/aarch64-linux-gnu/qt6/plugins/kwin/effects/plugins/y700_screentransform.so
#   /usr/local/src/y700-screentransform/            this folder, for the apt hook
#   /usr/local/share/y700-screentransform/kwin-version   the kwin-wayland it was built for
#   /etc/apt/apt.conf.d/99y700-screentransform      after every dpkg run: rebuilds when kwin-wayland changed (a plugin
#                                                   built for another KWin is not loaded: no animation until rebuilt)
#   kwinrc [Plugins] y700_screentransformEnabled=true; screentransformEnabled=false and the earlier y700 rotation
#   effects off (wuji's y700_rotate, gen5's y700_rotate2): any two of them would animate the same rotation.
# --rebuild  what the apt hook runs: only when kwin-wayland is not what the stamp says; build, check, replace the file
#            and the stamp. No session calls (the new build is loaded at the next KWin start). Never fails the apt run.
# --remove   unload, keys off, files and hook gone, KWin's own screentransform back.
set -e
HERE=$(cd "$(dirname "$0")" && pwd)
ID=y700_screentransform
PLUGDIR=/usr/lib/aarch64-linux-gnu/qt6/plugins/kwin/effects/plugins
DEST=$PLUGDIR/$ID.so
SRC=/usr/local/src/y700-screentransform
STAMP=/usr/local/share/y700-screentransform/kwin-version
HOOK=/etc/apt/apt.conf.d/99y700-screentransform
OTHERS="y700_rotate y700_rotate2"
log() { logger -t y700-screentransform "$*" 2>/dev/null || true; echo "y700-screentransform: $*"; }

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
		log "build FAILED for KWin $ver (rotation has no animation): sh $SRC/install.sh"; exit 0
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
loaded() { $RUN busctl --user get-property org.kde.KWin /Effects org.kde.kwin.Effects loadedEffects 2>/dev/null | tr ' ' '\n' | tr -d '"' | grep -E "$1" || true; }

if [ "${1:-}" = "--remove" ]; then
	for e in $(loaded '^y700_st(_[0-9]+|reentransform)$'); do fx unloadEffect "$e" >/dev/null || true; done
	$RUN kwriteconfig6 --file kwinrc --group Plugins --key ${ID}Enabled --delete
	$RUN kwriteconfig6 --file kwinrc --group Plugins --key screentransformEnabled --delete
	fx loadEffect screentransform >/dev/null || true
	rm -f "$DEST" "$HOOK"; rm -rf "$SRC" "$(dirname "$STAMP")"
	echo REMOVE_OK; exit 0
fi

dpkg -s kwin-dev >/dev/null 2>&1 || DEBIAN_FRONTEND=noninteractive apt-get install -y kwin-dev >/dev/null
if [ "$HERE" != "$SRC" ]; then
	rm -rf "$SRC"; mkdir -p "$SRC"
	cp -r "$HERE/CMakeLists.txt" "$HERE/main.cpp" "$HERE/metadata.json" "$HERE/screentransform.cpp" "$HERE/screentransform.h" \
		"$HERE/y700screentransform.qrc" "$HERE/shaders" "$HERE/install.sh" "$SRC/"
fi
rm -rf "$SRC/build"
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
for o in $OTHERS; do
	fx unloadEffect "$o" >/dev/null || true
	$RUN kwriteconfig6 --file kwinrc --group Plugins --key "${o}Enabled" false
done
$RUN kwriteconfig6 --file kwinrc --group Plugins --key ${ID}Enabled true
# A running KWin keeps a plugin library it has once loaded: loadEffect after unloadEffect gets the OLD code back (11-13,
# it brought the black screen back). So when KWin has the library mapped, the new build goes in under a fresh name
# (y700_st_<time>, loaded for this session only; the next KWin start loads y700_screentransform.so from its key).
for e in $(loaded '^y700_st(_[0-9]+|reentransform)$'); do fx unloadEffect "$e" >/dev/null || true; done
NAME=$ID
KWIN_PID=$(pgrep -o -u "$U" -x kwin_wayland 2>/dev/null || true)
if [ -n "$KWIN_PID" ] && grep -q "/$NAME.so" "/proc/$KWIN_PID/maps" 2>/dev/null; then
	NAME=y700_st_$(date +%H%M%S); cp "$DEST" "$PLUGDIR/$NAME.so"
fi
fx loadEffect "$NAME" >/dev/null || true
# temp copies are only needed while mapped; a deleted file stays usable by the process that has it
rm -f "$PLUGDIR"/y700_st_*.so
$RUN kwriteconfig6 --file kwinrc --group Plugins --key screentransformEnabled false
fx unloadEffect screentransform >/dev/null || true
case $(fx isEffectLoaded "$NAME") in *true*) ;; *) echo "INSTALL_FAIL: KWin did not load $NAME"; exit 1 ;; esac
for o in screentransform $OTHERS; do
	case $(fx isEffectLoaded "$o") in *true*) echo "INSTALL_FAIL: $o is still loaded beside $NAME"; exit 1 ;; esac
done
echo "INSTALL_OK: loaded as $NAME"
