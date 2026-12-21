# Serial Protocols RTL — UART · SPI · I2C

Verilog/SystemVerilog로 **UART, SPI, I2C 컨트롤러를 FSM으로 직접 설계**하고, 테스트벤치로 송수신 동작을 검증한 수업 실습 모음입니다.

> 📅 2026.11.23 ~ 2026.12.07 · 🎓 대한상공회의소 AI 시스템 반도체 설계 1기 수업 실습 · 🛠 Verilog, SystemVerilog, Vivado (XSim), Icarus Verilog
>
> AXI4-Lite 버스에 UART를 붙인 주변장치는 [axi4-lite-master-slave](https://github.com/sjk4180-ctrl/axi4-lite-master-slave) 저장소에 있습니다.

## 📊 세 프로토콜 비교

| 항목 | UART | SPI | I2C |
|---|---|---|---|
| 신호선 | TX, RX (2선) | SCLK, MOSI, MISO, SS_n (4선) | SCL, SDA (2선) |
| 클럭 | 없음 (비동기, 보드레이트 약속) | Master가 SCLK 제공 (동기) | Master가 SCL 제공 (동기) |
| 통신 방식 | 전이중 | 전이중 | 반이중 (SDA 공유, Open-drain) |
| 장치 선택 | 1:1 | SS_n 선으로 선택 | 7비트 주소로 선택 |
| 수신 확인 | 없음 | 없음 | 바이트마다 ACK / NACK |
| 이 구현의 속도 | 115,200 bps | 10 MHz (clk_div = 4) | 100 kHz |

## 📁 구성

```
.
├── uart/
│   ├── uart.v              # uart_tx + uart_rx (파라미터: CLK_FREQ, BAUD_RATE)
│   └── tb_uart.sv          # TX → RX loopback 4바이트
├── spi/
│   ├── spi_master.v        # SPI Master (Mode 0, MSB first, 속도 설정 가능)
│   ├── tb_spi_master.sv    # MOSI → MISO loopback
│   ├── spi_fnd_controller.v# SPI Slave + 4자리 FND 컨트롤러
│   └── tb_spi_fnd.sv       # spi_master → spi_fnd_controller 통합 테스트 (추가 작성)
└── i2c/
    ├── I2C_master.sv       # I2C Master (명령 기반: START / WRITE / READ / STOP)
    └── tb_i2c_master.sv    # I2C Slave 모델과 쓰기·읽기·NACK 테스트 (추가 작성)
```

---

## 1. UART

**구조**: `uart_tx`와 `uart_rx`를 하나의 `uart` 모듈로 묶고, `CLKS_PER_BIT = CLK_FREQ / BAUD_RATE` (100 MHz / 115200 = 868 클럭)로 비트 길이를 정합니다. 데이터 형식은 8N1 (start 1 + data 8, LSB first + stop 1)입니다.

| 블록 | FSM | 핵심 동작 |
|---|---|---|
| TX | IDLE → START → DATA(×8) → STOP | `tx_start`에서 데이터를 래치하고 비트마다 868 클럭 유지, 끝나면 `tx_done` 펄스 |
| RX | IDLE → START → DATA(×8) → STOP | RX 입력을 **2단 플립플롭으로 동기화**, start 비트 검출 후 **반 비트(434 클럭)를 기다려 비트 한가운데에서 샘플링** |

**시뮬레이션 (TX → RX loopback)**

```
RX Done! Data = aa    TX Done! Data = aa
RX Done! Data = 55    TX Done! Data = 55
RX Done! Data = cc    TX Done! Data = cc
RX Done! Data = 33    TX Done! Data = 33
```

---

## 2. SPI

### SPI Master

- **SCLK 속도**: `SCLK = sysclk / (2 × (clk_div + 1))` → `clk_div = 4`이면 10 MHz, `49`이면 1 MHz
- **모드**: Mode 0 (CPOL = 0, CPHA = 0) — SCLK 상승 엣지에서 MISO 샘플링, 하강 엣지에서 다음 MOSI 비트 출력, MSB first
- **FSM**: IDLE → START (SS_n = 0, 첫 비트 준비) → DATA (반 주기마다 SCLK 토글, 8비트) → STOP (SS_n = 1, `done` 펄스)

### SPI Slave + FND 컨트롤러

PC나 MCU에서 SPI로 **[자리 번호 1byte] → [세그먼트 값 1byte]**를 보내면 해당 자리의 FND 값이 바뀝니다.

- **SPI Slave**: SCLK 상승 엣지에서 MOSI를 잡고 하강 엣지에서 시프트, 8비트가 모이면 `fnd_data`를 갱신하고 `change` 신호를 토글
- **클럭 도메인 교차 (CDC)**: SPI는 SCLK, FND는 시스템 클럭으로 동작하므로 `change` **토글 신호를 3단 동기화한 뒤 XOR로 엣지를 검출**해 새 데이터를 받음
- **수신 FSM**: WAIT_COM (자리 번호) → WAIT_CHAR (세그먼트 값). 두 번째 바이트가 1 ms 안에 오지 않으면 타임아웃으로 처음 상태로 복귀
- **표시**: 4자리 FND를 스캔 카운터로 돌아가며 켜는 동적 구동

**시뮬레이션**

```
SPI done: tx = aa, rx = aa        ← Master loopback

PASS! digit 0 = 0xc0              ← Master → Slave → FND 통합
PASS! digit 1 = 0xf9
PASS! digit 2 = 0xa4
PASS! digit 3 = 0xb0
ALL PASS
```

---

## 3. I2C

**인터페이스**: 상위 로직이 `cmd_start`, `cmd_write`, `cmd_read`, `cmd_stop` 명령을 하나씩 주고, 명령마다 `done` 펄스로 완료를 알립니다. 쓰기 후에는 Slave가 보낸 ACK를 `ack_out`으로, 읽기 때는 Master가 보낼 ACK/NACK을 `ack_in`으로 지정합니다.

- **속도**: 100 MHz에서 250 클럭마다 `qtr_tick`을 만들어 한 비트를 4단계로 나눔 → 1비트 = 10 µs (100 kHz)
- **SDA Open-drain**: `assign sda = sda_o ? 1'bz : 1'b0;` — 0만 직접 구동하고 1은 풀업에 맡겨 Slave와 선을 공유
- **FSM**: IDLE → START → WAIT_CMD → DATA (8비트) → DATA_ACK → WAIT_CMD … → STOP

| 단계 | step 0 | step 1 | step 2 | step 3 |
|---|---|---|---|---|
| START | SDA=1, SCL=1 | **SDA ↓** (SCL=1) | SCL ↓ | `done` |
| DATA | SCL=0, SDA에 비트 출력 | SCL ↑ | SCL=1, 읽기면 SDA 샘플링 | SCL ↓, 다음 비트 |
| DATA_ACK | SCL=0, (읽기) ACK/NACK 출력 | SCL ↑ | ACK 샘플링 / `rx_data` 확정 | SCL ↓, `done` |
| STOP | SDA=0, SCL=0 | SCL ↑ | **SDA ↑** (SCL=1) | `done` |

**시뮬레이션** (주소 0x50 Slave 모델, 레지스터 256개)

```
WRITE 0xa0 -> ACK      ← [0x50 | W]
WRITE 0x10 -> ACK      ← 레지스터 주소
WRITE 0xa5 -> ACK      ← 데이터
WRITE 0x3c -> ACK
...
WRITE 0xa1 -> ACK      ← [0x50 | R]
READ  0xa5 (master sent  ACK)
READ  0x3c (master sent NACK)
WRITE 0x42 -> NACK (no device, expected)   ← 없는 주소 0x21
ALL PASS
```

---

## 🔥 트러블슈팅

**1. SPI-FND 컴파일 오류**
- **증상**: `spi_fnd_controller.v`에서 `Invalid module instantiation` 오류
- **원인**: `fnd_controller`를 인스턴스할 때 인스턴스 이름이 빠짐
- **해결**: `fnd_controller U_FND (...)`로 이름을 붙여 해결 → 통합 테스트 4자리 모두 PASS

**2. UART 기본 보드레이트 오타**
- **증상**: 파라미터를 따로 주지 않으면 보드레이트가 11,520 bps로 설정됨 (테스트벤치는 115200을 넘겨서 드러나지 않음)
- **원인**: `BAUD_RATE` 기본값이 `11520`으로 0이 하나 빠짐
- **해결**: 기본값을 `115200`으로 수정. 이 모듈을 그대로 쓰는 AXI UART 주변장치가 의도한 속도로 동작

## ▶️ 실행 방법

**Vivado**: 각 폴더의 파일을 프로젝트에 추가하고 Simulation Top을 테스트벤치로 설정한 뒤 `Run Behavioral Simulation`

**Icarus Verilog**

```bash
iverilog -g2012 -o uart.vvp uart/uart.v uart/tb_uart.sv && vvp uart.vvp
iverilog -g2012 -o spi.vvp  spi/spi_master.v spi/tb_spi_master.sv && vvp spi.vvp
iverilog -g2012 -o fnd.vvp  spi/spi_master.v spi/spi_fnd_controller.v spi/tb_spi_fnd.sv && vvp fnd.vvp
iverilog -g2012 -o i2c.vvp  i2c/I2C_master.sv i2c/tb_i2c_master.sv && vvp i2c.vvp
```

## 🚀 개선 계획

- I2C: Repeated START에서 SDA를 먼저 올린 뒤 SCL을 올리도록 단계를 나누고, Slave의 Clock Stretching(SCL Low 유지) 지원
- SPI: CPOL / CPHA 설정으로 4가지 모드 지원, SPI Slave의 MISO 응답 구현
- UART: 패리티 비트와 프레이밍 오류(stop 비트 검사) 처리, 수신 FIFO 추가
- 세 컨트롤러를 AXI4-Lite 주변장치로 감싸 MicroBlaze에서 제어
