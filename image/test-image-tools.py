#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""test-image-tools.py -- offline unit tests for image/scrub-audit.py and
image/flash.py (no tablet, no root, no network required).

Run: python -X utf8 -I image/test-image-tools.py
"""
import importlib.machinery
import importlib.util
import json
import os
import struct
import subprocess
import sys
import tempfile
import zlib
from pathlib import Path

HERE = Path(__file__).resolve().parent


def load_mod(name, path):
    loader = importlib.machinery.SourceFileLoader(name, str(path))
    spec = importlib.util.spec_from_loader(name, loader)
    mod = importlib.util.module_from_spec(spec)
    loader.exec_module(mod)
    return mod


scrub = load_mod("scrub_audit", HERE / "scrub-audit.py")
flash = load_mod("y700_flash", HERE / "flash.py")

FAILS = []


def check(name, cond, detail=""):
    if cond:
        print(f"PASS {name}")
    else:
        print(f"FAIL {name}" + (f"  -- {detail}" if detail else ""))
        FAILS.append(name)


def try_symlink(target, link_path):
    try:
        os.symlink(target, link_path)
        return True
    except OSError:
        return False


def make_clean_root(base: Path, profile: str):
    user = "y700" if profile == "public" else "user"
    files = {
        "sbin/init": "binary-init",
        "etc/machine-id": "",
        "etc/fstab": "UUID=11111111-2222-3333-4444-555555555555\t/\text4\tdefaults,noatime\t0\t1\n",
        "etc/passwd": f"root:x:0:0:root:/root:/bin/bash\n{user}:x:1000:1000::/home/{user}:/bin/bash\n",
        "etc/sddm.conf.d/" + ("90-y700-autologin.conf" if profile == "public" else "90-user.conf"): f"[Autologin]\nUser={user}\n",
        "usr/local/sbin/y700-firstboot": "#!/bin/bash\nexit 0\n",
        "etc/systemd/system/y700-firstboot.service": "[Unit]\nDescription=test\n",
        "usr/lib/firmware/qcom/kaanapali/LENOVO-TB323FU-tplg.bin": "TPLG",
        f"home/{user}/.config/systemd/user/y700-shellbar.service": "[Unit]\nDescription=shellbar\n",
        f"home/{user}/.config/systemd/user/y700-control-center.service": "[Unit]\nDescription=cc\n",
        f"home/{user}/.config/kwinrc": "[Plugins]\ny700-stageEnabled=true\n",
    }
    if profile == "personal":
        files["usr/lib/firmware/novatek/novatek_ts_fw.bin"] = "FW"
        files["root/.ssh/authorized_keys"] = "ssh-" + "ed25519 " + "AAAAC3NzaC1lZDI1NTE5AAAAITestDummyKeyOnlyForUnitTests test@host\n"
    for rel, content in files.items():
        p = base / rel
        p.parent.mkdir(parents=True, exist_ok=True)
        p.write_text(content, encoding="utf-8")

    # Enable firstboot & user wants (relative links; fallback stub file on Windows without symlink privilege)
    wants = base / "etc/systemd/system/multi-user.target.wants"
    wants.mkdir(parents=True, exist_ok=True)
    if not try_symlink("../y700-firstboot.service", wants / "y700-firstboot.service"):
        (wants / "y700-firstboot.service").write_text("", encoding="utf-8")

    uwants = base / f"home/{user}/.config/systemd/user/graphical-session.target.wants"
    uwants.mkdir(parents=True, exist_ok=True)
    if not try_symlink("../y700-shellbar.service", uwants / "y700-shellbar.service"):
        (uwants / "y700-shellbar.service").write_text("", encoding="utf-8")


def test_scrub_audit():
    with tempfile.TemporaryDirectory(prefix="y700-scrub-test-") as td:
        tmp = Path(td)

        # 1. Clean public root -> 0 findings
        pub = tmp / "pub-clean"
        make_clean_root(pub, "public")
        f = scrub.audit(str(pub), "public")
        check("scrub: clean public root passes", len(f) == 0, f)

        # 2. Clean personal root (with fw + authorized_keys) -> 0 findings
        pers = tmp / "pers-clean"
        make_clean_root(pers, "personal")
        f = scrub.audit(str(pers), "personal")
        check("scrub: clean personal root passes", len(f) == 0, f)

        # 3. Leak tests on public root
        leaks = [
            ("netplan-wifi", "etc/netplan/90-NM-1234.yaml", "network:\n  wifis: {}\n"),
            ("vendor-fw", "usr/lib/firmware/novatek/novatek_ts_fw.bin", "BLOB"),
            ("machine-id", "etc/machine-id", "0123456789abcdef0123456789abcdef\n"),
            ("android-hash", "etc/tb323fu/android-boot.sha256", "a" * 64 + "\n"),
            ("carplay-cert", "var/lib/y700/carplay-auth/identity.pk8", "KEY"),
            ("proxy-sub", "etc/y700-proxy/subscription.url", "https://example.invalid\n"),
            ("legacy-user-content", "home/y700/.config/kwinrc", "Image=/home/user/a.png\n"),
            ("ssh-pubkey-public", "root/.ssh/authorized_keys", "ssh-" + "ed25519 " + "AAAAC3NzaC1lZDI1NTE5AAAAITestDummyKeyOnlyForUnitTests x\n"),
            ("private-key", "home/y700/.config/leak.pem", "-----BEGIN " + "OPENSSH PRIVATE KEY-----\nxxx\n"),
            ("rime-userdb", "home/y700/.local/share/fcitx5/rime/installation.yaml", "installation_id: test\n"),
            ("fstab-partlabel", "etc/fstab", "PARTLABEL=baldur-root / ext4 defaults 0 1\n"),
        ]
        for label, rel, content in leaks:
            d = tmp / f"leak-{label}"
            make_clean_root(d, "public")
            p = d / rel
            p.parent.mkdir(parents=True, exist_ok=True)
            p.write_text(content, encoding="utf-8")
            hits = scrub.audit(str(d), "public")
            check(f"scrub: catches {label}", len(hits) > 0, f"missed {rel}")

        # 4. Broken symlink in user systemd wants (when OS allows symlinks)
        d = tmp / "broken-link"
        make_clean_root(d, "public")
        if try_symlink("../does-not-exist.service", d / "home/y700/.config/systemd/user/graphical-session.target.wants/bad.service"):
            hits = scrub.audit(str(d), "public")
            check("scrub: catches broken user systemd symlink", any("broken user systemd symlink" in h for h in hits), hits)
        else:
            print("SKIP scrub: broken-symlink check (OS lacks symlink privilege; covered on Linux/tablet)")


def verify_gpt_header(hdr_bytes, entries_bytes, expect_cur, expect_bak, expect_ent_lba, expect_label):
    assert len(hdr_bytes) == 512
    sig, rev, hsz, hcrc, rsv, cur, bak, fu, lu, dguid, elba, nent, esz, ecrc = struct.unpack_from("<8sIIIIQQQQ16sQIII", hdr_bytes, 0)
    assert sig == b"EFI PART"
    assert rev == 0x00010000 and hsz == 92 and rsv == 0
    assert cur == expect_cur and bak == expect_bak and elba == expect_ent_lba
    assert nent == 128 and esz == 128
    assert ecrc == (zlib.crc32(entries_bytes) & 0xFFFFFFFF)
    zeroed = bytearray(hdr_bytes[:92])
    struct.pack_into("<I", zeroed, 16, 0)
    assert hcrc == (zlib.crc32(zeroed) & 0xFFFFFFFF)

    tguid, pguid, flba, llba, attrs, name_raw = struct.unpack_from("<16s16sQQQ72s", entries_bytes, 0)
    assert tguid == flash.LINUX_FS_TYPE_GUID.bytes_le
    name = name_raw.decode("utf-16-le").rstrip("\x00")
    assert name == expect_label, f"got {name!r}"
    assert flba == 2048 and llba <= lu and llba > flba


def test_gpt_builder():
    total = 250085376  # ~128 GB microSD
    head, tail, flba, llba = flash.build_gpt_images(total, flash.parse_size("64G"), "baldur-root-sd")
    check("gpt(64G): head=34*512 and tail=33*512", len(head) == 34 * 512 and len(tail) == 33 * 512)
    check("gpt(64G): protective MBR signature 0x55AA & type 0xEE", head[510:512] == b"\x55\xAA" and head[446 + 4] == 0xEE)
    check("gpt(64G): 1 MiB aligned & 64 GiB span", flba == 2048 and (llba - flba + 1) * 512 == 64 * 1024**3)
    primary_hdr, primary_ents = head[512:1024], head[1024:]
    backup_ents, backup_hdr = tail[:16384], tail[16384:]
    check("gpt(64G): primary & backup entries byte-identical", primary_ents == backup_ents)
    verify_gpt_header(primary_hdr, primary_ents, 1, total - 1, 2, "baldur-root-sd")
    verify_gpt_header(backup_hdr, backup_ents, total - 1, 1, total - 33, "baldur-root-sd")
    check("gpt(64G): primary & backup header CRCs & fields valid", True)

    # Whole card mode (0)
    head2, tail2, flba2, llba2 = flash.build_gpt_images(total, 0, "baldur-root-sd")
    check("gpt(whole): spans to last_usable (total-34)", flba2 == 2048 and llba2 == total - 34)
    verify_gpt_header(head2[512:1024], head2[1024:], 1, total - 1, 2, "baldur-root-sd")
    verify_gpt_header(tail2[16384:], tail2[:16384], total - 1, 1, total - 33, "baldur-root-sd")
    check("gpt(whole): headers & CRCs valid", True)


def test_flash_dry_run_and_guards():
    with tempfile.TemporaryDirectory(prefix="y700-flash-test-") as td:
        b = Path(td) / "bundle"
        (b / "tools").mkdir(parents=True)
        (b / "firmware").mkdir(parents=True)
        manifest = {
            "schema_version": 1,
            "device": "TB323FU",
            "profile": "public",
            "version": "20261201-y28",
            "kernel": {"release": "7.3.0-tb323fu-t52-y28", "file": "Image-t52-y28-release.gz", "sha256": "0" * 64},
            "rootfs": {
                "file": "rootfs.img.gz",
                "compression": "gz",
                "raw_bytes": 8 * 1024**3,
                "raw_sha256": "a" * 64,
                "compressed_bytes": 3 * 1024**3,
                "compressed_sha256": "b" * 64,
                "ext4_uuid": "11111111-2222-3333-4444-555555555555",
            },
            "firmware_bundled": False,
            "default_user": "y700",
            "default_password": "y700",
        }
        (b / "manifest.json").write_text(json.dumps(manifest), encoding="utf-8")
        (b / "SHA256SUMS").write_text("", encoding="utf-8")

        for tgt in ("sd", "ufs"):
            r = subprocess.run(
                [sys.executable, str(HERE / "flash.py"), str(b), "--target", tgt, "--dry-run"],
                capture_output=True, text=True, encoding="utf-8",
            )
            check(f"flash dry-run ({tgt}) exits 0", r.returncode == 0, r.stderr)
            check(f"flash dry-run ({tgt}) mentions firmware extraction", "extract-on-device.sh" in r.stdout, r.stdout[-200:])

        # Refuse unsafe UFS labels
        for bad_label in ("userdata", "boot_a", "boot_b", "super"):
            r = subprocess.run(
                [sys.executable, str(HERE / "flash.py"), str(b), "--target", "ufs", "--partlabel", bad_label, "--dry-run"],
                capture_output=True, text=True, encoding="utf-8",
            )
            check(f"flash refuses unsafe UFS label {bad_label!r}", r.returncode != 0 and "refusing unsafe" in r.stderr, r.stderr)


def main():
    test_scrub_audit()
    test_gpt_builder()
    test_flash_dry_run_and_guards()
    if FAILS:
        print(f"\nFAILED ({len(FAILS)}): {', '.join(FAILS)}")
        return 1
    print("\nALL PASS")
    return 0


if __name__ == "__main__":
    sys.exit(main())
