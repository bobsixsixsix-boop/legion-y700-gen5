// The task switcher's springs and the system's animation speed (11-13): taskswitcher/ui/stack.js on its own, no KWin.
// Run by tests/ts-spring-test.sh (qmltestrunner on the offscreen platform), which copies stack.js next to this file.
// What step(dt, reduced, speed) has to do:
//   1  at speed 1 (and with no speed given) it is the spring it was before 11-13, to the last bit: the cards' feel
//      was signed off at that
//   2  at speed f the spring's own clock runs 1 / f as fast: the same path, f times as long
//   3  ... so settling from rest takes f times as long
//   4  the velocity stays in what the eye sees: a card let go at the finger's speed leaves at that speed at any f
//   5  "instant" (reduced) jumps; a speed of 0 that is not flagged reduced is taken as 1, not divided by
//   6  every spring of the table comes to rest at its target at every speed, also on the 50 ms steps a stalled
//      frame gives it (the substeps are on the spring's own clock, so a stiff spring is as stable sped up as at 1x)
// And the finger's speed at the lift (11-13, README 多任务卡片 坑 15: a quick flick home landed on the cards half the
// time, because the view is built while the finger is already moving and this thread stalls twice meanwhile):
//   7  velocity() on positions that came in one by one is what it was before 11-13, to the last bit
//   8  positions let through in one go after a stall are not timed by when they were let through: the speed is an
//      average since the last position with a time of its own, a few px/ms for a flick and not hundreds
//   9  the finger's rest (restMoved / restFrame / rested) counts only time this thread saw pass: with frames
//      coming it is "now minus the last position", a stall before the lift is not rest, and a finger that did rest
//      still reads as rested after the ticker went to sleep
import QtQuick
import QtTest
import "stack.js" as Stack

TestCase {
    name: "Spring"
    readonly property real dt: 1 / 120
    readonly property var names: ["scroll", "zoom", "enter", "leave", "blur", "back", "fly", "slot", "press", "home", "lift"]
    readonly property var speeds: [0.18, 0.25, 0.5, 2, 4]

    // the step before 11-13, word for word
    function oldStep(s, dt) {
        const n = Math.max(1, Math.ceil(dt / 0.002)), h = dt / n;
        for (let i = 0; i < n; i++) {
            const a = -s.k * (s.v - s.t) - s.c * s.vel;
            s.vel += a * h;
            s.v += s.vel * h;
        }
        if (Math.abs(s.v - s.t) < s.eps && Math.abs(s.vel) < s.eps * 20) { s.v = s.t; s.vel = 0; }
    }
    function fresh(name, vel) {
        const s = Stack.spring(0, Stack.K[name]);
        s.to(1); s.vel = vel;
        return s;
    }
    function path(name, speed, vel, steps, step) {
        const s = fresh(name, vel), out = [];
        for (let i = 0; i < steps; i++) { s.step(step, false, speed); out.push(s.v); }
        return out;
    }
    // seconds from rest until it stays within 5 % of the target
    function settle(name, speed) {
        const s = fresh(name, 0), h = 1 / 480;
        let last = 0;
        for (let i = 1; i <= 480 * 12; i++) {
            s.step(h, false, speed);
            if (Math.abs(s.v - 1) > 0.05) last = i;
        }
        return (last + 1) * h;
    }

    function test_1_speed_one_is_the_spring_it_was() {
        for (const name of names) {
            const a = fresh(name, 3), b = fresh(name, 3), c = fresh(name, 3);
            const o = { k: a.k, c: a.c, v: 0, t: 1, vel: 3, eps: a.eps };
            for (let i = 0; i < 360; i++) {
                a.step(dt, false, 1); b.step(dt, false); c.step(dt, false, undefined); oldStep(o, dt);
                if (a.v !== o.v || b.v !== o.v || c.v !== o.v || a.vel !== o.vel)
                    fail(name + " step " + i + ": " + a.v + " / " + b.v + " / " + c.v + ", before 11-13 " + o.v);
            }
        }
    }
    function test_2_same_path_on_a_clock_f_times_as_slow() {
        for (const name of names) for (const f of speeds) {
            // real velocity V at speed f = V * f on the spring's own clock
            const p = path(name, f, 2, 240, dt * f), q = path(name, 1, 2 * f, 240, dt);
            for (let i = 0; i < 240; i++)
                if (Math.abs(p[i] - q[i]) > 1e-9) fail(name + " at " + f + ", step " + i + ": " + p[i] + ", at 1x " + q[i]);
        }
    }
    function test_3_settling_takes_f_times_as_long() {
        for (const name of ["scroll", "zoom", "slot", "press", "back"]) {
            const t1 = settle(name, 1);
            verify(t1 > 0.02 && t1 < 1, name + " settles in " + t1 + " s at 1x");
            for (const f of [0.5, 2]) {
                const tf = settle(name, f);
                verify(Math.abs(tf - f * t1) <= 3 / 480, name + " at " + f + ": " + tf + " s, want " + (f * t1));
            }
        }
        console.log("SPRING scroll settles in " + Math.round(settle("scroll", 1) * 1000) + " ms at 1x, "
                    + Math.round(settle("scroll", 0.5) * 1000) + " at 0.5, " + Math.round(settle("scroll", 2) * 1000) + " at 2");
    }
    function test_4_a_flick_leaves_at_the_fingers_speed() {
        for (const f of [0.18, 0.25, 0.5, 1, 2, 4]) {
            const s = Stack.spring(0, Stack.K.fly);
            s.vel = 1000;                      // the target is where it is: only the damping acts
            s.step(0.001, false, f);
            verify(s.v > 0.9 && s.v <= 1.0001, "1000 /s for 1 ms at speed " + f + " moved " + s.v + ", want about 1");
            verify(s.vel > 850 && s.vel <= 1000, "and is still at " + s.vel + " /s");
        }
    }
    function test_5_instant_jumps_and_zero_is_not_divided_by() {
        const s = fresh("scroll", 5);
        s.step(dt, true, 0.005);
        compare(s.v, 1); compare(s.vel, 0);
        const a = fresh("scroll", 3), o = { k: a.k, c: a.c, v: 0, t: 1, vel: 3, eps: a.eps };
        a.step(dt, false, 0); oldStep(o, dt);
        compare(a.v, o.v);
        const h = fresh("scroll", 3);
        h.held = true; h.step(dt, false, 0.5);
        compare(h.v, 0);                       // a held spring is the finger's
    }
    function test_6_every_spring_comes_to_rest_at_every_speed() {
        for (const name of names) for (const f of [0.18, 0.25, 0.5, 1, 2, 4]) for (const h of [dt, 0.05]) {
            const s = fresh(name, 0);
            let worst = 0;
            for (let i = 0; i < 12 / h && !(i > 0 && s.rest); i++) {
                s.step(h, false, f);
                if (!isFinite(s.v)) fail(name + " at " + f + " blew up");
                worst = Math.max(worst, Math.abs(s.v - 1));
            }
            verify(s.rest && s.v === 1, name + " at " + f + " (steps of " + h + " s) is at " + s.v + " after 12 s");
            verify(worst <= 1.0001, name + " at " + f + " went " + worst + " from its target");
        }
    }

    // velocity() before 11-13, word for word
    function oldVelocity(p, now) {
        const n = p.length - 1;
        if (n < 1 || now - p[n].t > 60) return { x: 0, y: 0 };
        let i = n;
        while (i > 0 && p[n].t - p[i - 1].t < 70) i--;
        if (i === n) i = n - 1;
        const dt = Math.max(1, p[n].t - p[i].t);
        return { x: (p[n].x - p[i].x) / dt, y: (p[n].y - p[i].y) / dt };
    }
    // a finger reporting every `every` ms (rounded down to whole ms, as Date.now() gives them), on some curved path
    function stream(every, count, t0) {
        const p = [];
        for (let k = 0; k < count; k++) {
            const t = k * every;
            p.push({ x: 300 * Math.sin(t / 90), y: -0.004 * t * t - 0.3 * t, t: t0 + Math.floor(t) });
        }
        return p;
    }
    function test_7_velocity_of_positions_that_came_one_by_one_is_what_it_was() {
        let checked = 0;
        for (const every of [1000 / 360, 1000 / 240, 1000 / 144, 8, 1000 / 60, 33]) {
            const all = stream(every, 150, 1794500000000);
            for (let len = 1; len <= all.length; len++) {
                const p = all.slice(Math.max(0, len - 64), len);        // the view keeps the last 64
                for (const after of [0, 1, 30, 60, 61, 300]) {
                    const now = p[p.length - 1].t + after, a = Stack.velocity(p, now), o = oldVelocity(p, now);
                    if (a.x !== o.x || a.y !== o.y)
                        fail("every " + every + " ms, " + len + " positions, lifted " + after + " ms on: " + a.x + " / " + a.y
                             + ", before 11-13 " + o.x + " / " + o.y);
                    checked++;
                }
            }
        }
        verify(checked > 5000, checked + " cases");
    }
    function test_8_positions_let_through_in_one_go() {
        // the flick of tests/ts-scenarios/gestures.sh as the bed logged it (11-13): the swipe starts at 0 and its
        // first position builds the view; 120 ms on the other eleven are let through within 2 ms
        const ys = [0, -94, -174, -240, -295, -339, -373, -399, -418, -430, -437, -440, -441];
        const ts = [0, 0, 120, 120, 120, 120, 120, 120, 121, 121, 121, 121, 121];
        const flick = ys.map((y, k) => ({ x: 0, y: y, t: 5000 + ts[k] }));
        const was = oldVelocity(flick, 5124), v = Stack.velocity(flick, 5124);
        verify(was.y < -100, "the fixture shows the fault: " + was.y + " px/ms before 11-13");
        compare(v.x, 0);
        verify(v.y < -2 && v.y > -4, "the flick reads " + v.y + " px/ms, want (441 - 94) px in 121 ms = -2.87");
        // the view built faster than the 70 ms window: the same, from the first position
        const quick = ys.map((y, k) => ({ x: 0, y: y, t: 5000 + (ts[k] ? ts[k] - 60 : 0) }));
        const vq = Stack.velocity(quick, 5062);
        verify(vq.y < -4 && vq.y > -8, "built in 60 ms it reads " + vq.y + " px/ms, want -347 / 61 = -5.7");
        // two stalls (the view, then its first frame): the second run is measured from the end of the first, which
        // is about on time
        const two = [{ x: 0, y: 0, t: 0 }, { x: 0, y: -20, t: 0 }];
        for (let k = 0; k < 6; k++) two.push({ x: 0, y: -40 - 20 * k, t: 110 + (k > 2 ? 1 : 0) });
        for (let k = 0; k < 6; k++) two.push({ x: 0, y: -160 - 20 * k, t: 190 + (k > 2 ? 1 : 0) });
        const v2 = Stack.velocity(two, 193);
        compare(v2.y, (-260 - -140) / (191 - 111));
        verify(oldVelocity(two, 193).y < -50, "before 11-13: " + oldVelocity(two, 193).y);
        // the sideways flick of the same scenario, twice as the bed logged it: the view stood after 48 ms, and after
        // 84; the rest of the swipe came one by one. Measured from the first position (on time), it is the 2.5 and
        // 2.3 px/ms the finger did; "from the end of the run" (the first form of this fix) read the second as
        // 0.18 px/ms, 7 px in 39 ms, and the flick was not one
        const side = (ts) => [0, 65, 122, 171, 212, 246, 274, 297, 314, 328, 337, 343, 347, 349, 350, 350]
            .map((x, k) => ({ x: x, y: -Math.min(15, k), t: 8000 + ts[k] }));
        const s1 = Stack.velocity(side([0, 0, 48, 48, 48, 48, 48, 48, 56, 64, 72, 81, 89, 97, 105, 114]), 8114);
        const s2 = Stack.velocity(side([0, 0, 84, 84, 85, 85, 85, 85, 85, 85, 85, 85, 88, 99, 104, 124]), 8125);
        compare(s1.x, (350 - 65) / 114);
        compare(s2.x, (350 - 65) / 124);
        verify(Math.abs(s1.x) > 1.7 * Math.abs(s1.y) && Math.abs(s2.x) > 1.7 * Math.abs(s2.y), "sideways: " + s1.y + ", " + s2.y);
        // a stall in the middle of a steady 1 px/ms drag, then positions one by one again: measured from the last
        // position before the stall, not from one in the run (stamped 36 ms late, which read as 1.7 px/ms)
        const drag = [];
        for (let t = 0; t <= 99; t += 3) drag.push({ x: 0, y: -t, t: t });
        for (let t = 102; t <= 180; t += 3) drag.push({ x: 0, y: -t, t: 180 });
        for (let t = 183; t <= 231; t += 3) drag.push({ x: 0, y: -t, t: t });
        const d = drag.slice(-64), vd = Stack.velocity(d, 232);
        compare(vd.y, (-231 - -99) / (231 - 99));
        verify(oldVelocity(d, 232).y < -1.4, "before 11-13: " + oldVelocity(d, 232).y);
        // ... and with that position no longer kept, from the end of the run (about on time)
        compare(Stack.velocity(drag.slice(-30), 232).y, (-231 - -180) / (231 - 180));
        // a run and nothing before it but the start: there is no better time to go by, and it must not divide by 0
        const bare = [{ x: 0, y: 0, t: 7 }, { x: 0, y: -30, t: 7 }, { x: 0, y: -60, t: 7 }];
        const vb = Stack.velocity(bare, 8);
        verify(isFinite(vb.y) && vb.y < 0, "all in one millisecond: " + vb.y);
        // two positions in the same millisecond after a rest are the jitter of a lifting finger, not a flick
        const jitter = [{ x: 0, y: 0, t: 0 }, { x: 0, y: -80, t: 400 }, { x: 0, y: -81, t: 900 }, { x: 0, y: -83, t: 900 }];
        const vj = Stack.velocity(jitter, 901);
        verify(Math.abs(vj.y) < 0.02, "jitter reads " + vj.y + " px/ms");
    }
    function test_9_rest_is_what_this_thread_saw_pass() {
        // frames coming: now minus the last position, as before 11-13
        const g = { rest: 0, seen: 1000 };
        Stack.restMoved(g, 1000);
        for (const t of [1016, 1033, 1049, 1066]) Stack.restFrame(g, t);
        compare(Stack.rested(g, 1070), 70);
        Stack.restMoved(g, 1072);
        compare(Stack.rested(g, 1075), 3);
        // the lift waited behind a stalled frame (60-100 ms in the bed): that is not rest
        const s = { rest: 0, seen: 0 };
        Stack.restMoved(s, 2000);
        compare(Stack.rested(s, 2090), 0);      // let through before the frame
        Stack.restFrame(s, 2085);
        compare(Stack.rested(s, 2087), 2);      // or just after it
        // ... so the bed's flick is still a flick at its lift, and by the wall clock it was not
        const flick = [{ x: 0, y: 0, t: 1880 }, { x: 0, y: -94, t: 1880 }, { x: 0, y: -300, t: 2000 }, { x: 0, y: -441, t: 2000 }];
        verify(Stack.velocity(flick, 2000 + Stack.rested(s, 2087)).y < -2);
        compare(Stack.velocity(flick, 2087).y, 0);
        // a finger that did rest: frames count it, and it stays counted when the ticker has gone to sleep
        const r = { rest: 0, seen: 0 };
        Stack.restMoved(r, 3000);
        for (let t = 3016; t <= 3272; t += 16) Stack.restFrame(r, t);
        compare(Stack.rested(r, 3272), 272);
        compare(Stack.rested(r, 9000), 272);
        compare(Stack.velocity(flick, 2000 + Stack.rested(r, 9000)).y, 0);
        // a clock that jumped back is not rest either
        compare(Stack.rested(r, 2000), 272);
    }
}
