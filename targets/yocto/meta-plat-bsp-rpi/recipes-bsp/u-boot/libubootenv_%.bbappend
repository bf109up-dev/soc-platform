# Install fw_env.config into libubootenv-bin (which RPROVIDES u-boot-fw-utils)
FILESEXTRAPATHS:prepend := "${THISDIR}/../../../../../common/ota:"

SRC_URI:append:rpi = " file://fw_env.config"
PACKAGE_ARCH:rpi = "${MACHINE_ARCH}"

do_install:append:rpi() {
    install -d ${D}${sysconfdir}
    install -m 0644 ${WORKDIR}/fw_env.config ${D}${sysconfdir}/fw_env.config
}

FILES:${PN}-bin:append:rpi = " ${sysconfdir}/fw_env.config"
