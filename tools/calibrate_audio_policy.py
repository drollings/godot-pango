#!/usr/bin/env python3
"""Run the audio policy driver, publish its report, and self-test detection."""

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

from calibration_common import function_hashes, function_text_sha256, write_report  # noqa: E402
from check_boot_log import find_errors  # noqa: E402

REPORT_ID = "audio-policy-v1"
POLICY_FUNCTIONS = [
    ("scripts/sfx_catalog.gd", "validate_registry"),
    ("scripts/sfx_catalog.gd", "register_spec"),
    ("scripts/sfx_catalog.gd", "ordinal_for_name"),
    ("scripts/sound_manager.gd", "play_sfx_config"),
    ("scripts/sound_manager.gd", "resolve_spec_stream_paths"),
]
REQUIRED = {
    "sfx_name_guard": {"precision": 1.0, "recall": 1.0},
    "sfx_manifest_guard": {"precision": 1.0, "recall": 1.0},
    "volume_mute_boundary": {"precision": 1.0, "recall": 1.0},
}


def run_driver(extra_args: list[str]) -> tuple[int, str, dict | None]:
    godot = os.environ.get("GODOT", "godot")
    with tempfile.TemporaryDirectory(prefix="pango-audio-cal-") as td:
        base = Path(td)
        for sub in ("home", "config", "data"):
            (base / sub).mkdir()
        cases_path = base / "cases.json"
        env = dict(os.environ)
        env.update({
            "HOME": str(base / "home"),
            "XDG_CONFIG_HOME": str(base / "config"),
            "XDG_DATA_HOME": str(base / "data"),
            "AUDIO_POLICY_CASES_OUT": str(cases_path),
        })
        started = time.time()
        proc = subprocess.run(
            [godot, "--headless", "--path", str(ROOT), "--script",
             "res://tools/calibrate_audio_policy.gd", "--", *extra_args],
            capture_output=True, text=True, env=env, timeout=180,
        )
        _ = started
        output = proc.stdout + proc.stderr
        errors = find_errors(output)
        payload = None
        if cases_path.exists():
            payload = json.loads(cases_path.read_text(encoding="utf-8"))
        if proc.returncode != 0 or errors or payload is None:
            return proc.returncode if proc.returncode != 0 else 1, output, payload
        return 0, output, payload


def self_test_detector() -> int:
    failures = 0
    rc, output, _payload = run_driver([])
    if rc != 0:
        print("audio detector self-test FAIL: clean driver run failed", file=sys.stderr)
        print(output[-2000:], file=sys.stderr)
        failures += 1
    else:
        print("self-test OK   clean audio driver run passes")
    rc_fault, _out, _p = run_driver(["--inject-fault=ordinal"])
    if rc_fault == 0:
        print("audio detector self-test FAIL: ordinal fault was not detected", file=sys.stderr)
        failures += 1
    else:
        print("self-test OK   injected ordinal fault detected (nonzero exit)")
    # Function-text hash fixture in a temp root.
    with tempfile.TemporaryDirectory(prefix="pango-func-hash-") as td:
        rel = "fixture/sample.gd"
        target = Path(td) / rel
        target.parent.mkdir(parents=True)
        target.write_text(
            "extends RefCounted\n\n\nfunc my_func(a: int) -> int:\n"
            "\tif a > 0:\n\t\treturn a\n\treturn 0\n\n\nfunc other() -> void:\n\tpass\n",
            encoding="utf-8",
        )
        digest = function_text_sha256(rel, "my_func", root=Path(td))
        if len(digest) != 64:
            print("audio detector self-test FAIL: function hash fixture malformed", file=sys.stderr)
            failures += 1
        else:
            print("self-test OK   function-text hash fixture extracts one function")
    if failures:
        print(f"audio detector self-test: FAIL ({failures})")
        return 1
    print("audio detector self-test: OK")
    return 0


def main() -> int:
    if "--self-test-detector" in sys.argv:
        return self_test_detector()
    rc, output, payload = run_driver([])
    if rc != 0 or payload is None:
        print(output[-4000:], file=sys.stderr)
        print("audio policy calibration: driver failed rc=%d" % rc, file=sys.stderr)
        return 1
    cases = payload["cases"]
    report_path = TOOLS_DIR / "golden" / "audio_policy_calibration.json"
    report = write_report(
        report_path, REPORT_ID, cases, [], required=REQUIRED,
        extra={
            "function_hashes": function_hashes(POLICY_FUNCTIONS),
            "policy_constants": payload.get("policy_constants", {}),
            "rng_equivalence": payload.get("rng_equivalence", {}),
        },
    )
    all_passed = all(c["passed"] for c in report["checks"].values())
    print(f"audio policy calibration: {len(cases)} cases, passed={all_passed}, rng={payload.get('rng_equivalence')}")
    for check_id, metrics in sorted(report["checks"].items()):
        print(f"  {check_id}: precision={metrics['precision']} recall={metrics['recall']} fp={metrics['fp']} fn={metrics['fn']}")
    return 0 if all_passed else 1


if __name__ == "__main__":
    raise SystemExit(main())
