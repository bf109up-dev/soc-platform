#!/usr/bin/env bash
set -euo pipefail

IMG="${1:-}"
DEV="${2:-}"

if [[ -z "$IMG" || -z "$DEV" ]]; then
    echo "Usage: $0 <image-file> <target-block-device>"
    echo "Example: $0 out/buildroot/sdcard.img /dev/sdX"
    exit 1
fi

if [[ ! -f "$IMG" ]]; then
    echo "[ERROR] Image not found: $IMG"
    exit 1
fi

if [[ ! -b "$DEV" ]]; then
    echo "[ERROR] Not a block device: $DEV"
    exit 1
fi

echo "=== Target Device Information ==="
lsblk -o NAME,SIZE,TYPE,MOUNTPOINT,MODEL,TRAN "$DEV"
echo ""
echo "Image  : $IMG ($(du -h "$IMG" | awk '{print $1}'))"
echo "SHA256 : $(sha256sum "$IMG" | awk '{print $1}')"
echo ""
echo "WARNING: ALL DATA ON $DEV WILL BE PERMANENTLY ERASED!"
read -r -p "Type the exact device path ($DEV) to confirm: " CONFIRM

if [[ "$CONFIRM" != "$DEV" ]]; then
    echo "Aborted."
    exit 1
fi

# Unmount any mounted partitions on target device
while read -r part; do
    if [[ -n "$part" ]]; then
        echo "Unmounting $part ..."
        sudo umount "$part" || true
    fi
done < <(lsblk -ln -o PATH,MOUNTPOINT "$DEV" | awk '$2 != "" {print $1}')

if command -v bmaptool >/dev/null 2>&1 && [[ -f "${IMG}.bmap" ]]; then
    echo "Flashing with bmaptool..."
    sudo bmaptool copy "$IMG" "$DEV"
else
    echo "Flashing with dd..."
    sudo dd if="$IMG" of="$DEV" bs=4M status=progress conv=fsync
fi

sync
echo "[DONE] Safely flushed $IMG to $DEV."
