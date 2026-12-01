#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""flash.py -- cross-platform one-click flasher for Y700 Gen 5 (TB323FU) Linux
release bundles. Runs natively on Windows, Linux, and macOS using Python 3
stdlib + adb (NO WSL, NO sgdisk, NO third-party Python packages required).

Prerequisites on the tablet:
  - Rooted Android (KernelSU with Shell allowed), USB debugging enabled, slot _a
  - Your own EDL backup kept off this PC
  - Battery >= 50 %, USB-C data cable connected

Usage:
  python flash.py [BUNDLE_DIR] [--target sd|ufs] [--dry-run] [--step STEP]

Steps (resumable via state.json in --work):
  verify     Check bundle manifest.json and SHA256SUMS
  tablet     Verify TB323FU, slot _a, KernelSU root, battery, storage
  wayback    Verify/populate Android backup in boot_b & pull stock-boot.img
  bootimg    Repack release kernel into YOUR stock-boot.img -> linux-boot.img
  partition  Prepare microSD GPT (baldur-root-sd) or validate UFS baldur-root
  write      Push rootfs.img.gz, unpack to target partition, readback-verify SHA-256
  provision  Mount target ext4 on Android: inject android-boot.sha256 (+ extract
             vendor firmware directly from Android /vendor for public bundles)
  boot       Write linux-boot.img to boot_a with readback check (auto-rollback
             from boot_b on mismatch) and reboot into Linux
"""
import argparse
import hashlib
import json
import os
import platform
import re
import shutil
import struct
import subprocess
import sys
import tempfile
import uuid
import zlib
from pathlib import Path

ALL_STEPS = ("verify", "tablet", "wayback", "bootimg", "partition", "write", "provision", "boot")
FORBIDDEN_UFS_LABELS = {
    "userdata", "boot_a", "boot_b", "vendor_boot_a", "vendor_boot_b",
    "init_boot_a", "init_boot_b", "dtbo_a", "dtbo_b", "vbmeta_a", "vbmeta_b",
    "super", "system", "vendor", "xbl_a", "xbl_b", "abl_a", "abl_b",
    "modem_a", "modem_b", "modemst1", "modemst2", "fsg", "persist",
    "efisp", "metadata", "misc", "frp", "rawdump",
}
LINUX_FS_TYPE_GUID = uuid.UUID("0FC63DAF-8483-4772-8E79-3D69D8477DE4")
ANDROID_TMP = "/data/local/tmp"


def sha256_file(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        while True:
            chunk = f.read(4 * 1024 * 1024)
            if not chunk:
                break
            h.update(chunk)
    return h.hexdigest()


def fmt_bytes(n):
    units = ("B", "KiB", "MiB", "GiB", "TiB")
    v = float(n)
    for u in units:
        if v < 1024.0 or u == units[-1]:
            return f"{v:.2f} {u}" if u != "B" else f"{int(v)} B"
        v /= 1024.0
    return f"{n} B"


def parse_size(text):
    s = text.strip().upper()
    if s == "0":
        return 0
    m = re.fullmatch(r"(\d+(?:\.\d+)?)\s*([KMGT])?I?B?", s)
    if not m:
        raise ValueError(f"invalid size: {text!r}")
    mult = {None: 1, "K": 1024, "M": 1024**2, "G": 1024**3, "T": 1024**4}[m.group(2)]
    return int(float(m.group(1)) * mult)


# ---- Pure-Python UEFI GPT builder (512-byte sectors) ------------------------
def build_gpt_images(total_sectors, part_size_bytes, partlabel, disk_guid=None, part_guid=None):
    """Build (gpt_head_34_sectors, gpt_tail_33_sectors, first_lba, last_lba)
    for a single Linux ext4 GPT partition on a 512-byte-sector microSD card.
    """
    ss = 512
    first_usable = 34
    last_usable = total_sectors - 34
    first_lba = 2048  # 1 MiB aligned
    if last_usable <= first_lba + 2048:
        raise ValueError(f"disk too small: {total_sectors} sectors")

    if part_size_bytes == 0:
        last_lba = last_usable
    else:
        n_sec = part_size_bytes // ss
        last_lba = min(first_lba + n_sec - 1, last_usable)
        # Align end down to 1 MiB boundary when not using full disk
        if last_lba < last_usable:
            last_lba = ((last_lba + 1) // 2048) * 2048 - 1

    if last_lba <= first_lba:
        raise ValueError("partition size too small")

    disk_guid = disk_guid or uuid.uuid4()
    part_guid = part_guid or uuid.uuid4()

    # 128 entries * 128 bytes = 16384 bytes (32 sectors)
    entries = bytearray(128 * 128)
    name_utf16 = partlabel.encode("utf-16-le")[:72]
    name_utf16 += b"\x00" * (72 - len(name_utf16))
    struct.pack_into(
        "<16s16sQQQ72s",
        entries,
        0,
        LINUX_FS_TYPE_GUID.bytes_le,
        part_guid.bytes_le,
        first_lba,
        last_lba,
        0,
        name_utf16,
    )
    entries_crc = zlib.crc32(entries) & 0xFFFFFFFF

    def make_header(current_lba, backup_lba, entries_lba):
        hdr = bytearray(ss)
        struct.pack_into(
            "<8sIIIIQQQQ16sQIII",
            hdr,
            0,
            b"EFI PART",
            0x00010000,  # revision 1.0
            92,          # header size
            0,           # header CRC32 placeholder
            0,           # reserved
            current_lba,
            backup_lba,
            first_usable,
            last_usable,
            disk_guid.bytes_le,
            entries_lba,
            128,         # number of entries
            128,         # size of each entry
            entries_crc,
        )
        hcrc = zlib.crc32(hdr[:92]) & 0xFFFFFFFF
        struct.pack_into("<I", hdr, 16, hcrc)
        return bytes(hdr)

    # Protective MBR (LBA 0)
    mbr = bytearray(ss)
    mbr_size = min(total_sectors - 1, 0xFFFFFFFF)
    # Partition 1 entry at offset 446: status=0, CHS start=00 02 00, type=0xEE, CHS end=FF FF FF, lba=1, size=mbr_size
    struct.pack_into("<BBBBBBBBII", mbr, 446, 0x00, 0x00, 0x02, 0x00, 0xEE, 0xFF, 0xFF, 0xFF, 1, mbr_size)
    mbr[510:512] = b"\x55\xAA"

    primary_hdr = make_header(1, total_sectors - 1, 2)
    backup_hdr = make_header(total_sectors - 1, 1, total_sectors - 33)

    head = bytes(mbr) + primary_hdr + bytes(entries)        # 34 sectors = 17408 bytes
    tail = bytes(entries) + backup_hdr                      # 33 sectors = 16896 bytes
    assert len(head) == 34 * ss and len(tail) == 33 * ss
    return head, tail, first_lba, last_lba


# ---- ADB helper -------------------------------------------------------------
def find_adb(explicit=None):
    if explicit:
        p = Path(explicit)
        if p.is_file():
            return str(p)
        raise FileNotFoundError(f"adb not found at {explicit}")
    for name in ("adb.exe", "adb"):
        hit = shutil.which(name)
        if hit:
            return hit
    if platform.system() == "Windows":
        local = os.environ.get("LOCALAPPDATA", "")
        user = os.environ.get("USERPROFILE", "")
        candidates = [
            Path(local) / "Microsoft/WinGet/Links/adb.exe",
            Path(local) / "Android/Sdk/platform-tools/adb.exe",
            Path(user) / "platform-tools/adb.exe",
            Path(user) / "Downloads/platform-tools/adb.exe",
            Path("C:/platform-tools/adb.exe"),
            Path("C:/adb/adb.exe"),
        ]
        winget_pkgs = Path(local) / "Microsoft/WinGet/Packages"
        if winget_pkgs.is_dir():
            candidates.extend(winget_pkgs.glob("Google.PlatformTools*/platform-tools/adb.exe"))
        for c in candidates:
            if c.is_file():
                return str(c)
    raise FileNotFoundError(
        "adb not found. Install Android platform-tools (Windows: winget install Google.PlatformTools) "
        "or pass --adb PATH."
    )


class Flasher:
    def __init__(self, bundle_dir, work_dir, adb_path, serial=None, dry_run=False,
                 target=None, sd_size=None, partlabel=None, skip_provision=False):
        self.bundle = Path(bundle_dir).resolve()
        self.work = Path(work_dir).resolve()
        self.adb = adb_path
        self.serial = serial
        self.dry = dry_run
        self.target = target
        self.sd_size = sd_size
        self.partlabel = partlabel
        self.skip_provision = skip_provision
        self.manifest = {}
        self.state_path = self.work / "state.json"
        self.state = self._load_state()

    def _load_state(self):
        if self.state_path.is_file():
            try:
                return json.loads(self.state_path.read_text(encoding="utf-8"))
            except Exception:
                return {}
        return {}

    def save_state(self, **updates):
        self.state.update(updates)
        if self.dry:
            return
        self.work.mkdir(parents=True, exist_ok=True)
        self.state_path.write_text(json.dumps(self.state, indent=2) + "\n", encoding="utf-8")

    def say(self, msg=""):
        print(msg, flush=True)

    def head(self, title):
        print(f"\n=== {title} ===", flush=True)

    def warn(self, msg):
        print(f"!! {msg}", file=sys.stderr, flush=True)

    def ask(self, prompt, default=""):
        if self.dry:
            self.say(f"  [dry-run] {prompt} -> {default}")
            return default
        ans = input(f"{prompt} [{default}]: ").strip()
        return ans or default

    def yesno(self, prompt, default=False):
        if self.dry:
            self.say(f"  [dry-run] {prompt} -> yes")
            return True
        hint = "Y/n" if default else "y/N"
        ans = input(f"{prompt} [{hint}]: ").strip().lower()
        if not ans:
            return default
        return ans in ("y", "yes")

    def confirm_word(self, word, warning):
        self.warn(warning)
        if self.dry:
            self.say(f"  [dry-run] would require typing: {word}")
            return True
        ans = input(f"Type {word} to proceed (anything else aborts): ").strip()
        if ans != word:
            self.say("  aborted, nothing written.")
            return False
        return True

    def _adb_cmd(self, *args):
        cmd = [self.adb]
        if self.serial:
            cmd += ["-s", self.serial]
        cmd.extend(str(a) for a in args)
        return cmd

    def adb_run(self, *args, check=True, capture=True):
        cmd = self._adb_cmd(*args)
        if self.dry:
            self.say("  [dry-run] " + " ".join(cmd))
            return ""
        r = subprocess.run(cmd, capture_output=capture, text=True, encoding="utf-8", errors="replace")
        if check and r.returncode != 0:
            raise RuntimeError(f"adb failed ({r.returncode}): {' '.join(cmd)}\n{r.stderr.strip()}")
        return (r.stdout or "").replace("\r", "").strip() if capture else ""

    def su(self, script, check=True):
        # Use double-quoted su -c via stdin to avoid single-quote escaping pitfalls
        cmd = self._adb_cmd("shell", "su")
        if self.dry:
            self.say(f"  [dry-run] adb shell su <<'EOF'\n    {script.replace(chr(10), chr(10) + '    ')}\n  EOF")
            return ""
        r = subprocess.run(
            cmd,
            input=script.rstrip("\n") + "\nexit\n",
            capture_output=True,
            text=True,
            encoding="utf-8",
            errors="replace",
        )
        out = (r.stdout or "").replace("\r", "").strip()
        if check and r.returncode != 0:
            raise RuntimeError(f"su command failed ({r.returncode}):\n{script}\nstdout: {out}\nstderr: {r.stderr.strip()}")
        return out

    # ---- Step 1: verify -----------------------------------------------------
    def step_verify(self):
        self.head("1/8 verify: checking bundle manifest.json & SHA256SUMS")
        mpath = self.bundle / "manifest.json"
        spath = self.bundle / "SHA256SUMS"
        if not mpath.is_file():
            raise RuntimeError(f"manifest.json not found in {self.bundle}")
        if not spath.is_file():
            raise RuntimeError(f"SHA256SUMS not found in {self.bundle}")
        self.manifest = json.loads(mpath.read_text(encoding="utf-8"))
        if self.manifest.get("device") != "TB323FU":
            raise RuntimeError(f"unexpected bundle device: {self.manifest.get('device')}")

        self.say(f"  bundle   : {self.bundle}")
        self.say(f"  profile  : {self.manifest['profile']} ({self.manifest['version']})")
        self.say(f"  kernel   : {self.manifest['kernel']['release']} ({self.manifest['kernel']['file']})")
        rf = self.manifest["rootfs"]
        self.say(f"  rootfs   : {rf['file']} ({fmt_bytes(rf['compressed_bytes'])} compressed / {fmt_bytes(rf['raw_bytes'])} raw)")
        self.say(f"  firmware : {'bundled (personal)' if self.manifest['firmware_bundled'] else 'extracted from target Android /vendor at flash time (public)'}")

        if self.dry:
            self.say("  [dry-run] skipping full multi-GB sha256 verification (checking file presence)")
            for req in (rf["file"], self.manifest["kernel"]["file"], "tools/boot-repack-kernel.py"):
                if not (self.bundle / req).exists():
                    self.say(f"  [dry-run] note: payload file not present yet: {req}")
            return

        for line in spath.read_text(encoding="utf-8").splitlines():
            line = line.strip()
            if not line:
                continue
            want, rel = line.split(None, 1)
            rel = rel.lstrip("*")
            fp = self.bundle / rel
            if not fp.is_file():
                raise RuntimeError(f"missing file from SHA256SUMS: {rel}")
            self.say(f"  verifying {rel} ...")
            got = sha256_file(fp)
            if got != want:
                raise RuntimeError(f"SHA-256 mismatch for {rel}: expected {want}, got {got}")
        self.say("  all bundle checksums OK.")

    # ---- Step 2: tablet -----------------------------------------------------
    def step_tablet(self):
        self.head("2/8 tablet: checking rooted TB323FU on USB (Android)")
        if self.dry:
            self.say("  [dry-run] adb get-state, ro.product.model=TB323FU, slot=_a, su uid=0, battery >= 50%")
            return
        state = self.adb_run("get-state", check=False)
        if state != "device":
            raise RuntimeError(
                f"no tablet in adb 'device' state (got {state!r}). Boot into Android, enable USB debugging, "
                "connect a USB-C data cable, and accept the RSA prompt."
            )
        model = self.adb_run("shell", "getprop", "ro.product.model")
        slot = self.adb_run("shell", "getprop", "ro.boot.slot_suffix")
        vb = self.adb_run("shell", "getprop", "ro.boot.verifiedbootstate")
        self.say(f"  model={model}  slot={slot}  verifiedboot={vb}")
        if "TB323FU" not in model:
            raise RuntimeError(f"refusing to flash non-TB323FU device: {model!r}")
        if slot != "_a":
            raise RuntimeError(f"expected Android slot _a, got {slot!r}")

        uid_out = self.su("id")
        if "uid=0" not in uid_out:
            raise RuntimeError("KernelSU root not granted to Shell. Open KernelSU -> Superuser -> allow Shell.")
        self.say("  root: OK (uid=0)")

        bat = self.adb_run("shell", "dumpsys", "battery", check=False)
        m = re.search(r"^\s*level:\s*(\d+)", bat, re.M)
        if m:
            lvl = int(m.group(1))
            self.say(f"  battery: {lvl}%")
            if lvl < 50:
                self.warn("battery is below 50%; charge the tablet before flashing.")
                if not self.yesno("continue anyway?"):
                    raise RuntimeError("stopped due to low battery")

        if not self.state.get("edl_confirmed"):
            if not self.yesno("Confirm you already have a working EDL backup of this tablet stored off this PC?"):
                raise RuntimeError("make an EDL backup before flashing Linux.")
            self.save_state(edl_confirmed=True)

    # ---- Step 3: wayback ----------------------------------------------------
    def step_wayback(self):
        self.head("3/8 wayback: verifying Android fallback in boot_b & pulling stock-boot.img")
        if self.dry:
            self.save_state(android_sha="0" * 64)
            self.say("  [dry-run] verify boot_a vs boot_b, optionally copy boot_a -> boot_b, pull stock-boot.img")
            return
        sha_a = self.su("sha256sum /dev/block/by-name/boot_a").split()[0]
        sha_b = self.su("sha256sum /dev/block/by-name/boot_b").split()[0]
        self.say(f"  boot_a = {sha_a}")
        self.say(f"  boot_b = {sha_b}")
        if len(sha_a) != 64 or len(sha_b) != 64:
            raise RuntimeError("could not hash boot_a/boot_b")

        if sha_a != sha_b:
            self.say("  boot_b differs from currently running Android boot_a.")
            if not self.confirm_word(
                "WRITE BOOT_B",
                "This copies running Android boot_a -> boot_b (never booted; preserves 10s VolUp+VolDown rescue).",
            ):
                raise RuntimeError("aborted at wayback")
            self.su("dd if=/dev/block/by-name/boot_a of=/dev/block/by-name/boot_b bs=1048576 conv=fsync && sync")
            sha_b = self.su("sha256sum /dev/block/by-name/boot_b").split()[0]
            if sha_b != sha_a:
                raise RuntimeError("boot_b readback mismatch after copy")
            self.say("  boot_b updated and verified.")
        else:
            self.say("  boot_b already matches Android boot_a.")

        self.work.mkdir(parents=True, exist_ok=True)
        stock = self.work / "stock-boot.img"
        if not stock.is_file() or sha256_file(stock) != sha_b:
            self.su(f"dd if=/dev/block/by-name/boot_b of={ANDROID_TMP}/stock-boot.img bs=1048576 && chmod 644 {ANDROID_TMP}/stock-boot.img")
            self.adb_run("pull", f"{ANDROID_TMP}/stock-boot.img", str(stock), capture=False)
            self.su(f"rm -f {ANDROID_TMP}/stock-boot.img")
            if sha256_file(stock) != sha_b:
                raise RuntimeError("pulled stock-boot.img does not match boot_b sha256")
        self.save_state(android_sha=sha_b)
        self.say(f"  saved stock-boot.img ({fmt_bytes(stock.stat().st_size)}) -> {stock}")

    # ---- Step 4: bootimg ----------------------------------------------------
    def step_bootimg(self):
        self.head("4/8 bootimg: repacking release kernel into YOUR stock-boot.img")
        stock = self.work / "stock-boot.img"
        kernel = self.bundle / self.manifest["kernel"]["file"]
        out_boot = self.work / "linux-boot.img"
        repack = self.bundle / "tools" / "boot-repack-kernel.py"
        if self.dry:
            self.say(f"  [dry-run] {sys.executable} {repack} {stock} {kernel} {out_boot}")
            self.save_state(linux_boot_sha="1" * 64)
            return
        if not stock.is_file() or sha256_file(stock) != self.state.get("android_sha"):
            raise RuntimeError("stock-boot.img missing or does not match boot_b; re-run wayback step")
        r = subprocess.run([sys.executable, str(repack), str(stock), str(kernel), str(out_boot)], check=True)
        assert r.returncode == 0
        lsha = sha256_file(out_boot)
        self.save_state(linux_boot_sha=lsha)
        self.say(f"  built {out_boot}  sha256={lsha}")

    # ---- Step 5: partition --------------------------------------------------
    def step_partition(self):
        self.head("5/8 partition: selecting and preparing target Linux root partition")
        target = self.target or self.state.get("target")
        if not target:
            target = self.ask("Target storage ('sd' for microSD card, 'ufs' for existing internal baldur-root)", "sd").lower()
        if target not in ("sd", "ufs"):
            raise RuntimeError(f"invalid target: {target!r} (want 'sd' or 'ufs')")
        self.save_state(target=target)
        raw_bytes = self.manifest["rootfs"]["raw_bytes"]

        if target == "ufs":
            label = self.partlabel or "baldur-root"
            if label in FORBIDDEN_UFS_LABELS or not (label == "baldur-root" or label.startswith("tb323fu-")):
                raise RuntimeError(f"refusing unsafe UFS partition label {label!r} (only baldur-root or tb323fu-* allowed)")
            if self.dry:
                self.say(f"  [dry-run] locate UFS PARTNAME={label}, verify size >= {fmt_bytes(raw_bytes)}")
                self.save_state(part_dev="/dev/block/sda15", part_bytes=raw_bytes * 2, partlabel=label)
                return
            probe = self.su(
                f'for u in /sys/block/sd*/sd*/uevent; do '
                f'  grep -qx "PARTNAME={label}" "$u" 2>/dev/null && '
                f'  d=$(sed -n "s/^DEVNAME=//p" "$u") && '
                f'  s=$(cat "${{u%/uevent}}/size") && echo "$d $s"; '
                f'done'
            )
            if not probe:
                raise RuntimeError(
                    f"no UFS partition with PARTNAME={label} found. Internal UFS flashing requires an already "
                    "created baldur-root partition; for a fresh install without touching UFS GPT, use --target sd."
                )
            dev_name, sec_str = probe.splitlines()[0].split()
            part_bytes = int(sec_str) * 512
            if part_bytes < raw_bytes:
                raise RuntimeError(f"/dev/block/{dev_name} ({fmt_bytes(part_bytes)}) is smaller than rootfs ({fmt_bytes(raw_bytes)})")
            self.save_state(part_dev=f"/dev/block/{dev_name}", part_bytes=part_bytes, partlabel=label)
            self.say(f"  using UFS partition /dev/block/{dev_name} ({label}, {fmt_bytes(part_bytes)})")
            return

        # target == "sd"
        label = self.partlabel or "baldur-root-sd"
        if self.dry:
            head, tail, first_lba, last_lba = build_gpt_images(250085376, parse_size(self.sd_size or "64G"), label)
            self.say(f"  [dry-run] microSD GPT built cleanly: head={len(head)}B tail={len(tail)}B sectors={last_lba-first_lba+1}")
            self.save_state(part_dev="/dev/block/mmcblk1p1", part_bytes=(last_lba - first_lba + 1) * 512, partlabel=label)
            return

        sd_info = self.su(
            'for b in /sys/block/mmcblk*; do '
            '  [ "$(cat "$b/device/type" 2>/dev/null)" = "SD" ] && '
            '  echo "${b##*/} $(cat "$b/size") $(cat "$b/queue/logical_block_size")"; '
            'done'
        )
        if not sd_info:
            raise RuntimeError("no microSD card detected on tablet")
        sd_dev, n_sec_s, lbs_s = sd_info.splitlines()[0].split()
        n_sec, lbs = int(n_sec_s), int(lbs_s)
        if lbs != 512:
            raise RuntimeError(f"unsupported SD logical sector size: {lbs} (need 512)")
        self.say(f"  detected microSD /dev/block/{sd_dev}: {fmt_bytes(n_sec * 512)} ({n_sec} sectors)")

        existing = self.su(
            f'for u in /sys/block/{sd_dev}/{sd_dev}p*/uevent; do '
            f'  grep -qx "PARTNAME={label}" "$u" 2>/dev/null && '
            f'  d=$(sed -n "s/^DEVNAME=//p" "$u") && '
            f'  s=$(cat "${{u%/uevent}}/size") && echo "$d $s"; '
            f'done'
        )
        if existing:
            dev_name, sec_s = existing.splitlines()[0].split()
            pbytes = int(sec_s) * 512
            self.say(f"  existing partition /dev/block/{dev_name} ({label}, {fmt_bytes(pbytes)}) found.")
            if pbytes >= raw_bytes and not self.yesno("Repartition card anyway (ERASES ENTIRE CARD)?", default=False):
                self.save_state(part_dev=f"/dev/block/{dev_name}", part_bytes=pbytes, partlabel=label)
                return

        default_sz = "64G" if n_sec * 512 > 100 * 1024**3 else "0"
        sz_str = self.sd_size or self.ask(f"Partition size for {label} (e.g. 64G; 0 = whole card)", default_sz)
        sz_bytes = parse_size(sz_str)
        if sz_bytes != 0 and sz_bytes < max(raw_bytes + 2 * 1024**3, 16 * 1024**3):
            raise RuntimeError(f"partition size {sz_str} too small (need at least {fmt_bytes(max(raw_bytes + 2*1024**3, 16*1024**3))})")

        head, tail, first_lba, last_lba = build_gpt_images(n_sec, sz_bytes, label)
        pbytes = (last_lba - first_lba + 1) * 512
        if not self.confirm_word(
            "ERASE",
            f"EVERYTHING on microSD /dev/block/{sd_dev} ({fmt_bytes(n_sec * 512)}) WILL BE ERASED and repartitioned as {label} ({fmt_bytes(pbytes)})!",
        ):
            raise RuntimeError("aborted at partition step")

        self.work.mkdir(parents=True, exist_ok=True)
        head_p, tail_p = self.work / "gpt-head.bin", self.work / "gpt-tail.bin"
        head_p.write_bytes(head)
        tail_p.write_bytes(tail)
        self.adb_run("push", str(head_p), f"{ANDROID_TMP}/gpt-head.bin", capture=False)
        self.adb_run("push", str(tail_p), f"{ANDROID_TMP}/gpt-tail.bin", capture=False)

        out = self.su(f"""
set -e
D=/dev/block/{sd_dev}
[ "$(cat /sys/block/{sd_dev}/size)" = "{n_sec}" ] || {{ echo "card changed"; exit 1; }}
for v in $(sm list-volumes public 2>/dev/null | grep -o 'public:179,[0-9]*'); do sm unmount "$v" || true; done
sleep 1
if grep -q -e "^$D" -e 'vold/public:179' /proc/mounts; then echo "card still mounted"; exit 1; fi
dd if={ANDROID_TMP}/gpt-head.bin of="$D" bs=512 conv=fsync
dd if={ANDROID_TMP}/gpt-tail.bin of="$D" bs=512 seek={n_sec - 33} conv=fsync
blockdev --rereadpt "$D"
sleep 2
rm -f {ANDROID_TMP}/gpt-head.bin {ANDROID_TMP}/gpt-tail.bin
cat /sys/block/{sd_dev}/{sd_dev}p1/size
grep '^PARTNAME=' /sys/block/{sd_dev}/{sd_dev}p1/uevent
""")
        self.say("  " + out.replace("\n", "\n  "))
        if f"PARTNAME={label}" not in out:
            raise RuntimeError("new SD partition did not appear after GPT write")
        self.save_state(part_dev=f"/dev/block/{sd_dev}p1", part_bytes=pbytes, partlabel=label)
        self.say(f"  created /dev/block/{sd_dev}p1 ({label}, {fmt_bytes(pbytes)})")

    # ---- Step 6: write ------------------------------------------------------
    def step_write(self):
        self.head("6/8 write: pushing rootfs image, flashing partition & verifying SHA-256")
        part = self.state.get("part_dev")
        if not part:
            raise RuntimeError("target partition unknown (run partition step first)")
        rf = self.manifest["rootfs"]
        rfile = self.bundle / rf["file"]
        raw_bytes = rf["raw_bytes"]
        raw_sha = rf["raw_sha256"]
        comp_sha = rf["compressed_sha256"]
        comp_bytes = rf["compressed_bytes"]
        comp_type = rf["compression"]

        if not self.dry and self.state.get("written_sha") == raw_sha and self.state.get("written_part") == part:
            self.say("  this rootfs image is already written and verified on target partition.")
            return

        if not self.confirm_word(
            "WRITE",
            f"This OVERWRITES {part} ({self.state.get('partlabel')}) with {fmt_bytes(raw_bytes)} Linux rootfs!",
        ):
            raise RuntimeError("aborted at write step")

        if self.dry:
            self.say(f"  [dry-run] adb push {rfile} {ANDROID_TMP}/y700-rootfs.img.{comp_type}")
            self.say(f"  [dry-run] decompress -> dd of={part} bs=4194304 conv=fsync")
            self.say(f"  [dry-run] head -c {raw_bytes} {part} | sha256sum == {raw_sha[:16]}...")
            self.save_state(written_sha=raw_sha, written_part=part)
            return

        free_kb = int(self.adb_run("shell", "df", "-k", "/data").splitlines()[-1].split()[3])
        if free_kb * 1024 < comp_bytes + 1024**3:
            raise RuntimeError(f"not enough free space on Android /data (free {fmt_bytes(free_kb * 1024)}, need {fmt_bytes(comp_bytes + 1024**3)})")

        remote = f"{ANDROID_TMP}/y700-rootfs.img.{comp_type}"
        self.say(f"  1) pushing {rf['file']} ({fmt_bytes(comp_bytes)}) to tablet ...")
        self.adb_run("push", str(rfile), remote, capture=False)
        got_c = self.su(f"sha256sum {remote}").split()[0]
        if got_c != comp_sha:
            raise RuntimeError(f"transferred archive corrupted: expected {comp_sha}, got {got_c}")

        if comp_type == "gz":
            decomp = f"zcat {remote}"
        elif comp_type == "zst":
            decomp = f"zstd -dc {remote}"
        else:
            raise RuntimeError(f"unsupported compression: {comp_type}")

        self.say(f"  2) unpacking into {part} (several minutes) ...")
        out = self.su(f"set -o pipefail; {decomp} | dd of={part} bs=4194304 conv=fsync 2>&1 | tail -n 3")
        self.say("  " + out.replace("\n", "\n  "))

        self.say("  3) reading back and verifying raw SHA-256 ...")
        got_r = self.su(f"head -c {raw_bytes} {part} | sha256sum").split()[0]
        self.su(f"rm -f {remote}")
        if got_r != raw_sha:
            raise RuntimeError(f"readback SHA-256 mismatch on {part}: expected {raw_sha}, got {got_r}")
        self.save_state(written_sha=raw_sha, written_part=part)
        self.say("  rootfs write + SHA-256 verification OK.")

    # ---- Step 7: provision --------------------------------------------------
    def step_provision(self):
        self.head("7/8 provision: injecting device android-boot.sha256 (+ vendor firmware for public)")
        if self.skip_provision:
            self.say("  --skip-provision set, skipping.")
            return
        part = self.state.get("part_dev")
        android_sha = self.state.get("android_sha")
        need_fw = not self.manifest.get("firmware_bundled", False)
        if not part or not android_sha:
            raise RuntimeError("missing part_dev or android_sha from earlier steps")

        if self.dry:
            self.say(f"  [dry-run] mount -t ext4 {part} {ANDROID_TMP}/y700-mnt")
            self.say(f"  [dry-run] write {android_sha[:16]}... -> <mnt>/etc/tb323fu/android-boot.sha256")
            if need_fw:
                self.say("  [dry-run] push firmware/extract-on-device.sh + manifest.tsv, extract Android /vendor firmware -> <mnt>/usr/lib/firmware/")
            self.say("  [dry-run] sync && umount")
            return

        if need_fw:
            self.su(f"rm -rf {ANDROID_TMP}/y700-fw-tools {ANDROID_TMP}/y700-fw-out && mkdir -p {ANDROID_TMP}/y700-fw-tools")
            for name in ("extract-on-device.sh", "manifest.tsv", "LENOVO-TB323FU-tplg.bin"):
                src = self.bundle / "firmware" / name
                if not src.is_file():
                    raise RuntimeError(f"missing bundle firmware helper: firmware/{name}")
                self.adb_run("push", str(src), f"{ANDROID_TMP}/y700-fw-tools/{name}", capture=False)
            self.say("  extracting Qualcomm/Lenovo/Novatek/ath12k firmware from YOUR tablet's Android /vendor ...")
            fw_log = self.su(f"sh {ANDROID_TMP}/y700-fw-tools/extract-on-device.sh {ANDROID_TMP}/y700-fw-out")
            for line in fw_log.splitlines()[-6:]:
                self.say("    " + line)

        self.say(f"  mounting {part} on Android to inject per-device files ...")
        fw_copy = ""
        if need_fw:
            fw_copy = f"""
FW_DST="$MNT/usr/lib/firmware"
[ -d "$FW_DST" ] || FW_DST="$MNT/lib/firmware"
mkdir -p "$FW_DST/qcom/kaanapali"
cp -a {ANDROID_TMP}/y700-fw-out/lib/firmware/. "$FW_DST/"
cp -f {ANDROID_TMP}/y700-fw-tools/LENOVO-TB323FU-tplg.bin "$FW_DST/qcom/kaanapali/"
chown -R 0:0 "$FW_DST"
rm -rf {ANDROID_TMP}/y700-fw-tools {ANDROID_TMP}/y700-fw-out
"""
        self.su(f"""
set -e
MNT={ANDROID_TMP}/y700-mnt
mkdir -p "$MNT"
umount "$MNT" 2>/dev/null || true
mount -t ext4 {part} "$MNT"
trap 'sync; umount "$MNT" 2>/dev/null || true; rmdir "$MNT" 2>/dev/null || true' EXIT
mkdir -p "$MNT/etc/tb323fu"
printf '%s\\n' '{android_sha}' > "$MNT/etc/tb323fu/android-boot.sha256"
chmod 644 "$MNT/etc/tb323fu/android-boot.sha256"
chown 0:0 "$MNT/etc/tb323fu/android-boot.sha256"
{fw_copy}
sync
""")
        self.save_state(provisioned=True)
        self.say("  per-device provisioning complete (android-boot.sha256" + (" + vendor firmware" if need_fw else "") + ").")

    # ---- Step 8: boot -------------------------------------------------------
    def step_boot(self):
        self.head("8/8 boot: flashing linux-boot.img to boot_a (with boot_b rollback safety)")
        android_sha = self.state.get("android_sha")
        linux_sha = self.state.get("linux_boot_sha")
        out_boot = self.work / "linux-boot.img"
        if not android_sha or not linux_sha:
            raise RuntimeError("missing wayback/bootimg state")

        self.say("  Emergency back-to-Android: hold Volume Up + Volume Down together for 10 seconds.")
        if not self.confirm_word(
            "FLASH BOOT_A",
            "This writes linux-boot.img to boot_a (Android stays safe in boot_b).",
        ):
            raise RuntimeError("aborted at boot step")

        if self.dry:
            self.say(f"  [dry-run] verify boot_b == {android_sha[:16]}..., push {out_boot}, dd -> boot_a, readback verify")
            self.say("  [dry-run] prompt to adb reboot into Linux")
            return

        bb = self.su("sha256sum /dev/block/by-name/boot_b").split()[0]
        if bb != android_sha:
            raise RuntimeError("boot_b changed since wayback step — refusing to write boot_a!")
        if not out_boot.is_file() or sha256_file(out_boot) != linux_sha:
            raise RuntimeError("linux-boot.img missing or modified; re-run bootimg step")

        remote_boot = f"{ANDROID_TMP}/linux-boot.img"
        self.adb_run("push", str(out_boot), remote_boot, capture=False)
        if self.su(f"sha256sum {remote_boot}").split()[0] != linux_sha:
            raise RuntimeError("pushed linux-boot.img hash mismatch")

        # Also stage for Switch-to-Linux KernelSU module if /data/adb exists
        self.su(f"if [ -d /data/adb ]; then mkdir -p /data/adb/tb323fu && cp -f {remote_boot} /data/adb/tb323fu/linux.img && printf '%s\\n' '{linux_sha}' > /data/adb/tb323fu/linux.img.sha256; fi")

        got = self.su(f"dd if={remote_boot} of=/dev/block/by-name/boot_a bs=1048576 conv=fsync && sync && sha256sum /dev/block/by-name/boot_a").split()[0]
        self.su(f"rm -f {remote_boot}")
        if got != linux_sha:
            self.warn("boot_a readback mismatch! Auto-restoring Android from boot_b ...")
            restored = self.su("dd if=/dev/block/by-name/boot_b of=/dev/block/by-name/boot_a bs=1048576 conv=fsync && sync && sha256sum /dev/block/by-name/boot_a").split()[0]
            if restored == android_sha:
                raise RuntimeError("boot_a write failed; Android was safely restored from boot_b. Do NOT panic.")
            raise RuntimeError("CRITICAL: boot_a restore failed — do NOT reboot; recover via EDL!")

        self.save_state(boot_written=linux_sha)
        self.say(f"  boot_a = Linux ({linux_sha[:16]}...) verified!")
        user = self.manifest.get("default_user", "y700")
        pwd = self.manifest.get("default_password")
        self.say("\nFirst-boot tips:")
        self.say("  - First boot automatically expands rootfs & generates unique machine-id/MAC/SSH keys.")
        self.say(f"  - Default user: {user}" + (f"  password: {pwd} (change with `passwd` after login)" if pwd else ""))
        self.say("  - Double-tap-to-wake (DT2W) is enabled by default (toggle in Control Center).")
        self.say("  - Return to Android anytime: Control Center / `y700-to-android`, OR hold VolUp+VolDown for 10 s.")
        if self.yesno("Reboot tablet into Linux now?", default=True):
            self.adb_run("reboot", capture=False)

    def run(self, steps):
        for s in steps:
            getattr(self, f"step_{s}")()


def main():
    ap = argparse.ArgumentParser(description="One-click flasher for Y700 Gen 5 (TB323FU) Linux bundles.")
    ap.add_argument("bundle", nargs="?", default=str(Path(__file__).resolve().parent),
                    help="Path to extracted release bundle directory (default: directory containing flash.py)")
    ap.add_argument("--target", choices=("sd", "ufs"), default=None, help="Target storage: microSD or internal UFS")
    ap.add_argument("--sd-size", default=None, help="microSD Linux partition size (e.g. 64G or 0 for whole card)")
    ap.add_argument("--partlabel", default=None, help="Override GPT partition label")
    ap.add_argument("--adb", default=None, help="Explicit path to adb / adb.exe")
    ap.add_argument("--serial", default=os.environ.get("ANDROID_SERIAL"), help="ADB device serial")
    ap.add_argument("--work", default=None, help="Working directory for stock-boot.img / state.json")
    ap.add_argument("--step", action="append", choices=ALL_STEPS, help="Run only specific step(s)")
    ap.add_argument("--skip-provision", action="store_true", help="Skip Android ext4 mount/injection step")
    ap.add_argument("--dry-run", "-n", action="store_true", help="Print actions without touching any device")
    args = ap.parse_args()

    bundle_dir = Path(args.bundle).resolve()
    work_dir = Path(args.work) if args.work else (bundle_dir / ".flash-work")
    try:
        adb_path = "adb" if args.dry_run and not args.adb else find_adb(args.adb)
    except FileNotFoundError as e:
        if args.dry_run:
            adb_path = "adb"
        else:
            sys.exit(f"ERROR: {e}")

    steps = tuple(args.step) if args.step else ALL_STEPS
    # Ensure manifest is always loaded when running sub-steps
    if "verify" not in steps:
        steps = ("verify",) + steps

    flasher = Flasher(
        bundle_dir=bundle_dir,
        work_dir=work_dir,
        adb_path=adb_path,
        serial=args.serial,
        dry_run=args.dry_run,
        target=args.target,
        sd_size=args.sd_size,
        partlabel=args.partlabel,
        skip_provision=args.skip_provision,
    )
    try:
        flasher.run(steps)
    except KeyboardInterrupt:
        sys.exit("\nInterrupted.")
    except Exception as e:
        sys.exit(f"\nERROR: {e}")


if __name__ == "__main__":
    main()
