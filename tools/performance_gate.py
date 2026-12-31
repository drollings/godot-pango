#!/usr/bin/env python3
"""External performance-policy gate (kept out of the legacy checker so its
calibration fingerprint stays untouched until the v2 static calibration).

Modes:
  verify-calibration  Validate report metrics + policy rules hash + file hashes.
  run                 Execute benchmark workloads, print measurements JSON.
  gate                Report-only while policy disabled; enforcing when enabled.
  --self-test-detector  Synthetic inverted-record detector test.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import os
import re
import subprocess
import sys
import tempfile
from pathlib import Path

TOOLS_DIR = Path(__file__).resolve().parent
ROOT = TOOLS_DIR.parent
sys.path.insert(0, str(TOOLS_DIR))

from calibration_common import verify_report  # noqa: E402

REPORT_ID = "performance-candidates-v1"
POLICY_PATH = TOOLS_DIR / "golden" / "performance_policy.json"
REPORT_PATH = TOOLS_DIR / "golden" / "performance_policy_calibration.json"


def rules_sha256(rules: dict) -> str:
    canonical = json.dumps(rules, sort_keys=True, separators=(",", ":"))
    return hashlib.sha256(canonical.encode("utf-8")).hexdigest()


def load_policy() -> dict:
    return json.loads(POLICY_PATH.read_text(encoding="utf-8"))


def verify_calibration() -> tuple[bool, list[str]]:
    problems: list[str] = []
    ok, report_problems = verify_report(REPORT_PATH, REPORT_ID)
    problems.extend(report_problems)
    if not POLICY_PATH.exists():
        return False, problems + [f"policy missing: {POLICY_PATH}"]
    policy = load_policy()
    if policy.get("schema_version") != 1:
        problems.append("policy schema_version is not 1")
    if policy.get("report_id") != REPORT_ID:
        problems.append("policy report_id mismatch")
    expected = rules_sha256(policy.get("rules", {}))
    if policy.get("rules_sha256") != expected:
        problems.append("policy rules_sha256 mismatch (recalibrate before activation)")
    # Production constants must mirror policy candidate flags exactly.
    rules = policy.get("rules", {})
    flags = rules.get("candidate_flags", {})
    const_checks = [
        ("scripts/game_drawing.gd", "USE_NATIVE_ELLIPSE", ("bool", flags.get("native_ellipse"))),
        ("scripts/game_drawing.gd", "NATIVE_ELLIPSE_AA_FILL", ("bool", flags.get("native_ellipse_antialiased_fill"))),
        ("scripts/game_drawing.gd", "NATIVE_ELLIPSE_AA_OUTLINE", ("bool", flags.get("native_ellipse_antialiased_outline"))),
        ("scripts/entities/effect_node.gd", "USE_MULTIMESH_SHARDS", ("bool", flags.get("effects_multimesh_shards"))),
        ("scripts/board_layer_node.gd", "WALL_SHAKE_LAYER_MODE", ("str", flags.get("wall_shake_layer_mode"))),
    ]
    for rel, const_name, (kind, expected) in const_checks:
        path = ROOT / rel
        if not path.exists():
            problems.append(f"policy constant file missing: {rel}")
            continue
        match = re.search(rf"^const {const_name}(?::\s*\w+)?\s*:?=\s*(.+)$", path.read_text(encoding="utf-8"), re.M)
        if match is None:
            problems.append(f"policy constant missing: {rel}::{const_name}")
            continue
        literal = match.group(1).strip()
        if kind == "bool":
            actual = literal == "true"
        else:
            actual = literal.strip('"')
        if actual != expected:
            problems.append(f"policy constant mismatch: {rel}::{const_name}={actual!r} != policy {expected!r}")
    for rel, digest in policy.get("candidate_files", {}).items():
        if rel == "__combined__":
            continue
        path = ROOT / rel
        if not path.exists():
            problems.append(f"candidate file missing: {rel}")
            continue
        actual = hashlib.sha256(path.read_bytes()).hexdigest()
        if actual != digest:
            problems.append(f"candidate file stale: {rel}")
    return (not problems), problems


def run_benchmarks() -> tuple[int, list[dict]]:
    godot = os.environ.get("GODOT", "godot")
    with tempfile.TemporaryDirectory(prefix="pango-perf-run-") as td:
        base = Path(td)
        for sub in ("home", "config", "data"):
            (base / sub).mkdir()
        env = dict(os.environ)
        env.update({
            "HOME": str(base / "home"),
            "XDG_CONFIG_HOME": str(base / "config"),
            "XDG_DATA_HOME": str(base / "data"),
        })
        proc = subprocess.run(
            [godot, "--headless", "--path", str(ROOT), "--script",
             "res://tools/benchmark_workloads.gd"],
            capture_output=True, text=True, env=env, timeout=300,
        )
        rows: list[dict] = []
        for line in proc.stdout.splitlines():
            if line.startswith("BENCH "):
                rows.append(json.loads(line[len("BENCH "):]))
        return proc.returncode, rows


def self_test_detector() -> int:
    import check_quality

    cases = [
        {"check": "x", "expected_fire": False, "fired": True},
        {"check": "x", "expected_fire": True, "fired": False},
    ]
    metrics = check_quality.compute_check_metrics(cases, "x", "TC-OUTCOME", True)
    if metrics["precision"] != 0.0 or metrics["recall"] != 0.0 or not metrics["controls_clean"] is False:
        print("performance gate self-test FAIL: inverted records not rejected", file=sys.stderr)
        return 1
    print("self-test OK   inverted synthetic records rejected by metric evaluator")
    return 0


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("mode", choices=["verify-calibration", "run", "gate"], nargs="?", default="gate")
    parser.add_argument("--verify-enabled", action="store_true")
    parser.add_argument("--self-test-detector", action="store_true")
    args = parser.parse_args(argv)
    if args.self_test_detector:
        return self_test_detector()
    if args.mode == "verify-calibration":
        ok, problems = verify_calibration()
        for problem in problems:
            print(f"performance verify: {problem}", file=sys.stderr)
        if ok:
            print("performance verify: OK")
            return 0
        return 1
    if args.mode == "run":
        rc, rows = run_benchmarks()
        print(json.dumps(rows, indent=2, sort_keys=True))
        return rc
    # gate
    policy = load_policy() if POLICY_PATH.exists() else {}
    enabled = bool(policy.get("enabled", False))
    if args.verify_enabled and not enabled:
        print("performance gate: policy is not enabled (--verify-enabled requires enabled)", file=sys.stderr)
        return 1
    if not enabled:
        print("performance policy disabled (report-only)")
        return 0
    ok, problems = verify_calibration()
    if not ok:
        for problem in problems:
            print(f"performance gate: {problem}", file=sys.stderr)
        return 1
    rc, rows = run_benchmarks()
    if rc != 0:
        print("performance gate: benchmark run failed", file=sys.stderr)
        return 1
    for row in rows:
        if not row.get("preconditions_ok", False):
            print(f"performance gate: precondition failed for {row.get('scenario')}", file=sys.stderr)
            return 1
    print(json.dumps(rows, indent=2, sort_keys=True))
    print("performance gate: OK (preconditions verified; ratio budgets report-only until paired baseline harness)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
