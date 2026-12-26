# Raspberry Pi 3 Multi-Target Firmware Project

Raspberry Pi 3B / 3B+ (64-bit `aarch64`, headless)용 멀티 타겟 펌웨어 프로젝트입니다.
우선 **Buildroot**와 **Yocto (`scarthgap`)** 두 가지 타겟을 구축하고, 추후 **Ubuntu**와 **Android**로 확장할 수 있도록 설계되어 있습니다.

상세 아키텍처와 요구사항은 [docs/implementation_plan.md](docs/implementation_plan.md), 원격 디버그 환경(`T14 → T440s → RPi`) 및 `A/B + Recovery` 구성은 [docs/remote_debug_environment.md](docs/remote_debug_environment.md)를 참고하세요.

## 디렉토리 구조

- `common/`: OS 독립적 공통 자산 (`apps/fw-hello`, `dts/`, `configs/`, `rootfs-common/`)
- `targets/buildroot/`: `BR2_EXTERNAL` 기반 Buildroot 타겟
- `targets/yocto/`: `kas` + `meta-rpi-fw` 기반 Yocto 타겟
- `targets/ubuntu/`: (확장 예정) Ubuntu Base 타겟
- `targets/android/`: (확장 예정) AOSP/`raspberry-vanilla` 타겟
- `docker/`: 타겟별 재현 가능한 Docker 빌드 환경
- `scripts/`: `check-host.sh`, `flash.sh`, `qemu.sh`, `serial.sh`
- `cache/`: (`.gitignore`) 공유 다운로드/빌드 캐시 (`dl/`, `sstate/`, `ccache/`)
- `out/`: (`.gitignore`) 최종 산출물 (`buildroot/`, `yocto/`)

## 빠른 시작

```bash
# 1. 호스트 환경 점검
make check-host

# 2. Buildroot 빌드 (Docker 기반)
make buildroot

# 3. QEMU (raspi3b) 사전 부팅 테스트
make qemu-buildroot

# 4. Yocto 빌드 (Docker + kas 기반)
make yocto

# 5. Yocto QEMU 테스트
make qemu-yocto

# 6. SD 카드 플래싱 (디바이스 경로 확인 필수!)
make flash TARGET_IMG=out/buildroot/sdcard.img DEVICE=/dev/sdX

# 7. UART 시리얼 콘솔 접속 (115200 8N1)
make serial SERIAL_PORT=/dev/ttyUSB0
```

## 기본 로그인 / 네트워크

- **아키텍처**: `aarch64` (RPi 3B / 3B+ 공용)
- **콘솔**: UART 시리얼 (`115200 8N1`, `ttyAMA0`/`ttyS0`) + SSH
- **네트워크**: 유선 Ethernet (`eth0`, DHCP)
- **샘플 앱**: 부팅 후 `fw-hello` 명령으로 OS/커널/메모리 정보 확인
