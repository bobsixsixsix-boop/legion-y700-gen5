// A 60 px pressable square (dock icons, the all-apps button). The press motion: down to 0.90 in 200 ms
// on cubic(.25,.45,.30,1), back in 250 ms on cubic(.25,.45,.35,1). The finger owns the button once down
// (no other handler may take the point over), and a tap counts only if it is lifted inside.
// The durations follow the system's animation speed (11-13; Kirigami's longDuration: 200 ms at 1x).
import QtQuick
import org.kde.kirigami as Kirigami

Item {
    id: btn
    width: 60
    height: 60
    signal pressedAt(point pt)
    signal released()
    signal tapped()
    signal longPressed(point scenePt)
    property bool lifted: false
    property bool down: tap.pressed && !lifted

    scale: down ? 0.90 : 1
    Press on scale {}

    TapHandler {
        id: tap
        gesturePolicy: TapHandler.WithinBounds
        grabPermissions: PointerHandler.TakeOverForbidden
        onPressedChanged: pressed ? btn.pressedAt(point.position) : btn.released()
        onTapped: btn.tapped()
        longPressThreshold: 0.5
        onLongPressed: btn.longPressed(point.scenePosition)
    }
}
