#!/bin/sh
set -eu

# Offline recovery partition updater (Stage 2-D / Stage 3 multi-board).
# Usage: update-recovery.sh <recovery.ext4> [expected_sha256]
# Optional env: RECOVERY_DEV (auto-detected from /etc/rauc/system.conf if unset:
#   RPi 3 hybrid -> p4, ODROID pure MBR -> p5)

if [ -z "${RECOVERY_DEV:-}" ]; then
    if [ -r /etc/rauc/system.conf ]; then
        RAUC_COMPAT="$(awk -F= '/^[[:space:]]*compatible[[:space:]]*=/{gsub(/[[:space:]]/,"",$2); print $2; exit}' /etc/rauc/system.conf)"
        SLOT0_DEV="$(awk -F= '/^[[:space:]]*device[[:space:]]*=/{gsub(/[[:space:]]/,"",$2); print $2; exit}' /etc/rauc/system.conf)"
        DEV_PREFIX="$(printf '%s' "$SLOT0_DEV" | sed -E 's/p?[0-9]+$//')"
        case "$RAUC_COMPAT" in
            *odroid*) REC_PART="p5" ;;
            *)        REC_PART="p4" ;;
        esac
        if [ -n "$DEV_PREFIX" ]; then
            RECOVERY_DEV="${DEV_PREFIX}${REC_PART}"
        fi
    fi
    RECOVERY_DEV="${RECOVERY_DEV:-/dev/mmcblk0p4}"
fi

if [ $# -lt 1 ] || [ $# -gt 2 ]; then
    echo "Usage: $0 <recovery.ext4> [expected_sha256]" >&2
    exit 1
fi

IMG="$1"
EXPECTED_SHA="${2:-}"

# Refuse to overwrite recovery while booted into recovery
if [ -r /proc/cmdline ] && grep -q 'rauc\.slot=recovery' /proc/cmdline; then
    echo "[ERROR] Refusing to update recovery while running in recovery slot." >&2
    exit 1
fi

# Require active A/B slot to be marked good
if ! command -v rauc >/dev/null 2>&1; then
    echo "[ERROR] rauc command not found." >&2
    exit 1
fi

RAUC_SHELL="$(rauc status --output-format=shell)"
BOOTED_SLOT="$(printf '%s\n' "$RAUC_SHELL" | sed -n "s/^RAUC_SYSTEM_BOOTED_BOOTNAME='\([^']*\)'$/\1/p" | head -n 1)"
if [ -z "$BOOTED_SLOT" ]; then
    echo "[ERROR] Could not determine booted RAUC slot." >&2
    exit 1
fi

SLOT_GOOD="$(printf '%s\n' "$RAUC_SHELL" | awk -v boot="$BOOTED_SLOT" '
    /^RAUC_SLOT_BOOTNAME_[0-9]+='\''/ {
        idx=$0; sub(/^RAUC_SLOT_BOOTNAME_/, "", idx); sub(/=.*/, "", idx)
        val=$0; sub(/^[^=]+='\''/, "", val); sub(/'\''$/, "", val)
        bootname[idx]=val
    }
    /^RAUC_SLOT_BOOT_STATUS_[0-9]+='\''/ {
        idx=$0; sub(/^RAUC_SLOT_BOOT_STATUS_/, "", idx); sub(/=.*/, "", idx)
        val=$0; sub(/^[^=]+='\''/, "", val); sub(/'\''$/, "", val)
        status[idx]=val
    }
    END {
        for (idx in bootname) {
            if (bootname[idx] == boot && status[idx] == "good") {
                print "good"
                exit 0
            }
        }
    }
')"

if [ "$SLOT_GOOD" != "good" ]; then
    echo "[ERROR] Active slot '${BOOTED_SLOT}' is not marked good; refusing to update recovery." >&2
    exit 1
fi

# Validate source image
if [ ! -f "$IMG" ]; then
    echo "[ERROR] Recovery image not found: $IMG" >&2
    exit 1
fi

IMG_SIZE="$(wc -c < "$IMG" | tr -d ' ')"
if [ -z "$IMG_SIZE" ] || [ "$IMG_SIZE" -eq 0 ]; then
    echo "[ERROR] Recovery image is empty: $IMG" >&2
    exit 1
fi

# Validate target block device
if [ ! -b "$RECOVERY_DEV" ]; then
    echo "[ERROR] Target recovery device is not a block device: $RECOVERY_DEV" >&2
    exit 1
fi

REAL_DEV="$(readlink -f "$RECOVERY_DEV" 2>/dev/null || printf '%s' "$RECOVERY_DEV")"
DEV_NAME="$(basename "$REAL_DEV")"
SYS_SIZE_FILE="/sys/class/block/${DEV_NAME}/size"
if [ ! -r "$SYS_SIZE_FILE" ]; then
    echo "[ERROR] Cannot determine partition size from $SYS_SIZE_FILE" >&2
    exit 1
fi

PART_SECTORS="$(cat "$SYS_SIZE_FILE")"
PART_BYTES=$((PART_SECTORS * 512))
if [ "$IMG_SIZE" -gt "$PART_BYTES" ]; then
    echo "[ERROR] Image size (${IMG_SIZE} bytes) exceeds ${RECOVERY_DEV} size (${PART_BYTES} bytes)." >&2
    exit 1
fi

if grep -q "^${REAL_DEV} " /proc/mounts || grep -q "^${RECOVERY_DEV} " /proc/mounts; then
    echo "[ERROR] Target recovery device is currently mounted: $RECOVERY_DEV" >&2
    exit 1
fi

# Check SHA-256 against argument or sidecar .sha256 file
SRC_SHA="$(sha256sum "$IMG" | awk '{print $1}')"
if [ -z "$EXPECTED_SHA" ] && [ -f "${IMG}.sha256" ]; then
    EXPECTED_SHA="$(awk '{print $1}' "${IMG}.sha256" | head -n 1)"
fi

if [ -n "$EXPECTED_SHA" ] && [ "$SRC_SHA" != "$EXPECTED_SHA" ]; then
    echo "[ERROR] Source SHA-256 mismatch: expected ${EXPECTED_SHA}, got ${SRC_SHA}" >&2
    exit 1
fi

echo "[INFO] Writing ${IMG} (${IMG_SIZE} bytes, sha256=${SRC_SHA}) to ${RECOVERY_DEV} ..."
dd if="$IMG" of="$RECOVERY_DEV" bs=1M
sync

echo "[INFO] Verifying read-back SHA-256 of first ${IMG_SIZE} bytes on ${RECOVERY_DEV} ..."
FULL_BLOCKS=$((IMG_SIZE / 65536))
REM_BYTES=$((IMG_SIZE % 65536))
READBACK_SHA="$({
    if [ "$FULL_BLOCKS" -gt 0 ]; then
        dd if="$RECOVERY_DEV" bs=65536 count="$FULL_BLOCKS" 2>/dev/null
    fi
    if [ "$REM_BYTES" -gt 0 ]; then
        dd if="$RECOVERY_DEV" bs=1 skip=$((FULL_BLOCKS * 65536)) count="$REM_BYTES" 2>/dev/null
    fi
} | sha256sum | awk '{print $1}')"
if [ "$READBACK_SHA" != "$SRC_SHA" ]; then
    echo "[ERROR] Read-back verification FAILED: expected ${SRC_SHA}, got ${READBACK_SHA}" >&2
    exit 1
fi

echo "[OK] Recovery partition ${RECOVERY_DEV} updated and verified (sha256=${READBACK_SHA})."
