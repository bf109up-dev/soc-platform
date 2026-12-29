#!/usr/bin/env bash
set -euo pipefail

TARGET_DIR="$1"
BOARD="${2:-}"
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/../../../../.." && pwd)"
OTA_DIR="${REPO_ROOT}/common/ota"

case "${BOARD}" in
    odroid-c2)
        BOARD_TITLE="ODROID-C2 (Amlogic S905, aarch64)"
        DTB_NAME="meson-gxbb-odroidc2.dtb"
        DTB_SUBDIR="amlogic"
        FW_ENV_CFG="${OTA_DIR}/fw_env.config"
        ;;
    odroid-xu4)
        BOARD_TITLE="ODROID-XU4 (Samsung Exynos5422, armhf)"
        DTB_NAME="exynos5422-odroidxu4.dtb"
        DTB_SUBDIR="samsung"
        FW_ENV_CFG="${OTA_DIR}/fw_env-odroid-xu4.config"
        ;;
    odroid-c1)
        BOARD_TITLE="ODROID-C1 (Amlogic S805, armhf)"
        DTB_NAME="meson8b-odroidc1.dtb"
        DTB_SUBDIR="amlogic"
        FW_ENV_CFG="${OTA_DIR}/fw_env.config"
        ;;
    *)
        echo "[ERROR] Unsupported ODROID board for post-build-odroid-ab.sh: '${BOARD}'"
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

if [[ -f "${TARGET_DIR}/etc/ssh/sshd_config" ]]; then
    sed -i 's/^#\?PermitRootLogin.*/PermitRootLogin yes/' "${TARGET_DIR}/etc/ssh/sshd_config"
fi

cat <<EOF > "${TARGET_DIR}/etc/motd"
Welcome to ${BOARD_TITLE} Firmware (Buildroot A/B + RAUC)
Run 'fw-hello' to inspect active slot, OS, kernel, and memory info.
Run 'rauc status' to inspect A/B slot status.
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

# Mountpoints for fixed p1 (/boot/firmware RO) and persistent p6 (/data by LABEL)
mkdir -p "${TARGET_DIR}/boot/firmware" "${TARGET_DIR}/data"

touch "${TARGET_DIR}/etc/fstab"
sed -i -E '/[[:space:]]\/boot\/firmware[[:space:]]/d; /[[:space:]]\/data[[:space:]]/d' "${TARGET_DIR}/etc/fstab"
echo 'LABEL=BOOT	/boot/firmware	vfat	ro,nofail	0	0' >> "${TARGET_DIR}/etc/fstab"
echo 'LABEL=data	/data	ext4	defaults,nofail	0	2' >> "${TARGET_DIR}/etc/fstab"

# Offline recovery partition updater
install -m 0755 "${OTA_DIR}/update-recovery.sh" "${TARGET_DIR}/usr/sbin/update-recovery.sh"

# Hardware watchdog client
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
