// The status bar (OriginOS pad layout): time on the left, Wi-Fi / Bluetooth / battery on the right, 28 px; with them
// a crescent while do not disturb is on and a keyboard's / mouse's battery while one is connected (11-03, 11-04: the
// Magic Keyboard, the Magic Mouse).
// See-through on the desktop and over the stage manager's backdrop; over an app it is solid (maximized windows start
// under it, the exclusive zone).
// A pull down from it opens the sheets (src/main.cpp Puller): left half = notifications, right half = controls.
// Left of the system icons, the background apps (11-15, src/background.h): a tap on one opens its menu
// (TrayMenu.qml).
// Nothing here animates while idle: the clock wakes once a minute, the icons only when status says so.
import QtQuick
import QtQuick.Shapes
import QtQuick.Window
import org.kde.kirigami as Kirigami

Window {
    id: bar
    required property var shellRoot
    visible: shellRoot.ready
    // no width: anchored left and right, KWin's configure sets it (a Screen.width binding lagged a rotation and
    // left the window at the old 800, so the dock sat off center until the next rotation; wuji 11-14)
    height: 28
    color: "transparent"
    flags: Qt.FramelessWindowHint
    title: "y700-statusbar"
    // every duration here is times k, the system's animation speed (Kirigami's longDuration: 200 ms at 1x)
    readonly property real k: Kirigami.Units.longDuration / 200

    readonly property color ink: "#ffffff"

    Rectangle {
        anchors.fill: parent
        color: "#0e0f12"
        opacity: bar.shellRoot.onDesktop || shell.stage ? 0 : 1   // see-through over the stage's backdrop too
        Behavior on opacity { NumberAnimation { duration: 200 * bar.k; easing.type: Easing.OutCubic } }
    }

    // ---- left: time
    Text {
        id: clock
        x: 22 + bar.shellRoot.shiftX
        anchors.verticalCenter: parent.verticalCenter
        anchors.verticalCenterOffset: bar.shellRoot.shiftY - 1
        color: bar.ink
        font.pixelSize: 14
        font.weight: Font.DemiBold
        font.features: { "tnum": 1 }
        // the sheet shows the big clock; two clocks at once look like a glitch (the mockup does the same)
        opacity: shell.ccOpen ? 0 : 1
        Behavior on opacity { NumberAnimation { duration: 200 * bar.k; easing.type: Easing.OutCubic } }
        text: Qt.formatTime(new Date(), "HH:mm")
    }
    Timer {
        // fire just after each minute turns, nothing in between
        running: bar.visible
        repeat: false
        interval: 1000
        triggeredOnStart: true
        onTriggered: {
            const d = new Date();
            clock.text = Qt.formatTime(d, "HH:mm");
            interval = (60 - d.getSeconds()) * 1000 - d.getMilliseconds() + 50;
            start();
        }
    }

    // ---- the performance line (HudLine.qml): the game numbers while y700-hud-overlay's sampler runs, in an app
    // only; on the desktop they are a widget under the clock (HudWidget.qml)
    HudLine {
        anchors.left: clock.right
        anchors.leftMargin: 22
        anchors.verticalCenter: parent.verticalCenter
        narrow: bar.width < 1200   // upright (1002 wide on the tablet)
        visible: hud.on && !bar.shellRoot.onDesktop && !bar.shellRoot.fullscreenActive
        opacity: clock.opacity   // away with the clock while the sheet is open
    }

    // ---- the background apps (src/background.h; the design of 11-15 the owner approved: 「按你的倾向来，照这个改」):
    // left of the system icons, 20 px from Wi-Fi's slot edge, newest leftmost; a 36 x 28 slot each with the app's own
    // 16 px icon in colour, centred (20 px between icons). The slot under the finger shows a pill (32 x 24, radius 12,
    // grey .46) while pressed and while its menu is up; an app being quit is dimmed (.35) until it is gone.
    // A slot comes in by growing 0 -> 36 (250 ms) as its icon fades in from 0.6 (250 ms, ease-out); it leaves the
    // other way (icon 200 ms, then the slot 250 ms). Slots live in trayModel, not straight on bgApps.keys, so one
    // that goes stays for its leave.
    property string pressedKey: ""
    readonly property string openKey: shellRoot.trayMenuWin ? shellRoot.trayMenuWin.key : ""
    property var trayItems: ({})
    ListModel { id: trayModel }     // {key, leaving}, oldest first
    function readTray() {
        const m = {};
        for (const it of bgApps.items) m[it.key] = it;
        trayItems = m;
    }
    function syncTray() {
        const keys = bgApps.keys;
        for (let i = 0; i < trayModel.count; i++) {
            const gone = keys.indexOf(trayModel.get(i).key) < 0;
            if (gone !== trayModel.get(i).leaving) trayModel.setProperty(i, "leaving", gone);
        }
        for (const k of keys) {
            let found = false;
            for (let i = 0; i < trayModel.count && !found; i++) found = trayModel.get(i).key === k;
            if (!found) trayModel.append({ key: k, leaving: false });
        }
        Qt.callLater(logTray);
    }
    // where each icon's centre will be once the slots have settled (screen x), for the journal and the sb-bed
    // (tests/sbtray.sh taps them from this line): once per app coming or going, and when the system icons move
    function logTray() {
        let x = sysRow.x - 20;
        const l = [];
        for (let i = 0; i < trayModel.count; i++) {
            if (trayModel.get(i).leaving) continue;
            l.push(trayModel.get(i).key + "@" + Math.round(x - 18));
            x -= 36;
        }
        shell.log("statusbar tray: " + l.join(" "));
    }
    function dropSlot(key) {
        for (let i = 0; i < trayModel.count; i++)
            if (trayModel.get(i).key === key && trayModel.get(i).leaving) { trayModel.remove(i); return; }
    }
    // the slot at screen x (the bar sits at the screen's left edge), "" for none; TrayMenu.qml and Main.qml's taps
    function slotAt(x) {
        for (let i = 0; i < trayRep.count; i++) {
            const sl = trayRep.itemAt(i);
            if (!sl || sl.leaving) continue;
            const p = sl.mapToItem(null, 0, 0);
            if (x >= p.x && x < p.x + sl.width) return sl.key;
        }
        return "";
    }
    function slotCentre(key) {
        for (let i = 0; i < trayRep.count; i++) {
            const sl = trayRep.itemAt(i);
            if (sl && sl.key === key) return sl.mapToItem(null, 18, 0).x;
        }
        return -1;
    }
    Connections {
        target: bgApps
        function onItemsChanged() { bar.readTray() }
        function onKeysChanged() { bar.syncTray() }
    }
    Connections {
        target: shell
        function onBarPressed(x, down, strip) { bar.pressedKey = down ? bar.slotAt(x) : "" }
    }
    Component.onCompleted: { readTray(); syncTray() }

    Row {
        id: trayRow
        anchors.right: sysRow.left
        anchors.rightMargin: 20
        y: bar.shellRoot.shiftY
        height: 28
        layoutDirection: Qt.RightToLeft
        Repeater {
            id: trayRep
            model: trayModel
            delegate: Item {
                id: slot
                required property string key
                required property bool leaving
                readonly property var item: bar.trayItems[key] || ({})
                readonly property bool lit: !leaving && (bar.pressedKey === key || bar.openKey === key)
                width: 0
                height: 28
                clip: true
                Component.onCompleted: arrive.start()
                onLeavingChanged: {
                    if (leaving) { arrive.stop(); leave.start(); }
                    else { leave.stop(); arrive.start(); }   // back while it was leaving
                }
                ParallelAnimation {
                    id: arrive
                    NumberAnimation {
                        target: slot; property: "width"; to: 36; duration: 250 * bar.k
                        easing.type: Easing.BezierSpline; easing.bezierCurve: [0.25, 0.1, 0.25, 1, 1, 1]
                    }
                    NumberAnimation {
                        target: icon; property: "opacity"; to: 1; duration: 250 * bar.k
                        easing.type: Easing.BezierSpline; easing.bezierCurve: [0.23, 1, 0.32, 1, 1, 1]
                    }
                    NumberAnimation {
                        target: icon; property: "scale"; to: 1; duration: 250 * bar.k
                        easing.type: Easing.BezierSpline; easing.bezierCurve: [0.23, 1, 0.32, 1, 1, 1]
                    }
                }
                SequentialAnimation {
                    id: leave
                    ParallelAnimation {
                        NumberAnimation {
                            target: icon; property: "opacity"; to: 0; duration: 150 * bar.k
                            easing.type: Easing.OutCubic
                        }
                        NumberAnimation {
                            target: icon; property: "scale"; to: 0.92; duration: 150 * bar.k
                            easing.type: Easing.BezierSpline; easing.bezierCurve: [0.23, 1, 0.32, 1, 1, 1]
                        }
                        NumberAnimation {
                            target: slot; property: "width"; to: 0; duration: 200 * bar.k
                            easing.type: Easing.BezierSpline; easing.bezierCurve: [0.23, 1, 0.32, 1, 1, 1]
                        }
                    }
                    ScriptAction { script: bar.dropSlot(slot.key) }
                }
                Rectangle {
                    x: 2; y: 2
                    width: 32; height: 24; radius: 12
                    color: Qt.rgba(100 / 255, 100 / 255, 100 / 255, 0.46)
                    opacity: slot.lit ? 1 : 0
                    Behavior on opacity {
                        NumberAnimation { duration: 150 * bar.k; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.25, 0.1, 0.25, 1, 1, 1] }
                    }
                }
                Item {
                    id: icon
                    x: 10; y: 5         // centre 13: the system icons' line (verticalCenterOffset -1)
                    width: 16; height: 16
                    opacity: 0; scale: 0.6
                    Item {
                        anchors.fill: parent
                        opacity: slot.item.quitting ? 0.35 : 1
                        Behavior on opacity {
                            NumberAnimation { duration: 200 * bar.k; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.25, 0.1, 0.25, 1, 1, 1] }
                        }
                        // a tray item's own icon (src/tray.cpp renders it); synchronous and uncached as the control
                        // centre's tiles (TrayTile.qml says why): each new icon is a new url, swapped in place
                        Image {
                            id: img
                            anchors.fill: parent
                            visible: slot.item.kind === "sni" && status === Image.Ready
                            source: slot.item.kind === "sni" ? (slot.item.icon || "") : ""
                            sourceSize: Qt.size(16, 16)
                            fillMode: Image.PreserveAspectFit
                            asynchronous: false
                            cache: false
                        }
                        // an app without a window: its desktop file's icon, as the dock draws it
                        Kirigami.Icon {
                            anchors.fill: parent
                            visible: slot.item.kind === "app"
                            source: slot.item.kind === "app" ? (slot.item.icon || "application-x-executable") : ""
                            roundToIconSize: false
                        }
                        // a tray item without any icon: its name's first character in a disc
                        Rectangle {
                            anchors.fill: parent
                            radius: 8
                            visible: slot.item.kind === "sni" && img.status !== Image.Ready
                            color: Qt.rgba(1, 1, 1, 0.14)
                            Text {
                                anchors.centerIn: parent
                                text: { const l = slot.item.label || ""; return l === "" ? "?" : String.fromCodePoint(l.codePointAt(0)).toUpperCase(); }
                                color: bar.ink
                                font.pixelSize: 10
                                font.weight: Font.DemiBold
                            }
                        }
                    }
                }
            }
        }
    }

    // ---- right: do not disturb, Wi-Fi, Bluetooth, the keyboard's and the mouse's battery, battery
    Row {
        id: sysRow
        onXChanged: if (trayModel.count > 0) Qt.callLater(bar.logTray)
        anchors.right: parent.right
        anchors.rightMargin: 22 - bar.shellRoot.shiftX
        anchors.verticalCenter: parent.verticalCenter
        anchors.verticalCenterOffset: bar.shellRoot.shiftY - 1
        spacing: 12

        // do not disturb (Banners.qml dnd; fn+F6 on the Magic Keyboard): a crescent
        Item {
            visible: !!bar.shellRoot.bannerWin && bar.shellRoot.bannerWin.dnd
            width: 15; height: 15
            anchors.verticalCenter: parent.verticalCenter
            Shape {
                width: 24; height: 24
                scale: 15 / 24
                transformOrigin: Item.TopLeft
                preferredRendererType: Shape.CurveRenderer
                ShapePath {
                    strokeColor: "transparent"; fillColor: bar.ink
                    PathSvg { path: "M21 12.8A9 9 0 1 1 11.2 3A7 7 0 0 0 21 12.8z" }
                }
            }
        }

        // Wi-Fi: three arcs and a dot (24-unit drawing scaled to 17 px); arcs above the strength are dim
        Item {
            visible: sysStatus.wifi >= 0
            width: 17; height: 17
            anchors.verticalCenter: parent.verticalCenter
            Shape {
                width: 24; height: 24
                scale: 17 / 24
                transformOrigin: Item.TopLeft
                preferredRendererType: Shape.CurveRenderer
                ShapePath {
                    strokeColor: Qt.rgba(1, 1, 1, sysStatus.wifi >= 4 ? 1 : 0.35)
                    strokeWidth: 2.1; fillColor: "transparent"; capStyle: ShapePath.RoundCap
                    PathSvg { path: "M2.5 9a14 14 0 0 1 19 0" }
                }
                ShapePath {
                    strokeColor: Qt.rgba(1, 1, 1, sysStatus.wifi >= 3 ? 1 : 0.35)
                    strokeWidth: 2.1; fillColor: "transparent"; capStyle: ShapePath.RoundCap
                    PathSvg { path: "M5.5 12.3a9.5 9.5 0 0 1 13 0" }
                }
                ShapePath {
                    strokeColor: Qt.rgba(1, 1, 1, sysStatus.wifi >= 2 ? 1 : 0.35)
                    strokeWidth: 2.1; fillColor: "transparent"; capStyle: ShapePath.RoundCap
                    PathSvg { path: "M8.6 15.5a5 5 0 0 1 6.8 0" }
                }
                ShapePath {
                    strokeColor: "transparent"
                    fillColor: Qt.rgba(1, 1, 1, sysStatus.wifi >= 1 ? 1 : 0.35)
                    PathAngleArc { centerX: 12; centerY: 19; radiusX: 1.4; radiusY: 1.4; startAngle: 0; sweepAngle: 360 }
                }
            }
        }
        // wired (USB / Ethernet): a small plug-like glyph is enough, the tablet is rarely on a cable
        Text {
            visible: sysStatus.wired
            anchors.verticalCenter: parent.verticalCenter
            color: bar.ink; font.pixelSize: 12; font.weight: Font.DemiBold
            text: "有线"
        }
        // Bluetooth rune; a dot under it when something is connected
        Item {
            visible: sysStatus.bt > 0
            width: 16; height: 17
            anchors.verticalCenter: parent.verticalCenter
            Shape {
                width: 24; height: 24
                scale: 16 / 24
                transformOrigin: Item.TopLeft
                preferredRendererType: Shape.CurveRenderer
                ShapePath {
                    strokeColor: bar.ink; strokeWidth: 2.2; fillColor: "transparent"
                    capStyle: ShapePath.RoundCap; joinStyle: ShapePath.RoundJoin
                    PathSvg { path: "M7 7l10 10-5 4V3l5 4L7 17" }
                }
            }
            Rectangle {
                visible: sysStatus.bt === 2
                width: 3; height: 3; radius: 1.5
                color: bar.ink
                anchors.horizontalCenter: parent.horizontalCenter
                y: 16
            }
        }
        // the keyboard's battery (a Bluetooth keyboard that reports one: the Magic Keyboard), then its number;
        // green on the cable, red at 15 and under as the tablet's own
        Row {
            id: kbdBattery
            visible: sysStatus.kbdBattery >= 0
            spacing: 5
            anchors.verticalCenter: parent.verticalCenter
            readonly property color tint: sysStatus.kbdCharging ? "#34c759" : sysStatus.kbdBattery <= 15 ? "#ff3b30" : bar.ink
            Rectangle {   // a keyboard: the outline, two rows of keys, the space bar
                width: 19; height: 13; radius: 3
                anchors.verticalCenter: parent.verticalCenter
                color: "transparent"
                border.width: 1.5
                border.color: kbdBattery.tint
                Repeater {
                    model: 8
                    Rectangle {
                        required property int index
                        x: 3.5 + (index % 4) * 3.3
                        y: 3 + Math.floor(index / 4) * 2.8
                        width: 1.6; height: 1.6; radius: 0.4
                        color: kbdBattery.tint
                    }
                }
                Rectangle { x: 6; y: 9; width: 7; height: 1.5; radius: 0.75; color: kbdBattery.tint }
            }
            Text {
                anchors.verticalCenter: parent.verticalCenter
                color: kbdBattery.tint
                font.pixelSize: 13
                font.weight: Font.DemiBold
                font.features: { "tnum": 1 }
                text: sysStatus.kbdBattery
            }
        }
        // the mouse's battery (the Magic Mouse), the same way
        Row {
            id: mouseBattery
            visible: sysStatus.mouseBattery >= 0
            spacing: 5
            anchors.verticalCenter: parent.verticalCenter
            readonly property color tint: sysStatus.mouseCharging ? "#34c759" : sysStatus.mouseBattery <= 15 ? "#ff3b30" : bar.ink
            Rectangle {   // a mouse: the body, the line between its two buttons
                width: 10; height: 15; radius: 5
                anchors.verticalCenter: parent.verticalCenter
                color: "transparent"
                border.width: 1.5
                border.color: mouseBattery.tint
                Rectangle { x: 4.25; y: 2.5; width: 1.5; height: 4; radius: 0.75; color: mouseBattery.tint }
            }
            Text {
                anchors.verticalCenter: parent.verticalCenter
                color: mouseBattery.tint
                font.pixelSize: 13
                font.weight: Font.DemiBold
                font.features: { "tnum": 1 }
                text: sysStatus.mouseBattery
            }
        }
        // Bluetooth headphones / headset battery (AirPods Pro, BT27)
        Row {
            id: audioBattery
            visible: sysStatus.audioBattery >= 0
            spacing: 5
            anchors.verticalCenter: parent.verticalCenter
            readonly property color tint: sysStatus.audioCharging ? "#34c759" : sysStatus.audioBattery <= 15 ? "#ff3b30" : bar.ink
            Item {
                width: 15; height: 15
                anchors.verticalCenter: parent.verticalCenter
                Shape {
                    width: 24; height: 24
                    scale: 15 / 24
                    transformOrigin: Item.TopLeft
                    preferredRendererType: Shape.CurveRenderer
                    ShapePath {
                        strokeColor: audioBattery.tint; strokeWidth: 2.2; fillColor: "transparent"
                        capStyle: ShapePath.RoundCap; joinStyle: ShapePath.RoundJoin
                        PathSvg { path: "M4 14v-2a8 8 0 0 1 16 0v2" }
                    }
                    ShapePath {
                        strokeColor: audioBattery.tint; strokeWidth: 2.0; fillColor: audioBattery.tint
                        joinStyle: ShapePath.RoundJoin
                        PathSvg { path: "M3 15a2 2 0 0 1 2-2h1.5v7H5a2 2 0 0 1-2-2v-3zM21 15a2 2 0 0 0-2-2h-1.5v7H19a2 2 0 0 0 2-2v-3z" }
                    }
                }
            }
            Text {
                anchors.verticalCenter: parent.verticalCenter
                color: audioBattery.tint
                font.pixelSize: 13
                font.weight: Font.DemiBold
                font.features: { "tnum": 1 }
                text: sysStatus.audioBattery
            }
        }
        // Bluetooth gamepad battery (Xbox Wireless Controller)
        Row {
            id: padBattery
            visible: sysStatus.padBattery >= 0
            spacing: 5
            anchors.verticalCenter: parent.verticalCenter
            readonly property color tint: sysStatus.padCharging ? "#34c759" : sysStatus.padBattery <= 15 ? "#ff3b30" : bar.ink
            Item {
                width: 18; height: 15
                anchors.verticalCenter: parent.verticalCenter
                Shape {
                    width: 24; height: 24
                    scale: 18 / 24
                    transformOrigin: Item.TopLeft
                    preferredRendererType: Shape.CurveRenderer
                    ShapePath {
                        strokeColor: padBattery.tint; strokeWidth: 2.0; fillColor: "transparent"
                        capStyle: ShapePath.RoundCap; joinStyle: ShapePath.RoundJoin
                        PathSvg { path: "M6 6h12a4 4 0 0 1 3.9 4.8l-1 5A2.8 2.8 0 0 1 18.2 18a2.5 2.5 0 0 1-2-.9L14.5 15h-5L7.8 17.1a2.5 2.5 0 0 1-2 .9 2.8 2.8 0 0 1-2.7-2.2l-1-5A4 4 0 0 1 6 6z" }
                    }
                    ShapePath {
                        strokeColor: padBattery.tint; strokeWidth: 1.8; fillColor: "transparent"
                        capStyle: ShapePath.RoundCap
                        PathSvg { path: "M6.5 10.5h3M8 9v3" }
                    }
                    ShapePath {
                        strokeColor: "transparent"; fillColor: padBattery.tint
                        PathAngleArc { centerX: 15.3; centerY: 11.4; radiusX: 1.1; radiusY: 1.1; startAngle: 0; sweepAngle: 360 }
                    }
                    ShapePath {
                        strokeColor: "transparent"; fillColor: padBattery.tint
                        PathAngleArc { centerX: 17.5; centerY: 9.8; radiusX: 1.1; radiusY: 1.1; startAngle: 0; sweepAngle: 360 }
                    }
                }
            }
            Text {
                anchors.verticalCenter: parent.verticalCenter
                color: padBattery.tint
                font.pixelSize: 13
                font.weight: Font.DemiBold
                font.features: { "tnum": 1 }
                text: sysStatus.padBattery
            }
        }
        // battery: cell + level, then the number (vivo puts the number next to the cell)
        Row {
            visible: sysStatus.battery >= 0
            spacing: 5
            anchors.verticalCenter: parent.verticalCenter
            Item {
                width: 28; height: 12
                anchors.verticalCenter: parent.verticalCenter
                Rectangle {
                    id: cell
                    width: 24; height: 12; radius: 3.5
                    color: "transparent"
                    border.width: 1.5
                    border.color: Qt.rgba(1, 1, 1, 0.8)
                    Rectangle {
                        x: 2.5; y: 2.5
                        height: parent.height - 5
                        width: Math.max(1.5, (parent.width - 5) * Math.max(0, sysStatus.battery) / 100)
                        radius: 1.5
                        color: sysStatus.charging ? "#34c759" : sysStatus.battery <= 15 ? "#ff3b30" : bar.ink
                    }
                }
                Rectangle {
                    x: 25; y: 4
                    width: 2; height: 4; radius: 1
                    color: Qt.rgba(1, 1, 1, 0.8)
                }
            }
            Text {
                anchors.verticalCenter: parent.verticalCenter
                color: bar.ink
                font.pixelSize: 13
                font.weight: Font.DemiBold
                font.features: { "tnum": 1 }
                text: sysStatus.battery
            }
        }
    }
}
