# Agent Verification & Engineering Guidelines

This repository (`Project_mpu6050`) enforces strict separation of concerns between automated tooling / infrastructure engineering and hardware logic / verification testbench design. Any AI assistant or automation agent operating in this repository must strictly adhere to the following rules.

---

## 1. Critical Guardrails (Zero-Tolerance Rules)

1. **NEVER modify, rewrite, format, or generate files inside `rtl/` or `tb/`** unless explicitly instructed by the user in the prompt.
   - The user writes and maintains all RTL modules and verification testbenches.
   - Agents are restricted to managing project infrastructure, automation scripts (`sim/regress.py`), Quartus scripts (`fpga/`), and documentation (`docs/`, `README.md`).
2. **DO NOT fix RTL or Testbench bugs automatically.**
   - If an RTL bug, interface mismatch, or testbench limitation is identified, record it in [`docs/bug_log.md`](file:///c:/Users/DELL/Desktop/Project_mpu6050/docs/bug_log.md) as a candidate entry for user review.

---

## 2. Simulation & Regression Execution

- **Single Source of Truth**: All simulations must be run via the Python regression runner:
  ```bash
  python sim/regress.py               # Run all active regression testcases
  python sim/regress.py --test <name> # Run a specific unit testcase
  python sim/regress.py --test <name> --gui # Launch ModelSim waveform GUI
  python sim/regress.py --clean       # Remove work/, logs/, and temporary artifacts
  ```
- **Do NOT execute loose `vlib`/`vlog`/`vsim` commands in the repository root.**
- All compiled simulation artifacts and waveform files must reside in:
  - Compiled work library: `sim/work/`
  - Per-test compile & sim logs: `sim/logs/<test_name>_compile.log`, `sim/logs/<test_name>_sim.log`
  - Isolated WLF databases: `sim/logs/<test_name>.wlf`

---

## 3. Testbench Logging & Pass/Fail Standards

All testbenches inside `tb/` follow standardized console output formats monitored by the regression runner:
- Individual assertion/step pass: `[PASS] <description>`
- Individual assertion/step fail: `[FAIL] <description>`
- Fatal/unrecoverable error: `$fatal(1, "[FAIL] <description>")`
- Final status summary: `[SUMMARY] PASS <details>`
- Regression regex pattern:
  - Fails if `[FAIL]`, `[ERROR]`, `Fatal:`, or `Error:` appears in the simulation log, or if ModelSim reports `Errors: > 0`.

---

## 4. Directory Structure Conventions

```text
Project_mpu6050/
├── rtl/
│   ├── i2c/        # I2C Master physical layer & protocol engine
│   ├── uart/       # UART TX serial transmitter
│   ├── led_8x8/    # MAX7219 SPI driver & coordinate mapper
│   └── top/        # MPU6050 FSM controller & top-level integration
├── tb/
│   ├── unit/       # Unit testbenches for individual RTL modules
│   ├── bfm/        # Bus Functional Models (e.g. I2C slave / MPU6050 model)
│   └── system/     # Chip-level / system integration testbenches
├── sim/
│   ├── regress.py  # Automated regression runner (CLI + GUI)
│   ├── work/       # (Generated) ModelSim compiled work library
│   └── logs/       # (Generated) Simulation logs and .wlf waveforms
├── fpga/           # Quartus Prime project files (.qpf, .qsf), SDC constraints
└── docs/
    ├── verification_plan.md # Test plan mapping features to testcases
    └── bug_log.md           # Defect tracker for RTL & verification issues
```
