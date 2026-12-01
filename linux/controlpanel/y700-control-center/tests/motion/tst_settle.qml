// Settle.qml on its own: tests/motion-test.sh copies it next to this file and runs qmltestrunner on the offscreen
// platform, once per animation speed. What it holds Settle.qml to (stiffness 350, damping ratio 1.1):
//   from rest it closes in 243 ms x k; opening it is halfway in 95 ms x k, 10 % short in 236, 1 % short in 428
//   the open end is a wall: whatever the speed, y never goes above 0 and it lands on 0 exactly
//   closing lands on -height exactly, the moment the sheet is off the screen, and never comes back down
//   it sets off at the speed it was handed (the finger's): the first step covers that much, in that direction
//   stop() leaves it where it is; closed again on its way down it turns round with the speed it has, no jump
//   already at the end, or at "instant" (k under 0.02), go() lands at once
// The numbers are checked with the integrator driven by hand (step(dt): no clock, the same result every run); one
// close and one open run on Settle.qml's own frame clock and are timed.
import QtQuick
import QtTest
import org.kde.kirigami as Kirigami

Item {
    id: root
    width: 400; height: 1000
    readonly property real k: Kirigami.Units.longDuration / 200
    Item { id: sheet; width: 400; height: 1000; y: -1000 }
    Settle { id: spring; sheet: sheet; speed: root.k }
    SignalSpy { id: spy; target: spring; signalName: "landed" }
    // what a FrameAnimation reports on its first frames: Settle.qml steps by it, so the first one must be the time
    // since start() - not 0 (the sheet would stand still for a frame after the finger let go), not what was left
    // over from the last run
    FrameAnimation { id: probe; property var seen: []; onTriggered: if (seen.length < 4) seen.push(frameTime) }

    TestCase {
        name: "Settle"
        when: windowShown

        function reset(y0, v0, open) { spring.stop(); spy.clear(); sheet.y = y0; spring.toOpen = open; spring.v = v0 }
        // by hand, 4 ms of the spring's own clock a step, until it lands or `limit` s of that clock are up.
        // t: when it landed on that clock (-1: it did not); lo / hi: the extremes of y; at[ms]: y at that time
        function run(y0, v0, open, limit) {
            reset(y0, v0, open)
            let t = 0, lo = y0, hi = y0
            const at = {}
            while (spy.count === 0 && t < limit) {
                spring.step(0.004 * root.k)
                t += 0.004
                lo = Math.min(lo, sheet.y); hi = Math.max(hi, sheet.y)
                at[Math.round(t * 1000)] = sheet.y
            }
            return { t: spy.count ? t : -1, lo: lo, hi: hi, at: at }
        }
        // where the spring is, from rest, t seconds of its clock in: the part of the way still to go
        function togo(t) { return t <= 0 ? 1 : 1.7001 * Math.exp(-12.005 * t) - 0.7001 * Math.exp(-29.153 * t) }

        function test_1_speed() {
            // motion-test.sh reads this line and holds it against the speed it set
            console.log("MOTION k=" + root.k)
            verify(root.k >= 0)
        }
        function test_2_from_rest() {
            if (root.k < 0.02) skip("nothing is animated at this speed")
            let r = run(0, 0, false, 2)
            verify(r.t > 0.232 && r.t < 0.256, "closing from rest: off the screen after " + r.t.toFixed(3) + " s of its clock, want 0.243")
            compare(sheet.y, -1000)
            compare(spy.signalArguments[0][0], false)
            verify(r.hi <= 0 && r.lo >= -1000, "closing: y went from " + r.hi + " to " + r.lo)
            verify(Math.abs(r.at[96] + 1100 * (1 - 0.4944)) < 15, "closing, 96 ms in: " + r.at[96].toFixed(1) + ", want -556 (halfway to where it aims)")

            r = run(-1000, 0, true, 3)
            verify(Math.abs(r.at[96] + 494) < 15, "opening from rest, 96 ms in: " + r.at[96].toFixed(1) + ", want -494")
            verify(Math.abs(r.at[236] + 99) < 8, "opening from rest, 236 ms in: " + r.at[236].toFixed(1) + ", want -99")
            verify(Math.abs(r.at[428] + 10) < 3, "opening from rest, 428 ms in: " + r.at[428].toFixed(1) + ", want -10")
            verify(r.hi <= 0, "opening: y got to " + r.hi + ", above the wall")
            verify(r.t > 0.62 && r.t < 0.74, "opening from rest: landed after " + r.t.toFixed(3) + " s of its clock, want 0.68")
            compare(sheet.y, 0)
            compare(spy.signalArguments[0][0], true)
            compare(spring.v, 0)
        }
        function test_3_wall() {
            if (root.k < 0.02) skip("nothing is animated at this speed")
            // a flick let go 40 px short of the end at 5000 px/s: there in about 10 ms of real time, and it stops
            const fast = run(-40, 5000, true, 3)
            verify(fast.hi <= 0, "a flick went over the wall: y " + fast.hi)
            compare(sheet.y, 0)
            verify(fast.t > 0 && fast.t * root.k < 0.03, "a flick 40 px short at 5000 px/s: " + (fast.t * root.k * 1000).toFixed(0) + " ms to the end, want about 10")
            // the same place from rest takes the spring's own time
            const slow = run(-40, 0, true, 3)
            verify(slow.t > 0.33, "40 px short, from rest: " + slow.t.toFixed(3) + " s of its clock, want about 0.41")
        }
        function test_4_release_speed() {
            if (root.k < 0.02) skip("nothing is animated at this speed")
            // sets off at the finger's speed: the first 4 ms of its clock cover what the finger would have (from rest
            // it is 600 to 1200 px/s there, the spring's pull alone)
            reset(-600, 3000, true)
            spring.step(0.004 * root.k)
            const d = (sheet.y + 600) / (0.004 * root.k)
            verify(d > 2850 && d < 4200, "let go at 3000 px/s: the first step ran at " + d.toFixed(0) + " px/s")
            // let go moving up with the curtain staying open: it goes on up a little first, then comes down
            reset(-300, -1500, true)
            spring.step(0.004 * root.k)
            verify(sheet.y < -300, "let go moving up: the first step went to " + sheet.y)
            const r = run(-300, -1500, true, 3)
            verify(r.lo < -300.5 && r.lo > -320, "let go moving up at 1500 px/s: it went up to " + r.lo.toFixed(1))
            verify(r.hi <= 0)
            compare(sheet.y, 0)
            // an upward flick closing it: straight up and off, never back down
            const c = run(-200, -3000, false, 2)
            verify(c.t > 0 && c.t < 0.24, "an upward flick from -200: off the screen after " + c.t.toFixed(3) + " s")
            verify(c.hi <= -200, "an upward flick: it came back down to " + c.hi)
            compare(sheet.y, -1000)
        }
        function test_5_clamp_and_stop() {
            if (root.k < 0.02) skip("nothing is animated at this speed")
            reset(-900, 50000, true)
            spring.go(true)
            compare(spring.v, 6000)
            verify(spring.running)
            spring.stop()
            verify(!spring.running)
            compare(spring.v, 0)
            compare(sheet.y, -900)
            compare(spy.count, 0)
        }
        function test_6_clock() {
            if (root.k < 0.02) skip("nothing is animated at this speed")
            for (let i = 0; i < 2; ++i) {
                probe.seen = []
                probe.start(); wait(90); probe.stop()
                verify(probe.seen.length > 0 && probe.seen[0] > 0.001 && probe.seen[0] < 0.06,
                       "run " + i + ": a FrameAnimation's first frame reports " + probe.seen[0] + " s (the frames: " + probe.seen.join(" ") + ")")
                wait(250)     // the second run starts a while after the first stopped: that pause must not be in it
            }
            // closing from rest on its own clock: 243 ms x k
            reset(0, 0, false)
            const t0 = Date.now()
            let prev = 0, back = 0
            spring.go(false)
            while (spy.count === 0 && Date.now() - t0 < 3000) {
                wait(2)
                if (sheet.y > prev + 0.01) back++
                prev = sheet.y
            }
            const ms = Date.now() - t0
            // a frame late at the start and one at the end, and the offscreen platform's timers on top
            verify(ms >= 243 * root.k - 25 && ms <= 243 * root.k + 70, "closing from rest took " + ms + " ms, want about " + (243 * root.k).toFixed(0))
            compare(back, 0)
            compare(sheet.y, -1000)
            verify(!spring.running)
            compare(spy.count, 1)
            // opening: where the formula says, a couple of frames either side; then on to the wall
            reset(-1000, 0, true)
            const t1 = Date.now()
            spring.go(true)
            wait(200 * root.k)
            const tau = (Date.now() - t1) / 1000, y = sheet.y
            const a = -1000 * togo((tau - 0.036) / root.k), b = -1000 * togo((tau + 0.018) / root.k)
            verify(y >= a - 3 && y <= b + 3, (tau * 1000).toFixed(0) + " ms into opening: y " + y.toFixed(1) + ", the spring says " + a.toFixed(1) + " .. " + b.toFixed(1))
            tryCompare(spy, "count", 1, 3000)
            compare(sheet.y, 0)
            verify(!spring.running)
        }
        function test_7_turn_round() {
            if (root.k < 0.4) skip("too short at this speed to catch it on its way")
            reset(-1000, 0, true)
            spring.go(true)
            wait(60 * root.k)
            const before = sheet.y
            verify(before > -1000 && before < -50, "60 ms into opening it is on its way: " + before)
            spring.go(false)
            verify(spring.v > 500, "closed on its way down: it keeps its speed (" + spring.v.toFixed(0) + " px/s), it does not start again from rest")
            compare(sheet.y, before)
            // it runs on down a little (about 50 px) before it turns: no fling to the wall
            const t0 = Date.now()
            let hi = before
            while (Date.now() - t0 < 50 * root.k) { wait(2); hi = Math.max(hi, sheet.y) }
            verify(hi < before + 150, "closed on its way down: from " + before.toFixed(1) + " it ran on to " + hi.toFixed(1))
            tryCompare(spy, "count", 1, 3000)
            compare(spy.signalArguments[0][0], false)
            compare(sheet.y, -1000)
        }
        function test_8_there_already() {
            // closed and told to close (a pull given up before the sheet moved): it lands at once - that is what
            // unmaps the window
            reset(-1000, 0, false)
            spring.go(false)
            compare(spy.count, 1)
            verify(!spring.running)
            compare(sheet.y, -1000)
            // open, the finger moving up as it lets go, the curtain staying open: it stays on the wall
            reset(0, -900, true)
            spring.go(true)
            compare(spy.count, 1)
            compare(sheet.y, 0)
            compare(spring.v, 0)
            if (root.k < 0.02) {
                // "instant": no animation either way
                reset(0, 0, false)
                spring.go(false)
                compare(spy.count, 1); compare(sheet.y, -1000); verify(!spring.running)
                reset(-1000, 2000, true)
                spring.go(true)
                compare(spy.count, 1); compare(sheet.y, 0); verify(!spring.running)
            }
        }
    }
}
