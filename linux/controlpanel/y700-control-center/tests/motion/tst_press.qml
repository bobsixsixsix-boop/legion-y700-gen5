// Press.qml on its own: tests/motion-test.sh copies it next to this file and runs qmltestrunner on the offscreen
// platform, once per animation speed. What it holds Press.qml to:
//   down in 200 ms x k, back up in 250 ms x k (k = the system's animation speed; 0 = both at once)
//   halfway down it is where vivo's curve (0.25, 0.45, 0.30, 1) says, not where a linear or OutCubic one would be
//   a press let go early turns round from where it is (no jump back to 1 or on to the end)
//   the scale is the pressable's own: 0.90 and 0.97 both arrive
import QtQuick
import QtTest
import org.kde.kirigami as Kirigami

Item {
    id: root
    width: 240; height: 240
    readonly property real k: Kirigami.Units.longDuration / 200
    Rectangle { id: small; property bool down: false; width: 44; height: 44; scale: down ? 0.90 : 1; Press on scale {} }
    Rectangle { id: big; property bool down: false; y: 60; width: 160; height: 100; scale: down ? 0.97 : 1; Press on scale {} }

    TestCase {
        name: "Press"
        when: windowShown

        // y of cubic-bezier(x1, y1, x2, y2) at x
        function bez(x1, y1, x2, y2, x) {
            let lo = 0, hi = 1, t = 0.5
            for (let i = 0; i < 40; ++i) {
                t = (lo + hi) / 2
                if (3 * (1 - t) * (1 - t) * t * x1 + 3 * (1 - t) * t * t * x2 + t * t * t < x) lo = t; else hi = t
            }
            return 3 * (1 - t) * (1 - t) * t * y1 + 3 * (1 - t) * t * t * y2 + t * t * t
        }
        // ms until item.scale is `to` (the animation ends on the value itself)
        function timeTo(item, to) {
            const t0 = Date.now()
            while (item.scale !== to && Date.now() - t0 < 3000) wait(2)
            return Date.now() - t0
        }
        function near(ms, want, what) {
            // a frame late at the start and one at the end, and the offscreen platform's timers on top
            verify(ms >= want - 20 && ms <= want + 60, what + ": " + ms + " ms, want about " + want)
        }

        function test_1_speed() {
            // motion-test.sh reads this line and holds it against the speed it set
            console.log("MOTION k=" + root.k)
            verify(root.k >= 0)
        }
        function test_2_down_up() {
            small.down = true
            near(timeTo(small, 0.90), 200 * root.k, "down")
            small.down = false
            near(timeTo(small, 1), 250 * root.k, "up")
            big.down = true
            near(timeTo(big, 0.97), 200 * root.k, "down (large)")
            big.down = false
            near(timeTo(big, 1), 250 * root.k, "up (large)")
        }
        function test_3_curve() {
            if (root.k < 0.4) skip("too short at this speed to sample halfway")
            const t0 = Date.now()
            small.down = true
            wait(80 * root.k)
            const x = (Date.now() - t0) / (200 * root.k), got = small.scale
            // a frame (16 ms) either side of the sample
            const a = 1 - 0.10 * bez(0.25, 0.45, 0.30, 1, Math.min(1, x + 16 / (200 * root.k)))
            const b = 1 - 0.10 * bez(0.25, 0.45, 0.30, 1, Math.max(0, x - 32 / (200 * root.k)))
            verify(got >= a - 0.002 && got <= b + 0.002, "at " + x.toFixed(2) + " of the way down: " + got.toFixed(4) + ", vivo's curve says " + a.toFixed(4) + " .. " + b.toFixed(4))
            timeTo(small, 0.90)
            small.down = false
            timeTo(small, 1)
        }
        function test_4_let_go_early() {
            if (root.k < 0.4) skip("too short at this speed to let go halfway")
            small.down = true
            wait(60 * root.k)
            const before = small.scale
            verify(before < 1 && before > 0.90, "60 ms in it is on its way: " + before)
            small.down = false
            wait(1)
            const after = small.scale
            verify(Math.abs(after - before) < 0.02, "let go early: from " + before.toFixed(4) + " to " + after.toFixed(4) + " in one step")
            const ms = timeTo(small, 1)
            verify(ms <= 250 * root.k + 60, "back up after an early release: " + ms + " ms")
        }
    }
}
