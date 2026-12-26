# ODROID-C1 (`Amlogic S805`, `armv7l / armhf`)

- **UART**: `ttyAML0` (115200 8N1)
- **RAM**: 1 GB (**Buildroot 전용 정책** — Yocto `scarthgap` 제외 권장)
- **파티션 오프셋**: `p1` = `16M` 시작 (`0..16M`은 Amlogic S805 `BL1 + U-Boot` raw fusing 영역으로 예약)
- **빌드 명령**: `make buildroot BOARD=odroid-c1`
- **산출물 경로**: `out/odroid-c1/buildroot/`

> [!NOTE]
> 본 스캐폴드는 빌드 직전 준비 단계입니다. 구형 legacy 3.10 커널 대신 mainline `meson8b` 헤드리스 구성을 우선 검토하며, 실기 부팅 전 `BL1 + U-Boot` raw fusing 바이너리/스크립트 및 `boot.scr` 연동이 필요합니다.
