.pragma library
// Shared rules for HudLine.qml (tablet windowed status bar), HudWidget.qml (tablet desktop 3x3 card),
// and HudPill.qml (centered compact floating top pill for fullscreen games & KDE Desktop Mode).

var INK = "#ffffff";
var WARN = "#ffcc00";
var BAD = "#ff453a";
var GOOD = "#34c759";

var T = {
    fps: [45, 28, true],
    fps_1p: [35, 20, true],
    cpu: [80, 95],
    cpu_c: [85, 95],
    gpu: [85, 97],
    gpu_mhz: [800, 650, true],
    gpu_c: [80, 90],
    mem_pct: [82, 92],
    skin_c: [50, 56],
    sys_w: [12, 16]
};

function num(kv, k) { var v = parseFloat(kv[k]); return isNaN(v) ? 0 : v; }
function has(kv, k) { return kv[k] !== undefined && kv[k] !== ""; }

function level(k, v) {
    var t = T[k];
    if (!t) return 0;
    if (t[2]) return v <= t[1] ? 2 : v <= t[0] ? 1 : 0;
    return v >= t[1] ? 2 : v >= t[0] ? 1 : 0;
}

function color(k, v, fine) {
    var l = level(k, v);
    return l === 2 ? BAD : l === 1 ? WARN : (fine === undefined ? INK : fine);
}

function speed(b) {
    var k = b / 1024, m = b / 1048576;
    if (k < 999.5) return [String(Math.round(k)), "K"];
    if (m < 9.95) return [m.toFixed(1), "M"];
    return [String(Math.round(m)), "M"];
}

function charger(kv) {
    var on = kv.on === "1";
    var hasRate = has(kv, "bat_w");
    var batW = hasRate ? num(kv, "bat_w") : 0;
    var charging = on && hasRate && batW > 0.5;
    return {
        on: on,
        batW: batW,
        charging: charging,
        pump: charging && !has(kv, "in_w"),
        showRate: on && hasRate && Math.abs(batW) >= 0.5,
        showVolt: on && has(kv, "in_v") && num(kv, "in_v") > 0.5
    };
}

// Parse comma-separated tenths-of-ms frametime history into normalized polyline points [{x, y}] inside (w x h).
// Higher y on screen = slower frametime (downward spike) OR upward spike: here higher spike = slower frame (bottom = fast 8ms, top = slow 45ms).
function sparkPoints(histStr, w, h) {
    if (!histStr) return [];
    var parts = histStr.split(",");
    var vals = [];
    for (var i = 0; i < parts.length; i++) {
        var v = parseInt(parts[i], 10);
        if (!isNaN(v) && v > 0) vals.push(v / 10.0);
    }
    if (vals.length < 2) return [];
    var lo = 8.0, hi = 45.0;
    for (var j = 0; j < vals.length; j++) {
        if (vals[j] > hi) hi = Math.min(vals[j], 100.0);
    }
    var span = Math.max(hi - lo, 10.0);
    var out = [];
    var step = w / Math.max(vals.length - 1, 1);
    for (var k = 0; k < vals.length; k++) {
        var norm = Math.max(0, Math.min(1, (vals[k] - lo) / span));
        out.push(Qt.point(k * step, h - 1 - norm * (h - 2)));
    }
    return out;
}
