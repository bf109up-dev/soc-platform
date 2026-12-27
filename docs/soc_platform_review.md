# SoC 공용플랫폼 아키텍처 검토 보고서

> 검토 기준: `/home/yang/work/agy/soc-platform` 코드베이스 및 설계 문서 ([implementation_plan.md](implementation_plan.md), [progress.md](progress.md), [remote_debug_environment.md](remote_debug_environment.md))  
> 확장 목표: **다중 SoC** (RPi 3/4/5, NXP i.MX, Rockchip, Qualcomm) × **다중 OS** (Buildroot, Yocto, Ubuntu, Android)

---

## 0. 핵심 결론 (Executive Summary)

현재 RPi 3 프로젝트는 `common/`과 `targets/` 분리, Docker 기반 빌드, `T14 → T440s → 보드 + 스마트 플러그` 원격 디버그 구성, 커널·DTB를 각 슬롯 루트파일시스템 내부에 묶는 방향 등 **프로토타입으로서 매우 건강한 출발점**을 갖추고 있습니다.

다만 **2개 이상의 SoC 벤더**와 **Ubuntu/Android**로 확장하려면 핵심 설계 패러다임을 다음 4가지로 전환해야 합니다.

1. **2분할(`common/` vs `targets/`) → 4계층 직교 분리**: `SoC` / `Board BSP` / `OS 타겟` / `Apps & Platform HAL`을 독립 축으로 분리하고, 조합은 **선언적 매트릭스(`matrix.yaml`)**로 제어합니다.
2. **부트로더 통일 → 부트·업데이트 계약(Contract) 통일**: 모든 SoC에 U-Boot(또는 RPi `tryboot`)를 강제하지 않고, 사용자 공간에는 **`plat-bootctl` 계약**과 **저장소 프로파일(`linux-ab-v1` vs `android-ab-dynamic-v1`)**만 노출합니다.
3. **1차원 빌드/산출물 → 2차원+ 매트릭스 및 규격 번들**: `out/<os>/`를 `out/<board>/<os>/<profile>/<build-id>/` + `manifest.json` 규격으로 통일하고, PR 단위에서는 **SDK 기반 앱 크로스빌드(Tier 1)**로 피드백 속도를 지킵니다.
4. **전면 추상화 유혹 경계**: `Rule of 3`(2개 이상 벤더에서 실제 분기가 확인된 영역만 추상화)를 지키고, **RPi 3 기반 구조 정리 → RPi 4/5 → i.MX/Rockchip → Qualcomm/Android** 순서로 점진 확장합니다.

---

## 1. 현재 워크스페이스 구조 진단

현재 저장소에서 다중 SoC/OS 확장 시 **가장 먼저 충돌할 결합 지점(Coupling)**을 실측 기준으로 정리했습니다.

| 영역 | 현재 상태 (확인 위치) | 다중 SoC / OS 확장 시 문제 |
| :--- | :--- | :--- |
| **`common/`에 보드 종속 자산 혼재** | [config.txt](../common/configs/config.txt#L1-L17) (`dtoverlay=disable-bt`, `core_freq=250`, `gpu_mem=64`), [cmdline.txt](../common/configs/cmdline.txt#L1) (`serial0`, `/dev/mmcblk0p2`) | RPi 3 전용 옵션과 고정 파티션 번호가 `common/`에 있어 i.MX/Rockchip/Qualcomm·A/B 구성에서 재사용 불가 |
| **Yocto 단일 레이어 결합** | [layer.conf](../targets/yocto/meta-rpi-fw/conf/layer.conf#L12) (`LAYERDEPENDS_rpi-fw = "core raspberrypi"`), [rpi-fw.conf](../targets/yocto/meta-rpi-fw/conf/distro/rpi-fw.conf#L4) | 공통 distro·이미지·앱 레시피가 `meta-raspberrypi`에 직접 의존하여 `meta-freescale`/`meta-rockchip`/`meta-qcom` 추가 불가 |
| **설정 드리프트 (Drift)** | [rpi3-64.yml](../targets/yocto/kas/rpi3-64.yml#L39) (`GPU_MEM = "16"`) vs [config.txt](../common/configs/config.txt#L17) (`gpu_mem=64`) | 동일 보드인데 OS 간 하드웨어 파라미터 단일 진실 공급원(SSoT)이 없어 값이 이미 어긋남 |
| **공통 앱 결합/레시피 방식** | [main.c](../common/apps/fw-hello/main.c#L52) (`RPi 3 Multi-Target FW`), [fw-hello.bb](../targets/yocto/meta-rpi-fw/recipes-apps/fw-hello/fw-hello.bb#L8-L12) (파일 개별 나열), [fw-hello.mk](../targets/buildroot/external/package/fw-hello/fw-hello.mk#L8-L9) (상대경로 `local`) | 앱 규모가 커지면 레시피 유지보수 불가; 보드/플랫폼 정보·Android 속성 추상화 부재 |
| **빌드·출력 1차원 구조** | [Makefile](../Makefile#L1-L58), [build.sh](../targets/buildroot/build.sh#L29-L30) (`rpi3_fw_defconfig`, `-j8`), `out/<os>/` | 2개 이상 보드 빌드 시 산출물 덮어쓰기 발생; `profile(dev/prod/recovery)` 축 부재 |
| **테스트·플래싱 스크립트** | [qemu.sh](../scripts/qemu.sh#L40-L50) (`raspi3b`, `ttyAMA1`, `0x3f201000`), [flash.sh](../scripts/flash.sh#L45-L51) (`dd`/`bmaptool` 전용) | `uuu`(i.MX), `rkdeveloptool`(Rockchip), `fastboot`/`qdl`(Qualcomm) 등 벤더 전송 계층 수용 불가 |
| **재현성 및 보안 위생** | [rpi3-64.yml](../targets/yocto/kas/rpi3-64.yml#L15-L33) (`branch: scarthgap`), [build.sh](../targets/buildroot/build.sh#L5-L11) (`2025.02.x`, `:latest`), [yocto.Dockerfile](../docker/yocto.Dockerfile#L36) (`kas` 버전 미고정), [rpi3_fw_defconfig](../targets/buildroot/external/configs/rpi3_fw_defconfig#L12) (`root/rpi`), [post-build.sh](../targets/buildroot/external/board/rpi3/post-build.sh#L20) (`PermitRootLogin yes`), [rpi3-64.yml](../targets/yocto/kas/rpi3-64.yml#L54) (`debug-tweaks`) | 클린 빌드 비재현성; 개발용 계정이 운영(`prod`) 이미지로 유입될 위험 |

---

## 2. 디렉토리 및 레이어 분리 전략

핵심 원칙은 **"OS 독립적인 것"과 "SoC/보드 독립적인 것"을 명확히 구분**하는 것입니다. 예를 들어 `DTS`는 OS에는 비교적 독립적이지만 **철저히 SoC/보드 종속적**이며, `distro` 정책은 보드 독립적이지만 **OS 종속적**입니다.

### 2-1. 권장 4계층 + 선언적 매트릭스 구조

```text
soc-platform/
├── manifests/                      # 단일 진실 공급원 (SSoT)
│   ├── matrix.yaml                 # 허용된 (board, os, profile) 조합 정의 (N×M 전체 빌드 금지)
│   ├── storage-profiles/           # linux-ab-v1.yaml, android-ab-dynamic-v1.yaml
│   └── versions.lock.yaml          # 커널/레이어/툴체인 SHA 고정 정보
│
├── soc/                            # [Layer 1] 실리콘 공통 (SoC 패밀리별)
│   ├── broadcom/
│   │   ├── bcm2710/                # soc.yaml, dtsi/, kernel-fragments/, firmware/
│   │   ├── bcm2711/                # RPi 4
│   │   └── bcm2712/                # RPi 5
│   ├── nxp/imx8mp/                 # imx-boot/HAB/TF-A/OP-TEE 메타, kernel fragment
│   ├── rockchip/rk3588/            # idbloader/GPT offset, RKNN runtime 메타
│   └── qualcomm/qcs6490/           # UEFI/ABL/EDL 메타, QNN/HTP 메타
│
├── boards/                         # [Layer 2] PCB/보드 BSP (SoC 참조 + 보드 델타)
│   ├── rpi3b-plus/
│   │   ├── board.yaml              # soc, arch, boot_backend, storage_profile, flasher, uart, qemu
│   │   ├── dts/                    # 보드 전용 DTS/Overlay (.dts/.dtso)
│   │   ├── boot/                   # config.txt 템플릿, u-boot env/boot.cmd (또는 autoboot.txt)
│   │   └── hil/                    # T440s Labgrid/전원/시리얼/플래시 설정
│   ├── rpi4b/
│   ├── imx8mp-evk/
│   ├── radxa-rock5b/
│   └── qcom-rb3gen2/
│
├── os/                             # [Layer 3] OS 빌드 시스템 (공통 코어 + 얇은 벤더 글루)
│   ├── buildroot/
│   │   ├── external/
│   │   │   ├── configs/fragments/  # base, soc_bcm2710, board_rpi3, ota_rauc, recovery (.fragment)
│   │   │   ├── board/common/       # 공통 post-build, recovery rootfs overlay
│   │   │   └── package/            # 앱/HAL 패키지 (버전/소스 경로 변수화)
│   │   └── build.sh                # --board --profile 인자 수용
│   ├── yocto/
│   │   ├── kas/
│   │   │   ├── base/scarthgap.yml
│   │   │   ├── soc/*.yml           # bcm2710.yml, imx8mp.yml, rk3588.yml, qcs6490.yml
│   │   │   ├── board/*.yml
│   │   │   └── features/           # dev.yml, prod.yml, ota-rauc.yml, ai-coral.yml
│   │   ├── meta-plat-common/       # distro, 공통 이미지, 앱/HAL 레시피 (벤더 BSP 의존성 0!)
│   │   ├── meta-plat-ota/          # RAUC/서명/bootctl 연동 레이어 (선택 포함)
│   │   └── meta-plat-bsp-*/        # rpi, imx, rockchip, qcom 얇은 글루 (BBFILES_DYNAMIC 활용)
│   ├── ubuntu/                     # mmdebstrap 프로파일 + 보드 커널/.deb + genimage/EFI
│   └── android/                    # local_manifests/{soc,board}/, device/plat/, vendor/plat/
│
├── common/                         # [Layer 4] OS·SoC 독립 앱 및 플랫폼 추상화 계층
│   ├── platform-api/               # libplatinfo, plat-bootctl 인터페이스 규격 + 백엔드 어댑터
│   │   ├── include/                # 안정적인 C/CLI API 헤더
│   │   └── backends/               # linux-sysfs, rpi-vc, uboot, rpi-tryboot, uefi, android-aidl
│   ├── apps/                       # 순수 비즈니스 앱/데몬 (CMake/Meson + 선택 Android.bp)
│   │   ├── fw-hello/               # libplatinfo 기반으로 전환 ("RPi 3" 하드코딩 제거)
│   │   └── coral-cam/              # 추론 가속기는 plugin(edgetpu/rknn/npu/qnn)으로 분리
│   └── schemas/                    # board.yaml, manifest.json, flash-plan.json JSON Schema
│
├── docker/                         # 용도별 버전 고정 컨테이너 (core-sdk / buildroot / yocto / ubuntu / android)
├── tools/                          # 통합 CLI (fwctl: build/test/qemu/flash/hil/release)
├── tests/                          # Tier 0~4 테스트 (unit, image-check, qemu, hil)
├── cache/                          # (.gitignore) dl/{yocto,buildroot}, sstate, ccache, android
└── out/                            # (.gitignore) <board>/<os>/<profile>/<build-id>/
```

### 2-2. 계층 간 의존성 규칙

```mermaid
flowchart TB
    Manifest["manifests/ (matrix.yaml, versions.lock)"]
    Apps["common/apps/ (비즈니스 앱)"]
    API["common/platform-api/ (HAL / plat-bootctl 규격)"]
    OSCommon["os/*/common (distro, 이미지, 패키징)"]
    OSGlue["os/*/bsp-* (얇은 벤더 글루)"]
    Board["boards/<board>/ (DTS, pinmux, boot config, HIL)"]
    SoC["soc/<vendor>/<soc>/ (실리콘/커널/펌웨어 메타)"]

    Apps --> API
    OSCommon --> Apps
    OSCommon --> API
    OSGlue --> OSCommon
    OSGlue --> Board
    Board --> SoC
    Manifest -.->|"허용 조합/파라미터 주입"| OSCommon
    Manifest -.-> OSGlue
    Manifest -.-> Board
```

> [!IMPORTANT]
> **절대 금지해야 할 역방향 의존성**
> - `meta-plat-common` 또는 `common/apps/`가 `meta-raspberrypi`, `meta-freescale`, `vcgencmd`, `/dev/ttyAMA0`, `mmblk0p2`를 직접 참조하지 않도록 **CI 정적 검사(Tier 0)**로 차단합니다.
> - `common/dts/`처럼 "모든 SoC 공용 DTS" 폴더는 두지 않습니다. DTS는 `soc/<vendor>/<soc>/dtsi/`와 `boards/<board>/dts/`에만 배치합니다.

### 2-3. 저장소 운영 전략 (Monorepo vs Polyrepo)

- **초기~중기 (현재~2~3개 벤더)**: 위 플랫폼 글루 전체를 **Monorepo**로 유지합니다. 다만 `upstream/buildroot`, `targets/yocto/repos/*`, AOSP 같은 대용량 외부 소스는 절대 커밋하지 않고 `kas` SHA lockfile / `repo` manifest로 관리합니다.
- **분리 시점**: 앱 배포 주기와 OS/BSP 릴리즈 주기가 어긋나거나 복수 팀이 협업하기 시작하면 `common/apps/*`만 별도 저장소로 분리하고 버전 태그(또는 Yocto `SRCREV` / Buildroot tarball)로 참조합니다.

---

## 3. 부트로더 및 A/B + Recovery 추상화 전략

다중 SoC 환경에서 **가장 흔한 실패 원인은 "모든 보드를 U-Boot로 통일하려 하거나, RPi 방식을 타 SoC에 이식하려는 시도"**입니다. Qualcomm UEFI/ABL 보안 체인이나 RPi 5 EEPROM, Android Dynamic Partitions와 충돌하기 때문입니다.

### 3-1. 올바른 추상화: "바이너리 통일"이 아니라 "부트 제어 계약 통일"

부트로더 자체는 SoC 벤더 친화적인 방식을 허용하고, **사용자 공간 / OTA / CI 테스트는 오직 `plat-bootctl` 계약만 바라보게** 분리합니다.

| 계약 명령 / API | 의미 | 백엔드 구현 예시 |
| :--- | :--- | :--- |
| `slot-current` | 현재 부팅된 슬롯 (`A` / `B` / `recovery`) | kernel cmdline(`plat.slot=`), `bootctrl`, GPT/EFI var |
| `slot-status <A\|B>` | 상태(`good`/`bad`/`pending`), `tries_left`, 버전 | U-Boot `env`, RPi `autoboot.txt`, EFI vars, GPT flags |
| `slot-set-active <A\|B>` | 비활성 슬롯을 다음 부팅 대상으로 지정 (`tries=3`) | `fw_setenv`, `tryboot` flag/메모리, `bootctl`, `efibootmgr` |
| `slot-mark-good` | 헬스체크 통과 확정(롤백 카운터 해제) | U-Boot `bootcount=0`, `autoboot.txt` 확정, `markBootSuccessful` |
| `boot-recovery` | 다음 재부팅 1회 `recovery` 진입 | `boot_target=recovery`, `autoboot` recovery 파티션, BCB `boot-recovery` |
| `platform-info` | `soc`, `board`, `hw_rev`, `bl_ver`, `secure_boot` | Device Tree `/chosen`, `/proc/device-tree`, Android props |

```mermaid
flowchart LR
    OTA["OTA / Health Daemon / CI Test"]
    CLI["plat-bootctl (공통 계약)"]
    U["U-Boot Backend (env/bootcount/RAUC)"]
    T["RPi tryboot Backend (autoboot.txt/reboot arg)"]
    E["UEFI Backend (systemd-boot/GRUB/efibootmgr)"]
    A["Android IBootControl (ABL/GPT flags/BCB)"]

    OTA --> CLI
    CLI --> U & T & E & A
```

### 3-2. SoC / OS별 부트체인 및 파티션 비교

| 플랫폼 | 권장 부트체인 | 파티션/저장소 특성 | `A/B` 롤백 메커니즘 | 권장 `Recovery` |
| :--- | :--- | :--- | :--- | :--- |
| **RPi 3 (`BCM2710`)** | `bootcode.bin → start.elf → U-Boot` | MBR/GPT, **`p1` FAT32 고정**, `p2..p5` (SD) | U-Boot `bootcount` + **중복 `uboot.env`(CRC32)** | `p4` Buildroot RO 최소 OS (+ 물리 SD 교체) |
| **RPi 4/5 (`BCM2711/2712`)** | **선택 A**: 네이티브 `tryboot` / **선택 B**: `U-Boot` | SPI EEPROM 존재, SD/USB/NVMe, GPT 가능 | `tryboot`: `[tryboot]` + `reboot "0 tryboot"` / `U-Boot`: 위와 동일 | `p4` Buildroot RO 최소 OS + `rpiboot` |
| **NXP i.MX (`8M/93/95`)** | `BootROM → imx-boot (SPL+TF-A+OP-TEE+U-Boot) → FIT` | eMMC **raw offset(`32K`/`33K`)** 또는 `boot0`/`boot1` 하드웨어 파티션, HAB/AHAB 서명 | U-Boot `bootcount` (SNVS 레지스터 또는 중복 env) | `p4` Buildroot RO + **`uuu` (SDP)** |
| **Rockchip (`RK3568/3588`)** | `BootROM → idbloader.img → u-boot.itb (TF-A/OP-TEE) → FIT` | **GPT 필수**, raw offset(`32K` / `8M`) | U-Boot `bootcount` + FIT 검증 | `p4` Buildroot RO + **`rkdeveloptool` (MaskROM)** |
| **Qualcomm (`QCS6490` 등)** | `PBL → XBL → TZ/HYP/AOP → ABL/UEFI (EDK2)` | GPT 다수 펌웨어 파티션(`xbl`/`tz`/`abl`/`persist`…), **A/B 슬롯 속성 비트** | Linux: UEFI `systemd-boot`/GRUB + RAUC `efi` / Android: ABL + GPT flags | Linux: `p4` RO / Android: `recovery`/`fastbootd` + **`qdl` (EDL 9008)** |
| **Android (전 보드 공통)** | 각 벤더 부트로더 + **AVB 2.0** | `boot`/`vendor_boot`/`dtbo`/`vbmeta`/`super`(dynamic)/`misc`/`userdata` | `update_engine` + `IBootControl` + `misc`(BCB) | `fastbootd` / `recovery` ramdisk |

### 3-3. RPi 3/4/5 핵심 쟁점: `U-Boot` vs `tryboot`

현재 검토 중인 두 방식의 트레이드오프입니다.

| 비교 항목 | `U-Boot` (공통 부트로더화) | RPi 네이티브 `tryboot` |
| :--- | :--- | :--- |
| **RPi 3 지원 안정성** | **높음** (`bootcode.bin` → `u-boot.bin` 검증된 경로) | **제한적** (SPI EEPROM 없음; `bootcode.bin`/`start.elf` 버전 의존 및 리부트 파라미터 제약 주의) |
| **RPi 4/5 적합성** | 양호 (단, NVMe/USB/EEPROM 신기능 추적 부담) | **매우 높음** (전원 차단 중 FAT32 쓰기 없이 메모리 플래그 전환 가능) |
| **타 SoC(i.MX/Rockchip) 일관성** | **높음** (`FIT Image`, `bootcount`, RAUC `uboot` 동일 로직) | 낮음 (RPi 전용 로직 별도 유지 필요) |
| **부팅 속도/복잡도** | 부트 스테이지 1개 추가, `uboot.env` 관리 필요 | 단순·빠름 (벤더 펌웨어 직행) |
| **RAUC 연동** | 내장 `bootloader=uboot` 그대로 사용 | `bootloader=custom` 핸들러 작성 필요 |

**권장 판단**:
- **RPi 3**는 **`U-Boot`**로 확정하는 편이 안정성과 멀티 SoC 재사용성 면에서 유리합니다.
- **RPi 4/5**는 **제품 우선순위가 "단순/무결성 극대화"**라면 `tryboot`(+ `plat-bootctl` custom handler), **"i.MX/Rockchip과 FIT·Secure Boot 파이프라인 단일화"**라면 `U-Boot`를 선택하세요.

### 3-4. 저장소 프로파일 & 크로스-OS 슬롯 전환 주의점

- **Linux A/B 프로파일(`linux-ab-v1`)**: [implementation_plan.md](implementation_plan.md)의 방향(커널·DTB·모듈·rootfs를 각 슬롯 `/boot/`에 원자적으로 포함)은 **아주 훌륭하며 반드시 유지**해야 합니다.
- **Android 프로파일(`android-ab-dynamic-v1`)**: Linux의 `p1..p5` ext4 레이아웃에 Android를 억지로 우겨넣지 마세요. **`storage_profile` 자체를 별도로 분리**합니다.
- **크로스-OS 전환(`Buildroot ↔ Yocto ↔ Ubuntu`) 시 숨은 지뢰**:
  1. **`p5 (/data)` 호환성**: 스키마 마이그레이션은 하위 호환(롤백 시 구버전이 읽을 수 있음)되게 설계하고, UID/GID 번호·`SELinux`/`AppArmor` xattr 차이를 통일해야 합니다.
  2. **부트로더 호환 버전**: 모든 OTA 번들에 `compatible`(보드 식별자) 및 `min_bl_ver`(최소 부트로더 버전)을 명시해, 구버전 `p1`/`boot0`/`xbl`에서 새 OS가 부팅 불가해지는 사고를 막습니다.
  3. **`p1` 고정 정책의 한계**: 프로토타입에서는 `p1` 고정이 안전하지만, 양산에서는 보안 패치를 위해 **부트로더 이중 뱅크**(eMMC `boot0`/`boot1` atomic swap, Qualcomm `xbl_a`/`xbl_b`) 업데이트 경로를 별도 절로 설계해야 합니다.
- **OTA 엔진**: Linux 계열은 **`RAUC`**를 기본으로 삼아 `Buildroot`/`Yocto`/`Ubuntu`에서 `.raucb` 번들 규격을 통일하고, Android는 네이티브 **`update_engine` + AVB2**를 사용합니다. 단, CI·배포 서버가 보는 **상위 릴리즈 메타데이터(`manifest.json`)는 동일 규격**으로 묶습니다.

---

## 4. 공통 빌드 / 테스트 / CI 파이프라인 및 산출물 규격

### 4-1. 통합 빌드 CLI 및 Docker 전략

- **단일 진입점**: `Makefile`은 편의 래퍼로 두고, 실제 오케스트레이션은 선언적 매니페스트를 읽는 CLI(예: `tools/fwctl`)로 승격합니다.
  - 예: `fwctl build --board rpi3b-plus --os yocto --profile prod`
  - 예: `fwctl flash --artifact out/rpi3b-plus/yocto/prod/20261226-01 --device /dev/sdX`
- **컨테이너 분리 및 버전 고정**:
  - `:latest` 태그 제거 → `sha256` 또는 날짜/버전 태그(`plat-yocto:scarthgap-2026.12`) 사용, `kas==<ver>` 등 패키지 버전 명시.
  - **경량 `core-sdk` 컨테이너**(`common/apps`·`platform-api` 빌드 및 정적 분석용, 수 초 내 기동)와 **OS별 무거운 컨테이너**(`buildroot`, `yocto`, `ubuntu`, `android`)를 분리합니다.
- **캐시 네임스페이스 분리**: `cache/dl/yocto`, `cache/dl/buildroot`, `cache/sstate`로 분리하고, 팀/CI 확장 시 Yocto `SSTATE_MIRRORS`를 HTTP/S3/NAS(`DS220+` 등) 기반 **읽기 전용 공유 미러**로 전환합니다.
- **재현성 필수 항목**: `kas` 커밋 SHA lockfile, Buildroot 커밋 SHA + 영구 패치 큐(`dropbear 2026.95` 임시 패치 영구화), `SOURCE_DATE_EPOCH`, `SBOM(SPDX/CycloneDX)`.

### 4-2. 표준 산출물 디렉토리 및 `manifest.json` 규격

`out/<os>/`를 **`out/<board>/<os>/<profile>/<build-id>/`** 구조로 변경합니다 (`latest` 심볼릭 링크는 개발 편의용).

```text
out/rpi3b-plus/yocto/prod/20261226-r142/
├── manifest.json           # 기계 가독 메타데이터 (SSoT)
├── checksums.sha256        # 전 파일 SHA-256
├── checksums.sha256.sig    # 서명 (dev vs prod 키 분리)
├── images/
│   ├── sdcard.img.zst      # 초기 1회 플래싱용 전체 이미지
│   └── sdcard.img.bmap     # 고속 안전 플래싱용 bmap
├── ota/
│   └── fw-rpi3b-plus-yocto-1.2.0.raucb   # 서명된 A/B 번들 (Android는 update.zip)
├── boot/
│   ├── Image / fitImage
│   └── *.dtb, overlays/    # QEMU·TFTP 개발용
├── flash/
│   └── flash-plan.json     # 전송 수단(bmap/uuu/rkdeveloptool/fastboot/qdl) 및 오프셋 명세
└── debug/
    ├── kernel.config
    ├── packages.manifest
    ├── sbom.spdx.json      # 라이선스/CVE 감사 입력
    └── vmlinux.zst         # 크래시 심볼 디버깅용
```

`manifest.json` 핵심 필드:
- `schema_version`, `board`, `soc`, `arch`, `os`, `os_version`, `profile` (`dev`/`prod`/`recovery`)
- `kernel_version`, `bootloader_backend`, `bootloader_version`, `storage_profile`
- `compatible_hw_revs[]`, `min_bl_ver`, `anti_rollback_epoch`
- `git_sha`, `lockfile_sha256`, `signing_tier` (`dev-untrusted` / `prod-hsm`), `artifacts[]`

### 4-3. 계층형 테스트 및 CI 파이프라인 (Tier 0 ~ Tier 4)

모든 PR마다 전체 Yocto/Android 이미지를 빌드하면 CI가 마비됩니다([progress.md](progress.md) 기준 Yocto 전체 빌드 약 1시간 14분). **계층형 게이트**로 설계해야 합니다.

```mermaid
flowchart LR
    T0["Tier 0: Static & Unit (PR, <3m)"]
    T1["Tier 1: App Cross-SDK (PR, <5m)"]
    T2["Tier 2: OS Image & Policy Check (Nightly/BSP PR)"]
    T3["Tier 3: Virtual Boot (QEMU/virt/Cuttlefish)"]
    T4["Tier 4: Physical HIL (T440s Labgrid)"]
    Rel["Release Registry (manifest+SBOM+sig)"]

    T0 --> T1 --> T2 --> T3 --> T4 --> Rel
```

| Tier | 실행 시점 | 핵심 검증 내용 |
| :--- | :--- | :--- |
| **Tier 0** | 매 PR (<3분) | `shellcheck`, YAML/JSON schema(`board.yaml`/`manifest.json`), `dtc`/DT-schema, 레이어 역참조 금지 검사, `common/` 호스트 단위 테스트(mock 백엔드) |
| **Tier 1** | 매 PR (<5분) | OS 전체 재빌드 없이 Export된 **Yocto SDK / Buildroot SDK / Ubuntu sysroot / Android NDK**로 `common/apps`·`platform-api`만 크로스 컴파일 |
| **Tier 2** | BSP PR / 야간 | `matrix.yaml` 대상 이미지 빌드 + **정적 정책 검사** (파티션 여유공간, `fw-hello` 포함, `prod` 프로파일에 `debug-tweaks`/`root` 무비밀번호/`PermitRootLogin yes` 부재, 서명 키 등급, SBOM/CVE) |
| **Tier 3** | OS 빌드 직후 | `boards/<board>/board.yaml`의 `qemu` 프로파일로 부팅 자동화(`raspi3b`, QEMU 모델이 없는 RK3588/QCS6490은 **`virt` 머신으로 커널/rootfs/RAUC 로직 검증**, Android는 Cuttlefish). 부정 서명 번들 거부 테스트 포함 |
| **Tier 4** | 야간 / RC | 기존 `T440s` 게이트웨이 + 스마트 플러그를 **`labgrid`/`tbot` HIL 러너**로 정규화: 전원 제어, UART 부팅 센티널, `flash-plan.json` 기반 자동 플래싱, `A→B` 업데이트 → 의도적 실패 → 자동 롤백 → `recovery` 진입/재플래싱 → `/data` 보존 → 저전압/스로틀링 검증 |

---

## 5. 단계별 도입 로드맵 및 리스크 / 트레이드오프

### 5-1. 권장 단계별 도입 순서

| 단계 | 범위 | 완료 기준 (Exit Criteria) |
| :--- | :--- | :--- |
| **Phase A** *(현재 RPi 3 기반 정리)* | Tech Debt 해소 + 구조 리팩터링 + `U-Boot` A/B/Recovery + `plat-bootctl` | `dropbear` 패치 영구화, `kas` SHA 고정, `GPU_MEM` 드리프트 제거, `meta-plat-common` / `meta-plat-bsp-rpi` 분리, `out/<board>/<os>/<profile>/` + `manifest.json` 생성, RPi 3 실기 `A→B`/롤백/Recovery 통과 |
| **Phase B** *(동일 벤더 2번째 보드)* | RPi 4 또는 RPi 5 추가 (+ `tryboot` vs `U-Boot` 백엔드 검증) | **`common/apps`·`meta-plat-common` 수정 0줄**로 `soc/`+`boards/`+얇은 글루만 추가해 부팅·OTA 통과 |
| **Phase C** *(타 벤더 Linux SoC + Ubuntu)* | i.MX 또는 Rockchip 1종 + Ubuntu 타겟 도입 | Raw offset/GPT/`uuu` 또는 `rkdeveloptool`, 하드웨어 `bootcount`, `vcgencmd` 없는 `libplatinfo`, `.deb` 패키징 및 `Buildroot↔Yocto↔Ubuntu` `/data` 보존 검증 |
| **Phase D** *(고이질성 타겟)* | Qualcomm (`UEFI/ABL`) + Android (`android-ab-dynamic-v1`) | 전용 고사양 CI 러너 확보 후 진행; `storage_profile` 분리, `AVB2`/`IBootControl`, `qdl` 플래싱 통합 |

> [!TIP]
> **Phase A에서 Android까지 미리 설계하지 마세요.** 지금은 `storage_profile` 필드와 `plat-bootctl` 인터페이스만 열어두고, 실제 `android-ab-dynamic-v1`과 `Cuttlefish` 구축은 Phase D로 미루는 것이 오버엔지니어링을 피하는 가장 확실한 방법입니다.

### 5-2. 주의해야 할 리스크 및 트레이드오프

| 리스크 | 발생 메커니즘 | 완화 방안 / 트레이드오프 |
| :--- | :--- | :--- |
| **1. 과잉 추상화 (LCD 함정)** | 모든 pinmux/NPU/ISP/파티션을 하나의 YAML로 표현하려다 자체 메타 빌드 시스템을 유지보수하게 됨 | `Rule of 3`: 벤더 2곳 이상에서 검증된 공통점만 추상화하고, 벤더 고유 기능은 네이티브(`kas`, `BR2_EXTERNAL`, `Soong`)에 둠 |
| **2. 조합 폭발 (`SoC × Board × OS × Profile`)** | 4×2×4×2 = 64개 이미지 빌드; 빌드/검증 시간 폭증 | `matrix.yaml`로 실제 필요 조합만 허용 + Tier 1(SDK) 분리 + 공유 `sstate` 미러 |
| **3. 호스트/CI 자원 절벽** | 현재 호스트(`13 GiB RAM`, 1.2 TB NVMe)는 Yocto/Buildroot 1개씩엔 충분하나 **AOSP(32~64+ GiB RAM, 400+ GiB/타겟)에서는 OOM 발생** | Phase D 이전 별도 빌드 서버/클라우드 러너 확보 필수 |
| **4. 커널 버전 및 BSP 파편화** | 이미 Buildroot(`6.6.28`) vs Yocto(`6.6.63`) 차이 존재; 향후 i.MX/Rockchip/QCOM은 벤더 LTS(5.15/6.1/6.6) 및 Out-of-tree NPU/ISP 드라이버 사용 | `common/apps`는 표준 Linux ABI(`V4L2`, `DRM/KMS`, `libgpiod v2`, `hwmon`)에만 의존하고 가속기는 런타임 플러그인으로 분리 |
| **5. 필드 브릭(Brick) 및 안티롤백 영구 잠금** | FAT32(`p1`)·raw offset 업데이트 중 전원 차단, 또는 i.MX/Qualcomm eFuse **안티롤백/Secure Boot 오설정(비가역!)** | `dev` 보드에서 eFuse 융단 금지; 부트로더 이중 뱅크/체크섬 검증; 테스트 키와 양산 HSM 키 완전 분리 |
| **6. 개발 편의성 → 양산 보안 유출** | 현재 저장소의 `root/rpi`, 무비밀번호 root, `PermitRootLogin yes`, `debug-tweaks`가 `prod` 빌드에 잔류 | `profile=dev` / `prod` 강제 분리 + Tier 2 자동 차단 검사 + `LICENSE_FLAGS_ACCEPTED` 및 GPLv2/v3·벤더 블롭 라이선스 감사 |
| **7. 다중 OS 유지보수 ROI 저하** | 모든 SoC에서 4개 OS를 동등 지원하면 테스트·보안 패치 비용이 4배로 증가 | OS별 **역할 정의** (예: Buildroot=Recovery·초고속 Bring-up, Yocto=양산 임베디드 Linux, Ubuntu=AI/ROS 프로토타이핑, Android=디스플레이/HMI SKU)로 매트릭스 슬림화 |
| **8. RPi 3 제약의 플랫폼 전파** | 1 GB RAM, USB 2.0/Ethernet 공유, SPI EEPROM 부재, `gpu_mem=64` 등이 기본값으로 굳어짐 | RPi 3는 `boards/rpi3b-plus/`에 격리하고, 공용 기준 레퍼런스는 RPi 4/i.MX8MP 이상(2~4 GB+ RAM, GPT, eMMC/NVMe) 기준으로 검증 |

---

## 6. 의사결정이 필요한 핵심 질문

구조 리팩터링(Phase A) 착수 전에 아래 4가지가 확정되면 디렉토리 템플릿과 `matrix.yaml` 초안을 바로 고정할 수 있습니다.

1. **RPi 4/5 부트로더 전략**: RPi 3/4/5 + i.MX + Rockchip을 **`U-Boot`로 단일화**(FIT/RAUC 일관성 우선)할지, RPi 4/5에 한해 **`tryboot` + `plat-bootctl` custom backend**(전원 안전성·단순성 우선)를 쓸지?
2. **실제 운영할 `SoC × OS` 매트릭스**: 4개 OS(Buildroot, Yocto, Ubuntu, Android)의 역할을 어떻게 구분할지? (예: Buildroot는 전 보드 Recovery + RPi Bring-up 전용, Android는 2 GB+ SoC 한정 등)
3. **목표 성격 (보안 강도)**: **외부 상용 양산**(HAB/AHAB/AVB2, HSM 서명, 안티롤백, SBOM/라이선스 컴플라이언스 필수)인지, **내부 R&D/Edge-AI 공용 플랫폼**(서명된 RAUC + 빠른 HIL 반복 검증 중심)인지?
4. **빌드/CI 인프라 계획**: 당분간 현재 `T14 + T440s (+ DS220+)` 구성을 확장할지, 아니면 Phase C/D용 전용 빌드 서버(32~64+ GiB RAM, 공유 `sstate`)를 별도 도입할지?

---

## 7. 단일 CIP 커널(`6.12-cip`) 및 Yocto 6.0 (`Wrynose`) 전환 검토

> 추가 검토일: 2026-12-27  
> 상세 사전 감사: [SW_플랫폼_통합.md](SW_플랫폼_통합.md) | 전환·자동화 테스트 전략: [migration_strategy.md](migration_strategy.md)  
> 대상 보드: `RPi 3B/3B+`, `RPi 4B`(진행 중), `ODROID-C2`, `ODROID-XU4`, `ODROID-C1`

### 7-1. 기준 버전 및 구조적 충돌 지점

| 축 | 선정 기준 | 핵심 특징 |
| :--- | :--- | :--- |
| **단일 CIP 커널** | **`linux-6.12-cip`** (SLTS) | 2025-05 ~ **2035-06** 장기 지원, `PREEMPT_RT` 메인라인 병합. 현재 ODROID Buildroot 3종이 이미 `6.12.123`이라 전환 비용이 가장 낮음 *(대안 `6.1-cip`는 ODROID 6.12에서 다운그레이드라 비권장)* |
| **Yocto 6.0** | **`Wrynose` LTS** (2026-05 ~ **2030-04**) | 기본 커널 **`6.18 LTS`**, **GCC 15.2**, **glibc 2.43**, `systemd` 기본화, SPDX 3.0 SBOM / CVE 도구 강화 |

> [!IMPORTANT]
> **핵심 충돌**: Wrynose 기본 커널은 `6.18`이므로, 단일 **`linux-6.12-cip`**를 적용하려면 각 BSP 기본 커널 대신 **커스텀 커널 레시피(`linux-cip_6.12.bb`) + `PREFERRED_PROVIDER_virtual/kernel`**로 오버라이드해야 합니다.

### 7-2. SoC별 특이사항 및 문제점

| SoC (보드) | 현재 커널 (BR / Yocto) | `linux-6.12-cip` 단일화 시 이슈 | `Yocto 6.0 (Wrynose)` 전환 시 이슈 |
| :--- | :--- | :--- | :--- |
| **BCM2710** (`RPi 3B/3B+`) | `6.6.28-v8` / `6.6.63-v8` (`raspberrypi/linux`) | **다운스트림 드라이버/DTB 갭 (가장 큼)**<br>• 메인라인 `6.12-cip` 전환 시 Wi-Fi/BT, 일부 카메라/오버레이(`dtoverlay=disable-bt`), `rpi-firmware` 연동 재검증 필요<br>• `dt-bindings`/오버레이 이름이 `raspberrypi/linux`와 다를 수 있음 | • `meta-raspberrypi`의 `wrynose` 대응은 빠른 편<br>• `linux-raspberrypi` ↔ `linux-cip` 간 `KERNEL_IMAGETYPE`/`DTB`/`config.txt` 경로 매칭 필요<br>• **1 GB RAM**: `systemd`+최신 유저스페이스 메모리 여유 재측정 필요 |
| **BCM2711** (`RPi 4B`, 진행 중) | 진행 중 (`raspberrypi4-64`) | • **RPi 3보다 하드웨어 민감**: `PCIe`/`VL805 USB3`, `Gigabit PHY(bcmgenet)`, `V3D/VC4`, `HDMI/4K`, `EEPROM` 연동에서 메인라인 `6.12-cip` 성숙도·전력관리 검증 필수<br>• 헤드리스(`UART`/`ETH`/`USB`)는 비교적 무난 | • `meta-raspberrypi` `wrynose` 지원 양호<br>• `linux-cip_6.12` 사용 시 `RPi 3`/`4` 공통 `arm64` defconfig/fragment로 통합 유리 |
| **Amlogic S905** (`ODROID-C2`) | `6.12.123` / `6.6.162+git` | **전환 난이도 가장 낮음**<br>• Buildroot가 이미 `6.12.123` 빌드 완료<br>• Yocto `meta-meson` `6.6.162`를 `6.12-cip`로 올리면 BR/Yocto가 동일 메이저로 통일됨 | • `superna9999/meta-meson`의 `wrynose` 브랜치·`LAYERSERIES_COMPAT` 확인 필요 (지연 시 `meta-plat-bsp-amlogic` 직접 관리/호환 패치)<br>• `fitImage` + `U-Boot` 구문 호환 확인 |
| **Exynos5422** (`ODROID-XU4`) | `6.12.123` / 미정 | • Buildroot는 이미 `6.12.123` 빌드 완료<br>• `32-bit armhf` + `big.LITTLE` + `USB3`/`eMMC`/열관리(`TMU`) 실기 검증 필수<br>• 구형 고정 `BL1/BL2/TZSW`와 최신 커널 호환성 주의 | • **레이어 리스크 가장 높음**: `akuster/meta-odroid`는 2025-08 아카이브(`scarthgap`/`wrynose` 없음)<br>• 자체 최소 `meta-plat-bsp-odroid` 신규 작성 필수 |
| **Amlogic S805** (`ODROID-C1`) | `6.12.123` / 제외 권장 | • Buildroot는 `6.12.123` mainline `meson8b` 빌드 완료<br>• 구형 `S805` `BL1 + U-Boot`가 `zImage`(12M) 크기·FDT 로드 주소·부트 인자를 처리하는지 실기 확인 필요<br>• 현재 `armel`(`gnueabi`) → `armhf` 정합성 점검 필요 | • `wrynose` 공식 BSP 부재 + `1 GB RAM`<br>• **Yocto 제외(Buildroot 전용)** 유지 권장 |

### 7-3. 플랫폼 공통 리스크 (5가지)

1. **GCC 15.2 (`gnu23` 기본) 컴파일 에러 가능성**: `linux-6.12-cip` 자체 또는 구형 `U-Boot`/외부 패키지에서 `-std=gnu11` 보정이나 패치가 필요할 수 있음.
2. **Buildroot ↔ Yocto 커널 소스 드리프트**: `meta-plat-common/recipes-kernel/linux/linux-cip_6.12.bb`에 공통 커널 + 보드별 `.cfg` fragment로 묶어야 양쪽 OS가 동일 소스를 사용 가능.
3. **`sstate` 캐시 전체 무효화 및 호스트 자원**: `scarthgap` → `wrynose`는 `GCC 13.5 → 15.2`, `glibc → 2.43` 교체로 기존 `cache/sstate` 재사용 불가. `cache/sstate-scarthgap` / `cache/sstate-wrynose` 분리 필수 (`13 GiB RAM` 환경).
4. **`RAUC` / `meta-plat-ota` 호환성**: `meta-rauc` `wrynose` 브랜치 SHA 재고정, `common/ota/rauc-kernel.fragment`의 `6.12-cip` 옵션 정합성, `systemd` 기본화 및 `SPDX 3.0` 변경점 파싱 검증(`bitbake -p`) 필요.
5. **실기 미검증 리스크 누적**: `ODROID-C2/XU4/C1`은 실기 대기 상태이므로, 기준선 확인 전 `6.12-cip` + `Yocto 6.0`을 동시에 올리면 문제 원인 분리(부트로더 vs 커널 vs Yocto 6.0)가 어려워짐.

### 7-4. 권장 전환 순서

1. **실기 기준선 확보**: `ODROID-C2`(기존 빌드) 및 `RPi 3 Phase 2.5` A/B 부팅 확인
2. **Yocto 6.0 (`wrynose`) 선행 검증 (`RPi 3/4`)**: `scarthgap` 유지 상태에서 `kas/base/wrynose.yml` + `cache/sstate-wrynose`로 병행 테스트 (GCC 15.2 / `meta-plat-common` / `meta-plat-ota` 선조치)
3. **`linux-6.12-cip` 단일화 단계 적용**:
   - **1순위**: `ODROID-C2` (`6.12` 기반, 가장 수월)
   - **2순위**: `RPi 4B` / `RPi 3B+` (헤드리스 `UART`/`ETH`/`USB`/`RAUC` → 오버레이/주변장치 순)
   - **3순위**: `ODROID-XU4` (자체 `meta-plat-bsp-odroid` 최소 레이어 결정 후 편입)
   - **제외 유지**: `ODROID-C1` (Buildroot `6.12-cip`만 통일, Yocto 제외)

### 7-5. 예상 구현 기간 (1인 + Agent, 현재 호스트 13 GiB RAM 기준)

> 실측 빌드 시간 기준: Buildroot 약 23~32분/보드, Yocto 클린 약 1시간 14분(`sstate` 재빌드 ~5분).  
> 보드 실기 연결 및 디버깅 버퍼를 포함한 추정치입니다.

| 단계 | 작업 범위 | 개발/빌드 | 실기 검증·버퍼 | 소계 |
| :--- | :--- | :---: | :---: | :---: |
| **1단계** | **실기 기준선 확보** (`ODROID-C2`, `RPi 3 Phase 2.5` A/B 부팅 확인) | 0.5~1일 | 1~2일 | **1.5~3일** |
| **2단계** | **Yocto 6.0 (`Wrynose`) 선행 전환** (`kas/base/wrynose.yml`, `sstate` 분리, GCC 15.2 / `meta-plat-common` / `meta-rauc` / `SPDX 3.0` 대응, `RPi 3/4` 빌드) | 2~4일 | 1~2일 | **3~6일** |
| **3-1단계** | **`linux-6.12-cip` — `ODROID-C2`** (Buildroot/Yocto 레시피 통합 + `meta-meson` `wrynose` 호환 대응) | 1~2일 | 0.5~1일 | **1.5~3일** |
| **3-2단계** | **`linux-6.12-cip` — `RPi 3B+` / `RPi 4B`** (`linux-cip_6.12` fragment, `config.txt`/DTB 매칭, `UART`/`ETH`/`USB`/`RAUC` 검증) | 2~3일 | 2~4일 | **4~7일** |
| **3-3단계** | **`linux-6.12-cip` — `ODROID-XU4`** (자체 `meta-plat-bsp-odroid` 신규 작성, `armhf` `U-Boot`·`BL1/BL2/TZSW` fusing 연동, 열관리/USB3 확인) | 3~5일 | 1.5~3일 | **4.5~8일** |
| **선택** | **`ODROID-C1` Buildroot `6.12-cip` 통일** (`armel`→`armhf` 점검 + S805 `BL1/U-Boot` fusing 연동, Yocto 제외) | 1~2일 | 1일 | **2~3일** |

- **총 예상 기간 (순차 진행, `C1` 선택 포함)**:
  - **핵심 범위 (`RPi 3/4` + `ODROID-C2` + `XU4`)**: **약 3~5주 (15~27 영업일)**
  - **최소 빠른 경로 (`RPi 3/4` + `ODROID-C2`, `XU4` 후순위)**: **약 2~3주 (10~19 영업일)**
  - **주요 일정 변수**: `RPi 4B` 메인라인 `6.12-cip` 주변장치(`PCIe`/`USB3`/카메라/Wi-Fi) 이슈 발생 여부, `meta-meson` `wrynose` 브랜치 지연 여부, `ODROID-XU4` 자체 BSP 레이어 작성 범위.
