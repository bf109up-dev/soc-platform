#!/usr/bin/env bash
set -euo pipefail

BOARD_DIR="$(dirname "$0")"
REPO_ROOT="$(cd "${BOARD_DIR}/../../../../.." && pwd)"

# Ensure common headless config.txt / cmdline.txt are applied before genimage
if [[ -d "${BINARIES_DIR}/rpi-firmware" ]]; then
    cp -f "${REPO_ROOT}/common/configs/config.txt" "${BINARIES_DIR}/rpi-firmware/config.txt"
    cp -f "${REPO_ROOT}/common/configs/cmdline.txt" "${BINARIES_DIR}/rpi-firmware/cmdline.txt"
fi

# Delegate to Buildroot's upstream raspberrypi3-64 post-image.sh
exec "board/raspberrypi3-64/post-image.sh" "$@"
