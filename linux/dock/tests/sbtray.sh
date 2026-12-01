# sb-bed scenario (11-15): the status bar's background apps (y700-shellbar src/background.h, qml/StatusBar.qml,
# qml/TrayMenu.qml) against fake-sni.py's tray items (see its header) and fake app units in $T/appslice (sb-bed.sh).
#   SB_BAR=/opt/y700-next/bin/y700-shellbar sh ./sb-bed.sh sbtray.sh /root/sb-sbtray     (root; about 80 s)
# Reads the shellbar's lines: "tray: + KEY LABEL" (its tray host), "background: + KEY" / "- KEY", "background: plan KEY:
# VERDICT", "background: quit KEY: UNIT", "StartUnit failed", "background: KEY still there 20 s after 退出",
# "statusbar tray: KEY@X ..." (where every icon's centre is), "traymenu: open KEY", "traymenu: KEY box X Y W H rows SIG"
# (SIG: one word a row - head back note sep open quit entry warn), "traymenu: rows SIG", "traymenu: close"; and the
# fake's "SNI <item> ..." lines in the bed log. Every tap goes where those lines say.
# While a menu is up, the bed's holding finger (sb-bed.sh tap()) rests on the menu's title row (mtap): anywhere else
# it would be a tap outside, which closes the menu.
# Never taps 「打开」 of an app without a window (sb-bed.sh says why); its 「退出」 asks the bed's stub, and the unit it
# then starts is asked of the bed's bus, where StartUnit must fail (checked: a4).
# Steps and shots (OUT/*.png):
#   b0-bar      four icons: Claude, 文件, 提醒, 无激活; not 输入法 (Category SystemServices) nor 被动 (Passive)
#   b1-claude   Claude's menu as the app has it, nothing of ours (显示应用 is its open, 退出 its quit); 显示应用 =
#               Event 11, the menu closes. Again, its own 退出 (Event 17): b1b-dim, its icon dimmed; 20 s later
#               "still there 20 s after 退出" (the fake never quits), checked at the end
#   b2-folder   文件 (ItemIsMenu): the tap never Activates; its rows and our 退出 (it has none); the plan says gone (no
#               process: nothing on the bed is in an app unit), so 退出 only closes
#   b3-alert    提醒: our 打开, its 知道了, our 退出; a tap on its own icon closes, a tap on 无激活's swaps (no close)
#   b4-noact    无激活: our 打开 (打开设置 is not an open entry), its 打开设置 and 退出; our 打开 = Activate, refused:
#               nothing else (no desktop id to start); then a tap outside: closed (b5-closed)
#   a1          a fake unit of a desktop app, the app's window up: no icon after 12 s. The real app, started in the bed
#               (as rundot.sh does): a ts-app.py window is "python3" to the task model whatever its app id (11-10)
#   a2-bar      its window closed (the app quits, the unit's process keeps running): the icon 10 s later, not before
#   a3-warn     its menu: name, 打开, 退出; the stub asked --plan menu-PID first; it says a game runs: 退出 turns
#               into the warning, nothing started
#   a4-after    the stub says ok: 退出 starts y700-appquit@menu-PID....service on the bed's bus: StartUnit fails
#   a5-gone     the unit goes: the icon leaves
# A failed check prints SBBED_EXPECT_FAIL; "sbtray.sh: ..." lines in the log are notes.
FK=$T/bin/fake-sni.py
note() { echo "sbtray.sh: $*" >> "$LOG"; }
bad() { echo "SBBED_EXPECT_FAIL: sbtray.sh: $*"; FAIL=1; }
if [ ! -f "$FK" ]; then bad "no $FK (sb-bed.sh copies fake-sni.py from its own directory)"; return 0; fi
# TEXT in the shellbar's / the bed's log since the mark, waiting up to SECS
sbwait() { n=0; while ! since "$SBLOG" $SBMARK "$1"; do n=$((n + 1)); [ $n -gt $(($2 * 5)) ] && return 1; sleep 0.2; done; }
lwait() { n=0; while ! since "$LOG" $MARK "$1"; do n=$((n + 1)); [ $n -gt $(($2 * 5)) ] && return 1; sleep 0.2; done; }
sbcnt() { tail -n +$((SBMARK + 1)) "$SBLOG" | grep -cF -- "$1"; }
# the key the shellbar's tray host gave the item labelled $1
keyof() { grep -F "tray: + " "$SBLOG" | sed -n "s/^.*tray: + \([^ ]*\) $1\$/\1/p" | tail -n 1; }
# the last "statusbar tray:" line's entries, one a line (KEY@X); slotx KEY: that icon's centre
slots() { grep -F "statusbar tray: " "$SBLOG" | tail -n 1 | sed 's/^.*statusbar tray: *//' | tr ' ' '\n' | grep -v '^$'; }
slotx() { slots | awk -v k="$1" '{ split($0, a, "@"); if (a[1] == k) print a[2] }'; }
# box KEY: BX BY BW BH SIG of the menu's last "traymenu: KEY box" line
box() {
    set -- $(grep -F "traymenu: $1 box " "$SBLOG" | tail -n 1 | sed 's/^.* box //; s/ rows / /')
    BX=${1:-0}; BY=${2:-0}; BW=${3:-0}; BH=${4:-0}; SIG=${5:-}
}
# rowy N: the centre of row N (from 0) of SIG; a tap at x BX + 60
rowy() {
    echo "$SIG" | awk -F, -v n="$1" -v y="$BY" '{ y += 6
        for (i = 1; i <= NF; i++) { h = $i == "sep" ? 4 : ($i == "open" || $i == "quit" || $i == "entry" || $i == "warn") ? 48 : 36
            if (i - 1 == n) { print int(y + h / 2); exit } y += h } }'
}
# a tap while a menu is up: the holding finger on its title row
mtap() { h=$HOLD_AT; HOLD_AT="$((BX + BW / 2)) $((BY + 24))"; tap "$1" "$2"; HOLD_AT=$h; }
# pop KEY STEP: tap its icon, wait for the menu to settle, read its box
pop() {
    x=$(slotx "$1")
    [ -n "$x" ] || { bad "$2: no icon for $1 in the last 'statusbar tray:' line"; return 1; }
    tap "$x" 14
    sbwait "traymenu: $1 box " 3 || { bad "$2: the menu of $1 did not open"; return 1; }
    box "$1"
}

# ---- b0: the items
mark b0
python3 "$FK" >> "$LOG" 2>&1 &
lwait "FAKESNI READY" 12 || bad "b0: the fake's six items not in within 12 s"
sbwait "background: + " 5
sleep 1.5
KC=$(keyof Claude); KF=$(keyof 输入法); KD=$(keyof 文件); KA=$(keyof 提醒); KN=$(keyof 无激活)
note "keys: claude $KC fcitx $KF folder $KD alert $KA noact $KN"
[ -n "$KC" ] && [ -n "$KF" ] && [ -n "$KD" ] && [ -n "$KA" ] && [ -n "$KN" ] || bad "b0: the tray host did not list all five shown items"
[ "$(sbcnt 'background: + ')" = 4 ] || bad "b0: $(sbcnt 'background: + ') background items, not 4"
[ -n "$KF" ] && sbreject "background: + $KF"
[ "$(slots | wc -l)" = 4 ] || bad "b0: the status bar lays out $(slots | wc -l) icons, not 4"
for k in "$KC" "$KD" "$KA" "$KN"; do [ -n "$(slotx "$k")" ] || bad "b0: $k has no icon"; done
note "slots: $(slots | sed 's/^.*@//' | tr '\n' ' ')"
shot b0-bar

# ---- b1: Claude, its own menu
mark b1
if pop "$KC" b1; then
    [ "$SIG" = "head,entry,entry,sep,entry,entry,sep,entry" ] || bad "b1: Claude's rows are $SIG"
    shot b1-claude
    mtap $((BX + 60)) "$(rowy 1)"          # 显示应用
    lwait "SNI claude Event 11 clicked" 3 || bad "b1: 显示应用 did not reach the app (Event 11)"
    sbwait "traymenu: close" 2 || bad "b1: the menu stayed after 显示应用"
fi
mark b1b
if pop "$KC" b1b; then
    mtap $((BX + 60)) "$(rowy 7)"          # its own 退出
    lwait "SNI claude Event 17 clicked" 3 || bad "b1b: its 退出 did not reach the app (Event 17)"
    sbwait "traymenu: close" 2 || bad "b1b: the menu stayed after 退出"
    sleep 0.5
    shot b1b-dim
fi

# ---- b2: 文件, ItemIsMenu
mark b2
if pop "$KD" b2; then
    [ "$SIG" = "head,entry,entry,sep,quit" ] || bad "b2: 文件's rows are $SIG"
    since "$LOG" $MARK "SNI folder Activate" && bad "b2: the tap Activated an ItemIsMenu item"
    sbexpect "background: plan $KD: gone (no process)"
    shot b2-folder
    mtap $((BX + 60)) "$(rowy 4)"          # our 退出
    sbwait "traymenu: close" 2 || bad "b2: 退出 with nothing to quit did not close the menu"
    sbreject "background: quit "
fi

# ---- b3, b4: 提醒, then a swap to 无激活
mark b3
if pop "$KA" b3; then
    [ "$SIG" = "head,open,sep,entry,sep,quit" ] || bad "b3: 提醒's rows are $SIG"
    shot b3-alert
    mtap "$(slotx "$KA")" 14               # its own icon: closed
    sbwait "traymenu: close" 2 || bad "b3: a tap on its own icon did not close the menu"
fi
mark b3b
if pop "$KA" b3b; then
    mark b4
    mtap "$(slotx "$KN")" 14               # another icon: swapped
    sbwait "traymenu: $KN box " 3 || bad "b4: a tap on 无激活's icon did not swap the menu"
    sbreject "traymenu: close"
    box "$KN"
    [ "$SIG" = "head,open,sep,entry,sep,entry" ] || bad "b4: 无激活's rows are $SIG"
    shot b4-noact
    mark b4b
    mtap $((BX + 60)) "$(rowy 1)"          # our 打开: Activate (refused)
    lwait "SNI noact Activate" 3 || bad "b4b: 打开 did not Activate"
    sbwait "tray: activate $KN -> error" 3 || bad "b4b: the refused Activate not seen"
    sbwait "traymenu: close" 2 || bad "b4b: the menu stayed after 打开"
    sleep 0.3
    sbreject "launch "
fi
mark b5
if pop "$KA" b5; then
    mtap 800 700                           # outside
    sbwait "traymenu: close" 2 || bad "b5: a tap outside did not close the menu"
    since "$LOG" $MARK "SNI alert Activate" && bad "b5: the tap outside reached the app"
    sleep 0.4
    shot b5-closed
fi

# ---- a: an app without a window (a fake unit; the desktop file must be a real, shown one: Apps reads only the
# system's and the owner's directories)
DID=
for d in org.kde.dolphin org.kde.kate org.kde.gwenview org.kde.okular; do
    f=/usr/share/applications/$d.desktop
    [ -f "$f" ] && ! grep -qE '^(NoDisplay|Hidden)=true' "$f" && { DID=$d; break; }
done
if [ -z "$DID" ]; then
    bad "a: none of the desktop files the app steps use is installed"
else
    note "app steps with $DID"
    U1=$T/appslice/app-$DID-4242.scope
    mark a1
    sleep 300 & SP=$!
    "${DID#org.kde.}" >> "$LOG" 2>&1 & AP=$!
    n=0
    while :; do
        eval_js "print('sbtray up ' + workspace.stackingOrder.filter(w => w.resourceClass == '$DID' && w.normalWindow).length)"
        since "$LOG" $MARK "sbtray up 1" && break
        n=$((n + 1)); [ $n -gt 50 ] && { bad "a1: $DID's window did not come up in 10 s"; break; }
        sleep 0.2
    done
    mkdir "$U1" && echo "$SP" > "$U1/cgroup.procs"
    sleep 12
    sbreject "background: + app:$DID"

    mark a2
    eval_js 'for (const w of workspace.stackingOrder) if (w.resourceClass == "'"$DID"'") w.closeWindow();'
    t0=$(date +%s)
    sleep 8
    sbreject "background: + app:$DID"     # not before its 10 s
    sbwait "background: + app:$DID" 6 || bad "a2: no icon 10 s after its window closed"
    note "a2: the icon after $(( $(date +%s) - t0 )) s"
    sleep 0.6
    shot a2-bar

    mark a3
    echo "y700-appquit: $SP: a game runs in app-$DID-4242.scope, nothing to do" > "$T/run/appquit-answer"
    if pop "app:$DID" a3; then
        [ "$SIG" = "head,open,sep,quit" ] || bad "a3: the app's rows are $SIG"
        sbwait "background: plan app:$DID: game" 3 || bad "a3: no plan"
        grep -q "^--plan menu-${SP}\(_\| \|$\)" "$T/run/appquit-calls" || bad "a3: the stub was not asked --plan menu-$SP"
        mtap $((BX + 60)) "$(rowy 3)"      # 退出
        sbwait "traymenu: rows head,open,sep,warn" 2 || bad "a3: 退出 did not turn into the warning"
        sbreject "background: quit "
        sleep 0.3
        shot a3-warn
        mtap 800 700
        sbwait "traymenu: close" 2 || bad "a3: a tap outside did not close the menu"
    fi

    mark a4
    echo "y700-appquit: $SP: stop app-$DID-4242.scope" > "$T/run/appquit-answer"
    if pop "app:$DID" a4; then
        sbwait "background: plan app:$DID: ok" 3 || bad "a4: no plan"
        mtap $((BX + 60)) "$(rowy 3)"      # 退出
        sbwait "background: quit app:$DID: y700-appquit@menu-$SP" 2 || bad "a4: 退出 did not start y700-appquit"
        sbwait "StartUnit failed" 6 || bad "a4: StartUnit did not fail on the bed's bus"
        sbwait "traymenu: close" 2 || bad "a4: the menu stayed after 退出"
        sleep 0.4
        shot a4-after
    fi

    mark a5
    rm -rf "$U1"; kill "$SP" "$AP" 2>/dev/null
    sbwait "background: - app:$DID" 3 || bad "a5: the icon stayed after its unit went"
    sleep 0.8
    [ -z "$(slotx "app:$DID")" ] || bad "a5: still laid out"
    shot a5-gone
fi

grep -qF "background: $KC still there 20 s after 退出" "$SBLOG" || bad "b1b: no 'still there 20 s after 退出' for Claude"
true
