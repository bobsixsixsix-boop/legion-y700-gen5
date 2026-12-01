#!/bin/bash
# Test bed for the y700 Chrome launcher (google-chrome next to this file, or the path given as $1). Runs it against a
# fake .desktop and a fake Google launcher in a temp dir: no Chrome is started, nothing outside the temp dir is
# touched. Prints PASS/FAIL lines and "N failures"; exit 0 only when all pass.
w=$(readlink -f "${1:-$(dirname "$0")/google-chrome}")
t=$(mktemp -d)
trap 'rm -rf "$t"' EXIT
mkdir -p "$t/home/.local/share/applications"
fails=0
ok() { if [ "$2" = "$3" ]; then echo "PASS $1"; else echo "FAIL $1"; echo "  want: $(printf '%q ' $3)"; echo "  got:  $(printf '%q ' $2)"; fails=$((fails + 1)); fi; }

# the fake Google launcher, sourced like the real one: shows $0 as it sees it, the env it got and every argument
cat >"$t/distrib" <<'EOF'
echo "zero=$(readlink -f "$0")"
echo "mesa=${MESA_LOADER_DRIVER_OVERRIDE-unset}"
for a in "$@"; do echo "arg=$a"; done
exit 0
EOF
F="--top-chrome-touch-ui=enabled --ozone-platform=wayland --enable-features=A,B,WaylandExternalBeginFrameSource --enable-zero-copy"
cat >"$t/home/.local/share/applications/google-chrome.desktop" <<EOF
[Desktop Entry]
Name=Google Chrome
Exec=env MESA_LOADER_DRIVER_OVERRIDE=zink /usr/bin/google-chrome-stable $F %U
[Desktop Action new-window]
Exec=env MESA_LOADER_DRIVER_OVERRIDE=zink /usr/bin/google-chrome-stable $F --incognito
EOF
go() { env -i PATH=/usr/bin:/bin HOME="$t/home" Y700_CHROME_REAL="$t/distrib" "$@" bash "$w" "${ARGS[@]}"; }
args() { go "$@" | sed -n 's/^arg=//p' | tr '\n' ' ' | sed 's/ $//'; }

ARGS=(--profile-directory=Default --app-id=abcdefgh)
ok "web-app launch gets the .desktop switches in front" "$(args)" "$F --profile-directory=Default --app-id=abcdefgh"
ok "web-app launch gets the .desktop env" "$(go | grep '^mesa=')" "mesa=zink"
ok "an env already set is kept" "$(go MESA_LOADER_DRIVER_OVERRIDE=iris | grep '^mesa=')" "mesa=iris"
ok "Google's launcher sees this file as \$0 (CHROME_WRAPPER)" "$(go | grep '^zero=')" "zero=$w"

ARGS=($F "https://example.com/a b")
ok "from the .desktop (has --enable-features): unchanged" "$(args)" "$F https://example.com/a b"
ok "from the .desktop: no env added" "$(go | grep '^mesa=')" "mesa=unset"

ARGS=("https://example.com/a b")
n=$(go | grep -c '^arg=')
ok "an argument with a space stays one argument" "$n" "$(( $(echo $F | wc -w) + 1 ))"

ARGS=(--app-id=x)
ok "only the first Exec line (no --incognito, no %U)" "$(args | grep -c -- '--incognito\|%U')" "0"

mv "$t/home/.local/share/applications/google-chrome.desktop" "$t/gone"
ok "no .desktop: arguments pass through" "$(args)" "--app-id=x"

ok "Y700_CHROME_PRINT prints instead of starting" \
   "$(env -i PATH=/usr/bin:/bin HOME="$t/home" Y700_CHROME_REAL=/nonexistent Y700_CHROME_PRINT=1 bash "$w" --app-id=x)" "--app-id=x"

echo "$fails failures"
[ "$fails" = 0 ]
