# SoC 공용플랫폼 진행 현황판 (`progress.md`)

> 최종 업데이트: 2026-12-28 07:03 KST  
> 현재 HEAD: `7f9a8cbd47` (`main`; Phase 2.5 실기 전 부트·`fw_env.config`·롤백 수정 및 증분 재빌드 검증 완료)  
> 설계·로드맵 기준서: [implementation_plan.md](implementation_plan.md) | 아키텍처 검토: [soc_platform_review.md](soc_platform_review.md) | Phase 2.5 OTA 정리: [U-Boot_AB_Recovery_RAUC_빌드.md](U-Boot_AB_Recovery_RAUC_%EB%B9%8C%EB%93%9C.md) | 통합 사전 감사: [SW_플랫폼_통합.md](SW_%ED%94%8C%EB%9E%AB%ED%8F%BC_%ED%86%B5%ED%95%A9.md) | 마이그레이션 전략: [migration_strategy.md](migration_strategy.md)  
> 승계 이력: `RPI 개발` 채팅(보관/Archived, Phase 0~2 기준선) · `SoC 공용플랫폼 개발 검토` 채팅(이전 후 삭제)

## 1. 보드 × OS × 기능 매트릭스

| 보드 (SoC / 아키텍처) | RAM | Buildroot | Yocto (`scarthgap`) | `U-Boot + A/B + Recovery` | 비고 |
| :--- | :---: | :---: | :---: | :---: | :--- |
| **RPi 3B/3B+** (`BCM2710` / `aarch64`) | 1 GB | ✅ 실기 완료 | ✅ 실기 완료 | ✅ 빌드/검증 완료 (실기 대기) | Phase 0~2.5 기준선 (`out/ota/`) |
| **RPi 4B** (`BCM2711` / `aarch64`) | 1~8 GB | ✅ 빌드 완료 (실기 대기) | ✅ 빌드 완료 (실기 대기) | ⏳ 예정 | BR: `p1` 16M 정렬 (`6.6.28-v8`) / Yocto: `meta-plat-common` 무수정 (`6.6.63-v8`) |
| **ODROID-C2** (`S905` / `aarch64`) | 2 GB | ✅ 빌드 완료 (실기 대기) | ✅ 빌드 완료 (실기 대기) | ⏳ 예정 | BR: `BL1/BL2/FIP + U-Boot 2025.01` (`p1` 16M) / Yocto: `meta-meson` `fitImage` |
| **ODROID-XU4** (`Exynos5422` / `armv7l`) | 2 GB | ✅ 빌드 완료 (실기 대기) | ⏳ 예정 | ⏳ 예정 | 32-bit `armhf` + `U-Boot 2025.01`, `p1` 16M (`BL1/BL2/TZSW` 별도 fusing) |
| **ODROID-C1** (`S805` / `armv7l`) | 1 GB | ✅ 빌드 완료 (실기 대기) | ➖ 제외 권장 | ⏳ 예정 | mainline `meson8b` + `boot.scr`, `p1` 16M (`BL1/U-Boot` 별도 fusing) |

---

## 2. RPi 3 기준선 산출물 및 실기 검증 수치

| 항목 | Buildroot (`2025.02.x`) | Yocto (`scarthgap`) |
| :--- | :--- | :--- |
| **SD 이미지** | `out/buildroot/sdcard.img` (321 MiB) | `out/yocto/sdcard.img` (350 MiB) |
| **QEMU 이미지** | `out/buildroot/sdcard-qemu.img` (512 MiB sparse) | `out/yocto/sdcard-qemu.img` (512 MiB sparse) |
| **커널** | Linux `6.6.28-v8` (`Image`, 20 MiB) | Linux `6.6.63-v8` (`Image`, 27 MiB) |
| **DTB** | `bcm2710-rpi-3-b.dtb`, `bcm2710-rpi-3-b-plus.dtb` | `bcm2710-rpi-3-b.dtb`, `bcm2710-rpi-3-b-plus.dtb` |
| **Init / SSH / DHCP** | BusyBox init / `dropbear` / `dhcpcd` | `systemd` / `dropbear.socket` / `dhcpcd` |
| **공통 앱 (`fw-hello`)** | 포함 확인 (`ELF 64-bit aarch64`) | 포함 확인 (`cortexa53 1.0-r0`) |
| **QEMU 부팅 검증** | 통과 (`rpi3-buildroot login:`) | 통과 (`Multi-User System`) |
| **실기 RPi 3 부팅 검증** | **통과** (`root` / `rpi`, `fw-hello` 확인) | **통과** (`root`, 비밀번호 없음, `fw-hello` 확인) |
| **실기 메모리 (total / free)** | `921 MiB / 888 MiB` | `955 MiB / 840 MiB` |
| **실기 OS 버전** | `Buildroot 2025.02.21` | `RPi 3 Multi-Target Firmware (Yocto) 0.1.0 (scarthgap)` |
| **빌드 소요 시간 참고** | 초기 ~10분대 | 전체 `4,075` 태스크, 약 1시간 14분 |

*(참고: 이후 새 빌드는 `BOARD` 축 적용에 따라 `out/<board>/<os>/` 경로로 생성됩니다.)*

---

## 3. 완료 요약 ✅

- **Phase 0~2 (RPi 3 기준선)**: Docker 빌드 환경, `common/apps/fw-hello`, Buildroot `2025.02.x` & Yocto `scarthgap` 빌드, QEMU(`raspi3b`) 및 실기 UART 부팅 검증 완료
- **기술 부채 정리**:
  - `dropbear 2026.95` `scp_cleantext` 패치 영구화 (`targets/buildroot/external/patches/dropbear/0002-scp-rename-cleantext.patch`)
  - Yocto `kas` 커밋 SHA 고정 (`poky`, `meta-openembedded`, `meta-raspberrypi`)
  - Yocto QEMU용 `SERIAL_CONSOLES:append = " 115200;ttyAMA1"` 반영
  - 로그 경로 통일 (`out/buildroot.log`, `out/yocto.log` → `out/logs/`)
- **공용플랫폼 구조 전환**:
  - `Makefile` `BOARD ?= rpi3` 축 도입 및 출력 경로 `out/<board>/<os>/` 전환
  - RPi 전용 `config.txt`/`cmdline.txt`를 `targets/buildroot/external/board/rpi3/boot/`로 이동
  - Yocto `meta-rpi-fw` → `meta-plat-common`(벤더 의존성 제거) + `meta-plat-bsp-rpi` 분리
  - `common/apps/fw-hello`의 `"RPi 3"` 하드코딩 제거
  - Buildroot `odroid-c2` / `odroid-xu4` / `odroid-c1` 스캐폴드 추가 (`p1` `16M` 정렬)
  - 로컬 폴더명(`/home/yang/work/agy/soc-platform`) 및 GitHub 저장소(`bf109up-dev/soc-platform`) 이름 전환

---

## 4. 남은 작업 체크리스트 ⏳

### A. Phase 2.5 — `U-Boot + A/B + Recovery` 공용 OTA 기준선 (✅ RPi 3 빌드·서명·파티션 검증 완료)
> `out/ota/sdcard-ab.img` (`1.58 GiB`, hybrid MBR+GPT, `p1` `16 MiB` 정렬), `out/ota/buildroot-rpi3.raucb` (`36M`, verity, 서명 검증 통과), `out/ota/yocto-rpi3.raucb` (`54M`, verity, 서명 검증 통과) 생성 완료.

- [x] `p1` 시작 오프셋 `16 MiB` 정렬 (`sector 32768`, RPi 3 및 ODROID raw `BL1/BL2/FIP` 영역 충돌 방지)
- [x] `U-Boot` + `boot.scr` 기반 5파티션(`p1` boot 64M / `p2` rootfs_A 512M / `p3` rootfs_B 512M / `p4` recovery RO 256M / `p5` data 256M) hybrid MBR+GPT 통합 이미지(`out/ota/sdcard-ab.img`) 생성
- [x] `BOOT_A_LEFT` / `BOOT_B_LEFT` (기본값 `3`) 기반 자동 롤백 및 `p4 (recovery RO)` 자동 폴백 스크립트 구현 (`common/ota/boot-rpi3.cmd`)
- [x] Buildroot / Yocto 양쪽에 `RAUC` (서명 검증 통과 `buildroot-rpi3.raucb`, `yocto-rpi3.raucb`) 및 부팅 성공 마킹 서비스(`S99rauc-mark-good`, `rauc-mark-good.service`) 통합
- [x] `p4 (recovery)` 최소 Buildroot RO OS (`dropbear` + `dhcpcd` + `dd` + `rauc` + `u-boot-tools` + `fw-hello`, `160M`) 구성
- [ ] 실기 SD 플래싱 후 `A→B` 업데이트, 자동 롤백, `Buildroot ↔ Yocto` 전환, `/data` 보존 검증

### B. RPi 4B & ODROID 확장 빌드 · 실기 검증
- [x] `RPi 4B` (`BCM2711`, `aarch64`): `make buildroot BOARD=rpi4` 빌드 성공 (`out/rpi4/buildroot/sdcard.img`, 336 MiB, `Image` `6.6.28-v8` 22 MiB, `bcm2711-rpi-4-b.dtb` 55 KiB, `p1` `16 MiB` 정렬, `fw-hello` `aarch64` 확인; `42m 52s`)
- [x] `RPi 4B` (`raspberrypi4-64`, `scarthgap`): `make yocto BOARD=rpi4` 빌드 성공 (`meta-plat-common` 수정 0줄, `out/rpi4/yocto/sdcard.img` 349.2 MiB, `Image` `6.6.63-v8` 27 MiB, `bcm2711-rpi-4-b.dtb` 55 KiB, `fw-hello cortexa72 1.0-r0` `aarch64` 확인; 1차 4,075 태스크 `60m 54s`, 2차 `sstate` 100% 재빌드 `0m 11s`)
- [ ] `RPi 4B` 실기 SD 플래싱 및 UART / Ethernet SSH / `fw-hello` 부팅 검증
- [x] `ODROID-C2` (`S905`, `aarch64`): `make buildroot BOARD=odroid-c2` 빌드 성공 (`out/odroid-c2/buildroot/sdcard.img`, 336 MiB, `Image` 37 MiB, `BL1/BL2/FIP + U-Boot 2025.01`, `p1` `16 MiB` 정렬, `fw-hello` `aarch64` 확인)
- [ ] `ODROID-C2` 실기 SD 플래싱 및 UART(`ttyAML0`) / SSH / `fw-hello` 부팅 검증
- [x] `ODROID-XU4` (`Exynos5422`, `armv7l`): `make buildroot BOARD=odroid-xu4` 빌드 성공 (`out/odroid-xu4/buildroot/sdcard.img`, 336 MiB, `zImage` 8.3 MiB, `u-boot.bin` 544 KiB, `p1` `16 MiB` 정렬, `fw-hello` `armhf` 확인)
- [x] `ODROID-C2` (`hardkernel-odroidc2`) Yocto (`scarthgap`) 빌드 성공 (`meta-meson` `524ab040...`, `meta-plat-common` 수정 0줄, `out/odroid-c2/yocto/sdcard.img` 247 MiB, `fitImage` 11 MiB, `fw-hello cortexa53 1.0-r0` 확인; 2차 재빌드 `4m 51s`, `sstate` 4,094 히트)
- [ ] `ODROID-XU4` 실기용 Hardkernel 서명 `BL1/BL2/TZSW` fusing 연동 및 UART(`ttySAC2`) 부팅 검증
- [ ] `ODROID-XU4` Yocto 진행 방식 결정 (`akuster/meta-odroid`에 `scarthgap` 브랜치 없음 — `kirkstone`/`styhead` 별도 구성 또는 호환 포크 검토)
- [x] `ODROID-C1` (`S805`, `armv7l`): `make buildroot BOARD=odroid-c1` 빌드 성공 (`out/odroid-c1/buildroot/sdcard.img`, 336 MiB, `zImage` 12 MiB, `meson8b-odroidc1.dtb` 22 KiB, `p1` `16 MiB` 정렬, `fw-hello` `ELF 32-bit armel` 확인)
- [ ] `ODROID-C1` 실기용 Hardkernel S805 `BL1 + U-Boot` fusing 연동 및 UART(`ttyAML0`) 부팅 검증 *(참고: 현재 `gnueabi` `/lib/ld-linux.so.3`로 빌드됨 — 필요 시 `BR2_ARM_EABIHF` 강제 점검)*

### C. 선택 / 후속 확장
- [ ] **CIP `6.12` + Yocto 6.0 (`Wrynose`) 전환 및 자동화 테스트**: 사전 감사([SW_플랫폼_통합.md](SW_플랫폼_통합.md)) 및 단계별 전환·`smoke-test.sh` 전략([migration_strategy.md](migration_strategy.md)) 반영
- [ ] (선택) RPi 3 Ethernet SSH 접속·DHCP IP 확인, Wi-Fi 설정 추가
- [ ] Phase A 정책 4가지 확정 ([soc_platform_review.md](soc_platform_review.md) §6) → `manifests/matrix.yaml` · `manifest.json` · `plat-bootctl`
- [ ] Phase 3 **Ubuntu** (`mmdebstrap` / Ubuntu Base 24.04 LTS arm64 + `.deb`)
- [ ] Phase 4 **Android** (`android-ab-dynamic-v1`, 2 GB+ SoC / 별도 빌드 서버 확보 후)

---

## 5. 최근 Git 커밋 이력

- `7f9a8cb` `fix(ota): resolve RPi 3 A/B boot, fw_env.config, and rollback issues`
- `3c15bd3` `docs: add Phase 2.5 U-Boot A/B + Recovery + RAUC build summary`
- `c8caf74` `docs: cross-link SW_플랫폼_통합.md and migration_strategy.md in plan and review`
- `7fe97a0` `docs: record RPi 4B Yocto sstate rebuild and sync progress`
- `36fe343` `feat(rpi4): complete RPi 4B Buildroot + Yocto (scarthgap) builds and docs`
- `affa010` `feat(ota): finalize Phase 2.5 RPi 3 A/B + Recovery + RAUC build and verification`
- `e4f93ca` `docs: add CIP 6.12 & Yocto 6.0 review, migration/integration docs, and sync plan/progress`
- `755d3a3` `feat(platform): add Phase 2.5 RPi 3 A/B + Recovery + RAUC and RPi 4B targets`
- `4f6d7d0` `docs: record ODROID-C2 Yocto 2nd rebuild and sync plan/progress`
- `96aa5e5` `feat(yocto): add ODROID-C2 (meta-meson scarthgap) reusing meta-plat-common unchanged`
- `f587ad3` `feat(odroid-c1): complete first mainline meson8b Buildroot build with 16M-aligned layout`
- `4da5d0f` `feat(odroid-xu4): complete first 32-bit armhf Buildroot build with U-Boot 2025.01 and 16M-aligned layout`
- `81c80c4` `feat(odroid-c2): complete Buildroot build with Amlogic BL1/BL2/FIP, U-Boot 2025.01, and 16M-aligned layout`
- `5d08f62` `docs: expand Phase A with detailed ODROID Buildroot and Yocto build plan`
- `56671f9` `docs: rename status.md to progress.md and align plan paths`
