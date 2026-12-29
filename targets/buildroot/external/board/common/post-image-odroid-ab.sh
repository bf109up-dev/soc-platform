#!/usr/bin/env bash
set -euo pipefail

BINARIES_DIR="$1"
BOARD="${2:-}"
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/../../../../.." && pwd)"
OTA_DIR="${REPO_ROOT}/common/ota"
KEY_DIR="${OTA_DIR}/keys/dev"
BUNDLE_TMP="${BUILD_DIR}/rauc-bundle.tmp"
BUNDLE_OUT="${BINARIES_DIR}/buildroot-${BOARD}.raucb"

case "${BOARD}" in
    odroid-c2)
        BOARD_DESC="ODROID-C2 Buildroot A/B Rootfs + Kernel + DTB"
        # Package Amlogic BL30/BL301/BL31 + U-Boot (BL33) into FIP and sign with BL2
        "${HOST_DIR}/bin/fip_create" \
            --bl30 "${BINARIES_DIR}/bl30.bin" \
            --bl301 "${BINARIES_DIR}/bl301.bin" \
            --bl31 "${BINARIES_DIR}/bl31.bin" \
            --bl33 "${BINARIES_DIR}/u-boot.bin" \
            "${BINARIES_DIR}/fip.bin"

        "${HOST_DIR}/bin/fip_create" --dump "${BINARIES_DIR}/fip.bin"

        cat "${BINARIES_DIR}/bl2.package" "${BINARIES_DIR}/fip.bin" \
            > "${BINARIES_DIR}/boot_new.bin"

        "${HOST_DIR}/bin/amlbootsig" "${BINARIES_DIR}/boot_new.bin" "${BINARIES_DIR}/u-boot.img"

        dd if="${BINARIES_DIR}/u-boot.img" of="${BINARIES_DIR}/uboot-odc2.img" bs=512 skip=96
        ;;
    odroid-xu4)
        BOARD_DESC="ODROID-XU4 Buildroot A/B Rootfs + Kernel + DTB"
        ;;
    odroid-c1)
        BOARD_DESC="ODROID-C1 Buildroot A/B Rootfs + Kernel + DTB"
        ;;
    *)
        echo "[ERROR] Unsupported ODROID board for post-image-odroid-ab.sh: '${BOARD}'"
        exit 1
        ;;
esac

# Build signed RAUC verity bundle containing rootfs.ext4 (with /boot/ kernel + DTB)
rm -rf "${BUNDLE_TMP}" "${BUNDLE_OUT}"
mkdir -p "${BUNDLE_TMP}"
trap 'rm -rf "${BUNDLE_TMP}"' EXIT

cp -f "${BINARIES_DIR}/rootfs.ext4" "${BUNDLE_TMP}/rootfs.ext4"

VERSION="buildroot-2025.02.x-$(date -u +%Y%m%d)"
cat > "${BUNDLE_TMP}/manifest.raucm" <<EOF
[update]
compatible=soc-platform-${BOARD}
version=${VERSION}
description=${BOARD_DESC}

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
