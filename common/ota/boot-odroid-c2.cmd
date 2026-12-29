# Common U-Boot A/B + Recovery boot script for ODROID-C2 (Amlogic S905, aarch64)
# Boot order and attempt counters follow RAUC bootchooser convention:
#   BOOT_ORDER="A B"   BOOT_A_LEFT=3   BOOT_B_LEFT=3
# Manual one-shot recovery entry:
#   fw_setenv boot_target recovery && reboot

setenv extra_bootargs ""
test -n "${devnum}" || setenv devnum 0

if test "${boot_target}" = "recovery"; then
    echo "[OTA] Manual recovery requested; clearing one-shot flag."
    setenv boot_target ""
    saveenv
    setenv bootpart 5
    setenv rootdev "/dev/mmcblk0p5"
    setenv rootopts "ro"
    setenv rauc_slot "recovery"
    setenv extra_bootargs "maxcpus=1"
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
        echo "[OTA] No valid A/B slot left; falling back to recovery (p5 RO)!"
        setenv bootpart 5
        setenv rootdev "/dev/mmcblk0p5"
        setenv rootopts "ro"
        setenv rauc_slot "recovery"
        setenv extra_bootargs "maxcpus=1"
    fi
fi

setenv bootargs "console=ttyAML0,115200n8 root=${rootdev} rootfstype=ext4 rootwait ${rootopts} panic=10 rauc.slot=${rauc_slot} ${extra_bootargs}"
echo "[OTA] Loading mmc ${devnum}:${bootpart} (fitImage or Image+DTB) ..."

if ext4load mmc ${devnum}:${bootpart} ${kernel_addr_r} /boot/fitImage; then
    echo "[OTA] Booting slot=${rauc_slot} fitImage (${rootdev}, ${rootopts})"
    bootm ${kernel_addr_r}
elif ext4load mmc ${devnum}:${bootpart} ${kernel_addr_r} /boot/Image && ext4load mmc ${devnum}:${bootpart} ${fdt_addr_r} /boot/meson-gxbb-odroidc2.dtb; then
    echo "[OTA] Booting slot=${rauc_slot} Image+DTB (${rootdev}, ${rootopts})"
    booti ${kernel_addr_r} - ${fdt_addr_r}
fi

echo "[OTA] ERROR: Failed to boot slot=${rauc_slot} from mmc ${devnum}:${bootpart}!"
if test "${bootpart}" != "5"; then
    echo "[OTA] Resetting to retry / roll back via BOOT_ORDER..."
    reset
else
    echo "[OTA] FATAL: Failed to boot recovery kernel from mmc ${devnum}:5!"
fi
