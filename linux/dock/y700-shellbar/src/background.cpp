#include "background.h"
#include "apps.h"
#include "tray.h"
#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusPendingCallWatcher>
#include <QDBusPendingReply>
#include <QDir>
#include <QFileInfo>
#include <QFile>
#include <QProcess>
#include <QRegularExpression>
#include <QSocketNotifier>
#include <algorithm>
#include <cstdio>
#include <sys/inotify.h>
#include <unistd.h>

static constexpr qint64 WINDOWLESS_MS = 10000;   // no window this long: it gets an icon (owner 11-15: 满 10 秒)
static constexpr qint64 QUIT_MS = 20000;         // dimmed at most this long after 退出 (Steam took 4 s, 11-15)

static QByteArray u8(const QString &s) { return s.toUtf8(); }

static QString readFile(const QString &path)
{
    QFile f(path);
    return f.open(QIODevice::ReadOnly) ? QString::fromUtf8(f.readAll()) : QString();
}

// the app unit a pid is in (appquit.py's APP): "app-....scope" / "app-....service" right under app.slice
static QString unitOfPid(int pid)
{
    static const QRegularExpression re(QStringLiteral("/app\\.slice/(app-[^/\\n]+\\.(?:scope|service))(?:/|$)"),
                                       QRegularExpression::MultilineOption);
    const auto m = re.match(readFile(QStringLiteral("/proc/%1/cgroup").arg(pid)));
    return m.hasMatch() ? m.captured(1) : QString();
}

// the directory app units live in: our own cgroup's user manager (".../user@1000.service") + /app.slice
static QString findSlice()
{
    const QByteArray env = qgetenv("Y700_SHELLBAR_APPSLICE");
    if (!env.isEmpty()) return QString::fromLocal8Bit(env);
    static const QRegularExpression re(QStringLiteral("^0::(/.*/user@\\d+\\.service)/"), QRegularExpression::MultilineOption);
    const auto m = re.match(readFile(QStringLiteral("/proc/self/cgroup")));
    return m.hasMatch() ? QStringLiteral("/sys/fs/cgroup") + m.captured(1) + QStringLiteral("/app.slice") : QString();
}

Background::Background(Tray *tray, Apps *apps, QObject *parent) : QObject(parent), m_tray(tray), m_apps(apps)
{
    m_clock.start();
    m_kick.setSingleShot(true);
    m_kick.setInterval(200);     // a burst (an app starting a few units at once, a window list settling) is one pass
    connect(&m_kick, &QTimer::timeout, this, &Background::refresh);
    m_due.setSingleShot(true);
    connect(&m_due, &QTimer::timeout, this, &Background::refresh);
    connect(m_tray, &Tray::itemsChanged, this, &Background::trayChanged);
    connect(m_apps, &Apps::changed, this, &Background::kick);

    m_slice = findSlice();
    if (m_slice.isEmpty()) {
        fprintf(stderr, "background: not in a user manager, no app units watched\n");
    } else {
        m_fd = inotify_init1(IN_NONBLOCK | IN_CLOEXEC);
        // the parent too: app.slice goes when its last unit does and comes back with the next one
        if (m_fd >= 0) m_pwd = inotify_add_watch(m_fd, QFile::encodeName(QFileInfo(m_slice).path()).constData(), IN_CREATE | IN_ONLYDIR);
        if (m_fd < 0 || m_pwd < 0) {
            fprintf(stderr, "background: inotify on %s failed, no app units watched\n", u8(m_slice).constData());
        } else {
            m_notifier = new QSocketNotifier(m_fd, QSocketNotifier::Read, this);
            connect(m_notifier, &QSocketNotifier::activated, this, &Background::readInotify);
            watchSlice();
            fprintf(stderr, "background: watching %s\n", u8(m_slice).constData());
        }
    }
    trayChanged();
    kick();
}

Background::~Background()
{
    if (m_fd >= 0) close(m_fd);
}

void Background::watchSlice()
{
    if (m_wd >= 0) return;
    m_wd = inotify_add_watch(m_fd, QFile::encodeName(m_slice).constData(), IN_CREATE | IN_DELETE | IN_ONLYDIR);
}

void Background::readInotify()
{
    alignas(inotify_event) char buf[4096];
    ssize_t n;
    while ((n = read(m_fd, buf, sizeof buf)) > 0) {
        for (char *p = buf; p < buf + n;) {
            const auto *e = reinterpret_cast<const inotify_event *>(p);
            if (e->wd == m_wd && (e->mask & IN_IGNORED)) m_wd = -1;     // app.slice itself went
            if (e->wd == m_pwd && e->len && QLatin1String(e->name) == QLatin1String("app.slice")) watchSlice();
            p += sizeof(inotify_event) + e->len;
        }
    }
    kick();
}

void Background::kick()
{
    if (!m_kick.isActive()) m_kick.start();
}

// The desktop id a unit is of. Ours (Apps::exec): app-y700-<id>-<our pid>-<n>.scope. The others' (systemd's XDG
// convention, as Plasma, flatpak, Chromium name them): app[-<launcher>]-<ApplicationID>[@<RANDOM>].service,
// app[-<launcher>]-<ApplicationID>-<RANDOM>.scope, '-' in the id written \x2d. "" for a unit of no shown app.
QString Background::appOf(const QString &unit, bool *autostart) const
{
    *autostart = unit.endsWith(QLatin1String("@autostart.service"));
    static const QRegularExpression ours(QStringLiteral("^app-y700-(.+)-\\d+-\\d+\\.scope$"));
    QString id;
    const auto m = ours.match(unit);
    if (m.hasMatch()) {
        id = m.captured(1);
    } else if (unit.startsWith(QLatin1String("app-"))) {
        QString s = unit.mid(4);
        if (s.endsWith(QLatin1String(".service"))) {
            s.chop(8);
            const int at = s.indexOf('@');
            if (at >= 0) s.truncate(at);
        } else if (s.endsWith(QLatin1String(".scope"))) {
            s.chop(6);
            const int d = s.lastIndexOf('-');
            if (d <= 0) return {};
            s.truncate(d);
        } else {
            return {};
        }
        const QStringList parts = s.split('-');
        if (parts.size() > 2) return {};
        const QByteArray in = parts.last().toUtf8();
        QByteArray out;
        for (int i = 0; i < in.size(); ++i) {
            bool ok = false;
            const int c = in[i] == '\\' && i + 3 < in.size() && in[i + 1] == 'x' ? in.mid(i + 2, 2).toInt(&ok, 16) : 0;
            if (ok) { out += char(c); i += 3; } else { out += in[i]; }
        }
        id = QString::fromUtf8(out);
    }
    return id.isEmpty() ? QString() : m_apps->idFor(id);
}

void Background::setWindows(const QVariantList &wins)
{
    QList<QPair<int, QString>> list;
    for (const QVariant &v : wins) {
        const QVariantMap w = v.toMap();
        list << qMakePair(w.value(QStringLiteral("pid")).toInt(), w.value(QStringLiteral("id")).toString());
    }
    if (list == m_windows) return;
    m_windows = list;
    QHash<int, QString> units;
    for (const auto &w : std::as_const(m_windows))
        if (w.first > 0) units.insert(w.first, m_pidUnit.contains(w.first) ? m_pidUnit.value(w.first) : unitOfPid(w.first));
    m_pidUnit = units;
    kick();
}

// ---------------------------------------------------------------- the tray's items

void Background::trayChanged()
{
    QSet<QString> now;
    for (const QVariant &v : m_tray->items()) {
        const QVariantMap it = v.toMap();
        const QString key = it.value(QStringLiteral("key")).toString();
        now.insert(key);
        if (m_sni.contains(key)) continue;
        Sni s;
        s.since = m_clock.elapsed();
        m_sni.insert(key, s);
        const int slash = key.indexOf('/');
        resolveSni(key, slash > 0 ? key.left(slash) : key);
    }
    for (auto i = m_sni.begin(); i != m_sni.end();) {
        if (!now.contains(i.key())) i = m_sni.erase(i);
        else ++i;
    }
    kick();
}

// Whose item it is: the owner's pid (the bus daemon knows it), its unit, the unit's app. Flatpak's Telegram: the
// owner is the sandbox's xdg-dbus-proxy, in the same scope. An owner in no app unit (xembedsniproxy, on behalf of an
// X11 app's old tray icon): the item's Id or label as a desktop id or StartupWMClass.
void Background::resolveSni(const QString &key, const QString &service)
{
    QDBusMessage m = QDBusMessage::createMethodCall(QStringLiteral("org.freedesktop.DBus"), QStringLiteral("/org/freedesktop/DBus"),
                                                    QStringLiteral("org.freedesktop.DBus"), QStringLiteral("GetConnectionUnixProcessID"));
    m << service;
    auto *w = new QDBusPendingCallWatcher(QDBusConnection::sessionBus().asyncCall(m, 2000), this);
    connect(w, &QDBusPendingCallWatcher::finished, this, [this, key](QDBusPendingCallWatcher *w) {
        w->deleteLater();
        QDBusPendingReply<uint> r = *w;
        auto it = m_sni.find(key);
        if (it == m_sni.end()) return;
        it->pid = r.isError() ? 0 : int(r.value());
        it->unit = it->pid > 0 ? unitOfPid(it->pid) : QString();
        bool autostart = false;
        it->app = it->unit.isEmpty() ? QString() : appOf(it->unit, &autostart);
        if (it->app.isEmpty()) {
            for (const QVariant &v : m_tray->items()) {
                const QVariantMap t = v.toMap();
                if (t.value(QStringLiteral("key")).toString() != key) continue;
                it->app = m_apps->idFor(t.value(QStringLiteral("id")).toString());
                if (it->app.isEmpty()) it->app = m_apps->idFor(t.value(QStringLiteral("label")).toString());
            }
        }
        fprintf(stderr, "background: tray item %s is %s\n", u8(key).constData(), it->app.isEmpty() ? "of no known app" : u8(it->app).constData());
        kick();
    });
}

// ---------------------------------------------------------------- the list

void Background::refresh()
{
    const qint64 now = m_clock.elapsed();
    // the units, by app; an app whose every unit is an autostart one is "autostart"
    QHash<QString, QStringList> units;
    QHash<QString, bool> autoOnly;
    if (!m_slice.isEmpty()) {
        const QStringList names = QDir(m_slice).entryList({QStringLiteral("app-*")}, QDir::Dirs | QDir::NoDotAndDotDot);
        for (const QString &u : names) {
            bool autostart = false;
            const QString app = appOf(u, &autostart);
            if (app.isEmpty()) continue;
            units[app] << u;
            autoOnly[app] = autoOnly.value(app, true) && autostart;
        }
    }
    m_units = units;
    QSet<QString> windowed, sniApps;
    for (const auto &w : std::as_const(m_windows)) {
        if (!w.second.isEmpty()) windowed.insert(w.second);
        const QString u = m_pidUnit.value(w.first);
        if (u.isEmpty()) continue;
        for (auto i = units.cbegin(); i != units.cend(); ++i)
            if (i.value().contains(u)) windowed.insert(i.key());
    }
    for (const Sni &s : std::as_const(m_sni))
        if (!s.app.isEmpty()) sniApps.insert(s.app);

    qint64 next = -1;
    QList<QPair<qint64, QVariantMap>> rows;
    for (auto i = units.cbegin(); i != units.cend(); ++i) {
        const QString &app = i.key();
        if (windowed.contains(app)) { m_hadWindow.insert(app); m_since.remove(app); continue; }
        if (sniApps.contains(app) || (autoOnly.value(app) && !m_hadWindow.contains(app))) { m_since.remove(app); continue; }
        if (!m_since.contains(app)) m_since.insert(app, now);
        const qint64 due = m_since.value(app) + WINDOWLESS_MS;
        if (due > now) { next = next < 0 ? due : qMin(next, due); continue; }
        const QVariantMap e = m_apps->entry(app);
        QVariantMap m;
        m[QStringLiteral("key")] = QStringLiteral("app:") + app;
        m[QStringLiteral("kind")] = QStringLiteral("app");
        m[QStringLiteral("app")] = app;
        m[QStringLiteral("label")] = e.value(QStringLiteral("name")).toString();
        m[QStringLiteral("icon")] = e.value(QStringLiteral("icon")).toString();
        m[QStringLiteral("hasMenu")] = false;
        m[QStringLiteral("itemIsMenu")] = false;
        rows << qMakePair(due, m);
    }
    for (auto i = m_since.begin(); i != m_since.end();) {    // apps no longer running
        if (!units.contains(i.key())) i = m_since.erase(i);
        else ++i;
    }
    for (const QVariant &v : m_tray->items()) {
        QVariantMap t = v.toMap();
        if (t.value(QStringLiteral("category")).toString() == QLatin1String("SystemServices")) continue;
        const QString key = t.value(QStringLiteral("key")).toString();
        const Sni s = m_sni.value(key);
        QVariantMap m;
        m[QStringLiteral("key")] = key;
        m[QStringLiteral("kind")] = QStringLiteral("sni");
        m[QStringLiteral("app")] = s.app;
        for (const char *k : {"label", "icon", "hasMenu", "itemIsMenu"}) m[QLatin1String(k)] = t.value(QLatin1String(k));
        rows << qMakePair(s.since, m);
    }
    std::stable_sort(rows.begin(), rows.end(), [](const auto &a, const auto &b) { return a.first < b.first; });

    QVariantList list;
    QStringList keys;
    QSet<QString> shown;
    for (auto &r : rows) {
        const QString key = r.second.value(QStringLiteral("key")).toString();
        shown.insert(key);
        if (m_quitting.contains(key) && now - m_quitting.value(key) >= QUIT_MS) {
            fprintf(stderr, "background: %s still there %lld s after 退出\n", u8(key).constData(), QUIT_MS / 1000);
            m_quitting.remove(key);
        }
        if (m_quitting.contains(key)) {
            const qint64 due = m_quitting.value(key) + QUIT_MS;
            next = next < 0 ? due : qMin(next, due);
        }
        r.second[QStringLiteral("quitting")] = m_quitting.contains(key);
        list << r.second;
        keys << key;
    }
    for (auto i = m_quitting.begin(); i != m_quitting.end();) {
        if (!shown.contains(i.key())) i = m_quitting.erase(i);
        else ++i;
    }
    if (next >= 0) m_due.start(int(qMax(qint64(1), next - now)));
    else m_due.stop();

    const bool newList = list != m_list, newKeys = keys != m_keys;
    for (const QString &k : keys)
        if (!m_keys.contains(k)) fprintf(stderr, "background: + %s\n", u8(k).constData());
    for (const QString &k : std::as_const(m_keys))
        if (!keys.contains(k)) fprintf(stderr, "background: - %s\n", u8(k).constData());
    m_list = list;
    m_keys = keys;
    if (newList) Q_EMIT itemsChanged();
    if (newKeys) Q_EMIT keysChanged();
}

// ---------------------------------------------------------------- quitting

// A pid for y700-appquit: a tray item's owner when it is in an app unit (Electron's main process holds its icon);
// else the top of the app's process tree: one whose parent is in none of its units (Electron's main process moves
// into a scope of its own, its children stay in the one it started in: appquit follows the children, not the parent)
int Background::quitPid(const QString &key)
{
    QString app;
    if (key.startsWith(QLatin1String("app:"))) {
        app = key.mid(4);
    } else {
        const Sni s = m_sni.value(key);
        if (s.pid > 0 && !s.unit.isEmpty()) return s.pid;
        app = s.app;
    }
    QSet<int> pids;
    QList<int> order;
    for (const QString &u : m_units.value(app)) {
        for (const QString &l : readFile(m_slice + '/' + u + QStringLiteral("/cgroup.procs")).split('\n', Qt::SkipEmptyParts)) {
            const int p = l.toInt();
            if (p > 0 && !pids.contains(p)) { pids.insert(p); order << p; }
        }
    }
    for (const int p : std::as_const(order)) {
        const QStringList rest = readFile(QStringLiteral("/proc/%1/stat").arg(p)).section(')', -1).split(' ', Qt::SkipEmptyParts);
        if (rest.size() > 1 && !pids.contains(rest.at(1).toInt())) return p;
    }
    return order.isEmpty() ? 0 : order.first();
}

// menu-PID_WINPID...: every window's pid, so appquit leaves alone what has a window (a game Steam started)
QString Background::instance(const QString &key)
{
    const int pid = quitPid(key);
    if (pid <= 0) return {};
    QStringList parts = {QStringLiteral("menu-%1").arg(pid)};
    QSet<int> seen = {pid};
    for (const auto &w : std::as_const(m_windows)) {
        if (w.first <= 0 || seen.contains(w.first) || parts.size() > 32) continue;   // a unit name has room for ~35
        seen.insert(w.first);
        parts << QString::number(w.first);
    }
    return parts.join('_');
}

void Background::plan(const QString &key)
{
    const QString inst = instance(key);
    if (inst.isEmpty()) {
        fprintf(stderr, "background: plan %s: gone (no process)\n", u8(key).constData());
        Q_EMIT planned(key, QStringLiteral("gone"));
        return;
    }
    const QByteArray env = qgetenv("Y700_APPQUIT");
    auto *p = new QProcess(this);
    p->setProgram(env.isEmpty() ? QStringLiteral("/usr/local/libexec/y700-appquit") : QString::fromLocal8Bit(env));
    p->setArguments({QStringLiteral("--plan"), inst});
    p->setProcessChannelMode(QProcess::MergedChannels);
    connect(p, &QProcess::finished, this, [this, p, key] {
        const QString out = QString::fromUtf8(p->readAll()).trimmed();
        p->deleteLater();
        const QString v = out.contains(QLatin1String("a game runs")) ? QStringLiteral("game")
                        : out.contains(QLatin1String("is kept running")) ? QStringLiteral("keep")
                        : out.contains(QLatin1String("nothing to do")) ? QStringLiteral("gone") : QStringLiteral("ok");
        fprintf(stderr, "background: plan %s: %s\n", u8(key).constData(), u8(v).constData());
        Q_EMIT planned(key, v);
    });
    connect(p, &QProcess::errorOccurred, this, [this, p, key](QProcess::ProcessError e) {
        if (e != QProcess::FailedToStart) return;
        p->deleteLater();
        fprintf(stderr, "background: plan %s: y700-appquit did not start\n", u8(key).constData());
        Q_EMIT planned(key, QStringLiteral("ok"));     // the quit itself still decides
    });
    QTimer::singleShot(3000, p, [p] { p->kill(); });
    p->start();
}

void Background::quit(const QString &key)
{
    const QString inst = instance(key);
    if (inst.isEmpty()) { fprintf(stderr, "background: quit %s: no process\n", u8(key).constData()); return; }
    const QString unit = QStringLiteral("y700-appquit@%1.service").arg(inst);
    fprintf(stderr, "background: quit %s: %s\n", u8(key).constData(), u8(unit).constData());
    markQuitting(key);
    QDBusMessage m = QDBusMessage::createMethodCall(QStringLiteral("org.freedesktop.systemd1"), QStringLiteral("/org/freedesktop/systemd1"),
                                                    QStringLiteral("org.freedesktop.systemd1.Manager"), QStringLiteral("StartUnit"));
    m << unit << QStringLiteral("replace");
    auto *w = new QDBusPendingCallWatcher(QDBusConnection::sessionBus().asyncCall(m, 5000), this);
    connect(w, &QDBusPendingCallWatcher::finished, this, [this, key](QDBusPendingCallWatcher *w) {
        w->deleteLater();
        if (!w->isError()) return;
        fprintf(stderr, "background: quit %s: StartUnit failed (%s)\n", u8(key).constData(), u8(w->error().name()).constData());
        m_quitting.remove(key);
        refresh();
    });
}

void Background::markQuitting(const QString &key)
{
    if (!m_keys.contains(key)) return;
    m_quitting.insert(key, m_clock.elapsed());
    refresh();
}
