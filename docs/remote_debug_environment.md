# 원격 개발·디버깅 및 Edge AI 환경 구성도

기준 저장소: [`bf109up-dev/soc-platform`](https://github.com/bf109up-dev/soc-platform) (로컬 경로: `/home/yang/work/agy/soc-platform`)

---

## 1. 전체 시스템 아키텍처

![전체 시스템 아키텍처 도식도](images/remote_debug_architecture.jpg)

---

## 2. 장비별 연결 및 역할

| 기준 장비 | 연결 대상 / 인터페이스 | 역할 및 비고 |
| :--- | :--- | :--- |
| **T14** | 공유기 (`Wi-Fi / Ethernet`), 스마트 플러그 (`API / HTTP`) | Active Project, 코드 수정, Docker 빌드, Antigravity 실행 (`~/.ssh/config`에 `Host t440s` 키 인증) |
| **T440s** | 공유기 (`LAN`), **RPi 3 / RPi 4 / Other Target** (`UART 연결선`, `115200bps`) | **`Debug Gateway / Test Bench`** 중심 허브 (`sshd`, UART 로거, 배포/리셋 스크립트, 절전 해제 필수) |
| **RPi 3 / RPi 4 / ODROID (`C2`/`XU4`/`C1`) / Other** | 공유기 (`eth0`), **Coral USB**·**USB Cam** (USB 직결), **5V 어댑터** | 멀티 보드 테스트 대상 (`RPi 3`: Buildroot/Yocto 실기 UART 검증 + Phase 2.5 OTA 빌드 완료 / `RPi 4B`·`ODROID C2·XU4·C1` 빌드 완료·실기 대기) |
| **Google Coral USB** | RPi 3 / 4 USB 포트 직결 *(RPi 4는 USB 3.0 권장)* | 실시간 INT8 비전 추론 가속 (`SSD MobileNet v2`, `YOLOv5n 320x320` 등 / VLM 불가) |
| **USB Cam** | RPi 3 / 4 USB 포트 직결 | UVC(`/dev/video0`) 영상 입력 (MJPEG 포맷 권장) |
| **스마트 플러그** | 공유기 (`API / HTTP`) → RPi 5V 어댑터 | 먹통 시 강제 전원 리셋 (`reboot` 실패 시에만 사용 / AIPM 또는 `Shelly Plug S Gen3`) |

> [!WARNING]
> **하드웨어 주의사항**
> - **전원 확인**: Coral USB와 USB Cam을 RPi에 직결하므로, 충분한 정격의 **5V/2.5A~3A 어댑터**를 사용하고 구동 중 저전압/스로틀링(`vcgencmd get_throttled`)을 확인하세요.
> - **USB 대역폭 (RPi 3)**: RPi 3는 USB 2.0 버스를 이더넷과 공유하므로 카메라는 **MJPEG 640×480 @ 15~30fps**부터 시작하세요.

---

## 3. 기본 파티션 및 업데이트 구조 (`U-Boot + A/B + Recovery`)

개발·원격 운영의 기본 SD/eMMC 구조로 **A/B 슬롯 + 읽기 전용 Recovery + 공유 Data**를 사용합니다. (`p1` boot 파티션은 업데이트 시 건드리지 않고 고정 유지하며, **ODROID 등 raw `BL1/BL2/FIP` 영역과 충돌하지 않도록 `p1` 시작 오프셋은 `16 MiB` 이상으로 정렬**합니다.)

| 보드 / 계열 | 부트로더 / 비고 | UART 콘솔 |
| :--- | :--- | :--- |
| **RPi 3** (`BCM2710`) | `bootcode.bin` → `start.elf` → `U-Boot` (`p1` FAT32 고정) | `serial0` / `ttyAMA0` (115200) |
| **ODROID-C2** (`S905`) | Amlogic `BL1/BL2/FIP` (raw offset) → `U-Boot` | `ttyAML0` (115200) |
| **ODROID-XU4** (`Exynos5422`) | Samsung `BL1/BL2/TZSW` (raw offset) → `U-Boot` (`armv7l`) | `ttySAC2` (115200) |
| **ODROID-C1** (`S805`) | Amlogic `BL1` + `U-Boot` (raw offset, `armv7l`) | `ttyAML0` (115200) |
| **향후 i.MX / Rockchip / Qualcomm** | `uuu` / `rkdeveloptool` / `UEFI(ABL)+qdl` (사용자 공간은 `plat-bootctl` 공통 계약 사용) | 보드별 `board.yaml` 분리 |

```text
┌──────────────┬──────────────┬──────────────┬───────────────────┬──────────────┐
│ p1: boot     │ p2: rootfs_A │ p3: rootfs_B │ p4: recovery (RO) │ p5: data     │
│ FAT32 (64MB) │ ext4         │ ext4         │ Buildroot 최소 OS │ ext4 (나머지) │
│ U-Boot       │ 슬롯 A       │ 슬롯 B       │ SSH + dd + rauc   │ 설정/모델/로그│
└──────────────┴──────────────┴──────────────┴───────────────────┴──────────────┘
```

| 단계 | 동작 | 진입 조건 |
| :--- | :--- | :--- |
| **1. 평소 업데이트** | 실행 중이지 않은 슬롯(`A ↔ B`)에 `.raucb`/`.swu` 기록 후 전환 | `T14` → `T440s` → `RPi` OTA 배포 |
| **2. 자동 롤백** | `boot_left` 카운트 소진 시 이전 슬롯(`A ↔ B`)으로 자동 복귀 | 새 슬롯 부팅 실패 / 커널 패닉 |
| **3. Recovery 복구** | `p4 (recovery, RO)`로 부팅 후 `T440s` SSH/UART로 `p2`/`p3` 재플래싱 | `A`/`B` 모두 실패, `fw_setenv boot_target recovery`, 또는 UART `run boot_recovery` |

> [!TIP]
> - **`p4 (recovery)`**는 경량 **Buildroot Read-Only** 이미지(`dropbear` SSH + `dhcpcd` + `dd` + `rauc` + `u-boot-tools` + `fw-hello`, 현 RPi 3 기준 `160 MiB` ext4 / `256 MiB` 파티션)로 고정해 두어, 별도 `SD-MUX` 장비 없이도 원격 복구 및 `Buildroot ↔ Yocto` 슬롯 전환이 가능합니다.
> - **외부 원격 접속(선택)**: 집 밖에서 접속할 때는 공유기 포트를 여는 대신 **`DS220+`에 Tailscale**을 올려 중계 서버로 활용할 수 있습니다.

---

## 4. 원격 빌드·배포·디버깅 자동화 흐름

```mermaid
sequenceDiagram
    participant T14 as T14 (Antigravity)
    participant T440 as T440s (게이트웨이)
    participant RPI as RPi 3 / 4 (U-Boot + A/B + Recovery)
    participant PLUG as 스마트 플러그

    T14->>T14: 코드 수정 및 Docker 빌드 (앱 또는 A/B 번들)
    T14->>T440: rsync로 바이너리 / 업데이트 번들 전송
    T440->>RPI: SSH로 비활성 슬롯(A↔B) 설치 및 reboot
    T14->>T440: tail -n 200 ~/logs/rpi3-uart.log 조회
    alt 새 슬롯 부팅 성공
        RPI-->>T440: 정상 기동 확인 -> mark-good 확정
    else 새 슬롯 부팅 실패
        RPI-->>RPI: U-Boot 자동 롤백 (이전 슬롯) 또는 Recovery 부팅
        T14->>PLUG: 먹통 시에만 전원 OFF -> 5초 대기 -> ON
        PLUG-->>RPI: 강제 재부팅
        T14->>T440: UART 로그 재확인 / Recovery 원격 복구
    end
```

---

## 5. 향후 확장 옵션 (필요 시)

- **RPi 4 업그레이드**: USB 3.0 × 2 분리 + GbE 분리 + Cortex-A72 + RAM 2/4/8 GB → `YOLOv5s` 및 웹 스트리밍 여유 확보
- **VLM 연동 (하이브리드)**:
  - 상시 감지: **RPi + Coral** (실시간 YOLO/MobileNet)
  - 이벤트 해석: 스냅샷 1장만 **T14 로컬 경량 VLM**(`ollama`) 또는 **클라우드 VLM API**로 전달

---

## 6. 초기 세팅 체크리스트

- [ ] Antigravity **Projects**에 `/home/yang/work/agy/soc-platform` 등록
- [ ] T440s에 Linux / `sshd` / 절전 해제 및 T14 → T440s SSH 키 인증 설정
- [ ] T440s USB-to-TTL 연결 및 보드별 UART 상시 로깅 `systemd` 서비스 등록 (`rpi3`, `odroid-c2`, `odroid-xu4`, `odroid-c1`)
- [x] **`U-Boot + A/B + Recovery` (`p1`~`p5`, `p1` `16 MiB+` 정렬)** 파티션 레이아웃 및 `p4 (recovery)` Read-Only Buildroot 이미지 구성 (RPi 3 빌드·검증 완료, 실기 테스트 대기)
- [ ] RPi 3 `eth0` 유선 LAN 연결 및 DHCP IP / SSH 접속 확인
- [ ] (선택) SmartThings 앱에 AIPM(`서버 기타`) 연동 후 T14 `~/.config/smartthings/env` 토큰 저장 (`chmod 600`)
- [ ] `common/apps/coral-cam/` (V4L2 + `libedgetpu`) 및 Buildroot/Yocto 패키지 추가
