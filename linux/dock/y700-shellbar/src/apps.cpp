#include <QSet>
#include "apps.h"
#include <KWaylandExtras>
#include <QCollator>
#include <QCoreApplication>
#include <QDirIterator>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QFutureWatcher>
#include <QPointer>
#include <QProcess>
#include <QSaveFile>
#include <QStandardPaths>
#include <QTextStream>
#include <QWindow>
#include <QUrl>
#include <cstdio>

static QString home() { return QDir::homePath(); }
static QString configFile(const char *name)
{
    return QStandardPaths::writableLocation(QStandardPaths::GenericConfigLocation) + "/y700-shellbar/" + name;
}

// the default pins (the Plasma icontasks list the dock replaced, as in the mockup); only the ones installed
static const QStringList DEFAULT_PINNED = {"google-chrome", "com.anthropic.Claude", "org.telegram.desktop",
                                           "cn.xfangfang.wiliwili", "steam-arm64", "org.kde.dolphin"};

// apps whose 「卸载」 would take the desktop with it, whatever package they are in (src/uninstall.cpp checks the
// packages too)
static const QStringList CORE_IDS = {"systemsettings", "org.kde.systemsettings", "org.kde.discover"};

struct AppDir { QString path, kind; };
// first wins (scan()); ~/Desktop last, it only adds what is nowhere else
static QList<AppDir> appDirs()
{
    const QString t = qEnvironmentVariable("Y700_SHELLBAR_APPDIRS");
    if (!t.isEmpty())
        return {{t + "/user", "user"}, {t + "/ours", "ours"}, {t + "/deb", "deb"}, {t + "/flatpak", "flatpak"},
                {t + "/flatpak-user", "flatpak-user"}, {t + "/snap", "snap"}, {t + "/desktop", "desktop"}};
    return {{home() + "/.local/share/applications", "user"}, {"/usr/local/share/applications", "ours"},
            {"/usr/share/applications", "deb"}, {"/var/lib/flatpak/exports/share/applications", "flatpak"},
            {home() + "/.local/share/flatpak/exports/share/applications", "flatpak-user"},
            {"/var/lib/snapd/desktop/applications", "snap"}, {home() + "/Desktop", "desktop"}};
}

static QString localName(const QHash<QString, QString> &kv)
{
    QString name = kv.value("Name[zh_CN]");
    if (name.isEmpty()) name = kv.value("Name[zh]");
    if (name.isEmpty()) name = kv.value("Name");
    return name;
}

static QString kindOf(const QString &id, const QString &exec, const QString &dirKind)
{
    if (CORE_IDS.contains(id)) return "core";
    if (exec.contains("steam://rungameid/")) return "steam";
    if (exec.contains("--app-id=")) return "pwa";   // Chrome's own uninstall (chrome://apps) is the one that knows it
    return dirKind;
}

static bool canUninstall(const QString &kind)
{
    return kind == "deb" || kind == "flatpak" || kind == "flatpak-user" || kind == "steam";
}

// [Desktop Entry] and the [Desktop Action X] groups; values as written (no escapes beyond what Exec needs)
static QVariantMap parse(const QString &path, const QString &id, const QString &dirKind)
{
    QFile f(path);
    if (!f.open(QIODevice::ReadOnly)) return {};
    QTextStream in(&f);
    QHash<QString, QString> kv;
    QHash<QString, QHash<QString, QString>> actions;
    QString group;
    while (!in.atEnd()) {
        const QString line = in.readLine().trimmed();
        if (line.startsWith('[')) { group = line; continue; }
        if (line.isEmpty() || line.startsWith('#')) continue;
        const int eq = line.indexOf('=');
        if (eq <= 0) continue;
        const QString k = line.left(eq).trimmed(), v = line.mid(eq + 1).trimmed();
        if (group == "[Desktop Entry]") kv.insert(k, v);
        else if (group.startsWith("[Desktop Action ")) actions[group.mid(16).chopped(1)].insert(k, v);
    }
    auto yes = [&](const char *k) { return kv.value(k).compare("true", Qt::CaseInsensitive) == 0; };
    if (kv.value("Type") != "Application" || yes("NoDisplay") || yes("Hidden") || kv.value("Exec").isEmpty()) return {};
    const QString only = kv.value("OnlyShowIn"), notIn = kv.value("NotShowIn");
    if (!only.isEmpty() && !only.split(';').contains("KDE")) return {};
    if (notIn.split(';').contains("KDE")) return {};
    QString icon = kv.value("Icon");
    if (icon.startsWith('/')) icon = "file://" + icon;
    QVariantList acts;
    for (const QString &a : kv.value("Actions").split(';', Qt::SkipEmptyParts)) {
        const QHash<QString, QString> g = actions.value(a.trimmed());
        const QString name = localName(g), exec = g.value("Exec");
        if (!name.isEmpty() && !exec.isEmpty()) acts << QVariantMap{{"name", name}, {"exec", exec}};
    }
    const QString kind = kindOf(id, kv.value("Exec"), dirKind);
    return {{"id", id}, {"name", localName(kv)}, {"icon", icon}, {"path", path}, {"exec", kv.value("Exec")},
            {"terminal", yes("Terminal")}, {"workdir", kv.value("Path")}, {"wmclass", kv.value("StartupWMClass")},
            {"actions", acts}, {"kind", kind}, {"pkgpath", path}, {"flatpak", kv.value("X-Flatpak")},
            {"canUninstall", canUninstall(kind)}};
}

Apps::Apps(QObject *parent) : QObject(parent)
{
    m_rescan.setSingleShot(true);
    m_rescan.setInterval(2000);
    connect(&m_rescan, &QTimer::timeout, this, &Apps::scan);
    connect(&m_watch, &QFileSystemWatcher::directoryChanged, this, [this] { m_rescan.start(); });
    loadHidden();
    scan();
    loadPinned();
}

void Apps::scan()
{
    QVariantMap byId;
    // ~/Desktop holds copies of installed launchers under other ids (CarPlay.desktop = dev.f-io.livi.desktop):
    // one there with the Exec of an app already found is the same app, so the grid shows it once. Its id still
    // resolves (byKey alias) for a pinned list written before.
    QHash<QString, QString> idByExec;
    QHash<QString, QString> alias;
    QSet<QString> seen;   // ids already decided, hidden ones too: a user copy with NoDisplay=true hides the system one
    QSet<QString> onDesk;   // apps with a launcher on the desktop (the grid's 「已在桌面」)
    for (const AppDir &ad : appDirs()) {
        const QString &d = ad.path;
        const bool desk = ad.kind == "desktop";
        QDir dir(d);
        if (!dir.exists()) continue;
        if (!m_watch.directories().contains(d)) m_watch.addPath(d);
        // subdirectories make ids like kde-foo (the XDG rule); one level is all the tablet has
        QDirIterator it(d, {"*.desktop"}, QDir::Files, QDirIterator::Subdirectories);
        while (it.hasNext()) {
            const QString p = it.next();
            QString id = dir.relativeFilePath(p);
            id.chop(8);
            id.replace('/', '-');
            if (seen.contains(id)) {   // earlier dirs win (user's own copy over the system one) ...
                if (desk) onDesk.insert(id);
                // ... but a user copy of a packaged app is still the package's app: its 「卸载」 goes by this file
                QVariantMap w = byId.value(id).toMap();
                if (!desk && w.value("kind").toString() == "user") {
                    w.insert("kind", ad.kind);
                    w.insert("pkgpath", p);
                    // a flatpak's exported file is named after the app (its X-Flatpak), the user copy may lack the key
                    if (ad.kind.startsWith("flatpak") && w.value("flatpak").toString().isEmpty()) w.insert("flatpak", id);
                    w.insert("canUninstall", canUninstall(ad.kind));
                    byId.insert(id, w);
                }
                continue;
            }
            if (!desk) seen.insert(id);
            const QVariantMap e = parse(p, id, ad.kind);
            if (e.isEmpty()) continue;
            const QString exec = e.value("exec").toString();
            if (desk && idByExec.contains(exec)) {
                alias.insert(id.toLower(), idByExec.value(exec));
                onDesk.insert(idByExec.value(exec));
                continue;
            }
            byId.insert(id, e);
            if (desk) onDesk.insert(id);   // only on the desktop (CarPlay)
            if (!idByExec.contains(exec)) idByExec.insert(exec, id);
        }
    }
    QVariantList all;
    QVariantMap byKey;
    for (auto it = alias.cbegin(); it != alias.cend(); ++it) byKey.insert(it.key(), it.value());
    for (auto it = byId.cbegin(); it != byId.cend(); ++it) {
        const QVariantMap e = it.value().toMap();
        all << e;
        byKey.insert(it.key().toLower(), it.key());
        const QString wm = e.value("wmclass").toString().toLower();
        if (!wm.isEmpty() && !byKey.contains(wm)) byKey.insert(wm, it.key());
    }
    QCollator col(QLocale(QLocale::Chinese, QLocale::China));
    std::sort(all.begin(), all.end(), [&col](const QVariant &a, const QVariant &b) {
        return col.compare(a.toMap().value("name").toString(), b.toMap().value("name").toString()) < 0;
    });
    m_byId = byId; m_byKey = byKey; m_full = all; m_onDesktop = onDesk;
    filter();
}

void Apps::filter()
{
    m_all.clear();
    m_hiddenApps.clear();
    for (const QVariant &v : std::as_const(m_full)) {
        const QVariantMap e = v.toMap();
        if (!m_hidden.contains(e.value("id").toString())) m_all << v;
        else m_hiddenApps << QVariantMap{{"id", e.value("id")}, {"name", e.value("name")}, {"icon", e.value("icon")}};
    }
    Q_EMIT changed();
}

static QStringList readIds(const QString &path, bool *found = nullptr)
{
    QFile f(path);
    const bool ok = f.open(QIODevice::ReadOnly);
    if (found) *found = ok;
    QStringList ids;
    if (!ok) return ids;
    for (const QByteArray &l : f.readAll().split('\n')) {
        const QString id = QString::fromUtf8(l).trimmed();
        if (!id.isEmpty() && !id.startsWith('#') && !ids.contains(id)) ids << id;
    }
    return ids;
}

static void writeIds(const QString &path, const char *head, const QStringList &ids)
{
    QDir().mkpath(QFileInfo(path).path());
    QSaveFile f(path);
    if (!f.open(QIODevice::WriteOnly)) return;
    f.write(head);
    for (const QString &id : ids) f.write(id.toUtf8() + '\n');
    f.commit();
}

void Apps::loadPinned()
{
    bool found = false;
    QStringList ids;
    for (QString id : readIds(configFile("pinned"), &found)) {
        if (!m_byId.contains(id)) id = m_byKey.value(id.toLower(), id).toString();   // a ~/Desktop copy's id
        if (!ids.contains(id)) ids << id;
    }
    if (!found)
        for (const QString &id : DEFAULT_PINNED)
            if (m_byId.contains(id)) ids << id;
    m_pinned = ids;
    Q_EMIT pinnedChanged();
}

void Apps::savePinned()
{
    writeIds(configFile("pinned"), "# y700-shellbar: the dock's pinned apps, one desktop id per line (the dock's app grid edits this)\n", m_pinned);
}

void Apps::loadHidden() { m_hidden = readIds(configFile("hidden")); }

void Apps::saveHidden()
{
    writeIds(configFile("hidden"), "# y700-shellbar: icons taken off the app grid (its 「删除」), one desktop id per line; the apps are still installed\n", m_hidden);
}

void Apps::setPinned(const QStringList &ids)
{
    if (ids == m_pinned) return;
    m_pinned = ids;
    savePinned();
    Q_EMIT pinnedChanged();
}

void Apps::togglePin(const QString &id)
{
    if (m_pinned.contains(id)) m_pinned.removeAll(id);
    else m_pinned << id;
    savePinned();
    Q_EMIT pinnedChanged();
}

void Apps::hide(const QString &id)
{
    if (id.isEmpty() || m_hidden.contains(id)) return;
    m_hidden << id;
    saveHidden();
    filter();
}

void Apps::unhide(const QString &id)
{
    if (!m_hidden.removeAll(id)) return;
    saveHidden();
    filter();
}

// 「加到桌面」: a copy of the app's .desktop file in the scan's desktop dir (~/Desktop, the folder Plasma's desktop
// shows; the test bed's own under Y700_SHELLBAR_APPDIRS), executable like the launchers already there: Plasma asks
// whether to trust a .desktop file there that is not. The scan's watcher sees it and keeps the grid at one icon.
bool Apps::addToDesktop(const QString &id)
{
    const QString src = m_byId.value(id).toMap().value("path").toString();
    QString dir;
    for (const AppDir &ad : appDirs())
        if (ad.kind == "desktop") dir = ad.path;
    const QString dst = dir + "/" + id + ".desktop";
    if (src.isEmpty() || dir.isEmpty() || !QDir().mkpath(dir) || !QFile::copy(src, dst)) {
        fprintf(stderr, "desktop %s: could not copy its .desktop file there\n", qPrintable(id));
        return false;
    }
    QFile::setPermissions(dst, QFile::permissions(dst) | QFileDevice::ExeOwner | QFileDevice::ExeUser);
    m_onDesktop.insert(id);
    fprintf(stderr, "desktop %s: added\n", qPrintable(id));
    return true;
}

void Apps::forget(const QString &id)
{
    for (int i = m_full.size() - 1; i >= 0; --i)
        if (m_full.at(i).toMap().value("id").toString() == id) m_full.removeAt(i);
    // Clean any desktop shortcut created by addToDesktop so the uninstalled app does not resurrect on the next scan.
    for (const AppDir &ad : appDirs()) {
        if (ad.kind == "desktop") {
            const QString dst = ad.path + "/" + id + ".desktop";
            if (QFile::exists(dst)) QFile::moveToTrash(dst);
        }
    }
    m_onDesktop.remove(id);
    m_byId.remove(id);
    for (auto it = m_byKey.begin(); it != m_byKey.end(); )
        it.value() == id ? (it = m_byKey.erase(it)) : ++it;
    if (m_hidden.removeAll(id)) saveHidden();
    if (m_pinned.removeAll(id)) { savePinned(); Q_EMIT pinnedChanged(); }
    filter();
}

void Apps::launch(const QString &id, QWindow *from)
{
    openWith(id, {}, from);
}

void Apps::openWith(const QString &id, const QStringList &urls, QWindow *from)
{
    const QVariantMap e = m_byId.value(id).toMap();
    if (e.isEmpty()) { fprintf(stderr, "launch: no app %s\n", qPrintable(id)); return; }
    Q_EMIT launched(id);
    start(e, urls, from);
}

void Apps::launchAction(const QString &id, int i, QWindow *from)
{
    QVariantMap e = m_byId.value(id).toMap();
    const QVariantList acts = e.value("actions").toList();
    if (i < 0 || i >= acts.size()) { fprintf(stderr, "launch: no action %d of %s\n", i, qPrintable(id)); return; }
    e.insert("exec", acts.at(i).toMap().value("exec"));
    Q_EMIT launched(id);
    start(e, {}, from);
}

void Apps::start(const QVariantMap &e, const QStringList &urls, QWindow *from)
{
    if (!from) { exec(e, {}, urls); return; }
    // the token proves to KWin the launch came from a tap on us, so the new window gets raised and focused;
    // KWin answers at once, the timer only covers a lost answer
    auto *w = new QFutureWatcher<QString>(this);
    auto done = std::make_shared<bool>(false);
    auto go = [this, e, w, done, urls](const QString &token) {
        if (*done) return;
        *done = true;
        exec(e, token, urls);
        w->deleteLater();
    };
    connect(w, &QFutureWatcher<QString>::finished, this, [w, go] { go(w->future().isValid() && w->future().resultCount() ? w->future().result() : QString()); });
    QTimer::singleShot(500, this, [go] { go({}); });
    w->setFuture(KWaylandExtras::xdgActivationToken(from, e.value("id").toString()));
}

void Apps::exec(const QVariantMap &e, const QString &token, const QStringList &urls)
{
    // Exec field codes: %f/%F the dropped files as paths (one / all), %u/%U as URLs, the rest dropped; %c name,
    // %k path, %i icon dropped, %% = %. Flatpak's "@@u %U @@" hands the files in through the document portal.
    QStringList paths;
    for (const QString &u : urls) {
        const QUrl url(u);
        if (url.isLocalFile()) paths << url.toLocalFile();
    }
    QStringList args;
    bool sendpath = false;
    for (QString a : QProcess::splitCommand(e.value("exec").toString())) {
        // Telegram opens a file argument as a link; -sendpath FILES is its "send to which chat" (as KDE Purpose's
        // telegram plugin; for the flatpak the files go in a path group, @@ ... @@, not the URL one)
        if (a == "@@u" && !paths.isEmpty() && e.value("id").toString().contains("telegram", Qt::CaseInsensitive)) {
            args << "-sendpath" << "@@";
            sendpath = true;
            continue;
        }
        if (a == "%f") { if (!paths.isEmpty()) args << paths.first(); continue; }
        if (a == "%F" || (sendpath && (a == "%U" || a == "%u"))) { args << paths; continue; }
        if (a == "%u") { if (!urls.isEmpty()) args << urls.first(); continue; }
        if (a == "%U") { args << urls; continue; }
        if (QStringList{"%d", "%D", "%n", "%N", "%v", "%m", "%i"}.contains(a)) continue;
        a.replace("%c", e.value("name").toString()).replace("%k", e.value("path").toString()).replace("%%", "%");
        args << a;
    }
    if (args.isEmpty()) return;
    if (e.value("terminal").toBool()) args = QStringList{"konsole", "-e"} + args;
    QString unit = e.value("id").toString();
    // systemd unit names must be pure ASCII: QChar::isLetterOrNumber() returns true for CJK letters, which would make
    // systemd-run reject non-ASCII .desktop filenames silently.
    for (QChar &c : unit) {
        const ushort u = c.unicode();
        const bool asciiOk = (u >= 'a' && u <= 'z') || (u >= 'A' && u <= 'Z') || (u >= '0' && u <= '9')
            || u == '_' || u == '.' || u == '-';
        if (!asciiOk) c = '_';
    }
    if (unit.size() > 64) unit.truncate(64);
    unit = QString("app-y700-%1-%2-%3").arg(unit).arg(QCoreApplication::applicationPid()).arg(++m_seq);
    QStringList cmd = {"--user", "--scope", "--quiet", "--collect", "--slice=app.slice", "--unit=" + unit};
    cmd << "--" << args;
    QProcess p;
    // a scope runs the command in systemd-run's own process (it execs it), so the token goes in its environment.
    // The plain session environment, not ours: LayerShellQt::Shell::useLayerShell() put
    // QT_WAYLAND_SHELL_INTEGRATION=layer-shell into it (qputenv: /proc/self/environ does not show it), and a Qt
    // child inheriting that is a layer-shell surface (native: no title bar, nothing to close it with) or no window
    // at all (flatpak: no layer-shell plugin in the sandbox, "Could not load the Qt platform plugin wayland" -
    // Telegram from the dock, 10-22). QT_QPA_PLATFORM is our unit's. The control centre's childEnv() (backend.cpp)
    // drops the same two.
    QProcessEnvironment env = QProcessEnvironment::systemEnvironment();
    for (const char *k : {"QT_WAYLAND_SHELL_INTEGRATION", "QT_QPA_PLATFORM", "XDG_ACTIVATION_TOKEN", "DESKTOP_STARTUP_ID"}) env.remove(k);
    if (!token.isEmpty()) { env.insert("XDG_ACTIVATION_TOKEN", token); env.insert("DESKTOP_STARTUP_ID", token); }
    // the session's value, which our unit unsets for us (y700-shellbar.service): an app survives a KWin crash
    env.insert("QT_WAYLAND_RECONNECT", "1");
    p.setProcessEnvironment(env);
    p.setProgram("systemd-run");
    p.setArguments(cmd);
    const QString wd = e.value("workdir").toString();
    p.setWorkingDirectory(wd.isEmpty() ? home() : wd);
    const bool ok = p.startDetached();
    fprintf(stderr, "launch %s: %s%s\n", qPrintable(e.value("id").toString()), qPrintable(args.join(' ')),
            ok ? (token.isEmpty() ? " (no token)" : "") : " FAILED to start");
}
