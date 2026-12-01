#include "status.h"
#include <QDBusArgument>
#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusMetaType>
#include <QDBusObjectPath>
#include <QDBusVariant>

using IfaceMap = QMap<QString, QVariantMap>;
using ObjMap = QMap<QDBusObjectPath, IfaceMap>;
Q_DECLARE_METATYPE(IfaceMap)
Q_DECLARE_METATYPE(ObjMap)

static const char *PROPS = "org.freedesktop.DBus.Properties";
static const char *OBJMGR = "org.freedesktop.DBus.ObjectManager";
static const char *NM = "org.freedesktop.NetworkManager";
static const char *NM_ROOT = "/org/freedesktop/NetworkManager";
static const char *UP = "org.freedesktop.UPower";
static const char *UP_DISPLAY = "/org/freedesktop/UPower/devices/DisplayDevice";
static const char *BLUEZ = "org.bluez";

static QVariant prop(const QString &svc, const QString &path, const QString &iface, const QString &name)
{
    QDBusMessage m = QDBusMessage::createMethodCall(svc, path, PROPS, "Get");
    m << iface << name;
    const QDBusMessage r = QDBusConnection::systemBus().call(m, QDBus::Block, 500);
    if (r.type() != QDBusMessage::ReplyMessage || r.arguments().isEmpty()) return {};
    return r.arguments().first().value<QDBusVariant>().variant();
}

static QString pathOf(const QVariant &v)
{
    if (v.canConvert<QDBusObjectPath>()) return v.value<QDBusObjectPath>().path();
    return v.toString();
}

static bool onCharger(uint state) { return state == 1 || state == 4 || state == 5; }   // charging, full, pending charge
static int bars(int strength) { return strength >= 75 ? 4 : strength >= 50 ? 3 : strength >= 25 ? 2 : strength > 0 ? 1 : 0; }

// one PropertiesChanged(s interface, a{sv} changed, as invalidated)
struct Changed {
    QString iface;
    QVariantMap values;
    QStringList invalidated;
    explicit Changed(const QDBusMessage &m)
    {
        const QList<QVariant> a = m.arguments();
        if (a.size() > 0) iface = a.at(0).toString();
        if (a.size() > 1) values = qdbus_cast<QVariantMap>(a.at(1));
        if (a.size() > 2) invalidated = qdbus_cast<QStringList>(a.at(2));
    }
    bool has(const char *name) const { return values.contains(name) || invalidated.contains(name); }
};

Status::Status(QObject *parent) : QObject(parent)
{
    qDBusRegisterMetaType<IfaceMap>();
    qDBusRegisterMetaType<ObjMap>();
    for (QTimer *t : {&m_netDebounce, &m_btDebounce, &m_periDebounce}) {
        t->setSingleShot(true);
        t->setInterval(300);
    }
    connect(&m_netDebounce, &QTimer::timeout, this, &Status::readNetwork);
    connect(&m_btDebounce, &QTimer::timeout, this, &Status::readBluetooth);
    connect(&m_periDebounce, &QTimer::timeout, this, &Status::readPeripherals);

    QDBusConnection bus = QDBusConnection::systemBus();
    // a keyboard's or mouse's battery comes and goes with it (DeviceAdded / DeviceRemoved); its level is a
    // PropertiesChanged of its own object. Empty path = every object of the service; upChanged() / nmChanged() /
    // btChanged() keep only what the bar shows (see status.h).
    bus.connect(UP, "/org/freedesktop/UPower", UP, "DeviceAdded", this, SLOT(kickPeripherals()));
    bus.connect(UP, "/org/freedesktop/UPower", UP, "DeviceRemoved", this, SLOT(kickPeripherals()));
    bus.connect(UP, QString(), PROPS, "PropertiesChanged", this, SLOT(upChanged(QDBusMessage)));
    bus.connect(NM, QString(), PROPS, "PropertiesChanged", this, SLOT(nmChanged(QDBusMessage)));
    bus.connect(BLUEZ, QString(), PROPS, "PropertiesChanged", this, SLOT(btChanged(QDBusMessage)));
    bus.connect(BLUEZ, "/", OBJMGR, "InterfacesAdded", this, SLOT(kickBluetooth()));
    bus.connect(BLUEZ, "/", OBJMGR, "InterfacesRemoved", this, SLOT(kickBluetooth()));
    readBattery();
    readNetwork();
    readBluetooth();
    readPeripherals();
}

void Status::upChanged(const QDBusMessage &m)
{
    const Changed c(m);
    if (m.path() == QLatin1String(UP_DISPLAY)) {
        if (c.invalidated.contains("Percentage") || c.invalidated.contains("State")) {
            readBattery();
            return;
        }
        if (!c.has("Percentage") && !c.has("State")) return;   // EnergyRate, TimeToEmpty, UpdateTime, ...
        setBattery(c.values.contains("Percentage") ? qRound(c.values.value("Percentage").toDouble()) : m_battery,
                   c.values.contains("State") ? onCharger(c.values.value("State").toUInt()) : m_charging);
    } else if (m_periPaths.contains(m.path()) || c.has("Type")) {
        kickPeripherals();   // the battery's and the charger's own objects end here only if their Type changes
    }
}

void Status::nmChanged(const QDBusMessage &m)
{
    const QString p = m.path();
    const Changed c(m);
    if (!m_apPath.isEmpty() && p == m_apPath) {
        // the access point's Strength moves every few seconds (Gen5, 11-15: 6 a minute with the screen off); the bars
        // come from the signal itself, and its other properties (LastSeen, ...) are not shown
        if (c.values.contains("Strength")) setWifi(bars(c.values.value("Strength").toInt()), m_wired);
        else if (c.invalidated.contains("Strength")) kickNetwork();
    } else if ((p == QLatin1String(NM_ROOT) && (c.has("PrimaryConnection") || c.has("PrimaryConnectionType")))
               || (!m_acPath.isEmpty() && p == m_acPath && c.has("SpecificObject"))) {   // another AP: roaming
        kickNetwork();
    }
}

void Status::btChanged(const QDBusMessage &m)
{
    const Changed c(m);
    if ((c.iface == QLatin1String("org.bluez.Adapter1") && c.has("Powered"))
        || (c.iface == QLatin1String("org.bluez.Device1") && c.has("Connected")))
        kickBluetooth();
}

void Status::readBattery()
{
    const QVariant pct = prop(UP, UP_DISPLAY, "org.freedesktop.UPower.Device", "Percentage");
    const uint state = prop(UP, UP_DISPLAY, "org.freedesktop.UPower.Device", "State").toUInt();
    setBattery(pct.isValid() ? qRound(pct.toDouble()) : -1, onCharger(state));
}

void Status::setBattery(int pct, bool charging)
{
    if (pct != m_battery || charging != m_charging) {
        m_battery = pct; m_charging = charging;
        Q_EMIT changed();
    }
}

void Status::readNetwork()
{
    const QString type = prop(NM, NM_ROOT, NM, "PrimaryConnectionType").toString();
    const QString ac = pathOf(prop(NM, NM_ROOT, NM, "PrimaryConnection"));
    m_acPath = ac.isEmpty() || ac == "/" ? QString() : ac;
    m_apPath.clear();
    int wifi = -1;
    bool wired = false;
    auto readWifiFor = [&](const QString &acPath) {
        const QString ap = acPath.isEmpty() ? QString()
            : pathOf(prop(NM, acPath, "org.freedesktop.NetworkManager.Connection.Active", "SpecificObject"));
        if (!ap.isEmpty() && ap != "/") m_apPath = ap;
        return bars(m_apPath.isEmpty() ? 0 : prop(NM, m_apPath, "org.freedesktop.NetworkManager.AccessPoint", "Strength").toInt());
    };
    if (type == "802-11-wireless") {
        wifi = readWifiFor(m_acPath);
    } else if (type == "802-3-ethernet" || type == "usb" || type == "infiniband") {
        wired = true;
    } else if (!type.isEmpty() && type != "loopback") {
        // VPN / WireGuard / tun as primary: inspect ActiveConnections for the underlying Wi-Fi or wired link
        const QVariant act = prop(NM, NM_ROOT, NM, "ActiveConnections");
        QList<QDBusObjectPath> paths;
        if (act.canConvert<QDBusArgument>()) act.value<QDBusArgument>() >> paths;
        for (const QDBusObjectPath &p : paths) {
            const QString apath = p.path();
            const QString t = prop(NM, apath, "org.freedesktop.NetworkManager.Connection.Active", "Type").toString();
            if (t == "802-11-wireless") {
                m_acPath = apath;
                wifi = readWifiFor(apath);
                break;
            }
            if (t == "802-3-ethernet" || t == "usb" || t == "infiniband") wired = true;
        }
    }
    setWifi(wifi, wired);
}

void Status::setWifi(int wifi, bool wired)
{
    if (wifi != m_wifi || wired != m_wired) {
        m_wifi = wifi; m_wired = wired;
        Q_EMIT changed();
    }
}

void Status::readBluetooth()
{
    QDBusMessage m = QDBusMessage::createMethodCall(BLUEZ, "/", OBJMGR, "GetManagedObjects");
    const QDBusMessage r = QDBusConnection::systemBus().call(m, QDBus::Block, 500);
    int bt = 0;
    if (r.type() == QDBusMessage::ReplyMessage && !r.arguments().isEmpty()) {
        const ObjMap objs = qdbus_cast<ObjMap>(r.arguments().first());
        bool powered = false, connected = false;
        for (const IfaceMap &ifs : objs) {
            if (ifs.contains("org.bluez.Adapter1") && ifs.value("org.bluez.Adapter1").value("Powered").toBool()) powered = true;
            if (ifs.contains("org.bluez.Device1") && ifs.value("org.bluez.Device1").value("Connected").toBool()) connected = true;
        }
        bt = !powered ? 0 : connected ? 2 : 1;
    }
    if (bt != m_bt) {
        m_bt = bt;
        Q_EMIT changed();
    }
}

void Status::readPeripherals()
{
    // UPower Type 6 = keyboard, 5 = mouse, 17/19/21 = headset/headphones/audio (AirPods Pro, BT27),
    // 12 = gaming input (Xbox Wireless Controller); with two of a kind the emptier one, the one that needs the cable
    QDBusMessage m = QDBusMessage::createMethodCall(UP, "/org/freedesktop/UPower", UP, "EnumerateDevices");
    const QDBusMessage r = QDBusConnection::systemBus().call(m, QDBus::Block, 500);
    int level[4] = {-1, -1, -1, -1};          // [0] keyboard, [1] mouse, [2] headphones/headset, [3] gamepad
    bool charging[4] = {false, false, false, false};
    if (r.type() == QDBusMessage::ReplyMessage && !r.arguments().isEmpty()) {
        m_periPaths.clear();
        for (const QDBusObjectPath &p : qdbus_cast<QList<QDBusObjectPath>>(r.arguments().first())) {
            if (p.path() == QLatin1String(UP_DISPLAY)) continue;   // never a peripheral
            QDBusMessage g = QDBusMessage::createMethodCall(UP, p.path(), PROPS, "GetAll");
            g << QStringLiteral("org.freedesktop.UPower.Device");
            const QDBusMessage gr = QDBusConnection::systemBus().call(g, QDBus::Block, 500);
            if (gr.type() != QDBusMessage::ReplyMessage || gr.arguments().isEmpty()) continue;
            const QVariantMap d = qdbus_cast<QVariantMap>(gr.arguments().first());
            const uint type = d.value("Type").toUInt();
            const int k = type == 6 ? 0
                        : type == 5 ? 1
                        : (type == 17 || type == 19 || type == 21) ? 2
                        : type == 12 ? 3
                        : -1;
            if (k < 0) continue;
            m_periPaths.insert(p.path());   // watched even with no reading yet: its first one comes as a change
            if (!d.value("IsPresent").toBool()) continue;
            const uint state = d.value("State").toUInt();
            const int pct = qRound(d.value("Percentage").toDouble());
            if (state == 0 && pct == 0) continue;   // UPower has no reading yet
            if (level[k] >= 0 && pct >= level[k]) continue;
            level[k] = pct;
            charging[k] = onCharger(state);
        }
    }
    if (level[0] != m_kbdBattery || charging[0] != m_kbdCharging
        || level[1] != m_mouseBattery || charging[1] != m_mouseCharging
        || level[2] != m_audioBattery || charging[2] != m_audioCharging
        || level[3] != m_padBattery || charging[3] != m_padCharging) {
        m_kbdBattery = level[0]; m_kbdCharging = charging[0];
        m_mouseBattery = level[1]; m_mouseCharging = charging[1];
        m_audioBattery = level[2]; m_audioCharging = charging[2];
        m_padBattery = level[3]; m_padCharging = charging[3];
        Q_EMIT changed();
    }
}
