# Hardware & Verification Bug Log

This document tracks all bugs, simulation anomalies, and RTL defects encountered across simulations and hardware runs.
Per **CRITICAL GUARDRAIL 2**, AI agents do not modify RTL or TB files directly to fix bugs; candidate defects are documented here for engineer verification.

---

## Bug Template (Copy for new entries)

```markdown
### [BUG-XXX] Short Title
- **Module Under Test**: `path/to/module.v`
- **Reported Date**: YYYY-MM-DD
- **Severity**: Critical | Major | Minor
- **Symptom on Hardware/Sim**: Description of incorrect behavior, hang, or error message.
- **Root Cause**: Detailed analysis of why the bug occurs.
- **Waveform Evidence**: Signal names, timestamps, or simulation log snippet.
- **RTL Fix (Candidate)**: Proposed fix to be reviewed and implemented by the designer.
- **Regression Status**: Open | Verified | Closed
```

---

## Active & Candidate Issues

### [BUG-001] Undeclared Module `mpu6050_rtl_controller` in Top-Level Integration
- **Module Under Test**: [`rtl/top/mpu6050_top.v`](file:///c:/Users/DELL/Desktop/Project_mpu6050/rtl/top/mpu6050_top.v#L62)
- **Reported Date**: 2026-11-25
- **Severity**: Critical (Elaboration/Compilation Blocker for top-level)
- **Symptom on Hardware/Sim**: Any synthesis or simulation compiling `mpu6050_top.v` will fail with an undefined module error for `mpu6050_rtl_controller`.
- **Root Cause**: At line 62 of `rtl/top/mpu6050_top.v`, the instance `u_i2c` instantiates module `mpu6050_rtl_controller`:
  ```verilog
  mpu6050_rtl_controller u_i2c (
      .clk       (clk),
      .reset_n   (reset_n),
      .cmd_start (cmd_start),
      ...
  ```
  However, the actual I2C master core in [`rtl/i2c/i2c.v`](file:///c:/Users/DELL/Desktop/Project_mpu6050/rtl/i2c/i2c.v#L1) is named `i2c` with an identical port interface.
- **Waveform Evidence**: N/A (Compilation failure during elaboration).
- **RTL Fix (Candidate)**:
  Change line 62 in `rtl/top/mpu6050_top.v` from:
  ```verilog
  mpu6050_rtl_controller u_i2c (
  ```
  to:
  ```verilog
  i2c u_i2c (
  ```
- **Regression Status**: Open (Candidate for designer verification).

---

### [BUG-002] Class `randomize()` Feature Locked Out in ModelSim Intel FPGA Edition
- **Module Under Test**: [`tb/unit/tb_mpu_6050_controller.sv`](file:///c:/Users/DELL/Desktop/Project_mpu6050/tb/unit/tb_mpu_6050_controller.sv#L100)
- **Reported Date**: 2026-11-25
- **Severity**: Major (Blocks unit simulation of MPU-6050 FSM under ModelSim Starter/Lite)
- **Symptom on Hardware/Sim**: Simulation starts, executes TEST 1 (Init) successfully, then aborts at 750 ns with:
  ```text
  ** Fatal: tb/unit/tb_mpu_6050_controller.sv(100): Unable to check out verification license for randomize() feature.
     Time: 750 ns  Iteration: 2  Process: /tb_mpu/#INITIAL#74
  ```
- **Root Cause**: `tb_mpu_6050_controller.sv` utilizes SystemVerilog OOP constrained-random feature:
  ```systemverilog
  class I2cTransaction;
      rand bit [7:0] raw_bytes [6];
      constraint c_data { foreach(raw_bytes[i]) raw_bytes[i] inside {[0:255]}; }
  ```
  And line 100 calls `assert(tr.randomize())`. ModelSim Intel FPGA Edition disables Questa verification extensions (`vlog-2186`) and halts on checkout.
- **Waveform Evidence**: `sim/logs/mpu_controller_sim.log` contains fatal error during phase 2.1.
- **RTL / TB Fix (Candidate)**:
  Replace class randomization with standard procedural random calls compatible with ModelSim Starter Edition:
  ```systemverilog
  for (int b = 0; b < 6; b++) begin
      tr.raw_bytes[b] = $urandom_range(0, 255);
  end
  ```
- **Regression Status**: Open (Testcase marked `disabled` in `sim/regress.py`; runnable via `python sim/regress.py --test mpu_controller --force`).
