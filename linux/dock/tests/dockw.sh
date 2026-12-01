# sb-bed scenario (11-14): after each turn of the screen, are the shellbar's anchored windows (dock, status bar, pull
# strip) as wide as the new screen? wuji's 7ecbad5 took the Screen.width bindings off them: on wuji the binding lagged
# a turn and left the dock at the old width, off centre, until the next turn. This compares KWin's own geometry of
# each window with the screen's.
#   SB_SIZE=842x527 SB_SCALE=1.9 sh ./sb-bed.sh dockw.sh /root/sb-dockw    (root; the installed shellbar)
#   SB_BAR=<prefix>/bin/y700-shellbar SB_SIZE=... SB_SCALE=... sh ./sb-bed.sh dockw.sh OUT    (another build; its QML
#   comes from <prefix>/share/y700-shellbar/qml)
# Take SB_SCALE: what holds at scale 1 says nothing about 1.9 (Gen5's) or 2 (wuji's).
# The turns go through kscreen-doctor, no SB_ANIM / SB_ROT: this looks at the width once a turn is over, not during
# the animation (for the width inside y700_rotate's animation add SB_ANIM=1 SB_ROT=...; not tried).
# DOCKW_TURNS="right normal ..." the turns (default 4 rounds of right/normal/left/inverted/normal, 20 turns);
# DOCKW_WAIT=S seconds after a turn before the dock is called up and measured (default 2.5).
# OUT/dockw.txt: one line per check ("start", then "t<n>-<rotation>"): the screen, then each window as x,y+WxH.
# Any window not as wide as the screen: SBBED_EXPECT_FAIL and the first bad lines.
# The windows: resourceClass y700-shellbar, not deleted, under 200 high (the dock, the status bar, the pull strip).
# Layer windows have no caption, so this cannot go by title. Another y700-shellbar window, or a taller one, needs
# the filter changed.
# Not seen here:
#   - QML drawn off centre inside a window of the right width: only KWin's geometry is read (a shot shows that);
#   - a lag that is over within DOCKW_WAIT: run again with a smaller one;
#   - a caption with a space would shift the awk fields (layer windows have none: "?").
# Only the first output (the bed has one).
# Gen5 11-14 at 842x527 scale 1.9: the installed build (gen5 284b762) and one with 7ecbad5 (ed5538d) both 21/21.
OUTN=$(kscreen-doctor -j 2>/dev/null | python3 -c 'import json, sys; print(json.load(sys.stdin)["outputs"][0]["name"])')
app Kate '#3d7bf7'
sleep 1
sbcall reveal
sleep 1
geo() {
    eval_js 'const g = workspace.screens[0].geometry; print("sbbed dockw " + "'"$1"'" + ": screen " + Math.round(g.width) + "x" + Math.round(g.height) + " | " + workspace.stackingOrder.filter(w => w.resourceClass == "y700-shellbar" && !w.deleted && w.height < 200).map(w => (w.caption || "?") + (w.dock ? "/dock" : "") + " " + Math.round(w.x) + "," + Math.round(w.y) + "+" + Math.round(w.width) + "x" + Math.round(w.height)).join(" | "))'
}
geo start
n=0
for r in ${DOCKW_TURNS:-right normal left inverted normal right normal left inverted normal right normal left inverted normal right normal left inverted normal}; do
    n=$((n + 1))
    kscreen-doctor "output.$OUTN.rotation.$r" >> "$LOG" 2>&1
    sleep ${DOCKW_WAIT:-2.5}
    sbcall reveal
    sleep 0.8
    geo "t$n-$r"
done
sleep 0.5
# every line: each window's width must be the screen's
grep -a 'sbbed dockw' "$LOG" | sed 's/.*sbbed dockw //' > "$OUT/dockw.txt"
bad=$(awk -F' [|] ' '{ split($1, a, "screen "); split(a[2], s, "x"); for (i = 2; i <= NF; i++) { split($i, f, " "); split(f[2], g, "[+x]"); if (g[2] != s[1]) { print $0; break } } }' "$OUT/dockw.txt")
if [ -n "$bad" ]; then echo "SBBED_EXPECT_FAIL: a shellbar window not as wide as the screen after a turn"; echo "$bad" | head -5; FAIL=1
else echo "dockw: $(wc -l < "$OUT/dockw.txt") checks, every window as wide as the screen"; fi
