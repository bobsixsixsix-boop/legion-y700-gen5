// Centered compact translucent floating top pill (Option B):
//   - Used in Tablet Mode during fullscreen games/video (replaces raising the opaque full-width StatusBar)
//   - Used in KDE Desktop Mode via `y700-shellbar --hud-pill` (floats centered at top, clear of KDE's bottom panel)
// Click-through (setInputRects([])), KWin frosted blur behind dark veil, GPU-accelerated frametime sparkline,
// fixed tabular widths (zero horizontal jitter), and fast ease-out entry/exit (180 ms, scale 0.96 -> 1.0).
import QtQuick
import QtQuick.Shapes
import QtQuick.Window
import org.kde.kirigami as Kirigami
import "hud.js" as H

Window {
    id: win
    property bool showPill: false

    readonly property var kv: hud.kv
    readonly property bool mini: hud.mode === "mini"
    readonly property var chg: H.charger(kv)
    readonly property bool narrow: Screen.width < 1100
    readonly property real k: Kirigami.Units.longDuration / 200
    readonly property color dim: Qt.rgba(1, 1, 1, 0.62)
    readonly property bool hasFps: H.has(kv, "fps")
    readonly property bool hasLow1: hasFps && H.has(kv, "fps_1p") && !narrow
    readonly property bool hasSpark: hasFps && H.has(kv, "ft_hist")
    readonly property bool hasMem: H.has(kv, "mem_gb")

    function num(k) { return H.num(kv, k) }
    function has(k) { return H.has(kv, k) }
    function tint(c) { return c === H.BAD ? "#ff7a70" : c === H.GOOD ? "#5fdc7f" : c }

    // Unmap completely once faded out so KWin does zero compositing work when hidden
    visible: showPill || pill.opacity > 0.01
    width: Math.max(120, Math.ceil(row.implicitWidth) + 24)
    height: 28
    color: "transparent"
    flags: Qt.FramelessWindowHint
    title: "y700-hud-pill"

    function sync() {
        if (!visible) return;
        shell.setBlur(win, 0, 0, Math.round(win.width), Math.round(win.height), 14);
        shell.setInputRects(win, []);
    }
    onVisibleChanged: {
        Qt.callLater(sync);
        shell.log("hud pill: " + (visible ? "shown " + hud.mode + " " + Math.round(width) + "x" + height : "hidden"));
    }
    onWidthChanged: Qt.callLater(sync)

    Item {
        id: pill
        anchors.fill: parent
        opacity: win.showPill ? 1 : 0
        scale: win.showPill ? 1.0 : 0.96
        transformOrigin: Item.Top
        Behavior on opacity {
            NumberAnimation {
                duration: Math.round(180 * win.k)
                easing.type: Easing.Bezier
                easing.bezierCurve: [0.23, 1, 0.32, 1, 1, 1]
            }
        }
        Behavior on scale {
            NumberAnimation {
                duration: Math.round(180 * win.k)
                easing.type: Easing.Bezier
                easing.bezierCurve: [0.23, 1, 0.32, 1, 1, 1]
            }
        }

        Rectangle {
            anchors.fill: parent
            radius: 14
            color: Qt.rgba(14 / 255, 15 / 255, 18 / 255, 0.74)
            border.width: 1
            border.color: Qt.rgba(1, 1, 1, 0.14)
        }

        component Lbl: Item {
            id: lc
            property string text
            property string widest: text
            property color color: win.dim
            width: Math.ceil(ltm.advanceWidth); height: 28
            TextMetrics { id: ltm; font: lt.font; text: lc.widest }
            Text {
                id: lt
                anchors.left: lc.left; anchors.verticalCenter: lc.verticalCenter
                text: lc.text; color: lc.color
                font.pixelSize: 12; font.weight: Font.DemiBold
            }
        }
        component Val: Item {
            id: vc
            property string text
            property string widest: text
            property color color: H.INK
            width: Math.ceil(vtm.advanceWidth); height: 28
            TextMetrics { id: vtm; font: vt.font; text: vc.widest }
            Text {
                id: vt
                anchors.right: vc.right; anchors.verticalCenter: vc.verticalCenter
                text: vc.text; color: vc.color
                font.pixelSize: 12; font.weight: Font.DemiBold; font.features: { "tnum": 1 }
            }
        }
        component Gap: Item { width: 4; height: 28 }
        component Sep: Item {
            width: 15; height: 28
            Rectangle { width: 1; height: 10; anchors.centerIn: parent; color: Qt.rgba(1, 1, 1, 0.24) }
        }

        Row {
            id: row
            anchors.centerIn: parent
            height: 28
            spacing: 0

            // ---- FPS / HZ + 1% Low + live frametime sparkline
            Lbl {
                widest: "FPS"
                text: win.hasFps ? "FPS" : "HZ"
                color: win.hasFps && win.kv.fps_src === "game" ? "#8ee6a8" : win.dim
            }
            Gap {}
            Val {
                widest: "888"
                text: win.hasFps ? Math.round(win.num("fps")) : win.has("hz") ? Math.round(win.num("hz")) : "--"
                color: win.hasFps ? win.tint(H.color("fps", win.num("fps"))) : win.has("hz") ? H.INK : win.dim
            }
            Gap { visible: win.hasLow1; width: 6 }
            Lbl { visible: win.hasLow1; text: "1%L"; color: Qt.rgba(1, 1, 1, 0.48) }
            Gap { visible: win.hasLow1; width: 3 }
            Val {
                visible: win.hasLow1
                widest: "888"
                text: Math.round(win.num("fps_1p"))
                color: win.tint(H.color("fps_1p", win.num("fps_1p"), Qt.rgba(1, 1, 1, 0.85)))
            }
            Gap { visible: win.hasSpark; width: 7 }
            Item {
                visible: win.hasSpark
                width: win.mini ? 34 : 44
                height: 28
                Shape {
                    anchors.centerIn: parent
                    width: parent.width
                    height: 14
                    preferredRendererType: Shape.CurveRenderer
                    ShapePath {
                        fillColor: "transparent"
                        strokeWidth: 1.5
                        capStyle: ShapePath.RoundCap
                        joinStyle: ShapePath.RoundJoin
                        strokeColor: win.tint(H.color("fps", win.num("fps"), "#7fe39f"))
                        PathPolyline {
                            path: win.hasSpark ? H.sparkPoints(win.kv.ft_hist, win.mini ? 34 : 44, 14) : []
                        }
                    }
                }
            }

            // ---- CPU / GPU / RAM (full mode only)
            Sep { visible: !win.mini }
            Lbl { visible: !win.mini; text: "CPU" }
            Gap { visible: !win.mini }
            Val { visible: !win.mini; widest: "100%"; text: Math.round(win.num("cpu")) + "%"; color: win.tint(H.color("cpu", win.num("cpu"))) }
            Gap { visible: !win.mini }
            Val { visible: !win.mini; widest: "88°"; text: Math.round(win.num("cpu_c")) + "°"; color: win.tint(H.color("cpu_c", win.num("cpu_c"))) }

            Sep { visible: !win.mini }
            Lbl { visible: !win.mini; text: "GPU" }
            Gap { visible: !win.mini }
            Val { visible: !win.mini; widest: "100%"; text: Math.round(win.num("gpu")) + "%"; color: win.tint(H.color("gpu", win.num("gpu"))) }
            Gap { visible: !win.mini }
            Val { visible: !win.mini; widest: "88°"; text: Math.round(win.num("gpu_c")) + "°"; color: win.tint(H.color("gpu_c", win.num("gpu_c"))) }

            Sep { visible: !win.mini && win.hasMem }
            Lbl { visible: !win.mini && win.hasMem; text: "RAM" }
            Gap { visible: !win.mini && win.hasMem }
            Val {
                visible: !win.mini && win.hasMem
                widest: "88.8G"
                text: win.num("mem_gb").toFixed(1) + "G"
                color: win.tint(H.color("mem_pct", win.num("mem_pct")))
            }

            // ---- Skin temp (always shown; red throttle dot overlaid with zero width shift!)
            Sep {}
            Lbl { text: "机身" }
            Gap {}
            Item {
                width: skinVal.width + 8
                height: 28
                Val {
                    id: skinVal
                    anchors.left: parent.left
                    widest: "88°"
                    text: Math.round(win.num("skin_c")) + "°"
                    color: win.num("thr") !== 0 ? win.tint(H.BAD) : win.tint(H.color("skin_c", win.num("skin_c")))
                }
                Rectangle {
                    visible: win.num("thr") !== 0
                    width: 5; height: 5; radius: 2.5
                    anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                    color: win.tint(H.BAD)
                }
            }

            // ---- Power / charging (always shown)
            Sep {}
            Val {
                widest: "+88.8W"
                text: win.chg.charging
                    ? ("+" + win.chg.batW.toFixed(1) + "W")
                    : (win.chg.pump ? "--" : (win.num("sys_w").toFixed(1) + "W"))
                color: win.chg.charging
                    ? win.tint(H.GOOD)
                    : (win.chg.pump ? win.dim : win.tint(H.color("sys_w", win.num("sys_w"))))
            }
        }
    }
}
