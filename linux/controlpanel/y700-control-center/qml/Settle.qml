// What the curtain does once the finger lets go of it, and when it is opened or closed with no finger at all: a
// spring from wherever it is to the end, starting at the speed the finger had (11-13, the owner's pick from
// linux/design/motion-compare-20261113.html; before it a fixed 240 ms OutCubic, which sets off at 3 x the distance
// / 240 ms whatever the finger was doing: a slow release jumped ahead, a flick near the end was slowed down).
//   stiffness 350, damping ratio 1.1, mass 1: vivo's pair for "let go after a drag" (README「界面动效统一」).
//   Over-damped, so no bounce. From rest: halfway in 95 ms, 10 % short in 236 ms, 1 % short in 428 ms.
//   The open end (y = 0) is a wall: a flick arrives with speed left and stops there, nothing shows above the sheet.
//   The closed end (y = -height) is aimed past: the spring goes for a tenth of the height above the screen and is
//   done the moment the sheet is off it, 243 ms from rest (the old animation's time). Creeping up to exactly
//   -height takes 0.7 s, the last 14 px of it 0.3 s, and the window behind the sheet (full screen, it takes every
//   touch) stays mapped until this lands.
//   speed: the system's animation speed (Main.qml's k). The spring's clock runs 1 / speed as fast; under 0.02
//   ("instant": Kirigami's longDuration is 1 ms then, not 0) nothing is animated and go() lands at once.
// Use: spring.v = the finger's speed (px/s, + down), then spring.go(open). stop() when a finger takes the sheet.
// tests/motion/tst_settle.qml holds this file to all of the above (tests/motion-test.sh, offscreen);
// linux/dock/tests/motion.sh reads the real binary's curtain off its trace.
import QtQuick

Item {
    id: s
    property Item sheet                    // its y is driven: 0 = open, -height = closed (off the top of the screen)
    property real speed: 1
    property real v: 0                     // px/s, + down: the finger's at go(), the spring's own while it runs, 0 at rest
    property bool toOpen: true             // the end go() was last sent to
    readonly property bool running: tick.running
    signal landed(bool open)               // at the end; also when go() found the sheet there already

    readonly property real stiffness: 350
    readonly property real damping: 2 * 1.1 * Math.sqrt(stiffness)      // 41.16
    readonly property real past: 0.1       // closing aims this much of the height beyond the top

    function stop() { tick.stop(); v = 0 }
    function go(open) {
        toOpen = open
        // already on its way (opened or closed again before it arrived): it turns round with the speed it has.
        // Else v is the finger's: a glitch in the touch stream must not fling the sheet
        if (!tick.running) v = Math.max(-6000, Math.min(6000, v))
        if (!sheet || speed < 0.02 || atEnd(sheet.y)) { land(); return }
        if (!tick.running) tick.start()
    }
    function atEnd(y) { return toOpen ? y >= 0 : y <= -sheet.height }
    function land() {
        tick.stop(); v = 0
        if (sheet) sheet.y = toOpen ? 0 : -sheet.height
        landed(toOpen)
    }
    // dt seconds on (at most 50 ms: a stalled frame slows the sheet down, it does not make it jump).
    // Semi-implicit Euler in 2 ms steps of the spring's own clock; u is the speed on that clock
    function step(dt) {
        const H = sheet.height, to = toOpen ? 0 : -(1 + past) * H
        let t = Math.min(0.05, dt) / speed, y = sheet.y, u = v * speed
        while (t > 1e-9) {
            const h = Math.min(0.002, t)
            t -= h
            u += (-stiffness * (y - to) - damping * u) * h
            y += u * h
            // the wall / off the screen; or, with no speed to speak of, the last half pixel of the way down
            if (toOpen ? (y >= 0 || (y > -0.5 && Math.abs(u) < 10)) : y <= -H) { land(); return }
        }
        v = u / speed
        sheet.y = y
    }
    // one step a frame. The first frame after start() reports the time since start() (Qt 6.10; not 0, which would
    // hold the sheet still for a frame right after the finger let go - tst_settle.qml's test_6 checks that it does)
    FrameAnimation { id: tick; onTriggered: s.step(frameTime) }
}
