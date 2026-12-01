#!/bin/bash
# tests/status/live.sh (2026-11-15): the running y700-shellbar's method calls on the real system bus over SECS (default
# 60), by service and member: what run.sh checks on a fake bus, here against the real services under the real load
# (a Steam in the background asks UPower for a refresh every 2 s). Root on the tablet (busctl monitor); it sees only
# message headers and prints only counts.
#   bash live.sh [SECS]
# Gen5, 11-15, screen off, Steam in the background, 60 s: before the fix UPower 96 (12 EnumerateDevices, 60 GetAll,
# 24 Get), NetworkManager 40 Get, BlueZ 10 GetManagedObjects; after it 0 / 0 / 0.
set -u
export LC_ALL=C
SECS=${1:-60}
pid=$(pgrep -x y700-shellbar | head -1)
[ -n "$pid" ] || { echo "live.sh: no y700-shellbar running"; exit 1; }
u=$(busctl --system list --no-legend 2>/dev/null | awk -v p="$pid" '$1 ~ /^:/ && $2 == p { print $1; exit }')
[ -n "$u" ] || { echo "live.sh: y700-shellbar ($pid) has no system bus connection"; exit 1; }
echo "y700-shellbar $pid ($u), since $(ps -o lstart= -p "$pid"); $SECS s:"
timeout "$SECS" busctl --system monitor --json=short --match "type=method_call,sender=$u" 2>/dev/null | python3 -c '
import collections, json, sys
by = collections.Counter()
for line in sys.stdin:
    try:
        m = json.loads(line)
    except ValueError:
        continue
    by[(m.get("destination") or "?", m.get("member") or "?")] += 1
svc = collections.Counter()
for (d, _), n in by.items():
    svc[d] += n
for d in ("org.freedesktop.UPower", "org.freedesktop.NetworkManager", "org.bluez"):
    svc.setdefault(d, 0)
print("  " + ", ".join("%s %d" % (d, n) for d, n in sorted(svc.items())))
for (d, mem), n in sorted(by.items()):
    print("    %-34s %-20s %d" % (d, mem, n))
'
