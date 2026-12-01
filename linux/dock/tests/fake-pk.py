#!/usr/bin/env python3
# fake-pk.py PKJSON (11-23, applongpress-run.sh): PackageKit's D-Bus face (1.3.4, the tablet's) on the sb-bed's own
# bus, for the app grid's 「卸载」 (y700-shellbar src/uninstall.cpp, run with Y700_SHELLBAR_PK_BUS=session), and the
# KDE polkit agent's setActivationTokenForAction, so nothing in the bed reaches the real ones or activates them.
# For the bed ONLY: refuses the user bus /run/user/UID/bus and a name that already has an owner.
# PKJSON: {"files": {path: package_id}, "remove": {package_id: [package ids a removal takes along]},
#          "fail": {package_id: PackageKit error code}, "authms": ms}
#   SearchFiles(filter, [path])       Package(INSTALLED) for the path's package, Finished(SUCCESS)
#   RemovePackages(SIMULATE, ids, ..) Package(REMOVING) for each id and what it takes along, Finished(SUCCESS)
#   RemovePackages(NONE, ids, ..)     Status WAIT, WAITING_FOR_AUTH (authms: the password box), then for an id in
#                                     "fail" ErrorCode(code) + Finished(FAILED); else Status SETUP, REMOVE, the
#                                     Package(REMOVING) rows, the fixture files of the removed packages deleted (what
#                                     dpkg would take off the disk), Status FINISHED, Finished(SUCCESS)
# stdout (the fixture's run/pk.log), one flushed line per call: "FAKEPK <tx> <Method> <args>", "FAKEPK agent
# <action> token <n> chars", "FAKEPK deleted <path>", "FAKEPK up as NAME".
import json
import os
import sys
import warnings
from gi.repository import Gio, GLib

warnings.filterwarnings("ignore", category=DeprecationWarning)   # register_object, as fake-sni.py


def out(*a):
    print("FAKEPK", *a, flush=True)


ADDR = Gio.dbus_address_get_for_bus_sync(Gio.BusType.SESSION, None)
if "/run/user/%d/bus" % os.getuid() in ADDR:
    out("REFUSED: this is the real session bus (%s); fake-pk.py runs in the sb-bed only" % ADDR)
    sys.exit(2)
cfg = json.load(open(sys.argv[1], encoding="utf-8"))
FILES, TAKES, FAIL = cfg["files"], cfg.get("remove", {}), cfg.get("fail", {})
AUTHMS = int(cfg.get("authms", 1500))
bus = Gio.bus_get_sync(Gio.BusType.SESSION, None)

IFACE = "org.freedesktop.PackageKit.Transaction"
INFO_INSTALLED, INFO_REMOVING = 1, 13
EXIT_SUCCESS, EXIT_FAILED = 1, 2
ST_WAIT, ST_SETUP, ST_REMOVE, ST_FINISHED, ST_AUTH = 1, 2, 6, 18, 31
FLAG_SIMULATE = 1 << 2

PK_XML = """<node><interface name="org.freedesktop.PackageKit">
<method name="CreateTransaction"><arg type="o" direction="out"/></method>
</interface></node>"""
TX_XML = """<node><interface name="org.freedesktop.PackageKit.Transaction">
<method name="SetHints"><arg type="as" direction="in"/></method>
<method name="SearchFiles"><arg type="t" direction="in"/><arg type="as" direction="in"/></method>
<method name="RemovePackages"><arg type="t" direction="in"/><arg type="as" direction="in"/>
  <arg type="b" direction="in"/><arg type="b" direction="in"/></method>
<signal name="Package"><arg type="u"/><arg type="s"/><arg type="s"/></signal>
<signal name="ErrorCode"><arg type="u"/><arg type="s"/></signal>
<signal name="Finished"><arg type="u"/><arg type="u"/></signal>
</interface></node>"""
AGENT_XML = """<node><interface name="org.kde.Polkit1AuthAgent">
<method name="setActivationTokenForAction"><arg type="s" direction="in"/><arg type="s" direction="in"/></method>
</interface></node>"""
TX_INFO = Gio.DBusNodeInfo.new_for_xml(TX_XML).interfaces[0]
serial = [0]


def emit(path, name, sig, *args):
    bus.emit_signal(None, path, IFACE, name, GLib.Variant(sig, args))


def status(path, st):
    bus.emit_signal(None, path, "org.freedesktop.DBus.Properties", "PropertiesChanged",
                    GLib.Variant("(sa{sv}as)", (IFACE, {"Status": GLib.Variant("u", st)}, [])))


def later(ms, steps):
    """run the callables in steps one after another, ms apart (the first after ms)"""
    def step():
        steps.pop(0)()
        return bool(steps)
    GLib.timeout_add(ms, step)


def takes(ids):
    """the ids a removal of ids takes off, in order: each id, then what it takes along"""
    seen = []
    for i in ids:
        for j in [i] + TAKES.get(i, []):
            if j not in seen:
                seen.append(j)
    return seen


def tx_call(conn, sender, path, iface, method, params, inv):
    a = params.unpack()
    out(path, method, json.dumps(a, ensure_ascii=False))
    inv.return_value(None)
    if method == "SetHints":
        return
    if method == "SearchFiles":
        rows = [FILES[p] for p in a[1] if p in FILES]
        later(30, [lambda: [emit(path, "Package", "(uss)", INFO_INSTALLED, r, "fixture") for r in rows],
                   lambda: emit(path, "Finished", "(uu)", EXIT_SUCCESS, 10)])
        return
    if method != "RemovePackages":
        return
    flags, ids = a[0], list(a[1])
    gone = takes(ids)
    if flags & FLAG_SIMULATE:
        later(30, [lambda: [emit(path, "Package", "(uss)", INFO_REMOVING, r, "fixture") for r in gone],
                   lambda: emit(path, "Finished", "(uu)", EXIT_SUCCESS, 20)])
        return
    failed = [i for i in ids if i in FAIL]

    def remove():
        status(path, ST_SETUP)
        status(path, ST_REMOVE)
        for r in gone:
            emit(path, "Package", "(uss)", INFO_REMOVING, r, "fixture")
        for f, pkg in FILES.items():
            if pkg in gone and os.path.exists(f):
                os.remove(f)
                out("deleted", f)
        status(path, ST_FINISHED)
        emit(path, "Finished", "(uu)", EXIT_SUCCESS, AUTHMS + 100)

    def fail():
        emit(path, "ErrorCode", "(us)", FAIL[failed[0]], "fake-pk: refused (fixture)")
        emit(path, "Finished", "(uu)", EXIT_FAILED, AUTHMS)

    status(path, ST_WAIT)
    later(30, [lambda: status(path, ST_AUTH)])
    later(30 + AUTHMS, [fail if failed else remove])


def pk_call(conn, sender, path, iface, method, params, inv):
    serial[0] += 1
    tx = "/tx/%d" % serial[0]
    bus.register_object(tx, TX_INFO, tx_call, None, None)
    out(tx, "CreateTransaction from", sender)
    inv.return_value(GLib.Variant("(o)", (tx,)))


def agent_call(conn, sender, path, iface, method, params, inv):
    action, token = params.unpack()
    out("agent", action, "token", len(token), "chars")
    inv.return_value(None)


bus.register_object("/org/freedesktop/PackageKit", Gio.DBusNodeInfo.new_for_xml(PK_XML).interfaces[0],
                    pk_call, None, None)
bus.register_object("/org/kde/Polkit1AuthAgent", Gio.DBusNodeInfo.new_for_xml(AGENT_XML).interfaces[0],
                    agent_call, None, None)
for name in ("org.freedesktop.PackageKit", "org.kde.polkit-kde-authentication-agent-1"):
    r = bus.call_sync("org.freedesktop.DBus", "/org/freedesktop/DBus", "org.freedesktop.DBus", "RequestName",
                      GLib.Variant("(su)", (name, 4)), None, Gio.DBusCallFlags.NONE, 2000, None)   # 4 = DO_NOT_QUEUE
    if r.unpack()[0] != 1:
        out("REFUSED: %s already has an owner" % name)
        sys.exit(2)
out("up as", bus.get_unique_name(), "pid", os.getpid())
GLib.MainLoop().run()
