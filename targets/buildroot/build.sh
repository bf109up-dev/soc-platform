#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
BR_BRANCH="${BR_BRANCH:-2025.02.x}"
BR_DIR="${ROOT_DIR}/upstream/buildroot"
EXT_DIR="${ROOT_DIR}/targets/buildroot/external"
OUT_WORK="${ROOT_DIR}/targets/buildroot/output"
OUT_DIR="${ROOT_DIR}/out/buildroot"
CACHE_DL="${ROOT_DIR}/cache/dl"
DOCKER_IMG="rpi-fw-buildroot:latest"

mkdir -p "${ROOT_DIR}/upstream" "${OUT_WORK}" "${OUT_DIR}" "${CACHE_DL}"

if [[ ! -d "${BR_DIR}/.git" ]]; then
    echo "Cloning Buildroot (${BR_BRANCH}) into ${BR_DIR}..."
    git clone --depth 1 --branch "${BR_BRANCH}" https://github.com/buildroot/buildroot.git "${BR_DIR}"
fi

echo "Building Buildroot target (rpi3_fw_defconfig) in Docker..."
docker run --rm \
    -u "$(id -u):$(id -g)" \
    -v "${ROOT_DIR}:/workspace" \
    -w /workspace/upstream/buildroot \
    -e BR2_DL_DIR=/workspace/cache/dl \
    -e BR2_EXTERNAL=/workspace/targets/buildroot/external \
    "${DOCKER_IMG}" \
    bash -c "set -euo pipefail
        make O=/workspace/targets/buildroot/output rpi3_fw_defconfig
        make O=/workspace/targets/buildroot/output -j8"

echo "Collecting artifacts into ${OUT_DIR}..."
cp -f "${OUT_WORK}/images/sdcard.img" "${OUT_DIR}/sdcard.img"
cp -f "${OUT_WORK}/images/Image" "${OUT_DIR}/Image"
cp -f "${OUT_WORK}/images/bcm2710-rpi-3-b.dtb" "${OUT_DIR}/bcm2710-rpi-3-b.dtb"
if [[ -f "${OUT_WORK}/images/bcm2710-rpi-3-b-plus.dtb" ]]; then
    cp -f "${OUT_WORK}/images/bcm2710-rpi-3-b-plus.dtb" "${OUT_DIR}/bcm2710-rpi-3-b-plus.dtb"
fi

echo "[DONE] Buildroot artifacts ready in ${OUT_DIR}"
ls -lh "${OUT_DIR}"
