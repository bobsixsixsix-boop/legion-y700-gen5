// Y700: a touch swipe in from the left or the right screen edge = the back key (owner 10-21: 「左右两边向内
// 滑动应该是返回键」). The control centre sends the key (KWin's fake_input) and picks it per app: Alt+Left in
// browsers / file managers, Esc elsewhere (y700-control-center src/backend.cpp backKeys). Before 10-21 the
// right edge toggled the control centre; that is now pulled down from the top edge's right half by the
// control centre itself (a KWin touch edge cannot say where along the edge the finger was).
// ElectricRight = 2, ElectricLeft = 6 (KWin ElectricBorder enum). Mouse-push on the edges is left alone.
//
// Off while the on-screen keyboard or the control centre is mapped, as the bottom edge (linux/gesture
// kwin-script): KWin's edge strip (8 logical px) eats every touch that starts in it, so the keyboard's
// outermost keys and the open sheet's right edge would lose taps.
//
// The desktop mode (linux/desktopmode: a real mouse = the standard KDE desktop) has no back gesture; there the right
// edge opens the control centre and the left edge does nothing (owner 11-26: 「在桌面模式下，控制面板应该可以右侧侧滑
// 呼出才对」: the desktop mode stops the shellbar and with it the top edge's pull-down strip, so a finger had no way
// to the control centre). kwinrc [Script-y700-edge] Desktop=true says so when this loads; the shortcuts
// y700-edge-desktop / y700-edge-tablet (no keys, y700-desktopmode invokes them) switch the loaded script, as
// y700-stage's Active and y700-stage-on / -off. showSide("right"): the control centre (the left side is the
// notifications), opened the way show() opens it (no finger to follow: a KWin touch edge only says "swiped").
const RIGHT = 2, LEFT = 6;
const BLOCKERS = ["y700-osk", "y700-control-center"];   // layer-shell surfaces: resourceClass = executable
const GUARDED_RX = /^(steam_app_|gamescope|moonlight|com\.moonlight_stream|dev\.f-io\.livi|livi$|retroarch|ppsspp|yuzu|ryujinx|dolphin-emu|cemu|rpcs3)/i;
let desktop = String(readConfig("Desktop", false)) === "true";   // kwinrc gives strings
let armed = [];      // the edges registered now
let armedFor = "";   // and for which mode ("" while none)
let guardBackAt = 0;
let guardBackCls = "";

function isBlocker(w) {
    return w.inputMethod || BLOCKERS.indexOf(w.resourceClass) >= 0;
}

function blocked(added, removed) {
    if (added && isBlocker(added)) {
        return true;
    }
    return workspace.windowList().some(function (w) { return w !== removed && isBlocker(w) && !w.deleted; });
}

function back() {
    let w = workspace.activeWindow;
    const cls = w ? String(w.resourceClass) : "";
    const full = !!(w && w.fullScreen);
    if (full && GUARDED_RX.test(cls)) {
        const now = Date.now();
        if (guardBackCls !== cls || now - guardBackAt > 2000) {
            guardBackCls = cls;
            guardBackAt = now;
            callDBus("fyi.y700.ControlCenter", "/ControlCenter", "fyi.y700.ControlCenter", "haptic");
            return;
        }
        guardBackAt = 0;
    }
    callDBus("fyi.y700.ControlCenter", "/ControlCenter", "fyi.y700.ControlCenter", "back", cls, full);
}

function openCentre() {
    callDBus("fyi.y700.ControlCenter", "/ControlCenter", "fyi.y700.ControlCenter", "showSide", "right");
}

function update(added, removed) {
    const want = blocked(added, removed) ? [] : desktop ? [RIGHT] : [RIGHT, LEFT];
    const mode = want.length ? (desktop ? "desktop" : "tablet") : "";
    if (mode === armedFor) {
        return;
    }
    armed.forEach(function (e) { unregisterTouchScreenEdge(e); });
    want.forEach(function (e) { registerTouchScreenEdge(e, desktop ? openCentre : back); });
    const was = armedFor;
    armed = want;
    armedFor = mode;
    if (mode === "desktop" || was === "desktop") {
        print("y700-edge: right edge (control centre) " + (mode === "desktop" ? "on" : "off"));
    }
    if (mode === "tablet" || was === "tablet") {
        print("y700-edge: side edges (back) " + (mode === "tablet" ? "on" : "off"));
    }
}

function setMode(d) {
    if (d === desktop) {
        return;
    }
    desktop = d;
    print("y700-edge: " + (d ? "desktop mode (right edge = control centre)" : "tablet mode (side edges = back)"));
    update(null, null);
}
registerShortcut("y700-edge-desktop", "Y700: side edges for the desktop mode (right edge = control centre)", "",
                 function () { setMode(true); });
registerShortcut("y700-edge-tablet", "Y700: side edges for the tablet UI (both = back)", "",
                 function () { setMode(false); });

// The control centre's 「显示桌面」 (11-01): org.kde.kglobalaccel /component/kwin invokeShortcut "y700-show-desktop".
// Every window minimized, the active one last (as the task cards' minimizeAll: the focus does not pass through the
// others), so y700-shellbar, which goes by minimized, shows its desktop: dock up, see-through status bar. One way: an
// app comes back from the dock or the cards. Not KWin's Show Desktop (it hides without minimizing: the shellbar stayed
// in app mode, and the hidden windows go on painting) nor KWin's minimizeall script (its second press restores by
// flags that go stale, and then activates a window it never put away). Review 11-01. No default key, not tied to `armed`.
function showDesktop() {
    const act = workspace.activeWindow;
    const away = workspace.windowList().filter(function (w) { return w.minimizable && !w.minimized && !w.deleted; });
    away.sort(function (a, b) { return (a === act) - (b === act); });   // the active one last
    away.forEach(function (w) { w.minimized = true; });
    print("y700-edge: show desktop, " + away.length + " minimized");
}
registerShortcut("y700-show-desktop", "Y700: minimize every window (show the desktop)", "", showDesktop);

workspace.windowAdded.connect(function (w) { if (isBlocker(w)) update(w, null); });
workspace.windowRemoved.connect(function (w) { if (isBlocker(w)) update(null, w); });
print("y700-edge: loaded, " + (desktop ? "desktop" : "tablet") + " mode");
update(null, null);
