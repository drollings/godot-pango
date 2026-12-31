#!/usr/bin/env python3
"""Verify that project script sources and their UID sidecars are tracked.

CI requires every project source file to be committed. Locally the working tree
may contain not-yet-committed sources; those are reported, while CI
(``CI`` set or ``--strict`` passed) fails on them.
"""

from __future__ import annotations

import argparse
import os
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SOURCE_DIRS = ("scripts", "tools", "data")


def _git(*args: str) -> subprocess.CompletedProcess[str]:
    return subprocess.run(
        ["git", *args],
        cwd=ROOT,
        text=True,
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        check=False,
    )


def _project_sources() -> list[str]:
    out: list[str] = []
    for directory in SOURCE_DIRS:
        base = ROOT / directory
        if not base.exists():
            continue
        for path in sorted(base.rglob("*.gd")):
            out.append(path.relative_to(ROOT).as_posix())
    return out


def main(argv: list[str]) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--strict", action="store_true", help="fail on untracked sources")
    args = parser.parse_args(argv)
    strict = args.strict or bool(os.environ.get("CI"))

    if _git("rev-parse", "--is-inside-work-tree").returncode != 0:
        print("repository check: not a git work tree", file=sys.stderr)
        return 1

    tracked_result = _git("ls-files", "-z")
    if tracked_result.returncode != 0:
        print(f"repository check: git ls-files failed: {tracked_result.stderr}", file=sys.stderr)
        return 1
    tracked = {p for p in tracked_result.stdout.split("\0") if p}

    missing: list[str] = []
    missing_uid: list[str] = []
    for rel in _project_sources():
        if rel not in tracked:
            missing.append(rel)
        if rel.startswith(("scripts/", "tools/")):
            uid = rel + ".uid"
            if not (ROOT / uid).exists():
                missing_uid.append(uid)

    for rel in missing:
        print(f"repository check: source is not tracked: {rel}")
    for rel in missing_uid:
        print(f"repository check: missing UID sidecar: {rel}")

    if missing_uid:
        print("repository check: FAIL (missing UID sidecars)", file=sys.stderr)
        return 1
    if missing and strict:
        print("repository check: FAIL (untracked project sources)", file=sys.stderr)
        return 1
    if missing:
        print("repository check: working tree has sources awaiting commit; CI will require them")
    else:
        print("repository check: all project sources and UID sidecars are tracked")
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
