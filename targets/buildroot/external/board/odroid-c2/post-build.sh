#!/usr/bin/env bash
set -euo pipefail

TARGET_DIR="$1"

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
Welcome to ODROID-C2 Firmware (Buildroot aarch64)
Run 'fw-hello' to inspect OS, kernel, and memory info.
EOF
