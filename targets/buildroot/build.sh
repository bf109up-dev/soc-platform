#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
BOARD="${BOARD:-rpi3}"
BR_BRANCH="${BR_BRANCH:-2025.02.x}"
BR_DIR="${ROOT_DIR}/upstream/buildroot"
EXT_DIR="${ROOT_DIR}/targets/buildroot/external"
CACHE_DL="${ROOT_DIR}/cache/dl"
DOCKER_IMG="rpi-fw-buildroot:latest"

case "${BOARD}" in
    rpi3)
        DEFCONFIG="rpi3_fw_defconfig"
        KERNEL_IMG="Image"
        DTBS=("bcm2710-rpi-3-b.dtb" "bcm2710-rpi-3-b-plus.dtb")
        OUT_WORK="${ROOT_DIR}/targets/buildroot/output"
        ;;
    rpi4)
        DEFCONFIG="rpi4_fw_defconfig"
        KERNEL_IMG="Image"
        DTBS=("bcm2711-rpi-4-b.dtb" "bcm2711-rpi-400.dtb" "bcm2711-rpi-cm4.dtb" "bcm2711-rpi-cm4s.dtb")
        OUT_WORK="${ROOT_DIR}/targets/buildroot/output-${BOARD}"
        ;;
    rpi3-ab)
        DEFCONFIG="rpi3_ab_defconfig"
        KERNEL_IMG="Image"
        DTBS=("bcm2710-rpi-3-b.dtb" "bcm2710-rpi-3-b-plus.dtb")
        OUT_WORK="${ROOT_DIR}/targets/buildroot/output-rpi3-ab"
        "${ROOT_DIR}/common/ota/gen-dev-keys.sh"
        ;;
    rpi3-recovery)
        DEFCONFIG="rpi3_recovery_defconfig"
        KERNEL_IMG="Image"
        DTBS=("bcm2710-rpi-3-b.dtb" "bcm2710-rpi-3-b-plus.dtb")
        OUT_WORK="${ROOT_DIR}/targets/buildroot/output-rpi3-recovery"
        "${ROOT_DIR}/common/ota/gen-dev-keys.sh"
        ;;
    odroid-c2)
        DEFCONFIG="odroid-c2_fw_defconfig"
        KERNEL_IMG="Image"
        DTBS=("meson-gxbb-odroidc2.dtb")
        OUT_WORK="${ROOT_DIR}/targets/buildroot/output-${BOARD}"
        ;;
    odroid-xu4)
        DEFCONFIG="odroid-xu4_fw_defconfig"
        KERNEL_IMG="zImage"
        DTBS=("exynos5422-odroidxu4.dtb")
        OUT_WORK="${ROOT_DIR}/targets/buildroot/output-${BOARD}"
        ;;
    odroid-c1)
        DEFCONFIG="odroid-c1_fw_defconfig"
        KERNEL_IMG="zImage"
        DTBS=("meson8b-odroidc1.dtb")
        OUT_WORK="${ROOT_DIR}/targets/buildroot/output-${BOARD}"
        ;;
    odroid-c2-ab)
        DEFCONFIG="odroid-c2_ab_defconfig"
        KERNEL_IMG="Image"
        DTBS=("meson-gxbb-odroidc2.dtb")
        OUT_WORK="${ROOT_DIR}/targets/buildroot/output-odroid-c2-ab"
        "${ROOT_DIR}/common/ota/gen-dev-keys.sh"
        ;;
    odroid-c2-recovery)
        DEFCONFIG="odroid-c2_recovery_defconfig"
        KERNEL_IMG="Image"
        DTBS=("meson-gxbb-odroidc2.dtb")
        OUT_WORK="${ROOT_DIR}/targets/buildroot/output-odroid-c2-recovery"
        "${ROOT_DIR}/common/ota/gen-dev-keys.sh"
        ;;
    odroid-xu4-ab)
        DEFCONFIG="odroid-xu4_ab_defconfig"
        KERNEL_IMG="zImage"
        DTBS=("exynos5422-odroidxu4.dtb")
        OUT_WORK="${ROOT_DIR}/targets/buildroot/output-odroid-xu4-ab"
        "${ROOT_DIR}/common/ota/gen-dev-keys.sh"
        ;;
    odroid-xu4-recovery)
        DEFCONFIG="odroid-xu4_recovery_defconfig"
        KERNEL_IMG="zImage"
        DTBS=("exynos5422-odroidxu4.dtb")
        OUT_WORK="${ROOT_DIR}/targets/buildroot/output-odroid-xu4-recovery"
        "${ROOT_DIR}/common/ota/gen-dev-keys.sh"
        ;;
    odroid-c1-ab)
        DEFCONFIG="odroid-c1_ab_defconfig"
        KERNEL_IMG="zImage"
        DTBS=("meson8b-odroidc1.dtb")
        OUT_WORK="${ROOT_DIR}/targets/buildroot/output-odroid-c1-ab"
        "${ROOT_DIR}/common/ota/gen-dev-keys.sh"
        ;;
    odroid-c1-recovery)
        DEFCONFIG="odroid-c1_recovery_defconfig"
        KERNEL_IMG="zImage"
        DTBS=("meson8b-odroidc1.dtb")
        OUT_WORK="${ROOT_DIR}/targets/buildroot/output-odroid-c1-recovery"
        "${ROOT_DIR}/common/ota/gen-dev-keys.sh"
        ;;
    *)
        echo "[ERROR] Unsupported BOARD for Buildroot: ${BOARD}"
        echo "Supported: rpi3, rpi4, rpi3-ab, rpi3-recovery, odroid-c2, odroid-c2-ab, odroid-c2-recovery, odroid-xu4, odroid-xu4-ab, odroid-xu4-recovery, odroid-c1, odroid-c1-ab, odroid-c1-recovery"
        exit 1
        ;;
esac

OUT_DIR="${ROOT_DIR}/out/${BOARD}/buildroot"
mkdir -p "${ROOT_DIR}/upstream" "${OUT_WORK}" "${OUT_DIR}" "${CACHE_DL}"

if [[ ! -d "${BR_DIR}/.git" ]]; then
    echo "Cloning Buildroot (${BR_BRANCH}) into ${BR_DIR}..."
    git clone --depth 1 --branch "${BR_BRANCH}" https://github.com/buildroot/buildroot.git "${BR_DIR}"
fi

OUT_WORK_CONTAINER="/workspace/${OUT_WORK#${ROOT_DIR}/}"
echo "Building Buildroot target (BOARD=${BOARD}, defconfig=${DEFCONFIG}) in Docker..."
docker run --rm \
    -u "$(id -u):$(id -g)" \
    -v "${ROOT_DIR}:/workspace" \
    -w /workspace/upstream/buildroot \
    -e BR2_DL_DIR=/workspace/cache/dl \
    -e BR2_EXTERNAL=/workspace/targets/buildroot/external \
    "${DOCKER_IMG}" \
    bash -c "set -euo pipefail
        make O=${OUT_WORK_CONTAINER} ${DEFCONFIG}
        make O=${OUT_WORK_CONTAINER} -j8"

echo "Collecting artifacts into ${OUT_DIR}..."
if [[ -f "${OUT_WORK}/images/sdcard.img" ]]; then
    cp -f "${OUT_WORK}/images/sdcard.img" "${OUT_DIR}/sdcard.img"
fi
if [[ -f "${OUT_WORK}/images/rootfs.ext4" ]]; then
    cp -f "${OUT_WORK}/images/rootfs.ext4" "${OUT_DIR}/rootfs.ext4"
fi
if [[ -f "${OUT_WORK}/images/buildroot-rpi3.raucb" ]]; then
    mkdir -p "${ROOT_DIR}/out/ota"
    cp -f "${OUT_WORK}/images/buildroot-rpi3.raucb" "${ROOT_DIR}/out/ota/buildroot-rpi3.raucb"
fi
for rauc_board in odroid-c2 odroid-xu4 odroid-c1; do
    if [[ -f "${OUT_WORK}/images/buildroot-${rauc_board}.raucb" ]]; then
        mkdir -p "${ROOT_DIR}/out/ota/${rauc_board}"
        cp -f "${OUT_WORK}/images/buildroot-${rauc_board}.raucb" "${ROOT_DIR}/out/ota/${rauc_board}/buildroot-${rauc_board}.raucb"
    fi
done
if [[ -f "${OUT_WORK}/images/${KERNEL_IMG}" ]]; then
    cp -f "${OUT_WORK}/images/${KERNEL_IMG}" "${OUT_DIR}/${KERNEL_IMG}"
fi
for dtb in "${DTBS[@]}"; do
    if [[ -f "${OUT_WORK}/images/${dtb}" ]]; then
        cp -f "${OUT_WORK}/images/${dtb}" "${OUT_DIR}/${dtb}"
    fi
done

echo "[DONE] Buildroot artifacts ready in ${OUT_DIR}"
ls -lh "${OUT_DIR}"
