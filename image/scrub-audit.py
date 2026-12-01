#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""scrub-audit.py -- mandatory privacy, credential & firmware gate for built
Y700 Gen 5 (TB323FU) rootfs images before shrinking and packing.

Usage:
    python3 scrub-audit.py <mounted_rootfs> --profile public|personal
                           [--allow-personal-secrets]
                           [--deny-regex-file FILE]

Exit code 0 = PASS (0 findings), 1 = FAIL (blocks release bundle creation).
"""
import argparse
import glob
import os
import re
import sys

# Always forbidden paths (even in personal profile unless --allow-personal-secrets)
ALWAYS_FORBIDDEN_GLOBS = [
    "etc/ssh/ssh_host_*",
    "etc/tb323fu/android-boot.sha256*",
    "etc/tb323fu/bt-address",
    "etc/systemd/network/10-tb323fu-wlan-mac.link",
    "etc/modprobe.d/tb323fu-wlan-mac.conf",
    "etc/passwd-",
    "etc/shadow-",
    "etc/group-",
    "etc/gshadow-",
    "var/lib/NetworkManager/*.lease",
    "var/lib/NetworkManager/secret_key",
    "var/lib/NetworkManager/seen-bssids",
    "var/lib/bluetooth/*",
    "var/lib/tailscale/tailscaled.state",
    "var/lib/tb323fu/linux-*.img*",
    "var/lib/tb323fu/kernel-state",
    "var/lib/tb323fu/row187-b",
    "var/lib/systemd/random-seed",
    "var/lib/y700/firstboot-done",
]

SECRET_FORBIDDEN_GLOBS = [
    "etc/netplan/90-NM-*.yaml",
    "etc/NetworkManager/system-connections/*",
    "etc/y700-proxy/subscription.url",
    "var/lib/y700/carplay-auth/*",
]

PUBLIC_ONLY_FORBIDDEN_GLOBS = [
    "home/user",
    "root/.ssh/authorized_keys",
    "home/*/.ssh/authorized_keys",
    "etc/sddm.conf.d/90-user.conf",
    "etc/sudoers.d/user",
    "etc/sudoers.d/y700-proxy",
    "etc/sudoers.d/y700-rustdesk",
    "etc/sudoers.d/99-LIVI-*",
    "opt/antigravity",
    "opt/livi-*",
    "opt/mihome-linux",
    "opt/llvm-18",
    "usr/lib/chatgpt",
    "usr/lib/claude-desktop",
    "usr/local/bin/mihomo",
    "usr/local/bin/y700-proxy",
    "usr/local/bin/y700-carplay",
    "usr/local/bin/y700-rustdesk",
    "usr/local/libexec/y700-proxy",
    "usr/local/src/*",
    "etc/NetworkManager/dispatcher.d/90-y700-prefer-6g",
    "etc/NetworkManager/dispatcher.d/90-y700-carplay-ps",
    "home/*/.local/share/fcitx5/rime/.git",
    "home/*/.local/share/fcitx5/rime/sync",
    "home/*/.local/share/fcitx5/rime/*.userdb",
    "home/*/.local/share/fcitx5/rime/installation.yaml",
    "home/*/.local/share/fcitx5/rime/user.yaml",
    "var/lib/flatpak/app/*",
]

# Allowed firmware files inside a public image (open-source / repo-built only)
PUBLIC_ALLOWED_FIRMWARE = {
    "qcom/kaanapali/LENOVO-TB323FU-tplg.bin",
}

PROPRIETARY_FW_ROOTS = ("qcom", "ath12k", "qca", "novatek", "aw882xx_acf.bin")

# Generic secret content regexes scanned in /etc, /home, /root, /usr/local/{bin,sbin,libexec}
GENERIC_SECRET_PATTERNS = [
    ("private-key", re.compile(r"-----BEGIN [A-Z0-9 ]*PRIVATE KEY-----")),
    ("github-token", re.compile(r"\bgh[pousr]_[A-Za-z0-9]{30,}")),
    ("aws-key", re.compile(r"\bAKIA[0-9A-Z]{16}\b")),
    ("api-sk-key", re.compile(r"\bsk-[A-Za-z0-9_-]{24,}")),
    ("tg-bot-token", re.compile(r"\b\d{8,10}:[A-Za-z0-9_-]{35}\b")),
    ("bili-cookie", re.compile(r"\b(SESSDATA|bili_jct)\s*[=:]\s*\S+")),
]

PUBLIC_CONTENT_PATTERNS = [
    ("ssh-pubkey", re.compile(r"\bssh-(ed25519|rsa)\s+AAAA[A-Za-z0-9+/]{20,}")),
    ("legacy-user", re.compile(r"/home/user\b")),
    ("win-user-path", re.compile(r"(C:[\\/]+Users[\\/]+me\b|/c/Users/me\b)", re.I)),
]

SCAN_DIRS = (
    "etc/sddm.conf.d",
    "etc/sudoers.d",
    "etc/netplan",
    "etc/NetworkManager",
    "etc/tb323fu",
    "etc/tmpfiles.d",
    "etc/systemd/system",
    "etc/ssh/sshd_config.d",
    "home",
    "root",
    "usr/local/bin",
    "usr/local/sbin",
    "usr/local/libexec",
    "var/lib/y700",
    "var/lib/tb323fu",
)

# Skip huge/binary files or known safe dictionary files during text scan
TEXT_SCAN_MAX_BYTES = 2 * 1024 * 1024


def norm_rel(root, path):
    return os.path.relpath(path, root).replace("\\", "/")


def is_binary_bytes(data):
    return b"\x00" in data[:8000]


def check_globs(root, patterns, label, findings):
    for pat in patterns:
        full = os.path.join(root, pat)
        for hit in sorted(glob.glob(full)):
            # Ignore empty directories for directory-wildcard patterns only if literally an empty dir
            rel = norm_rel(root, hit)
            findings.append(f"[{label}] forbidden path exists: /{rel}")


def check_public_firmware(root, findings):
    # Handle merged /usr/lib/firmware and /lib/firmware without double-reporting symlink
    fw_base = os.path.join(root, "usr", "lib", "firmware")
    if not os.path.isdir(fw_base):
        fw_base = os.path.join(root, "lib", "firmware")
    if not os.path.isdir(fw_base):
        findings.append("[integrity] firmware directory missing")
        return

    tplg = os.path.join(fw_base, "qcom", "kaanapali", "LENOVO-TB323FU-tplg.bin")
    if not os.path.isfile(tplg):
        findings.append("[integrity] missing open audio topology LENOVO-TB323FU-tplg.bin")

    for entry in PROPRIETARY_FW_ROOTS:
        p = os.path.join(fw_base, entry)
        if os.path.isfile(p) or os.path.islink(p):
            rel = norm_rel(fw_base, p)
            if rel not in PUBLIC_ALLOWED_FIRMWARE:
                findings.append(f"[firmware] proprietary blob present in public image: /usr/lib/firmware/{rel}")
        elif os.path.isdir(p):
            for dp, _, fns in os.walk(p):
                for fn in fns:
                    fp = os.path.join(dp, fn)
                    rel = norm_rel(fw_base, fp)
                    if rel not in PUBLIC_ALLOWED_FIRMWARE:
                        findings.append(f"[firmware] proprietary blob present in public image: /usr/lib/firmware/{rel}")


def check_integrity(root, profile, findings):
    # 1. /etc/machine-id must exist and be empty (0 bytes) so systemd regenerates it
    mid = os.path.join(root, "etc", "machine-id")
    if os.path.exists(mid) and os.path.getsize(mid) != 0:
        findings.append(f"[identity] /etc/machine-id is non-empty ({os.path.getsize(mid)} bytes)")

    # 2. /etc/fstab must use UUID= for universal SD/UFS bootability
    fstab = os.path.join(root, "etc", "fstab")
    if not os.path.isfile(fstab):
        findings.append("[integrity] /etc/fstab missing")
    else:
        txt = open(fstab, encoding="utf-8", errors="replace").read()
        if "UUID=" not in txt:
            findings.append("[integrity] /etc/fstab does not mount root by UUID=")

    # 3. /sbin/init or /usr/sbin/init must exist (symlink or file)
    if not (os.path.lexists(os.path.join(root, "sbin", "init")) or
            os.path.lexists(os.path.join(root, "usr", "sbin", "init"))):
        findings.append("[integrity] /sbin/init missing")

    # 4. firstboot unit must be installed and enabled
    fb_bin = os.path.join(root, "usr", "local", "sbin", "y700-firstboot")
    fb_svc = os.path.join(root, "etc", "systemd", "system", "y700-firstboot.service")
    fb_lnk = os.path.join(root, "etc", "systemd", "system", "multi-user.target.wants", "y700-firstboot.service")
    if not os.path.isfile(fb_bin):
        findings.append("[integrity] /usr/local/sbin/y700-firstboot missing")
    if not os.path.isfile(fb_svc):
        findings.append("[integrity] /etc/systemd/system/y700-firstboot.service missing")
    if not os.path.lexists(fb_lnk):
        findings.append("[integrity] y700-firstboot.service is not enabled in multi-user.target.wants")

    # 5. Expected user & SDDM autologin consistency
    expected_user = "y700" if profile == "public" else "user"
    passwd = os.path.join(root, "etc", "passwd")
    if os.path.isfile(passwd):
        p_txt = open(passwd, encoding="utf-8", errors="replace").read()
        if not re.search(rf"^{re.escape(expected_user)}:", p_txt, re.M):
            findings.append(f"[integrity] user '{expected_user}' missing from /etc/passwd")
        if profile == "public" and re.search(r"^user:", p_txt, re.M):
            findings.append("[privacy] legacy user 'user' still present in /etc/passwd")
    else:
        findings.append("[integrity] /etc/passwd missing")

    sddm_file = os.path.join(
        root, "etc", "sddm.conf.d",
        "90-y700-autologin.conf" if profile == "public" else "90-user.conf",
    )
    if not os.path.isfile(sddm_file):
        findings.append(f"[integrity] missing SDDM autologin config: /{norm_rel(root, sddm_file)}")
    else:
        s_txt = open(sddm_file, encoding="utf-8", errors="replace").read()
        if f"User={expected_user}" not in s_txt:
            findings.append(f"[integrity] SDDM config does not set User={expected_user}")

    # 6. Key Y700 user units & non-broken relative wants symlinks
    u_systemd = os.path.join(root, "home", expected_user, ".config", "systemd", "user")
    for unit in ("y700-shellbar.service", "y700-control-center.service"):
        if not os.path.isfile(os.path.join(u_systemd, unit)):
            findings.append(f"[integrity] missing user unit: /home/{expected_user}/.config/systemd/user/{unit}")
    if os.path.isdir(u_systemd):
        for dp, _, fns in os.walk(u_systemd):
            for fn in fns:
                fp = os.path.join(dp, fn)
                if os.path.islink(fp):
                    tgt = os.readlink(fp)
                    if profile == "public" and "/home/user" in tgt:
                        findings.append(f"[privacy] symlink still points to /home/user: /{norm_rel(root, fp)} -> {tgt}")
                    # Verify relative target resolves inside image (skip /dev/null masks & /etc/systemd/user links)
                    if tgt != "/dev/null" and not tgt.startswith("/etc/"):
                        resolved = os.path.normpath(os.path.join(dp, tgt)) if not tgt.startswith("/") else os.path.join(root, tgt.lstrip("/"))
                        if not os.path.exists(resolved):
                            findings.append(f"[integrity] broken user systemd symlink: /{norm_rel(root, fp)} -> {tgt}")


def scan_text_trees(root, profile, extra_regexes, findings):
    patterns = list(GENERIC_SECRET_PATTERNS)
    if profile == "public":
        patterns.extend(PUBLIC_CONTENT_PATTERNS)
    patterns.extend(extra_regexes)

    for rel_dir in SCAN_DIRS:
        base = os.path.join(root, rel_dir)
        if not os.path.isdir(base):
            continue
        for dp, dn, fns in os.walk(base, followlinks=False):
            # Skip rime dictionaries & compiled binaries / caches
            dn[:] = [d for d in dn if d not in ("cn_dicts", "en_dicts", "build", "opencc", "__pycache__")]
            for fn in fns:
                fp = os.path.join(dp, fn)
                if os.path.islink(fp) or not os.path.isfile(fp):
                    continue
                rel = norm_rel(root, fp)
                if profile == "public" and (rel.startswith("home/user/") or fn == "90-user.conf"):
                    findings.append(f"[privacy] forbidden filename: /{rel}")
                try:
                    sz = os.path.getsize(fp)
                    if sz == 0 or sz > TEXT_SCAN_MAX_BYTES:
                        continue
                    data = open(fp, "rb").read()
                except OSError:
                    continue
                if is_binary_bytes(data):
                    continue
                text = data.decode("utf-8", errors="replace")
                for ln_no, line in enumerate(text.splitlines(), 1):
                    for pname, rx in patterns:
                        m = rx.search(line)
                        if m:
                            sample = m.group(0)[:4] + "..."
                            findings.append(f"[content:{pname}] /{rel}:{ln_no} ({sample})")
                            break


def load_extra_regexes(path):
    out = []
    if not path:
        return out
    with open(path, encoding="utf-8") as f:
        for idx, raw in enumerate(f, 1):
            line = raw.strip()
            if not line or line.startswith("#"):
                continue
            out.append((f"extra-{idx}", re.compile(line, re.I)))
    return out


def audit(root, profile, allow_personal_secrets=False, deny_regex_file=None):
    findings = []
    root = os.path.abspath(root)
    if not os.path.isdir(root):
        return [f"[error] root directory not found: {root}"]

    check_globs(root, ALWAYS_FORBIDDEN_GLOBS, "state", findings)
    if not allow_personal_secrets:
        check_globs(root, SECRET_FORBIDDEN_GLOBS, "secret", findings)
    if profile == "public":
        check_globs(root, PUBLIC_ONLY_FORBIDDEN_GLOBS, "public", findings)
        check_public_firmware(root, findings)

    check_integrity(root, profile, findings)
    extra = load_extra_regexes(deny_regex_file)
    scan_text_trees(root, profile, extra, findings)
    return findings


def main():
    ap = argparse.ArgumentParser(description="Audit a staged Y700 rootfs image before release packing.")
    ap.add_argument("root", help="Mounted rootfs directory to audit")
    ap.add_argument("--profile", choices=("public", "personal"), required=True)
    ap.add_argument("--allow-personal-secrets", action="store_true",
                    help="Personal profile only: skip Wi-Fi/proxy/CarPlay secret checks")
    ap.add_argument("--deny-regex-file", default=None,
                    help="Optional file with one extra deny regex per line")
    args = ap.parse_args()

    if args.profile == "public" and args.allow_personal_secrets:
        sys.exit("error: --allow-personal-secrets is forbidden for --profile public")

    findings = audit(args.root, args.profile, args.allow_personal_secrets, args.deny_regex_file)
    if findings:
        print(f"SCRUB AUDIT FAILED ({len(findings)} finding(s), profile={args.profile}):")
        for item in findings[:100]:
            print("  FAIL", item)
        if len(findings) > 100:
            print(f"  ... and {len(findings) - 100} more")
        return 1
    print(f"SCRUB AUDIT PASSED (0 findings, profile={args.profile})")
    return 0


if __name__ == "__main__":
    sys.exit(main())
