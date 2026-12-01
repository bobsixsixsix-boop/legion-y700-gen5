// LockScreenUi.qml on its own: tests/lockscreen-test.sh copies it next to this file and runs qmltestrunner on the
// offscreen platform (nothing on the screen, no PAM, the session untouched). This file stands in for what
// kscreenlocker_greet gives it: `root` (Plasma's LockScreen.qml: clearPassword), `authenticator` (a stub that counts
// startAuthenticating() and records respond(), its signals fired by hand as kscreenlocker 6.6 would) and `wallpaper`.
// What it holds the lock screen to:
//   a tap or a swipe up opens the password page and starts a run; Esc, ⌄, a swipe down above the keyboard and 30 s
//   untouched with nothing typed go back; a swipe on the keyboard does not
//   keys type on the press, ⇧ once / twice = one capital / caps lock, ?123 symbols, ⌫ held repeats, hardware keys
//   解锁 before the prompt is held and answered when the prompt comes; never respond() without a prompt
//   a wrong password: 密码错误, dots gone, keyboard resting 1.5 s, next run after PAM's fail delay (3 s if none)
//   a failure nobody answered (too soon) and fingerprint/smartcard failures (kind != 0) show nothing
//   errorMessage / infoMessage shown; succeeded -> unlocked; root.clearPassword() clears
//   both orientations: every key inside the keyboard, the rows of ten centred, the password block above the keyboard
import QtQuick
import QtTest

Item {
    id: root
    width: 1002; height: 1600
    signal clearPassword()

    Rectangle {
        id: wallpaper
        anchors.fill: parent
        gradient: Gradient { GradientStop { position: 0; color: "#345" } GradientStop { position: 1; color: "#a76" } }
    }

    QtObject {
        id: authenticator
        property string errorMessage: ""
        property string infoMessage: ""
        property string promptForSecret: ""
        property int starts: 0
        property int responds: 0
        property string last: ""
        signal failed(int kind, var auth)
        signal succeeded()
        signal loginFailedDelayStarted(int what, var auth, int usec)
        function startAuthenticating() { starts++ }
        function respond(p) { responds++; last = p; promptForSecret = "" }
    }

    LockScreenUi { id: ui; anchors.fill: parent; testing: true }

    SignalSpy { id: unlockSpy; target: ui; signalName: "unlocked" }

    TestCase {
        name: "LockScreen"
        when: windowShown

        readonly property int settle: 300 * ui.k + 60       // the slowest page animation, and a frame or two
        function t(n) { return findChild(ui, n) }
        function idx(name) {
            const a = ui.abcKeys
            for (let i = 0; i < a.length; i++) if (a[i].k === name || (!a[i].k && a[i].ch === name)) return i
            return -1
        }
        function tap(name) {
            const it = ui.keyItem(idx(name))
            verify(it, "no key " + name)
            mouseClick(it, it.width / 2, it.height / 2)
        }
        function open() {
            mouseClick(ui, ui.width / 2, ui.height * 0.4)
            wait(settle)
            verify(ui.pwMode, "a tap opens the password page")
        }
        function swipe(x, y0, y1) {
            mousePress(ui, x, y0)
            for (let i = 1; i <= 8; i++) mouseMove(ui, x, y0 + (y1 - y0) * i / 8, 10, Qt.LeftButton)
            mouseRelease(ui, x, y1)
            wait(settle)
        }

        function init() {
            ui.hidePw()
            t("rest").stop(); t("retry").stop()
            ui.asked = false; ui.answered = false; ui.queued = false; ui.failDelay = 0
            authenticator.starts = 0; authenticator.responds = 0; authenticator.last = ""
            authenticator.errorMessage = ""; authenticator.infoMessage = ""; authenticator.promptForSecret = ""
            root.width = 1002; root.height = 1600
            unlockSpy.clear()
            wait(settle)
            ui.forceActiveFocus()
        }

        function test_00_speed() {
            console.log("LOCK k=" + ui.k)
            verify(ui.k >= 0 && ui.k <= 2)
        }

        function test_01_idle() {
            verify(!ui.pwMode)
            verify(!t("kb").visible, "no keyboard on the clock page")
            compare(authenticator.starts, 0, "nothing asks PAM until someone is at the screen")
        }

        function test_02_open_and_close() {
            open()
            compare(authenticator.starts, 1)
            verify(t("kb").visible)
            tap("hide")
            wait(settle)
            verify(!ui.pwMode, "⌄ goes back")
            swipe(ui.width / 2, 1300, 1100)
            verify(ui.pwMode, "a swipe up opens")
            compare(authenticator.starts, 2, "every opening asks (kscreenlocker ignores it while a run is on)")
            const kb = t("kb")
            swipe(ui.width / 2, kb.y + 6, kb.y + 200)
            verify(ui.pwMode, "a swipe down on the keyboard leaves the page alone")
            swipe(ui.width / 2, 200, 400)
            verify(!ui.pwMode, "a swipe down above the keyboard goes back")
            swipe(ui.width / 2, 1300, 1270)
            verify(!ui.pwMode, "a short swipe up is not enough")
        }

        function test_03_typing() {
            open()
            tap("q"); tap("w")
            compare(ui.pw, "qw", "keys type")
            tap("shift"); tap("e"); tap("r")
            compare(ui.pw, "qwEr", "⇧ once: one capital")
            wait(350)
            tap("shift"); tap("shift")
            compare(ui.shift, 2, "⇧ twice quickly: caps lock")
            tap("a"); tap("b"); tap("1")
            compare(ui.pw, "qwErAB1")
            compare(ui.shift, 2, "caps lock stays")
            tap("shift")
            compare(ui.shift, 0)
            tap("layer")
            verify(ui.sym)
            tap("q")                                    // the slot of q is ! on the symbol layer
            compare(ui.pw, "qwErAB1!")
            tap("layer"); tap("space")
            compare(ui.pw, "qwErAB1! ")
            compare(authenticator.responds, 0)
        }

        function test_04_delete() {
            open()
            ui.pw = "abcdefgh"
            tap("del")
            compare(ui.pw, "abcdefg")
            const d = ui.keyItem(idx("del"))
            mousePress(d, d.width / 2, d.height / 2)
            wait(620)
            mouseRelease(d, d.width / 2, d.height / 2)
            const n = ui.pw.length
            verify(n >= 2 && n <= 5, "⌫ held 620 ms: one, then repeats after 450 ms every 70 ms (left " + n + ")")
            wait(200)
            compare(ui.pw.length, n, "and stops when let go")
        }

        function test_05_hardware_keys() {
            keyClick(Qt.Key_X)
            verify(ui.pwMode, "a key opens the page")
            compare(ui.pw, "x", "and types")
            keyClick(Qt.Key_Y); keyClick(Qt.Key_Backspace)
            compare(ui.pw, "x")
            keyClick(Qt.Key_Escape)
            verify(!ui.pwMode)
            compare(ui.pw, "", "Esc forgets what was typed")
        }

        function test_06_queued_answer() {
            open()
            ui.pw = "pw1"
            keyClick(Qt.Key_Return)
            compare(authenticator.responds, 0, "no prompt yet: nothing sent")
            verify(ui.queued)
            authenticator.promptForSecret = ""
            compare(authenticator.responds, 0, "empty promptForSecret does not send or wedge")
            authenticator.promptForSecret = "Password:"
            compare(authenticator.responds, 1, "sent when the prompt comes")
            compare(authenticator.last, "pw1")
            keyClick(Qt.Key_Return)
            compare(authenticator.responds, 1, "not twice while the verdict is out")
        }

        function test_07_prompt_first() {
            open()
            authenticator.promptForSecret = "Password:"
            ui.pw = "pw2"
            tap("enter")
            compare(authenticator.responds, 1)
            compare(authenticator.last, "pw2")
        }

        function test_07b_edit_cancels_queued_and_sym2_chars() {
            open()
            ui.pw = "abc"
            tap("enter")
            verify(ui.queued)
            tap("del")
            verify(!ui.queued, "editing cancels queued submit")
            authenticator.promptForSecret = "Password:"
            compare(authenticator.responds, 0, "prompt after edit does not auto-submit")
            ui.pw = ""
            tap("layer")
            tap("shift")                                // sym2 toggle sits at shift's slot
            tap("w"); tap("e"); tap("r")                // `, <, > on sym2Keys row 1
            compare(ui.pw, "`<>", "sym2 provides backtick and angle brackets")
        }

        function test_08_wrong_password() {
            open()
            authenticator.promptForSecret = "Password:"
            ui.pw = "bad"
            tap("enter")
            const s0 = authenticator.starts
            authenticator.loginFailedDelayStarted(0, null, 2000000)
            authenticator.failed(0, null)
            compare(ui.msg, "密码错误")
            verify(ui.locked, "the keyboard rests")
            tap("a"); keyClick(Qt.Key_B)
            wait(400)
            compare(ui.pw, "", "the dots go after the shake, and nothing typed while resting")
            compare(t("retry").interval, 2150, "the next run after PAM's 2 s fail delay")
            wait(1250)
            verify(!ui.locked, "1.5 s later it takes keys again")
            compare(authenticator.starts, s0, "but the next run waits for the fail delay")
            tap("o"); tap("k"); tap("enter")
            verify(ui.queued, "解锁 inside the delay is held")
            compare(authenticator.starts, s0, "and does not start a run that would fail as too soon")
            wait(600)
            compare(authenticator.starts, s0 + 1, "the run starts when the delay is over")
            authenticator.promptForSecret = "Password:"
            compare(authenticator.last, "ok")
            authenticator.succeeded()
            compare(unlockSpy.count, 1)
        }

        function test_09_unanswered_failures() {
            open()
            authenticator.failed(0, null)                // a run we never answered: too soon, or the like
            compare(ui.msg, "", "says nothing")
            verify(!ui.locked)
            compare(t("retry").interval, 3000, "no fail delay reported: Plasma's own 3 s")
            verify(t("retry").running, "and starts again")
            t("retry").stop()
            authenticator.failed(1, null)                // the fingerprint stack
            authenticator.failed(4, null)                // the smartcard stack
            compare(ui.msg, "")
            verify(!t("retry").running, "fingerprint / smartcard failures start nothing")
        }

        function test_10_messages_and_clear() {
            open()
            authenticator.errorMessage = "账户已锁定"
            compare(ui.msg, "账户已锁定")
            ui.pw = "abc"
            root.clearPassword()
            compare(ui.pw, "")
        }

        function test_11_idle_timeout() {
            const idle = t("idle")
            open()
            idle.interval = 200; idle.restart()
            wait(300)
            verify(!ui.pwMode, "untouched with nothing typed: back to the clock")
            idle.interval = 30000
            open()
            tap("a")
            idle.interval = 200; idle.restart()
            wait(300)
            verify(ui.pwMode, "something typed: it stays")
            idle.interval = 30000
        }

        function geometry(what) {
            const kb = t("kb")
            const g = t("group")
            let lo = 1e9, hi = -1e9
            for (let i = 0; i < ui.abcKeys.length; i++) {
                const k = ui.keyItem(i)
                verify(k.x >= 0 && k.x + k.width <= kb.width + 0.5, what + ": key " + i + " inside the keyboard")
                verify(k.y + k.height <= k.parent.height, what + ": key " + i + " above the bottom")
                if (ui.abcKeys[i].r === 0) { lo = Math.min(lo, k.x); hi = Math.max(hi, k.x + k.width) }
            }
            verify(Math.abs(lo - (kb.width - hi)) < 1, what + ": the digits centred (" + lo + " / " + (kb.width - hi) + ")")
            verify(g.y + g.height <= kb.y, what + ": the password block above the keyboard")
            verify(g.y > 0)
        }

        function test_12_portrait_and_landscape() {
            open()
            geometry("portrait")
            compare(t("kb").width, ui.width)
            root.width = 1600; root.height = 1002
            wait(settle)
            geometry("landscape")
            const kb = t("kb")
            verify(Math.abs(kb.x + kb.width / 2 - ui.width / 2) < 1, "landscape: the keyboard centred")
            verify(kb.width < ui.width * 0.7)
        }
    }
}
