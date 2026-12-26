# ODROID-XU4 (`Samsung Exynos5422`, `armv7l / armhf`)

- **UART**: `ttySAC2` (115200 8N1)
- **파티션 오프셋**: `p1` = `16M` 시작 (`0..16M`은 Samsung `BL1/BL2/TZSW + U-Boot` raw fusing 영역으로 예약)
- **빌드 명령**: `make buildroot BOARD=odroid-xu4`
- **산출물 경로**: `out/odroid-xu4/buildroot/`

> [!NOTE]
> 본 스캐폴드는 빌드 직전 준비 단계입니다. 실기 부팅 전 Hardkernel 서명 `BL1/BL2/TZSW + U-Boot` raw fusing 바이너리/스크립트 및 `boot.scr` 연동이 필요합니다.
