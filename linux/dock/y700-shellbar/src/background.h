// The status bar's background apps (11-15, owner: 「把状态栏搞成类似 macOS 那样」; Steam with its window closed kept
// running, and nothing showed it: the Plasma panel's tray went with the panel). One list, laid out right to left
// left of Wi-Fi, newest leftmost:
//   sni   every StatusNotifierItem but the system ones (Category SystemServices: fcitx), from the control centre's
//         tray host (src/tray.cpp there, compiled in: CMakeLists): the app's own icon and menu
//   app   an app that runs but has had no window for 10 s and no tray icon of its own: one of the units under the
//         desktop user's app.slice (where the dock, Plasma and flatpak start apps) whose name gives a desktop file
//         the dock knows (Apps: shown ones only, NoDisplay left out). Units started by autostart count only once one
//         of them had a window in this run (agents never have one: geoclue's)
// The unit list comes from inotify on the app.slice cgroup directory (a unit's directory is made as it starts and
// removed as it ends), the windows from the task model (Main.qml setWindows), so nothing here runs while nothing
// starts, ends, or opens a window. The 10 s are one timer for the next app due.
// Quitting goes through linux/gesture's y700-appquit (the task switcher's swipe-away), as
// y700-appquit@menu-PID_WINPID....service: the same rules (Steam is asked to shut down, never while a game of it
// runs; a whole Electron family), "menu-" = asked for by name, so Telegram is not kept (appquit.py says how).
//   plan(key)  y700-appquit --plan: what a quit would do, for the menu ("game": the row turns into a warning)
//   quit(key)  starts the unit; the item is dimmed ("quitting") until it is gone, at most 20 s
// Y700_SHELLBAR_APPSLICE=DIR: another directory instead of app.slice (the sb-bed's fake units); without it and
// outside a user manager (the sb-bed's shellbar) no units are watched at all. Y700_APPQUIT=PROGRAM: another
// y700-appquit for plan() (the sb-bed's stub).
#pragma once
#include <QElapsedTimer>
#include <QHash>
#include <QObject>
#include <QSet>
#include <QStringList>
#include <QTimer>
#include <QVariantList>

class Apps;
class QSocketNotifier;
class Tray;

class Background : public QObject
{
    Q_OBJECT
    // [{key, kind ("sni" | "app"), app (desktop id or ""), label, icon (image://sni url | icon name | ""), hasMenu,
    // itemIsMenu, quitting}], oldest first. key: the tray's "service/path", or "app:<desktop id>"
    Q_PROPERTY(QVariantList items READ items NOTIFY itemsChanged)
    // their keys, the same order; changes only when one comes or goes (the QML's slots are made from this)
    Q_PROPERTY(QStringList keys READ keys NOTIFY keysChanged)
public:
    Background(Tray *tray, Apps *apps, QObject *parent = nullptr);
    ~Background() override;
    QVariantList items() const { return m_list; }
    QStringList keys() const { return m_keys; }

    // every window there is: [{pid, id}] (id = its desktop id, "" if unknown); Main.qml on every change
    Q_INVOKABLE void setWindows(const QVariantList &wins);
    Q_INVOKABLE void plan(const QString &key);              // -> planned(key, "ok" | "game" | "keep" | "gone")
    Q_INVOKABLE void quit(const QString &key);
    Q_INVOKABLE void markQuitting(const QString &key);      // the app's own quit entry was tapped

Q_SIGNALS:
    void itemsChanged();
    void keysChanged();
    void planned(const QString &key, const QString &verdict);

private:
    struct Sni
    {
        qint64 since = 0;       // m_clock when first listed
        QString app;            // its desktop id, "" while unknown
        QString unit;           // the owner's app unit, "" if it has none (xembedsniproxy)
        int pid = 0;            // the owner's pid
    };
    void watchSlice();
    void readInotify();
    void kick();
    void refresh();
    void trayChanged();
    void resolveSni(const QString &key, const QString &service);
    QString appOf(const QString &unit, bool *autostart) const;
    int quitPid(const QString &key);
    QString instance(const QString &key);

    Tray *m_tray;
    Apps *m_apps;
    QString m_slice;                        // the app.slice directory, "" = none
    int m_fd = -1, m_wd = -1, m_pwd = -1;    // inotify: app.slice, its parent (app.slice may come and go)
    QSocketNotifier *m_notifier = nullptr;
    QTimer m_kick, m_due;
    QElapsedTimer m_clock;
    QList<QPair<int, QString>> m_windows;   // (pid, desktop id)
    QHash<int, QString> m_pidUnit;          // a window's pid -> its unit
    QHash<QString, Sni> m_sni;              // tray key -> what it belongs to
    QHash<QString, qint64> m_since;         // desktop id -> windowless since (m_clock)
    QSet<QString> m_hadWindow;              // desktop ids seen with a window in this run
    QHash<QString, QStringList> m_units;    // desktop id -> its units, as of the last refresh
    QHash<QString, qint64> m_quitting;      // key -> asked at (m_clock)
    QVariantList m_list;
    QStringList m_keys;
};
