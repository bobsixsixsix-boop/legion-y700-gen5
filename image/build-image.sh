#!/bin/bash
# SPDX-License-Identifier: MIT
# build-image.sh -- build a directly flashable Y700 Gen 5 (TB323FU) Linux bundle
# natively on the tablet (arm64, root). Never modifies the running rootfs.
#
# Profiles:
#   --profile public    Strictly scrubbed, zero proprietary vendor firmware
#                       (extracted from target device's Android /vendor at flash
#                       time), generic user `y700` (password `y700`), passes
#                       mandatory scrub-audit.py gate before packing.
#   --profile personal  Personal backup / re-flash image: keeps `user` user,
#                       device firmware, personal apps & SSH authorized_keys;
#                       still strips huge bloat (games/build trees/caches) and
#                       high-risk live secrets unless --include-personal-secrets.
#
# Usage:
#   sudo bash build-image.sh --profile public|personal --out OUT_DIR [options]
#
# Options:
#   --kernel FILE                Path to Image-t52-y28-release.gz
#   --version TAG                Release tag (default: YYYYMMDD-y28)
#   --compress gz|zst            Rootfs compression (default: gz)
#   --keep-guestos | --no-guestos  Include 1.3 GiB FEX ArchLinux.sqsh (default: keep)
#   --keep-chrome  | --no-chrome   Include tuned Google Chrome (default: keep)
#   --include-personal-secrets   Personal profile ONLY: keep Wi-Fi/proxy/CarPlay secrets
#   --img-size SIZE              Initial sparse ext4 size (default: 28G)
#   --headroom-mib N             Extra MiB left above min size for firstboot (default: 512)
#   --work DIR                   Temporary staging directory
#   --support-dir DIR            Directory containing image/ scripts & upstream helpers
set -euo pipefail
export LC_ALL=C

PROFILE=""
OUT=""
KERNEL="/var/tmp/y700-kernel-y28-release/Image-t52-y28-release.gz"
VERSION="$(date -u +%Y%m%d)-y28"
COMPRESS="gz"
KEEP_GUESTOS=1
KEEP_CHROME=1
INCLUDE_SECRETS=0
IMG_SIZE="28G"
HEADROOM_MIB=512
WORK=""
DENY_REGEX_FILE=""
SUPPORT_DIR="$(cd "$(dirname "$0")" && pwd)"

while [ $# -gt 0 ]; do
    case "$1" in
        --profile) PROFILE="${2:?}"; shift 2 ;;
        --out) OUT="${2:?}"; shift 2 ;;
        --kernel) KERNEL="${2:?}"; shift 2 ;;
        --version) VERSION="${2:?}"; shift 2 ;;
        --compress) COMPRESS="${2:?}"; shift 2 ;;
        --keep-guestos) KEEP_GUESTOS=1; shift ;;
        --no-guestos) KEEP_GUESTOS=0; shift ;;
        --keep-chrome) KEEP_CHROME=1; shift ;;
        --no-chrome) KEEP_CHROME=0; shift ;;
        --include-personal-secrets) INCLUDE_SECRETS=1; shift ;;
        --img-size) IMG_SIZE="${2:?}"; shift 2 ;;
        --headroom-mib) HEADROOM_MIB="${2:?}"; shift 2 ;;
        --work) WORK="${2:?}"; shift 2 ;;
        --deny-regex-file) DENY_REGEX_FILE="${2:?}"; shift 2 ;;
        --support-dir) SUPPORT_DIR="${2:?}"; shift 2 ;;
        -h|--help) sed -n '2,28p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
        *) echo "unknown option: $1" >&2; exit 2 ;;
    esac
done

case "$PROFILE" in
    public|personal) ;;
    *) echo "error: --profile must be 'public' or 'personal'" >&2; exit 2 ;;
esac
[ -n "$OUT" ] || { echo "error: --out DIR is required" >&2; exit 2; }
if [ "$PROFILE" = "public" ] && [ "$INCLUDE_SECRETS" = 1 ]; then
    echo "error: --include-personal-secrets is forbidden with --profile public" >&2
    exit 2
fi
case "$COMPRESS" in
    gz|zst) ;;
    *) echo "error: --compress must be 'gz' or 'zst'" >&2; exit 2 ;;
esac

[ "$(id -u)" -eq 0 ] || { echo "must run as root" >&2; exit 1; }
[ "$(uname -m)" = "aarch64" ] || { echo "must run natively on arm64 tablet" >&2; exit 1; }
[ -s "$KERNEL" ] || { echo "kernel image not found: $KERNEL (run build-kernel-release.sh first)" >&2; exit 1; }
for cmd in rsync mkfs.ext4 e2fsck resize2fs dumpe2fs blkid losetup python3 sha256sum; do
    command -v "$cmd" >/dev/null 2>&1 || { echo "missing tool: $cmd" >&2; exit 1; }
done

WORK="${WORK:-/var/tmp/y700-imgwork-${PROFILE}-$$}"
IMG="$WORK/rootfs.img"
MNT="$WORK/mnt"
mkdir -p "$WORK" "$MNT" "$OUT"

CHROOT_MOUNTED=0
IMG_MOUNTED=0
cleanup() {
    set +e
    if [ "$CHROOT_MOUNTED" = 1 ]; then
        for m in run dev/pts dev sys proc; do
            mountpoint -q "$MNT/$m" && umount -l "$MNT/$m" 2>/dev/null
        done
    fi
    if [ "$IMG_MOUNTED" = 1 ]; then
        mountpoint -q "$MNT" && umount "$MNT" 2>/dev/null
    fi
    if [ -f "$IMG" ]; then
        for dev in $(losetup -j "$IMG" 2>/dev/null | cut -d: -f1); do
            losetup -d "$dev" 2>/dev/null
        done
    fi
    rm -rf "$WORK"
}
trap cleanup EXIT

say() { printf '\n==> %s\n' "$*"; }

# Locate upstream helper files (boot-repack-kernel.py, firmware extractor, tplg)
find_support() {
    local rel="$1"
    for base in "$SUPPORT_DIR" "$SUPPORT_DIR/.." "/usr/local/src/tb323fu-linux-t54"; do
        if [ -f "$base/$rel" ]; then
            printf '%s\n' "$base/$rel"
            return 0
        fi
    done
    return 1
}

BOOT_REPACK=$(find_support "tools/boot-repack-kernel.py") || { echo "missing boot-repack-kernel.py" >&2; exit 1; }
FW_EXTRACT=$(find_support "firmware/extract-on-device.sh") || { echo "missing firmware/extract-on-device.sh" >&2; exit 1; }
FW_MANIFEST=$(find_support "firmware/manifest.tsv") || { echo "missing firmware/manifest.tsv" >&2; exit 1; }
FW_TPLG=$(find_support "firmware/audio/LENOVO-TB323FU-tplg.bin" || find_support "firmware/LENOVO-TB323FU-tplg.bin") || true
if [ -z "${FW_TPLG:-}" ] && [ -f "/usr/lib/firmware/qcom/kaanapali/LENOVO-TB323FU-tplg.bin" ]; then
    FW_TPLG="/usr/lib/firmware/qcom/kaanapali/LENOVO-TB323FU-tplg.bin"
fi
[ -n "${FW_TPLG:-}" ] && [ -f "$FW_TPLG" ] || { echo "missing LENOVO-TB323FU-tplg.bin" >&2; exit 1; }

say "[1/8] Creating clean ext4 image ($IMG_SIZE sparse, profile=$PROFILE, version=$VERSION)"
truncate -s "$IMG_SIZE" "$IMG"
# Disable orphan_file & metadata_csum_seed for full compatibility with initramfs e2fsck AND Android 6.6 mount
mkfs.ext4 -q -F -b 4096 -O ^orphan_file,^metadata_csum_seed -L "y700-root" "$IMG"
IMG_UUID=$(blkid -o value -s UUID "$IMG")
[ -n "$IMG_UUID" ] || { echo "failed to read ext4 UUID" >&2; exit 1; }
echo "  ext4 UUID=$IMG_UUID"

mount -o loop "$IMG" "$MNT"
IMG_MOUNTED=1

say "[2/8] Snapshotting live system via rsync (excluding user data, build trees, caches, secrets)"
EXCL="$WORK/rsync-excludes.txt"
cat > "$EXCL" <<'EOF'
# Virtual filesystems & mountpoints
/dev/*
/proc/*
/sys/*
/tmp/*
/run/*
/mnt/*
/media/*
/lost+found
/boot/*

# User homes & root (rebuilt cleanly from controlled allowlist)
/home/*
/root/*
/.cache/*
/.config/*

# Huge build trees, toolchains & stale modules/apt hooks
/usr/local/src/*
/opt/llvm-18
/usr/local/lib/modules/*
/etc/apt/apt.conf.d/99y700-longpress
/etc/apt/apt.conf.d/99y700-screentransform

# Logs, caches, spool, crash dumps
/var/log/*
/var/cache/*
/var/tmp/*
/var/crash/*
/var/backups/*
/var/spool/*
/var/lib/apt/lists/*
/var/lib/sddm/*
/var/lib/upower/*
/var/lib/dhcp/*
/var/lib/systemd/random-seed
/var/lib/systemd/pstore/*
/var/lib/systemd/coredump/*

# Device-specific / ephemeral tb323fu & network states
/var/lib/tb323fu/linux-*.img*
/var/lib/tb323fu/kernel-state
/var/lib/tb323fu/last-boot-id
/var/lib/tb323fu/pstore-seen
/var/lib/tb323fu/thermal-base
/var/lib/tb323fu/row187-b
/var/lib/tb323fu/root-grown
/var/lib/tb323fu/kernel/*
/var/lib/tb323fu/mesa/versions/2026.10.22
/var/lib/y700/firstboot-done
/var/lib/NetworkManager/*
/var/lib/bluetooth/*
/var/lib/tailscale/*
/etc/ssh/ssh_host_*
/etc/ssh/sshd_not_to_be_run.y700bak
/etc/tb323fu/android-boot.sha256*
/etc/tb323fu/bt-address
/etc/systemd/network/10-tb323fu-wlan-mac.link
/etc/modprobe.d/tb323fu-wlan-mac.conf
/etc/passwd-
/etc/shadow-
/etc/group-
/etc/gshadow-
EOF

if [ "$INCLUDE_SECRETS" = 0 ]; then
    cat >> "$EXCL" <<'EOF'
/etc/netplan/90-NM-*.yaml
/etc/NetworkManager/system-connections/*
/etc/y700-proxy/*
/var/lib/y700-proxy/*
/var/lib/y700/carplay-auth/*
/var/lib/livi/*
EOF
fi

if [ "$PROFILE" = "public" ]; then
    cat >> "$EXCL" <<'EOF'
# Personal apps, flatpaks, proxy & carplay stack
/opt/antigravity
/opt/livi-*
/opt/mihome-linux
/var/lib/flatpak/*
/usr/local/bin/mihomo
/usr/local/bin/y700-proxy
/usr/local/bin/y700-carplay
/usr/local/bin/y700-rustdesk
/usr/local/bin/claude-desktop
/usr/local/bin/antigravity
/usr/local/bin/y700-checklist
/usr/local/sbin/livi-helperd
/usr/local/sbin/y700-carplay-*
/usr/local/libexec/y700-proxy
/usr/local/lib/livi
/usr/local/lib/y700-carplay
/etc/NetworkManager/dispatcher.d/90-y700-prefer-6g
/etc/NetworkManager/dispatcher.d/90-y700-carplay-ps
/etc/y700-proxy
/etc/security/limits.d/99-livi-rtprio.conf
/etc/sudoers.d/user
/etc/sudoers.d/y700-proxy
/etc/sudoers.d/y700-rustdesk
/etc/sudoers.d/99-LIVI-*
/etc/apt/sources.list.d/chatgpt.sources
/etc/apt/sources.list.d/claude-desktop.list
/etc/apt/sources.list.d/tailscale.list
/etc/default/tailscaled
/etc/systemd/system/livi-wifi-ap.service
/etc/systemd/system/livi-wifi-ap.service.d
/etc/systemd/system/tailscaled.service.d
/etc/systemd/system/y700-carplay-*
/etc/systemd/system/y700-proxy*
/etc/systemd/system/*.wants/livi-wifi-ap.service
/etc/systemd/system/*.wants/tailscaled.service
/etc/systemd/system/*.wants/y700-carplay-*
/etc/systemd/system/*.wants/y700-proxy*
EOF
fi

if [ "$KEEP_GUESTOS" = 0 ]; then
    cat >> "$EXCL" <<'EOF'
/usr/local/share/y700/guestos/*
/etc/systemd/system/multi-user.target.wants/y700-guestos.service
EOF
fi

rsync -aHAX --numeric-ids --one-file-system --exclude-from="$EXCL" / "$MNT/"

# Recreate essential empty directories with proper permissions
mkdir -p "$MNT"/{dev,proc,sys,tmp,run,mnt,media,boot,root,home}
chmod 1777 "$MNT/tmp"
mkdir -p "$MNT"/var/{log/journal,cache/apt/archives/partial,lib/apt/lists/partial,tmp,lib/tb323fu,lib/y700,lib/NetworkManager,lib/bluetooth,lib/flatpak,lib/sddm}
chmod 1777 "$MNT/var/tmp"
mkdir -p "$MNT/etc/tb323fu" "$MNT/etc/netplan" "$MNT/usr/lib/firmware/qcom/kaanapali"

# Mount chroot filesystems for clean dpkg/account operations
for m in proc sys dev dev/pts run; do
    mount --bind "/$m" "$MNT/$m"
done
CHROOT_MOUNTED=1
ch() { chroot "$MNT" /usr/bin/env DEBIAN_FRONTEND=noninteractive LC_ALL=C.UTF-8 "$@"; }

say "[3/8] Cleaning profile-specific packages & firmware"
if [ "$PROFILE" = "public" ]; then
    PURGE_PKGS=()
    for pkg in chatgpt claude-desktop tailscale tailscale-archive-keyring rustdesk tailscale-relay; do
        if ch dpkg-query -W -f='${Status}\n' "$pkg" 2>/dev/null | grep -qE 'installed|config-files'; then
            PURGE_PKGS+=("$pkg")
        fi
    done
    if [ "$KEEP_CHROME" = 0 ] && ch dpkg-query -W -f='${Status}\n' google-chrome-stable 2>/dev/null | grep -qE 'installed|config-files'; then
        PURGE_PKGS+=(google-chrome-stable)
        rm -f "$MNT/etc/apt/sources.list.d/google-chrome.sources"
    fi
    if [ ${#PURGE_PKGS[@]} -gt 0 ]; then
        echo "  purging leaf packages: ${PURGE_PKGS[*]}"
        ch apt-get purge -y -q "${PURGE_PKGS[@]}" || true
    fi

    # Strip all proprietary Qualcomm/Lenovo/Novatek/ath12k/qca firmware blobs
    echo "  stripping proprietary /usr/lib/firmware blobs (keeping open LENOVO-TB323FU-tplg.bin)"
    rm -rf "$MNT/usr/lib/firmware/qcom" \
           "$MNT/usr/lib/firmware/ath12k" \
           "$MNT/usr/lib/firmware/qca" \
           "$MNT/usr/lib/firmware/novatek" \
           "$MNT/usr/lib/firmware/aw882xx_acf.bin"
    install -Dm644 "$FW_TPLG" "$MNT/usr/lib/firmware/qcom/kaanapali/LENOVO-TB323FU-tplg.bin"
fi

# Clean apt caches & lists inside image
ch apt-get clean >/dev/null 2>&1 || true
rm -rf "$MNT/var/cache/apt/archives/"*.deb "$MNT/var/lib/apt/lists/"*

say "[4/8] Configuring user account & curated KDE/Y700 tablet desktop skeleton"
SRC_HOME="/home/user"
if [ "$PROFILE" = "public" ]; then
    TARGET_USER="y700"
    TARGET_PASS="y700"
    ch usermod -l y700 -d /home/y700 -c "Y700 User" user
    ch groupmod -n y700 user
    printf 'y700:%s\n' "$TARGET_PASS" | ch chpasswd
    ch passwd -l root >/dev/null
    for sf in /etc/subuid /etc/subgid; do
        [ -f "$MNT$sf" ] && sed -i 's/^user:/y700:/' "$MNT$sf"
    done
    rm -f "$MNT/etc/passwd-" "$MNT/etc/shadow-" "$MNT/etc/group-" "$MNT/etc/gshadow-"
else
    TARGET_USER="user"
fi
TARGET_HOME="$MNT/home/$TARGET_USER"
mkdir -p "$TARGET_HOME"

# Seed base shell dotfiles from /etc/skel
cp -a "$MNT/etc/skel/." "$TARGET_HOME/"
mkdir -p "$TARGET_HOME"/{Desktop,Documents,Downloads,Pictures,Videos,.config,.local/bin,.local/share,.local/state}

# Curated .config items
mkdir -p "$TARGET_HOME/.config"/{systemd/user,autostart,environment.d,y700,y700-desktopmode,y700-shellbar}
cp -a "$SRC_HOME/.config/systemd/user/." "$TARGET_HOME/.config/systemd/user/"
cp -a "$SRC_HOME/.config/autostart/." "$TARGET_HOME/.config/autostart/" 2>/dev/null || true
cp -a "$SRC_HOME/.config/environment.d/." "$TARGET_HOME/.config/environment.d/" 2>/dev/null || true

CFG_ITEMS=(
    kwinrc kwinrulesrc kwinoutputconfig.json
    plasmarc plasmashellrc plasma-org.kde.plasma.desktop-appletsrc
    kdeglobals kcminputrc kglobalshortcutsrc kscreenlockerrc kxkbrc
    powerdevilrc plasma-localerc Trolltech.conf
    fcitx5 fcitx5-osk y700 y700-desktopmode mpv gtk-3.0 gtk-4.0
)
for item in "${CFG_ITEMS[@]}"; do
    if [ -e "$SRC_HOME/.config/$item" ]; then
        cp -a "$SRC_HOME/.config/$item" "$TARGET_HOME/.config/$item"
    fi
done

# Convert absolute /home/user/.config/systemd/user/*.service wants links into portable relative links
find "$TARGET_HOME/.config/systemd/user" -type l | while read -r lnk; do
    tgt=$(readlink "$lnk")
    case "$tgt" in
        /home/user/.config/systemd/user/*)
            base=$(basename "$tgt")
            ln -snf "../$base" "$lnk"
            ;;
    esac
done

# Curated .local/share items
for d in kwin dbus-1 icc plasma icons; do
    if [ -d "$SRC_HOME/.local/share/$d" ]; then
        cp -a "$SRC_HOME/.local/share/$d" "$TARGET_HOME/.local/share/$d"
    fi
done

# Fcitx5 Rime base dictionary (strip personal sync/userdb/installation UUID in public)
if [ -d "$SRC_HOME/.local/share/fcitx5/rime" ]; then
    mkdir -p "$TARGET_HOME/.local/share/fcitx5"
    if [ "$PROFILE" = "public" ]; then
        rsync -a \
            --exclude='.git/' \
            --exclude='sync/' \
            --exclude='*.userdb' \
            --exclude='*.userdb/' \
            --exclude='*.userdb.txt' \
            --exclude='installation.yaml' \
            --exclude='user.yaml' \
            "$SRC_HOME/.local/share/fcitx5/rime/" "$TARGET_HOME/.local/share/fcitx5/rime/"
    else
        cp -a "$SRC_HOME/.local/share/fcitx5/rime" "$TARGET_HOME/.local/share/fcitx5/rime"
    fi
fi

# Curated .local/bin tools
BIN_ALLOW=(
    y700-hud-overlay y700-hud-toggle y700-hudinfo y700-gl-hud
    y700-chrome-video-state steam-arm64 kbd-battery-notify
)
[ "$PROFILE" = "personal" ] && BIN_ALLOW+=(y700-moonlight)
for b in "${BIN_ALLOW[@]}"; do
    if [ -f "$SRC_HOME/.local/bin/$b" ]; then
        cp -a "$SRC_HOME/.local/bin/$b" "$TARGET_HOME/.local/bin/$b"
    fi
done

# Curated .local/share/applications
mkdir -p "$TARGET_HOME/.local/share/applications"
if [ "$PROFILE" = "public" ]; then
    APP_ALLOW=(y700-battery.desktop steam-arm64.desktop kbd-battery-notify.desktop)
    [ "$KEEP_CHROME" = 1 ] && APP_ALLOW+=(google-chrome.desktop com.google.Chrome.desktop)
    for app in "${APP_ALLOW[@]}"; do
        [ -f "$SRC_HOME/.local/share/applications/$app" ] && cp -a "$SRC_HOME/.local/share/applications/$app" "$TARGET_HOME/.local/share/applications/"
    done
else
    for f in "$SRC_HOME/.local/share/applications/"*.desktop; do
        [ -f "$f" ] || continue
        case "$(basename "$f")" in
            *.y700bak*|chrome-*-Default.desktop|steam_app_*.desktop) continue ;;
        esac
        cp -a "$f" "$TARGET_HOME/.local/share/applications/"
    done
    if [ -f "$SRC_HOME/.config/y700-shellbar/pinned" ]; then
        cp -a "$SRC_HOME/.config/y700-shellbar/pinned" "$TARGET_HOME/.config/y700-shellbar/pinned"
    fi
fi

# Profile-specific config polishing & username de-hardcoding
if [ "$PROFILE" = "public" ]; then
    # Clean dock pins
    {
        echo "# y700-shellbar: pinned dock apps"
        [ "$KEEP_CHROME" = 1 ] && echo "google-chrome"
        echo "org.kde.dolphin"
        echo "org.kde.konsole"
        echo "systemsettings"
        echo "y700-battery"
        [ "$KEEP_GUESTOS" = 1 ] && echo "steam-arm64"
    } > "$TARGET_HOME/.config/y700-shellbar/pinned"
    : > "$TARGET_HOME/.config/y700-shellbar/hidden"

    # Replace personal wallpaper with system Breeze default
    APPLETS="$TARGET_HOME/.config/plasma-org.kde.plasma.desktop-appletsrc"
    if [ -f "$APPLETS" ]; then
        DEFAULT_WP=""
        for wp in /usr/share/wallpapers/Next/contents/images/3200x2000.png \
                  /usr/share/wallpapers/Next/contents/images/2560x1600.png \
                  /usr/share/wallpapers/Next; do
            if [ -e "$MNT$wp" ]; then DEFAULT_WP="file://$wp"; break; fi
        done
        if [ -n "$DEFAULT_WP" ]; then
            sed -i "s|^Image=file:///home/user/.*|Image=$DEFAULT_WP|g" "$APPLETS"
        else
            sed -i "/^Image=file:\/\/\/home\/user\//d" "$APPLETS"
        fi
        # Remove personal desktop icon positions & screen mappings
        sed -i '/^changedPositions=/d; /^positions=/d; /^screenMapping=/d' "$APPLETS"
    fi

    # Strip per-monitor [Tiling][...] UUID sections from kwinrc (KWin recreates defaults)
    if [ -f "$TARGET_HOME/.config/kwinrc" ]; then
        python3 - "$TARGET_HOME/.config/kwinrc" <<'PYEOF'
import sys
p = sys.argv[1]
out, skip = [], False
for line in open(p, encoding="utf-8"):
    if line.startswith("["):
        skip = line.startswith("[Tiling][")
    if not skip:
        out.append(line)
open(p, "w", encoding="utf-8", newline="\n").writelines(out)
PYEOF
    fi

    # Sanitize kwinoutputconfig.json: keep only DSI-1 tablet display with a generic UUID
    if [ -f "$TARGET_HOME/.config/kwinoutputconfig.json" ]; then
        python3 - "$TARGET_HOME/.config/kwinoutputconfig.json" <<'PYEOF'
import json, sys
p = sys.argv[1]
docs = json.load(open(p, encoding="utf-8"))
gen_uuid = "00000000-0000-4000-8000-000000000001"
dsi_old = None
for block in docs:
    if block.get("name") == "outputs" and isinstance(block.get("data"), list):
        kept = []
        for item in block["data"]:
            if item.get("connectorName") == "DSI-1":
                dsi_old = item.get("uuid")
                item["uuid"] = gen_uuid
                if isinstance(item.get("iccProfilePath"), str):
                    item["iccProfilePath"] = item["iccProfilePath"].replace("/home/user/", "/home/y700/")
                kept.append(item)
        block["data"] = kept
    elif block.get("name") == "setups" and isinstance(block.get("data"), list):
        kept_setups = []
        for s in block["data"]:
            outs = s.get("outputs") or []
            if len(outs) == 1 and dsi_old and outs[0].get("outputIndex") == 0:
                s["outputs"][0]["enabled"] = True
                kept_setups.append(s)
        block["data"] = kept_setups[:1]
# Replace any lingering old output UUID references anywhere in the json
txt = json.dumps(docs, indent=4) + "\n"
if dsi_old:
    txt = txt.replace(dsi_old, gen_uuid)
open(p, "w", encoding="utf-8", newline="\n").write(txt)
PYEOF
    fi

    # Rewrite remaining /home/user paths inside user configs & desktop files
    grep -rl "/home/user" "$TARGET_HOME/.config" "$TARGET_HOME/.local/share/applications" "$TARGET_HOME/.local/share/dbus-1" 2>/dev/null | while read -r f; do
        sed -i 's|/home/user|/home/y700|g' "$f"
    done

    # SDDM autologin, tmpfiles, sudoers
    rm -f "$MNT/etc/sddm.conf.d/90-user.conf" "$MNT/etc/gdm3/custom.conf"
    cat > "$MNT/etc/sddm.conf.d/90-y700-autologin.conf" <<'EOF'
[General]
DisplayServer=wayland
InputMethod=qtvirtualkeyboard
GreeterEnvironment=QT_WAYLAND_SHELL_INTEGRATION=layer-shell

[Wayland]
CompositorCommand=/usr/bin/kwin_wayland --drm --no-lockscreen --no-global-shortcuts --locale1

[Theme]
Current=breeze

[Autologin]
User=y700
Session=plasma.desktop
Relogin=false
EOF
    chmod 644 "$MNT/etc/sddm.conf.d/90-y700-autologin.conf"

    if [ -f "$MNT/etc/tmpfiles.d/y700-refresh-hint.conf" ]; then
        sed -i 's/ user / video /g; s/ user$/ video/g' "$MNT/etc/tmpfiles.d/y700-refresh-hint.conf"
    fi
    cat > "$MNT/etc/sudoers.d/y700-dt2w" <<'EOF'
%sudo ALL=(root) NOPASSWD: /usr/local/bin/y700-dt2w
EOF
    cat > "$MNT/etc/sudoers.d/y700-switch" <<'EOF'
%sudo ALL=(root) NOPASSWD: /usr/sbin/back-to-android *
EOF
    chmod 440 "$MNT/etc/sudoers.d/y700-dt2w" "$MNT/etc/sudoers.d/y700-switch"

    # Update hardcoded user references in /usr/local scripts
    for script in \
        "$MNT/usr/local/bin/y700-checklist" \
        "$MNT/usr/local/bin/y700-dpms-probe" \
        "$MNT/usr/local/bin/y700-whoawake" \
        "$MNT/usr/local/libexec/y700-wifi-watchdog" \
        "$MNT/usr/local/libexec/y700-display-watchdog" \
        "$MNT/usr/local/libexec/y700-taskswitcher-aptcheck" \
        "$MNT/usr/local/libexec/y700-osk-dispatch" \
        "$MNT/usr/local/libexec/kwin-eval.sh" \
        "$MNT/usr/local/libexec/y700-powerbench.sh"
    do
        if [ -f "$script" ]; then
            sed -i 's|/home/user|/home/y700|g; s|\bU=user\b|U=y700|g' "$script"
        fi
    done

    # Clean /etc/skel with generic KDE/Y700 defaults too
    cp -a "$TARGET_HOME/.config" "$MNT/etc/skel/"
    cp -a "$TARGET_HOME/.local" "$MNT/etc/skel/"
    chown -R 0:0 "$MNT/etc/skel"

    # Safe public SSH default: disabled until enabled by user, no root login, no stale authorized_keys
    rm -f "$MNT/etc/systemd/system/multi-user.target.wants/ssh.service" \
          "$MNT/etc/systemd/system/sshd.service" \
          "$MNT/etc/ssh/sshd_config.d/"*
    cat > "$MNT/etc/ssh/sshd_config.d/50-y700-default.conf" <<'EOF'
PermitRootLogin no
PasswordAuthentication yes
PubkeyAuthentication yes
EOF
else
    # Personal profile: keep authorized_keys (public keys ONLY) for instant SSH recovery
    if [ -f /root/.ssh/authorized_keys ]; then
        mkdir -p "$MNT/root/.ssh"
        chmod 700 "$MNT/root/.ssh"
        cp -p /root/.ssh/authorized_keys "$MNT/root/.ssh/authorized_keys"
        chmod 600 "$MNT/root/.ssh/authorized_keys"
    fi
    if [ -f "$SRC_HOME/.ssh/authorized_keys" ]; then
        mkdir -p "$TARGET_HOME/.ssh"
        chmod 700 "$TARGET_HOME/.ssh"
        cp -p "$SRC_HOME/.ssh/authorized_keys" "$TARGET_HOME/.ssh/authorized_keys"
        chmod 600 "$TARGET_HOME/.ssh/authorized_keys"
    fi
    # Keep personal wallpaper if referenced
    if [ -f "$SRC_HOME/Pictures/月下霓虹中的银发少女.png" ]; then
        cp -p "$SRC_HOME/Pictures/月下霓虹中的银发少女.png" "$TARGET_HOME/Pictures/"
    fi
fi

# Refresh desktop database inside user home & fix ownership
chown -R 1000:1000 "$TARGET_HOME"
chown -R 0:0 "$MNT/root"
chmod 700 "$MNT/root"

say "[5/8] Installing universal fstab (UUID=), firstboot service, and clean machine-id"
printf 'UUID=%s\t/\text4\tdefaults,noatime\t0\t1\n' "$IMG_UUID" > "$MNT/etc/fstab"
printf 'y700-linux\n' > "$MNT/etc/hostname"
printf '127.0.0.1\tlocalhost\n127.0.1.1\ty700-linux\n' > "$MNT/etc/hosts"
: > "$MNT/etc/machine-id"
ln -snf ../run/systemd/resolve/stub-resolv.conf "$MNT/etc/resolv.conf"
printf '1\n' > "$MNT/etc/y700-dt2w.conf"

# Clean root /etc/tb323fu/helper.toml resets nothing personal (pure hardware defaults)
install -Dm755 "$SUPPORT_DIR/firstboot/y700-firstboot" "$MNT/usr/local/sbin/y700-firstboot"
install -Dm644 "$SUPPORT_DIR/firstboot/y700-firstboot.service" "$MNT/etc/systemd/system/y700-firstboot.service"
mkdir -p "$MNT/etc/systemd/system/multi-user.target.wants"
ln -snf ../y700-firstboot.service "$MNT/etc/systemd/system/multi-user.target.wants/y700-firstboot.service"

# Unmount chroot bind mounts BEFORE audit & unmount
for m in run dev/pts dev sys proc; do
    mountpoint -q "$MNT/$m" && umount -l "$MNT/$m"
done
CHROOT_MOUNTED=0

say "[6/8] Running privacy & firmware gate (scrub-audit.py --profile $PROFILE)"
AUDIT_ARGS=( "$MNT" --profile "$PROFILE" )
[ "$INCLUDE_SECRETS" = 1 ] && AUDIT_ARGS+=( --allow-personal-secrets )
[ -n "$DENY_REGEX_FILE" ] && AUDIT_ARGS+=( --deny-regex-file "$DENY_REGEX_FILE" )
python3 "$SUPPORT_DIR/scrub-audit.py" "${AUDIT_ARGS[@]}"

echo "  clean rootfs content usage: $(du -sh "$MNT" | cut -f1)"
sync
umount "$MNT"
IMG_MOUNTED=0

# Ensure no lingering loop devices before shrink
for dev in $(losetup -j "$IMG" 2>/dev/null | cut -d: -f1); do
    losetup -d "$dev" || true
done
sleep 1
[ -z "$(losetup -j "$IMG" 2>/dev/null)" ] || { echo "loop device still attached to $IMG" >&2; exit 1; }

say "[7/8] Checking, shrinking (+${HEADROOM_MIB} MiB headroom), and compressing rootfs"
e2fsck -fy "$IMG" || rc=$?
if [ "${rc:-0}" -gt 1 ]; then
    echo "e2fsck failed with exit code ${rc}" >&2
    exit 1
fi
BS=$(dumpe2fs -h "$IMG" 2>/dev/null | sed -n 's/^Block size: *//p')
MINB=$(resize2fs -P "$IMG" 2>/dev/null | sed -n 's/.*: *\([0-9]*\)$/\1/p')
TGTB=$(( MINB + HEADROOM_MIB * 1024 * 1024 / BS ))
RAW_BYTES=$(( TGTB * BS ))
echo "  block_size=$BS min_blocks=$MINB target_blocks=$TGTB raw_bytes=$RAW_BYTES ($(( RAW_BYTES / 1048576 )) MiB)"
resize2fs "$IMG" "$TGTB"
truncate -s "$RAW_BYTES" "$IMG"
e2fsck -fn "$IMG"

RAW_SHA=$(sha256sum "$IMG" | awk '{print $1}')
echo "  raw rootfs sha256: $RAW_SHA"

ROOTFS_NAME="rootfs.img.${COMPRESS}"
if [ "$COMPRESS" = "gz" ]; then
    if command -v pigz >/dev/null 2>&1; then
        pigz -6 -c "$IMG" > "$OUT/$ROOTFS_NAME.part"
    elif command -v zstd >/dev/null 2>&1 && zstd --format=gzip -T0 -6 -c /dev/null >/dev/null 2>&1; then
        zstd --format=gzip -T0 -6 -c "$IMG" > "$OUT/$ROOTFS_NAME.part"
    else
        gzip -6 -c "$IMG" > "$OUT/$ROOTFS_NAME.part"
    fi
else
    zstd -T0 -6 -c "$IMG" > "$OUT/$ROOTFS_NAME.part"
fi
mv "$OUT/$ROOTFS_NAME.part" "$OUT/$ROOTFS_NAME"
COMP_BYTES=$(stat -c %s "$OUT/$ROOTFS_NAME")
COMP_SHA=$(sha256sum "$OUT/$ROOTFS_NAME" | awk '{print $1}')
echo "  compressed $ROOTFS_NAME: $(( COMP_BYTES / 1048576 )) MiB  sha256=$COMP_SHA"

say "[8/8] Assembling self-contained flashable release bundle in $OUT"
KERNEL_NAME="Image-t52-y28-release.gz"
cp -f "$KERNEL" "$OUT/$KERNEL_NAME"
KERNEL_SHA=$(sha256sum "$OUT/$KERNEL_NAME" | awk '{print $1}')

mkdir -p "$OUT/tools" "$OUT/firmware"
install -m 755 "$BOOT_REPACK" "$OUT/tools/boot-repack-kernel.py"
install -m 755 "$FW_EXTRACT" "$OUT/firmware/extract-on-device.sh"
install -m 644 "$FW_MANIFEST" "$OUT/firmware/manifest.tsv"
install -m 644 "$FW_TPLG" "$OUT/firmware/LENOVO-TB323FU-tplg.bin"

for f in flash.py flash-windows.bat flash-linux.sh README.md; do
    if [ -f "$SUPPORT_DIR/$f" ]; then
        cp -f "$SUPPORT_DIR/$f" "$OUT/$f"
    fi
done
[ -f "$OUT/flash.py" ] && chmod 755 "$OUT/flash.py"
[ -f "$OUT/flash-linux.sh" ] && chmod 755 "$OUT/flash-linux.sh"

# Write manifest.json
python3 - "$OUT/manifest.json" \
    "$PROFILE" "$VERSION" "$ROOTFS_NAME" "$RAW_BYTES" "$RAW_SHA" \
    "$COMP_BYTES" "$COMP_SHA" "$KERNEL_NAME" "$KERNEL_SHA" \
    "$TARGET_USER" "$IMG_UUID" "$KEEP_GUESTOS" "$KEEP_CHROME" <<'PYEOF'
import json, sys, datetime
(out, profile, version, rname, rbytes, rsha, cbytes, csha,
 kname, ksha, user, uuid, guestos, chrome) = sys.argv[1:]
doc = {
    "schema_version": 1,
    "device": "TB323FU",
    "profile": profile,
    "version": version,
    "built_utc": datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
    "kernel": {
        "release": "7.3.0-tb323fu-t52-y28",
        "file": kname,
        "sha256": ksha,
    },
    "rootfs": {
        "file": rname,
        "compression": rname.rsplit(".", 1)[-1],
        "raw_bytes": int(rbytes),
        "raw_sha256": rsha,
        "compressed_bytes": int(cbytes),
        "compressed_sha256": csha,
        "ext4_uuid": uuid,
    },
    "firmware_bundled": (profile == "personal"),
    "default_user": user,
    "default_password": "y700" if profile == "public" else None,
    "options": {
        "guestos_fex": (guestos == "1"),
        "chrome": (chrome == "1"),
    },
}
with open(out, "w", encoding="utf-8", newline="\n") as f:
    json.dump(doc, f, indent=2)
    f.write("\n")
PYEOF

(
    cd "$OUT"
    sha256sum \
        "$ROOTFS_NAME" \
        "$KERNEL_NAME" \
        manifest.json \
        tools/boot-repack-kernel.py \
        firmware/extract-on-device.sh \
        firmware/manifest.tsv \
        firmware/LENOVO-TB323FU-tplg.bin \
        $( [ -f flash.py ] && echo flash.py ) \
        $( [ -f flash-windows.bat ] && echo flash-windows.bat ) \
        $( [ -f flash-linux.sh ] && echo flash-linux.sh ) \
        > SHA256SUMS
)
sync
echo ""
echo "================================================================"
echo "BUNDLE READY: $OUT"
echo "  profile : $PROFILE ($VERSION)"
echo "  kernel  : $KERNEL_NAME"
echo "  rootfs  : $ROOTFS_NAME ($(( COMP_BYTES / 1048576 )) MiB compressed / $(( RAW_BYTES / 1048576 )) MiB raw)"
echo "  verify  : (cd $OUT && sha256sum -c SHA256SUMS)"
echo "================================================================"
