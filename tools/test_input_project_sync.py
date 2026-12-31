#!/usr/bin/env python3
"""CLI safety tests for the project.godot input synchronizer."""

from __future__ import annotations

import os
import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
GODOT = os.environ.get("GODOT", "godot")


def run_generator(*args: str) -> subprocess.CompletedProcess[str]:
    return subprocess.run(
        [GODOT, "--headless", "--path", str(ROOT), "--script",
         "res://tools/generate_project.gd", "--", *args],
        capture_output=True, text=True, timeout=120,
    )


class ProjectSyncCliTest(unittest.TestCase):
    def test_check_passes_on_synced_project(self) -> None:
        proc = run_generator("--check")
        self.assertEqual(proc.returncode, 0, proc.stdout + proc.stderr)

    def test_out_output_matches_project_and_is_idempotent(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            out1 = Path(td) / "one.godot"
            out2 = Path(td) / "two.godot"
            proc = run_generator(f"--out={out1}")
            self.assertEqual(proc.returncode, 0, proc.stdout + proc.stderr)
            self.assertEqual(out1.read_bytes(), (ROOT / "project.godot").read_bytes())
            proc = run_generator(f"--out={out2}")
            self.assertEqual(proc.returncode, 0, proc.stdout + proc.stderr)
            self.assertEqual(out1.read_bytes(), out2.read_bytes())

    def test_check_detects_mutated_physical_key(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            mutated = Path(td) / "project.godot"
            text = (ROOT / "project.godot").read_text(encoding="utf-8")
            self.assertIn('"physical_keycode":4194320', text)
            mutated.write_text(text.replace('"physical_keycode":4194320', '"physical_keycode":87', 1), encoding="utf-8")
            proc = run_generator(f"--target={mutated}", "--check")
            self.assertNotEqual(proc.returncode, 0, proc.stdout + proc.stderr)


if __name__ == "__main__":
    unittest.main()
