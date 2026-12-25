#!/usr/bin/env bash
set -euo pipefail

TARGET="${1:-buildroot}"
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT_DIR="${ROOT_DIR}/out/${TARGET}"

if [[ "$TARGET" != "buildroot" && "$TARGET" != "yocto" ]]; then
    echo "Usage: $0 [buildroot|yocto]"
    exit 1
fi

IMG="${OUT_DIR}/sdcard.img"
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

QEMU_CMD=(
    qemu-system-aarch64
    -M raspi3b
    -m 1G
    -smp 4
    -kernel "$KERNEL"
    -dtb "$DTB"
    -drive "file=${IMG},format=raw,if=sd"
    -append "rw earlycon=pl011,0x3f201000 console=ttyAMA0,115200 root=/dev/mmcblk0p2 rootfstype=ext4 rootwait"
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
        -drive "file=${IMG},format=raw,if=sd" \
        -append "rw earlycon=pl011,0x3f201000 console=ttyAMA0,115200 root=/dev/mmcblk0p2 rootfstype=ext4 rootwait" \
        -nographic \
        -no-reboot
fi
