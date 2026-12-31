#!/usr/bin/env python3
"""Godot GDScript warning-log parser and production warning gate.

Runs the compiler in --debug mode (warnings are not emitted otherwise in
headless script runs), with every warning category promoted to warn level
inside the probe/compile runners. Records are deduplicated by
(message, path, line) and attributed to res://scripts/ paths for the
production gate. Calibration fixtures live under
tools/quality_fixtures/warnings/; each fixture is copied to a temp .gd file
(outside res://) and loaded by tools/fixtures/warning_probe_runner.gd.

Compiler blind spots (verified empirically on Godot 4.7.2): untyped
declarations, unsafe property/method access and unsafe call arguments emit
no warnings for the tested constructs. Those categories are covered by the
lexical typed-receiver rules in check_boundaries/check_quality instead and
are recorded here as detected_by="lexical".
"""

from __future__ import annotations

import argparse
import hashlib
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

import check_boot_log  # noqa: E402

WARNINGS_DIR = TOOLS_DIR / "quality_fixtures" / "warnings"
SUMMARY_PATH = TOOLS_DIR / "golden" / "warning_policy_calibration.json"

# Ordered (message pattern, category) — first match wins.
CATEGORY_PATTERNS: list[tuple[re.Pattern, str]] = [
    (re.compile(r'^The class variable ".*" is declared but never used'), "unused_private_class_variable"),
    (re.compile(r'^The local constant ".*" is declared but never used'), "unused_local_constant"),
    (re.compile(r'^The local variable ".*" is declared but never used'), "unused_variable"),
    (re.compile(r'^The parameter ".*" is never used'), "unused_parameter"),
    (re.compile(r'^The signal ".*" is declared but never explicitly used'), "unused_signal"),
    (re.compile(r"^Integer division\."), "integer_division"),
    (re.compile(r"^Integer used when an enum value is expected"), "int_as_enum_without_cast"),
    (re.compile(r"^Cannot assign .* as Enum"), "int_as_enum_without_cast"),
    (re.compile(r"^Narrowing conversion"), "narrowing_conversion"),
    (re.compile(r"^Standalone ternary operator"), "return_value_discarded"),
    (re.compile(r"inferred from a Variant value"), "inference_on_variant"),
    (re.compile(r"same name as a built-in function"), "shadowed_global_identifier"),
    (re.compile(r"same name as a global class"), "shadowed_global_identifier"),
    (re.compile(r"shadowing an already-declared method in the base class"), "shadowed_variable_base_class"),
    (re.compile(r"shadowing an already-declared variable at line"), "shadowed_variable"),
    (re.compile(r"is declared below in the parent block"), "shadowed_variable"),
    (re.compile(r"^Empty script file"), "empty_file"),
]

# Categories the compiler demonstrably does not emit for the tested
# constructs (Godot 4.7.2, --debug, all levels=1). Covered lexically.
BLIND_SPOTS = {
    "untyped_declaration": "lexical",
    "unsafe_property_access": "lexical",
    "unsafe_method_access": "lexical",
    "unsafe_call_argument": "lexical",
    "unsafe_cast": "lexical",
}

ADVISORY_CATEGORIES = {"unused_signal", "empty_file"}


def category_for_message(message: str) -> str:
    for pattern, category in CATEGORY_PATTERNS:
        if pattern.search(message):
            return category
    return "other"


def parse_warnings(output: str) -> list[dict]:
    records: list[dict] = []
    seen: set[tuple[str, str, int]] = set()
    lines = output.splitlines()
    for idx, line in enumerate(lines):
        if "WARNING:" not in line:
            continue
        message = line.split("WARNING:", 1)[1].strip()
        path = ""
        lineno = 0
        loc = re.search(r"\(([^()]+):(\d+)\)", line)
        if not loc and idx + 1 < len(lines):
            loc = re.search(r"\(([^()]+):(\d+)\)", lines[idx + 1])
        if loc:
            path, lineno = loc.group(1), int(loc.group(2))
        key = (message, path, lineno)
        if key in seen:
            continue
        seen.add(key)
        records.append({
            "message": message,
            "category": category_for_message(message),
            "path": path,
            "line": lineno,
        })
    return records


def godot_bin() -> str:
    return os.environ.get("GODOT") or shutil.which("godot") or "godot"


def _run_godot(args: list[str], timeout: int = 300) -> tuple[int, str]:
    with tempfile.TemporaryDirectory(prefix="pango-warn-") as td:
        env = dict(os.environ)
        env["HOME"] = td
        env["XDG_CONFIG_HOME"] = str(Path(td) / ".config")
        try:
            proc = subprocess.run(
                [godot_bin(), "--headless", "--debug", "--path", str(ROOT), *args],
                cwd=str(ROOT), env=env, capture_output=True, text=True, timeout=timeout, check=False,
            )
            return proc.returncode, proc.stdout + proc.stderr
        except Exception as exc:  # noqa: BLE001
            return 1, f"godot run failed: {exc}"


def run_probe(paths: list[str]) -> tuple[int, str]:
    return _run_godot(["--script", "res://tools/fixtures/warning_probe_runner.gd", "--", *paths], timeout=300)


def run_production_compile() -> tuple[int, str]:
    rc1, out1 = _run_godot(["--quit-after", "5"], timeout=180)
    rc2, out2 = _run_godot(["--script", "res://tools/fixtures/compile_scripts_runner.gd"], timeout=600)
    combined = out1 + "\n" + out2
    return (rc1 or rc2), combined


def project_warning_levels() -> dict[str, int]:
    levels: dict[str, int] = {}
    text = (ROOT / "project.godot").read_text(encoding="utf-8", errors="replace")
    for m in re.finditer(r"gdscript/warnings/([A-Za-z_]+)=(\d+)", text):
        levels[m.group(1)] = int(m.group(2))
    return levels


def production_check(rules: dict) -> tuple[bool, list[str], list[dict]]:
    enforced = set(rules.get("enforced_warning_categories", []) or [])
    expected_levels = rules.get("project_warning_levels", {}) or {}
    if expected_levels:
        actual_levels = project_warning_levels()
        for cat, lvl in expected_levels.items():
            if actual_levels.get(cat) != lvl:
                problems.append(f"project.godot warning level for {cat} is {actual_levels.get(cat)!r}, policy expects {lvl}")
    rc, output = run_production_compile()
    problems: list[str] = []
    if rc != 0:
        problems.append(f"warning compile run exited {rc}")
    for hit in check_boot_log.find_errors(output):
        problems.append(f"script error: {hit}")
    records = [r for r in parse_warnings(output) if r["path"].startswith("res://scripts/")]
    for rec in records:
        if rec["category"] in enforced:
            problems.append(f"{rec['path']}:{rec['line']}: [{rec['category']}] {rec['message']}")
    return (not problems), problems, records


def _metrics(tp: int, fp: int, tn: int, fn: int) -> dict:
    precision = float(tp) / float(tp + fp) if (tp + fp) else 1.0
    recall = float(tp) / float(tp + fn) if (tp + fn) else 1.0
    return {"tp": tp, "fp": fp, "tn": tn, "fn": fn, "precision": precision, "recall": recall}


def _split(family: str) -> str:
    digest = hashlib.sha256(family.encode()).hexdigest()
    return "selection" if int(digest[:8], 16) % 2 == 0 else "held_out"


def calibrate(rules: dict) -> dict:
    manifest_path = WARNINGS_DIR / "manifest.json"
    manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
    cases = list(manifest.get("cases", []))
    enforced = set(rules.get("enforced_warning_categories", []) or [])
    with tempfile.TemporaryDirectory(prefix="pango-warn-fix-") as td:
        path_by_case: dict[str, str] = {}
        args: list[str] = []
        for idx, case in enumerate(cases):
            src = WARNINGS_DIR / case["file"]
            dest = Path(td) / f"case_{idx:03d}.gd"
            dest.write_text(src.read_text(encoding="utf-8"), encoding="utf-8")
            path_by_case[case["id"]] = str(dest)
            args.append(str(dest))
        rc, output = run_probe(args)
    if rc != 0:
        raise RuntimeError(f"warning probe exited {rc}: {output[-2000:]}")
    records = parse_warnings(output)
    by_path: dict[str, list[dict]] = {}
    for rec in records:
        by_path.setdefault(rec["path"], []).append(rec)
    # Per-case observed categories on its own temp path (attribution check).
    case_observed: dict[str, set[str]] = {}
    for case in cases:
        path = path_by_case[case["id"]]
        cats = {r["category"] for r in by_path.get(path, [])}
        case_observed[case["id"]] = cats
    positive_cases = [c for c in cases if c.get("category")]
    known_paths = set(path_by_case.values())
    temp_records = [r for r in records if r["path"] in known_paths]
    unattributed = [r for r in records if "/case_" in r["path"] and r["path"] not in known_paths]
    attribution_accuracy = 1.0 if not unattributed else float(len(temp_records)) / float(max(1, len(temp_records) + len(unattributed)))
    categories: dict[str, dict] = {}
    for category in sorted({c["category"] for c in positive_cases} | enforced):
        for split_name in ("selection", "held_out"):
            tp = fp = tn = fn = 0
            for case in cases:
                if _split(case.get("family", case["id"])) != split_name:
                    continue
                expected = case.get("category") == category
                fired = category in case_observed[case["id"]]
                if expected and fired: tp += 1
                elif expected: fn += 1
                elif fired: fp += 1
                else: tn += 1
            entry = categories.setdefault(category, {"split_metrics": {}})
            entry["split_metrics"][split_name] = _metrics(tp, fp, tn, fn)
        held = categories[category]["split_metrics"]["held_out"]
        categories[category].update({
            "precision": held["precision"],
            "recall": held["recall"],
            "held_out": held,
            "detected_by": "compiler",
            "enforced": category in enforced,
            "advisory": category in ADVISORY_CATEGORIES,
        })
    enforced_held = [categories[c] for c in enforced if c in categories]
    summary = {
        "schema_version": 1,
        "cases": len(cases),
        "positive_cases": len(positive_cases),
        "parser_path_attribution_accuracy": attribution_accuracy,
        "categories": categories,
        "blind_spots": {k: {"detected_by": v} for k, v in BLIND_SPOTS.items()},
        "held_out_enforced_precision_min": min((c["precision"] for c in enforced_held), default=1.0),
        "held_out_enforced_recall_min": min((c["recall"] for c in enforced_held), default=1.0),
        "enforced_categories": sorted(enforced),
        "script_errors": check_boot_log.find_errors(output),
    }
    return summary


def warning_policy_summary(rules: dict) -> dict:
    if SUMMARY_PATH.exists():
        try:
            data = json.loads(SUMMARY_PATH.read_text(encoding="utf-8"))
            return {
                "status": "calibrated",
                "enforced_categories": list(rules.get("enforced_warning_categories", [])),
                "held_out_enforced_precision_min": data.get("held_out_enforced_precision_min"),
                "held_out_enforced_recall_min": data.get("held_out_enforced_recall_min"),
                "parser_path_attribution_accuracy": data.get("parser_path_attribution_accuracy"),
                "categories": data.get("categories", {}),
                "blind_spots": data.get("blind_spots", {}),
            }
        except Exception as exc:  # noqa: BLE001
            return {"status": f"unreadable:{exc}"}
    return {"status": "pending_calibration", "enforced_categories": list(rules.get("enforced_warning_categories", []))}


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("command", nargs="?", default="check", choices=["check", "calibrate"])
    args = parser.parse_args(argv)
    sys.path.insert(0, str(TOOLS_DIR))
    import check_quality  # noqa: PLC0415

    rules = check_quality.load_quality_rules()
    if args.command == "calibrate":
        summary = calibrate(rules)
        SUMMARY_PATH.parent.mkdir(parents=True, exist_ok=True)
        SUMMARY_PATH.write_text(json.dumps(summary, indent=2, sort_keys=True) + "\n", encoding="utf-8")
        print(f"warning calibration: cases={summary['cases']} attribution={summary['parser_path_attribution_accuracy']:.3f} "
              f"heldout_precision_min={summary['held_out_enforced_precision_min']:.3f} heldout_recall_min={summary['held_out_enforced_recall_min']:.3f}")
        if summary["script_errors"]:
            for hit in summary["script_errors"]:
                print(f"fixture script error: {hit}", file=sys.stderr)
            return 1
        return 0
    ok, problems, records = production_check(rules)
    for problem in problems:
        print(f"warning gate: {problem}", file=sys.stderr)
    enforced = set(rules.get("enforced_warning_categories", []) or [])
    advisory = [r for r in records if r["category"] not in enforced]
    if ok:
        print(f"warning gate: OK (enforced categories clean; advisory records: {len(advisory)})")
    return 0 if ok else 1


if __name__ == "__main__":
    raise SystemExit(main())
