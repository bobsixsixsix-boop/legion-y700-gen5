// The press feedback of everything pressable on the page: `Press on scale {}` next to
// `scale: tap.pressed ? 0.97 : 1`. The control centre's Press.qml (linux/controlpanel/y700-control-center/qml), the
// same numbers: vivo's launcher icon pair (measured, linux/dock/rom-report.md), down in 200 ms on
// (0.25, 0.45, 0.30, 1), back up in 250 ms on (0.25, 0.45, 0.35, 1). A copy, not a shared file: the page's QML is
// compiled into its binary (CMakeLists.txt), the control centre's is read from its own directory.
// The scale stays with the pressable; on this page all of them are the large tier, 0.97 (11-13, the owner's pick
// from linux/design/motion-compare-20261113.html; before: rows 0.98 in 120 ms, buttons 0.96 in 160 ms).
// Which way it is going is read from targetValue, which Behavior sets before it starts the animation.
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
