.PHONY: help check-host docker-buildroot docker-yocto buildroot yocto qemu-buildroot qemu-yocto flash serial clean-out

SHELL := /bin/bash
ROOT_DIR := $(shell pwd)

TARGET_IMG ?=
DEVICE ?=
SERIAL_PORT ?= /dev/ttyUSB0
BAUD ?= 115200

help:
	@echo "Raspberry Pi 3 Multi-Target Firmware Project"
	@echo ""
	@echo "Available targets:"
	@echo "  make check-host        Check host environment (Docker, disk, RAM, tools)"
	@echo "  make docker-buildroot  Build Buildroot Docker builder image"
	@echo "  make docker-yocto      Build Yocto (kas) Docker builder image"
	@echo "  make buildroot         Build Buildroot RPi3 64-bit image -> out/buildroot/"
	@echo "  make yocto             Build Yocto (scarthgap) RPi3 64-bit image -> out/yocto/"
	@echo "  make qemu-buildroot    Boot Buildroot image in QEMU (raspi3b)"
	@echo "  make qemu-yocto        Boot Yocto image in QEMU (raspi3b)"
	@echo "  make flash             Flash image to SD card (requires TARGET_IMG=... DEVICE=/dev/sdX)"
	@echo "  make serial            Open UART serial console (SERIAL_PORT=/dev/ttyUSB0 BAUD=115200)"
	@echo "  make clean-out         Remove generated images in out/"

check-host:
	@./scripts/check-host.sh

docker-buildroot:
	docker build -t rpi-fw-buildroot:latest -f docker/buildroot.Dockerfile docker/

docker-yocto:
	docker build -t rpi-fw-yocto:latest -f docker/yocto.Dockerfile docker/

buildroot: docker-buildroot
	@./scripts/log-build.sh buildroot ./targets/buildroot/build.sh

yocto: docker-yocto
	@./scripts/log-build.sh yocto ./targets/yocto/build.sh

qemu-buildroot:
	@./scripts/qemu.sh buildroot

qemu-yocto:
	@./scripts/qemu.sh yocto

flash:
	@if [ -z "$(TARGET_IMG)" ] || [ -z "$(DEVICE)" ]; then \
		echo "Usage: make flash TARGET_IMG=out/buildroot/sdcard.img DEVICE=/dev/sdX"; \
		exit 1; \
	fi
	@./scripts/flash.sh "$(TARGET_IMG)" "$(DEVICE)"

serial:
	@./scripts/serial.sh "$(SERIAL_PORT)" "$(BAUD)"

clean-out:
	rm -rf out/buildroot/* out/yocto/*
