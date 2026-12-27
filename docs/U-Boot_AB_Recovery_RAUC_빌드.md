# U-Boot A/B + Recovery + RAUC 빌드 정리

> 최종 업데이트: 2026-12-28 KST  
> 기준 커밋: `7f9a8cbd47` (`origin/main` push 완료; 기반 구현 `755d3a3efe` → 1차 완료 `affa0105c2` → 실기 전 부트/롤백 수정 `7f9a8cbd47`)  
> 관련 문서: [implementation_plan.md](implementation_plan.md) | [progress.md](progress.md) | [soc_platform_review.md](soc_platform_review.md) | [build_log.md](build_log.md)  
> *(참고: 파일 시스템 경로 문자 `/` 제한으로 파일명은 `U-Boot_AB_Recovery_RAUC_빌드.md`로 저장)*

---

## 1. 개념 (Architecture & Design)

Phase 2.5는 원격 운영 환경에서 SD 카드 탈착 없이 안전하게 펌웨어를 업데이트·롤백·OS 전환(`Buildroot ↔ Yocto`)·복구하기 위한 **공용 5파티션 `U-Boot + A/B + Recovery + Data` OTA 기준선**입니다. RPi 3B/3B+에서 먼저 검증 기준선을 만들고, 향후 ODROID(`C2`/`XU4`/`C1`)와 타 SoC로 확장할 수 있도록 설계했습니다.

### 1-1. 5파티션 레이아웃 (`p1` 16 MiB 정렬 + Hybrid MBR+GPT)

```text
┌──────────────┬──────────────┬──────────────┬───────────────────┬──────────────┐
│ p1: boot     │ p2: rootfs_A │ p3: rootfs_B │ p4: recovery (RO) │ p5: data     │
│ FAT32 (64M)  │ ext4 (512M)  │ ext4 (512M)  │ ext4 RO (256M)    │ ext4 (256M)  │
│ @ 16 MiB     │ @ 80 MiB     │ @ 592 MiB    │ @ 1104 MiB        │ @ 1360 MiB   │
│ U-Boot 고정  │ Buildroot    │ Yocto        │ Buildroot 최소 OS │ /data 영구   │
└──────────────┴──────────────┴──────────────┴───────────────────┴──────────────┘
```

- **`p1` 시작 오프셋 `16 MiB` 정렬 (`sector 32768`)**:
  - 향후 ODROID(`C2`/`XU4`/`C1`) 등의 raw 부트로더 영역(`BL1`/`BL2`/`FIP`/`TZSW`, `0..16 MiB`)과 충돌하지 않도록 모든 보드가 공유할 수 있는 정렬 기준을 확보했습니다.
- **`Hybrid MBR+GPT` (`partition-table-type = "hybrid"`)**:
  - 일반 MBR은 주 파티션이 최대 4개라 5파티션 구성 시 `p4`가 `[Extended]` 컨테이너로 밀리고 `recovery`/`data`가 `p5`/`p6`로 바뀌는 문제가 있습니다.
  - `hybrid` 방식은 **RPi 3 Boot ROM용 MBR 엔트리(`p1` FAT32 bootable)**와 **Linux/U-Boot용 평면 GPT(`p1`~`p5`)**를 동시에 제공해 하드웨어 호환성과 정확한 파티션 번호(`/dev/mmcblk0p1`~`p5`)를 모두 유지합니다.
- **`p1` 고정 & 슬롯 내부 `/boot/` 원자적 관리**:
  - `p1`은 FAT32 특성상 쓰기 중 전원 차단 시 브릭 위험이 크므로 부트로더 최소 파일만 고정합니다(`bootcode.bin`, `start.elf`, `fixup.dat`, `config.txt`, `u-boot.bin`, `boot.scr`, DTBs, `overlays/`).
  - **`uboot.env`는 초기 이미지에 미리 굽지 않습니다 (`7f9a8cbd47`)**: 사전 생성한 빈약한 `uboot.env`가 U-Boot 컴파일 기본 환경변수(`bootcmd`, `kernel_addr_r` 등)를 덮어쓰는 문제를 방지하기 위해, 첫 부팅 시 U-Boot 기본 env로 기동한 뒤 `boot.scr`가 `saveenv`로 `/boot/firmware/uboot.env`를 자동 생성합니다.
  - 커널(`Image`)과 DTB는 각 슬롯(`p2`, `p3`, `p4`)의 `/boot/`에 포함시켜 `U-Boot`가 `ext4load mmc 0:${bootpart} ${kernel_addr_r} /boot/Image`로 로드합니다. 덕분에 **커널 + DTB + rootfs가 함께 원자적으로 A/B 업데이트·롤백**됩니다.
  - 런타임에 `p1`은 **`/boot/firmware`**에 마운트하며, `/etc/fw_env.config`는 `/boot/firmware/uboot.env 0x0000 0x4000`을 참조해 `/boot/` 경로가 가려지지 않도록 했습니다.

### 1-2. 자동 롤백 및 Recovery 폴백 동작

```mermaid
flowchart TD
    Boot["전원 인가 / 재부팅 -> VideoCore -> U-Boot -> boot.scr"]
    CheckManual{"boot_target == recovery?"}
    ClearFlag["boot_target 초기화 + saveenv"]
    ChooseSlot["BOOT_ORDER 순회 (기본: A B)<br/>BOOT_A_LEFT / BOOT_B_LEFT > 0 확인"]
    Dec["선택 슬롯 카운터 -1 + saveenv<br/>ext4load mmc 0:{2|3} /boot/Image"]
    MarkGood["정상 부팅 후 사용자 공간에서<br/>rauc status mark-good (카운터 3 복구)"]
    Rec["p4 (recovery RO) 부팅<br/>dropbear + dhcpcd + dd + rauc + u-boot-tools"]

    Boot --> CheckManual
    CheckManual -->|Yes| ClearFlag --> Rec
    CheckManual -->|No| ChooseSlot
    ChooseSlot -->|유효 슬롯 있음| Dec
    ChooseSlot -->|모두 0| Rec
    Dec -->|부팅 성공| MarkGood
    Dec -->|ext4load / booti 실패 -> reset| ChooseSlot
    Dec -->|반복 부팅 실패 / panic=10 (0 도달)| ChooseSlot
```

- **환경 변수 규칙 (RAUC `bootloader=uboot` 네이티브 규격)**:
  - `BOOT_ORDER="A B"`
  - `BOOT_A_LEFT=3`, `BOOT_B_LEFT=3` (기본 3회 시도)
  - `boot_target=""` (`fw_setenv boot_target recovery && reboot`로 수동 1회 recovery 진입)
- **부팅 실패 시 `p4` 진입 후 카운터 유지**:
  - 양 슬롯 모두 `0`으로 떨어져 recovery로 자동 폴백했을 때는 카운터를 임의로 `3`으로 되돌리지 않아, 복구 작업 전까지 무한 재부팅 루프를 방지합니다.

### 1-3. RAUC 서명 검증 & 크로스-OS(`Buildroot ↔ Yocto`) 호환성

- 두 OS 모두 동일한 **`compatible=soc-platform-rpi3`**, **`format=verity`**, 공용 개발용 CA 인증서(`/etc/rauc/ca.cert.pem`)를 사용합니다.
- 따라서 Buildroot 슬롯에서 Yocto `.raucb`를 설치하거나 반대로 Yocto 슬롯에서 Buildroot `.raucb`를 설치할 수 있으며, `p5 (/data)`는 업데이트 대상에서 분리되어 보존됩니다.

---

## 2. 구현 (Implementation Details)

### 2-1. 공용 OTA 자산 (`common/ota/`)

| 파일 | 역할 |
| :--- | :--- |
| [gen-dev-keys.sh](../common/ota/gen-dev-keys.sh) | 개발용 RAUC CA(`ca.cert.pem`) 및 서명 키(`development-1`) 멱등 생성 (개인키는 `.gitignore` 제외) |
| [boot-rpi3.cmd](../common/ota/boot-rpi3.cmd) | `BOOT_ORDER`/`BOOT_A_LEFT`/`BOOT_B_LEFT` 롤백, `panic=10` 커널 인자, `ext4load`/`booti` 실패 시 `reset` 재시도, `boot_target=recovery` 수동 진입, `p4` 자동 폴백 U-Boot 스크립트 |
| [uboot-env.txt](../common/ota/uboot-env.txt) | 초기 env 기본값 참고 정의 (`BOOT_ORDER=A B`, `BOOT_A_LEFT=3`, `BOOT_B_LEFT=3`, `bootdelay=2`; `7f9a8cbd47` 이후 `p1`에는 사전 포함하지 않고 첫 부팅 시 `boot.scr` `saveenv`로 생성) |
| [system-rpi3.conf](../common/ota/system-rpi3.conf) | Buildroot/Yocto 공용 RAUC 시스템 설정 (`p2`=A, `p3`=B, `data-directory=/data/rauc`) |
| [fw_env.config](../common/ota/fw_env.config) | `/boot/firmware/uboot.env 0x0000 0x4000` |
| [rauc-kernel.fragment](../common/ota/rauc-kernel.fragment) | `CONFIG_SQUASHFS`, `CONFIG_BLK_DEV_LOOP`, `CONFIG_BLK_DEV_DM`, `CONFIG_DM_VERITY`, `CONFIG_CRYPTO_SHA256` |
| [uboot-ab.fragment](../common/ota/uboot-ab.fragment) | `CONFIG_CMD_EXT4`, `CONFIG_CMD_FAT`, `CONFIG_CMD_SAVEENV`, `CONFIG_CMD_SETEXPR`, `CONFIG_ENV_IS_IN_FAT` |
| [genimage-rpi3-ab.cfg](../common/ota/genimage-rpi3-ab.cfg) | 5파티션 Hybrid MBR+GPT 통합 이미지 정의 (`p1` `16M` 오프셋) |

- 공통 앱 [main.c](../common/apps/fw-hello/main.c): `/proc/cmdline`의 `rauc.slot=`을 읽어 현재 부팅 슬롯(`A`/`B`/`recovery`) 출력 기능 추가

### 2-2. Buildroot 구현 (`targets/buildroot/external/`)

- **`rpi3_ab_defconfig`**:
  - Linux 6.6 LTS + `rauc-kernel.fragment` + `BR2_LINUX_KERNEL_INSTALL_TARGET=y` (`/boot/Image` 내장)
  - U-Boot 2025.01 (`rpi_arm64`) + `0001-rpi-always-set-fdt_addr.patch` (저장된 `uboot.env`의 구 `fdt_addr` 고정 방지)
  - `host-uboot-tools` (`boot.scr` 생성; `7f9a8cbd47`에서 `uboot-env.bin` 사전 생성 비활성화) + `uboot-tools` (`fw_printenv`/`fw_setenv`)
  - `config-ab.txt`: `dtparam=watchdog=on`, `gpu_mem=32` (`gpu_mem=16` 시 `start_cd.elf`/`fixup_cd.dat` 누락 방지)
  - `rauc`, `host-rauc`, `squashfs`, `e2fsprogs`, `dropbear`, `dhcpcd`, `iproute2`, `fw-hello`
  - `post-build-ab.sh`: `/etc/rauc/`, `/etc/fw_env.config`, `/etc/fstab`(`/boot/firmware`, `/data`), `/etc/init.d/S99rauc-mark-good`
  - `post-image-ab.sh`: 서명된 `buildroot-rpi3.raucb` (`verity`) 생성
- **`rpi3_recovery_defconfig`**:
  - Read-Only 루트파일시스템(`# BR2_TARGET_GENERIC_REMOUNT_ROOTFS_RW is not set`, `160M`)
  - 포함 패키지: `dropbear`, `dhcpcd`, `coreutils`(`dd`), `rauc`, `uboot-tools`, `e2fsprogs`, `iproute2`, `fw-hello`
  - `post-build-recovery.sh`: `/tmp`, `/run`, `/var/log`, `/var/lib/dhcpcd`를 `tmpfs`로 마운트하고 `/etc/dropbear -> /tmp/dropbear` 심볼릭 링크 및 `S49dropbear-ro`로 RO 부팅 시 SSH 호스트 키 생성 문제 해결

### 2-3. Yocto 구현 (`targets/yocto/`)

- **`meta-plat-ota`** (벤더 BSP 의존성 0):
  - `conf/layer.conf`: `LAYERDEPENDS_plat-ota = "core rauc plat-common"`
  - `recipes-core/rauc/rauc-conf.bbappend`: 공용 `system-rpi3.conf` 및 `ca.cert.pem` 설치
  - `recipes-core/bundles/plat-fw-bundle.bb`: `inherit bundle`, `verity` 서명 번들(`plat-fw-bundle-raspberrypi3-64.raucb`) 생성 (`7f9a8cbd47`에서 `${THISDIR}` 상대경로화)
  - `recipes-core/base-files/base-files_%.bbappend`: `/boot/firmware`, `/data` 마운트포인트 및 `fstab` 추가
- **`kas` 설정**:
  - `kas/features/ota-rauc.yml`: `meta-rauc` (`scarthgap`, 커밋 `d63878f20eba7a85ecf53566e7a3377e78bb46ac` 고정)
  - `kas/board/rpi3-64-ota.yml`: `RPI_USE_U_BOOT = "1"`, `RDEPENDS:${KERNEL_PACKAGE_NAME}-base = "kernel-image"`(rootfs `/boot/Image` 포함), `u-boot-fw-utils`, `plat-fw-bundle`
- **`meta-plat-bsp-rpi` 얇은 글루**:
  - `recipes-bsp/u-boot/libubootenv_%.bbappend`: `/etc/fw_env.config`를 `/boot/firmware/uboot.env 0x0000 0x4000`으로 설정 (`7f9a8cbd47`에서 효과가 없던 `u-boot_%.bbappend`를 대체하고 `:rpi` override + `PACKAGE_ARCH:rpi = "${MACHINE_ARCH}"`로 타 `cortexa53` 보드 `sstate` 오염 방지)
  - `recipes-kernel/linux/linux-raspberrypi_%.bbappend`: `rauc-kernel.fragment` 적용

### 2-4. 통합 조립 스크립트 & `Makefile` 타겟

- [build-ota-image.sh](../scripts/build-ota-image.sh): Docker 내부에서 `genimage`를 호출해 `out/ota/sdcard-ab.img` 조립 및 `buildroot-rpi3.raucb` / `yocto-rpi3.raucb` 수거
- [Makefile](../Makefile) 진입점:
  ```bash
  make ota               # 전체 순차 빌드 + 조립 (13 GiB RAM OOM 방지)
  make ota-buildroot-ab  # Buildroot RPi 3 A/B + U-Boot + buildroot-rpi3.raucb
  make ota-recovery      # Buildroot RPi 3 RO recovery OS (p4)
  make ota-yocto         # Yocto RPi 3 OTA rootfs + yocto-rpi3.raucb
  make ota-image         # 5파티션 out/ota/sdcard-ab.img 조립
  ```

### 2-5. 빌드 중 해결한 이슈

1. **`kas 5.5` 중첩 include 경로 오류**: `rpi3-64.yml` / `rpi3-64-ota.yml`의 상대 `includes:`가 `/workspace` 외부로 해석되어 실패 → 중첩 `includes:`를 제거하고 `odroid-c2`와 동일하게 [build.sh](../targets/yocto/build.sh)에서 콜론(`:`) 구분 `KAS_FILE` 목록으로 전달
2. **`p5 (data.ext4)` 스테이징 분리 & Docker `PATH`**: `--rootpath`와 `--inputpath`를 `.stage`로 겸용하던 문제를 빈 `.rootpath`로 분리하고, Docker 실행 `PATH`에 Buildroot `host/sbin:host/bin`을 추가
3. **MBR 5파티션 `[Extended]` 겹침 및 번호 밀림**: `partition-table-type = "mbr"`에서 `p4`가 `[Extended]`가 되며 `rootfs_B` 끝과 512바이트 겹침 → `partition-table-type = "hybrid"`(Hybrid MBR+GPT)로 전환
4. **`targets/buildroot/build.sh` 실행 중 파일 오프셋 밀림**: Docker 빌드 도중 스크립트 수정으로 종료 직후 `exit 127`이 발생했으나 내부 빌드/`post-image-ab.sh`는 100% 성공 완료 → 산출물을 `out/rpi3/buildroot-ab/` 및 `out/ota/buildroot-rpi3.raucb`로 수거
5. **실기 전 감사 이슈 5건 일괄 수정 (`7f9a8cbd47`)**: 사전 생성 `uboot.env` 제거(첫 부팅 U-Boot 기본 env 보존), `boot-rpi3.cmd`에 `panic=10` 및 `ext4load`/`booti` 실패 시 `reset` 롤백 적용, `config-ab.txt` `watchdog=on` + `gpu_mem=32`, Yocto `/etc/fw_env.config`를 `libubootenv_%.bbappend`로 이전, `plat-fw-bundle.bb` `${THISDIR}` 상대경로화 후 증분 재빌드(`ota-buildroot-ab` `0m 14s`, `ota-yocto` `5m 56s`, `ota-image`) 검증 완료

---

## 3. 현 상태 (Current Status & Verified Results)

### 3-1. 빌드 소요 시간 및 산출물

| 단계 | 명령 | 결과 / 소요 시간 | 주요 산출물 |
| :--- | :--- | :--- | :--- |
| 1/4 | `make ota-buildroot-ab` | 성공 (`53m 58s`, `7f9a8cbd47` 증분 `0m 14s`) | `out/ota/buildroot-rpi3.raucb` (**36M**), `rootfs.ext4` (256M), `u-boot.bin` (667K), `boot.scr` (3.0K), `Image` (20M) |
| 2/4 | `make ota-recovery` | 성공 (`48m 59s`, exit `0`) | `out/rpi3-recovery/buildroot/rootfs.ext4` (**160M**, RO), `Image` (20M), DTBs |
| 3/4 | `make ota-yocto` | 성공 (`28m 49s`, `4,369` 태스크 / `7f9a8cbd47` 증분 `5m 56s`) | `out/ota/yocto-rpi3.raucb` (**54M**), `rootfs.ext4` (208M), `Image` (27M), DTBs |
| 4/4 | `make ota-image` | 성공 (exit `0`) | `out/ota/sdcard-ab.img` (**1.58 GiB**, `1,694,519,296` bytes) |

### 3-2. 5파티션 검증 (`fdisk -l out/ota/sdcard-ab.img`)

```text
Disklabel type: gpt  (Hybrid MBR+GPT)
Device                   Start     End Sectors  Size Type
out/ota/sdcard-ab.img1   32768  163839  131072   64M Microsoft basic data  (boot, 16 MiB)
out/ota/sdcard-ab.img2  163840 1212415 1048576  512M Linux filesystem      (rootfs_A, Buildroot)
out/ota/sdcard-ab.img3 1212416 2260991 1048576  512M Linux filesystem      (rootfs_B, Yocto)
out/ota/sdcard-ab.img4 2260992 2785279  524288  256M Linux filesystem      (recovery RO)
out/ota/sdcard-ab.img5 2785280 3309567  524288  256M Linux filesystem      (data)
```

### 3-3. RAUC 번들 서명 검증 (`rauc info --keyring=common/ota/keys/dev/ca.cert.pem`)

| 번들 | `Compatible` | `Version` | 포맷 | 서명 검증 |
| :--- | :--- | :--- | :---: | :---: |
| `out/ota/buildroot-rpi3.raucb` (`36M`) | `soc-platform-rpi3` | `buildroot-2025.02.x-20261227` | `verity` | **PASSED** (`SoC Platform Dev Signing-1`) |
| `out/ota/yocto-rpi3.raucb` (`54M`) | `soc-platform-rpi3` | `yocto-scarthgap-0.2.0` | `verity` | **PASSED** (`SoC Platform Dev Signing-1`) |

### 3-4. Git 반영 상태

- `755d3a3efe` `feat(platform): add Phase 2.5 RPi 3 A/B + Recovery + RAUC and RPi 4B targets`
- `affa0105c2` `feat(ota): finalize Phase 2.5 RPi 3 A/B + Recovery + RAUC build and verification`
- `3c15bd39b4` `docs: add Phase 2.5 U-Boot A/B + Recovery + RAUC build summary`
- `7f9a8cbd47` `fix(ota): resolve RPi 3 A/B boot, fw_env.config, and rollback issues` (`origin/main` push 완료)

### 3-5. 남은 작업 (실기 검증 & 확장)

- [ ] microSD 플래싱 (`make flash TARGET_IMG=out/ota/sdcard-ab.img DEVICE=/dev/sdX`)
- [ ] **정상 업데이트 (`A → B`)**: 슬롯 A 부팅 후 번들 설치 → 재부팅 → 슬롯 B 부팅 및 `good` 마킹(`BOOT_B_LEFT=3`) 확인
- [ ] **자동 롤백 (`B 실패 → A 복귀`)**: 의도적 부팅 실패 유발 → `BOOT_B_LEFT` 소진 후 슬롯 A 자동 복귀 확인
- [ ] **크로스-OS 전환 (`Buildroot ↔ Yocto`)** 및 `p5 (/data)` 데이터 보존 확인
- [ ] **Recovery (`p4`) 복구**: `fw_setenv boot_target recovery && reboot` 진입 → RO 루트/SSH/DHCP 확인 → `p2`/`p3` 재플래싱 후 정상 부팅 확인
- [ ] ODROID(`C2`/`XU4`/`C1`) 및 RPi 4B로 공용 `U-Boot + A/B + Recovery + RAUC` 구성 확장
