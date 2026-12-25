# Raspberry Pi 3 펌웨어 빌드 로그 및 이슈 기록

프로젝트의 타겟별 빌드 이력, 단계별 소요 시간, 발생한 문제와 해결 방법을 기록하는 문서입니다.

- 원본 상세 로그: [out/buildroot.log](../out/buildroot.log), `out/yocto.log`
- 자동 누적 타임스탬프 기록(향후 빌드): `out/build-history.tsv`

---

## 1. Buildroot (`rpi3_fw_defconfig`, `aarch64`)

### 빌드 이력 및 소요 시간

| 회차 | 시작 (KST) | 종료 (KST) | 소요 시간 | 결과 | 비고 / 핵심 이벤트 |
| --- | --- | --- | --- | --- | --- |
| **1차** | 2026-12-25 20:13:58 | 2026-12-25 20:24:25 | **10m 27s** | ❌ 실패 (`exit 2`) | Docker 이미지 생성 + Buildroot `2025.02.x` 클론 + 호스트 패키지 빌드 완료 후, `linux-headers-custom` 다운로드 404 |
| **2차** | 2026-12-25 20:24:51 | 2026-12-25 20:27:43 | **2m 52s** | ❌ 실패 (`exit 2`) | 커널 커밋 수정 후 증분 재빌드 시도 → `glibc` configure 실패 (기존 uClibc `output/` 혼재) |
| **3차** | 2026-12-25 ~20:28 | *(진행 중)* | *(측정 중)* | 🔄 진행 중 | `cache/dl/` 유지 + `targets/buildroot/output/` 초기화 후 클린 재빌드 (컨테이너 `35a4f6ba2a2b`) |

> **참고**: 1차 시도의 Docker 이미지 빌드 및 Buildroot 클론 시간은 이후 회차에서 캐시 재사용됩니다.

### 발생한 문제점 및 조치 내역

#### 이슈 #1: `linux-headers-custom` 다운로드 실패 (`404 Not Found`)
- **발생 시점**: 1차 빌드 (2026-12-25 20:24:22 KST)
- **증상**:
  ```text
  https://github.com/raspberrypi/linux/archive/1.20241126/linux-1.20241126.tar.gz
  ERROR 404: Not Found.
  make: *** [package/pkg-generic.mk:179: .../linux-headers-custom/.stamp_downloaded] Error 1
  ```
- **원인**: `targets/buildroot/external/configs/rpi3_fw_defconfig`에 존재하지 않는 `raspberrypi/linux` 태그(`1.20241126`)가 지정됨.
- **조치**: Buildroot 공식 `upstream/buildroot/configs/raspberrypi3_64_defconfig`의 검증된 6.6 커널 커밋(`576cc10e1ed50a9eacffc7a05c796051d7343ea4`)으로 교체하고, `BR2_PACKAGE_HOST_LINUX_HEADERS_CUSTOM_6_6=y`, `BR2_GLOBAL_PATCH_DIR="board/raspberrypi/patches"`, `BR2_TOOLCHAIN_BUILDROOT_CXX=y`를 반영.

#### 이슈 #2: `glibc` configure 실패 (`cannot compute suffix of object files: cannot compile`)
- **발생 시점**: 2차 빌드 (2026-12-25 20:27:43 KST)
- **증상**:
  ```text
  configure: error: cannot compute suffix of object files: cannot compile
  make: *** [package/pkg-generic.mk:263: .../glibc-2.41-.../.stamp_configured] Error 1
  ```
- **원인**: 1차 시도는 `uClibc` (`aarch64-buildroot-linux-uclibc`) 툴체인으로 빌드되었고, 2차 시도는 `BR2_PACKAGE_HOST_LINUX_HEADERS_CUSTOM_6_6=y` 적용과 함께 `glibc` (`aarch64-buildroot-linux-gnu`)로 전환되었으나, 동일한 `targets/buildroot/output/` 디렉토리를 재사용해 툴체인 산출물이 혼재됨.
- **조치**: 다운로드 캐시(`cache/dl/`)는 유지하고 `targets/buildroot/output/`만 비운 뒤 클린 재빌드 수행.

#### 참고 경고 (오류 아님)
- **메시지**: `libext2fs.dvi Error 127 (ignored)`, `install-doc-libs Error 1 (ignored)`
- **설명**: Buildroot 호스트 `e2fsprogs` 문서(DVI/texinfo) 생성 도구가 Docker 최소 이미지에 없어 문서 빌드만 건너뛴 정상 무시 경고.

---

## 2. Yocto (`scarthgap`, `raspberrypi3-64`)

*(Buildroot 완료 후 빌드 예정)*

| 회차 | 시작 (KST) | 종료 (KST) | 소요 시간 | 결과 | 비고 |
| --- | --- | --- | --- | --- | --- |
| - | - | - | - | ⏳ 대기 | - |

---

## 3. 자동 로그 및 시간 측정 방법

앞으로 `make buildroot` / `make yocto` 실행 시 `targets/*/build.sh`가 아래 파일을 자동으로 기록합니다:
- `out/logs/<target>-<YYYYMMDD-HHMMSS>.log`: 회차별 전체 타임스탬프 로그
- `out/build-history.tsv`: 타겟, 시작/종료 시각, 소요 시간(초/분:초), 종료 코드 누적 표
