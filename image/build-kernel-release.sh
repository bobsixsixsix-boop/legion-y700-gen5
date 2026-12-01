#!/bin/bash
# SPDX-License-Identifier: MIT
# build-kernel-release.sh -- run on the Y700 tablet (root) to build a
# redistributable, device-independent Image-t52-y28-release.gz from the
# already-built y28 kernel tree.
#
# Key differences vs personal kbuild-y28.sh:
#   - NO `-f /` (does NOT embed proprietary novatek_ts_fw.bin into initramfs;
#     udev loads it from the target rootfs /lib/firmware/novatek/ instead).
#   - NO `-a /etc/tb323fu/android-boot.sha256` (does NOT hardcode this tablet's
#     ZUI boot_b hash; /init reads /etc/tb323fu/android-boot.sha256 dynamically
#     from the target rootfs so VolUp+VolDown 10s Android restore works on ANY
#     ZUI firmware version).
#   - Keeps y17 root e2fsck (/bin/e2fsck) and printk.time=Y /init.
#   - Restores $SRC/.config on exit; NEVER writes to boot_a or linux-good.img.
#
# Usage:
#   sudo bash build-kernel-release.sh [OUT_DIR] [INIT_SCRIPT]
set -euo pipefail
export LC_ALL=C

RELOUT=${1:-/var/tmp/y700-kernel-y28-release}
Y17_INIT=${2:-/root/y17-init}

SRC=/usr/local/src/linux-t52
UP=/usr/local/src/tb323fu-linux-t54
MODS=/usr/local/src/y700-mods-y28
Y28=/usr/local/src/y700-kernel-y28
REL=7.3.0-tb323fu-t52-y28
E2S=/usr/sbin/e2fsck.static
M="make LLVM=/opt/llvm-18/bin/ LOCALVERSION= -j8"

[ "$(id -u)" -eq 0 ] || { echo "must run as root" >&2; exit 1; }
[ -x /opt/llvm-18/bin/clang ] || { echo "clang 18 missing at /opt/llvm-18/bin/clang" >&2; exit 1; }
[ -d "$SRC" ] || { echo "kernel source missing: $SRC" >&2; exit 1; }
[ -d "$MODS/lib/modules/$REL" ] || { echo "modules missing: $MODS/lib/modules/$REL" >&2; exit 1; }
[ -f "$Y28/config-t52-y28.pre-build" ] || { echo "pre-build config missing: $Y28/config-t52-y28.pre-build" >&2; exit 1; }
[ -f "$Y17_INIT" ] || { echo "y17 init script missing: $Y17_INIT" >&2; exit 1; }
[ -x "$E2S" ] || { echo "static e2fsck missing: $E2S" >&2; exit 1; }

mkdir -p "$RELOUT"
CFG_BAK="$RELOUT/.src-config.bak"
cp -p "$SRC/.config" "$CFG_BAK"
cleanup() {
    if [ -f "$CFG_BAK" ]; then
        cp -p "$CFG_BAK" "$SRC/.config"
        rm -f "$CFG_BAK"
    fi
}
trap cleanup EXIT

echo "== [1/3] Building clean release initramfs (no vendor firmware, no hardcoded boot hash) =="
rm -rf "$RELOUT/initramfs.d" "$RELOUT/initramfs.list" "$RELOUT/initramfs.cpio.gz"
"$UP/kernel/initramfs/build.sh" \
    -k "$SRC" \
    -b /bin/busybox \
    -m "$MODS/lib/modules/$REL" \
    -l "$RELOUT/initramfs.list" \
    "$RELOUT/initramfs.cpio.gz"

cp "$Y17_INIT" "$RELOUT/initramfs.d/init"
chmod 0755 "$RELOUT/initramfs.d/init"
cp "$E2S" "$RELOUT/initramfs.d/e2fsck"
chmod 0755 "$RELOUT/initramfs.d/e2fsck"
echo "file /bin/e2fsck $RELOUT/initramfs.d/e2fsck 0755 0 0" >> "$RELOUT/initramfs.list"

"$SRC/usr/gen_init_cpio" "$RELOUT/initramfs.list" | gzip -9 -n > "$RELOUT/initramfs.cpio.gz"

echo "== [2/3] Verifying release initramfs contents =="
CPIO_LIST=$(zcat "$RELOUT/initramfs.cpio.gz" | cpio -t 2>/dev/null)
if printf '%s\n' "$CPIO_LIST" | grep -qiE 'novatek|android-boot\.sha256|usb-shell'; then
    echo "FAIL: forbidden file found in release initramfs:" >&2
    printf '%s\n' "$CPIO_LIST" | grep -iE 'novatek|android-boot\.sha256|usb-shell' >&2
    exit 1
fi
printf '%s\n' "$CPIO_LIST" | grep -qx 'bin/e2fsck' || { echo "FAIL: bin/e2fsck missing" >&2; exit 1; }
printf '%s\n' "$CPIO_LIST" | grep -qx "lib/modules/$REL.sqfs" || { echo "FAIL: modules squashfs missing" >&2; exit 1; }
echo "  initramfs clean: $(stat -c %s "$RELOUT/initramfs.cpio.gz") bytes (e2fsck + shared modules, 0 firmware, 0 boot hash)"

echo "== [3/3] Linking release Image-t52-y28-release.gz =="
cd "$SRC"
cp "$Y28/config-t52-y28.pre-build" .config
scripts/config --file .config --set-str INITRAMFS_SOURCE "$RELOUT/initramfs.cpio.gz"
$M olddefconfig
$M Image

cp arch/arm64/boot/Image "$RELOUT/Image-t52-y28-release"
gzip -9 -n -c arch/arm64/boot/Image > "$RELOUT/Image-t52-y28-release.gz"
grep -qa "Linux version $REL " "$RELOUT/Image-t52-y28-release" || { echo "FAIL: bad kernel banner" >&2; exit 1; }

(
    cd "$RELOUT"
    sha256sum Image-t52-y28-release Image-t52-y28-release.gz > Image-t52-y28-release.sha256
)
cat "$RELOUT/Image-t52-y28-release.sha256"
sync
echo "KERNEL_RELEASE_OK"
