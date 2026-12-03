// All apps, from the dock's first button: the whole screen blurred, apps in a scrolling grid sorted by their
// Chinese name. Tap starts (or brings forward) an app. A long press (or a right click) lifts the icon above the
// dimmed, blurred grid and opens its menu, as vivo's desktop does (11-23, the owner's pick: mock-up A, the bar's
// labels 13 px): the app's own quick actions (its .desktop Actions) as rows, then a bar of 加到 Dock / 移出 Dock,
// 加到桌面 (已在桌面 when a launcher of it is there: src/apps.h addToDesktop), 删除 and 卸载. 删除 only takes the icon off this grid (src/apps.h "hidden": the toast's 撤销, or 「已删除的图标」 at
// the grid's end, puts it back); 卸载 goes the system's own way (src/uninstall.h) after a confirmation, and while
// the system's password box is up the grid goes under it. Closed by a tap anywhere that is not an app (icon +
// name), Esc / the back key (the topmost layer first: dialog, menu, grid), or starting an app.
// No search box and no pages (deliberately, for now: README 「有意不做」).
import QtQuick
import QtQuick.Effects
import QtQuick.Shapes
import QtQuick.Window
import org.kde.kirigami as Kirigami

Window {
    id: win
    required property var shellRoot
    readonly property var r: shellRoot
    // no size: anchored to all four edges, KWin sets it (a Screen binding can lag a rotation; see Dock.qml)
    color: "transparent"
    flags: Qt.FramelessWindowHint
    title: "y700-appgrid"
    // every duration here is times k, the system's animation speed (Kirigami's longDuration: 200 ms at 1x)
    readonly property real k: Kirigami.Units.longDuration / 200

    // mapped for the opening and the closing animation, unmapped otherwise. Both ways on vivo's standard
    // transition, 300 ms on (0.33, 0, 0.67, 1) (11-13, the owner's pick from
    // linux/design/motion-compare-20261113.html; before: 240 ms in, 180 ms out on (0.23, 1, 0.32, 1))
    property real shownT: r.gridOpen ? 1 : 0
    Behavior on shownT { NumberAnimation { duration: 300 * win.k; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.23, 1, 0.32, 1, 1, 1] } }
    // how long each way in and out took, one line in the log: linux/dock/tests/look.sh reads the 300 ms off the
    // real binary there (from gridOpen changing to shownT at rest)
    property double t0: 0
    Connections {
        target: win.r
        function onGridOpenChanged() {
            win.t0 = Date.now();
            if (!win.r.gridOpen) win.reset();
        }
    }
    onShownTChanged: {
        if (t0 > 0 && (shownT === 0 || shownT === 1)) {
            shell.log("appgrid " + (shownT === 1 ? "open" : "closed") + " in " + Math.round(Date.now() - t0) + " ms");
            t0 = 0;
        }
    }
    visible: r.ready && shownT > 0.001
    // the blur region is in surface pixels of the moment: follow a rotation (wuji 11-13: landscape kept 800 px of it).
    // A menu does not follow one: it goes
    onWidthChanged: { if (visible) shell.setBlur(win, 0, 0, width, height, 0); dismissMenu() }
    onHeightChanged: { if (visible) shell.setBlur(win, 0, 0, width, height, 0); dismissMenu() }
    onVisibleChanged: {
        if (visible) {
            shell.setBlur(win, 0, 0, width, height, 0);
            grid.contentY = grid.originY;
            content.forceActiveFocus();
        }
    }

    // ---- the apps: apps.all copied by id into a ListModel, so an icon taken away or put back animates (the
    // GridView's remove / add transitions) instead of the whole grid being made again
    ListModel { id: appModel }
    function sync() {
        const next = apps.all;
        const want = {};
        for (const e of next) want[e.id] = true;
        for (let i = appModel.count - 1; i >= 0; i--)
            if (!want[appModel.get(i).appId]) appModel.remove(i);
        for (let i = 0; i < next.length; i++) {
            const e = next[i], icon = e.icon || "";
            let j = i;
            while (j < appModel.count && appModel.get(j).appId !== e.id) j++;
            if (j === appModel.count) {
                appModel.insert(i, { appId: e.id, appName: e.name, appIcon: icon });
                continue;
            }
            if (j !== i) appModel.move(j, i, 1);
            if (appModel.get(i).appName !== e.name) appModel.setProperty(i, "appName", e.name);
            if (appModel.get(i).appIcon !== icon) appModel.setProperty(i, "appIcon", icon);
        }
    }
    Connections { target: apps; function onChanged() { win.sync() } }
    Component.onCompleted: sync()

    // ---- the long-press layer
    property string menuApp: ""     // whose menu is open ("": none)
    property bool listOpen: false   // 「已删除的图标」
    property Item liftCell: null    // the grid cell whose icon is lifted above the scrim (ghost); stays 200 ms after
    property bool dlgOpen: false
    readonly property bool modal: menuApp !== "" || listOpen || dlgOpen
    property real scrimT: menuApp !== "" || listOpen ? 1 : 0
    Behavior on scrimT { NumberAnimation { duration: 180 * win.k; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.23, 1, 0.32, 1, 1, 1] } }
    property bool lowered: false    // under the password box (shell.setBottom)
    property string steamApp: ""    // handed to Steam: the grid goes after the toast, Steam's dialog is behind it

    readonly property var glyphs: ({
        pin: "M5.75 15.5 L18.25 15.5 A2.25 2.25 0 0 1 18.25 20 L5.75 20 A2.25 2.25 0 0 1 5.75 15.5 Z M12 3.5 L12 12 M8.5 8.5 L12 12 L15.5 8.5",
        unpin: "M5.75 15.5 L18.25 15.5 A2.25 2.25 0 0 1 18.25 20 L5.75 20 A2.25 2.25 0 0 1 5.75 15.5 Z M12 12 L12 3.5 M8.5 7 L12 3.5 L15.5 7",
        hide: "M3.5 12 A8.5 8.5 0 1 1 20.5 12 A8.5 8.5 0 1 1 3.5 12 Z M8 12 L16 12",
        desktop: "M7.5 3.5 L16.5 3.5 A4 4 0 0 1 20.5 7.5 L20.5 16.5 A4 4 0 0 1 16.5 20.5 L7.5 20.5 A4 4 0 0 1 3.5 16.5 L3.5 7.5 A4 4 0 0 1 7.5 3.5 Z M12 8.5 L12 15.5 M8.5 12 L15.5 12",
        ondesktop: "M7.5 3.5 L16.5 3.5 A4 4 0 0 1 20.5 7.5 L20.5 16.5 A4 4 0 0 1 16.5 20.5 L7.5 20.5 A4 4 0 0 1 3.5 16.5 L3.5 7.5 A4 4 0 0 1 7.5 3.5 Z M8.3 12.2 L10.9 14.8 L15.9 9.6",
        uninstall: "M4.5 7 L19.5 7 M9.5 7 L9.5 4.8 L14.5 4.8 L14.5 7 M6.5 7 L7.5 20 L16.5 20 L17.5 7 M10.4 11 L10.4 16.6 M13.6 11 L13.6 16.6"
    })

    // a box of width w / height h above the thing at (cx, top .. below), centred on cx, 12 px off it, 16 px inside
    // the screen; below it when there is no room above. It grows out of that point (ox, oy)
    function place(box, cx, top, below) {
        const w = box.width, h = box.height;
        const left = Math.max(16, Math.min(cx - w / 2, win.width - 16 - w));
        let y = top - 12 - h, up = true;
        if (y < 16) { y = Math.min(below + 12, win.height - 16 - h); up = false; }
        box.x = Math.round(left);
        box.y = Math.round(y);
        box.ox = cx - box.x;
        box.oy = up ? h : 0;
    }

    function openMenu(cell) {
        if (modal) return;
        const e = apps.entry(cell.appId);
        if (!e.id) return;
        unlift.stop();
        ghostDrop.stop();
        ghost.dropT = 1;
        liftCell = cell;
        const p = cell.face.mapToItem(null, 0, 0);
        ghost.x = p.x;
        ghost.y = p.y;
        menu.entry = e;
        menu.acts = e.actions || [];
        menu.buttons = [apps.isPinned(e.id) ? { key: "unpin", label: "移出 Dock" } : { key: "pin", label: "加到 Dock" },
                        apps.onDesktop(e.id) ? { key: "ondesktop", label: "已在桌面", dim: true } : { key: "desktop", label: "加到桌面" },
                        { key: "hide", label: "删除" }].concat(e.canUninstall ? [{ key: "uninstall", label: "卸载" }] : []);
        let tw = 0;
        for (const a of menu.acts) tw = Math.max(tw, fm15.advanceWidth(a.name));
        menu.width = Math.ceil(Math.min(win.width - 32, Math.max(168, tw + 40, menu.buttons.length * 80 + 12)));
        menu.height = (menu.acts.length ? 6 + menu.acts.length * 48 + 4 : 0) + 68;
        place(menu, p.x + cell.face.width / 2, p.y, p.y + cell.face.height);
        menuApp = e.id;
        shell.haptic();
        menu.popIn();
        // where it came up: tests/alp-menu.sh taps its rows and buttons from this line
        shell.log("appgrid menu " + e.id + " (" + e.kind + ", " + menu.acts.length + " actions, " + menu.buttons.map(b => b.key).join("/")
                  + ") at " + menu.x + "," + menu.y + " " + menu.width + "x" + menu.height);
    }

    function openList(pill) {
        if (modal) return;
        const items = apps.hiddenApps;
        if (!items.length) return;
        list.items = items;
        let tw = fm13.advanceWidth("点一下放回原处");
        for (const e of items) tw = Math.max(tw, fm15.advanceWidth(e.name));
        list.width = Math.ceil(Math.min(320, Math.max(180, tw + 40)));
        list.height = Math.min(6 + 36 + items.length * 48 + 6, win.height - 32);
        const p = pill.mapToItem(null, 0, 0);
        place(list, p.x + pill.width / 2, p.y, p.y + pill.height);
        listOpen = true;
        list.popIn();
        shell.log("appgrid hidden list (" + items.length + ") at " + list.x + "," + list.y + " " + list.width + "x" + list.height);
    }

    function closeMenu() {
        if (menuApp !== "") { menuApp = ""; menu.popOut(); unlift.restart(); }
        if (listOpen) { listOpen = false; list.popOut(); }
    }
    // at once, no animation (a rotation, the grid closing)
    function dismissMenu() {
        if (menuApp === "" && !listOpen && !liftCell) return;
        menuApp = "";
        listOpen = false;
        liftCell = null;
        menu.drop();
        list.drop();
    }
    Timer { id: unlift; interval: 150 * win.k; onTriggered: if (win.menuApp === "") win.liftCell = null }

    function act(key, i) {
        const e = menu.entry, id = e.id;
        shell.log("appgrid " + key + " " + id);
        if (key === "qa") {
            closeMenu();
            apps.launchAction(id, i, win);
            r.revealed = false;
            r.gridOpen = false;
        } else if (key === "pin" || key === "unpin") {
            apps.togglePin(id);
            closeMenu();
            toast.say(apps.isPinned(id) ? "已固定到 Dock" : "已从 Dock 移除");
        } else if (key === "desktop") {
            const ok = apps.addToDesktop(id);
            closeMenu();
            toast.say(ok ? "已加到桌面" : "没加上，原因在日志里");
        } else if (key === "ondesktop") {   // dimmed, a tap only says why
            closeMenu();
            toast.say("“" + e.name + "”已经在桌面上了");
        } else if (key === "hide") {
            ghostDrop.restart();   // the lifted icon goes where it is; the cell under it leaves the model at once
            apps.hide(id);
            closeMenu();
            toast.say("已删除“" + e.name + "”的图标", "撤销", () => { apps.unhide(id); shell.log("appgrid unhide " + id); });
        } else if (key === "uninstall") {
            closeMenu();
            if (e.kind === "steam") { steamApp = id; uninstall.run(id, win); }
            else dlg.open(e);
        }
    }

    function restore(e) {
        apps.unhide(e.id);
        shell.log("appgrid unhide " + e.id);
        closeMenu();
        toast.say("已放回“" + e.name + "”");
    }

    function lower(on) {
        if (lowered === on) return;
        lowered = on;
        shell.setBottom(win, on);
    }

    function back() {
        if (dlgOpen) { if (dlg.phase !== "busy") dlg.close(); return; }
        if (menuApp !== "" || listOpen) { closeMenu(); return; }
        r.gridOpen = false;
    }

    // the grid closing: every layer goes at once. An uninstall under way goes on (its toast is lost with the grid)
    function reset() {
        dismissMenu();
        unlift.stop();
        if (dlgOpen) { dlgOpen = false; dlg.drop(); }
        lower(false);
        toast.clear();
        steamClose.stop();
        steamApp = "";
    }
    Timer { id: steamClose; interval: 1600; onTriggered: win.r.gridOpen = false }

    Connections {
        target: uninstall
        function onPlanned(id, plan) {
            if (!win.dlgOpen || dlg.entry.id !== id || dlg.phase !== "checking") return;
            dlg.plan = plan;
            dlg.phase = plan.ok ? "ok" : "blocked";
            shell.log("appgrid dialog " + dlg.phase + " " + id + (plan.ok ? "" : " " + plan.why));
        }
        function onProgress(id, what) {
            if (!win.dlgOpen || dlg.entry.id !== id || dlg.phase !== "busy") return;
            win.lower(what === "auth");
            dlg.busyText = what === "auth" ? "等你在系统密码框里输密码…" : "正在卸载…";
        }
        function onDone(id, ok, text) {
            win.lower(false);
            shell.log("appgrid uninstall " + id + (ok ? " done" : " failed"));
            if (!win.r.gridOpen) return;
            if (win.dlgOpen && dlg.entry.id === id) dlg.close();
            toast.say(text);
            if (id === win.steamApp) { win.steamApp = ""; steamClose.restart(); }
        }
    }

    FontMetrics { id: fm15; font.pixelSize: 15 }
    FontMetrics { id: fm13; font.pixelSize: 13 }

    // an app's icon, its pinned dot and its name: the grid's cells and the lifted copy above the scrim
    component Tile: Column {
        id: tile
        property string appIcon
        property string appName
        property bool pinned
        property bool pressed
        property real labelW: 100
        property real k: 1
        spacing: 10
        Item {
            width: 72; height: 72
            anchors.horizontalCenter: parent.horizontalCenter
            scale: tile.pressed ? 0.90 : 1
            Press on scale {}
            Kirigami.Icon {
                anchors.fill: parent
                source: tile.appIcon || "application-x-executable"
                roundToIconSize: false
            }
            Rectangle {   // pinned to the dock: a small dot at the corner, popping in when pinned
                width: 10; height: 10; radius: 5
                x: 66; y: -2
                color: "#ffffff"
                border.width: 2
                border.color: Qt.rgba(0, 0, 0, 0.25)
                opacity: tile.pinned ? 1 : 0
                scale: tile.pinned ? 1 : 0.4
                visible: opacity > 0
                Behavior on opacity { NumberAnimation { duration: 200 * tile.k; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.23, 1, 0.32, 1, 1, 1] } }
                Behavior on scale { NumberAnimation { duration: 200 * tile.k; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.23, 1, 0.32, 1, 1, 1] } }
            }
        }
        Text {
            width: tile.labelW
            horizontalAlignment: Text.AlignHCenter
            elide: Text.ElideRight
            color: "#ffffff"
            font.pixelSize: 15
            text: tile.appName
            style: Text.Raised
            styleColor: Qt.rgba(0, 0, 0, 0.35)
        }
    }

    // the menus' box: TrayMenu's, growing out of (ox, oy) on vivo's popup curve
    component PopBox: Kirigami.ShadowedRectangle {
        id: pb
        property real k: 1
        property real ox: 0
        property real oy: 0
        property real s: 0.94
        function popIn() { outA.stop(); inA.restart() }
        function popOut() { inA.stop(); outA.restart() }
        function drop() { inA.stop(); outA.stop(); s = 0.94; opacity = 0 }
        radius: 18
        color: "#282828"
        shadow.size: 22
        shadow.yOffset: 6
        shadow.color: Qt.rgba(0, 0, 0, 0.39)
        opacity: 0
        visible: opacity > 0.005
        transform: Scale { origin.x: pb.ox; origin.y: pb.oy; xScale: pb.s; yScale: pb.s }
        TapHandler { gesturePolicy: TapHandler.WithinBounds }   // between the rows: the menu stays
        SequentialAnimation {
            id: inA
            PropertyAction { target: pb; property: "s"; value: 0.94 }
            PropertyAction { target: pb; property: "opacity"; value: 0 }
            ParallelAnimation {
                NumberAnimation { target: pb; property: "s"; to: 1; duration: 180 * pb.k; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.23, 1, 0.32, 1, 1, 1] }
                NumberAnimation { target: pb; property: "opacity"; to: 1; duration: 150 * pb.k; easing.type: Easing.OutCubic }
            }
        }
        ParallelAnimation {
            id: outA
            NumberAnimation { target: pb; property: "s"; to: 0.94; duration: 140 * pb.k; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.23, 1, 0.32, 1, 1, 1] }
            NumberAnimation { target: pb; property: "opacity"; to: 0; duration: 140 * pb.k; easing.type: Easing.OutCubic }
        }
    }

    // a button of the confirmation: transparent, lit and a little smaller while pressed
    component DlgButton: Rectangle {
        id: db
        property string label
        property bool danger: false
        property real k: 1
        signal activated()
        height: 46
        radius: 12
        color: dbt.pressed ? Qt.rgba(1, 1, 1, 0.15) : "transparent"
        scale: dbt.pressed ? 0.97 : 1
        Behavior on scale { NumberAnimation { duration: 160 * db.k; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.23, 1, 0.32, 1, 1, 1] } }
        Text {
            anchors.centerIn: parent
            text: db.label
            font.pixelSize: 16
            font.weight: db.danger ? Font.Medium : Font.Normal
            color: db.danger ? "#ff4a4a" : Qt.rgba(1, 1, 1, 0.9)
        }
        TapHandler { id: dbt; gesturePolicy: TapHandler.ReleaseWithinBounds; onTapped: db.activated() }
    }

    Rectangle {
        anchors.fill: parent
        color: Qt.rgba(14 / 255, 15 / 255, 18 / 255, 0.42)
        opacity: win.shownT
    }
    TapHandler { enabled: !win.modal; onTapped: win.r.gridOpen = false }   // the empty background

    Item {
        id: content
        anchors.fill: parent
        opacity: win.shownT
        scale: 0.96 + 0.04 * win.shownT
        focus: true
        Keys.onEscapePressed: win.back()
        Keys.onBackPressed: win.back()
        // behind a menu: blurred as well as dimmed (the mock-up's backdrop blur(4px))
        layer.enabled: win.scrimT > 0.001
        layer.effect: MultiEffect { blurEnabled: true; blurMax: 24; blur: 0.5 * win.scrimT }

        // columns follow the width (wuji 11-12: a fixed 8 left 76 px cells in portrait): cells of at least 130 px,
        // narrower side margins in portrait. Landscape 1280: 8 x 136; portrait 800: 5 x 144.
        readonly property int side: width < height ? 40 : 96
        readonly property int cols: Math.max(4, Math.floor((width - 2 * side) / 130))
        readonly property int cellW: Math.floor((width - 2 * side) / cols)

        GridView {
            id: grid
            anchors.fill: parent
            anchors.topMargin: 72
            anchors.leftMargin: content.side
            anchors.rightMargin: content.side
            cellWidth: content.cellW
            cellHeight: 140
            clip: true
            interactive: !win.modal
            model: appModel
            boundsBehavior: Flickable.OvershootBounds
            bottomMargin: 40
            delegate: Item {
                id: cell
                required property string appId
                required property string appName
                required property string appIcon
                width: grid.cellWidth
                height: grid.cellHeight
                readonly property bool pinned: apps.pinned.indexOf(appId) >= 0
                readonly property bool pressed: tap.pressed
                readonly property Item face: tileItem
                function hitIcon(p) { return p.x >= tileItem.x && p.x <= tileItem.x + tileItem.width && p.y >= tileItem.y && p.y <= tileItem.y + tileItem.height }
                Tile {
                    id: tileItem
                    anchors.horizontalCenter: parent.horizontalCenter
                    y: 14
                    k: win.k
                    labelW: content.cellW - 16
                    appIcon: cell.appIcon
                    appName: cell.appName
                    pinned: cell.pinned
                    pressed: tap.pressed
                    opacity: win.liftCell === cell ? 0 : 1   // the ghost above the scrim shows it meanwhile
                    // only the icon and its name take the tap; the rest of the cell is background (closes the grid)
                    TapHandler {
                        id: tap
                        enabled: win.r.gridOpen && !win.modal
                        gesturePolicy: TapHandler.ReleaseWithinBounds
                        longPressThreshold: 0.4
                        onTapped: win.r.open(cell.appId, win)
                        onLongPressed: win.openMenu(cell)
                    }
                    // Qt 6 ignores acceptedButtons for TouchScreen points (acceptedDevices defaults to AllDevices),
                    // so without restricting acceptedDevices every finger tap triggered this handler alongside tap.
                    TapHandler {
                        enabled: win.r.gridOpen && !win.modal
                        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                        acceptedButtons: Qt.RightButton
                        gesturePolicy: TapHandler.ReleaseWithinBounds
                        onTapped: win.openMenu(cell)
                    }
                }
            }
            // an icon taken away fades and shrinks where it is, then the ones after it close the gap (the
            // mock-up's 200 + 300 ms); one put back grows in. opacity / scale back to 1 in the displaced ones: an
            // interrupted add would leave an icon half there (Qt's ViewTransition advice)
            remove: Transition {
                NumberAnimation { property: "opacity"; to: 0; duration: 180 * win.k; easing.type: Easing.OutCubic }
                NumberAnimation { property: "scale"; to: 0.85; duration: 180 * win.k; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.23, 1, 0.32, 1, 1, 1] }
            }
            removeDisplaced: Transition {
                SequentialAnimation {
                    PauseAnimation { duration: 180 * win.k }
                    NumberAnimation { properties: "x,y"; duration: 260 * win.k; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.23, 1, 0.32, 1, 1, 1] }
                }
                NumberAnimation { properties: "opacity,scale"; to: 1; duration: 180 * win.k; easing.type: Easing.OutCubic }
            }
            add: Transition {
                NumberAnimation { property: "opacity"; from: 0; to: 1; duration: 220 * win.k; easing.type: Easing.OutCubic }
                NumberAnimation { property: "scale"; from: 0.85; to: 1; duration: 220 * win.k; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.23, 1, 0.32, 1, 1, 1] }
            }
            displaced: Transition {
                NumberAnimation { properties: "x,y"; duration: 260 * win.k; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.23, 1, 0.32, 1, 1, 1] }
                NumberAnimation { properties: "opacity,scale"; to: 1; duration: 180 * win.k; easing.type: Easing.OutCubic }
            }
            // after the last app: the icons taken off the grid, back from a list
            footer: Item {
                width: grid.width
                height: apps.hiddenApps.length ? 74 : 0
                function hitPill(p) { return pill.visible && p.x >= pill.x && p.x <= pill.x + pill.width && p.y >= pill.y && p.y <= pill.y + pill.height }
                Rectangle {
                    id: pill
                    visible: apps.hiddenApps.length > 0
                    y: 10
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: pillText.implicitWidth + 36
                    height: 40
                    radius: 20
                    color: Qt.rgba(1, 1, 1, 0.1)
                    scale: pillTap.pressed ? 0.97 : 1
                    Behavior on scale { NumberAnimation { duration: 160 * win.k; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.23, 1, 0.32, 1, 1, 1] } }
                    Text {
                        id: pillText
                        anchors.centerIn: parent
                        text: "已删除的图标（" + apps.hiddenApps.length + "）"
                        color: Qt.rgba(1, 1, 1, 0.8)
                        font.pixelSize: 15
                    }
                    TapHandler { id: pillTap; margin: 10; enabled: !win.modal; gesturePolicy: TapHandler.ReleaseWithinBounds; onTapped: { shell.haptic(); win.openList(pill); } }
                }
            }
            // empty space inside the grid (between and below the apps): the Flickable takes every press in its
            // area, so the window's background handler only ever saw the corners outside it. Taps on an app are
            // left to the app's own handler (hitIcon), the same for the pill at the end; a flick is not a tap
            // (drag threshold).
            TapHandler {
                enabled: !win.modal
                onTapped: (pt) => {
                    const f = grid.footerItem;
                    if (f && f.hitPill(f.mapFromItem(null, pt.scenePosition.x, pt.scenePosition.y))) return;
                    const p = grid.contentItem.mapFromItem(null, pt.scenePosition.x, pt.scenePosition.y);
                    const c = grid.itemAt(p.x, p.y);
                    if (!c || !c.hitIcon(c.mapFromItem(grid.contentItem, p.x, p.y))) win.r.gridOpen = false;
                }
            }
        }
    }

    // ---- above the grid: the scrim, the lifted icon, the menus
    Rectangle {
        anchors.fill: parent
        color: "#000000"
        opacity: 0.2 * win.scrimT
        visible: win.scrimT > 0.001
    }
    TapHandler {   // pointer handler instead of MouseArea: a resting thumb does not swallow taps on the menu
        enabled: win.menuApp !== "" || win.listOpen
        onTapped: (pt) => {
            const p = pt.scenePosition;
            const b = win.menuApp !== "" ? menu : list;
            if (p.x >= b.x && p.x <= b.x + b.width && p.y >= b.y && p.y <= b.y + b.height) return;
            win.closeMenu();
        }
    }
    Tile {
        id: ghost
        property real dropT: 1   // 「删除」: it fades and shrinks away where it is
        visible: win.liftCell !== null
        k: win.k
        labelW: content.cellW - 16
        appIcon: win.liftCell ? win.liftCell.appIcon : ""
        appName: win.liftCell ? win.liftCell.appName : ""
        pinned: win.liftCell ? win.liftCell.pinned : false
        pressed: win.liftCell ? win.liftCell.pressed : false
        opacity: dropT
        scale: 0.85 + 0.15 * dropT
        NumberAnimation { id: ghostDrop; target: ghost; property: "dropT"; to: 0; duration: 180 * win.k; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.23, 1, 0.32, 1, 1, 1] }
    }

    PopBox {
        id: menu
        k: win.k
        property var entry: ({})
        property var acts: []      // [{name, exec}]: the app's quick actions
        property var buttons: []   // [{key, label}]
        Column {
            id: mcol
            width: menu.width
            topPadding: menu.acts.length ? 6 : 0
            Repeater {
                model: menu.acts
                Item {
                    id: qrow
                    required property var modelData
                    required property int index
                    width: mcol.width
                    height: 48
                    Rectangle { x: 6; width: parent.width - 12; height: 48; radius: 12; color: Qt.rgba(1, 1, 1, 0.15); opacity: qtap.pressed ? 1 : 0; visible: opacity > 0.005; Behavior on opacity { NumberAnimation { duration: 110 * win.k; easing.type: Easing.OutCubic } } }
                    Text {
                        x: 20
                        width: parent.width - 40
                        anchors.verticalCenter: parent.verticalCenter
                        elide: Text.ElideRight
                        text: qrow.modelData.name
                        color: Qt.rgba(1, 1, 1, 0.9)
                        font.pixelSize: 15
                    }
                    TapHandler { id: qtap; gesturePolicy: TapHandler.ReleaseWithinBounds; onTapped: win.act("qa", qrow.index) }
                }
            }
            Rectangle { visible: menu.acts.length > 0; width: mcol.width; height: 4; color: Qt.rgba(1, 1, 1, 0.05) }
            Row {
                x: 6
                topPadding: 6
                bottomPadding: 6
                Repeater {
                    model: menu.buttons
                    Item {
                        id: fbtn
                        required property var modelData
                        width: (menu.width - 12) / menu.buttons.length
                        height: 56
                        Rectangle { anchors.fill: parent; radius: 12; color: Qt.rgba(1, 1, 1, 0.1); opacity: ftap.pressed ? 1 : 0; visible: opacity > 0.005; Behavior on opacity { NumberAnimation { duration: 110 * win.k; easing.type: Easing.OutCubic } } }
                        Column {
                            anchors.centerIn: parent
                            spacing: 4
                            opacity: fbtn.modelData.dim ? 0.4 : 1   // 已在桌面
                            Item {
                                width: 25; height: 25
                                anchors.horizontalCenter: parent.horizontalCenter
                                Shape {   // 24-unit glyphs drawn at 25 px, stroke 1.6 (the mock-up's SVG)
                                    width: 24; height: 24
                                    scale: 25 / 24
                                    transformOrigin: Item.TopLeft
                                    preferredRendererType: Shape.CurveRenderer
                                    ShapePath {
                                        strokeColor: "#ffffff"
                                        strokeWidth: 1.6
                                        fillColor: "transparent"
                                        capStyle: ShapePath.RoundCap
                                        joinStyle: ShapePath.RoundJoin
                                        PathSvg { path: win.glyphs[fbtn.modelData.key] }
                                    }
                                }
                            }
                            Text {
                                anchors.horizontalCenter: parent.horizontalCenter
                                text: fbtn.modelData.label
                                color: Qt.rgba(1, 1, 1, 0.9)
                                font.pixelSize: 13
                            }
                        }
                        TapHandler { id: ftap; gesturePolicy: TapHandler.ReleaseWithinBounds; onTapped: win.act(fbtn.modelData.key) }
                    }
                }
            }
        }
    }

    PopBox {
        id: list
        k: win.k
        property var items: []   // apps.hiddenApps when it opened: the rows stay while it closes
        Text {
            x: 20; y: 6
            height: 36
            verticalAlignment: Text.AlignVCenter
            text: "点一下放回原处"
            color: "#9a9a9a"
            font.pixelSize: 13
        }
        ListView {
            y: 42
            width: list.width
            height: list.height - 48
            clip: true
            interactive: contentHeight > height
            model: list.items
            delegate: Item {
                id: hrow
                required property var modelData
                width: list.width
                height: 48
                Rectangle { x: 6; width: parent.width - 12; height: 48; radius: 12; color: Qt.rgba(1, 1, 1, 0.15); opacity: htap.pressed ? 1 : 0; visible: opacity > 0.005; Behavior on opacity { NumberAnimation { duration: 110 * win.k; easing.type: Easing.OutCubic } } }
                Text {
                    x: 20
                    width: parent.width - 40
                    anchors.verticalCenter: parent.verticalCenter
                    elide: Text.ElideRight
                    text: hrow.modelData.name
                    color: Qt.rgba(1, 1, 1, 0.9)
                    font.pixelSize: 15
                }
                TapHandler { id: htap; gesturePolicy: TapHandler.ReleaseWithinBounds; onTapped: win.restore(hrow.modelData) }
            }
        }
    }

    // ---- 卸载: the confirmation (checking -> ok / blocked -> busy -> done), a modal in the screen's middle
    Item {
        id: dlg
        anchors.fill: parent
        property var entry: ({})
        property string phase: ""   // checking / ok / blocked / busy
        property var plan: ({})
        property string busyText: ""
        property real dimT: win.dlgOpen ? 1 : 0
        Behavior on dimT { NumberAnimation { duration: 180 * win.k; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.23, 1, 0.32, 1, 1, 1] } }
        visible: dimT > 0.001 || dbox.opacity > 0.005
        readonly property var why: ({
            noowner: "没找到它属于哪个软件包，不能在这里卸载。",
            core: "它是系统组件，卸了桌面会出问题，不能在这里卸载。",
            denied: "这个账号不能卸载软件。",
            busy: "上一个还没卸完，等它卸完再来。",
            error: "检查没成功，没卸。原因在日志里。"
        })
        readonly property var extra: plan.extra || []
        function open(e) {
            entry = e;
            plan = {};
            phase = "checking";
            win.dlgOpen = true;
            dOut.stop();
            dIn.restart();
            uninstall.plan(e.id);
        }
        function close() {
            if (!win.dlgOpen) return;
            win.dlgOpen = false;
            dIn.stop();
            dOut.restart();
        }
        function drop() { dIn.stop(); dOut.stop(); dbox.opacity = 0; dbox.s = 0.95 }
        function go() {
            phase = "busy";
            busyText = plan.password ? "等你在系统密码框里输密码…" : "正在卸载…";
            uninstall.run(entry.id, win);
        }
        Rectangle { anchors.fill: parent; color: "#000000"; opacity: 0.3 * dlg.dimT }
        TapHandler {
            enabled: win.dlgOpen
            onTapped: (pt) => {
                if (dlg.phase === "busy") return;
                const p = pt.scenePosition;
                if (p.x >= dbox.x && p.x <= dbox.x + dbox.width && p.y >= dbox.y && p.y <= dbox.y + dbox.height) return;
                dlg.close();
            }
        }
        Rectangle {
            id: dbox
            property real s: 0.95
            anchors.centerIn: parent
            width: 304
            height: dcol.implicitHeight
            Behavior on height { enabled: dbox.opacity > 0.5; NumberAnimation { duration: 200 * win.k; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.23, 1, 0.32, 1, 1, 1] } }
            clip: true
            radius: 30
            color: "#282828"
            opacity: 0
            transform: Scale { origin.x: dbox.width / 2; origin.y: dbox.height / 2; xScale: dbox.s; yScale: dbox.s }
            TapHandler { gesturePolicy: TapHandler.WithinBounds }   // on the box: not the scrim's tap
            Column {
                id: dcol
                width: parent.width
                topPadding: 24
                Kirigami.Icon {
                    width: 56; height: 56
                    anchors.horizontalCenter: parent.horizontalCenter
                    source: dlg.entry.icon || "application-x-executable"
                    roundToIconSize: false
                }
                Text {
                    width: dcol.width
                    topPadding: 12; leftPadding: 28; rightPadding: 28
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.Wrap
                    lineHeightMode: Text.FixedHeight
                    lineHeight: 22
                    font.pixelSize: 16
                    font.weight: Font.DemiBold
                    color: Qt.rgba(1, 1, 1, 0.9)
                    text: (dlg.phase === "blocked" ? "不能卸载“" : "卸载“") + (dlg.entry.name || "") + (dlg.phase === "blocked" ? "”" : "”？")
                }
                Text {
                    width: dcol.width
                    topPadding: 3; leftPadding: 28; rightPadding: 28
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.Wrap
                    lineHeightMode: Text.FixedHeight
                    lineHeight: 18
                    font.pixelSize: 12
                    color: Qt.rgba(1, 1, 1, 0.6)
                    text: dlg.phase === "blocked" ? (dlg.why[dlg.plan.why] || dlg.why.error) : "会从平板上删掉，它的设置和记录还留着。"
                }
                Text {
                    visible: dlg.phase === "ok" && dlg.extra.length > 0
                    width: dcol.width
                    topPadding: 8; leftPadding: 28; rightPadding: 28
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.Wrap
                    lineHeightMode: Text.FixedHeight
                    lineHeight: 18
                    font.pixelSize: 12
                    color: Qt.rgba(1, 1, 1, 0.78)
                    text: "还会一起删掉 " + dlg.extra.length + " 个软件包：" + dlg.extra.slice(0, 4).join("、") + (dlg.extra.length > 4 ? " 等" : "")
                }
                Text {
                    visible: dlg.phase === "ok" && !!dlg.plan.password
                    width: dcol.width
                    topPadding: 8; leftPadding: 28; rightPadding: 28
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.Wrap
                    lineHeightMode: Text.FixedHeight
                    lineHeight: 18
                    font.pixelSize: 12
                    color: Qt.rgba(1, 1, 1, 0.78)
                    text: "点卸载后，系统会弹出密码框。"
                }
                Item {   // the buttons
                    visible: dlg.phase === "ok" || dlg.phase === "blocked"
                    width: dcol.width
                    height: 82
                    Row {
                        id: brow
                        readonly property int n: dlg.phase === "ok" ? 2 : 1
                        readonly property real bw: (dcol.width - 46 - 8 * (n - 1)) / n
                        x: 23; y: 20
                        spacing: 8
                        DlgButton { k: win.k; width: brow.bw; label: dlg.phase === "ok" ? "取消" : "知道了"; onActivated: dlg.close() }
                        DlgButton { k: win.k; width: brow.bw; visible: dlg.phase === "ok"; danger: true; label: "卸载"; onActivated: dlg.go() }
                    }
                }
                Item {   // checking / uninstalling: a spinner and what it waits for
                    visible: dlg.phase === "checking" || dlg.phase === "busy"
                    width: dcol.width
                    height: 82
                    Row {
                        anchors.horizontalCenter: parent.horizontalCenter
                        y: 20
                        height: 46
                        spacing: 10
                        Item {
                            width: 18; height: 18
                            anchors.verticalCenter: parent.verticalCenter
                            Shape {
                                anchors.fill: parent
                                preferredRendererType: Shape.CurveRenderer
                                ShapePath {
                                    strokeColor: Qt.rgba(1, 1, 1, 0.25); strokeWidth: 2; fillColor: "transparent"
                                    PathAngleArc { centerX: 9; centerY: 9; radiusX: 8; radiusY: 8; startAngle: 0; sweepAngle: 360 }
                                }
                                ShapePath {
                                    strokeColor: "#ffffff"; strokeWidth: 2; fillColor: "transparent"
                                    PathAngleArc { centerX: 9; centerY: 9; radiusX: 8; radiusY: 8; startAngle: -135; sweepAngle: 90 }
                                }
                            }
                            // a turn in 800 ms times the animation speed; with animations off (k 0) the arc stands
                            // still rather than loop at zero length
                            RotationAnimator on rotation {
                                from: 0; to: 360; duration: 800 * win.k; loops: Animation.Infinite
                                running: dlg.visible && (dlg.phase === "checking" || dlg.phase === "busy") && win.k > 0
                            }
                        }
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: dlg.phase === "checking" ? "正在检查…" : dlg.busyText
                            color: Qt.rgba(1, 1, 1, 0.78)
                            font.pixelSize: 14
                        }
                    }
                }
            }
        }
        // modal enter/exit: subtle 0.95 scale with crisp ease-out
        SequentialAnimation {
            id: dIn
            PropertyAction { target: dbox; property: "s"; value: 0.95 }
            PropertyAction { target: dbox; property: "opacity"; value: 0 }
            ParallelAnimation {
                NumberAnimation { target: dbox; property: "s"; to: 1; duration: 200 * win.k; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.23, 1, 0.32, 1, 1, 1] }
                NumberAnimation { target: dbox; property: "opacity"; to: 1; duration: 180 * win.k; easing.type: Easing.OutCubic }
            }
        }
        ParallelAnimation {
            id: dOut
            NumberAnimation { target: dbox; property: "s"; to: 0.95; duration: 150 * win.k; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.23, 1, 0.32, 1, 1, 1] }
            NumberAnimation { target: dbox; property: "opacity"; to: 0; duration: 150 * win.k; easing.type: Easing.OutCubic }
        }
    }

    Rectangle {
        id: toast
        property var undo: null
        // t; with an action (label + function) it stays 4 s instead of 1.6
        function say(t, label, fn) {
            msg.text = t;
            actText.text = label || "";
            undo = fn || null;
            hideAnim.stop();
            showAnim.restart();
            hideToast.interval = fn ? 4000 : 1600;
            hideToast.restart();
        }
        function clear() { hideToast.stop(); showAnim.stop(); hideAnim.stop(); opacity = 0; undo = null }
        anchors.horizontalCenter: parent.horizontalCenter
        y: parent.height - 120
        width: trow.implicitWidth + 44
        height: 44
        radius: 22
        color: Qt.rgba(31 / 255, 33 / 255, 38 / 255, 0.9)
        opacity: 0
        visible: opacity > 0.005
        TapHandler { gesturePolicy: TapHandler.WithinBounds }   // a tap on the toast is not one on the grid
        Row {
            id: trow
            anchors.centerIn: parent
            spacing: 18
            Text { id: msg; anchors.verticalCenter: parent.verticalCenter; color: "#ffffff"; font.pixelSize: 15 }
            Text {
                id: actText
                visible: text !== ""
                anchors.verticalCenter: parent.verticalCenter
                color: "#579cf8"
                font.pixelSize: 15
                TapHandler {   // ReleaseWithinBounds: its own grab, before the toast's (TrayMenu's rows)
                    margin: 12
                    gesturePolicy: TapHandler.ReleaseWithinBounds
                    onTapped: { shell.haptic(); const fn = toast.undo; toast.clear(); if (fn) fn(); }
                }
            }
        }
        NumberAnimation { id: showAnim; target: toast; property: "opacity"; to: 1; duration: 150 * win.k; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.23, 1, 0.32, 1, 1, 1] }
        NumberAnimation { id: hideAnim; target: toast; property: "opacity"; to: 0; duration: 180 * win.k; easing.type: Easing.OutCubic }
        Timer { id: hideToast; onTriggered: { hideAnim.restart(); toast.undo = null } }
    }
}
