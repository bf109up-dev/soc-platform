FILESEXTRAPATHS:prepend := "${THISDIR}/../../../../../common/ota:"

PACKAGE_ARCH = "${MACHINE_ARCH}"
RAUC_SYSTEM_CONF ?= "system-rpi3.conf"

SRC_URI:remove = "file://system.conf"
SRC_URI:append = " file://${RAUC_SYSTEM_CONF} file://update-recovery.sh"

RAUC_KEYRING_FILE = "keys/dev/ca.cert.pem"
RAUC_KEYRING_URI = "file://keys/dev/ca.cert.pem;subdir=."

do_install() {
    install -d ${D}${sysconfdir}/rauc
    install -m 0644 ${WORKDIR}/${RAUC_SYSTEM_CONF} ${D}${sysconfdir}/rauc/system.conf
    install -m 0644 ${WORKDIR}/keys/dev/ca.cert.pem ${D}${sysconfdir}/rauc/ca.cert.pem

    install -d ${D}${sbindir}
    install -m 0755 ${WORKDIR}/update-recovery.sh ${D}${sbindir}/update-recovery.sh
}

FILES:${PN}:append = " ${sbindir}/update-recovery.sh"
