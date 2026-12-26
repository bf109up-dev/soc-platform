# Common Configs

보드/SoC 종속 부트 설정(`config.txt`, `cmdline.txt`, U-Boot `boot.cmd` 등)은 `common/configs/`에 두지 않고 각 보드 디렉토리로 분리합니다.

- Raspberry Pi 3: `targets/buildroot/external/board/rpi3/boot/`
- ODROID (`C2` / `XU4` / `C1`): `targets/buildroot/external/board/<board>/`
