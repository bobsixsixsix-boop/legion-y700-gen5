#!/usr/bin/env python3
"""Chrome's own vertical tab strip, collapsed to a narrow column (owner 2026-11-13, after comparing with another
tablet's screenshot: 「退出了，你来改」). Same as long-pressing a tab -> 「垂直显示标签页」 and then the collapse button
at the top of the strip; done from here because Chrome is the owner's and the owner asked.
Sets vertical_tabs.enabled and vertical_tabs.collapsed_state in the owner's Default/Preferences. Chrome rewrites the
whole file while it runs, so this refuses to touch it unless no Chrome process is left. Keeps one
Preferences.y700bak-vtabs copy (the first run's). `--undo` turns the vertical strip off again (horizontal tabs).
Run as root on the tablet, then start Chrome from the menu, dock or desktop icon."""
import json, os, shutil, sys

PREFS = "/home/user/.config/google-chrome/Default/Preferences"


def apply(prefs, undo):
    vt = prefs.setdefault("vertical_tabs", {})
    vt["enabled"] = not undo
    if not undo:
        vt["collapsed_state"] = True
    return prefs


def chrome_running():
    for pid in filter(str.isdigit, os.listdir("/proc")):
        try:
            if os.readlink(f"/proc/{pid}/exe") in ("/opt/google/chrome/chrome", "/opt/google/chrome/chrome (deleted)"):
                return pid
        except OSError:
            pass


if "--selftest" in sys.argv:
    p = apply({"vertical_tabs": {"collapsed_state": False, "uncollapsed_width": 240}, "x": 1}, False)
    assert p == {"vertical_tabs": {"collapsed_state": True, "uncollapsed_width": 240, "enabled": True}, "x": 1}, p
    assert apply(json.loads(json.dumps(p)), False) == p                       # idempotent
    assert apply({}, True) == {"vertical_tabs": {"enabled": False}}
    print("selftest ok")
    sys.exit(0)

pid = chrome_running()
if pid:
    sys.exit(f"Chrome is still running (pid {pid}): quit it from its menu first, nothing changed")
undo = "--undo" in sys.argv
st = os.stat(PREFS)
prefs = json.load(open(PREFS, encoding="utf-8"))
if any("vertical_tabs" in k for k in prefs.get("protection", {}).get("macs", {})):
    sys.exit("vertical_tabs is MAC-protected in this Chrome: editing the file would be undone, nothing changed")
bak = PREFS + ".y700bak-vtabs"
if not os.path.exists(bak):
    shutil.copy2(PREFS, bak)
    os.chown(bak, st.st_uid, st.st_gid)
tmp = PREFS + ".y700tmp"
with open(tmp, "w", encoding="utf-8") as f:
    json.dump(apply(prefs, undo), f, ensure_ascii=False, separators=(",", ":"))
os.chown(tmp, st.st_uid, st.st_gid)
os.chmod(tmp, st.st_mode & 0o777)
os.replace(tmp, PREFS)
print("vertical_tabs now:", prefs["vertical_tabs"])
