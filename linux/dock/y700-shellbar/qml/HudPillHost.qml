// Standalone host root for `y700-shellbar --hud-pill` (KDE Desktop Mode performance pill).
// Loads ONLY HudPill.qml — zero Dock, zero StatusBar, zero NotificationServer conflict with plasmashell.
import QtQuick
import QtQuick.Window

QtObject {
    id: root
    property bool ready: false
    property Window hudPillWin: HudPill {
        showPill: root.ready && hud.on && !shell.ccOpen
    }
}
