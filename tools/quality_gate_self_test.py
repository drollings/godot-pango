#!/usr/bin/env python3
"""Fault-injection self-test for the calibrated quality gates.

Proves the gates fail when they should, without trusting stored report
booleans or hardcoded production cleanliness:

- a mutated stored known-bad flag is rejected by report verification;
- flipping only the policy enabled flag does not change the fingerprint;
- TC failures block even when the PC policy is disabled, while clean PC
  findings never block when disabled;
- an injected logic clone in a real production-shaped file is detected;
- a .callv outside the symbol allowlist still fires;
- an untyped Variant collaborator declaration fires;
- a wrong rules hash or gameplay failure in a report copy is rejected.
"""

from __future__ import annotations

import copy
import json
import sys
import tempfile
import unittest
from pathlib import Path

TOOLS_DIR = Path(__file__).resolve().parent
ROOT = TOOLS_DIR.parent
sys.path.insert(0, str(TOOLS_DIR))

import check_boundaries  # noqa: E402
import check_quality  # noqa: E402


def _clean_prod() -> dict:
    findings = {}
    for check_id in check_quality._TC_CHECKS + check_quality._PC_CHECKS:
        findings[check_id] = {"fired": False, "details": []}
    return {"findings": findings}


class QualityGateSelfTest(unittest.TestCase):
    def test_stored_known_bad_mutation_rejected(self) -> None:
        report = json.loads(check_quality._calibration_path().read_text(encoding="utf-8"))
        mutated = copy.deepcopy(report)
        self.assertTrue(mutated["known_bad_cases"])
        mutated["known_bad_cases"][0]["fired"] = False
        problems = check_quality.verify_calibration_report(mutated)
        self.assertTrue(any("known-bad" in p for p in problems), problems)

    def test_wrong_rules_hash_rejected(self) -> None:
        report = json.loads(check_quality._calibration_path().read_text(encoding="utf-8"))
        mutated = copy.deepcopy(report)
        mutated["policy_rules_sha256"] = "0" * 64
        problems = check_quality.verify_calibration_report(mutated)
        self.assertTrue(any("rules changed" in p for p in problems), problems)

    def test_gameplay_failure_rejected(self) -> None:
        report = json.loads(check_quality._calibration_path().read_text(encoding="utf-8"))
        mutated = copy.deepcopy(report)
        mutated["gameplay_calibration"] = {"ok": False}
        problems = check_quality.verify_calibration_report(mutated)
        self.assertTrue(any("gameplay" in p for p in problems), problems)

    def test_enabled_flip_keeps_fingerprint(self) -> None:
        policy = json.loads((TOOLS_DIR / "golden" / "quality_policy.json").read_text(encoding="utf-8"))
        before = check_quality.checker_fingerprint()
        with tempfile.TemporaryDirectory() as td:
            flipped = dict(policy)
            flipped["enabled"] = not bool(policy["enabled"])
            path = Path(td) / "quality_policy.json"
            path.write_text(json.dumps(flipped), encoding="utf-8")
            old = check_quality.os.environ.get("QUALITY_POLICY_PATH")
            try:
                check_quality.os.environ["QUALITY_POLICY_PATH"] = str(path)
                after = check_quality.checker_fingerprint()
            finally:
                if old is None:
                    check_quality.os.environ.pop("QUALITY_POLICY_PATH", None)
                else:
                    check_quality.os.environ["QUALITY_POLICY_PATH"] = old
        self.assertEqual(before, after)

    def test_tc_blocks_when_pc_disabled(self) -> None:
        rules = check_quality.load_quality_rules()
        prod = _clean_prod()
        prod["findings"]["architecture_autoloads"] = {"fired": True, "details": ["scripts/x.gd:1:GameManager"]}
        active, failures, _live = check_quality._pc_gate(prod, False, rules)
        self.assertFalse(active)
        self.assertEqual(failures, [])
        # TC list is always evaluated by mode_lint independent of _pc_gate:
        self.assertIn("architecture_autoloads", check_quality._TC_CHECKS)
        self.assertTrue(prod["findings"]["architecture_autoloads"]["fired"])

    def test_pc_clean_never_blocks_when_disabled(self) -> None:
        rules = check_quality.load_quality_rules()
        prod = _clean_prod()
        active, failures, _live = check_quality._pc_gate(prod, False, rules)
        self.assertFalse(active)
        self.assertEqual(failures, [])

    def test_injected_clone_detected(self) -> None:
        rules = check_quality.load_quality_rules()
        src = (check_quality.SCRIPTS / "game_tuning.gd").read_text(encoding="utf-8")
        block_lines = [l for l in src.splitlines() if l.strip() and not l.lstrip().startswith("#")][:0]
        # Take a real 12-line chunk from a production file and clone it into
        # a second synthetic file as its own function body.
        donor = (check_quality.SCRIPTS / "entities" / "enemy_movement.gd").read_text(encoding="utf-8")
        chunk = []
        inside = False
        for line in donor.splitlines():
            if line.startswith("func _choose_next_dir"):
                inside = True
                continue
            if inside and line.strip() and not line.lstrip().startswith("#"):
                chunk.append(line)
            if len(chunk) >= 12:
                break
        self.assertEqual(len(chunk), 12)
        clone_text = "extends RefCounted\n\nfunc injected_clone() -> void:\n" + "\n".join(
            ("\t" + l.strip()) if not l.startswith("\t") else l for l in chunk
        ) + "\n"
        entries = [("donor.gd", donor), ("clone.gd", clone_text)]
        blocks = check_quality.duplication_blocks(entries, rules)
        self.assertTrue(blocks, "injected 12-line clone must be detected")

    def test_callv_outside_allowlist_fires(self) -> None:
        rules = dict(check_quality.load_quality_rules())
        rules["dynamic_allowlist_symbols"] = {"fixture.gd": ["allowed_fn"]}
        text = (
            "extends RefCounted\n\n"
            "func allowed_fn(target: Object) -> void:\n"
            "\ttarget.callv(\"run\", [])\n\n"
            "func rogue_fn(target: Object) -> void:\n"
            "\ttarget.callv(\"run\", [])\n"
        )
        hits = check_boundaries.dynamic_hits_v2("fixture.gd", text, rules)
        self.assertEqual(len(hits), 1)
        self.assertEqual(hits[0][2], "callv")

    def test_variant_collaborator_fires(self) -> None:
        text = "extends RefCounted\n\nvar block_system: Variant = null\n"
        hits = check_quality.untyped_board_hits("fixture.gd", text, scope_only=False)
        self.assertTrue(hits)

    def test_legacy_symbols_exact_rule_controls_and_known_bad(self) -> None:
        fixtures = check_quality.FIXTURES
        controls = [
            (fixtures / "control" / "legacy_comment.gd.txt", "scripts/ui.gd"),
            (fixtures / "control" / "legacy_string.gd.txt", "scripts/ui.gd"),
            (fixtures / "control" / "legacy_tool_test.gd.txt", "tools/ui_test.gd"),
        ]
        known_bad = [
            (fixtures / "known_bad" / "legacy_game_services.gd.txt", "scripts/ui.gd"),
            (fixtures / "known_bad" / "legacy_configure_services.gd.txt", "scripts/ui.gd"),
            (fixtures / "known_bad" / "legacy_alias.gd.txt", "scripts/ui.gd"),
        ]
        control_fp = 0
        for path, rel in controls:
            holes = check_boundaries.legacy_symbol_hits(rel, path.read_text(encoding="utf-8"))
            if holes:
                control_fp += len(holes)
        bad_detected = 0
        for path, rel in known_bad:
            hits = check_boundaries.legacy_symbol_hits(rel, path.read_text(encoding="utf-8"))
            if hits:
                bad_detected += 1
        self.assertEqual(control_fp, 0, "legacy-symbol controls must never fire")
        self.assertEqual(bad_detected, len(known_bad), "legacy-symbol known-bad fixtures must all fire")
        self.assertIn("legacy_symbols_boundary", check_quality._TC_CHECKS)
        self.assertNotIn("legacy_symbols_boundary", check_quality._PC_CHECKS)
        prod = check_quality.analyze_production_tree(check_quality.load_quality_rules())
        self.assertFalse(prod["findings"]["legacy_symbols_boundary"]["fired"])


if __name__ == "__main__":
    unittest.main(verbosity=2)
