# SoC 공용플랫폼 프로젝트 진행 현황 (RPi 3 기준선 → ODROID 확장)

> 최종 업데이트: 2026-12-26 17:07 KST  
> 관련 계획서: [implementation_plan.md](implementation_plan.md), [soc_platform_review.md](soc_platform_review.md)  
> 이전 작업 승계: `RPI 개발` 채팅(보관/Archived) Phase 0~2 완료 상태 및 `SoC 공용플랫폼 개발 검토` 채팅(이전 후 삭제) 결정 사항 반영

## 0. 보드 × OS × 기능 매트릭스

| 보드 (SoC / 아키텍처) | RAM | Buildroot | Yocto (`scarthgap`) | `U-Boot + A/B + Recovery` | 비고 |
| :--- | :---: | :---: | :---: | :---: | :--- |
| **RPi 3B/3B+** (`BCM2710` / `aarch64`) | 1 GB | ✅ 실기 완료 | ✅ 실기 완료 | ⏳ 예정 (기준선) | Phase 0~2 완료 기준선 |
| **ODROID-C2** (`S905` / `aarch64`) | 2 GB | ⏳ 1순위 | ⏳ 예정 | ⏳ 예정 | Amlogic `BL1/BL2/FIP` + raw offset |
| **ODROID-XU4** (`Exynos5422` / `armv7l`) | 2 GB | ⏳ 2순위 | ⏳ 예정 | ⏳ 예정 | 32-bit 멀티 아키텍처 + Exynos `BL1/BL2/TZSW` |
| **ODROID-C1** (`S805` / `armv7l`) | 1 GB | ⏳ 3순위 | ➖ 제외 권장 | ⏳ 예정 | mainline `meson8b` 헤드리스 검증 우선 |

---

## 1. 완료된 작업 ✅

### 호스트 환경 준비
- [x] 호스트 사양 점검 (16코어, RAM 13 GiB + Swap 15 GiB, NVMe 여유 1.2 TB)
- [x] Docker 권한 확인 (`docker` 그룹, `DOCKER_OK`)
- [x] 어댑터(AC) 연결 시 자동 절전 모드 해제 (`sleep-inactive-ac-type = 'nothing'`, `timeout = 0`)
- [x] 코드 준비/빌드 요구사항 확정 (RPi 3B/3B+ 공용 64-bit, 헤드리스, Docker 빌드, 유선 Ethernet 우선, SD 카드 + QEMU `raspi3b` 테스트)

### Phase 0: 코드 준비 & 공통 인프라
- [x] `/home/yang/work/agy/rpi` Git 저장소 초기화 및 디렉터리 구조 생성
- [x] `.gitignore`, `Makefile`, `README.md` 작성
- [x] 공통 샘플 앱 `common/apps/fw-hello` (CMake C11) 작성 및 호스트 스모크 테스트 통과
- [x] 공통 부트 설정 `common/configs/config.txt` (`kernel=Image`, `enable_uart=1`), `cmdline.txt` 작성
- [x] Docker 빌드 환경 (`docker/buildroot.Dockerfile`, `docker/yocto.Dockerfile`) 구성
- [x] 유틸리티 스크립트 (`check-host.sh`, `flash.sh`, `qemu.sh`, `serial.sh`) 작성 및 `bash -n` 검증
- [x] 초기 커밋 (`b17d1ea`)

### Phase 1: Buildroot (`2025.02.x`) 빌드 및 QEMU 검증
- [x] `BR2_EXTERNAL` 구조, `rpi3_fw_defconfig`, `fw-hello` 패키지, `genimage.cfg`, `post-build.sh`, `post-image.sh` 구성
- [x] 커널 404 오류 수정 (검증된 6.6 커밋 `576cc10e...` 고정)
- [x] 툴체인 uClibc → glibc 전환 후 클린 재빌드 (`cache/dl` 재사용)
- [x] `dropbear 2026.95` `src/scp.c` `cleantext` 충돌 임시 수정 (`scp_cleantext`)
- [x] `genimage.cfg` 64 MiB `boot.vfat` 명시적 생성으로 `Disk full` 해결
- [x] `out/buildroot/sdcard.img` (321 MiB), `Image` (20 MiB), DTB 생성 완료
- [x] `fw-hello` 바이너리 확인 (`ELF 64-bit LSB pie executable, ARM aarch64`)
- [x] `scripts/qemu.sh` 2의 거듭제곱 SD 크기(`sdcard-qemu.img`, 512 MiB sparse) 및 `ttyAMA1` 콘솔 수정
- [x] QEMU (`raspi3b`) 부팅 검증 통과 (`Linux 6.6.28-v8` → `ext4` 마운트 → `dropbear sshd` 기동 → `rpi3-buildroot login:`)
- [x] 수정 사항 커밋 (`275bebe`)

### Phase 2: Yocto (`scarthgap`) 빌드 및 QEMU 검증
- [x] `kas/rpi3-64.yml` 및 커스텀 레이어 `meta-rpi-fw` (`rpi-fw` distro, `rpi-fw-image.bb`, `fw-hello.bb`) 구성
- [x] `kas` 상대 경로 중복 오류 수정 및 커밋 (`b3807a7`)
- [x] Docker + `kas` 전체 빌드 성공 (`4,075` 태스크, exit `0`, 약 1시간 14분)
- [x] `out/yocto/sdcard.img` (350 MiB, `.wic`), `Image` (27 MiB), DTB, `sdcard-qemu.img` (512 MiB sparse) 생성 완료
- [x] 이미지 매니페스트에서 `fw-hello cortexa53 1.0-r0` 포함 확인
- [x] QEMU (`raspi3b`) 부팅 검증 통과 (`Linux 6.6.63-v8` → `systemd` → `dropbear.socket` → `Multi-User System` 도달, 약 11초)

---

## 2. 타겟별 산출물 현황

| 항목 | Buildroot (`2025.02.x`) | Yocto (`scarthgap`) |
| --- | --- | --- |
| **SD 이미지** | `out/buildroot/sdcard.img` (321 MiB) | `out/yocto/sdcard.img` (350 MiB) |
| **QEMU 이미지** | `out/buildroot/sdcard-qemu.img` (512 MiB sparse) | `out/yocto/sdcard-qemu.img` (512 MiB sparse) |
| **커널** | Linux `6.6.28-v8` (`Image`, 20 MiB) | Linux `6.6.63-v8` (`Image`, 27 MiB) |
| **DTB** | `bcm2710-rpi-3-b.dtb`, `bcm2710-rpi-3-b-plus.dtb` | `bcm2710-rpi-3-b.dtb`, `bcm2710-rpi-3-b-plus.dtb` |
| **Init / SSH / DHCP** | BusyBox init / `dropbear` / `dhcpcd` | `systemd` / `dropbear.socket` / `dhcpcd` |
| **공통 앱 (`fw-hello`)** | 포함 확인 (`ELF 64-bit aarch64`) | 포함 확인 (`cortexa53 1.0-r0`) |
| **QEMU 부팅 검증** | 통과 (`rpi3-buildroot login:`) | 통과 (`Multi-User System`) |
| **실기 RPi 3 부팅 검증** | **통과** (`root` / `rpi`, `fw-hello` 실행 확인) | **통과** (`root`, 비밀번호 없음, `fw-hello` 실행 확인) |
| **실기 메모리 (total / free)** | `921 MiB / 888 MiB` | `955 MiB / 840 MiB` |
| **실기 OS 버전** | `Buildroot 2025.02.21` | `RPi 3 Multi-Target Firmware (Yocto) 0.1.0 (scarthgap)` |

---

## 3. 남은 작업 ⏳

### A. RPi 3 실기 검증 ✅ (완료)
- [x] microSD 카드에 Buildroot 이미지 플래싱 (`out/buildroot/sdcard.img`, 4M 정렬 MBR + `disk-signature=0x52504933` + `gpu_mem=64` + `dtoverlay=disable-bt` + `core_freq=250`)
- [x] Buildroot 실기 부팅, UART 시리얼(115200bps) 로그인(`root` / `rpi`), `fw-hello` 실행 확인 (`Linux 6.6.28-v8`, `921 MiB total / 888 MiB free`)
- [x] microSD 카드에 Yocto 이미지 플래싱 (`out/yocto/sdcard.img`, `config.txt`에 `dtoverlay=disable-bt`, `core_freq=250` 반영)
- [x] Yocto 실기 부팅, UART 시리얼(115200bps) 로그인(`root`), `fw-hello` 실행 확인 (`Linux 6.6.63-v8`, `955 MiB total / 840 MiB free`)
- [ ] (선택) Ethernet 연결 후 SSH 접속 및 DHCP IP 획득 확인

### B. 현재 타겟(Buildroot / Yocto) 마무리 정리
- [x] Buildroot `dropbear 2026.95` 패치(`src/scp.c`)를 `targets/buildroot/external/patches/dropbear/0001-scp-rename-cleantext.patch`에 영구화 (전 보드 defconfig `BR2_GLOBAL_PATCH_DIR` 반영)
- [x] Yocto `kas/base/scarthgap.yml`, `kas/board/rpi3-64.yml`에 검증된 커밋 SHA 고정 (`poky`, `meta-openembedded`, `meta-raspberrypi`)
- [x] Yocto QEMU용 `SERIAL_CONSOLES:append = " 115200;ttyAMA1"` 활성화 (`kas/board/rpi3-64.yml`, 다음 빌드 반영 예정)
- [x] 빌드 로그 경로 통일 (`out/buildroot.log`, `out/yocto.log` → `out/logs/`)
- [ ] (선택) Wi-Fi 설정 추가 (현재 유선 Ethernet 우선)

### B-1. A/B + Recovery 업데이터 (공용 OTA 기준선, 기존 Phase 2.5)
- [ ] `p1` 시작 오프셋 `16 MiB` 이상 정렬 (RPi 3 및 ODROID raw `BL1/BL2/FIP` 영역과 충돌 방지)
- [ ] `U-Boot` + `boot.scr` 기반 5파티션(`p1` boot / `p2` rootfs_A / `p3` rootfs_B / `p4` recovery / `p5` data) 통합 이미지(`genimage` / `wic`) 구성
- [ ] `boot_a_left` / `boot_b_left` 카운터 기반 자동 롤백 및 `recovery` 자동 폴백 스크립트 구현
- [ ] Buildroot / Yocto 양쪽에 `RAUC` (서명 검증 + `.raucb` 번들) 및 부팅 성공 마킹 서비스 통합
- [ ] `p4 (recovery)` 최소 Buildroot RO OS (`dropbear` + `dhcpcd` + `dd` + `rauc` + `u-boot-tools`) 구성
- [ ] `A→B` 업데이트, 자동 롤백, `Buildroot ↔ Yocto` 전환, `p5 (/data)` 보존 실기 검증

### B-2. 공용플랫폼 확장 준비 (Phase A & ODROID 마이그레이션)
- [x] `Makefile`에 `BOARD ?= rpi3` 축 도입 및 출력 경로 `out/<board>/<os>/` 전환
- [x] `common/configs/{config.txt,cmdline.txt}`를 RPi 전용 보드 경로로 이동 (순수 공통 자산만 `common/` 유지)
- [x] Yocto `meta-rpi-fw`를 `meta-plat-common`(벤더 의존성 제거) + `meta-plat-bsp-rpi`로 분리
- [x] `common/apps/fw-hello`의 `"RPi 3"` 하드코딩 제거
- [x] Buildroot 기준 ODROID 스캐폴드 추가: `odroid-c2` → `odroid-xu4` → `odroid-c1` (빌드 직전 단계)
- [x] 로컬 폴더명(`/home/yang/work/agy/rpi` → `/home/yang/work/agy/soc-platform`) 및 GitHub 저장소명 변경

### C. 향후 확장 타겟 (Phase 3~4)
- [ ] **Ubuntu**: `mmdebstrap` / Ubuntu Base 24.04 LTS arm64 + RPi 커널 + `fw-hello` `.deb` 패키징
- [ ] **Android**: AOSP / `raspberry-vanilla` 기반 매니페스트 (RPi 3 1 GB RAM 제약 고려)

---

## 4. 최근 Git 커밋 이력

- `49435f1` `feat(platform): add BOARD axis, split Yocto layers, scaffold ODROID C2/XU4/C1, and prep soc-platform rename`
- `b797bd1` `docs: add SoC platform review and update docs for ODROID C2/XU4/C1 migration`
- `4fa6f98` `docs: set U-Boot + A/B + Recovery as default partition and OTA layout`
- `99520c5` `docs: add Phase 2.5 A/B + recovery updater plan and checklist`
- `890b500` `docs: add remote debug environment architecture and schematic`
- `1f7a69a` `fix(buildroot): align MBR partitions to 4M offset, add disk signature, stabilize UART & gpu_mem=64`
