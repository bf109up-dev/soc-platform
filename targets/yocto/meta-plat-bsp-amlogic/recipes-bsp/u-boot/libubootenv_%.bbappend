# Install fw_env.config into libubootenv-bin (which RPROVIDES u-boot-fw-utils)
FILESEXTRAPATHS:prepend := "${THISDIR}/../../../../../common/ota:"

SRC_URI:append:meson64all = " file://fw_env.config"
PACKAGE_ARCH:meson64all = "${MACHINE_ARCH}"

do_install:append:meson64all() {
    install -d ${D}${sysconfdir}
    install -m 0644 ${WORKDIR}/fw_env.config ${D}${sysconfdir}/fw_env.config
}

FILES:${PN}-bin:append:meson64all = " ${sysconfdir}/fw_env.config"
