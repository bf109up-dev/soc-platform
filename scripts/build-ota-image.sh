#!/usr/bin/env bash
# Assemble A/B + Recovery + Data OTA SD card image and collect signed RAUC bundles.
#   BOARD=rpi3      -> out/ota/sdcard-ab.img (5-partition hybrid MBR/GPT)
#   BOARD=odroid-*  -> out/ota/<board>/sdcard-ab.img (pure MBR with p4 extended -> p5/p6)
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BOARD="${BOARD:-rpi3}"
DOCKER_IMG="rpi-fw-buildroot:latest"

case "${BOARD}" in
    rpi3)
        BR_AB_OUT="${ROOT_DIR}/targets/buildroot/output-rpi3-ab"
        BR_REC_OUT="${ROOT_DIR}/targets/buildroot/output-rpi3-recovery"
        YOCTO_OTA_OUT="${ROOT_DIR}/out/rpi3/yocto-ota"
        OTA_DIR="${ROOT_DIR}/out/ota"
        GENIMAGE_CFG="genimage-rpi3-ab.cfg"
        REQUIRED_FILES=(u-boot.bin boot.scr rootfs.ext4 bcm2710-rpi-3-b.dtb bcm2710-rpi-3-b-plus.dtb)
        ;;
    odroid-c2)
        BR_AB_OUT="${ROOT_DIR}/targets/buildroot/output-odroid-c2-ab"
        BR_REC_OUT="${ROOT_DIR}/targets/buildroot/output-odroid-c2-recovery"
        YOCTO_OTA_OUT="${ROOT_DIR}/out/odroid-c2/yocto-ota"
        OTA_DIR="${ROOT_DIR}/out/ota/odroid-c2"
        GENIMAGE_CFG="genimage-odroid-c2-ab.cfg"
        REQUIRED_FILES=(boot.scr rootfs.ext4 bl1.bin.hardkernel uboot-odc2.img)
        ;;
    odroid-xu4)
        BR_AB_OUT="${ROOT_DIR}/targets/buildroot/output-odroid-xu4-ab"
        BR_REC_OUT="${ROOT_DIR}/targets/buildroot/output-odroid-xu4-recovery"
        YOCTO_OTA_OUT="${ROOT_DIR}/out/odroid-xu4/yocto-ota"
        OTA_DIR="${ROOT_DIR}/out/ota/odroid-xu4"
        GENIMAGE_CFG="genimage-odroid-xu4-ab.cfg"
        REQUIRED_FILES=(boot.scr rootfs.ext4)
        ;;
    odroid-c1)
        BR_AB_OUT="${ROOT_DIR}/targets/buildroot/output-odroid-c1-ab"
        BR_REC_OUT="${ROOT_DIR}/targets/buildroot/output-odroid-c1-recovery"
        YOCTO_OTA_OUT="${ROOT_DIR}/out/odroid-c1/yocto-ota"
        OTA_DIR="${ROOT_DIR}/out/ota/odroid-c1"
        GENIMAGE_CFG="genimage-odroid-c1-ab.cfg"
        REQUIRED_FILES=(boot.scr rootfs.ext4)
        ;;
    *)
        echo "[ERROR] Unsupported BOARD for build-ota-image.sh: ${BOARD}"
        echo "Supported: rpi3, odroid-c2, odroid-xu4, odroid-c1"
        exit 1
        ;;
esac

STAGE_DIR="${OTA_DIR}/.stage"
EMPTY_ROOT="${OTA_DIR}/.rootpath"
GENIMAGE_TMP="${OTA_DIR}/.genimage.tmp"

mkdir -p "${OTA_DIR}"
rm -rf "${STAGE_DIR}" "${EMPTY_ROOT}" "${GENIMAGE_TMP}"
mkdir -p "${STAGE_DIR}" "${EMPTY_ROOT}" "${GENIMAGE_TMP}"
trap 'rm -rf "${STAGE_DIR}" "${EMPTY_ROOT}" "${GENIMAGE_TMP}"' EXIT

# Validate required artifacts from Buildroot A/B
for req in "${REQUIRED_FILES[@]}"; do
    if [[ ! -f "${BR_AB_OUT}/images/${req}" ]]; then
        echo "[ERROR] Missing Buildroot A/B artifact: ${BR_AB_OUT}/images/${req}"
        exit 1
    fi
done

if [[ ! -f "${BR_REC_OUT}/images/rootfs.ext4" ]]; then
    echo "[ERROR] Missing Buildroot recovery artifact: ${BR_REC_OUT}/images/rootfs.ext4"
    exit 1
fi

# Stage p1 boot files (+ raw bootloader blobs for ODROID-C2)
if [[ "${BOARD}" == "rpi3" ]]; then
    mkdir -p "${STAGE_DIR}/rpi-firmware"
    cp -a "${BR_AB_OUT}/images/rpi-firmware/." "${STAGE_DIR}/rpi-firmware/"
    cp -f "${ROOT_DIR}/targets/buildroot/external/board/rpi3/boot/config-ab.txt" "${STAGE_DIR}/rpi-firmware/config.txt"
    test -f "${STAGE_DIR}/rpi-firmware/bootcode.bin" || { echo "[ERROR] bootcode.bin missing in stage"; exit 1; }
    cp -f "${BR_AB_OUT}/images/bcm2710-rpi-3-b.dtb" "${STAGE_DIR}/"
    cp -f "${BR_AB_OUT}/images/bcm2710-rpi-3-b-plus.dtb" "${STAGE_DIR}/"
    cp -f "${BR_AB_OUT}/images/u-boot.bin" "${STAGE_DIR}/u-boot.bin"
    cp -f "${BR_AB_OUT}/images/boot.scr" "${STAGE_DIR}/boot.scr"
else
    cp -f "${BR_AB_OUT}/images/boot.scr" "${STAGE_DIR}/boot.scr"
    if [[ "${BOARD}" == "odroid-c2" ]]; then
        cp -f "${BR_AB_OUT}/images/bl1.bin.hardkernel" "${STAGE_DIR}/bl1.bin.hardkernel"
        cp -f "${BR_AB_OUT}/images/uboot-odc2.img" "${STAGE_DIR}/uboot-odc2.img"
    fi
fi

# Stage p2 (Slot A = Buildroot A/B)
cp -f "${BR_AB_OUT}/images/rootfs.ext4" "${STAGE_DIR}/rootfs_a.ext4"

# Stage p3 (Slot B = Yocto OTA if available, else Buildroot A/B copy)
if [[ -f "${YOCTO_OTA_OUT}/rootfs.ext4" ]]; then
    echo "[INFO] Slot B (p3): Yocto OTA rootfs.ext4"
    cp -f "${YOCTO_OTA_OUT}/rootfs.ext4" "${STAGE_DIR}/rootfs_b.ext4"
else
    echo "[WARN] Yocto OTA rootfs.ext4 not found; populating Slot B (p3) with Buildroot A/B copy"
    cp -f "${BR_AB_OUT}/images/rootfs.ext4" "${STAGE_DIR}/rootfs_b.ext4"
fi

# Stage recovery partition (p4 on RPi 3, p5 on ODROID)
cp -f "${BR_REC_OUT}/images/rootfs.ext4" "${STAGE_DIR}/recovery.ext4"

# Collect signed RAUC bundles into OTA_DIR
if [[ -f "${BR_AB_OUT}/images/buildroot-${BOARD}.raucb" ]]; then
    cp -f "${BR_AB_OUT}/images/buildroot-${BOARD}.raucb" "${OTA_DIR}/buildroot-${BOARD}.raucb"
fi
if [[ -f "${YOCTO_OTA_OUT}/yocto-${BOARD}.raucb" ]]; then
    cp -f "${YOCTO_OTA_OUT}/yocto-${BOARD}.raucb" "${OTA_DIR}/yocto-${BOARD}.raucb"
fi

OTA_REL="${OTA_DIR#${ROOT_DIR}/}"
BR_AB_REL="${BR_AB_OUT#${ROOT_DIR}/}"

echo "Running genimage (${GENIMAGE_CFG}) to assemble sdcard-ab.img for BOARD=${BOARD}..."
docker run --rm \
    -u "$(id -u):$(id -g)" \
    -v "${ROOT_DIR}:/workspace" \
    -w /workspace \
    -e PATH="/workspace/${BR_AB_REL}/host/sbin:/workspace/${BR_AB_REL}/host/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin" \
    "${DOCKER_IMG}" \
    genimage \
        --rootpath "/workspace/${OTA_REL}/.rootpath" \
        --tmppath "/workspace/${OTA_REL}/.genimage.tmp" \
        --inputpath "/workspace/${OTA_REL}/.stage" \
        --outputpath "/workspace/${OTA_REL}" \
        --config "/workspace/common/ota/${GENIMAGE_CFG}"

# Remove intermediate partition images generated by genimage if left in outputpath
rm -f "${OTA_DIR}/boot.vfat" "${OTA_DIR}/data.ext4"

echo "[DONE] OTA artifacts for BOARD=${BOARD} ready in ${OTA_DIR}:"
ls -lh "${OTA_DIR}"
