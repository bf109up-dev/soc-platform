# SoC 공용플랫폼 빌드 로그 및 이슈 기록

프로젝트의 보드/타겟별 빌드 이력, 단계별 소요 시간, 발생한 문제와 해결 방법을 기록하는 문서입니다.

- 원본 상세 로그: `out/logs/<target>-<YYYYMMDD-HHMMSS>.log` (향후 `out/logs/<board>-<os>-<YYYYMMDD-HHMMSS>.log`로 통일 예정), 기존 `out/buildroot.log`, `out/yocto.log`
- 자동 누적 타임스탬프 기록: `out/build-history.tsv`

---

## 1. [RPi 3] Buildroot (`rpi3_fw_defconfig`, `aarch64`)

### 빌드 이력 및 소요 시간

| 회차 | 시작 (KST) | 종료 (KST) | 소요 시간 | 결과 | 비고 / 핵심 이벤트 |
| --- | --- | --- | --- | --- | --- |
| **1차** | 2026-12-25 20:13:58 | 2026-12-25 20:24:25 | **10m 27s** | ❌ 실패 (`exit 2`) | Docker 이미지 생성 + Buildroot `2025.02.x` 클론 + 호스트 패키지 빌드 완료 후, `linux-headers-custom` 다운로드 404 |
| **2차** | 2026-12-25 20:24:51 | 2026-12-25 20:27:43 | **2m 52s** | ❌ 실패 (`exit 2`) | 커널 커밋 수정 후 증분 재빌드 시도 → `glibc` configure 실패 (기존 uClibc `output/` 혼재) |
| **3차** | 2026-12-25 ~20:28 | *(로그 미기록)* | - | ✅ 완료 | `cache/dl/` 유지 + 클린 재빌드, `dropbear 2026.95` 임시 패치, `genimage` 64 MiB `boot.vfat` 및 4M 정렬 MBR 적용 → QEMU 및 **RPi 3 실기 검증 완료** (`Linux 6.6.28-v8`, `fw-hello` 확인) |

> **참고**: 1차 시도의 Docker 이미지 빌드 및 Buildroot 클론 시간은 이후 회차에서 캐시 재사용됩니다.

### 발생한 문제점 및 조치 내역

#### 이슈 #1: `linux-headers-custom` 다운로드 실패 (`404 Not Found`)
- **발생 시점**: 1차 빌드 (2026-12-25 20:24:22 KST)
- **증상**:
  ```text
  https://github.com/raspberrypi/linux/archive/1.20241126/linux-1.20241126.tar.gz
  ERROR 404: Not Found.
  make: *** [package/pkg-generic.mk:179: .../linux-headers-custom/.stamp_downloaded] Error 1
  ```
- **원인**: `targets/buildroot/external/configs/rpi3_fw_defconfig`에 존재하지 않는 `raspberrypi/linux` 태그(`1.20241126`)가 지정됨.
- **조치**: Buildroot 공식 `upstream/buildroot/configs/raspberrypi3_64_defconfig`의 검증된 6.6 커널 커밋(`576cc10e1ed50a9eacffc7a05c796051d7343ea4`)으로 교체하고, `BR2_PACKAGE_HOST_LINUX_HEADERS_CUSTOM_6_6=y`, `BR2_GLOBAL_PATCH_DIR="board/raspberrypi/patches"`, `BR2_TOOLCHAIN_BUILDROOT_CXX=y`를 반영.

#### 이슈 #2: `glibc` configure 실패 (`cannot compute suffix of object files: cannot compile`)
- **발생 시점**: 2차 빌드 (2026-12-25 20:27:43 KST)
- **증상**:
  ```text
  configure: error: cannot compute suffix of object files: cannot compile
  make: *** [package/pkg-generic.mk:263: .../glibc-2.41-.../.stamp_configured] Error 1
  ```
- **원인**: 1차 시도는 `uClibc` (`aarch64-buildroot-linux-uclibc`) 툴체인으로 빌드되었고, 2차 시도는 `BR2_PACKAGE_HOST_LINUX_HEADERS_CUSTOM_6_6=y` 적용과 함께 `glibc` (`aarch64-buildroot-linux-gnu`)로 전환되었으나, 동일한 `targets/buildroot/output/` 디렉토리를 재사용해 툴체인 산출물이 혼재됨.
- **조치**: 다운로드 캐시(`cache/dl/`)는 유지하고 `targets/buildroot/output/`만 비운 뒤 클린 재빌드 수행.

#### 참고 경고 (오류 아님)
- **메시지**: `libext2fs.dvi Error 127 (ignored)`, `install-doc-libs Error 1 (ignored)`
- **설명**: Buildroot 호스트 `e2fsprogs` 문서(DVI/texinfo) 생성 도구가 Docker 최소 이미지에 없어 문서 빌드만 건너뛴 정상 무시 경고.

---

## 2. [RPi 3] Yocto (`scarthgap`, `raspberrypi3-64`)

| 회차 | 시작 (KST) | 종료 (KST) | 소요 시간 | 결과 | 비고 |
| --- | --- | --- | --- | --- | --- |
| **1차** | *(로그 참조: `out/logs/yocto-*.log`)* | - | **약 1시간 14분** | ✅ 완료 (`exit 0`, 4,075 태스크) | `kas` 상대경로 수정(`b3807a7`) 후 전체 빌드 성공, QEMU(`Multi-User System`, ~11초) 및 **RPi 3 실기 검증 완료** (`Linux 6.6.63-v8`, `fw-hello` 확인) |

---

## 2-1. [RPi 3] Phase 2.5 OTA (`U-Boot + A/B + Recovery + RAUC`)

| 타겟 | 회차 | 시작 ~ 종료 (KST) | 소요 시간 | 결과 | 비고 |
| --- | --- | --- | --- | --- | --- |
| `rpi3-ab-buildroot` | 1차 | `2026-12-27 10:03:23 ~ 10:57:21` | **53m 58s** | ⚠️ `exit 127` (내부 완료) | 도중 `build.sh` 수정으로 종료 시점 오프셋 밀림; 내부 빌드 및 `buildroot-rpi3.raucb` (36M) 생성 100% 성공 |
| `rpi3-recovery-buildroot` | 1차 | `2026-12-27 10:58:05 ~ 11:47:04` | **48m 59s** | ✅ 완료 (`exit 0`) | RO Buildroot `rootfs.ext4` (160M), `dropbear`/`dhcpcd`/`dd`/`rauc`/`u-boot-tools`/`fw-hello` |
| `rpi3-ota-yocto` | 1차 | `2026-12-27 11:48:20 ~ 12:17:10` | **28m 49s** | ✅ 완료 (`exit 0`, 4,369 태스크) | `yocto-rpi3.raucb` (54M), `rootfs.ext4` (208M) |
| `rpi3-ab-buildroot` | 2차 (증분) | `2026-12-28 06:03:00 ~ 06:03:14` | **0m 14s** | ✅ 완료 (`exit 0`) | `7f9a8cbd47` 반영 (사전 `uboot.env` 제거, `panic=10`/`reset` 롤백, `watchdog=on`/`gpu_mem=32`) |
| `rpi3-ota-yocto` | 2차 (증분) | `2026-12-28 06:03:14 ~ 06:09:10` | **5m 56s** | ✅ 완료 (`exit 0`) | `7f9a8cbd47` 반영 (`libubootenv_%.bbappend` `/etc/fw_env.config`, `plat-fw-bundle.bb` `${THISDIR}` 상대경로) |

*(상세 구현·5파티션 검증·RAUC 서명 검증 내역은 [U-Boot_AB_Recovery_RAUC_빌드.md](U-Boot_AB_Recovery_RAUC_%EB%B9%8C%EB%93%9C.md) 참조)*

---

## 3. 보드 확장 빌드 이력 (`RPi 4B / ODROID-C2 / XU4 / C1`)

| 보드 | 타겟 OS | 회차 | 소요 시간 | 결과 | 비고 |
| --- | --- | --- | --- | --- | --- |
| **RPi 4B** (`BCM2711`, `aarch64`) | Buildroot | 1~2차 | 0m 55s / 0m 9s | ❌ 실패 (`exit 2`) | 중복 실행 충돌로 `output-rpi4/build/host-pkgconf-2.3.0` 손상 → 해당 디렉터리 정리 후 재빌드 |
| **RPi 4B** (`BCM2711`, `aarch64`) | Buildroot | **3차** | **42m 52s** (`12:17:54 ~ 13:00:46`) | ✅ 완료 (`exit 0`) | `out/rpi4/buildroot/sdcard.img` (336 MiB, `p1` 16 MiB 정렬), `Image` (`6.6.28-v8`, 22 MiB), `bcm2711-rpi-4-b.dtb` (55 KiB, 외 `400/cm4/cm4s`), `fw-hello` (`ELF 64-bit aarch64`), 로그: `out/logs/rpi4-buildroot-20261227-121754.log` |
| **RPi 4B** (`BCM2711`, `aarch64`) | Yocto (`scarthgap`) | **1차** | **60m 54s** (`13:01:33 ~ 14:02:27`) | ✅ 완료 (`exit 0`, 4,075 태스크 / 2,006 캐시) | `meta-plat-common` 무수정 재사용, `out/rpi4/yocto/sdcard.img` (349.2 MiB), `Image` (`6.6.63-v8`, 27 MiB), `bcm2711-rpi-4-b.dtb` (55 KiB), `fw-hello cortexa72 1.0-r0` (`ELF 64-bit aarch64`), 로그: `out/logs/rpi4-yocto-20261227-130133.log` |
| **RPi 4B** (`BCM2711`, `aarch64`) | Yocto (`scarthgap`) | **2차 (재빌드)** | **0m 11s** (`14:04:46 ~ 14:04:57`) | ✅ 완료 (`exit 0`, 4,075 태스크 / 4,075 캐시) | `sstate` 100% 히트 (`152/152` local, `1,776` current), `out/rpi4/yocto/` 산출물·`fw-hello` 재확인, 로그: `out/logs/rpi4-yocto-20261227-140446.log` |
| **ODROID-C2** (`aarch64`) | Buildroot | 1~4차 | 0m 7s / 17m 12s / 0m 16s / 3m 21s | ❌ 실패 | `BR2_TARGET_UBOOT_BOARD_DEFCONFIG` 미지정 → `dropbear` 패치 중복(`0001` → `0002` 재작성) → `uboot` `host-gnutls` 누락(`BR2_TARGET_UBOOT_NEEDS_GNUTLS=y`) |
| **ODROID-C2** (`aarch64`) | Buildroot | **5차** | **22m 54s** | ✅ 완료 (`exit 0`) | `out/odroid-c2/buildroot/sdcard.img` (336 MiB), `Image` (37 MiB), `meson-gxbb-odroidc2.dtb`, `BL1/BL2/FIP + U-Boot 2025.01`, `p1` 16 MiB 정렬, `fw-hello` (`ELF 64-bit aarch64`, Linux 6.12) |
| **ODROID-C2** (`aarch64`) | Yocto (`scarthgap`) | **1차** | ~19m (재개 0m 13s) | ✅ 완료 (`exit 0`, 4,124 태스크) | `meta-meson` (`524ab040...`), `meta-plat-common` 무수정 재사용, `out/odroid-c2/yocto/sdcard.img` (247 MiB), `fitImage` (11 MiB), `meson-gxbb-odroidc2.dtb` (28 KiB), `fw-hello cortexa53 1.0-r0` |
| **ODROID-C2** (`aarch64`) | Yocto (`scarthgap`) | **2차 (재빌드)** | **4m 51s** (`10:07:34 ~ 10:12:25`) | ✅ 완료 (`exit 0`, 4,124 태스크) | 별도 빌드 채팅 실행, `sstate` 캐시 `4,094`개 히트, 경고 1건(`BBFILE_PATTERN_plat-bsp-amlogic` 무해), 로그: `out/logs/odroid-c2-yocto-20261227-100734.log` |
| **ODROID-XU4** (`armv7l`) | Buildroot | **1차** | **30m 54s** | ✅ 완료 (`exit 0`) | `out/odroid-xu4/buildroot/sdcard.img` (336 MiB), `zImage` (8.3 MiB), `exynos5422-odroidxu4.dtb` (64 KiB), `u-boot.bin` (544 KiB, `odroid-xu3`), `p1` 16 MiB 정렬, `fw-hello` (`ELF 32-bit armhf`, Linux 6.12) |
| **ODROID-C1** (`armv7l`) | Buildroot | **1차** | **31m 49s** | ✅ 완료 (`exit 0`) | `out/odroid-c1/buildroot/sdcard.img` (336 MiB), `zImage` (12 MiB), `meson8b-odroidc1.dtb` (22 KiB), `boot.scr`, `p1` 16 MiB 정렬, `fw-hello` (`ELF 32-bit armel`, Linux 6.12; `BL1/U-Boot` 별도 fusing) |

---

## 4. 자동 로그 및 시간 측정 방법

앞으로 빌드 실행 시 `scripts/log-build.sh`가 아래 파일을 자동으로 기록합니다:
- `out/logs/<target>-<YYYYMMDD-HHMMSS>.log`: 회차별 전체 타임스탬프 로그 (`BOARD` 축 도입 후 `<board>-<os>-` 형식으로 확장 예정)
- `out/build-history.tsv`: 타겟, 시작/종료 시각, 소요 시간(초/분:초), 종료 코드 누적 표
