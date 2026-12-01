// What the status bar shows on its right: battery (UPower DisplayDevice), Wi-Fi (NetworkManager primary connection
// and its access point's strength), Bluetooth (BlueZ adapter powered / a device connected), a keyboard's and a mouse's
// own battery (UPower, Bluetooth / USB ones that report it: the Magic Keyboard, the Magic Mouse). All from the system bus,
// signal-driven, nothing polls (the status bar is mapped all the time and the tablet is power-sensitive). A change
// re-reads only its own item, and only when it touches what is shown:
//   battery      the DisplayDevice's Percentage / State, taken from the signal itself (no call)
//   peripherals  a keyboard's or mouse's own object, a device added or removed, a Type that changed
//   Wi-Fi        the access point's Strength, taken from the signal (no call); a re-read for NetworkManager's
//                PrimaryConnection / PrimaryConnectionType and the active connection's SpecificObject (roaming), not
//                for any other AP in a scan or the device's Bitrate
//   Bluetooth    an adapter's Powered, a device's Connected, an object added or removed
// Until 2026-11-15 any PropertiesChanged of the three services re-read all four, the battery's and the charger's own
// objects included (EnergyRate, UpdateTime: every UPower refresh, and Steam asks for one every 2 s). Gen5, screen off,
// Steam in the background, one minute: 96 UPower, 40 NetworkManager and 10 BlueZ calls before, 0 / 0 / 0 after
// (tests/status/live.sh; y700 runs/diag/20261115-merge-power). tests/status/run.sh checks both halves on a fake bus.
#pragma once
#include <QDBusMessage>
#include <QObject>
#include <QSet>
#include <QTimer>

class Status : public QObject
{
    Q_OBJECT
    Q_PROPERTY(int battery READ battery NOTIFY changed)       // 0..100, -1 unknown
    Q_PROPERTY(bool charging READ charging NOTIFY changed)    // charging or full on the charger
    Q_PROPERTY(int wifi READ wifi NOTIFY changed)             // -1 not on Wi-Fi, 0..4 bars
    Q_PROPERTY(bool wired READ wired NOTIFY changed)          // primary connection is not Wi-Fi (USB Ethernet, ...)
    Q_PROPERTY(int bt READ bt NOTIFY changed)                 // 0 off, 1 on, 2 a device connected
    Q_PROPERTY(int kbdBattery READ kbdBattery NOTIFY changed) // 0..100, -1 no keyboard with a battery connected
    Q_PROPERTY(bool kbdCharging READ kbdCharging NOTIFY changed)
    Q_PROPERTY(int mouseBattery READ mouseBattery NOTIFY changed) // 0..100, -1 no mouse with a battery connected
    Q_PROPERTY(bool mouseCharging READ mouseCharging NOTIFY changed)
    Q_PROPERTY(int audioBattery READ audioBattery NOTIFY changed) // 0..100, -1 no headphones/headset with a battery
    Q_PROPERTY(bool audioCharging READ audioCharging NOTIFY changed)
    Q_PROPERTY(int padBattery READ padBattery NOTIFY changed)     // 0..100, -1 no gamepad with a battery connected
    Q_PROPERTY(bool padCharging READ padCharging NOTIFY changed)
public:
    explicit Status(QObject *parent = nullptr);
    int battery() const { return m_battery; }
    bool charging() const { return m_charging; }
    int wifi() const { return m_wifi; }
    bool wired() const { return m_wired; }
    int bt() const { return m_bt; }
    int kbdBattery() const { return m_kbdBattery; }
    bool kbdCharging() const { return m_kbdCharging; }
    int mouseBattery() const { return m_mouseBattery; }
    bool mouseCharging() const { return m_mouseCharging; }
    int audioBattery() const { return m_audioBattery; }
    bool audioCharging() const { return m_audioCharging; }
    int padBattery() const { return m_padBattery; }
    bool padCharging() const { return m_padCharging; }

Q_SIGNALS:
    void changed();

private Q_SLOTS:
    void upChanged(const QDBusMessage &m);
    void nmChanged(const QDBusMessage &m);
    void btChanged(const QDBusMessage &m);
    void kickNetwork() { m_netDebounce.start(); }
    void kickBluetooth() { m_btDebounce.start(); }
    void kickPeripherals() { m_periDebounce.start(); }

private:
    void readBattery();
    void setBattery(int pct, bool charging);
    void readNetwork();
    void setWifi(int wifi, bool wired);
    void readBluetooth();
    void readPeripherals();

    int m_battery = -1, m_wifi = -1, m_bt = 0, m_kbdBattery = -1, m_mouseBattery = -1, m_audioBattery = -1, m_padBattery = -1;
    bool m_charging = false, m_wired = false, m_kbdCharging = false, m_mouseCharging = false, m_audioCharging = false, m_padCharging = false;
    QSet<QString> m_periPaths;        // UPower objects of Type keyboard / mouse / headphones / gamepad, from the last readPeripherals
    QString m_acPath, m_apPath;       // NetworkManager: the primary active connection and its access point
    QTimer m_netDebounce, m_btDebounce, m_periDebounce;
};
