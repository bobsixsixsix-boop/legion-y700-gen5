// The press feedback of everything pressable on the curtain: `Press on scale {}` next to
// `scale: tap.pressed ? 0.97 : 1`. One pair of curves for all of them, vivo's launcher icon (measured,
// linux/dock/rom-report.md; the Dock and the app drawer use the same): down in 200 ms on (0.25, 0.45, 0.30, 1),
// back up in 250 ms on (0.25, 0.45, 0.35, 1).
// The scale itself stays with the pressable, two tiers (11-13, the owner's pick from
// linux/design/motion-compare-20261113.html; before: 0.94 / 0.95 / 0.96 / 0.97 in 160 ms OutCubic both ways):
//   0.90  small pieces: icon-only buttons under 64 px (the round media and back buttons, the power button)
//   0.97  everything else: tiles, wide buttons, chips, segments, rows
// Which way it is going is read from targetValue, which Behavior sets before it starts the animation. Read from
// the handler's `pressed` instead, the curve would depend on which of the two bindings is updated first.
// The durations follow the system's animation speed (Kirigami's longDuration: 200 ms at 1x, 0 = instant).
import QtQuick
import org.kde.kirigami as Kirigami

Behavior {
    id: b
    readonly property bool down: b.targetValue < 1
    NumberAnimation {
        duration: (b.down ? 200 : 250) * Kirigami.Units.longDuration / 200
        easing.type: Easing.BezierSpline
        easing.bezierCurve: b.down ? [0.25, 0.45, 0.30, 1, 1, 1] : [0.25, 0.45, 0.35, 1, 1, 1]
    }
}
