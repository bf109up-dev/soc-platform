#!/usr/bin/env bash
set -euo pipefail

BOARD_DIR="$(dirname "$0")"
REPO_ROOT="$(cd "${BOARD_DIR}/../../../../.." && pwd)"
GENIMAGE_CFG="${BOARD_DIR}/genimage.cfg"
GENIMAGE_TMP="${BUILD_DIR}/genimage.tmp"

# Ensure common headless config.txt / cmdline.txt are applied before genimage
if [[ -d "${BINARIES_DIR}/rpi-firmware" ]]; then
    cp -f "${REPO_ROOT}/common/configs/config.txt" "${BINARIES_DIR}/rpi-firmware/config.txt"
    cp -f "${REPO_ROOT}/common/configs/cmdline.txt" "${BINARIES_DIR}/rpi-firmware/cmdline.txt"
fi

rm -rf "${GENIMAGE_TMP}"
mkdir -p "${GENIMAGE_TMP}"

trap 'rm -rf "${GENIMAGE_TMP}"' EXIT

genimage \
    --rootpath "${TARGET_DIR}" \
    --tmppath "${GENIMAGE_TMP}" \
    --inputpath "${BINARIES_DIR}" \
    --outputpath "${BINARIES_DIR}" \
    --config "${GENIMAGE_CFG}"
