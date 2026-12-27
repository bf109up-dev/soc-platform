#!/usr/bin/env bash
set -euo pipefail

TARGET_DIR="$1"
BOARD_DIR="$(dirname "$0")"
REPO_ROOT="$(cd "${BOARD_DIR}/../../../../.." && pwd)"
OTA_DIR="${REPO_ROOT}/common/ota"

mkdir -p "${TARGET_DIR}/etc/network"
cat <<'EOF' > "${TARGET_DIR}/etc/network/interfaces"
auto lo
iface lo inet loopback

auto eth0
iface eth0 inet dhcp
EOF

if [[ -f "${TARGET_DIR}/etc/ssh/sshd_config" ]]; then
    sed -i 's/^#\?PermitRootLogin.*/PermitRootLogin yes/' "${TARGET_DIR}/etc/ssh/sshd_config"
fi

cat <<'EOF' > "${TARGET_DIR}/etc/motd"
Welcome to RPi 3 Multi-Target Firmware (Buildroot aarch64 A/B + RAUC)
Run 'fw-hello' to inspect active slot, OS, kernel, and memory info.
Run 'rauc status' to inspect A/B slot status.
EOF

# RAUC configuration & shared dev keyring
mkdir -p "${TARGET_DIR}/etc/rauc"
cp -f "${OTA_DIR}/system-rpi3.conf" "${TARGET_DIR}/etc/rauc/system.conf"
cp -f "${OTA_DIR}/keys/dev/ca.cert.pem" "${TARGET_DIR}/etc/rauc/ca.cert.pem"

# U-Boot environment access via /boot/firmware/uboot.env
cp -f "${OTA_DIR}/fw_env.config" "${TARGET_DIR}/etc/fw_env.config"

# Mountpoints for fixed p1 (/boot/firmware) and persistent p5 (/data)
mkdir -p "${TARGET_DIR}/boot/firmware" "${TARGET_DIR}/data"

grep -q '/boot/firmware' "${TARGET_DIR}/etc/fstab" 2>/dev/null || \
    echo '/dev/mmcblk0p1	/boot/firmware	vfat	defaults,nofail	0	2' >> "${TARGET_DIR}/etc/fstab"
grep -q ' /data ' "${TARGET_DIR}/etc/fstab" 2>/dev/null || \
    echo '/dev/mmcblk0p5	/data	ext4	defaults,nofail	0	2' >> "${TARGET_DIR}/etc/fstab"

# Mark active slot good on successful boot (resets BOOT_A_LEFT/BOOT_B_LEFT to 3)
mkdir -p "${TARGET_DIR}/etc/init.d"
cat <<'EOF' > "${TARGET_DIR}/etc/init.d/S99rauc-mark-good"
#!/bin/sh
case "$1" in
    start)
        if grep -qE 'rauc\.slot=(A|B)' /proc/cmdline; then
            echo "Marking current RAUC slot as good..."
            /usr/bin/rauc status mark-good || echo "[WARN] rauc mark-good failed"
        fi
        ;;
    stop|restart)
        ;;
esac
exit 0
EOF
chmod +x "${TARGET_DIR}/etc/init.d/S99rauc-mark-good"

# Apply U-Boot config.txt into images dir if available
if [[ -n "${BINARIES_DIR:-}" && -d "${BINARIES_DIR}/rpi-firmware" ]]; then
    cp -f "${BOARD_DIR}/boot/config-ab.txt" "${BINARIES_DIR}/rpi-firmware/config.txt"
fi
