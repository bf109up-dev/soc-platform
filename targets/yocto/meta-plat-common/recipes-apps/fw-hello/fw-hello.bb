SUMMARY = "Common firmware status utility (OS, kernel, memory info)"
LICENSE = "MIT"
LIC_FILES_CHKSUM = "file://${COMMON_LICENSE_DIR}/MIT;md5=0835ade698e0bcf8506ecda2f7b4f302"

inherit cmake

# Pull directly from the shared OS/SoC-independent app directory
FILESEXTRAPATHS:prepend := "${THISDIR}/../../../../../common/apps/fw-hello:"
SRC_URI = " \
    file://CMakeLists.txt \
    file://main.c \
"

S = "${WORKDIR}"
