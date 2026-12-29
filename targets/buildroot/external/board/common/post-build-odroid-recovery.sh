#!/usr/bin/env bash
set -euo pipefail

TARGET_DIR="$1"
BOARD="${2:-}"
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/../../../../.." && pwd)"
OTA_DIR="${REPO_ROOT}/common/ota"

case "${BOARD}" in
    odroid-c2)
        BOARD_TITLE="ODROID-C2"
        DTB_NAME="meson-gxbb-odroidc2.dtb"
        DTB_SUBDIR="amlogic"
        FW_ENV_CFG="${OTA_DIR}/fw_env.config"
        ;;
    odroid-xu4)
        BOARD_TITLE="ODROID-XU4"
        DTB_NAME="exynos5422-odroidxu4.dtb"
        DTB_SUBDIR="samsung"
        FW_ENV_CFG="${OTA_DIR}/fw_env-odroid-xu4.config"
        ;;
    odroid-c1)
        BOARD_TITLE="ODROID-C1"
        DTB_NAME="meson8b-odroidc1.dtb"
        DTB_SUBDIR="amlogic"
        FW_ENV_CFG="${OTA_DIR}/fw_env.config"
        ;;
    *)
        echo "[ERROR] Unsupported ODROID board for post-build-odroid-recovery.sh: '${BOARD}'"
        exit 1
        ;;
esac

mkdir -p "${TARGET_DIR}/etc/network"
cat <<'EOF' > "${TARGET_DIR}/etc/network/interfaces"
auto lo
iface lo inet loopback

auto eth0
iface eth0 inet dhcp
EOF

cat <<EOF > "${TARGET_DIR}/etc/motd"
============================================================
 ${BOARD_TITLE} RECOVERY OS (p5 Read-Only, Buildroot minimal)
 Tools: dropbear, dhcpcd, dd, rauc, fw_printenv/fw_setenv
 Restore example:
   rauc install /data/buildroot-${BOARD}.raucb
   fw_setenv BOOT_ORDER "A B"
   fw_setenv BOOT_A_LEFT 3
   fw_setenv BOOT_B_LEFT 3
   reboot
============================================================
EOF

# RAUC configuration & shared dev keyring
mkdir -p "${TARGET_DIR}/etc/rauc"
cp -f "${OTA_DIR}/system-${BOARD}.conf" "${TARGET_DIR}/etc/rauc/system.conf"
cp -f "${OTA_DIR}/keys/dev/ca.cert.pem" "${TARGET_DIR}/etc/rauc/ca.cert.pem"

# U-Boot environment access via raw redundant MMC gap (14 MiB / 15 MiB)
cp -f "${FW_ENV_CFG}" "${TARGET_DIR}/etc/fw_env.config"

# Flatten DTB into /boot/<dtb> if Buildroot installed it under /boot/<vendor>/
if [[ -f "${TARGET_DIR}/boot/${DTB_SUBDIR}/${DTB_NAME}" && ! -f "${TARGET_DIR}/boot/${DTB_NAME}" ]]; then
    cp -f "${TARGET_DIR}/boot/${DTB_SUBDIR}/${DTB_NAME}" "${TARGET_DIR}/boot/${DTB_NAME}"
fi

# Mountpoints for fixed p1 (/boot/firmware) and persistent p6 (/data)
mkdir -p "${TARGET_DIR}/boot/firmware" "${TARGET_DIR}/data"

# Read-only rootfs fstab with tmpfs for mutable runtime dirs
cat <<'EOF' > "${TARGET_DIR}/etc/fstab"
/dev/root	/		ext4	ro,noatime	0	1
proc		/proc		proc	defaults	0	0
devpts		/dev/pts	devpts	defaults,gid=5,mode=620,ptmxmode=0666	0	0
tmpfs		/dev/shm	tmpfs	mode=1777	0	0
tmpfs		/tmp		tmpfs	mode=1777	0	0
tmpfs		/run		tmpfs	mode=0755,nosuid,nodev	0	0
tmpfs		/var/log	tmpfs	mode=0755	0	0
tmpfs		/var/lib/dhcpcd	tmpfs	mode=0755	0	0
sysfs		/sys		sysfs	defaults	0	0
LABEL=BOOT	/boot/firmware	vfat	ro,nofail	0	0
LABEL=data	/data		ext4	defaults,nofail	0	2
EOF

# Redirect /etc/dropbear to writable /tmp/dropbear on RO rootfs
rm -rf "${TARGET_DIR}/etc/dropbear"
ln -sf /tmp/dropbear "${TARGET_DIR}/etc/dropbear"

mkdir -p "${TARGET_DIR}/etc/init.d"
cat <<'EOF' > "${TARGET_DIR}/etc/init.d/S20powersave"
#!/bin/sh
case "$1" in
    start)
        for gov in /sys/devices/system/cpu/cpu*/cpufreq/scaling_governor; do
            if [ -w "$gov" ]; then
                echo powersave > "$gov" 2>/dev/null || true
            fi
        done
        ;;
    stop|restart)
        ;;
esac
exit 0
EOF
chmod +x "${TARGET_DIR}/etc/init.d/S20powersave"

cat <<'EOF' > "${TARGET_DIR}/etc/init.d/S49dropbear-ro"
#!/bin/sh
case "$1" in
    start)
        mkdir -p /tmp/dropbear
        ;;
esac
exit 0
EOF
chmod +x "${TARGET_DIR}/etc/init.d/S49dropbear-ro"
