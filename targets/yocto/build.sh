#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
KAS_FILE="/workspace/targets/yocto/kas/rpi3-64.yml"
BUILD_DIR="${ROOT_DIR}/targets/yocto/build"
DEPLOY_DIR="${BUILD_DIR}/tmp/deploy/images/raspberrypi3-64"
OUT_DIR="${ROOT_DIR}/out/yocto"
CACHE_DL="${ROOT_DIR}/cache/dl"
CACHE_SSTATE="${ROOT_DIR}/cache/sstate"
DOCKER_IMG="rpi-fw-yocto:latest"

mkdir -p "${BUILD_DIR}" "${OUT_DIR}" "${CACHE_DL}" "${CACHE_SSTATE}"

echo "Building Yocto (scarthgap) target (raspberrypi3-64) via kas in Docker..."
docker run --rm \
    -u "$(id -u):$(id -g)" \
    -v "${ROOT_DIR}:/workspace" \
    -w /workspace \
    -e KAS_WORK_DIR=/workspace/targets/yocto \
    -e KAS_BUILD_DIR=/workspace/targets/yocto/build \
    "${DOCKER_IMG}" \
    kas build "${KAS_FILE}"

echo "Collecting artifacts into ${OUT_DIR}..."
WIC_IMG="${DEPLOY_DIR}/rpi-fw-image-raspberrypi3-64.rootfs.wic"
if [[ ! -f "${WIC_IMG}" ]]; then
    WIC_IMG="$(find "${DEPLOY_DIR}" -maxdepth 1 -name "rpi-fw-image-raspberrypi3-64*.wic" | head -n 1 || true)"
fi

if [[ -n "${WIC_IMG}" && -f "${WIC_IMG}" ]]; then
    cp -f "${WIC_IMG}" "${OUT_DIR}/sdcard.img"
else
    echo "[WARN] Uncompressed .wic image not found in ${DEPLOY_DIR}"
fi

cp -f "${DEPLOY_DIR}/Image" "${OUT_DIR}/Image"
cp -f "${DEPLOY_DIR}/bcm2710-rpi-3-b.dtb" "${OUT_DIR}/bcm2710-rpi-3-b.dtb"
if [[ -f "${DEPLOY_DIR}/bcm2710-rpi-3-b-plus.dtb" ]]; then
    cp -f "${DEPLOY_DIR}/bcm2710-rpi-3-b-plus.dtb" "${OUT_DIR}/bcm2710-rpi-3-b-plus.dtb"
fi

echo "[DONE] Yocto artifacts ready in ${OUT_DIR}"
ls -lh "${OUT_DIR}"
