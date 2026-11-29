# Project MPU6050: FPGA Design & Verification Workspace

A modular FPGA design and automated verification workspace interfacing the **InvenSense MPU-6050** 6-axis Inertial Measurement Unit (IMU). The system reads acceleration data over I2C, streams formatted telemetry via UART (115200 baud), and maps tilt angles onto an 8x8 LED matrix display driven by a MAX7219 SPI controller.

---

## 1. System Architecture

```text
               +-----------------------------------------------------------+
               |                       mpu6050_top                         |
               |                                                           |
+---------+    |  +--------------------+         +-----------------------+ |    +----------+
|         |<----->|     i2c (Master)   |<------->|   mpu6050_controller  | |    |          |
| MPU6050 |    |  +--------------------+         +-----------------------+ |    | ESP32 /  |
| Sensor  |    |                                             |             |--->| Host PC  |
+---------+    |                                             v (accel_x,y) |    +----------+
               |  +--------------------+         +-----------------------+ |      (UART)
               |  |   uart_tx (UART)   |<--------| Packetizer FSM (8B)   | |
               |  +--------------------+         +-----------------------+ |
               |                                             |             |
               |                                             v             |
               |  +--------------------+         +-----------------------+ |    +----------+
               |  |  max7219_matrix    |<--------| mpu6050_to_led_coords | |--->| MAX7219  |
               |  +--------------------+         +-----------------------+ |    | 8x8 LED  |
               +-----------------------------------------------------------+    +----------+
```

### Key IP Subsystems:
- **`rtl/i2c/`**: Bit-level I2C Master controller handling START, Repeated START, byte Write/Read with ACK/NACK verification, and STOP sequences at 100 kHz.
- **`rtl/uart/`**: Serial transmitter operating at 115200 baud (50 MHz system clock), emitting framed acceleration packets (`[0xAA, X_H, X_L, Y_H, Y_L, Z_H, Z_L, 0x55]`).
- **`rtl/led_8x8/`**: Translates acceleration deltas to 8x8 matrix coordinates (`mpu6050_to_led_coords`) and streams bitmap data via SPI to a MAX7219 driver (`max7219_matrix`).
- **`rtl/top/`**: High-level FSM (`mpu_6050_controller`) responsible for power-management register configuration (wake-up reg `0x6B`) and periodic burst-reading acceleration registers (`0x3B..0x40`).

---

## 2. Directory Structure

```text
Project_mpu6050/
├── rtl/                        # Synthesizable RTL source files
│   ├── i2c/                    # i2c.v
│   ├── uart/                   # uart_tx.v
│   ├── led_8x8/                # max7219_matrix.v, mpu6050_to_led_coords.v, mpu6050_led_display.v
│   └── top/                    # mpu6050_top.v, mpu_6050_controller.v
├── tb/                         # Verification testbenches
│   ├── unit/                   # Unit testbenches (tb_i2c.sv, tb_uart_tx.sv, mpu6050_coords_tb.sv, etc.)
│   ├── bfm/                    # Bus Functional Models (I2C slave mocks)
│   └── system/                 # Chip-level regression testbenches
├── sim/                        # Simulation automation tooling
│   ├── regress.py              # Automated ModelSim regression script
│   ├── work/                   # (Auto-generated) Compiled work library
│   └── logs/                   # (Auto-generated) Per-test compile, sim, and WLF logs
├── fpga/                       # Quartus Prime project files (.qpf, .qsf) and timing constraints (.sdc)
├── docs/                       # Verification plan and bug tracker
│   ├── verification_plan.md    # Detailed feature verification matrix
│   └── bug_log.md              # Hardware and simulation bug tracker
├── AGENTS.md                   # Strict development rules and AI interaction guardrails
├── .gitignore                  # Git exclusions for EDA compilation and temporary files
└── README.md                   # This project guide
```

---

## 3. Prerequisites

- **ModelSim - Intel FPGA Edition / QuestaSim**: `vlib`, `vlog`, and `vsim` must be accessible in your system `PATH` (e.g. `C:\intelFPGA_lite\19.1\modelsim_ase\win32aloem\`).
- **Intel Quartus Prime Lite Edition** (19.1 or compatible).
- **Python 3.8+**: Used to drive the regression suite.

---

## 4. Verification & Simulation Tooling

All simulations are executed via `sim/regress.py`. The runner compiles all dependencies into an isolated `sim/work/` library, saves per-test logs into `sim/logs/`, and detects test failures through exit codes and testbench log tags (`[PASS]`, `[FAIL]`, `[SUMMARY]`).

### Regression Commands

```bash
# 1. Run all regression unit tests (CLI batch mode)
python sim/regress.py

# 2. Run a specific test
python sim/regress.py --test i2c
python sim/regress.py --test uart_tx
python sim/regress.py --test led_coords

# 3. Open ModelSim GUI with isolated waveform (.wlf) and all signals added
python sim/regress.py --test uart_tx --gui

# 4. Clean compiled libraries, waveform databases, and log files
python sim/regress.py --clean

# 5. Force running tests marked as disabled/license-constrained
python sim/regress.py --test mpu_controller --force
```

### Registered Tests in Regression Suite

| Test Name | Top Module | Files | Status |
| :--- | :--- | :--- | :--- |
| `i2c` | `tb_i2c` | `rtl/i2c/i2c.v`, `tb/unit/tb_i2c.sv` | **PASS** |
| `uart_tx` | `tb_uart_tx` | `rtl/uart/uart_tx.v`, `tb/unit/tb_uart_tx.sv` | **PASS** |
| `led_coords` | `mpu6050_coords_tb` | `rtl/led_8x8/mpu6050_to_led_coords.v`, `tb/unit/mpu6050_coords_tb.sv` | **PASS** |
| `mpu_controller` | `tb_mpu` | `rtl/top/mpu_6050_controller.v`, `tb/unit/tb_mpu_6050_controller.sv` | **PASS** (Changed to $urandom_range)|
| `max7219_matrix` | `tb_max7219_matrix` | `rtl/led_8x8/max7219_matrix.v`, `tb/unit/tb_max7219_matrix.sv` | **PASS** |
| `led_display` | `tb_led_display` | `rtl/led_8x8/mpu6050_led_display.v`, `tb/unit/tb_led_display.sv` | **PASS** |
| `mpu6050_top` | `tb_mpu6050_top` | `rtl/top/mpu6050_top.v`, `tb/system/tb_mpu6050_top.sv` | **PASS** |


---

## 5. Engineering Standards & Contribution Rules

Please refer to [`AGENTS.md`](file:///c:/Users/DELL/Desktop/Project_mpu6050/AGENTS.md) for strict guardrails:
1. **Never edit or generate files inside `rtl/` or `tb/` directly.** The designer implements all RTL logic and testbenches.
2. **All identified RTL defects must be logged in [`docs/bug_log.md`](file:///c:/Users/DELL/Desktop/Project_mpu6050/docs/bug_log.md)** rather than patched automatically.
3. **Always simulate via `python sim/regress.py`.**
