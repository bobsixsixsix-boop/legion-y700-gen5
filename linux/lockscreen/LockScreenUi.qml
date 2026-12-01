// Gen5 lock screen (2026-11-18). Replaces Plasma's LockScreenUi.qml for the lock screen only: install.sh copies
// Plasma's lockscreen package unchanged and puts this file on top. Design: linux/design/lockscreen-mockup-20261118.html
// (the owner's go-ahead 11-18). Built on wuji's desktop/lockscreen/LockScreenUi.qml in Y700-linux (11-13).
// Why: Plasma's own hides the password prompt on the touch release (MouseArea.onExited) and leans on the input
// method, which on the lock screen is the stock fcitx5-osk; and it offers 切换用户, which on Gen5 starts a second
// greeter on the session's own VT and leaves the screen stuck (11-17 14:15, README「熄屏不锁屏」坑 3).
//   idle:     clock + 「上滑解锁」. Tap or swipe up -> password.
//   password: dots + our own keyboard (no text field, so no input method ever comes up); hardware keys work too.
//             Back to idle on ⌄, Esc, a swipe down above the keyboard, or 30 s untouched with nothing typed.
// No fingerprint or NFC on Gen5: nothing here asks for one. The kde-fingerprint / kde-smartcard PAM stacks fail at
// once (pam_fprintd / pam_sss are not installed); those failures are ignored and never retried - wuji's version
// restarts the fingerprint run every 500 ms, which here would spin for as long as the screen stays locked.
// Talking to kscreenlocker 6.6 (greeter/pamauthenticators.cpp, pamauthenticator.cpp; read 11-18):
//   startAuthenticating() does nothing while a run is going on, so calling it again is harmless. respond() with no
//   password prompt waiting is dropped without a word, so 解锁 pressed before the prompt came is held (queued) and
//   answered when promptForSecretChanged arrives. After a wrong password pam_unix asks for a 2 s fail delay, which
//   kscreenlocker does not sleep out but reports (loginFailedDelayStarted) and enforces: a new run inside it fails at
//   once ("too soon"). So the next run starts only after that delay (3 s, Plasma's own wait, if it was not reported),
//   and a failure we never answered (too soon, or anything else) shows nothing and just starts again later. There is
//   no graceLocked property (wuji's version reads one; it is undefined): the keyboard's 1.5 s rest is our own timer.
// Numbers: vivo SystemUI keyguard resources at 1 dp = 4/3 px (the rule y700-osk uses), times u for other screens;
// the keyboard is y700-osk's portrait layout and glass-dark colours plus a row of digits.
import QtQuick
import QtQuick.Effects
import QtQuick.Shapes
import org.kde.kirigami as Kirigami

Item {
    id: ui
    property string pw: ""
    property bool pwMode: false
    property string msg: ""
    property int shift: 0              // 0 off, 1 the next letter only, 2 locked
    property double lastShift: 0
    property bool sym: false
    property bool sym2: false
    property date now: new Date()
    property bool asked: false         // a password prompt is waiting for our answer
    property bool answered: false      // the typed password went out; waiting for the verdict
    property bool queued: false        // 解锁 came before the prompt: answer as soon as it comes
    property int failDelay: 0          // ms, PAM's fail delay reported for the run that just failed
    property bool testing: false       // tests/tst_lockscreen.qml: no Qt.quit() on success
    signal unlocked()
    readonly property bool locked: rest.running || answered
    readonly property bool portrait: height >= width
    readonly property real u: Math.max(0.8, Math.min(1.25, Math.min(width, height) / 1003))
    readonly property real k: Kirigami.Units.longDuration / 200      // the system's animation speed
    readonly property bool soft: GraphicsInfo.api === GraphicsInfo.Software
    readonly property var easeOut: [0.23, 1, 0.32, 1, 1, 1]
    readonly property var drawer: [0.32, 0.72, 0, 1, 1, 1]

    readonly property color cInk: Qt.rgba(1, 1, 1, .90)          // vivo_bouncer_text_color_normal #e6ffffff
    readonly property color cInk2: Qt.rgba(1, 1, 1, .60)
    readonly property color cField: Qt.rgba(1, 1, 1, .25)        // vivo_keyguard_btn_bg_color #40ffffff
    readonly property color cMat: Qt.rgba(22 / 255, 24 / 255, 30 / 255, .80)   // y700-osk glass-dark
    readonly property color cHair: Qt.rgba(1, 1, 1, .10)
    readonly property color cKey: Qt.rgba(1, 1, 1, .18)
    readonly property color cKeyP: Qt.rgba(1, 1, 1, .28)
    readonly property color cFn: Qt.rgba(1, 1, 1, .09)
    readonly property color cFnP: Qt.rgba(1, 1, 1, .18)
    readonly property color cAcc: "#2e6bf6"
    readonly property color cAccP: "#5486f8"
    readonly property color cAccLip: Qt.rgba(12 / 255, 50 / 255, 98 / 255, .60)
    readonly property color cLip: Qt.rgba(0, 0, 0, .30)
    readonly property color cEdge: Qt.rgba(1, 1, 1, .07)
    readonly property color cDanger: "#ff453a"
    readonly property string fontName: "Noto Sans CJK SC"

    // Key slots on y700-osk's 640-wide portrait canvas (key 56, pitch 64, rows 52 apart, key height 46). Both layers
    // share every slot's place, so switching layers or case only relabels the keys (no delegate is rebuilt under a
    // finger). The rows of ten start at 4 so they sit centred.
    function row(s, x0, r) { const o = []; for (let i = 0; i < s.length; i++) o.push({ ch: s[i], x: x0 + 64 * i, w: 56, r: r }); return o }
    function tail(a, b) {
        return [{ k: "del", x: 548, w: 84, r: 3, fn: true },
                { k: "layer", label: a, x: 8, w: 84, r: 4, fn: true }, { ch: b, x: 100, w: 59, r: 4 },
                { ch: " ", k: "space", x: 167, w: 239, r: 4 }, { ch: ".", x: 414, w: 59, r: 4 },
                { k: "hide", x: 481, w: 59, r: 4, fn: true }, { k: "enter", label: "解锁", x: 548, w: 84, r: 4, acc: true }]
    }
    readonly property var abcKeys: row("1234567890", 4, 0).concat(row("qwertyuiop", 4, 1), row("asdfghjkl", 36, 2),
        [{ k: "shift", x: 8, w: 84, r: 3, fn: true }], row("zxcvbnm", 100, 3), tail("?123", "@"))
    readonly property var symKeys: row("1234567890", 4, 0).concat(row("!@#$%^&*()", 4, 1), row("-_=+[]{};", 36, 2),
        [{ k: "sym2", label: "1/2", x: 8, w: 84, r: 3, fn: true }], row("'\",?/\\|", 100, 3), tail("ABC", ":"))
    readonly property var sym2Keys: row("1234567890", 4, 0).concat(row("~`<>[]{}\\|", 4, 1), row("!@#$%^&*;", 36, 2),
        [{ k: "sym2", label: "2/2", x: 8, w: 84, r: 3, fn: true }], row("-_=+'\"?", 100, 3), tail("ABC", ":"))
    readonly property var rowTop: [4, 56, 108, 160, 212]

    function auth() { if (!retry.running) authenticator.startAuthenticating() }
    function showPw() {
        if (pwMode) return;
        pwMode = true; msg = ""; idle.restart();
        auth();
    }
    function hidePw() { pwMode = false; pw = ""; msg = ""; shift = 0; sym = false; sym2 = false; queued = false; idle.stop(); shake.stop(); shakeX.x = 0 }
    function add(c) { if (locked) return; queued = false; pw += c; msg = ""; idle.restart() }
    function type(c) {
        if (shift && c >= "a" && c <= "z") c = c.toUpperCase();
        add(c);
        if (shift === 1) shift = 0;
    }
    function back() { if (locked) return; queued = false; pw = pw.slice(0, -1); msg = ""; idle.restart() }
    function submit() {
        if (locked || answered || pw.length === 0) return;
        idle.restart();
        if (asked) answer(); else { queued = true; auth() }
    }
    function answer() { asked = false; queued = false; answered = true; answerGuard.restart(); authenticator.respond(pw) }
    function press(d) {
        if (d.k === "hide") { hidePw(); return; }
        if (d.k === "shift") {
            const t = Date.now();
            shift = shift === 2 ? 0 : (shift === 1 && t - lastShift < 320) ? 2 : shift === 1 ? 0 : 1;
            lastShift = t;
        } else if (d.k === "layer") { sym = !sym; sym2 = false; }
        else if (d.k === "sym2") sym2 = !sym2;
        else if (d.k === "enter") submit();
        else if (d.k === "del") back();
        else type(d.ch);
        idle.restart();
    }
    function keyItem(i) { return keyRep.itemAt(i) }    // tests

    Connections {
        target: authenticator
        function onPromptForSecretChanged() {
            const hasPrompt = (typeof authenticator.promptForSecret === "string")
                ? authenticator.promptForSecret.length > 0 : true;
            ui.asked = hasPrompt;
            if (hasPrompt && ui.queued && ui.pw.length > 0 && !ui.answered && !ui.locked)
                ui.answer();
        }
        function onLoginFailedDelayStarted(what, auth, usec) { if (what == 0) ui.failDelay = usec / 1000 }
        function onFailed(kind, auth) {
            if (kind != 0) return;      // fingerprint / smartcard stacks (Plasma's own test): not on Gen5
            ui.asked = false;
            answerGuard.stop();
            if (ui.answered) {
                ui.answered = false;
                ui.msg = "密码错误";
                shake.restart();
                rest.restart();
            }
            retry.interval = ui.failDelay > 0 ? Math.max(1500, ui.failDelay + 150) : 3000;
            ui.failDelay = 0;
            retry.restart();
        }
        function onErrorMessageChanged() { if (authenticator.errorMessage) ui.msg = authenticator.errorMessage }
        function onInfoMessageChanged() { if (authenticator.infoMessage) ui.msg = authenticator.infoMessage }
        // Plasma's own quits only when hadPrompt; here a run starts only once someone is at the screen
        function onSucceeded() { answerGuard.stop(); ui.answered = false; ui.unlocked(); if (!ui.testing) Qt.quit() }
    }
    Connections {
        target: root
        function onClearPassword() { ui.pw = "" }
    }
    Component.onCompleted: forceActiveFocus()

    Timer { id: rest; objectName: "rest"; interval: 1500 }      // the keyboard rests after a wrong password
    Timer { id: answerGuard; objectName: "answerGuard"; interval: 15000; onTriggered: if (ui.answered) { ui.answered = false; ui.asked = false; ui.msg = "认证超时，请重试"; ui.auth() } }
    Timer { id: retry; objectName: "retry"; onTriggered: authenticator.startAuthenticating() }
    Timer { id: idle; objectName: "idle"; interval: 30000; onTriggered: if (ui.pw.length === 0) ui.hidePw(); else restart() }
    // the clock wakes once a minute, on the minute
    Timer {
        running: true; interval: 1000
        onTriggered: {
            ui.now = new Date();
            interval = 60000 - ui.now.getSeconds() * 1000 - ui.now.getMilliseconds() + 20;
            restart();
        }
    }

    focus: true
    Keys.onPressed: (e) => {
        e.accepted = true;
        if (e.key === Qt.Key_Escape) { hidePw(); return; }
        if (!pwMode) showPw();
        idle.restart();
        if (e.key === Qt.Key_Backspace) back();
        else if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter) submit();
        else if (e.text.length === 1 && e.text.charCodeAt(0) >= 32) add(e.text);
    }

    // ---------------- background: Plasma's wallpaper, blurred and dimmed under the password page
    MultiEffect {
        anchors.fill: parent
        source: typeof wallpaper !== "undefined" ? wallpaper : null
        blurEnabled: true; blurMax: 64; blur: 1.0
        autoPaddingEnabled: false       // clamp at the edges instead of fading them into the sharp wallpaper
        opacity: ui.pwMode ? 1 : 0
        visible: opacity > 0 && source !== null && !ui.soft
        Behavior on opacity { NumberAnimation { duration: 250 * ui.k; easing.type: Easing.OutQuad } }
    }
    Rectangle {
        anchors.fill: parent
        color: "black"
        opacity: ui.pwMode ? 0.32 : 0
        visible: opacity > 0
        Behavior on opacity { NumberAnimation { duration: 250 * ui.k; easing.type: Easing.OutQuad } }
    }

    // ---------------- idle: clock + 「上滑解锁」
    Item {
        id: idleLayer
        anchors.fill: parent
        property real slide: ui.pwMode ? -120 * ui.u : 0      // vivo security_shift_animation_translation 120 dp
        property real drag: 0                                  // follows an upward swipe
        Behavior on slide { NumberAnimation { duration: 250 * ui.k; easing.type: Easing.BezierSpline; easing.bezierCurve: ui.easeOut } }
        Behavior on drag { enabled: !swipeUp.active; NumberAnimation { duration: 200 * ui.k; easing.type: Easing.BezierSpline; easing.bezierCurve: ui.easeOut } }
        opacity: ui.pwMode ? 0 : 1
        visible: opacity > 0
        enabled: !ui.pwMode
        onVisibleChanged: if (!visible) drag = 0
        Behavior on opacity { NumberAnimation { duration: 250 * ui.k; easing.type: Easing.BezierSpline; easing.bezierCurve: ui.easeOut } }

        Column {
            id: clockCol
            anchors.horizontalCenter: parent.horizontalCenter
            y: (ui.portrait ? 152 : 125) * ui.u + idleLayer.slide + idleLayer.drag * 0.5   // vivo_keyguard_time_grid_pad_top_space 114 / 94 dp
            opacity: 1 + idleLayer.drag / (360 * ui.u)
            spacing: 13 * ui.u                                  // vivo_keyguard_s7_date_margin_top 10 dp
            layer.enabled: !ui.soft
            layer.effect: MultiEffect { shadowEnabled: true; shadowColor: "#b2000000"; shadowBlur: 0.35; shadowVerticalOffset: 1 }
            // every Text here gets the draft's line box (CSS line-height: 1 for the clock, 1.6 elsewhere) with the
            // glyphs centred in it, as a browser does, so the lines land where they do in the draft
            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                height: 177 * ui.u; verticalAlignment: Text.AlignVCenter
                text: Qt.formatTime(ui.now, "hh:mm")
                color: ui.cInk; font.family: ui.fontName; font.weight: Font.Light
                font.pixelSize: 177 * ui.u                      // vivo_keyguard_s7_time_text_size 132.8 dp (sw736dp)
                font.letterSpacing: 1 * ui.u
                font.features: { "tnum": 1 }
            }
            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                height: 28 * 1.6 * ui.u; verticalAlignment: Text.AlignVCenter
                text: Qt.formatDate(ui.now, "M月d日 ") + ["星期日", "星期一", "星期二", "星期三", "星期四", "星期五", "星期六"][ui.now.getDay()]
                color: ui.cInk; font.family: ui.fontName
                font.pixelSize: 28 * ui.u                       // vivo_keyguard_date_size_origin_zh 21 sp
            }
        }

        Column {
            id: hint
            anchors.horizontalCenter: parent.horizontalCenter
            y: parent.height - 80 * ui.u - height + idleLayer.slide * 0.5 + idleLayer.drag * 0.8   // keyguard_security_view_bottom_margin 60 dp
            opacity: 1 + idleLayer.drag / (160 * ui.u)
            spacing: 6 * ui.u
            layer.enabled: !ui.soft
            layer.effect: MultiEffect { shadowEnabled: true; shadowColor: "#b2000000"; shadowBlur: 0.35; shadowVerticalOffset: 1 }
            Icon { anchors.horizontalCenter: parent.horizontalCenter; size: 30 * ui.u; colour: ui.cInk2; width1: 1.8; p1: "M 6 15 L 12 9 L 18 15" }
            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                height: 24 * 1.6 * ui.u; verticalAlignment: Text.AlignVCenter
                text: "上滑解锁"
                color: ui.cInk2; font.family: ui.fontName; font.pixelSize: 24 * ui.u   // vivo_keyguard_date_size_center 18 sp
            }
        }

        TapHandler { onTapped: ui.showPw() }
        DragHandler {
            id: swipeUp
            target: null
            xAxis.enabled: false
            onActiveTranslationChanged: if (active) idleLayer.drag = Math.max(-240 * ui.u, Math.min(0, activeTranslation.y))
            onActiveChanged: if (!active) {
                if (idleLayer.drag < -60 * ui.u) ui.showPw();
                else idleLayer.drag = 0;
            }
        }
    }

    // ---------------- password: title, dots, message
    Item {
        id: pwLayer
        anchors.fill: parent
        property real slide: ui.pwMode ? 0 : 120 * ui.u        // vivo_keyguard_pin_view_trans_y_entry 120 dp
        property real dy: 0
        Behavior on dy { enabled: !swipeDown.active; NumberAnimation { duration: 200 * ui.k; easing.type: Easing.BezierSpline; easing.bezierCurve: ui.easeOut } }
        Behavior on slide { NumberAnimation { duration: 250 * ui.k; easing.type: Easing.BezierSpline; easing.bezierCurve: ui.easeOut } }
        opacity: ui.pwMode ? Math.max(0.25, 1 - Math.max(0, dy) / (260 * ui.u)) : 0
        visible: opacity > 0
        enabled: ui.pwMode
        Behavior on opacity { NumberAnimation { duration: 250 * ui.k; easing.type: Easing.BezierSpline; easing.bezierCurve: ui.easeOut } }

        // taps on the empty part only keep the page open; a swipe down above the keyboard goes back to the clock.
        // The swipe lives on a strip that ends at the keyboard: a handler under the keyboard would still see a swipe
        // that starts on it (Qt 6 hands a press to the handlers under an item that took it; a MouseArea there does
        // not stop them - tests/tst_lockscreen.qml test_02)
        TapHandler { onTapped: idle.restart() }
        Item {
            width: parent.width; height: ui.height - kb.height
            DragHandler {
                id: swipeDown
                target: null
                xAxis.enabled: false
                onActiveTranslationChanged: if (active) pwLayer.dy = Math.max(0, Math.min(200 * ui.u, activeTranslation.y))
                onActiveChanged: if (!active) { if (pwLayer.dy > 80 * ui.u) ui.hidePw(); pwLayer.dy = 0 }
            }
        }

        Column {
            id: group
            objectName: "group"
            anchors.horizontalCenter: parent.horizontalCenter
            // the draft's place on Gen5's 1002 x 1600; on a shorter screen it stays clear of the keyboard
            y: Math.max(0, Math.min((ui.portrait ? 470 : 190) * ui.u, ui.height - kb.height - height - 16 * ui.u)) + pwLayer.slide + pwLayer.dy * 0.6
            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                height: 27 * 1.6 * ui.u; verticalAlignment: Text.AlignVCenter
                text: "输入密码"
                color: ui.cInk; font.family: ui.fontName
                font.pixelSize: 27 * ui.u                       // vivo_keyguard_pin_keyboard_security_message_title_textsize 20 sp
            }
            Item { width: 1; height: 24 * ui.u }
            Rectangle {
                id: field
                anchors.horizontalCenter: parent.horizontalCenter
                width: 368 * ui.u; height: 75 * ui.u            // keyguard_password_field 276 x 56 dp
                radius: height / 2
                color: ui.cField
                border.width: ui.msg ? 1.5 : 0; border.color: ui.cDanger
                transform: Translate { id: shakeX }
                Row {
                    anchors.centerIn: parent
                    spacing: 11 * ui.u                          // password_char_padding 8 dp
                    Repeater {
                        model: Math.min(ui.pw.length, 14)
                        Rectangle { width: 12 * ui.u; height: width; radius: width / 2; color: ui.cInk }   // password_dot_size 9 dp
                    }
                }
                Rectangle {
                    anchors.centerIn: parent
                    visible: ui.pw.length === 0 && !ui.locked
                    width: 2; height: 30 * ui.u; radius: 1
                    color: ui.cInk; opacity: 0.7
                }
            }
            Item { width: 1; height: 16 * ui.u }
            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                height: 19 * 1.6 * ui.u; verticalAlignment: Text.AlignVCenter
                text: ui.msg || (ui.shift === 2 ? "大写锁定已开" : "")
                color: ui.msg ? ui.cDanger : ui.cInk2
                font.family: ui.fontName
                font.pixelSize: 19 * ui.u                       // ..._security_message_area_textsize 14 sp
            }
        }
    }

    SequentialAnimation {
        id: shake
        NumberAnimation { target: shakeX; property: "x"; to: -14 * ui.u; duration: 60 * ui.k; easing.type: Easing.InOutQuad }
        NumberAnimation { target: shakeX; property: "x"; to: 12 * ui.u; duration: 60 * ui.k; easing.type: Easing.InOutQuad }
        NumberAnimation { target: shakeX; property: "x"; to: -8 * ui.u; duration: 60 * ui.k; easing.type: Easing.InOutQuad }
        NumberAnimation { target: shakeX; property: "x"; to: 5 * ui.u; duration: 60 * ui.k; easing.type: Easing.InOutQuad }
        NumberAnimation { target: shakeX; property: "x"; to: 0; duration: 60 * ui.k; easing.type: Easing.InOutQuad }
        ScriptAction { script: ui.pw = "" }
    }

    // ---------------- keyboard: y700-osk portrait geometry, full width (centred, 1002 wide, in landscape)
    Rectangle {
        id: kb
        objectName: "kb"
        readonly property real sx: width / 640
        readonly property real sy: 301 / 206 * ui.u
        width: ui.portrait ? ui.width : Math.min(ui.width, 1002 * ui.u)
        height: (12 + 16) * ui.u + 262 * sy
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        color: ui.cMat
        topLeftRadius: 20 * ui.u; topRightRadius: 20 * ui.u
        visible: kbSlide.y < height
        transform: Translate {
            id: kbSlide
            y: ui.pwMode ? pwLayer.dy * 0.6 : kb.height
            Behavior on y { enabled: !swipeDown.active; NumberAnimation { duration: 260 * ui.k; easing.type: Easing.BezierSpline; easing.bezierCurve: ui.drawer } }
        }
        Rectangle { x: 20 * ui.u; width: parent.width - 40 * ui.u; height: 1; color: ui.cHair }

        Item {
            id: grid
            y: 12 * ui.u
            width: parent.width; height: 262 * kb.sy
            enabled: !ui.locked
            opacity: ui.locked ? 0.45 : 1
            Behavior on opacity { NumberAnimation { duration: 150 * ui.k } }
            Repeater {
                id: keyRep
                model: ui.abcKeys.length
                Key {}
            }
        }
    }

    component Key: Item {
        id: key
        required property int index
        readonly property var d: (ui.sym ? (ui.sym2 ? ui.sym2Keys : ui.symKeys) : ui.abcKeys)[index]
        readonly property bool up: ui.shift > 0 && !ui.sym && d.ch !== undefined && d.ch >= "a" && d.ch <= "z"
        readonly property bool down: tap.pressed
        x: d.x * kb.sx; y: ui.rowTop[d.r] * kb.sy
        width: d.w * kb.sx; height: 46 * kb.sy
        Rectangle { y: 1; width: parent.width; height: parent.height; radius: 6 * ui.u; color: key.d.acc ? ui.cAccLip : ui.cLip }
        Rectangle {
            width: parent.width; height: parent.height; radius: 6 * ui.u
            color: key.d.acc ? (key.down ? ui.cAccP : ui.cAcc) : key.d.fn ? (key.down ? ui.cFnP : ui.cFn) : (key.down ? ui.cKeyP : ui.cKey)
            Behavior on color { enabled: !key.down; ColorAnimation { duration: 80; easing.type: Easing.Linear } }
            Rectangle { visible: !key.d.acc && !key.down; x: parent.radius; width: parent.width - 2 * parent.radius; height: 1; color: ui.cEdge }
        }
        Text {
            anchors.centerIn: parent
            visible: !key.d.k || key.d.k === "layer" || key.d.k === "sym2" || key.d.k === "enter"
            text: key.d.label || (key.up ? key.d.ch.toUpperCase() : key.d.ch) || ""
            color: key.d.acc ? "white" : ui.cInk
            font.family: ui.fontName
            font.weight: key.d.acc ? Font.Medium : Font.Normal
            font.pixelSize: (key.d.acc ? 21 : key.d.fn ? 19 : key.up ? 24 : 25) * ui.u
        }
        Icon {
            anchors.centerIn: parent
            visible: key.d.k === "shift" || key.d.k === "del" || key.d.k === "hide"
            size: 32 * ui.u
            colour: ui.cInk
            fill1: key.d.k === "shift" && ui.shift > 0
            width1: key.d.k === "hide" ? 1.8 : 1.7
            p1: key.d.k === "shift" ? (ui.shift === 2 ? "M 12 3.5 L 4.5 11 L 8.5 11 L 8.5 16 L 15.5 16 L 15.5 11 L 19.5 11 Z"
                                                      : "M 12 4.5 L 4.5 12 L 8.5 12 L 8.5 19 L 15.5 19 L 15.5 12 L 19.5 12 Z")
              : key.d.k === "del" ? "M 9 5.5 L 19.5 5.5 Q 20.5 5.5 20.5 6.5 L 20.5 17.5 Q 20.5 18.5 19.5 18.5 L 9 18.5 L 3.5 12 Z"
              : "M 6.5 9.5 L 12 15 L 17.5 9.5"
            p2: key.d.k === "del" ? "M 12 9.5 L 17 14.5 M 17 9.5 L 12 14.5"
              : key.d.k === "shift" && ui.shift === 2 ? "M 8.5 19.5 L 15.5 19.5" : ""
        }
        TapHandler {
            id: tap
            // Expand hit area into the 8x6 inter-key gutters so fast typing does not drop taps
            margin: 3 * ui.u
            readonly property bool releaseOnly: key.d.k === "hide" || key.d.k === "enter"
            gesturePolicy: releaseOnly ? TapHandler.ReleaseWithinBounds : TapHandler.WithinBounds
            // Character / modifier keys act on press like y700-osk; destructive hide & submit act on release-in-bounds
            onPressedChanged: if (pressed) {
                if (!releaseOnly) ui.press(key.d)
                if (key.d.k === "del") rep.start()
            } else rep.stop()
            onTapped: if (releaseOnly) ui.press(key.d)
        }
        Timer {
            id: rep; interval: 450; repeat: true
            onTriggered: { interval = 70; ui.back() }
            onRunningChanged: if (!running) interval = 450
        }
    }

    // a 24-unit line icon (stroke 1.7 like the design draft), p2 an optional second stroke-only path
    component Icon: Item {
        id: ic
        property real size: 32
        property color colour: "white"
        property real width1: 1.7
        property bool fill1: false
        property string p1: ""
        property string p2: ""
        width: size; height: size
        Shape {
            width: 24; height: 24
            scale: ic.size / 24
            transformOrigin: Item.TopLeft
            preferredRendererType: Shape.CurveRenderer
            ShapePath {
                strokeColor: ic.colour; strokeWidth: ic.width1
                fillColor: ic.fill1 ? ic.colour : "transparent"
                joinStyle: ShapePath.RoundJoin; capStyle: ShapePath.RoundCap
                PathSvg { path: ic.p1 }
            }
            ShapePath {
                strokeColor: ic.p2 ? ic.colour : "transparent"; strokeWidth: ic.width1
                fillColor: "transparent"
                joinStyle: ShapePath.RoundJoin; capStyle: ShapePath.RoundCap
                PathSvg { path: ic.p2 || "M 0 0" }
            }
        }
    }
}
