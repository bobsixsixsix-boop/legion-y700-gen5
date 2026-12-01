#!/bin/bash
# y700: kernel build -y29 = y28 (y27 + native Novatek TDDI LPWG DT2W) +
# upstream tb323fu-linux kernel-t69 delta:
#   - 0155b: aux-hpd-bridge defers HPD status replay to a work item (non-blocking resume)
#   - 0229:  dpu_encoder flushes a shared CTL once per kickoff (fixes ~200 ms dual-DSI DSC stalls)
# Built strictly with clang 18 (/opt/llvm-18/bin/) to preserve ARM64 BTI.
set -euo pipefail
LOG=/root/y700-kernel-y29.log
exec > "$LOG" 2>&1
set -x
export LC_ALL=C

SRC=/usr/local/src/linux-t52
UP=/usr/local/src/tb323fu-linux-t54
MODS=/usr/local/src/y700-mods-y29
OUT=/usr/local/src/y700-kernel-y29
Y28=/usr/local/src/y700-kernel-y28
PD=/root/y29-patches
NAME=-tb323fu-t52-y29
REL=7.3.0-tb323fu-t52-y29
Y17_INIT=/root/y17-init
E2S=/usr/sbin/e2fsck.static
M="make LLVM=/opt/llvm-18/bin/ LOCALVERSION= -j8"

[ -x /opt/llvm-18/bin/clang ] || { echo "clang 18 missing"; exit 1; }
command -v pahole python3 unsquashfs nm patch

mkdir -p "$OUT"
cd "$SRC"

# Preserve pristine y28 copies of files touched by y29 so reruns are idempotent
ORIG="$OUT/y28-orig"
TOUCHED=(
    drivers/gpu/drm/bridge/aux-hpd-bridge.c
    drivers/gpu/drm/msm/disp/dpu1/dpu_encoder.c
)
if [ ! -d "$ORIG" ]; then
    mkdir -p "$ORIG"
    for f in "${TOUCHED[@]}"; do
        mkdir -p "$ORIG/$(dirname "$f")"
        cp -p "$f" "$ORIG/$f"
    done
else
    for f in "${TOUCHED[@]}"; do
        cp -p "$ORIG/$f" "$f"
    done
fi

# Apply y29 patches cleanly in lexical order
for p in "$PD"/*.patch; do
    echo "=== Applying $(basename "$p") ==="
    patch -p1 --batch --forward < "$p"
done

# Verify y26 + y27 + y28 + y29 key symbols all present
grep -q "reinit_completion(&core->core_init_done);" drivers/media/platform/qcom/iris/iris_core.c
grep -q "atomic_read_acquire(&idle_refresh_touching)" drivers/gpu/drm/msm/disp/dpu1/dpu_encoder.c
grep -q "lenovo,bh201-retimer;" arch/arm64/boot/dts/qcom/baldur-storage.dtsi
grep -q "opp-peak-kBps = <18671875>;" arch/arm64/boot/dts/qcom/kaanapali.dtsi
grep -q "EXPORT_SYMBOL_GPL(nt36523_set_gesture_wake);" drivers/gpu/drm/panel/panel-novatek-nt36523.c
grep -q "NVT_GESTURE_DOUBLECLICK" drivers/input/touchscreen/nt36536/nt36xxx.c
grep -q "drm_aux_hpd_bridge_hpd_work" drivers/gpu/drm/bridge/aux-hpd-bridge.c
grep -q "flushed_ctl = ctl;" drivers/gpu/drm/msm/disp/dpu1/dpu_encoder.c

# Use exact y28 pre-build config, changing only LOCALVERSION
cp "$Y28/config-t52-y28.pre-build" .config
scripts/config --file .config --set-str LOCALVERSION "$NAME" --set-str INITRAMFS_SOURCE ""
$M olddefconfig
cfgcmp() { grep -vE "^CONFIG_(LOCALVERSION|INITRAMFS_SOURCE)=|^#" "$1"; }
delta=$(diff <(cfgcmp "$Y28/config-t52-y28.pre-build") <(cfgcmp .config) | grep '^[<>]' || true)
echo "Config delta vs y28: $delta"
[ -z "$delta" ] || { echo "UNEXPECTED CONFIG DELTA vs y28: $delta"; exit 1; }

cp .config "$OUT/config-t52-y29.pre-build"
$M Image dtbs modules headers_install
rm -rf "$MODS"
$M INSTALL_MOD_PATH="$MODS" INSTALL_MOD_STRIP=1 modules_install

# Build out-of-tree aw882xx against y29 with clang 18
$M M="$UP/kernel/out-of-tree/aw882xx" clean
$M M="$UP/kernel/out-of-tree/aw882xx" CONFIG_SND_SOC_AW882XX=m modules
$M M="$UP/kernel/out-of-tree/aw882xx" CONFIG_SND_SOC_AW882XX=m INSTALL_MOD_PATH="$MODS" INSTALL_MOD_STRIP=1 modules_install

rel=$($M -s kernelrelease)
[ "$rel" = "$REL" ]
for ko in $(find "$MODS/lib/modules/$rel" -name '*.ko'); do
    case "$(modinfo -F vermagic "$ko")" in "$rel "*) ;; *) echo "BAD VERMAGIC $ko"; exit 1 ;; esac
done
[ "$(modinfo -F version "$MODS/lib/modules/$rel/kernel/drivers/net/wireless/ath/ath12k/ath12k.ko")" = "y700-1041" ]
rm -f "$MODS/lib/modules/$rel/build" "$MODS/lib/modules/$rel/source"
depmod -b "$MODS" "$rel"

# Build initramfs with y17 init + static e2fsck
"$UP/kernel/initramfs/build.sh" -k "$SRC" -b /bin/busybox -m "$MODS/lib/modules/$rel" -f / -a /etc/tb323fu/android-boot.sha256 -l "$OUT/initramfs.list" "$OUT/initramfs.cpio.gz"
cp "$Y17_INIT" "$OUT/initramfs.d/init"
cp "$E2S" "$OUT/initramfs.d/e2fsck"
echo "file /bin/e2fsck $OUT/initramfs.d/e2fsck 0755 0 0" >> "$OUT/initramfs.list"
"$SRC/usr/gen_init_cpio" "$OUT/initramfs.list" | gzip -9 > "$OUT/initramfs.cpio.gz"

scripts/config --file .config --set-str INITRAMFS_SOURCE "$OUT/initramfs.cpio.gz"
$M olddefconfig
$M Image

fdt=$(sed -n 's/^CONFIG_ARM64_BUILTIN_FDT_NAME="\(.*\)"$/\1/p' .config)
DTB="arch/arm64/boot/dts/$fdt"
cp "$DTB" "$OUT/"
cp arch/arm64/boot/Image "$OUT/Image-t52-y29"
gzip -9 -n -c arch/arm64/boot/Image > "$OUT/Image-t52-y29.gz"
cp .config "$OUT/config-t52-y29"

grep -qa "Linux version $REL " "$OUT/Image-t52-y29" || { echo "BAD BANNER"; exit 1; }
grow=$(( $(stat -c %s "$OUT/Image-t52-y29") - $(stat -c %s "$Y28/Image-t52-y28") ))
echo "Image growth vs y28: $grow bytes"
[ "$grow" -gt -2097152 ] && [ "$grow" -lt 2097152 ]
sha256sum "$OUT/Image-t52-y29"* "$OUT/${DTB##*/}"
sync
echo KFULL_OK
