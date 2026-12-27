SUMMARY = "SoC Platform Signed RAUC Update Bundle"
LICENSE = "MIT"
LIC_FILES_CHKSUM = "file://${COMMON_LICENSE_DIR}/MIT;md5=0835ade698e0bcf8506ecda2f7b4f302"

inherit bundle

RAUC_BUNDLE_FORMAT = "verity"
RAUC_BUNDLE_COMPATIBLE ?= "soc-platform-rpi3"
RAUC_BUNDLE_VERSION ?= "yocto-scarthgap-0.2.0"
RAUC_BUNDLE_DESCRIPTION ?= "SoC Platform Yocto A/B Rootfs + Kernel + DTBs"

RAUC_BUNDLE_SLOTS = "rootfs"
RAUC_SLOT_rootfs = "plat-fw-image"
RAUC_SLOT_rootfs[fstype] = "ext4"

RAUC_KEY_FILE ?= "${THISDIR}/../../../../../common/ota/keys/dev/private/development-1.key.pem"
RAUC_CERT_FILE ?= "${THISDIR}/../../../../../common/ota/keys/dev/development-1.cert.pem"
RAUC_KEYRING_FILE ?= "${THISDIR}/../../../../../common/ota/keys/dev/ca.cert.pem"
