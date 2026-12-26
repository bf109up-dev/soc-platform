# ODROID-C2 (`Amlogic S905`, `aarch64`)

- **UART**: `ttyAML0` (115200 8N1)
- **파티션 오프셋**: `p1` = `16M` 시작 (`0..16M`은 Amlogic `BL1/BL2/FIP + U-Boot` raw fusing 영역으로 예약)
- **빌드 명령**: `make buildroot BOARD=odroid-c2`
- **산출물 경로**: `out/odroid-c2/buildroot/`

> [!NOTE]
> 본 스캐폴드는 빌드 직전 준비 단계입니다. 실기 부팅 전 `BL1/BL2/FIP + U-Boot` raw fusing 바이너리/스크립트(`sd_fusing.sh`) 및 `boot.scr` 연동이 필요합니다.
