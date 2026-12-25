#!/usr/bin/env bash
set -euo pipefail

echo "=== Host Environment Check ==="
echo "OS      : $(uname -srm)"
echo "CPUs    : $(nproc)"
free -h | awk '/^Mem:/ {printf "Memory  : %s total, %s available\n", $2, $7}'
df -h /home/yang | awk 'NR==2 {printf "Disk    : %s free (%s used of %s)\n", $4, $5, $2}'

for cmd in git python3 docker; do
    if command -v "$cmd" >/dev/null 2>&1; then
        echo "[OK] $cmd -> $(command -v "$cmd")"
    else
        echo "[MISSING] $cmd"
    fi
done

if command -v docker >/dev/null 2>&1; then
    if docker info >/dev/null 2>&1; then
        echo "[OK] docker daemon accessible without sudo"
    else
        echo "[WARN] docker daemon not accessible (check docker group or sudo)"
    fi
fi

if command -v qemu-system-aarch64 >/dev/null 2>&1; then
    echo "[OK] host qemu-system-aarch64 available"
else
    echo "[INFO] host qemu-system-aarch64 not installed (Docker builder image includes it)"
fi
