// The page's look and motion pieces on their own (11-13, the owner's pick from
// linux/design/motion-compare-20261113.html): tests/motion-test.sh copies the page's qml/ next to this file and runs
// qmltestrunner on the offscreen platform, once per animation speed. What it holds the page's QML to:
//   Segmented.qml  the track's radius 18; the block 4 px inside its cell on every side, radius 14; the press ground
//                  the same shape; a pick slides the block in 250 ms x k on vivo's move curve (0.25, 0.10, 0.25, 1),
//                  not the old 180 ms on (0.23, 1, 0.32, 1); a pressed label goes to 0.97 in 200 ms x k and comes
//                  back in 250 ms x k (Press.qml)
//   UsageRow.qml   a pressed row goes to 0.97 the same way, on a ground with radius 12; the share bar's ends round
// (k = the system's animation speed; 0 = everything at once.) The button, the back key and the health row use the
// same Press.qml; they need the page's backend to stand up, so motion-test.sh reads their lines instead.
import QtQuick
import QtTest
import org.kde.kirigami as Kirigami
import "qml"

Item {
    id: root
    width: 640; height: 240
    readonly property real k: Kirigami.Units.longDuration / 200

    Segmented {
        id: seg
        x: 56; y: 24; width: 528
        model: [{ key: "a", label: "甲" }, { key: "b", label: "乙" }, { key: "c", label: "丙" }]
        current: "a"
        onPicked: (key) => current = key
    }
    UsageRow {
        id: row
        x: 44; y: 120; width: 552
        item: ({ kind: "other", name: "某个应用", pct: 12, pct_raw: 12, role: "accent", icon: "" })
        maxPct: 12
    }

    TestCase {
        name: "BatteryPage"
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
        function near(ms, want, what) {
            // a frame late at the start and one at the end, and the offscreen platform's timers on top
            verify(ms >= want - 20 && ms <= want + 60, what + ": " + ms + " ms, want about " + want)
        }
        // ms until get() is `to` (an animation ends on the value itself)
        function timeTo(get, to) {
            const t0 = Date.now()
            while (get() !== to && Date.now() - t0 < 3000) wait(2)
            return Date.now() - t0
        }
        function rects(parent, pred) {
            const out = []
            for (let i = 0; i < parent.children.length; ++i) {
                const c = parent.children[i]
                if (c.radius !== undefined && c.color !== undefined && pred(c)) out.push(c)
            }
            return out
        }
        // the segmented control's pieces: the track (as wide as the control), the block (the accent fill), cell i
        function track() { return rects(seg, (c) => c.width === seg.width)[0] }
        function block() { return rects(seg, (c) => Qt.colorEqual(c.color, "#2e6bf6"))[0] }
        function cell(i) {
            const cs = []
            for (let j = 0; j < seg.children.length; ++j)
                if (seg.children[j].modelData !== undefined) cs.push(seg.children[j])
            return cs[i]
        }
        function label(i) {
            const c = cell(i)
            for (let j = 0; j < c.children.length; ++j)
                if (c.children[j].text !== undefined) return c.children[j]
            return null
        }

        function test_1_speed() {
            // motion-test.sh reads this line and holds it against the speed it set
            console.log("MOTION k=" + root.k)
            verify(root.k >= 0)
        }
        function test_2_shape() {
            verify(track() && block() && cell(2) && label(1), "the control's pieces are found")
            compare(track().radius, 18, "the track's radius")
            compare(block().radius, 14, "the block's radius")
            compare(block().x, 4, "the block's x in cell 0")
            compare(block().y, 4, "the block's y")
            compare(block().width, 176 - 8, "the block's width")
            compare(block().height, 56 - 8, "the block's height")
            const g = rects(cell(1), () => true)[0]
            compare(g.radius, 14, "the press ground's radius")
            compare(g.x, 4, "the press ground's x in its cell")
            compare(g.width, 176 - 8, "the press ground's width")
            compare(g.height, 56 - 8, "the press ground's height")
            // the label sits in the middle of the block
            const off = label(0).x + label(0).width / 2 - (block().x + block().width / 2)
            verify(Math.abs(off) <= 1, "the label over the block's middle: " + off + " px off")
            const hl = rects(row, (c) => c.height === row.height)[0]
            compare(hl.radius, 12, "the row's press ground")
            const bar = rects(row, (c) => c.height === 3)[0]
            compare(bar.radius, 1.5, "the share bar's ends")
        }
        function test_3_slide() {
            const b = block()
            const t0 = Date.now()
            seg.current = "c"
            if (root.k >= 0.4) {
                wait(100 * root.k)
                const x = (Date.now() - t0) / (250 * root.k), got = (b.x - 4) / 352
                // a frame (16 ms) either side of the sample; the old curve is at 0.93 or more by now
                const lo = bez(0.25, 0.10, 0.25, 1, Math.max(0, x - 32 / (250 * root.k)))
                const hi = bez(0.25, 0.10, 0.25, 1, Math.min(1, x + 16 / (250 * root.k)))
                verify(got >= lo - 0.01 && got <= hi + 0.01, "at " + x.toFixed(2) + " of the slide: " + got.toFixed(3) + " of the way, vivo's curve says " + lo.toFixed(3) + " .. " + hi.toFixed(3))
            }
            timeTo(() => b.x, 356)
            near(Date.now() - t0, 250 * root.k, "the slide")
            compare(b.x, 2 * 176 + 4, "the block in cell 2")
            // and back: a freshly timed whole slide
            seg.current = "a"
            near(timeTo(() => b.x, 4), 250 * root.k, "the slide back")
        }
        function test_4_press_label() {
            const l = label(1)
            mousePress(seg, 176 + 88, 28)
            near(timeTo(() => l.scale, 0.97), 200 * root.k, "label down")
            mouseRelease(seg, 176 + 88, 28)
            near(timeTo(() => l.scale, 1), 250 * root.k, "label up")
            compare(seg.current, "b", "the tap picked the segment")
            timeTo(() => block().x, 176 + 4)
        }
        function test_5_press_row() {
            const hl = rects(row, (c) => c.height === row.height)[0]
            mousePress(row, 200, 38)
            near(timeTo(() => row.scale, 0.97), 200 * root.k, "row down")
            compare(hl.opacity, 1, "the row's ground is up by then")
            mouseRelease(row, 200, 38)
            near(timeTo(() => row.scale, 1), 250 * root.k, "row up")
        }
    }
}
