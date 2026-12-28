# SoC 공용 A/B + Recovery OTA 전체 구조 및 설계 가이드 (RPi 3 · ODROID 공용)

> **기준 커밋**: `7f9a8cbd47` (`soc-platform`, branch `main`)  
> **적용 대상**: **Raspberry Pi 3B/3B+** *(구현·빌드 완료 기준선)* · **ODROID-C2 / XU4 / C1** *(공용 확장 설계)*  
> **관련 문서**: [implementation_plan.md](implementation_plan.md) | [progress.md](progress.md) | [build_log.md](build_log.md) | [soc_platform_review.md](soc_platform_review.md)

---

## 1. 설계 목표 및 공용화 원칙

원격 운영 환경에서 SD/eMMC 카드를 탈착하지 않고 **서로 다른 SoC(`BCM2837`, `S905`, `Exynos5422`, `S805`)**에서 동일한 OTA 운영 모델을 유지하는 것이 목표입니다.

1. **공통 계층 최대화**: `U-Boot boot.scr` 롤백 로직, `RAUC` (`verity` 서명 검증), `p1` `16 MiB` 오프셋 정렬, RO Buildroot Recovery, `/data` 영구 영역을 전 보드가 공유
2. **보드 차이 격리**: 부트 체인 앞단(`0..16 MiB` raw 부트로더 vs FAT32 펌웨어), 파티션 테이블(`Hybrid` vs `MBR`), 커널 포맷(`Image`/`zImage`/`fitImage`), 콘솔(`ttyAMA0`/`ttyAML0`/`ttySAC2`), 디바이스 노드(`mmcblk0` vs `mmcblk1`), RAUC `compatible` 문자열만 보드별 프로파일로 분리
3. **안전 업데이트 · 자동 롤백 · 크로스-OS 전환 · 원격 복구**: 비활성 슬롯(`A ↔ B`) 업데이트, `BOOT_*_LEFT` 소진 시 자동 롤백, `Buildroot ↔ Yocto` 전환(지원 보드), 양 슬롯 실패 시 RO Recovery 진입

---

## 2. 부팅 체인 및 A/B 경계 (RPi 3 vs ODROID)

전 보드 공통으로 **U-Boot (`boot.scr`) 이후, 즉 Linux 커널부터 A/B 분기**가 시작됩니다. (`p1`에는 커널을 두지 않고 부트로더만 고정하며, 커널은 `p2`/`p3` 슬롯 내부 `/boot/`에 포함됩니다.) 단, 초기 부트로더 저장 위치와 DTB 로딩 방식에 보드별 차이가 있습니다.

```mermaid
flowchart TD
    subgraph FIXED["단일 고정 영역 (커널 없음 · 평소 업데이트 안 함)"]
        direction TB
        RPI["[RPi 3]<br/>Boot ROM → p1 FAT32<br/>(bootcode.bin / start.elf / config.txt / DTB / u-boot.bin)"]
        ODR["[ODROID C2 / XU4 / C1]<br/>Boot ROM → 0..16 MiB Raw Fusing<br/>(BL1 / BL2 / FIP·TZSW / U-Boot)"]
        SCR["공통 U-Boot 실행<br/>boot.scr + uboot.env (p1 FAT32 또는 향후 14M/15M Raw)"]
        RPI --> SCR
        ODR --> SCR
    end

    DEC{"공통 A/B 분기 (boot.scr)<br/>boot_target / BOOT_ORDER / BOOT_*_LEFT"}

    subgraph AB["A/B 슬롯 영역 (커널 + RootFS 함께 RAUC 업데이트)"]
        SLOTA["Slot A (p2 ext4)<br/>커널(/boot/Image|zImage|fitImage) + RootFS (+ ODROID DTB)"]
        SLOTB["Slot B (p3 ext4)<br/>커널(/boot/Image|zImage|fitImage) + RootFS (+ ODROID DTB)"]
    end

    REC["Recovery OS (ext4 RO · 단일)<br/>RPi: p4 / ODROID MBR: p5"]
    DATA["공유 영구 데이터 (/data · ext4 RW)<br/>RPi: p5 / ODROID MBR: p6"]

    SCR --> DEC
    DEC -->|"BOOT_ORDER A & LEFT>0"| SLOTA
    DEC -->|"BOOT_ORDER B & LEFT>0"| SLOTB
    DEC -->|"boot_target=recovery 또는 A/B 모두 0"| REC
    SLOTA -.-> DATA
    SLOTB -.-> DATA
    REC -.-> DATA
```

### 보드별 부팅·하드웨어 매트릭스

| 항목 | **RPi 3B/3B+** *(구현 완료)* | **ODROID-C2** *(확장)* | **ODROID-XU4** *(확장)* | **ODROID-C1** *(확장)* |
| :--- | :--- | :--- | :--- | :--- |
| **SoC / 아키텍처** | `BCM2710` / `aarch64` | `S905` / `aarch64` | `Exynos5422` / `armv7l` (`armhf`) | `S805` / `armv7l` (`armel`→`armhf` 점검) |
| **OS 지원 범위** | Buildroot ↔ Yocto | Buildroot ↔ Yocto | Buildroot *(Yocto 방식 미정)* | Buildroot 전용 *(1 GB RAM)* |
| **초기 부트로더 위치** | `p1` FAT32 파일 (`bootcode.bin`, `start.elf`, `u-boot.bin`) | `0..16 MiB` raw (`BL1/BL2/FIP + U-Boot`) | `0..16 MiB` raw (`BL1/BL2/TZSW + U-Boot`) | `0..16 MiB` raw (`BL1 + U-Boot`) |
| **파티션 테이블** | `Hybrid MBR+GPT` (`p1`~`p5`) | **순수 MBR 필수** *(아래 주의 참조)* | **순수 MBR 필수** *(아래 주의 참조)* | **순수 MBR 필수** *(아래 주의 참조)* |
| **커널 / 부팅 명령** | **A/B**: 슬롯 `/boot/Image` (`booti`) | **A/B**: BR `/boot/Image` (`booti`)<br/>Yocto `/boot/fitImage` (`bootm`) | **A/B**: 슬롯 `/boot/zImage` (`bootz`) | **A/B**: 슬롯 `/boot/zImage` (`bootz`) |
| **DTB 로딩 위치** | 현재 `p1` `${fdt_addr}` *(단일)* | 슬롯 `/boot/meson-gxbb-odroidc2.dtb` *(A/B)* | 슬롯 `/boot/exynos5422-odroidxu4.dtb` *(A/B)* | 슬롯 `/boot/meson8b-odroidc1.dtb` *(A/B)* |
| **UART 콘솔** | `serial0,115200` / `ttyAMA0,115200` | `ttyAML0,115200n8` | `ttySAC2,115200n8` | `ttyAML0,115200n8` |
| **기본 블록 디바이스** | `/dev/mmcblk0p*` | `/dev/mmcblk1p*` *(SD/eMMC 확인 필요)* | `/dev/mmcblk1p*` *(SD/eMMC 확인 필요)* | `/dev/mmcblk0p*` |
| **RAUC `compatible`** | `soc-platform-rpi3` | `soc-platform-odroid-c2` | `soc-platform-odroid-xu4` | `soc-platform-odroid-c1` |

> **중요 차이 2가지**:
> 1. **DTB A/B 경계**: RPi 3는 VideoCore가 `p1`에서 DTB를 미리 올려 `${fdt_addr}`로 넘겨주므로 현재 구현에서는 커널부터 A/B이고 DTB는 `p1` 단일입니다. 반면 **ODROID는 VideoCore가 없어 U-Boot가 직접 DTB(또는 `fitImage`)를 슬롯 `/boot/`에서 로드**하므로 **커널 + DTB + RootFS가 자연스럽게 함께 A/B**가 됩니다.
> 2. **ODROID `C2` 크로스-OS(`Buildroot ↔ Yocto`)**: Yocto `meta-meson`은 `fitImage`를 배포하므로, ODROID-C2 `boot.scr`은 슬롯 내 `/boot/fitImage`가 있으면 `bootm`, 없으면 `/boot/Image` + `/boot/meson-gxbb-odroidc2.dtb`로 `booti`를 실행하도록 분기하면 양쪽 OS를 수정 없이 오갈 수 있습니다.

---

## 3. 스토리지 파티션 레이아웃 (`p1` `16 MiB` 공통 정렬)

### 3-1. RPi 3 레이아웃 (`Hybrid MBR+GPT`, `p1`~`p5`)

```text
Offset:  0        16 MiB        80 MiB         592 MiB        1104 MiB       1360 MiB       1616 MiB
         ├────────┼─────────────┼──────────────┼──────────────┼──────────────┼──────────────┤
         │ 미사용 │ p1: boot    │ p2: Slot A   │ p3: Slot B   │ p4: recovery │ p5: data     │
         │ 16 MiB │ FAT32 (64M) │ ext4 (512M)  │ ext4 (512M)  │ ext4 RO(256M)│ ext4 (256M)  │
         │ (예약) │ U-Boot 고정 │ 커널+RootFS  │ 커널+RootFS  │ 커널+최소 OS │ /data 영구   │
         └────────┴─────────────┴──────────────┴──────────────┴──────────────┴──────────────┘
```

### 3-2. ODROID 공용 레이아웃 (**순수 MBR 필수**, `p4` Extended → `p5`/`p6`)

> [!WARNING]
> **ODROID에서 GPT / Hybrid MBR+GPT 사용 금지**  
> ODROID(`C2`/`XU4`/`C1`)의 `sd_fusing.sh`는 **LBA 1 (`512B`) 이후 raw 섹터에 `BL1`/`BL2`/`FIP`/`TZSW`를 직접 기록**합니다. GPT 헤더(LBA 1) 및 파티션 엔트리(LBA 2~33)와 물리적으로 충돌하므로, ODROID에서는 **반드시 순수 MBR**을 사용해야 합니다.

```text
Offset:  0        16 MiB        80 MiB         592 MiB        1104 MiB       1360 MiB       1616 MiB
         ├────────┼─────────────┼──────────────┼──────────────┼──────────────┼──────────────┤
         │ Raw BL │ p1: boot    │ p2: Slot A   │ p3: Slot B   │ [p4 Extended]               │
         │ 0..16M │ FAT32 (64M) │ ext4 (512M)  │ ext4 (512M)  │ p5: recovery │ p6: data     │
         │ fusing │ boot.scr 등 │ 커널+DTB+FS  │ 커널+DTB+FS  │ 커널+최소 OS │ ext4 (256M)  │
         └────────┴─────────────┴──────────────┴──────────────┴──────────────┴──────────────┘
```

| 논리 역할 | RPi 3 (`Hybrid`) | ODROID (`MBR`) | 크기 | 마운트 / 용도 |
| :--- | :---: | :---: | :---: | :--- |
| Raw 부트로더 / 예약 | `0..16 MiB` (예약) | `0..16 MiB` (`BL1/BL2/FIP/TZSW/U-Boot`) | `16 MiB` | 향후 `14M`/`15M` raw 이중화 env 영역 확보 |
| **boot (단일)** | `p1` (Primary) | `p1` (Primary) | `64 MiB` | `/boot/firmware` (FAT32, 커널 없음 · 부트로더만 고정) |
| **Slot A (A/B)** | `p2` (Primary) | `p2` (Primary) | `512 MiB` | `/` — **커널(`/boot/*`) + RootFS** (`rootfs.0`, `bootname=A`) |
| **Slot B (A/B)** | `p3` (Primary) | `p3` (Primary) | `512 MiB` | `/` — **커널(`/boot/*`) + RootFS** (`rootfs.1`, `bootname=B`) |
| **Recovery (단일)** | `p4` (Primary) | `p5` (Logical under `p4` Extended) | `256 MiB` | `/` RO — 자체 커널 + 최소 Buildroot 복구 OS |
| **Data (공유)** | `p5` (Primary) | `p6` (Logical under `p4` Extended) | `256 MiB+` | `/data` (RAUC 상태·설정·로그, **`LABEL=data`** 권장) |

### 3-3. 초기 `uboot.env` 미포함 원칙 및 멀티 보드 `fstab`
- **초기 `uboot.env` 미포함**: sparse `uboot.env`를 `boot.vfat`에 사전 포함하면 U-Boot가 내장 기본 환경(`bootcmd`, `kernel_addr_r`, `fdt_addr_r` 등)을 통째로 덮어써 부팅이 중단됩니다. 첫 부팅 시 `boot.scr`이 `BOOT_ORDER`/`BOOT_A_LEFT`/`BOOT_B_LEFT`를 초기화하고 `saveenv`로 생성합니다.
- **멀티 보드 `fstab` 일반화**: 보드마다 `mmcblk0`/`mmcblk1` 및 `p5`/`p6` 번호가 다르므로, `/data`는 `LABEL=data`, `/boot/firmware`는 `LABEL=boot` 기반으로 마운트하면 Buildroot/Yocto `fstab`을 전 보드에서 통일할 수 있습니다.

### 3-4. 부트로더(U-Boot) 자체 A/B: SD 카드 vs eMMC (`boot0`/`boot1`)
- **SD 카드 (현재 기준)**: Boot ROM이 단일 고정 위치(`p1` FAT32 또는 LBA 1+)만 읽으므로 **U-Boot는 최소 기능만 담아 고정**하고, **커널 + DTB + RootFS만 A/B**로 운영하는 것이 정석입니다.
- **eMMC 모듈 (ODROID-C2/XU4 eMMC, RPi CM 계열 등)**:
  - eMMC 규격의 전용 하드웨어 부트 파티션 **`mmcblkXboot0` / `mmcblkXboot1`**(각 4~8 MiB)을 활용하면 **U-Boot도 전원 차단 안전한 A/B 교체**가 가능합니다.
  - 비활성 부트 파티션에 새 부트로더(`BL1/BL2/U-Boot`)를 기록·검증한 뒤 `EXT_CSD` 레지스터 1회 변경으로 원자적 전환하며, **RAUC `type=boot-emmc`**가 이를 기본 지원합니다.
  - 단, `boot0`↔`boot1` 전환은 쓰기 중 정전에는 안전하지만 **새 U-Boot 자체 버그에 대한 자동 롤백은 대부분 SoC Boot ROM이 지원하지 않으므로**, 부트로더 업데이트는 실기 검증된 빌드만 보수적으로 배포해야 합니다.

### 3-5. Multi-Bank FWU (`BLx + U-Boot` A/B · Full-Stack A/B) 추가 구현 시 고려사항

`BL2`/`FIP`(`BL31`+`BL32`+`BL33/U-Boot`)까지 A/B로 확장하는 **Multi-Bank FWU** (Arm `PSA FWU` / `TF-A FWU`, Android 진영의 **Full A/B**)를 도입할 때는 아래 6가지를 반드시 설계에 포함해야 합니다.

1. **불변 1차 로더(`BL1`/Boot ROM)와 이중화된 FWU Metadata**
   - `BL1`(또는 고정 `BL2`)이 파일시스템 밖 raw/전용 파티션의 **FWU Metadata (Primary + Backup 2벌, CRC32 보호)**를 읽어 `active_index`, `previous_active_index`, `bank_state`(`Accepted`/`Valid`/`Invalid`)를 판별해야 합니다.
   - `BL1` 자체는 불변(ROM 또는 쓰기 금지)으로 남고, 실제 A/B 교체 대상은 `FIP_A` / `FIP_B`(`BL31`+`BL32`+`U-Boot`)입니다.
2. **부트로더 단계부터 하드웨어 워치독 연계 (무응답 자동 롤백)**
   - 새 `FIP`/`U-Boot`가 초기화 중 멈추면(hang) 리눅스 커널까지 도달하지 못하므로, **`BL2` 또는 초기 부트로더 단계에서 하드웨어 워치독을 활성화**해야 강제 리셋 → 시도 횟수 소진 → `previous_active_index` 자동 롤백 루프가 닫힙니다.
3. **Trial → Accepted 확정 시점은 반드시 Linux 헬스체크 이후**
   - U-Boot 프롬프트/로딩만 성공했다고 `Accepted`로 확정하면 커널 ABI·DTB 불일치로 Linux가 못 뜰 때 롤백이 불가능해집니다.
   - **Linux 부팅 및 핵심 서비스 헬스체크 통과 후** 유저스페이스에서 FWU `Accepted` + RAUC `mark-good`을 함께 확정해야 합니다.
4. **Secure Boot & Anti-Rollback(OTP/NV Counter) 갱신 순서 주의**
   - 보안 버전(Anti-Rollback) 카운터를 올리는 구조라면, **반드시 `Accepted` 확정 이후**에 fuse/NV counter를 증가시켜야 합니다. `Trial` 단계에서 먼저 올리면 롤백 시 구버전 부트로더가 서명/버전 검증에 막혀 영구 브릭이 됩니다.
5. **부트로더 ↔ OS 간 인터페이스 하위 호환성 유지**
   - 업데이트/롤백 과정에서 "새 U-Boot + 구 OS" 또는 "구 U-Boot + 새 OS" 조합이 발생할 수 있으므로, `boot.scr` 호출 규약, `uboot.env`/BCB 구조, DTB/커널 인자 계약을 하위 호환되게 유지해야 합니다.
6. **Multi-Bank FWU 환경의 2단계 Recovery 설계**
   - **OS 레벨 Recovery (`p4`/`p5` RO Recovery OS 유지)**: `FIP_A` 또는 `FIP_B` 중 하나라도 U-Boot까지 기동되면 기존 RO Recovery OS로 진입해 원격(SSH/UART)에서 OS 슬롯과 **비활성 부트로더 뱅크(`FIP` / `boot0`·`boot1`)**를 함께 재플래싱.
   - **부트로더 레벨 Recovery (Bank A · B 동시 손상 시)**: 불변 `BL1`/`BL2`가 **Golden Recovery FIP**(최소 U-Boot + Fastboot/DFU/TFTP/UART)로 폴백하거나, 최후의 보루로 SoC 내장 Boot ROM 모드(USB MaskROM / DFU / Qualcomm EDL `qdl` / SD 부팅 스위치)를 통해 호스트에서 복구.
7. **보드별 적용성 및 구현 예상 기간**

| 방식 / 단계 | 대상 보드 | 예상 기간 | 비고 |
| :--- | :--- | :---: | :--- |
| **OS A/B 유지 (현재)** | **RPi 3 (SD)** | 완료 | 비공개 Boot ROM·EEPROM 부재로 Multi-Bank FWU 부적합 (`p1` 고정 유지) |
| **실용적 Bootloader A/B**<br/>(`RAUC type=boot-emmc`) | **ODROID-C2 / XU4 (eMMC)** | **3 ~ 5일** | `boot0`/`boot1` 원자적 교체 *(정전 안전, Boot ROM 자동 롤백은 사전 검증으로 보완)* |
| **정식 Multi-Bank FWU PoC**<br/>(`TF-A PSA_FWU` + `U-Boot FWU`) | **QEMU `arm64`** *(학습/검증)* | **3 ~ 5일** | `FWU Metadata` + `FIP_A/B` + `Trial→Accepted` + 워치독 롤백 전체 검증 |
| **실기 정식 Multi-Bank FWU**<br/>(+ Golden Recovery + 워치독) | **TF-A FWU 지원 SoC**<br/>*(i.MX8/9, STM32MP, 일부 Rockchip 등)* | **2 ~ 4주**<br/>*(Secure Boot·Anti-Rollback 포함 시 +1~2주)* | `PSA_FWU_SUPPORT` + `CONFIG_FWU_MULTI_BANK_UPDATE` 정식 적용 *(ODROID 비지원 SoC 직접 포팅은 1~2개월+로 비권장)* |

---

## 4. 부팅 · 업데이트 · 자동 롤백 상태 전이 (전 보드 공통)

```mermaid
stateDiagram-v2
    [*] --> SlotA_Good: "초기 플래싱 (BOOT_ORDER='A B', A_LEFT=3, B_LEFT=3)"

    SlotA_Good --> Updating_B: "rauc install *.raucb (비활성 슬롯 B 기록)"
    Updating_B --> SlotA_Good: "전원차단 / 서명오류 / compatible 불일치 (A 무영향)"
    Updating_B --> Trial_B: "설치 완료 (RAUC가 BOOT_ORDER='B A', B_LEFT=3 설정 후 reboot)"

    Trial_B --> Booting_B: "boot.scr: B_LEFT-- + saveenv → ext4load & booti/bootz/bootm"
    Booting_B --> SlotB_Good: "정상 부팅 → mark-good (B_LEFT=3 복구)"
    Booting_B --> Trial_B: "ext4load/boot 실패(reset) 또는 panic=10 리부트 (B_LEFT > 0)"
    Booting_B --> Rollback_A: "B_LEFT == 0 소진 → 다음 부팅에서 A 선택"

    Rollback_A --> SlotA_Good: "A 정상 부팅 → mark-good (A_LEFT=3)"

    SlotA_Good --> Recovery: "수동 진입 (fw_setenv boot_target recovery && reboot)"
    Rollback_A --> Recovery: "A_LEFT == 0 & B_LEFT == 0 (양 슬롯 소진)"
    Recovery --> Trial_B: "SSH/UART 원격 재플래싱 후 BOOT_ORDER/LEFT 재설정"
```

### 공통 실패 시나리오 동작 (`boot.scr`)

| 상황 | 동작 | 결과 |
| :--- | :--- | :--- |
| **OTA 기록 중 정전 / 서명·보드 불일치** | 비활성 슬롯에만 기록되며 `BOOT_ORDER` 미변경 | 기존 슬롯으로 정상 부팅 |
| **새 슬롯 커널/DTB 로드 또는 부팅 실패** | `ext4load` 또는 `booti`/`bootz`/`bootm` 실패 시 `reset` (이미 `BOOT_*_LEFT` 차감됨) | 최대 3회 시도 후 반대 정상 슬롯으로 자동 롤백 |
| **부팅 중 커널 패닉** | `bootargs`의 `panic=10`으로 10초 후 자동 재부팅 | 카운터 소진 후 반대 슬롯으로 자동 롤백 |
| **양쪽 슬롯(`A`, `B`) 모두 소진** | `BOOT_A_LEFT=0`, `BOOT_B_LEFT=0` 감지 → 카운터를 임의 복구하지 않고 Recovery 부팅 | 무한 재부팅 방지, Recovery OS에서 원격 복구 |
| **수동 복구 요청** | `fw_setenv boot_target recovery && reboot` → `boot.scr`이 1회성 플래그 초기화 후 Recovery 부팅 | 복구 후 일반 재부팅 시 정상 슬롯 복귀 |

---

## 5. RAUC 서명 검증 및 크로스-OS(`Buildroot ↔ Yocto`) 호환

- **보드별 `system-<board>.conf` 분리**:
  - `compatible=soc-platform-<board>` (`rpi3`, `odroid-c2`, `odroid-xu4`, `odroid-c1`)로 보드/아키텍처(`aarch64` vs `armv7l`) 혼선 설치를 원천 차단
  - `slot.rootfs.0` (`p2`, `A`), `slot.rootfs.1` (`p3`, `B`)의 디바이스 경로만 보드별(`mmcblk0p*` vs `mmcblk1p*`)로 지정
- **공통 서명·포맷**:
  - 개발용 CA(`/etc/rauc/ca.cert.pem`)와 `format=verity`를 전 보드·전 OS에서 공유 (개인키는 `.gitignore` 제외)
- **부팅 성공 확정 (`mark-good`)**:
  - **Buildroot**: `/etc/init.d/S99rauc-mark-good` (`rauc.slot=A|B` 확인 후 `rauc status mark-good`)
  - **Yocto**: `meta-rauc`의 `rauc-mark-good.service` 활성화 + 보드별 `libubootenv_%.bbappend` (`PACKAGE_ARCH:<board> = "${MACHINE_ARCH}"`)로 `/etc/fw_env.config` 제공

---

## 6. Recovery OS 운영 · 업데이트 · 안전모드 설계

### 6-1. 최소 RO Recovery OS 구성 (전 보드 공통 Buildroot)
- **읽기 전용(RO) Buildroot 최소 OS** (`160M` ext4, RPi `p4` / ODROID `p5`)
- `/tmp`, `/run`, `/var/log`, `/var/lib/dhcpcd`는 `tmpfs` 마운트, `/etc/dropbear -> /tmp/dropbear` 심볼릭 링크로 RO 부팅 시 SSH 호스트 키 생성 문제 해결
- 포함 도구: `dropbear`(SSH), `dhcpcd`, `dd`, `rauc`, `fw_printenv`/`fw_setenv`, `e2fsprogs`, `iproute2`, `fw-hello`

### 6-2. Recovery 자체 업데이트 원칙
1. **A/B 업데이트와 분리(Decoupling)**: A/B OS가 `good`으로 확정된 상태에서만 별도 단계로 갱신
2. **Self-update 금지**: Recovery로 부팅한 상태에서 자기 자신 파티션을 덮어쓰지 않음
3. **2가지 전략**:
   - **방법 A (단일 Recovery 유지 · 단순성 우선)**: 정상 확정된 A/B 슬롯에서 unmount 상태의 Recovery 파티션을 오프라인 갱신 → `sync` → read-back SHA-256 검증 → 메타데이터 `recovery_state=VALID` 마킹
   - **방법 B (Recovery A/B 이중화 · 극대 안정성)**: `recovery_A`/`recovery_B` 2개 슬롯 운영 (MBR Extended 논리 파티션에 여유 있게 배치 가능)

### 6-3. 전원/DDR 불안정 환경용 "저클럭 안전모드 Recovery"
- **전 보드 공통(Linux/DTB 단계)**: `maxcpus=1` (피크 전류·발열·버스 경합 감소), CPU `cpufreq` `powersave` 고정, Recovery 전용 최소 DTB(GPU/HDMI/오디오/불필요 주변장치 OFF), 다운로드 전·플래싱 후 read-back SHA-256 이중 검증
- **DDR 클럭 제약**:
  - **RPi 3**: SDRAM 클럭은 `start.elf`(`config.txt`)가 U-Boot 진입 전 초기화하므로 `p1` `config.txt`에 보수적 값 고정 필요
  - **ODROID**: SDRAM 초기화가 `BL1/BL2`(`0..16 MiB` raw) 단계에서 수행되므로 마찬가지로 초기 부트로더 단계의 보수적 타이밍 유지가 전제

---

## 7. 구현 파일 맵 및 빌드 명령어

### 현재 구현 기준선 (`RPi 3` 완료 · `ODROID` 기본 빌드 완료)

| 영역 | 파일 | 상태 / 역할 |
| :--- | :--- | :--- |
| **공용 OTA** | [common/ota/boot-rpi3.cmd](../common/ota/boot-rpi3.cmd) | RPi 3 A/B `boot.scr` *(ODROID용 `boot-odroid-*.cmd` 또는 템플릿화 예정)* |
| | [common/ota/genimage-rpi3-ab.cfg](../common/ota/genimage-rpi3-ab.cfg) | RPi 3 5파티션 Hybrid 이미지 *(ODROID는 순수 MBR `p4` Extended 구성)* |
| | [common/ota/system-rpi3.conf](../common/ota/system-rpi3.conf) | RAUC 슬롯·키링 설정 *(ODROID별 `system-odroid-*.conf` 추가 예정)* |
| | [common/ota/fw_env.config](../common/ota/fw_env.config) | `/boot/firmware/uboot.env 0x0000 0x4000` |
| | [common/ota/uboot-ab.fragment](../common/ota/uboot-ab.fragment) / [rauc-kernel.fragment](../common/ota/rauc-kernel.fragment) | U-Boot 및 커널 RAUC/`dm-verity` 공용 fragment |
| **Buildroot** | [rpi3_ab_defconfig](../targets/buildroot/external/configs/rpi3_ab_defconfig) / [rpi3_recovery_defconfig](../targets/buildroot/external/configs/rpi3_recovery_defconfig) | RPi 3 A/B + RO Recovery *(빌드 완료)* |
| | `targets/buildroot/external/board/odroid-{c2,xu4,c1}/` | ODROID 3종 기본 Buildroot + `16 MiB` 정렬 *(빌드 완료, OTA 확장 예정)* |
| **Yocto** | [targets/yocto/meta-plat-ota/](../targets/yocto/meta-plat-ota/) | 벤더 BSP 독립 공용 OTA 레이어 (`rauc-conf`, `plat-fw-bundle`, `base-files`) |
| | [libubootenv_%.bbappend](../targets/yocto/meta-plat-bsp-rpi/recipes-bsp/u-boot/libubootenv_%25.bbappend) | RPi 3 `libubootenv-bin` `/etc/fw_env.config` (`PACKAGE_ARCH:rpi`) |
| | [targets/yocto/kas/board/odroid-c2.yml](../targets/yocto/kas/board/odroid-c2.yml) | ODROID-C2 `meta-meson` 기본 Yocto *(빌드 완료, OTA 확장 예정)* |
| **조립** | [scripts/build-ota-image.sh](../scripts/build-ota-image.sh) | `out/ota/sdcard-ab.img` 조립 및 `.raucb` 수거 |

### 빌드 및 플래싱 명령

```bash
# RPi 3 Phase 2.5 전체 순차 빌드 + 통합 이미지 조립
make ota
make ota-buildroot-ab   # Buildroot A/B + U-Boot + buildroot-rpi3.raucb
make ota-recovery       # Buildroot RO recovery OS (p4)
make ota-yocto          # Yocto OTA rootfs + yocto-rpi3.raucb
make ota-image          # 5파티션 out/ota/sdcard-ab.img 조립

# ODROID 기본 빌드 (Buildroot / Yocto)
make buildroot BOARD=odroid-c2
make buildroot BOARD=odroid-xu4
make buildroot BOARD=odroid-c1
make yocto     BOARD=odroid-c2

# microSD 플래싱 (ODROID는 추가로 sd_fusing.sh raw 부트로더 기록 필요)
make flash TARGET_IMG=out/ota/sdcard-ab.img DEVICE=/dev/sdX
```

---

## 8. Phase 2.5 RPi 3 빌드 검증 결과 및 트러블슈팅

### 8-1. 빌드 소요 시간 및 산출물

| 단계 | 명령 | 결과 / 소요 시간 | 주요 산출물 |
| :--- | :--- | :--- | :--- |
| 1/4 | `make ota-buildroot-ab` | 성공 (초기 `53m 58s`, 증분 수 초) | `out/ota/buildroot-rpi3.raucb` (**36M**), `rootfs.ext4` (256M), `u-boot.bin` (667K), `boot.scr`, `Image` (20M) |
| 2/4 | `make ota-recovery` | 성공 (`~49m`, exit `0`) | `out/rpi3-recovery/buildroot/rootfs.ext4` (**160M**, RO), `Image` (20M), DTBs |
| 3/4 | `make ota-yocto` | 성공 (초기 `28m 49s`, 증분 `5m 56s`, `4,369/4,369` 태스크) | `out/ota/yocto-rpi3.raucb` (**54M**), `rootfs.ext4` (208M), `Image` (27M), DTBs |
| 4/4 | `make ota-image` | 성공 (exit `0`) | `out/ota/sdcard-ab.img` (**1.58 GiB**, `1,694,519,296` bytes) |

### 8-2. 5파티션 검증 (`fdisk -l out/ota/sdcard-ab.img`)

```text
Disklabel type: gpt  (Hybrid MBR+GPT)
Device                   Start     End Sectors  Size Type
out/ota/sdcard-ab.img1   32768  163839  131072   64M Microsoft basic data  (boot, 16 MiB)
out/ota/sdcard-ab.img2  163840 1212415 1048576  512M Linux filesystem      (Slot A: Buildroot)
out/ota/sdcard-ab.img3 1212416 2260991 1048576  512M Linux filesystem      (Slot B: Yocto)
out/ota/sdcard-ab.img4 2260992 2785279  524288  256M Linux filesystem      (recovery RO)
out/ota/sdcard-ab.img5 2785280 3309567  524288  256M Linux filesystem      (data)
```

### 8-3. RAUC 번들 서명 검증 (`rauc info --keyring=common/ota/keys/dev/ca.cert.pem`)

| 번들 | `Compatible` | `Version` | 포맷 | 서명 검증 |
| :--- | :--- | :--- | :---: | :---: |
| `out/ota/buildroot-rpi3.raucb` (`36M`) | `soc-platform-rpi3` | `buildroot-2025.02.x-*` | `verity` | **PASSED** (`SoC Platform Dev Signing-1`) |
| `out/ota/yocto-rpi3.raucb` (`54M`) | `soc-platform-rpi3` | `yocto-scarthgap-0.2.0` | `verity` | **PASSED** (`SoC Platform Dev Signing-1`) |

### 8-4. 빌드·리뷰 과정에서 해결한 주요 이슈

1. **`kas 5.5` 중첩 `includes:` 경로 오류**: `rpi3-64.yml` / `rpi3-64-ota.yml`의 중첩 `includes:`를 제거하고 [targets/yocto/build.sh](../targets/yocto/build.sh)에서 콜론(`:`) 구분 `KAS_FILE` 목록으로 전달
2. **`data.ext4` 스테이징 분리 & Docker `PATH`**: `genimage`의 `--rootpath`를 빈 `.rootpath`로 분리하고 Docker `PATH`에 Buildroot `host/sbin:host/bin` 추가
3. **사전 생성 `uboot.env`의 내장 env 덮어쓰기 (`7f9a8cbd47`)**: `boot.vfat`에서 sparse `uboot.env`를 제거해 첫 부팅 시 `boot.scr`의 `saveenv`로 생성하도록 수정
4. **Yocto `/etc/fw_env.config` 누락 (`7f9a8cbd47`)**: `u-boot_%.bbappend` 대신 실제 `u-boot-fw-utils` 제공 레시피인 `libubootenv_%.bbappend`(`PACKAGE_ARCH:rpi`)로 이동
5. **`boot-rpi3.cmd` 롤백 및 `config-ab.txt` (`7f9a8cbd47`)**: `ext4load`/`booti` 실패 시 `p4` 직행 대신 `reset`으로 차순위 슬롯 롤백, `panic=10`, `dtparam=watchdog=on`, `gpu_mem=32`(`gpu_mem=16`은 `start_cd.elf` 필요) 반영

---

## 9. 단계별 구현 계획 (Implementation Plan)

실제 코드 적용 전 검토용 단계별 구현 계획입니다. 각 단계는 이전 단계의 실기/빌드 검증 통과 후 순차 진행합니다.

### Stage 1. RPi 3 현 기준선(`7f9a8cbd47`) 실기 1차 검증
- **목표**: 현재 빌드된 `out/ota/sdcard-ab.img`의 기본 부팅·업데이트·롤백·복구 동작 확인
- **확인 항목**:
  - `Hybrid MBR+GPT` + `p1` `16 MiB` 오프셋 첫 부팅 및 `boot.scr`의 `uboot.env` 자동 생성
  - `A → B` (`Buildroot ↔ Yocto`) RAUC 번들 설치 및 `mark-good` (`BOOT_*_LEFT=3`)
  - 의도적 커널 손상/실패 시 `reset` → 카운터 소진 → 반대 슬롯 자동 롤백
  - `fw_setenv boot_target recovery && reboot` → `p4` RO Recovery 진입 및 `rauc install` 동작 확인

### Stage 2. RPi 3 OTA 안정성 고도화 (`p1` 완전 RO · 워치독 · 헬스체크 · DTB A/B)

| 하위 단계 | 작업 내용 | 주요 수정 대상 파일 | 완료 기준 |
| :--- | :--- | :--- | :--- |
| **2-A. `p1` 완전 RO + Raw 이중화 env** | `CONFIG_ENV_IS_IN_FAT` 제거 → `CONFIG_ENV_IS_IN_MMC` + `CONFIG_SYS_REDUNDAND_ENVIRONMENT` (`14 MiB` / `15 MiB` 이중 뱅크), `/boot/firmware` `ro` 마운트 전환 | `common/ota/uboot-ab.fragment`, `common/ota/fw_env.config`, `post-build-ab.sh`, `post-build-recovery.sh`, `base-files_%.bbappend` | 정상·시험 부팅 시 `p1` FAT32 쓰기 0회, `fw_printenv`/`fw_setenv` 이중 뱅크 동작 |
| **2-B. 하드웨어 워치독 클라이언트 연계** | Yocto `systemd` `RuntimeWatchdogSec=15s`, Buildroot `watchdog` 데몬 활성화 *(필요 시 U-Boot `CONFIG_WDT` 검토)* | `targets/yocto/meta-plat-ota/`, `targets/buildroot/external/configs/rpi3_ab_defconfig`, `post-build-ab.sh` | 커널/유저스페이스 hang 유발 시 워치독 강제 리셋 → 자동 롤백 확인 |
| **2-C. 헬스체크 `mark-good` & 슬롯별 DTB** | 네트워크·`/data` 마운트·`fw-hello` 검증 후 `mark-good` 실행, `boot.scr`에서 슬롯 `/boot/*.dtb` `ext4load`, `fstab`을 `LABEL=data` 기반으로 일반화 | `common/ota/boot-rpi3.cmd`, `post-build-ab.sh`, `meta-plat-ota/` | 헬스체크 실패 시 `mark-good` 차단 및 롤백, 슬롯 DTB 독립 로드 확인 |
| **2-D. Recovery 안전모드 & 오프라인 갱신** | `p4` 부팅 인자에 `maxcpus=1` + CPU `powersave` 적용, 확정(`good`) A/B에서 `p4` 오프라인 갱신 + read-back SHA-256 검증 스크립트 추가 | `common/ota/boot-rpi3.cmd`, `post-build-recovery.sh`, `common/ota/` | Recovery 저부하 부팅 확인 및 A/B→`p4` 오프라인 업데이트 검증 |

### Stage 3. ODROID (`C2 → XU4 → C1`) 공용 OTA 확장
- **핵심 원칙**: ODROID `sd_fusing.sh`(LBA 1+ `BL1`)와 충돌을 피하기 위해 **순수 MBR (`p4` Extended → `p5` recovery, `p6` data)** 및 `LABEL=data` `fstab` 적용
- **세부 작업**:
  1. **ODROID-C2 (`aarch64`, `Buildroot ↔ Yocto`)**: `genimage-odroid-c2-ab.cfg`(순수 MBR), `system-odroid-c2.conf`(`compatible=soc-platform-odroid-c2`), `boot-odroid-c2.cmd`(`fitImage` `bootm` 우선 / `Image`+DTB `booti` 폴백, `ttyAML0`), `sd_fusing.sh` 연동
  2. **ODROID-XU4 (`armv7l` `armhf`, Buildroot 우선)**: `genimage-odroid-xu4-ab.cfg`, `system-odroid-xu4.conf`, `boot-odroid-xu4.cmd`(`zImage`+DTB `bootz`, `ttySAC2`), `BL1/BL2/TZSW` fusing 연동
  3. **ODROID-C1 (`armv7l`, Buildroot 전용)**: `armel`→`armhf` 점검 후 동일 순수 MBR A/B + Recovery 구조 적용

### Stage 4. Bootloader A/B & Multi-Bank FWU (선택 / 장기 확장)
- **4-A. ODROID-C2/XU4 eMMC 실기 (`3 ~ 5일`)**: eMMC `boot0`/`boot1` Boot ROM 전환 확인 → RAUC `type=boot-emmc` 슬롯 및 번들 통합 → Recovery에서 비활성 `boot0`/`boot1` 재플래싱 검증
- **4-B. 정식 Multi-Bank FWU PoC (`3 ~ 5일`, QEMU `arm64`)**: `TF-A PSA_FWU_SUPPORT` + `U-Boot CONFIG_FWU_MULTI_BANK_UPDATE` + 이중 `FWU Metadata` + `BL2` 워치독 + 2단계 Recovery 전체 흐름 검증 후 추후 TF-A 지원 상용 SoC(`2 ~ 4주`)에 이식

---

## 10. 실기 검증 체크리스트

- [ ] **RPi 3 1차 검증**: `out/ota/sdcard-ab.img` 첫 부팅(`Hybrid` + `16 MiB` + `uboot.env` 자동 생성), `A → B` 업데이트, 자동 롤백, `Buildroot ↔ Yocto` 전환, `p4` Recovery 복구, `/data` 보존
- [ ] **ODROID-C2**: `sd_fusing.sh` + 실기 UART(`ttyAML0`) 기본 부팅 확인 → 순수 MBR A/B + Recovery + `fitImage`/`Image` 전환 검증
- [ ] **ODROID-XU4**: `BL1/BL2/TZSW` fusing + 실기 UART(`ttySAC2`) 확인 → `armhf` `zImage`(`bootz`) A/B + Recovery 검증
- [ ] **ODROID-C1**: `BL1 + U-Boot` fusing + 실기 UART(`ttyAML0`) 확인 → Buildroot 전용 A/B + Recovery 검증
