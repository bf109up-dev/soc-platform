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

# U-Boot environment access via raw redundant MMC gap (14 MiB / 15 MiB)
cp -f "${OTA_DIR}/fw_env.config" "${TARGET_DIR}/etc/fw_env.config"

# Mountpoints for fixed p1 (/boot/firmware RO) and persistent p5 (/data by LABEL)
mkdir -p "${TARGET_DIR}/boot/firmware" "${TARGET_DIR}/data"

touch "${TARGET_DIR}/etc/fstab"
sed -i -E '/[[:space:]]\/boot\/firmware[[:space:]]/d; /[[:space:]]\/data[[:space:]]/d' "${TARGET_DIR}/etc/fstab"
echo '/dev/mmcblk0p1	/boot/firmware	vfat	ro,nofail	0	0' >> "${TARGET_DIR}/etc/fstab"
echo 'LABEL=data	/data	ext4	defaults,nofail	0	2' >> "${TARGET_DIR}/etc/fstab"

# Offline recovery partition updater
install -m 0755 "${OTA_DIR}/update-recovery.sh" "${TARGET_DIR}/usr/sbin/update-recovery.sh"

# Hardware watchdog client (max 15s timeout for bcm2835-wdt)
mkdir -p "${TARGET_DIR}/etc/init.d"
cat <<'EOF' > "${TARGET_DIR}/etc/init.d/S10watchdog"
#!/bin/sh
case "$1" in
    start)
        if [ -c /dev/watchdog ]; then
            echo "Starting hardware watchdog daemon (t=5s, T=15s)..."
            /sbin/watchdog -t 5 -T 15 /dev/watchdog
        fi
        ;;
    stop|restart)
        ;;
esac
exit 0
EOF
chmod +x "${TARGET_DIR}/etc/init.d/S10watchdog"

# Mark active slot good on successful boot (resets BOOT_A_LEFT/BOOT_B_LEFT to 3)
cat <<'EOF' > "${TARGET_DIR}/etc/init.d/S99rauc-mark-good"
#!/bin/sh
case "$1" in
    start)
        if grep -qE 'rauc\.slot=(A|B)' /proc/cmdline; then
            if grep -q ' /data ' /proc/mounts && /usr/bin/fw-hello >/dev/null 2>&1; then
                echo "Marking current RAUC slot as good..."
                /usr/bin/rauc status mark-good || echo "[WARN] rauc mark-good failed"
            else
                echo "[ERROR] OTA healthcheck failed; skipping rauc mark-good"
                exit 1
            fi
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
