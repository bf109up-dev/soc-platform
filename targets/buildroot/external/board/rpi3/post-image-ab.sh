#!/usr/bin/env bash
set -euo pipefail

BOARD_DIR="$(dirname "$0")"
REPO_ROOT="$(cd "${BOARD_DIR}/../../../../.." && pwd)"
OTA_DIR="${REPO_ROOT}/common/ota"
KEY_DIR="${OTA_DIR}/keys/dev"
BUNDLE_TMP="${BUILD_DIR}/rauc-bundle.tmp"
BUNDLE_OUT="${BINARIES_DIR}/buildroot-rpi3.raucb"

# Ensure U-Boot config.txt is applied
if [[ -d "${BINARIES_DIR}/rpi-firmware" ]]; then
    cp -f "${BOARD_DIR}/boot/config-ab.txt" "${BINARIES_DIR}/rpi-firmware/config.txt"
fi

# Build signed RAUC verity bundle containing rootfs.ext4 (with /boot/Image + DTBs)
rm -rf "${BUNDLE_TMP}" "${BUNDLE_OUT}"
mkdir -p "${BUNDLE_TMP}"
trap 'rm -rf "${BUNDLE_TMP}"' EXIT

cp -f "${BINARIES_DIR}/rootfs.ext4" "${BUNDLE_TMP}/rootfs.ext4"

VERSION="buildroot-2025.02.x-$(date -u +%Y%m%d)"
cat > "${BUNDLE_TMP}/manifest.raucm" <<EOF
[update]
compatible=soc-platform-rpi3
version=${VERSION}
description=RPi 3 Buildroot A/B Rootfs + Kernel + DTBs

[bundle]
format=verity

[image.rootfs]
filename=rootfs.ext4
EOF

"${HOST_DIR}/bin/rauc" bundle \
    --cert="${KEY_DIR}/development-1.cert.pem" \
    --key="${KEY_DIR}/private/development-1.key.pem" \
    "${BUNDLE_TMP}" \
    "${BUNDLE_OUT}"

echo "[DONE] Created signed Buildroot RAUC bundle: ${BUNDLE_OUT}"
