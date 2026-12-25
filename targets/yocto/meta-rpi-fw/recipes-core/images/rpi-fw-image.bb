SUMMARY = "Headless Raspberry Pi 3 64-bit Firmware Image"
LICENSE = "MIT"

require recipes-core/images/core-image-minimal.bb

IMAGE_FEATURES += "ssh-server-dropbear"
IMAGE_INSTALL:append = " \
    fw-hello \
    kernel-modules \
    iproute2 \
    dhcpcd \
"
