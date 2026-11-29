#!/usr/bin/env python3
"""
ModelSim Automated Regression Tooling
Project: Project_mpu6050
"""

import argparse
import os
import re
import shutil
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SIM_DIR = ROOT / "sim"
WORK_DIR = SIM_DIR / "work"
LOG_DIR = SIM_DIR / "logs"

# Registration table of all RTL + TB pairs in the workspace
TESTS = {
    "i2c": {
        "top": "tb_i2c",
        "files": [
            "rtl/i2c/i2c.v",
            "tb/unit/tb_i2c.sv",
        ],
    },
    "uart_tx": {
        "top": "tb_uart_tx",
        "files": [
            "rtl/uart/uart_tx.v",
            "tb/unit/tb_uart_tx.sv",
        ],
    },
    "led_coords": {
        "top": "mpu6050_coords_tb",
        "files": [
            "rtl/led_8x8/mpu6050_to_led_coords.v",
            "tb/unit/mpu6050_coords_tb.sv",
        ],
    },
    "mpu_controller": {
        "top": "tb_mpu",
        "files": [
            "rtl/top/mpu_6050_controller.v",
            "tb/unit/tb_mpu_6050_controller.sv",
        ],
        # tb_mpu_6050_controller.sv uses SystemVerilog class randomize() (Questasim license required).
        # ModelSim - Intel FPGA Edition disables randomize() (vlog-2186). Tracked in docs/bug_log.md (BUG-002).
        "disabled": False,
        "reason": "Requires QuestaSim for class randomize() (see docs/bug_log.md BUG-002; use --force to run)",
    },
    "max7219_matrix": {
        "top": "tb_max7219_matrix",
         "files": [
             "rtl/led_8x8/max7219_matrix.v",
             "tb/unit/tb_max7219_matrix.sv",
         ],
     },
     "mpu6050_led_display": {
        "top": "tb_led_display",
        "files": [
             "rtl/led_8x8/max7219_matrix.v",
             "rtl/led_8x8/mpu6050_to_led_coords.v",
             "rtl/led_8x8/mpu6050_led_display.v",
             "tb/unit/tb_led_display.sv",
         ],
     },
    "mpu6050_top": {
        "top": "tb_mpu6050_top",
        "files": [
            "rtl/i2c/i2c.v",
            "rtl/uart/uart_tx.v",
            "rtl/top/mpu_6050_controller.v",
            "rtl/top/mpu6050_top.v",
            "rtl/led_8x8/mpu6050_led_display.v",
            "rtl/led_8x8/max7219_matrix.v",
            "rtl/led_8x8/mpu6050_to_led_coords.v",
            "tb/system/tb_mpu6050_top.sv",
        ],
     },
}


def run_cmd(cmd, cwd=SIM_DIR):
    return subprocess.run(
        cmd,
        cwd=cwd,
        text=True,
        capture_output=True,
        encoding="utf-8",
        errors="replace",
    )


def clean():
    for path in [WORK_DIR, LOG_DIR]:
        if path.exists():
            shutil.rmtree(path, ignore_errors=True)
    for pattern in ["vsim.wlf", "wlft*", "transcript", "*.vcd"]:
        for p in list(ROOT.glob(pattern)) + list(SIM_DIR.glob(pattern)):
            if p.is_file():
                p.unlink(missing_ok=True)
    print("[CLEAN] Removed work, logs, transcript, and wlf files.")


def ensure_work():
    LOG_DIR.mkdir(parents=True, exist_ok=True)
    if not WORK_DIR.exists():
        res = run_cmd(["vlib", str(WORK_DIR)])
        if res.returncode != 0:
            print(res.stdout, res.stderr)
            sys.exit(1)


def run_test(name, cfg, gui=False, force=False):
    if cfg.get("disabled") and not force and not gui:
        return "SKIP", cfg.get("reason", "Disabled testcase")

    ensure_work()
    compile_log = LOG_DIR / f"{name}_compile.log"
    sim_log = LOG_DIR / f"{name}_sim.log"
    wlf_file = LOG_DIR / f"{name}.wlf"

    files = [str(ROOT / f) for f in cfg["files"]]
    missing = [f for f in files if not Path(f).exists()]
    if missing:
        return "SKIP", f"Missing file(s): {', '.join(missing)}"

    # 1. Compile
    vlog_cmd = ["vlog", "-sv", "-work", str(WORK_DIR), "-l", str(compile_log)] + files
    comp = run_cmd(vlog_cmd)
    if comp.returncode != 0:
        return "COMPILE_FAIL", f"See {compile_log.relative_to(ROOT)}"

    # 2. Simulate
    top = cfg["top"]
    if gui:
        do_cmd = f"view wave; add wave -r sim:/{top}/*; run -all; wave zoom full"
        vsim_cmd = [
            "vsim", "-gui", "-voptargs=+acc",
            "-wlf", str(wlf_file),
            "-lib", str(WORK_DIR),
            "-onfinish", "stop",
            top, "-do", do_cmd,
        ]
        subprocess.Popen(vsim_cmd, cwd=SIM_DIR)
        return "GUI_LAUNCHED", f"Opened {top} in ModelSim GUI"

    vsim_cmd = [
        "vsim", "-c", "-voptargs=+acc",
        "-wlf", str(wlf_file),
        "-l", str(sim_log),
        "-lib", str(WORK_DIR),
        top, "-do", "run -all; quit -f",
    ]
    sim = run_cmd(vsim_cmd)
    log_text = sim_log.read_text(encoding="utf-8", errors="ignore") if sim_log.exists() else sim.stdout

    has_fail_tag = bool(re.search(r"\[(FAIL|ERROR)\]|Fatal:|Error:", log_text, re.IGNORECASE))
    err_summary = re.search(r"Errors:\s*(\d+)", log_text)
    sim_errors = int(err_summary.group(1)) if err_summary else (0 if sim.returncode == 0 else 1)

    if sim.returncode != 0 or sim_errors > 0 or has_fail_tag:
        return "FAIL", f"Errors={sim_errors} | See {sim_log.relative_to(ROOT)}"
    return "PASS", f"Log: {sim_log.relative_to(ROOT)}"


def main():
    parser = argparse.ArgumentParser(description="ModelSim Regression Runner")
    parser.add_argument("--test", help="Run a single test by name")
    parser.add_argument("--gui", action="store_true", help="Launch ModelSim GUI for --test")
    parser.add_argument("--clean", action="store_true", help="Clean build & simulation artifacts")
    parser.add_argument("--force", action="store_true", help="Force running disabled tests (e.g. Questa-dependent)")
    args = parser.parse_args()

    if args.clean:
        clean()
        if not args.test:
            return

    if args.gui and not args.test:
        print("Error: --gui requires --test <name>")
        sys.exit(1)

    if args.test and args.test not in TESTS:
        print(f"Error: Unknown test '{args.test}'. Available: {', '.join(TESTS.keys())}")
        sys.exit(1)

    targets = {args.test: TESTS[args.test]} if args.test else TESTS
    results = []

    print(f"{'TEST':<18} | {'STATUS':<12} | DETAILS")
    print("-" * 72)
    for name, cfg in targets.items():
        status, detail = run_test(name, cfg, gui=args.gui, force=args.force)
        print(f"{name:<18} | {status:<12} | {detail}")
        results.append(status)

    if any(s in {"FAIL", "COMPILE_FAIL"} for s in results):
        sys.exit(1)


if __name__ == "__main__":
    main()
