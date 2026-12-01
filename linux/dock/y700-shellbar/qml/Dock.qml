// The dock, OriginOS pad style (geometry and press motion: linux/dock/rom-report.md):
//   [all apps] [pinned …] | [up to 3 recent, not pinned]      icon 60, padding 16, gap 20, height 92, 18 above the edge,
//   radius 30, divider 2 × 22. A 6 px dot under each app with a window open (the reference dock has none: see
//   AppButton).
// Pinned apps reorder by long press (0.5 s) + drag along the dock; the others make room, the order is saved on lift
// (wuji's, 11-12, carried over to this structure as it was; Gen5 redraws it after the OriginOS dock first:
// Y700-linux:docs/gen5-merge.md section 7). Files dragged onto an icon open in that app; the dock stays up while a drag lasts.
// Material: KWin blur behind the rounded body plus a tint; OriginOS 7 glass on top of it (a 1 px light rim, a sheen,
// and light that spreads from the finger, 「点触光感」). In an app (revealed) the tint is the lighter in-app one.
// Shown on the desktop; in an app only after reveal(), then away again after 4 s untouched, or when an app comes up.
// The window is a band along the bottom of the screen; only the dock body takes touches (input mask), the rest
// falls through to the desktop or the app.
import QtQuick
import QtQuick.Shapes
import QtQuick.Window
import org.kde.kirigami as Kirigami

Window {
    id: win
    required property var shellRoot
    readonly property var r: shellRoot
    // no width: anchored left and right, KWin's configure sets it (a Screen.width binding lagged a rotation and
    // left the window at the old 800, so the dock sat off center until the next rotation; wuji 11-14)
    height: lifting ? Screen.height : 120   // full height while an icon is lifted out, so it can be drawn at the finger
    color: "transparent"
    flags: Qt.FramelessWindowHint
    title: "y700-dock"
    // every duration here is times k, the system's animation speed (Kirigami's longDuration: 200 ms at 1x)
    readonly property real k: Kirigami.Units.longDuration / 200

    readonly property bool shown: r.ready && ((r.onDesktop && !r.gridOpen) || r.revealed || liftApp !== "" || dragFrom >= 0)
    readonly property bool inApp: !r.onDesktop
    // the body slides down out of the window to go away; the window is unmapped once it is out
    property real away: shown ? 0 : 130
    Behavior on away {
        NumberAnimation {
            // coming: the drawer curve; going: the move curve, quicker
            duration: (win.shown ? 260 : 200) * win.k
            easing.type: Easing.BezierSpline
            easing.bezierCurve: win.shown ? [0.32, 0.72, 0, 1, 1, 1] : [0.25, 0.10, 0.25, 1, 1, 1]
        }
    }
    visible: r.ready && away < 129.5

    // ---- drag reorder of the pinned apps: the model is left alone while the finger is down (a Repeater rebuilds
    // its delegates on any change, which would drop the dragged one); the icons only shift, the list is set on lift.
    // shortcut: slots are index x 80 (icon 60 + gap 20), wrong if a pinned app is missing (hidden); fine while rare.
    readonly property int slot: 80
    property int dragFrom: -1
    property int dragTo: -1
    property real dragDx: 0
    property real dragX0: 0
    property bool settling: false   // no add/move animation while the reordered list is rebuilt
    function dragStart(i, x) { dragFrom = i; dragTo = i; dragX0 = x; dragDx = 0; r.keepRevealed() }
    function dragMove(x) {
        const minDx = -dragFrom * slot - 24;
        const maxDx = (apps.pinned.length - 1 - dragFrom) * slot + 24;
        dragDx = Math.max(minDx, Math.min(maxDx, x - dragX0));
        const next = Math.max(0, Math.min(apps.pinned.length - 1, dragFrom + Math.round(dragDx / slot)));
        if (next !== dragTo) { dragTo = next; shell.haptic(); }
        r.keepRevealed();
    }
    function dragEnd() {
        const from = dragFrom, to = dragTo;
        dragFrom = -1; dragTo = -1; dragDx = 0;
        r.keepRevealed();
        if (from < 0 || from === to) return;
        const l = apps.pinned.slice();
        l.splice(to, 0, l.splice(from, 1)[0]);
        settling = true;
        apps.setPinned(l);
        settled.restart();   // past the Row's relayout
    }
    Timer { id: settled; interval: 150; onTriggered: win.settling = false }
    function shiftOf(i) {
        if (dragFrom < 0 || i === dragFrom) return 0;
        if (i > dragFrom && i <= dragTo) return -slot;
        if (i < dragFrom && i >= dragTo) return slot;
        return 0;
    }

    // ---- an icon lifted out of the dock (long press, then up): let go over the screen and the app opens beside the
    // one in front, on the half the finger is over (owner 11-13: 「唤出dock之后按住app拖动可以开启手动分屏」). In an app only.
    property string liftApp: ""
    property bool lifting: false
    property point liftPos              // screen coordinates (the window grows while lifting: scene ones shift)
    readonly property real liftLine: Screen.height - 150   // the finger above this: out of the dock
    function liftMove(p) {
        liftPos = Qt.point(p.x, p.y + Screen.height - win.height);
        if (!lifting && inApp && liftPos.y < liftLine) {
            lifting = true;
            shell.haptic();
            if (dragFrom >= 0) { dragTo = dragFrom; dragDx = 0 }   // no reorder: it goes back to its place
        }
        r.keepRevealed();
    }
    function liftEnd() {
        const id = liftApp, go = lifting && liftPos.y < liftLine, left = liftPos.x < win.width / 2;
        liftApp = "";
        lifting = false;
        r.keepRevealed();
        if (go) r.splitOpen(id, win, left);
    }

    // blur + input follow the body (while sliding and while its width changes as recents come and go)
    function sync() {
        if (!visible) return;
        const x = Math.round(body.x), y = Math.round(body.y + body.slide);
        shell.setBlur(win, x, y, Math.round(bg.width), 92, 30);
        shell.setInput(win, x, y, Math.round(bg.width), 92);
    }
    onVisibleChanged: Qt.callLater(sync)
    onAwayChanged: Qt.callLater(sync)
    onWidthChanged: Qt.callLater(sync)

    Item {
        id: body
        property real dismissDy: 0
        Behavior on dismissDy { enabled: !dismissDrag.active; NumberAnimation { duration: 180 * win.k; easing.type: Easing.OutCubic } }
        readonly property real slide: win.away + dismissDy
        width: bg.width
        height: 92
        x: Math.round((win.width - bg.width) / 2) + win.r.shiftX
        y: win.height - 18 - 92 - win.r.shiftY
        onYChanged: Qt.callLater(win.sync)
        onSlideChanged: Qt.callLater(win.sync)
        transform: Translate { y: body.slide }
        onXChanged: Qt.callLater(win.sync)

        // swipe down on the revealed in-app dock to dismiss it without waiting 4 s
        DragHandler {
            id: dismissDrag
            target: null
            xAxis.enabled: false
            enabled: win.r.revealed && !win.lifting && win.dragFrom < 0 && win.liftApp === ""
            property real lastVy: 0
            property real lastMoveMs: 0
            onCentroidChanged: if (active) { lastVy = centroid.velocity.y; lastMoveMs = Date.now() }
            onActiveTranslationChanged: if (active) {
                body.dismissDy = Math.max(0, activeTranslation.y);
                win.r.keepRevealed();
            }
            onActiveChanged: if (active) {
                lastVy = 0; lastMoveMs = Date.now();
                body.dismissDy = Math.max(0, activeTranslation.y);
            } else {
                const vy = Date.now() - lastMoveMs > 80 ? 0 : lastVy;
                const dy = body.dismissDy;
                body.dismissDy = 0;
                if (dy > 24 || (dy > 8 && vy > 350)) win.r.revealed = false;
            }
        }

        // ---- material
        Rectangle {
            id: bg
            width: row.width
            height: 92
            radius: 30
            Behavior on width { NumberAnimation { duration: 250 * win.k; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.25, 0.10, 0.25, 1, 1, 1] } }
            onWidthChanged: Qt.callLater(win.sync)
            // desktop: light veil over the blur, then a dark one (a dark material); in an app: one grey veil
            color: win.inApp ? Qt.rgba(128 / 255, 128 / 255, 134 / 255, 0.30) : Qt.rgba(236 / 255, 236 / 255, 236 / 255, 0.13)
            Rectangle {
                anchors.fill: parent
                radius: 30
                color: Qt.rgba(10 / 255, 10 / 255, 12 / 255, 0.20)
                opacity: win.inApp ? 0 : 1
            }
        }
        // OS7 glass: top sheen and a faint diagonal band, in the body's rounded outline
        Shape {
            width: bg.width; height: 92
            preferredRendererType: Shape.CurveRenderer
            ShapePath {
                strokeColor: "transparent"
                fillGradient: LinearGradient {
                    x1: 0; y1: 0; x2: 0; y2: 92
                    GradientStop { position: 0; color: Qt.rgba(1, 1, 1, 0.12) }
                    GradientStop { position: 0.46; color: Qt.rgba(1, 1, 1, 0) }
                }
                PathRectangle { width: bg.width; height: 92; radius: 30 }
            }
            ShapePath {
                strokeColor: "transparent"
                fillGradient: LinearGradient {
                    x1: bg.width * 0.30; y1: 0; x2: bg.width * 0.52; y2: 92
                    GradientStop { position: 0; color: Qt.rgba(1, 1, 1, 0) }
                    GradientStop { position: 0.5; color: Qt.rgba(1, 1, 1, 0.07) }
                    GradientStop { position: 1; color: Qt.rgba(1, 1, 1, 0) }
                }
                PathRectangle { width: bg.width; height: 92; radius: 30 }
            }
            // light from the finger: a radial fill of the same outline, so it never leaves the rounded body
            ShapePath {
                id: glowPath
                property real cx: 0
                property real cy: 46
                property real rad: 48
                property real alpha: 0
                strokeColor: "transparent"
                fillGradient: RadialGradient {
                    centerX: glowPath.cx; centerY: glowPath.cy; centerRadius: glowPath.rad
                    focalX: glowPath.cx; focalY: glowPath.cy
                    GradientStop { position: 0; color: Qt.rgba(1, 1, 1, 0.24 * glowPath.alpha) }
                    GradientStop { position: 0.6; color: Qt.rgba(1, 1, 1, 0.06 * glowPath.alpha) }
                    GradientStop { position: 1; color: Qt.rgba(1, 1, 1, 0) }
                }
                PathRectangle { width: bg.width; height: 92; radius: 30 }
            }
        }
        Rectangle {   // the rim
            width: bg.width; height: 92; radius: 30
            color: "transparent"
            border.width: 1
            border.color: Qt.rgba(1, 1, 1, 0.13)
        }
        ParallelAnimation {
            id: glowOn
            NumberAnimation { target: glowPath; property: "alpha"; to: 1; duration: 80 * win.k; easing.type: Easing.OutCubic }
            NumberAnimation { target: glowPath; property: "rad"; from: 48; to: 120; duration: 240 * win.k; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.23, 1, 0.32, 1, 1, 1] }
        }
        NumberAnimation { id: glowOff; target: glowPath; property: "alpha"; to: 0; duration: 260 * win.k; easing.type: Easing.OutCubic }
        function press(item, pt) {
            const p = item.mapToItem(body, pt.x, pt.y);
            glowPath.cx = p.x; glowPath.cy = p.y;
            glowOff.stop(); glowOn.restart();
            win.r.keepRevealed();
        }
        function release() { glowOn.stop(); glowOff.restart() }

        // ---- icons
        Row {
            id: row
            height: 92
            leftPadding: 16; rightPadding: 16
            spacing: 20
            move: Transition {
                enabled: !win.settling
                NumberAnimation { property: "x"; duration: 250 * win.k; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.25, 0.10, 0.25, 1, 1, 1] }
            }
            add: Transition {
                enabled: !win.settling
                NumberAnimation { property: "opacity"; from: 0; to: 1; duration: 220 * win.k; easing.type: Easing.OutCubic }
                NumberAnimation { property: "scale"; from: 0.85; to: 1; duration: 220 * win.k; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.23, 1, 0.32, 1, 1, 1] }
            }

            DockButton {
                anchors.verticalCenter: parent.verticalCenter
                onPressedAt: (pt) => body.press(this, pt)
                onReleased: body.release()
                onTapped: { win.r.revealed = false; win.r.gridOpen = true }
                // all apps: nine dots on a soft square (as the reference dock's drawer button)
                Rectangle {
                    anchors.fill: parent
                    radius: 15
                    color: Qt.rgba(1, 1, 1, 0.16)
                    Grid {
                        anchors.centerIn: parent
                        columns: 3; spacing: 7
                        Repeater {
                            model: 9
                            Rectangle { width: 8; height: 8; radius: 4; color: Qt.rgba(1, 1, 1, 0.88) }
                        }
                    }
                }
            }
            Repeater {
                model: apps.pinned
                AppButton { required property string modelData; required property int index; appId: modelData; pinIndex: index }
            }
            Rectangle {
                visible: win.r.recentShown.length > 0
                anchors.verticalCenter: parent.verticalCenter
                width: 2; height: 22; radius: 1
                color: Qt.rgba(1, 1, 1, 0.6)
            }
            Repeater {
                model: win.r.recentShown
                AppButton { required property string modelData; appId: modelData }
            }
        }
    }

    // the lifted icon and the half it will open in
    Item {
        anchors.fill: parent
        visible: win.lifting
        z: 10
        Rectangle {
            readonly property bool onLeft: win.liftPos.x < win.width / 2
            x: (onLeft ? 0 : win.width / 2) + 12
            y: 40
            width: win.width / 2 - 24
            height: Math.max(0, win.height - 40 - 140)
            radius: 24
            color: Qt.rgba(1, 1, 1, 0.10)
            border.width: 2
            border.color: Qt.rgba(1, 1, 1, 0.45)
            opacity: win.liftPos.y < win.liftLine ? 1 : 0
            Behavior on x { NumberAnimation { duration: 180 * win.k; easing.type: Easing.OutCubic } }
            Behavior on opacity { NumberAnimation { duration: 150 * win.k; easing.type: Easing.OutCubic } }
        }
        Kirigami.Icon {
            width: 72; height: 72
            x: win.liftPos.x - 36
            y: win.liftPos.y - (Screen.height - win.height) - 36
            source: { apps.all; return apps.entry(win.liftApp).icon || "application-x-executable" }
            roundToIconSize: false
        }
    }

    // An app with a window open (Main.qml running: minimized ones count) has a dot under its icon (11-10, Gen5: the
    // dock did not show which apps run). The reference dock has none (rom-report.md); this borrows the nearest
    // dot on that screen, the desktop's selected page indicator point (6 dp, white), centred
    // in the 16 px under the icon. No ring: a 1 px dark one (tried 11-10 for the in-app dock over a white app, light
    // grey there) turned the 6 px dot into a hollow "o"; the bare dot reads on that grey too (sb-bed rundot.sh d3:
    // core 255 on about 200). It sits beside the button, not in it, so the press scale leaves it in place; it fades
    // with the dock's add / remove timing (250 / 200 ms, cubic(.25,.10,.25,1)). (wuji had its own 5 px dot from
    // 11-12; the merge keeps this one, measured on the reference.)
    component AppButton: Item {
        id: app
        property string appId
        property int pinIndex: -1   // pinned: its place in apps.pinned (reorderable); recents: -1
        readonly property var entry: { apps.all; return apps.entry(appId) }   // apps.all: re-read after a rescan
        readonly property bool running: win.r.running[appId] === true
        readonly property bool dragged: pinIndex >= 0 && win.dragFrom === pinIndex
        readonly property bool lifted: dragged || win.liftApp === appId
        // a file dragged over the icon: it grows; dropped: the app opens it (wuji, 11-12)
        property bool dropHover: false
        width: 60
        height: 60
        visible: entry.id !== undefined
        anchors.verticalCenter: parent ? parent.verticalCenter : undefined
        z: lifted ? 1 : 0
        opacity: win.lifting && win.liftApp === appId ? 0.35 : 1   // it is at the finger
        Behavior on opacity { NumberAnimation { duration: 150 * win.k; easing.type: Easing.OutCubic } }
        // lifted for reorder or split-drag, bigger under a dragged file; press scale clears on lift so 1.12 is true 1.12
        scale: lifted ? 1.12 : dropHover ? 1.22 : 1
        Behavior on scale {
            NumberAnimation { duration: 200 * win.k; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.23, 1, 0.32, 1, 1, 1] }
        }
        property real shift: pinIndex >= 0 ? win.shiftOf(pinIndex) : 0
        Behavior on shift {
            NumberAnimation { duration: 200 * win.k; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.25, 0.10, 0.25, 1, 1, 1] }
        }
        transform: Translate { x: app.dragged ? win.dragDx : app.shift }

        DockButton {
            id: btn
            lifted: app.lifted
            onPressedAt: (pt) => body.press(btn, pt)
            onReleased: body.release()
            onTapped: win.r.open(app.appId, win)
            onLongPressed: (pt) => {
                shell.haptic();
                if (app.pinIndex >= 0) win.dragStart(app.pinIndex, pt.x);
                win.liftApp = app.appId;
            }
            Kirigami.Icon {
                anchors.fill: parent
                source: app.entry.icon || "application-x-executable"
                roundToIconSize: false
            }
            // follows the finger after the long press, also once it has left the icon (passive grab): along the dock
            // it reorders (pinned), up out of it it is lifted (wuji 11-13, recents too). It must sit on the button,
            // beside its TapHandler, as in wuji's: the TapHandler (WithinBounds) grabs the point exclusively on press,
            // and the press then goes no further, so a PointHandler on the item around the button never saw it and
            // neither the reorder nor the lift ever started (the merge in dd7df93 had it there; sb-bed liftout.sh, 11-14)
            PointHandler {
                onPointChanged: {
                    if (!active || win.liftApp !== app.appId) return;
                    win.liftMove(point.scenePosition);
                    if (app.dragged && !win.lifting) win.dragMove(point.scenePosition.x);
                }
                onActiveChanged: {
                    if (active) return;
                    // the lift first: a reorder's dragEnd() sets the new list, the dock rebuilds its icons there and
                    // then, this one with them, and nothing of it can be reached after that line ("win is not
                    // defined", liftApp left set; sb-bed 11-14)
                    const dragged = app.dragged;
                    if (win.liftApp === app.appId) win.liftEnd();
                    if (dragged) win.dragEnd();
                }
            }
        }
        // Files dropped on the icon open in that app. Always a copy: a "move" offered by the file manager would delete
        // the original once we accept it. Held over the icon for 600 ms, the app comes up on the right half first and
        // the drag goes on into its window (wuji 11-13; needs the split script's y700-split-next shortcut).
        DropArea {
            id: dropArea
            property bool splitDone
            anchors.fill: parent
            anchors.margins: -10
            onEntered: (drag) => {
                if (!drag.hasUrls) { drag.accepted = false; return }
                app.dropHover = true;
                splitDone = false;
                hoverTimer.restart();
            }
            onExited: { app.dropHover = false; hoverTimer.stop() }
            onDropped: (drop) => {
                app.dropHover = false;
                hoverTimer.stop();
                if (!drop.hasUrls) return;
                drop.accept(Qt.CopyAction);
                win.r.openWith(app.appId, drop.urls.map(u => u.toString()), win, splitDone);
            }
            Timer {
                id: hoverTimer
                interval: 600
                onTriggered: { dropArea.splitDone = true; win.r.splitOpen(app.appId, win) }
            }
        }
        Rectangle {
            x: 27
            y: 65
            width: 6
            height: 6
            radius: 3
            color: "white"
            opacity: app.running ? 1 : 0
            Behavior on opacity {
                NumberAnimation {
                    duration: (app.running ? 250 : 200) * win.k
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: [0.25, 0.10, 0.25, 1, 1, 1]
                }
            }
        }
    }
}
