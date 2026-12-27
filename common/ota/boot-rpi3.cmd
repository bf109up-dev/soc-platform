# Common U-Boot A/B + Recovery boot script for RPi 3 (extensible to ODROID)
# Boot order and attempt counters follow RAUC bootchooser convention:
#   BOOT_ORDER="A B"   BOOT_A_LEFT=3   BOOT_B_LEFT=3
# Manual one-shot recovery entry:
#   fw_setenv boot_target recovery && reboot

if test "${boot_target}" = "recovery"; then
    echo "[OTA] Manual recovery requested; clearing one-shot flag."
    setenv boot_target ""
    saveenv
    setenv bootpart 4
    setenv rootdev "/dev/mmcblk0p4"
    setenv rootopts "ro"
    setenv rauc_slot "recovery"
else
    test -n "${BOOT_ORDER}" || setenv BOOT_ORDER "A B"
    test -n "${BOOT_A_LEFT}" || setenv BOOT_A_LEFT 3
    test -n "${BOOT_B_LEFT}" || setenv BOOT_B_LEFT 3

    setenv bootpart ""
    setenv rootdev ""
    setenv rauc_slot ""
    setenv rootopts "rw"

    for BOOT_SLOT in "${BOOT_ORDER}"; do
        if test "x${bootpart}" != "x"; then
            # Slot already chosen
        elif test "x${BOOT_SLOT}" = "xA"; then
            if test ${BOOT_A_LEFT} -gt 0; then
                setexpr BOOT_A_LEFT ${BOOT_A_LEFT} - 1
                echo "[OTA] Selecting slot A (attempts left: ${BOOT_A_LEFT})"
                setenv bootpart 2
                setenv rootdev "/dev/mmcblk0p2"
                setenv rauc_slot "A"
            fi
        elif test "x${BOOT_SLOT}" = "xB"; then
            if test ${BOOT_B_LEFT} -gt 0; then
                setexpr BOOT_B_LEFT ${BOOT_B_LEFT} - 1
                echo "[OTA] Selecting slot B (attempts left: ${BOOT_B_LEFT})"
                setenv bootpart 3
                setenv rootdev "/dev/mmcblk0p3"
                setenv rauc_slot "B"
            fi
        fi
    done

    if test -n "${bootpart}"; then
        saveenv
    else
        echo "[OTA] No valid A/B slot left; falling back to recovery (p4 RO)!"
        setenv bootpart 4
        setenv rootdev "/dev/mmcblk0p4"
        setenv rootopts "ro"
        setenv rauc_slot "recovery"
    fi
fi

setenv bootargs "console=serial0,115200 console=ttyAMA0,115200 root=${rootdev} rootfstype=ext4 rootwait ${rootopts} panic=10 rauc.slot=${rauc_slot}"
echo "[OTA] Loading mmc 0:${bootpart}:/boot/Image ..."

if ext4load mmc 0:${bootpart} ${kernel_addr_r} /boot/Image; then
    echo "[OTA] Booting slot=${rauc_slot} (${rootdev}, ${rootopts})"
    booti ${kernel_addr_r} - ${fdt_addr}
    echo "[OTA] ERROR: booti failed for slot=${rauc_slot}!"
    if test "${bootpart}" != "4"; then
        echo "[OTA] Resetting to retry / roll back via BOOT_ORDER..."
        reset
    else
        echo "[OTA] FATAL: Failed to boot recovery kernel from mmc 0:4!"
    fi
else
    echo "[OTA] ERROR: Failed to load /boot/Image from mmc 0:${bootpart}!"
    if test "${bootpart}" != "4"; then
        echo "[OTA] Resetting to retry / roll back via BOOT_ORDER (attempts already decremented)..."
        reset
    else
        echo "[OTA] FATAL: Failed to load recovery kernel from mmc 0:4!"
    fi
fi
