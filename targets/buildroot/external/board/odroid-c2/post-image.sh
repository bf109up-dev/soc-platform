#!/usr/bin/env bash
set -euo pipefail

BOARD_DIR="$(dirname "$0")"
GENIMAGE_CFG="${BOARD_DIR}/genimage.cfg"
GENIMAGE_TMP="${BUILD_DIR}/genimage.tmp"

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

rm -rf "${GENIMAGE_TMP}"
mkdir -p "${GENIMAGE_TMP}"
trap 'rm -rf "${GENIMAGE_TMP}"' EXIT

genimage \
    --rootpath "${TARGET_DIR}" \
    --tmppath "${GENIMAGE_TMP}" \
    --inputpath "${BINARIES_DIR}" \
    --outputpath "${BINARIES_DIR}" \
    --config "${GENIMAGE_CFG}"
