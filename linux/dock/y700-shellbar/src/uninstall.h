// The app grid's 「卸载」: an app off the tablet through the channel that installed it, never around it.
//   deb      PackageKit, the system's package service (Discover's way): the package that owns the app's .desktop
//            file (SearchFiles), what removing it would take along (RemovePackages, simulated: no password), then the
//            removal itself, for which PackageKit asks polkit and polkit the session's agent (polkit-kde-agent's
//            password box). plan() says beforehand whether that box will come (pkcheck: the same polkit question
//            for our own process) and refuses a removal that would take a part of the desktop along (CORE).
//   flatpak  `flatpak uninstall` (system or user installation; the system one asks polkit's
//            org.freedesktop.Flatpak.app-uninstall, which Ubuntu's rules give a sudo-group user without a password)
//   steam    handed to Steam (steam://uninstall/<game>): Steam's own dialog asks and does it.
// Nothing here runs anything as root, sees a password, or goes around the password box (README 「有意不做」).
// Y700_SHELLBAR_PK_BUS=session (the test bed): PackageKit on the session bus (tests/fake-pk.py), not the system bus.
#pragma once
#include <QHash>
#include <QObject>
#include <QStringList>
#include <QVariantMap>
#include <functional>

class Apps;
class QWindow;

class Uninstall : public QObject
{
    Q_OBJECT
    Q_PROPERTY(bool busy READ busy NOTIFY busyChanged)
public:
    explicit Uninstall(Apps *apps, QObject *parent = nullptr);
    bool busy() const { return m_busy; }
    // what uninstalling app id would do: planned(id, {ok, why, extra, password}). why (not ok): noowner / core /
    // denied / busy / error; extra: the names of the other packages it takes along; password: the box will come
    Q_INVOKABLE void plan(const QString &id);
    // do it (deb / flatpak after plan() said ok; steam at once): progress(id, "auth" | "run") on the way,
    // done(id, ok, text) at the end (text: what the grid's toast says)
    Q_INVOKABLE void run(const QString &id, QWindow *from);

Q_SIGNALS:
    void busyChanged();
    void planned(const QString &id, const QVariantMap &plan);
    void progress(const QString &id, const QString &what);
    void done(const QString &id, bool ok, const QString &text);

private:
    void setBusy(bool on);
    void check(const QString &action, std::function<void(int)> then);
    void withToken(QWindow *from, const QString &action, std::function<void()> then);
    void gone(const QString &id, const QVariantMap &e);
    void runDeb(const QString &id, const QVariantMap &e);
    void runFlatpak(const QString &id, const QVariantMap &e);

    Apps *m_apps;
    bool m_busy = false;
    QHash<QString, QStringList> m_ids;   // app id -> the package ids plan() found
    QHash<QString, bool> m_password;
};
