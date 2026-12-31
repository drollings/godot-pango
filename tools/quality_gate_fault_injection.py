#!/usr/bin/env python3
"""Disposable fault-injection proof for the calibrated quality gates.

Materializes an isolated copy of the current project in a temp directory,
initializes git there, verifies negative controls pass, then applies
minimal text patches (one at a time, restored byte-identically after each)
that must be detected by the targeted gate. The developer working tree is
never modified. Exit 0 only if the negative control passes and every
declared fault is detected.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import os
import shutil
import subprocess
import sys
import tempfile
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent

COPY_ENTRIES = [
    "scripts", "tools", "scenes", "data", "assets",
    "project.godot", "Makefile", "requirements-dev.txt", ".gdlintrc",
    "default_bus_layout.tres", "icon.svg", "icon.svg.import",
    "export_presets.cfg", "main.tscn", ".gitignore",
]


def sha256_bytes(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


class Harness:
    def __init__(self, work: Path):
        self.work = work
        self.home = work / "_home"
        self.home.mkdir(parents=True, exist_ok=True)
        self.results: list[dict] = []

    def env(self) -> dict:
        env = dict(os.environ)
        env["HOME"] = str(self.home)
        env["XDG_CONFIG_HOME"] = str(self.home / ".config")
        env.pop("CI", None)
        return env

    def run(self, cmd: list[str], timeout: int = 600) -> tuple[int, str, float]:
        started = time.time()
        try:
            proc = subprocess.run(cmd, cwd=str(self.work), env=self.env(),
                                  capture_output=True, text=True, timeout=timeout, check=False)
            return proc.returncode, proc.stdout + proc.stderr, time.time() - started
        except Exception as exc:  # noqa: BLE001
            return 1, f"run failed: {exc}", time.time() - started

    def godot_suite(self, script: str, timeout: int = 300) -> tuple[int, str, float]:
        return self.run(["godot", "--headless", "--path", str(self.work), "--script", script], timeout=timeout)

    def record(self, fault_id: str, detected: bool, rc: int, duration: float, detail: str = "") -> None:
        self.results.append({
            "fault": fault_id,
            "detected": bool(detected),
            "returncode": rc,
            "duration_s": round(duration, 2),
            "detail": detail[-500:] if detail else "",
        })
        print(f"{'DETECTED' if detected else 'MISSED  '} {fault_id} rc={rc} ({duration:.1f}s)")

    def patch(self, rel: str, anchor: str, replacement: str) -> tuple[Path, bytes]:
        path = self.work / rel
        original = path.read_bytes()
        text = original.decode("utf-8")
        assert text.count(anchor) == 1, f"anchor not unique in {rel}: {anchor[:60]!r} count={text.count(anchor)}"
        path.write_text(text.replace(anchor, replacement), encoding="utf-8")
        return path, original

    def restore(self, path: Path, original: bytes) -> None:
        path.write_bytes(original)
        assert sha256_bytes(path.read_bytes()) == sha256_bytes(original), f"restore mismatch for {path}"


def materialize(work: Path) -> None:
    for entry in COPY_ENTRIES:
        src = ROOT / entry
        if not src.exists():
            continue
        dst = work / entry
        if src.is_dir():
            shutil.copytree(src, dst, symlinks=False)
        else:
            shutil.copy2(src, dst)
    # Generated tooling outputs are not project sources; drop caches.
    for junk in (work / ".godot",):
        if junk.exists():
            shutil.rmtree(junk)


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--json-out", default="")
    parser.add_argument("--keep-work", action="store_true")
    args = parser.parse_args(argv)

    tmp_root = Path(tempfile.mkdtemp(prefix="pango-fault-"))
    work = tmp_root / "project"
    work.mkdir(parents=True)
    try:
        materialize(work)
        h = Harness(work)
        rc, _out, _dur = h.run(["git", "init", "-q"])
        assert rc == 0
        rc, _out, _dur = h.run(["git", "add", "-A"])
        assert rc == 0
        rc, out, _dur = h.run(["make", "init"], timeout=300)
        assert rc == 0, f"temp init failed: {out[-2000:]}"

        # --- negative controls ---
        neg_ok = True
        neg_details: list[str] = []
        rc, out, dur = h.godot_suite("res://tools/verify_persistence_and_atomicity.gd")
        neg_ok = neg_ok and rc == 0
        neg_details.append(f"persistence rc={rc}")
        rc2, out2, dur2 = h.godot_suite("res://tools/verify_state_and_round_flow.gd")
        neg_ok = neg_ok and rc2 == 0
        neg_details.append(f"flow rc={rc2}")
        rc3, out3, dur3 = h.run([sys.executable, "tools/performance_gate.py", "gate", "--verify-enabled"], timeout=600)
        neg_ok = neg_ok and rc3 == 0
        neg_details.append(f"perf_gate rc={rc3}")
        rc4, out4, dur4 = h.run([sys.executable, "tools/check_repo_files.py", "--strict"], timeout=120)
        neg_ok = neg_ok and rc4 == 0
        neg_details.append(f"strict rc={rc4}")
        # Baseline tick timing for the spin fault comparison.
        baseline_us = None
        rc5, out5, _d5 = h.godot_suite("res://tools/profile_ticks.gd", timeout=300)
        import re as _re
        m = _re.search(r"us_per_tick=([\d.]+)", out5)
        if m:
            baseline_us = float(m.group(1))
        print(f"negative controls: {'OK' if neg_ok else 'FAILED'} ({', '.join(neg_details)}; baseline_us_per_tick={baseline_us})")
        if not neg_ok:
            summary = {"negative_control_ok": False, "all_faults_detected": False, "results": h.results}
            if args.json_out:
                Path(args.json_out).write_text(json.dumps(summary, indent=2) + "\n", encoding="utf-8")
            return 1

        # --- fault 1: future-version protection bypass (both guards) ---
        path, orig = h.patch(
            "scripts/game_config_persistence.gd",
            "\tif is_write_protected():\n\t\tpush_error(\"GameConfigPersistence.update_payload: refusing to overwrite protected config %s (%s)\" % [config_path, _protected_reason])\n\t\treturn false\n",
            "",
        )
        try:
            path2, orig2 = h.patch(
                "scripts/game_config_persistence.gd",
                "\tif not result.allows_write():\n\t\treturn false\n\tvar payload: Dictionary = result.payload.duplicate(true)",
                "\tvar payload: Dictionary = result.payload.duplicate(true)",
            )
            try:
                rc, out, dur = h.godot_suite("res://tools/verify_persistence_and_atomicity.gd")
                h.record("protection_bypass", rc != 0, rc, dur)
            finally:
                h.restore(path2, orig2)
        finally:
            h.restore(path, orig)

        # --- fault 2: malformed version accepted via int() ---
        path, orig = h.patch(
            "scripts/config_payload_schema.gd",
            '\tvar decoded: ConfigValueResult = decode_int(payload["version"], 1, MAX_SAFE_JSON_INT)',
            '\tvar decoded: ConfigValueResult = ConfigValueResult.success(int(payload["version"]))',
        )
        try:
            rc, out, dur = h.godot_suite("res://tools/verify_persistence_and_atomicity.gd")
            h.record("malformed_version_accepted", rc != 0, rc, dur)
        finally:
            h.restore(path, orig)

        # --- fault 3: failed load clears board (non-atomic) ---
        path, orig = h.patch(
            "scripts/grid/round_director.gd",
            "\tif not prepared.is_ok():\n\t\tcommon.events.round_load_failed.emit(prepared.error)\n\t\treturn prepared",
            "\tif not prepared.is_ok():\n\t\tcommon.events.round_load_failed.emit(prepared.error)\n\t\t_clear_board_nodes()\n\t\treturn prepared",
        )
        try:
            rc, out, dur = h.godot_suite("res://tools/verify_state_and_round_flow.gd")
            h.record("non_atomic_load_round", rc != 0, rc, dur)
        finally:
            h.restore(path, orig)

        # --- fault 4: same-key FSM rejection removed ---
        path, orig = h.patch(
            "scripts/state_machine.gd",
            "states_map.has(state_name), state_name == current_key)",
            "states_map.has(state_name), false)",
        )
        try:
            rc, out, dur = h.godot_suite("res://tools/verify_state_and_round_flow.gd")
            h.record("fsm_same_key_rejection_removed", rc != 0, rc, dur)
        finally:
            h.restore(path, orig)

        # --- fault 5: forced BFS reset every tick ---
        anchor5 = "\tif state.game_over_active or state.round_over or state.config == null:\n\t\treturn\n"
        path, orig = h.patch(
            "scripts/grid/round_director.gd",
            anchor5,
            anchor5 + "\tcommon.navigation.reset()\n\tcommon.navigation.player_bfs_distances()\n",
        )
        try:
            rc, out, dur = h.run([sys.executable, "tools/performance_gate.py", "gate", "--verify-enabled"], timeout=600)
            h.record("idle_bfs_reset_per_tick", rc != 0, rc, dur)
        finally:
            h.restore(path, orig)

        # --- fault 6: hidden per-tick CPU spin ---
        spin = (
            "\tvar spin_acc := 0.0\n"
            "\tfor spin_i in range(6000):\n"
            "\t\tspin_acc += sin(spin_acc + float(spin_i))\n"
        )
        path, orig = h.patch("scripts/grid/round_director.gd", anchor5, anchor5 + spin)
        try:
            rc, out, dur = h.godot_suite("res://tools/profile_ticks.gd", timeout=300)
            import re as _re2
            m2 = _re2.search(r"us_per_tick=([\d.]+)", out)
            patched_us = float(m2.group(1)) if m2 else None
            detected = bool(baseline_us and patched_us and patched_us > baseline_us * 1.5)
            h.record("hidden_cpu_spin", detected, rc, dur, f"baseline={baseline_us} patched={patched_us}")
        finally:
            h.restore(path, orig)

        # --- fault 7: logic clone in two production files ---
        clone_block = (
            "func _fault_clone_probe(point: int) -> int:\n"
            "\tvar shared_value := point + 3\n"
            "\tshared_value *= 4\n"
            "\tif shared_value > 10:\n"
            "\t\tshared_value -= 2\n"
            "\tshared_value += 7\n"
            "\tif shared_value < 20:\n"
            "\t\tshared_value += 1\n"
            "\treturn shared_value\n"
        )
        restored: list[tuple[Path, bytes]] = []
        for rel in ("scripts/grid_rules.gd", "scripts/grid_navigation.gd"):
            target = work / rel
            original = target.read_bytes()
            target.write_text(original.decode("utf-8").rstrip() + "\n\n\n" + clone_block, encoding="utf-8")
            restored.append((target, original))
        try:
            rc, out, dur = h.run([sys.executable, "tools/check_quality.py", "lint"], timeout=900)
            h.record("duplication_clone_injected", rc != 0, rc, dur)
        finally:
            for target, original in restored:
                h.restore(target, original)

        # --- fault 8: dynamic callv + Variant collaborator ---
        rules_path = work / "scripts/grid_rules.gd"
        rules_orig = rules_path.read_bytes()
        rules_path.write_text(
            rules_orig.decode("utf-8").rstrip()
            + "\n\nvar combat_system: Variant = null\n\n\nfunc _fault_callv(target: Object) -> void:\n\ttarget.callv(\"fault\", [])\n",
            encoding="utf-8",
        )
        try:
            rc, out, dur = h.run(
                [sys.executable, "-c",
                 "import sys; sys.path.insert(0, 'tools');"
                 "import check_boundaries, check_quality;"
                 "text = open('scripts/grid_rules.gd').read();"
                 "dyn = check_boundaries.dynamic_hits_v2('grid_rules.gd', text, check_quality.load_quality_rules());"
                 "untyped = check_quality.untyped_board_hits('grid_rules.gd', text, scope_only=False);"
                 "sys.exit(0 if dyn and untyped else 1)"],
                timeout=120,
            )
            h.record("dynamic_callv_and_variant_collaborator", rc == 0, rc, dur)
        finally:
            h.restore(rules_path, rules_orig)

        # --- fault 9: uid sidecar policy (delete, then force-track) ---
        tracked_gd = sorted((work / "scripts").rglob("*.gd"))[0]
        sidecar = Path(str(tracked_gd) + ".uid")
        assert sidecar.exists(), f"expected sidecar {sidecar}"
        sidecar_bytes = sidecar.read_bytes()
        sidecar.unlink()
        try:
            rc, out, dur = h.run([sys.executable, "tools/check_repo_files.py", "--strict"], timeout=120)
            h.record("uid_sidecar_deleted", rc != 0, rc, dur)
        finally:
            sidecar.write_bytes(sidecar_bytes)
        h.run(["git", "add", "-f", str(sidecar.relative_to(work))], timeout=60)
        try:
            rc, out, dur = h.run([sys.executable, "tools/check_repo_files.py", "--strict"], timeout=120)
            h.record("uid_sidecar_force_tracked", rc != 0, rc, dur)
        finally:
            h.run(["git", "rm", "--cached", "-q", str(sidecar.relative_to(work))], timeout=60)

        all_detected = bool(h.results) and all(r["detected"] for r in h.results)
        summary = {
            "negative_control_ok": neg_ok,
            "all_faults_detected": bool(all_detected),
            "baseline_us_per_tick": baseline_us,
            "results": h.results,
        }
        if args.json_out:
            Path(args.json_out).write_text(json.dumps(summary, indent=2) + "\n", encoding="utf-8")
        print(json.dumps(summary, indent=2))
        return 0 if (neg_ok and all_detected) else 1
    finally:
        if args.keep_work:
            print(f"kept workdir: {work}")
        else:
            shutil.rmtree(tmp_root, ignore_errors=True)


if __name__ == "__main__":
    raise SystemExit(main())
