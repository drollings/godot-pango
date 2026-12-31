#!/usr/bin/env python3
"""Shared calibration aggregation and report verification utilities.

Metrics are computed by ``check_quality.compute_check_metrics`` so every
policy shares one confusion-matrix definition. Cases are grouped by
``(check, axis)`` and never pooled across axes. Reports contain no
wall-clock timestamps so committed calibration stays diff-stable.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import sys
from pathlib import Path

TOOLS_DIR = Path(__file__).resolve().parent
ROOT = TOOLS_DIR.parent
sys.path.insert(0, str(TOOLS_DIR))

import check_quality  # noqa: E402


def sha256_files(paths: list[str]) -> dict[str, str]:
    resolved = [ROOT / p for p in paths]
    combined = check_quality.files_sha256(resolved)
    return {
        p: hashlib.sha256((ROOT / p).read_bytes()).hexdigest() for p in paths
    } | {"__combined__": combined}


def metrics_from_cases(cases: list[dict], required: dict | None = None) -> dict[str, dict]:
    """Group cases by (check, axis) and compute confusion metrics per group."""
    required = required or {}
    groups: dict[tuple[str, str], list[dict]] = {}
    for case in cases:
        key = (case["check"], case.get("axis", "TC-EXACT-CONTRACT"))
        groups.setdefault(key, []).append(case)
    out: dict[str, dict] = {}
    for (check_id, axis), group in sorted(groups.items()):
        metrics = check_quality.compute_check_metrics(group, check_id, axis, blocking=True)
        thresholds = required.get(check_id, {"precision": 1.0, "recall": 1.0})
        metrics["passed"] = bool(
            metrics["precision"] >= thresholds["precision"]
            and metrics["recall"] >= thresholds["recall"]
            and metrics["controls_clean"]
            and metrics["known_bad_detected"]
        )
        metrics["required_precision"] = thresholds["precision"]
        metrics["required_recall"] = thresholds["recall"]
        out[check_id] = metrics
    return out


def function_text_sha256(rel_path: str, function_name: str, root: Path = ROOT) -> str:
    """SHA-256 of one function's source text (signature through body end)."""
    import re

    text = (root / rel_path).read_text(encoding="utf-8")
    lines = text.splitlines()
    start = None
    indent = 0
    for i, line in enumerate(lines):
        match = re.match(r"^(\s*)(?:static\s+)?func\s+([A-Za-z_]\w*)", line)
        if match and match.group(2) == function_name:
            start = i
            indent = len(match.group(1).expandtabs(4))
            break
    if start is None:
        raise KeyError(f"function {function_name} not found in {rel_path}")
    end = start + 1
    while end < len(lines):
        raw = lines[end]
        if not raw.strip() or raw.lstrip().startswith("#"):
            end += 1
            continue
        lead = raw[: len(raw) - len(raw.lstrip())]
        ind = len(lead.expandtabs(4))
        stripped = raw.lstrip()
        if ind <= indent and not stripped.startswith((")", "]", "}")):
            break
        end += 1
    body = "\n".join(lines[start:end]) + "\n"
    return hashlib.sha256(body.encode("utf-8")).hexdigest()


def function_hashes(specs: list[tuple[str, str]]) -> dict[str, str]:
    return {f"{path}::{name}": function_text_sha256(path, name) for path, name in specs}


def write_report(path: Path, report_id: str, cases: list[dict], files: list[str],
                 required: dict | None = None, extra: dict | None = None) -> dict:
    checks = metrics_from_cases(cases, required)
    report: dict = {
        "schema_version": 1,
        "report_id": report_id,
        "policy_files": sha256_files(files),
        "checks": checks,
        "cases": cases,
    }
    if extra:
        report.update(extra)
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(report, indent=2, sort_keys=True) + "\n", encoding="utf-8")
    return report


def verify_report(report_path: Path, report_id: str, require_production: bool = False) -> tuple[bool, list[str]]:
    problems: list[str] = []
    if not report_path.exists():
        return False, [f"report missing: {report_path}"]
    report = json.loads(report_path.read_text(encoding="utf-8"))
    if report.get("schema_version") != 1:
        problems.append("schema_version is not 1")
    if report.get("report_id") != report_id:
        problems.append(f"report_id {report.get('report_id')!r} != {report_id!r}")
    cases = report.get("cases", [])
    if not cases:
        problems.append("report has no cases")
    stored_checks = report.get("checks", {})
    if not stored_checks:
        problems.append("report has no checks")
    recomputed = metrics_from_cases(cases)
    for check_id, stored in stored_checks.items():
        if check_id not in recomputed:
            problems.append(f"check {check_id} has no cases")
            continue
        fresh = recomputed[check_id]
        for field in ("tp", "fp", "tn", "fn", "precision", "recall"):
            if stored.get(field) != fresh.get(field):
                problems.append(f"check {check_id} stored {field}={stored.get(field)!r} != recomputed {fresh.get(field)!r}")
        if not stored.get("passed"):
            problems.append(f"check {check_id} did not pass (fp={stored.get('fp')} fn={stored.get('fn')})")
    for key, expected in report.get("function_hashes", {}).items():
        path, _, func_name = key.partition("::")
        try:
            actual = function_text_sha256(path, func_name)
        except (KeyError, FileNotFoundError) as exc:
            problems.append(f"function hash unverifiable: {key} ({exc})")
            continue
        if actual != expected:
            problems.append(f"function hash stale: {key} (recalibrate before use)")
    if require_production:
        proof = report.get("production_verification", {})
        if not proof.get("ok"):
            problems.append("production_verification.ok is not true (run with --verify-production)")
    for rel, expected in report.get("policy_files", {}).items():
        if rel == "__combined__":
            continue
        path = ROOT / rel
        if not path.exists():
            problems.append(f"policy file missing: {rel}")
            continue
        actual = hashlib.sha256(path.read_bytes()).hexdigest()
        if actual != expected:
            problems.append(f"policy file stale: {rel} (recalibrate before use)")
    return (not problems), problems


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    sub = parser.add_subparsers(dest="command", required=True)
    verify = sub.add_parser("verify")
    verify.add_argument("report_path")
    verify.add_argument("--report-id", required=True)
    verify.add_argument("--require-production", action="store_true")
    args = parser.parse_args(argv)
    if args.command == "verify":
        ok, problems = verify_report(Path(args.report_path), args.report_id, args.require_production)
        for problem in problems:
            print(f"calibration verify: {problem}", file=sys.stderr)
        if ok:
            print(f"calibration verify: OK ({args.report_id})")
            return 0
        return 1
    return 2


if __name__ == "__main__":
    raise SystemExit(main())
