#!/usr/bin/env python3
"""Run the input-policy case driver under Godot and publish the report."""

from __future__ import annotations

import json
import os
import statistics
import subprocess
import sys
import tempfile
import time
from pathlib import Path

TOOLS_DIR = Path(__file__).resolve().parent
ROOT = TOOLS_DIR.parent
sys.path.insert(0, str(TOOLS_DIR))

from calibration_common import write_report  # noqa: E402
from check_boot_log import find_errors  # noqa: E402

REPORT_ID = "input-policy-v1"
POLICY_FILES = [
    "scripts/config_value_result.gd",
    "scripts/config_payload_schema.gd",
    "scripts/resources/layout_rules.gd",
]


def main() -> int:
    godot = os.environ.get("GODOT", "godot")
    durations: list[float] = []
    with tempfile.TemporaryDirectory(prefix="pango-input-cal-") as td:
        base = Path(td)
        for sub in ("home", "config", "data"):
            (base / sub).mkdir()
        cases_path = base / "cases.json"
        env = dict(os.environ)
        env.update({
            "HOME": str(base / "home"),
            "XDG_CONFIG_HOME": str(base / "config"),
            "XDG_DATA_HOME": str(base / "data"),
            "INPUT_POLICY_CASES_OUT": str(cases_path),
        })
        started = time.time()
        proc = subprocess.run(
            [godot, "--headless", "--path", str(ROOT), "--script", "res://tools/calibrate_input_policies.gd"],
            capture_output=True, text=True, env=env, timeout=120,
        )
        durations.append(time.time() - started)
        output = proc.stdout + proc.stderr
        errors = find_errors(output)
        if proc.returncode != 0 or errors or not cases_path.exists():
            print(output[-4000:], file=sys.stderr)
            print(f"input policy calibration: driver failed rc={proc.returncode} errors={errors}", file=sys.stderr)
            return 1
        cases = json.loads(cases_path.read_text(encoding="utf-8"))
    counts: dict[str, int] = {}
    for case in cases:
        counts[case["check"]] = counts.get(case["check"], 0) + 1
    report_path = TOOLS_DIR / "golden" / "input_policy_calibration.json"
    report = write_report(
        report_path, REPORT_ID, cases, POLICY_FILES,
        required={
            "config_field_guard": {"precision": 1.0, "recall": 1.0},
            "keybinding_sanitizer": {"precision": 1.0, "recall": 1.0},
            "layout_runtime_guard": {"precision": 1.0, "recall": 1.0},
        },
        extra={
            "constants": {
                "MAX_LAYOUT_DIMENSION": 64,
                "MAX_LAYOUT_CELLS": 4096,
                "MAX_SAFE_JSON_INT": 9007199254740991,
            },
            "case_counts": counts,
            "driver_seconds_median": statistics.median(durations),
        },
    )
    all_passed = all(c["passed"] for c in report["checks"].values())
    print(f"input policy calibration: {len(cases)} cases, passed={all_passed}")
    for check_id, metrics in sorted(report["checks"].items()):
        print(f"  {check_id}: precision={metrics['precision']} recall={metrics['recall']} fp={metrics['fp']} fn={metrics['fn']}")
    return 0 if all_passed else 1


if __name__ == "__main__":
    raise SystemExit(main())
