// The notification centre: the curtain's left half (pulled from the top edge's left half, vivo OriginOS style).
// Phase 2 mirrors plasmashell's notifications: libnotificationmanager's WatchedNotificationsModel registers this
// process as a watcher (org.kde.NotificationManager.RegisterWatcher) and gets a copy of every Notify. So the list
// holds what came in since this process started (no history from before), popups are still plasmashell's, and
// a timed-out notification stays here marked expired (its actions are gone). Clearing here clears only this list.
// Tap = the app's default action (if it has one and has not expired), then the curtain closes. Swipe a card
// sideways to remove it; 「清除」 removes all.
import QtQuick
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.kde.kitemmodels as KItemModels
import org.kde.notificationmanager as NotificationManager

Item {
    id: pane
    readonly property real k: Kirigami.Units.longDuration / 200   // the system's animation speed (see Main.qml)
    signal invoked()          // a notification's action ran: the curtain closes
    property var now: new Date()
    readonly property int count: list.count

    // Single long-lived model: libnotificationmanager's WatchedNotificationsModel leaks its Private QObject
    // (registered on /NotificationWatcher) if destroyed, causing SIGSEGV/SIGBUS on the next Notify.
    // When org.freedesktop.Notifications changes owner, Backend calls RegisterWatcher() directly and bumps
    // notifyGen so we clear stale IDs from the previous server owner without destroying the model.
    NotificationManager.WatchedNotificationsModel { id: model }
    readonly property int gen: backend.notifyGen
    onGenChanged: clearAll()
    // the model appends (newest last); the list shows newest first
    KItemModels.KSortFilterProxyModel {
        id: sorted
        sourceModel: model
        sortRoleName: "created"
        sortOrder: Qt.DescendingOrder
    }

    function ago(created) {
        const t = new Date(created), s = (pane.now - t) / 1000
        if (s < 60) return "刚刚"
        if (s < 3600) return Math.floor(s / 60) + " 分钟前"
        const sameDay = t.toDateString() === pane.now.toDateString()
        return (sameDay ? "" : (t.getMonth() + 1) + "月" + t.getDate() + "日 ") + Qt.formatTime(t, "HH:mm")
    }
    Timer { interval: 30000; repeat: true; running: pane.visible; triggeredOnStart: true; onTriggered: pane.now = new Date() }

    function clearAll() {
        if (!model) return
        const ids = []
        for (let i = 0; i < model.rowCount(); i++) ids.push(model.data(model.index(i, 0), NotificationManager.Notifications.IdRole))
        ids.forEach(id => model.close(id))
    }

    RowLayout {
        id: head
        anchors { left: parent.left; right: parent.right; top: parent.top }
        height: 44
        spacing: 10
        Text { text: "通知"; color: "white"; font.pixelSize: 22; font.weight: Font.Bold }
        Text {
            visible: pane.count > 0
            text: pane.count; color: Qt.rgba(1, 1, 1, 0.55)
            font.pixelSize: 17; font.weight: Font.DemiBold; font.features: { "tnum": 1 }
        }
        Item { Layout.fillWidth: true }
        Rectangle {
            visible: pane.count > 0
            Layout.preferredWidth: clearText.implicitWidth + 32; Layout.preferredHeight: 36; radius: 18
            color: Qt.rgba(1, 1, 1, clearTap.pressed ? 0.22 : 0.12)
            scale: clearTap.pressed ? 0.97 : 1
            Press on scale {}
            Text { id: clearText; anchors.centerIn: parent; text: "清除"; color: "white"; font.pixelSize: 15; font.weight: Font.DemiBold }
            TapHandler { id: clearTap; margin: 10; gesturePolicy: TapHandler.ReleaseWithinBounds; onTapped: { backend.haptic(); pane.clearAll() } }
        }
    }

    Text {
        visible: pane.count === 0
        anchors { left: parent.left; right: parent.right; top: head.bottom; topMargin: 72 }
        horizontalAlignment: Text.AlignHCenter
        text: "没有通知"
        color: Qt.rgba(1, 1, 1, 0.5); font.pixelSize: 16
    }

    ListView {
        id: list
        anchors { left: parent.left; right: parent.right; top: head.bottom; topMargin: 14; bottom: parent.bottom }
        model: sorted
        clip: true
        spacing: 10
        boundsBehavior: Flickable.StopAtBounds
        add: Transition { NumberAnimation { property: "opacity"; from: 0; to: 1; duration: 200 * pane.k; easing.type: Easing.OutCubic } }
        remove: Transition { NumberAnimation { property: "opacity"; to: 0; duration: 150 * pane.k; easing.type: Easing.OutCubic } }
        displaced: Transition { NumberAnimation { properties: "y"; duration: 220 * pane.k; easing.type: Easing.OutCubic } }

        delegate: Item {
            id: card
            required property var model
            required property int index
            width: ListView.view.width
            height: box.height
            readonly property bool canOpen: !!model.hasDefaultAction && !model.expired

            Rectangle {
                id: box
                property real dx: 0
                property real flyAlpha: 1
                width: parent.width
                height: col.implicitHeight + 28
                radius: 16
                color: Qt.rgba(1, 1, 1, tap.pressed && card.canOpen ? 0.20 : 0.12)
                Behavior on color { ColorAnimation { duration: 120 * pane.k; easing.type: Easing.OutCubic } }
                scale: tap.pressed && card.canOpen ? 0.98 : 1
                Press on scale {}
                transform: Translate { x: box.dx }
                Behavior on dx { enabled: !drag.active && !flyOut.running; NumberAnimation { duration: 200 * pane.k; easing.type: Easing.OutCubic } }
                opacity: flyAlpha * (1 - Math.min(0.7, Math.abs(dx) / Math.max(1, width)))

                ColumnLayout {
                    id: col
                    anchors { left: parent.left; right: parent.right; top: parent.top; margins: 14; leftMargin: 16; rightMargin: 16 }
                    spacing: 6
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8
                        Kirigami.Icon {
                            Layout.preferredWidth: 20; Layout.preferredHeight: 20
                            source: card.model.applicationIconName || card.model.desktopEntry || "preferences-desktop-notification"
                        }
                        Text {
                            Layout.fillWidth: true; elide: Text.ElideRight
                            text: card.model.applicationName || "通知"
                            color: Qt.rgba(1, 1, 1, 0.7); font.pixelSize: 13; font.weight: Font.DemiBold
                        }
                        Text {
                            text: pane.ago(card.model.created)
                            color: Qt.rgba(1, 1, 1, 0.5); font.pixelSize: 13
                        }
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 12
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 3
                            Text {
                                Layout.fillWidth: true; elide: Text.ElideRight
                                text: card.model.summary || ""
                                color: "white"; font.pixelSize: 16; font.weight: Font.DemiBold
                                textFormat: Text.PlainText
                            }
                            Text {
                                Layout.fillWidth: true
                                visible: text !== ""
                                text: card.model.body || ""
                                color: Qt.rgba(1, 1, 1, 0.82); font.pixelSize: 14; lineHeight: 1.25
                                wrapMode: Text.Wrap; maximumLineCount: 3; elide: Text.ElideRight
                                textFormat: Text.StyledText
                            }
                        }
                        // the notification's own picture (a screenshot, a sender's avatar), when it sent one
                        Kirigami.Icon {
                            visible: !!card.model.image || !!card.model.iconName
                            Layout.preferredWidth: 48; Layout.preferredHeight: 48
                            source: card.model.image || card.model.iconName || ""
                        }
                    }
                }

                TapHandler {
                    id: tap
                    enabled: card.canOpen && !flyOut.running
                    gesturePolicy: TapHandler.ReleaseWithinBounds
                    onTapped: {
                        backend.haptic()
                        model.invokeDefaultAction(card.model.notificationId, NotificationManager.Notifications.None)
                        pane.invoked()
                    }
                }
                // sideways past a third of the card (or a flick) flies it out then removes it. The offset and speed
                // are kept from the last move (with 80 ms staleness decay) because Qt 6.10 zeroes activeTranslation
                // and velocity by the time onActiveChanged fires.
                DragHandler {
                    id: drag
                    target: null
                    enabled: !flyOut.running
                    yAxis.enabled: false
                    property real vx: 0
                    property real lastMoveMs: 0
                    onCentroidChanged: if (active) {
                        box.dx = centroid.scenePosition.x - centroid.scenePressPosition.x
                        vx = centroid.velocity.x
                        lastMoveMs = Date.now()
                    }
                    onActiveChanged: if (active) {
                        box.dx = centroid.scenePosition.x - centroid.scenePressPosition.x
                        vx = 0
                        lastMoveMs = Date.now()
                    } else {
                        const effVx = Date.now() - lastMoveMs > 80 ? 0 : vx
                        if (Math.abs(box.dx) > box.width / 3 || (Math.abs(box.dx) > 40 && Math.abs(effVx) > 600)) {
                            backend.haptic()
                            flyOut.dismissId = card.model.notificationId
                            flyOut.tx = box.dx >= 0 ? box.width : -box.width
                            flyOut.start()
                        } else {
                            box.dx = 0
                        }
                    }
                }
                SequentialAnimation {
                    id: flyOut
                    property real tx: 0
                    property int dismissId: -1
                    ParallelAnimation {
                        NumberAnimation { target: box; property: "dx"; to: flyOut.tx; duration: 140 * pane.k; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.23, 1, 0.32, 1, 1, 1] }
                        NumberAnimation { target: box; property: "flyAlpha"; to: 0; duration: 140 * pane.k; easing.type: Easing.OutCubic }
                    }
                    ScriptAction { script: if (flyOut.dismissId >= 0) model.close(flyOut.dismissId) }
                }
            }
        }
    }
}
