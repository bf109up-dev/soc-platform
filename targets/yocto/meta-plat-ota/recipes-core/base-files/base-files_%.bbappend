do_install:append() {
    install -d ${D}/boot/firmware
    install -d ${D}/data

    if ! grep -q '/boot/firmware' ${D}${sysconfdir}/fstab; then
        echo '/dev/mmcblk0p1	/boot/firmware	vfat	defaults,nofail	0	2' >> ${D}${sysconfdir}/fstab
    fi
    if ! grep -q ' /data ' ${D}${sysconfdir}/fstab; then
        echo '/dev/mmcblk0p5	/data	ext4	defaults,nofail	0	2' >> ${D}${sysconfdir}/fstab
    fi
}
