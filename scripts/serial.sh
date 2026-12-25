#!/usr/bin/env bash
set -euo pipefail

PORT="${1:-/dev/ttyUSB0}"
BAUD="${2:-115200}"

if [[ ! -e "$PORT" ]]; then
    echo "[ERROR] Serial port not found: $PORT"
    echo "Available USB serial devices:"
    ls -l /dev/ttyUSB* /dev/ttyACM* 2>/dev/null || echo "  (none)"
    exit 1
fi

if command -v picocom >/dev/null 2>&1; then
    exec picocom -b "$BAUD" "$PORT"
elif command -v screen >/dev/null 2>&1; then
    exec screen "$PORT" "$BAUD"
elif command -v minicom >/dev/null 2>&1; then
    exec minicom -D "$PORT" -b "$BAUD"
else
    echo "[ERROR] No serial terminal found. Install one of: picocom, screen, minicom"
    echo "  sudo apt install picocom"
    exit 1
fi
