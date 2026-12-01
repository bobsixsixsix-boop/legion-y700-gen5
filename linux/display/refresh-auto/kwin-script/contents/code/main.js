// Y700 (2026-10-16, v2): report the active window to y700-refresh-auto, which lowers the KWin mode to the video's rate
// only while the active window is a player showing a fullscreen video. Reports (resourceClass, covers, pid):
// covers = fullscreen, or the window takes >= 80 % of its output (a maximised player is fine, a half-screen one is not);
// pid lets the daemon match the window to the player's state file. Event-driven: activation, the active window's
// fullscreen / geometry changes; a report identical to the previous one is not sent again.
// Must stay ENABLED (metadata EnabledByDefault): the daemon reloads it with Scripting.start(), which unloads disabled
// scripts. If the daemon is not running the call fails silently (callDBus without a callback is asynchronous).
// 2026-11-21: also coveringWindow(resourceClass, pid): the topmost app window (normal, in the task bar) that covers its
// output and is not minimised or hidden, active or not ("" / 0 when none does). A player that redraws every refresh (wiliwili) is on
// screen when it is not the active window too - restored at login, or under a small window of another app - and the
// daemon caps it the same (logic.rs redrawing()). KWin 6.6 has no workspace-wide stacking signal: every window's own
// stackingOrderChanged, minimizedChanged, ... ask for a new look, and only a changed answer is sent.
var hooked = {};
var last = null;
var seen = {};
var lastCover = null;

function onCurrentDesktop(w) {
    if (w.onAllDesktops) return true;
    var d = w.desktops, cur = workspace.currentDesktop;
    if (!d || !d.length || !cur) return true;
    for (var i = 0; i < d.length; i++) {
        if (d[i] && d[i].id === cur.id) return true;
    }
    return false;
}

function isInternal(w) {
    if (!w || !w.output) return false;
    var name = String(w.output.name || "");
    return !name || /^DSI-/i.test(name);
}

function topCovering() {
    var st = workspace.stackingOrder;
    for (var i = st.length - 1; i >= 0; i--) {
        var w = st[i];
        // skipTaskbar: KWin's own internal windows sit above every app in the stacking order, "normal", on all
        // desktops, 97 % of the screen, unseen (no class, pid 0; 11-21 probe), and shell surfaces are like them
        if (!w || w.deleted || !w.normalWindow || w.skipTaskbar || w.minimized || w.hidden || !onCurrentDesktop(w)) continue;
        if (!isInternal(w)) continue;
        if (covers(w)) return w;
    }
    return null;
}

function reportCover() {
    var w = topCovering();
    var cls = w ? String(w.resourceClass || "") : "";
    var pid = w ? (w.pid | 0) : 0;
    var key = cls + "|" + pid;
    if (key === lastCover) return;
    lastCover = key;
    callDBus("fyi.y700.RefreshAuto", "/RefreshAuto", "fyi.y700.RefreshAuto", "coveringWindow", cls, pid);
}

function watch(w) {
    if (!w || seen[w.internalId]) return;
    seen[w.internalId] = true;
    [w.stackingOrderChanged, w.minimizedChanged, w.hiddenChanged, w.frameGeometryChanged, w.fullScreenChanged,
     w.desktopsChanged, w.outputChanged].forEach(function (s) { if (s) s.connect(reportCover); });
    w.closed.connect(function () { delete seen[w.internalId]; reportCover(); });
}

function covers(w) {
    if (!w || !isInternal(w)) return false;
    if (w.fullScreen) return true;
    var o = w.output ? w.output.geometry : null;
    if (!o || o.width <= 0 || o.height <= 0) return false;
    return w.width * w.height >= 0.8 * o.width * o.height;
}

function report(w) {
    var cls = w ? String(w.resourceClass || "") : "";
    var c = covers(w);
    var pid = w ? (w.pid | 0) : 0;
    var key = cls + "|" + c + "|" + pid;
    if (key === last) return;
    last = key;
    callDBus("fyi.y700.RefreshAuto", "/RefreshAuto", "fyi.y700.RefreshAuto", "activeWindow", cls, c, pid);
}

function track(w) {
    if (!w || hooked[w.internalId]) return;
    hooked[w.internalId] = true;
    var again = function () { if (workspace.activeWindow === w) report(w); };
    w.fullScreenChanged.connect(again);
    w.frameGeometryChanged.connect(again);
    w.closed.connect(function () { delete hooked[w.internalId]; });
}

workspace.windowActivated.connect(function (w) {
    track(w);
    report(w);
});
workspace.windowAdded.connect(function (w) { watch(w); reportCover(); });
workspace.windowRemoved.connect(reportCover);
workspace.currentDesktopChanged.connect(reportCover);

track(workspace.activeWindow);
last = null;                      // a (re)load always reports once, even if the window did not change
report(workspace.activeWindow);
var all = workspace.stackingOrder;   // a list from C++: indexed, not sure to have Array's methods
for (var i = 0; i < all.length; i++) watch(all[i]);
reportCover();
