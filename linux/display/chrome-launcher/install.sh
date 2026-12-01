#!/bin/bash
# Installs the y700 Chrome launcher (google-chrome in this directory, see its header): dpkg-divert moves Google's
# /opt/google/chrome/google-chrome to google-chrome.distrib, so every Chrome update lands there from now on, and ours
# takes its place. Runs test.sh before, and again on the installed file. Idempotent.
# --undo: takes ours out, gives Google's launcher its place back, and leaves /var/lib/y700/chrome-launcher.undone so
# y700-checklist stays quiet about it.
# Run as root on the tablet. A running Chrome is not touched; the next start goes through the new launcher.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
dst=/opt/google/chrome/google-chrome
div=/opt/google/chrome/google-chrome.distrib
mark=/var/lib/y700/chrome-launcher.undone
[ "$(id -u)" = 0 ] || { echo "run as root"; exit 1; }
[ -x /opt/google/chrome/chrome ] || { echo "google-chrome-stable is not installed"; exit 1; }

if [ "${1-}" = --undo ]; then
	if grep -q y700-chrome-launcher "$dst" 2>/dev/null; then rm -f "$dst"; fi
	dpkg-divert --local --rename --divert "$div" --remove "$dst"
	mkdir -p /var/lib/y700
	touch "$mark"
	echo "undone: $dst is Google's launcher again"
	exit 0
fi

bash "$here/test.sh" "$here/google-chrome"
dpkg-divert --local --rename --divert "$div" --add "$dst"
[ -x "$div" ] || { echo "FAIL: $div is missing after dpkg-divert"; exit 1; }
install -m 0755 "$here/google-chrome" "$dst.y700-new"
mv -f "$dst.y700-new" "$dst"
rm -f "$mark"
bash "$here/test.sh" "$dst"
echo "installed: $dst (Google's launcher is now $div)"
