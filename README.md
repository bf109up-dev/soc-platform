# SoC Platform Multi-Target Firmware Project (`soc-platform`)

다중 보드(**Raspberry Pi 3B/3B+, RPi 4B, ODROID-C2, ODROID-XU4, ODROID-C1**)와 다중 OS(**Buildroot `2025.02.x`**, **Yocto `scarthgap`**, 향후 **Ubuntu / Android**)를 단일 저장소에서 빌드·검증하는 공용 임베디드 펌웨어 플랫폼입니다.

## 주요 문서

- [docs/progress.md](docs/progress.md) — 보드 × OS × 기능 진행 현황판 및 체크리스트
- [docs/implementation_plan.md](docs/implementation_plan.md) — 아키텍처, 파티션/OTA 구조, 단계별 로드맵
- [docs/build_log.md](docs/build_log.md) — 보드/타겟별 빌드 소요 시간 및 트러블슈팅 로그
- [docs/ota_ab_recovery_architecture.md](docs/ota_ab_recovery_architecture.md) — RPi 3 · ODROID 공용 `U-Boot + A/B + Recovery + RAUC` 구조, 설계 및 빌드 검증 정리
- [docs/soc_platform_review.md](docs/soc_platform_review.md) — 다중 SoC/OS 확장 아키텍처 및 `linux-6.12-cip` / Yocto 6.0 (`Wrynose`) 검토
- [docs/SW_플랫폼_통합.md](docs/SW_%ED%94%8C%EB%9E%AB%ED%8F%BC_%ED%86%B5%ED%95%A9.md) / [docs/migration_strategy.md](docs/migration_strategy.md) — `6.12-cip` + `Wrynose` 사전 감사 및 단계별 전환·테스트 전략
- [docs/remote_debug_environment.md](docs/remote_debug_environment.md) — 원격 디버그(`T14 → T440s → 보드 + 스마트 플러그`) 및 Edge AI 구성

## 디렉토리 구조

- `common/`: OS·SoC 독립 공통 자산 (`apps/fw-hello`, `ota/`, `dts/`, `rootfs-common/`)
- `targets/buildroot/`: `BR2_EXTERNAL` 기반 Buildroot 타겟 (`rpi3`, `rpi4`, `odroid-c2`, `odroid-xu4`, `odroid-c1`, `rpi3-ab`, `rpi3-recovery`)
- `targets/yocto/`: `kas` + `meta-plat-common` / `meta-plat-bsp-rpi` / `meta-plat-bsp-amlogic` / `meta-plat-ota`
- `targets/ubuntu/`: (확장 예정) Ubuntu Base 타겟
- `targets/android/`: (확장 예정) AOSP 타겟
- `docker/`: 타겟별 재현 가능한 Docker 빌드 환경 (`buildroot.Dockerfile`, `yocto.Dockerfile`)
- `scripts/`: `check-host.sh`, `flash.sh`, `qemu.sh`, `serial.sh`, `log-build.sh`, `build-ota-image.sh`
- `cache/`: (`.gitignore`) 공유 다운로드/빌드 캐시 (`dl/`, `sstate/`, `ccache/`)
- `out/`: (`.gitignore`) 최종 산출물 (`out/<board>/<os>/`, `out/ota/`, `out/logs/`, `out/build-history.tsv`)

## 빠른 시작

지원 `BOARD`: `rpi3` *(기본값)*, `rpi4`, `odroid-c2`, `odroid-xu4`, `odroid-c1`

```bash
# 1. 호스트 환경 점검
make check-host

# 2. Buildroot / Yocto 빌드 (Docker 기반, BOARD 지정 가능)
make buildroot BOARD=rpi3
make yocto BOARD=rpi3
make buildroot BOARD=odroid-c2
make yocto BOARD=rpi4

# 3. QEMU (raspi3b) 사전 부팅 테스트
make qemu-buildroot
make qemu-yocto

# 4. Phase 2.5 RPi 3 A/B + Recovery + RAUC 통합 이미지 빌드 -> out/ota/
make ota
# (개별 단계: make ota-buildroot-ab / ota-recovery / ota-yocto / ota-image)

# 5. SD 카드 플래싱 (디바이스 경로 확인 필수!)
make flash TARGET_IMG=out/rpi3/buildroot/sdcard.img DEVICE=/dev/sdX

# 6. UART 시리얼 콘솔 접속 (115200 8N1)
make serial SERIAL_PORT=/dev/ttyUSB0
```

## 기본 로그인 / 네트워크

- **콘솔**: UART 시리얼 (`115200 8N1` — RPi: `serial0`/`ttyAMA0`, C2/C1: `ttyAML0`, XU4: `ttySAC2`) + SSH (`dropbear`)
- **네트워크**: 유선 Ethernet (`eth0`, DHCP)
- **샘플 앱**: 부팅 후 `fw-hello` 명령으로 OS/커널/부트 슬롯/메모리 정보 확인
