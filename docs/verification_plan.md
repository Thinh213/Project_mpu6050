# Verification Plan (VPLAN)

## 1. Overview
This verification plan tracks coverage of functional features across individual IP blocks (unit level) and the integrated system (system level) for the MPU-6050 FPGA interfacing project.

## 2. Verification Plan Table

| Test ID | Module | Feature / Scenario | Expected Result | Status |
| :--- | :--- | :--- | :--- | :--- |
| **UNIT-I2C-01** | `rtl/i2c/i2c.v` | Reset & Idle State Verification | SCL/SDA tri-stated high, `busy=0`, `done_tick=0` | PASS |
| **UNIT-I2C-02** | `rtl/i2c/i2c.v` | Standard START & STOP sequence | Correct physical timing and phase ticks | PASS |
| **UNIT-I2C-03** | `rtl/i2c/i2c.v` | Single-byte Write with Slave ACK | Data shifted out MSB-first, ACK detected, `ack_error=0` | PASS |
| **UNIT-I2C-04** | `rtl/i2c/i2c.v` | Single-byte Write with Slave NACK | NACK captured on SDA, `ack_error=1` flagged | PASS |
| **UNIT-I2C-05** | `rtl/i2c/i2c.v` | 2-byte Burst Read with Master ACK/NACK | First byte followed by ACK (0), second by NACK (1) | PASS |
| **UNIT-I2C-06** | `rtl/i2c/i2c.v` | Repeated START without STOP | Protocol monitor verifies 2 STARTs and 1 STOP | PASS |
| **UNIT-UART-01** | `rtl/uart/uart_tx.v` | Reset & Idle Line Level | TX pin stays high (`1'b1`), `tx_busy=0`, `tx_done=0` | PASS |
| **UNIT-UART-02** | `rtl/uart/uart_tx.v` | Single byte transmission (0xA3) | Start bit (0), 8 data bits (LSB-first), stop bit (1) | PASS |
| **UNIT-UART-03** | `rtl/uart/uart_tx.v` | Corner bytes (0x00 and 0xFF) | Correct frame boundaries and single-cycle `tx_done` | PASS |
| **UNIT-UART-04** | `rtl/uart/uart_tx.v` | Busy rejection | New `tx_start` ignored while `tx_busy=1` | PASS |
| **UNIT-UART-05** | `rtl/uart/uart_tx.v` | Back-to-back transmission (5 frames) | All 5 frames emitted with valid inter-frame spacing | PASS |
| **UNIT-COORD-01**| `rtl/led_8x8/mpu6050_to_led_coords.v` | Reset default coordinate | Center coordinates (row=4, col=4), `pixel_valid=0` | PASS |
| **UNIT-COORD-02**| `rtl/led_8x8/mpu6050_to_led_coords.v` | Tilt coordinate mapping | Tilt delta translated to row/col offset with clipping | PASS |
| **UNIT-COORD-03**| `rtl/led_8x8/mpu6050_to_led_coords.v` | Extreme value boundary clipping | Values out of [0, 7] clipped to min (0) and max (7) | PASS |
| **UNIT-CTRL-01** | `rtl/top/mpu_6050_controller.v` | MPU6050 power wakeup initialization | Wakes up MPU6050 by writing 0x00 to reg 0x6B | PASS |
| **UNIT-CTRL-02** | `rtl/top/mpu_6050_controller.v` | Periodic 6-byte burst acceleration read | Burst read from 0x3B..0x40 into X, Y, Z registers | BLOCKED (BUG-002) |
| **UNIT-CTRL-03** | `rtl/top/mpu_6050_controller.v` | I2C ACK error / bus disconnect trap | Enters ERROR state and asserts `error_flag` | PENDING |
| **UNIT-MAX-01**  | `rtl/led_8x8/max7219_matrix.v` | MAX7219 SPI initialization stream | Configures decode, intensity, scan limit, shutdown | PLANNED |
| **UNIT-MAX-02**  | `rtl/led_8x8/max7219_matrix.v` | 8x8 bitmap SPI frame refresh | Refreshes 8 row registers via SPI DIN/CS/SCLK | PLANNED |
| **UNIT-DISP-01** | `rtl/led_8x8/mpu6050_led_display.v` | End-to-end Coord-to-Matrix integration | Valid coordinate shifts single dot across 8x8 grid | PLANNED |
| **SYS-TOP-01**   | `rtl/top/mpu6050_top.v` | Full system I2C to UART packet bridge | Emits 8-byte frame: `[0xAA, X_H, X_L, Y_H, Y_L, Z_H, Z_L, 0x55]` | PLANNED |
| **SYS-TOP-02**   | `rtl/top/mpu6050_top.v` | I2C error indicator on board LED | `led_error` asserts on missing I2C slave ACK | PLANNED |
