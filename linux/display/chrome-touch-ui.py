#!/usr/bin/env python3
"""Chrome's touch UI (owner 2026-11-13: 「chrome 有触摸模式，你帮我改成触摸模式的 UI」): Chrome's own touch layout,
taller tab strip, toolbar and omnibox, roomier menus (--top-chrome-touch-ui=enabled). Its default does not turn it
on here: KWin gives Chrome no tablet-mode signal, so it has to be forced.
Adds the switch right after the binary on every Exec line that starts Chrome in the owner's three launchers (the
same set as linux/gpu/chrome-zink.py and linux/power/chromium-bfs.py; the official deb's /opt/google/chrome/
google-chrome reads no flags file). Idempotent: an existing --top-chrome-touch-ui (any value) is replaced, a second
run changes 0 lines. The first change keeps a .y700bak-touch copy (the desktop one's in ~/.local/share/y700-backups:
Plasma shows a backup on the desktop as a second icon). `--undo` takes the switch out again.
Run as root on the tablet. Chrome must be fully quit and started again (menu, dock, desktop icon) to apply."""
import os, re, shutil, subprocess, sys

SWITCH = "--top-chrome-touch-ui=enabled"
home = "/home/user"
files = [os.path.join(home, ".local/share/applications/google-chrome.desktop"),
         os.path.join(home, ".local/share/applications/com.google.Chrome.desktop"),
         os.path.join(home, "Desktop/google-chrome.desktop")]
undo = "--undo" in sys.argv
starts_chrome = re.compile(r"^Exec=(?:env\s+)?(?:[A-Za-z_]\w*=\S+\s+)*(/usr/bin/google-chrome|/opt/google/chrome/)")
old = re.compile(r" --top-chrome-touch-ui(?:=\S*)?(?= |$)")


def fixed(line):
    line = old.sub("", line)
    if undo:
        return line
    end = line.find(" ", starts_chrome.match(line).start(1))   # right after the Chrome binary
    end = len(line) if end < 0 else end
    return line[:end] + " " + SWITCH + line[end:]


for path in files:
    if not os.path.exists(path):
        print(f"skip (missing) {path}")
        continue
    lines = open(path, encoding="utf-8").read().split("\n")
    n = 0
    for i, ln in enumerate(lines):
        if starts_chrome.match(ln):
            new = fixed(ln)
            if new != ln:
                lines[i] = new; n += 1
    if n:
        st = os.stat(path)
        bak = path + ".y700bak-touch"
        if os.path.dirname(path) == os.path.join(home, "Desktop"):
            bak_dir = os.path.join(home, ".local/share/y700-backups")
            os.makedirs(bak_dir, exist_ok=True)
            os.chown(bak_dir, st.st_uid, st.st_gid)
            bak = os.path.join(bak_dir, os.path.basename(path) + ".y700bak-touch")
        if not undo and not os.path.exists(bak):
            shutil.copy2(path, bak)
            os.chown(bak, st.st_uid, st.st_gid)
        open(path, "w", encoding="utf-8").write("\n".join(lines))
        os.chown(path, st.st_uid, st.st_gid)
    print(f"{'undid' if undo else 'patched'} {n} Exec line(s) in {path}")

# Plasma launches from its service cache (ksycoca), keyed by LANG + XDG_DATA_DIRS: rebuild it as the owner with
# plasmashell's own environment, or the menu keeps the old Exec (linux/gpu/chrome-zink.py, 2026-10-14)
try:
    pid = subprocess.run(["pgrep", "-o", "-x", "plasmashell"], capture_output=True, text=True).stdout.split()[0]
    env = dict(kv.split("=", 1) for kv in open(f"/proc/{pid}/environ").read().split("\0") if "=" in kv)
    st = os.stat(f"/proc/{pid}")
    subprocess.run(["kbuildsycoca6"], env=env, user=st.st_uid, group=st.st_gid, extra_groups=[],
                   capture_output=True, timeout=120, check=True)
    print("rebuilt Plasma's service cache with the session environment")
except Exception as e:
    print(f"could not rebuild Plasma's service cache ({e!r}): log out and in, or run kbuildsycoca6 in the session")
