#!/usr/bin/env python3
"""Control test for check_boot_log.py using a real broken Godot project fixture."""

from __future__ import annotations

import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

from check_boot_log import find_errors


def main() -> int:
    godot = shutil.which("godot")
    if not godot:
        print("boot log fixture test: SKIP (godot not on PATH)")
        return 0
    with tempfile.TemporaryDirectory(prefix="pango-broken-boot-") as tmp:
        root = Path(tmp)
        (root / "project.godot").write_text(
            'config_version=5\n[application]\nconfig/name="boot-fixture"\n',
            encoding="utf-8",
        )
        (root / "main.gd").write_text(
            "extends SceneTree\n"
            "var broken: MissingEnemyStateClass\n"
            "func _initialize() -> void:\n"
            "\tquit(0)\n",
            encoding="utf-8",
        )
        result = subprocess.run(
            [godot, "--headless", "--path", str(root), "--script", "res://main.gd"],
            text=True,
            stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT,
            check=False,
            timeout=30,
        )
    if not find_errors(result.stdout):
        print("boot log fixture test: FAIL (broken project was not detected)")
        print(result.stdout)
        return 1
    print("boot log fixture test: OK (broken project detected)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
