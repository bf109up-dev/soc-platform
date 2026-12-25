#!/usr/bin/env bash
set -euo pipefail

TARGET_DIR="$1"
BOARD_DIR="$(dirname "$0")"
REPO_ROOT="$(cd "${BOARD_DIR}/../../../../.." && pwd)"

# Copy common boot config templates when staging exists
mkdir -p "${TARGET_DIR}/etc/network"
cat <<'EOF' > "${TARGET_DIR}/etc/network/interfaces"
auto lo
iface lo inet loopback

auto eth0
iface eth0 inet dhcp
EOF

# Allow root SSH login with password for initial bring-up
if [[ -f "${TARGET_DIR}/etc/ssh/sshd_config" ]]; then
    sed -i 's/^#\?PermitRootLogin.*/PermitRootLogin yes/' "${TARGET_DIR}/etc/ssh/sshd_config"
fi

# Add a clear MOTD
cat <<'EOF' > "${TARGET_DIR}/etc/motd"
Welcome to RPi 3 Multi-Target Firmware (Buildroot aarch64)
Run 'fw-hello' to inspect OS, kernel, and memory info.
EOF

# Copy custom common config.txt into buildroot images dir if available
if [[ -n "${BINARIES_DIR:-}" && -d "${BINARIES_DIR}/rpi-firmware" ]]; then
    cp -f "${REPO_ROOT}/common/configs/config.txt" "${BINARIES_DIR}/rpi-firmware/config.txt"
    cp -f "${REPO_ROOT}/common/configs/cmdline.txt" "${BINARIES_DIR}/rpi-firmware/cmdline.txt"
fi
