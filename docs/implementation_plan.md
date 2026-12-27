# SoC 공용플랫폼 멀티 타겟 펌웨어 구축 계획

현재 저장소(`/home/yang/work/agy/soc-platform`)에서 **Raspberry Pi 3** 기준선(Buildroot / Yocto 실기 검증 완료)을 바탕으로 **ODROID(`C2`, `XU4`, `C1`)** 및 향후 **RPi 4/5, i.MX, Rockchip, Qualcomm**과 **Ubuntu / Android**까지 확장하는 공용플랫폼 설계 및 실행 계획입니다.

---

## 1. 호스트 환경 분석 및 제약사항 반영

현재 개발 머신 환경 점검 결과:
- **OS / CPU**: Ubuntu x86_64 (Kernel 7.0), **16코어**
- **메모리**: **RAM 13 GiB** + Swap 15 GiB
- **디스크**: `/home/yang` 여유 공간 **1.2 TB (NVMe)** — Buildroot, Yocto, Ubuntu, Android(AOSP) 모두 수용 가능
- **도구**: `docker`, `git`, `python3` 설치됨

> [!IMPORTANT]
> **호스트 특성에 맞춘 핵심 설계 결정**
> 1. **Docker 기반 빌드 환경 분리**: 호스트 커널/OS가 최신 버전이므로, Yocto LTS 및 AOSP 빌드 시 호스트 GCC/Python 버전 충돌을 방지하기 위해 타겟별 **Docker 빌드 컨테이너**를 기본으로 구성합니다.
> 2. **메모리 안전 병렬도 제한 (13 GiB RAM)**: 16코어를 전부 병렬 링크에 사용하면 Yocto/Android 빌드 중 OOM이 발생할 수 있습니다. Yocto는 `BB_NUMBER_THREADS = "8"`, `PARALLEL_MAKE = "-j 8"` 수준으로 기본 제한하고, `cache/` 디렉토리에 `downloads`와 `sstate-cache`를 영구 마운트합니다.

---

## 2. 디렉토리 아키텍처 설계 (현행 → 확장 목표)

핵심 원칙은 **공통 자산(`common/`)과 보드/SoC BSP(`soc/`, `boards/`), OS별 빌드 시스템(`targets/` 또는 `os/`)의 완전한 분리**, 그리고 **단일 진입점(`Makefile`)과 `out/<board>/<os>/` 산출물 통일**입니다.

```text
/home/yang/work/agy/soc-platform/
├── Makefile                    # 통합 빌드/플래싱 진입점 (BOARD?=rpi3 지원, make buildroot / make yocto)
├── README.md                   # 프로젝트 가이드 및 보드 연결 방법
├── common/                     # OS·SoC 독립적 공통 펌웨어 자산
│   ├── apps/                   # 커스텀 앱/데몬 소스 (CMake/Meson → 모든 타겟 재사용)
│   │   └── fw-hello/           # 파이프라인 검증용 샘플 C/C++ 데몬 (SoC/OS 독립, rauc.slot 출력)
│   ├── ota/                    # Phase 2.5 공용 OTA 자산 (boot.cmd, RAUC 설정/fragment, genimage)
│   ├── platform-api/           # (확장) libplatinfo, plat-bootctl 공통 계약 인터페이스
│   └── rootfs-common/          # 공통 스크립트, systemd/init 설정 등
├── targets/                    # OS별 빌드 시스템 (서로 독립적)
│   ├── buildroot/              # [Phase 1] BR2_EXTERNAL 구조 (RPi 3/4, C2/XU4/C1, A/B, Recovery)
│   │   ├── external/           # external.desc, Config.in, external.mk
│   │   │   ├── board/<board>/  # rpi3, rpi4, odroid-c2, odroid-xu4, odroid-c1 (genimage, post-build, boot)
│   │   │   ├── configs/        # <board>_fw_defconfig, rpi3_{ab,recovery}_defconfig
│   │   │   └── package/        # common/apps 연동 Buildroot 패키지
│   │   └── build.sh
│   ├── yocto/                  # [Phase 2] kas + 커스텀 메타 레이어 구조
│   │   ├── kas/                # base/scarthgap.yml + board/<board>.yml + features/ota-rauc.yml
│   │   ├── meta-plat-common/   # 공통 distro, 이미지, 앱 레시피 (벤더 BSP 의존성 0)
│   │   ├── meta-plat-ota/      # 공용 RAUC 설정·번들 레이어 (벤더 BSP 의존성 0)
│   │   ├── meta-plat-bsp-rpi/  # RPi 전용 얇은 BSP 글루 레이어
│   │   └── meta-plat-bsp-amlogic/ # Amlogic(ODROID-C2) 얇은 BSP 글루 레이어
│   ├── ubuntu/                 # [Phase 3 확장] mmdebstrap/debootstrap + 보드 커널 + genimage
│   └── android/                # [Phase 4 확장] AOSP / 벤더 매니페스트 (storage_profile 별도 분리)
├── docker/                     # 타겟별 재현 가능한 빌드 환경 Dockerfile
├── scripts/                    # check-host.sh, flash.sh, qemu.sh, serial.sh, log-build.sh
├── upstream/                   # (.gitignore/외부 관리) buildroot 등 업스트림 소스
├── cache/                      # (.gitignore) 공유 다운로드/빌드 캐시 (dl/, sstate/, ccache/)
└── out/                        # (.gitignore) 최종 산출물 (목표: out/<board>/<os>/<profile>/)
    ├── rpi3/buildroot/sdcard.img
    └── rpi3/yocto/sdcard.img
```

> [!NOTE]
> **점진적 전환 원칙 (Strangler Pattern)**: 기존 `make buildroot` / `make yocto` 호환(`BOARD ?= rpi3`)을 유지한 채 `BOARD` 축 분리 → `out/<board>/<os>/` 전환 → `common/`의 RPi 전용 설정(`config.txt`, `cmdline.txt`) 보드 경로 이동 → `meta-plat-common` 분리 순서로 진행합니다.

```mermaid
flowchart LR
    Common["common/ (앱, platform-api)"]
    Board["보드 BSP (rpi3 / odroid-c2 / xu4 / c1)"]
    BR["targets/buildroot (BR2_EXTERNAL)"]
    Yocto["targets/yocto (kas + meta-plat-*)"]
    Ubuntu["targets/ubuntu (확장 예정)"]
    Android["targets/android (확장 예정)"]
    Out["out/<board>/<os>/sdcard.img"]
    Target["실기 검증 (UART / SSH / HIL)"]

    Common & Board --> BR & Yocto & Ubuntu & Android
    BR & Yocto --> Out
    Ubuntu -.-> Out
    Android -.-> Out
    Out -->|"scripts/flash.sh"| Target
```

---

### 2-1. 기본 SD/eMMC 파티션 및 업데이트 구조 (`U-Boot + A/B + Recovery`)

원격 운영 및 멀티 보드·멀티 타겟(`Buildroot` / `Yocto`) 전환·복구를 위해 아래 5파티션 구조를 기본으로 채택합니다. (`p1` boot 파티션은 업데이트 시 건드리지 않고 고정 유지하며, **향후 ODROID 등 raw 부트로더 영역 확보를 위해 `p1`은 `16 MiB` 이상 오프셋에 정렬**합니다.)

```text
┌──────────────┬──────────────┬──────────────┬───────────────────┬──────────────┐
│ p1: boot     │ p2: rootfs_A │ p3: rootfs_B │ p4: recovery (RO) │ p5: data     │
│ FAT32 (64MB) │ ext4         │ ext4         │ Buildroot 최소 OS │ ext4 (나머지) │
│ U-Boot       │ 슬롯 A       │ 슬롯 B       │ SSH + dd + rauc   │ 설정/모델/로그│
└──────────────┴──────────────┴──────────────┴───────────────────┴──────────────┘
```

- **왜 `p1`을 고정하는가 (RPi 3 제약 & 부트 영역 분리)**:
  - RPi 3 Boot ROM은 **첫 번째 FAT32 파티션(`p1`)**에서만 펌웨어와 `U-Boot`를 읽을 수 있고, FAT32는 저널링이 없어 쓰기 중 전원 차단 시 브릭(brick) 위험이 큽니다.
  - 따라서 **`p1`에는 최소 부트로더만 고정**합니다: `bootcode.bin`, `start.elf`, `fixup.dat`, `config.txt`, `u-boot.bin`, `boot.scr`, `uboot.env`
  - 대신 **커널(`Image`), DTB(`*.dtb`), 오버레이, (선택) FIT 이미지(`fitImage`)는 각 슬롯(`p2`, `p3`, `p4`)의 `/boot/`에 포함**시킵니다. `U-Boot`가 `ext4load`로 선택된 슬롯 내부의 커널·DTB를 직접 로드하므로, **커널 + DTB + rootfs가 함께 원자적으로 A/B 업데이트·롤백**되며 `Buildroot(6.6.28) ↔ Yocto(6.6.63)` 커널 전환도 문제없이 동작합니다.
- **드물게 `p1`(U-Boot / RPi 펌웨어) 자체를 업데이트해야 할 때**:
  - 일반 A/B 슬롯 업데이트에는 포함하지 않고, 보안 패치/버그 수정 등으로 필요할 때만 **별도 체크섬 검증 업데이트 또는 `p4 (recovery)`에서 원격 교체**합니다.
- **평소 업데이트**: 실행 중이지 않은 슬롯(`A ↔ B`)에 `RAUC` / `SWUpdate` 번들(커널+DTB+rootfs)을 기록 후 재부팅
- **자동 롤백**: `boot_left` 카운트 소진 시 이전 슬롯(`A ↔ B`)으로 자동 복귀
- **Recovery 복구**: A·B 모두 실패하거나 `fw_setenv boot_target recovery` / UART `run boot_recovery` 진입 시, `p4 (recovery, RO Buildroot 최소 OS)`로 부팅해 `T440s` SSH/UART에서 `p2`/`p3` 원격 재플래싱 (`Buildroot ↔ Yocto` 전환 포함)
- **공유 데이터(`p5`)**: 설정 파일, AI 모델(`.tflite`), 로그는 업데이트와 분리해 보존

---

## 3. 단계별 실행 로드맵

### Phase 0: 프로젝트 스캐폴딩 및 공통 인프라 구축 (✅ RPi 3 기준선 완료)
- Git 저장소 초기화 및 기본 디렉토리 구조 생성 (`soc-platform`으로 전환)
- `.gitignore` 구성 (`cache/`, `out/`, 빌드 임시 디렉토리 제외)
- 공통 샘플 앱 `common/apps/fw-hello` 작성 (CMake 기반, 부팅 시 시스템 정보 및 버전 출력 → Buildroot/Yocto 양쪽에서 동일 소스를 빌드·실행하는 E2E 검증용)
- 타겟별 Docker 빌드 환경(`docker/buildroot.Dockerfile`, `docker/yocto.Dockerfile`) 및 통합 `Makefile` 구성
- SD 카드 안전 플래싱 스크립트(`scripts/flash.sh`) 작성

### Phase 1: Buildroot 타겟 구현 및 RPi 3 실기 검증 (빠른 Bring-up)
Yocto보다 빌드 시간이 훨씬 짧아(최초 15~30분) 하드웨어 Bring-up 및 파이프라인 검증에 가장 적합합니다.
- **기반**: Buildroot LTS (예: `2025.02.x` 또는 최신 LTS) + `BR2_EXTERNAL` 방식 적용
- **아키텍처**: 64-bit (`aarch64`, `raspberrypi3_64_defconfig` 기반 커스텀 `rpi3_fw_defconfig`)
- **기본 기능 포함**:
  - UART 시리얼 콘솔 활성화 (`enable_uart=1`, GPIO 14/15)
  - 유선 Ethernet + Wi-Fi 펌웨어(`rpi-wifi-firmware`) + SSH(`openssh` 또는 `dropbear`)
  - `common/apps/fw-hello` Buildroot 패키지로 통합 및 부팅 시 자동 실행/확인
- **검증**:
  1. `make buildroot` 실행 → `out/rpi3/buildroot/sdcard.img` 생성
  2. `scripts/flash.sh out/rpi3/buildroot/sdcard.img /dev/sdX`로 SD 카드 굽기
  3. RPi 3 부팅 후 UART/SSH 접속, 네트워크 및 `fw-hello` 실행 확인

### Phase 2: Yocto 타겟 구현 및 RPi 3 실기 검증 (상용/확장형 리눅스)
패키지 관리, 레이어 확장, OTA/보안 확장에 유리한 Yocto 환경을 구축합니다.
- **기반**: Yocto LTS (`scarthgap` 5.0) + `meta-raspberrypi` + `meta-openembedded`
- **관리 도구**: **`kas`** YAML(`targets/yocto/kas/base/scarthgap.yml` + `targets/yocto/kas/board/rpi3-64.yml`)로 레이어 커밋 SHA와 `local.conf` 설정을 선언적으로 관리
- **커스텀 레이어 `meta-plat-common` / `meta-plat-bsp-rpi`**:
  - `MACHINE = "raspberrypi3-64"`
  - `ENABLE_UART = "1"`, `systemd` init, SSH/네트워크/Wi-Fi 펌웨어 포함
  - 커스텀 이미지 레시피 `plat-fw-image.bb` 작성
  - `common/apps/fw-hello`를 빌드하는 BitBake 레시피(`fw-hello.bb`) 추가
- **메모리/캐시 최적화**:
  - `DL_DIR` → `cache/dl`, `SSTATE_DIR` → `cache/sstate` 연결
  - `BB_NUMBER_THREADS = "8"`, `PARALLEL_MAKE = "-j 8"` 설정
- **검증**:
  1. `make yocto` 실행 → `out/rpi3/yocto/sdcard.img` (`.wic` 변환/링크) 생성
  2. SD 카드 플래싱 후 RPi 3 실기 부팅, UART/SSH 및 `fw-hello` 동작 확인

### Phase 2.5: A/B + Recovery 업데이터 구현 및 검증
원격 환경에서 SD 카드 탈착 없이 안전하게 펌웨어 업데이트·롤백·타겟 전환(`Buildroot ↔ Yocto`)·복구를 수행할 수 있도록 2-1절의 5파티션 구조를 실제 빌드/부트 파이프라인에 통합합니다.

- **파티션 레이아웃 통일 (`genimage` / `wic`)**:
  - `p1` (`boot`, FAT32, 64MB, **고정**): RPi 펌웨어(`bootcode.bin`, `start.elf`, `fixup.dat`, `config.txt`) + **U-Boot** + `boot.scr` + `uboot.env` (업데이트 시 변경하지 않음)
  - `p2` (`rootfs_A`, ext4): 슬롯 A — **rootfs + `/boot/` (커널 `Image`, DTB, 오버레이 / `fitImage`)**
  - `p3` (`rootfs_B`, ext4): 슬롯 B — **rootfs + `/boot/` (커널 `Image`, DTB, 오버레이 / `fitImage`)**
  - `p4` (`recovery`, ext4 RO): Buildroot 최소 복구 OS + 자체 `/boot/` (`dropbear` + `dhcpcd` + `dd` + `rauc` + `u-boot-tools`)
  - `p5` (`data`, ext4, 나머지): 설정, 모델, 로그 등 영구 데이터 (마운트 `/data`)
- **부트로더 & 자동 롤백 (`U-Boot` + `uboot.env`)**:
  - `u-boot` 환경 변수: `boot_order`, `boot_target` (`A`/`B`/`recovery`), `boot_a_left`, `boot_b_left` (기본값 `3`), `upgrade_available`
  - 정상 부팅 완료 시 사용자 공간(부트 성공 확인 서비스)에서 `boot_left` 카운터를 리셋하고 슬롯을 `good`으로 마킹
  - 부팅 실패로 카운터가 `0`이 되면 반대 슬롯(`A ↔ B`)으로 자동 롤백, 양쪽 슬롯 모두 실패하면 `p4 (recovery)`로 자동 진입
- **업데이터 통합 (`RAUC` 우선, 또는 `SWUpdate` 선택)**:
  - Buildroot (`BR2_EXTERNAL`): `uboot`, `uboot-tools`, `rauc`, `squashfs`/`ext4` A/B 이미지 및 복구용 `recovery.ext4` 생성 설정 추가
  - Yocto (`meta-plat-common`): `meta-rauc` 레이어 추가, `u-boot` 연동, `rauc` 번들(`.raucb`) 생성 레시피 및 부트 성공 확인 `systemd` 서비스 추가
  - 서명 검증(개발용 키 → 운영용 키 분리)을 통한 손상/미검증 번들 설치 차단
  - `fw-hello` 및 공통 스크립트에서 현재 부팅 슬롯(`A`/`B`/`recovery`)과 버전 정보 출력 지원
- **Recovery 진입 및 원격 복구 경로**:
  - 수동 진입: `fw_setenv boot_target recovery && reboot` 또는 UART 콘솔에서 `run boot_recovery`
  - 원격 하드 리셋 연계(선택): 스마트 플러그/원격 전원 제어를 통해 행(hang) 발생 시 `boot_left` 차감 → 자동 롤백/Recovery 진입 유도
- **통합 출력물 (`out/`)**:
  - `out/ota/sdcard-ab.img` (최초 1회 플래싱용 5파티션 통합 이미지)
  - `out/ota/buildroot-*.raucb`, `out/ota/yocto-*.raucb` (슬롯 업데이트/전환 번들)
- **검증 시나리오**:
  1. **정상 업데이트 (`A → B`)**: 슬롯 A 부팅 상태에서 번들 설치 → 재부팅 → 슬롯 B 부팅 및 `good` 마킹 확인
  2. **자동 롤백 (`B 실패 → A 복귀`)**: 의도적으로 부팅 실패 상태 유발 → `boot_left` 소진 후 슬롯 A로 자동 복귀 확인
  3. **타겟 전환 (`Buildroot ↔ Yocto`)**: 한 슬롯에서 다른 OS 번들 설치 및 부팅, `p5 (/data)` 데이터 보존 확인
  4. **Recovery 복구**: `p4` 진입 → SSH/UART 접속 → `p2`/`p3` 재플래싱 후 정상 부팅 확인

### Phase 3 (향후 확장): Ubuntu 타겟
- `mmdebstrap` 또는 Ubuntu Base(24.04 LTS arm64) + RPi 공식 커널/부트로더 조합으로 최소 Ubuntu 루트파일시스템 자동 생성
- `common/apps`를 `.deb` 패키지로 패키징하여 설치, `genimage`로 동일한 `out/<board>/ubuntu/sdcard.img` 포맷 출력

### Phase 4 (향후 확장): Android 타겟
- `raspberry-vanilla` / LineageOS / 벤더 AOSP 매니페스트 연동 (`targets/android/local_manifests/`)
- `common/apps`는 Android NDK 또는 Soong(`Android.bp`)으로 네이티브 서비스 통합
- Android는 Linux `p1~p5` ext4 레이아웃과 분리된 **`android-ab-dynamic-v1`** 저장소 프로파일(`super`, `vbmeta`, `misc`/BCB, AVB 2.0) 사용

### Phase A: 공용플랫폼 전환 & ODROID (`C2 → XU4 → C1`) Buildroot · Yocto 빌드 계획

- **기반 정리 (✅ 완료)**: `Makefile` `BOARD ?= rpi3` 축 도입, `out/<board>/<os>/` 분리, `common/configs/{config.txt,cmdline.txt}` 보드 경로 이동, `meta-rpi-fw` → `meta-plat-common` + `meta-plat-bsp-rpi` 분리, `fw-hello` `"RPi 3"` 하드코딩 제거, Buildroot `odroid-c2`/`xu4`/`c1` 스캐폴드 추가

#### A-1. Buildroot (`2025.02.x`) 빌드 & 실기 Bring-up (`C2 → XU4 → C1`)
Yocto보다 빌드/반복 검증이 빠르므로 Buildroot로 먼저 커널·부트로더·UART·`fw-hello`를 검증합니다.

| 순서 | 보드 (SoC / Arch / RAM) | 커널 / Defconfig | 부트로더 & Raw Fusing | UART / 검증 포인트 |
| :---: | :--- | :--- | :--- | :--- |
| **1** | **ODROID-C2** (`S905` / `aarch64` / 2 GB) | mainline `defconfig` (`meson-gxbb-odroidc2.dtb`) | Amlogic `BL1/BL2/FIP` + `U-Boot` (`sd_fusing.sh`, `0..16M` 예약) | `ttyAML0` (115200), `make buildroot BOARD=odroid-c2`, `out/odroid-c2/buildroot/` |
| **2** | **ODROID-XU4** (`Exynos5422` / `armv7l` / 2 GB) | mainline `exynos_defconfig` (`exynos5422-odroidxu4.dtb`) | Samsung `BL1/BL2/TZSW` + `U-Boot` (`sd_fusing.sh`, `0..16M` 예약) | `ttySAC2` (115200), **32-bit 멀티 아키텍처** 검증, `make buildroot BOARD=odroid-xu4` |
| **3** | **ODROID-C1** (`S805` / `armv7l` / 1 GB) | mainline `multi_v7_defconfig` (`meson8b-odroidc1.dtb`) | Amlogic S805 `BL1` + `U-Boot` (`0..16M` 예약) | `ttyAML0` (115200), legacy 3.10 대신 mainline 헤드리스 검증 우선 |

- **보드별 공통 완료 기준**:
  1. Docker 기반 빌드 통과 (`out/<board>/buildroot/sdcard.img`, `Image`/`zImage`, `*.dtb`)
  2. `BL1/BL2/TZSW/FIP + U-Boot` raw fusing 스크립트(`targets/buildroot/external/board/<board>/sd_fusing.sh`) 및 `boot.scr` 작성
  3. 실기 부팅 후 UART 로그인, Ethernet DHCP/SSH, `fw-hello` 실행 및 메모리 인식 확인

#### A-2. Yocto (`scarthgap`) 확장 빌드 계획 (`C2 → XU4`, `C1` 제외)
공통 레이어(`meta-plat-common`, `LAYERDEPENDS = "core"`)는 수정 없이 재사용하고, 보드별 얇은 BSP 글루 레이어와 `kas` 설정만 추가합니다.

| 순서 | 보드 (`MACHINE`) | BSP 업스트림 레이어 (커밋 SHA 고정) | 추가할 내부 구성 | 산출물 / 검증 |
| :---: | :--- | :--- | :--- | :--- |
| **1** | **ODROID-C2** (`hardkernel-odroidc2`) | `meta-meson` `scarthgap` (`524ab040...` 고정, ✅ 완료) | `meta-plat-bsp-amlogic` + `kas/board/odroid-c2.yml` + `targets/yocto/build.sh` 분기 (✅ 완료) | `out/odroid-c2/yocto/sdcard.img` (247 MiB, `fitImage` 11 MiB), `fw-hello cortexa53` 확인 (실기 대기) |
| **2** | **ODROID-XU4** (`odroid-xu4`) | `meta-odroid` *(또는 `scarthgap` 호환 커밋 확인)* | `meta-plat-bsp-odroid` (또는 `meta-plat-bsp-exynos`) + `kas/board/odroid-xu4.yml` + `build.sh` 분기 | `out/odroid-xu4/yocto/sdcard.img` (`.wic`), `armhf` `systemd` + `fw-hello` + `ttySAC2` |
| **제외** | **ODROID-C1** (`S805`, 1 GB) | - | **Buildroot 전용 정책** (`scarthgap` 레이어/RAM 제약으로 제외) | Buildroot만 유지 |

- **주의사항**:
  - `meta-meson` / `meta-odroid`는 `meta-raspberrypi`보다 LTS(`scarthgap`) 추종이 느릴 수 있으므로 **착수 전 `scarthgap` 브랜치/호환 커밋 SHA를 먼저 확인하고 `kas`에 고정**합니다.
  - 호스트 RAM 13 GiB 기준 OOM 방지를 위해 기존 `BB_NUMBER_THREADS = "8"`, `PARALLEL_MAKE = "-j 8"` 및 공유 `cache/dl`, `cache/sstate`를 그대로 사용합니다.
  - Buildroot에서 먼저 `BL1/BL2/TZSW/FIP` + `boot.scr` 부팅이 검증된 보드부터 Yocto 이미지에 동일 부트 구성을 이식합니다.

#### A-3. 공용 `U-Boot + A/B + Recovery` 연동 및 이후 확장
- RPi 3(Phase 2.5)와 ODROID 3종 모두 **`U-Boot` 기반**이므로 `boot.scr` / `boot_a_left`·`boot_b_left` / `p4 (recovery)` RO Buildroot / `RAUC` 구조를 공유하고, `p1` 시작 오프셋은 `16 MiB` 이상으로 통일합니다.
- 이후 다중 SoC 확장: RPi 4/5(`U-Boot` vs `tryboot` 백엔드 검증) → NXP i.MX / Rockchip → Qualcomm(`UEFI/ABL`, `qdl`) 순으로 확장하며, 사용자 공간은 **`plat-bootctl` 공통 계약**만 참조합니다.

> [!WARNING]
> **RPi 3 하드웨어 메모리 제약 (1 GB RAM) 참고**
> Raspberry Pi 3는 RAM이 1 GB이므로 Buildroot, Yocto(CLI/경량 GUI), Ubuntu Server는 쾌적하게 동작하지만, 최신 Android(AOSP 13~15)는 1 GB 환경에서 메모리 제약이 큽니다. 추후 Android 확장 시 경량 구성(Android Go 설정 또는 RPi 3 지원 안정 버전)을 선택하거나 RPi 4/5로 보드 타겟을 병행 확장하는 방안을 권장합니다.

---

## 4. RPi 3 실기 테스트 체크리스트 (공통 검증 기준)

각 타겟 이미지를 SD 카드에 구운 뒤 아래 항목을 동일 기준으로 검증합니다:
1. **부팅 확인**: UART 시리얼 콘솔(115200bps)로 부트로더 → 커널 → 로그인 프롬프트 확인
2. **네트워크 확인**: Ethernet DHCP 및 Wi-Fi 연결, 호스트에서 SSH 접속 확인
3. **공통 앱 확인**: `fw-hello` 실행 및 타겟 메타데이터(OS 종류, 빌드 버전, 커널 버전) 출력 확인
4. **하드웨어 기본 점검**: CPU/메모리 인식, GPIO/I2C/SPI 디바이스 노드 활성화 확인
5. **A/B + Recovery 업데이트 확인 (Phase 2.5)**: 슬롯 A→B 업데이트, 실패 시 자동 롤백, `p4` recovery 진입/재플래싱, `p5 (/data)` 보존 확인

---

## 5. 단계별 역할 분담 (코드 준비 / 빌드 / 실행)

### 1) 코드 준비 단계
| 구분 | 할 일 |
| --- | --- |
| **👤 사용자가 할 일** | • 6절의 초기 설정 확정 (RPi 3B/3B+ 모델, 64-bit 여부, 헤드리스/GUI, Docker 사용 여부, QEMU 포함 여부)<br>• (선택) Wi-Fi 사용 시 SSID/비밀번호 제공 또는 설정 파일에 직접 입력<br>• (선택) SSH 접속에 사용할 공개키(`~/.ssh/id_ed25519.pub`) 지정<br>• 생성된 디렉토리 구조 및 설정 검토/피드백 |
| **🤖 Agent가 할 일** | • Git 저장소 초기화 및 디렉토리 구조, `.gitignore`, `Makefile`, `README.md` 생성<br>• 공통 샘플 앱(`common/apps/fw-hello`) 작성<br>• Docker 빌드 환경(`buildroot.Dockerfile`, `yocto.Dockerfile`) 및 유틸리티 스크립트(`flash.sh`, `serial.sh`, `check-host.sh`) 작성<br>• Buildroot(`BR2_EXTERNAL`, `rpi3_fw_defconfig`, `genimage.cfg`) 및 Yocto(`kas` YAML, `meta-plat-common`, `meta-plat-bsp-rpi`, 레시피) 설정 파일 작성 및 업스트림 소스 다운로드 |

### 2) 빌드 단계
| 구분 | 할 일 |
| --- | --- |
| **👤 사용자가 할 일** | • Docker 권한이 없는 경우 `docker` 그룹 추가 또는 `sudo` 인증<br>• 빌드 중 어댑터(AC) 연결 및 PC 전원 유지 *(자동 절전 모드는 이미 해제됨)*<br>• 빌드 중 추가 패키지나 커스텀 요구사항이 생기면 전달 |
| **🤖 Agent가 할 일** | • Docker 빌드 이미지 생성<br>• 호스트 메모리(13 GiB)에 맞춘 병렬도(`BB_NUMBER_THREADS = "8"`, `PARALLEL_MAKE = "-j 8"`) 및 공유 캐시(`cache/dl`, `cache/sstate`) 적용<br>• `make buildroot` / `make yocto` 빌드 실행 및 발생 에러 자동 분석·수정<br>• 최종 이미지(`out/rpi3/buildroot/sdcard.img`, `out/rpi3/yocto/sdcard.img`) 생성 및 파티션/무결성 확인 |

### 3) 실행 및 검증 단계
| 구분 | 할 일 |
| --- | --- |
| **👤 사용자가 할 일** | • **microSD 카드를 PC 리더기에 삽입**<br>• **플래싱 대상 디바이스(`/dev/sdX`) 최종 확인 및 승인** (데이터 삭제 방지)<br>• 필요 시 `sudo` 비밀번호 입력 후 플래싱 완료된 SD 카드 분리<br>• **RPi 3에 SD 카드 삽입 및 하드웨어 연결** (전원, USB-UART TX/RX/GND, Ethernet, 필요 시 HDMI)<br>• 부팅 로그·SSH 접속 확인 및 이상 증상/에러 로그 전달 |
| **🤖 Agent가 할 일** | • `lsblk`로 후보 디바이스 확인 및 체크섬/플래싱 명령 준비<br>• 실기 테스트 전 호스트에서 `qemu-system-aarch64` (`-M raspi3b`)로 사전 부팅 테스트 실행<br>• UART 시리얼 접속 명령 안내 (`scripts/serial.sh`)<br>• 전달받은 부팅/커널/네트워크 로그 분석 후 설정 수정 및 재빌드 |

> [!TIP]
> **안전 원칙**: Agent는 SD 카드에 직접 쓰기(`dd`, `bmaptool`)를 임의로 실행하지 않습니다. 반드시 사용자가 대상 디바이스(`/dev/sdX`)를 확인하고 승인한 뒤에만 플래싱을 진행합니다.

---

## 6. 확정된 코드 준비 및 빌드 요구사항

| 항목 | 확정 내용 | 비고 |
| --- | --- | --- |
| **보드 / 아키텍처** | **Raspberry Pi 3B / 3B+ 공용, 64-bit (`aarch64`)** | Buildroot: `raspberrypi3_64` 기반, Yocto: `raspberrypi3-64` |
| **1차 구성 범위** | **헤드리스 (CLI)** | 모니터/GUI 없이 UART 시리얼 + SSH 콘솔 중심 |
| **빌드 환경** | **Docker 컨테이너 기반 빌드** | 호스트 `docker` 그룹 권한 확인 완료 (`DOCKER_OK`) |
| **테스트 방식** | **실기 SD 카드 테스트 + QEMU (`raspi3b`) 사전 부팅 테스트** | `scripts/qemu.sh` 및 `make qemu-*` 타겟 제공 (Docker 또는 호스트 `qemu-system-aarch64` 활용) |
| **네트워크 초기 설정** | **유선 Ethernet (DHCP) 우선** | Wi-Fi 설정은 추후 추가 |
| **기본 파티션 / OTA 구조** | **`U-Boot + A/B + Recovery + Data` (`p1`~`p5`)** | `p4 (recovery)`: RO Buildroot 최소 OS (`dropbear` + `dhcpcd` + `dd` + `rauc`) |
| **전원 설정 (호스트)** | **어댑터(AC) 연결 시 자동 절전 해제 완료** | `sleep-inactive-ac-type = 'nothing'`, `sleep-inactive-ac-timeout = 0` |
| **병렬도 / 캐시 정책** | `BB_NUMBER_THREADS = "8"`, `PARALLEL_MAKE = "-j 8"` | 13 GiB RAM OOM 방지, `cache/dl` 및 `cache/sstate` 영구 마운트 |
| **SSH 인증** | 초기 비밀번호 로그인 (추후 공개키 등록 가능) | 현재 호스트에 `~/.ssh/*.pub` 없음 |
| **SD 카드 안전 원칙** | 자동 쓰기 금지, 사용자 `/dev/sdX` 최종 확인 후 플래싱 | `scripts/flash.sh`에서 확인 절차 포함 |

### 향후 확장 예정 타겟 (1차 범위 제외)
- **Phase 3**: Ubuntu (`mmdebstrap` / Ubuntu Base + RPi 커널)
- **Phase 4**: Android (AOSP / `raspberry-vanilla` 기반, RPi 3 1 GB RAM 제약 고려)

---

## 7. 후속 TODO (연계 채팅)

- [ ] **원격 디버깅 환경 구성 및 검증**: [원격디버깅](conversation://d9a661a4-3b9c-4281-aad9-4729d84beaa6) (`T14 → T440s → 보드 + 스마트 플러그` 원격 전원/UART/HIL 연동)
- [ ] **단일 CIP 커널(`linux-6.12-cip`) 및 Yocto 6.0 (`Wrynose`) 사전 검토**: [사전 검토: linux-6.12-cip & Yocto 6.0 (Wrynose)](conversation://b4abaa8d-bc12-478e-90ae-270f08138de9) (기준: [soc_platform_review.md](soc_platform_review.md) §7 | 사전 감사: [SW_플랫폼_통합.md](SW_플랫폼_통합.md) | 전환·테스트 전략: [migration_strategy.md](migration_strategy.md))
