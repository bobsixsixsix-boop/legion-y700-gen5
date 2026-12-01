// Status bar inline performance line for windowed apps in Tablet Mode (fullscreen games use HudPill.qml instead).
// Zero horizontal jitter: fixed-width FPS/HZ label cell, compact 15 px separators, red throttle indicator dot
// overlaid on SKIN without shifting right-side cells, plus RAM and 1% Low in landscape full mode.
import QtQuick
import "hud.js" as H

Row {
    id: line
    height: 28
    spacing: 0
    onWidthChanged: if (visible) shell.log("hud line: " + Math.round(width) + " px wide")
    onVisibleChanged: if (visible) shell.log("hud line: " + Math.round(width) + " px wide")

    readonly property var kv: hud.kv
    readonly property bool mini: hud.mode === "mini"
    property bool narrow: false
    readonly property bool net: !mini && has("net_rx") && has("net_tx")
    readonly property bool hasFps: has("fps")
    readonly property bool hasLow1: hasFps && has("fps_1p") && !mini && !narrow
    readonly property bool hasMem: !mini && !narrow && has("mem_gb")
    readonly property color dim: Qt.rgba(1, 1, 1, 0.55)
    readonly property var chg: H.charger(kv)

    function num(k) { return H.num(kv, k) }
    function has(k) { return H.has(kv, k) }
    function rate(b) { const s = H.speed(b); return s[0] + s[1] + "/s" }

    component Lbl: Item {
        id: lc
        property string text
        property string widest: text
        property color color: line.dim
        width: Math.ceil(ltm.advanceWidth); height: 28
        TextMetrics { id: ltm; font: lt.font; text: lc.widest }
        Text {
            id: lt
            anchors.left: lc.left; anchors.verticalCenter: lc.verticalCenter
            text: lc.text; color: lc.color
            font.pixelSize: 13; font.weight: Font.DemiBold
        }
    }
    component Val: Item {
        id: cell
        property string text
        property string widest: text
        property color color: H.INK
        width: Math.ceil(tm.advanceWidth); height: 28
        TextMetrics { id: tm; font: t.font; text: cell.widest }
        Text {
            id: t
            anchors.right: cell.right; anchors.verticalCenter: cell.verticalCenter
            text: cell.text; color: cell.color
            font.pixelSize: 13; font.weight: Font.DemiBold; font.features: { "tnum": 1 }
        }
    }
    component Gap: Item { width: 4; height: 28 }
    component Sep: Item {
        width: 15; height: 28
        Rectangle { width: 1; height: 10; anchors.centerIn: parent; color: Qt.rgba(1, 1, 1, 0.26) }
    }

    // ---- rate: fixed-width label prevents FPS <-> HZ jitter
    Lbl {
        widest: "FPS"
        text: line.hasFps ? "FPS" : "HZ"
        color: line.hasFps && line.kv.fps_src === "game" ? "#8ee6a8" : line.dim
    }
    Gap {}
    Val {
        widest: "888"
        text: line.hasFps ? Math.round(line.num("fps")) : line.has("hz") ? Math.round(line.num("hz")) : "--"
        color: line.hasFps ? H.color("fps", line.num("fps")) : line.has("hz") ? H.INK : line.dim
    }
    Gap { visible: line.hasLow1; width: 6 }
    Lbl { visible: line.hasLow1; text: "1%L"; color: Qt.rgba(1, 1, 1, 0.45) }
    Gap { visible: line.hasLow1; width: 3 }
    Val {
        visible: line.hasLow1
        widest: "888"
        text: Math.round(line.num("fps_1p"))
        color: H.color("fps_1p", line.num("fps_1p"), Qt.rgba(1, 1, 1, 0.85))
    }

    // ---- CPU / GPU / RAM / SKIN: full step only
    Sep { visible: !line.mini }
    Lbl { visible: !line.mini; text: "CPU" }
    Gap { visible: !line.mini }
    Val { visible: !line.mini; widest: "100%"; text: Math.round(line.num("cpu")) + "%"; color: H.color("cpu", line.num("cpu")) }
    Gap { visible: !line.mini && !line.narrow }
    Val { visible: !line.mini && !line.narrow; widest: "8888MHz"; text: Math.round(line.num("cpu_mhz")) + "MHz" }
    Gap { visible: !line.mini }
    Val { visible: !line.mini; widest: "88°C"; text: Math.round(line.num("cpu_c")) + "°C"; color: H.color("cpu_c", line.num("cpu_c")) }

    Sep { visible: !line.mini }
    Lbl { visible: !line.mini; text: "GPU" }
    Gap { visible: !line.mini }
    Val { visible: !line.mini; widest: "100%"; text: Math.round(line.num("gpu")) + "%"; color: H.color("gpu", line.num("gpu")) }
    Gap { visible: !line.mini && !line.narrow }
    Val {
        visible: !line.mini && !line.narrow; widest: "8888MHz"; text: Math.round(line.num("gpu_mhz")) + "MHz"
        color: line.num("gpu") >= 50 ? H.color("gpu_mhz", line.num("gpu_mhz")) : H.INK
    }
    Gap { visible: !line.mini }
    Val { visible: !line.mini; widest: "88°C"; text: Math.round(line.num("gpu_c")) + "°C"; color: H.color("gpu_c", line.num("gpu_c")) }

    Sep { visible: line.hasMem }
    Lbl { visible: line.hasMem; text: "RAM" }
    Gap { visible: line.hasMem }
    Val {
        visible: line.hasMem
        widest: "88.8G"
        text: line.num("mem_gb").toFixed(1) + "G"
        color: H.color("mem_pct", line.num("mem_pct"))
    }

    Sep { visible: !line.mini }
    Lbl { visible: !line.mini; text: "SKIN" }
    Gap { visible: !line.mini }
    Item {
        visible: !line.mini
        width: skinVal.width + 8
        height: 28
        Val {
            id: skinVal
            anchors.left: parent.left
            widest: "88°C"
            text: Math.round(line.num("skin_c")) + "°C"
            color: line.num("thr") !== 0 ? H.BAD : H.color("skin_c", line.num("skin_c"))
        }
        Rectangle {
            visible: line.num("thr") !== 0
            width: 5; height: 5; radius: 2.5
            anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
            color: H.BAD
        }
    }

    // ---- network: full step only
    Sep { visible: line.net }
    Lbl { visible: line.net; text: "↓" }
    Gap { visible: line.net }
    Val { visible: line.net; widest: "888K/s"; text: line.rate(line.num("net_rx")) }
    Gap { visible: line.net; width: 8 }
    Lbl { visible: line.net; text: "↑" }
    Gap { visible: line.net }
    Val { visible: line.net; widest: "888K/s"; text: line.rate(line.num("net_tx")) }

    // ---- battery rate (on the charger) and power
    Sep { visible: line.chg.showRate }
    Lbl { visible: line.chg.showRate; text: "BAT" }
    Gap { visible: line.chg.showRate }
    Val {
        visible: line.chg.showRate; widest: "+88.8W"
        text: (line.chg.batW > 0 ? "+" : "") + line.chg.batW.toFixed(1) + "W"
        color: line.chg.batW > 0 ? H.GOOD : H.BAD
    }
    Sep {}
    Lbl { text: line.chg.charging ? "IN" : "PWR" }
    Gap {}
    Val {
        widest: "88.8W"
        text: line.chg.pump ? "--" : line.chg.charging ? line.num("in_w").toFixed(1) + "W" : line.num("sys_w").toFixed(1) + "W"
        color: line.chg.pump ? line.dim : line.chg.charging ? H.INK : H.color("sys_w", line.num("sys_w"))
    }
    Gap { visible: line.chg.showVolt && !line.narrow }
    Val {
        visible: line.chg.showVolt && !line.narrow; widest: "88.8V"
        text: line.num("in_v").toFixed(1) + "V"; color: line.num("in_v") < 6 ? H.WARN : H.INK
    }
    Gap { visible: line.chg.showVolt && !line.narrow && line.has("adapter") }
    Lbl { visible: line.chg.showVolt && !line.narrow && line.has("adapter"); text: line.kv.adapter || "" }
}
