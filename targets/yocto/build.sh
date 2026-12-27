#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
BOARD="${BOARD:-rpi3}"
CACHE_DL="${ROOT_DIR}/cache/dl"
CACHE_SSTATE="${ROOT_DIR}/cache/sstate"
DOCKER_IMG="rpi-fw-yocto:latest"

case "${BOARD}" in
    rpi3)
        KAS_FILE="/workspace/targets/yocto/kas/board/rpi3-64.yml"
        MACHINE="raspberrypi3-64"
        DTBS=("bcm2710-rpi-3-b.dtb" "bcm2710-rpi-3-b-plus.dtb")
        BUILD_DIR="${ROOT_DIR}/targets/yocto/build"
        ;;
    odroid-c2)
        KAS_FILE="/workspace/targets/yocto/kas/base/scarthgap.yml:/workspace/targets/yocto/kas/board/odroid-c2.yml"
        MACHINE="hardkernel-odroidc2"
        DTBS=("meson-gxbb-odroidc2.dtb")
        BUILD_DIR="${ROOT_DIR}/targets/yocto/build-odroid-c2"
        ;;
    odroid-xu4)
        echo "[ERROR] Yocto kas config for odroid-xu4 is not yet enabled (add meta-odroid + kas/board/odroid-xu4.yml)."
        exit 1
        ;;
    odroid-c1)
        echo "[ERROR] odroid-c1 (S805, 1 GB RAM) is Buildroot-only by policy."
        exit 1
        ;;
    *)
        echo "[ERROR] Unsupported BOARD for Yocto: ${BOARD}"
        echo "Supported: rpi3 (planned: odroid-c2, odroid-xu4)"
        exit 1
        ;;
esac

DEPLOY_DIR="${BUILD_DIR}/tmp/deploy/images/${MACHINE}"
OUT_DIR="${ROOT_DIR}/out/${BOARD}/yocto"

mkdir -p "${BUILD_DIR}" "${OUT_DIR}" "${CACHE_DL}" "${CACHE_SSTATE}"

echo "Building Yocto (scarthgap) target (BOARD=${BOARD}, MACHINE=${MACHINE}) via kas in Docker..."
docker run --rm \
    -u "$(id -u):$(id -g)" \
    -v "${ROOT_DIR}:/workspace" \
    -w /workspace \
    -e KAS_WORK_DIR=/workspace/targets/yocto \
    -e KAS_BUILD_DIR="/workspace/${BUILD_DIR#${ROOT_DIR}/}" \
    "${DOCKER_IMG}" \
    kas build "${KAS_FILE}"

echo "Collecting artifacts into ${OUT_DIR}..."
WIC_IMG="${DEPLOY_DIR}/plat-fw-image-${MACHINE}.rootfs.wic"
if [[ ! -f "${WIC_IMG}" ]]; then
    WIC_IMG="$(find "${DEPLOY_DIR}" -maxdepth 1 -name "plat-fw-image-${MACHINE}*.wic" | head -n 1 || true)"
fi

if [[ -n "${WIC_IMG}" && -f "${WIC_IMG}" ]]; then
    cp -f "${WIC_IMG}" "${OUT_DIR}/sdcard.img"
else
    echo "[WARN] Uncompressed .wic image not found in ${DEPLOY_DIR}"
fi

if [[ -f "${DEPLOY_DIR}/Image" ]]; then
    cp -f "${DEPLOY_DIR}/Image" "${OUT_DIR}/Image"
elif [[ -f "${DEPLOY_DIR}/fitImage" ]]; then
    cp -f "${DEPLOY_DIR}/fitImage" "${OUT_DIR}/fitImage"
else
    echo "[WARN] Kernel image (Image/fitImage) not found in ${DEPLOY_DIR}"
fi
for dtb in "${DTBS[@]}"; do
    if [[ -f "${DEPLOY_DIR}/${dtb}" ]]; then
        cp -f "${DEPLOY_DIR}/${dtb}" "${OUT_DIR}/${dtb}"
    fi
done

echo "[DONE] Yocto artifacts ready in ${OUT_DIR}"
ls -lh "${OUT_DIR}"
