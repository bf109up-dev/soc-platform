# Ensure fw_env.config points to fixed p1 mounted at /boot/firmware
do_install:append:rpi() {
    install -d ${D}${sysconfdir}
    cat <<'EOF' > ${D}${sysconfdir}/fw_env.config
/boot/firmware/uboot.env 0x0000 0x4000
EOF
}
