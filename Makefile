.PHONY: help check-host docker-buildroot docker-yocto buildroot yocto qemu-buildroot qemu-yocto ota ota-buildroot-ab ota-recovery ota-yocto ota-image flash serial clean-out

SHELL := /bin/bash
ROOT_DIR := $(shell pwd)

BOARD ?= rpi3
TARGET_IMG ?=
DEVICE ?=
SERIAL_PORT ?= /dev/ttyUSB0
BAUD ?= 115200

help:
	@echo "SoC Platform Multi-Target Firmware Project"
	@echo ""
	@echo "Variables:"
	@echo "  BOARD=<name>           Target board (default: rpi3; supported: rpi3, rpi4, odroid-c2, odroid-xu4, odroid-c1)"
	@echo ""
	@echo "Available targets:"
	@echo "  make check-host        Check host environment (Docker, disk, RAM, tools)"
	@echo "  make docker-buildroot  Build Buildroot Docker builder image"
	@echo "  make docker-yocto      Build Yocto (kas) Docker builder image"
	@echo "  make buildroot         Build Buildroot image -> out/$(BOARD)/buildroot/"
	@echo "  make yocto             Build Yocto (scarthgap) image -> out/$(BOARD)/yocto/"
	@echo "  make qemu-buildroot    Boot Buildroot image in QEMU (when supported by BOARD)"
	@echo "  make qemu-yocto        Boot Yocto image in QEMU (when supported by BOARD)"
	@echo "  make ota               Build Phase 2.5 A/B + Recovery + RAUC bundles -> out/ota/"
	@echo "  make ota-buildroot-ab  Build Buildroot RPi 3 A/B + U-Boot + RAUC bundle"
	@echo "  make ota-recovery      Build Buildroot RPi 3 RO recovery OS (p4)"
	@echo "  make ota-yocto         Build Yocto RPi 3 OTA rootfs + RAUC bundle"
	@echo "  make ota-image         Assemble 5-partition out/ota/sdcard-ab.img"
	@echo "  make flash             Flash image to SD/eMMC (requires TARGET_IMG=... DEVICE=/dev/sdX)"
	@echo "  make serial            Open UART serial console (SERIAL_PORT=/dev/ttyUSB0 BAUD=115200)"
	@echo "  make clean-out         Remove generated images in out/$(BOARD)/"

check-host:
	@./scripts/check-host.sh

docker-buildroot:
	docker build -t rpi-fw-buildroot:latest -f docker/buildroot.Dockerfile docker/

docker-yocto:
	docker build -t rpi-fw-yocto:latest -f docker/yocto.Dockerfile docker/

buildroot: docker-buildroot
	@BOARD="$(BOARD)" ./scripts/log-build.sh "$(BOARD)-buildroot" env BOARD="$(BOARD)" ./targets/buildroot/build.sh

yocto: docker-yocto
	@BOARD="$(BOARD)" ./scripts/log-build.sh "$(BOARD)-yocto" env BOARD="$(BOARD)" ./targets/yocto/build.sh

qemu-buildroot:
	@./scripts/qemu.sh buildroot "$(BOARD)"

qemu-yocto:
	@./scripts/qemu.sh yocto "$(BOARD)"

ota-buildroot-ab: docker-buildroot
	@BOARD="rpi3-ab" ./scripts/log-build.sh "rpi3-ab-buildroot" env BOARD="rpi3-ab" ./targets/buildroot/build.sh

ota-recovery: docker-buildroot
	@BOARD="rpi3-recovery" ./scripts/log-build.sh "rpi3-recovery-buildroot" env BOARD="rpi3-recovery" ./targets/buildroot/build.sh

ota-yocto: docker-yocto
	@BOARD="rpi3-ota" ./scripts/log-build.sh "rpi3-ota-yocto" env BOARD="rpi3-ota" ./targets/yocto/build.sh

ota-image:
	@./scripts/build-ota-image.sh

ota: ota-buildroot-ab ota-recovery ota-yocto ota-image

flash:
	@if [ -z "$(TARGET_IMG)" ] || [ -z "$(DEVICE)" ]; then \
		echo "Usage: make flash TARGET_IMG=out/$(BOARD)/buildroot/sdcard.img DEVICE=/dev/sdX"; \
		exit 1; \
	fi
	@./scripts/flash.sh "$(TARGET_IMG)" "$(DEVICE)"

serial:
	@./scripts/serial.sh "$(SERIAL_PORT)" "$(BAUD)"

clean-out:
	rm -rf "out/$(BOARD)/buildroot/"* "out/$(BOARD)/yocto/"*
