FILESEXTRAPATHS:prepend := "${THISDIR}/../../../../../common/ota:"
SRC_URI:append:rpi = " file://rauc-kernel.fragment"
