# 마이그레이션 전략 (`linux-6.12-cip` + Yocto 6.0 `Wrynose`)

> 작성일: 2026-12-27  
> 연관 문서: [SW_플랫폼_통합.md](SW_플랫폼_통합.md) (사전 감사 상세) · [soc_platform_review.md](soc_platform_review.md) §7  
> 대상 보드: `RPi 3B/3B+` (`BCM2710`), `RPi 4B` (`BCM2711`), `ODROID-C2` (`S905`), `ODROID-XU4` (`Exynos5422`), `ODROID-C1` (`S805`)

---

## 1. 핵심 원칙

1. **빅뱅(동시) 전환 금지**: `linux-6.12-cip` + `Yocto 6.0 (Wrynose)` + 실기 미검증 보드를 한꺼번에 올리지 않고, **원인 분리가 가능한 단계**로 쪼개서 전환합니다.
2. **기준선 고정 + Diff 기반 검증**: 매번 전수 수동 테스트를 반복하는 대신, **검증된 기준선(권장 플랫폼) 스냅샷과 새 조합의 차이(`diff`)**만 빠르게 탐지합니다.
3. **벤더 원본 레포 상시 유지(레퍼런스화)**: SoC 벤더가 배포하는 원본 소프트웨어/BSP 레포를 읽기 전용 "정답지"로 유지하여 드라이버·DTS·오버레이 갭과 회귀 원인을 즉시 대조합니다.
4. **캐시·브랜치 분리**: `scarthgap`과 `wrynose`는 `sstate` 캐시가 호환되지 않으므로 디렉토리와 브랜치를 철저히 분리합니다.

---

## 2. 리스크가 집중되는 3대 구간

| 구분 | 위험도 | 핵심 이유 |
| :--- | :---: | :--- |
| **1. RPi 3/4의 메인라인 `6.12-cip` 전환** | **고** | `bcm2710`→`bcm2837` DTB 이름 차이, `dtoverlay=disable-bt`/오버레이 불일치, RPi 4 `PCIe/VL805 USB3`·`armstub8-gic` 연동 |
| **2. Yocto `scarthgap` → `Wrynose` 호환 단절** | **중~고** | 단일 `poky` 리포 분리(`openembedded-core` + `meta-yocto`), `UNPACKDIR`, `debug-tweaks` 제거, `meta-rauc` `/usr/lib/rauc` 이동, `meta-meson` `kernel-fitimage` 제거 |
| **3. `ODROID-XU4` Yocto 레이어 부재** | **최고** | `akuster/meta-odroid` 아카이브(유지보수 종료) → 자체 최소 레이어(`meta-plat-bsp-odroid`) 신규 작성 필수 |

> 상대적으로 **리스크가 낮은 구간**: `ODROID-C2/XU4/C1` Buildroot는 이미 `6.12.123` 기반이며, `fw-hello` (`C11`)와 `rauc-kernel.fragment`는 GCC 15.2 / `6.12-cip` 호환 이슈가 거의 없습니다.

---

## 3. 단계별 마이그레이션 로드맵

```mermaid
flowchart LR
    S0["0단계: 기준선 잠금<br/>(RPi 3 A/B, ODROID-C2 실기)"]
    S1["1단계: Wrynose 병행 검증<br/>(RPi 3/4, 커널은 기존 유지)"]
    S2["2단계: 6.12-cip — ODROID-C2<br/>(BR/Yocto 통일, Image+boot.scr)"]
    S3["3단계: 6.12-cip — RPi 3/4<br/>(P0→P1 드라이버 Diff 검증)"]
    S4["4단계: ODROID-XU4 Yocto<br/>(자체 최소 레이어) & C1 armhf 수정"]

    S0 --> S1 --> S2 --> S3 --> S4
```

| 단계 | 작업 범위 | 완료 기준 (Gate) |
| :--- | :--- | :--- |
| **0단계: 기준선 고정** | Phase 2.5 RPi 3 A/B 및 `ODROID-C2` 기존 빌드 실기 부팅 확인, git 태그(`baseline-scarthgap-6.6`), 기준선 스냅샷 저장 | 보드별 `baseline-<board>-<os>.txt` 확보 |
| **1단계: `Wrynose` 선행 병행 검증** | `scarthgap` 유지 상태에서 `exp/wrynose` 브랜치 + `kas/base/wrynose.yml` + `cache/sstate-wrynose`로 `RPi 3/4`만 빌드 *(커널은 기존 `linux-raspberrypi` 유지)* | `UNPACKDIR`, `debug-tweaks`, `/usr/lib/rauc`, `poky` 분리 통과 + `smoke-test.sh` diff 통과 |
| **2단계: `6.12-cip` (`ODROID-C2`)** | `meta-plat-common/recipes-kernel/linux/linux-cip_6.12.bb` 신설, `meta-meson` `fitImage`→`Image`+`boot.scr` 우회, `boot.cmd` `PARTUUID` 검토 | BR/Yocto 동일 `6.12-cip` 부팅 + P0 통과 |
| **3단계: `6.12-cip` (`RPi 3B+/4B`)** | `bcm2837`/`bcm2711` DTB 및 오버레이/`config.txt` 계약 정리, `KERNEL_DEVICETREE:rpi`·`RPI_KERNEL_DEVICETREE_OVERLAYS = ""` 오버라이드 | P0(UART/ETH/SD/RAUC) → P1(Wi-Fi/USB3/I2C/SPI) diff 통과 |
| **4단계: `ODROID-XU4` & `C1`** | `XU4`용 자체 최소 `meta-plat-bsp-odroid` 검토/작성, `C1` Buildroot `armel`→`armhf` 수정(`BR2_ARM_ENABLE_VFP/NEON`) | `XU4` P0/P1(TMU/USB3) 통과, `C1` Buildroot 전용 유지 |

---

## 4. 레퍼런스(벤더 원본) 및 기준선 관리 전략

대용량 외부 소스를 `soc-platform` 저장소에 직접 커밋하지 않고, **가벼운 기준선 + 읽기 전용 벤더 원본 레포** 조합으로 관리합니다.

| 자산 | 관리 위치 / 방식 | 목적 |
| :--- | :--- | :--- |
| **플랫폼 기준선 태그/브랜치** | `baseline-scarthgap-6.6` 태그, 실험은 `exp/wrynose`, `exp/cip-6.12` | 언제든 검증된 상태로 롤백 및 회귀 대조 |
| **SoC 벤더 원본 레포 (읽기 전용)** | `.gitignore`된 `upstream/` 또는 `targets/yocto/repos/` (또는 커밋 SHA lockfile 고정)<br>예: `raspberrypi/linux` (`rpi-6.12.y`), `meta-raspberrypi`, `meta-meson`, Hardkernel 원본 | 메인라인 `6.12-cip`와 DTS/오버레이/defconfig `diff` 비교, 장애 시 "하드웨어/부트로더 vs 커널 갭" 원인 분리 |
| **기준선 스냅샷 텍스트** | `tests/baselines/baseline-<board>-<os>.txt` (repo 커밋) | 옛 이미지를 매번 다시 빌드하지 않고도 `diff` 비교 가능 |
| **빌드 캐시/출력 분리** | `cache/sstate-scarthgap` vs `cache/sstate-wrynose`, `out/<board>/<os>/` | `GCC 13.5 ↔ 15.2` 캐시 오염 방지 및 병행 빌드 |

---

## 5. 드라이버 테스트 매트릭스 (P0 / P1 / P2)

### P0 · 최소 생존 게이트 (모든 보드, 통과 전 다음 단계 금지)
- **UART 콘솔**: `ttyAMA0`/`ttyS0` (RPi), `ttyAML0` (C2/C1), `ttySAC2` (XU4)
- **Ethernet + DHCP + SSH**: `bcmgenet` / `smsc95xx` / `dwmac-meson8b` / `r8152`
- **저장소**: SD/eMMC 마운트, `mmcblk*` 안정성, `/data` rw 쓰기/삭제
- **공통 앱 / OTA**: `fw-hello`, `RAUC` (`dm-verity` / `squashfs` / `loop`, 해당 보드)

### P1 · 보드별 고위험 드라이버 (P0 통과 후 순차)
- **RPi 3B/3B+**: `brcmfmac` (Wi-Fi/BT), `i2c`/`spi`, `disable-bt` UART 핀먹스
- **RPi 4B**: `brcm-pcie` + `VL805` **USB3**, `armstub8-gic` 인터럽트, `brcmfmac` (43455), 열/스로틀링
- **ODROID-C2**: `meson-gx` `mmc`/Ethernet, 리부트 안정성
- **ODROID-XU4**: `big.LITTLE` 스케줄링, **`TMU` 열관리/팬**, `dwc3` USB3, eMMC
- **ODROID-C1**: `meson8b` `zImage` 로드/부트 주소, `armhf` ABI 전환 후 유저스페이스

### P2 · 후순위 항목 (헤드리스 기준 보류 가능)
- HDMI / GPU (`vc4`/`v3d`), 오디오, 카메라 (`libcamera`/CSI), BT 오디오

---

## 6. 자동화 테스트 전략 (`T14 → T440s → 보드 + 스마트 플러그`)

### 6-1. 3단계 게이트

1. **Tier 1 · 호스트 정적 검증 (매 커밋, <1분)**: `defconfig`/fragment, `dtbs`, `kas`/`layer.conf` 파싱(`bitbake -p`), `boot.cmd` (`mkimage`)
2. **Tier 2 · QEMU 자동 스모크 (<3분)**: `raspi3b` (RPi 3) / `virt` (타 보드 `RAUC`·유저스페이스) 부팅 → 로그인 → `fw-hello` → `dmesg` 치명 에러 검사
3. **Tier 3 · 실기 HIL 자동 스모크 (`T440s` + 스마트 플러그, 보드당 2~5분)**:
   - 전원 OFF/ON → UART `login:` 감지 → SSH로 `smoke-test.sh` 실행 → 결과를 JSON/텍스트로 수집 → **기준선과 `diff` 비교**

### 6-2. 공통 스모크 스크립트 (`smoke-test.sh`) 초안

Buildroot(BusyBox `/bin/sh`)와 Yocto(`systemd`) 양쪽에서 동일하게 동작하도록 POSIX `/bin/sh`로 작성합니다. (보드별 P1 점검은 `smoke-<board>.sh`로 분리)

```sh
#!/bin/sh
# smoke-test.sh - 타겟 보드 최소 생존(P0) + 기준선 비교용 스냅샷
set -u

OUT="${1:-/tmp/smoke-report.txt}"
FAIL=0

section() {
    echo ""
    echo "=== $1 ==="
}

check() {
    name="$1"
    shift
    if "$@" >/dev/null 2>&1; then
        echo "[PASS] $name"
    else
        echo "[FAIL] $name"
        FAIL=$((FAIL + 1))
    fi
}

{
    section "SYSTEM"
    echo "hostname: $(hostname)"
    grep -E '^(ID|VERSION_ID|PRETTY_NAME)=' /etc/os-release 2>/dev/null || true
    echo "kernel: $(uname -r) ($(uname -m))"
    cat /proc/cmdline

    section "MEMORY"
    free -m 2>/dev/null || grep -E '^(MemTotal|MemFree|MemAvailable):' /proc/meminfo

    section "STORAGE"
    df -h / /boot/firmware /data 2>/dev/null || df -h
    ls -1 /dev/mmcblk* 2>/dev/null | sort

    section "DEVICES"
    echo "-- network --"
    ip -o link show 2>/dev/null | awk -F': ' '{print $2}' | sort
    echo "-- buses/peripherals --"
    ls -1 /dev/i2c-* /dev/spidev* /dev/ttyAMA* /dev/ttyS* /dev/ttyAML* /dev/ttySAC* 2>/dev/null | sort
    echo "-- usb --"
    lsusb 2>/dev/null | sort || echo "(lsusb not installed)"
    echo "-- modules --"
    lsmod 2>/dev/null | awk 'NR>1 {print $1}' | sort || true

    section "CHECKS"
    check "fw-hello exists" command -v fw-hello
    check "eth0 link up" grep -q "up" /sys/class/net/eth0/operstate 2>/dev/null
    check "/data writable" sh -c 'touch /data/.smoke && rm -f /data/.smoke'
    check "no kernel panic/oops" sh -c '! dmesg | grep -qE "Kernel panic|Call Trace|Oops|BUG:"'

    if command -v rauc >/dev/null 2>&1; then
        section "RAUC"
        rauc status --output-format=readable 2>/dev/null || rauc status
    fi

    section "DMESG_ERR"
    dmesg -l err,crit,alert,emerg 2>/dev/null || \
        dmesg | grep -iE "error|fail|timed out|deferred" | head -n 50

    section "SUMMARY"
    echo "FAIL_COUNT=${FAIL}"
} > "$OUT"

cat "$OUT"
exit "$FAIL"
```

사용 예시:
```sh
diff -u tests/baselines/baseline-rpi3-yocto.txt new-rpi3-yocto.txt
```
