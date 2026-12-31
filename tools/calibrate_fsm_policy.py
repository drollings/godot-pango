#!/usr/bin/env python3
"""Run the FSM policy case driver under Godot and publish the report."""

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

import hashlib  # noqa: E402

from calibration_common import metrics_from_cases, verify_report, write_report  # noqa: E402
from check_boot_log import find_errors  # noqa: E402

REPORT_ID = "fsm-policy-v1"
POLICY_FILES = ["scripts/fsm_policy.gd"]


def _run_driver(mode: str) -> tuple[int, list[dict]]:
    godot = os.environ.get("GODOT", "godot")
    with tempfile.TemporaryDirectory(prefix="pango-fsm-cal-") as td:
        base = Path(td)
        for sub in ("home", "config", "data"):
            (base / sub).mkdir()
        cases_path = base / "cases.json"
        env = dict(os.environ)
        env.update({
            "HOME": str(base / "home"),
            "XDG_CONFIG_HOME": str(base / "config"),
            "XDG_DATA_HOME": str(base / "data"),
            "FSM_POLICY_CASES_OUT": str(cases_path),
            "FSM_POLICY_MODE": mode,
        })
        started = time.time()
        proc = subprocess.run(
            [godot, "--headless", "--path", str(ROOT), "--script", "res://tools/calibrate_fsm_policy.gd"],
            capture_output=True, text=True, env=env, timeout=120,
        )
        output = proc.stdout + proc.stderr
        errors = find_errors(output)
        if proc.returncode != 0 or errors or not cases_path.exists():
            print(output[-4000:], file=sys.stderr)
            print(f"fsm policy calibration ({mode}): driver failed rc={proc.returncode} errors={errors}", file=sys.stderr)
            return 1, []
        return 0, json.loads(cases_path.read_text(encoding="utf-8"))


def verify_production() -> int:
    report_path = TOOLS_DIR / "golden" / "fsm_policy_calibration.json"
    ok, problems = verify_report(report_path, REPORT_ID)
    if not ok:
        for problem in problems:
            print(f"fsm production proof: {problem}", file=sys.stderr)
        return 1
    rc, cases = _run_driver("production")
    if rc != 0:
        return rc
    checks = metrics_from_cases(cases, {"fsm_transition_policy": {"precision": 1.0, "recall": 1.0}})
    if not all(c["passed"] for c in checks.values()):
        print(f"fsm production proof: metrics failed {checks}", file=sys.stderr)
        return 1
    report = json.loads(report_path.read_text(encoding="utf-8"))
    cases_blob = json.dumps(cases, sort_keys=True).encode("utf-8")
    report["production_verification"] = {
        "ok": True,
        "cases": len(cases),
        "cases_sha256": hashlib.sha256(cases_blob).hexdigest(),
    }
    report_path.write_text(json.dumps(report, indent=2, sort_keys=True) + "\n", encoding="utf-8")
    print(f"fsm production proof: OK ({len(cases)} production cases)")
    return 0


def main() -> int:
    if "--verify-production" in sys.argv:
        return verify_production()
    godot = os.environ.get("GODOT", "godot")
    durations: list[float] = []
    with tempfile.TemporaryDirectory(prefix="pango-fsm-cal-") as td:
        base = Path(td)
        for sub in ("home", "config", "data"):
            (base / sub).mkdir()
        cases_path = base / "cases.json"
        env = dict(os.environ)
        env.update({
            "HOME": str(base / "home"),
            "XDG_CONFIG_HOME": str(base / "config"),
            "XDG_DATA_HOME": str(base / "data"),
            "FSM_POLICY_CASES_OUT": str(cases_path),
        })
        started = time.time()
        proc = subprocess.run(
            [godot, "--headless", "--path", str(ROOT), "--script", "res://tools/calibrate_fsm_policy.gd"],
            capture_output=True, text=True, env=env, timeout=120,
        )
        durations.append(time.time() - started)
        output = proc.stdout + proc.stderr
        errors = find_errors(output)
        if proc.returncode != 0 or errors or not cases_path.exists():
            print(output[-4000:], file=sys.stderr)
            print(f"fsm policy calibration: driver failed rc={proc.returncode} errors={errors}", file=sys.stderr)
            return 1
        cases = json.loads(cases_path.read_text(encoding="utf-8"))
    report_path = TOOLS_DIR / "golden" / "fsm_policy_calibration.json"
    report = write_report(
        report_path, REPORT_ID, cases, POLICY_FILES,
        required={"fsm_transition_policy": {"precision": 1.0, "recall": 1.0}},
        extra={
            "constants": {"MAX_DEFERRED_TRANSITIONS": 64},
            "driver_seconds_median": statistics.median(durations),
            "production_proof": {"status": "candidate_model_only"},
        },
    )
    all_passed = all(c["passed"] for c in report["checks"].values())
    print(f"fsm policy calibration: {len(cases)} cases, passed={all_passed}")
    for check_id, metrics in sorted(report["checks"].items()):
        print(f"  {check_id}: precision={metrics['precision']} recall={metrics['recall']} fp={metrics['fp']} fn={metrics['fn']}")
    return 0 if all_passed else 1


if __name__ == "__main__":
    raise SystemExit(main())
