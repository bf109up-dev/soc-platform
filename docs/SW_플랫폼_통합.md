# S/W 플랫폼 통합 사전 감사 (`linux-6.12-cip` + Yocto 6.0 `Wrynose`)

> 작성일: 2026-12-27  
> 기준 문서: [soc_platform_review.md](soc_platform_review.md) §7 | 전환·테스트 전략: [migration_strategy.md](migration_strategy.md)  
> 성격: **읽기 전용 사전 감사(Pre-Audit)** 결과 정리 (빌드 실행 및 기존 소스/미커밋 워킹트리 수정 없음)  
> 대상 보드: `RPi 3B/3B+` (`BCM2710`), `RPi 4B` (`BCM2711`), `ODROID-C2` (`S905`), `ODROID-XU4` (`Exynos5422`), `ODROID-C1` (`S805`)

---

## 0. 저장소 현황 및 점검 범위

- **감사 시점 스냅샷 (`2026-12-27`)**: 당시 미커밋 상태였던 Phase 2.5 및 RPi 4 작업분(`common/ota/`, `scripts/build-ota-image.sh`, `rpi3_{ab,recovery}_defconfig`, `rpi4_fw_defconfig`, `targets/yocto/kas/board/{rpi3-64-ota,rpi4-64}.yml`, `targets/yocto/kas/features/ota-rauc.yml`, `targets/yocto/meta-plat-ota/`, `targets/yocto/meta-plat-bsp-rpi/recipes-*`)은 이후 `755d3a3efe` ~ `7f9a8cbd47`에 걸쳐 `origin/main`에 커밋 완료되었습니다.
- **점검 대상**:
  - **Buildroot** (`upstream/buildroot` `2025.02.x`, 커널 기본 `6.12.123`, GCC 기본 `13.4.0` / 최대 `14.4.0`):
    - `targets/buildroot/external/configs/*` (7종)
    - `targets/buildroot/external/board/{rpi3,rpi4,odroid-c2,odroid-xu4,odroid-c1}/*`
    - `common/ota/{rauc-kernel.fragment,uboot-ab.fragment,boot-rpi3.cmd,system-rpi3.conf,fw_env.config,uboot-env.txt,genimage-rpi3-ab.cfg}`
  - **Yocto** (`scarthgap`):
    - `targets/yocto/kas/{base,board,features}/*`
    - `targets/yocto/meta-plat-{common,bsp-rpi,bsp-amlogic,ota}/*`
    - 로컬 클론 업스트림 레이어: `targets/yocto/repos/{poky,meta-openembedded,meta-raspberrypi,meta-meson}`

---

## 1. 커널 드라이버 / DTB / Kconfig 사전 감사 (`vs linux-6.12-cip`)

### 1-1. 보드별 현재 기준선 및 `6.12-cip` 전환 갭

| 보드 (SoC) | 현재 커널 / defconfig | 현재 DTB / 부트 설정 | `linux-6.12-cip` (메인라인) 대비 핵심 갭 | 위험도 |
| :--- | :--- | :--- | :--- | :---: |
| **RPi 3B/3B+**<br>(`BCM2710`, `aarch64`) | BR: `raspberrypi/linux` `6.6.28` (`576cc10e...`), `bcmrpi3`<br>Yocto: `linux-raspberrypi` (`6.6.63`), `bcm2711_defconfig` | BR: `broadcom/bcm2710-rpi-3-b{,-plus}.dtb`, `dtoverlay=disable-bt`, `core_freq=250`, `cmdline`: `console=serial0,115200`<br>Yocto: `RPI_KERNEL_DEVICETREE` (`bcm2710-*`, `bcm2837-rpi-3-b.dtb`, `bcm2710-rpi-cm3.dtb`) + `overlays/*.dtbo` | 1. **DTB 파일명 불일치**: 메인라인 `arch/arm64/boot/dts/broadcom/Makefile`에는 `bcm2710-rpi-3-b{,-plus}.dtb`가 없고 **`bcm2837-rpi-3-b.dtb` / `bcm2837-rpi-3-b-plus.dtb`**만 존재 (`genimage.cfg`, `rpi3_*_defconfig`, `meta-raspberrypi` `RPI_KERNEL_DEVICETREE` 수정 필요)<br>2. **오버레이·UART 계약 갭**: `config.txt` / `config-ab.txt`의 `dtoverlay=disable-bt`는 [rpi-firmware.mk](../upstream/buildroot/package/rpi-firmware/rpi-firmware.mk#L59-L66) 또는 `linux-raspberrypi`의 다운스트림 오버레이에 의존하며, 메인라인 커널은 `overlays/*.dtbo`를 빌드하지 않고 DTS 노드/라벨(`uart0`/`uart1`/BT)이 다운스트림과 다름 → `console=serial0`/`ttyAMA0` vs `ttyS0` 핀먹스 오동작 가능<br>3. **defconfig**: `bcmrpi3` 없음 → `arm64` 표준 `defconfig` + BCM2835/2837 fragment 재구성 필요<br>4. **드라이버**: `brcmfmac` (BCM43430 Wi-Fi/BT) 펌웨어(`/lib/firmware/brcm/`)·SDIO 타이밍, `vc4`/주변장치 다운스트림 차이 | **고** |
| **RPi 4B**<br>(`BCM2711`, `aarch64`) | BR: `raspberrypi/linux` `6.6.28` (`576cc10e...`), `bcm2711`<br>Yocto: `linux-raspberrypi` (`6.6.63`), `bcm2711_defconfig` | BR: `broadcom/bcm2711-rpi-4-b.dtb`, `400`, `cm4`, `cm4s`; [config.txt](../targets/buildroot/external/board/rpi4/boot/config.txt#L1-L18) (`start4.elf`, `fixup4.dat`, `dtoverlay=disable-bt`)<br>Yocto: `RPI_KERNEL_DEVICETREE` (`bcm2711-rpi-cm4s.dtb` 포함) + `armstub8-gic.bin` | 1. **DTB 일부 부재**: 메인라인 6.12에 `bcm2711-rpi-4-b.dtb`, `400`, `cm4-io`는 있으나 `bcm2711-rpi-cm4.dtb`/`cm4s.dtb`는 명칭·존재 여부 차이<br>2. **PCIe / VL805 USB3 / Ethernet**: BCM2711 내부 PCIe(`brcm-pcie`) → VL805 xHCI 초기화 및 `bcmgenet` PHY는 EEPROM 버전·`armstub8-gic.bin`/`enable_gic=1`·`otg_mode` 설정에 민감 (현재 BR `config.txt`에는 `armstub`/`enable_gic` 미명시)<br>3. **`dtoverlay=disable-bt` / `overlays/`**: RPi 3과 동일하게 메인라인 DTS와 다운스트림 `.dtbo` 불일치 위험 | **고** |
| **ODROID-C2**<br>(`Amlogic S905`, `aarch64`) | BR: `6.12.123` (`BR2_LINUX_KERNEL_USE_ARCH_DEFAULT_CONFIG=y`)<br>Yocto: `linux-yocto` `6.6.x` (`meta-meson`) | BR: `amlogic/meson-gxbb-odroidc2.dtb`, [boot.cmd](../targets/buildroot/external/board/odroid-c2/boot.cmd#L1-L11) (`Image`, `booti`, `ttyAML0`, `root=/dev/mmcblk1p2`) | 1. **이미 메인라인 6.12 기반**: BR은 `6.12.123`으로 이미 빌드 완료 → `6.12-cip` 전환 시 드라이버/DTB 갭 최소<br>2. **부트 계약 주의점**: [boot.cmd](../targets/buildroot/external/board/odroid-c2/boot.cmd#L3)가 `root=/dev/mmcblk1p2`로 고정되어 있음 (메인라인에서 SD/eMMC 프로브 순서에 따라 `mmcblk0`/`mmcblk1`이 바뀔 수 있으므로 `PARTUUID` 또는 A/B 전환 시 슬롯 변수화 필요)<br>3. **Yocto 부트 포맷 차이**: BR은 `Image` + `boot.scr`, Yocto `meta-meson`은 `fitImage` (`amlogic-modern-boot.inc`) 사용 | **저~중** |
| **ODROID-XU4**<br>(`Exynos5422`, `armv7l`) | BR: `6.12.123` (`exynos_defconfig`)<br>Yocto: 미구성 | BR: `samsung/exynos5422-odroidxu4.dtb`, [boot.cmd](../targets/buildroot/external/board/odroid-xu4/boot.cmd#L1-L11) (`zImage`, `bootz`, `ttySAC2`, `root=/dev/mmcblk1p2`) | 1. **커널 자체는 6.12 이미 일치**: `exynos_defconfig` 기반 `6.12.123` 빌드 완료<br>2. **하드웨어/부트 민감도**: 32-bit `armhf` + `big.LITTLE` 스케줄링/열관리(`TMU`·팬 제어), USB3(`dwc3`), eMMC와 Hardkernel 서명 `BL1/BL2/TZSW` + U-Boot 2025.01 간 메모리/클럭 초기화 호환성은 실기 미검증<br>3. **고정 `mmcblk1p2`**: C2와 동일하게 `PARTUUID` 전환 권장 | **중** |
| **ODROID-C1**<br>(`Amlogic S805`, `armv7l`) | BR: `6.12.123` (`multi_v7_defconfig`)<br>Yocto: 정책상 제외 | BR: `amlogic/meson8b-odroidc1.dtb`, [boot.cmd](../targets/buildroot/external/board/odroid-c1/boot.cmd#L1-L11) (`zImage` 12 MiB, `bootz`, `ttyAML0`, `root=/dev/mmcblk0p2`) | 1. **기존 결함(ABI)**: [odroid-c1_fw_defconfig](../targets/buildroot/external/configs/odroid-c1_fw_defconfig#L4-L7)에 `BR2_cortex_a5=y` + `BR2_ARM_EABIHF=y`를 넣었으나, [Config.in.arm](../upstream/buildroot/arch/Config.in.arm#L178-L183)에서 Cortex-A5는 `MAYBE_HAS_VFPV4`/`NEON`만 선언하므로 `BR2_ARM_ENABLE_VFP=y`·`BR2_ARM_ENABLE_NEON=y` 없이는 `armel`(`gnueabi`)로 강등됨<br>2. **구형 U-Boot 크기/주소 제약**: `multi_v7` `zImage`(12 MiB)와 `fdt_addr_r` 충돌/압축해제 덮어쓰기 여부 실기 확인 필수 | **중~고** |

### 1-2. 공통 커널 Fragment 및 OTA 정합성 (`common/ota/rauc-kernel.fragment`)

- [rauc-kernel.fragment](../common/ota/rauc-kernel.fragment#L1-L7)의 7개 옵션(`CONFIG_SQUASHFS`, `CONFIG_BLK_DEV_LOOP`, `CONFIG_MD`, `CONFIG_BLK_DEV_DM`, `CONFIG_BLK_DEV_NBD`, `CONFIG_DM_VERITY`, `CONFIG_CRYPTO_SHA256`)은 모두 메인라인 `6.12` 표준 심볼이며 버전 갭은 없습니다.
- **누락/주의 사항**:
  1. 현재 Yocto에서는 [linux-raspberrypi_%.bbappend](../targets/yocto/meta-plat-bsp-rpi/recipes-kernel/linux/linux-raspberrypi_%.bbappend#L1-L2)에만 연결되어 있으며 `meta-plat-common` / `meta-plat-ota`에는 없음 → `linux-cip_6.12.bb` 도입 시 `DISTRO_FEATURES`의 `rauc` 여부에 따라 공통 커널 레시피(또는 `meta-plat-ota`의 `linux-cip_%.bbappend`)로 승격 필요.
  2. `systemd` 기본화(Wrynose)에 맞춰 `6.12-cip` 커널 Kconfig에 **`CONFIG_CGROUPS`, `CONFIG_DEVTMPFS`, `CONFIG_INOTIFY_USER`, `CONFIG_SIGNALFD`, `CONFIG_TMPFS_POSIX_ACL`, `CONFIG_AUTOFS_FS`, `CONFIG_FHANDLE`** 및 `squashfs` 압축 알고리즘(`CONFIG_SQUASHFS_XZ` / `ZSTD` / `LZO`) 포함 여부 검증 필요.
  3. RPi 3/4에서 `U-Boot` + `ext4load` + `booti ${kernel_addr_r} - ${fdt_addr}`([boot-rpi3.cmd](../common/ota/boot-rpi3.cmd#L61-L63)) 유지 시 `start.elf`가 `fdt_addr`에 올린 FDT와 메인라인 커널의 호환성 검증 필수. [0001-rpi-always-set-fdt_addr.patch](../targets/buildroot/external/board/rpi3/patches/uboot/0001-rpi-always-set-fdt_addr.patch#L1-L18)를 유지하며 **펌웨어 `fdt_addr` 사용 vs 슬롯 내부 `/boot/*.dtb` 직접 로드** 중 부트 계약을 명확히 결정해야 함.

### 1-3. 실기 검증 필수 항목 (`linux-6.12-cip` 전환 시)

- **RPi 3B/3B+**: `ttyAMA0`/`ttyS0` 콘솔 출력 및 U-Boot `fdt_addr` 전달 여부, Ethernet(`smsc95xx`/`lan78xx`), Wi-Fi(`brcmfmac` + `brcmfmac43430`), I2C/SPI 핀 상태, `RAUC` `dm-verity` 마운트 및 A↔B 롤백.
- **RPi 4B**: `PCIe` + `VL805` USB3 포트, `bcmgenet` 기가비트 Ethernet, `armstub8-gic.bin` GICv2/v3 인터럽트, Wi-Fi(`43455`), 열/전압 스로틀링.
- **ODROID-C2 / XU4 / C1**: Raw `BL1/BL2/FIP/TZSW` fusing 후 시리얼 부팅(`ttyAML0`/`ttySAC2`), `U-Boot 2025.01` `ext4load`/`booti`/`bootz` 메모리 맵, SD/eMMC 디바이스 노드 일관성, XU4 `USB3`·`TMU` 팬 제어.

---

## 2. Yocto 레이어·레시피·`kas` 사전 감사 (`scarthgap` → `Yocto 6.0 Wrynose`)

### 2-1. 업스트림 레이어 `wrynose` 지원 여부

| 레이어 / 저장소 | 현재 설정 (`scarthgap`) | `wrynose` (Yocto 6.0 LTS) 업스트림 상태 및 주의점 |
| :--- | :--- | :--- |
| **`poky`** | [scarthgap.yml](../targets/yocto/kas/base/scarthgap.yml#L10-L18): `git.yoctoproject.org/poky` (`meta`, `meta-poky`, `meta-yocto-bsp`) | **단일 `poky` 리포 폐기/동결**: `wrynose`부터 모놀리식 `git.yoctoproject.org/poky`는 더 이상 갱신되지 않고 **`openembedded-core` (`meta`) + `meta-yocto` (`meta-poky`, `meta-yocto-bsp`) + `bitbake`** 분리 구성으로 전환됨 → `kas/base/wrynose.yml`에서 리포 URL/레이어 매핑 분리 필수 |
| **`meta-openembedded`** | `scarthgap` (`meta-oe`, `meta-networking`, `meta-python`) | 공식 **`wrynose`** 브랜치 및 `LAYERSERIES_COMPAT` 지원 |
| **`meta-raspberrypi`** | `agherzan/meta-raspberrypi` `scarthgap` (`018d4446...`) | 공식 `LAYERSERIES_COMPAT_raspberrypi`에 **`wrynose`** 지원 (단, 기본 커널이 `linux-raspberrypi`이므로 `linux-cip` 오버라이드 필요) |
| **`superna9999/meta-meson`** | `scarthgap` (`524ab040...`) | 현재 로컬 `conf/layer.conf`는 `scarthgap`만 선언. 커뮤니티 대응 지연 가능 및 **내부 레시피 Wrynose 비호환 구문 다수 포함**(`kernel-fitimage` 제거, `WORKDIR`→`UNPACKDIR`) → 미대응 시 `meta-plat-bsp-amlogic`에서 직접 보완/오버라이드 필요 |
| **`meta-rauc`** | `rauc/meta-rauc` `scarthgap` (`d63878f2...`) | **`wrynose`** 브랜치 및 `LAYERSERIES_COMPAT` 지원. **단, Wrynose hermetic `/usr/` 정책으로 `rauc-conf` 기본 설치 경로가 `/usr/lib/rauc`로 변경됨** |
| **`meta-odroid`** (`akuster`) | 미포함 (`progress.md`상 `scarthgap` 미지원) | **Public Archive(유지보수 종료)** 상태로 `scarthgap`/`wrynose` 없음 → `ODROID-XU4` Yocto 편입 시 자체 최소 레이어(`meta-plat-bsp-odroid`) 신규 작성 필수 |

### 2-2. 자체 레이어(`meta-plat-*`) 및 `kas` 파일별 비호환/충돌 점검

1. **`LAYERSERIES_COMPAT` & `DISTRO_CODENAME` 일괄 갱신 필요**
   - 4개 자체 레이어 `conf/layer.conf` 모두 `"scarthgap"` 단독 지정:
     - [meta-plat-common/conf/layer.conf](../targets/yocto/meta-plat-common/conf/layer.conf#L14)
     - [meta-plat-bsp-rpi/conf/layer.conf](../targets/yocto/meta-plat-bsp-rpi/conf/layer.conf#L13)
     - [meta-plat-bsp-amlogic/conf/layer.conf](../targets/yocto/meta-plat-bsp-amlogic/conf/layer.conf#L13)
     - [meta-plat-ota/conf/layer.conf](../targets/yocto/meta-plat-ota/conf/layer.conf#L14)
   - [plat-fw.conf](../targets/yocto/meta-plat-common/conf/distro/plat-fw.conf#L6)의 `DISTRO_CODENAME = "scarthgap"`도 변수화 또는 `wrynose` 분기 필요.

2. **`UNPACKDIR` 전환으로 즉시 빌드 실패하는 레시피 (Yocto 5.1+ 변경)**
   - [fw-hello.bb](../targets/yocto/meta-plat-common/recipes-apps/fw-hello/fw-hello.bb#L14): `S = "${WORKDIR}"` → **`S = "${UNPACKDIR}"`**로 변경 필요.
   - [rauc-conf.bbappend](../targets/yocto/meta-plat-ota/recipes-core/rauc/rauc-conf.bbappend#L10-L12): `${WORKDIR}/system-rpi3.conf`, `${WORKDIR}/keys/dev/ca.cert.pem` → **`${UNPACKDIR}`**로 변경 및 `meta-rauc`의 `/usr/lib/rauc` vs `/etc/rauc` 정책 정합성 확인 필요.
   - `meta-meson` 내부 [linux.inc](../targets/yocto/repos/meta-meson/recipes-kernel/linux/linux.inc#L118) (`${WORKDIR}/defconfig`) 및 [linux-meson.inc](../targets/yocto/repos/meta-meson/recipes-kernel/linux/linux-meson.inc#L15) (`S = "${WORKDIR}/git"`) 역시 구형 방식이므로 `linux-cip_6.12.bb`로 우회 권장.

3. **`debug-tweaks` 제거 (Yocto 5.2+ 변경)**
   - [scarthgap.yml](../targets/yocto/kas/base/scarthgap.yml#L44): `EXTRA_IMAGE_FEATURES += "debug-tweaks ssh-server-dropbear"` → `wrynose`에서는 `dev` 프로파일에 한해 `allow-empty-password allow-root-login empty-root-password post-install-logging`으로 대체 (`prod`는 제거).

4. **`kernel-fitimage` 클래스 제거 (Yocto 5.3 / 6.0 변경)**
   - [amlogic-modern-boot.inc](../targets/yocto/repos/meta-meson/conf/machine/include/amlogic-modern-boot.inc#L2-L3): `KERNEL_CLASSES ?= "kernel kernel-fitimage"`, `KERNEL_IMAGETYPE ?= "fitImage"` → Wrynose에서 `kernel-fitimage` 제거(`kernel-fit-image` / `linux-yocto-fitimage`로 대체).
   - `ODROID-C2`는 `Image` + `boot.scr` (슬롯 `/boot/Image`)로 Buildroot와 통일하거나 `kernel-fit-image`로 이관 필요.

5. **`GCC 15.2 (gnu23)`, `glibc 2.43`, `systemd` 기본화, `SPDX 3.0`**
   - **`fw-hello`**: [CMakeLists.txt](../common/apps/fw-hello/CMakeLists.txt#L4)에 `CMAKE_C_STANDARD 11` 명시, [main.c](../common/apps/fw-hello/main.c#L1)에 `_POSIX_C_SOURCE 200809L` 사용 → GCC 15.2 / glibc 2.43 영향 거의 없음.
   - **커널 / U-Boot / 외부 패키지**: 구형 U-Boot나 `meta-meson`의 `acs_tool.py` 등은 GCC 15 `gnu23` 또는 호스트 Python 3.12+에서 빌드 실패 가능 → 필요 시 `-std=gnu11` 보정.
   - **`systemd` 기본화**: Wrynose에서 SysVinit 호환 레이어 제거됨. RPi 3 `1 GB RAM` 환경의 `systemd` + `glibc 2.43` 메모리 점유량 재측정 필요 (`scarthgap` 기준 `955 MiB / 840 MiB free`).
   - **`SPDX 3.0` / `sbom-cve-check`**: SPDX 2.2 및 기존 `cve-check` 제거. SPDX 3.0 생성 시 빌드 시간/디스크 사용량 점검 필요 *(참고: [plat-fw-bundle.bb](../targets/yocto/meta-plat-ota/recipes-core/bundles/plat-fw-bundle.bb)의 `/workspace/...` 하드코딩 경로는 `7f9a8cbd47`에서 `${THISDIR}` 상대경로로 이미 해소됨)*.
   - **캐시 분리**: `scarthgap` `cache/sstate` 재사용 불가 → `/workspace/cache/sstate-scarthgap` / `sstate-wrynose` 분리 필수 (`13 GiB RAM` 호스트 보호).
   - **Docker 이미지**: [yocto.Dockerfile](../docker/yocto.Dockerfile#L1-L36) (`ubuntu:22.04` + 버전 미고정 `kas`) → Wrynose 공식 지원 호스트(`Ubuntu 24.04/26.04`) 및 최신 `kas` 호환성 점검 필요.

### 2-3. `linux-cip_6.12.bb` 오버라이드 시 충돌 포인트

| 변수 / 메커니즘 | RPi (`meta-raspberrypi`) 충돌 | Amlogic (`meta-meson`) 충돌 | 해결 방향 |
| :--- | :--- | :--- | :--- |
| **`PREFERRED_PROVIDER_virtual/kernel`** | [rpi-default-providers.inc](../targets/yocto/repos/meta-raspberrypi/conf/machine/include/rpi-default-providers.inc#L3)가 `??= "linux-raspberrypi"` → `=`로 오버라이드 가능. 단 [linux-raspberrypi_%.bbappend](../targets/yocto/meta-plat-bsp-rpi/recipes-kernel/linux/linux-raspberrypi_%.bbappend) 미적용됨 | [amlogic-modern-boot.inc](../targets/yocto/repos/meta-meson/conf/machine/include/amlogic-modern-boot.inc#L1)가 `?= "linux-yocto"` → `=`로 오버라이드 가능 | `meta-plat-common/recipes-kernel/linux/linux-cip_6.12.bb` 신설 후 `plat-fw.conf` 또는 feature `.yml`에서 `PREFERRED_PROVIDER_virtual/kernel = "linux-cip"` 지정 + `linux-cip_%.bbappend`로 OTA fragment 이동 |
| **`KERNEL_IMAGETYPE`** | `raspberrypi3-64`/`4-64`는 `Image` (`booti`) → 동일 | `amlogic-modern-boot.inc`가 `KERNEL_IMAGETYPE ?= "fitImage"`, `KERNEL_CLASSES ?= "kernel kernel-fitimage"` → **Wrynose에서 파싱 에러** | `meta-plat-bsp-amlogic` 또는 machine conf override에서 `KERNEL_CLASSES = "kernel"`, `KERNEL_IMAGETYPE = "Image"`로 통일 (또는 `kernel-fit-image` 전환) |
| **`KERNEL_DEVICETREE` & `IMAGE_BOOT_FILES`** | **치명적 충돌**: [rpi-base.inc](../targets/yocto/repos/meta-raspberrypi/conf/machine/include/rpi-base.inc#L17-L115)가 `bcm2710-rpi-3-b*.dtb`, `bcm2711-rpi-cm4s.dtb`, `overlays/*.dtbo` 50여 개를 `KERNEL_DEVICETREE` 및 `make_dtb_boot_files(d)`로 `IMAGE_BOOT_FILES`에 포함시킴. `linux-cip`에는 이 파일들이 없어 `do_compile`/`do_image_wic` 실패 | [hardkernel-odroidc2-dtb.inc](../targets/yocto/repos/meta-meson/conf/machine/include/hardkernel-odroidc2-dtb.inc#L3-L4)가 `amlogic/meson-gxbb-odroidc2.dtb` 사용 → 메인라인 `6.12-cip`와 경로·이름 일치. 단 `IMAGE_BOOT_FILES`가 `fitImage` 전제 | RPi 머신별로 `KERNEL_DEVICETREE:raspberrypi3-64 = "broadcom/bcm2837-rpi-3-b.dtb broadcom/bcm2837-rpi-3-b-plus.dtb"`, `RPI_KERNEL_DEVICETREE_OVERLAYS = ""` 오버라이드 필수 |
| **`rpi-config` (`config.txt`)** | [rpi-config_git.bb](../targets/yocto/repos/meta-raspberrypi/recipes-bsp/bootfiles/rpi-config_git.bb#L337-L343)가 `raspberrypi3-64`에 `dtparam=audio=on` 강제 추가 및 `VC4DTBO` 등 `dtoverlay=` 삽입. `linux-cip`에 해당 `.dtbo` 없으면 부팅 시 무시/오작동 | 해당 없음 | `RPI_EXTRA_CONFIG` / `rpi-config_%.bbappend`로 `config.txt` 제어 + `device_tree=` / UART 설정과 메인라인 DTB 일치화 |
| **OTA 하드코딩** | [meta-plat-ota](../targets/yocto/meta-plat-ota/recipes-core/rauc/rauc-conf.bbappend)가 `system-rpi3.conf`, `soc-platform-rpi3`, `/dev/mmcblk0p1`/`p5`에 결합됨 | C2에 `meta-plat-ota` 재사용 시 compatible/디바이스명 충돌 | 머신/보드별 `system.conf` 분리 및 `RAUC_BUNDLE_COMPATIBLE` 머신 변수화 |

---

## 3. 보드 × 항목별 리스크 매트릭스 및 우선순위 체크리스트

### 3-1. 보드 × 항목별 리스크 매트릭스

| 보드 | 커널 `6.12-cip` DTB/드라이버 | 부트 계약 (`config.txt`/U-Boot/bl) | Yocto `Wrynose` 레이어/레시피 | 실기 검증 의존도 | 종합 위험도 |
| :--- | :---: | :---: | :---: | :---: | :---: |
| **RPi 3B/3B+** | **고** (`bcm2710`→`bcm2837`, `disable-bt` 오버레이) | **중~고** (`fdt_addr` vs `/boot` DTB, `ttyAMA0`/`ttyS0`) | **중** (`poky` 분리, `UNPACKDIR`, `KERNEL_DEVICETREE`, `/usr/lib/rauc`) | **고** (A/B+Wi-Fi+UART) | **고** |
| **RPi 4B** | **고** (`PCIe`/`VL805`, `bcmgenet`, `cm4s` DTB, 오버레이) | **중~고** (`start4.elf`+`armstub8-gic`, U-Boot/tryboot) | **중** (RPi 3과 동일; `linux-cip` fragment 공유 가능) | **고** (USB3/ETH/GIC) | **고** |
| **ODROID-C2** | **저** (이미 BR `6.12.123` 동작 수준) | **중** (`mmcblk1p2` 고정 → `PARTUUID`, `fitImage`→`Image`) | **고** (`meta-meson` `wrynose`·`kernel-fitimage`·`UNPACKDIR` 깨짐) | **고** (실기 미검증) | **중~고** |
| **ODROID-XU4** | **중** (BR `6.12.123` 빌드됨, `TMU`/USB3/eMMC 확인) | **중** (`BL1/BL2/TZSW` fusing 연동, `mmcblk1p2`) | **최고** (`meta-odroid` 아카이브 → 자체 레이어 신규 작성) | **고** (실기 미검증) | **고** |
| **ODROID-C1** | **중** (BR `6.12.123` 빌드됨, **`armel`→`armhf` 버그 수정**) | **고** (구형 S805 BL1/U-Boot + 12M `zImage` 로드) | **해당 없음** (Yocto 제외 정책 유지) | **고** (실기 미검증) | **중~고** |

### 3-2. 즉시 조치 가능한 우선순위 체크리스트

- [ ] **1. 실기 기준선 확보 (선행 고정)**: Phase 2.5 RPi 3 A/B 실기 검증 및 `ODROID-C2` 기존 빌드 실기 부팅 통과 (`6.12-cip`·`Wrynose`와 원인 분리)
- [ ] **2. Buildroot 결함/계약 정리**:
  - [odroid-c1_fw_defconfig](../targets/buildroot/external/configs/odroid-c1_fw_defconfig)에 `BR2_ARM_ENABLE_VFP=y` / `BR2_ARM_ENABLE_NEON=y` 누락으로 `armel` 강등되는 문제 수정
  - `odroid-c2`/`xu4` `boot.cmd`의 고정 `mmcblk*p2` → `PARTUUID` 전환 검토
- [ ] **3. Yocto `Wrynose` 선행 호환 패치**:
  - [fw-hello.bb](../targets/yocto/meta-plat-common/recipes-apps/fw-hello/fw-hello.bb#L14) `S = "${WORKDIR}"` → `S = "${UNPACKDIR}"`
  - [rauc-conf.bbappend](../targets/yocto/meta-plat-ota/recipes-core/rauc/rauc-conf.bbappend#L10-L12) `${WORKDIR}` → `${UNPACKDIR}` 및 `/usr/lib/rauc` 경로 확인
  - `kas/base/wrynose.yml` 초안 작성 (`openembedded-core` + `meta-yocto` 분리, `SSTATE_DIR = "/workspace/cache/sstate-wrynose"`, `debug-tweaks` 대체)
- [ ] **4. `linux-cip_6.12` 설계 확정**:
  - RPi 3/4 메인라인 DTB(`bcm2837-rpi-3-b{,-plus}.dtb`, `bcm2711-rpi-4-b.dtb`) 채택 시 `dtoverlay=disable-bt` 대체 방안 결정 (메인라인 DTS 오버레이 자체 빌드 vs `ttyS0` `core_freq=250` 사용)
  - `meta-plat-common/recipes-kernel/linux/linux-cip_6.12.bb` + 보드별 `.cfg` fragment + `KERNEL_DEVICETREE:rpi` / `RPI_KERNEL_DEVICETREE_OVERLAYS = ""` 오버라이드 정의
  - `meta-plat-bsp-amlogic`에서 `KERNEL_CLASSES = "kernel"`, `KERNEL_IMAGETYPE = "Image"` 오버라이드(Wrynose `kernel-fitimage` 제거 회피)
