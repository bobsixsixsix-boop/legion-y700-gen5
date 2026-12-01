// y700-klipper: Plasma's own clipboard manager (Klipper) without a panel. Plasma 6 runs Klipper inside the system
// tray's clipboard applet; the Y700 session has had no Plasma panel since 10-22 (the dock replaced it), so nothing ran
// it: a copy was gone as soon as the app that made it quit (copy in Chrome, close Chrome, paste in Konsole: nothing),
// and the keyboard's clipboard page (org.kde.klipper over D-Bus) stayed empty. This hosts the same Klipper from
// plasma-workspace's libklipper.so.6 with no window: it owns org.kde.klipper, keeps the history and, as on the desktop,
// takes the clipboard over when its owner goes away (klipperrc PreventEmptyClipboard, default on).
//
// libklipper ships no headers. Klipper::self() returns std::shared_ptr<Klipper>; the mangled name has no return type
// and Klipper's first base is QObject, so declaring it as shared_ptr<QObject> is the same call and the same object.
// If a plasma-workspace update changes that, this crashes at start and the checklist says so (README "剪贴板").
#include <KSignalHandler>
#include <QApplication>
#include <QDBusConnection>
#include <QDBusConnectionInterface>
#include <QDebug>
#include <csignal>
#include <memory>

class Klipper { public: static std::shared_ptr<QObject> self(); };

int main(int argc, char **argv)
{
    // Plasma sets QT_WAYLAND_RECONNECT=1. Qt then reconnects after a KWin crash, but KSystemClipboard's thread (KGuiAddons)
    // keeps its own wl_display, which stays hung up: its poll() returns at once forever, a core at 100 % (wuji 11-15,
    // KWin crashed at 01:26). Without reconnect Qt exits non-zero when KWin dies and the unit's Restart= starts us again.
    qunsetenv("QT_WAYLAND_RECONNECT");
    QApplication app(argc, argv);
    app.setApplicationName(QStringLiteral("y700-klipper"));
    app.setQuitOnLastWindowClosed(false);
    // A job Klipper starts on every copy holds a QEventLoopLocker; with no window Qt quits when that last lock is
    // released (exit 0 right after the first copy, 11-14 bed). Daemons like kded turn the quit lock off the same way.
    app.setQuitLockEnabled(false);
    // Two Klippers would both take the clipboard over and both write the history: if a panel's clipboard applet (or
    // anything else) already has the name, stay out.
    auto *iface = QDBusConnection::sessionBus().interface();
    if (!iface) {
        qCritical("y700-klipper: session D-Bus unavailable");
        return 1;
    }
    if (iface->isServiceRegistered(QStringLiteral("org.kde.klipper"))) {
        qInfo("y700-klipper: org.kde.klipper is already on the session bus, not starting a second Klipper");
        return 0;
    }
    std::shared_ptr<QObject> k = Klipper::self();
    if (!k) {
        qCritical("y700-klipper: Klipper::self() gave nothing");
        return 1;
    }
    // systemctl stop: leave through app.exec() so Klipper's destructor runs (it saves the history) before QApplication goes
    KSignalHandler::self()->watchSignal(SIGTERM);
    KSignalHandler::self()->watchSignal(SIGINT);
    QObject::connect(KSignalHandler::self(), &KSignalHandler::signalReceived, &app, &QCoreApplication::quit);
    qInfo().noquote() << "y700-klipper: up," << k->metaObject()->className();
    const int rc = app.exec();
    k.reset();
    return rc;
}
