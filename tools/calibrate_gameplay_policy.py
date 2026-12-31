#!/usr/bin/env python3
"""Gameplay behavior calibration driver/verifier.

Runs the GDScript observed-behavior driver in an isolated HOME/XDG, then
aggregates raw cases with the shared calibration metrics (one confusion
matrix definition for every policy). Held-out criteria are pre-registered
and never edited down after seeing results:

- chew behavior (TC-EXACT-CONTRACT): held-out precision >= 0.95,
  recall >= 0.90, zero false chews on must-not-chew controls, zero
  dig-caused damage, zero script errors.
- paired sabotage detector (TC-OUTCOME): held-out recall >= 0.90,
  false-positive rate <= 0.10.

Positive class is explicit per check: for chew_behavior the positive event
is "expected chew behavior occurred"; for paired_sabotage it is "sabotaged
configuration correctly rejected". Bot clearability on endless rounds is
an informational TC-OUTCOME metric about the test bot only; it never
fails this gate and is never presented as a human-difficulty claim.
"""

from __future__ import annotations

import argparse
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

TOOLS_DIR = Path(__file__).resolve().parent
ROOT = TOOLS_DIR.parent
sys.path.insert(0, str(TOOLS_DIR))

import calibration_common  # noqa: E402

REPORT_PATH = ROOT / "tools" / "golden" / "gameplay_policy_calibration.json"
RAW_REPORT_PATH = ROOT / "tools" / "golden" / "calibration_report.json"
REPORT_ID = "gameplay-behavior-v1"
DRIVER_FILES = [
    "tools/calibrate_heuristics.gd",
    "tools/gameplay_calibration_cases.gd",
    "tools/calibrate_bot_seeds.gd",
    "tools/bot_seeds.gd",
    "tools/simulation_oracle.gd",
    "tools/board_test_fixture.gd",
    "tools/arcade_bot.gd",
    "scripts/entities/enemy.gd",
    "scripts/grid/block_system.gd",
    "scripts/game_tuning.gd",
    "scripts/grid/round_director.gd",
    "scripts/grid/combat_system.gd",
]
CHEW_REQUIRED = {"precision": 0.95, "recall": 0.90}
SABOTAGE_REQUIRED = {"precision": 0.90, "recall": 0.90}


def godot_bin() -> str:
    return os.environ.get("GODOT") or shutil.which("godot") or "godot"


def run_driver(extra_args: list[str], timeout: int = 1500) -> tuple[int, str]:
    with tempfile.TemporaryDirectory(prefix="pango-gp-cal-") as td:
        env = dict(os.environ)
        env["HOME"] = td
        env["XDG_CONFIG_HOME"] = str(Path(td) / ".config")
        out_path = str(Path(td) / "raw_cases.json")
        cmd = [
            godot_bin(), "--headless", "--path", str(ROOT),
            "--script", "res://tools/calibrate_heuristics.gd",
            "--", f"--cases-out={out_path}", *extra_args,
        ]
        proc = subprocess.run(cmd, cwd=str(ROOT), env=env, capture_output=True,
                              text=True, timeout=timeout)
        output = proc.stdout + proc.stderr
        if "SCRIPT ERROR" in output:
            for line in output.splitlines():
                if "SCRIPT ERROR" in line:
                    print(f"driver script error: {line}", file=sys.stderr)
            return 1, output
        raw_path = Path(out_path)
        if not raw_path.exists():
            print("driver produced no raw cases file", file=sys.stderr)
            print(output[-3000:], file=sys.stderr)
            return 1, output
        raw = json.loads(raw_path.read_text(encoding="utf-8"))
        if proc.returncode != 0:
            tail = "\n".join(output.splitlines()[-15:])
            print(f"driver rc={proc.returncode}; output tail:\n{tail}", file=sys.stderr)
        return proc.returncode, json.dumps(raw)


def _metrics(cases: list[dict], check: str) -> dict:
    selected = [c for c in cases if c["check"] == check]
    return calibration_common.metrics_from_cases(selected, {check: {"precision": 0.0, "recall": 0.0}})[check]


def _tuning_threshold() -> int:
    text = (ROOT / "scripts" / "game_tuning.gd").read_text(encoding="utf-8")
    match = re.search(r"CHEW_SHORTCUT_MIN_SAVING_CELLS\D*?=\s*(\d+)", text)
    return int(match.group(1)) if match else -1


def wilson_interval(successes: int, total: int) -> dict:
    if total <= 0:
        return {"low": 0.0, "high": 1.0}
    z = 1.96
    p = successes / total
    denom = 1.0 + z * z / total
    centre = (p + z * z / (2 * total)) / denom
    half = (z * (p * (1 - p) / total + z * z / (4 * total * total)) ** 0.5) / denom
    return {"low": max(0.0, centre - half), "high": min(1.0, centre + half)}


def evaluate(raw: dict) -> tuple[bool, list[str], dict]:
    problems: list[str] = []
    chew = raw.get("chew_cases", [])
    paired = raw.get("paired_cases", [])
    held_chew = [c for c in chew if c.get("split") == "held_out"]
    held_paired = [c for c in paired if c.get("split") == "held_out"]
    sel_chew = [c for c in chew if c.get("split") == "selection"]
    chew_held = _metrics(held_chew, "chew_behavior") if held_chew else {}
    chew_sel = _metrics(sel_chew, "chew_behavior") if sel_chew else {}
    paired_held = _metrics(held_paired, "paired_sabotage") if held_paired else {}
    if chew_held.get("precision", 0.0) < CHEW_REQUIRED["precision"]:
        problems.append(f"chew held-out precision {chew_held.get('precision')} < {CHEW_REQUIRED['precision']}")
    if chew_held.get("recall", 0.0) < CHEW_REQUIRED["recall"]:
        problems.append(f"chew held-out recall {chew_held.get('recall')} < {CHEW_REQUIRED['recall']}")
    if chew_held.get("fp", 1) != 0:
        problems.append(f"chew held-out false chews fp={chew_held.get('fp')} (must be 0)")
    dig = [c["id"] for c in chew if c.get("dig_caused")]
    if dig:
        problems.append(f"dig-caused damage in cases: {dig[:5]}")
    errs = [c["id"] for c in chew if c.get("error")]
    if errs:
        problems.append(f"observed-runner errors in cases: {errs[:5]}")
    if paired_held.get("recall", 0.0) < SABOTAGE_REQUIRED["recall"]:
        problems.append(f"paired sabotage held-out recall {paired_held.get('recall')} < {SABOTAGE_REQUIRED['recall']}")
    if paired_held.get("false_positive_rate", 1.0) > 0.10:
        problems.append(f"paired sabotage held-out FPR {paired_held.get('false_positive_rate')} > 0.10")
    summary = {
        "chew_held_out": chew_held,
        "chew_selection": chew_sel,
        "paired_held_out": paired_held,
        "chew_cases": len(chew),
        "paired_cases": len(paired),
    }
    return (not problems), problems, summary


def calibrate() -> int:
    rc, payload = run_driver([])
    try:
        raw = json.loads(payload)
    except (json.JSONDecodeError, TypeError):
        print(f"gameplay calibration driver failed (rc={rc}, no raw cases)", file=sys.stderr)
        return 1
    ok, problems, summary = evaluate(raw)
    if rc != 0:
        print(f"gameplay calibration driver exited rc={rc}; evaluating raw cases anyway", file=sys.stderr)
        ok = False
    for problem in problems:
        print(f"gameplay calibration: {problem}", file=sys.stderr)
    if not ok:
        print("gameplay calibration: held-out criteria not met; policy report not written", file=sys.stderr)
        return 1
    cases = list(raw.get("chew_cases", [])) + list(raw.get("paired_cases", []))
    kept = []
    for case in cases:
        kept.append({
            "id": case["id"],
            "check": case["check"],
            "axis": case["axis"],
            "split": case.get("split", ""),
            "group": case.get("group", ""),
            "expected_fire": bool(case["expected_fire"]),
            "fired": bool(case["fired"]),
        })
    endless = raw.get("endless_clearability", {})
    total = int(endless.get("total", 0))
    cleared = int(endless.get("cleared_count", 0))
    extra = {
        "positive_class": {
            "chew_behavior": "expected_chew_behavior",
            "paired_sabotage": "sabotaged_configuration_rejected",
        },
        "observation_seconds": raw.get("selected_window_s"),
        "selection_window_s": raw.get("selected_window_s"),
        "selection_split_used_for_window_choice": True,
        "chew_threshold_cells": _tuning_threshold(),
        "held_out_metrics": {
            "chew_behavior": summary["chew_held_out"],
            "paired_sabotage": summary["paired_held_out"],
        },
        "selection_metrics": {"chew_behavior": summary["chew_selection"]},
        "paired_sabotage_controls": {
            "ok": bool(raw.get("paired_controls_ok", False)),
            "candidate_seed_budget": raw.get("candidate_seed_budget"),
            "sabotage_profile": raw.get("sabotage_profile"),
            "trials_k": raw.get("paired_trials_k"),
        },
        "endless_clearability_bot_capability": {
            "axis": "TC-OUTCOME",
            "policy": "informational bot-capability metric; human difficulty not inferred",
            "cleared_count": cleared,
            "total": total,
            "cleared_fraction": (cleared / total) if total else 0.0,
            "wilson_95": wilson_interval(cleared, total),
            "rows": endless.get("rows", []),
        },
        "input_file_hashes": calibration_common.sha256_files(DRIVER_FILES),
    }
    required = {"chew_behavior": CHEW_REQUIRED, "paired_sabotage": SABOTAGE_REQUIRED}
    calibration_common.write_report(REPORT_PATH, REPORT_ID, kept, DRIVER_FILES, required=required, extra=extra)
    print(f"gameplay calibration: OK ({len(kept)} cases, chew held-out "
          f"p={summary['chew_held_out'].get('precision')} r={summary['chew_held_out'].get('recall')})")
    return 0


def verify() -> int:
    problems: list[str] = []
    ok, found = calibration_common.verify_report(REPORT_PATH, REPORT_ID)
    problems.extend(found)
    if not REPORT_PATH.exists():
        problems.append("gameplay policy report missing")
    else:
        report = json.loads(REPORT_PATH.read_text(encoding="utf-8"))
        held = report.get("held_out_metrics", {})
        chew = held.get("chew_behavior", {})
        paired = held.get("paired_sabotage", {})
        if chew.get("precision", 0.0) < CHEW_REQUIRED["precision"] or chew.get("recall", 0.0) < CHEW_REQUIRED["recall"]:
            problems.append("held-out chew metrics below pre-registered thresholds")
        if chew.get("fp", 1) != 0:
            problems.append("held-out chew fp must be 0")
        if paired.get("recall", 0.0) < SABOTAGE_REQUIRED["recall"] or paired.get("false_positive_rate", 1.0) > 0.10:
            problems.append("held-out paired sabotage metrics below thresholds")
        if not report.get("paired_sabotage_controls", {}).get("ok"):
            problems.append("paired_sabotage_controls.ok is not true")
        if report.get("chew_threshold_cells") != _tuning_threshold():
            problems.append("chew_threshold_cells stale vs GameTuning")
        for rel, expected in report.get("input_file_hashes", {}).items():
            if rel == "__combined__":
                continue
            actual = calibration_common.sha256_files([rel])[rel]
            if actual != expected:
                problems.append(f"input file stale: {rel}")
    if RAW_REPORT_PATH.exists():
        raw = json.loads(RAW_REPORT_PATH.read_text(encoding="utf-8"))
        cg = raw.get("control_group", {})
        chew_sec = raw.get("chew_saving", {})
        if not cg.get("ok"):
            problems.append("calibration_report control_group.ok is not true")
        if not chew_sec.get("must_not_fire_control_ok"):
            problems.append("calibration_report chew_saving.must_not_fire_control_ok is not true")
    else:
        problems.append("calibration_report.json missing")
    for problem in problems:
        print(f"gameplay verify: {problem}", file=sys.stderr)
    if problems:
        return 1
    print("gameplay verify: OK")
    return 0


def self_test_detector() -> int:
    rc, payload = run_driver(["--chew-only", "--canonical", "--inject-fault=chew-never"], timeout=600)
    if rc != 0:
        print("self-test chew-never driver failed", file=sys.stderr)
        return 1
    raw = json.loads(payload)
    _ok, _problems, summary = evaluate(raw)
    chew = summary["chew_held_out"]
    if chew.get("fn", 0) == 0 or chew.get("recall", 1.0) >= CHEW_REQUIRED["recall"]:
        print("self-test FAILED: chew-never fault was not detected", file=sys.stderr)
        return 1
    rc, payload = run_driver(["--chew-only", "--inject-fault=sabotage-always-pass"], timeout=600)
    if rc != 0:
        print("self-test sabotage stub driver failed", file=sys.stderr)
        return 1
    raw = json.loads(payload)
    _ok, _problems, summary = evaluate(raw)
    paired = summary["paired_held_out"]
    if paired.get("recall", 1.0) >= SABOTAGE_REQUIRED["recall"]:
        print("self-test FAILED: sabotage-always-pass fault was not detected", file=sys.stderr)
        return 1
    print("gameplay self-test detector: OK (both injected faults rejected)")
    return 0


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("command", nargs="?", default="calibrate", choices=["calibrate", "verify"])
    parser.add_argument("--self-test-detector", action="store_true")
    args = parser.parse_args(argv)
    if args.self_test_detector:
        return self_test_detector()
    if args.command == "verify":
        return verify()
    return calibrate()


if __name__ == "__main__":
    raise SystemExit(main())
