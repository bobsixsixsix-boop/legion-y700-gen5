// A status bar icon's menu (11-15, the design the owner approved: 「按你的倾向来，照这个改」): a tap on a background
// app's icon (StatusBar.qml, src/background.h) opens it under the icon, as macOS does; a tap on the same icon or
// anywhere else closes it and does nothing else, a tap on another icon swaps it at once.
//   tray item  its name, then the app's own menu (com.canonical.dbusmenu through the control centre's tray host,
//              src/tray.cpp there; a submenu opens in place, its title row goes back up). 「打开」 on top when the
//              menu has no open entry of its own (Activate), 「退出」 at the end when it has no quit entry
//   app        「<名字> · 没有窗口，在后台跑」, 「打开」 (the dock's open: the app shows its window), 「退出」
// Our 「退出」 is y700-appquit's (bgApps.quit, the task switcher's rules): asked first what it would do
// (bgApps.plan, when the menu opens), so a Steam with a game running says so in the row instead of quitting.
// The box is the stage manager's menu (linux/stage Stage.qml, vivo's workbench menu): radius 18, #282828, the
// shadow 22 / 6 / .39, 48 px rows; its left edge 22 px left of the icon's centre (kept 12 px in from the screen's
// edges), grown from the icon: 0.3 -> 1.02 -> 1 in 400 ms, out to 0.3 in 200 ms.
// The window is the whole screen on the Overlay layer (src/main.cpp) while the menu is up, so it is over a
// fullscreen app and takes every touch; mapped only then.
import QtQuick
import QtQuick.Shapes
import QtQuick.Window
import org.kde.kirigami as Kirigami

Window {
    id: win
    required property var shellRoot
    visible: shellRoot.ready && (key !== "" || outAnim.running)
    // Four-edge anchored layer-shell surface: let KWin's configure set width/height (Screen.width lags rotation).
    color: "transparent"
    flags: Qt.FramelessWindowHint
    title: "y700-traymenu"

    readonly property real k: Kirigami.Units.longDuration / 200
    property string key: ""          // the open menu's item, "" = none
    property real cx: 0              // its icon's centre (screen x), where the box grows from
    property string verdict: ""      // bgApps.plan's answer for it: "" while asked | ok | game | keep | gone
    property bool quitAsked: false   // our 退出 tapped before the answer came
    property string warn: ""         // what our 退出 said instead of quitting
    property string activated: ""    // the item an 打开 activated last (a refused Activate opens the app instead)
    readonly property var item: {
        for (const it of bgApps.items) if (it.key === key) return it;
        return ({});
    }
    readonly property bool sniMenu: item.kind === "sni" && item.hasMenu === true
    readonly property var reQuit: /退出|quit|exit/i
    // the app's own open entry: 「显示应用」 (Claude), 「打开 Telegram」, "Show window" - not 「打开设置」
    function isOpen(text) {
        const t = text.trim();
        if (!/^(打开|显示|open|show|restore)/i.test(t)) return false;
        return /^(打开|显示|open|show|restore)\s*(应用|窗口|主窗口|主界面|app|window|main window)?$/i.test(t)
            || (item.label || "") !== "" && t.toLowerCase().indexOf(item.label.toLowerCase()) >= 0;
    }
    function sig() { return rows.map(r => r.t === "row" ? r.act : r.t).join(",") }

    function toggle(k) {
        if (k === key) { close(); return; }
        const it = bgApps.items.find(i => i.key === k);
        if (!it || it.quitting) return;                    // being quit: the tap does nothing (the icon is dimmed)
        // another one open: gone at once, the new one grows (no out and in one after the other). The in first: the
        // rows the next lines pass through are not logged as settled ones
        outAnim.stop();
        inAnim.restart();
        shell.log("traymenu: open " + k);
        key = k;
        cx = shellRoot.statusWin.slotCentre(k);
        verdict = ""; quitAsked = false; warn = "";
        if (it.kind === "sni" && it.hasMenu) tray.openMenu(k); else tray.closeMenu();
        bgApps.plan(k);
    }
    function close() {
        if (key === "") return;
        shellRoot.statusWin.pressedKey = "";
        tray.closeMenu();
        shell.log("traymenu: close");
        key = "";
        inAnim.stop();
        outAnim.restart();
    }
    function openApp() {
        const it = item;
        close();
        if (it.kind === "app") { shellRoot.open(it.app, shellRoot.statusWin); return; }
        activated = it.key;
        tray.activate(it.key, Math.round(cx), 14);
    }
    function quitApp() {
        if (verdict === "") { quitAsked = true; return; }  // asked as the menu opened; a few hundred ms at most
        const name = item.label || "这个应用";
        if (verdict === "game") { warn = name + " 里有游戏在跑，先退出游戏"; return; }
        if (verdict === "keep") { warn = "「" + name + "」随系统启动，这里不退出"; return; }
        const k = key;
        close();
        if (verdict === "ok") bgApps.quit(k);
    }
    function entry(r) {
        if (r.sub) { tray.menuEnter(r.id); return; }
        const k = key;
        tray.menuClick(r.id);
        if (reQuit.test(r.text)) bgApps.markQuitting(k);   // the app's own quit: dimmed until it is gone
        close();
    }

    Connections {
        target: bgApps
        function onPlanned(k, v) {
            if (k !== win.key) return;
            win.verdict = v;
            if (win.quitAsked) { win.quitAsked = false; win.quitApp(); }
        }
        function onKeysChanged() { if (win.key !== "" && bgApps.keys.indexOf(win.key) < 0) win.close() }   // it went
    }
    Connections {
        target: tray
        // the item went while its menu was being read or shown
        function onMenuChanged() { if (win.sniMenu && tray.menuKey === "") win.close() }
        // an 打开 the app refused or did not answer in 1 s: start it the dock's way (its window comes up)
        function onActivateDone(k, ok, hasMenu, reason) {
            if (k !== win.activated) return;
            win.activated = "";
            const it = bgApps.items.find(i => i.key === k);
            if (!ok && reason !== "gone" && it && it.app) win.shellRoot.open(it.app, win.shellRoot.statusWin);
        }
        // an item that is only a menu: Activate asks for it
        function onWantMenu(k) { if (bgApps.keys.indexOf(k) >= 0) { win.activated = ""; win.toggle(k) } }
        function onMenuStateChanged() { if (!tray.menuLoading) win.loadSlow = false }
    }
    Connections {
        target: shell
        function onCcOpenChanged() { if (shell.ccOpen) win.close() }
    }

    // 「正在读取…」 only once a read has taken 200 ms (the control centre's rule): they take a few. A flag of its own,
    // not slow.running: that binding and the rows' one both follow menuLoading, in no set order
    property bool loadSlow: false
    Timer { id: slow; interval: 200; running: tray.menuLoading; onTriggered: win.loadSlow = true }

    // the rows: {t: head | back | note | sep | row | warn, text, act: open | quit | entry, id, on, sub, enabled}
    readonly property var rows: {
        if (key === "") return [];
        const name = item.label || "这个应用";
        const r = [];
        const depth = sniMenu ? tray.menuDepth : 0;
        if (depth > 0) r.push({ t: "back", text: tray.menuTitle });
        else r.push({ t: "head", text: item.kind === "app" ? name + " · 没有窗口，在后台跑" : name });
        const own = [];
        if (sniMenu && tray.menuKey === key) {
            for (const m of tray.menu) {
                if (m.separator) own.push({ t: "sep" });
                else own.push({ t: "row", act: "entry", id: m.id, text: m.label, enabled: m.enabled,
                                on: m.toggle !== "" && m.checked, sub: m.submenu });
            }
        }
        if (sniMenu && own.length === 0 && tray.menuLoading) {
            // its first 200 ms: the name only (a read takes a few ms; no 打开 / 退出 that its own entries replace)
            if (!loadSlow) return r;
            r.push({ t: "note", text: "正在读取…" });
            if (depth > 0) return r;
        }
        if (depth > 0) return r.concat(own.length ? own : [{ t: "note", text: "这里是空的" }]);
        if (sniMenu && own.length === 0 && tray.menuFailed) r.push({ t: "note", text: "菜单没有响应" });
        const rows0 = own.filter(o => o.t === "row");
        if (item.itemIsMenu !== true && !rows0.some(o => isOpen(o.text)))
            r.push({ t: "row", act: "open", text: "打开 " + name, enabled: true });
        if (own.length) {
            if (r[r.length - 1].act === "open") r.push({ t: "sep" });
            for (const o of own) r.push(o);
        }
        if (!rows0.some(o => reQuit.test(o.text))) {
            if (r[r.length - 1].t !== "sep") r.push({ t: "sep" });
            r.push(warn !== "" ? { t: "warn", text: warn } : { t: "row", act: "quit", text: "退出 " + name, enabled: true });
        }
        if (r[r.length - 1].t === "sep") r.pop();
        return r;
    }
    property var shownRows: []
    function rowH(t) { return t === "sep" ? 4 : t === "row" || t === "warn" ? 48 : 36 }
    // for the sb-bed (tests/sbtray.sh taps rows from this) and the journal: the rows as they settle
    onRowsChanged: {
        if (key !== "") {
            shownRows = rows;
            if (!inAnim.running) shell.log("traymenu: rows " + sig());
        }
    }

    // a tap outside the menu: on another icon swaps, anywhere else closes, nothing reaches what is under it (a long
    // press too). The status bar is under this window while the menu is up: its pressed pill is lit from here.
    // Pointer handlers, not MouseAreas: every finger is its own (a MouseArea follows the first one only, and a
    // finger resting on the screen took the tap away from a row)
    TapHandler {
        id: outTap
        onPressedChanged: {
            const p = outTap.point.position;
            win.shellRoot.statusWin.pressedKey = outTap.pressed && p.y < 28 ? win.shellRoot.statusWin.slotAt(p.x) : "";
        }
        onLongPressed: win.close()
        onTapped: (ep) => {
            const p = ep.position;
            const k = p.y < 28 ? win.shellRoot.statusWin.slotAt(p.x) : "";
            if (k !== "" && k !== win.key) win.toggle(k); else win.close();
        }
    }

    Kirigami.ShadowedRectangle {
        id: box
        // as wide as its longest row (macOS sizes a menu to its items), 180 at least: 「Steam · 没有窗口，在后台跑」
        // is 167 px of 13 px text, more than the mockup's 140 between its 20 px sides
        width: Math.min(320, Math.max(180, Math.ceil(col.widest) + 40))
        height: Math.min(col.height + 12, Math.max(48, win.height - box.y - 12))
        y: 34
        x: Math.max(12, Math.min(win.cx - 22, win.width - 12 - width))
        radius: 18
        color: "#282828"
        shadow.size: 22
        shadow.yOffset: 6
        shadow.color: Qt.rgba(0, 0, 0, 0.39)
        property real s: 0.94
        opacity: 0
        visible: opacity > 0.005
        transform: Scale { origin.x: win.cx - box.x; origin.y: 0; xScale: box.s; yScale: box.s }
        TapHandler { gesturePolicy: TapHandler.WithinBounds }   // between the rows: the menu stays

        Flickable {
            anchors.fill: parent
            anchors.topMargin: 6
            anchors.bottomMargin: 6
            contentWidth: width
            contentHeight: col.height
            clip: true
            interactive: contentHeight > height
            boundsBehavior: Flickable.StopAtBounds

            Column {
                id: col
                width: parent.width
                property real widest: 0
                function measure() {
                    let w = 0;
                    for (let i = 0; i < rep.count; i++) { const o = rep.itemAt(i); if (o) w = Math.max(w, o.need); }
                    widest = w;
                }
                Repeater {
                    id: rep
                    model: win.shownRows
                onItemAdded: Qt.callLater(col.measure)
                onItemRemoved: Qt.callLater(col.measure)
                Item {
                    id: row
                    required property var modelData
                    readonly property string t: modelData.t
                    readonly property bool mark: t === "row" && !!(modelData.on || modelData.sub)
                    // a submenu being read (the level stays until it is): dimmed, no second tap
                    readonly property bool pending: t === "row" && modelData.act === "entry" && tray.menuPending === modelData.id
                    readonly property bool live: t === "back" || (t === "row" && modelData.enabled && !pending)
                    // the text's own width, plus the mark's column (16 + 8)
                    readonly property real need: t === "sep" ? 0 : label.implicitWidth + (mark ? 24 : 0) + (t === "back" ? 16 : 0)
                    width: col.width
                    height: win.rowH(t)
                    scale: rowTap.pressed && row.live ? 0.98 : 1
                    Behavior on scale { NumberAnimation { duration: 120 * win.k; easing.type: Easing.OutCubic } }
                    Rectangle { visible: row.t === "sep"; anchors.fill: parent; color: Qt.rgba(1, 1, 1, 0.05) }
                    Rectangle {
                        opacity: rowTap.pressed && row.live ? 1 : 0
                        visible: opacity > 0.005
                        Behavior on opacity { NumberAnimation { duration: 110 * win.k; easing.type: Easing.OutCubic } }
                        x: 6; width: parent.width - 12; height: parent.height; radius: 12
                        color: Qt.rgba(1, 1, 1, 0.15)
                    }
                    // back up a level: a chevron left of the submenu's title
                    Shape {
                        visible: row.t === "back"
                        x: 14; y: (parent.height - 16) / 2; width: 16; height: 16
                        preferredRendererType: Shape.CurveRenderer
                        ShapePath {
                            strokeColor: "#9a9a9a"; strokeWidth: 1.8; fillColor: "transparent"
                            capStyle: ShapePath.RoundCap; joinStyle: ShapePath.RoundJoin
                            PathSvg { path: "M10 3.5L5.5 8L10 12.5" }
                        }
                    }
                    Text {
                        id: label
                        visible: row.t !== "sep"
                        x: row.t === "back" ? 36 : 20
                        width: parent.width - x - 20 - (row.mark ? 24 : 0)
                        height: parent.height
                        verticalAlignment: Text.AlignVCenter
                        elide: Text.ElideRight
                        text: row.modelData.text || ""
                        color: row.t === "warn" ? "#f2c94c" : row.t === "row" ? Qt.rgba(1, 1, 1, 0.9) : "#9a9a9a"
                        opacity: row.t === "row" && (!row.modelData.enabled || row.pending || (row.modelData.act === "quit" && win.quitAsked)) ? 0.45 : 1
                        font.pixelSize: row.t === "row" ? 15 : 13
                    }
                    // a checked entry's tick, a submenu's chevron: 16 px at 20 from the right
                    Shape {
                        visible: row.mark
                        x: parent.width - 20 - 16; y: 16; width: 16; height: 16
                        preferredRendererType: Shape.CurveRenderer
                        ShapePath {
                            strokeColor: row.modelData.sub ? Qt.rgba(1, 1, 1, 0.5) : Qt.rgba(1, 1, 1, 0.9)
                            strokeWidth: 1.8; fillColor: "transparent"
                            capStyle: ShapePath.RoundCap; joinStyle: ShapePath.RoundJoin
                            PathSvg { path: row.modelData.sub ? "M6 3.5L10.5 8L6 12.5" : "M3 8.5l3.2 3.2L13 4.8" }
                        }
                    }
                    TapHandler {
                        id: rowTap
                        enabled: row.live
                        gesturePolicy: TapHandler.ReleaseWithinBounds
                        onTapped: {
                            shell.haptic();
                            if (row.t === "back") { tray.menuBack(); return; }
                            const a = row.modelData.act;
                            if (a === "open") win.openApp();
                            else if (a === "quit") win.quitApp();
                            else win.entry(row.modelData);
                        }
                    }
                    }
                }
            }
        }
    }

    SequentialAnimation {
        id: inAnim
        onFinished: shell.log("traymenu: " + win.key + " box " + Math.round(box.x) + " " + Math.round(box.y) + " " + box.width
                              + " " + box.height + " rows " + win.sig())
        PropertyAction { target: box; property: "s"; value: 0.94 }
        PropertyAction { target: box; property: "opacity"; value: 0 }
        ParallelAnimation {
            NumberAnimation {
                target: box; property: "s"; to: 1; duration: 180 * win.k
                easing.type: Easing.BezierSpline; easing.bezierCurve: [0.23, 1, 0.32, 1, 1, 1]
            }
            NumberAnimation {
                target: box; property: "opacity"; to: 1; duration: 150 * win.k
                easing.type: Easing.OutCubic
            }
        }
    }
    ParallelAnimation {
        id: outAnim
        onFinished: if (win.key === "") win.shownRows = []
        NumberAnimation {
            target: box; property: "s"; to: 0.94; duration: 140 * win.k
            easing.type: Easing.BezierSpline; easing.bezierCurve: [0.23, 1, 0.32, 1, 1, 1]
        }
        NumberAnimation {
            target: box; property: "opacity"; to: 0; duration: 140 * win.k
            easing.type: Easing.OutCubic
        }
    }
}
