// The applications the dock and the app grid know: every .desktop file in the XDG application dirs (user first,
// then /usr/local, /usr, flatpak, snap) plus the ones only on the desktop (~/Desktop, e.g. CarPlay).
// Parsed here (no KService dev headers on the tablet; the keys we need are few): the [Desktop Entry] group, and the
// [Desktop Action X] groups its Actions= names (the app's own quick actions: the app grid's long-press menu).
// Rescanned 2 s after any of those dirs changes.
// Pinned apps are a plain list of desktop ids in $XDG_CONFIG_HOME/y700-shellbar/pinned (~/.config: the session sets
// no XDG_CONFIG_HOME; the test bed does, so its pins are its own). The icons taken off the app grid (its 「删除」)
// are another such list, .../hidden: the app stays installed and everything else still knows it (entry(), byKey,
// the dock), only `all` leaves it out; hiddenApps lists them for the grid's 「已删除的图标」.
// Each entry says where it came from, "kind" (the grid's 「卸载」, src/uninstall.h): deb (/usr/share), flatpak /
// flatpak-user, snap, ours (/usr/local: our own installs), user (~/.local), desktop (~/Desktop only), and from the
// Exec line steam (a Steam game's shortcut) and pwa (a Chrome web app); System Settings and Discover are core.
// A user copy that shadows a system file takes that file's kind, and its path as "pkgpath" (the file a package
// owns): the app is still the package's.
// Launching runs the Exec line ourselves inside its own systemd scope (app-y700-<id>-<n>.scope, like Plasma's
// app-*.scope), so restarting y700-shellbar.service never takes a launched app down with it, and hands the new app
// an xdg-activation token so KWin raises it.
// Y700_SHELLBAR_APPDIRS=DIR (the test bed, tests/applongpress-run.sh): DIR/user, ours, deb, flatpak, flatpak-user,
// snap and desktop instead of the real dirs.
#pragma once
#include <QFileSystemWatcher>
#include <QObject>
#include <QSet>
#include <QStringList>
#include <QTimer>
#include <QVariantList>
#include <QVariantMap>

class QWindow;

class Apps : public QObject
{
    Q_OBJECT
    // [{id, name, icon, path, kind, pkgpath, flatpak, canUninstall, actions: [{name, exec}], ...}], by name, without
    // the hidden ones
    Q_PROPERTY(QVariantList all READ all NOTIFY changed)
    Q_PROPERTY(QVariantMap byKey READ byKey NOTIFY changed)          // lower-case id or StartupWMClass -> id
    Q_PROPERTY(QStringList pinned READ pinned NOTIFY pinnedChanged)
    Q_PROPERTY(QVariantList hiddenApps READ hiddenApps NOTIFY changed)   // [{id, name, icon}], by name
public:
    explicit Apps(QObject *parent = nullptr);
    QVariantList all() const { return m_all; }
    QVariantMap byKey() const { return m_byKey; }
    QStringList pinned() const { return m_pinned; }
    QVariantList hiddenApps() const { return m_hiddenApps; }

    Q_INVOKABLE QVariantMap entry(const QString &id) const { return m_byId.value(id).toMap(); }
    // the desktop id for a key byKey knows (an id or a StartupWMClass, any case), "" if none
    QString idFor(const QString &key) const { return key.isEmpty() ? QString() : m_byKey.value(key.toLower()).toString(); }
    Q_INVOKABLE void launch(const QString &id, QWindow *from);
    // the same with files dropped on its dock icon (file:// or other URLs)
    Q_INVOKABLE void openWith(const QString &id, const QStringList &urls, QWindow *from);
    // the app's own quick action number i (its Actions= order), started as a tap on the app starts the app
    Q_INVOKABLE void launchAction(const QString &id, int i, QWindow *from);
    // start entry e (entry()'s map, or one with another Exec) the way launch() does, without the launched() signal
    void start(const QVariantMap &e, const QStringList &urls, QWindow *from);
    Q_INVOKABLE void togglePin(const QString &id);
    Q_INVOKABLE void setPinned(const QStringList &ids);   // the dock's drag reorder
    Q_INVOKABLE bool isPinned(const QString &id) const { return m_pinned.contains(id); }
    // the grid's 「删除」 and its undo / 「已删除的图标」 list
    Q_INVOKABLE void hide(const QString &id);
    Q_INVOKABLE void unhide(const QString &id);
    // the grid's 「加到桌面」: a launcher of it on the desktop already (its id, or another file with its Exec, the
    // scan's rule for ~/Desktop copies), and putting one there (false if the copy failed; the log says why)
    Q_INVOKABLE bool onDesktop(const QString &id) const { return m_onDesktop.contains(id); }
    Q_INVOKABLE bool addToDesktop(const QString &id);
    // an app just uninstalled (src/uninstall.cpp): off the grid, the dock and the hidden list at once, before the
    // rescan sees its file go
    void forget(const QString &id);

Q_SIGNALS:
    void changed();
    void pinnedChanged();
    void launched(const QString &id);

private:
    void scan();
    void filter();   // m_all / m_hiddenApps from m_full and m_hidden
    void loadPinned();
    void savePinned();
    void loadHidden();
    void saveHidden();
    void exec(const QVariantMap &e, const QString &token, const QStringList &urls = {});

    QVariantList m_full, m_all, m_hiddenApps;
    QVariantMap m_byId, m_byKey;
    QStringList m_pinned, m_hidden;
    QSet<QString> m_onDesktop;
    QFileSystemWatcher m_watch;
    QTimer m_rescan;
    int m_seq = 0;
};
