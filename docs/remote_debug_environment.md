# 원격 개발·디버깅 및 Edge AI 환경 구성도

기준 저장소: [`bf109up-dev/rpi`](https://github.com/bf109up-dev/rpi) (로컬 경로: `/home/yang/work/agy/rpi`)

---

## 1. 전체 시스템 아키텍처

![전체 시스템 아키텍처 도식도](images/remote_debug_architecture.jpg)

---

## 2. 장비별 연결 및 역할

| 기준 장비 | 연결 대상 / 인터페이스 | 역할 및 비고 |
| :--- | :--- | :--- |
| **T14** | 공유기 (`Wi-Fi / Ethernet`), 스마트 플러그 (`API / HTTP`) | Active Project, 코드 수정, Docker 빌드, Antigravity 실행 (`~/.ssh/config`에 `Host t440s` 키 인증) |
| **T440s** | 공유기 (`LAN`), **RPi 3 / RPi 4 / Other Target** (`UART 연결선`, `115200bps`) | **`Debug Gateway / Test Bench`** 중심 허브 (`sshd`, UART 로거, 배포/리셋 스크립트, 절전 해제 필수) |
| **RPi 3 / RPi 4 / Other** | 공유기 (`eth0`), **Coral USB**·**USB Cam** (USB 직결), **5V 어댑터** | 멀티 타겟 보드 (`RPi 3`: `19a33e3` 실기 UART 검증 완료 / `RPi 4`·기타 보드 확장 가능) |
| **Google Coral USB** | RPi 3 / 4 USB 포트 직결 *(RPi 4는 USB 3.0 권장)* | 실시간 INT8 비전 추론 가속 (`SSD MobileNet v2`, `YOLOv5n 320x320` 등 / VLM 불가) |
| **USB Cam** | RPi 3 / 4 USB 포트 직결 | UVC(`/dev/video0`) 영상 입력 (MJPEG 포맷 권장) |
| **스마트 플러그** | 공유기 (`API / HTTP`) → RPi 5V 어댑터 | 먹통 시 강제 전원 리셋 (`reboot` 실패 시에만 사용 / AIPM 또는 `Shelly Plug S Gen3`) |

> [!WARNING]
> **하드웨어 주의사항**
> - **전원 확인**: Coral USB와 USB Cam을 RPi에 직결하므로, 충분한 정격의 **5V/2.5A~3A 어댑터**를 사용하고 구동 중 저전압/스로틀링(`vcgencmd get_throttled`)을 확인하세요.
> - **USB 대역폭 (RPi 3)**: RPi 3는 USB 2.0 버스를 이더넷과 공유하므로 카메라는 **MJPEG 640×480 @ 15~30fps**부터 시작하세요.

---

## 3. 원격 빌드·배포·디버깅 자동화 흐름

```mermaid
sequenceDiagram
    participant T14 as T14 (Antigravity)
    participant T440 as T440s (게이트웨이)
    participant RPI as RPi 3 / 4 (타겟)
    participant PLUG as 스마트 플러그

    T14->>T14: 코드 수정 및 Docker 크로스 빌드
    T14->>T440: rsync로 바이너리 / 펌웨어 전송
    T440->>RPI: SSH로 파일 배포 및 앱 재시작 (또는 커널 갱신)
    T14->>T440: tail -n 200 ~/logs/rpi3-uart.log 조회
    alt 정상 부팅 및 응답 있음
        T440-->>T14: 부팅 / 추론 FPS / 로그 반환
    else 커널 패닉 / SSH 먹통
        T14->>PLUG: 전원 OFF -> 5초 대기 -> ON
        PLUG-->>RPI: 강제 재부팅
        T14->>T440: UART 부팅 로그 재확인
    end
```

---

## 4. 향후 확장 옵션 (필요 시)

- **RPi 4 업그레이드**: USB 3.0 × 2 분리 + GbE 분리 + Cortex-A72 + RAM 2/4/8 GB → `YOLOv5s` 및 웹 스트리밍 여유 확보
- **VLM 연동 (하이브리드)**:
  - 상시 감지: **RPi + Coral** (실시간 YOLO/MobileNet)
  - 이벤트 해석: 스냅샷 1장만 **T14 로컬 경량 VLM**(`ollama`) 또는 **클라우드 VLM API**로 전달

---

## 5. 초기 세팅 체크리스트

- [ ] Antigravity **Projects**에 `/home/yang/work/agy/rpi` 등록
- [ ] T440s에 Linux / `sshd` / 절전 해제 및 T14 → T440s SSH 키 인증 설정
- [ ] T440s USB-to-TTL (`3.3V`) 연결 및 `rpi3-uart.log` 상시 로깅 `systemd` 서비스 등록
- [ ] RPi 3 `eth0` 유선 LAN 연결 및 DHCP IP / SSH 접속 확인
- [ ] (선택) SmartThings 앱에 AIPM(`서버 기타`) 연동 후 T14 `~/.config/smartthings/env` 토큰 저장 (`chmod 600`)
- [ ] `common/apps/coral-cam/` (V4L2 + `libedgetpu`) 및 Buildroot/Yocto 패키지 추가
