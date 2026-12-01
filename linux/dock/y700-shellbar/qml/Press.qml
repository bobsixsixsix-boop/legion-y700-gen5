// The press feedback of the shell's pressables that are not icons (the banners and their action pills):
// `Press on scale {}` next to `scale: tap.pressed ? 0.97 : 1`. vivo's pair of curves (measured on the launcher's
// icons, linux/dock/rom-report.md): down in 200 ms on (0.25, 0.45, 0.30, 1), back up in 250 ms on
// (0.25, 0.45, 0.35, 1). A copy of the control centre's qml/Press.qml (the two are separate programs, each with its
// own QML directory): change the curves in both, and in the battery page's copy. y700-checklist holds the code of
// the installed one to the installed control centre's (「Dock 动效自检」), and the piece itself is run offscreen at
// three animation speeds by the control centre's tests/motion-test.sh.
// The dock's and the drawer's icons keep their own Behavior (DockButton.qml, AppGrid.qml: the same numbers at
// 0.90, written before this file was).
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
