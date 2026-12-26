#!/usr/bin/env bash
set -euo pipefail

TARGET="${1:-buildroot}"
BOARD="${2:-${BOARD:-rpi3}}"
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT_DIR="${ROOT_DIR}/out/${BOARD}/${TARGET}"

if [[ "$TARGET" != "buildroot" && "$TARGET" != "yocto" ]]; then
    echo "Usage: $0 [buildroot|yocto] [board]"
    exit 1
fi

if [[ "$BOARD" != "rpi3" ]]; then
    echo "[ERROR] QEMU machine profile is currently configured only for BOARD=rpi3 (got: ${BOARD})."
    echo "Use real hardware flashing (make flash) or add a QEMU profile for ${BOARD}."
    exit 1
fi

IMG="${OUT_DIR}/sdcard.img"
QEMU_IMG="${OUT_DIR}/sdcard-qemu.img"
KERNEL="${OUT_DIR}/Image"
DTB="${OUT_DIR}/bcm2710-rpi-3-b.dtb"

if [[ ! -f "$IMG" || ! -f "$KERNEL" || ! -f "$DTB" ]]; then
    echo "[ERROR] Missing QEMU artifacts in $OUT_DIR"
    echo "Expected:"
    echo "  - $IMG"
    echo "  - $KERNEL"
    echo "  - $DTB"
    echo "Run 'make ${TARGET}' first."
    exit 1
fi

# QEMU raspi3b requires SD card image size to be a power of 2 (e.g. 512M, 1G)
IMG_SIZE="$(stat -c%s "$IMG")"
POW2_SIZE=$((512 * 1024 * 1024))
while (( POW2_SIZE < IMG_SIZE )); do
    POW2_SIZE=$((POW2_SIZE * 2))
done
if [[ ! -f "$QEMU_IMG" || "$IMG" -nt "$QEMU_IMG" || "$(stat -c%s "$QEMU_IMG")" -ne "$POW2_SIZE" ]]; then
    echo "Preparing power-of-2 QEMU SD image: $QEMU_IMG ($((POW2_SIZE / 1024 / 1024)) MiB)"
    cp --sparse=auto -f "$IMG" "$QEMU_IMG"
    truncate -s "$POW2_SIZE" "$QEMU_IMG"
fi

QEMU_CMD=(
    qemu-system-aarch64
    -M raspi3b
    -m 1G
    -smp 4
    -kernel "$KERNEL"
    -dtb "$DTB"
    -drive "file=${QEMU_IMG},format=raw,if=sd"
    -append "rw earlycon=pl011,0x3f201000 console=ttyAMA1,115200 root=/dev/mmcblk0p2 rootfstype=ext4 rootwait"
    -nographic
    -no-reboot
)

echo "Starting QEMU (raspi3b) for target: $TARGET"
echo "Exit QEMU: Ctrl-A then X"

if command -v qemu-system-aarch64 >/dev/null 2>&1; then
    exec "${QEMU_CMD[@]}"
else
    DOCKER_IMG="rpi-fw-${TARGET}:latest"
    echo "[INFO] Host qemu-system-aarch64 not found; running inside Docker ($DOCKER_IMG)"
    exec docker run --rm -it \
        -u "$(id -u):$(id -g)" \
        -v "${ROOT_DIR}:${ROOT_DIR}" \
        -w "${OUT_DIR}" \
        "$DOCKER_IMG" \
        qemu-system-aarch64 \
        -M raspi3b \
        -m 1G \
        -smp 4 \
        -kernel "$KERNEL" \
        -dtb "$DTB" \
        -drive "file=${QEMU_IMG},format=raw,if=sd" \
        -append "rw earlycon=pl011,0x3f201000 console=ttyAMA1,115200 root=/dev/mmcblk0p2 rootfstype=ext4 rootwait" \
        -nographic \
        -no-reboot
fi
