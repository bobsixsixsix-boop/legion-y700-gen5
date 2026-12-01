#!/usr/bin/env python3
# fake-bus.py (2026-11-15): UPower, NetworkManager and BlueZ for tests/status/run.sh, each on its own connection to
# the test's private bus (DBUS_SYSTEM_BUS_ADDRESS, set by run.sh), with only the objects and properties
# y700-shellbar's src/status.cpp reads. For that private bus ONLY: it refuses the real system bus.
# Every method call it answers is printed "CALL <svc> <path> <member>" (svc up / nm / bz). One command per stdin line:
#   set SVC PATH IFACE NAME TYPE VALUE   change one property, emit PropertiesChanged with it (TYPE d u t y n s o b)
#   add-dev PATH TYPE PCT                a new UPower device (DeviceAdded)
#   del-dev PATH                         DeviceRemoved
# PATH may be short: a name without "/" is put under that service's usual place (devices/, AccessPoint/, hci0/).
# "READY" once all three names are owned, "OK <line>" after each command.
import os
import sys

import dbus
import dbus.service
from dbus.mainloop.glib import DBusGMainLoop
from gi.repository import GLib

addr = os.environ.get("DBUS_SYSTEM_BUS_ADDRESS", "")
if not addr or "/run/dbus/" in addr or "system_bus_socket" in addr:
    sys.exit("fake-bus.py: DBUS_SYSTEM_BUS_ADDRESS must be the test's private bus, not the system bus")

PROPS = "org.freedesktop.DBus.Properties"
OBJMGR = "org.freedesktop.DBus.ObjectManager"
UPD = "org.freedesktop.UPower.Device"
NAMES = {"up": "org.freedesktop.UPower", "nm": "org.freedesktop.NetworkManager", "bz": "org.bluez"}
SHORT = {"up": "/org/freedesktop/UPower/devices/", "nm": "/org/freedesktop/NetworkManager/", "bz": "/org/bluez/hci0/"}
IFACES = {"Device": UPD, "NetworkManager": "org.freedesktop.NetworkManager",
          "Active": "org.freedesktop.NetworkManager.Connection.Active",
          "AccessPoint": "org.freedesktop.NetworkManager.AccessPoint",
          "Adapter1": "org.bluez.Adapter1", "Device1": "org.bluez.Device1"}
TYPES = {"d": lambda v: dbus.Double(float(v)), "u": lambda v: dbus.UInt32(int(v)), "t": lambda v: dbus.UInt64(int(v)),
         "y": lambda v: dbus.Byte(int(v)), "n": lambda v: dbus.Int16(int(v)), "s": dbus.String, "o": dbus.ObjectPath,
         "b": lambda v: dbus.Boolean(v in ("1", "true", "yes"))}


def say(*a):
    print(*a, flush=True)


class Obj(dbus.service.Object):
    def __init__(self, conn, svc, path, props):
        super().__init__(conn, path)
        self.svc, self.path, self.props = svc, path, props   # props: {iface: {name: dbus value}}

    def call(self, member):
        say("CALL", self.svc, self.path, member)

    @dbus.service.method(PROPS, in_signature="ss", out_signature="v")
    def Get(self, iface, name):
        self.call("Get")
        return self.props[iface][name]

    @dbus.service.method(PROPS, in_signature="s", out_signature="a{sv}")
    def GetAll(self, iface):
        self.call("GetAll")
        return dbus.Dictionary(self.props.get(iface, {}), signature="sv")

    @dbus.service.signal(PROPS, signature="sa{sv}as")
    def PropertiesChanged(self, iface, changed, invalidated):
        pass


class UPowerRoot(Obj):
    @dbus.service.method("org.freedesktop.UPower", in_signature="", out_signature="ao")
    def EnumerateDevices(self):
        self.call("EnumerateDevices")
        return dbus.Array([dbus.ObjectPath(p) for p in objs["up"] if "/devices/" in p and not p.endswith("/DisplayDevice")],
                          signature="o")

    @dbus.service.signal("org.freedesktop.UPower", signature="o")
    def DeviceAdded(self, path):
        pass

    @dbus.service.signal("org.freedesktop.UPower", signature="o")
    def DeviceRemoved(self, path):
        pass


class BluezRoot(Obj):
    @dbus.service.method(OBJMGR, in_signature="", out_signature="a{oa{sa{sv}}}")
    def GetManagedObjects(self):
        self.call("GetManagedObjects")
        out = {}
        for p, o in objs["bz"].items():
            if p != "/":
                out[dbus.ObjectPath(p)] = {i: dbus.Dictionary(v, signature="sv") for i, v in o.props.items()}
        return dbus.Dictionary(out, signature="oa{sa{sv}}")


def dev(kind, pct, state=2, present=True):
    return {UPD: {"Type": dbus.UInt32(kind), "Percentage": dbus.Double(pct), "State": dbus.UInt32(state),
                  "IsPresent": dbus.Boolean(present), "EnergyRate": dbus.Double(1.0), "UpdateTime": dbus.UInt64(1)}}


DBusGMainLoop(set_as_default=True)
conns = {}
for svc, name in NAMES.items():
    conns[svc] = dbus.bus.BusConnection(addr)
    if conns[svc].request_name(name, dbus.bus.NAME_FLAG_DO_NOT_QUEUE) != dbus.bus.REQUEST_NAME_REPLY_PRIMARY_OWNER:
        sys.exit("fake-bus.py: could not own " + name)

objs = {"up": {}, "nm": {}, "bz": {}}


def add(svc, path, props, cls=Obj):
    objs[svc][path] = cls(conns[svc], svc, path, props)
    return objs[svc][path]


U = "/org/freedesktop/UPower"
add("up", U, {}, UPowerRoot)
add("up", U + "/devices/DisplayDevice", dev(2, 83.0))
add("up", U + "/devices/battery_bat", dev(2, 83.0))
add("up", U + "/devices/line_power_ac", {UPD: {"Type": dbus.UInt32(1), "Online": dbus.Boolean(False),
                                                "IsPresent": dbus.Boolean(True)}})
add("up", U + "/devices/keyboard_kb", dev(6, 55.0))
add("up", U + "/devices/hid_x", dev(0, 0.0, state=0))
N = "/org/freedesktop/NetworkManager"
add("nm", N, {IFACES["NetworkManager"]: {"PrimaryConnectionType": dbus.String("802-11-wireless"),
                                         "PrimaryConnection": dbus.ObjectPath(N + "/ActiveConnection/1")}})
add("nm", N + "/ActiveConnection/1", {IFACES["Active"]: {"SpecificObject": dbus.ObjectPath(N + "/AccessPoint/1")}})
add("nm", N + "/AccessPoint/1", {IFACES["AccessPoint"]: {"Strength": dbus.Byte(60)}})
add("nm", N + "/AccessPoint/2", {IFACES["AccessPoint"]: {"Strength": dbus.Byte(30)}})
add("bz", "/", {}, BluezRoot)
add("bz", "/org/bluez/hci0", {"org.bluez.Adapter1": {"Powered": dbus.Boolean(True)}})
add("bz", "/org/bluez/hci0/dev_AA", {"org.bluez.Device1": {"Connected": dbus.Boolean(False), "RSSI": dbus.Int16(-60)}})


def full(svc, path):
    if path == "root":
        return {"up": U, "nm": N, "bz": "/"}[svc]
    return path if path.startswith("/") else SHORT[svc] + path


def command(line):
    w = line.split()
    if not w:
        return
    if w[0] == "set" and len(w) == 7:
        svc, path, iface, name, typ, value = w[1], full(w[1], w[2]), IFACES.get(w[3], w[3]), w[4], w[5], w[6]
        o = objs[svc][path]
        v = TYPES[typ](value)
        o.props.setdefault(iface, {})[name] = v
        o.PropertiesChanged(iface, dbus.Dictionary({name: v}, signature="sv"), dbus.Array([], signature="s"))
    elif w[0] == "add-dev" and len(w) == 4:
        path = full("up", w[1])
        add("up", path, dev(int(w[2]), float(w[3])))
        objs["up"][U].DeviceAdded(dbus.ObjectPath(path))
    elif w[0] == "del-dev" and len(w) == 2:
        path = full("up", w[1])
        objs["up"].pop(path).remove_from_connection()
        objs["up"][U].DeviceRemoved(dbus.ObjectPath(path))
    else:
        say("BAD", line)
        return
    say("OK", line)


def on_stdin(fd, cond):
    line = sys.stdin.readline()
    if not line:
        loop.quit()
        return False
    try:
        command(line.strip())
    except Exception as e:   # a bad line must not take the fake down (the watch would go with it)
        say("BAD", line.strip(), repr(e))
    return True


loop = GLib.MainLoop()
GLib.io_add_watch(sys.stdin, GLib.IO_IN | GLib.IO_HUP, on_stdin)
say("READY")
loop.run()
