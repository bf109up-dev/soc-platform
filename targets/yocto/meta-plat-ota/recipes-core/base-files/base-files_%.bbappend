do_install:append() {
    install -d ${D}/boot/firmware
    install -d ${D}/data

    if [ -f ${D}${sysconfdir}/fstab ]; then
        sed -i -E '/[[:space:]]\/boot\/firmware[[:space:]]/d; /[[:space:]]\/data[[:space:]]/d' ${D}${sysconfdir}/fstab
    fi
    echo '/dev/mmcblk0p1	/boot/firmware	vfat	ro,nofail	0	0' >> ${D}${sysconfdir}/fstab
    echo 'LABEL=data	/data	ext4	defaults,nofail	0	2' >> ${D}${sysconfdir}/fstab
}
