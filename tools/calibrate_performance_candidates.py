#!/usr/bin/env python3
"""Run performance-candidate calibration and publish report + policy."""

from __future__ import annotations

import hashlib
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

from calibration_common import sha256_files, write_report  # noqa: E402
from check_boot_log import find_errors  # noqa: E402

REPORT_ID = "performance-candidates-v1"
REQUIRED = {
    "flat_bfs_correctness": {"precision": 1.0, "recall": 1.0},
    "bfs_cache_conditions": {"precision": 1.0, "recall": 1.0},
    "aistates_lookup": {"precision": 1.0, "recall": 1.0},
    "visual_dirty_predicate": {"precision": 1.0, "recall": 1.0},
}
CANDIDATE_FILES = [
    "scripts/distance_field.gd",
    "tools/candidates/flat_bfs_candidate.gd",
    "tools/candidates/visual_dirty_candidate.gd",
    "tools/benchmark_workloads.gd",
]


def run_driver() -> tuple[int, str, dict | None]:
    godot = os.environ.get("GODOT", "godot")
    with tempfile.TemporaryDirectory(prefix="pango-perf-cal-") as td:
        base = Path(td)
        for sub in ("home", "config", "data"):
            (base / sub).mkdir()
        cases_path = base / "cases.json"
        env = dict(os.environ)
        env.update({
            "HOME": str(base / "home"),
            "XDG_CONFIG_HOME": str(base / "config"),
            "XDG_DATA_HOME": str(base / "data"),
            "PERF_CANDIDATES_OUT": str(cases_path),
        })
        proc = subprocess.run(
            [godot, "--headless", "--path", str(ROOT), "--script",
             "res://tools/calibrate_performance_candidates.gd"],
            capture_output=True, text=True, env=env, timeout=300,
        )
        output = proc.stdout + proc.stderr
        errors = find_errors(output)
        payload = None
        if cases_path.exists():
            payload = json.loads(cases_path.read_text(encoding="utf-8"))
        if proc.returncode != 0 or errors or payload is None:
            return (proc.returncode if proc.returncode != 0 else 1), output, payload
        return 0, output, payload


def scripts_snapshot_hash() -> str:
    h = hashlib.sha256()
    for path in sorted((ROOT / "scripts").rglob("*.gd")):
        h.update(path.relative_to(ROOT).as_posix().encode("utf-8"))
        h.update(b"\0")
        h.update(path.read_bytes())
        h.update(b"\0")
    return h.hexdigest()


def rules_sha256(rules: dict) -> str:
    canonical = json.dumps(rules, sort_keys=True, separators=(",", ":"))
    return hashlib.sha256(canonical.encode("utf-8")).hexdigest()


def self_test_detector() -> int:
    # Synthetic confusion records: a tautological/inverted evaluator must fail.
    import check_quality

    cases = [
        {"check": "x", "expected_fire": False, "fired": True},
        {"check": "x", "expected_fire": True, "fired": False},
    ]
    metrics = check_quality.compute_check_metrics(cases, "x", "TC-OUTCOME", True)
    if metrics["precision"] != 0.0 or metrics["recall"] != 0.0:
        print("perf detector self-test FAIL: inverted records not rejected", file=sys.stderr)
        return 1
    print("self-test OK   inverted synthetic records score precision/recall 0")
    return 0


def main() -> int:
    if "--self-test-detector" in sys.argv:
        return self_test_detector()
    started = time.time()
    rc, output, payload = run_driver()
    if rc != 0 or payload is None:
        print(output[-4000:], file=sys.stderr)
        print(f"performance candidate calibration: driver failed rc={rc}", file=sys.stderr)
        return 1
    cases = payload["cases"]
    measurements = payload.get("measurements", {})
    report_path = TOOLS_DIR / "golden" / "performance_policy_calibration.json"
    report = write_report(
        report_path, REPORT_ID, cases, CANDIDATE_FILES, required=REQUIRED,
        extra={"measurements": measurements},
    )
    all_passed = all(c["passed"] for c in report["checks"].values())
    flat_ratio = float(measurements.get("flat_bfs_ratio", 999.0))
    rules = {
        "candidate_flags": {
            "flat_bfs": bool(all_passed and flat_ratio <= 1.0),
            "exact_dirty": bool(report["checks"].get("visual_dirty_predicate", {}).get("passed", False)),
            "native_ellipse": False,
            "effects_multimesh_shards": False,
            "wall_shake_layer_mode": "all_walls_dynamic",
            "native_ellipse_antialiased_fill": False,
            "native_ellipse_antialiased_outline": False,
        },
        "thresholds": {
            "flat_bfs_median_ratio_max": 1.0,
            "paired_p95_ratio_max": 1.35,
            "paired_mean_ratio_max": 1.25,
            "visual_mean_abs_diff_max_255": 2.0,
            "visual_fraction_over_16_max": 0.005,
        },
        "baseline_snapshot_sha256": scripts_snapshot_hash(),
        "driver_seconds": round(time.time() - started, 3),
    }
    policy = {
        "schema_version": 1,
        "enabled": False,
        "report_id": REPORT_ID,
        "rules": rules,
        "rules_sha256": rules_sha256(rules),
        "candidate_files": sha256_files(CANDIDATE_FILES),
    }
    policy_path = TOOLS_DIR / "golden" / "performance_policy.json"
    policy_path.write_text(json.dumps(policy, indent=2, sort_keys=True) + "\n", encoding="utf-8")
    print(f"performance candidate calibration: {len(cases)} cases, passed={all_passed}, flat_ratio={flat_ratio:.3f}")
    for check_id, metrics in sorted(report["checks"].items()):
        print(f"  {check_id}: precision={metrics['precision']} recall={metrics['recall']} fp={metrics['fp']} fn={metrics['fn']}")
    return 0 if all_passed else 1


if __name__ == "__main__":
    raise SystemExit(main())
