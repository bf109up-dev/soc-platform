################################################################################
#
# fw-hello
#
################################################################################

FW_HELLO_VERSION = 0.1.0
FW_HELLO_SITE = $(BR2_EXTERNAL_RPI_FW_PATH)/../../../common/apps/fw-hello
FW_HELLO_SITE_METHOD = local
FW_HELLO_LICENSE = MIT

$(eval $(cmake-package))
