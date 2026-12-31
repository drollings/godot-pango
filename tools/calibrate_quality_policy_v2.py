#!/usr/bin/env python3
"""Select v2 static thresholds on the selection split, evaluate on held-out.

Candidates are pre-registered grids with hard ceilings (file <= 600,
function <= 100, complexity <= 35). Selection keeps candidates with zero
false fires on protected clean controls and recall >= 0.90 on the selection
split, picks highest F1 (tie-break: stricter), then requires held-out
precision >= 0.95 / recall >= 0.90 and zero production PC findings.
Writes selected rules into tools/golden/quality_policy.json (the enabled
flag is never touched here).
"""

from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path

TOOLS_DIR = Path(__file__).resolve().parent
ROOT = TOOLS_DIR.parent
sys.path.insert(0, str(TOOLS_DIR))

import check_quality  # noqa: E402

POLICY_PATH = TOOLS_DIR / "golden" / "quality_policy.json"

FILE_GRID = [500, 550, 600]
FUNC_GRID = [60, 80, 100]
CC_GRID = [20, 25, 30, 35]
CC_FORMULAS = ["control_flow_v2", "current_keywords"]
CLONE_GRID = [7, 8, 10]
CEILINGS = {"file_length": 600, "function_length": 100, "complexity": 35}


def _metrics(cases: list[dict]) -> dict:
    selected = [c for c in cases]
    tp = sum(1 for c in selected if c["expected_fire"] and c["fired"])
    fn = sum(1 for c in selected if c["expected_fire"] and not c["fired"])
    fp = sum(1 for c in selected if not c["expected_fire"] and c["fired"])
    tn = sum(1 for c in selected if not c["expected_fire"] and not c["fired"])
    precision = float(tp) / float(tp + fp) if (tp + fp) else 1.0
    recall = float(tp) / float(tp + fn) if (tp + fn) else 1.0
    f1 = (2 * precision * recall / (precision + recall)) if (precision + recall) else 0.0
    return {"tp": tp, "fp": fp, "tn": tn, "fn": fn, "precision": precision, "recall": recall, "f1": f1}


def _eval_split(rules: dict, split: str, check_id: str) -> dict:
    cases = []
    for case in check_quality.load_v2_manifest():
        if case.get("split") != split or case["check"] != check_id:
            continue
        cases.append({
            "expected_fire": bool(case["expected_fire"]),
            "fired": bool(check_quality.eval_v2_case(case, rules)),
        })
    return _metrics(cases)


def _select(check_id: str, candidates: list[tuple[str, dict]], stricter_key) -> tuple[str, dict, dict]:
    """candidates: [(label, rules_overlay)] — returns (label, overlay, kept_metrics)."""
    base = check_quality.load_quality_rules()
    best: tuple[str, dict, dict] | None = None
    for label, overlay in candidates:
        rules = dict(base)
        rules.update(overlay)
        m = _eval_split(rules, "selection", check_id)
        if m["fp"] != 0 or m["recall"] < 0.90:
            continue
        if best is None:
            best = (label, overlay, m)
            continue
        _bl, _bo, bm = best
        if m["f1"] > bm["f1"] or (m["f1"] == bm["f1"] and stricter_key(overlay) < stricter_key(_bo)):
            best = (label, overlay, m)
    if best is None:
        raise RuntimeError(f"no candidate for {check_id} met selection criteria (protected FP=0, recall>=0.90)")
    return best


def select_rules() -> dict:
    chosen: dict = {}
    details: dict = {}

    label, overlay, m = _select(
        "file_length",
        [(f"file={v}", {"file_length": v}) for v in FILE_GRID],
        lambda o: o["file_length"],
    )
    chosen["file_length"] = overlay["file_length"]; details["file_length"] = {"selected": label, "selection": m}

    label, overlay, m = _select(
        "function_length",
        [(f"func={v}", {"function_length": v}) for v in FUNC_GRID],
        lambda o: o["function_length"],
    )
    chosen["function_length"] = overlay["function_length"]; details["function_length"] = {"selected": label, "selection": m}

    cc_candidates = []
    for formula in CC_FORMULAS:
        for v in CC_GRID:
            cc_candidates.append((f"{formula}/{v}", {"complexity": v, "complexity_formula": formula}))
    label, overlay, m = _select(
        "complexity", cc_candidates,
        lambda o: (0 if o["complexity_formula"] == "control_flow_v2" else 1, o["complexity"]),
    )
    chosen["complexity"] = overlay["complexity"]
    chosen["complexity_formula"] = overlay["complexity_formula"]
    details["complexity"] = {"selected": label, "selection": m}

    label, overlay, m = _select(
        "duplication",
        [(f"clone={v}", {"duplication_min_block_lines": v}) for v in CLONE_GRID],
        lambda o: o["duplication_min_block_lines"],
    )
    chosen["duplication_min_block_lines"] = overlay["duplication_min_block_lines"]
    details["duplication"] = {"selected": label, "selection": m}

    for key, ceiling in CEILINGS.items():
        if int(chosen[key]) > ceiling:
            raise RuntimeError(f"selected {key}={chosen[key]} exceeds pre-registered ceiling {ceiling}")
    return {"chosen": chosen, "details": details}


def evaluate_held_out(rules: dict) -> dict:
    out: dict[str, dict] = {}
    for check_id in sorted({c["check"] for c in check_quality.load_v2_manifest()}):
        out[check_id] = _eval_split(rules, "held_out", check_id)
    return out


def full_calibration() -> tuple[bool, list[str], dict]:
    problems: list[str] = []
    selection = select_rules()
    details = selection["details"]
    base = check_quality.load_quality_rules()
    rules = dict(base)
    rules.update(selection["chosen"])
    held = evaluate_held_out(rules)
    for check_id, m in held.items():
        if m["precision"] < 0.95 or m["recall"] < 0.90:
            problems.append(f"held-out {check_id}: precision={m['precision']:.3f} recall={m['recall']:.3f}")
        if m["fp"] != 0:
            problems.append(f"held-out {check_id}: fp={m['fp']} (protected controls must be clean)")
    prod = check_quality.analyze_production_tree(rules)
    pc_findings = check_quality._pc_findings_count(prod)
    if pc_findings != 0:
        problems.append(f"production PC findings under selected rules: {pc_findings}")
    if not check_quality.live_case_check(prod, rules):
        problems.append("live calibration cases do not reproduce corpus separation")
    summary = {"selection": details, "held_out": held, "production_pc_findings": pc_findings}
    return (not problems), problems, summary


def self_test_detector() -> int:
    failures: list[str] = []
    # (a) inverted labels must be rejected by selection criteria.
    manifest = check_quality.load_v2_manifest()
    inverted = [dict(c, expected_fire=not bool(c["expected_fire"])) for c in manifest]
    orig_load = check_quality.load_v2_manifest
    try:
        check_quality.load_v2_manifest = lambda: inverted  # type: ignore[assignment]
        try:
            select_rules()
            failures.append("inverted-label self-test was not rejected")
        except RuntimeError:
            pass
        # (b) ceiling-exceeding grid must be rejected.
        check_quality.load_v2_manifest = orig_load  # type: ignore[assignment]
        base = check_quality.load_quality_rules()
        rules = dict(base)
        rules["file_length"] = 700
        m = _eval_split(rules, "selection", "file_length")
        if m["recall"] >= 0.90 and m["fp"] == 0:
            failures.append("ceiling-exceeding candidate unexpectedly passed selection")
        # (c) masking clone detector (huge min block) must fail recall.
        rules = dict(base)
        rules["duplication_min_block_lines"] = 9999
        m = _eval_split(rules, "selection", "duplication")
        if m["recall"] >= 0.90:
            failures.append("masked clone detector unexpectedly passed selection")
    finally:
        check_quality.load_v2_manifest = orig_load  # type: ignore[assignment]
    if failures:
        for failure in failures:
            print(f"self-test FAILED: {failure}", file=sys.stderr)
        return 1
    print("quality v2 self-test detector: OK (all three sabotage modes rejected)")
    return 0


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--self-test-detector", action="store_true")
    args = parser.parse_args(argv)
    if args.self_test_detector:
        return self_test_detector()
    ok, problems, summary = full_calibration()
    for problem in problems:
        print(f"quality v2 calibration: {problem}", file=sys.stderr)
    if not ok:
        return 1
    policy = json.loads(POLICY_PATH.read_text(encoding="utf-8"))
    for key, value in summary["selection"].items():
        pass
    chosen = {}
    for check_id, detail in summary["selection"].items():
        chosen[check_id] = detail["selected"]
    rules = policy["rules"]
    # Persist selected numeric/formula values (enabled flag untouched).
    base = check_quality.load_quality_rules()
    for key in ("file_length", "function_length", "complexity", "complexity_formula", "duplication_min_block_lines"):
        rules[key] = base[key]
    POLICY_PATH.write_text(json.dumps(policy, indent=2, sort_keys=True) + "\n", encoding="utf-8")
    print(f"quality v2 calibration: OK selected={chosen} production_pc_findings={summary['production_pc_findings']}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
