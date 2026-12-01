#include "uninstall.h"
#include "apps.h"
#include <KWaylandExtras>
#include <QCoreApplication>
#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusObjectPath>
#include <QDBusPendingCallWatcher>
#include <QDBusPendingReply>
#include <QFile>
#include <QFutureWatcher>
#include <QProcess>
#include <QTimer>
#include <QWindow>
#include <cstdio>
#include <memory>

static const char PK[] = "org.freedesktop.PackageKit";
static const char PK_TX[] = "org.freedesktop.PackageKit.Transaction";
// PackageKit 1.3's numbers (the tablet's 1.3.4 typelib; master's 2.x renumbered some). Filters and flags are bit
// values: 1 << the enum
static const qulonglong PK_FILTER_INSTALLED = 1 << 2;
static const qulonglong PK_FLAG_NONE = 1 << 0, PK_FLAG_SIMULATE = 1 << 2;
static const uint PK_INFO_REMOVING = 13, PK_EXIT_SUCCESS = 1;
static const uint PK_STATUS_WAIT = 1, PK_STATUS_FINISHED = 18, PK_STATUS_WAITING_FOR_AUTH = 31;
static const uint PK_ERROR_TRANSACTION_CANCELLED = 17, PK_ERROR_CANNOT_REMOVE_SYSTEM_PACKAGE = 20,
                  PK_ERROR_CANNOT_GET_LOCK = 26, PK_ERROR_NOT_AUTHORIZED = 48;

// a removal that takes any of these along would leave no desktop, no way in, or no way to put it back
static const QStringList CORE = {
    "plasma-desktop", "plasma-workspace", "plasma-mobile", "kwin-wayland", "kwin-x11", "kwin-common", "sddm",
    "systemsettings", "plasma-discover", "polkit-kde-agent-1", "packagekit", "flatpak", "kde-plasma-desktop",
    "kde-standard", "kde-full", "kubuntu-desktop", "ubuntu-desktop", "ubuntu-desktop-minimal", "task-kde-desktop",
    "task-desktop", "network-manager", "openssh-server", "tailscale", "sudo", "polkitd", "dbus", "systemd"};

static QDBusConnection pkBus()
{
    return qEnvironmentVariable("Y700_SHELLBAR_PK_BUS") == "session" ? QDBusConnection::sessionBus() : QDBusConnection::systemBus();
}

// One PackageKit transaction: CreateTransaction, its signals, SetHints, the call; Package and Status on the way,
// onEnd once (Finished, or the call failing, or the timeout)
class PkTx : public QObject
{
    Q_OBJECT
public:
    PkTx(QObject *parent, int timeoutMs) : QObject(parent), m_bus(pkBus())
    {
        if (timeoutMs > 0) QTimer::singleShot(timeoutMs, this, [this] { m_details = "no answer from PackageKit"; end(false); });
    }
    std::function<void(uint, const QString &)> onPackage;
    std::function<void(uint)> onStatus;
    std::function<void(bool, uint, const QString &)> onEnd;   // success, PackageKit's error code (0: none), details

    void call(const QString &method, const QVariantList &args)
    {
        auto *w = new QDBusPendingCallWatcher(m_bus.asyncCall(QDBusMessage::createMethodCall(PK, "/org/freedesktop/PackageKit", PK, "CreateTransaction")), this);
        connect(w, &QDBusPendingCallWatcher::finished, this, [this, method, args](QDBusPendingCallWatcher *w) {
            w->deleteLater();
            QDBusPendingReply<QDBusObjectPath> r = *w;
            if (r.isError()) { m_details = r.error().message(); end(false); return; }
            const QString path = r.value().path();
            // the match rules go out before the call on the same connection, so no signal is missed
            m_bus.connect(PK, path, PK_TX, "Package", this, SLOT(package(uint,QString,QString)));
            m_bus.connect(PK, path, PK_TX, "ErrorCode", this, SLOT(errorCode(uint,QString)));
            m_bus.connect(PK, path, PK_TX, "Finished", this, SLOT(finished(uint,uint)));
            m_bus.connect(PK, path, "org.freedesktop.DBus.Properties", "PropertiesChanged", this, SLOT(props(QString,QVariantMap,QStringList)));
            QDBusMessage hints = QDBusMessage::createMethodCall(PK, path, PK_TX, "SetHints");
            hints << QStringList{"locale=zh_CN.UTF-8", "interactive=true"};
            m_bus.asyncCall(hints);
            QDBusMessage m = QDBusMessage::createMethodCall(PK, path, PK_TX, method);
            m.setArguments(args);
            auto *c = new QDBusPendingCallWatcher(m_bus.asyncCall(m), this);
            connect(c, &QDBusPendingCallWatcher::finished, this, [this](QDBusPendingCallWatcher *c) {
                c->deleteLater();
                if (c->isError()) { m_details = c->error().message(); end(false); }
            });
        });
    }

public Q_SLOTS:
    // info: the low 16 bits (1.2+ may put an update's severity above them)
    void package(uint info, const QString &id, const QString &) { if (onPackage) onPackage(info & 0xffff, id); }
    void errorCode(uint code, const QString &details) { m_error = code; m_details = details; }
    void finished(uint exit, uint) { end(exit == PK_EXIT_SUCCESS); }
    void props(const QString &, const QVariantMap &changed, const QStringList &)
    {
        if (onStatus && changed.contains("Status")) onStatus(changed.value("Status").toUInt());
    }

private:
    void end(bool ok)
    {
        if (m_ended) return;
        m_ended = true;
        if (onEnd) onEnd(ok, m_error, m_details);
        deleteLater();
    }
    QDBusConnection m_bus;
    uint m_error = 0;
    QString m_details;
    bool m_ended = false;
};

Uninstall::Uninstall(Apps *apps, QObject *parent) : QObject(parent), m_apps(apps) {}

void Uninstall::setBusy(bool on)
{
    if (m_busy == on) return;
    m_busy = on;
    Q_EMIT busyChanged();
}

// polkit's answer for our own process: 0 yes, 1 no, 2 yes after a password (pkcheck's exit codes; -1: no pkcheck)
void Uninstall::check(const QString &action, std::function<void(int)> then)
{
    auto *p = new QProcess(this);
    auto once = std::make_shared<bool>(false);
    auto fin = [p, once, then](int rc) { if (*once) return; *once = true; p->deleteLater(); then(rc); };
    connect(p, &QProcess::finished, this, [fin](int rc, QProcess::ExitStatus st) { fin(st == QProcess::NormalExit ? rc : -1); });
    connect(p, &QProcess::errorOccurred, this, [fin](QProcess::ProcessError err) { if (err == QProcess::FailedToStart) fin(-1); });
    p->start("pkcheck", {"--action-id", action, "--process", QString::number(QCoreApplication::applicationPid())});
}

void Uninstall::plan(const QString &id)
{
    const QVariantMap e = m_apps->entry(id);
    const QString kind = e.value("kind").toString();
    auto answer = [this, id](const QVariantMap &p) {
        fprintf(stderr, "uninstall plan %s: %s\n", qPrintable(id),
                p.value("ok").toBool() ? qPrintable(QString("ok, %1 more packages, password %2").arg(p.value("extra").toStringList().size())
                                                        .arg(p.value("password").toBool() ? "yes" : "no"))
                                       : qPrintable("no: " + p.value("why").toString()));
        Q_EMIT planned(id, p);
    };
    auto no = [answer](const char *why) { answer({{"ok", false}, {"why", why}}); };
    if (m_busy) { no("busy"); return; }
    if (kind == "flatpak" || kind == "flatpak-user") {
        if (e.value("flatpak").toString().isEmpty()) { no("noowner"); return; }
        if (kind == "flatpak-user") {   // the user's own installation: no polkit at all
            m_password.insert(id, false);
            answer({{"ok", true}, {"extra", QStringList()}, {"password", false}});
            return;
        }
        check("org.freedesktop.Flatpak.app-uninstall", [this, id, answer, no](int rc) {
            if (rc == 1) { no("denied"); return; }
            m_password.insert(id, rc != 0);
            answer({{"ok", true}, {"extra", QStringList()}, {"password", rc != 0}});
        });
        return;
    }
    if (kind != "deb") { no("error"); return; }
    // 1. the package that owns the file
    auto ids = std::make_shared<QStringList>();
    auto *search = new PkTx(this, 90000);
    search->onPackage = [ids](uint, const QString &pid) { if (!ids->contains(pid)) *ids << pid; };
    search->onEnd = [this, id, ids, answer, no](bool ok, uint err, const QString &details) {
        if (!ok) { fprintf(stderr, "uninstall plan %s: SearchFiles failed (%u): %s\n", qPrintable(id), err, qPrintable(details)); no("error"); return; }
        if (ids->isEmpty()) { no("noowner"); return; }
        // 2. what removing it would take along (a simulation: PackageKit asks polkit nothing for one)
        QStringList own;
        for (const QString &pid : std::as_const(*ids)) own << pid.section(';', 0, 0);
        auto removing = std::make_shared<QStringList>();
        auto *sim = new PkTx(this, 90000);
        sim->onPackage = [removing](uint info, const QString &pid) {
            if (info == PK_INFO_REMOVING && !removing->contains(pid)) *removing << pid;
        };
        sim->onEnd = [this, id, ids, own, removing, answer, no](bool ok, uint err, const QString &details) {
            if (!ok) {
                fprintf(stderr, "uninstall plan %s: simulated removal failed (%u): %s\n", qPrintable(id), err, qPrintable(details));
                no(err == PK_ERROR_CANNOT_REMOVE_SYSTEM_PACKAGE ? "core" : "error");
                return;
            }
            QStringList extra;
            for (const QString &pid : std::as_const(*removing)) {
                const QString name = pid.section(';', 0, 0);
                if (CORE.contains(name)) { no("core"); return; }
                if (!own.contains(name) && !extra.contains(name)) extra << name;
            }
            // 3. will there be a password box
            check("org.freedesktop.packagekit.package-remove", [this, id, ids, extra, answer, no](int rc) {
                if (rc == 1) { no("denied"); return; }
                m_ids.insert(id, *ids);
                m_password.insert(id, rc != 0);
                answer({{"ok", true}, {"extra", extra}, {"password", rc != 0}});
            });
        };
        sim->call("RemovePackages", {PK_FLAG_SIMULATE, QStringList(*ids), true, false});
    };
    search->call("SearchFiles", {PK_FILTER_INSTALLED, QStringList{e.value("pkgpath").toString()}});
}

// The password box is polkit-kde-agent's window: without an activation token from us KWin keeps it from taking
// the focus (and the keyboard) away from the grid. The agent takes one per polkit action (the call Discover makes
// too); whatever goes wrong here the uninstall goes on, the box then just needs a tap first.
void Uninstall::withToken(QWindow *from, const QString &action, std::function<void()> then)
{
    auto once = std::make_shared<bool>(false);
    auto go = [once, then] { if (*once) return; *once = true; then(); };
    QTimer::singleShot(1500, this, go);
    if (!from) { go(); return; }
    auto *w = new QFutureWatcher<QString>(this);
    connect(w, &QFutureWatcher<QString>::finished, this, [this, w, action, go] {
        const QString token = w->future().resultCount() ? w->future().result() : QString();
        w->deleteLater();
        if (token.isEmpty()) { go(); return; }
        QDBusMessage m = QDBusMessage::createMethodCall("org.kde.polkit-kde-authentication-agent-1", "/org/kde/Polkit1AuthAgent",
                                                        "org.kde.Polkit1AuthAgent", "setActivationTokenForAction");
        m << action << token;
        auto *c = new QDBusPendingCallWatcher(QDBusConnection::sessionBus().asyncCall(m, 1000), this);
        connect(c, &QDBusPendingCallWatcher::finished, this, [c, go] { c->deleteLater(); go(); });
    });
    w->setFuture(KWaylandExtras::xdgActivationToken(from, "org.kde.polkit-kde-authentication-agent-1"));
}

void Uninstall::run(const QString &id, QWindow *from)
{
    if (m_busy) { Q_EMIT done(id, false, "上一个还没卸完"); return; }
    const QVariantMap e = m_apps->entry(id);
    const QString kind = e.value("kind").toString();
    if (kind == "steam") {
        QVariantMap s = e;
        s.insert("exec", e.value("exec").toString().replace("steam://rungameid/", "steam://uninstall/"));
        m_apps->start(s, {}, from);
        fprintf(stderr, "uninstall %s: handed to Steam\n", qPrintable(id));
        Q_EMIT done(id, true, "已交给 Steam，在 Steam 里确认卸载");
        return;
    }
    const bool deb = kind == "deb", flat = kind == "flatpak" || kind == "flatpak-user";
    if ((!deb && !flat) || (deb && !m_ids.contains(id))) { Q_EMIT done(id, false, "不能在这里卸载"); return; }
    setBusy(true);
    const bool pw = m_password.value(id, true);
    auto go = [this, id, e, deb] { if (deb) runDeb(id, e); else runFlatpak(id, e); };
    if (pw) withToken(from, deb ? "org.freedesktop.packagekit.package-remove" : "org.freedesktop.Flatpak.app-uninstall", go);
    else go();
}

void Uninstall::runDeb(const QString &id, const QVariantMap &e)
{
    const bool pw = m_password.value(id, true);
    auto said = std::make_shared<QString>();
    auto *t = new PkTx(this, 0);   // no timeout: the password box waits for the owner
    t->onStatus = [this, id, pw, said](uint s) {
        const QString what = s == PK_STATUS_WAITING_FOR_AUTH ? (pw ? "auth" : "")
                             : (s == PK_STATUS_WAIT || s == PK_STATUS_FINISHED || s == 0) ? "" : "run";
        if (what.isEmpty() || *said == what || *said == "run") return;
        *said = what;
        Q_EMIT progress(id, what);
    };
    t->onEnd = [this, id, e](bool ok, uint err, const QString &details) {
        setBusy(false);
        if (ok) { gone(id, e); return; }
        fprintf(stderr, "uninstall %s: PackageKit error %u: %s\n", qPrintable(id), err, qPrintable(details));
        Q_EMIT done(id, false, err == PK_ERROR_NOT_AUTHORIZED ? "没有通过密码验证，没卸"
                             : err == PK_ERROR_CANNOT_GET_LOCK ? "软件包管理器正忙，过一会再试"
                             : err == PK_ERROR_TRANSACTION_CANCELLED ? "取消了，没卸" : "卸载没成功，原因在日志里");
    };
    t->call("RemovePackages", {PK_FLAG_NONE, m_ids.value(id), true, false});
}

void Uninstall::runFlatpak(const QString &id, const QVariantMap &e)
{
    // -y, not --noninteractive: that one also tells the system helper not to ask polkit for a password
    const QStringList args = {"uninstall", e.value("kind").toString() == "flatpak-user" ? "--user" : "--system", "-y",
                              e.value("flatpak").toString()};
    auto *p = new QProcess(this);
    p->setProcessChannelMode(QProcess::MergedChannels);
    auto once = std::make_shared<bool>(false);
    auto fin = [this, p, once, id, e](bool ok, int rc) {
        if (*once) return;
        *once = true;
        const QString out = QString::fromUtf8(p->readAll()).simplified();
        p->deleteLater();
        setBusy(false);
        if (ok) { gone(id, e); return; }
        fprintf(stderr, "uninstall %s: flatpak exit %d: %s\n", qPrintable(id), rc, qPrintable(out.right(300)));
        const bool auth = out.contains("authoriz", Qt::CaseInsensitive) || out.contains("授权");
        Q_EMIT done(id, false, auth ? "没有通过密码验证，没卸" : "卸载没成功，原因在日志里");
    };
    connect(p, &QProcess::finished, this, [fin](int rc, QProcess::ExitStatus st) { fin(st == QProcess::NormalExit && rc == 0, rc); });
    connect(p, &QProcess::errorOccurred, this, [fin](QProcess::ProcessError err) { if (err == QProcess::FailedToStart) fin(false, -1); });
    // no status from the command line: the grid says "password" until it is done when one is coming
    Q_EMIT progress(id, m_password.value(id, true) ? "auth" : "run");
    p->start("flatpak", args);
}

// gone: off the grid and the dock now. A user copy that shadowed the package's file would keep the icon (and a
// dead Exec) after it, so that one goes to the trash
void Uninstall::gone(const QString &id, const QVariantMap &e)
{
    const QString path = e.value("path").toString();
    if (path != e.value("pkgpath").toString() && QFile::exists(path) && !QFile::moveToTrash(path))
        fprintf(stderr, "uninstall %s: could not move the user copy to the trash\n", qPrintable(id));
    m_ids.remove(id);
    m_password.remove(id);
    m_apps->forget(id);
    fprintf(stderr, "uninstall %s: done\n", qPrintable(id));
    Q_EMIT done(id, true, QString("已卸载“%1”").arg(e.value("name").toString()));
}

#include "uninstall.moc"
