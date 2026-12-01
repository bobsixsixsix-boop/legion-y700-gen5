// Symmetrical 3x3 desktop performance widget for Tablet Mode:
//   Row 1 (mini + full): FPS/Hz (with 1%L tag in game) | Whole-device draw | Battery / Charging
//   Row 2 (full):        Skin temp (降频 tag if THR)    | CPU temp + load%  | GPU temp + load%
//   Row 3 (full):        Download speed                | RAM (GB + %)      | Upload speed
import QtQuick
import QtQuick.Window
import "hud.js" as H

Window {
    id: win
    required property var shellRoot
    readonly property var r: shellRoot
    readonly property var kv: hud.kv
    readonly property bool mini: hud.mode === "mini"
    readonly property var chg: H.charger(kv)

    readonly property int pad: 16
    readonly property int padB: 17
    readonly property int labBase: 11
    readonly property int valBase: 42
    readonly property int pitch: 61
    readonly property int gapX: 20
    readonly property int radius: 16
    readonly property color dim: Qt.rgba(1, 1, 1, 0.74)
    readonly property color loadInk: Qt.rgba(1, 1, 1, 0.9)

    function tint(c) { return c === H.BAD ? "#ff847a" : c === H.GOOD ? "#5fdc7f" : c }
    function num(k) { return H.num(kv, k) }
    function has(k) { return H.has(kv, k) }

    FontMetrics { id: fLab; font.pixelSize: 13; font.weight: Font.DemiBold; font.features: { "tnum": 1 } }
    FontMetrics { id: fBig; font.pixelSize: 26; font.weight: Font.DemiBold; font.features: { "tnum": 1 } }
    FontMetrics { id: fUnit; font.pixelSize: 14; font.weight: Font.DemiBold }
    function readW(v, u) { return fBig.advanceWidth(v) + (u ? 3 + fUnit.advanceWidth(u) : 0) }
    readonly property int w0: Math.ceil(Math.max(readW("120", "FPS"), readW("56", "°C"),
                                                 fLab.advanceWidth("帧率") + 6 + fLab.advanceWidth("1%L 120"),
                                                 fLab.advanceWidth("机身 降频"), readW("888", "MB/s")))
    readonly property int w1: Math.ceil(Math.max(readW("18.8", "W"), readW("99", "°C"), readW("14.8", "G"),
                                                 fLab.advanceWidth("整机功耗"),
                                                 fLab.advanceWidth("CPU") + 6 + fLab.advanceWidth("100 %"),
                                                 fLab.advanceWidth("内存") + 6 + fLab.advanceWidth("100 %")))
    readonly property int w2: Math.ceil(Math.max(readW("+21.4", "W"), readW("100", "%"), readW("99", "°C"),
                                                 fLab.advanceWidth("供电不足"), fLab.advanceWidth("GPU") + 6 + fLab.advanceWidth("100 %"),
                                                 readW("888", "MB/s")))

    width: pad * 2 + Math.max(w0, w2) * 2 + gapX * 2 + w1
    height: pad + 2 * pitch + valBase + padB
    color: "transparent"
    flags: Qt.FramelessWindowHint
    title: "y700-hud-widget"
    visible: r.ready && hud.on && r.onDesktop

    function sync() {
        if (!visible) return;
        shell.setBlur(win, 0, 0, Math.round(card.width), Math.round(card.height), radius);
        shell.setInputRects(win, []);
    }
    onVisibleChanged: {
        Qt.callLater(sync);
        shell.log("hud widget: " + (visible ? "shown " + hud.mode + " " + cardSize() : "hidden"));
    }
    function cardSize() { return Math.round(card.width) + "x" + Math.round(card.height) }
    function logSize() { if (visible) shell.log("hud widget: " + hud.mode + " " + cardSize()) }

    readonly property var batt: {
        const pct = has("bat_pct") ? String(Math.round(num("bat_pct"))) : "—";
        if (!chg.on) return { label: "电池", value: pct, unit: has("bat_pct") ? "%" : "", color: H.INK };
        if (chg.charging) return { label: chg.batW >= 10 ? "快充" : "充电", value: "+" + chg.batW.toFixed(1), unit: "W", color: tint(H.GOOD) };
        if (chg.showRate) return { label: "供电不足", value: "−" + (-chg.batW).toFixed(1), unit: "W", color: H.INK };
        return { label: num("bat_pct") >= 99 ? "已充满" : "插电", value: pct, unit: has("bat_pct") ? "%" : "", color: H.INK };
    }
    readonly property var rx: has("net_rx") ? H.speed(num("net_rx")) : null
    readonly property var tx: has("net_tx") ? H.speed(num("net_tx")) : null

    Item {
        id: card
        width: win.width
        height: win.mini ? win.pad + win.valBase + win.padB : win.height
        onWidthChanged: { Qt.callLater(win.sync); Qt.callLater(win.logSize) }
        onHeightChanged: { Qt.callLater(win.sync); Qt.callLater(win.logSize) }

        Rectangle {
            anchors.fill: parent
            radius: win.radius
            color: Qt.rgba(14 / 255, 14 / 255, 16 / 255, 0.64)
            border.width: 1
            border.color: Qt.rgba(1, 1, 1, 0.10)
        }

        // ---- row 1: rate | power | battery
        Cell {
            col: 0; row: 0
            label: win.has("fps") ? "帧率" : "刷新率"
            tag: win.has("fps") && win.has("fps_1p") ? ("1%L " + Math.round(win.num("fps_1p"))) : ""
            tagColor: win.has("fps_1p") ? win.tint(H.color("fps_1p", win.num("fps_1p"), win.loadInk)) : win.loadInk
            value: win.has("fps") ? Math.round(win.num("fps")) : win.has("hz") ? Math.round(win.num("hz")) : "—"
            unit: win.has("fps") ? "FPS" : win.has("hz") ? "Hz" : ""
            valueColor: win.has("fps") ? win.tint(H.color("fps", win.num("fps"))) : win.has("hz") ? H.INK : win.dim
        }
        Cell {
            col: 1; row: 0
            label: "整机功耗"
            value: win.has("sys_w") ? win.num("sys_w").toFixed(1) : "—"
            unit: win.has("sys_w") ? "W" : ""
            valueColor: win.has("sys_w") ? win.tint(H.color("sys_w", win.num("sys_w"))) : win.dim
        }
        Cell {
            col: 2; row: 0
            label: win.batt.label; value: win.batt.value; unit: win.batt.unit; valueColor: win.batt.color
        }

        // ---- row 2: skin | CPU | GPU
        Cell {
            col: 0; row: 1; visible: !win.mini
            label: "机身"
            tag: win.num("thr") !== 0 ? "降频" : ""; tagColor: win.tint(H.BAD)
            value: Math.round(win.num("skin_c")); unit: "°C"
            valueColor: win.tint(H.color("skin_c", win.num("skin_c")))
        }
        Cell {
            col: 1; row: 1; visible: !win.mini
            label: "CPU"; tag: Math.round(win.num("cpu")) + " %"
            value: Math.round(win.num("cpu_c")); unit: "°C"
            valueColor: win.tint(H.color("cpu_c", win.num("cpu_c")))
        }
        Cell {
            col: 2; row: 1; visible: !win.mini
            label: "GPU"; tag: Math.round(win.num("gpu")) + " %"
            value: Math.round(win.num("gpu_c")); unit: "°C"
            valueColor: win.tint(H.color("gpu_c", win.num("gpu_c")))
        }

        // ---- row 3: download | RAM | upload (symmetrical 3x3)
        Cell {
            col: 0; row: 2; visible: !win.mini
            label: "下载"
            value: win.rx ? win.rx[0] : "—"; unit: win.rx ? win.rx[1] + "B/s" : ""
            valueColor: win.rx ? H.INK : win.dim
        }
        Cell {
            col: 1; row: 2; visible: !win.mini
            label: "内存"
            tag: win.has("mem_pct") ? (Math.round(win.num("mem_pct")) + " %") : ""
            value: win.has("mem_gb") ? win.num("mem_gb").toFixed(1) : "—"
            unit: win.has("mem_gb") ? "G" : ""
            valueColor: win.has("mem_pct") ? win.tint(H.color("mem_pct", win.num("mem_pct"))) : win.dim
        }
        Cell {
            col: 2; row: 2; visible: !win.mini
            label: "上传"
            value: win.tx ? win.tx[0] : "—"; unit: win.tx ? win.tx[1] + "B/s" : ""
            valueColor: win.tx ? H.INK : win.dim
        }
    }

    component Cell: Item {
        id: cell
        property int col
        property int row
        property string label
        property string tag
        property color tagColor: win.loadInk
        property string value
        property string unit
        property color valueColor: H.INK
        x: 0
        y: win.pad + row * win.pitch
        width: card.width
        height: win.valBase
        readonly property int labW: Math.ceil(lab.implicitWidth) + (tag ? 6 + Math.ceil(tg.implicitWidth) : 0)
        readonly property int readW: Math.ceil(big.implicitWidth) + (unit ? 3 + Math.ceil(u.implicitWidth) : 0)
        function place(w) {
            return col === 0 ? win.pad : col === 2 ? card.width - win.pad - w : Math.round((card.width - w) / 2);
        }
        Text {
            id: lab
            x: cell.place(cell.labW)
            y: Math.round(win.labBase - baselineOffset)
            text: cell.label
            color: win.dim
            font.pixelSize: 13; font.weight: Font.DemiBold
        }
        Text {
            id: tg
            visible: cell.tag !== ""
            x: lab.x + Math.ceil(lab.implicitWidth) + 6
            y: Math.round(win.labBase - baselineOffset)
            text: cell.tag
            color: cell.tagColor
            font.pixelSize: 13; font.weight: Font.DemiBold; font.features: { "tnum": 1 }
        }
        Text {
            id: big
            x: cell.place(cell.readW)
            y: Math.round(win.valBase - baselineOffset)
            text: cell.value
            color: cell.valueColor
            font.pixelSize: 26; font.weight: Font.DemiBold; font.features: { "tnum": 1 }
        }
        Text {
            id: u
            visible: cell.unit !== ""
            x: big.x + Math.ceil(big.implicitWidth) + 3
            y: Math.round(win.valBase - baselineOffset)
            text: cell.unit
            color: win.dim
            font.pixelSize: 14; font.weight: Font.DemiBold
        }
    }
}
