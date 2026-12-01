// Notification banners (phase 2 of the vivo-style shell, 2026-10-22). y700-shellbar is the session's notification
// server: the Notifications model below is libnotificationmanager's, the one plasmashell's applet ran; its first
// instance registers org.freedesktop.Notifications (src/main.cpp sets _plasma_dbus_master, so it takes the name
// over from whoever has it and keeps it). The control centre's notification centre (NotesPane.qml) watches this
// server (org.kde.NotificationWatcher), so what comes up here is there too, and an expiry here marks it there.
// A new notification is a banner at the top of the screen, OriginOS style: a frosted card, centred, the newest on
// top, three at most (more wait in the model and come up as these go). It goes by itself after 5 s (longer for a
// long body, 10 s at most; an app's own timeout as given; a critical one stays until a finger sends it off), on a
// swipe up or sideways (expired: still in the notification centre), on a tap (the notification's default action,
// then closed, as vivo does; just expired when it has none) or on one of its action buttons. The banners' own
// clocks, not the model's: that one is the 3-minute history expiry. When the curtain comes down every banner is
// expired at once, the waiting ones too: the centre shows them all. Only the cards take touches (setInputRects)
// and are blurred (setBlurRects); the window is a 680 px band hung from the top edge, KWin centres it (src/main.cpp).
// Do not disturb (11-03; fn+F6 on the Magic Keyboard -> shell.toggleDoNotDisturb()): only critical notifications
// come up as banners, the rest go straight to the notification centre and do not come up when it is switched off.
import QtQuick
import QtQuick.Window
import org.kde.kirigami as Kirigami
import org.kde.notificationmanager as NotificationManager

Window {
    id: win
    required property var shellRoot
    readonly property var r: shellRoot
    width: 680
    height: 480
    color: "transparent"
    flags: Qt.FramelessWindowHint
    title: "y700-banners"

    readonly property int cardTop: 40        // screen y of the first card: under the 28 px status bar (the mockup's 38)
    readonly property int radius: 22

    NotificationManager.Notifications {
        id: notes
        showNotifications: true
        showJobs: false                      // KIO / job progress stays out (README「有意不做」)
        showExpired: false
        showDismissed: false
        limit: 3
        // do not disturb: what the server marks as added during it (Server.inhibited, below; it marks every one) stays
        // out, except the urgencies here. libnotificationmanager 6.6.6 applies urgencies only to those marked rows:
        // urgencies alone let a normal one through (bed 11-03), so both. The marks go when it goes off, so what came in
        // meanwhile is expired just before (held, below)
        urgencies: win.dnd ? NotificationManager.Notifications.CriticalUrgency
                           : NotificationManager.Notifications.LowUrgency | NotificationManager.Notifications.NormalUrgency
                             | NotificationManager.Notifications.CriticalUrgency
        showAddedDuringInhibition: false
        groupMode: NotificationManager.Notifications.GroupDisabled
        sortMode: NotificationManager.Notifications.SortByDate
        sortOrder: Qt.DescendingOrder
        Component.onCompleted: {
            window = win;                    // the xdg-activation token a tapped notification's app gets
            shell.log("notifications: serving org.freedesktop.Notifications");
        }
    }

    // Do not disturb, kept where plasmashell's applet kept it (plasmanotifyrc [DoNotDisturb] Until, a year ahead
    // when switched on, as the applet did), so it outlives a restart; the server's Inhibited tells the apps.
    // Date.now() is read when the setting changes, not as time goes: nothing here sets an "until" closer than a year
    NotificationManager.Settings { id: notifSettings; live: true }
    readonly property bool dnd: {
        const until = notifSettings.notificationsInhibitedUntil;
        return !!until && !isNaN(until.getTime()) && until.getTime() > Date.now();
    }
    onDndChanged: shell.log("do not disturb " + (dnd ? "on" : "off"))
    Binding { target: NotificationManager.Server; property: "inhibited"; value: win.dnd }
    // every notification still up, marked rows too: while do not disturb is on, the non-critical ones are exactly
    // those that came in during it (it expires what is up as it goes on). They are expired just before it goes off,
    // or they would all come up late as the marks go (bed 11-03); they wait in the notification centre
    NotificationManager.Notifications {
        id: held
        showNotifications: true
        showJobs: false
        showExpired: false
        showDismissed: false
        groupMode: NotificationManager.Notifications.GroupDisabled
    }

    // mapped while there is a card, and a moment longer so a leaving card finishes its fade; never under the curtain.
    // The model's rows, not the ListView's count: a ListView only signals countChanged when its window polishes (lays
    // out before a frame), and a hidden window never does - so a window waiting for list.count > 0 stays hidden
    // for good (bed, 10-22: rows came in, no banner). Nor notes.count: libnotificationmanager emits its countChanged
    // from the filter layer's rowsInserted/rowsRemoved, before the sort and limit layers above have the row, so a
    // binding on it reads the old number - a lone notification read 0 and stayed hidden until the next one came,
    // then both showed (bed and the real journal, 10-31: banners only ever in pairs). The outer model's own row
    // signals come once the row is in.
    function expireAll() {
        for (let k = 0; k < 200 && notes.rowCount() > 0; k++) notes.expire(notes.index(0, 0));
    }
    property int rows: 0
    Connections {
        target: notes
        function onRowsInserted() {
            win.rows = notes.rowCount();
            if (shell.ccOpen) Qt.callLater(win.expireAll);
        }
        function onRowsRemoved() { win.rows = notes.rowCount() }
        function onModelReset() { win.rows = notes.rowCount() }
        function onLayoutChanged() { win.rows = notes.rowCount() }
    }
    readonly property bool want: r.ready && !shell.ccOpen && rows > 0
    onWantChanged: if (!want) linger.restart()
    // every duration here is times k, the system's animation speed (Kirigami's longDuration: 200 ms at 1x); so
    // is the time the window stays mapped for the last card's way out
    readonly property real k: Kirigami.Units.longDuration / 200
    Timer { id: linger; interval: Math.ceil(240 * win.k) }
    visible: want || (r.ready && !shell.ccOpen && linger.running)

    // the curtain shows them all: the banners are done, and so are the ones waiting behind the three. Row 0 until
    // none is left: an expired row leaves the model and the limit lets the next waiting one up in its place, so a
    // pass over the rowCount() (= 3) rows there were left the waiting ones to come back as banners, with a fresh
    // clock, when the curtain went (10-31 审计 D1). 200: a bound, in case an expire ever leaves its row in
    Connections {
        target: shell
        function onCcOpenChanged() {
            win.expireAll();
        }
        // switched on: the banners up now are done as under the curtain (they would come back when it goes off)
        function onDndToggleRequested() {
            if (win.dnd) {
                // from the end: an expired row leaves, the ones before it keep their index; a critical one is up
                // as a banner already and stays
                let n = 0;
                for (let i = held.rowCount() - 1; i >= 0; i--) {
                    const ix = held.index(i, 0);
                    if (held.data(ix, NotificationManager.Notifications.UrgencyRole) === NotificationManager.Notifications.CriticalUrgency) continue;
                    held.expire(ix);
                    n++;
                }
                if (n) shell.log("do not disturb: " + n + " held back, to the notification centre");
                notifSettings.notificationsInhibitedUntil = undefined;   // reset: off
            } else {
                for (let k = 0; k < 200 && notes.rowCount() > 0; k++) notes.expire(notes.index(0, 0));
                const until = new Date();
                until.setFullYear(until.getFullYear() + 1);
                notifSettings.notificationsInhibitedUntil = until;
            }
            notifSettings.save();
        }
    }

    // blur + input follow the cards (while they come in, move down, follow the finger and fade out). A card under
    // half visible has none: the blur stayed where a swiped card had been, a plain patch left behind (wuji 11-14)
    function sync() {
        if (!visible) return;
        const rects = [];
        for (const c of list.contentItem.children) {
            if (!c.isCard || c.opacity * c.shown < 0.5) continue;
            rects.push({ x: Math.round(list.x + c.x + c.offX), y: Math.round(list.y + c.y + c.offY), w: Math.round(c.width), h: Math.round(c.height) });
        }
        shell.setBlurRects(win, rects, win.radius);
        shell.setInputRects(win, rects);
    }
    onVisibleChanged: Qt.callLater(sync)

    ListView {
        id: list
        y: win.cardTop
        width: win.width
        height: win.height - y
        model: notes
        interactive: false
        spacing: 10
        onCountChanged: Qt.callLater(win.sync)
        // in: from 40 px above its place (the mockup); out: a fade with a touch of shrink, never from nothing
        add: Transition {
            NumberAnimation { property: "opacity"; from: 0; to: 1; duration: 200 * win.k; easing.type: Easing.OutCubic }
            NumberAnimation { property: "y"; from: -40; duration: 260 * win.k; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.23, 1, 0.32, 1, 1, 1] }
        }
        displaced: Transition {
            NumberAnimation { property: "y"; duration: 220 * win.k; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.23, 1, 0.32, 1, 1, 1] }
        }
        remove: Transition {
            NumberAnimation { property: "opacity"; to: 0; duration: 180 * win.k; easing.type: Easing.OutCubic }
            NumberAnimation { property: "scale"; to: 0.96; duration: 180 * win.k; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.23, 1, 0.32, 1, 1, 1] }
        }
        delegate: Banner {}
    }

    component Banner: Item {
        id: card
        required property int index
        required property var model
        readonly property bool isCard: true
        readonly property real offX: body.dx
        readonly property real offY: body.dy
        readonly property real shown: body.opacity
        width: list.width
        height: body.height
        onYChanged: Qt.callLater(win.sync)
        onHeightChanged: Qt.callLater(win.sync)
        onOffXChanged: Qt.callLater(win.sync)
        onOffYChanged: Qt.callLater(win.sync)
        onShownChanged: Qt.callLater(win.sync)
        onOpacityChanged: Qt.callLater(win.sync)
        Component.onDestruction: Qt.callLater(win.sync)
        Component.onCompleted: shell.log("banner + " + model.summary)
        function expire() { notes.expire(notes.index(card.index, 0)) }

        // the banner's clock: 5 s, +40 ms a character of body past 40, 10 s at most; an app's own timeout as given
        // (2-15 s); 0 (critical urgency) = not by itself. Paused under a finger and while the window is hidden
        readonly property int ttl: model.timeout > 0 ? Math.min(15000, Math.max(2000, model.timeout))
                                 : 5000 + Math.min(5000, Math.max(0, String(model.body || "").length - 40) * 40)
        Timer {
            id: clock
            interval: card.ttl
            running: card.model.timeout !== 0 && win.visible && !tap.pressed && body.pillsPressed === 0 && !drag.active && !flyOut.running
            onTriggered: { shell.log("banner expired: " + card.model.summary); card.expire() }
        }

        Item {
            id: body
            property int pillsPressed: 0
            property real flyAlpha: 1
            readonly property real dragAlpha: drag.active
                ? Math.max(0.45, 1 - Math.max(Math.abs(dx) / Math.max(1, width), Math.max(0, -dy) / Math.max(1, height + 40)) * 0.6)
                : 1
            opacity: flyAlpha * dragAlpha
            width: card.width
            height: Math.max(44, column.height) + 32
            // the press feedback of the whole shell (Press.qml: vivo's pair of curves; 11-13, before: 160 ms on
            // (0.23, 1, 0.32, 1) both ways, and 0.96 on the action pills); skip while an action pill owns the press
            scale: tap.pressed && pillsPressed === 0 ? 0.97 : 1
            Press on scale {}
            // the finger moves the card; let go short of the threshold and it comes back, past it and it leaves
            property real dx: 0
            property real dy: 0
            transform: Translate { x: body.dx; y: body.dy }
            Behavior on dx { enabled: !drag.active && !flyOut.running; NumberAnimation { duration: 200 * win.k; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.23, 1, 0.32, 1, 1, 1] } }
            Behavior on dy { enabled: !drag.active && !flyOut.running; NumberAnimation { duration: 200 * win.k; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.23, 1, 0.32, 1, 1, 1] } }

            Rectangle {   // material: a tint over the blur behind, a 1 px rim (the mockup's banner)
                anchors.fill: parent
                radius: win.radius
                color: Qt.rgba(30 / 255, 32 / 255, 38 / 255, 0.62)
                border.width: 1
                border.color: Qt.rgba(1, 1, 1, 0.10)
            }
            Kirigami.Icon {   // the app
                x: 18; y: 16
                width: 44; height: 44
                source: card.model.applicationIconName || card.model.desktopEntry || "preferences-desktop-notification"
                roundToIconSize: false
            }
            Column {
                id: column
                x: 18 + 44 + 14
                y: 16
                width: card.width - x - 18 - (pic.visible ? 44 + 14 : 0)
                spacing: 3
                Text {
                    width: parent.width
                    color: Qt.rgba(1, 1, 1, 0.7)
                    font.pixelSize: 12
                    font.weight: Font.DemiBold
                    elide: Text.ElideRight
                    text: card.model.applicationName || ""
                    visible: text.length > 0
                }
                Text {
                    width: parent.width
                    color: "white"
                    font.pixelSize: 15
                    font.weight: Font.DemiBold
                    wrapMode: Text.Wrap
                    maximumLineCount: 2
                    elide: Text.ElideRight
                    text: card.model.summary || ""
                }
                Text {
                    width: parent.width
                    color: Qt.rgba(1, 1, 1, 0.75)
                    font.pixelSize: 14
                    wrapMode: Text.Wrap
                    maximumLineCount: 2
                    elide: Text.ElideRight
                    textFormat: Text.StyledText
                    text: card.model.body || ""
                    visible: text.length > 0
                }
                Row {   // the notification's actions as pills (vivo); the default action is the card itself
                    id: actions
                    readonly property var labels: card.model.actionLabels || []
                    visible: labels.length > 0
                    spacing: 8
                    topPadding: 6
                    Repeater {
                        model: actions.labels
                        Rectangle {
                            id: pill
                            required property string modelData
                            required property int index
                            height: 30
                            width: pillText.implicitWidth + 28
                            radius: 15
                            color: Qt.rgba(1, 1, 1, pillTap.pressed ? 0.26 : 0.16)
                            scale: pillTap.pressed ? 0.97 : 1
                            Press on scale {}
                            Text {
                                id: pillText
                                anchors.centerIn: parent
                                color: "white"
                                font.pixelSize: 13
                                font.weight: Font.DemiBold
                                text: pill.modelData
                            }
                            TapHandler {
                                id: pillTap
                                margin: 8
                                gesturePolicy: TapHandler.ReleaseWithinBounds
                                property bool counted: false
                                onPressedChanged: {
                                    if (pressed && !counted) { counted = true; body.pillsPressed++; }
                                    else if (!pressed && counted) { counted = false; body.pillsPressed = Math.max(0, body.pillsPressed - 1); }
                                }
                                Component.onDestruction: if (counted) body.pillsPressed = Math.max(0, body.pillsPressed - 1)
                                onTapped: {
                                    shell.haptic();
                                    shell.log("banner action: " + pill.modelData);
                                    notes.invokeAction(notes.index(card.index, 0), card.model.actionNames[pill.index],
                                                       NotificationManager.Notifications.Close);
                                }
                            }
                        }
                    }
                }
            }
            Kirigami.Icon {   // the notification's own picture, if any (a received image, a screenshot)
                id: pic
                x: card.width - 18 - 44; y: 16
                width: 44; height: 44
                visible: !!card.model.image || !!card.model.iconName
                source: card.model.image || card.model.iconName || ""
                roundToIconSize: false
            }

            TapHandler {
                id: tap
                onTapped: (eventPoint) => {
                    // a tap on or within 8 px of a pill is the pill's (both handlers see it: this one lets it be)
                    if (actions.visible) {
                        const ap = actions.mapFromItem(body, eventPoint.position);
                        if (ap.x >= -8 && ap.x <= actions.width + 8 && ap.y >= -8 && ap.y <= actions.height + 8) return;
                    }
                    shell.log("banner tapped: " + card.model.summary);
                    if (card.model.hasDefaultAction) notes.invokeDefaultAction(notes.index(card.index, 0), NotificationManager.Notifications.Close);
                    else card.expire();
                }
            }
            DragHandler {
                id: drag
                target: null
                property string axis: ""
                property real lastVx: 0
                property real lastVy: 0
                property real lastMoveMs: 0
                onCentroidChanged: if (active) {
                    lastVx = centroid.velocity.x;
                    lastVy = centroid.velocity.y;
                    lastMoveMs = Date.now();
                }
                onActiveTranslationChanged: if (active) {
                    const tx = activeTranslation.x, ty = activeTranslation.y;
                    if (axis === "" && (Math.abs(tx) > 8 || Math.abs(ty) > 8))
                        axis = Math.abs(tx) > Math.abs(ty) ? "x" : "y";
                    if (axis === "x") {
                        body.dx = tx;
                        body.dy = 0;
                    } else if (axis === "y") {
                        body.dx = 0;
                        body.dy = ty > 0 ? Math.pow(ty, 0.7) * 0.5 : ty;
                    } else {
                        body.dx = tx;
                        body.dy = ty > 0 ? Math.pow(ty, 0.7) * 0.5 : ty;
                    }
                }
                onActiveChanged: {
                    if (active) { axis = ""; lastVx = 0; lastVy = 0; lastMoveMs = Date.now(); return; }
                    const stale = Date.now() - lastMoveMs > 80;
                    const vx = stale ? 0 : lastVx, vy = stale ? 0 : lastVy;
                    const upOut = axis !== "x" && (body.dy < -40 || (body.dy < -12 && vy < -450));
                    const sideOut = axis !== "y" && (Math.abs(body.dx) > 120 || (Math.abs(body.dx) > 36 && Math.abs(vx) > 650));
                    if (upOut || sideOut) {
                        shell.haptic();
                        shell.log("banner swiped: " + card.model.summary);
                        flyOut.tx = sideOut ? (body.dx >= 0 ? body.width : -body.width) : body.dx;
                        flyOut.ty = upOut ? -(card.y + win.cardTop + body.height) : body.dy;
                        flyOut.start();
                    } else {
                        body.dx = 0; body.dy = 0;
                    }
                }
            }
            // off the way the finger sent it, then expired (the remove transition then fades what is left: nothing)
            SequentialAnimation {
                id: flyOut
                property real tx: 0
                property real ty: 0
                ParallelAnimation {
                    NumberAnimation { target: body; property: "dx"; to: flyOut.tx; duration: 160 * win.k; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.23, 1, 0.32, 1, 1, 1] }
                    NumberAnimation { target: body; property: "dy"; to: flyOut.ty; duration: 160 * win.k; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.23, 1, 0.32, 1, 1, 1] }
                    NumberAnimation { target: body; property: "flyAlpha"; to: 0; duration: 160 * win.k; easing.type: Easing.OutCubic }
                }
                ScriptAction { script: card.expire() }
            }
        }
    }
}
